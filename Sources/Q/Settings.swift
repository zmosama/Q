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
