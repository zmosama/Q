import AppKit
import QCore
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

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
                        ForEach(Notice.Kind.allCases.filter { $0.section.map(Section.available.contains) ?? true }, id: \.self) { k in
                            Chip(title: tr(k.title), icon: "bell", tint: k.section?.tint ?? Tint.cpu, on: prefs.tells(k)) { prefs.toggle(k) }
                        }
                    }
                }
                group(tr("Always beside the notch", "ثابت جنب النوتش")) {
                    Flow {
                        ForEach(Section.pinnable) { s in
                            Chip(title: tr(s.title), icon: "pin", tint: s.tint, on: prefs.pinned.contains(s)) { prefs.pin(s) }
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
                        Chip(title: tr("Open small first", "يفتح صغير الأول"), tint: Tint.cpu, on: prefs.smallFirst) { prefs.smallFirst.toggle() }
                        Spacer()
                        Chip(title: tr("Quit", "إقفال البرنامج"), tint: Ink.critical, on: false) { NSApp.terminate(nil) }
                    }
                    updates
                    if loginError {
                        Text(tr("macOS did not allow it. Check System Settings > General > Login Items.", "الماك ما وافقش. راجع System Settings > General > Login Items."))
                            .font(.system(size: 11)).foregroundStyle(Ink.warning)
                    }
                }
            }
        }
    }

    @ViewBuilder private var updates: some View {
        let u = model.updater
        HStack(spacing: 8) {
            Chip(title: tr("Check for updates", "يدوّر على تحديثات"), tint: Tint.cpu, on: prefs.checksUpdates) { prefs.checksUpdates.toggle() }
            if let r = u.available {
                Push(title: tr("Q \(r.version) is out", "نسخة \u{2068}Q \(r.version)\u{2069} نزلت"), icon: "arrow.down", tint: Tint.upload, strong: true) { model.changelog = true }
            } else {
                Push(title: u.stage == .checking ? tr("Checking…", "بشوف…") : tr("Check now", "شوف دلوقتي"), icon: "arrow.clockwise", tint: Tint.cpu) { Task { await u.check(byHand: true) } }
            }
            Push(title: tr("What's new", "إيه الجديد"), icon: "list.bullet", tint: Tint.cpu) { model.changelog = true }
            Spacer()
            VStack(alignment: .trailing, spacing: 1) {
                if let c = Updater.current { Text(verbatim: "Q \(c)").font(.system(size: 12, weight: .semibold)) }
                if u.checkFailed { Text(tr("Could not reach GitHub", "ماقدرتش أوصل لـ GitHub")).foregroundStyle(Ink.warning) }
                else if u.available == nil, u.checked != nil { Text(tr("Up to date", "آخر نسخة")).foregroundStyle(Ink.good) }
            }
            .font(.system(size: 11)).foregroundStyle(Ink.secondary)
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
