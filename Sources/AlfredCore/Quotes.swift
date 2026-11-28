import Foundation

/// One quote shown in the card under the task list.
public struct Quote: Codable, Equatable, Sendable {
    public let principle: String
    public let icon: String
    public let text: String
    public let author: String

    public init(principle: String, icon: String, text: String, author: String) {
        self.principle = principle
        self.icon = icon
        self.text = text
        self.author = author
    }
}

/// Quotes are not part of the code. They come from a `quotes.json` file you write yourself.
///
/// How to add your own quotes:
///
/// 1. Copy `Resources/quotes.example.json` to `Resources/quotes.json`
///    (git ignores `quotes.json`, so your quotes stay on your Mac).
/// 2. Edit it. Each entry has four fields:
///
///        {
///          "principle": "Your principle",
///          "icon": "⭐️",
///          "text": "Your quote goes here.",
///          "author": "Who said it"
///        }
///
///    `icon` is any emoji or short symbol. Add as many entries as you like.
/// 3. Run `make install` (or `make run`) so the file is bundled into the app.
///
/// Or, without rebuilding: put the same file at
/// `~/Library/Application Support/Alfred/quotes.json` and reopen Alfred.
/// That file wins over the bundled one.
///
/// With no quotes file, the quote card is simply hidden.
public enum Quotes {
    /// Reads the first quotes file that exists and is valid, in the order given.
    /// Returns an empty list if none is found.
    public static func load(from candidates: [URL]) -> [Quote] {
        for url in candidates where FileManager.default.fileExists(atPath: url.path) {
            do {
                let quotes = try JSONDecoder().decode([Quote].self, from: Data(contentsOf: url))
                if !quotes.isEmpty { return quotes }
            } catch {
                NSLog("Alfred: could not read \(url.path): \(error)")
            }
        }
        return []
    }

    /// A random index into `count` quotes that differs from `previous`,
    /// so every opening shows a new one. Returns nil when there are no quotes.
    public static func nextIndex<G: RandomNumberGenerator>(after previous: Int?, count: Int, using rng: inout G) -> Int? {
        guard count > 0 else { return nil }
        guard count > 1 else { return 0 }
        guard let previous, (0..<count).contains(previous) else {
            return Int.random(in: 0..<count, using: &rng)
        }
        let pick = Int.random(in: 0..<(count - 1), using: &rng)
        return pick >= previous ? pick + 1 : pick
    }

    public static func nextIndex(after previous: Int?, count: Int) -> Int? {
        var rng = SystemRandomNumberGenerator()
        return nextIndex(after: previous, count: count, using: &rng)
    }
}
