import AppKit
import QCore
import SwiftUI

/// The short panel a click opens first: as wide as the whole panel, but a thin strip with the vital figures and only
/// what is going on now. Two fingers drawn down the trackpad pull everything out, drawn up they fold it back: nothing
/// is drawn for it.
struct Compact: View {
    var model: Model
    var body: some View {
        let prefs = Prefs.shared, s = model.system
        VStack(spacing: 8) {
            UpdateCard(model: model, brief: true)
            let vitals = [Section.cpu, .gpu, .ram, .net].filter(prefs.shows)
            if !vitals.isEmpty {
                HStack(spacing: 10) {
                    ForEach(vitals) { v in
                        Group {
                            switch v {
                            case .cpu: Vital(section: .cpu, value: percent(s.cpu), fraction: s.cpu, temp: s.cpuTemp)
                            case .gpu: Vital(section: .gpu, value: s.gpu.map(percent) ?? "—", fraction: s.gpu ?? 0, temp: s.gpuTemp)
                            case .ram: Vital(section: .ram, value: percent(s.ramFraction), fraction: s.ramFraction, severity: s.ramPressure >= 4 ? 2 : s.ramPressure >= 2 ? 1 : 0)
                            default: NetVital(net: model.network)
                            }
                        }
                        .opens(v, model, pin: false)
                    }
                }
                .frame(height: 58)
            }
            // two to a row; one left over takes the whole row
            let now = happening
            ForEach(Array(stride(from: 0, to: now.count, by: 2)), id: \.self) { i in
                HStack(spacing: 10) {
                    now[i]
                    if i + 1 < now.count { now[i + 1] }
                }
            }
        }
    }

    private var happening: [Line] {
        let prefs = Prefs.shared
        var out: [Line] = []
        func add(_ section: Section, _ icon: String, _ tint: Color, _ title: String, _ detail: String, _ value: String, fraction: Double? = nil, since: Date? = nil) {
            out.append(Line(model: model, section: section, icon: icon, tint: tint, title: title, detail: detail, value: value, fraction: fraction, since: since))
        }
        if prefs.shows(.upload), let u = model.uploads.first(where: { $0.phase == .running }) ?? model.uploads.first {
            let more = model.uploads.count - 1
            let state = u.phase == .done ? tr("Uploaded", "اترفع") : u.phase == .stopped ? tr("Stopped", "وقف")
                : u.speed > 1000 ? u.remaining.map(left) ?? speed(u.speed) : tr("Waiting for the network", "مستني النت")
            add(.upload, u.phase == .stopped ? "exclamationmark.circle.fill" : "arrow.up.circle.fill", u.phase == .stopped ? Ink.critical : Tint.upload,
                u.name + (more > 0 ? " +\(more)" : ""), state, (u.estimated ? "≈" : "") + percent(u.progress), fraction: u.progress)
        }
        if prefs.shows(.claude) {
            let active = model.claude.filter { $0.state != .idle }
            if let c = active.first(where: { $0.state == .waiting }) ?? active.first {
                let waiting = c.state == .waiting
                add(.claude, waiting ? "exclamationmark.bubble.fill" : "sparkle", waiting ? Ink.warning : Tint.claude, c.name,
                    waiting ? tr("Waiting for you", "مستنيك ترد") : tr(c.action),
                    tr("\(active.count) working", "\(active.count) شغالة"), since: active.count > 1 ? nil : c.since)
            }
        }
        if prefs.shows(.jave), let j = model.jave.jobs.first {
            add(.jave, "film", Tint.jave, tr(j.title), j.message, j.progress.map(percent) ?? "", fraction: j.progress)
        }
        if prefs.shows(.calendar), let e = model.agenda.events.first, e.start.timeIntervalSinceNow < 3600 {
            add(.calendar, "calendar", Tint.calendar, e.title, e.place, when(e))
        }
        if prefs.shows(.music), let song = model.song, song.playing { add(.music, "music.note", Tint.music, song.title, song.artist, "") }
        if prefs.shows(.limits), let l = model.plan.limits {
            let v = max(l.session?.now() ?? 0, l.week?.now() ?? 0)
            if v >= 0.8 {
                add(.limits, "hourglass", v >= 0.95 ? Ink.critical : Ink.warning, tr(Section.limits.title),
                    (l.session?.now() ?? 0) >= (l.week?.now() ?? 0) ? tr("5 hours", "5 ساعات") : tr("This week", "الأسبوع ده"), percent(v), fraction: v)
            }
        }
        if prefs.shows(.battery), let b = model.battery, !b.plugged, b.level <= 0.2 {
            add(.battery, "battery.25percent", b.level <= 0.1 ? Ink.critical : Ink.warning, tr("Battery is low", "البطارية قربت تخلص"), BatteryCard.state(b), percent(b.level), fraction: b.level)
        }
        if prefs.shows(.disk), let v = model.disk.volumes.first, v.used > 0.93 {
            add(.disk, "internaldrive", v.used > 0.97 ? Ink.critical : Ink.warning, tr("Disk is almost full", "الهارد قرب يتملي"),
                tr("\(size(v.free)) free", "فاضي \(size(v.free))"), percent(v.used), fraction: v.used)
        }
        return out
    }
}

/// One of the four vital figures as a slim tile: its name, the figure and its temperature in a line, a bar under them.
struct Vital: View {
    var section: Section, value: String, fraction: Double
    var temp: Double?
    var severity: Int?
    var body: some View {
        let heat = temp.map { $0 >= 98 ? 2 : $0 >= 85 ? 1 : 0 } ?? 0
        let level = max(severity ?? (fraction > 0.95 ? 2 : fraction > 0.85 ? 1 : 0), heat)
        let tint = level == 2 ? Ink.critical : level == 1 ? Tint.claude : section.tint
        Card(tint: tint, active: level > 0) {
            VStack(alignment: .leading, spacing: 7) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    CardTitle(title: tr(section.title), icon: section.icon, tint: tint).lineLimit(1)
                    Spacer(minLength: 0)
                    if let temp { Text(verbatim: degrees(temp)).font(.system(size: 11, weight: .semibold)).monospacedDigit().foregroundStyle(heat > 0 ? Ink.warning : Ink.secondary).fixedSize() }
                    Text(verbatim: value).font(.system(size: 17, weight: .semibold)).monospacedDigit().fixedSize()
                }
                Bar(fraction: fraction, color: tint)
            }
        }
    }
}

struct NetVital: View {
    var net: NetworkSample
    var body: some View {
        let tint = net.link == .none ? Ink.critical : Tint.net
        Card(tint: tint, active: net.link == .none) {
            VStack(alignment: .leading, spacing: 5) {
                CardTitle(title: tr(Section.net.title), icon: "network", tint: tint).lineLimit(1)
                HStack(spacing: 4) {
                    rate("arrow.down", net.down, Tint.net)
                    Spacer(minLength: 2)
                    rate("arrow.up", net.up, Tint.claude)
                }
            }
        }
    }
    private func rate(_ icon: String, _ v: Double, _ c: Color) -> some View {
        HStack(spacing: 3) {
            Image(systemName: icon).font(.system(size: 10, weight: .bold)).foregroundStyle(c)
            Text(verbatim: speed(v)).font(.system(size: 12, weight: .semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
        }
    }
}

/// One thing that is going on now, in a single line. A click opens its card.
struct Line: View {
    var model: Model
    var section: Section, icon: String, tint: Color, title: String, detail: String, value: String
    var fraction: Double?
    /// The value is the time since then.
    var since: Date?
    var body: some View {
        Card(tint: tint, active: true) {
            HStack(spacing: 7) {
                Image(systemName: icon).font(.system(size: 13, weight: .semibold)).foregroundStyle(tint).frame(width: 18)
                Text(verbatim: "\u{2068}\(oneLine(title))\u{2069}").font(.system(size: 13, weight: .semibold)).lineLimit(1).truncationMode(.middle).layoutPriority(1)
                if !detail.isEmpty { Text(verbatim: "\u{2068}\(oneLine(detail))\u{2069}").font(.system(size: 12)).foregroundStyle(Ink.secondary).lineLimit(1).truncationMode(.tail) }
                Spacer(minLength: 6)
                if let fraction { Bar(fraction: fraction, color: tint).frame(width: 64) }
                Group { if let since { Elapsed(since: since) } else { Text(verbatim: value) } }.font(.system(size: 13, weight: .semibold)).monospacedDigit().fixedSize()
            }
            .frame(height: 18)
        }
        .frame(maxWidth: .infinity)
        .opens(section, model, pin: false)
    }
}
