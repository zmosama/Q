import Foundation

public struct JaveStatus: Equatable, Sendable {
    public struct Job: Identifiable, Equatable, Sendable {
        public var id: String, title: Phrase, message: String
        public var progress: Double?
        public var elapsed: Double, remaining: Double?
    }
    public enum Stage: Int, CaseIterable, Sendable {
        case audio, transcript, graphics, render
        public var title: Phrase {
            switch self {
            case .audio: Phrase("Audio", "الصوت")
            case .transcript: Phrase("Transcript", "الترانسكريبت")
            case .graphics: Phrase("Graphics", "الجرافيك")
            case .render: Phrase("Render", "الرندر")
            }
        }
    }
    public var running = false
    public var project: String?
    public var channel: String?
    public var done: Set<Stage> = []
    public var shots = 0, renders = 0
    public var path: String?
    public var duration = 0.0, words = 0
    public var jobs: [Job] = []
    /// What each kind of task last ended with (JAVE's own words).
    public var finished: [Job] = []
    public var alerts: [String] = []
    public init() {}

    /// The first stage not finished yet; nil when all are.
    public var current: Stage? { Stage.allCases.first { !done.contains($0) } }

    /// JAVE sends its own English titles.
    static let arabicTitles = [
        "transcription": "الترانسكريبت", "realign": "ضبط توقيت الكلام", "onsets": "بدايات الكلمات", "retakes": "البحث عن الإعادات",
        "cutCheck": "مراجعة القطع", "waveforms": "رسم موجة الصوت", "importing": "استيراد الملفات", "audioEdit": "تحديث القطع",
        "montage1": "مونتاج ١ · الجرافيك", "montage2": "مونتاج ٢ · الفوتيدج", "montage3": "مونتاج ٣ · الصور", "rendering": "الرندر",
        "editorMatch": "مطابقة قطع المونتير", "export": "التصدير", "downloads": "التنزيلات", "relink": "ربط الملفات", "render3D": "رندر 3D",
    ]

    /// Reads the `result` of JAVE's get_state.
    public init?(state r: [String: Any]) {
        guard r["app"] as? String == "JAVE" else { return nil }
        running = true
        if let p = r["open_project"] as? [String: Any] {
            project = p["name"] as? String
            channel = p["channel_ar"] as? String
            path = p["path"] as? String
            duration = ((r["playhead"] as? [String: Any])?["duration"] as? NSNumber)?.doubleValue ?? 0
            words = (r["transcript_words"] as? NSNumber)?.intValue ?? 0
            let s = p["state"] as? [String: Any] ?? [:]
            shots = (s["shots"] as? NSNumber)?.intValue ?? 0
            renders = (s["renders"] as? NSNumber)?.intValue ?? 0
            if s["has_audio"] as? Bool == true { done.insert(.audio) }
            if s["has_transcript"] as? Bool == true { done.insert(.transcript) }
            if shots > 0 { done.insert(.graphics) }
            if renders > 0 { done.insert(.render) }
        }
        alerts = (r["open_alerts"] as? [Any] ?? []).map { ($0 as? String) ?? (($0 as? [String: Any])?["text"] as? String) ?? "" }
        finished = (r["tasks"] as? [[String: Any]] ?? []).compactMap { t -> Job? in
            guard t["running"] as? Bool != true, let id = t["task"] as? String, let l = t["last"] as? String, l != "idle" else { return nil }
            let en = t["title"] as? String ?? id
            return Job(id: id, title: Phrase(en, Self.arabicTitles[id] ?? en), message: l, elapsed: 0, remaining: nil)
        }
        jobs = (r["tasks"] as? [[String: Any]] ?? []).compactMap { t in
            guard t["running"] as? Bool == true, let id = t["task"] as? String else { return nil }
            return Job(id: id, title: { Phrase($0, Self.arabicTitles[id] ?? $0) }(t["title"] as? String ?? id), message: t["message"] as? String ?? "",
                       progress: (t["progress"] as? NSNumber)?.doubleValue,
                       elapsed: (t["elapsed_s"] as? NSNumber)?.doubleValue ?? 0, remaining: (t["remaining_s"] as? NSNumber)?.doubleValue)
        }
    }
}

/// Asks the running JAVE over its local control port. Only `get_state`: it is the one status call JAVE does not write in
/// its activity strip. Never launches JAVE, and never logs the token.
public final class JaveClient: @unchecked Sendable {
    private let control: URL
    private let session: URLSession
    private var misses = 0
    private var last = JaveStatus()

    public init() {
        let override = ProcessInfo.processInfo.environment["Q_JAVE_CONTROL"]
        control = override.map { URL(fileURLWithPath: $0) }
            ?? URL(fileURLWithPath: NSHomeDirectory() + "/Library/Application Support/JAVE/control.json")
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 3
        c.connectionProxyDictionary = [:]
        session = URLSession(configuration: c)
    }

    public func status() async -> JaveStatus {
        // read every time: JAVE writes a new token at each launch
        guard let d = try? Data(contentsOf: control), let c = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
              let token = c["token"] as? String, let port = (c["port"] as? NSNumber)?.intValue,
              let url = URL(string: "http://127.0.0.1:\(port)/rpc") else { return JaveStatus() }
        var r = URLRequest(url: url)
        r.httpMethod = "POST"
        r.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.httpBody = Data(#"{"jsonrpc":"2.0","id":1,"method":"get_state","params":{}}"#.utf8)
        do {
            let (body, _) = try await session.data(for: r)
            if let o = try JSONSerialization.jsonObject(with: body) as? [String: Any], let res = o["result"] as? [String: Any],
               let s = JaveStatus(state: res) {
                misses = 0; last = s
                return s
            }
        } catch let e as URLError where e.code == .cannotConnectToHost {
            last = JaveStatus()          // JAVE is closed
            return last
        } catch let e as URLError where e.code == .timedOut {
            return last                  // busy with a heavy render: what it last said still stands, however long it takes
        } catch {}
        misses += 1                      // an answer that is not JAVE's: keep what it last said for a while
        if misses > 10 { last = JaveStatus() }
        return last
    }
}
