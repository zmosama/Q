import AppKit
import CoreLocation
import ServiceManagement
import SwiftUI

/// Q lives in the MacBook's notch: a click opens it into a status screen.
///   --open              start open (and stay open)
///   --demo              made-up data instead of this Mac's
///   --notices           show each kind of notice once, made up
///   --selftest <dir>    click the notch open and shut, write pictures of each state there, then quit
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = Model()
    let location = CLLocationManager()
    var controller: NotchController!

    func applicationWillTerminate(_ n: Notification) { model.plan.cancelSignIn() }

    func applicationDidFinishLaunching(_ n: Notification) {
        signal(SIGPIPE, SIG_IGN)        // a helper that quits early must not take the app with it
        controller = NotchController(model: model)
        let args = CommandLine.arguments
        if demo { model.loadDemo() } else {
            model.start()
            if args.contains("--notices") { Task { try? await Task.sleep(for: .seconds(3)); model.tell(Model.demoNotices) } }
            if Bundle.main.bundlePath.hasPrefix("/Applications/") {
                openAtLoginOnFirstRun()
                // macOS asks once; without it only the Wi-Fi network's name is missing
                if location.authorizationStatus == .notDetermined { NSApp.activate(ignoringOtherApps: true); location.requestWhenInUseAuthorization() }
                if Prefs.shared.shows(.calendar), model.agenda.access == .unknown { model.agenda.ask() }
            }
        }
        if args.contains("--open") { controller.pinned = true; controller.open() }
        if let i = args.firstIndex(of: "--selftest"), i + 1 < args.count {
            Task { await selftest(URL(fileURLWithPath: args[i + 1])) }
        }
    }

    /// On from the first run of an installed copy; the switch in Settings turns it off for good.
    private func openAtLoginOnFirstRun() {
        guard !UserDefaults.standard.bool(forKey: "askedLogin") else { return }
        UserDefaults.standard.set(true, forKey: "askedLogin")
        try? SMAppService.mainApp.register()
    }

    private func selftest(_ dir: URL) async {
        func report(_ what: String) { print(what, "expanded:", model.expanded, "window:", controller.panel.frame) }
        Prefs.shared.saves = false
        try? await Task.sleep(for: .seconds(6))
        report("start"); controller.snapshot(to: dir.appendingPathComponent("closed.png"))
        for (i, n) in Model.demoNotices.enumerated() {
            model.notices = [n]
            try? await Task.sleep(for: .seconds(0.9))
            controller.snapshot(to: dir.appendingPathComponent("notice-\(i).png"))
        }
        model.notices = []
        try? await Task.sleep(for: .seconds(1)); report("after notices")
        controller.clickNotch()
        controller.pinned = true      // someone may click elsewhere meanwhile
        try? await Task.sleep(for: .seconds(3))
        report("click 1"); controller.snapshot(to: dir.appendingPathComponent("open.png"))
        for f in Section.available {
            model.focus = f
            try? await Task.sleep(for: .seconds([.cpu, .gpu, .ram, .disk].contains(f) ? 2 : 0.8))
            controller.snapshot(to: dir.appendingPathComponent("detail-\(f.rawValue).png"))
        }
        if !demo {
            model.focus = .limits
            let plan = model.plan, had = plan.limits
            plan.limits = nil; plan.problem = .signedOut
            for (i, s) in [(false, false), (true, false), (false, true)].enumerated() {
                plan.signingIn = s.0; plan.signInFailed = s.1
                try? await Task.sleep(for: .seconds(0.6))
                controller.snapshot(to: dir.appendingPathComponent("signed-out-\(i).png"))
            }
            plan.signingIn = false; plan.signInFailed = false; plan.problem = nil; plan.limits = had
        }
        let hid = Prefs.shared.hidden, was = Prefs.shared.language
        Prefs.shared.hidden = [.jave]; model.focus = nil      // as on a Mac without JAVE
        try? await Task.sleep(for: .seconds(2.5))
        controller.snapshot(to: dir.appendingPathComponent("no-jave.png"))
        model.settings = true
        try? await Task.sleep(for: .seconds(0.8))
        controller.snapshot(to: dir.appendingPathComponent("settings.png"))
        Prefs.shared.language = .ar
        model.settings = false
        try? await Task.sleep(for: .seconds(0.8))
        controller.snapshot(to: dir.appendingPathComponent("arabic.png"))
        Prefs.shared.language = was; Prefs.shared.hidden = hid
        controller.clickNotch()
        try? await Task.sleep(for: .seconds(1))
        report("click 2")
        NSApp.terminate(nil)
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) { app.run() }
}
