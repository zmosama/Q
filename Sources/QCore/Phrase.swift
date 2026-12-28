public enum Language: String, CaseIterable, Sendable { case en, ar }

/// A phrase of the app's own in both languages. Names, titles and requests are never translated.
public struct Phrase: Equatable, Sendable {
    public var en: String, ar: String
    public init(_ en: String, _ ar: String) { self.en = en; self.ar = ar }
    public func callAsFunction(_ l: Language) -> String { l == .en ? en : ar }
}
