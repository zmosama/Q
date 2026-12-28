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
}
