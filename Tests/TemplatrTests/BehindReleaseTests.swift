import Foundation
import Testing
@testable import Templatr

/// `templatr check` reports templates behind the release their alias points
/// at, against a templatr checkout that is a git repository with release tags.
@Suite struct BehindReleaseTests {
    let templates: Directory
    let project: Directory
    let stubs = Stubs()
    let runner = ProcessRunner()

    init() throws {
        templates = try makeTemplates()
        try templates.writeExecutable("components/demo/bin/run", "#!/bin/sh\necho 1.0\n")
        try templates.write("fastlane/Fastfile", "lane :one do\nend\n")
        project = try makeProject()
        stubs.setKeychain("demo.demo-api.deploy-token", "deploy-token-value", modified: stubs.now)
        stubs.setKeychain("demo.local-token", "local-token-value", modified: stubs.now)
        stubs.onePassword["op://Vault/Signing/key"] = "signing-key-value"
        try git("init", "-q", "-b", "main")
        try release("v1.0.0")
    }

    @discardableResult
    func git(_ arguments: String...) throws -> String {
        let result = try runner.run(
            ["git", "-c", "user.name=Test", "-c", "user.email=test@example.com", "-c", "tag.gpgSign=false",
             "-c", "commit.gpgSign=false"] + arguments,
            input: nil, in: templates.root
        )
        #expect(result.succeeded, "\(result.transcript)")
        return result.text
    }

    /// Commits the templates, tags the commit `version` and moves its alias
    /// to it, as release.yml does.
    func release(_ version: String) throws {
        try git("add", "-A")
        try git("commit", "-q", "--allow-empty", "-m", version)
        try git("tag", "-a", "-m", version, version)
        let alias = String(version.prefix { $0 != "." })
        try git("tag", "-f", "-a", "-m", alias, alias)
    }

    func bootstrapper(tag: String? = nil) throws -> Bootstrapper {
        Bootstrapper(templates: try Templates.checkout(at: templates.root, tag: tag, runner: runner), services: stubs.services())
    }

    func bootstrap() async throws {
        _ = try await bootstrapper().bootstrap(
            repository: project.root, options: BootstrapOptions(answers: [:], links: [], setSecret: setEverySecret)
        )
    }

    /// What `make templates-update` does: downloads the fragment and the
    /// script again from the templates.
    func downloadTemplates() throws {
        try project.write(".templatr/make/demo.mk", templates.read("make/demo.mk")!)
        try project.writeExecutable(".templatr/make/demo/run", templates.read("components/demo/bin/run")!)
    }

    func check() async throws -> [BehindRelease] {
        try await bootstrapper().check(repository: project.root).behindReleases
    }

    @Test func theCheckoutResolvesAnAliasToItsRelease() throws {
        try release("v1.0.1")
        let checkout = try Templates.checkout(at: templates.root, tag: nil, runner: runner)
        #expect(checkout.tag == "v1")
        #expect(checkout.tags == ["v1"])
        #expect(checkout.releases?.release(at: "v1") == "v1.0.1")
        #expect(checkout.releases?.release(at: "v1.0.0") == "v1.0.0")
        #expect(checkout.releases?.first(of: "v1") == "v1.0.0")
        #expect(checkout.releases?.release(at: "v9") == nil)
    }

    @Test func bootstrapRecordsTheRelease() async throws {
        try await bootstrap()
        let record = try #require(try Record.read(in: project.root))
        #expect(record.components["demo"]?.tag == "v1")
        #expect(record.components["demo"]?.release == "v1.0.0")
        #expect(project.read(".templatr.toml")?.contains("tag = \"v1\"\nrelease = \"v1.0.0\"\n") == true)
    }

    @Test func aCurrentProjectIsNotBehind() async throws {
        try await bootstrap()
        try downloadTemplates()
        #expect(try await check().isEmpty)
    }

    @Test func aMinorReleaseIsReportedWithTheFilesThatDiffer() async throws {
        try await bootstrap()
        try downloadTemplates()
        try templates.write("make/demo.mk", "deploy:\n\tfly deploy\n")
        try templates.writeExecutable("components/demo/bin/run", "#!/bin/sh\necho 1.1\n")
        try templates.write("components/demo/CLAUDE.md", "# demo\n\nNew conventions.\n")
        try release("v1.1.0")

        #expect(try await check() == [BehindRelease(
            component: "demo", tag: "v1", recorded: "v1.0.0", current: "v1.1.0",
            files: [".templatr/make/demo.mk", ".templatr/make/demo/run", ".templatr/demo/CLAUDE.md"]
        )])

        try downloadTemplates()
        try await bootstrap()
        #expect(try await check().isEmpty)
        #expect(try Record.read(in: project.root)?.components["demo"]?.release == "v1.1.0")
    }

    @Test func aReleaseThatChangedOnlyTheFastfileIsReportedByItsReleaseAlone() async throws {
        try await bootstrap()
        try downloadTemplates()
        try templates.write("fastlane/Fastfile", "lane :two do\nend\n")
        try release("v1.0.1")
        #expect(try await check() == [BehindRelease(
            component: "demo", tag: "v1", recorded: "v1.0.0", current: "v1.0.1", files: []
        )])
    }

    @Test func aRecordWithoutAReleaseIsAtTheAliasFirstRelease() async throws {
        try await bootstrap()
        try downloadTemplates()
        try project.write(".templatr.toml", project.read(".templatr.toml")!.replacingOccurrences(of: "release = \"v1.0.0\"\n", with: ""))
        #expect(try await check().isEmpty)

        try release("v1.0.1")
        #expect(try await check().map(\.recorded) == ["v1.0.0"])
    }

    @Test func aFileTheReleaseNoLongerHasDiffers() async throws {
        try await bootstrap()
        try downloadTemplates()
        try project.writeExecutable(".templatr/make/demo/gone", "#!/bin/sh\n")
        #expect(try await check().map(\.files) == [[".templatr/make/demo/gone"]])
    }

    @Test func aTagTheCheckoutDoesNotHaveIsSaidSo() async throws {
        try await bootstrap()
        try project.write(".templatr.toml", project.read(".templatr.toml")!.replacingOccurrences(of: "tag = \"v1\"", with: "tag = \"v7\""))
        let behind = try await check()
        #expect(behind.count == 1)
        #expect(behind.first?.current == nil)
        #expect(behind.first?.files == [])
        #expect(behind.first?.problem?.contains("no tag v7") == true)
    }

    @Test func aComponentBehindTheNewestAliasIsInBothSections() async throws {
        try await bootstrap()
        try downloadTemplates()
        try release("v1.0.1")
        try templates.write("make/demo.mk", "deploy:\n\tfly deploy --v2\n")
        try release("v2.0.0")
        let report = try await bootstrapper().check(repository: project.root)
        #expect(report.oldTags == [OldTag(component: "demo", tag: "v1", newest: "v2")])
        #expect(report.behindReleases == [BehindRelease(
            component: "demo", tag: "v1", recorded: "v1.0.0", current: "v1.0.1", files: []
        )])
    }

    @Test func aCheckoutThatIsNotARepositoryComparesNothing() async throws {
        let plain = try makeTemplates()
        let bootstrapper = Bootstrapper(templates: Templates(root: plain.root, tag: "v1", tags: ["v1"]), services: stubs.services())
        #expect(try await bootstrapper.check(repository: project.root).behindReleases.isEmpty)
    }
}

@Suite struct RecordReleaseTests {
    @Test func theReleaseRoundTrips() throws {
        let record = Record(components: ["demo": Record.Entry(tag: "v1", release: "v1.1.0", inputs: ["app": "x"])])
        #expect(try Record(toml: record.toml()) == record)
        #expect(record.toml().contains("[components.demo]\ntag = \"v1\"\nrelease = \"v1.1.0\"\n"))
        #expect(try Record(toml: "[components.demo]\ntag = \"v1\"\n").components["demo"]?.release == nil)
    }
}
