import AppKit
import QCore
import Observation

@MainActor @Observable
final class Model {
    var system = SystemSample()
    var network = NetworkSample()
    var cpuHistory: [Double] = []
    var gpuHistory: [Double] = []
    var ramHistory: [Double] = []
    var downHistory: [Double] = []
    var upHistory: [Double] = []
    var uploads: [Upload] = []
    var jave = JaveStatus()
    var javeHelpers: [Helper] = []
    var disk = DiskSample()
    var battery: Battery?
    var accessories = Accessories()
    var song: Song?
    var artwork: NSImage?
    let agenda = Agenda()
    var limits: ClaudeLimits?
    var limitsConnected = false
    var limitsFailed = false
    /// Waiting to be told; the first is on screen now.
    var notices: [Notice] = []
    var notice: Notice? { expanded ? nil : notices.first }
    var claude: [ClaudeSession] = []
    /// The apps `--demo` calls open.
    var demoRunning: Set<String>?
    var expanded = false {
        didSet {
            guard expanded != oldValue, demoRunning == nil else { return }
            settings = false; focus = nil; netApps = nil; usage = []
            if expanded {
                notices = []
                netReader.start()
                if Prefs.shared.shows(.music) { nowPlaying.start() }
                agenda.refresh()
                refreshLimits()
                Task { apply(await sampler.sample(full: true)) }     // do not wait for the slow closed-notch rhythm
            } else { netReader.stop(); nowPlaying.stop() }
        }
    }
    /// The card that is opened up to fill the panel.
    var focus: Section?
    /// A file dialog is up: a click in it is not a click outside the panel.
    var holdOpen = false
    /// Who is on the internet now, busiest first; nil until measured.
    var netApps: [AppUsage]?
    var usage: [AppUsage] = []
    var hovering = false
    var notch = CGSize(width: 200, height: 32)
    var settings = false

    struct Helper: Identifiable, Equatable { var id: String { name }; var name: String; var count: Int; var started: Date }

    /// What the closed notch says, the most urgent first.
    enum Live: Equatable {
        case upload(Double), transfer(TransferDetector.Direction, Double), jave(Double?), claudeWaiting, claude(Int)
    }
    var live: Live? {
        let prefs = Prefs.shared
        guard prefs.showEars else { return nil }
        if prefs.shows(.upload), let u = uploads.first(where: { $0.phase == .running }) { return .upload(u.progress) }
        if prefs.shows(.net), let d = transfer.current { return .transfer(d, d == .down ? network.down : network.up) }
        if prefs.shows(.jave), let j = jave.jobs.first(where: { $0.progress != nil }) ?? jave.jobs.first { return .jave(j.progress) }
        guard prefs.shows(.claude) else { return nil }
        if claude.contains(where: { $0.state == .waiting }) { return .claudeWaiting }
        let n = claude.filter { $0.state == .working }.count
        return n > 0 ? .claude(n) : nil
    }

    private var transfer = TransferDetector()
    private let sampler = Sampler()
    private let netReader = NetAppsReader()
    private let nowPlaying = NowPlayingReader()
    private let limitsLink = ClaudeLimitsLink()
    private var detector = NoticeDetector()
    private var artData: Data?

    func start() {
        Task {
            while true {
                apply(await sampler.sample(full: expanded))
                try? await Task.sleep(for: .seconds(expanded ? 1 : 2))
            }
        }
        Task {
            let reader = UsageSampler()
            var measured = false
            while true {
                guard expanded, focus.map({ [.cpu, .gpu, .ram, .programs, .disk].contains($0) }) ?? Prefs.shared.shows(.programs) else {
                    measured = false
                    try? await Task.sleep(for: .milliseconds(250))
                    continue
                }
                let u = await reader.read()
                if expanded, measured || usage.isEmpty { usage = u }   // the first reading has memory only; shares need two
                try? await Task.sleep(for: .milliseconds(measured ? 2000 : 700))
                measured = true
            }
        }
        Task {
            while true {
                if expanded, Prefs.shared.shows(.battery) {
                    accessories = await Task.detached { Accessories.read() }.value
                    for _ in 0..<60 where expanded { try? await Task.sleep(for: .seconds(1)) }
                } else { try? await Task.sleep(for: .milliseconds(500)) }
            }
        }
        agenda.start()
        Task { while true { try? await Task.sleep(for: .seconds(60)); agenda.refresh() } }     // events pass and become next
        Task {       // on its own: JAVE can take seconds to answer while it renders
            let client = JaveClient()
            while true {
                let s = await client.status()
                if s != jave { jave = s }
                tell(detector.jave(s))
                try? await Task.sleep(for: .seconds(expanded ? 1 : jave.jobs.isEmpty ? 5 : 2))
            }
        }
    }

    /// Shows each notice for a few seconds, one after the other. While the panel is open everything is in it already.
    func tell(_ new: [Notice]) {
        let wanted = expanded ? [] : new.filter { Prefs.shared.tells($0.kind) }
        guard !wanted.isEmpty else { return }
        let idle = notices.isEmpty
        notices += wanted
        guard idle else { return }
        Task {
            while let n = notices.first {
                try? await Task.sleep(for: .seconds(7))
                while hovering, notices.first?.id == n.id { try? await Task.sleep(for: .milliseconds(300)) }
                if notices.first?.id == n.id { notices.removeFirst() }
            }
        }
    }

    func refreshLimits() {
        guard !demo else { return }
        limitsConnected = limitsLink.connected
        limits = limitsLink.read()
    }
    func toggleLimits() {
        guard !demo else { return }
        do { try limitsConnected ? limitsLink.disconnect() : limitsLink.connect(); limitsFailed = false } catch { limitsFailed = true }
        refreshLimits()
    }

    /// Turning the card on while the panel is open has to start it.
    private func readSong() {
        guard Prefs.shared.shows(.music) else { nowPlaying.stop(); return }
        nowPlaying.start()
        let (s, a) = nowPlaying.current
        if song != s { song = s }
        if artData != a { artData = a; artwork = a.flatMap(NSImage.init(data:)) }
    }

    private func apply(_ s: Sampler.Sample) {
        // told from every reading, also one that came a moment too late to show
        tell(detector.uploads(s.uploads) + detector.claude(s.claude) + detector.events(agenda.events.map { ($0.id, $0.title, $0.start) }))
        guard s.full == expanded else { return }     // measured before the panel opened or closed
        if expanded {
            netApps = netReader.current?.sorted { $0.down + $0.up > $1.down + $1.up }
        }
        if let d = s.disk { disk = d; battery = s.battery; readSong(); if Prefs.shared.shows(.limits) { limits = limitsLink.read() } }
        system = s.system
        network = s.network
        transfer.update(down: s.network.down, up: s.network.up)
        push(&cpuHistory, s.system.cpu); if let g = s.system.gpu { push(&gpuHistory, g) }; push(&ramHistory, s.system.ramFraction)
        push(&downHistory, s.network.down); push(&upHistory, s.network.up)
        if uploads != s.uploads { uploads = s.uploads }
        if claude != s.claude { claude = s.claude }
        let h = Dictionary(grouping: s.helpers, by: \.name).map { Helper(name: $0, count: $1.count, started: $1.map(\.started).min()!) }.sorted { $0.name < $1.name }
        if javeHelpers != h { javeHelpers = h }
    }

    private func push(_ a: inout [Double], _ v: Double) {
        a.append(v)
        if a.count > 60 { a.removeFirst(a.count - 60) }
    }
}

/// All reading happens here, off the main thread.
actor Sampler {
    struct Sample: Sendable {
        var system: SystemSample, network: NetworkSample, uploads: [Upload], claude: [ClaudeSession]
        var helpers: [(name: String, started: Date)]
        var full: Bool
        var disk: DiskSample?, battery: Battery?
    }
    private let system = SystemReader(), network = NetworkReader(), scanner = ProcessScanner()
    private let disk = DiskReader()
    private let tracker = UploadTracker(), claude = ClaudeReader()

    func sample(full: Bool) -> Sample {
        let net = network.read()
        let (files, helpers) = scanner.scan()
        return Sample(system: system.read(full: full), network: net, uploads: tracker.update(files, netSent: network.sent),
                      claude: claude.read(full: full), helpers: helpers, full: full,
                      disk: full ? disk.read() : nil, battery: full ? Battery.read() : nil)
    }
}

actor UsageSampler {
    private let reader = AppUsageReader()
    func read() -> [AppUsage] { reader.read() }
}
