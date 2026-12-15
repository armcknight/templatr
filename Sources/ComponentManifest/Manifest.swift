import Foundation
import TOMLKit

/// A component's `component.toml`. See README.md#the-manifest for the meaning
/// of each field, and schema/component.schema.json for the same format as a
/// JSON Schema, for editors.
///
/// Decoding is strict: an unknown key, an empty text, a value that does not
/// match its pattern, or an array with no elements is an error whose path in
/// the file is in its `DecodingError.Context`.
public struct Manifest: Codable, Equatable, Sendable {
    public var name: String
    public var description: String
    /// Whether every project gets the component, with the others. A base
    /// component has no `detect` rules and no `directory`: its files, such as
    /// the root Makefile and README.md, are at the repository root.
    public var base: Bool
    /// The subdirectory of the project that the component's files are in, such
    /// as `server`. Its `detect` and `infer` rules read files there, but for a
    /// rule with `root`, and its steps run there. `nil` for a component whose files are at the root.
    public var directory: String?
    /// A summary of the component's part of the project, which bootstrap
    /// writes in the root README.md with a link to the README.md in
    /// `directory`.
    public var blurb: String?
    /// `nil` only for a base component.
    public var detect: Detect?
    public var inputs: [Input]
    public var secrets: [Secret]
    public var steps: [Step]
    public var shared: [Shared]
    public var docs: [Doc]
    /// Links to the project's own pages for the component, such as its Linear
    /// workspace, which bootstrap writes in the root README.md. Optional.
    public var links: [ProjectLink]
    /// Signing certificates, profiles and other files that expire. Optional:
    /// most components have none.
    public var certificates: [Certificate]

    enum CodingKeys: String, CodingKey, CaseIterable {
        case name, description, base, directory, blurb, detect, inputs, secrets, steps, shared, docs, links, certificates
    }

    public init(
        name: String, description: String, base: Bool = false, directory: String? = nil, blurb: String? = nil,
        detect: Detect?, inputs: [Input], secrets: [Secret], steps: [Step], shared: [Shared], docs: [Doc],
        links: [ProjectLink] = [], certificates: [Certificate] = []
    ) {
        self.name = name
        self.description = description
        self.base = base
        self.directory = directory
        self.blurb = blurb
        self.detect = detect
        self.inputs = inputs
        self.secrets = secrets
        self.steps = steps
        self.shared = shared
        self.docs = docs
        self.links = links
        self.certificates = certificates
    }

    public init(from decoder: Decoder) throws {
        try decoder.rejectKeys(unknownTo: CodingKeys.self)
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.text(.name, .slug)
        description = try container.text(.description)
        base = try container.decodeIfPresent(Bool.self, forKey: .base) ?? false
        directory = try container.textIfPresent(.directory, .slug)
        blurb = try container.textIfPresent(.blurb)
        detect = try container.decodeIfPresent(Detect.self, forKey: .detect)
        if base {
            if detect != nil { throw container.corrupted(at: .detect, "a base component has no detect rules") }
            if directory != nil { throw container.corrupted(at: .directory, "a base component's files are at the root") }
        } else if detect == nil {
            throw DecodingError.keyNotFound(CodingKeys.detect, DecodingError.Context(
                codingPath: decoder.codingPath, debugDescription: "'detect' is required"
            ))
        }
        inputs = try container.decode([Input].self, forKey: .inputs)
        secrets = try container.decode([Secret].self, forKey: .secrets)
        steps = try container.decode([Step].self, forKey: .steps)
        shared = try container.decode([Shared].self, forKey: .shared)
        docs = try container.some(.docs, Doc.self)
        links = try container.someIfPresent(.links, ProjectLink.self) ?? []
        certificates = try container.someIfPresent(.certificates, Certificate.self) ?? []
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(name, forKey: .name)
        try container.encode(description, forKey: .description)
        try container.encode(base, forKey: .base)
        try container.encodeIfPresent(directory, forKey: .directory)
        try container.encodeIfPresent(blurb, forKey: .blurb)
        try container.encodeIfPresent(detect, forKey: .detect)
        try container.encode(inputs, forKey: .inputs)
        try container.encode(secrets, forKey: .secrets)
        try container.encode(steps, forKey: .steps)
        try container.encode(shared, forKey: .shared)
        try container.encode(docs, forKey: .docs)
        // An empty list does not decode, so a manifest without links or
        // certificates has no key.
        if !links.isEmpty {
            try container.encode(links, forKey: .links)
        }
        if !certificates.isEmpty {
            try container.encode(certificates, forKey: .certificates)
        }
    }

    /// Decodes a manifest from TOML text.
    /// - Throws: `ManifestError`, with the path of the problem in the file.
    public init(toml: String) throws {
        do {
            self = try TOMLDecoder().decode(Manifest.self, from: toml)
        } catch let error as TOMLParseError {
            throw ManifestError(path: nil, message: "\(error.description) \(error.source.debugDescription)")
        } catch let error as DecodingError {
            throw ManifestError(error)
        }
    }

    /// Decodes the manifest at `url`.
    /// - Throws: `ManifestError`, or the error reading the file.
    public init(contentsOf url: URL) throws {
        try self.init(toml: String(contentsOf: url, encoding: .utf8))
    }

    /// The manifest as TOML text.
    public func toml() throws -> String {
        try TOMLEncoder().encode(self)
    }
}

/// Why a manifest does not decode: where in the file, and what is wrong.
public struct ManifestError: Error, CustomStringConvertible, Equatable, Sendable {
    /// The path of the value, as `secrets/0/source`, or `(root)` for the whole
    /// table. `nil` when the file is not TOML at all.
    public var path: String?
    public var message: String

    public init(path: String?, message: String) {
        self.path = path
        self.message = message
    }

    init(_ error: DecodingError) {
        switch error {
        case .typeMismatch(_, let context), .valueNotFound(_, let context), .dataCorrupted(let context):
            self.init(path: context.pathDescription, message: context.debugDescription)
        case .keyNotFound(let key, let context):
            // TOMLKit puts the key on the path already; the parent table is the
            // place that needs it.
            var path = context.codingPath
            if path.last?.stringValue == key.stringValue { path.removeLast() }
            let parent = DecodingError.Context(codingPath: path, debugDescription: "").pathDescription
            self.init(path: parent, message: "'\(key.stringValue)' is required")
        @unknown default:
            self.init(path: nil, message: String(describing: error))
        }
    }

    public var description: String {
        path.map { "\($0): \(message)" } ?? message
    }
}

/// How to know, from its files only, that a repository uses the component:
/// every rule in `all` matches, when `any` has rules at least one of them
/// does, and no rule in `none` does.
public struct Detect: Codable, Equatable, Sendable {
    public var all: [DetectRule]?
    public var any: [DetectRule]?
    /// Files that a repository of another kind has, so that it is not taken
    /// for one that uses the component, such as an app's Xcode project next to
    /// a Swift package. It is not enough alone: `all` or `any` is required.
    public var none: [DetectRule]?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case all, any, none
    }

    public init(all: [DetectRule]?, any: [DetectRule]?, none: [DetectRule]? = nil) {
        self.all = all
        self.any = any
        self.none = none
    }

    public init(from decoder: Decoder) throws {
        try decoder.rejectKeys(unknownTo: CodingKeys.self)
        let container = try decoder.container(keyedBy: CodingKeys.self)
        all = try container.someIfPresent(.all, DetectRule.self)
        any = try container.someIfPresent(.any, DetectRule.self)
        none = try container.someIfPresent(.none, DetectRule.self)
        if all == nil && any == nil {
            throw DecodingError.dataCorrupted(DecodingError.Context(
                codingPath: decoder.codingPath, debugDescription: "needs 'all' or 'any'"
            ))
        }
    }
}

/// A path glob, relative to the component's directory, and a regular
/// expression that the contents of at least one matching file must match.
public struct DetectRule: Codable, Equatable, Sendable {
    public var glob: String
    public var contains: String?
    /// Whether `glob` is relative to the repository root instead of the
    /// component's directory, to read another part of the project.
    public var root: Bool

    enum CodingKeys: String, CodingKey, CaseIterable {
        case glob, contains, root
    }

    public init(glob: String, contains: String?, root: Bool) {
        self.glob = glob
        self.contains = contains
        self.root = root
    }

    public init(from decoder: Decoder) throws {
        try decoder.rejectKeys(unknownTo: CodingKeys.self)
        let container = try decoder.container(keyedBy: CodingKeys.self)
        glob = try container.text(.glob)
        contains = try container.textIfPresent(.contains)
        root = try container.decodeIfPresent(Bool.self, forKey: .root) ?? false
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(glob, forKey: .glob)
        try container.encodeIfPresent(contains, forKey: .contains)
        if root { try container.encode(root, forKey: .root) }
    }
}

/// A value that differs per project, and where to read it from the repository.
public struct Input: Codable, Equatable, Sendable {
    public var name: String
    public var description: String
    public var example: String
    /// The value to use when no `infer` rule finds one, instead of asking.
    public var defaultValue: String?
    /// Tried in order; the first value found is used. An input with no rules,
    /// or whose value is not found and has no default, is asked for one time.
    public var infer: [InferRule]?
    /// The id of the component's step whose fix makes what the input is
    /// inferred from, such as the project whose ID it is. Such an input is
    /// never asked for, and is not reported as missing: bootstrap infers it
    /// again after that step's fix works.
    public var madeBy: String?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case name, description, example
        case defaultValue = "default"
        case infer, madeBy
    }

    public init(
        name: String, description: String, example: String, defaultValue: String?, infer: [InferRule]?, madeBy: String? = nil
    ) {
        self.name = name
        self.description = description
        self.example = example
        self.defaultValue = defaultValue
        self.infer = infer
        self.madeBy = madeBy
    }

    public init(from decoder: Decoder) throws {
        try decoder.rejectKeys(unknownTo: CodingKeys.self)
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.text(.name, .identifier)
        description = try container.text(.description)
        example = try container.text(.example)
        defaultValue = try container.decodeIfPresent(String.self, forKey: .defaultValue)
        infer = try container.someIfPresent(.infer, InferRule.self)
        madeBy = try container.decodeIfPresent(String.self, forKey: .madeBy)
    }
}

/// Where to read an input's value: a source, and an optional `map` that
/// replaces the value found with the value of its key. A value that is not a
/// key of the map is not found.
public struct InferRule: Codable, Equatable, Sendable {
    public var from: From
    public var map: [String: String]?
    /// Whether the file or glob of `from` is relative to the repository root
    /// instead of the component's directory, to read another part of the
    /// project. A build setting reads no file, so it has no `root`.
    public var root: Bool

    /// The sources, as `from` names them.
    public enum From: Equatable, Sendable {
        /// A build setting, as `xcodebuild -showBuildSettings` prints it for the
        /// project's scheme. With `separator`, the setting is a list separated
        /// by white space, such as SUPPORTED_PLATFORMS: `map` replaces each of
        /// its words, a value that is already in the list is dropped, and the
        /// values are joined with `separator`.
        case buildSetting(key: String, separator: String?)
        /// The first argument of a call in a fastlane configuration file, such
        /// as `team_id("…")` in fastlane/Appfile. An array's values are joined
        /// with commas.
        case fastlaneConfig(file: String, key: String)
        /// A value in a TOML file, by its dotted key path.
        case toml(file: String, key: String)
        /// A value in a YAML file, by its dotted key path. A list's values are
        /// joined with `separator`, a comma by default.
        case yaml(file: String, key: String, separator: String?)
        /// The path of the first file that matches the glob and, when
        /// `contains` is set, whose contents match it; its name without the
        /// directory and the extension when `stem` is set; or `true` and
        /// `false` when `exists` is set.
        case glob(glob: String, contains: String?, exists: Bool?, stem: Bool?)
        /// The first capture group of a regular expression in the first file
        /// that matches the glob.
        case regex(glob: String, pattern: String)
        /// What a shell command prints, trimmed, when it exits 0 and prints
        /// something. It runs in the component's directory, with the
        /// `templates` and `templates.tag` placeholders filled in, for a value
        /// that is not in a file, such as one a service's API gives.
        case command(String)

        public var source: Source {
            switch self {
            case .buildSetting: .buildSetting
            case .fastlaneConfig: .fastlaneConfig
            case .toml: .toml
            case .yaml: .yaml
            case .glob: .glob
            case .regex: .regex
            case .command: .command
            }
        }
    }

    /// The value of `from`.
    public enum Source: String, CaseIterable, Codable, Sendable {
        case buildSetting = "build-setting"
        case fastlaneConfig = "fastlane-config"
        case toml, yaml, glob, regex, command

        /// The keys a rule with this source can have, besides `from` and `map`.
        var keys: Set<String> {
            switch self {
            case .buildSetting: ["key", "separator"]
            case .fastlaneConfig: ["file", "key", "root"]
            case .toml: ["file", "key", "root"]
            case .yaml: ["file", "key", "separator", "root"]
            case .glob: ["glob", "contains", "exists", "stem", "root"]
            case .regex: ["glob", "pattern", "root"]
            case .command: ["command", "root"]
            }
        }
    }

    /// Every key a rule can have, over all the sources.
    enum CodingKeys: String, CodingKey, CaseIterable {
        case from, map, key, file, separator, glob, contains, exists, stem, pattern, command, root
    }

    /// The keys every rule can have.
    static let commonKeys: Set<String> = [CodingKeys.from.rawValue, CodingKeys.map.rawValue]

    public init(from: From, map: [String: String]?, root: Bool) {
        self.from = from
        self.map = map
        self.root = root
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let source = try container.value(.from, Source.self)
        try decoder.rejectKeys(outside: Self.commonKeys.union(source.keys), context: " for from = \"\(source.rawValue)\"")
        switch source {
        case .buildSetting:
            from = .buildSetting(key: try container.text(.key, .buildSetting), separator: try container.textIfPresent(.separator))
        case .fastlaneConfig:
            from = .fastlaneConfig(file: try container.text(.file), key: try container.text(.key, .fastlaneKey))
        case .toml:
            from = .toml(file: try container.text(.file), key: try container.text(.key))
        case .yaml:
            from = .yaml(
                file: try container.text(.file), key: try container.text(.key),
                separator: try container.textIfPresent(.separator)
            )
        case .glob:
            from = .glob(
                glob: try container.text(.glob), contains: try container.textIfPresent(.contains),
                exists: try container.decodeIfPresent(Bool.self, forKey: .exists),
                stem: try container.decodeIfPresent(Bool.self, forKey: .stem)
            )
        case .regex:
            from = .regex(glob: try container.text(.glob), pattern: try container.text(.pattern))
        case .command:
            from = .command(try container.text(.command))
        }
        map = try container.decodeIfPresent([String: String].self, forKey: .map)
        root = try container.decodeIfPresent(Bool.self, forKey: .root) ?? false
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(from.source, forKey: .from)
        switch from {
        case .buildSetting(let key, let separator):
            try container.encode(key, forKey: .key)
            try container.encodeIfPresent(separator, forKey: .separator)
        case .fastlaneConfig(let file, let key), .toml(let file, let key):
            try container.encode(file, forKey: .file)
            try container.encode(key, forKey: .key)
        case .yaml(let file, let key, let separator):
            try container.encode(file, forKey: .file)
            try container.encode(key, forKey: .key)
            try container.encodeIfPresent(separator, forKey: .separator)
        case .glob(let glob, let contains, let exists, let stem):
            try container.encode(glob, forKey: .glob)
            try container.encodeIfPresent(contains, forKey: .contains)
            try container.encodeIfPresent(exists, forKey: .exists)
            try container.encodeIfPresent(stem, forKey: .stem)
        case .regex(let glob, let pattern):
            try container.encode(glob, forKey: .glob)
            try container.encode(pattern, forKey: .pattern)
        case .command(let command):
            try container.encode(command, forKey: .command)
        }
        try container.encodeIfPresent(map, forKey: .map)
        if root { try container.encode(root, forKey: .root) }
    }
}

/// A step a person must do. The text becomes a Needs human issue.
public struct Human: Codable, Equatable, Sendable {
    public var text: String
    /// True when the step needs a two-factor prompt, so it cannot be done
    /// unattended.
    public var twoFactor: Bool

    enum CodingKeys: String, CodingKey, CaseIterable {
        case text, twoFactor
    }

    public init(text: String, twoFactor: Bool) {
        self.text = text
        self.twoFactor = twoFactor
    }

    public init(from decoder: Decoder) throws {
        try decoder.rejectKeys(unknownTo: CodingKeys.self)
        let container = try decoder.container(keyedBy: CodingKeys.self)
        text = try container.text(.text)
        twoFactor = try container.decodeIfPresent(Bool.self, forKey: .twoFactor) ?? false
    }
}

/// When a secret or a step applies: when the component's input `input` has the
/// value `equals`, such as the supabase component's secrets that only its `cli`
/// migration style uses.
public struct Condition: Codable, Equatable, Sendable {
    public var input: String
    public var equals: String

    enum CodingKeys: String, CodingKey, CaseIterable {
        case input, equals
    }

    public init(input: String, equals: String) {
        self.input = input
        self.equals = equals
    }

    public init(from decoder: Decoder) throws {
        try decoder.rejectKeys(unknownTo: CodingKeys.self)
        let container = try decoder.container(keyedBy: CodingKeys.self)
        input = try container.text(.input, .identifier)
        equals = try container.decode(String.self, forKey: .equals)
    }

    /// Whether the condition holds for these input values. An input with no
    /// value does not equal anything.
    public func holds(for values: [String: String]) -> Bool {
        values[input] == equals
    }
}

/// A secret the component needs, by name. Values are never in the manifest.
public struct Secret: Codable, Equatable, Sendable {
    public var name: String
    public var description: String
    /// Where bootstrap reads the value.
    public var source: Source
    public var scope: Scope
    /// What a person must do to get the value.
    public var human: Human?
    /// How often to make a new value.
    public var rotateEvery: RotationPeriod?
    /// When the component needs the secret. Without it, it always does.
    public var when: Condition?

    /// A Keychain item, a 1Password reference, or a value bootstrap generates
    /// and stores in the Keychain.
    public enum Source: Equatable, Sendable, Codable {
        case keychain(item: String)
        /// The `op://<vault>/<item>/<field>` reference.
        case onePassword(reference: String)
        case generate(Generated)

        public enum Generated: String, CaseIterable, Sendable {
            case sshKey = "ssh-key"
            case password
            case hex32
        }

        /// The value as the manifest writes it, such as `keychain:demo.token`.
        public var rawValue: String {
            switch self {
            case .keychain(let item): "keychain:\(item)"
            case .onePassword(let reference): "1password:\(reference)"
            case .generate(let kind): "generate:\(kind.rawValue)"
            }
        }

        public init?(rawValue: String) {
            guard Format.secretSource.matches(rawValue) else { return nil }
            if let item = rawValue.removing(prefix: "keychain:") {
                self = .keychain(item: item)
            } else if let reference = rawValue.removing(prefix: "1password:") {
                self = .onePassword(reference: reference)
            } else if let kind = rawValue.removing(prefix: "generate:").flatMap(Generated.init(rawValue:)) {
                self = .generate(kind)
            } else {
                return nil
            }
        }

        public init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            let raw = try container.decode(String.self)
            guard let source = Source(rawValue: raw) else {
                throw DecodingError.dataCorruptedError(
                    in: container, debugDescription: "'\(raw)' is not \(Format.secretSource.expectation)"
                )
            }
            self = source
        }

        public func encode(to encoder: Encoder) throws {
            var container = encoder.singleValueContainer()
            try container.encode(rawValue)
        }
    }

    /// `team`: one value for every project; `app`: one per app; `repo`: one per
    /// repository. Each of those is a GitHub Actions secret. `local`: one
    /// value, kept only in the owner's Keychain for commands run on their Mac,
    /// and never set as a GitHub secret.
    public enum Scope: String, CaseIterable, Codable, Sendable {
        case team, app, repo, local
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case name, description, source, scope, human, rotateEvery, when
    }

    public init(
        name: String, description: String, source: Source, scope: Scope, human: Human?,
        rotateEvery: RotationPeriod?, when: Condition? = nil
    ) {
        self.name = name
        self.description = description
        self.source = source
        self.scope = scope
        self.human = human
        self.rotateEvery = rotateEvery
        self.when = when
    }

    public init(from decoder: Decoder) throws {
        try decoder.rejectKeys(unknownTo: CodingKeys.self)
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.text(.name, .constant)
        description = try container.text(.description)
        source = try container.decode(Source.self, forKey: .source)
        scope = try container.value(.scope, Scope.self)
        human = try container.decodeIfPresent(Human.self, forKey: .human)
        rotateEvery = try container.decodeIfPresent(RotationPeriod.self, forKey: .rotateEvery)
        when = try container.decodeIfPresent(Condition.self, forKey: .when)
    }
}

/// How often to make a new value for a secret: a count of days, weeks, months
/// or years, written as `90d` or `1y`.
public struct RotationPeriod: Codable, Equatable, Sendable {
    public var count: Int
    public var unit: Unit

    public enum Unit: String, CaseIterable, Sendable {
        case days = "d"
        case weeks = "w"
        case months = "m"
        case years = "y"
    }

    public init(count: Int, unit: Unit) {
        self.count = count
        self.unit = unit
    }

    public var rawValue: String { "\(count)\(unit.rawValue)" }

    public init?(rawValue: String) {
        guard Format.rotationPeriod.matches(rawValue),
              let unit = rawValue.last.flatMap({ Unit(rawValue: String($0)) }),
              let count = Int(rawValue.dropLast())
        else { return nil }
        self.init(count: count, unit: unit)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        guard let period = RotationPeriod(rawValue: raw) else {
            throw DecodingError.dataCorruptedError(
                in: container, debugDescription: "'\(raw)' is not \(Format.rotationPeriod.expectation)"
            )
        }
        self = period
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

/// A step of setting a project up. Its check runs; when it fails, its fix runs,
/// or becomes a Needs human issue.
public struct Step: Codable, Equatable, Sendable {
    public var id: String
    public var description: String
    /// `app`: done one time for each app; `repo`: one time for the repository.
    public var scope: Scope
    /// A shell command, run at the repository root. Exit status 0 means the step
    /// is done.
    public var check: String
    public var fix: Fix
    /// When the step applies. Without it, it always does.
    public var when: Condition?

    public enum Scope: String, CaseIterable, Codable, Sendable {
        case team, app, repo
    }

    /// A shell command that does the step, or a human step.
    public enum Fix: Equatable, Sendable, Codable {
        case command(String)
        case human(Human)

        enum CodingKeys: String, CodingKey, CaseIterable {
            case human
        }

        public init(from decoder: Decoder) throws {
            if let container = try? decoder.singleValueContainer(), let command = try? container.decode(String.self) {
                if command.isEmpty {
                    throw DecodingError.dataCorruptedError(in: container, debugDescription: "is empty")
                }
                self = .command(command)
                return
            }
            try decoder.rejectKeys(unknownTo: CodingKeys.self)
            let container = try decoder.container(keyedBy: CodingKeys.self)
            self = .human(try container.decode(Human.self, forKey: .human))
        }

        public func encode(to encoder: Encoder) throws {
            switch self {
            case .command(let command):
                var container = encoder.singleValueContainer()
                try container.encode(command)
            case .human(let human):
                var container = encoder.container(keyedBy: CodingKeys.self)
                try container.encode(human, forKey: .human)
            }
        }
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case id, description, scope, check, fix, when
    }

    public init(id: String, description: String, scope: Scope, check: String, fix: Fix, when: Condition? = nil) {
        self.id = id
        self.description = description
        self.scope = scope
        self.check = check
        self.fix = fix
        self.when = when
    }

    public init(from decoder: Decoder) throws {
        try decoder.rejectKeys(unknownTo: CodingKeys.self)
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.text(.id, .slug)
        description = try container.text(.description)
        scope = try container.valueIfPresent(.scope, Scope.self) ?? .repo
        check = try container.text(.check)
        fix = try container.decode(Fix.self, forKey: .fix)
        when = try container.decodeIfPresent(Condition.self, forKey: .when)
    }
}

/// Certificates, provisioning profiles or other files that stop working on a
/// date, and the command that lists them with that date.
public struct Certificate: Codable, Equatable, Sendable {
    public var id: String
    public var description: String
    /// A shell command, run in the component's directory, or at the repository
    /// root when it has none, that prints one line for each certificate: its
    /// expiry as an ISO 8601 date and time, a tab, and its name. A status other
    /// than 0 means it could not list them.
    public var list: String
    /// What a person must do to replace one that expires soon.
    public var renew: Human

    enum CodingKeys: String, CodingKey, CaseIterable {
        case id, description, list, renew
    }

    public init(id: String, description: String, list: String, renew: Human) {
        self.id = id
        self.description = description
        self.list = list
        self.renew = renew
    }

    public init(from decoder: Decoder) throws {
        try decoder.rejectKeys(unknownTo: CodingKeys.self)
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.text(.id, .slug)
        description = try container.text(.description)
        list = try container.text(.list)
        renew = try container.decode(Human.self, forKey: .renew)
    }
}

/// A reusable piece that the component uses, in this repository or another.
public struct Shared: Codable, Equatable, Sendable {
    public var kind: Kind
    /// The GitHub repository that has the piece, as owner/name, when it is not
    /// this one.
    public var repo: String?
    /// The path in this repository, or in `repo`.
    public var path: String
    /// The first tag of this repository that has the piece in its current form;
    /// or, with `repo`, the tag of that repository that projects call it at,
    /// such as a major version tag.
    public var version: String
    public var description: String

    public enum Kind: String, CaseIterable, Codable, Sendable {
        case workflow, fastlane, make, brewfile, script, template
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case kind, repo, path, version, description
    }

    public init(kind: Kind, repo: String?, path: String, version: String, description: String) {
        self.kind = kind
        self.repo = repo
        self.path = path
        self.version = version
        self.description = description
    }

    public init(from decoder: Decoder) throws {
        try decoder.rejectKeys(unknownTo: CodingKeys.self)
        let container = try decoder.container(keyedBy: CodingKeys.self)
        kind = try container.value(.kind, Kind.self)
        repo = try container.textIfPresent(.repo, .repository)
        path = try container.text(.path)
        version = try container.text(.version, repo == nil ? .localVersion : .externalVersion)
        description = try container.text(.description)
    }

    /// Where the piece is linked: its path for a piece in this repository, or
    /// `https://github.com/<repo>/blob/<version>/<path>` for one in another.
    public var link: String {
        repo.map { "https://github.com/\($0)/blob/\(version)/\(path)" } ?? path
    }
}

/// A section of the superlinear guide that explains the component.
public struct Doc: Codable, Equatable, Sendable {
    public var title: String
    /// An anchor that docs/anchors.md in the superlinear repository lists, as
    /// `<page>.md#<id>`.
    public var anchor: String

    enum CodingKeys: String, CodingKey, CaseIterable {
        case title, anchor
    }

    public init(title: String, anchor: String) {
        self.title = title
        self.anchor = anchor
    }

    public init(from decoder: Decoder) throws {
        try decoder.rejectKeys(unknownTo: CodingKeys.self)
        let container = try decoder.container(keyedBy: CodingKeys.self)
        title = try container.text(.title)
        anchor = try container.text(.anchor, .anchor)
    }
}

/// A link to one of the project's own pages for the component, such as its
/// Linear workspace or its Fly dashboard, which bootstrap writes in the root
/// README.md's "Further reading". The URL can have placeholders; a link whose
/// input has no value is left out.
public struct ProjectLink: Codable, Equatable, Sendable {
    public var title: String
    public var url: String

    enum CodingKeys: String, CodingKey, CaseIterable {
        case title, url
    }

    public init(title: String, url: String) {
        self.title = title
        self.url = url
    }

    public init(from decoder: Decoder) throws {
        try decoder.rejectKeys(unknownTo: CodingKeys.self)
        let container = try decoder.container(keyedBy: CodingKeys.self)
        title = try container.text(.title)
        url = try container.text(.url)
    }
}

extension String {
    /// The rest of the string after `prefix`, when it starts with it.
    func removing(prefix: String) -> String? {
        hasPrefix(prefix) ? String(dropFirst(prefix.count)) : nil
    }
}
