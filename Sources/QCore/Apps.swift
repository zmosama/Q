import CSensors
import Foundation
import IOKit

/// One app with all its helper processes added together.
public struct AppUsage: Identifiable, Equatable, Sendable {
    public var id: String { name.lowercased() }
    public var name: String
    public var path: String              // the .app, for its icon; empty for a command-line tool
    public var cpu = 0.0                 // 1 = one core, as in Activity Monitor
    public var memory: UInt64 = 0
    public var gpu = 0.0                 // share of the GPU's time
    public var disk = 0.0                // bytes per second, reading and writing
    public var down = 0.0, up = 0.0      // bytes per second
    public init(name: String, path: String, down: Double = 0, up: Double = 0) { self.name = name; self.path = path; self.down = down; self.up = up }
}

public enum Apps {
    /// The app a process belongs to: "Chrome Helper" is Google Chrome, a WebKit helper is the app it works for.
    public static func identify(_ pid: pid_t) -> (name: String, path: String) {
        var p = path(pid)
        if p.hasPrefix("/System/"), p.contains(".xpc/") { p = path(ns_responsible_pid(pid)) }
        return name(p)
    }

    static func path(_ pid: pid_t) -> String {
        var buf = [CChar](repeating: 0, count: 4096)
        return ns_pid_path(pid, &buf, 4096) != 0 ? String(cString: buf) : ""
    }

    static func name(_ path: String) -> (name: String, path: String) {
        if let r = path.range(of: ".app/") {
            let app = String(path[..<r.lowerBound])
            let name = (app as NSString).lastPathComponent
            return (name == "claude" ? "Claude" : name, app + ".app")   // Claude Code's own bundle
        }
        if path.contains("/claude/versions/") { return ("Claude", "") }     // the command-line one is named after its version
        return ((path as NSString).lastPathComponent, "")
    }

    static func merge(_ all: [AppUsage]) -> [AppUsage] {
        Dictionary(grouping: all, by: \.id).values.map { g in
            var a = g.first { !$0.path.isEmpty } ?? g[0]
            a.cpu = g.reduce(0) { $0 + $1.cpu }; a.memory = g.reduce(0) { $0 + $1.memory }; a.gpu = g.reduce(0) { $0 + $1.gpu }
            a.disk = g.reduce(0) { $0 + $1.disk }
            a.down = g.reduce(0) { $0 + $1.down }; a.up = g.reduce(0) { $0 + $1.up }
            return a
        }
    }
}

/// CPU, memory and GPU of every app. `ps` because it may read the system's processes too; this app may not.
public final class AppUsageReader {
    private var last: (at: Date, cpu: [pid_t: Double], gpu: [pid_t: Double], disk: [pid_t: UInt64])?
    public init() {}

    public func read() -> [AppUsage] {
        let p = Process(), pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: "/bin/ps")
        p.arguments = ["-Axo", "pid=,time=,rss=,comm="]
        p.standardOutput = pipe
        guard (try? p.run()) != nil else { return [] }
        let text = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        p.waitUntilExit()

        let now = Date(), gpu = gpuSeconds()
        // a reading from an earlier opening would average over all the time the panel was shut
        if let l = last, now.timeIntervalSince(l.at) > 12 { last = nil }
        let dt = last.map { max(0.2, now.timeIntervalSince($0.at)) } ?? 0
        var cpu: [pid_t: Double] = [:], disk: [pid_t: UInt64] = [:]
        var out: [AppUsage] = []
        for line in text.split(separator: "\n") {
            let f = line.split(maxSplits: 3, omittingEmptySubsequences: true) { $0 == " " }
            guard f.count == 4, let pid = pid_t(f[0]), let rss = UInt64(f[2]) else { continue }
            let t = Self.seconds(f[1])
            cpu[pid] = t
            var real: UInt64 = 0, io: UInt64 = 0
            ns_usage(pid, &real, &io)
            disk[pid] = io
            var path = String(f[3])
            if path.hasPrefix("/System/"), path.contains(".xpc/") { path = Apps.path(ns_responsible_pid(pid)) }
            let who = Apps.name(path)
            guard !who.name.isEmpty else { continue }
            var a = AppUsage(name: who.name, path: who.path)
            a.memory = real > 0 ? real : rss * 1024
            if let l = last {
                if let c = l.cpu[pid], t >= c { a.cpu = (t - c) / dt }
                if let g = gpu[pid], let c = l.gpu[pid], g >= c { a.gpu = (g - c) / dt }
                if let c = l.disk[pid], io >= c { a.disk = Double(io - c) / dt }
            }
            out.append(a)
        }
        last = (now, cpu, gpu, disk)
        return Apps.merge(out)
    }

    /// ps time: [[dd-]hh:]mm:ss.cc
    static func seconds(_ s: Substring) -> Double {
        let d = s.split(separator: "-")
        let clock = d.last!.split(separator: ":").reduce(0.0) { $0 * 60 + (Double($1) ?? 0) }
        return clock + (d.count == 2 ? (Double(d[0]) ?? 0) * 86400 : 0)
    }

    /// GPU time each process has used, from the driver's per-client records.
    private func gpuSeconds() -> [pid_t: Double] {
        var out: [pid_t: Double] = [:]
        _ = SystemReader.accelerator { gpu -> Bool? in
            var it: io_iterator_t = 0
            guard IORegistryEntryGetChildIterator(gpu, kIOServicePlane, &it) == KERN_SUCCESS else { return nil }
            defer { IOObjectRelease(it) }
            while case let c = IOIteratorNext(it), c != 0 {
                defer { IOObjectRelease(c) }
                guard let who = IORegistryEntryCreateCFProperty(c, "IOUserClientCreator" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String,
                      let pid = pid_t(who.dropFirst(4).prefix { $0 != "," }),
                      let use = IORegistryEntryCreateCFProperty(c, "AppUsage" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? [[String: Any]] else { continue }
                out[pid, default: 0] += use.reduce(0) { $0 + (($1["accumulatedGPUTime"] as? NSNumber)?.doubleValue ?? 0) } / 1e9
            }
            return nil
        }
        return out
    }
}

/// Who is using the network: macOS's own `nettop`, running only while the panel is open. `external` leaves out traffic inside the Mac.
public final class NetAppsReader: @unchecked Sendable {
    private let lock = NSLock()
    private var apps: [AppUsage] = []
    private var ready = false
    private var child: (pid: pid_t, master: Int32)?
    public init() {}

    /// nil until the first full interval has been measured.
    public var current: [AppUsage]? { lock.withLock { ready ? apps : nil } }

    public func start() {
        lock.withLock {
            guard child == nil else { return }
            var pid: pid_t = 0
            let args = ["nettop", "-P", "-t", "external", "-L", "0", "-s", "1", "-x", "-d", "-J", "bytes_in,bytes_out"]
            var argv: [UnsafeMutablePointer<CChar>?] = args.map { strdup($0) } + [nil]
            defer { argv.forEach { free($0) } }
            let master = ns_spawn_on_terminal("/usr/bin/nettop", &argv, &pid)
            guard master >= 0 else { return }
            child = (pid, master)
            let started = pid
            Thread.detachNewThread { [weak self] in
                Self.pump(master, started, { self?.publish($0, from: started) }, ended: { self?.ended(started) })
            }
        }
    }

    public func stop() {
        lock.withLock {
            if let c = child { kill(c.pid, SIGKILL) }    // the pump sees the end, closes and reaps
            child = nil; ready = false; apps = []
        }
    }

    private func publish(_ a: [AppUsage], from pid: pid_t) {
        lock.withLock { if child?.pid == pid { apps = a; ready = true } }
    }

    /// It ended by itself: forget it before it is reaped, so `stop` never signals a pid that may be someone else's by
    /// then, and the next reading starts another.
    private func ended(_ pid: pid_t) {
        lock.withLock { if child?.pid == pid { child = nil; ready = false; apps = [] } }
    }

    /// False when nettop is not running: it was never started, was stopped, or died.
    public var running: Bool { lock.withLock { child != nil } }

    private static func pump(_ fd: Int32, _ pid: pid_t, _ publish: ([AppUsage]) -> Void, ended: () -> Void) {
        var parser = NettopParser()
        var names: [pid_t: (name: String, path: String)] = [:]
        var buf = [UInt8](repeating: 0, count: 65536)
        while case let n = read(fd, &buf, buf.count), n > 0 {
            for block in parser.feed(buf[0..<n], at: Date()) {
                publish(Apps.merge(block.compactMap { row in
                    if names[row.pid] == nil {
                        let who = Apps.identify(row.pid)
                        names[row.pid] = who.name.isEmpty ? (row.name, "") : who
                    }
                    let who = names[row.pid]!
                    return AppUsage(name: who.name, path: who.path, down: row.down, up: row.up)
                }))
            }
        }
        ended()
        close(fd)
        var status: Int32 = 0
        waitpid(pid, &status, 0)
    }
}

/// nettop's CSV: a header line, then `name.pid,bytes in,bytes out,` for every process, again every second.
struct NettopParser {
    struct Row: Equatable { var name: String, pid: pid_t, down: Double, up: Double }
    private var rest: [UInt8] = []
    private var rows: [Row] = []
    private var headers = 0
    private var started = Date()

    mutating func feed(_ bytes: ArraySlice<UInt8>, at now: Date) -> [[Row]] {
        rest += bytes
        var out: [[Row]] = []
        while let nl = rest.firstIndex(of: 10) {
            let line = String(decoding: rest[..<nl], as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            rest.removeSubrange(...nl)
            if line.contains("bytes_in") {
                let dt = max(0.5, now.timeIntervalSince(started))
                // the first block is totals since each process began, not a rate
                if headers >= 2 { out.append(rows.map { Row(name: $0.name, pid: $0.pid, down: $0.down / dt, up: $0.up / dt) }) }
                headers += 1; rows = []; started = now
                continue
            }
            let f = line.split(separator: ",", omittingEmptySubsequences: false)
            guard f.count >= 3, let down = Double(f[f.count - 3 + (f.last!.isEmpty ? 0 : 1)]), let up = Double(f[f.count - 2 + (f.last!.isEmpty ? 0 : 1)]),
                  down + up > 0, let dot = f[0].lastIndex(of: "."), let pid = pid_t(f[0][f[0].index(after: dot)...]) else { continue }
            rows.append(Row(name: String(f[0][..<dot]), pid: pid, down: down, up: up))
        }
        return out
    }
}
