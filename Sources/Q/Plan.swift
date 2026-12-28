import AppKit
import Observation
import QCore
import SwiftUI

/// How much of the Claude plan's limits is used, as his own Claude Code says.
@MainActor @Observable
final class Plan {
    var limits: ClaudeLimits?
    /// Why there are no fresh figures; nil while there are, or before the first answer.
    var problem: ClaudeLimits.Answer?
    var asking = false
    var signingIn = false
    var signInFailed = false
    @ObservationIgnored private var asked = Date.distantPast
    @ObservationIgnored private var login: Process?
    /// Each sign-in has a number, so the end of one he cancelled is not taken for the end of the next.
    @ObservationIgnored private var attempt = 0
    /// The figures are old and a newer answer could not be had.
    var stale: Bool { problem != nil && (limits.map { -$0.updated.timeIntervalSinceNow > 600 } ?? false) }

    func refresh(olderThan age: TimeInterval) {
        if Prefs.shared.shows(.limits) || Prefs.shared.pinned.contains(.limits), -asked.timeIntervalSinceNow > age { ask() }
    }

    func ask() {
        guard !demo, !asking else { return }
        asking = true; asked = Date()
        Task {
            let a = await Task.detached { ClaudeUsage.ask() }.value
            if case .limits(let l) = a { limits = l; problem = nil } else { problem = a }
            asking = false
        }
    }

    func signIn() {
        guard !demo, !signingIn else { return }
        attempt += 1
        let mine = attempt
        login = ClaudeUsage.signIn { [weak self] ok in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if ok { ask() }
                guard mine == attempt else { return }   // he cancelled this one, and may have started another
                signInFailed = !ok
                signingIn = false; login = nil
            }
        }
        signingIn = login != nil
        signInFailed = !signingIn
    }

    func cancelSignIn() { attempt += 1; signingIn = false; login?.terminate(); login = nil }
}

struct LimitsCard: View {
    var plan: Plan
    var body: some View {
        let l = plan.limits, now = max(l?.session?.now() ?? 0, l?.week?.now() ?? 0)
        // a window that has started over since the last answer: its figure is not known, and it is not nought
        let gone = plan.stale && (l?.session?.resets.map { $0 <= Date() } ?? false)
        SmallCard(section: .limits, value: gone ? "—" : l?.session.map { percent($0.now()) } ?? "", level: now >= 0.95 ? 2 : now >= 0.8 ? 1 : 0,
                  fraction: gone ? nil : l?.session?.now()) {
            if let l {
                HStack(spacing: 4) {
                    if plan.stale { Text(tr("As of \(ago(l.updated))", "آخر تحديث \(ago(l.updated))")).foregroundStyle(Ink.warning) }
                    else if let r = l.session?.resets, r > Date() { Text(tr("Resets \(dayTime(r))", "بترجع \(dayTime(r))")) } else { Text(tr("5 hours", "5 ساعات")) }
                    Spacer(minLength: 2)
                    if let w = l.week { Text(tr("Week \(percent(w.now()))", "الأسبوع \(percent(w.now()))")) }
                }
            } else {
                switch plan.problem {
                case nil: Text(tr("Asking Claude Code…", "بسأل Claude Code…"))
                case .signedOut: Text(tr("Claude Code is not signed in", "\u{200F}Claude Code مش مسجّل دخول"))
                case .noPlan: Text(tr("This account has no plan limits", "الحساب ده مالوش حدود باقة"))
                case .noClaudeCode: Text(tr("Could not find Claude Code", "مش لاقي Claude Code"))
                default: Text(tr("Could not read them", "ماقدرتش أقراها"))
                }
            }
        }
    }
}

struct LimitsDetail: View {
    var plan: Plan
    static let signIn = "claude auth login"
    var body: some View {
        if let l = plan.limits {
            window(tr("Current 5 hours", "الـ5 ساعات الحالية"), l.session)
            window(tr("This week", "الأسبوع ده"), l.week)
            ForEach(l.models, id: \.name) { window(tr("This week", "الأسبوع ده") + " · \u{2068}\($0.name)\u{2069}", $0) }
            Text(tr("Your whole account, as of \(ago(l.updated)).", "الحساب كله، آخر تحديث \(ago(l.updated)).")).font(.system(size: 11)).foregroundStyle(Ink.muted)
        }
        switch plan.problem {
        case nil: if plan.limits == nil { ProgressView().controlSize(.small) }
        case .signedOut:
            if plan.signingIn {
                note(tr("Finish signing in in your browser, then come back here.", "كمّل تسجيل الدخول في المتصفح وارجع هنا."))
                Chip(title: tr("Cancel", "إلغاء"), icon: "xmark", tint: Tint.claude, on: false) { plan.cancelSignIn() }
            } else {
                note(tr("Q asks Claude Code for these figures, and it is not signed in. Signing in to the Claude app is separate.",
                        "‏Q بيسأل Claude Code عن الأرقام دي، وهو مش مسجّل دخول. دخولك في برنامج كلود حاجة تانية."))
                if plan.signInFailed {
                    Text(tr("Signing in did not finish. You can also run this in Terminal:", "الدخول ما كملش. ممكن كمان تشغّل ده في الترمنال:") + " \u{2066}\(Self.signIn)\u{2069}")
                        .font(.system(size: 12)).foregroundStyle(Ink.warning).fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 8) {
                    Chip(title: tr("Sign in", "سجّل دخول"), icon: "person.crop.circle", tint: Tint.claude, on: false) { plan.signIn() }
                    if plan.signInFailed {
                        Chip(title: tr("Copy", "انسخ"), icon: "doc.on.doc", tint: Tint.claude, on: false) {
                            NSPasteboard.general.clearContents(); NSPasteboard.general.setString(Self.signIn, forType: .string)
                        }
                    }
                    again
                }
            }
        case .noPlan:
            note(tr("Claude Code is signed in with an account that has no plan limits: an API key or a Console account. There is nothing to show here.",
                    "‏Claude Code داخل بحساب مالوش حدود باقة: مفتاح API أو حساب Console. مفيش حاجة تتعرض هنا."))
            again
        case .noClaudeCode:
            note(tr("Q asks Claude Code for these figures, and could not find the claude command on this Mac.", "‏Q بيسأل Claude Code عن الأرقام دي، ومش لاقي أمر claude على الماك ده."))
            again
        default:
            note(tr("Claude Code did not give the figures this time.", "‏Claude Code ما ادّاش الأرقام المرة دي."))
            again
        }
    }
    private var again: some View {
        Chip(title: plan.asking ? tr("Checking…", "بشوف…") : tr("Check again", "شوف تاني"), icon: "arrow.clockwise", tint: Tint.claude, on: false) { plan.ask() }
    }
    private func note(_ t: String) -> some View { Text(t).font(.system(size: 13)).foregroundStyle(Ink.secondary).fixedSize(horizontal: false, vertical: true) }
    @ViewBuilder private func window(_ title: String, _ w: ClaudeLimits.Window?) -> some View {
        if let w {
            let v = w.now()
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text(title).font(.system(size: 13, weight: .semibold))
                    Spacer()
                    Text(verbatim: percent(v)).font(.system(size: 20, weight: .semibold)).monospacedDigit()
                }
                Bar(fraction: v, color: v >= 0.95 ? Ink.critical : v >= 0.8 ? Ink.warning : Tint.claude)
                if let r = w.resets, r > Date() { Text(tr("Resets \(dayTime(r))", "بترجع \(dayTime(r))")).font(.system(size: 11)).foregroundStyle(Ink.secondary) }
            }
        }
    }
}
