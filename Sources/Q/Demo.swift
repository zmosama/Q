import Foundation
import QCore

/// Made-up data for the README's pictures (`--demo`): nothing in it is read from this Mac.
extension Model {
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

        let now = Date()
        claude = [ClaudeSession(id: "1", name: "Checkout page redesign", folder: "~/Projects/shop", state: .working, since: now - 95,
                                action: Phrase("Editing", "بيعدّل ملف"), detail: "Checkout.tsx", request: "Make the checkout one step instead of three"),
                  ClaudeSession(id: "2", name: "Fix the flaky login test", folder: "~/Projects/api", state: .idle, since: now - 1500),
                  ClaudeSession(id: "3", name: "Trip budget", folder: "", state: .idle, since: now - 7300)]
        Prefs.shared.saves = false
        Prefs.shared.hidden = [.jave]
        Prefs.shared.watched = [finalCut, blender, xcode, safari]
    }
}
