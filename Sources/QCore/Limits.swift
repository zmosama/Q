import Foundation

/// How much of the Claude plan's limits is used. Claude Code tells this only to its status line command, so the user can
/// let Q stand in front of that command: it notes the figures and passes everything on to the command that was there.
public struct ClaudeLimits: Equatable, Sendable {
    public struct Window: Equatable, Sendable {
        public var used: Double, resets: Date?
        public init(used: Double, resets: Date?) { self.used = used; self.resets = resets }
        /// Nothing is used once the window has started over.
        public func now(_ d: Date = Date()) -> Double { resets.map { $0 <= d } == true ? 0 : used }
    }
    public var session: Window?, week: Window?
    public var updated = Date.distantPast
    public init() {}

    static func parse(_ d: Data) -> ClaudeLimits? {
        guard let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return nil }
        func w(_ k: String) -> Window? {
            guard let x = o[k] as? [String: Any], let u = (x["used_percentage"] as? NSNumber)?.doubleValue else { return nil }
            return Window(used: u / 100, resets: (x["resets_at"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) })
        }
        var l = ClaudeLimits()
        l.session = w("five_hour"); l.week = w("seven_day")
        return l.session == nil && l.week == nil ? nil : l
    }
}

public struct ClaudeLimitsLink: Sendable {
    public enum Failure: Error { case unreadable, unexpected }
    let settings: URL, folder: URL
    private var script: URL { folder.appendingPathComponent("claude-statusline.sh") }
    private var figures: URL { folder.appendingPathComponent("claude-limits.json") }
    private var before: URL { folder.appendingPathComponent("claude-statusline-before.txt") }

    public init(claude: URL? = nil, folder: URL? = nil) {
        let home = URL(fileURLWithPath: NSHomeDirectory())
        settings = (claude ?? ProcessInfo.processInfo.environment["Q_CLAUDE_HOME"].map { URL(fileURLWithPath: $0) } ?? home.appendingPathComponent(".claude"))
            .appendingPathComponent("settings.json").resolvingSymlinksInPath()
        self.folder = folder ?? home.appendingPathComponent("Library/Application Support/Q")
    }

    public var connected: Bool { command(try? text()) == ours }
    public func read() -> ClaudeLimits? {
        guard let d = try? Data(contentsOf: figures), var l = ClaudeLimits.parse(d) else { return nil }
        l.updated = (try? FileManager.default.attributesOfItem(atPath: figures.path)[.modificationDate] as? Date) ?? .distantPast
        return l
    }

    private var ours: String { "/bin/sh " + Self.quote(script.path) }
    static func quote(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }

    private func text() throws -> String {
        guard FileManager.default.fileExists(atPath: settings.path) else { return "{}\n" }
        guard let s = try? String(contentsOf: settings, encoding: .utf8) else { throw Failure.unreadable }
        return s
    }
    private func object(_ s: String) -> [String: Any]? { try? JSONSerialization.jsonObject(with: Data(s.utf8)) as? [String: Any] }
    private func command(_ s: String?) -> String? { (s.flatMap(object)?["statusLine"] as? [String: Any])?["command"] as? String }

    public func connect() throws {
        let old = try text()
        guard let o = object(old) else { throw Failure.unreadable }
        let was = command(old)
        if was == ours { return }
        if o["statusLine"] != nil, was == nil { throw Failure.unexpected }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let f = Self.quote(figures.path)
        let sh = """
        #!/bin/sh
        # Written by Q. Notes how much of the Claude plan is used, then runs the status line that was here before.
        input=$(cat)
        t=\(f).$$
        if printf '%s' "$input" | /usr/bin/plutil -extract rate_limits json -o "$t" - >/dev/null 2>&1; then mv -f "$t" \(f); else rm -f "$t"; fi
        \(was.map { "printf '%s' \"$input\" | /bin/sh -c " + Self.quote($0) } ?? "exit 0")

        """
        try sh.write(to: script, atomically: true, encoding: .utf8)
        try (was ?? "").write(to: before, atomically: true, encoding: .utf8)
        try change(old, from: was, to: ours)
    }

    public func disconnect() throws {
        let old = try text()
        guard command(old) == ours else { return }
        let was = (try? String(contentsOf: before, encoding: .utf8)) ?? ""
        try change(old, from: ours, to: was.isEmpty ? nil : was)
        for u in [script, before, figures] { try? FileManager.default.removeItem(at: u) }
    }

    /// Changes that one value in place: the rest of the user's file keeps its order and spacing. Nothing is written unless
    /// the result reads back as the same settings with only the status line changed.
    private func change(_ old: String, from: String?, to: String?) throws {
        var new = old
        if let from {
            guard let hit = Self.spellings(from).lazy.compactMap({ old.ranges(of: $0) }).first(where: { $0.count == 1 })?.first else { throw Failure.unexpected }
            if let to { new.replaceSubrange(hit, with: Self.json(to)) }
            else {
                // the whole entry was ours
                guard let r = old.range(of: #"\s*"statusLine"\s*:\s*\{[^{}]*\}\s*,?"#, options: .regularExpression) else { throw Failure.unexpected }
                new.removeSubrange(r)
            }
        } else if let to, let brace = old.firstIndex(of: "{") {
            let empty = object(old)?.isEmpty != false
            new.insert(contentsOf: "\n  \"statusLine\": { \"type\": \"command\", \"command\": \(Self.json(to)) }" + (empty ? "\n" : ","), at: old.index(after: brace))
        }
        guard var a = object(old), var b = object(new), command(new) == to else { throw Failure.unexpected }
        a["statusLine"] = nil; b["statusLine"] = nil
        guard NSDictionary(dictionary: a).isEqual(to: b) else { throw Failure.unexpected }
        let mode = (try? FileManager.default.attributesOfItem(atPath: settings.path))?[.posixPermissions]
        try new.write(to: settings, atomically: true, encoding: .utf8)
        if let mode { try? FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: settings.path) }
    }

    /// The ways a JSON file may spell a string.
    static func spellings(_ s: String) -> [String] { [json(s), json(s).replacingOccurrences(of: "/", with: "\\/")] }
    static func json(_ s: String) -> String {
        let e = JSONEncoder(); e.outputFormatting = .withoutEscapingSlashes
        return (try? e.encode(s)).map { String(decoding: $0, as: UTF8.self) } ?? "\"\""
    }
}
