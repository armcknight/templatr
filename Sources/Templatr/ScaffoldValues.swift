import Foundation
import Yams

/// The scaffold files whose values templatr keeps in step with a later
/// release: a file is copied only when the project does not have it, so a
/// value that a release adds to the scaffold reaches a project only this way.
/// The files have placeholders filled with the project's values, and projects
/// change values, so they are compared by their structure, not their text.
enum ScaffoldFileKind: Equatable {
    /// A workflow in `.github/workflows/`, compared by its YAML keys.
    case workflow
    /// A `component.mk`, compared by the variables it assigns.
    case makefile
    /// A Fastfile, compared by the `ENV["NAME"] ||= …` it assigns.
    case fastfile
    /// A `.gitignore`, compared by its patterns.
    case gitignore

    /// The kind of the scaffold file at `path`, or `nil` for a file that is not
    /// compared: the READMEs' marked sections are written by `bootstrap`, and
    /// other files are the project's after they are copied.
    init?(path: String) {
        let name = (path as NSString).lastPathComponent
        if path.hasPrefix(".github/workflows/") && (name.hasSuffix(".yml") || name.hasSuffix(".yaml")) {
            self = .workflow
        } else if name == "component.mk" {
            self = .makefile
        } else if name == "Fastfile" {
            self = .fastfile
        } else if name == ".gitignore" {
            self = .gitignore
        } else {
            return nil
        }
    }
}

/// A value that a scaffold file has and the project's copy of it does not.
struct ScaffoldGap: Equatable {
    /// `key`, `variable` or `pattern`, as `MissingScaffoldValue.kind`.
    var kind: String
    /// The key's path, such as `jobs.ci.with.ui-screenshots-scheme`, the
    /// variable's name, or the pattern.
    var name: String
    /// The scaffold's lines for the value, without the comments above them.
    var text: String
    /// The scaffold's lines to add, with the comments directly above them.
    var lines: [String]
    /// Whether a blank line comes before the lines in the scaffold.
    var separated: Bool
    /// The key's path in a YAML file, and the indentation of its key line in
    /// the scaffold.
    var path: [String] = []
    var indent: Int = 0
    /// The variables that the scaffold assigns before this one, the nearest
    /// first.
    var after: [String] = []
}

/// Compares a project's copy of a scaffold file with the scaffold, rendered
/// with the project's inputs, and adds what the project's copy is missing.
/// A value that the project has with another value is its choice, and one
/// that only the project has is its addition: neither is a gap.
struct ScaffoldComparison {
    let kind: ScaffoldFileKind
    /// The scaffold's text, rendered with the project's inputs.
    let scaffold: String

    /// The values that the scaffold has and `project` does not, in the
    /// scaffold's order.
    func gaps(in project: String) throws -> [ScaffoldGap] {
        switch kind {
        case .workflow: try yamlGaps(in: project)
        case .makefile, .fastfile: assignmentGaps(in: project)
        case .gitignore: patternGaps(in: project)
        }
    }

    /// `project` with `gap` added.
    /// - Throws: `TemplatrError` when the gap cannot be added without changing
    ///   the rest of the file.
    func adding(_ gap: ScaffoldGap, to project: String) throws -> String {
        switch kind {
        case .workflow: try addingKey(gap, to: project)
        case .makefile, .fastfile: addingAssignment(gap, to: project)
        case .gitignore: addingPattern(gap, to: project)
        }
    }

    // MARK: - YAML

    private func yamlGaps(in project: String) throws -> [ScaffoldGap] {
        let scaffoldNode = try Self.compose(scaffold, "the scaffold's copy")
        guard let scaffoldNode, let projectNode = try Self.compose(project, "the project's copy") else { return [] }
        let lines = Self.lines(scaffold)
        var gaps: [ScaffoldGap] = []
        func walk(_ scaffold: Node, _ project: Node, _ path: [String]) throws {
            // A key whose value is not a mapping in both files is compared no
            // further: its value is the project's.
            guard case .mapping(let scaffoldMapping) = scaffold, case .mapping(let projectMapping) = project else { return }
            for (key, value) in scaffoldMapping {
                guard case .scalar(let scalar) = key else { continue }
                if let projectValue = Self.value(of: scalar.string, in: projectMapping) {
                    try walk(value, projectValue, path + [scalar.string])
                    continue
                }
                guard let mark = scalar.mark else {
                    throw TemplatrError("the scaffold's key \((path + [scalar.string]).joined(separator: ".")) has no position")
                }
                gaps.append(Self.keyGap(path: path + [scalar.string], line: mark.line - 1, indent: mark.column - 1, in: lines))
            }
        }
        try walk(scaffoldNode, projectNode, [])
        return gaps
    }

    /// The gap for the key at `line`: its line, the comments directly above it
    /// at its indentation, and the lines of its value.
    private static func keyGap(path: [String], line: Int, indent: Int, in lines: [String]) -> ScaffoldGap {
        var start = line
        while start > 0, isComment(lines[start - 1]), Self.indent(of: lines[start - 1]) == indent {
            start -= 1
        }
        let last = lastLine(ofBlockAt: line, indent: indent, in: lines)
        return ScaffoldGap(
            kind: "key", name: path.joined(separator: "."), text: lines[line...last].joined(separator: "\n"),
            lines: Array(lines[start...last]), separated: start > 0 && isBlank(lines[start - 1]),
            path: path, indent: indent
        )
    }

    /// The last line of the value of the key at `line`, whose indentation is
    /// `indent`: the lines after it that are indented more, or are a sequence's
    /// items at the same indentation, without the blank lines and comments at
    /// their end, which are the next key's.
    private static func lastLine(ofBlockAt line: Int, indent: Int, in lines: [String]) -> Int {
        var end = line + 1
        while end < lines.count {
            let text = lines[end].trimmingCharacters(in: .whitespaces)
            if text.isEmpty || text.hasPrefix("#") {
                end += 1
                continue
            }
            if text == "---" || text == "..." || text.hasPrefix("--- ") { break }
            let lineIndent = Self.indent(of: lines[end])
            guard lineIndent > indent || (lineIndent == indent && text.hasPrefix("-")) else { break }
            end += 1
        }
        var last = end - 1
        while last > line, isBlank(lines[last]) || isComment(lines[last]) {
            last -= 1
        }
        return last
    }

    private func addingKey(_ gap: ScaffoldGap, to project: String) throws -> String {
        guard let before = try Self.compose(project, "the project's copy"),
              let scaffoldNode = try Self.compose(scaffold, "the scaffold's copy"),
              let added = Self.node(at: gap.path, in: scaffoldNode)
        else { throw TemplatrError("\(gap.name) is not in the scaffold") }
        let (body, trailingNewline) = Self.body(project)
        // Yams does not keep a mapping's style: a flow mapping starts with `{`.
        guard let parentNode = Self.node(at: Array(gap.path.dropLast()), in: before),
              case .mapping(let parent) = parentNode, let start = parent.mark, !Self.startsFlow(start, in: body),
              let first = parent.first?.key.mark, let lastKey = parent.reversed().first?.key.mark
        else {
            let parent = gap.path.dropLast().joined(separator: ".")
            throw TemplatrError("\(parent.isEmpty ? "the file" : parent) is not a block mapping")
        }

        let indent = first.column - 1
        let last = Self.lastLine(ofBlockAt: lastKey.line - 1, indent: indent, in: body)
        let shift = indent - gap.indent
        var inserted = gap.lines.map { line -> String in
            guard !Self.isBlank(line) else { return "" }
            let text = line.drop { $0 == " " }
            return String(repeating: " ", count: max(0, Self.indent(of: line) + shift)) + text
        }
        if gap.separated && !Self.isBlank(body[last]) { inserted.insert("", at: 0) }
        var lines = body
        lines.insert(contentsOf: inserted, at: last + 1)
        let text = lines.joined(separator: "\n") + (trailingNewline ? "\n" : "")

        // The file must read as it did, with only the key added.
        guard let after = try? Self.compose(text, "the new copy"),
              Self.canonical(after, removing: gap.path) == Self.canonical(before, removing: nil),
              let value = Self.node(at: gap.path, in: after),
              Self.canonical(value, removing: nil) == Self.canonical(added, removing: nil)
        else { throw TemplatrError("adding \(gap.name) would change the rest of the file") }
        return text
    }

    /// Whether the node at `mark` in `lines` is a flow collection.
    private static func startsFlow(_ mark: Mark, in lines: [String]) -> Bool {
        guard lines.indices.contains(mark.line - 1) else { return false }
        let line = lines[mark.line - 1].unicodeScalars
        guard let index = line.index(line.startIndex, offsetBy: mark.column - 1, limitedBy: line.endIndex),
              index < line.endIndex
        else { return false }
        return line[index] == "{" || line[index] == "["
    }

    private static func compose(_ text: String, _ label: String) throws -> Node? {
        do {
            return try Yams.compose(yaml: text)
        } catch {
            throw TemplatrError("\(label) is not YAML: \(error)")
        }
    }

    private static func value(of key: String, in mapping: Node.Mapping) -> Node? {
        mapping.first { pair in
            if case .scalar(let scalar) = pair.key { return scalar.string == key }
            return false
        }?.value
    }

    private static func node(at path: [String], in node: Node) -> Node? {
        var node = node
        for key in path {
            guard case .mapping(let mapping) = node, let value = value(of: key, in: mapping) else { return nil }
            node = value
        }
        return node
    }

    /// The node's contents, the same for the same contents whatever their
    /// layout and order, without the key at `removing`.
    private static func canonical(_ node: Node, removing path: [String]?) -> String {
        switch node {
        case .scalar(let scalar):
            return (scalar.style == .plain ? "p" : "q") + scalar.string.debugDescription
        case .mapping(let mapping):
            var entries: [String] = []
            for (key, value) in mapping {
                var rest: [String]?
                if let path, let first = path.first, case .scalar(let scalar) = key, scalar.string == first {
                    if path.count == 1 { continue }
                    rest = Array(path.dropFirst())
                }
                entries.append(canonical(key, removing: nil) + ":" + canonical(value, removing: rest))
            }
            return "{" + entries.sorted().joined(separator: ",") + "}"
        case .sequence(let sequence):
            return "[" + sequence.map { canonical($0, removing: nil) }.joined(separator: ",") + "]"
        case .alias(let alias):
            return "*" + alias.anchor.rawValue
        }
    }

    // MARK: - Assignments

    /// The name of the variable that `line` assigns, or `nil`.
    private func assignedName(_ line: String) -> String? {
        switch kind {
        case .makefile:
            // `+=` appends, and a recipe line starts with a tab.
            Patterns.firstGroup(#"^ *(?:override +)?([A-Za-z_][A-Za-z0-9_.-]*) *(?::{0,3}=|\?=|!=)"#, in: line)
        case .fastfile:
            Patterns.firstGroup(#"^\s*ENV\[\s*["']([^"']+)["']\s*\]\s*(?:\|\|)?=(?!=)"#, in: line)
        case .workflow, .gitignore:
            nil
        }
    }

    /// The last line of the assignment at `line`, with its continuation lines.
    private func lastLine(ofAssignmentAt line: Int, in lines: [String]) -> Int {
        var end = line
        while kind == .makefile, end + 1 < lines.count, lines[end].hasSuffix("\\") {
            end += 1
        }
        return end
    }

    private func assignmentGaps(in project: String) -> [ScaffoldGap] {
        let assigned = Set(Self.lines(project).compactMap(assignedName))
        let lines = Self.lines(scaffold)
        var seen: Set<String> = []
        var before: [String] = []
        var gaps: [ScaffoldGap] = []
        for (index, line) in lines.enumerated() {
            guard let name = assignedName(line) else { continue }
            defer { before.insert(name, at: 0) }
            guard !assigned.contains(name), seen.insert(name).inserted else { continue }
            var start = index
            while start > 0, Self.isComment(lines[start - 1]) {
                start -= 1
            }
            let end = lastLine(ofAssignmentAt: index, in: lines)
            gaps.append(ScaffoldGap(
                kind: "variable", name: name, text: lines[index...end].joined(separator: "\n"),
                lines: Array(lines[start...end]), separated: start > 0 && Self.isBlank(lines[start - 1]), after: before
            ))
        }
        return gaps
    }

    /// `project` with the gap's lines after the assignment of the variable
    /// that comes before it in the scaffold, so that the scaffold's order is
    /// kept; else after its last assignment, or at its end when it has none.
    private func addingAssignment(_ gap: ScaffoldGap, to project: String) -> String {
        var (lines, trailingNewline) = Self.body(project)
        let names = lines.map(assignedName)
        let previous = gap.after.lazy.compactMap { name in names.lastIndex(of: name) }.first
        if let last = previous ?? names.lastIndex(where: { $0 != nil }) {
            let end = lastLine(ofAssignmentAt: last, in: lines)
            lines.insert(contentsOf: (gap.separated ? [""] : []) + gap.lines, at: end + 1)
        } else {
            if let last = lines.last, !Self.isBlank(last) { lines.append("") }
            lines += gap.lines
            trailingNewline = true
        }
        return lines.joined(separator: "\n") + (trailingNewline ? "\n" : "")
    }

    // MARK: - Patterns

    private func patternGaps(in project: String) -> [ScaffoldGap] {
        let projectLines = Self.lines(project)
        let patterns = Set(projectLines.filter { !Self.isBlank($0) && !Self.isComment($0) }.map(Self.trimmed))
        let comments = Set(projectLines.filter(Self.isComment).map(Self.trimmed))
        let lines = Self.lines(scaffold)
        var gaps: [ScaffoldGap] = []
        // The comment lines at the start of the group of lines, with no blank
        // line between them, that the pattern is in.
        var groupStart = 0
        var groupHasGap = false
        for (index, line) in lines.enumerated() {
            if Self.isBlank(line) {
                groupStart = index + 1
                groupHasGap = false
                continue
            }
            let pattern = Self.trimmed(line)
            guard !Self.isComment(line), !patterns.contains(pattern), !gaps.contains(where: { $0.name == pattern }) else { continue }
            var added = [line]
            if !groupHasGap {
                let heading = lines[groupStart..<index].prefix(while: Self.isComment)
                if !heading.allSatisfy({ comments.contains(Self.trimmed($0)) }) {
                    added = heading + added
                }
            }
            // A pattern comes after a blank line when its group's comment
            // comes with it.
            gaps.append(ScaffoldGap(kind: "pattern", name: pattern, text: line, lines: added, separated: added.count > 1))
            groupHasGap = true
        }
        return gaps
    }

    /// `project` with the gap's lines at its end.
    private func addingPattern(_ gap: ScaffoldGap, to project: String) -> String {
        var (lines, _) = Self.body(project)
        if gap.separated, let last = lines.last, !Self.isBlank(last) { lines.append("") }
        lines += gap.lines
        return lines.joined(separator: "\n") + "\n"
    }

    // MARK: - Lines

    private static func lines(_ text: String) -> [String] {
        body(text).lines
    }

    /// The lines of `text`, without the empty one after a final newline, and
    /// whether it has one.
    private static func body(_ text: String) -> (lines: [String], trailingNewline: Bool) {
        guard !text.isEmpty else { return ([], false) }
        var lines = text.components(separatedBy: "\n")
        let trailingNewline = lines.last == ""
        if trailingNewline { lines.removeLast() }
        return (lines, trailingNewline)
    }

    private static func indent(of line: String) -> Int {
        line.prefix { $0 == " " }.count
    }

    private static func trimmed(_ line: String) -> String {
        line.trimmingCharacters(in: .whitespaces)
    }

    private static func isBlank(_ line: String) -> Bool {
        trimmed(line).isEmpty
    }

    private static func isComment(_ line: String) -> Bool {
        trimmed(line).hasPrefix("#")
    }
}
