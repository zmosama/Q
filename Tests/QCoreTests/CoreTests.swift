import CSensors
import XCTest
@testable import QCore

final class CoreTests: XCTestCase {
    let mb: Int64 = 1_000_000
    func file(_ off: Int64, dedicated: Bool = false) -> OpenFile {
        OpenFile(path: "/Users/x/v.mp4", app: "Chrome", offset: off * mb, size: 100 * mb, dedicated: dedicated)
    }

    func testUploadFollowsReadPositionAndFinishes() {
        let t = UploadTracker(), t0 = Date()
        var ups: [Upload] = []
        for i in 0...10 { ups = t.update([file(Int64(i) * 10)], netSent: UInt64(i) * 10_000_000, now: t0 + Double(i)) }
        XCTAssertEqual(ups.first?.progress, 1)
        XCTAssertEqual(ups.first!.speed, 10_000_000, accuracy: 500_000)
        XCTAssertEqual(t.update([], netSent: 100_000_000, now: t0 + 12).first?.phase, .running)
        XCTAssertEqual(t.update([], netSent: 100_000_000, now: t0 + 17).first?.phase, .done)
        XCTAssertTrue(t.update([], netSent: 100_000_000, now: t0 + 70).isEmpty)
    }

    func testPlayingAVideoIsNotAnUpload() {
        let t = UploadTracker(), t0 = Date()
        for i in 0...10 { XCTAssertTrue(t.update([file(Int64(i) * 10)], netSent: UInt64(i) * 5000, now: t0 + Double(i)).isEmpty) }
    }

    func testChunkGapsNeitherFlickerNorGoBack() {
        let t = UploadTracker(), t0 = Date()
        var last = 0.0
        for i in 0...9 {
            let gap = i % 3 == 2
            let ups = t.update(gap ? [] : [file(i % 4 == 3 ? 0 : Int64(i) * 10)], netSent: UInt64(i) * 10_000_000, now: t0 + Double(i))
            if i > 1 { XCTAssertGreaterThanOrEqual(ups.first?.progress ?? -1, last); last = ups.first?.progress ?? 0 }
        }
    }

    func testHiddenPositionIsEstimated() {
        let t = UploadTracker(), t0 = Date()
        var ups: [Upload] = []
        for i in 0...10 { ups = t.update([file(0, dedicated: true)], netSent: UInt64(i) * 5_000_000, now: t0 + Double(i)) }
        XCTAssertEqual(ups.first?.estimated, true)
        XCTAssertEqual(ups.first!.progress, 0.5, accuracy: 0.01)
    }

    func testJaveRunningTask() {
        let s = JaveStatus(state: ["app": "JAVE", "open_alerts": [], "open_project":
            ["name": "حلقة", "channel_ar": "عشوائيات", "state": ["has_audio": true, "has_transcript": true, "shots": 62, "renders": 0]],
            "tasks": [["task": "export", "title": "Export", "running": true, "message": "m", "progress": 0.42, "elapsed_s": 60, "remaining_s": 83],
                      ["task": "relink", "title": "R", "running": false, "last": "idle"],
                      ["task": "downloads", "title": "D", "running": true, "progress": NSNull(), "remaining_s": NSNull()]]])!
        XCTAssertEqual(s.current, .render)
        XCTAssertEqual(s.jobs.map(\.id), ["export", "downloads"])
        XCTAssertEqual(s.jobs[0].progress, 0.42)
        XCTAssertNil(s.jobs[1].progress)
        XCTAssertEqual(s.jobs[0].title, Phrase("Export", "التصدير"))
    }

    func testClaudePendingCall() {
        let done = #"{"type":"call-started","toolUseId":"a","name":"Read","input":{"file_path":"/x/y.swift"}}"#
        let result = #"{"type":"user","message":{"content":[{"type":"tool_result","tool_use_id":"a"}]}}"#
        let open = #"{"type":"call-started","toolUseId":"b","name":"Bash","input":{"command":"swift build","description":"Build the app"}}"#
        let prompt = #"{"type":"last-prompt","lastPrompt":"اعمل كذا"}"#
        let a = ClaudeReader.parse(Data([done, prompt, result, open].joined(separator: "\n").utf8))
        XCTAssertEqual(a, .init(action: Phrase("Running a command", "بيشغّل أمر"), detail: "Build the app", request: "اعمل كذا", pending: 1))
        XCTAssertEqual(ClaudeReader.parse(Data([done, result].joined(separator: "\n").utf8)).action.en, "Thinking and writing")
    }

    /// A real process reading a real file at a known position.
    func testScannerSeesAnotherProcessReading() throws {
        let url = URL(fileURLWithPath: "/private/tmp/notch-test-\(UUID().uuidString).mp4")
        try Data(count: 5_000_000).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let p = Process()                 // curl holds its upload open against a server that never answers
        let l = socket(AF_INET, SOCK_STREAM, 0)
        defer { Darwin.close(l) }
        var a = sockaddr_in(); a.sin_family = sa_family_t(AF_INET); a.sin_addr.s_addr = inet_addr("127.0.0.1")
        var n = socklen_t(MemoryLayout<sockaddr_in>.size)
        withUnsafeMutablePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
            XCTAssertEqual(Darwin.bind(l, $0, n), 0); listen(l, 1); getsockname(l, $0, &n) } }
        p.executableURL = URL(fileURLWithPath: "/usr/bin/curl")
        p.arguments = ["-s", "-T", url.path, "http://127.0.0.1:\(UInt16(bigEndian: a.sin_port))/"]
        try p.run()
        defer { p.terminate() }
        usleep(1_500_000)
        let f = ProcessScanner().scan().files.first { $0.path == url.path }
        XCTAssertEqual(f?.app, "curl")
        XCTAssertEqual(f?.size, 5_000_000)
    }

    func testNettopRates() {
        var p = NettopParser()
        let t = Date(), h = ",bytes_in,bytes_out,\r\n"
        XCTAssertTrue(p.feed(ArraySlice((h + "curl.12,900,900,\r\n").utf8), at: t).isEmpty)
        XCTAssertTrue(p.feed(ArraySlice((h + "Google Chrome H.40,2000,40").utf8), at: t + 2).isEmpty)
        let out = p.feed(ArraySlice(("00,\r\nidle.3,0,0,\r\n" + h).utf8), at: t + 4)
        XCTAssertEqual(out, [[.init(name: "Google Chrome H", pid: 40, down: 1000, up: 2000)]])
    }

    func testTransferStartsAndStopsSteadily() {
        var t = TransferDetector()
        t.update(down: 9e6, up: 1e5); XCTAssertNil(t.current)          // one burst: a page loading
        t.update(down: 9e6, up: 1e5); XCTAssertEqual(t.current, .down)
        t.update(down: 0, up: 0); t.update(down: 0, up: 0); XCTAssertEqual(t.current, .down)
        t.update(down: 8e6, up: 9e6); XCTAssertEqual(t.current, .down)
        t.update(down: 1e6, up: 9e6); XCTAssertEqual(t.current, .up)
        for _ in 0..<3 { t.update(down: 1000, up: 1000) }
        XCTAssertNil(t.current)
    }

    func testAppNames() {
        XCTAssertEqual(Apps.name("/Users/x/.local/share/claude/versions/2.1.332").name, "Claude")
        XCTAssertEqual(Apps.name("/Applications/A.app/Contents/Helpers/B.app/Contents/MacOS/B").name, "A")
        XCTAssertEqual(Apps.name("/usr/bin/curl").name, "curl")
        XCTAssertEqual(AppUsageReader.seconds("1-02:03:04.50"), 93784.5)
        XCTAssertEqual(AppUsageReader.seconds("17:12.92"), 1032.92, accuracy: 0.001)
    }

    func testAppMatching() {
        XCTAssertEqual(ProcessScanner.apps[ProcessScanner.appIndex("/usr/bin/curl")].name, "curl")
        XCTAssertEqual(ProcessScanner.appIndex("/usr/bin/scpfoo"), -1)
        XCTAssertFalse(ProcessScanner.isHisFile("/Users/x/Library/Caches/a.mp4", home: "/Users/x"))
        XCTAssertTrue(ProcessScanner.isHisFile("/Users/x/ve/a.mp4", home: "/Users/x"))
    }

    func testFinishedUploadWhoseFileStaysOpen() {
        let t = UploadTracker(), t0 = Date()
        for i in 0...10 { _ = t.update([file(Int64(i) * 10)], netSent: UInt64(i) * 10_000_000, now: t0 + Double(i)) }
        XCTAssertEqual(t.update([file(100)], netSent: 100_000_000, now: t0 + 12).first?.phase, .running)
        XCTAssertEqual(t.update([file(100)], netSent: 100_000_000, now: t0 + 17).first?.phase, .done)
        XCTAssertEqual(t.update([file(100)], netSent: 100_000_000, now: t0 + 40).first?.phase, .done)
        XCTAssertTrue(t.update([file(100)], netSent: 100_000_000, now: t0 + 70).isEmpty)
        XCTAssertTrue(t.update([file(100)], netSent: 100_000_000, now: t0 + 90).isEmpty, "not a new upload")
    }

    func testPluggingAnAdapterInOrOutKeepsTheSpeedRight() {
        let m = NetworkReader.moved(from: ["en0": (100, 50), "en7": (9_000, 9_000)], to: ["en0": (130, 60), "en8": (5_000, 5_000)])
        XCTAssertEqual(m.rx, 30); XCTAssertEqual(m.tx, 10)
        let reset = NetworkReader.moved(from: ["en0": (100, 50), "en7": (9_000, 9_000)], to: ["en0": (130, 60), "en7": (5, 5)])
        XCTAssertEqual(reset.rx, 30)
    }

    // MARK: Notices

    func testUploadNoticeOnceWhenItEnds() {
        var d = NoticeDetector()
        var u = Upload(path: "/a/v.mov", app: "Chrome", size: 100, sent: 50, speed: 1)
        XCTAssertTrue(d.uploads([u]).isEmpty)
        u.phase = .done
        XCTAssertEqual(d.uploads([u]).map(\.detail), ["v.mov"])
        XCTAssertTrue(d.uploads([u]).isEmpty)
        XCTAssertTrue(d.uploads([]).isEmpty)
        var late = NoticeDetector()
        XCTAssertTrue(late.uploads([u]).isEmpty, "already finished when Q started")
    }

    func testClaudeNoticesSkipShortTurns() {
        let t = Date()
        func s(_ st: ClaudeSession.State, _ since: Date) -> [ClaudeSession] { [ClaudeSession(id: "1", name: "N", folder: "", state: st, since: since)] }
        var d = NoticeDetector()
        XCTAssertTrue(d.claude(s(.idle, t), at: t).isEmpty)
        XCTAssertTrue(d.claude(s(.working, t), at: t).isEmpty)
        XCTAssertTrue(d.claude(s(.idle, t + 5), at: t + 5).isEmpty)
        XCTAssertTrue(d.claude(s(.working, t + 10), at: t + 10).isEmpty)
        XCTAssertEqual(d.claude(s(.waiting, t + 20), at: t + 20).map(\.kind), [.claudeWaiting])
        XCTAssertTrue(d.claude(s(.working, t + 10), at: t + 30).isEmpty)
        XCTAssertEqual(d.claude(s(.idle, t + 90), at: t + 90).map(\.kind), [.claudeDone])
        XCTAssertTrue(d.claude([], at: t + 99).isEmpty)
    }

    func testJaveNoticeSaysHowItEnded() {
        func state(_ running: Bool, _ last: String) -> JaveStatus {
            JaveStatus(state: ["app": "JAVE", "tasks": [["task": "export", "title": "Export", "running": running, "last": last]]])!
        }
        var d = NoticeDetector()
        XCTAssertTrue(d.jave(state(true, "")).isEmpty)
        let n = d.jave(state(false, "Failed: disk full"))
        XCTAssertEqual(n.map(\.detail), ["Failed: disk full"]); XCTAssertEqual(n.first?.bad, true)
        _ = d.jave(state(true, ""))
        XCTAssertTrue(d.jave(JaveStatus()).isEmpty, "JAVE was closed")
    }

    func testEventToldOnceInItsLastTenMinutes() {
        var d = NoticeDetector(); let t = Date(), e = [(id: "a", title: "Call", start: t + 900)]
        XCTAssertTrue(d.events(e, at: t).isEmpty)
        XCTAssertEqual(d.events(e, at: t + 310).map(\.title.en), ["In 10 min"])
        XCTAssertTrue(d.events(e, at: t + 400).isEmpty)
    }

    // MARK: Claude limits

    func testLimitsAnswer() throws {
        func parse(_ s: String) -> ClaudeLimits.Answer { ClaudeLimits.parse(try! JSONSerialization.jsonObject(with: Data(s.utf8)) as! [String: Any]) }
        func answer(_ s: String) -> String { #"{"type":"control_response","response":{"subtype":"success","request_id":"q","response":\#(s)}}"# }
        guard case .limits(let l) = parse(answer(#"{"rate_limits_available":true,"rate_limits":{"five_hour":{"utilization":4,"resets_at":"2099-12-28T21:00:00.123456+00:00"},"seven_day":{"utilization":10.5,"resets_at":"2020-01-01T00:00:00Z"},"model_scoped":[{"display_name":"Fable","utilization":0,"resets_at":null}]}}"#)) else { return XCTFail() }
        XCTAssertEqual(l.session?.now(), 0.04)
        XCTAssertNotNil(l.session?.resets)
        XCTAssertEqual(l.week?.now(), 0, "that window has started over")
        XCTAssertEqual(l.models.map(\.name), ["Fable"])
        XCTAssertEqual(parse(answer(#"{"rate_limits_available":false,"rate_limits":null}"#)), .signedOut)
        XCTAssertEqual(parse(answer(#"{"rate_limits_available":true,"rate_limits":null}"#)), .failed)
        XCTAssertEqual(ClaudeUsage.ask(program: "/usr/bin/true"), .failed)
        XCTAssertEqual(ClaudeUsage.ask(program: nil), .noClaudeCode)
    }

    /// Asks the real Claude Code, so only when told to: `Q_LIVE=1 swift test --filter Live`.
    func testLiveLimits() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["Q_LIVE"] == "1")
        let began = Date(), answer = ClaudeUsage.ask()
        print("live limits:", { if case .limits(let l) = answer { return "limits, session \(l.session != nil), week \(l.week != nil)" } else { return "\(answer)" } }() as String,
              String(format: "in %.1f s", Date().timeIntervalSince(began)))
        if case .failed = answer { XCTFail("no answer") }
    }

    func testSignInReportsHowItEnded() {
        for (program, ok) in [("/usr/bin/true", true), ("/usr/bin/false", false)] {
            let e = expectation(description: program)
            XCTAssertNotNil(ClaudeUsage.signIn(program: program) { XCTAssertEqual($0, ok); e.fulfill() })
            wait(for: [e], timeout: 5)
        }
        XCTAssertNil(ClaudeUsage.signIn(program: nil) { _ in })
    }

    func testOldStatusLineIsPutBack() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("q \(UUID())"), q = dir.appendingPathComponent("Q")
        try FileManager.default.createDirectory(at: q, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("settings.json"), ours = "/bin/sh '\(q.path)/claude-statusline.sh'"
        func check(_ connected: String, before: String, _ expected: String) throws {
            try connected.write(to: file, atomically: true, encoding: .utf8)
            try before.write(to: q.appendingPathComponent("claude-statusline-before.txt"), atomically: true, encoding: .utf8)
            XCTAssertTrue(OldStatusLine(claude: dir, folder: q).restore())
            XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), expected)
            XCTAssertFalse(OldStatusLine(claude: dir, folder: q).restore(), "once only")
        }
        let own = "{\n  \"z\": 1,\n  \"statusLine\": {\"type\": \"command\", \"command\": \"bash ~/a.sh\"},\n  \"a\": [1]\n}\n"
        try check(own.replacingOccurrences(of: "bash ~/a.sh", with: ours), before: "bash ~/a.sh", own)
        try check("{\n  \"statusLine\": { \"type\": \"command\", \"command\": \"\(ours)\" },\n  \"z\": 1\n}\n", before: "", "{\n  \"z\": 1\n}\n")
        try check(own, before: "x", own)        // he has changed it since
        // the last entry: the comma in front goes, not one that is not there
        try check("{\n  \"z\": 1,\n  \"statusLine\": { \"type\": \"command\", \"command\": \"\(ours)\" }\n}\n", before: "", "{\n  \"z\": 1\n}\n")
        try check("{\"z\":1,\"statusLine\":{\"type\":\"command\",\"command\":\"\(ours)\"}}", before: "", "{\"z\":1}")
        try check("{\"statusLine\":{\"type\":\"command\",\"command\":\"\(ours)\"}}", before: "", "{}")
    }

    func testOldStatusLineKeepsWhatItCannotPutBack() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("q \(UUID())"), q = dir.appendingPathComponent("Q")
        try FileManager.default.createDirectory(at: q, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("settings.json"), before = q.appendingPathComponent("claude-statusline-before.txt")
        let ours = "/bin/sh '\(q.path)/claude-statusline.sh'"
        // a file that does not read now, and one where his own command still runs through the script
        for text in ["{ // mine\n \"statusLine\": {\"type\":\"command\",\"command\":\"\(ours)\"} }",
                     "{\"statusLine\":{\"type\":\"command\",\"command\":\"\(ours) | cut -c1-80\"}}"] {
            try text.write(to: file, atomically: true, encoding: .utf8)
            try "bash ~/a.sh".write(to: before, atomically: true, encoding: .utf8)
            XCTAssertFalse(OldStatusLine(claude: dir, folder: q).restore())
            XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), text)
            XCTAssertEqual(try String(contentsOf: before, encoding: .utf8), "bash ~/a.sh", "his own command is still on record")
        }
    }

    func testCountersThatStartOverEveryFourGigabytes() {
        let top = UInt64(UInt32.max)
        XCTAssertEqual(NetworkReader.step(top - 1000, 500), 1501, "wrapped, not reset")
        XCTAssertEqual(NetworkReader.step(9000, 5), 0, "a reset")
        XCTAssertEqual(NetworkReader.step(3_500_000_000, 100, most: 50_000_000), 0, "more than the port can carry: a reset")
        XCTAssertEqual(NetworkReader.step(1 << 40, 5), 0)
        let moved = NetworkReader.moved(from: ["en0": (rx: top - 10, tx: 100)], to: ["en0": (rx: 20, tx: 300)])
        XCTAssertEqual(moved.rx, 31); XCTAssertEqual(moved.tx, 200)        // one direction wrapping does not lose the other
    }

    func testClaudeStates() {
        typealias R = ClaudeReader
        XCTAssertEqual(R.state("busy", waitingFor: nil, was: .idle), .working)
        XCTAssertEqual(R.state("shell", waitingFor: nil, was: .working), .idle, "the turn is over; a background command goes on")
        XCTAssertEqual(R.state("waiting", waitingFor: "permission", was: .idle), .waiting)
        XCTAssertEqual(R.state("waiting", waitingFor: "dialog open", was: .idle), .idle, "his own /model dialog")
        XCTAssertEqual(R.state("waiting", waitingFor: "dialog open", was: .working), .waiting)
        XCTAssertEqual(R.state("waiting", waitingFor: "dialog open", was: .waiting), .waiting)
    }

    func testClaudeCallOfOlderVersions() {
        // no call-started lines: the call is inside the assistant's message
        let ask = #"{"type":"user","message":{"content":"build it"}}"#
        let first = #"{"type":"assistant","message":{"content":[{"type":"tool_use","id":"a","name":"Read","input":{"file_path":"/x/y.swift"}}]}}"#
        let result = #"{"type":"user","message":{"content":[{"type":"tool_result","tool_use_id":"a"}]}}"#
        let open = #"{"type":"assistant","message":{"content":[{"type":"text","text":"ok"},{"type":"tool_use","id":"b","name":"Bash","input":{"command":"swift build"}}]}}"#
        let (a, whole) = ClaudeReader.walk(Data([ask, first, result, open].joined(separator: "\n").utf8))
        XCTAssertEqual(a.action.en, "Running a command"); XCTAssertEqual(a.detail, "swift build"); XCTAssertTrue(whole)
        // told both ways by a newer version: counted once
        let started = #"{"type":"call-started","toolUseId":"b","name":"Bash","input":{"command":"swift build"}}"#
        XCTAssertEqual(ClaudeReader.parse(Data([ask, open, started].joined(separator: "\n").utf8)).action.en, "Running a command")
        XCTAssertFalse(ClaudeReader.walk(Data([result, open].joined(separator: "\n").utf8)).whole)
    }

    func testClaudeSessionFiles() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("q \(UUID())"), dir = root.appendingPathComponent("sessions")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let me = getpid(), started = Int(ns_pid_start(me)) * 1000
        func write(_ name: String, _ fields: String) throws {
            try "{\(fields)}".write(to: dir.appendingPathComponent(name), atomically: true, encoding: .utf8)
        }
        try write("a.json", #""pid":\#(me),"sessionId":"a","startedAt":\#(started),"status":"busy","cwd":"/tmp/work","name":"work-a3","nameSource":"derived""#)
        try write("b.json", #""pid":\#(me),"sessionId":"b","startedAt":\#(started),"status":"idle","cwd":"/tmp/work","name":"Mine""#)
        // left by a session that died, and its pid now belongs to a process that started long after
        try write("c.json", #""pid":\#(me),"sessionId":"c","startedAt":\#(started - 3_600_000),"status":"busy","cwd":"/tmp""#)
        try write("d.json", #""pid":999999,"sessionId":"d","startedAt":\#(started),"status":"busy","cwd":"/tmp""#)
        let reader = ClaudeReader(root: root)
        for _ in 0..<2 {        // the second time from what it remembers of the files
            let all = reader.read(full: false)
            XCTAssertEqual(all.map(\.id), ["a", "b"])
            XCTAssertEqual(all[0].name, "/tmp/work", "a made-up name is not a title")
            XCTAssertEqual(all[1].name, "Mine")
        }
        try write("b.json", #""pid":\#(me),"sessionId":"b","startedAt":\#(started),"status":"waiting","waitingFor":"permission","cwd":"/tmp/work","name":"Mine again""#)
        XCTAssertEqual(reader.read(full: false).first?.name, "Mine again", "a changed file is read again")
    }

    func testEstimatedUploadThatBreaksOffSaysNothing() {
        // rsync copying to another disk while something else sends: it looks like an upload, so no verdict when it ends
        let t = UploadTracker(), t0 = Date()
        var ups: [Upload] = []
        for i in 0...20 { ups = t.update([OpenFile(path: "/Users/x/big.mov", app: "rsync", offset: 0, size: 4_000_000_000, dedicated: true)], netSent: UInt64(i) * 2_000_000, now: t0 + Double(i)) }
        XCTAssertEqual(ups.first?.estimated, true)
        for i in 21...40 { ups = t.update([], netSent: 40_000_000, now: t0 + Double(i)) }
        XCTAssertTrue(ups.isEmpty)
        // and a trickle of other traffic is not enough to call it an upload at all
        let quiet = UploadTracker()
        for i in 0...60 { ups = quiet.update([OpenFile(path: "/Users/x/big.mov", app: "rsync", offset: 0, size: 4_000_000_000, dedicated: true)], netSent: UInt64(i) * 60_000, now: t0 + Double(i)) }
        XCTAssertTrue(ups.isEmpty)
    }

    /// One scan a second of an uploader that reads `chunk` bytes at a time and sends at `rate`; other traffic on top.
    /// Returns for each second whether the upload was on screen, and when it was called done.
    private func feed(size: Int64, rate: Int64, chunk: Int64, other: Int64 = 0, seconds: Int, dedicated: Bool = false) -> (shown: [Bool], done: Int?, last: Upload?) {
        let t = UploadTracker(), t0 = Date()
        var shown: [Bool] = [], done: Int?, last: Upload?, read = Int64(0)
        for i in 0...seconds {
            let sent = min(size, rate * Int64(i))
            // a chunk is read in seconds, and the next one when it has left
            read = min(size, (sent / chunk + 1) * chunk, read + 40_000_000)
            let ups = t.update(sent < size || i < Int(size / rate) + 30 ? [OpenFile(path: "/Users/x/film.mov", app: "rclone", offset: dedicated ? 0 : read, size: size, dedicated: dedicated)] : [],
                               netSent: UInt64(sent + other * Int64(i)), now: t0 + Double(i))
            shown.append(ups.first?.phase == .running)
            if done == nil, ups.first?.phase == .done { done = i }
            last = ups.first ?? last
        }
        return (shown, done, last)
    }

    func testChunkThatTakesMinutesToSendStaysOnScreen() {
        // 3 GB at 1.2 MB/s, read 384 MB at a time: each chunk is read at once and then leaves for more than five minutes
        let r = feed(size: 3_000_000_000, rate: 1_200_000, chunk: 384_000_000, seconds: 2600)
        let first = r.shown.firstIndex(of: true) ?? .max
        XCTAssertLessThan(first, 300)
        XCTAssertFalse(r.shown[first..<2490].contains(false), "hidden while a chunk was still on its way out")
        XCTAssertGreaterThan(r.done ?? 0, 2480, "said Uploaded with a chunk still to send")
        XCTAssertLessThan(r.done ?? .max, 2540)
    }

    func testReadToTheEndIsNotUploadedUntilItHasLeft() {
        // the whole file is read up front, and other apps keep the Mac sending
        let r = feed(size: 300_000_000, rate: 600_000, chunk: 300_000_000, other: 80_000, seconds: 560)
        XCTAssertGreaterThan(r.done ?? 0, 420, "said Uploaded minutes early")
        XCTAssertLessThan(r.done ?? .max, 540)
    }

    func testEstimateOutlastsAStallAndSaysNoTimeLeftMeanwhile() {
        // an app that hides its position: 500 KB/s for a minute, five minutes of nothing but other apps' trickle, then on again
        let t = UploadTracker(), t0 = Date()
        var net: UInt64 = 0, before = Int64(0)
        for i in 0...700 {
            net += i < 60 || i >= 360 ? 500_000 : 3000
            let u = t.update([OpenFile(path: "/Users/x/film.mov", app: "MEGA", offset: 0, size: 2_000_000_000, dedicated: true)], netSent: net, now: t0 + Double(i)).first
            if i > 20 {
                XCTAssertNotNil(u, "gone at \(i) s")
                XCTAssertGreaterThanOrEqual(u?.sent ?? 0, before, "went back at \(i) s")
                before = u?.sent ?? before
            }
            if (80..<360).contains(i) { XCTAssertNil(u?.remaining, "a time left at \(i) s, while stalled") }
            if i == 700 { XCTAssertNotNil(u?.remaining) }
        }
    }

    func testEventNoticeThatWaitedIsWordedAgain() {
        let now = Date()
        var d = NoticeDetector()
        let told = d.events([("e", "Edit review", now + 590)], at: now).first
        XCTAssertEqual(told?.title.en, "In 10 min")
        XCTAssertEqual(told.flatMap { n in n.start.flatMap { Notice.event(n.detail, start: $0, at: now + 400) } }?.title.en, "In 3 min")
        XCTAssertNil(told.flatMap { n in n.start.flatMap { Notice.event(n.detail, start: $0, at: now + 600) } }, "it has begun")
    }

    func testClaudeSessionIsNamedByWhatItWasAsked() throws {
        let fm = FileManager.default, root = fm.temporaryDirectory.appendingPathComponent("q \(UUID())")
        let dir = root.appendingPathComponent("sessions"), project = root.appendingPathComponent("projects/p")
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        try fm.createDirectory(at: project, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let me = getpid(), started = Int(ns_pid_start(me)) * 1000
        func write(_ id: String, _ more: String) throws {
            try #"{"pid":\#(me),"sessionId":"\#(id)","startedAt":\#(started),"cwd":"/tmp/work","name":"work-\#(id)","nameSource":"derived",\#(more)}"#
                .write(to: dir.appendingPathComponent(id + ".json"), atomically: true, encoding: .utf8)
        }
        func transcript(_ id: String, _ lines: [String]) throws {
            try lines.joined(separator: "\n").write(to: project.appendingPathComponent(id + ".jsonl"), atomically: true, encoding: .utf8)
        }
        let asked = #"{"type":"user","message":{"content":[{"type":"text","text":"fix the scroll"}]}}"#, prompt = #"{"type":"last-prompt","lastPrompt":"fix the scroll"}"#
        let call = #"{"type":"assistant","message":{"content":[{"type":"tool_use","id":"t1","name":"Bash","input":{"command":"ls"}}]}}"#
        let reader = ClaudeReader(root: root)

        // at work with no transcript yet: it appears a moment later, and is found at the next look
        try write("a", #""status":"busy""#)
        XCTAssertEqual(reader.read(full: true).first?.action.en, "")
        try transcript("a", [asked, prompt, call])
        let working = reader.read(full: true).first
        XCTAssertEqual(working?.action.en, "Running a command")
        XCTAssertEqual(working?.name, "fix the scroll")
        // the turn ends, the panel is closed: still named by what it was asked, so a notice can say which one finished
        try write("a", #""status":"idle""#)
        XCTAssertEqual(reader.read(full: false).first?.name, "fix the scroll")
        XCTAssertEqual(reader.read(full: false).first?.action.en, "")

        // a dialog found open at the first look: his own unless a call of Claude's is waiting for an answer
        try transcript("b", [asked, prompt])
        try transcript("c", [asked, prompt, call])
        try write("b", #""status":"waiting","waitingFor":"dialog open""#)
        try write("c", #""status":"waiting","waitingFor":"dialog open""#)
        let fresh = Dictionary(uniqueKeysWithValues: ClaudeReader(root: root).read(full: false).map { ($0.id, $0.state) })
        XCTAssertEqual(fresh["b"], .idle)
        XCTAssertEqual(fresh["c"], .waiting)
    }

    func testAFastPortMayCarryMoreThanAGigabyteBetweenReadings() {
        // 10 Gbit/s for 2 s: 1.4 GB across the point where the counter starts over is traffic, not a reset
        let most = UInt64(10_000_000_000 / 8 * 2 * 1.5) + 4_000_000
        XCTAssertEqual(NetworkReader.step(4_000_000_000, 4_000_000_000 &+ 1_400_000_000 & 0xFFFF_FFFF, most: most), 1_400_000_000)
    }

    // MARK: Disk, battery

    func testDiskAndBatteryOfThisMac() throws {
        let d = DiskReader().read()
        let root = try XCTUnwrap(d.volumes.first)
        XCTAssertEqual(root.path, "/")
        XCTAssertTrue((0...1).contains(root.used)); XCTAssertGreaterThan(root.total, 0)
        if let b = Battery.read() { XCTAssertTrue((0...1).contains(b.level)) }
    }

    func testAccessories() {
        let a = Accessories.parse(Data(#"{"SPPowerDataType":[{"sppower_battery_health_info":{"sppower_battery_health_maximum_capacity":"86%"}}],"SPBluetoothDataType":[{"device_connected":[{"Pods":{"device_batteryLevelLeft":"80%","device_batteryLevelCase":"15%","device_minorType":"Headphones"}},{"TV":{}}]}]}"#.utf8))
        XCTAssertEqual(a.health, "86%")
        XCTAssertEqual(a.items.map(\.level), [0.8, 0.15])
    }

    // MARK: Updates

    func testVersionsCompareByNumber() {
        XCTAssertTrue(Version("1.10")! > Version("1.9")!)
        XCTAssertTrue(Version("1.3.1")! > Version("1.3")!)
        XCTAssertEqual(Version("v1.3.0"), Version("1.3"))
        XCTAssertFalse(Version("1.3")! > Version("1.3")!)
        for bad in ["", "1.", "1.x", "-1", "1..2", "1.2.3.4.5", "+3", "1.2 ", "12345678"] { XCTAssertNil(Version(bad), bad) }
    }

    func release(_ changes: (inout [String: Any]) -> Void = { _ in }) -> Data {
        var o: [String: Any] = ["tag_name": "v1.4", "draft": false, "prerelease": false, "body": "### New\n- One",
                                "html_url": "https://github.com/zmosama/Q/releases/tag/v1.4",
                                "assets": [["name": "Q.dmg", "size": 1_200_000, "digest": "sha256:ABCDEF",
                                            "browser_download_url": "https://github.com/zmosama/Q/releases/download/v1.4/Q.dmg"]]]
        changes(&o)
        return try! JSONSerialization.data(withJSONObject: o)
    }

    func testReleaseFromGitHub() {
        let r = Release.parse(release())
        XCTAssertEqual(r?.version, Version("1.4"))
        XCTAssertEqual(r?.download.absoluteString, "https://github.com/zmosama/Q/releases/download/v1.4/Q.dmg")
        XCTAssertEqual(r?.sha256, "abcdef")
        XCTAssertEqual(r?.size, 1_200_000)
        XCTAssertEqual(r?.page.absoluteString, "https://github.com/zmosama/Q/releases/tag/v1.4")
    }

    func testReleaseIsRefusedUnlessItIsOursAndWhole() {
        func asset(_ url: String, size: Int = 5) -> Data { release { $0["assets"] = [["name": "Q.dmg", "size": size, "browser_download_url": url]] } }
        XCTAssertNil(Release.parse(release { $0["draft"] = true }))
        XCTAssertNil(Release.parse(release { $0["prerelease"] = true }))
        XCTAssertNil(Release.parse(release { $0["tag_name"] = "latest" }))
        XCTAssertNil(Release.parse(release { $0["assets"] = [] }))
        XCTAssertNil(Release.parse(asset("https://evil.example/zmosama/Q/releases/download/v1.4/Q.dmg")))
        XCTAssertNil(Release.parse(asset("http://github.com/zmosama/Q/releases/download/v1.4/Q.dmg")))
        XCTAssertNil(Release.parse(asset("https://github.com/someone/else/releases/download/v1.4/Q.dmg")))
        XCTAssertNil(Release.parse(asset("https://github.com/zmosama/Q/releases/download/../../../x/Q.dmg")))
        XCTAssertNil(Release.parse(asset("https://github.com.evil.example/zmosama/Q/releases/download/v1.4/Q.dmg")))
        XCTAssertNil(Release.parse(asset("https://github.com/zmosama/Q/releases/download/v1.4/Q.dmg", size: 0)))
        XCTAssertNil(Release.parse(Data("not json".utf8)))
        // a page that is not ours falls back to the releases page; a test's server on this Mac is let through only when named
        XCTAssertEqual(Release.parse(release { $0["html_url"] = "https://evil.example/x" })?.page, Release.page)
        XCTAssertNil(Release.parse(asset("http://127.0.0.1:8000/Q.dmg")))
        XCTAssertNotNil(Release.parse(asset("http://127.0.0.1:8000/Q.dmg"), localHost: "127.0.0.1"))
    }

    func testChangelog() {
        let text = "# Changelog\n\nIntro.\n\n## 1.3 — 2026-12-28\n\n### New\n- A short panel\n  that runs on\n- Pins\n\n### Fixed\n- Memory\n\n## 1.2 - 2026-12-01\n- Plain item\n"
        let c = Changelog.parse(text)
        XCTAssertEqual(c.map(\.version), ["1.3", "1.2"])
        XCTAssertEqual(c[0].date, "2026-12-28")
        XCTAssertEqual(c[1].date, "2026-12-01")
        XCTAssertEqual(c[0].groups, [.init(title: "New", items: ["A short panel that runs on", "Pins"]), .init(title: "Fixed", items: ["Memory"])])
        XCTAssertEqual(c[1].groups, [.init(title: "", items: ["Plain item"])])
        XCTAssertEqual(Changelog.parse(""), [])
    }

    func testReleaseNotesInBothLanguages() {
        let body = "**New**\n\n- One\n- Two\n\n<!-- ar -->\n\n### الجديد\n- واحد\n\n**Install**: drag it."
        XCTAssertEqual(Changelog.notes(body, .en), [.init(title: "New", items: ["One", "Two"])])
        XCTAssertEqual(Changelog.notes(body, .ar), [.init(title: "الجديد", items: ["واحد"])])
        XCTAssertEqual(Changelog.notes("- Only English", .ar), [.init(title: "", items: ["Only English"])])
    }

    func testFileHash() throws {
        let f = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data("abc".utf8).write(to: f)
        defer { try? FileManager.default.removeItem(at: f) }
        XCTAssertEqual(Release.sha256(of: f), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        XCTAssertNil(Release.sha256(of: f.appendingPathExtension("missing")))
    }
}
