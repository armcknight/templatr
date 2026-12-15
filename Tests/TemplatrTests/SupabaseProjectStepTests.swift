import Foundation
import Testing
@testable import Templatr

/// The supabase component's supabase-project step: create-supabase-project and
/// check-supabase-project, with a stand-in `supabase` CLI that answers as CLI
/// 3 does, its lists wrapped in an object.
@Suite struct SupabaseProjectStepTests {
    let project: Directory
    let bin: Directory

    init() throws {
        project = try Directory()
        try project.write("supabase/.gitignore", ".temp/\n")
        bin = try Directory()
    }

    var scripts: String { repositoryRoot.appending(path: "components/supabase/bin").path }

    /// Writes a `supabase` that logs each call, lists `projects` (a JSON array)
    /// and the one organization, and makes a project with the reference ID
    /// newrefnewrefnewrefnw.
    func stubSupabase(projects: String) throws {
        try bin.writeExecutable("supabase", """
            #!/bin/sh
            echo "$*" >> "\(bin.root.path)/supabase.log"
            case "$1 $2" in
              "projects list") printf '{"projects":%s,"message":""}' '\(projects)' ;;
              "orgs list") echo '{"organizations":[{"id":"theorg","name":"Owner"}],"message":""}' ;;
              "projects create") echo '{"id":"newrefnewrefnewrefnw","ref":"newrefnewrefnewrefnw","name":"'"$3"'"}' ;;
              *) echo "unexpected: $*" >&2; exit 1 ;;
            esac
            """)
    }

    var notes: String { bin.root.appending(path: "notes").path }

    func run(_ command: String, password: String? = nil) throws -> CommandResult {
        let path = bin.root.path + ":" + (ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin")
        var environment = ["PATH": path, "TEMPLATR_NOTES": notes]
        if let password { environment["SUPABASE_DB_PASSWORD"] = password }
        return try ProcessRunner(environment: environment).shell(
            command, in: project.root.appending(path: "supabase"), environment: [:]
        )
    }

    var calls: [String] {
        (bin.read("supabase.log") ?? "").split(separator: "\n").map(String.init)
    }

    @Test func makesTheProjectWithThePasswordFromTheEnvironment() throws {
        try stubSupabase(projects: "[]")
        #expect(try run("\(scripts)/check-supabase-project").succeeded == false)

        let made = try run("\(scripts)/create-supabase-project diffr us-west-1 ''", password: "s3cret")
        #expect(made.succeeded)
        #expect(project.read("supabase/.temp/project-ref") == "newrefnewrefnewrefnw\n")
        let create = try #require(calls.first { $0.hasPrefix("projects create") })
        #expect(create.contains("diffr --org-id theorg --region us-west-1 --db-password s3cret"))
        #expect(!made.transcript.contains("s3cret"))
        // The owner sees the reference ID, to keep it where they choose.
        #expect(bin.read("notes") == "Made the Supabase project diffr in us-west-1. Its reference ID is newrefnewrefnewrefnw.\n")
        #expect(made.transcript.contains("newrefnewrefnewrefnw"))
    }

    @Test func withoutAPasswordItMakesNothing() throws {
        try stubSupabase(projects: "[]")
        let made = try run("\(scripts)/create-supabase-project diffr us-west-1 ''")
        #expect(!made.succeeded)
        #expect(made.transcript.contains("SUPABASE_DB_PASSWORD"))
        #expect(!calls.contains { $0.hasPrefix("projects create") })
    }

    @Test func aProjectWithTheNameIsLinkedNotMade() throws {
        try stubSupabase(projects: #"[{"id":"oldrefoldrefoldrefol","ref":"oldrefoldrefoldrefol","name":"mtg","region":"us-west-2"}]"#)
        #expect(try run("\(scripts)/create-supabase-project mtg us-west-1 ''").succeeded)
        #expect(project.read("supabase/.temp/project-ref") == "oldrefoldrefoldrefol\n")
        #expect(!calls.contains { $0.hasPrefix("projects create") })
        #expect(bin.read("notes") == nil)

        let checked = try run("\(scripts)/check-supabase-project")
        #expect(checked.succeeded)
        #expect(checked.transcript.contains("mtg (oldrefoldrefoldrefol), in us-west-2"))
    }
}
