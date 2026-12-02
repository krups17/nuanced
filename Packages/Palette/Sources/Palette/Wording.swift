/// Shared phrasing. Every sentence is about a colour and what it does next to the person, never about a
/// trait of theirs as something to fix.
enum Wording {
    /// The person's colouring as something a colour can echo or fight.
    static func trait(_ family: UndertoneFamily?) -> String {
        switch family {
        case .cool: "the cool, rosy tones in your skin"
        case .neutralCool: "the cool lean in your skin"
        case .neutral: "your balanced colouring"
        case .neutralWarm: "the warm lean in your skin"
        case .warm: "your warmth"
        case .olive: "your olive tones"
        case nil: "your colouring"
        }
    }

    static func temperatureWord(_ family: UndertoneFamily) -> String {
        switch family {
        case .cool: "cool"
        case .neutralCool: "cool-leaning"
        case .neutral: "balanced"
        case .neutralWarm: "warm-leaning"
        case .warm: "warm"
        case .olive: "olive-warm"
        }
    }

    static func chromaWord(_ traits: Traits) -> String {
        traits.isSoft ? "soft" : traits.isClear ? "clear" : "moderately bright"
    }

    static func depthWord(_ colourDepth: Double) -> String {
        switch colourDepth {
        case ..<40: "deep"
        case ..<55: "rich"
        case ..<65: "mid-depth"
        default: "light"
        }
    }

    /// e.g. "warm, soft and rich".
    static func qualities(_ traits: Traits) -> String {
        list([temperatureWord(traits.family), chromaWord(traits), depthWord(traits.colourDepth)])
    }

    static func capitalized(_ s: String) -> String {
        s.prefix(1).uppercased() + s.dropFirst()
    }

    /// "a", "a and b", "a, b and c".
    static func list(_ items: [String]) -> String {
        switch items.count {
        case 0: ""
        case 1: items[0]
        default: items.dropLast().joined(separator: ", ") + " and " + items[items.count - 1]
        }
    }
}
