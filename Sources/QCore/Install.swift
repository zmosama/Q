import Foundation
import Security

/// Puts a newer copy of the app where the running one is. Only a copy signed by whoever signed this one is accepted.
public enum Installer {
    public enum Failure: Error, Equatable { case cannotReplace, damaged, mount, notOurs, wrongVersion, needsNewerSystem, replace }

    /// The running app's signature as a rule another copy has to meet. nil for an ad-hoc build: no other copy could ever meet it.
    public static func ownRequirement() -> SecRequirement? {
        var me: SecCode?, code: SecStaticCode?, info: CFDictionary?, rule: SecRequirement?
        guard SecCodeCopySelf([], &me) == errSecSuccess, let me,
              SecCodeCopyStaticCode(me, [], &code) == errSecSuccess, let code,
              SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let d = info as? [String: Any],
              let flags = d[kSecCodeInfoFlags as String] as? UInt32, flags & SecCodeSignatureFlags.adhoc.rawValue == 0,
              let chain = d[kSecCodeInfoCertificates as String] as? [SecCertificate], !chain.isEmpty,
              SecCodeCopyDesignatedRequirement(code, [], &rule) == errSecSuccess else { return nil }
        return rule
    }

    /// Whole and unchanged since it was signed, and signed as the rule says.
    public static func satisfies(_ app: URL, _ rule: SecRequirement) -> Bool {
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code else { return false }
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate | kSecCSCheckNestedCode)
        return SecStaticCodeCheckValidity(code, flags, rule) == errSecSuccess
    }

    /// Can this copy be replaced where it is? Not one opened straight from the disk image, or in a folder he cannot write to.
    public static func canReplace(_ bundle: URL) -> Bool {
        let folder = bundle.deletingLastPathComponent().path
        return bundle.pathExtension == "app" && !bundle.path.contains("/AppTranslocation/") && FileManager.default.isWritableFile(atPath: folder)
            && ownRequirement() != nil
    }

    /// Checks the downloaded disk image and swaps its app in for `bundle`. Slow: not for the main thread.
    public static func install(image: URL, release: Release, over bundle: URL, workDir: URL) throws {
        let fm = FileManager.default
        guard let rule = ownRequirement(), canReplace(bundle) else { throw Failure.cannotReplace }
        let size = (try? fm.attributesOfItem(atPath: image.path)[.size] as? Int) ?? -1
        guard size == release.size, release.sha256 == nil || Release.sha256(of: image) == release.sha256 else { throw Failure.damaged }

        guard let volume = mount(image, under: workDir) else { throw Failure.mount }
        // beside the app, so the swap is a rename and never half done
        guard let stage = try? fm.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: bundle, create: true) else {
            unmount(volume); throw Failure.replace
        }
        defer { try? fm.removeItem(at: stage) }
        let fresh = stage.appendingPathComponent(bundle.lastPathComponent)
        let copied = (try? fm.copyItem(at: volume.appendingPathComponent("Q.app"), to: fresh)) != nil
        unmount(volume)
        guard copied else { throw Failure.damaged }

        // checked where nothing else can change it, then moved
        guard satisfies(fresh, rule) else { throw Failure.notOurs }
        let plist = NSDictionary(contentsOf: fresh.appendingPathComponent("Contents/Info.plist"))
        guard plist?["CFBundleIdentifier"] as? String == Bundle.main.bundleIdentifier,
              (plist?["CFBundleShortVersionString"] as? String).flatMap(Version.init) == release.version else { throw Failure.wrongVersion }
        // the old copy is gone after the swap, so one that this macOS would refuse to open must not go in
        let os = ProcessInfo.processInfo.operatingSystemVersion
        if let needs = (plist?["LSMinimumSystemVersion"] as? String).flatMap(Version.init),
           let have = Version("\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)"), needs > have { throw Failure.needsNewerSystem }
        guard (try? fm.replaceItemAt(bundle, withItemAt: fresh)) != nil else { throw Failure.replace }
    }

    static func mount(_ image: URL, under dir: URL) -> URL? {
        guard let out = run("/usr/bin/hdiutil", ["attach", "-plist", "-nobrowse", "-readonly", "-noautoopen", "-mountrandom", dir.path, image.path]),
              let plist = try? PropertyListSerialization.propertyList(from: out, format: nil) as? [String: Any] else { return nil }
        let at = (plist["system-entities"] as? [[String: Any]] ?? []).compactMap { $0["mount-point"] as? String }.first
        return at.map { URL(fileURLWithPath: $0) }
    }

    static func unmount(_ volume: URL) { _ = run("/usr/bin/hdiutil", ["detach", "-quiet", "-force", volume.path]) }

    /// The tool's output; nil when it could not run, failed, or took longer than a minute.
    static func run(_ tool: String, _ args: [String]) -> Data? {
        let p = Process(), pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        p.standardInput = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        let late = DispatchWorkItem { p.terminate() }
        DispatchQueue.global().asyncAfter(deadline: .now() + 60, execute: late)
        let d = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        late.cancel()
        return p.terminationStatus == 0 ? d : nil
    }

    /// Opens the app again once this copy of it has quit. The arguments are handed over as they are, never read as shell text.
    public static func reopen(_ bundle: URL, arguments: [String]) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", #"pid=$1; app=$2; shift 2; while /bin/kill -0 "$pid" 2>/dev/null; do /bin/sleep 0.2; done; exec /usr/bin/open -n "$app" --args "$@""#,
                       "sh", "\(getpid())", bundle.path] + arguments
        p.standardInput = FileHandle.nullDevice; p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        try? p.run()
    }
}
