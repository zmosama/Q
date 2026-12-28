import CSensors
import Foundation

public struct Upload: Identifiable, Equatable, Sendable {
    public enum Phase: Sendable { case running, done, stopped }
    public var id: String { app + "|" + path }
    public var path: String
    public var app: String
    public var size: Int64
    public var sent: Int64
    public var speed = 0.0               // bytes per second
    public var phase: Phase = .running
    /// The app reads the file in a way that hides its position; progress is estimated from network bytes.
    public var estimated = false
    public init(path: String, app: String, size: Int64, sent: Int64, speed: Double = 0) {
        self.path = path; self.app = app; self.size = size; self.sent = sent; self.speed = speed
    }
    public var name: String { (path as NSString).lastPathComponent }
    public var progress: Double { size > 0 ? min(1, Double(sent) / Double(size)) : 0 }
    public var remaining: TimeInterval? { phase == .running && speed > 1000 ? Double(size - sent) / speed : nil }
}

/// One descriptor seen in one scan.
public struct OpenFile: Equatable, Sendable {
    public var path: String, app: String, offset: Int64, size: Int64
    /// Apps whose only job is sending files (a browser also reads files it is not uploading).
    public var dedicated: Bool
    public init(path: String, app: String, offset: Int64, size: Int64, dedicated: Bool = false) {
        self.path = path; self.app = app; self.offset = offset; self.size = size; self.dedicated = dedicated
    }
}

/// Turns "which files are open and how far has each been read" into uploads. An app reads a file as fast as the network
/// takes it, so the read position is the upload's progress. A file that is read without matching bytes leaving the Mac
/// (a video playing, a checksum) is not an upload.
public final class UploadTracker {
    private struct Track {
        var up: Upload
        var baseOffset: Int64, baseSent: UInt64
        var firstSeen: Date, lastSeen: Date
        var lastOffset: Int64, lastAt: Date
        var movedAt: Date
        var netAt: UInt64                // the Mac's sent bytes at the last scan
        var busyAt: Date                 // when the Mac last sent more than a trickle
        var lower = 0                    // consecutive scans below the furthest point
        var shown = false
        var wasEstimated = false
        /// Read before the base was taken (the first chunk is read before the first scan sees the file), so perhaps
        /// not sent yet: `net` has to cover it too before the upload is over.
        var owed: Int64 = 0
        var endedAt: Date?

        mutating func end(_ phase: Upload.Phase, _ now: Date) {
            endedAt = now; up.phase = phase; up.speed = 0
            if phase == .done { up.sent = up.size }
        }
    }
    private var tracks: [String: Track] = [:]
    static let gone = 6.0                // chunked uploads reopen the file between chunks
    static let keep = 45.0               // a finished upload stays on screen this long
    public init() {}

    public func update(_ files: [OpenFile], netSent: UInt64, now: Date = Date()) -> [Upload] {
        // several descriptors on one file (parallel chunks): the furthest one
        var seen: [String: OpenFile] = [:]
        for f in files {
            let k = f.app + "|" + f.path
            if let o = seen[k], o.offset >= f.offset { continue }
            seen[k] = f
        }
        for (k, f) in seen {
            guard var t = tracks[k], t.endedAt == nil else {
                if let old = tracks[k], old.up.phase == .done, f.offset >= old.up.sent { continue }   // still open after the end
                tracks[k] = Track(up: Upload(path: f.path, app: f.app, size: f.size, sent: f.offset),
                                  baseOffset: f.offset, baseSent: netSent, firstSeen: now, lastSeen: now,
                                  lastOffset: f.offset, lastAt: now, movedAt: now, netAt: netSent, busyAt: now, owed: f.offset)
                continue
            }
            let gap = now.timeIntervalSince(t.lastSeen)
            t.lastSeen = now
            t.up.size = f.size
            var offset = f.offset
            // a read position that never moves while plenty leaves the Mac: this app hides it
            // (a copy to another disk looks the same from here, so a trickle of other traffic is not enough to begin).
            // Once begun it stays an estimate through a stall: the average falling is not the upload starting over.
            let sinceStart = Int64(netSent - t.baseSent), age = now.timeIntervalSince(t.firstSeen)
            let hides = f.dedicated && offset == t.baseOffset && offset < f.size
            t.up.estimated = hides && (t.wasEstimated || age > 5 && sinceStart > 1_000_000 && Double(sinceStart) / age >= 100_000)
            t.wasEstimated = t.up.estimated
            if t.up.estimated {
                offset = max(t.up.sent, min(t.baseOffset + sinceStart, f.size * 99 / 100))
            } else if offset < t.up.sent {
                t.lower += 1
                if t.lower >= 4 {        // really started over (a retry, or a checksum pass came first)
                    t.lower = 0; t.up.sent = offset; t.baseOffset = offset; t.baseSent = netSent
                    t.lastOffset = offset; t.lastAt = now; t.shown = false; t.up.speed = 0; t.owed = offset
                } else { offset = t.up.sent }
            } else { t.lower = 0 }

            let dt = now.timeIntervalSince(t.lastAt)
            if dt > 0.2 {
                let v = Double(max(0, offset - t.lastOffset)) / dt
                t.up.speed = t.up.speed == 0 ? v : t.up.speed * 0.7 + v * 0.3
                t.lastOffset = max(offset, t.lastOffset); t.lastAt = now
            }
            // an estimate moves with every byte the Mac sends, so a trickle of other traffic is not movement
            let busy = Double(netSent - t.netAt) > 50_000 * max(0.2, gap)
            if offset > t.up.sent, !t.up.estimated || busy { t.movedAt = now }
            if busy { t.busyAt = now }
            t.netAt = netSent
            // stalled, not sending a chunk it has already read: no guess at the time left
            if now.timeIntervalSince(t.movedAt) > 4, now.timeIntervalSince(t.busyAt) > 4 { t.up.speed = 0 }
            t.up.sent = max(t.up.sent, offset)
            let net = Int64(netSent - t.baseSent), moved = t.up.sent - t.baseOffset
            // two thirds of what was read has left the Mac; the first few MB sit in socket buffers
            if moved > 0, net * 3 >= (moved - 8_000_000) * 2, net > 200_000 { t.shown = true }
            else if net * 3 < (moved - 8_000_000) { t.shown = false }
            // read to the end and quiet since: some apps keep the file open long after. Reading can run ahead of the
            // network, so the bytes must have left too, or the Mac must have stopped sending. After a minute, nearly all.
            let still = now.timeIntervalSince(t.movedAt), quiet = now.timeIntervalSince(t.busyAt) > Self.gone
            let left = moved + t.owed - net
            if t.shown, t.up.sent >= t.up.size, still > Self.gone, left <= 0 || quiet || (still > 60 && left <= 8_000_000) { t.end(.done, now) }
            // read part of the way, left open for minutes, and the Mac has stopped sending (a chunk read long ago can
            // still be on its way out): whatever the Mac sends later is not this file
            else if t.shown, !t.up.estimated, t.up.sent < t.up.size, still > 120, quiet {
                t.shown = false; t.owed = max(0, left); t.baseOffset = t.up.sent; t.baseSent = netSent
            }
            tracks[k] = t
        }
        for (k, var t) in tracks where seen[k] == nil {
            if let e = t.endedAt {
                if now.timeIntervalSince(e) > Self.keep { tracks[k] = nil }
            } else if now.timeIntervalSince(t.lastSeen) > Self.gone {
                // an estimate is not sure enough to say that an upload broke off
                if !t.shown || (t.up.estimated && t.up.progress < 0.985) { tracks[k] = nil; continue }
                t.end(t.up.progress >= 0.985 ? .done : .stopped, now)
                tracks[k] = t
            }
        }
        // one that is still open after its time is remembered, not shown
        return tracks.values.filter { t in t.shown && t.endedAt.map { now.timeIntervalSince($0) <= Self.keep } ?? true }.map(\.up).sorted { ($0.phase == .running ? 0 : 1, $0.path) < ($1.phase == .running ? 0 : 1, $1.path) }
    }
}

/// Finds the processes that upload files, and what they have open. Also notes JAVE's helper processes, from the same list.
public final class ProcessScanner {
    /// (part of the executable's path, name shown, dedicated uploader)
    static let apps: [(match: String, name: String, dedicated: Bool)] = [
        ("/Google Chrome.app/Contents/MacOS/", "Chrome", false),
        ("/Brave Browser.app/Contents/MacOS/", "Brave", false),
        ("/Comet.app/Contents/MacOS/", "Comet", false),
        ("/ChatGPT Atlas.app/Contents/", "ChatGPT Atlas", false),
        ("/Arc.app/Contents/MacOS/", "Arc", false),
        ("/Microsoft Edge.app/Contents/MacOS/", "Edge", false),
        ("/Firefox.app/Contents/MacOS/", "Firefox", false),
        ("com.apple.WebKit.Networking", "", false)     /* named after the app it works for */,
        ("/MEGAsync.app/Contents/MacOS/MEGA", "MEGA", true),
        ("/Google Drive.app/Contents/MacOS/", "Google Drive", true),
        ("/FTPRush.app/", "FTPRush", true),
        ("/RemoteDrive.app/", "RemoteDrive", true),
        ("/Transmit.app/", "Transmit", true),
        ("/Dropbox.app/", "Dropbox", true),
        ("/Telegram.app/Contents/MacOS/", "Telegram", false),
        ("/WhatsApp.app/Contents/MacOS/", "WhatsApp", false),
        ("/Discord.app/Contents/", "Discord", false),
        ("/rclone", "rclone", true), ("/curl", "curl", true), ("/rsync", "rsync", true),
        ("/scp", "scp", true), ("/sftp", "sftp", true), ("/aws", "aws", true),
    ]
    static let helpers = ["jave-render", "jave-transcribe", "jave-card"]

    private var known: [pid_t: Int] = [:]        // pid → index in apps, -1 for the rest
    private var helperPids: [pid_t: String] = [:]
    private var forgetAt = Date.distantPast
    private let home = NSHomeDirectory()
    public init() {}

    static func appIndex(_ path: String) -> Int {
        apps.firstIndex { a in a.match.hasSuffix("/") || a.match.contains(".") ? path.contains(a.match) : path.hasSuffix(a.match) } ?? -1
    }

    public func scan() -> (files: [OpenFile], helpers: [(name: String, started: Date)]) {
        if Date() > forgetAt { known = [:]; helperPids = [:]; forgetAt = Date().addingTimeInterval(60) }   // pids are reused
        var pids = [pid_t](repeating: 0, count: 8192)
        let count = Int(max(0, ns_all_pids(&pids, 8192)))   // before the prefix: that copies the array
        let live = pids.prefix(count)
        var buf = [CChar](repeating: 0, count: 4096)
        var files: [OpenFile] = []
        var running: [(String, Date)] = []
        for pid in live where pid > 0 {
            if known[pid] == nil {
                let path = ns_pid_path(pid, &buf, 4096) != 0 ? String(cString: buf) : ""
                known[pid] = Self.appIndex(path)
                let exe = (path as NSString).lastPathComponent
                if Self.helpers.contains(exe) { helperPids[pid] = exe }
            }
            if let h = helperPids[pid] {
                let s = ns_pid_start(pid)
                if s > 0 { running.append((h, Date(timeIntervalSince1970: Double(s)))) }
            }
            if let i = known[pid], i >= 0 { files += openFiles(pid, Self.apps[i]) }
        }
        return (files, running)
    }

    private var raw = [ns_open_file_t](repeating: ns_open_file_t(), count: 1024)

    private func openFiles(_ pid: pid_t, _ app: (match: String, name: String, dedicated: Bool)) -> [OpenFile] {
        let n = Int(ns_open_files(pid, &raw, 1024))
        return raw.prefix(n).compactMap { f in
            guard f.read_only != 0, f.size >= 2_000_000 else { return nil }
            let path = withUnsafeBytes(of: f.path) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
            guard Self.isHisFile(path, home: home) else { return nil }
            return OpenFile(path: path, app: app.name.isEmpty ? Apps.identify(pid).name : app.name, offset: f.offset, size: f.size, dedicated: app.dedicated)
        }
    }

    /// A file of the user's, not an app's own data.
    static func isHisFile(_ path: String, home: String) -> Bool {
        if path.contains(".app/") || path.contains("/.") { return false }
        if path.hasPrefix(home + "/Library/") {
            return path.hasPrefix(home + "/Library/CloudStorage/") || path.hasPrefix(home + "/Library/Mobile Documents/")
        }
        return path.hasPrefix(home + "/") || path.hasPrefix("/Volumes/") || path.hasPrefix("/private/tmp/") || path.hasPrefix("/Users/Shared/")
    }
}
