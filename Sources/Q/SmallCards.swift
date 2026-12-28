import AppKit
import QCore
import SwiftUI

// The smaller cards: disk, battery, what is playing.

struct SmallCard<C: View>: View {
    var section: Section, value: String
    var level = 0                       // 1 warning, 2 critical
    var fraction: Double?
    @ViewBuilder var note: C
    var body: some View {
        let tint = level == 2 ? Ink.critical : level == 1 ? Ink.warning : section.tint
        Card(tint: tint, active: level > 0) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    CardTitle(title: tr(section.title), icon: section.icon, tint: tint).lineLimit(1)
                    Spacer(minLength: 4)
                    Text(verbatim: value).font(.system(size: 16, weight: .semibold)).monospacedDigit().fixedSize()
                }
                if let fraction { Bar(fraction: fraction, color: tint) }
                note.font(.system(size: 11)).foregroundStyle(Ink.secondary).lineLimit(1).minimumScaleFactor(0.8)
            }
        }
    }
}

struct DiskCard: View {
    var disk: DiskSample
    var body: some View {
        let v = disk.volumes.first
        SmallCard(section: .disk, value: v.map { percent($0.used) } ?? "—", level: v.map { $0.used > 0.97 ? 2 : $0.used > 0.93 ? 1 : 0 } ?? 0, fraction: v?.used ?? 0) {
            HStack(spacing: 6) {
                Text(v.map { tr("\(size($0.free)) free", "فاضي \(size($0.free))") } ?? "")
                Spacer(minLength: 2)
                let writing = disk.write >= disk.read, rate = max(disk.read, disk.write)
                if rate >= 1e6 { Text(writing ? tr("Writing \(speed(rate))", "بيكتب \(speed(rate))") : tr("Reading \(speed(rate))", "بيقرا \(speed(rate))")).foregroundStyle(Ink.primary).monospacedDigit() }
            }
        }
    }
}

struct DiskDetail: View {
    var model: Model
    var body: some View {
        let d = model.disk
        Facts([(tr("Reading", "قراءة"), speed(d.read)), (tr("Writing", "كتابة"), speed(d.write))])
        ForEach(d.volumes) { v in
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Image(systemName: v.removable ? "externaldrive" : "internaldrive").foregroundStyle(Tint.disk)
                    Text(verbatim: v.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    Spacer()
                    Text(tr("\(size(v.free)) free of \(size(v.total))", "فاضي \(size(v.free)) من \(size(v.total))")).font(.system(size: 12)).foregroundStyle(Ink.secondary)
                }
                Bar(fraction: v.used, color: v.used > 0.97 ? Ink.critical : v.used > 0.93 ? Ink.warning : Tint.disk)
            }
        }
        UsageList(title: tr("Using the disk the most", "أكتر برامج بتستخدم الهارد"), apps: model.usage, tint: Tint.disk, by: { $0.disk < 1000 ? 0 : $0.disk }) { speed($0.disk) }
    }
}

struct BatteryCard: View {
    var battery: Battery?
    var accessories: Accessories
    var body: some View {
        let b = battery, low = b.map { !$0.plugged && $0.level <= 0.2 } ?? false
        let weakest = accessories.items.min { $0.level < $1.level }
        SmallCard(section: .battery, value: b.map { percent($0.level) } ?? "—", level: low ? (b!.level <= 0.1 ? 2 : 1) : 0, fraction: b?.level ?? 0) {
            HStack(spacing: 4) {
                if let b { Text(BatteryCard.state(b)) }
                Spacer(minLength: 2)
                if let w = weakest { Text(verbatim: "\u{2068}\(w.name)\u{2069} \(percent(w.level))").foregroundStyle(w.level <= 0.2 ? Ink.warning : Ink.secondary) }
            }
        }
    }
    @MainActor static func state(_ b: Battery) -> String {
        if b.charging { return b.remaining.map { tr("Full in \(clock($0 / 60))", "تتملي بعد \(clock($0 / 60))") } ?? tr("Charging", "بتشحن") }
        if b.plugged { return tr("Plugged in", "على الشاحن") }
        return b.remaining.map { tr("\(clock($0 / 60)) left", "فاضل \(clock($0 / 60))") } ?? tr("On battery", "على البطارية")
    }
}

struct BatteryDetail: View {
    var battery: Battery?
    var accessories: Accessories
    var body: some View {
        if let b = battery {
            Facts([(tr("Charge", "الشحن"), percent(b.level)), (tr("State", "الحالة"), BatteryCard.state(b)), (tr("Health", "الصحة"), accessories.health ?? "—"),
                   (tr("Cycles", "دورات الشحن"), b.cycles.map(String.init) ?? "—")] + (b.temp.map { [(tr("Temperature", "الحرارة"), degrees($0))] } ?? [])
                  + [(tr("Power", "الطاقة"), b.watts.map { abs($0) < 0.05 ? "0 W" : String(format: "%.1f W", abs($0)) } ?? "—")])
            Bar(fraction: b.level, color: Tint.battery)
        }
        ListTitle(tr("Connected devices", "الأجهزة المتوصلة"))
        if accessories.items.isEmpty { Text(tr("No connected device reports its battery", "مفيش جهاز متوصل بيقول بطاريته")).font(.system(size: 12)).foregroundStyle(Ink.muted) }
        ForEach(accessories.items) { i in
            HStack(spacing: 7) {
                Image(systemName: icon(i.kind)).foregroundStyle(Tint.battery).frame(width: 18)
                Text(verbatim: "\u{2068}\(i.name)\u{2069}").font(.system(size: 13)).lineLimit(1)
                if !i.part.en.isEmpty { Text(tr(i.part)).font(.system(size: 12)).foregroundStyle(Ink.secondary) }
                Spacer()
                Bar(fraction: i.level, color: i.level <= 0.2 ? Ink.warning : Tint.battery).frame(width: 160)
                Text(verbatim: percent(i.level)).font(.system(size: 13, weight: .semibold)).monospacedDigit().frame(width: 48, alignment: .trailing)
            }
        }
    }
    private func icon(_ kind: String) -> String {
        switch kind.lowercased() {
        case "headphones", "headset": "headphones"
        case "mouse": "computermouse"
        case "keyboard": "keyboard"
        case "gamepad", "gamecontroller": "gamecontroller"
        default: "wave.3.right"
        }
    }
}

// MARK: - Now playing

struct MusicCard: View {
    var model: Model
    var body: some View {
        Card(tint: Tint.music, active: model.song?.playing == true) {
            if let s = model.song {
                HStack(spacing: 10) {
                    Artwork(image: model.artwork, size: 46)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(verbatim: s.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                        Text(verbatim: s.artist.isEmpty ? s.app : s.artist).font(.system(size: 11)).foregroundStyle(Ink.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    Transport(playing: s.playing, size: 15)
                }
            } else {
                VStack(alignment: .leading, spacing: 7) {
                    CardTitle(title: tr(Section.music.title), icon: Section.music.icon, tint: Tint.music)
                    Text(tr("Nothing playing", "مفيش حاجة شغالة")).font(.system(size: 12)).foregroundStyle(Ink.muted)
                }
            }
        }
    }
}

struct MusicDetail: View {
    var model: Model
    var body: some View {
        if let s = model.song {
            HStack(spacing: 18) {
                Artwork(image: model.artwork, size: 130)
                VStack(alignment: .leading, spacing: 6) {
                    Text(verbatim: s.title).font(.system(size: 18, weight: .semibold)).lineLimit(2)
                    Text(verbatim: [s.artist, s.album].filter { !$0.isEmpty }.joined(separator: " · ")).font(.system(size: 13)).foregroundStyle(Ink.secondary).lineLimit(1)
                    Text(verbatim: s.app).font(.system(size: 11)).foregroundStyle(Ink.muted)
                    Spacer(minLength: 0)
                    TimelineView(.periodic(from: .now, by: 1)) { t in
                        VStack(spacing: 5) {
                            if s.duration > 0 { Bar(fraction: s.position(t.date) / s.duration, color: Tint.music) }
                            HStack {
                                Text(verbatim: clock(s.position(t.date)))
                                Spacer()
                                if s.duration > 0 { Text(verbatim: clock(s.duration)) }
                            }
                            .font(.system(size: 11)).monospacedDigit().foregroundStyle(Ink.secondary)
                        }
                    }
                    Transport(playing: s.playing, size: 20).frame(maxWidth: .infinity)
                }
            }
            .frame(height: 150)
        } else { Text(tr("Nothing playing", "مفيش حاجة شغالة")).font(.system(size: 13)).foregroundStyle(Ink.secondary) }
    }
}

struct Artwork: View {
    var image: NSImage?
    var size: CGFloat
    var body: some View {
        Group {
            if let image { Image(nsImage: image).resizable().aspectRatio(contentMode: .fill) }
            else { ZStack { Tint.music.opacity(0.25); Image(systemName: "music.note").font(.system(size: size * 0.4)).foregroundStyle(Tint.music) } }
        }
        .frame(width: size, height: size).clipShape(RoundedRectangle(cornerRadius: size * 0.16, style: .continuous))
        .accessibilityHidden(true)
    }
}

struct Transport: View {
    var playing: Bool, size: CGFloat
    var body: some View {
        HStack(spacing: size * 0.5) {
            button("backward.fill", tr("Previous", "اللي قبلها"), .previous)
            button(playing ? "pause.fill" : "play.fill", playing ? tr("Pause", "وقّف") : tr("Play", "شغّل"), .toggle)
            button("forward.fill", tr("Next", "اللي بعدها"), .next)
        }
        .environment(\.layoutDirection, .leftToRight)       // players keep this order in Arabic too
    }
    private func button(_ icon: String, _ name: String, _ c: NowPlayingReader.Command) -> some View {
        Button { if !demo { NowPlayingReader.command(c) } } label: {
            Image(systemName: icon).font(.system(size: c == .toggle ? size * 1.25 : size)).frame(width: size * 2, height: size * 2).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel(name)
    }
}
