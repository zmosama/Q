import AppKit
import QCore
import Observation
import SwiftUI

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
    let plan = Plan()
    let updater = Updater()
    /// Waiting to be told; the first is on screen now.
    var notices: [Notice] = []
    var notice: Notice? { expanded ? nil : notices.first }
    var claude: [ClaudeSession] = []
    /// The apps `--demo` calls open.
    var demoRunning: Set<String>?
    var expanded = false {
        didSet {
            guard expanded != oldValue else { return }
            // only on the way in: the panel is still drawn while it fades out, and would change under his eyes
            if expanded { settings = false; focus = nil; changelog = false; compact = Prefs.shared.smallFirst; fit = compact ? 1 : fullFit }
            guard demoRunning == nil else { return }
            netApps = nil; usage = []
            whileOpen.forEach { $0.cancel() }; whileOpen = []
            if expanded {
                // a click on a notice opens its own card straight away; anything else opens on everything or on the short panel
                held = Array(notices.dropFirst()); notices = []; lookedAt = []
                Task { sawFull() }
                Section.look()
                // read only while open, unless it is pinned: old points would join on as if they were a moment ago
                if !(Prefs.shared.showEars && Prefs.shared.pinned.contains(.gpu)) { gpuHistory = [] }
                netReader.start()
                if Prefs.shared.shows(.music) { nowPlaying.start() }
                agenda.refresh()
                plan.refresh(olderThan: limitsAge)
                whileOpen = [watchUsage(), watchAccessories()]
                Task { apply(await sampler.sample(full: true)) }     // do not wait for the slow closed-notch rhythm
            } else {
                netReader.stop(); nowPlaying.stop()
                let waiting = held
                held = []
                tell(waiting.compactMap { n in
                    if let s = n.kind.section, lookedAt.contains(s) { return nil }
                    if n.kind == .claudeWaiting, !claude.contains(where: { $0.state == .waiting }) { return nil }
                    // an event's notice says how long is left, and that was a while ago
                    return n.start.map { Notice.event(n.detail, start: $0) } ?? n
                })
            }
        }
    }
    /// The card that is opened up to fill the panel.
    var focus: Section? { didSet { if let focus { compact = false; lookedAt.insert(focus) } else { Task { sawFull() } } } }
    /// Notices that were waiting their turn when the panel opened or came up behind something else, and what he has
    /// looked at since. One that was neither shown nor about what he opened is told when the panel closes.
    @ObservationIgnored private var held: [Notice] = []
    @ObservationIgnored private var lookedAt: Set<Section> = []
    /// The whole panel is in front, and everything that happened is in it: nothing is left to tell. Asked a moment
    /// after each change, because a button changes two of these one after the other.
    private func sawFull() { if expanded, focus == nil, !compact, !changelog, !settings { held = [] } }
    /// The short panel: the vital figures and whatever is going on now.
    var compact = false { didSet { if compact != oldValue { fit = compact ? 1 : fullFit }; if !compact { Task { sawFull() } } } }
    /// The list of what changed in each version is showing.
    var changelog = false { didSet { if changelog { compact = false } else { Task { sawFull() } } } }
    /// Goes round twice a minute: a figure that counts down to an event has nothing else to tell it that time passed.
    private(set) var clock = 0
    /// A file dialog is up: a click in it is not a click outside the panel.
    var holdOpen = false
    /// Who is on the internet now, busiest first; nil until measured.
    var netApps: [AppUsage]?
    var usage: [AppUsage] = []
    var hovering = false
    var notch = CGSize(width: 200, height: 32)
    /// How tall the open panel may be on this screen, and how far it is drawn down to stay inside that: 1 nearly
    /// always, less on a small screen with every card on. Nothing scrolls and nothing is cut off.
    var room: CGFloat = 960
    private(set) var fit: CGFloat = 1
    /// What the whole panel last needed: it starts from there the next time, and the short one from full size.
    @ObservationIgnored private var fullFit: CGFloat = 1
    /// `height` is the panel's own, as laid out now. Its top row is as tall as the notch whatever the scale.
    func fit(height: CGFloat) {
        let rest = height - notch.height / fit
        let k = rest > 0 ? min(1, max(0.5, (room - notch.height) / rest)) : 1
        if abs(k - fit) > 0.004 { fit = k }
        if !compact, focus == nil, !settings, !changelog { fullFit = fit }
    }
    var settings = false { didSet { if settings { compact = false } else { Task { sawFull() } } } }

    struct Helper: Identifiable, Equatable { var id: String { name }; var name: String; var count: Int; var started: Date }

    /// What the closed notch says, the most urgent first.
    enum Live: Equatable {
        case upload(Double), transfer(TransferDetector.Direction, Double), jave(Double?), claudeWaiting, claude(Int)
        var section: Section {
            switch self {
            case .upload: .upload
            case .transfer: .net
            case .jave: .jave
            case .claudeWaiting, .claude: .claude
            }
        }
    }
    var live: Live? {
        let prefs = Prefs.shared
        guard prefs.showEars else { return nil }
        if prefs.shows(.upload), let u = uploads.first(where: { $0.phase == .running }) { return .upload(u.progress) }
        if prefs.shows(.net), let d = direction { return .transfer(d, d == .down ? network.down : network.up) }
        if prefs.shows(.jave), let j = jave.jobs.first(where: { $0.progress != nil }) ?? jave.jobs.first { return .jave(j.progress) }
        guard prefs.shows(.claude) else { return nil }
        if claude.contains(where: { $0.state == .waiting }) { return .claudeWaiting }
        let n = claude.filter { $0.state == .working }.count
        return n > 0 ? .claude(n) : nil
    }

    /// One card's figure, small enough for beside the notch.
    struct Glance: Equatable, Identifiable { var id: Section; var icon: String; var tint: Color; var text: String }

    /// nil when the card has nothing to say now: no upload running, no event today.
    func glance(_ s: Section) -> Glance? {
        func g(_ icon: String, _ text: String, _ tint: Color? = nil) -> Glance { Glance(id: s, icon: icon, tint: tint ?? s.tint, text: text) }
        switch s {
        case .cpu: return g("cpu", percent(system.cpu))
        case .gpu: return system.gpu.map { g("cube.fill", percent($0)) }
        case .ram: return g("memorychip", percent(system.ramFraction), system.ramPressure >= 4 ? Ink.critical : nil)
        case .net:
            guard network.link != .none else { return g("wifi.slash", "", Ink.critical) }
            let up = network.up > network.down
            return g(up ? "arrow.up" : "arrow.down", tinySpeed(max(network.up, network.down)), up ? Tint.claude : Tint.net)
        case .upload: return uploads.first { $0.phase == .running }.map { g("arrow.up.circle.fill", percent($0.progress)) }
        case .jave: return (jave.jobs.first { $0.progress != nil } ?? jave.jobs.first).map { g("film", $0.progress.map(percent) ?? "…") }
        case .claude:
            if claude.contains(where: { $0.state == .waiting }) { return g("exclamationmark.bubble.fill", "!", Ink.warning) }
            let n = claude.filter { $0.state == .working }.count
            return n > 0 ? g("sparkle", "\(n)") : nil
        case .limits:
            guard let w = plan.limits?.session else { return nil }
            // old figures that could not be renewed: marked as such, and not a nought once the window has started over
            if plan.stale { return g("hourglass", (w.resets.map { $0 <= Date() } ?? false) ? "—" : percent(w.now()), Ink.warning) }
            let v = w.now()
            return g("hourglass", percent(v), v >= 0.95 ? Ink.critical : v >= 0.8 ? Ink.warning : nil)
        case .disk: return disk.volumes.first.map { g("internaldrive", percent($0.used), $0.used > 0.97 ? Ink.critical : nil) }
        case .battery: return battery.map { g($0.charging ? "battery.100percent.bolt" : "battery.75percent", percent($0.level), !$0.plugged && $0.level <= 0.2 ? Ink.critical : nil) }
        case .calendar:
            _ = clock
            guard let e = agenda.events.first(where: { $0.start > Date() }), e.start.timeIntervalSinceNow < 12 * 3600 else { return nil }
            let m = Int((e.start.timeIntervalSinceNow / 60).rounded(.up))
            return g("calendar", m < 60 ? "\(m)m" : "\(m / 60)h")
        case .apps, .programs, .music: return nil
        }
    }

    /// What the closed notch shows once he has pinned cards there: those with something to say, then whatever is urgent.
    /// nil while nothing is pinned, and the notch speaks only when something happens.
    var glances: [Glance]? {
        let prefs = Prefs.shared
        guard prefs.showEars, !prefs.pinned.isEmpty else { return nil }
        var out = Array(Section.pinnable.filter(prefs.pinned.contains).compactMap(glance).prefix(4))
        // what is happening now is never crowded out: it takes the last place
        if let l = live, !out.contains(where: { $0.id == l.section }), let g = glance(l.section) { out = Array(out.prefix(3)) + [g] }
        return out
    }

    /// How far the closed notch reaches out on each side.
    var earWidth: CGFloat {
        guard let g = glances else { return live == nil ? 0 : NotchController.ear }
        return g.isEmpty ? 0 : CGFloat(max(1, (g.count + 1) / 2)) * NotchController.ear
    }

    @ObservationIgnored private var transfer = TransferDetector()
    /// Which way a transfer is going. Stored apart from the detector, which changes at every reading: the closed notch
    /// is drawn again only when this does.
    private var direction: TransferDetector.Direction?
    @ObservationIgnored private var whileOpen: [Task<Void, Never>] = []
    @ObservationIgnored private var accessoriesAt = Date.distantPast
    private let usageSampler = UsageSampler()
    /// How old the plan's figures may get. Asking starts the whole of Claude Code, and the figures only move while it works.
    private var limitsAge: TimeInterval { focus == .limits || claude.contains { $0.state == .working } ? 120 : 600 }
    private let sampler = Sampler()
    private let netReader = NetAppsReader()
    private let nowPlaying = NowPlayingReader()
    private var detector = NoticeDetector()
    private var artData: Data?

    func start() {
        Task {
            while true {
                let pins = Prefs.shared.showEars ? Prefs.shared.pinned : []      // their figures are wanted while it is shut too
                apply(await sampler.sample(full: expanded, gpu: pins.contains(.gpu), disk: pins.contains(.disk), battery: pins.contains(.battery)))
                try? await Task.sleep(for: .seconds(expanded ? 1 : 2))
            }
        }
        agenda.start()
        Task.detached { OldStatusLine().restore() }
        Task {      // events pass and become next
            while true {
                try? await Task.sleep(for: .seconds(30))
                clock &+= 1
                if clock % 2 == 0 { agenda.refresh() }
            }
        }
        Task {       // on its own: JAVE can take seconds to answer while it renders
            let client = JaveClient()
            while true {
                guard Section.available.contains(.jave) else { try? await Task.sleep(for: .seconds(30)); continue }
                let s = await client.status()
                if s != jave { jave = s }
                tell(detector.jave(s))
                try? await Task.sleep(for: .seconds(expanded ? 1 : jave.jobs.isEmpty ? 5 : 2))
            }
        }
    }

    /// What each app uses, while the panel is open and a card wants it: the main screen's four rows can wait longer
    /// than an opened card's list.
    private func watchUsage() -> Task<Void, Never> {
        Task {
            var measured = false
            while !Task.isCancelled {
                guard focus.map({ [.cpu, .gpu, .ram, .programs, .disk].contains($0) }) ?? Prefs.shared.shows(.programs) else {
                    measured = false
                    try? await Task.sleep(for: .milliseconds(400))
                    continue
                }
                let u = await usageSampler.read()
                guard !Task.isCancelled else { return }
                if measured || usage.isEmpty { usage = u }      // the first reading has memory only; shares need two
                try? await Task.sleep(for: .milliseconds(!measured ? 700 : focus == nil ? 4000 : 2000))
                measured = true
            }
        }
    }

    /// Battery health and accessory levels, from a program that takes a moment: once a minute at most.
    private func watchAccessories() -> Task<Void, Never> {
        Task {
            while !Task.isCancelled {
                if Prefs.shared.shows(.battery), -accessoriesAt.timeIntervalSinceNow >= 60 {
                    accessoriesAt = Date()
                    accessories = await Task.detached { Accessories.read() }.value
                }
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }

    /// Shows each notice for a few seconds, one after the other. While the whole panel is open everything is in it
    /// already; behind the short panel or an opened card, what that does not show waits until the panel closes.
    func tell(_ new: [Notice]) {
        let wanted = new.filter { Prefs.shared.tells($0.kind) }
        guard !wanted.isEmpty else { return }
        if expanded {
            if focus != nil || settings || changelog { held += wanted.filter { $0.kind.section == nil || $0.kind.section != focus } }
            else if compact { held += wanted.filter { $0.kind == .claudeDone || $0.kind == .jave } }   // the rest is in the strip
            return
        }
        let idle = notices.isEmpty
        notices += wanted
        guard idle else { return }
        Task {
            while let n = notices.first {
                try? await Task.sleep(for: .seconds(7))
                // it waits while he points at it, but not for a pointer that was left there
                for _ in 0..<60 where hovering && notices.first?.id == n.id { try? await Task.sleep(for: .milliseconds(300)) }
                if notices.first?.id == n.id { notices.removeFirst() }
            }
        }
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
            netReader.start()       // again if it died; nothing when it is running
            netApps = netReader.current?.sorted { $0.down + $0.up > $1.down + $1.up }
        }
        if let d = s.disk, disk != d { disk = d }
        if s.power, battery != s.battery { battery = s.battery }
        if expanded { readSong(); plan.refresh(olderThan: limitsAge) }
        else if Prefs.shared.showEars, Prefs.shared.pinned.contains(.limits) { plan.refresh(olderThan: 600) }
        system = s.system
        network = s.network
        transfer.update(down: s.network.down, up: s.network.up)
        if direction != transfer.current { direction = transfer.current }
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
        /// The battery was read; a Mac without one reads as nil.
        var power: Bool
    }
    private let system = SystemReader(), network = NetworkReader(), scanner = ProcessScanner()
    private let disk = DiskReader()
    private let tracker = UploadTracker(), claude = ClaudeReader()

    func sample(full: Bool, gpu: Bool = false, disk wantDisk: Bool = false, battery: Bool = false) -> Sample {
        let net = network.read(full: full)
        let (files, helpers) = scanner.scan()
        let sys = system.read(full: full, gpu: gpu)
        var power = full || battery ? Battery.read() : nil
        if power?.temp == nil { power?.temp = sys.batteryTemp }     // newer macOS keeps it from the registry
        return Sample(system: sys, network: net, uploads: tracker.update(files, netSent: network.sent),
                      claude: claude.read(full: full), helpers: helpers, full: full,
                      disk: full || wantDisk ? disk.read() : nil, battery: power, power: full || battery)
    }
}

actor UsageSampler {
    private let reader = AppUsageReader()
    func read() -> [AppUsage] { reader.read() }
}
