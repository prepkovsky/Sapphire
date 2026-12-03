import Foundation
import SapphireCore
import SwiftUI

// MARK: Note

public struct NoteWidget: SapphireWidget {
    public struct Options: Codable, Equatable, Sendable {
        public var text: String
        public var color: WidgetColor

        public init(text: String = "Write something in the editor ✏️", color: WidgetColor = .yellow) {
            self.text = text
            self.color = color
        }

        private enum CodingKeys: String, CodingKey { case text, color }

        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            text = container.value(.text, default: "")
            color = container.value(.color, default: .yellow)
        }
    }

    public static let kind = "note"
    public static let displayName = "Note"
    public static let symbol = "note.text"
    public static let color = Color.yellow
    public static let sizes: [WidgetSize] = [.small, .medium, .large]
    public static let defaultOptions = Options()
    public static let category = WidgetCategory.personal

    /// What's written is the person's.
    public static func shared(_ options: Options) -> Options {
        var options = options
        options.text = Options().text
        return options
    }

    public static func variants(for size: WidgetSize) -> [WidgetVariant] {
        [WidgetVariant("sticky", "Sticky Note"), WidgetVariant("plain", "Plain")]
    }

    public static func makeView(options: Options, context: WidgetContext) -> some View {
        NoteView(options: options, context: context)
    }
}

struct NoteView: View {
    @Environment(\.isWidgetMonochrome) private var isMonochrome
    @Environment(\.widgetFontDesign) private var pickedDesign
    let options: NoteWidget.Options
    let context: WidgetContext

    private var fontSize: CGFloat {
        let base: CGFloat = context.size == .large ? 22 : context.size == .medium ? 19 : 17
        return options.text.count > 120 ? base * 0.8 : base
    }

    private var text: String {
        options.text.isEmpty ? "Write something in the editor" : options.text
    }

    var body: some View {
        if context.variant == "plain" {
            Text(text)
                .foregroundStyle(options.text.isEmpty ? .secondary : .primary)
                .widgetFont(size: fontSize, weight: .medium, design: .rounded)
                .minimumScaleFactor(0.5)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(18)
        } else {
            // Paper, whatever the widget's own background: dark ink on a light colour, with a folded corner.
            ZStack(alignment: .topLeading) {
                (isMonochrome ? Color(white: 0.9) : options.color.paper)
                LinearGradient(colors: [.white.opacity(0.25), .clear], startPoint: .top, endPoint: .center)
                Text(text)
                    // Handwriting, unless a font was picked for the widget.
                    .font(pickedDesign.map { .system(size: fontSize, weight: .semibold, design: $0) } ?? .custom("Noteworthy-Bold", size: fontSize))
                    .foregroundStyle(Color.black.opacity(options.text.isEmpty ? 0.4 : 0.78))
                    .minimumScaleFactor(0.5)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(18)
                FoldedCorner()
                    .fill(Color.black.opacity(0.12))
                    .frame(width: 26, height: 26)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            }
            .environment(\.colorScheme, .light)
        }
    }
}

private struct FoldedCorner: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

// MARK: Quote

public struct QuoteWidget: SapphireWidget {
    public struct Options: Codable, Equatable, Sendable {
        public init() {}
    }

    public static let kind = "quote"
    public static let displayName = "Quote of the Day"
    public static let symbol = "quote.opening"
    public static let color = Color.brown
    public static let sizes: [WidgetSize] = [.medium, .small, .large]
    public static let defaultOptions = Options()
    public static let category = WidgetCategory.personal

    public static func variants(for size: WidgetSize) -> [WidgetVariant] {
        [WidgetVariant("classic", "Classic"), WidgetVariant("bold", "Bold")]
    }

    /// The same quote all day, a different one each day, going through all of them before any comes back.
    static func quote(on date: Date, calendar: Calendar = .current) -> Quote {
        let day = calendar.dateComponents([.day], from: Date(timeIntervalSince1970: 0), to: calendar.startOfDay(for: date)).day ?? 0
        return quotes[((day % quotes.count) + quotes.count) % quotes.count]
    }

    struct Quote: Hashable {
        var text: String
        var author: String
    }

    /// Old enough to be free to use, and said or written by who they're credited to.
    static let quotes: [Quote] = [
        Quote(text: "Well begun is half done.", author: "Aristotle"),
        Quote(text: "The journey of a thousand miles begins with one step.", author: "Lao Tzu"),
        Quote(text: "No man ever steps in the same river twice.", author: "Heraclitus"),
        Quote(text: "Waste no more time arguing about what a good man should be. Be one.", author: "Marcus Aurelius"),
        Quote(text: "Very little is needed to make a happy life.", author: "Marcus Aurelius"),
        Quote(text: "While we are postponing, life speeds by.", author: "Seneca"),
        Quote(text: "Life is long, if you know how to use it.", author: "Seneca"),
        Quote(text: "The unexamined life is not worth living.", author: "Socrates"),
        Quote(text: "Fortune favours the bold.", author: "Virgil"),
        Quote(text: "Art is long, life is short.", author: "Hippocrates"),
        Quote(text: "I think, therefore I am.", author: "René Descartes"),
        Quote(text: "Well done is better than well said.", author: "Benjamin Franklin"),
        Quote(text: "Lost time is never found again.", author: "Benjamin Franklin"),
        Quote(text: "One today is worth two tomorrows.", author: "Benjamin Franklin"),
        Quote(text: "Time is money.", author: "Benjamin Franklin"),
        Quote(text: "Nothing will come of nothing.", author: "William Shakespeare"),
        Quote(text: "All that glisters is not gold.", author: "William Shakespeare"),
        Quote(text: "What is now proved was once only imagined.", author: "William Blake"),
        Quote(text: "Energy is eternal delight.", author: "William Blake"),
        Quote(text: "Nothing great was ever achieved without enthusiasm.", author: "Ralph Waldo Emerson"),
        Quote(text: "Simplicity, simplicity, simplicity!", author: "Henry David Thoreau"),
        Quote(text: "If one advances confidently in the direction of his dreams, he will meet with a success unexpected in common hours.",
              author: "Henry David Thoreau"),
        Quote(text: "I am large, I contain multitudes.", author: "Walt Whitman"),
        Quote(text: "Hope is the thing with feathers that perches in the soul.", author: "Emily Dickinson"),
        Quote(text: "I dwell in Possibility.", author: "Emily Dickinson"),
        Quote(text: "We are all in the gutter, but some of us are looking at the stars.", author: "Oscar Wilde"),
        Quote(text: "He who has a why to live can bear almost any how.", author: "Friedrich Nietzsche"),
        Quote(text: "Genius is one per cent inspiration and ninety-nine per cent perspiration.", author: "Thomas Edison"),
        Quote(text: "The best way out is always through.", author: "Robert Frost"),
        Quote(text: "It is always darkest just before the day dawneth.", author: "Thomas Fuller"),
        Quote(text: "Fall seven times, stand up eight.", author: "Japanese proverb"),
        Quote(text: "Little by little, one goes far.", author: "Spanish proverb"),
        Quote(text: "Rome wasn't built in a day.", author: "Proverb"),
        Quote(text: "A smooth sea never made a skilled sailor.", author: "Proverb"),
        Quote(text: "Where there's a will, there's a way.", author: "Proverb"),
        Quote(text: "Even a stopped clock is right twice a day.", author: "Proverb"),
    ]

    public static func makeView(options: Options, context: WidgetContext) -> some View {
        QuoteView(context: context)
    }
}

struct QuoteView: View {
    let context: WidgetContext

    var body: some View {
        TimelineView(MidnightSchedule()) { timeline in
            let quote = QuoteWidget.quote(on: timeline.date)
            if context.variant == "bold" {
                bold(quote)
            } else {
                classic(quote)
            }
        }
    }

    /// Short quotes set larger, so they fill the widget.
    private func textSize(_ quote: QuoteWidget.Quote) -> CGFloat {
        let sizes: [CGFloat] = switch context.size {
        case .large: [36, 30, 24]
        case .small: [18, 16, 14]
        default: [24, 20, 17]
        }
        return quote.text.count < 40 ? sizes[0] : quote.text.count < 80 ? sizes[1] : sizes[2]
    }

    private func classic(_ quote: QuoteWidget.Quote) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(quote.text)
                .widgetFont(size: textSize(quote), weight: .regular, design: .serif)
                .italic()
                .minimumScaleFactor(0.5)
            Spacer(minLength: 0)
            Text("— \(quote.author)")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                // Wider fonts, such as Mono, would cut a long name short.
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(18)
    }

    private func bold(_ quote: QuoteWidget.Quote) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Image(systemName: "quote.opening")
                .font(.system(size: context.size == .small ? 20 : 26, weight: .black))
                .foregroundStyle(.secondary)
            Text(quote.text)
                .widgetFont(size: textSize(quote), weight: .heavy, design: .rounded)
                .minimumScaleFactor(0.5)
            Spacer(minLength: 0)
            Text(quote.author.uppercased())
                .font(.system(size: 11, weight: .bold))
                .tracking(1)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(18)
    }
}
