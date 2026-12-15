import Foundation
import Testing
@testable import Templatr

/// The github-repo component's steps, with a stand-in `gh` whose answer to the
/// rules API is `rules`.
@Suite struct GitHubRepoStepTests {
    let project: Directory
    let bin: Directory
    let stubs = Stubs()

    init() throws {
        project = try Directory()
        try project.write(".github/workflows/ci.yml", "name: ci\n")
        bin = try Directory()
    }

    /// Writes a `gh` that logs each call to gh.log, and answers the rules API
    /// with `rules`, a shell fragment.
    func stubGitHub(rules: String) throws {
        try bin.writeExecutable("gh", """
            #!/bin/sh
            echo "$*" >> "\(bin.root.path)/gh.log"
            case "$*" in
              "auth status") exit 0 ;;
              "repo view --json viewerPermission"*) echo ADMIN ;;
              "repo view --json defaultBranchRef"*) echo main ;;
              "api repos/{owner}/{repo}/rules/branches/main"*) \(rules) ;;
              "api repos/{owner}/{repo} "*) ;;
              *) echo "unexpected: $*" >&2; exit 1 ;;
            esac
            """)
    }

    var bootstrapper: Bootstrapper {
        var services = stubs.services()
        let path = bin.root.path + ":" + (ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin")
        services.runner = ProcessRunner(environment: ["PATH": path])
        return Bootstrapper(templates: Templates(root: repositoryRoot, tag: "v1", tags: []), services: services)
    }

    /// The report's failed and human steps of github-repo, without the base
    /// component's, which come with it.
    func steps(_ report: Report) -> (failed: [FailedStep], human: [HumanStep]) {
        (report.failedSteps.filter { $0.component == "github-repo" }, report.humanSteps.filter { $0.component == "github-repo" })
    }

    var calls: [String] {
        (bin.read("gh.log") ?? "").split(separator: "\n").map(String.init)
    }

    let freePlan = #"echo 'gh: Upgrade to GitHub Pro or make this repository public to enable this feature. (HTTP 403)' >&2; exit 1"#

    @Test func privateRepositoryOnTheFreePlanIsAHumanStep() async throws {
        try stubGitHub(rules: freePlan)
        let report = try await bootstrapper.check(repository: project.root)
        #expect(steps(report).failed.map(\.id) == [])
        #expect(steps(report).human.map(\.id) == ["rulesets-available"])
        #expect(steps(report).human.first?.text.contains("accept the risk") == true)
    }

    @Test func bootstrapDoesNotTryToMakeARulesetOnTheFreePlan() async throws {
        try stubGitHub(rules: freePlan)
        let result = try await bootstrapper.bootstrap(
            repository: project.root, options: BootstrapOptions(answers: [:], links: [], setSecret: setEverySecret)
        )
        #expect(steps(result.report).failed.map(\.id) == [])
        #expect(steps(result.report).human.map(\.id) == ["rulesets-available"])
        #expect(!calls.contains { $0.contains("rulesets") })
    }

    @Test func aRepositoryThatStaysPrivateHasNoHumanStepForRulesets() async throws {
        try stubGitHub(rules: freePlan)
        let answers = ["github-repo": ["private": "true"]]
        let report = try await bootstrapper.check(repository: project.root, answers: answers)
        #expect(steps(report).failed.map(\.id) == [])
        #expect(steps(report).human.map(\.id) == [])

        // bootstrap records it, so a later check needs no flag.
        _ = try await bootstrapper.bootstrap(
            repository: project.root, options: BootstrapOptions(answers: answers, links: [], setSecret: setEverySecret)
        )
        #expect(project.read(".templatr.toml")?.contains("private = \"true\"") == true)
        let later = try await bootstrapper.check(repository: project.root)
        #expect(steps(later).human.map(\.id) == [])
    }

    /// GitHub's repository API can give the old settings for a short time
    /// after a change. The fix waits until it gives the new ones, so the check
    /// that bootstrap runs again after the fix passes.
    @Test func mergeOptionsFixWaitsForGitHubToShowTheChange() async throws {
        let log = bin.root.path
        try bin.writeExecutable("gh", """
            #!/bin/sh
            echo "$*" >> "\(log)/gh.log"
            case "$*" in
              "auth status") exit 0 ;;
              "repo view --json viewerPermission"*) echo ADMIN ;;
              "repo view --json defaultBranchRef"*) echo main ;;
              "api repos/{owner}/{repo}/rules/branches/main"*) \(freePlan) ;;
              "api --method PATCH repos/{owner}/{repo} "*) touch "\(log)/patched" ;;
              "api repos/{owner}/{repo} "*)
                if [ ! -f "\(log)/patched" ]; then echo "merge commits are allowed"; exit 0; fi
                reads=$(( $(cat "\(log)/reads" 2>/dev/null || echo 0) + 1 ))
                echo "$reads" > "\(log)/reads"
                if [ "$reads" -le 2 ]; then echo "merge commits are allowed"; fi ;;
              *) echo "unexpected: $*" >&2; exit 1 ;;
            esac
            """)
        var services = stubs.services()
        let path = bin.root.path + ":" + (ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin")
        services.runner = ProcessRunner(environment: ["PATH": path, "SET_MERGE_OPTIONS_DELAY": "0"])
        let bootstrapper = Bootstrapper(templates: Templates(root: repositoryRoot, tag: "v1", tags: []), services: services)

        let result = try await bootstrapper.bootstrap(
            repository: project.root,
            options: BootstrapOptions(answers: ["github-repo": ["private": "true"]], links: [], setSecret: setEverySecret)
        )
        #expect(steps(result.report).failed.map(\.id) == [])
        #expect(result.fixedSteps.contains("github-repo/merge-options"))
        #expect(calls.filter { $0.hasPrefix("api --method PATCH") }.count == 1)
    }

    @Test func otherErrorsFromTheRulesAPIFail() async throws {
        try stubGitHub(rules: #"echo 'gh: Not Found (HTTP 404)' >&2; exit 1"#)
        let report = try await bootstrapper.check(repository: project.root)
        #expect(steps(report).human.map(\.id) == [])
        let failed = try #require(steps(report).failed.first { $0.id == "default-branch-protection" })
        #expect(failed.output.contains("Not Found (HTTP 404)"))
        #expect(failed.output.contains("Could not read the rules for main."))
    }
}
