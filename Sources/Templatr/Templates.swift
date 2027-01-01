import ComponentManifest
import Foundation

/// A checkout of the templatr repository: its components, the tag that new
/// projects are pinned to, and the major-version aliases it has.
public struct Templates: Sendable {
    /// The checkout's root, which `{{templates}}` stands for.
    public var root: URL
    /// The tag that a component is pinned to when it is first recorded.
    public var tag: String
    /// The major-version aliases, such as `v1` and `v2`, to find components
    /// behind the newest one. The full tags, such as `v1.0.1`, are not here:
    /// a project pinned to `v1` gets them through the alias.
    public var tags: [String]
    /// The commits of the checkout's `v` tags, to find the full release that
    /// an alias points at and the files a project should have at it. `nil`
    /// when they were not read, as for a checkout that is not a git
    /// repository: then nothing is compared.
    public var releases: Releases?

    public static let repository = "armcknight/templatr"
    public static let url = "https://github.com/\(repository)"

    public init(root: URL, tag: String, tags: [String], releases: Releases? = nil) {
        self.root = root.standardizedFileURL
        self.tag = tag
        self.tags = tags
        self.releases = releases
    }

    /// The checkout at `root`, with its aliases from git. `tag` defaults to
    /// its newest alias; a full tag, such as `v1.0.1`, may be given.
    ///
    /// The `v` tags are fetched from `origin` first, with `--force`, so that
    /// an alias that a release moved, such as `v1`, names the release it now
    /// points at. A fetch that fails, as without a network or an `origin`, is
    /// not an error: the tags stay as they are.
    /// - Throws: `TemplatrError` when there is no alias and no tag is given.
    public static func checkout(at root: URL, tag: String?, runner: any CommandRunner) throws -> Templates {
        _ = try? runner.run(
            ["git", "-C", root.path, "fetch", "--quiet", "--force", "origin", "refs/tags/v*:refs/tags/v*"], input: nil, in: nil
        )
        return try read(at: root, tag: tag, runner: runner)
    }

    /// The checkout at `root` as its tags are now, without fetching them.
    private static func read(at root: URL, tag: String?, runner: any CommandRunner) throws -> Templates {
        // Each line is a tag, its object, and for an annotated tag the commit
        // it points at.
        let result = try? runner.run(
            ["git", "-C", root.path, "tag", "--list", "v*", "--format=%(refname:strip=2) %(objectname) %(*objectname)"],
            input: nil, in: nil
        )
        var names: [String] = []
        var releases: Releases?
        if let result, result.succeeded {
            var commits: [String: String] = [:]
            for line in result.text.split(whereSeparator: \.isNewline) {
                let fields = line.split(separator: " ").map(String.init)
                guard let name = fields.first else { continue }
                names.append(name)
                if let commit = fields.last, fields.count > 1 {
                    commits[name] = commit
                }
            }
            releases = Releases(commits: commits)
        }
        let tags = names.filter(Version.isAlias)
        guard let tag = tag ?? Version.newest(of: tags) else {
            throw TemplatrError("\(root.path) has no v<major> tag, such as v1, to pin components to; give one with --tag")
        }
        return Templates(root: root, tag: tag, tags: tags, releases: releases)
    }

    /// The contents of `path` at `tag`, or `nil` when the tag does not have
    /// the file or git cannot read it.
    func contents(of path: String, at tag: String, runner: any CommandRunner) -> Data? {
        guard let result = try? runner.run(["git", "-C", root.path, "show", "\(tag):\(path)"], input: nil, in: nil),
              result.succeeded
        else { return nil }
        return result.output
    }

    /// The paths of the files under `directory` at `tag`.
    func files(in directory: String, at tag: String, runner: any CommandRunner) -> [String] {
        guard let result = try? runner.run(
            ["git", "-C", root.path, "ls-tree", "-r", "--name-only", tag, "--", directory], input: nil, in: nil
        ), result.succeeded
        else { return [] }
        return result.text.split(whereSeparator: \.isNewline).map(String.init)
    }

    /// A clone of the templatr repository that the command keeps for itself,
    /// at `directory`, for a release build that has no checkout of its own:
    /// made on first use from `origin`, with its tags fetched on each run, and
    /// checked out at `tag`, else the newest alias, so that the components it
    /// reads are a release's. A fetch that fails, as without a network, is not
    /// an error: the clone stays at the release it last fetched.
    /// - Throws: `TemplatrError` when the clone cannot be made, has no alias,
    ///   or cannot be checked out at the tag.
    public static func managed(at directory: URL, origin: String, tag: String?, runner: any CommandRunner) throws -> Templates {
        func git(_ arguments: [String]) throws -> CommandResult {
            try runner.run(["git"] + arguments, input: nil, in: nil)
        }
        if !FileManager.default.fileExists(atPath: directory.appending(path: ".git").path) {
            try FileManager.default.createDirectory(at: directory.deletingLastPathComponent(), withIntermediateDirectories: true)
            let clone = try git(["clone", "--quiet", origin, directory.path])
            guard clone.succeeded else {
                throw TemplatrError("could not clone \(origin) to \(directory.path): \(clone.transcript)")
            }
        }
        // --force moves an alias, such as v1, to the release it now names.
        _ = try? git(["-C", directory.path, "fetch", "--quiet", "--force", "--tags", "origin"])
        let templates = try read(at: directory, tag: tag, runner: runner)
        let checkout = try git(["-C", directory.path, "checkout", "--quiet", "--detach", templates.tag])
        guard checkout.succeeded else {
            throw TemplatrError("could not check out \(templates.tag) in \(directory.path): \(checkout.transcript)")
        }
        return templates
    }

    /// Every component, by name.
    public func components() throws -> [Component] {
        let directory = root.appending(path: "components")
        let names = try FileManager.default.contentsOfDirectory(atPath: directory.path).sorted()
        return try names.compactMap { name in
            let manifest = directory.appending(path: "\(name)/component.toml")
            guard FileManager.default.fileExists(atPath: manifest.path) else { return nil }
            do {
                return Component(manifest: try Manifest(contentsOf: manifest), directory: directory.appending(path: name))
            } catch {
                throw TemplatrError("components/\(name)/component.toml: \(error)")
            }
        }
    }
}

/// A component in the templatr checkout.
public struct Component: Sendable {
    public var manifest: Manifest
    public var directory: URL

    public var name: String { manifest.name }

    /// The files copied into a project, at the paths they have there.
    public var scaffold: URL { directory.appending(path: "scaffold") }

    /// Where the component's files are in `repository`: its `directory`, or
    /// the root.
    public func root(in repository: URL) -> URL {
        manifest.directory.map { repository.appending(path: $0) } ?? repository
    }

    /// The manifest on GitHub at `tag`.
    public func manifestLink(tag: String) -> String {
        "\(Templates.url)/blob/\(tag)/components/\(name)/component.toml"
    }

    /// The component's directory on GitHub at `tag`.
    public func link(tag: String) -> String {
        "\(Templates.url)/tree/\(tag)/components/\(name)"
    }

    /// The guide sections that the manifest's `docs` names.
    public var guide: [Link] {
        manifest.docs.map { Link(title: $0.title, url: Guide.url($0.anchor)) }
    }
}

/// The superlinear guide.
enum Guide {
    static func url(_ anchor: String) -> String {
        "https://github.com/armcknight/superlinear/blob/main/docs/\(anchor)"
    }

    /// The sections every project's README links to.
    static let sections: [Link] = [
        Link(title: "The life of an issue", url: url("lifecycle.md#overview")),
        Link(title: "Planning", url: url("planning.md#proposals")),
        Link(title: "Bootstrap", url: url("bootstrap.md#components")),
        Link(title: "Builds", url: url("builds.md#ci")),
    ]
}

/// A titled URL.
public struct Link: Codable, Equatable, Sendable {
    public var title: String
    public var url: String

    public init(title: String, url: String) {
        self.title = title
        self.url = url
    }
}

/// A problem that stops a command, such as a manifest that does not decode.
public struct TemplatrError: Error, CustomStringConvertible, Sendable {
    public var description: String

    public init(_ description: String) {
        self.description = description
    }
}

/// Release tags: the full tags, as `v1.0.0` or `v1.1.0-RC1`, and the
/// major-version aliases that projects are pinned to, as `v1`.
enum Version {
    /// The numbers in `tag`, or `nil` when it is not a `v` tag. A prerelease
    /// suffix, as in `v1.1.0-RC1`, is not a version.
    static func parts(_ tag: String) -> [Int]? {
        guard tag.hasPrefix("v") else { return nil }
        let parts = tag.dropFirst().split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
        guard !parts.isEmpty, parts.allSatisfy({ $0 != nil }) else { return nil }
        return parts.compactMap { $0 }
    }

    /// Whether `tag` is a major-version alias, such as `v1`.
    static func isAlias(_ tag: String) -> Bool {
        parts(tag)?.count == 1
    }

    /// Whether a component pinned to `tag` is behind the alias `newest`: its
    /// major version is older. `v1` and `v1.0.1` are both behind `v2`, and
    /// neither is behind `v1`.
    static func isBehind(_ tag: String, _ newest: String) -> Bool {
        guard let pinned = parts(tag)?.first, let alias = parts(newest)?.first else { return false }
        return pinned < alias
    }

    /// The newest alias in `tags`.
    static func newest(of tags: [String]) -> String? {
        tags.filter(isAlias).max { parts($0)![0] < parts($1)![0] }
    }

    /// Whether `tag` is a full release, such as `v1.1.0`: not an alias, and
    /// not a release candidate.
    static func isRelease(_ tag: String) -> Bool {
        (parts(tag)?.count ?? 0) > 1
    }

    /// Whether `tag` is an older version than `other`: `v1.0.0` is older than
    /// `v1.1.0`, and `v1.1` is the same as `v1.1.0`.
    static func isOlder(_ tag: String, _ other: String) -> Bool {
        guard let left = parts(tag), let right = parts(other) else { return false }
        for index in 0..<max(left.count, right.count) {
            let a = index < left.count ? left[index] : 0
            let b = index < right.count ? right[index] : 0
            if a != b { return a < b }
        }
        return false
    }
}

/// The commits of a templatr checkout's `v` tags: which full release an alias
/// points at.
public struct Releases: Equatable, Sendable {
    /// Each tag's commit, by tag.
    public var commits: [String: String]

    public init(commits: [String: String]) {
        self.commits = commits
    }

    /// The newest full release at the commit that `tag` names, such as
    /// `v1.1.0` for `v1` after the v1.1.0 release moved it, or `nil` when the
    /// checkout has no such tag or no release there.
    public func release(at tag: String) -> String? {
        guard let commit = commits[tag] else { return nil }
        return commits.filter { $0.value == commit && Version.isRelease($0.key) }.keys
            .max { Version.isOlder($0, $1) || (!Version.isOlder($1, $0) && $0 < $1) }
    }

    /// The first full release of `alias`'s major version, such as `v1.0.0`
    /// for `v1`: the release of a project that records none.
    public func first(of alias: String) -> String? {
        guard let major = Version.parts(alias)?.first else { return nil }
        return commits.keys.filter { Version.isRelease($0) && Version.parts($0)?.first == major }
            .min { Version.isOlder($0, $1) || (!Version.isOlder($1, $0) && $0 < $1) }
    }
}
