import ArgumentParser
import ComponentManifest
import Foundation
import Templatr

/// `templatr bootstrap`, `templatr check` and `templatr store-secrets`: a thin
/// command line on the Templatr library.
@main
struct TemplatrCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "templatr",
        abstract: "Set a project up from its templatr components, check what it still needs, or store the owner's secrets.",
        discussion: """
            Exit status: 0 when nothing is left to do, 1 when the report lists \
            something or an error stops the run, 64 for a usage error.
            """,
        version: fullVersion,
        subcommands: [Bootstrap.self, Check.self, StoreSecrets.self]
    )

    /// This checkout, from this file's path: Sources/TemplatrCLI/<file>.
    static let checkoutRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    /// The clone that a release build keeps for itself, such as the cask's.
    static var managedTemplates: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appending(path: "templatr/templates")
    }

    static let templatesHelp = ArgumentHelp(
        "A checkout of armcknight/templatr. By default, a build from a checkout (`swift run`, `make cli install`) uses that checkout, "
            + "and a release, such as the Homebrew cask, a clone it keeps in ~/Library/Application Support/templatr/templates, "
            + "fetched on each run and checked out at the newest alias.",
        valueName: "dir"
    )

    /// The templates: `path` when given, else this checkout for a build made
    /// from one, else the clone the command keeps, at `tag` or the newest
    /// alias.
    static func templates(path: String?, tag: String?, runner: any CommandRunner) throws -> Templates {
        if let path {
            return try Templates.checkout(at: URL(fileURLWithPath: path), tag: tag, runner: runner)
        }
        #if DEBUG || TEMPLATR_DEV_BUILD
        return try Templates.checkout(at: checkoutRoot, tag: tag, runner: runner)
        #else
        return try Templates.managed(at: managedTemplates, origin: Templates.url, tag: tag, runner: runner)
        #endif
    }

    /// The options that bootstrap and check take.
    struct Options: ParsableArguments {
        @Argument(help: "The project's root. The current directory by default.")
        var repository: String?

        @Option(help: TemplatrCommand.templatesHelp)
        var templates: String?

        @Option(help: "The tag new components are pinned to. The checkout's newest alias, such as v1, by default.")
        var tag: String?

        @Flag(
            name: .customLong("private"), inversion: .prefixedNo,
            help: """
                Whether the GitHub repository stays private on purpose, as the github-repo component's \
                private input: then GitHub's free plan has no rulesets for it, and that is not reported. \
                bootstrap records it in .templatr.toml. Public by default.
                """
        )
        var isPrivate: Bool?

        var repositoryURL: URL {
            URL(fileURLWithPath: repository ?? FileManager.default.currentDirectoryPath)
        }

        /// The input values that the flags give, by component and input name.
        var answers: [String: [String: String]] {
            guard let isPrivate else { return [:] }
            return ["github-repo": ["private": isPrivate ? "true" : "false"]]
        }

        func bootstrapper(services: Services) throws -> Bootstrapper {
            Bootstrapper(templates: try TemplatrCommand.templates(path: templates, tag: tag, runner: services.runner), services: services)
        }
    }

    struct Bootstrap: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            abstract: "Set the project up, and report what is left. Running it again changes nothing that is already done."
        )

        @OptionGroup var options: Options

        @Flag(help: """
            Accept the inferred inputs and set missing secrets without asking. Without a terminal, \
            nothing is asked: inferred inputs are kept, and secrets are set only with --yes.
            """)
        var yes = false

        @Option(
            name: .customLong("link"),
            help: ArgumentHelp(
                "A link for the README section, such as the project's spec document. Can be given more than one time.",
                valueName: "title=url"
            ),
            transform: Bootstrap.link
        )
        var links: [Link] = []

        @Option(
            name: .customLong("with"),
            help: ArgumentHelp(
                """
                    Components to use whether or not they are detected, separated by commas, such as \
                    apple-app,vapor-fly,supabase for a new project in a repository that has only a README. \
                    Their steps make the project's files that detection would find. They are recorded in \
                    .templatr.toml with the others.
                    """,
                valueName: "components"
            ),
            transform: Bootstrap.components
        )
        var components: [String] = []

        static func components(_ value: String) throws -> [String] {
            let names = value.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            guard !names.isEmpty else { throw ValidationError("--with needs one or more component names") }
            return names
        }

        static func link(_ value: String) throws -> Link {
            guard let equals = value.firstIndex(of: "=") else {
                throw ValidationError("--link needs TITLE=URL, not '\(value)'")
            }
            return Link(title: String(value[..<equals]), url: String(value[value.index(after: equals)...]))
        }

        func run() async throws {
            try await TemplatrCommand.finish {
                let bootstrapper = try options.bootstrapper(services: .system())
                return try await TemplatrCommand.bootstrap(
                    bootstrapper, repository: options.repositoryURL, answers: options.answers, yes: yes, links: links,
                    components: components
                )
            }
        }
    }

    struct Check: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            abstract: "Report what the project still needs, and change nothing."
        )

        @OptionGroup var options: Options

        @Flag(help: "Print the report as JSON (schema/check-report.schema.json).")
        var json = false

        @Flag(help: "Do not check web links in the README.")
        var offline = false

        func run() async throws {
            try await TemplatrCommand.finish {
                var services = Services.system()
                if offline {
                    services.links = OfflineLinkChecker()
                }
                let report = try await options.bootstrapper(services: services)
                    .check(repository: options.repositoryURL, answers: options.answers)
                if json {
                    print(String(decoding: try report.json(), as: UTF8.self))
                } else {
                    print(TemplatrCommand.describe(report))
                }
                return report
            }
        }
    }

    /// Runs a subcommand's work, and exits with 1 when its report lists
    /// something or it fails.
    static func finish(_ work: () async throws -> Report) async throws {
        let report: Report
        do {
            report = try await work()
        } catch {
            printError("templatr: \(error)")
            throw ExitCode.failure
        }
        if !report.isClean {
            throw ExitCode.failure
        }
    }

    static func bootstrap(
        _ bootstrapper: Bootstrapper, repository: URL, answers given: [String: [String: String]], yes: Bool, links: [Link],
        components: [String]
    ) async throws -> Report {
        let interactive = isatty(STDIN_FILENO) == 1 && !yes
        let resolution = try bootstrapper.resolve(repository: repository, answers: given, selected: components)
        var answers = given

        for resolved in resolution.components where interactive {
            let name = resolved.component.name
            // On the first run, show what was found, to confirm or change.
            if !resolution.recorded && !resolved.inferred.isEmpty {
                print("\(name): inputs found in the repository. Press Return to keep each one, or type a new value.")
                for input in resolved.component.manifest.inputs {
                    guard let value = resolved.inferred[input.name] else { continue }
                    if let answer = ask("  \(input.name) [\(value)]: "), !answer.isEmpty {
                        answers[name, default: [:]][input.name] = answer
                    }
                }
            }
            // An input that a step makes, such as a project's ID, is found
            // after the step: it is never asked for.
            let asked = resolved.missing.filter { $0.madeBy == nil }
            if !asked.isEmpty {
                print("\(name): inputs not found. Leave one empty to skip it for now.")
                for input in asked {
                    print("  \(input.name): \(input.description) For example: \(input.example)")
                    if let answer = ask("  \(input.name): "), !answer.isEmpty {
                        answers[name, default: [:]][input.name] = answer
                    }
                }
            }
        }

        let setSecret: @Sendable (Secret) -> Bool = { secret in
            if yes { return true }
            guard interactive else { return false }
            let answer = ask("Set the GitHub secret \(secret.name) from \(secret.source.rawValue)? [y/N] ")
            return ["y", "yes"].contains(answer?.lowercased() ?? "")
        }
        let result = try await bootstrapper.bootstrap(
            repository: repository,
            options: BootstrapOptions(answers: answers, links: links, setSecret: setSecret, components: components)
        )

        for path in result.copiedFiles { print("Copied \(path)") }
        for path in result.changedFiles { print("Wrote \(path)") }
        for value in result.addedValues { print("Added \(value)") }
        for step in result.fixedSteps {
            print("Fixed \(step)")
            for note in result.fixNotes[step] ?? [] { print("  \(note)") }
        }
        for name in result.secretsGenerated { print("Generated \(name) and stored it in the Keychain") }
        for name in result.secretsSet { print("Set the GitHub secret \(name)") }
        print(describe(result.report))
        return result.report
    }

    /// The report for people.
    static func describe(_ report: Report) -> String {
        var lines: [String] = []
        for component in report.components {
            lines.append("Component \(component.name) at \(component.tag)")
        }
        func section(_ title: String, _ items: [String]) {
            guard !items.isEmpty else { return }
            lines += ["", title] + items.map { "  " + $0 }
        }
        section("New components detected, not recorded (add them to .templatr.toml to use them):", report.newComponents)
        section("Components in .templatr.toml that the templatr checkout does not have:", report.unknownComponents)
        section("Missing inputs:", report.missingInputs.map { "\($0.component).\($0.name): \($0.description)" })
        section("Failed steps:", report.failedSteps.map {
            "\($0.component)/\($0.id): \($0.description)" + ($0.output.isEmpty ? "" : "\n    " + $0.output.replacingOccurrences(of: "\n", with: "\n    "))
        })
        section("Steps not run, for missing inputs:", report.blockedSteps.map {
            "\($0.component)/\($0.id): needs \($0.missingInputs.joined(separator: ", "))"
        })
        section("Steps a person must do:", report.humanSteps.map { step in
            var text = "\(step.component)/\(step.id): \(step.description)\(step.twoFactor ? " (needs two-factor)" : "")\n    \(step.text)\n    Manifest: \(step.manifest)"
            for link in step.guide { text += "\n    Guide: \(link.title), \(link.url)" }
            return text
        })
        section("Missing secrets:", report.missingSecrets.map { "\($0.name) (\($0.scope)), from \($0.source)" })
        let dates = ISO8601DateFormatter()
        dates.formatOptions = [.withFullDate]
        section("Secrets due for a new value:", report.expiries.map {
            "\($0.secret): every \($0.rotateEvery), last set \(dates.string(from: $0.lastSet)), due \(dates.string(from: $0.due))"
        })
        section("Certificates that expire within 30 days, or have expired:", report.certificateExpiries.map {
            "\($0.component)/\($0.id): \($0.name), expires \(dates.string(from: $0.expires))\($0.twoFactor ? " (renewing needs two-factor)" : "")\n    \($0.text)"
        })
        section("Components behind the newest alias:", report.oldTags.map { "\($0.component) at \($0.tag); the newest is \($0.newest)" })
        section("Templates behind their release (update them with `\(BehindRelease.fix)`):", report.behindReleases.map { behind in
            if let problem = behind.problem {
                return "\(behind.component) at \(behind.tag): \(problem)"
            }
            var text = "\(behind.component) at \(behind.tag): recorded \(behind.recorded ?? "no release"), "
                + "\(behind.tag) is \(behind.current ?? "no release")"
            for file in behind.files { text += "\n    \(file) differs" }
            return text
        })
        section("Broken links:", report.brokenLinks.map { "\($0.file): \($0.link)" })
        section("Scaffold values a project is missing:", report.missingScaffoldValues.map {
            "\($0.file): \($0.name)" + ($0.kept ? " (the file is kept, so bootstrap does not add it)" : "")
        })
        section("Errors:", report.errors)
        if report.isClean {
            lines += ["", "Nothing is left to do."]
        }
        return lines.joined(separator: "\n")
    }

    static func ask(_ prompt: String) -> String? {
        FileHandle.standardOutput.write(Data(prompt.utf8))
        return readLine()?.trimmingCharacters(in: .whitespaces)
    }

    static func printError(_ message: String) {
        FileHandle.standardError.write(Data((message + "\n").utf8))
    }
}
