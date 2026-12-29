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
    /// A session that has not written its transcript yet: when it was last looked for, and how many times.
    private var missing: [String: (at: Date, times: Int)] = [:]
    /// The last thing each session was asked: its name when it has none of its own, also once the turn is over.
    private var requests: [String: String] = [:]
    private var cache: [String: (mtime: Date, activity: Activity)] = [:]
    /// Session files as last read: most ticks none of them has changed.
    private var files: [String: (stamp: Date, size: Int, fields: [String: Any]?)] = [:]
    /// What each session was last said to be doing.
    private var states: [String: ClaudeSession.State] = [:]
    /// Sessions whose "dialog open" was taken for a dialog of his own, with Claude at work behind it.
    private var behind: Set<String> = []
    /// `at`: when the transcript was last written. `ended`: its last message is Claude's answer, complete.
    struct Activity: Equatable { var action = Phrase("", ""), detail = "", request = ""; var pending = 0; var at = Date.distantPast; var ended = false }

    public init(root: URL? = nil) {
        self.root = root ?? URL(fileURLWithPath: ProcessInfo.processInfo.environment["Q_CLAUDE_HOME"] ?? NSHomeDirectory() + "/.claude")
    }

    /// `full` also reads what each working session is doing.
    public func read(full: Bool = true) -> [ClaudeSession] {
        let dir = root.appendingPathComponent("sessions")
        let keys: [URLResourceKey] = [.contentModificationDateKey, .fileSizeKey]
        let found = ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: keys)) ?? []).filter { $0.pathExtension == "json" }
        if files.count > found.count { files = files.filter { name, _ in found.contains { $0.lastPathComponent == name } } }
        let all = found.compactMap { session($0, full) }
        states = Dictionary(all.map { ($0.id, $0.state) }, uniquingKeysWith: { a, _ in a })
        if requests.count > states.count { requests = requests.filter { states[$0.key] != nil } }
        if !behind.isEmpty { behind = behind.filter { states[$0] != nil } }
        if missing.count > states.count { missing = missing.filter { states[$0.key] != nil } }
        return all.sorted {
            let r: (ClaudeSession.State) -> Int = { $0 == .waiting ? 0 : $0 == .working ? 1 : 2 }
            return r($0.state) != r($1.state) ? r($0.state) < r($1.state) : $0.since > $1.since
        }
    }

    private func fields(_ url: URL) -> [String: Any]? {
        let v = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
        let stamp = v?.contentModificationDate ?? .distantPast, size = v?.fileSize ?? -1, name = url.lastPathComponent
        if let f = files[name], f.stamp == stamp, f.size == size, v != nil { return f.fields }
        let o = (try? Data(contentsOf: url)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        files[name] = (stamp, size, o)
        return o
    }

    private func session(_ url: URL, _ full: Bool) -> ClaudeSession? {
        guard let o = fields(url), let pid = (o["pid"] as? NSNumber)?.int32Value, let id = o["sessionId"] as? String else { return nil }
        func date(_ k: String) -> Date? { (o[k] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue / 1000) } }
        // the file outlives a crash, and pids are reused: this process must be the one that wrote it
        let started = ns_pid_start(pid)
        guard started > 0, let wrote = date("startedAt"), Double(started) <= wrote.timeIntervalSince1970 + 5 else { return nil }

        let was = states[id]
        var state = Self.state(o["status"] as? String ?? "idle", waitingFor: o["waitingFor"] as? String, was: was)
        // Claude's own questions say "permission prompt" or "input needed". "dialog open" is nearly always a dialog he
        // opened himself (/model, /config), and Claude goes on working behind it: a call of its is running, or the
        // transcript was written a moment ago. When its answer is complete the turn is over, dialog or no dialog. The
        // few times Claude Code itself stops to ask in these words (a paused session), nothing moves, and newer
        // versions also say what they need; one that stops while a call of its is unanswered cannot be told from one
        // at work, and is shown as at work.
        if state == .waiting, o["waitingFor"] as? String == "dialog open", !(o["needs"] is String), was != .waiting || behind.contains(id) {
            let a = activity(id), running = (a?.pending ?? 0) > 0
            // on first sight a transcript written a moment ago says nothing: the turn may have just ended
            let fresh = was != nil && (a.map { Date().timeIntervalSince($0.at) < Self.quiet } ?? false)
            state = a?.ended == true && !running ? .idle : running || fresh ? .working : was == nil ? .idle : .waiting
            behind.insert(id)
        } else { behind.remove(id) }
        let cwd = o["cwd"] as? String ?? ""
        if cwd == ClaudeUsage.folder.path { return nil }        // Q's own question about the limits
        // a name Claude Code made up from the folder ("vq-a3") says less than what was asked
        let name = o["nameSource"] as? String == "derived" ? "" : o["name"] as? String ?? ""
        var s = ClaudeSession(id: id, name: name, folder: Self.folder(cwd), state: state,
                              since: (state == .working ? date("promptedAt") : nil) ?? date("statusUpdatedAt") ?? wrote)
        // every reading while it is at work and the panel is open; once when it changes, so a notice can say what was
        // asked; once for a quiet session that has no name of its own
        if state != was || (full && state != .idle) || (name.isEmpty && requests[id] == nil), let a = activity(id) {
            if !a.request.isEmpty || requests[id] == nil { requests[id] = a.request }
            if state != .idle { s.action = a.action; s.detail = a.detail; s.request = a.request }
        }
        if state == .waiting, let w = o["waitingFor"] as? String { s.detail = w }
        if s.name.isEmpty {
            let asked = s.request.isEmpty ? requests[id] ?? "" : s.request
            s.name = asked.isEmpty ? (s.folder.isEmpty ? "Claude" : s.folder) : asked
        }
        return s
    }

    /// How long a transcript may go unwritten before a session behind a dialog is taken to have stopped. A message is
    /// written whole, so a long answer or a big file is silent for as long as it takes to write.
    static let quiet = 120.0

    /// "shell" is a turn that has ended with a background command still running: the answer is there, so it is idle.
    /// "dialog open" is also what a dialog of his own says (/model, /config): only waiting if Claude was at work before.
    static func state(_ status: String, waitingFor: String?, was: ClaudeSession.State?) -> ClaudeSession.State {
        if status == "idle" || status == "shell" { return .idle }
        guard status.contains("wait") else { return .working }
        return waitingFor == "dialog open" && was == .idle ? .idle : .waiting
    }

    static func folder(_ cwd: String) -> String {
        if cwd.contains("/scratch-workspaces/") { return "" }
        let home = NSHomeDirectory()
        return cwd == home ? "~" : cwd.hasPrefix(home + "/") ? "~/" + cwd.dropFirst(home.count + 1) : cwd
    }

    private func activity(_ id: String) -> Activity? {
        let fm = FileManager.default
        if transcripts[id] == nil {
            // a new session writes its transcript a moment after its first message: look again at once a few times,
            // then less and less often for one that never writes any
            if let m = missing[id], m.times > 3, Date().timeIntervalSince(m.at) < min(30, Double(1 << min(m.times - 3, 5))) { return nil }
            missing[id] = (Date(), (missing[id]?.times ?? 0) + 1)
            let projects = root.appendingPathComponent("projects")
            transcripts[id] = (try? fm.contentsOfDirectory(at: projects, includingPropertiesForKeys: nil))?
                .map { $0.appendingPathComponent(id + ".jsonl") }.first { fm.fileExists(atPath: $0.path) }
            if transcripts[id] != nil { missing[id] = nil }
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
        // the turn so far is mostly in the last lines; the whole megabyte only when it is not
        var a = Activity()
        for span in [UInt64(1) << 17, 1 << 20] {
            try? h.seek(toOffset: size > span ? size - span : 0)
            let (found, whole) = Self.walk((try? h.readToEnd()) ?? Data())
            a = found
            if whole || size <= span { break }
        }
        a.at = m
        cache[id] = (m, a)
        return a
    }

    /// The last tool call with no result yet, or what Claude is doing between calls.
    static func parse(_ tail: Data) -> Activity { walk(tail).0 }

    /// `whole`: the walk back reached the message that began this turn.
    static func walk(_ tail: Data) -> (Activity, whole: Bool) {
        var a = Activity()
        var finished = Set<String>(), seen = Set<String>()
        var pending: [(name: String, input: [String: Any])] = []
        var whole = false, newest = true
        let lines = tail.split(separator: 10)
        for line in lines.reversed() {
            guard let o = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any], let type = o["type"] as? String else { continue }
            // the last thing said in the session itself: Claude's answer, stopped for good, is the end of the turn
            // (a line Claude Code adds by itself after the answer means the turn goes on)
            if newest, type == "assistant" || type == "user", o["isSidechain"] as? Bool != true {
                newest = false
                let stop = (o["message"] as? [String: Any])?["stop_reason"] as? String
                a.ended = type == "assistant" && stop != nil && stop != "tool_use" && stop != "pause_turn"
            }
            if type == "last-prompt", a.request.isEmpty { a.request = oneLine(o["lastPrompt"] as? String ?? "") }
            func started(_ id: String?, _ name: Any?, _ input: Any?) {
                guard let id, !finished.contains(id), seen.insert(id).inserted else { return }
                pending.append((name as? String ?? "", input as? [String: Any] ?? [:]))
            }
            if type == "call-started" { started(o["toolUseId"] as? String, o["name"], o["input"]) }
            let content = (o["message"] as? [String: Any])?["content"] as? [[String: Any]] ?? []
            // older Claude Code writes no call-started line: the call is in the assistant's own message
            if type == "assistant" { for c in content.reversed() where c["type"] as? String == "tool_use" { started(c["id"] as? String, c["name"], c["input"]) } }
            guard type == "user" else { continue }
            let results = content.filter { $0["type"] as? String == "tool_result" }
            for r in results { if let id = r["tool_use_id"] as? String { finished.insert(id) } }
            // the user's own message: anything before it belongs to an earlier turn
            if results.isEmpty, o["isMeta"] as? Bool != true, o["isSidechain"] as? Bool != true { whole = true; break }
        }
        if a.request.isEmpty, let line = lines.last(where: { $0.range(of: Data("\"last-prompt\"".utf8)) != nil }),
           let o = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any] { a.request = oneLine(o["lastPrompt"] as? String ?? "") }
        a.pending = pending.count
        if let p = pending.first {
            (a.action, a.detail) = describe(p.name, p.input)
            if pending.count > 1 { a.action.en += " (+\(pending.count - 1))"; a.action.ar += " (+\(pending.count - 1))" }
        } else { a.action = Phrase("Thinking and writing", "بيفكّر ويكتب") }
        return (a, whole)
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
