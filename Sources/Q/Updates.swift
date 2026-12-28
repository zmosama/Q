import AppKit
import QCore
import SwiftUI

/// "A newer Q is out": he chooses whether to take it.
struct UpdateCard: View {
    var model: Model
    /// In the short panel: no room for the list of changes.
    var brief = false
    var body: some View {
        let u = model.updater
        if let r = u.offered {
            Card(tint: Tint.upload, active: true) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) {
                        Image(systemName: "arrow.down.circle.fill").font(.system(size: 20)).foregroundStyle(Tint.upload)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(tr("Q \(r.version) is out", "نسخة \u{2068}Q \(r.version)\u{2069} نزلت")).font(.system(size: 13, weight: .semibold))
                            if let c = Updater.current { Text(tr("You have \(c)", "اللي عندك \(c)")).font(.system(size: 11)).foregroundStyle(Ink.secondary) }
                        }
                        Spacer(minLength: 6)
                        UpdateButtons(model: model, brief: brief)
                    }
                    if case .failed(let why) = u.stage {
                        Text(tr(why)).font(.system(size: 12)).foregroundStyle(Ink.warning).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct UpdateButtons: View {
    var model: Model
    var brief = false
    /// Beside the notes themselves there is nothing to put off or to open.
    var only = false
    var body: some View {
        let u = model.updater
        HStack(spacing: 8) {
            switch u.stage {
            case .downloading:
                ProgressView().controlSize(.small)
                Text(tr("Downloading…", "بينزّل…")).font(.system(size: 12)).foregroundStyle(Ink.secondary)
            case .installing:
                ProgressView().controlSize(.small)
                Text(tr("Installing. Q will reopen.", "بيتسطب، و Q هيفتح تاني.")).font(.system(size: 12)).foregroundStyle(Ink.secondary)
            case .failed:
                Push(title: tr("Download page", "صفحة التنزيل"), icon: "arrow.up.forward", tint: Tint.upload) { if let r = u.available { NSWorkspace.shared.open(r.page) } }
                Push(title: tr("Try again", "جرّب تاني"), icon: "arrow.clockwise", tint: Tint.upload, strong: true) { u.install() }
            case .idle, .checking:
                if !brief, !only { Push(title: tr("What's new", "إيه الجديد"), icon: "list.bullet", tint: Tint.upload) { model.changelog = true } }
                if !only { Push(title: tr("Not now", "مش دلوقتي"), tint: Tint.upload) { u.later() } }
                Push(title: Updater.canInstall ? tr("Update", "حدّث") : tr("Download", "نزّل"), icon: "arrow.down", tint: Tint.upload, strong: true) { u.install() }
            }
        }
    }
}

/// What changed in each version: the one on offer first, then the ones that came with this copy.
struct ChangelogCard: View {
    var model: Model
    var body: some View {
        let u = model.updater, language = Prefs.shared.language
        Card(tint: Tint.cpu) {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    CardTitle(title: tr("What's new", "إيه الجديد"), icon: "list.bullet", tint: Tint.cpu).font(.system(size: 15, weight: .semibold))
                    Spacer()
                    Push(title: tr("All versions", "كل النسخ"), icon: "arrow.up.forward", tint: Tint.cpu) { NSWorkspace.shared.open(language == .ar ? Release.historyInArabic : Release.history) }
                }
                if let r = u.available {
                    VStack(alignment: .leading, spacing: 10) {
                        entry(r.version.description, "", tr("Not installed yet", "لسه ما اتسطبتش"), Tint.upload, Changelog.notes(r.notes, language))
                        UpdateButtons(model: model, only: true)
                        if case .failed(let why) = u.stage { Text(tr(why)).font(.system(size: 12)).foregroundStyle(Ink.warning) }
                    }
                }
                let history = Updater.history(language).prefix(u.available == nil ? 2 : 1)
                ForEach(history) { e in
                    entry(e.version, e.date, Version(e.version) == Updater.current ? tr("This copy", "اللي عندك") : "", Tint.cpu, e.groups)
                }
                if history.isEmpty, u.available == nil {
                    Text(tr("The list of changes is on GitHub.", "قايمة التغييرات على GitHub.")).font(.system(size: 12)).foregroundStyle(Ink.secondary)
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func entry(_ version: String, _ date: String, _ tag: String, _ tint: Color, _ groups: [ChangelogEntry.Group]) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(verbatim: "Q \(version)").font(.system(size: 15, weight: .semibold))
                if !date.isEmpty { Text(verbatim: date).font(.system(size: 11)).monospacedDigit().foregroundStyle(Ink.muted) }
                if !tag.isEmpty {
                    Text(tag).font(.system(size: 10, weight: .semibold)).foregroundStyle(tint)
                        .padding(.horizontal, 7).padding(.vertical, 2).background(tint.opacity(0.16), in: Capsule())
                }
            }
            .environment(\.layoutDirection, .leftToRight)
            .frame(maxWidth: .infinity, alignment: .leading)
            ForEach(Array(groups.prefix(4).enumerated()), id: \.offset) { _, g in
                if !g.title.isEmpty { Text(verbatim: g.title).font(.system(size: 11, weight: .semibold)).foregroundStyle(tint) }
                ForEach(Array(g.items.prefix(12).enumerated()), id: \.offset) { _, item in
                    HStack(alignment: .firstTextBaseline, spacing: 7) {
                        Circle().fill(Ink.muted).frame(width: 4, height: 4).offset(y: -3)
                        // as plain words: a release's notes are not to be trusted with links
                        Text(verbatim: String(item.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "`", with: "").prefix(300)))
                            .font(.system(size: 12)).foregroundStyle(Ink.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }
}
