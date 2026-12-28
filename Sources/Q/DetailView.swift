import AppKit
import QCore
import SwiftUI

/// One card opened up to fill the panel. A click anywhere on it puts it back.
struct DetailCard: View {
    var section: Section
    var model: Model

    var body: some View {
        Card(tint: section.tint, active: true) {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    HStack(spacing: 7) {
                        Image(systemName: section.icon).symbolRenderingMode(.monochrome)
                        Text(tr(section.title))
                    }
                    .font(.system(size: 15, weight: .semibold)).foregroundStyle(section.tint)
                    Spacer()
                    if Section.pinnable.contains(section) {
                        Chip(title: tr("Beside the notch", "جنب النوتش"), icon: "pin", tint: section.tint, on: Prefs.shared.pinned.contains(section)) { Prefs.shared.pin(section) }
                    }
                    if section == .claude { Chip(title: tr("Open Claude", "افتح كلود"), icon: "arrow.up.forward.app", tint: Tint.claude, on: false) { openApp("com.anthropic.claudefordesktop") } }
                    Image(systemName: "arrow.down.right.and.arrow.up.left").font(.system(size: 12, weight: .semibold)).foregroundStyle(Ink.secondary)
                        .accessibilityLabel(tr("Back", "رجوع"))
                }
                content
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .contentShape(Rectangle())
        .onTapGesture { model.focus = nil }
    }

    private func openApp(_ id: String) {
        if let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) { NSWorkspace.shared.openApplication(at: u, configuration: .init()) }
    }

    @ViewBuilder private var content: some View {
        switch section {
        case .cpu: cpu
        case .gpu: gpu
        case .ram: ram
        case .net, .apps: net
        case .upload: UploadList(uploads: model.uploads, senders: (model.netApps ?? []).filter { $0.up >= 50_000 }.sorted { $0.up > $1.up })
        case .jave: JaveDetail(model: model)
        case .programs: ProgramRows(model: model, limit: 14, detailed: true)
        case .claude: ClaudeDetail(sessions: model.claude)
        case .limits: LimitsDetail(plan: model.plan)
        case .disk: DiskDetail(model: model)
        case .battery: BatteryDetail(battery: model.battery, accessories: model.accessories)
        case .music: MusicDetail(model: model)
        case .calendar: CalendarDetail(agenda: model.agenda)
        }
    }

    // MARK: Processor, GPU, memory

    @ViewBuilder private var cpu: some View {
        let s = model.system
        Facts([(tr("In use", "الاستهلاك"), percent(s.cpu)), (tr("Average temperature", "متوسط الحرارة"), degrees(s.cpuTemp)),
               (tr("Hottest spot", "أسخن نقطة"), degrees(s.cpuTempMax)), (tr("Cores", "الأنوية"), "\(s.cores.count)")])
        Spark(series: [(model.cpuHistory, section.tint)], top: 1).frame(height: 60)
        HStack(alignment: .bottom, spacing: 5) {
            ForEach(Array(s.cores.enumerated()), id: \.offset) { _, v in
                GeometryReader { g in
                    ZStack(alignment: .bottom) {
                        RoundedRectangle(cornerRadius: 4).fill(Ink.track)
                        RoundedRectangle(cornerRadius: 4).fill(section.tint).frame(height: max(3, g.size.height * v))
                    }
                }
            }
        }
        .frame(height: 44)
        .animation(.easeOut(duration: 0.4), value: s.cores)
        .accessibilityLabel(tr("Load of each core", "حمل كل نواة"))
        UsageList(title: tr("Using the most", "أكتر برامج بتستهلك"), apps: model.usage, tint: section.tint, by: \.cpu) { percentOfCore($0.cpu) }
        Text(tr("100% is one full core.", "100% يعني نواة كاملة.")).font(.system(size: 11)).foregroundStyle(Ink.muted)
    }

    @ViewBuilder private var gpu: some View {
        let s = model.system
        Facts([(tr("In use", "الاستهلاك"), s.gpu.map(percent) ?? "—"), (tr("Temperature", "الحرارة"), degrees(s.gpuTemp)),
               (tr("Memory in use", "الذاكرة المستخدمة"), s.gpuMemory.map { memory($0) } ?? "—"), (tr("Cores", "الأنوية"), SystemReader.gpuCores.map(String.init) ?? "—")])
        Spark(series: [(model.gpuHistory, section.tint)], top: 1).frame(height: 60)
        UsageList(title: tr("Using the most", "أكتر برامج بتستهلك"), apps: model.usage, tint: section.tint, by: \.gpu) { percentOfCore($0.gpu) }
    }

    @ViewBuilder private var ram: some View {
        let s = model.system
        Facts([(tr("Used", "المستخدم"), memory(s.ramUsed)), (tr("Total", "الإجمالي"), memory(s.ramTotal)), (tr("Temperature", "الحرارة"), degrees(s.ramTemp)),
               (tr("Pressure", "الضغط"), s.ramPressure >= 4 ? tr("Critical", "حرج") : s.ramPressure >= 2 ? tr("High", "عالي") : tr("Normal", "طبيعي"))])
        Facts([(tr("Apps", "البرامج"), memory(s.ramApp)), (tr("System (wired)", "النظام"), memory(s.ramWired)),
               (tr("Compressed", "مضغوط"), memory(s.ramCompressed)), (tr("Cached files", "ملفات مؤقتة"), memory(s.ramCached)), (tr("Swap", "Swap"), memory(s.swap))])
        UsageList(title: tr("Using the most", "أكتر برامج بتستهلك"), apps: model.usage, tint: section.tint, by: { Double($0.memory) }) { memory($0.memory) }
    }

    // MARK: Network

    @ViewBuilder private var net: some View {
        let n = model.network
        Facts([(tr("Connection", "الاتصال"), n.link == .wifi ? n.ssid ?? tr("Wi-Fi", "واي فاي") : n.link == .cable ? tr("Cable", "كابل") : tr("Offline", "مفيش نت")),
               (tr("Adapter", "الكارت"), n.name.isEmpty ? "—" : n.name), (tr("Link speed", "سرعة التوصيلة"), n.linkSpeed > 0 ? linkSpeed(n.linkSpeed) : "—"),
               (tr("Address", "العنوان"), n.address.isEmpty ? "—" : n.address), ("VPN", n.vpn ? tr("On", "شغال") : tr("Off", "مقفول"))])
        HStack(spacing: 18) {
            Rate(icon: "arrow.down", value: n.down, color: Tint.net)
            Rate(icon: "arrow.up", value: n.up, color: Tint.claude)
        }
        .scaleEffect(1.25, anchor: .leading)
        Spark(series: [(model.downHistory, Tint.net), (model.upHistory, Tint.claude)],
              top: max(100_000, (model.downHistory + model.upHistory).max() ?? 0)).frame(height: 60)
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                ListTitle(tr(Section.apps.title))
                Spacer()
                Text(tr("Download", "داونلود")).frame(width: 100, alignment: .trailing)
                Text(tr("Upload", "أبلود")).frame(width: 100, alignment: .trailing)
            }
            .font(.system(size: 11)).foregroundStyle(Ink.muted)
            if let apps = model.netApps {
                if apps.isEmpty { Text(tr("Nothing right now", "محدش دلوقتي")).font(.system(size: 12)).foregroundStyle(Ink.muted) }
                ForEach(apps.prefix(10)) { a in
                    HStack(spacing: 7) {
                        AppIcon(path: a.path)
                        Text(verbatim: a.name).font(.system(size: 13)).lineLimit(1)
                        Spacer()
                        Rate(icon: "arrow.down", value: a.down, color: Tint.net).frame(width: 100, alignment: .trailing)
                        Rate(icon: "arrow.up", value: a.up, color: Tint.claude).frame(width: 100, alignment: .trailing)
                    }
                }
            } else { ProgressView().controlSize(.small) }
        }
    }
}

struct Facts: View {
    var items: [(String, String)]
    init(_ items: [(String, String)]) { self.items = items }
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ForEach(items, id: \.0) { i in
                VStack(alignment: .leading, spacing: 2) {
                    Text(i.0).font(.system(size: 11)).foregroundStyle(Ink.secondary)
                    Text(verbatim: i.1).font(.system(size: 17, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.6)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

struct ListTitle: View {
    var text: String
    init(_ t: String) { text = t }
    var body: some View { Text(text).font(.system(size: 12, weight: .semibold)).foregroundStyle(Ink.secondary) }
}

struct UsageList: View {
    var title: String
    var apps: [AppUsage]
    var tint: Color
    var by: (AppUsage) -> Double
    var value: (AppUsage) -> String
    var body: some View {
        let top = apps.filter { by($0) > 0 }.sorted { by($0) > by($1) }.prefix(8)
        VStack(alignment: .leading, spacing: 8) {
            ListTitle(title)
            if apps.isEmpty { ProgressView().controlSize(.small) }
            ForEach(top) { a in
                HStack(spacing: 7) {
                    AppIcon(path: a.path)
                    Text(verbatim: a.name).font(.system(size: 13)).lineLimit(1).frame(width: 210, alignment: .leading)
                    Bar(fraction: by(a) / max(by(top[0]), .leastNonzeroMagnitude), color: tint)
                    Text(verbatim: value(a)).font(.system(size: 13, weight: .semibold)).monospacedDigit().frame(width: 80, alignment: .trailing)
                }
            }
        }
    }
}

struct UploadList: View {
    var uploads: [Upload]
    var senders: [AppUsage]
    var body: some View {
        if uploads.isEmpty { Text(tr("No file is uploading", "مفيش ملف بيترفع دلوقتي")).font(.system(size: 13)).foregroundStyle(Ink.secondary) }
        ForEach(uploads) { u in
            VStack(alignment: .leading, spacing: 4) {
                UploadRow(upload: u)
                FilePath(((u.path as NSString).deletingLastPathComponent as NSString).abbreviatingWithTildeInPath)
            }
        }
        if !senders.isEmpty {
            ListTitle(tr("Sending the most right now", "أكتر برامج بترفع دلوقتي"))
            ForEach(senders.prefix(5)) { a in
                HStack(spacing: 7) {
                    AppIcon(path: a.path)
                    Text(verbatim: a.name).font(.system(size: 13))
                    Spacer()
                    Rate(icon: "arrow.up", value: a.up, color: Tint.upload)
                }
            }
        }
    }
}

struct FilePath: View {
    var path: String
    init(_ p: String) { path = p }
    var body: some View {
        Label { Text(verbatim: "\u{2066}\(path)\u{2069}") } icon: { Image(systemName: "folder") }
            .font(.system(size: 11)).foregroundStyle(Ink.muted).lineLimit(1).truncationMode(.middle)
    }
}

struct JaveDetail: View {
    var model: Model
    var body: some View {
        let j = model.jave
        JaveStatusView(model: model, jobLimit: 8)
        if j.project != nil {
            Facts([(tr("Shots", "اللقطات"), "\(j.shots)"), (tr("Renders", "الرندرات"), "\(j.renders)"),
                   (tr("Length", "المدة"), j.duration > 0 ? clock(j.duration) : "—"), (tr("Words", "الكلمات"), j.words > 0 ? "\(j.words)" : "—")])
        }
        if let p = j.path { FilePath(((p as NSString).deletingLastPathComponent as NSString).abbreviatingWithTildeInPath) }
        ForEach(j.alerts.filter { !$0.isEmpty }, id: \.self) { Text(verbatim: $0).font(.system(size: 12)).foregroundStyle(Ink.warning) }
        if !j.finished.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                ListTitle(tr("Last results", "آخر النتايج"))
                ForEach(j.finished) { f in
                    HStack {
                        Text(tr(f.title)).font(.system(size: 12))
                        Spacer()
                        Text(verbatim: f.message).font(.system(size: 12)).foregroundStyle(f.message.hasPrefix("Failed") ? Ink.critical : Ink.secondary).lineLimit(1)
                    }
                }
            }
        }
    }
}

struct ClaudeDetail: View {
    var sessions: [ClaudeSession]
    var body: some View {
        let active = sessions.filter { $0.state != .idle }, idle = sessions.filter { $0.state == .idle }
        if sessions.isEmpty { Text(tr("No open sessions", "مفيش جلسات مفتوحة")).font(.system(size: 13)).foregroundStyle(Ink.secondary) }
        ForEach(active.prefix(5)) { ClaudeRow(session: $0, lines: 3) }
        if !idle.isEmpty {
            VStack(alignment: .leading, spacing: 7) {
                ListTitle(tr("Idle", "واقفة"))
                ForEach(idle.prefix(active.count > 2 ? 6 : 12)) { ClaudeIdleRow(session: $0) }
                if idle.count > (active.count > 2 ? 6 : 12) { Text(verbatim: "+\(idle.count - (active.count > 2 ? 6 : 12))").font(.system(size: 11)).foregroundStyle(Ink.muted) }
            }
        }
    }
}

func degrees(_ t: Double?) -> String { t.map { "\u{2066}\(Int($0.rounded()))°\u{2069}" } ?? "—" }
func memory(_ b: UInt64) -> String {
    let g = Double(b) / 1_073_741_824
    return "\u{2066}" + (g >= 10 ? String(format: "%.0f GB", g) : g >= 1 ? String(format: "%.1f GB", g) : String(format: "%.0f MB", g * 1024)) + "\u{2069}"
}
func percentOfCore(_ v: Double) -> String { v < 0.1 ? String(format: "%.1f%%", v * 100) : String(format: "%.0f%%", v * 100) }
