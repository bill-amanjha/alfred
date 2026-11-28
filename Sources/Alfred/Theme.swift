import AlfredCore
import AppKit
import SwiftUI

/// Colours and type from the Figma file (expanded design, frame 153:158).
enum Theme {
    // Task card
    static let date = Color(hex: 0x303030)
    static let closeButton = Color(hex: 0x515151)
    static let text = Color(hex: 0x1F2924)
    static let checkboxBorder = Color(hex: 0x212121)
    static let checked = Color(hex: 0x038039)
    static let closedText = Color(hex: 0x212121)
    static let deleted = Color(hex: 0x9E9E9E)
    static let input = Color(hex: 0xEDEEE8)
    static let placeholder = Color(hex: 0x636E66)
    static let faint = Color(hex: 0x636E66).opacity(0.7)

    // Quote card
    static let quoteCard = Color(hex: 0xEDEEE8)
    static let author = Color(hex: 0x969696)
    static let principleIcon = Color(hex: 0xEBEBEB)
    static let principleIconBorder = Color(hex: 0x385C47)

    // Bubble
    static let badge = Color(hex: 0xFF0000)

    /// Inter, as in the design. Falls back to the system font if Inter isn't installed.
    static func inter(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        hasInter ? .custom("Inter", size: size).weight(weight) : .system(size: size, weight: weight)
    }

    private static let hasInter = NSFont(name: "Inter", size: 12) != nil
}

enum Assets {
    static let defaultAvatar: NSImage? = Bundle.main.image(forResource: "avatar")
    static let skull = svg("skull")
    static let addButton = svg("add-button")
    static let cardBackground: NSImage? = Bundle.main.image(forResource: "expanded-background")
    static let menuBarIcon: NSImage? = {
        guard let image = svg("menubar") else { return nil }
        image.size = NSSize(width: 24, height: 10.5) // keeps the 417 × 183 bat proportions
        image.isTemplate = true // adapts to light/dark menu bar
        return image
    }()

    private static func svg(_ name: String) -> NSImage? {
        Bundle.main.url(forResource: name, withExtension: "svg").flatMap(NSImage.init(contentsOf:))
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}

/// Small bits of UI state shared between the bubble and the overlay.
@MainActor
final class UIState: ObservableObject {
    @Published var overlayVisible = false
    /// Bumped each time the overlay opens so the add field takes focus.
    @Published var focusRequest = 0
    /// The quote under the task card, or nil when there's no quotes file (card hidden).
    /// Changes every time the overlay opens.
    @Published private(set) var quote: Quote?

    private var quotes: [Quote] = []
    private var quoteIndex: Int?
    private static let lastQuoteKey = "lastQuoteIndex"

    /// Where quotes come from, first match wins. See `Quotes` for the file format.
    static var quoteFiles: [URL] {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return [
            support.appendingPathComponent("Alfred/quotes.json"),
            Bundle.main.url(forResource: "quotes", withExtension: "json"),
        ].compactMap { $0 }
    }

    init() {
        // Start on a different quote from the last one shown, even across launches.
        quoteIndex = UserDefaults.standard.object(forKey: Self.lastQuoteKey) as? Int
        nextQuote()
    }

    /// Re-reads the quotes file (so edits show up without restarting) and picks a new one.
    func nextQuote() {
        quotes = Quotes.load(from: Self.quoteFiles)
        quoteIndex = Quotes.nextIndex(after: quoteIndex, count: quotes.count)
        quote = quoteIndex.map { quotes[$0] }
        if let quoteIndex { UserDefaults.standard.set(quoteIndex, forKey: Self.lastQuoteKey) }
    }
}
