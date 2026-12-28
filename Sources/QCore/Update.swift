import CryptoKit
import Foundation

/// A version like 1.3 or 1.10.2. Anything but digits and dots is not one.
public struct Version: Comparable, Sendable, CustomStringConvertible {
    public let parts: [Int]
    public init?(_ text: String) {
        let t = text.hasPrefix("v") ? Substring(text.dropFirst()) : Substring(text)
        let p = t.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...4).contains(p.count), p.allSatisfy({ (1...6).contains($0.count) && $0.utf8.allSatisfy { (48...57).contains($0) } }) else { return nil }
        var parts = p.map { Int($0)! }
        while parts.count > 1, parts.last == 0 { parts.removeLast() }       // 1.3 and 1.3.0 are the same
        self.parts = parts
    }
    public static func < (a: Version, b: Version) -> Bool { a.parts.lexicographicallyPrecedes(b.parts) }
    public var description: String { parts.map(String.init).joined(separator: ".") }
}

/// A published version of Q, as GitHub's releases API describes it.
public struct Release: Equatable, Sendable {
    public static let repo = "zmosama/Q"
    public static let feed = URL(string: "https://api.github.com/repos/\(repo)/releases/latest")!
    public static let page = URL(string: "https://github.com/\(repo)/releases/latest")!
    public static let history = URL(string: "https://github.com/\(repo)/blob/main/CHANGELOG.md")!
    public static let historyInArabic = URL(string: "https://github.com/\(repo)/blob/main/CHANGELOG.ar.md")!

    public var version: Version
    /// What changed, as the release says it; see `Changelog.notes`.
    public var notes: String
    public var page: URL
    public var download: URL
    public var size: Int
    public var sha256: String?

    public init(version: Version, notes: String, page: URL = Release.page, download: URL, size: Int, sha256: String? = nil) {
        self.version = version; self.notes = notes; self.page = page; self.download = download; self.size = size; self.sha256 = sha256
    }

    /// nil for a draft, a pre-release, or one without the disk image.
    /// The download has to be GitHub's own link for this repository; `localHost` is for tests against a server on this Mac.
    public static func parse(_ data: Data, localHost: String? = nil) -> Release? {
        guard let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              o["draft"] as? Bool != true, o["prerelease"] as? Bool != true,
              let version = (o["tag_name"] as? String).flatMap(Version.init) else { return nil }
        func ours(_ s: Any?, _ prefix: String) -> URL? {
            guard let s = s as? String, let u = URL(string: s), let host = u.host else { return nil }
            if let localHost, host == localHost { return u }
            return u.scheme == "https" && host == "github.com" && u.path.hasPrefix("/\(repo)/releases/\(prefix)") && !u.path.contains("..") ? u : nil
        }
        for a in o["assets"] as? [[String: Any]] ?? [] where a["name"] as? String == "Q.dmg" {
            guard let url = ours(a["browser_download_url"], "download/"), let size = a["size"] as? Int, (1...200_000_000).contains(size) else { return nil }
            let digest = (a["digest"] as? String).flatMap { $0.hasPrefix("sha256:") ? String($0.dropFirst(7)).lowercased() : nil }
            return Release(version: version, notes: o["body"] as? String ?? "", page: ours(o["html_url"], "tag/") ?? page, download: url, size: size, sha256: digest)
        }
        return nil
    }

    public static func sha256(of file: URL) -> String? {
        guard let h = try? FileHandle(forReadingFrom: file) else { return nil }
        defer { try? h.close() }
        var hash = SHA256()
        while let d = try? h.read(upToCount: 1 << 20), !d.isEmpty { hash.update(data: d) }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

/// One version in the list of changes.
public struct ChangelogEntry: Equatable, Sendable, Identifiable {
    public struct Group: Equatable, Sendable {
        public var title: String, items: [String]
        public init(title: String, items: [String]) { self.title = title; self.items = items }
    }
    public var id: String { version }
    public var version: String, date: String
    public var groups: [Group]
}

public enum Changelog {
    /// Each version is "## 1.3 — 2026-12-28", then "### New" headings over "- item" lines.
    public static func parse(_ text: String) -> [ChangelogEntry] {
        var out: [ChangelogEntry] = [], body: [String] = []
        func close() { if !out.isEmpty { out[out.count - 1].groups = groups(body) }; body = [] }
        for line in text.components(separatedBy: .newlines) {
            if line.hasPrefix("## ") {
                close()
                let head = line.dropFirst(3).split(whereSeparator: { " —–-".contains($0) }).map(String.init)
                let rest = head.dropFirst().joined(separator: "-")
                out.append(ChangelogEntry(version: head.first ?? "", date: rest, groups: []))
            } else { body.append(line) }
        }
        close()
        return out.filter { !$0.version.isEmpty }
    }

    /// One release's own notes. The Arabic, where there is any, follows a line that says `<!-- ar -->`.
    public static func notes(_ body: String, _ language: Language) -> [ChangelogEntry.Group] {
        let halves = body.components(separatedBy: "<!-- ar -->")
        return groups((language == .ar && halves.count > 1 ? halves[1] : halves[0]).components(separatedBy: .newlines))
    }

    static func groups(_ lines: [String]) -> [ChangelogEntry.Group] {
        var out: [ChangelogEntry.Group] = []
        for raw in lines {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("### ") { out.append(.init(title: String(line.dropFirst(4)), items: [])) }
            else if line.hasPrefix("**"), line.hasSuffix("**"), line.count > 4 { out.append(.init(title: String(line.dropFirst(2).dropLast(2)), items: [])) }
            else if line.hasPrefix("- ") || line.hasPrefix("* ") {
                if out.isEmpty { out.append(.init(title: "", items: [])) }
                out[out.count - 1].items.append(String(line.dropFirst(2)))
            } else if !line.isEmpty, raw.hasPrefix("  "), let g = out.indices.last, let i = out[g].items.indices.last {
                out[g].items[i] += " " + line        // an item that runs on to the next line
            }
        }
        return out.filter { !$0.items.isEmpty }
    }
}
