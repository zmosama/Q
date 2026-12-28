import AppKit
import QCore
import SwiftUI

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
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    Text(verbatim: "\(h.name)\(h.count > 1 ? " ×\(h.count)" : "") · \(clock(Date().timeIntervalSince(h.started)))")
                }
                    .font(.system(size: 11)).monospacedDigit().foregroundStyle(Ink.secondary)
            }
            if !j.alerts.isEmpty {
                Label(tr("JAVE has an open alert", "فيه تنبيه مفتوح في JAVE"), systemImage: "exclamationmark.triangle.fill").font(.system(size: 11)).foregroundStyle(Ink.warning)
            }
        }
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
    @MainActor private static var links: [String: String] = [:]
    @MainActor static func real(_ path: String) -> String {
        if let r = links[path] { return r }
        let r = URL(fileURLWithPath: path).resolvingSymlinksInPath().path
        links[path] = r
        return r
    }
    var model: Model
    var limit: Int
    var detailed: Bool
    var body: some View {
        let watched = Prefs.shared.watched
        let running = model.demoRunning ?? Set(NSWorkspace.shared.runningApplications.compactMap { $0.bundleURL?.path })
        let use = Dictionary(model.usage.map { ($0.path, $0) }, uniquingKeysWith: { a, _ in a })
        // open ones first, in his order
        // Safari's place in Applications is a link to where it really is, which is what a running app reports
        let real = Dictionary(watched.map { ($0, Self.real($0)) }, uniquingKeysWith: { a, _ in a })
        let isOpen: (String) -> Bool = { running.contains($0) || running.contains(real[$0] ?? $0) }
        let sorted = watched.filter(isOpen) + watched.filter { !isOpen($0) }
        VStack(alignment: .leading, spacing: 9) {
            if watched.isEmpty {
                Text(tr("Choose apps to follow in Settings.", "اختار البرامج اللي تتابعها من الإعدادات.")).font(.system(size: 12)).foregroundStyle(Ink.secondary)
            }
            ForEach(sorted.prefix(limit), id: \.self) { p in
                let u = use[p] ?? use[real[p] ?? p], open = isOpen(p), working = (u?.cpu ?? 0) >= 0.5 || (u?.gpu ?? 0) >= 0.2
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
                Elapsed(since: s.since).font(.system(size: 11)).monospacedDigit().foregroundStyle(Ink.secondary)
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
            if s.name != s.folder { FolderLabel(session: s) }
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
