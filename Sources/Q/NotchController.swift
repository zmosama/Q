import AppKit
import SwiftUI

final class NotchPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    // AppKit would push the window below the menu bar
    override func constrainFrameRect(_ r: NSRect, to screen: NSScreen?) -> NSRect { r }
}

final class FirstClickView<V: View>: NSHostingView<V> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var safeAreaInsets: NSEdgeInsets { NSEdgeInsets() }
}

@MainActor
final class NotchController {
    static let openSize = CGSize(width: 780, height: 960)
    static let noticeSize = CGSize(width: 340, height: 50)
    static let ear: CGFloat = 60
    /// A test's own, smaller screen.
    static let roomLimit = ProcessInfo.processInfo.environment["Q_ROOM"].flatMap(Double.init).map { CGFloat($0) }

    let model: Model
    let panel: NotchPanel
    var pinned = false
    private var shrink: DispatchWorkItem?
    private var outside: Any?
    private var scroll: (sum: CGFloat, at: TimeInterval, done: Bool) = (0, 0, false)

    init(model: Model) {
        self.model = model
        panel = NotchPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isMovable = false
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.contentView = FirstClickView(rootView: NotchView(model: model, toggle: { [weak self] in self?.toggle() }))
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.place() }
        }
        NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] e in
            MainActor.assumeIsolated {
                guard let self, e.window === self.panel, e.momentumPhase == [] else { return }
                // a mouse wheel turned slowly reports a tenth of a line for each notch: one notch is one whole step
                let dy = e.hasPreciseScrollingDeltas ? e.scrollingDeltaY : e.scrollingDeltaY > 0 ? 24 : e.scrollingDeltaY < 0 ? -24 : 0
                // the way the fingers or the wheel went, whichever way he has scrolling set in System Settings
                self.scrolled(e.isDirectionInvertedFromDevice ? dy : -dy, began: e.phase == .began, at: e.timestamp)
            }
            return e
        }
        watchLive()
        place()
        panel.orderFrontRegardless()
    }

    /// The MacBook's own screen, or the main one while the lid is closed.
    private var screen: NSScreen? { NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.screens.first }

    private func place() {
        guard let s = screen else { return }
        let f = s.frame
        var center = f.midX
        var notch = CGSize(width: 190, height: max(24, f.maxY - s.visibleFrame.maxY))
        if let l = s.auxiliaryTopLeftArea, let r = s.auxiliaryTopRightArea, s.safeAreaInsets.top > 0 {
            notch = CGSize(width: r.minX - l.maxX, height: s.safeAreaInsets.top)
            center = (l.maxX + r.minX) / 2
        }
        if model.notch != notch { model.notch = notch }
        // The window is only as big as what it shows, so the menu bar beside the notch stays clickable.
        let room = min(Self.openSize.height, f.height - 40, Self.roomLimit ?? .infinity)
        if model.room != room { model.room = room }
        var size = CGSize(width: Self.openSize.width, height: room)
        if !model.expanded {
            size = CGSize(width: model.notch.width + model.earWidth * 2 + 12, height: model.notch.height + 6)
            if model.notice != nil { size.width = max(size.width, Self.noticeSize.width + 24); size.height += Self.noticeSize.height }
        }
        let frame = NSRect(x: (center - size.width / 2).rounded(), y: f.maxY - size.height, width: size.width, height: size.height)
        if panel.frame != frame { panel.setFrame(frame, display: true) }
    }

    private func watchLive() {
        withObservationTracking { _ = model.earWidth; _ = model.notice } onChange: { [weak self] in
            DispatchQueue.main.async { MainActor.assumeIsolated {
                guard let self else { return }
                if !self.model.expanded && self.shrink == nil {
                    // a notice on its way out still needs its room
                    if self.model.notice == nil, self.panel.frame.height > self.model.notch.height + 7 { self.shrinkSoon() } else { self.place() }
                }
                self.watchLive()
            } }
        }
    }

    /// The panel hangs from the notch, so it is pulled: fingers moving down the trackpad draw all of it out, fingers
    /// moving up push it back to the short one. `down` is how far they went, positive downwards. One change for each gesture.
    func scrolled(_ down: CGFloat, began: Bool, at time: TimeInterval) {
        guard model.expanded, Prefs.shared.smallFirst, model.focus == nil, !model.settings, !model.changelog else { return }
        if began || time - scroll.at > 0.35 { scroll = (0, time, false) }
        scroll.sum += down; scroll.at = time
        guard !scroll.done, abs(scroll.sum) >= 24 else { return }
        scroll.done = true
        model.compact = scroll.sum < 0
    }

    func toggle() { model.expanded ? close() : open() }

    func open() {
        shrink?.cancel(); shrink = nil
        model.expanded = true
        place()
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        // clicks in other apps; mouse events need no Accessibility permission
        if outside == nil {
            outside = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
                MainActor.assumeIsolated { if let self, !self.pinned, !self.model.holdOpen { self.close() } }
            }
        }
    }

    func close() {
        guard model.expanded else { return }
        pinned = false
        model.expanded = false
        if let o = outside { NSEvent.removeMonitor(o); outside = nil }
        shrinkSoon()
    }

    private func shrinkSoon() {
        shrink?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.shrink = nil; self?.place() }
        shrink = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: w)
    }

    /// A real mouse-down and mouse-up in the middle of the notch, through the window's own event path.
    func clickNotch() { click(at: NSPoint(x: panel.frame.width / 2, y: panel.frame.height - model.notch.height / 2)) }

    /// `at` is in the window, from its bottom left; `fromTop`, as a picture of it is measured.
    func click(fromTop p: NSPoint) { click(at: NSPoint(x: p.x, y: panel.frame.height - p.y)) }
    func click(at: NSPoint) {
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            if let e = NSEvent.mouseEvent(with: type, location: at, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                          windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { panel.sendEvent(e) }
        }
    }

    /// A scroll made the way the system makes one, sent through the app's own queue to the monitor above.
    /// `natural` is the setting in System Settings that turns the direction round.
    func wheel(_ dy: Int32, trackpad: Bool, natural: Bool) {
        guard let c = CGEvent(scrollWheelEvent2Source: nil, units: trackpad ? .pixel : .line, wheelCount: 1, wheel1: dy, wheel2: 0, wheel3: 0) else { return }
        if natural, let f = CGEventField(rawValue: 137) { c.setIntegerValueField(f, value: 1) }
        // the window an event belongs to is field 51 of it; the system fills it in for a real one
        if let f = CGEventField(rawValue: 51) { c.setIntegerValueField(f, value: Int64(panel.windowNumber)) }
        c.timestamp = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
        if let e = NSEvent(cgEvent: c) { NSApp.postEvent(e, atStart: false) }
    }

    func snapshot(to url: URL) {
        guard let v = panel.contentView, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
        v.cacheDisplay(in: v.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
}
