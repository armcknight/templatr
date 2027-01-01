import ComponentManifest
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Applies a project's components from their manifests: finds them, sets up
/// what can be automated, and reports the rest. Running it again changes
/// nothing that is already done.
///
/// Only the linear-workspace component's steps use Linear, with a key from
/// their environment: callers such as superlinear's `bootstrap` turn its
/// `Report` into issues.
public struct Bootstrapper: Sendable {
    public var templates: Templates
    public var services: Services

    public init(templates: Templates, services: Services) {
        self.templates = templates
        self.services = services
    }

    /// Where a component's CLAUDE.md is copied in a project, for the project's
    /// CLAUDE.md to import.
    public static func vendoredClaudePath(_ component: String) -> String {
        ".templatr/\(component)/CLAUDE.md"
    }

    /// Which components `repository` uses and their inputs, without changing
    /// anything. `answers` are input values by component and input name, which
    /// win over recorded and inferred ones. `selected` names components to use
    /// whether or not they are detected, such as those of a new project in a
    /// repository that has only a README: they are added to those detected, or
    /// to those recorded.
    public func resolve(
        repository: URL, answers: [String: [String: String]], selected: [String] = []
    ) throws -> Resolution {
        let repository = repository.standardizedFileURL
        let catalog = try templates.components()
        let byName = Dictionary(catalog.map { ($0.name, $0) }) { first, _ in first }
        let unknown = selected.filter { byName[$0] == nil }
        guard unknown.isEmpty else {
            throw TemplatrError(
                "The templatr checkout has no component \(unknown.joined(separator: ", ")). "
                    + "Its components are \(catalog.map(\.name).joined(separator: ", "))."
            )
        }
        // Each component's rules read the files in its own directory, or the
        // repository's for a rule with root = true.
        var cache: [URL: RepositoryFiles] = [:]
        func files(at root: URL) -> RepositoryFiles {
            if let found = cache[root] { return found }
            let found = RepositoryFiles(root: root, runner: services.runner)
            cache[root] = found
            return found
        }
        func files(of component: Component) -> ComponentFiles {
            ComponentFiles(own: files(at: component.root(in: repository)), repository: files(at: repository))
        }
        // The components in `names`, the base components first, each group in
        // the catalog's order.
        func ordered(_ names: Set<String>) -> [String] {
            catalog.filter { $0.manifest.base && names.contains($0.name) }.map(\.name)
                + catalog.filter { !$0.manifest.base && names.contains($0.name) }.map(\.name)
        }
        let chosen = Set(selected)
        let bases = Set(catalog.filter(\.manifest.base).map(\.name))
        let detected = catalog.filter { component in
            component.manifest.detect.map { $0.matches(files(of: component)) } ?? false
        }.map(\.name)
        // The base components come with any other, first.
        let found = detected.isEmpty ? [] : ordered(Set(detected).union(bases))
        let record = try Record.read(in: repository)

        var names = chosen.isEmpty ? found : ordered(Set(found).union(chosen).union(bases))
        var resolution = Resolution(recorded: record != nil, components: [], newComponents: [], unknownComponents: [])
        if let record {
            names = ordered(Set(record.components.keys.filter { byName[$0] != nil }).union(chosen))
            resolution.unknownComponents = record.components.keys.sorted().filter { byName[$0] == nil }
            resolution.newComponents = found.filter { record.components[$0] == nil && !chosen.contains($0) }
        }

        resolution.components = names.map { name in
            let component = byName[name]!
            let entry = record?.components[name]
            let tag = entry?.tag ?? templates.tag
            let inferrer = Inferrer(
                files: files(of: component), buildSettings: services.buildSettings, runner: services.runner,
                placeholders: PlaceholderValues(inputs: [:], templates: templates.root, tag: tag)
            )
            let known = (entry?.inputs ?? [:]).merging(answers[name] ?? [:]) { $1 }
            let inferred = inferrer.infer(component.manifest.inputs, known: known)
            var values = known.merging(inferred) { first, _ in first }
            var missing: [Input] = []
            for input in component.manifest.inputs where values[input.name] == nil {
                if let value = input.defaultValue {
                    values[input.name] = value
                } else {
                    missing.append(input)
                }
            }
            return ResolvedComponent(
                component: component, tag: tag, values: values, inferred: inferred, missing: missing,
                release: entry?.release, keep: Set(entry?.keep ?? [])
            )
        }
        return resolution
    }

    /// Infers `resolved`'s missing inputs again, from the files and commands as
    /// they are now, and moves those it finds to its values. Returns their
    /// names.
    private func reinfer(_ resolved: inout ResolvedComponent, in repository: URL) -> Set<String> {
        let files = ComponentFiles(
            own: RepositoryFiles(root: resolved.component.root(in: repository), runner: services.runner),
            repository: RepositoryFiles(root: repository, runner: services.runner)
        )
        let inferrer = Inferrer(
            files: files, buildSettings: services.buildSettings, runner: services.runner,
            placeholders: PlaceholderValues(inputs: [:], templates: templates.root, tag: resolved.tag)
        )
        let found = inferrer.infer(resolved.missing, known: resolved.values)
        guard !found.isEmpty else { return [] }
        resolved.values.merge(found) { first, _ in first }
        resolved.inferred.merge(found) { first, _ in first }
        resolved.missing.removeAll { found[$0.name] != nil }
        return Set(found.keys)
    }

    /// Records the components, copies their scaffolds, runs their steps' checks
    /// and fixes, sets missing secrets, and writes the README section and the
    /// CLAUDE.md imports. Returns what it did and what is left.
    public func bootstrap(repository: URL, options: BootstrapOptions) async throws -> BootstrapResult {
        let repository = repository.standardizedFileURL
        let resolution = try resolve(repository: repository, answers: options.answers, selected: options.components)
        var result = BootstrapResult()
        var report = Report()
        start(&report, resolution)
        var components = resolution.components

        if components.isEmpty && !resolution.recorded {
            report.errors.append(
                "No component matches this repository. For a new project, name its components with `templatr bootstrap --with`."
            )
            result.report = report
            return result
        }

        // The run rewrites the components' CLAUDE.md copies, and records the
        // release that each tag points at now. The fragments and scripts are
        // `make templates-update`'s, which is run before bootstrap to update.
        for index in components.indices {
            if let current = templates.releases?.release(at: components[index].tag) {
                components[index].release = current
            }
        }
        func writeRecord() throws {
            let record = Record(components: Dictionary(components.map {
                ($0.component.name, Record.Entry(tag: $0.tag, release: $0.release, inputs: $0.values, keep: $0.keep.sorted()))
            }) { first, _ in first })
            try write(record.toml(), to: Record.fileName, in: repository, result: &result)
        }
        try writeRecord()

        let conflicts = scaffoldConflicts(components)
        for (path, names) in conflicts.sorted(by: { $0.key < $1.key }) {
            report.errors.append(
                "\(path) is in the scaffolds of \(names.joined(separator: " and ")), so it is not copied from either."
            )
        }
        for resolved in components {
            try copyScaffold(resolved, to: repository, skipping: Set(conflicts.keys), result: &result, report: &report)
        }
        for resolved in components {
            try scaffoldValues(
                of: resolved, in: repository, skipping: Set(conflicts.keys).union(result.copiedFiles), fixing: true,
                result: &result, report: &report
            )
        }
        for index in components.indices {
            // A step runs in the component's directory, which the scaffold
            // makes unless an input that it needs is missing.
            try FileManager.default.createDirectory(
                at: components[index].component.root(in: repository), withIntermediateDirectories: true
            )
            let environment = localSecrets(of: components[index])
            var done: Set<String> = []
            // A fix can make what an input is inferred from, such as the
            // reference ID of the project it made. After each fixed step the
            // missing inputs are inferred again, so the later steps, the
            // secrets and the record have them in this run.
            while let step = components[index].steps.first(where: { !done.contains($0.id) }) {
                done.insert(step.id)
                let fixed = result.fixedSteps.count
                run(step, of: components[index], in: repository, environment: environment, fixing: true, result: &result, report: &report)
                guard result.fixedSteps.count > fixed, !components[index].missing.isEmpty else { continue }
                let found = reinfer(&components[index], in: repository)
                guard !found.isEmpty else { continue }
                let name = components[index].component.name
                report.missingInputs.removeAll { $0.component == name && found.contains($0.name) }
                try writeRecord()
            }
        }
        secrets(components, in: repository, setting: options.setSecret, result: &result, report: &report)

        let readme = (try? String(contentsOf: repository.appending(path: "README.md"), encoding: .utf8))
            ?? "# \(repository.lastPathComponent)\n"
        let section = Markdown.readmeSection(components, links: options.links)
        var text = MarkedSection.readme.replace(in: readme, with: section)
        for resolved in components {
            guard let blurb = Markdown.blurb(resolved) else { continue }
            text = MarkedSection.component(resolved.component.name).replace(in: text, with: blurb, before: MarkedSection.readme.begin)
        }
        try write(text, to: "README.md", in: repository, result: &result)

        for resolved in components {
            let source = resolved.component.directory.appending(path: "CLAUDE.md")
            if let text = try? String(contentsOf: source, encoding: .utf8) {
                try write(text, to: Self.vendoredClaudePath(resolved.component.name), in: repository, result: &result)
            }
        }
        let claude = (try? String(contentsOf: repository.appending(path: "CLAUDE.md"), encoding: .utf8)) ?? ""
        try write(
            MarkedSection.claude.replace(in: claude, with: Markdown.claudeSection(components)),
            to: "CLAUDE.md", in: repository, result: &result
        )

        await finish(&report, components, in: repository)
        result.report = report
        return result
    }

    /// What `repository` still needs, without changing anything: the values
    /// that its copies of scaffold files are missing, the steps' checks,
    /// missing secrets by name, secrets due for a new value,
    /// certificates near their expiry, components behind the newest alias,
    /// templates behind the release their alias points at, and README links
    /// that no longer resolve. `answers` win over the recorded
    /// and inferred input values for this run only, as the `--private` flag.
    public func check(repository: URL, answers: [String: [String: String]] = [:]) async throws -> Report {
        let repository = repository.standardizedFileURL
        let resolution = try resolve(repository: repository, answers: answers)
        var report = Report()
        start(&report, resolution)
        if resolution.components.isEmpty && !resolution.recorded {
            report.errors.append("No component matches this repository.")
            return report
        }
        var ignored = BootstrapResult()
        let conflicts = Set(scaffoldConflicts(resolution.components).keys)
        for resolved in resolution.components {
            try scaffoldValues(of: resolved, in: repository, skipping: conflicts, fixing: false, result: &ignored, report: &report)
        }
        for resolved in resolution.components {
            let environment = localSecrets(of: resolved)
            for step in resolved.steps {
                run(step, of: resolved, in: repository, environment: environment, fixing: false, result: &ignored, report: &report)
            }
        }
        secrets(resolution.components, in: repository, setting: nil, result: &ignored, report: &report)
        await finish(&report, resolution.components, in: repository)
        return report
    }

    // MARK: - Steps of a run

    private func start(_ report: inout Report, _ resolution: Resolution) {
        let newest = Version.newest(of: templates.tags)
        report.components = resolution.components.map {
            ComponentStatus(name: $0.component.name, tag: $0.tag, newestTag: newest)
        }
        report.newComponents = resolution.newComponents
        report.unknownComponents = resolution.unknownComponents
        // An input that a step makes is not missing: the step makes it, or
        // reports why it could not.
        report.missingInputs = resolution.components.flatMap { resolved in
            resolved.missing.filter { $0.madeBy == nil }.map {
                MissingInput(component: resolved.component.name, name: $0.name, description: $0.description, example: $0.example)
            }
        }
    }

    /// The reports every run ends with: certificates near their expiry, old
    /// tags and broken links.
    private func finish(_ report: inout Report, _ components: [ResolvedComponent], in repository: URL) async {
        for resolved in components {
            for certificates in resolved.component.manifest.certificates {
                expiries(of: certificates, of: resolved, in: repository, report: &report)
            }
        }
        if let newest = Version.newest(of: templates.tags) {
            for resolved in components where Version.isBehind(resolved.tag, newest) {
                report.oldTags.append(OldTag(component: resolved.component.name, tag: resolved.tag, newest: newest))
            }
        }
        report.behindReleases = behindReleases(components, in: repository)
        report.brokenLinks = await brokenLinks(in: repository)
    }

    /// The components whose templates are behind the release their tag
    /// points at: the recorded release is older, or a file that the project
    /// downloads or copies at the tag differs from the file there. Nothing is
    /// compared when the checkout's tags were not read.
    private func behindReleases(_ components: [ResolvedComponent], in repository: URL) -> [BehindRelease] {
        guard let releases = templates.releases else { return [] }
        return components.compactMap { resolved in
            let name = resolved.component.name
            let tag = resolved.tag
            let recorded = resolved.release ?? (Version.isAlias(tag) ? releases.first(of: tag) : tag)
            guard let current = releases.release(at: tag) else {
                let problem = releases.commits[tag] == nil
                    ? "The templatr checkout has no tag \(tag), so its files were not compared."
                    : "No release in the templatr checkout is at \(tag), so its files were not compared."
                return BehindRelease(component: name, tag: tag, recorded: recorded, current: nil, files: [], problem: problem)
            }
            let files = changedTemplates(of: resolved.component, at: tag, in: repository)
            let behind = recorded.map { Version.isOlder($0, current) } ?? false
            guard behind || !files.isEmpty else { return nil }
            return BehindRelease(component: name, tag: tag, recorded: recorded, current: current, files: files)
        }
    }

    /// The files of `component` that the project has downloaded or copied,
    /// by path in the project, whose contents differ from the files at `tag`
    /// or that `tag` no longer has: its Makefile fragment,
    /// `.templatr/make/<name>.mk`, from `make/<name>.mk`; the scripts and
    /// templates that the fragment downloads next to it, in
    /// `.templatr/make/<name>/`, from a directory of the component, such as
    /// `bin/` or `cloudformation/`; and its CLAUDE.md copy. A file that the
    /// project does not have is not compared: it is downloaded on first use.
    private func changedTemplates(of component: Component, at tag: String, in repository: URL) -> [String] {
        let name = component.name
        let manager = FileManager.default
        var pairs: [(path: String, source: String?)] = []
        let fragment = ".templatr/make/\(name).mk"
        if manager.fileExists(atPath: repository.appending(path: fragment).path) {
            pairs.append((fragment, "make/\(name).mk"))
        }
        let downloads = ".templatr/make/\(name)"
        let downloaded = ((try? manager.contentsOfDirectory(atPath: repository.appending(path: downloads).path)) ?? [])
            .filter { file in
                var isDirectory: ObjCBool = false
                let path = repository.appending(path: "\(downloads)/\(file)").path
                return !file.hasPrefix(".") && manager.fileExists(atPath: path, isDirectory: &isDirectory) && !isDirectory.boolValue
            }.sorted()
        if !downloaded.isEmpty {
            // components/<name>/<directory>/<file>, outside the scaffold.
            let sources = templates.files(in: "components/\(name)/", at: tag, runner: services.runner).filter {
                let parts = $0.split(separator: "/")
                return parts.count == 4 && parts[2] != "scaffold"
            }
            for file in downloaded {
                pairs.append(("\(downloads)/\(file)", sources.first { $0.hasSuffix("/\(file)") }))
            }
        }
        let claude = Self.vendoredClaudePath(name)
        if manager.fileExists(atPath: repository.appending(path: claude).path) {
            pairs.append((claude, "components/\(name)/CLAUDE.md"))
        }
        return pairs.filter { path, source in
            guard let source, let expected = templates.contents(of: source, at: tag, runner: services.runner) else {
                return true
            }
            return (try? Data(contentsOf: repository.appending(path: path))) != expected
        }.map(\.path)
    }

    /// The scaffold paths that more than one component has, with those
    /// components' names. Neither file is copied, so that the result does not
    /// depend on the components' order.
    private func scaffoldConflicts(_ components: [ResolvedComponent]) -> [String: [String]] {
        var owners: [String: [String]] = [:]
        for resolved in components {
            for path in Validator.scaffoldPaths(in: resolved.component.scaffold) {
                owners[path, default: []].append(resolved.component.name)
            }
        }
        return owners.filter { $0.value.count > 1 }
    }

    private func copyScaffold(
        _ resolved: ResolvedComponent, to repository: URL, skipping: Set<String>,
        result: inout BootstrapResult, report: inout Report
    ) throws {
        let scaffold = resolved.component.scaffold
        let values = PlaceholderValues(inputs: resolved.values, templates: templates.root, tag: resolved.tag)
        let manager = FileManager.default
        for path in Validator.scaffoldPaths(in: scaffold) where !skipping.contains(path) {
            let target = repository.appending(path: path)
            guard !manager.fileExists(atPath: target.path) else { continue }
            let source = scaffold.appending(path: path)
            var data = try Data(contentsOf: source)
            if let text = String(data: data, encoding: .utf8) {
                let rendered = values.render(text, quoted: false)
                if !rendered.missing.isEmpty {
                    report.blockedSteps.append(BlockedStep(
                        component: resolved.component.name, id: "scaffold:\(path)",
                        description: "Copy \(path) from the scaffold.", missingInputs: rendered.missing
                    ))
                    continue
                }
                data = Data(rendered.text.utf8)
            }
            try manager.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: target)
            if let permissions = try manager.attributesOfItem(atPath: source.path)[.posixPermissions] {
                try manager.setAttributes([.posixPermissions: permissions], ofItemAtPath: target.path)
            }
            result.copiedFiles.append(path)
        }
    }

    /// Compares each of the component's scaffold files that the project has,
    /// but those in `skipping`, with the scaffold rendered with its inputs, and
    /// reports the values that the project's copy is missing. When `fixing`,
    /// it adds them, but to a file that the record's `keep` lists. A value
    /// whose lines need a missing input is a blocked step.
    private func scaffoldValues(
        of resolved: ResolvedComponent, in repository: URL, skipping: Set<String>, fixing: Bool,
        result: inout BootstrapResult, report: inout Report
    ) throws {
        let name = resolved.component.name
        let scaffold = resolved.component.scaffold
        let values = PlaceholderValues(inputs: resolved.values, templates: templates.root, tag: resolved.tag)
        for path in Validator.scaffoldPaths(in: scaffold) where !skipping.contains(path) {
            guard let kind = ScaffoldFileKind(path: path) else { continue }
            let target = repository.appending(path: path)
            guard let project = try? String(contentsOf: target, encoding: .utf8),
                  let source = try? String(contentsOf: scaffold.appending(path: path), encoding: .utf8)
            else { continue }
            let comparison = ScaffoldComparison(kind: kind, scaffold: values.render(source, quoted: false).text)
            let gaps: [ScaffoldGap]
            do {
                gaps = try comparison.gaps(in: project)
            } catch {
                report.errors.append("Could not compare \(path) with \(name)'s scaffold: \(error)")
                continue
            }
            let kept = resolved.keep.contains(path)
            var text = project
            for gap in gaps {
                // The scaffold's text is rendered: what is left is a
                // placeholder whose input has no value.
                let unfilled = values.render(gap.lines.joined(separator: "\n"), quoted: false).missing
                guard unfilled.isEmpty else {
                    report.blockedSteps.append(BlockedStep(
                        component: name, id: "scaffold:\(path):\(gap.name)",
                        description: "Add \(gap.name) to \(path) from the scaffold.",
                        missingInputs: Array(Set(unfilled.map { $0.replacingOccurrences(of: "inputs.", with: "") })).sorted()
                    ))
                    continue
                }
                if fixing && !kept {
                    do {
                        text = try comparison.adding(gap, to: text)
                        result.addedValues.append("\(path): \(gap.name)")
                        continue
                    } catch {
                        report.errors.append("Could not add \(gap.name) to \(path): \(error)")
                    }
                }
                report.missingScaffoldValues.append(MissingScaffoldValue(
                    component: name, file: path, kind: gap.kind, name: gap.name, text: gap.text, kept: kept
                ))
            }
            if text != project {
                // Written in place, so that the file keeps its permissions.
                try Data(text.utf8).write(to: target)
            }
        }
    }

    /// The values of the component's local secrets that are in the Keychain,
    /// by name, for its step and certificate commands, such as the App Store
    /// Connect API key that apple-app's App Store Connect checks read. A secret
    /// that this process's environment already has, as from `.envrc`, is not
    /// read. The values stay in memory, and go only to the commands'
    /// environment.
    private func localSecrets(of resolved: ResolvedComponent) -> [String: String] {
        guard !resolved.steps.isEmpty || !resolved.component.manifest.certificates.isEmpty else { return [:] }
        let values = PlaceholderValues(inputs: resolved.values, templates: templates.root, tag: resolved.tag)
        let inherited = ProcessInfo.processInfo.environment
        var environment: [String: String] = [:]
        for declared in resolved.secrets where declared.scope == .local && inherited[declared.name] == nil {
            let (secret, unfilled) = declared.filled(values)
            guard unfilled.isEmpty, let item = secret.keychainItem,
                  let value = try? services.keychain.read(item)
            else { continue }
            environment[secret.name] = value
        }
        return environment
    }

    private func run(
        _ step: Step, of resolved: ResolvedComponent, in repository: URL, environment: [String: String], fixing: Bool,
        result: inout BootstrapResult, report: inout Report
    ) {
        let name = resolved.component.name
        let values = PlaceholderValues(inputs: resolved.values, templates: templates.root, tag: resolved.tag)
        let check = values.render(step.check, quoted: true)
        var fixCommand: (text: String, missing: [String])?
        if case .command(let command) = step.fix {
            fixCommand = values.render(command, quoted: true)
        }
        let missing = check.missing + (fixing ? fixCommand?.missing ?? [] : [])
        guard missing.isEmpty else {
            report.blockedSteps.append(BlockedStep(
                component: name, id: step.id, description: step.description,
                missingInputs: Array(Set(missing.map { $0.replacingOccurrences(of: "inputs.", with: "") })).sorted()
            ))
            return
        }
        let directory = resolved.component.root(in: repository)
        let checked = shell(check.text, in: directory, environment: environment)
        if checked.succeeded { return }

        switch step.fix {
        case .human(let human):
            report.humanSteps.append(HumanStep(
                component: name, id: step.id, description: step.description,
                text: values.render(human.text, quoted: false).text, twoFactor: human.twoFactor,
                manifest: resolved.component.manifestLink(tag: resolved.tag), guide: resolved.component.guide
            ))
        case .command:
            var output = checked.transcript
            if fixing, let fixCommand {
                // A fix may write lines for the owner, such as the ID of what
                // it made, to the file in TEMPLATR_NOTES. Its other output is
                // not shown when it works.
                let notesFile = FileManager.default.temporaryDirectory.appending(path: "templatr-notes-\(UUID().uuidString)")
                defer { try? FileManager.default.removeItem(at: notesFile) }
                let fixed = shell(
                    fixCommand.text, in: directory,
                    environment: environment.merging(["TEMPLATR_NOTES": notesFile.path]) { $1 }
                )
                let notes = ((try? String(contentsOf: notesFile, encoding: .utf8)) ?? "")
                    .split(separator: "\n").map(String.init).filter { !$0.isEmpty }
                let rechecked = shell(check.text, in: directory, environment: environment)
                if rechecked.succeeded {
                    result.fixedSteps.append("\(name)/\(step.id)")
                    if !notes.isEmpty { result.fixNotes["\(name)/\(step.id)"] = notes }
                    return
                }
                output = [fixed.transcript, rechecked.transcript].filter { !$0.isEmpty }.joined(separator: "\n")
            }
            report.failedSteps.append(FailedStep(component: name, id: step.id, description: step.description, output: output))
        }
    }

    private func shell(_ command: String, in repository: URL, environment: [String: String] = [:]) -> CommandResult {
        do {
            return try services.runner.shell(command, in: repository, environment: environment)
        } catch {
            return CommandResult(status: -1, output: Data(), error: Data("\(error)".utf8))
        }
    }

    /// Finds the missing secrets and, when `setting` is given and agrees, sets
    /// them from their sources. Values stay in memory: they go only to the
    /// Keychain and to `gh secret set`.
    private func secrets(
        _ components: [ResolvedComponent], in repository: URL, setting: (@Sendable (Secret) -> Bool)?,
        result: inout BootstrapResult, report: inout Report
    ) {
        var github: [String: Date]?
        let needsGitHub = components.contains { $0.secrets.contains { $0.scope != .local } }
        if needsGitHub {
            do {
                github = try services.secrets.list(repository: repository)
            } catch {
                report.errors.append("Could not list the repository's secrets: \(error)")
            }
        }

        var seen: Set<String> = []
        for resolved in components {
            let name = resolved.component.name
            let values = PlaceholderValues(inputs: resolved.values, templates: templates.root, tag: resolved.tag)
            for declared in resolved.secrets where seen.insert(declared.name).inserted {
                // A source with a placeholder that has no value is not read:
                // the input is reported as missing.
                let (secret, unfilled) = declared.filled(values)
                let missing = MissingSecret(component: name, name: secret.name, scope: secret.scope.rawValue, source: secret.source.rawValue)
                let human = secret.human.map {
                    HumanStep(
                        component: name, id: "secret:\(secret.name)", description: "Get the secret \(secret.name).",
                        text: values.render($0.text, quoted: false).text, twoFactor: $0.twoFactor,
                        manifest: resolved.component.manifestLink(tag: resolved.tag), guide: resolved.component.guide
                    )
                }

                if secret.scope == .local {
                    let item = unfilled.isEmpty ? (try? secret.keychainItem.map { try services.keychain.lookup($0) }) ?? nil : nil
                    if let item {
                        expiry(of: secret, in: name, lastSet: item.modified, report: &report)
                    } else {
                        report.missingSecrets.append(missing)
                        human.map { report.humanSteps.append($0) }
                    }
                    continue
                }

                guard let github else { continue }
                if let updated = github[secret.name] {
                    expiry(of: secret, in: name, lastSet: updated, report: &report)
                    continue
                }
                if unfilled.isEmpty, let setting, setting(secret) {
                    do {
                        let (value, generated) = try value(of: secret)
                        if let value {
                            try services.secrets.set(secret.name, value: value, repository: repository)
                            result.secretsSet.append(secret.name)
                            if generated {
                                result.secretsGenerated.append(secret.name)
                                human.map { report.humanSteps.append($0) }
                            }
                            continue
                        }
                    } catch {
                        report.errors.append("Could not set the secret \(secret.name): \(error)")
                    }
                }
                report.missingSecrets.append(missing)
                human.map { report.humanSteps.append($0) }
            }
        }
    }

    /// The secret's value from its source, and whether it was generated now.
    private func value(of secret: Secret) throws -> (String?, Bool) {
        switch secret.source {
        case .keychain(let item):
            return (try services.keychain.read(item), false)
        case .onePassword(let reference):
            return (try services.passwordManager.read(reference: reference), false)
        case .generate(let kind):
            let item = secret.keychainItem!
            if let value = try services.keychain.read(item) {
                return (value, false)
            }
            let (value, publicHalf) = try Generator.generate(kind, comment: item, runner: services.runner)
            try services.keychain.store(item, value: value)
            if let publicHalf {
                try services.keychain.store(item + ".pub", value: publicHalf)
            }
            return (value, true)
        }
    }

    private func expiry(of secret: Secret, in component: String, lastSet: Date?, report: inout Report) {
        guard let period = secret.rotateEvery, let lastSet,
              let due = period.date(after: lastSet)
        else { return }
        if due <= warningDate {
            report.expiries.append(Expiry(
                component: component, secret: secret.name, rotateEvery: period.rawValue, lastSet: lastSet, due: due
            ))
        }
    }

    /// Expiries on or before this date are reported: 30 days from now.
    private var warningDate: Date {
        Calendar(identifier: .gregorian).date(byAdding: .day, value: 30, to: services.now())!
    }

    /// Runs the `list` command of a manifest's `certificates`, and reports
    /// those that expire by the warning date. A command that fails, or prints
    /// a line it should not, is an error: the certificates were not checked.
    private func expiries(
        of certificates: Certificate, of resolved: ResolvedComponent, in repository: URL, report: inout Report
    ) {
        let name = resolved.component.name
        let values = PlaceholderValues(inputs: resolved.values, templates: templates.root, tag: resolved.tag)
        let list = values.render(certificates.list, quoted: true)
        guard list.missing.isEmpty else {
            report.blockedSteps.append(BlockedStep(
                component: name, id: "certificates:\(certificates.id)", description: certificates.description,
                missingInputs: Array(Set(list.missing.map { $0.replacingOccurrences(of: "inputs.", with: "") })).sorted()
            ))
            return
        }
        let listed = shell(list.text, in: resolved.component.root(in: repository), environment: localSecrets(of: resolved))
        guard listed.succeeded else {
            report.errors.append("Could not list \(name)/\(certificates.id): \(listed.transcript)")
            return
        }
        let text = values.render(certificates.renew.text, quoted: false).text
        let warning = warningDate
        for line in listed.text.split(whereSeparator: \.isNewline) where !line.allSatisfy(\.isWhitespace) {
            guard let (expires, certificate) = Self.certificate(in: line) else {
                report.errors.append("\(name)/\(certificates.id) printed a line that is not <ISO 8601 date>\t<name>: \(line)")
                continue
            }
            if expires <= warning {
                report.certificateExpiries.append(CertificateExpiry(
                    component: name, id: certificates.id, name: certificate, expires: expires,
                    text: text, twoFactor: certificates.renew.twoFactor
                ))
            }
        }
    }

    /// The expiry and name in a line of a `list` command's output.
    static func certificate(in line: Substring) -> (Date, String)? {
        let parts = line.split(separator: "\t", maxSplits: 1)
        guard parts.count == 2 else { return nil }
        let name = parts[1].trimmingCharacters(in: .whitespaces)
        let date = parts[0].trimmingCharacters(in: .whitespaces)
        let formatter = ISO8601DateFormatter()
        var expires = formatter.date(from: date)
        if expires == nil {
            formatter.formatOptions.insert(.withFractionalSeconds)
            expires = formatter.date(from: date)
        }
        guard let expires, !name.isEmpty else { return nil }
        return (expires, name)
    }

    /// The links in README.md that do not resolve: relative paths that do not
    /// exist, and web links the link checker cannot open.
    private func brokenLinks(in repository: URL) async -> [BrokenLink] {
        guard let text = try? String(contentsOf: repository.appending(path: "README.md"), encoding: .utf8) else {
            return []
        }
        var web: [URL] = []
        var broken: [String] = []
        for link in Markdown.links(in: text) where !link.hasPrefix("#") && !link.hasPrefix("mailto:") {
            if link.hasPrefix("http://") || link.hasPrefix("https://") {
                if let url = URL(string: link) { web.append(url) } else { broken.append(link) }
                continue
            }
            let path = String(link.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)[0])
            let decoded = path.removingPercentEncoding ?? path
            if !FileManager.default.fileExists(atPath: repository.appending(path: decoded).path) {
                broken.append(link)
            }
        }
        let checker = services.links
        let unresolved = await withTaskGroup(of: String?.self) { group in
            for url in Set(web) {
                group.addTask { await checker.resolves(url) ? nil : url.absoluteString }
            }
            var unresolved: [String] = []
            for await link in group {
                if let link { unresolved.append(link) }
            }
            return unresolved
        }
        return (broken + unresolved.sorted()).map { BrokenLink(file: "README.md", link: $0) }
    }

    /// Writes `text` to `path` when it differs, and notes the change.
    private func write(_ text: String, to path: String, in repository: URL, result: inout BootstrapResult) throws {
        let url = repository.appending(path: path)
        if (try? String(contentsOf: url, encoding: .utf8)) == text { return }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
        if !result.changedFiles.contains(path) { result.changedFiles.append(path) }
    }
}

/// Which components a repository uses, and their inputs.
public struct Resolution: Sendable {
    /// Whether the repository has a `.templatr.toml`, so this is not its first
    /// run.
    public var recorded: Bool
    public var components: [ResolvedComponent]
    /// Detected, but not in the record.
    public var newComponents: [String]
    /// In the record, but not in the templatr checkout.
    public var unknownComponents: [String]
}

/// A component that a repository uses, and its inputs.
public struct ResolvedComponent: Sendable {
    public var component: Component
    /// The tag the component is pinned to.
    public var tag: String
    /// Every input with a value: given, recorded, inferred or default.
    public var values: [String: String]
    /// The values found in the repository on this run, which the CLI shows to
    /// confirm on a first run.
    public var inferred: [String: String]
    /// Inputs with no value, to ask for.
    public var missing: [Input]
    /// The full release that the record says the project last took, such as
    /// `v1.1.0`; `bootstrap` sets it to the release the tag points at now.
    public var release: String? = nil
    /// The scaffold files that the record's `keep` lists, which the project
    /// keeps as they are.
    public var keep: Set<String> = []

    /// The component's steps whose `when` holds for its inputs.
    public var steps: [Step] {
        component.manifest.steps.filter { $0.when?.holds(for: values) ?? true }
    }

    /// The component's secrets whose `when` holds for its inputs.
    public var secrets: [Secret] {
        component.manifest.secrets.filter { $0.when?.holds(for: values) ?? true }
    }
}

public struct BootstrapOptions: Sendable {
    /// Input values by component and input name. They win over recorded and
    /// inferred values, and are recorded.
    public var answers: [String: [String: String]]
    /// Links for the README section that templatr does not know, such as the
    /// project's Linear team and spec document.
    public var links: [Link]
    /// Whether to set a secret that is missing from GitHub. Called before its
    /// value is read.
    public var setSecret: @Sendable (Secret) -> Bool
    /// Components to use whether or not they are detected, as `--with` names
    /// them. They are recorded with the others.
    public var components: [String]

    public init(
        answers: [String: [String: String]], links: [Link], setSecret: @escaping @Sendable (Secret) -> Bool,
        components: [String] = []
    ) {
        self.answers = answers
        self.links = links
        self.setSecret = setSecret
        self.components = components
    }
}

/// What `bootstrap` did, and its report of what is left.
public struct BootstrapResult: Sendable {
    public var report = Report()
    /// Scaffold files copied into the repository.
    public var copiedFiles: [String] = []
    /// Files written or updated: the record, README.md, CLAUDE.md and the
    /// components' CLAUDE.md copies.
    public var changedFiles: [String] = []
    /// Values added to the project's copies of scaffold files, as
    /// `<file>: <name>`, such as `apple/component.mk: APPLE_APP_LOG_DIR`.
    public var addedValues: [String] = []
    /// Steps whose fix made their check pass, as `<component>/<id>`.
    public var fixedSteps: [String] = []
    /// The lines that fixed steps' fixes wrote to the file in TEMPLATR_NOTES
    /// for the owner, such as the ID of a project that a fix made, by
    /// `<component>/<id>`.
    public var fixNotes: [String: [String]] = [:]
    /// GitHub secrets set, by name.
    public var secretsSet: [String] = []
    /// Secrets generated and stored in the Keychain, by name.
    public var secretsGenerated: [String] = []

    public init() {}
}

/// The programs and services a run uses.
public struct Services: Sendable {
    public var runner: any CommandRunner
    public var buildSettings: any BuildSettingsProvider
    public var keychain: any Keychain
    public var passwordManager: any PasswordManager
    public var secrets: any SecretStore
    public var links: any LinkChecker
    public var now: @Sendable () -> Date

    public init(
        runner: any CommandRunner, buildSettings: any BuildSettingsProvider, keychain: any Keychain,
        passwordManager: any PasswordManager, secrets: any SecretStore, links: any LinkChecker,
        now: @escaping @Sendable () -> Date
    ) {
        self.runner = runner
        self.buildSettings = buildSettings
        self.keychain = keychain
        self.passwordManager = passwordManager
        self.secrets = secrets
        self.links = links
        self.now = now
    }

    /// `xcodebuild`, `security`, `op` and `gh`, and web requests for links.
    public static func system() -> Services {
        system(environment: [:])
    }

    /// The same, with `environment` added to the environment of every command,
    /// the steps' included: superlinear's daemon, which has no `.envrc`, gives
    /// each workspace's `LINEAR_API_KEY` this way.
    public static func system(environment: [String: String]) -> Services {
        let runner = ProcessRunner(environment: environment)
        return Services(
            runner: runner, buildSettings: XcodeBuildSettings(runner: runner), keychain: SystemKeychain(runner: runner),
            passwordManager: OnePasswordCLI(runner: runner), secrets: GitHubCLI(runner: runner), links: HTTPLinkChecker(),
            now: { Date() }
        )
    }
}

/// Whether a web link still opens.
public protocol LinkChecker: Sendable {
    func resolves(_ url: URL) async -> Bool
}

/// Requests each link: a status below 400 resolves.
public struct HTTPLinkChecker: LinkChecker {
    public init() {}

    public func resolves(_ url: URL) async -> Bool {
        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        components?.fragment = nil
        guard let target = components?.url else { return false }
        for method in ["HEAD", "GET"] {
            var request = URLRequest(url: target, timeoutInterval: 20)
            request.httpMethod = method
            let status: Int? = await withCheckedContinuation { continuation in
                URLSession.shared.dataTask(with: request) { _, response, _ in
                    continuation.resume(returning: (response as? HTTPURLResponse)?.statusCode)
                }.resume()
            }
            guard let status else { return false }
            if status < 400 { return true }
            // Some servers refuse HEAD; ask again with GET.
            if status != 405 && status != 403 { return false }
        }
        return false
    }
}

/// Every link resolves, for runs without the network.
public struct OfflineLinkChecker: LinkChecker {
    public init() {}

    public func resolves(_ url: URL) async -> Bool { true }
}

extension RotationPeriod {
    /// When a value set at `date` is due for a new one.
    func date(after date: Date) -> Date? {
        let component: Calendar.Component = switch unit {
        case .days: .day
        case .weeks: .weekOfYear
        case .months: .month
        case .years: .year
        }
        return Calendar(identifier: .gregorian).date(byAdding: component, value: count, to: date)
    }
}
