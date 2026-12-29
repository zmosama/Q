import AppKit
import QCore
import SwiftUI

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
                        .background(GeometryReader { g in Color.clear.preference(key: PanelHeight.self, value: g.size.height) })
                        // with the scale below, which goes between 1 and `fit` as it opens and shuts: a panel drawn
                        // smaller comes and goes at its own size, a little smaller still
                        .transition(.opacity.combined(with: .scale(scale: 0.92 * model.fit, anchor: .top)))
                } else {
                    VStack(spacing: 0) {
                        Closed(model: model)
                        if let n = model.notice { NoticeRow(notice: n).id(n.id).transition(.opacity) }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        let kind = model.notice?.kind
                        toggle()
                        if kind == .update { if model.updater.available == nil { model.changelog = true } }
                        else if let s = kind?.section, Section.available.contains(s) { model.focus = s }
                    }
                    .transition(.opacity)
                }
            }
            .background(Color.black)
            .clipShape(NotchShape(top: open ? 12 : 5, bottom: open ? 26 : model.notice != nil ? 20 : 11))
            // taller than the screen: all of it drawn smaller, from the notch down
            .scaleEffect(open ? model.fit : 1, anchor: .top)
            .onPreferenceChange(PanelHeight.self) { h in DispatchQueue.main.async { if h > 0 { model.fit(height: h) } } }
            .onHover { model.hovering = $0 }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.38, dampingFraction: 0.82), value: open)
        .animation(.easeOut(duration: 0.18), value: model.hovering)
        .animation(.easeOut(duration: 0.25), value: model.earWidth)
        .animation(.easeOut(duration: 0.2), value: model.fit)
        .animation(reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.36, dampingFraction: 0.86), value: model.compact)
        .animation(reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.38, dampingFraction: 0.82), value: model.notice?.id)
    }
}

/// The open panel's height as laid out.
struct PanelHeight: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

// MARK: - Closed

struct Closed: View {
    var model: Model
    var body: some View {
        let live = model.live, pins = model.glances
        HStack(spacing: 0) {
            if let pins {
                side(pins, left: true)
                Color.clear.frame(width: model.notch.width)
                side(pins, left: false)
            } else {
                if let live { icon(live).frame(width: NotchController.ear) }
                Color.clear.frame(width: model.notch.width)
                if let live { value(live).frame(width: NotchController.ear) }
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .padding(.horizontal, model.hovering ? 5 : 0)
        .frame(height: model.notch.height + (model.hovering ? 5 : 0))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("Status panel", "شاشة المعلومات"))
        .accessibilityAddTraits(.isButton)
    }

    /// The cards he pinned. One alone is shown as an event is: its sign on one side, its figure on the other.
    @ViewBuilder func side(_ g: [Model.Glance], left: Bool) -> some View {
        if g.count == 1 {
            Group {
                if left { Image(systemName: g[0].icon).font(.system(size: 14, weight: .semibold)).foregroundStyle(g[0].tint) }
                else { Text(verbatim: g[0].text).font(.system(size: 12, weight: .semibold)).monospacedDigit().foregroundStyle(Ink.primary).fixedSize() }
            }
            .frame(width: NotchController.ear)
        } else if !g.isEmpty {
            // shared out left and right, the first of each nearest the notch
            let mine = g.enumerated().filter { $0.offset % 2 == (left ? 0 : 1) }.map(\.element)
            HStack(spacing: 0) {
                ForEach(left ? mine.reversed() : mine) { c in
                    HStack(spacing: 3) {
                        Image(systemName: c.icon).font(.system(size: 10, weight: .bold)).foregroundStyle(c.tint)
                        Text(verbatim: c.text).font(.system(size: 11, weight: .semibold)).monospacedDigit().foregroundStyle(Ink.primary).fixedSize()
                    }
                    .frame(width: NotchController.ear)
                }
            }
            .frame(width: model.earWidth, alignment: left ? .trailing : .leading)
        }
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
        let tint = notice.bad ? Ink.critical : notice.kind == .claudeWaiting ? Ink.warning : notice.kind.section?.tint ?? Tint.upload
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
    /// The card it is about; an update is about none.
    var section: Section? {
        switch self {
        case .upload: .upload
        case .jave: .jave
        case .claudeDone, .claudeWaiting: .claude
        case .event: .calendar
        case .update: nil
        }
    }
    var icon: String {
        switch self {
        case .upload, .claudeDone: "checkmark.circle.fill"
        case .jave: "film.fill"
        case .claudeWaiting: "exclamationmark.bubble.fill"
        case .event: "calendar"
        case .update: "arrow.down.circle.fill"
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
            content
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 16)
        .fixedSize(horizontal: false, vertical: true)
        .environment(\.layoutDirection, Prefs.shared.language == .ar ? .rightToLeft : .leftToRight)
        .foregroundStyle(Ink.primary)
    }

    private var content: some View {
        VStack(spacing: 10) {
            Group {
                if model.changelog { ChangelogCard(model: model) }
                else if model.settings { SettingsCard(model: model) }
                else if let f = model.focus { DetailCard(section: f, model: model) }
                else if model.compact { Compact(model: model) }
                else {
                    UpdateCard(model: model)
                    sections
                }
            }
            .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
        }
        .animation(.spring(response: 0.34, dampingFraction: 0.86), value: model.focus)
        .animation(.spring(response: 0.34, dampingFraction: 0.86), value: model.settings)
        .animation(.spring(response: 0.34, dampingFraction: 0.86), value: model.changelog)
    }

    @ViewBuilder private var sections: some View {
        let prefs = Prefs.shared, s = model.system
        if prefs.shows(.cpu) || prefs.shows(.gpu) || prefs.shows(.ram) || prefs.shows(.net) {
            HStack(spacing: 10) {
                if prefs.shows(.cpu) {
                    Tile(section: .cpu, value: percent(s.cpu), temp: s.cpuTemp,
                         note: s.cpuTempMax.map { tr("Hottest spot", "أسخن نقطة") + " " + degrees($0) } ?? "",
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
                if prefs.shows(.limits) { LimitsCard(plan: model.plan).opens(.limits, model) }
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
            Color.clear.frame(width: model.notch.width / model.fit)
                .contentShape(Rectangle())
                .onTapGesture(perform: close)
            let away = model.settings || model.changelog
            Button { model.focus = nil; if model.changelog { model.changelog = false } else { model.settings.toggle() } } label: {
                HStack(spacing: 5) {
                    if away { Text(model.changelog ? tr("Back", "رجوع") : tr("Done", "تم")).font(.system(size: 12, weight: .semibold)) }
                    Image(systemName: model.changelog ? "chevron.backward" : model.settings ? "checkmark" : "gearshape.fill")
                }
                .foregroundStyle(away ? Ink.primary : Ink.secondary)
                .frame(minWidth: 28, minHeight: 28).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(tr("Settings", "الإعدادات"))
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .frame(height: model.notch.height / model.fit)
    }
}

struct NetworkLabel: View {
    var net: NetworkSample
    /// The short panel has room for the kind of connection only.
    var brief = false
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: net.link == .wifi ? "wifi" : net.link == .cable ? "cable.connector" : "wifi.slash")
                .foregroundStyle(net.link == .none ? Ink.critical : Ink.good)
            Text(net.link == .wifi ? tr("Wi-Fi", "واي فاي") : net.link == .cable ? tr("Cable", "كابل") : tr("Offline", "مفيش نت")).fontWeight(.semibold)
            if net.link != .none, !brief {
                // each part is a text of its own: a network named in Arabic must not pull the speed and its unit apart
                let parts = [net.link == .wifi ? net.ssid : net.name, net.linkSpeed > 0 ? linkSpeed(net.linkSpeed) : nil, net.vpn ? "VPN" : nil].compactMap { $0 }
                HStack(spacing: 4) {
                    ForEach(Array(parts.enumerated()), id: \.offset) { i, p in
                        if i > 0 { Text(verbatim: "·") }
                        Text(verbatim: p).lineLimit(1).layoutPriority(i == 0 ? 0 : 1)
                    }
                }
                .foregroundStyle(Ink.secondary)
            }
        }
        .font(.system(size: 12))
    }
}
