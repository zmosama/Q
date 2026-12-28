import Foundation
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
    var claude: [ClaudeSession] = []
    /// The apps `--demo` calls open.
    var demoRunning: Set<String>?
    var expanded = false {
        didSet {
            guard expanded != oldValue, demoRunning == nil else { return }
            settings = false; focus = nil; netApps = nil; usage = []
            if expanded {
                netReader.start()
                Task { apply(await sampler.sample(full: true)) }     // do not wait for the slow closed-notch rhythm
            } else { netReader.stop() }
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
                guard expanded, focus.map({ [.cpu, .gpu, .ram, .programs].contains($0) }) ?? Prefs.shared.shows(.programs) else {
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
        Task {       // on its own: JAVE can take seconds to answer while it renders
            let client = JaveClient()
            while true {
                let s = await client.status()
                if s != jave { jave = s }
                try? await Task.sleep(for: .seconds(expanded ? 1 : jave.jobs.isEmpty ? 5 : 2))
            }
        }
    }

    private func apply(_ s: Sampler.Sample) {
        guard s.full == expanded else { return }     // measured before the panel opened or closed
        if expanded {
            netApps = netReader.current?.sorted { $0.down + $0.up > $1.down + $1.up }
        }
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
    }
    private let system = SystemReader(), network = NetworkReader(), scanner = ProcessScanner()
    private let tracker = UploadTracker(), claude = ClaudeReader()

    func sample(full: Bool) -> Sample {
        let net = network.read()
        let (files, helpers) = scanner.scan()
        return Sample(system: system.read(full: full), network: net, uploads: tracker.update(files, netSent: network.sent),
                      claude: claude.read(full: full), helpers: helpers, full: full)
    }
}

actor UsageSampler {
    private let reader = AppUsageReader()
    func read() -> [AppUsage] { reader.read() }
}
