import AppKit
import Observation
import QCore

/// Looks on GitHub for a newer Q when it starts and once a day after, says so, and installs it when he agrees.
/// Nothing is downloaded before he presses Update.
@MainActor @Observable
final class Updater {
    enum Stage: Equatable { case idle, checking, downloading, installing, failed(Phrase) }

    static let current = (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String).flatMap(Version.init)
    /// A copy signed for release, in a folder he can write to, can replace itself; any other sends him to the download page.
    static let canInstall = Installer.canReplace(Bundle.main.bundleURL)

    var stage = Stage.idle
    /// A release newer than this copy.
    var available: Release?
    /// When GitHub last answered; nil before that.
    var checked: Date?
    var checkFailed = false
    /// He opened Q after it replaced itself: the notice about it leads to the list of changes.
    var justInstalled = false
    /// "Not now": the version, and until when the offer stays out of the way.
    private var putOff: (version: String, until: Date)?
    @ObservationIgnored var tell: ([Notice]) -> Void = { _ in }
    @ObservationIgnored private var last = Date.distantPast
    @ObservationIgnored private let session = URLSession(configuration: .ephemeral)
    @ObservationIgnored private let d = UserDefaults.standard
    /// A test's own server on this Mac, in place of GitHub.
    @ObservationIgnored private let testFeed = ProcessInfo.processInfo.environment["Q_UPDATE_FEED"].flatMap(URL.init).flatMap { ["127.0.0.1", "localhost"].contains($0.host ?? "") ? $0 : nil }

    private var busy: Bool { stage == .checking || stage == .downloading || stage == .installing }

    /// The release to offer now: not one he has just said "not now" to.
    var offered: Release? {
        guard let r = available else { return nil }
        if let p = putOff, p.version == r.version.description, Date() < p.until { return nil }
        return r
    }

    init() {
        if let v = d.string(forKey: "updatePutOff"), let t = d.object(forKey: "updatePutOffUntil") as? Date { putOff = (v, t) }
    }

    func start() {
        guard let current = Self.current else { return }
        if testFeed != nil { setlinebuf(stdout) }
        if let from = d.string(forKey: "updatedFrom") {
            d.removeObject(forKey: "updatedFrom")
            if let old = Version(from), current > old {
                justInstalled = true
                Task {
                    try? await Task.sleep(for: .seconds(4))
                    tell([Notice(.update, Phrase("Q \(current) is installed", "اتسطبت نسخة \u{2068}Q \(current)\u{2069}"), tr("Click to see what changed", "دوس تشوف إيه اللي اتغير"))])
                }
            }
        }
        Task {
            try? await Task.sleep(for: .seconds(testFeed == nil ? 20 : 2))
            while true {
                if Prefs.shared.checksUpdates, -last.timeIntervalSinceNow >= 86_400 { await check() }
                try? await Task.sleep(for: .seconds(3600))
            }
        }
    }

    func check(byHand: Bool = false) async {
        guard let current = Self.current, !busy else { return }
        stage = .checking
        defer { if stage == .checking { stage = .idle } }
        var ask = URLRequest(url: testFeed ?? Release.feed, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        ask.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        ask.setValue("Q/\(current)", forHTTPHeaderField: "User-Agent")        // GitHub answers no request without one
        guard let (data, answer) = try? await session.data(for: ask), (answer as? HTTPURLResponse)?.statusCode == 200 else { checkFailed = true; return }
        // only an answer counts as the day's check: one that failed (asleep, no network yet) is asked again within the hour
        checkFailed = false; checked = Date(); last = Date()
        // he may have pressed Update on the release already known while this was on its way
        guard stage == .checking else { return }
        guard let r = Release.parse(data, localHost: testFeed?.host), r.version > current else {
            available = nil
            if testFeed != nil { print("update: nothing newer") }
            return
        }
        if available != r { available = r }
        if byHand { putOff = nil }
        if testFeed != nil, ProcessInfo.processInfo.environment["Q_UPDATE_ACCEPT"] != nil { print("update: found", r.version); install(); return }
        guard d.string(forKey: "updateTold") != r.version.description else { return }
        d.set(r.version.description, forKey: "updateTold")
        tell([Notice(.update, Phrase("Q \(r.version) is out", "نسخة \u{2068}Q \(r.version)\u{2069} نزلت"), tr("Open Q to update", "افتح Q عشان تحدّث"))])
    }

    /// Stays out of the way for three days, or until he asks again.
    func later() {
        guard let r = available else { return }
        let until = Date() + 3 * 86_400
        putOff = (r.version.description, until)
        d.set(r.version.description, forKey: "updatePutOff"); d.set(until, forKey: "updatePutOffUntil")
    }

    func install() {
        guard let r = available, let current = Self.current, stage != .downloading, stage != .installing else { return }
        guard Self.canInstall else { if testFeed != nil { print("update: cannot replace this copy") } else { NSWorkspace.shared.open(r.page) }; return }
        let fm = FileManager.default, bundle = Bundle.main.bundleURL
        let work = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Q/Update")
        stage = .downloading
        Task {
            do {
                try? fm.removeItem(at: work)
                try fm.createDirectory(at: work, withIntermediateDirectories: true)
                let (file, answer) = try await session.download(from: r.download)
                guard (answer as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
                let image = work.appendingPathComponent("Q.dmg")
                try fm.moveItem(at: file, to: image)
                stage = .installing
                try await Task.detached { try Installer.install(image: image, release: r, over: bundle, workDir: work) }.value
                try? fm.removeItem(at: work)
                d.set(current.description, forKey: "updatedFrom")
                if testFeed != nil { print("update: installed", r.version) }
                Installer.reopen(bundle, arguments: Array(CommandLine.arguments.dropFirst()))
                NSApp.terminate(nil)
            } catch {
                try? fm.removeItem(at: work)
                stage = .failed(Self.say(error))
                if testFeed != nil { print("update: failed", error) }
            }
        }
    }

    private static func say(_ e: Error) -> Phrase {
        switch e as? Installer.Failure {
        // true of a forged download, and of the real one when this copy was built and signed by someone else
        case .notOurs, .wrongVersion: Phrase("The download is not signed with the same key as this copy, so it was not installed.", "اللي نزل مش موقّع بنفس مفتاح النسخة دي، فما اتسطبش.")
        case .needsNewerSystem: Phrase("This version needs a newer macOS, so it was not installed.", "النسخة دي محتاجة macOS أحدث، فما اتسطبتش.")
        case .cannotReplace, .replace: Phrase("Q could not replace itself here. Download it from the page.", "‏Q ما قدرش يبدّل نفسه هنا. نزّله من الصفحة.")
        case .damaged, .mount: Phrase("The download did not arrive whole. Try again.", "التنزيل ما وصلش كامل. جرّب تاني.")
        case nil: Phrase("Could not download it. Check the connection.", "ماقدرتش أنزّله. راجع النت.")
        }
    }

    // MARK: The list of changes that came inside this copy

    private static var read: [Language: [ChangelogEntry]] = [:]
    static func history(_ l: Language) -> [ChangelogEntry] {
        if let h = read[l] { return h }
        let text = Bundle.main.url(forResource: l == .ar ? "CHANGELOG.ar" : "CHANGELOG", withExtension: "md").flatMap { try? String(contentsOf: $0, encoding: .utf8) }
        let h = Changelog.parse(text ?? "")
        read[l] = h
        return h
    }
}
