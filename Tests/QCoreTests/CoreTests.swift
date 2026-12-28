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
        XCTAssertEqual(a, .init(action: Phrase("Running a command", "بيشغّل أمر"), detail: "Build the app", request: "اعمل كذا"))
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
    }

    // MARK: Disk, battery

    func testDiskAndBatteryOfThisMac() {
        let d = DiskReader().read()
        XCTAssertEqual(d.volumes.first?.path, "/")
        XCTAssertTrue((0.01...1).contains(d.volumes[0].used))
        if let b = Battery.read() { XCTAssertTrue((0...1).contains(b.level)) }
    }

    func testAccessories() {
        let a = Accessories.parse(Data(#"{"SPPowerDataType":[{"sppower_battery_health_info":{"sppower_battery_health_maximum_capacity":"86%"}}],"SPBluetoothDataType":[{"device_connected":[{"Pods":{"device_batteryLevelLeft":"80%","device_batteryLevelCase":"15%","device_minorType":"Headphones"}},{"TV":{}}]}]}"#.utf8))
        XCTAssertEqual(a.health, "86%")
        XCTAssertEqual(a.items.map(\.level), [0.8, 0.15])
    }
}
