import Foundation
import Testing
@testable import Templatr

/// A project's copies of scaffold files get the values that a later release
/// adds to the scaffold, and keep the values they changed.
@Suite struct ScaffoldValuesTests {
    /// `project` with every gap that the scaffold has added, and the gaps.
    func added(_ kind: ScaffoldFileKind, scaffold: String, project: String) throws -> (text: String, gaps: [ScaffoldGap]) {
        let comparison = ScaffoldComparison(kind: kind, scaffold: scaffold)
        let gaps = try comparison.gaps(in: project)
        var text = project
        for gap in gaps {
            text = try comparison.adding(gap, to: text)
        }
        #expect(try comparison.gaps(in: text).isEmpty)
        return (text, gaps)
    }

    @Test func theKindOfAScaffoldFileIsFromItsPath() {
        #expect(ScaffoldFileKind(path: ".github/workflows/apple-app-ci.yml") == .workflow)
        #expect(ScaffoldFileKind(path: "apple/component.mk") == .makefile)
        #expect(ScaffoldFileKind(path: "apple/fastlane/Fastfile") == .fastfile)
        #expect(ScaffoldFileKind(path: "apple/.gitignore") == .gitignore)
        #expect(ScaffoldFileKind(path: "server/docker-compose.yml") == nil)
        #expect(ScaffoldFileKind(path: "README.md") == nil)
    }

    @Test func aMissingWorkflowKeyIsAddedWithItsCommentAndTheRestIsKept() throws {
        let scaffold = """
            name: CI

            jobs:
              ci:
                uses: armcknight/workflows/.github/workflows/ios-ci.yml@4
                with:
                  ipa-name: "Demo-staging"
                  # The scheme whose UI tests take the screenshots.
                  ui-screenshots-scheme: "DemoUITests"
                  working-directory: apple
                secrets: inherit

            """
        let project = """
            name: CI

            # The project's own comment.
            jobs:
              ci:
                  uses: armcknight/workflows/.github/workflows/ios-ci.yml@4
                  with:
                      ipa-name: "Mine"
                      working-directory: apple
                      extra: true

                  secrets: inherit

            """
        let (text, gaps) = try added(.workflow, scaffold: scaffold, project: project)
        #expect(gaps.map(\.name) == ["jobs.ci.with.ui-screenshots-scheme"])
        #expect(gaps.first?.text == #"      ui-screenshots-scheme: "DemoUITests""#)
        #expect(text == """
            name: CI

            # The project's own comment.
            jobs:
              ci:
                  uses: armcknight/workflows/.github/workflows/ios-ci.yml@4
                  with:
                      ipa-name: "Mine"
                      working-directory: apple
                      extra: true
                      # The scheme whose UI tests take the screenshots.
                      ui-screenshots-scheme: "DemoUITests"

                  secrets: inherit

            """)
    }

    @Test func aMissingWorkflowKeyWithAValueOfManyLinesIsAddedWhole() throws {
        let scaffold = """
            on:
              pull_request:

            permissions:
              contents: read

            jobs:
              ci:
                uses: a.yml@1
            """
        let project = """
            on:
              pull_request:
            jobs:
              ci:
                uses: a.yml@1
            """
        let (text, gaps) = try added(.workflow, scaffold: scaffold, project: project)
        #expect(gaps.map(\.name) == ["permissions"])
        #expect(text == """
            on:
              pull_request:
            jobs:
              ci:
                uses: a.yml@1

            permissions:
              contents: read
            """)
    }

    @Test func aKeyWhoseValueIsNotAMappingInTheProjectIsItsChoice() throws {
        let scaffold = "on:\n  pull_request:\n  push:\n    branches: [main]\njobs:\n  ci:\n    with:\n      a: 1\n"
        let project = "on: [pull_request]\njobs:\n  ci:\n    with: mine\n"
        #expect(try ScaffoldComparison(kind: .workflow, scaffold: scaffold).gaps(in: project).isEmpty)
        #expect(try ScaffoldComparison(kind: .workflow, scaffold: scaffold).gaps(in: "mine\n").isEmpty)
    }

    @Test func aKeyIsNotAddedToAFlowMapping() throws {
        let comparison = ScaffoldComparison(kind: .workflow, scaffold: "jobs:\n  ci:\n    with:\n      a: 1\n      b: 2\n")
        let project = "jobs:\n  ci:\n    with: { a: 1 }\n"
        let gap = try #require(try comparison.gaps(in: project).first)
        #expect(gap.name == "jobs.ci.with.b")
        #expect(throws: TemplatrError.self) { try comparison.adding(gap, to: project) }
    }

    @Test func aProjectFileThatIsNotYAMLIsAnError() {
        let comparison = ScaffoldComparison(kind: .workflow, scaffold: "a: 1\n")
        #expect(throws: TemplatrError.self) { try comparison.gaps(in: "a: [1\n") }
    }

    @Test func aMissingMakeVariableGoesAfterTheLastAssignment() throws {
        let scaffold = """
            # The component's targets.

            APPLE_APP_DIR = apple
            # Targets each build runs first.
            APPLE_APP_BUILD_PREREQUISITES = apple-generate
            # Where the logs go.
            APPLE_APP_LOG_DIR = logs
            APPLE_APP_FLAGS := a \\
              b

            NAMESPACES += apple
            TEMPLATES_FRAGMENTS += apple-app.mk

            apple-test:
            \tNOT_A_VARIABLE = 1 make test

            """
        let project = """
            # The component's targets.

            APPLE_APP_DIR = apple
            APPLE_APP_BUILD_PREREQUISITES ?= apple-generate my-own

            NAMESPACES += apple

            apple-test:
            \tmake test

            """
        let (text, gaps) = try added(.makefile, scaffold: scaffold, project: project)
        #expect(gaps.map(\.name) == ["APPLE_APP_LOG_DIR", "APPLE_APP_FLAGS"])
        #expect(gaps.map(\.text) == ["APPLE_APP_LOG_DIR = logs", "APPLE_APP_FLAGS := a \\\n  b"])
        #expect(text == """
            # The component's targets.

            APPLE_APP_DIR = apple
            APPLE_APP_BUILD_PREREQUISITES ?= apple-generate my-own
            # Where the logs go.
            APPLE_APP_LOG_DIR = logs
            APPLE_APP_FLAGS := a \\
              b

            NAMESPACES += apple

            apple-test:
            \tmake test

            """)
    }

    @Test func aMissingFastfileVariableGoesAfterTheOneBeforeItInTheScaffold() throws {
        let scaffold = """
            ENV["APPLE_APP_SCHEME"] ||= "Demo"
            # The app's name without spaces: it names the staging IPA.
            ENV["APPLE_APP_NAME"] ||= "BaeToday"
            ENV["APPLE_APP_BUNDLE_ID"] ||= "io.demo"

            import_from_git(url: "x")

            """
        let project = """
            ENV["APPLE_APP_SCHEME"] ||= "Mine"
            ENV["APPLE_APP_BUNDLE_ID"] = "io.mine"

            import_from_git(url: "x")

            lane :mine do
            end

            """
        let (text, gaps) = try added(.fastfile, scaffold: scaffold, project: project)
        #expect(gaps.map(\.name) == ["APPLE_APP_NAME"])
        #expect(text == """
            ENV["APPLE_APP_SCHEME"] ||= "Mine"
            # The app's name without spaces: it names the staging IPA.
            ENV["APPLE_APP_NAME"] ||= "BaeToday"
            ENV["APPLE_APP_BUNDLE_ID"] = "io.mine"

            import_from_git(url: "x")

            lane :mine do
            end

            """)
    }

    @Test func aMissingVariableGoesAfterTheLastAssignmentWhenTheProjectHasNoneBeforeIt() throws {
        let (text, _) = try added(.makefile, scaffold: "A = 1\nB = 2\n", project: "B = 3\nC = 4\n\nall:\n")
        #expect(text == "B = 3\nC = 4\nA = 1\n\nall:\n")
    }

    @Test func aMissingVariableGoesAtTheEndOfAFileWithNoAssignment() throws {
        let (text, _) = try added(.makefile, scaffold: "A = 1\n", project: "all:\n\ttrue")
        #expect(text == "all:\n\ttrue\n\nA = 1\n")
    }

    @Test func aMissingGitignorePatternGoesAtTheEndWithItsComment() throws {
        let scaffold = """
            # fastlane output
            /fastlane/report.xml
            /*.ipa

            # The logs of `make apple deploy-beta`
            /logs/
            /*.log

            """
        let project = """
            # fastlane output
            /fastlane/report.xml
            /build/

            """
        let (text, gaps) = try added(.gitignore, scaffold: scaffold, project: project)
        #expect(gaps.map(\.name) == ["/*.ipa", "/logs/", "/*.log"])
        #expect(text == """
            # fastlane output
            /fastlane/report.xml
            /build/
            /*.ipa

            # The logs of `make apple deploy-beta`
            /logs/
            /*.log

            """)
    }

    /// The apple-app scaffold, as a project bootstrapped before some of its
    /// values were added has it: they are added with the project's values, and
    /// nothing else changes.
    @Test func theAppleAppScaffoldsValuesAreAddedAndNothingElseChanges() throws {
        let scaffold = repositoryRoot.appending(path: "components/apple-app/scaffold")
        let values = PlaceholderValues(
            inputs: [
                "app_name": "Bae Today", "arkana_keys": "", "platforms": "ios", "xcconfig": "Config.xcconfig",
                "scheme": "BaeToday", "project": "BaeToday.xcodeproj", "workspace": "", "bundle_id": "io.bae",
                "adhoc_bundle_id": "io.bae.adhoc", "app_identifiers": "io.bae", "team_id": "TEAM",
                "match_git_url": "git@example.com:match.git", "test_device": "iPhone 16", "stage_xcargs": "",
            ],
            templates: repositoryRoot, tag: "v4"
        )
        let cases: [(path: String, kind: ScaffoldFileKind, removed: [String], names: [String])] = [
            (".github/workflows/apple-app-ci.yml", .workflow, ["working-directory"], ["jobs.ci.with.working-directory"]),
            ("apple/component.mk", .makefile, ["APPLE_APP_DEPLOY_PREREQUISITES"], ["APPLE_APP_DEPLOY_PREREQUISITES"]),
            ("apple/fastlane/Fastfile", .fastfile, ["APPLE_APP_NAME\"]"], ["APPLE_APP_NAME"]),
            ("apple/.gitignore", .gitignore, ["/logs/"], ["/logs/"]),
        ]
        for (path, kind, removed, names) in cases {
            let rendered = values.render(try String(contentsOf: scaffold.appending(path: path), encoding: .utf8), quoted: false)
            #expect(rendered.missing.isEmpty, "\(path)")
            var lines = rendered.text.components(separatedBy: "\n")
            for fragment in removed {
                let index = try #require(lines.firstIndex { $0.contains(fragment) }, "\(path)")
                lines.remove(at: index)
                // The comment lines directly above it go with it.
                var above = index - 1
                while above >= 0, lines[above].trimmingCharacters(in: .whitespaces).hasPrefix("#") {
                    lines.remove(at: above)
                    above -= 1
                }
            }
            let project = lines.joined(separator: "\n")
            let (text, gaps) = try added(kind, scaffold: rendered.text, project: project)
            #expect(gaps.map(\.name) == names, "\(path)")
            if kind != .gitignore {
                #expect(text == rendered.text, "\(path)")
            }
        }
    }

    @Test func aWorkflowKeyWithAnotherValueIsNotReported() throws {
        let path = repositoryRoot.appending(path: "components/apple-app/scaffold/.github/workflows/apple-app-ci.yml")
        let scaffold = try String(contentsOf: path, encoding: .utf8)
        let project = scaffold.replacingOccurrences(of: #""{{inputs.app_name.compact}}-staging""#, with: "Mine.ipa")
        #expect(project != scaffold)
        #expect(try ScaffoldComparison(kind: .workflow, scaffold: scaffold).gaps(in: project).isEmpty)
    }
}

/// `check` reports what the project's copies of scaffold files are missing,
/// and `bootstrap` adds it, but to a file that the record keeps.
@Suite struct ScaffoldValuesBootstrapTests {
    let templates: Directory
    let project: Directory
    let stubs = Stubs()

    init() throws {
        templates = try makeTemplates()
        project = try makeProject()
        stubs.setKeychain("demo.demo-api.deploy-token", "deploy-token-value", modified: stubs.now)
        stubs.setKeychain("demo.local-token", "local-token-value", modified: stubs.now)
        try templates.write("components/demo/scaffold/.github/workflows/ci.yml", """
            jobs:
              deploy:
                uses: armcknight/templatr/.github/workflows/demo.yml@{{templates.tag}}
                with:
                  app: "{{inputs.app}}"
                  region: "{{inputs.region}}"

            """)
        try project.write(".github/workflows/ci.yml", """
            jobs:
              deploy:
                uses: armcknight/templatr/.github/workflows/demo.yml@v0
                with:
                  app: my-app

            """)
    }

    var bootstrapper: Bootstrapper {
        Bootstrapper(templates: Templates(root: templates.root, tag: "v1", tags: ["v1"]), services: stubs.services())
    }

    func bootstrap() async throws -> BootstrapResult {
        try await bootstrapper.bootstrap(
            repository: project.root, options: BootstrapOptions(answers: [:], links: [], setSecret: setEverySecret)
        )
    }

    @Test func checkReportsTheMissingKeyAndChangesNothing() async throws {
        let files = project.snapshot()
        let report = try await bootstrapper.check(repository: project.root)
        #expect(report.missingScaffoldValues == [MissingScaffoldValue(
            component: "demo", file: ".github/workflows/ci.yml", kind: "key", name: "jobs.deploy.with.region",
            text: #"      region: "sjc""#, kept: false
        )])
        #expect(!report.isClean)
        #expect(project.snapshot() == files)
    }

    @Test func bootstrapAddsTheMissingKeyWithTheProjectsValue() async throws {
        let result = try await bootstrap()
        #expect(result.addedValues == [".github/workflows/ci.yml: jobs.deploy.with.region"])
        #expect(result.report.missingScaffoldValues.isEmpty)
        #expect(project.read(".github/workflows/ci.yml") == """
            jobs:
              deploy:
                uses: armcknight/templatr/.github/workflows/demo.yml@v0
                with:
                  app: my-app
                  region: "sjc"

            """)
        let second = try await bootstrap()
        #expect(second.addedValues.isEmpty)
        #expect(second.report.missingScaffoldValues.isEmpty)
    }

    @Test func aKeptFileIsOnlyReported() async throws {
        try project.write(Record.fileName, """
            [components.demo]
            tag = "v1"
            keep = [".github/workflows/ci.yml"]

            """)
        let before = project.read(".github/workflows/ci.yml")
        let result = try await bootstrap()
        #expect(result.addedValues.isEmpty)
        #expect(result.report.missingScaffoldValues.map(\.kept) == [true])
        #expect(project.read(".github/workflows/ci.yml") == before)
        #expect(try Record.read(in: project.root)?.components["demo"]?.keep == [".github/workflows/ci.yml"])
    }

    @Test func aValueWhoseInputIsMissingIsBlocked() async throws {
        try project.write("fly.toml", "app = \"demo-api\"\n")
        let report = try await bootstrapper.check(repository: project.root)
        #expect(report.missingScaffoldValues.isEmpty)
        #expect(report.blockedSteps.contains(BlockedStep(
            component: "demo", id: "scaffold:.github/workflows/ci.yml:jobs.deploy.with.region",
            description: "Add jobs.deploy.with.region to .github/workflows/ci.yml from the scaffold.", missingInputs: ["region"]
        )))
    }
}
