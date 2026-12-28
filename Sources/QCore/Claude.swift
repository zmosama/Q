import CSensors
import Foundation

public struct ClaudeSession: Identifiable, Equatable, Sendable {
    public enum State: Sendable { case working, waiting, idle }
    public var id: String
    public var name: String
    public var folder: String            // empty for a chat with no project
    public var state: State
    public var since: Date               // the turn's start while working, else when it stopped
    public var action = Phrase("", "")   // what it is running now
    public var detail = ""
    public var request = ""              // the last thing it was asked
    public init(id: String, name: String, folder: String, state: State, since: Date, action: Phrase = Phrase("", ""), detail: String = "", request: String = "") {
        self.id = id; self.name = name; self.folder = folder; self.state = state; self.since = since
        self.action = action; self.detail = detail; self.request = request
    }
}

/// Claude Code writes one small file per open session (~/.claude/sessions/<pid>.json) and a transcript. The format is not
/// documented, so every field is optional here.
public final class ClaudeReader {
    private let root: URL
    private var transcripts: [String: URL] = [:]
    private var cache: [String: (mtime: Date, activity: Activity)] = [:]
    struct Activity: Equatable { var action = Phrase("", ""), detail = "", request = "" }

    public init() {
        root = URL(fileURLWithPath: ProcessInfo.processInfo.environment["Q_CLAUDE_HOME"] ?? NSHomeDirectory() + "/.claude")
    }

    /// `full` also reads what each working session is doing.
    public func read(full: Bool = true) -> [ClaudeSession] {
        let dir = root.appendingPathComponent("sessions")
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "json" }.compactMap { session($0, full) }.sorted {
            let r: (ClaudeSession.State) -> Int = { $0 == .waiting ? 0 : $0 == .working ? 1 : 2 }
            return r($0.state) != r($1.state) ? r($0.state) < r($1.state) : $0.since > $1.since
        }
    }

    private func session(_ url: URL, _ full: Bool) -> ClaudeSession? {
        guard let d = try? Data(contentsOf: url), let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
              let pid = (o["pid"] as? NSNumber)?.int32Value, let id = o["sessionId"] as? String else { return nil }
        func date(_ k: String) -> Date? { (o[k] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue / 1000) } }
        // the file outlives a crash, and pids are reused: this process must be the one that wrote it
        let started = ns_pid_start(pid)
        guard started > 0, let wrote = date("startedAt"), Double(started) <= wrote.timeIntervalSince1970 + 5 else { return nil }

        let status = o["status"] as? String ?? "idle"
        let state: ClaudeSession.State = status == "idle" ? .idle : status.contains("wait") ? .waiting : .working
        let cwd = o["cwd"] as? String ?? ""
        if cwd == ClaudeUsage.folder.path { return nil }        // Q's own question about the limits
        var s = ClaudeSession(id: id, name: o["name"] as? String ?? "", folder: Self.folder(cwd), state: state,
                              since: (state == .working ? date("promptedAt") : nil) ?? date("statusUpdatedAt") ?? wrote)
        if full, state != .idle, let a = activity(id) { s.action = a.action; s.detail = a.detail; s.request = a.request }
        if state == .waiting, let w = o["waitingFor"] as? String { s.detail = w }
        if s.name.isEmpty { s.name = s.request.isEmpty ? (s.folder.isEmpty ? "Claude" : s.folder) : s.request }
        return s
    }

    static func folder(_ cwd: String) -> String {
        if cwd.contains("/scratch-workspaces/") { return "" }
        let home = NSHomeDirectory()
        return cwd == home ? "~" : cwd.hasPrefix(home + "/") ? "~/" + cwd.dropFirst(home.count + 1) : cwd
    }

    private func activity(_ id: String) -> Activity? {
        let fm = FileManager.default
        if transcripts[id] == nil {
            let projects = root.appendingPathComponent("projects")
            transcripts[id] = (try? fm.contentsOfDirectory(at: projects, includingPropertiesForKeys: nil))?
                .map { $0.appendingPathComponent(id + ".jsonl") }.first { fm.fileExists(atPath: $0.path) }
        }
        guard let url = transcripts[id], let m = (try? fm.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date else {
            transcripts[id] = nil
            return nil
        }
        if let c = cache[id], c.mtime == m { return c.activity }
        // transcripts reach hundreds of MB: only the end
        guard let h = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? h.close() }
        let size = (try? h.seekToEnd()) ?? 0
        try? h.seek(toOffset: size > 1 << 20 ? size - 1 << 20 : 0)
        let a = Self.parse((try? h.readToEnd()) ?? Data())
        cache[id] = (m, a)
        return a
    }

    /// The last tool call with no result yet, or what Claude is doing between calls.
    static func parse(_ tail: Data) -> Activity {
        var a = Activity()
        var finished = Set<String>()
        var pending: [(name: String, input: [String: Any])] = []
        for line in tail.split(separator: 10).reversed() {
            guard let o = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any], let type = o["type"] as? String else { continue }
            if type == "last-prompt", a.request.isEmpty { a.request = oneLine(o["lastPrompt"] as? String ?? "") }
            if type == "call-started", let id = o["toolUseId"] as? String, !finished.contains(id) {
                pending.append((o["name"] as? String ?? "", o["input"] as? [String: Any] ?? [:]))
            }
            guard type == "user" else { continue }
            let content = (o["message"] as? [String: Any])?["content"]
            let results = (content as? [[String: Any]] ?? []).filter { $0["type"] as? String == "tool_result" }
            for r in results { if let id = r["tool_use_id"] as? String { finished.insert(id) } }
            // the user's own message: anything before it belongs to an earlier turn
            if results.isEmpty, o["isMeta"] as? Bool != true, o["isSidechain"] as? Bool != true { break }
        }
        if a.request.isEmpty, let line = tail.split(separator: 10).last(where: { $0.range(of: Data("\"last-prompt\"".utf8)) != nil }),
           let o = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any] { a.request = oneLine(o["lastPrompt"] as? String ?? "") }
        if let p = pending.first {
            (a.action, a.detail) = describe(p.name, p.input)
            if pending.count > 1 { a.action.en += " (+\(pending.count - 1))"; a.action.ar += " (+\(pending.count - 1))" }
        } else { a.action = Phrase("Thinking and writing", "بيفكّر ويكتب") }
        return a
    }

    static func describe(_ name: String, _ input: [String: Any]) -> (Phrase, String) {
        func s(_ k: String) -> String { oneLine(input[k] as? String ?? "") }
        func file(_ k: String) -> String { ((input[k] as? String ?? "") as NSString).lastPathComponent }
        switch name {
        case "Bash": return (Phrase("Running a command", "بيشغّل أمر"), s("description").isEmpty ? s("command") : s("description"))
        case "Edit", "MultiEdit": return (Phrase("Editing", "بيعدّل ملف"), file("file_path"))
        case "Write": return (Phrase("Writing", "بيكتب ملف"), file("file_path"))
        case "NotebookEdit": return (Phrase("Editing notebook", "بيعدّل نوتبوك"), file("notebook_path"))
        case "Read": return (Phrase("Reading", "بيقرا ملف"), file("file_path"))
        case "Grep", "Glob": return (Phrase("Searching files", "بيدوّر في الملفات"), s("pattern"))
        case "WebSearch": return (Phrase("Searching the web", "بيبحث على النت"), s("query"))
        case "WebFetch": return (Phrase("Reading a page", "بيقرا صفحة"), s("url"))
        case "Agent", "Task": return (Phrase("Running a subagent", "مشغّل مساعد"), s("description"))
        case "Skill": return (Phrase("Using a skill", "بيستخدم مهارة"), s("skill"))
        case "AskUserQuestion": return (Phrase("Asking you a question", "بيسألك سؤال"), "")
        case "ExitPlanMode": return (Phrase("Waiting for you to approve the plan", "مستني موافقتك على الخطة"), "")
        default:
            let p = name.components(separatedBy: "__")
            guard p.count >= 3, p[0] == "mcp" else { return (Phrase("Using " + name, "بيستخدم " + name), "") }
            return (Phrase("Using a tool", "بيستخدم أداة"), p[2...].joined(separator: " ").replacingOccurrences(of: "_", with: " "))
        }
    }

    static func oneLine(_ s: String) -> String {
        String(s.prefix(400)).split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
