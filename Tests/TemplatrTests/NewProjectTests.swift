import Foundation
import Testing
@testable import Templatr

/// The step `id` of this repository's component `name`: its check and fix
/// commands, with `inputs` in them.
func stepCommands(_ name: String, _ id: String, _ inputs: [String: String]) throws -> (check: String, fix: String) {
    let component = try #require(try Templates(root: repositoryRoot, tag: "v1", tags: []).components().first { $0.name == name })
    let step = try #require(component.manifest.steps.first { $0.id == id })
    guard case .command(let fix) = step.fix else {
        Issue.record("The \(id) step's fix is not a command.")
        throw CancellationError()
    }
    let values = PlaceholderValues(inputs: inputs, templates: repositoryRoot, tag: "v1")
    return (values.render(step.check, quoted: true).text, values.render(fix, quoted: true).text)
}

/// A new project in a repository with only a README: `--with` names its
/// components, and their inputs that nothing there gives are asked for.
@Suite struct NewProjectTests {
    @Test func theComponentsOfANewProjectAreSelected() throws {
        let project = try Directory()
        try project.write("README.md", "# Statustician\n")
        let bootstrapper = Bootstrapper(templates: Templates(root: repositoryRoot, tag: "v1", tags: []), services: Stubs().services())
        #expect(try bootstrapper.resolve(repository: project.root, answers: [:]).components.isEmpty)

        let resolution = try bootstrapper.resolve(
            repository: project.root, answers: [:], selected: ["apple-app", "vapor-fly", "supabase"]
        )
        let names = resolution.components.map(\.component.name)
        #expect(names.suffix(3) == ["apple-app", "supabase", "vapor-fly"])
        #expect(names.contains("base"))
        let missing = Dictionary(uniqueKeysWithValues: resolution.components.map { ($0.component.name, Set($0.missing.map(\.name))) })
        #expect(missing["apple-app"]?.isSuperset(of: ["app_name", "bundle_id", "team_id"]) == true)
        #expect(missing["vapor-fly"]?.isSuperset(of: ["product", "fly_app", "swift_version"]) == true)
        #expect(missing["supabase"]?.isSuperset(of: ["migration_style", "project_name"]) == true)
    }
}

/// vapor-fly's swift-package step, with its real check and fix: a new server
/// gets a Swift package with Vapor and the health check.
@Suite struct VaporFlyPackageTests {
    let project: Directory
    let inputs = ["product": "demo-server", "swift_version": "6.0", "health_check_path": "/healthz"]

    init() throws {
        project = try Directory()
        try project.write("server/README.md", "# Server\n")
        // A swift that records its arguments, so that the test needs no network.
        try project.writeExecutable("bin/swift", "#!/bin/sh\necho \"$@\" >> \"$(dirname \"$0\")/swift.log\"\n")
    }

    func shell(_ command: String) throws -> CommandResult {
        let path = project.root.appending(path: "bin").path + ":" + (ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin")
        return try ProcessRunner(environment: ["PATH": path]).shell(command, in: project.root.appending(path: "server"))
    }

    @Test func aNewServerGetsAPackageWithTheHealthCheck() throws {
        let (check, fix) = try stepCommands("vapor-fly", "swift-package", inputs)
        #expect(try !shell(check).succeeded)
        let fixed = try shell(fix)
        #expect(fixed.succeeded, "\(fixed.transcript)")
        #expect(try shell(check).succeeded)

        let package = try #require(project.read("server/Package.swift"))
        #expect(!package.contains("@"), "A template placeholder is left in Package.swift.")
        #expect(package.hasPrefix("// swift-tools-version:6.0\n"))
        #expect(package.contains(".executable(name: \"demo-server\", targets: [\"App\"])"))
        #expect(package.contains("github.com/vapor/vapor"))
        #expect(project.read("server/Sources/App/routes.swift")?.contains("let healthCheckPath = \"/healthz\"\n") == true)
        #expect(project.read("server/Sources/App/routes.swift")?.contains("GIT_SHA") == true)
        #expect(project.read("server/Sources/App/entrypoint.swift")?.contains("@main") == true)
        #expect(project.read("server/Tests/AppTests/AppTests.swift")?.contains("healthCheckPath") == true)
        #expect(project.read("bin/swift.log") == "package resolve\n")

        // The package is detected, and its inputs are inferred from it.
        let resolved = try #require(try resolve("vapor-fly", in: project.root))
        #expect(resolved.values["product"] == "demo-server")
        #expect(resolved.values["swift_version"] == "6.0")
    }

    @Test func aFailedResolveKeepsThePackage() throws {
        try project.writeExecutable("bin/swift", "#!/bin/sh\nexit 1\n")
        let fixed = try shell(try stepCommands("vapor-fly", "swift-package", inputs).fix)
        #expect(fixed.succeeded, "\(fixed.transcript)")
        #expect(fixed.transcript.contains("Run it in server/ later."))
        #expect(project.read("server/Package.swift") != nil)
    }

    @Test(arguments: [
        ["product": "demo server"], ["swift_version": "six"], ["health_check_path": "healthz"],
    ])
    func aBadInputWritesNothing(bad: [String: String]) throws {
        let fixed = try shell(try stepCommands("vapor-fly", "swift-package", inputs.merging(bad) { $1 }).fix)
        #expect(!fixed.succeeded)
        #expect(project.read("server/Package.swift") == nil)
        #expect(project.read("server/Sources/App/routes.swift") == nil)
    }

    @Test func aServerWithAPackageIsNotChanged() throws {
        try project.write("server/Package.swift", "existing\n")
        let (check, fix) = try stepCommands("vapor-fly", "swift-package", inputs)
        #expect(try shell(check).succeeded)
        #expect(try !shell(fix).succeeded)
        #expect(project.read("server/Package.swift") == "existing\n")
        #expect(project.read("server/Sources/App/routes.swift") == nil)
    }
}

/// supabase's cli-project step, with its real check and fix: a new database
/// in the cli style gets config.toml and migrations/.
@Suite struct SupabaseCLIProjectTests {
    let project: Directory
    let inputs = ["migration_style": "cli", "project_name": "status tician", "pg_version": "17"]

    init() throws {
        project = try Directory()
        try project.write("supabase/README.md", "# Database\n")
    }

    func shell(_ command: String) throws -> CommandResult {
        try ProcessRunner().shell(command, in: project.root.appending(path: "supabase"))
    }

    @Test func aNewDatabaseGetsAConfigAndMigrations() throws {
        let (check, fix) = try stepCommands("supabase", "cli-project", inputs)
        #expect(try !shell(check).succeeded)
        let fixed = try shell(fix)
        #expect(fixed.succeeded, "\(fixed.transcript)")
        #expect(try shell(check).succeeded)

        let config = try #require(project.read("supabase/config.toml"))
        #expect(!config.contains("@"), "A template placeholder is left in config.toml.")
        #expect(config.contains("project_id = \"status-tician\"\n"))
        #expect(config.contains("major_version = 17\n"))
        #expect(project.read("supabase/migrations/.gitkeep") == "")
        #expect(project.read("supabase/README.md") == "# Database\n")

        // The config is detected, and the style and version are inferred from it.
        let resolved = try #require(try resolve("supabase", in: project.root))
        #expect(resolved.values["migration_style"] == "cli")
        #expect(resolved.values["pg_version"] == "17")
    }

    @Test func theFluentStyleNeedsNothing() throws {
        var inputs = inputs
        inputs["migration_style"] = "fluent"
        #expect(try shell(try stepCommands("supabase", "cli-project", inputs).check).succeeded)
    }

    @Test func aProjectsFilesAreNotChanged() throws {
        try project.write("supabase/config.toml", "project_id = \"mine\"\n")
        try project.write("supabase/migrations/20260101000000_first.sql", "select 1;\n")
        let fixed = try shell(try stepCommands("supabase", "cli-project", inputs).fix)
        #expect(fixed.succeeded, "\(fixed.transcript)")
        #expect(project.read("supabase/config.toml") == "project_id = \"mine\"\n")
        #expect(project.read("supabase/migrations/.gitkeep") == nil)
    }

    @Test func aBadPostgresVersionWritesNothing() throws {
        var inputs = inputs
        inputs["pg_version"] = "17.2"
        #expect(try !shell(try stepCommands("supabase", "cli-project", inputs).fix).succeeded)
        #expect(project.read("supabase/config.toml") == nil)
    }
}
