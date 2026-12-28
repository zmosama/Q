import AppKit
import QCore
import Observation
import SwiftUI

/// The parts of the panel he can hide.
enum Section: String, CaseIterable, Identifiable {
    case cpu, gpu, ram, net, apps, upload, jave, programs, claude, limits, disk, battery, music, calendar
    var id: String { rawValue }
    var title: Phrase {
        switch self {
        case .cpu: Phrase("CPU", "المعالج")
        case .gpu: Phrase("GPU", "الـ GPU")
        case .ram: Phrase("Memory", "الرامات")
        case .net: Phrase("Network", "النت")
        case .apps: Phrase("Using the internet", "مين بيستخدم النت")
        case .upload: Phrase("Upload", "الأبلود")
        case .jave: Phrase("JAVE", "JAVE")
        case .programs: Phrase("Apps", "البرامج")
        case .claude: Phrase("Claude", "كلود")
        case .limits: Phrase("Claude limits", "حدود كلود")
        case .disk: Phrase("Disk", "الهارد")
        case .battery: Phrase("Battery", "البطارية")
        case .music: Phrase("Now playing", "شغال دلوقتي")
        case .calendar: Phrase("Next event", "الميعاد الجاي")
        }
    }
    var icon: String {
        switch self {
        case .cpu: "cpu"
        case .gpu: "cube.fill"
        case .ram: "memorychip"
        case .net: "network"
        case .apps: "antenna.radiowaves.left.and.right"
        case .upload: "arrow.up.circle"
        case .jave: "film"
        case .programs: "square.stack.3d.up"
        case .claude: "sparkle"
        case .limits: "hourglass"
        case .disk: "internaldrive"
        case .battery: "battery.75percent"
        case .music: "music.note"
        case .calendar: "calendar"
        }
    }
    var tint: Color {
        switch self {
        case .cpu: Tint.cpu
        case .gpu: Tint.gpu
        case .ram: Tint.ram
        case .net, .apps: Tint.net
        case .upload: Tint.upload
        case .jave: Tint.jave
        case .programs: Tint.jave
        case .claude, .limits: Tint.claude
        case .disk: Tint.disk
        case .battery: Tint.battery
        case .music: Tint.music
        case .calendar: Tint.calendar
        }
    }

    /// Cards that have one figure worth keeping beside the closed notch.
    @MainActor static var pinnable: [Section] { available.filter { ![.apps, .programs, .music].contains($0) } }

    /// Sections this Mac has something to show for: JAVE is one person's video editor, and not everyone has Claude.
    @MainActor static private(set) var available: [Section] = find()
    @MainActor private static let hasBattery = demo || Battery.read() != nil

    /// Looked at again each time the panel opens: Claude Code or JAVE may have been installed since Q started.
    @MainActor static func look() { let now = find(); if now != available { available = now } }

    @MainActor private static func find() -> [Section] {
        allCases.filter {
            switch $0 {
            case .jave: !demo && NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.mosama.jave") != nil
            case .battery: hasBattery
            case .claude, .limits: FileManager.default.fileExists(atPath: NSHomeDirectory() + "/.claude/sessions")
            default: true
            }
        }
    }
}

let demo = CommandLine.arguments.contains("--demo")

@MainActor @Observable
final class Prefs {
    static let shared = Prefs()
    private let d = UserDefaults.standard
    /// Off during --selftest, which flips settings to photograph them.
    @ObservationIgnored var saves = true

    var language: Language { didSet { if saves { d.set(language.rawValue, forKey: "language") } } }
    var hidden: Set<Section> { didSet { if saves { d.set(hidden.map(\.rawValue).sorted(), forKey: "hidden") } } }
    /// The apps the Apps card follows, as paths to their bundles.
    var watched: [String] { didSet { if saves { d.set(watched, forKey: "watched") } } }
    /// Offered in Settings when installed; the ones that do long work in the background.
    static let suggested: [String] = demo ? [] : [
        "com.apple.FinalCut", "com.adobe.PremierePro", "com.adobe.AfterEffects", "com.blackmagic-design.DaVinciResolve",
        "com.blackmagic-design.DaVinciResolveLite", "org.blenderfoundation.blender", "fr.handbrake.HandBrake", "com.apple.Compressor",
        "com.apple.logic10", "com.obsproject.obs-studio", "com.adobe.Photoshop", "com.apple.dt.Xcode",
    ].compactMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0)?.path }
    /// Notices he turned off.
    var muted: Set<Notice.Kind> { didSet { if saves { d.set(muted.map(\.rawValue).sorted(), forKey: "muted") } } }
    var showEars: Bool { didSet { if saves { d.set(showEars, forKey: "showEars") } } }
    /// Cards whose figure stays beside the closed notch.
    var pinned: Set<Section> { didSet { if saves { d.set(pinned.map(\.rawValue).sorted(), forKey: "pinned") } } }
    /// A click opens the short panel first; the arrow or a scroll opens all of it.
    var smallFirst: Bool { didSet { if saves { d.set(smallFirst, forKey: "smallFirst") } } }
    var checksUpdates: Bool { didSet { if saves { d.set(checksUpdates, forKey: "checkUpdates") } } }

    private init() {
        language = d.string(forKey: "language").flatMap(Language.init) ?? .en
        // JAVE's own card says more about it than the general one
        hidden = d.stringArray(forKey: "hidden").map { Set($0.compactMap(Section.init)) } ?? (Section.available.contains(.jave) ? [.programs] : [])
        watched = d.stringArray(forKey: "watched") ?? Array(Self.suggested.prefix(4))
        muted = Set((d.stringArray(forKey: "muted") ?? []).compactMap(Notice.Kind.init))
        showEars = d.object(forKey: "showEars") as? Bool ?? true
        pinned = Set((d.stringArray(forKey: "pinned") ?? []).compactMap(Section.init))
        smallFirst = d.object(forKey: "smallFirst") as? Bool ?? true
        checksUpdates = d.object(forKey: "checkUpdates") as? Bool ?? true
    }

    func shows(_ s: Section) -> Bool { !hidden.contains(s) && Section.available.contains(s) }
    func tells(_ k: Notice.Kind) -> Bool { !muted.contains(k) }
    func toggle(_ k: Notice.Kind) { if muted.remove(k) == nil { muted.insert(k) } }
    func watch(_ path: String) { if let i = watched.firstIndex(of: path) { watched.remove(at: i) } else { watched.append(path) } }
    func toggle(_ s: Section) { if hidden.remove(s) == nil { hidden.insert(s) } }
    func pin(_ s: Section) { if pinned.remove(s) == nil { pinned.insert(s) } }
}

@MainActor func tr(_ en: String, _ ar: String) -> String { Prefs.shared.language == .en ? en : ar }
@MainActor func tr(_ p: Phrase) -> String { p(Prefs.shared.language) }
