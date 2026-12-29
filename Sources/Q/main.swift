import AppKit
import CoreLocation
import QCore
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
            // an installed copy: the Mac's Applications folder or his own, not a build folder or a disk image
            let path = Bundle.main.bundlePath
            if path.hasPrefix("/Applications/") || path.hasPrefix(NSHomeDirectory() + "/Applications/") {
                openAtLoginOnFirstRun()
                // macOS asks once; without it only the Wi-Fi network's name is missing
                if location.authorizationStatus == .notDetermined { NSApp.activate(ignoringOtherApps: true); location.requestWhenInUseAuthorization() }
                if Prefs.shared.shows(.calendar), model.agenda.access == .unknown { model.agenda.ask() }
            }
        }
        // a test's own feed is tried in --demo too, which asks macOS for nothing
        if !demo || ProcessInfo.processInfo.environment["Q_UPDATE_FEED"] != nil {
            model.updater.tell = { [weak model] in model?.tell($0) }
            model.updater.start()
        }
        if args.contains("--open") { controller.pinned = true; controller.open(); model.compact = false }
        if let i = args.firstIndex(of: "--selftest"), i + 1 < args.count {
            Task { await selftest(URL(fileURLWithPath: args[i + 1])) }
        }
        if let what = ProcessInfo.processInfo.environment["Q_HANDS"] { Task { await hands(what) } }
    }

    /// On from the first run of an installed copy; the switch in Settings turns it off for good.
    private func openAtLoginOnFirstRun() {
        guard !UserDefaults.standard.bool(forKey: "askedLogin") else { return }
        UserDefaults.standard.set(true, forKey: "askedLogin")
        try? SMAppService.mainApp.register()
    }

    /// What a hand does, done by the app to itself with real events: Q_HANDS=update waits for the offer of a newer
    /// version and presses Update; Q_HANDS=<folder> scrolls the panel out and back and pins a card from the short one.
    private func hands(_ what: String) async {
        setlinebuf(stdout)
        func rest(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }
        if what == "update" {
            for _ in 0..<90 where model.updater.available == nil { await rest(1) }
            guard let r = model.updater.available else { print("hands: nothing was offered"); return }
            print("hands: offered", r.version)
            controller.clickNotch(); controller.pinned = true
            await rest(2)
            controller.click(fromTop: NSPoint(x: 700, y: 75.5))       // the Update button of the short panel
            print("hands: pressed Update")
            var last = ""
            for _ in 0..<600 {
                let s = "\(model.updater.stage)"
                if s != last { print("hands: stage", s); last = s }
                await rest(0.2)
            }
            return
        }
        Prefs.shared.saves = false
        let dir = URL(fileURLWithPath: what)
        await rest(5)
        controller.clickNotch(); controller.pinned = true
        await rest(2)
        print("hands: opened, compact", model.compact)
        // fingers down the trackpad, then up, under each setting of "natural scrolling"; then a mouse wheel
        for (name, dy, trackpad, natural, wanted) in [("fingers down, natural off", Int32(-40), true, false, false), ("fingers up, natural off", 40, true, false, true),
                                                      ("fingers down, natural on", 40, true, true, false), ("fingers up, natural on", -40, true, true, true),
                                                      ("wheel down, natural off", -1, false, false, false), ("wheel up, natural off", 1, false, false, true),
                                                      ("wheel down, natural on", 1, false, true, false), ("wheel up, natural on", -1, false, true, true)] {
            controller.wheel(dy, trackpad: trackpad, natural: natural)
            await rest(0.8)
            print("hands:", name, "-> compact", model.compact, model.compact == wanted ? "ok" : "WRONG")
        }
        // the pointer on a card of the short panel brings its pin out; a click on the pin sets it
        Prefs.shared.pinned = []
        await rest(0.5)
        guard let screen = NSScreen.screens.first else { return }
        let was = CGEvent(source: nil)?.location, f = controller.panel.frame
        CGWarpMouseCursorPosition(CGPoint(x: f.minX + 298, y: screen.frame.height - f.maxY + 76.5))      // the GPU tile
        // moving the pointer from here sends no event: the move is told to the app as the system would tell it
        for type in [NSEvent.EventType.mouseMoved, .mouseMoved] {
            if let e = NSEvent.mouseEvent(with: type, location: NSPoint(x: 298, y: f.height - 76.5), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                          windowNumber: controller.panel.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0) { NSApp.postEvent(e, atStart: false) }
            await rest(0.3)
        }
        await rest(0.8)
        controller.snapshot(to: dir.appendingPathComponent("hover.png"))
        controller.click(fromTop: NSPoint(x: 380, y: 52.5))                                                // its pin
        await rest(0.6)
        print("hands: pinned", Prefs.shared.pinned.map(\.rawValue), "focus", model.focus?.rawValue ?? "none")
        controller.snapshot(to: dir.appendingPathComponent("hover-pinned.png"))
        if let was { CGWarpMouseCursorPosition(was) }
        NSApp.terminate(nil)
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
        report("click 1"); controller.snapshot(to: dir.appendingPathComponent("compact.png"))
        controller.scrolled(30, began: true, at: 1); print("pulled down, compact:", model.compact)
        controller.scrolled(-40, began: true, at: 2); print("pushed up, compact:", model.compact)
        model.compact = false
        try? await Task.sleep(for: .seconds(1.2))
        report("opened in full, compact \(model.compact)"); controller.snapshot(to: dir.appendingPathComponent("open.png"))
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
        let notes = "### New\n- A short panel first: the vital figures and what is going on now\n- Pin any card's figure beside the notch\n<!-- ar -->\n### الجديد\n- شاشة صغيرة الأول: الأرقام المهمة واللي شغال دلوقتي\n- ثبّت رقم أي مربع جنب النوتش"
        model.updater.available = Release(version: Version("9.9")!, notes: notes, download: Release.page, size: 1)
        try? await Task.sleep(for: .seconds(0.8))
        controller.snapshot(to: dir.appendingPathComponent("update-ar.png"))
        Prefs.shared.language = was
        try? await Task.sleep(for: .seconds(0.8))
        controller.snapshot(to: dir.appendingPathComponent("update.png"))
        model.changelog = true
        try? await Task.sleep(for: .seconds(0.8))
        controller.snapshot(to: dir.appendingPathComponent("changelog.png"))
        model.changelog = false; model.compact = true
        try? await Task.sleep(for: .seconds(1))
        controller.snapshot(to: dir.appendingPathComponent("compact-update.png"))
        model.updater.available = nil
        let pins = Prefs.shared.pinned
        Prefs.shared.hidden = hid
        controller.pinned = false; controller.close()
        for (i, set) in [[Section.net], [.cpu, .net], [.cpu, .ram, .net, .battery]].enumerated() {
            Prefs.shared.pinned = Set(set)
            try? await Task.sleep(for: .seconds(1.2))
            controller.snapshot(to: dir.appendingPathComponent("pinned-\(i + 1).png"))
        }
        controller.pinned = true; controller.open(); model.compact = false
        try? await Task.sleep(for: .seconds(1.2))
        controller.snapshot(to: dir.appendingPathComponent("open-pinned.png"))
        model.compact = true
        try? await Task.sleep(for: .seconds(1))
        controller.snapshot(to: dir.appendingPathComponent("compact-pinned.png"))
        print("room:", model.room, "fit:", model.fit)
        model.compact = false
        try? await Task.sleep(for: .seconds(1))
        print("full, fit:", model.fit)
        Prefs.shared.language = .ar
        try? await Task.sleep(for: .seconds(0.8))
        controller.snapshot(to: dir.appendingPathComponent("arabic-pinned.png"))
        Prefs.shared.pinned = pins; model.settings = true
        try? await Task.sleep(for: .seconds(0.8))
        controller.snapshot(to: dir.appendingPathComponent("settings-ar.png"))
        Prefs.shared.language = was; model.settings = false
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
