import Foundation
import QCore

/// Made-up data for the README's pictures (`--demo`): nothing in it is read from this Mac.
extension Model {
    static let demoNotices = [
        Notice(.upload, Phrase("Uploaded", "اترفع"), "Holiday film.mov"),
        Notice(.upload, Phrase("Upload stopped before the end", "الرفع وقف قبل ما يخلص"), "Holiday film.mov", bad: true),
        Notice(.claudeDone, Phrase("Claude finished", "كلود خلّص"), "Checkout page redesign"),
        Notice(.claudeWaiting, Phrase("Claude is waiting for you", "كلود مستنيك ترد"), "Fix the flaky login test"),
        Notice(.event, Phrase("In 10 min", "بعد 10 د"), "Edit review"),
    ]

    func loadDemo() {
        func wave(_ base: Double, _ swing: Double) -> [Double] { (0..<60).map { base + swing * (sin(Double($0) / 4) + 0.5 * sin(Double($0) / 1.7)) / 1.5 } }
        system.cpu = 0.34; system.cpuTemp = 58; system.cpuTempMax = 71
        system.gpu = 0.62; system.gpuTemp = 55; system.gpuMemory = 6_200_000_000
        system.cores = [0.62, 0.55, 0.48, 0.4, 0.71, 0.66, 0.5, 0.42, 0.3, 0.22, 0.12, 0.08]
        system.ramTotal = 32 << 30; system.ramApp = 11 << 30; system.ramWired = 3 << 30; system.ramCompressed = 2 << 30
        system.ramCached = 9 << 30; system.ramUsed = 16 << 30; system.ramTemp = 47
        cpuHistory = wave(0.36, 0.2); gpuHistory = wave(0.6, 0.25); ramHistory = wave(0.5, 0.02)
        network.link = .wifi; network.name = "Wi-Fi"; network.ssid = "Studio"; network.linkSpeed = 1_200_000_000; network.address = "10.0.0.5"
        network.down = 4_800_000; network.up = 18_600_000
        downHistory = wave(4e6, 2.4e6); upHistory = wave(1.7e7, 4e6)

        let safari = "/Applications/Safari.app", finalCut = "/Applications/Final Cut Pro.app", blender = "/Applications/Blender.app", xcode = "/Applications/Xcode.app"
        func app(_ n: String, _ p: String, cpu: Double = 0, gb: Double = 0, gpu: Double = 0, down: Double = 0, up: Double = 0) -> AppUsage {
            var a = AppUsage(name: n, path: p)
            a.cpu = cpu; a.memory = UInt64(gb * 1_073_741_824); a.gpu = gpu; a.down = down; a.up = up
            return a
        }
        netApps = [app("Safari", safari, down: 60_000, up: 18_400_000), app("Xcode", xcode, down: 4_600_000, up: 40_000), app("rclone", "", down: 8_000, up: 120_000)]
        usage = [app("Blender", blender, cpu: 3.1, gb: 5.2, gpu: 0.51), app("Xcode", xcode, cpu: 0.7, gb: 2.6, gpu: 0.02),
                 app("Safari", safari, cpu: 0.2, gb: 1.4, gpu: 0.05), app("rclone", "", cpu: 0.06, gb: 0.1)]
        demoRunning = [safari, blender, xcode]
        uploads = [Upload(path: NSHomeDirectory() + "/Movies/Holiday film.mov", app: "Safari", size: 4_200_000_000, sent: 2_730_000_000, speed: 18_400_000)]

        disk.volumes = [.init(name: "Macintosh HD", path: "/", total: 994_000_000_000, free: 412_000_000_000, removable: false),
                        .init(name: "Footage", path: "/Volumes/Footage", total: 4_000_000_000_000, free: 1_350_000_000_000, removable: true)]
        disk.read = 212_000_000; disk.write = 48_000_000
        usage[0].disk = 190_000_000; usage[1].disk = 41_000_000
        var b = Battery()
        b.level = 0.78; b.remaining = 4.2 * 3600; b.cycles = 112; b.watts = 14.2; b.temp = 31
        battery = b
        accessories.health = "96%"
        accessories.items = [.init(name: "AirPods Pro", part: Phrase("left", "شمال"), kind: "Headphones", level: 0.64), .init(name: "Magic Mouse", kind: "Mouse", level: 0.82)]
        var s = Song()
        s.title = "Clair de lune"; s.artist = "Claude Debussy"; s.album = "Suite bergamasque"; s.app = "Music"; s.playing = true
        s.duration = 302; s.elapsed = 96; s.at = Date(); s.rate = 1
        song = s
        let now = Date()
        agenda.access = .granted
        agenda.events = [.init(id: "1", title: "Edit review", start: now + 25 * 60, end: now + 55 * 60, place: "Studio B", calendar: "Work", color: Tint.calendar),
                         .init(id: "2", title: "Dentist", start: now + 26 * 3600, end: now + 27 * 3600, place: "", calendar: "Personal", color: Tint.upload)]
        var l = ClaudeLimits()
        l.session = .init(used: 0.37, resets: now + 2.4 * 3600); l.week = .init(used: 0.58, resets: now + 3.2 * 86400); l.updated = now - 120
        limits = l; limitsConnected = true
        claude = [ClaudeSession(id: "1", name: "Checkout page redesign", folder: "~/Projects/shop", state: .working, since: now - 95,
                                action: Phrase("Editing", "بيعدّل ملف"), detail: "Checkout.tsx", request: "Make the checkout one step instead of three"),
                  ClaudeSession(id: "2", name: "Fix the flaky login test", folder: "~/Projects/api", state: .idle, since: now - 1500),
                  ClaudeSession(id: "3", name: "Trip budget", folder: "", state: .idle, since: now - 7300)]
        Prefs.shared.saves = false
        Prefs.shared.hidden = [.jave]
        Prefs.shared.watched = [finalCut, blender, xcode, safari]
    }
}
