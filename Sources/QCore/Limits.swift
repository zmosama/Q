import Foundation

/// How much of the Claude plan's limits is used, for the whole account.
public struct ClaudeLimits: Equatable, Sendable {
    public struct Window: Equatable, Sendable {
        public var used: Double, resets: Date?
        public var name = ""            // a model's own weekly limit
        public init(used: Double, resets: Date?, name: String = "") { self.used = used; self.resets = resets; self.name = name }
        /// Nothing is used once the window has started over.
        public func now(_ d: Date = Date()) -> Double { resets.map { $0 <= d } == true ? 0 : used }
    }
    /// `noPlan`: signed in, but with an account that has no plan limits (an API key, Console, Bedrock, Vertex).
    public enum Answer: Equatable, Sendable { case limits(ClaudeLimits), signedOut, noPlan, noClaudeCode, failed }
    public var session: Window?, week: Window?
    public var models: [Window] = []
    public var updated = Date()
    public init() {}

    /// A `get_usage` answer of Claude Code: percentages from 0 to 100, times in ISO 8601.
    static func parse(_ o: [String: Any]) -> Answer {
        let outer = o["response"] as? [String: Any] ?? [:]
        guard let r = outer["response"] as? [String: Any], let applies = r["rate_limits_available"] as? Bool else { return .failed }
        guard applies else { return .signedOut }
        guard let limits = r["rate_limits"] as? [String: Any] else { return .failed }
        func window(_ x: Any?) -> Window? {
            guard let x = x as? [String: Any], let u = (x["utilization"] as? NSNumber)?.doubleValue else { return nil }
            return Window(used: u / 100, resets: (x["resets_at"] as? String).flatMap(date), name: x["display_name"] as? String ?? "")
        }
        var l = ClaudeLimits()
        l.session = window(limits["five_hour"]); l.week = window(limits["seven_day"])
        l.models = (limits["model_scoped"] as? [Any] ?? []).compactMap(window)
        return l.session == nil && l.week == nil ? .failed : .limits(l)
    }

    static func date(_ s: String) -> Date? {
        let f = ISO8601DateFormatter()
        if let d = f.date(from: s) { return d }
        // the server sends six decimals, which the formatter's own option for fractions may refuse
        return f.date(from: s.replacingOccurrences(of: #"\.\d+"#, with: "", options: .regularExpression))
    }
}

/// Asks the user's own Claude Code, with its own sign-in: Q never sees a password or token. The question reaches no model,
/// so it uses nothing of the plan.
public enum ClaudeUsage {
    /// Where the question runs; ClaudeReader leaves sessions of this folder out.
    static let folder = URL(fileURLWithPath: NSHomeDirectory() + "/Library/Application Support/Q")

    private static let lock = NSLock()
    nonisolated(unsafe) private static var found: (path: String?, at: Date)?

    /// Where the `claude` command is. The usual places first; then the user's own shell is asked, once every few
    /// minutes at most, because version managers (nvm, volta, asdf) put it anywhere.
    public static var program: String? {
        let (known, ask): (String?, Bool) = lock.withLock {
            let fm = FileManager.default, home = NSHomeDirectory()
            if let f = found, let p = f.path, fm.isExecutableFile(atPath: p) { return (p, false) }
            let usual = [home + "/.local/bin/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude", home + "/.claude/local/claude",
                         home + "/.npm-global/bin/claude", home + "/.volta/bin/claude", home + "/.bun/bin/claude", home + "/.asdf/shims/claude"]
            if let p = usual.first(where: fm.isExecutableFile) { found = (p, Date()); return (p, false) }
            if let f = found, Date().timeIntervalSince(f.at) < 300 { return (nil, false) }
            found = (nil, Date())       // whoever asks while the shell is being asked gets "not found" and does not wait
            return (nil, true)
        }
        guard ask else { return known }
        let p = fromShell()             // seconds: not under the lock
        lock.withLock { found = (p, Date()) }
        return p
    }

    private static func fromShell() -> String? {
        let shell = ProcessInfo.processInfo.environment["SHELL"].flatMap { ["/bin/zsh", "/bin/bash"].contains($0) ? $0 : nil } ?? "/bin/zsh"
        // into a file, not a pipe: a job his shell's start-up files leave running would hold a pipe open for good
        let fm = FileManager.default, file = fm.temporaryDirectory.appendingPathComponent("q-shell-" + UUID().uuidString)
        guard fm.createFile(atPath: file.path, contents: nil), let out = try? FileHandle(forWritingTo: file) else { return nil }
        defer { try? out.close(); try? fm.removeItem(at: file) }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: shell)
        p.arguments = ["-lic", "command -v claude"]
        p.standardInput = FileHandle.nullDevice; p.standardOutput = out; p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        let late = DispatchWorkItem { if p.isRunning { kill(p.processIdentifier, SIGKILL) } }
        DispatchQueue.global().asyncAfter(deadline: .now() + 5, execute: late)
        p.waitUntilExit(); late.cancel()
        let text = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
        return text.split(separator: "\n").map(String.init).last { $0.hasPrefix("/") && FileManager.default.isExecutableFile(atPath: $0) }
    }

    private static func environment(_ program: String) -> [String: String] {
        var env = ProcessInfo.processInfo.environment.filter { !$0.key.hasPrefix("CLAUDE") && !$0.key.hasPrefix("ANTHROPIC") }
        // an npm install needs node, which lives beside it
        env["PATH"] = (program as NSString).deletingLastPathComponent + ":/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
        return env
    }

    /// Claude Code's own sign-in: it opens the browser and keeps the result itself. `done` says whether it worked.
    /// Ending the process cancels it.
    public static func signIn(program: String? = program, done: @escaping @Sendable (Bool) -> Void) -> Process? {
        guard let program else { return nil }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let p = Process(), input = Pipe()
        p.executableURL = URL(fileURLWithPath: program)
        p.arguments = ["auth", "login"]
        p.currentDirectoryURL = folder
        p.environment = environment(program)
        p.standardInput = input         // stays open: it also waits for a typed code
        p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        p.terminationHandler = { q in
            try? input.fileHandleForWriting.close()
            done(q.terminationReason == .exit && q.terminationStatus == 0)
        }
        guard (try? p.run()) != nil else { return nil }
        DispatchQueue.global().asyncAfter(deadline: .now() + 600) { if p.isRunning { p.terminate() } }
        return p
    }

    /// Whether Claude Code is signed in at all, by its own word; nil when it would not say.
    static func signedIn(_ program: String) -> Bool? {
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: program)
        p.arguments = ["auth", "status"]
        p.currentDirectoryURL = folder
        p.environment = environment(program)
        p.standardInput = FileHandle.nullDevice; p.standardOutput = out; p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        let late = DispatchWorkItem { if p.isRunning { kill(p.processIdentifier, SIGKILL) } }
        DispatchQueue.global().asyncAfter(deadline: .now() + 10, execute: late)
        let d = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit(); late.cancel()
        // only this one word is read: the rest of the answer names the account
        return (try? JSONSerialization.jsonObject(with: d) as? [String: Any])?["loggedIn"] as? Bool
    }

    public static func ask(program: String? = program) -> ClaudeLimits.Answer {
        let answer = question(program: program)
        // "no limits" is what a signed-out Claude Code says, and also one signed in without a plan: offering that one
        // a sign-in would replace its account
        if answer == .signedOut, let program, signedIn(program) == true { return .noPlan }
        return answer
    }

    static func question(program: String?) -> ClaudeLimits.Answer {
        guard let program else { return .noClaudeCode }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let p = Process(), input = Pipe(), output = Pipe()
        p.executableURL = URL(fileURLWithPath: program)
        // none of the user's hooks, plugins or servers are needed for this
        p.arguments = ["-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose", "--no-session-persistence",
                       "--strict-mcp-config", "--setting-sources", ""]
        p.currentDirectoryURL = folder
        p.environment = environment(program)
        p.standardInput = input; p.standardOutput = output; p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return .failed }
        _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)     // it may be gone before it is asked
        let late = DispatchWorkItem { if p.isRunning { kill(p.processIdentifier, SIGKILL) } }
        DispatchQueue.global().asyncAfter(deadline: .now() + 20, execute: late)
        defer { try? input.fileHandleForWriting.close(); p.waitUntilExit(); late.cancel() }
        try? input.fileHandleForWriting.write(contentsOf: Data(#"{"type":"control_request","request_id":"q","request":{"subtype":"get_usage","skip_behaviors":true}}"#.utf8 + [10]))
        var rest = Data()
        while case let d = output.fileHandleForReading.availableData, !d.isEmpty {
            rest += d
            while let nl = rest.firstIndex(of: 10) {
                if let o = try? JSONSerialization.jsonObject(with: rest[rest.startIndex..<nl]) as? [String: Any], o["type"] as? String == "control_response" { return ClaudeLimits.parse(o) }
                rest = Data(rest[(nl + 1)...])
            }
        }
        return .failed
    }
}

/// Q 1.1 stood in front of Claude Code's status line to learn the figures. This puts the user's own line back.
public struct OldStatusLine: Sendable {
    let settings: URL, folder: URL
    private var script: URL { folder.appendingPathComponent("claude-statusline.sh") }
    private var before: URL { folder.appendingPathComponent("claude-statusline-before.txt") }

    public init(claude: URL? = nil, folder: URL? = nil) {
        settings = (claude ?? ProcessInfo.processInfo.environment["Q_CLAUDE_HOME"].map { URL(fileURLWithPath: $0) } ?? URL(fileURLWithPath: NSHomeDirectory() + "/.claude"))
            .appendingPathComponent("settings.json").resolvingSymlinksInPath()
        self.folder = folder ?? ClaudeUsage.folder
    }

    /// Changes that one value in place: the rest of the file keeps its order and spacing. Nothing is written unless the
    /// result reads back as the same settings with only the status line changed.
    @discardableResult public func restore() -> Bool {
        let ours = "/bin/sh '" + script.path.replacingOccurrences(of: "'", with: "'\\''") + "'"
        guard let was = try? String(contentsOf: before, encoding: .utf8), let old = try? String(contentsOf: settings, encoding: .utf8) else { return false }
        // a file that does not read now (half written, a comment) may read next time: nothing is touched, nothing thrown away
        guard object(old) != nil else { return false }
        let now = command(old)
        // still ours but wrapped in something of his: it needs the script, so everything stays
        if let now, now != ours, now.contains(script.path) { return false }
        if now == ours {
            var new = old
            if was.isEmpty {
                // with the comma on one side only: the one in front when it is the last entry
                let entry = #""statusLine"\s*:\s*\{[^{}]*\}"#
                guard let r = old.range(of: #",\s*"# + entry + #"(?=\s*\})"#, options: .regularExpression)
                        ?? old.range(of: #"\s*"# + entry + #"\s*,?"#, options: .regularExpression) else { return false }
                new.removeSubrange(r)
                // JSONSerialization lets a comma before a closing brace pass; Claude Code's reader may not
                guard new.range(of: #",\s*\}\s*$"#, options: .regularExpression) == nil else { return false }
            } else {
                // the two ways a JSON file may spell a path
                guard let hit = [json(ours), json(ours).replacingOccurrences(of: "/", with: "\\/")].map({ old.ranges(of: $0) }).first(where: { $0.count == 1 })?.first else { return false }
                new.replaceSubrange(hit, with: json(was))
            }
            guard var a = object(old), var b = object(new), command(new) == (was.isEmpty ? nil : was) else { return false }
            a["statusLine"] = nil; b["statusLine"] = nil
            guard NSDictionary(dictionary: a).isEqual(to: b) else { return false }
            let mode = (try? FileManager.default.attributesOfItem(atPath: settings.path))?[.posixPermissions]
            guard (try? new.write(to: settings, atomically: true, encoding: .utf8)) != nil else { return false }
            if let mode { try? FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: settings.path) }
        }
        for u in [script, before, folder.appendingPathComponent("claude-limits.json")] { try? FileManager.default.removeItem(at: u) }
        return true
    }

    private func object(_ s: String) -> [String: Any]? { try? JSONSerialization.jsonObject(with: Data(s.utf8)) as? [String: Any] }
    private func command(_ s: String) -> String? { (object(s)?["statusLine"] as? [String: Any])?["command"] as? String }
    private func json(_ s: String) -> String {
        let e = JSONEncoder(); e.outputFormatting = .withoutEscapingSlashes
        return (try? e.encode(s)).map { String(decoding: $0, as: UTF8.self) } ?? "\"\""
    }
}
