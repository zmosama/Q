import AppKit
import QCore
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

enum Ink {
    static let primary = Color.white
    static let secondary = Color.white.opacity(0.66)
    static let muted = Color.white.opacity(0.45)
    static let card = Color(red: 0.086, green: 0.102, blue: 0.102)
    static let track = Color.white.opacity(0.14)
    static let blue = Color(red: 0.29, green: 0.58, blue: 0.95)
    static let good = Color(red: 0.04, green: 0.67, blue: 0.14)
    static let warning = Color(red: 0.98, green: 0.70, blue: 0.08)
    static let critical = Color(red: 0.93, green: 0.32, blue: 0.32)
}

/// A card's colour: one per kind of card; warning and critical take over whatever the kind.
enum Tint {
    static let cpu = Color(red: 0.31, green: 0.62, blue: 0.98)
    static let gpu = Color(red: 0.64, green: 0.53, blue: 0.98)
    static let ram = Color(red: 0.98, green: 0.76, blue: 0.18)
    static let net = Color(red: 0.16, green: 0.79, blue: 0.86)
    static let upload = Color(red: 0.13, green: 0.80, blue: 0.47)
    static let jave = Color(red: 0.95, green: 0.42, blue: 0.60)
    static let claude = Color(red: 0.95, green: 0.56, blue: 0.30)
    static let disk = Color(red: 0.55, green: 0.68, blue: 0.82)
    static let battery = Color(red: 0.55, green: 0.83, blue: 0.30)
    static let music = Color(red: 0.98, green: 0.36, blue: 0.42)
    static let calendar = Color(red: 0.42, green: 0.56, blue: 1.0)
}

/// Black, flush with the top edge, with the notch's small outward curves at the top corners.
struct NotchShape: Shape {
    var top: CGFloat, bottom: CGFloat
    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { .init(top, bottom) }
        set { top = newValue.first; bottom = newValue.second }
    }
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: r.minX + top, y: r.minY + top), control: CGPoint(x: r.minX + top, y: r.minY))
        p.addLine(to: CGPoint(x: r.minX + top, y: r.maxY - bottom))
        p.addQuadCurve(to: CGPoint(x: r.minX + top + bottom, y: r.maxY), control: CGPoint(x: r.minX + top, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX - top - bottom, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.maxX - top, y: r.maxY - bottom), control: CGPoint(x: r.maxX - top, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX - top, y: r.minY + top))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY), control: CGPoint(x: r.maxX - top, y: r.minY))
        p.closeSubpath()
        return p
    }
}

struct NotchView: View {
    var model: Model
    var toggle: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let open = model.expanded
        VStack(spacing: 0) {
            Group {
                if open {
                    Panel(model: model, close: toggle)
                        .padding(.horizontal, 12)
                        .frame(width: NotchController.openSize.width - 8)
                        .transition(.opacity.combined(with: .scale(scale: 0.92, anchor: .top)))
                } else {
                    VStack(spacing: 0) {
                        Closed(model: model)
                        if let n = model.notice { NoticeRow(notice: n).id(n.id).transition(.opacity) }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        let s = model.notice?.kind.section
                        toggle()
                        if let s, Section.available.contains(s) { model.focus = s }
                    }
                    .transition(.opacity)
                }
            }
            .background(Color.black)
            .clipShape(NotchShape(top: open ? 12 : 5, bottom: open ? 26 : model.notice != nil ? 20 : 11))
            .onHover { model.hovering = $0 }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.38, dampingFraction: 0.82), value: open)
        .animation(.easeOut(duration: 0.18), value: model.hovering)
        .animation(.easeOut(duration: 0.25), value: model.live == nil)
        .animation(reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.38, dampingFraction: 0.82), value: model.notice?.id)
    }
}

// MARK: - Closed

struct Closed: View {
    var model: Model
    var body: some View {
        let live = model.live
        HStack(spacing: 0) {
            if let live { icon(live).frame(width: NotchController.ear) }
            Color.clear.frame(width: model.notch.width)
            if let live { value(live).frame(width: NotchController.ear) }
        }
        .environment(\.layoutDirection, .leftToRight)
        .padding(.horizontal, model.hovering ? 5 : 0)
        .frame(height: model.notch.height + (model.hovering ? 5 : 0))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("Status panel", "شاشة المعلومات"))
        .accessibilityAddTraits(.isButton)
    }

    @ViewBuilder func icon(_ l: Model.Live) -> some View {
        Group {
            switch l {
            case .upload: Image(systemName: "arrow.up.circle.fill").foregroundStyle(Tint.upload)
            case .transfer(let d, _): Image(systemName: d == .down ? "arrow.down" : "arrow.up").foregroundStyle(d == .down ? Tint.net : Tint.claude)
            case .jave: Image(systemName: "film").foregroundStyle(Tint.jave)
            case .claudeWaiting: Image(systemName: "exclamationmark.bubble.fill").foregroundStyle(Ink.warning)
            case .claude: Image(systemName: "sparkle").foregroundStyle(Tint.claude)
            }
        }
        .font(.system(size: 14, weight: .semibold))
    }

    @ViewBuilder func value(_ l: Model.Live) -> some View {
        Group {
            switch l {
            case .upload(let p): Text(percent(p))
            case .transfer(_, let v): Text(verbatim: shortSpeed(v)).font(.system(size: 10, weight: .semibold)).fixedSize()
            case .jave(let p): if let p { Text(percent(p)) } else { ProgressView().controlSize(.mini) }
            case .claudeWaiting: Text(verbatim: "!")
            case .claude(let n): Text("\(n)")
            }
        }
        .font(.system(size: 12, weight: .semibold)).monospacedDigit()
        .foregroundStyle(Ink.primary)
    }
}

/// What just happened, under the notch for a few seconds.
struct NoticeRow: View {
    var notice: Notice
    var body: some View {
        let tint = notice.bad ? Ink.critical : notice.kind == .claudeWaiting ? Ink.warning : notice.kind.section.tint
        HStack(spacing: 10) {
            Image(systemName: notice.bad ? "exclamationmark.triangle.fill" : notice.kind.icon).font(.system(size: 19, weight: .semibold)).foregroundStyle(tint).frame(width: 26)
            VStack(alignment: .leading, spacing: 1) {
                Text(tr(notice.title)).font(.system(size: 13, weight: .semibold)).foregroundStyle(Ink.primary)
                if !notice.detail.isEmpty { Text(verbatim: notice.detail).font(.system(size: 12)).foregroundStyle(Ink.secondary).truncationMode(.middle) }
            }
            .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .frame(width: NotchController.noticeSize.width, height: NotchController.noticeSize.height)
        .environment(\.layoutDirection, Prefs.shared.language == .ar ? .rightToLeft : .leftToRight)
        .accessibilityElement(children: .combine)
    }
}

extension Notice.Kind {
    var section: Section {
        switch self {
        case .upload: .upload
        case .jave: .jave
        case .claudeDone, .claudeWaiting: .claude
        case .event: .calendar
        }
    }
    var icon: String {
        switch self {
        case .upload, .claudeDone: "checkmark.circle.fill"
        case .jave: "film.fill"
        case .claudeWaiting: "exclamationmark.bubble.fill"
        case .event: "calendar"
        }
    }
}

// MARK: - Open

struct Panel: View {
    var model: Model
    var close: () -> Void
    var body: some View {
        VStack(spacing: 10) {
            header
            Group {
                if model.settings { SettingsCard(model: model) }
                else if let f = model.focus { DetailCard(section: f, model: model) }
                else { sections }
            }
            .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 16)
        .fixedSize(horizontal: false, vertical: true)
        .environment(\.layoutDirection, Prefs.shared.language == .ar ? .rightToLeft : .leftToRight)
        .foregroundStyle(Ink.primary)
        .animation(.spring(response: 0.34, dampingFraction: 0.86), value: model.focus)
        .animation(.spring(response: 0.34, dampingFraction: 0.86), value: model.settings)
    }

    @ViewBuilder private var sections: some View {
        let prefs = Prefs.shared, s = model.system
        if prefs.shows(.cpu) || prefs.shows(.gpu) || prefs.shows(.ram) || prefs.shows(.net) {
            HStack(spacing: 10) {
                if prefs.shows(.cpu) {
                    Tile(section: .cpu, value: percent(s.cpu), temp: s.cpuTemp,
                         note: s.cpuTempMax.map { tr("Hottest spot", "أسخن نقطة") + " \(Int($0.rounded()))°" } ?? "",
                         fraction: s.cpu, history: model.cpuHistory).opens(.cpu, model)
                }
                if prefs.shows(.gpu) {
                    Tile(section: .gpu, value: s.gpu.map(percent) ?? "—", temp: s.gpuTemp,
                         note: tr("Graphics", "كارت الشاشة"), fraction: s.gpu ?? 0, history: model.gpuHistory).opens(.gpu, model)
                }
                if prefs.shows(.ram) {
                    Tile(section: .ram, value: percent(s.ramFraction), temp: s.ramTemp,
                         note: "\(gigabytes(s.ramUsed)) \(tr("of", "من")) \(gigabytes(s.ramTotal)) GB", fraction: s.ramFraction,
                         history: model.ramHistory, severity: s.ramPressure >= 4 ? 2 : s.ramPressure >= 2 ? 1 : 0).opens(.ram, model)
                }
                if prefs.shows(.net) { NetworkTile(model: model).opens(.net, model) }
            }
            .frame(height: 128)
        }
        if prefs.shows(.apps) { NetAppsCard(apps: model.netApps).opens(.apps, model) }
        if prefs.shows(.upload) { UploadCard(uploads: model.uploads).opens(.upload, model) }
        // the Apps card takes JAVE's place where there is no JAVE
        let programsInRow = prefs.shows(.programs) && !prefs.shows(.jave)
        if prefs.shows(.programs), !programsInRow { ProgramsCard(model: model).opens(.programs, model).fixedSize(horizontal: false, vertical: true) }
        if prefs.shows(.jave) || programsInRow || prefs.shows(.claude) {
            HStack(alignment: .top, spacing: 10) {
                if prefs.shows(.jave) { JaveCard(model: model).frame(maxWidth: prefs.shows(.claude) ? 300 : .infinity).opens(.jave, model) }
                if programsInRow { ProgramsCard(model: model).frame(maxWidth: prefs.shows(.claude) ? 300 : .infinity).opens(.programs, model) }
                if prefs.shows(.claude) { ClaudeCard(sessions: model.claude).opens(.claude, model) }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        if [.disk, .battery, .limits].contains(where: prefs.shows) {
            HStack(spacing: 10) {
                if prefs.shows(.disk) { DiskCard(disk: model.disk).opens(.disk, model) }
                if prefs.shows(.battery) { BatteryCard(battery: model.battery, accessories: model.accessories).opens(.battery, model) }
                if prefs.shows(.limits) { LimitsCard(model: model).opens(.limits, model) }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        if [.music, .calendar].contains(where: prefs.shows) {
            HStack(spacing: 10) {
                if prefs.shows(.music) { MusicCard(model: model).opens(.music, model) }
                if prefs.shows(.calendar) { CalendarCard(model: model).opens(.calendar, model) }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        if !Section.available.contains(where: prefs.shows) {
            Text(tr("Everything is hidden. Turn cards on in Settings.", "كل المربعات مخفية. رجّعها من الإعدادات."))
                .font(.system(size: 12)).foregroundStyle(Ink.secondary).padding(.vertical, 20)
        }
    }

    private var header: some View {
        HStack(spacing: 0) {
            NetworkLabel(net: model.network).frame(maxWidth: .infinity, alignment: .leading)
            Color.clear.frame(width: model.notch.width)
                .contentShape(Rectangle())
                .onTapGesture(perform: close)
            Button { model.focus = nil; model.settings.toggle() } label: {
                HStack(spacing: 5) {
                    if model.settings { Text(tr("Done", "تم")).font(.system(size: 12, weight: .semibold)) }
                    Image(systemName: model.settings ? "checkmark" : "gearshape.fill")
                }
                .foregroundStyle(model.settings ? Ink.primary : Ink.secondary)
                .frame(minWidth: 28, minHeight: 28).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(tr("Settings", "الإعدادات"))
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .frame(height: model.notch.height)
    }
}

struct NetworkLabel: View {
    var net: NetworkSample
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: net.link == .wifi ? "wifi" : net.link == .cable ? "cable.connector" : "wifi.slash")
                .foregroundStyle(net.link == .none ? Ink.critical : Ink.good)
            Text(net.link == .wifi ? tr("Wi-Fi", "واي فاي") : net.link == .cable ? tr("Cable", "كابل") : tr("Offline", "مفيش نت")).fontWeight(.semibold)
            if net.link != .none {
                Text(verbatim: [net.link == .wifi ? net.ssid : net.name, net.linkSpeed > 0 ? linkSpeed(net.linkSpeed) : nil, net.vpn ? "VPN" : nil]
                    .compactMap { $0 }.joined(separator: " · "))
                    .foregroundStyle(Ink.secondary).lineLimit(1)
            }
        }
        .font(.system(size: 12))
    }
}

struct SettingsCard: View {
    var model: Model
    private let prefs = Prefs.shared
    @State private var atLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError = false

    var body: some View {
        Card(tint: Tint.cpu) {
            VStack(alignment: .leading, spacing: 16) {
                group(tr("Language", "اللغة")) {
                    HStack(spacing: 8) {
                        Chip(title: "English", tint: Tint.cpu, on: prefs.language == .en) { prefs.language = .en }
                        Chip(title: "عربي", tint: Tint.cpu, on: prefs.language == .ar) { prefs.language = .ar }
                    }
                }
                group(tr("Show in the panel", "يظهر في الشاشة")) {
                    Flow {
                        ForEach(Section.available) { s in
                            Chip(title: tr(s.title), icon: s.icon, tint: s.tint, on: prefs.shows(s)) { prefs.toggle(s); if s == .calendar, prefs.shows(s), !demo { model.agenda.ask() } }
                        }
                    }
                }
                group(tr("Tell me beside the notch when", "يقولي جنب النوتش لما")) {
                    Flow {
                        ForEach(Notice.Kind.allCases.filter { Section.available.contains($0.section) }, id: \.self) { k in
                            Chip(title: tr(k.title), icon: "bell", tint: k.section.tint, on: prefs.tells(k)) { prefs.toggle(k) }
                        }
                    }
                }
                if prefs.shows(.programs) {
                    let all = prefs.watched + Prefs.suggested.filter { !prefs.watched.contains($0) }
                    group(tr("Apps to follow", "البرامج اللي تتابعها")) {
                        Flow {
                            ForEach(all, id: \.self) { p in
                                Chip(title: ProgramsCard.name(p), icon: "circle", tint: Tint.jave, on: prefs.watched.contains(p)) { prefs.watch(p) }
                            }
                            Chip(title: tr("Add an app…", "ضيف برنامج…"), icon: "plus", tint: Tint.jave, on: false, action: addApp)
                        }
                    }
                }
                group(tr("App", "البرنامج")) {
                    HStack(spacing: 8) {
                        Chip(title: tr("Activity beside the notch", "النشاط جنب النوتش"), tint: Tint.cpu, on: prefs.showEars) { prefs.showEars.toggle() }
                        Chip(title: tr("Open at login", "يفتح مع تشغيل الماك"), tint: Tint.cpu, on: atLogin, action: toggleLogin)
                        Spacer()
                        Chip(title: tr("Quit", "إقفال البرنامج"), tint: Ink.critical, on: false) { NSApp.terminate(nil) }
                    }
                    if loginError {
                        Text(tr("macOS did not allow it. Check System Settings > General > Login Items.", "الماك ما وافقش. راجع System Settings > General > Login Items."))
                            .font(.system(size: 11)).foregroundStyle(Ink.warning)
                    }
                }
            }
        }
    }

    private func addApp() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.applicationBundle]
        p.allowsMultipleSelection = true
        p.directoryURL = URL(fileURLWithPath: "/Applications")
        p.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 4)
        model.holdOpen = true
        NSApp.activate(ignoringOtherApps: true)
        p.begin { r in
            if r == .OK { for u in p.urls where !prefs.watched.contains(u.path) { prefs.watch(u.path) } }
            // the click that closed the dialog arrives after it
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { model.holdOpen = false }
        }
    }

    private func toggleLogin() {
        let want = !atLogin
        try? want ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister()
        atLogin = SMAppService.mainApp.status == .enabled
        loginError = atLogin != want
    }

    private func group<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(Ink.secondary)
            content()
        }
    }
}

/// An on/off choice. Not a system Toggle: those draw as inactive in a panel that never becomes the key window.
struct Chip: View {
    var title: String
    var icon: String?
    var tint: Color
    var on: Bool
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: on ? "checkmark" : icon ?? "circle").font(.system(size: 10, weight: .bold)).foregroundStyle(on ? tint : Ink.muted).frame(width: 12)
                Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(on ? Ink.primary : Ink.secondary).fixedSize()
            }
            .padding(.horizontal, 10).frame(height: 30)
            .background(tint.opacity(on ? 0.28 : 0.05), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(on ? tint.opacity(0.6) : Ink.track, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

struct Card<C: View>: View {
    var tint: Color
    /// Something is going on in this card: a stronger wash and edge.
    var active = false
    @ViewBuilder var content: C
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous), rtl = Prefs.shared.language == .ar
        content.padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background {
                shape.fill(Ink.card)
                shape.fill(LinearGradient(colors: [tint.opacity(active ? 0.34 : 0.20), tint.opacity(0.03)],
                                          // from the title's corner: gradients do not flip in right-to-left
                                          startPoint: UnitPoint(x: rtl ? 1 : 0, y: 0), endPoint: UnitPoint(x: rtl ? 0.25 : 0.75, y: 1)))
                shape.strokeBorder(tint.opacity(active ? 0.55 : 0.28), lineWidth: 1)
            }
            .animation(.easeOut(duration: 0.3), value: active)
    }
}

struct CardTitle: View {
    var title: String, icon: String, tint: Color
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: icon).symbolRenderingMode(.monochrome)
            Text(title)
        }
        .font(.system(size: 12, weight: .semibold)).foregroundStyle(tint)
    }
}

struct Tile: View {
    var section: Section, value: String
    var temp: Double?
    var note: String
    var fraction: Double
    var history: [Double]
    var severity: Int?
    var body: some View {
        let heat = temp.map { $0 >= 98 ? 2 : $0 >= 85 ? 1 : 0 } ?? 0
        let level = max(severity ?? (fraction > 0.95 ? 2 : fraction > 0.85 ? 1 : 0), heat)
        let tint = level == 2 ? Ink.critical : level == 1 ? Tint.claude : section.tint
        Card(tint: tint, active: level > 0) {
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    CardTitle(title: tr(section.title), icon: section.icon, tint: tint)
                    Spacer(minLength: 2)
                    if let temp { Temperature(value: temp) }
                }
                Text(verbatim: value).font(.system(size: 25, weight: .semibold))
                Bar(fraction: fraction, color: tint)
                Text(note).font(.system(size: 11)).foregroundStyle(Ink.muted).lineLimit(1).minimumScaleFactor(0.8)
                Spark(series: [(history, tint)], top: 1)
            }
        }
    }
}

struct Temperature: View {
    var value: Double
    var body: some View {
        HStack(spacing: 2) {
            if value >= 85 { Image(systemName: "flame.fill").foregroundStyle(value >= 98 ? Ink.critical : Ink.warning) }
            Text(verbatim: "\(Int(value.rounded()))°")
        }
        .font(.system(size: 13, weight: .semibold)).monospacedDigit()
        .accessibilityLabel(tr("Temperature \(Int(value.rounded())) degrees", "الحرارة \(Int(value.rounded())) درجة"))
    }
}

struct NetworkTile: View {
    var model: Model
    var body: some View {
        let tint = model.network.link == .none ? Ink.critical : Tint.net
        Card(tint: tint, active: model.network.link == .none) {
            VStack(alignment: .leading, spacing: 5) {
                CardTitle(title: tr(Section.net.title), icon: "network", tint: tint)
                row(tr("Download", "داونلود"), "arrow.down", model.network.down, Tint.net)
                row(tr("Upload", "أبلود"), "arrow.up", model.network.up, Tint.claude)
                Spark(series: [(model.downHistory, Tint.net), (model.upHistory, Tint.claude)],
                      top: max(100_000, (model.downHistory + model.upHistory).max() ?? 0))
            }
        }
    }
    func row(_ t: String, _ i: String, _ v: Double, _ c: Color) -> some View {
        HStack(spacing: 4) {
            Image(systemName: i).font(.system(size: 11, weight: .bold)).foregroundStyle(c)
            Text(t).font(.system(size: 11)).foregroundStyle(Ink.secondary)
            Spacer(minLength: 2)
            Text(verbatim: speed(v)).font(.system(size: 13, weight: .semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
        }
    }
}

struct Bar: View {
    var fraction: Double
    var color = Ink.blue
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Ink.track)
                Capsule().fill(color).frame(width: max(5, g.size.width * min(1, max(0, fraction))))
            }
        }
        .frame(height: 5)
        .animation(.easeOut(duration: 0.4), value: fraction)
        .accessibilityLabel(percent(fraction))
    }
}

/// The last minute; the newest is where the line of reading ends.
struct Spark: View {
    var series: [([Double], Color)]
    var top: Double
    var body: some View {
        let rtl = Prefs.shared.language == .ar
        Canvas { ctx, size in
            for (values, color) in series where values.count > 1 {
                var p = Path()
                for (i, v) in values.reversed().enumerated() {
                    let pt = CGPoint(x: size.width * (rtl ? CGFloat(i) / 59 : 1 - CGFloat(i) / 59), y: (size.height - 1.5) * (1 - min(1, v / top)) + 0.75)
                    i == 0 ? p.move(to: pt) : p.addLine(to: pt)
                }
                ctx.stroke(p, with: .color(color), style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
            }
        }
        .frame(maxHeight: .infinity)
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityHidden(true)
    }
}

/// Who is on the internet: the busiest three, side by side.
struct NetAppsCard: View {
    var apps: [AppUsage]?
    var body: some View {
        Card(tint: Tint.net) {
            HStack(spacing: 14) {
                CardTitle(title: tr(Section.apps.title), icon: Section.apps.icon, tint: Tint.net).fixedSize()
                Spacer(minLength: 0)
                if let apps {
                    let busy = apps.filter { max($0.down, $0.up) >= 1000 }.prefix(3)
                    if busy.isEmpty { Text(tr("Nothing right now", "محدش دلوقتي")).font(.system(size: 12)).foregroundStyle(Ink.muted) }
                    ForEach(busy) { a in
                        HStack(spacing: 5) {
                            AppIcon(path: a.path)
                            Text(verbatim: a.name).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                            // the busier direction only, to leave room for the name; the opened card has both
                            if a.down >= a.up { Rate(icon: "arrow.down", value: a.down, color: Tint.net) }
                            else { Rate(icon: "arrow.up", value: a.up, color: Tint.claude) }
                        }
                    }
                } else { ProgressView().controlSize(.mini) }
            }
            .frame(height: 18)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct Rate: View {
    var icon: String, value: Double, color: Color
    var body: some View {
        HStack(spacing: 2) {
            Image(systemName: icon).font(.system(size: 9, weight: .bold)).foregroundStyle(value >= 1000 ? color : Ink.muted)
            Text(verbatim: speed(value)).font(.system(size: 11)).monospacedDigit().foregroundStyle(value >= 1000 ? Ink.primary : Ink.muted)
        }
        .fixedSize()
    }
}

struct AppIcon: View {
    var path: String
    var body: some View {
        Group {
            if path.isEmpty { Image(systemName: "terminal").foregroundStyle(Ink.secondary) }
            else { Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable() }
        }
        .frame(width: 16, height: 16)
    }
}

extension View {
    /// A click opens this card up to fill the panel.
    @MainActor func opens(_ s: Section, _ model: Model) -> some View {
        contentShape(Rectangle()).onTapGesture { model.focus = s }
            .accessibilityAddTraits(.isButton)
            .accessibilityHint(tr("Shows more", "يعرض تفاصيل أكتر"))
    }
}

struct UploadCard: View {
    var uploads: [Upload]
    var body: some View {
        let stopped = uploads.contains { $0.phase == .stopped }
        let tint = stopped ? Ink.critical : Tint.upload
        Card(tint: tint, active: !uploads.isEmpty) { VStack(alignment: .leading, spacing: 9) {
            if uploads.isEmpty {
                HStack {
                    CardTitle(title: tr(Section.upload.title), icon: "arrow.up.circle", tint: tint)
                    Spacer()
                    Text(tr("No file is uploading", "مفيش ملف بيترفع دلوقتي")).font(.system(size: 12)).foregroundStyle(Ink.muted)
                }
            }
            ForEach(uploads.prefix(3)) { UploadRow(upload: $0) }
        }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct UploadRow: View {
    var upload: Upload
    var body: some View {
        let u = upload
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Image(systemName: u.phase == .done ? "checkmark.circle.fill" : u.phase == .stopped ? "exclamationmark.triangle.fill" : "arrow.up.circle.fill")
                    .foregroundStyle(u.phase == .stopped ? Ink.critical : Tint.upload)
                Text(verbatim: u.name).font(.system(size: 13, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                Text(tr("from", "من") + " " + u.app).font(.system(size: 12)).foregroundStyle(Ink.secondary).fixedSize()
                Spacer(minLength: 8)
                Text(verbatim: (u.estimated ? "≈ " : "") + percent(u.progress)).font(.system(size: 15, weight: .semibold)).monospacedDigit()
            }
            Bar(fraction: u.progress, color: u.phase == .stopped ? Ink.critical : Tint.upload)
            HStack {
                Text(verbatim: "\(bytes(u.sent)) / \(bytes(u.size))").environment(\.layoutDirection, .leftToRight)
                Spacer()
                switch u.phase {
                case .done: Text(tr("Uploaded", "اترفع"))
                case .stopped: Text(tr("Upload stopped before the end", "الرفع وقف قبل ما يخلص"))
                case .running:
                    if let r = u.remaining { Text("\(speed(u.speed)) · \(left(r))") } else { Text(tr("Waiting for the network", "مستني النت")) }
                }
            }
            .font(.system(size: 11)).monospacedDigit().foregroundStyle(Ink.secondary)
        }
    }
}

struct JaveCard: View {
    var model: Model
    var body: some View {
        let j = model.jave
        let tint = j.alerts.isEmpty ? Tint.jave : Ink.warning
        Card(tint: tint, active: !j.jobs.isEmpty || !j.alerts.isEmpty) {
            VStack(alignment: .leading, spacing: 9) {
                HStack {
                    CardTitle(title: "JAVE", icon: "film", tint: tint)
                    Spacer()
                    Text(!j.running ? tr("Closed", "مقفول") : j.jobs.isEmpty ? tr("Nothing running", "مفيش حاجة شغالة") : tr("Running", "شغال")).font(.system(size: 11))
                        .foregroundStyle(j.jobs.isEmpty ? Ink.muted : Ink.primary)
                }
                JaveStatusView(model: model, jobLimit: 3)
            }
        }
    }
}

struct JaveStatusView: View {
    var model: Model, jobLimit: Int
    var body: some View {
        let j = model.jave
        VStack(alignment: .leading, spacing: 9) {
            if let p = j.project {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: p).font(.system(size: 13, weight: .semibold)).lineLimit(2)
                    if let c = j.channel { Text(verbatim: c).font(.system(size: 11)).foregroundStyle(Ink.secondary) }
                }
                Stages(status: j)
            } else if j.running {
                Text(tr("No episode open", "مفيش حلقة مفتوحة")).font(.system(size: 12)).foregroundStyle(Ink.muted)
            }
            ForEach(j.jobs.prefix(jobLimit)) { t in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(tr(t.title)).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                        Spacer()
                        if let p = t.progress { Text(verbatim: percent(p)).font(.system(size: 13, weight: .semibold)).monospacedDigit() }
                        else { ProgressView().controlSize(.mini) }
                    }
                    if let p = t.progress { Bar(fraction: p, color: Tint.jave) }
                    HStack {
                        Text(verbatim: t.message).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Text(t.remaining.map(left) ?? clock(t.elapsed)).monospacedDigit().fixedSize()
                    }
                    .font(.system(size: 11)).foregroundStyle(Ink.secondary)
                }
            }
            ForEach(model.javeHelpers) { h in
                Text("\(h.name)\(h.count > 1 ? " ×\(h.count)" : "") · \(clock(Date().timeIntervalSince(h.started)))")
                    .font(.system(size: 11)).monospacedDigit().foregroundStyle(Ink.secondary)
            }
            if !j.alerts.isEmpty {
                Label(tr("JAVE has an open alert", "فيه تنبيه مفتوح في JAVE"), systemImage: "exclamationmark.triangle.fill").font(.system(size: 11)).foregroundStyle(Ink.warning)
            }
        }
    }
}

/// The apps he chose to follow: open or not, and how hard each is working.
struct ProgramsCard: View {
    var model: Model
    static func name(_ path: String) -> String { ((path as NSString).lastPathComponent as NSString).deletingPathExtension }

    var body: some View {
        Card(tint: Tint.jave) {
            VStack(alignment: .leading, spacing: 10) {
                CardTitle(title: tr(Section.programs.title), icon: Section.programs.icon, tint: Tint.jave)
                ProgramRows(model: model, limit: 4, detailed: false)
            }
        }
    }
}

struct ProgramRows: View {
    var model: Model
    var limit: Int
    var detailed: Bool
    var body: some View {
        let watched = Prefs.shared.watched
        let running = model.demoRunning ?? Set(NSWorkspace.shared.runningApplications.compactMap { $0.bundleURL?.path })
        let use = Dictionary(model.usage.map { ($0.path, $0) }, uniquingKeysWith: { a, _ in a })
        // open ones first, in his order
        let sorted = watched.filter(running.contains) + watched.filter { !running.contains($0) }
        VStack(alignment: .leading, spacing: 9) {
            if watched.isEmpty {
                Text(tr("Choose apps to follow in Settings.", "اختار البرامج اللي تتابعها من الإعدادات.")).font(.system(size: 12)).foregroundStyle(Ink.secondary)
            }
            ForEach(sorted.prefix(limit), id: \.self) { p in
                let u = use[p], open = running.contains(p), working = (u?.cpu ?? 0) >= 0.5 || (u?.gpu ?? 0) >= 0.2
                HStack(spacing: 7) {
                    AppIcon(path: p).opacity(open ? 1 : 0.5)
                    Text(verbatim: ProgramsCard.name(p)).font(.system(size: 13, weight: open ? .semibold : .regular)).lineLimit(1)
                        .foregroundStyle(open ? Ink.primary : Ink.secondary)
                    Spacer(minLength: 6)
                    if open, let u {
                        if detailed {
                            figure("CPU", percentOfCore(u.cpu)); figure("GPU", percentOfCore(u.gpu)); figure(tr("Memory", "رامات"), memory(u.memory))
                        } else {
                            Text(verbatim: "\(percentOfCore(u.cpu)) · \(memory(u.memory))").font(.system(size: 11)).monospacedDigit().foregroundStyle(Ink.secondary).fixedSize()
                        }
                    }
                    Text(!open ? tr("Closed", "مقفول") : working ? tr("Working", "شغال") : tr("Open", "مفتوح"))
                        .font(.system(size: 11, weight: working && open ? .semibold : .regular))
                        .foregroundStyle(working && open ? Tint.upload : Ink.muted).fixedSize()
                        .frame(minWidth: detailed ? 60 : 0, alignment: .trailing)
                }
            }
            if watched.count > limit { Text(verbatim: "+\(watched.count - limit)").font(.system(size: 11)).foregroundStyle(Ink.muted) }
        }
    }
    private func figure(_ t: String, _ v: String) -> some View {
        HStack(spacing: 4) {
            Text(t).foregroundStyle(Ink.muted)
            Text(verbatim: v).monospacedDigit().foregroundStyle(Ink.primary)
        }
        .font(.system(size: 12)).lineLimit(1).frame(width: 110, alignment: .leading)
    }
}

struct Stages: View {
    var status: JaveStatus
    var body: some View {
        HStack(alignment: .top, spacing: 4) {
            ForEach(JaveStatus.Stage.allCases, id: \.self) { s in
                let done = status.done.contains(s), now = status.current == s
                VStack(spacing: 4) {
                    Capsule().fill(done ? Tint.jave.opacity(0.5) : now ? Tint.jave : Ink.track).frame(height: 4)
                    HStack(spacing: 2) {
                        if done { Image(systemName: "checkmark").font(.system(size: 8, weight: .bold)) }
                        Text(tr(s.title))
                    }
                    .font(.system(size: 10, weight: now ? .bold : .regular)).foregroundStyle(now ? Ink.primary : Ink.secondary).lineLimit(1).fixedSize()
                }
                .frame(maxWidth: .infinity)
            }
        }
    }
}

struct ClaudeCard: View {
    var sessions: [ClaudeSession]
    var body: some View {
        let active = sessions.filter { $0.state != .idle }, idle = sessions.filter { $0.state == .idle }
        let shown = active.prefix(4)
        let tint = active.contains { $0.state == .waiting } ? Ink.warning : Tint.claude
        Card(tint: tint, active: !active.isEmpty) {
            VStack(alignment: .leading, spacing: 9) {
                HStack {
                    CardTitle(title: tr(Section.claude.title), icon: "sparkle", tint: tint)
                    Spacer()
                    Text(active.isEmpty ? tr("Not working on anything", "مش شغال على حاجة") : tr("\(active.count) working · \(idle.count) idle", "\(active.count) شغالة · \(idle.count) واقفة"))
                        .font(.system(size: 11)).foregroundStyle(active.isEmpty ? Ink.muted : Ink.primary)
                }
                ForEach(shown) { ClaudeRow(session: $0, lines: 1) }
                if active.count > shown.count { Text(tr("\(active.count - shown.count) more", "و\(active.count - shown.count) كمان")).font(.system(size: 11)).foregroundStyle(Ink.muted) }
                if !idle.isEmpty, active.count < 4 {
                    if !active.isEmpty { Rectangle().fill(Ink.track).frame(height: 1) }
                    ForEach(idle.prefix(active.isEmpty ? 4 : 2)) { ClaudeIdleRow(session: $0) }
                }
            }
        }
    }
}

struct ClaudeRow: View {
    var session: ClaudeSession, lines: Int
    var body: some View {
        let s = session
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Image(systemName: s.state == .waiting ? "exclamationmark.bubble.fill" : "circle.fill")
                    .font(.system(size: s.state == .waiting ? 11 : 7)).foregroundStyle(s.state == .waiting ? Ink.warning : Tint.claude)
                Text(verbatim: s.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                Spacer(minLength: 6)
                Text(verbatim: clock(Date().timeIntervalSince(s.since))).font(.system(size: 11)).monospacedDigit().foregroundStyle(Ink.secondary)
            }
            Text(s.state == .waiting ? tr("Waiting for you", "مستنيك ترد") + (s.detail.isEmpty ? "" : ": \u{2068}\(s.detail)\u{2069}") : tr(s.action) + (s.detail.isEmpty ? "" : ": \u{2068}\(s.detail)\u{2069}"))
                .font(.system(size: 12)).lineLimit(lines).truncationMode(.tail)
            if !s.request.isEmpty, s.request != s.name {
                Text(tr("Asked", "المطلوب") + ": \u{2068}\(s.request)\u{2069}").font(.system(size: 11)).foregroundStyle(Ink.secondary).lineLimit(lines)
            }
            FolderLabel(session: s)
        }
    }
}

struct ClaudeIdleRow: View {
    var session: ClaudeSession
    var body: some View {
        let s = session
        HStack(spacing: 6) {
            Text(verbatim: s.name).font(.system(size: 12)).lineLimit(1)
            FolderLabel(session: s)
            Spacer(minLength: 6)
            Text(ago(s.since)).font(.system(size: 11)).foregroundStyle(Ink.muted).fixedSize()
        }
        .foregroundStyle(Ink.secondary)
    }
}

struct FolderLabel: View {
    var session: ClaudeSession
    var body: some View {
        let s = session
        Label { Text(s.folder.isEmpty ? tr("Chat", "محادثة") : "\u{2066}\(s.folder)\u{2069}") } icon: { Image(systemName: s.folder.isEmpty ? "bubble.left" : "folder") }
            .font(.system(size: 11)).foregroundStyle(Ink.muted).lineLimit(1)
    }
}

// MARK: - Text

func percent(_ v: Double) -> String { "\(Int((min(1, max(0, v)) * 100 + 1e-6).rounded(.down)))%" }
func gigabytes(_ b: UInt64) -> String { String(format: "%.0f", Double(b) / 1_073_741_824) }
func bytes(_ b: Int64) -> String { b >= 1_000_000_000 ? String(format: "%.2f GB", Double(b) / 1e9) : String(format: "%.0f MB", Double(b) / 1e6) }
func speed(_ v: Double) -> String {
    let s = v >= 1e6 ? String(format: "%.1f MB/s", v / 1e6) : String(format: "%.0f KB/s", v / 1e3)
    return "\u{2066}\(s)\u{2069}"        // keeps the unit after the number in Arabic text
}
func shortSpeed(_ v: Double) -> String { v >= 9.95e6 ? String(format: "%.0f MB/s", v / 1e6) : v >= 1e6 ? String(format: "%.1f MB/s", v / 1e6) : String(format: "%.0f KB/s", v / 1e3) }
func linkSpeed(_ b: Double) -> String { b >= 1e9 ? String(format: "%g Gb/s", (b / 1e8).rounded() / 10) : String(format: "%.0f Mb/s", b / 1e6) }
func clock(_ t: TimeInterval) -> String {
    let s = Int(max(0, t))
    return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
}
@MainActor func left(_ t: TimeInterval) -> String { tr("\(clock(t)) left", "فاضل \(clock(t))") }
@MainActor func ago(_ d: Date) -> String {
    let m = Int(Date().timeIntervalSince(d) / 60)
    return m < 1 ? tr("just now", "دلوقتي") : m < 60 ? tr("\(m)m ago", "من \(m) د")
        : m < 1440 ? tr("\(m / 60)h ago", "من \(m / 60) س") : tr("\(m / 1440)d ago", "من \(m / 1440) يوم")
}
