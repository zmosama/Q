import Foundation

/// Something that just happened, told once beside the notch.
public struct Notice: Identifiable, Equatable, Sendable {
    public enum Kind: String, CaseIterable, Sendable {
        case upload, jave, claudeDone, claudeWaiting, event, update
        public var title: Phrase {
            switch self {
            case .upload: Phrase("Upload finishes", "الأبلود يخلص")
            case .jave: Phrase("JAVE finishes a task", "\u{200F}JAVE يخلص مهمة")
            case .claudeDone: Phrase("Claude finishes", "كلود يخلص")
            case .claudeWaiting: Phrase("Claude needs you", "كلود محتاجك")
            case .event: Phrase("An event is about to start", "ميعاد قرّب")
            case .update: Phrase("A new version is out", "نسخة جديدة نزلت")
            }
        }
    }
    public let id = UUID()
    public var kind: Kind
    public var title: Phrase
    public var detail: String
    public var bad: Bool
    /// An event's start: its notice says how long is left, so one that had to wait is worded again.
    public var start: Date?
    public init(_ kind: Kind, _ title: Phrase, _ detail: String, bad: Bool = false) { self.kind = kind; self.title = title; self.detail = detail; self.bad = bad }

    /// An event's notice, worded for now; nil once it has begun.
    public static func event(_ name: String, start: Date, at time: Date = Date()) -> Notice? {
        let left = start.timeIntervalSince(time)
        guard left > 0 else { return nil }
        let m = max(1, Int((left / 60).rounded()))
        var n = Notice(.event, Phrase("In \(m) min", "بعد \(m) د"), name)
        n.start = start
        return n
    }
}

/// Compares each reading with the one before it. What was already so at the first reading is not news.
public struct NoticeDetector {
    /// Shorter turns end while you are still looking at them.
    static let shortestTurn = 30.0
    private var uploads: [String: Upload.Phase] = [:]
    private var claude: [String: ClaudeSession]?
    private var jobs: [String: JaveStatus.Job] = [:]
    private var told: Set<String> = []
    public init() {}

    public mutating func uploads(_ now: [Upload]) -> [Notice] {
        defer { uploads = Dictionary(now.map { ($0.id, $0.phase) }, uniquingKeysWith: { a, _ in a }) }
        return now.compactMap { u in
            guard uploads[u.id] == .running, u.phase != .running else { return nil }
            return u.phase == .done ? Notice(.upload, Phrase("Uploaded", "اترفع"), u.name)
                : Notice(.upload, Phrase("Upload stopped before the end", "الرفع وقف قبل ما يخلص"), u.name, bad: true)
        }
    }

    public mutating func claude(_ now: [ClaudeSession], at time: Date = Date()) -> [Notice] {
        defer { claude = Dictionary(now.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }) }
        guard let claude else { return [] }
        return now.compactMap { s in
            guard let old = claude[s.id], old.state != s.state else { return nil }
            if s.state == .waiting { return Notice(.claudeWaiting, Phrase("Claude is waiting for you", "كلود مستنيك ترد"), s.name) }
            guard s.state == .idle, old.state == .working, time.timeIntervalSince(old.since) >= Self.shortestTurn else { return nil }
            return Notice(.claudeDone, Phrase("Claude finished", "كلود خلّص"), s.name)
        }
    }

    public mutating func jave(_ now: JaveStatus) -> [Notice] {
        defer { jobs = Dictionary(now.jobs.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }) }
        guard now.running else { return [] }        // closed, not finished
        let running = Set(now.jobs.map(\.id))
        return jobs.values.filter { !running.contains($0.id) }.map { j in
            let said = now.finished.first { $0.id == j.id }?.message ?? ""
            return Notice(.jave, j.title, said, bad: said.hasPrefix("Failed"))
        }
    }

    /// `soon`: events with their start, soonest first. Each is told once, in its last ten minutes.
    public mutating func events(_ soon: [(id: String, title: String, start: Date)], at time: Date = Date()) -> [Notice] {
        soon.compactMap { e in
            let left = e.start.timeIntervalSince(time), key = "\(e.id) \(e.start.timeIntervalSince1970)"
            guard left > 0, left <= 600, told.insert(key).inserted else { return nil }
            return Notice.event(e.title, start: e.start, at: time)
        }
    }
}
