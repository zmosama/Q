import AppKit
import QCore
import Observation
import SwiftUI

/// The parts of the panel he can hide.
enum Section: String, CaseIterable, Identifiable {
    case cpu, gpu, ram, net, apps, upload, jave, programs, claude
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
        case .claude: Tint.claude
        }
    }

    /// Sections this Mac has something to show for: JAVE is one person's video editor, and not everyone has Claude.
    @MainActor static let available: [Section] = allCases.filter {
        switch $0 {
        case .jave: !demo && NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.mosama.jave") != nil
        case .claude: FileManager.default.fileExists(atPath: NSHomeDirectory() + "/.claude/sessions")
        default: true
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
    var showEars: Bool { didSet { if saves { d.set(showEars, forKey: "showEars") } } }

    private init() {
        language = d.string(forKey: "language").flatMap(Language.init) ?? .en
        // JAVE's own card says more about it than the general one
        hidden = d.stringArray(forKey: "hidden").map { Set($0.compactMap(Section.init)) } ?? (Section.available.contains(.jave) ? [.programs] : [])
        watched = d.stringArray(forKey: "watched") ?? Array(Self.suggested.prefix(4))
        showEars = d.object(forKey: "showEars") as? Bool ?? true
    }

    func shows(_ s: Section) -> Bool { !hidden.contains(s) && Section.available.contains(s) }
    func watch(_ path: String) { if let i = watched.firstIndex(of: path) { watched.remove(at: i) } else { watched.append(path) } }
    func toggle(_ s: Section) { if hidden.remove(s) == nil { hidden.insert(s) } }
}

@MainActor func tr(_ en: String, _ ar: String) -> String { Prefs.shared.language == .en ? en : ar }
@MainActor func tr(_ p: Phrase) -> String { p(Prefs.shared.language) }
