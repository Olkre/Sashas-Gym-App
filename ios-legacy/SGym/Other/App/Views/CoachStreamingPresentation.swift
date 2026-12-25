import SwiftUI

/// Animate only the highlight, leaving the label and its layout still.
private struct CoachLoadingShimmer: ViewModifier {
    let isActive: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        content.overlay {
            if isActive && !reduceMotion {
                TimelineView(.animation(minimumInterval: 1 / 30)) { timeline in
                    GeometryReader { geometry in
                        let phase = timeline.date.timeIntervalSinceReferenceDate
                            .truncatingRemainder(dividingBy: 1.6) / 1.6
                        let width = geometry.size.width
                        LinearGradient(
                            colors: [.clear, (colorScheme == .dark ? Color.white : Color.black).opacity(0.5), .clear],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                        .frame(width: max(36, width * 0.55))
                        .offset(x: width * (phase * 1.8 - 0.6))
                    }
                }
                .mask(content)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
    }
}

extension View {
    func coachLoadingShimmer(active: Bool = true) -> some View {
        modifier(CoachLoadingShimmer(isActive: active))
    }
}

struct CoachWorkingIndicator: View {
    let title: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 8) {
            if reduceMotion {
                Image(systemName: "sparkles").font(.caption)
            } else {
                ProgressView().controlSize(.mini)
            }
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
                .coachLoadingShimmer()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
    }
}

struct CoachResponsePreparation: View {
    let title: String

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            CoachWorkingIndicator(title: title)
            VStack(alignment: .leading, spacing: 10) {
                line(fraction: 0.86)
                line(fraction: 0.66)
                line(fraction: 0.38)
            }
            .foregroundStyle(.quaternary)
            .coachLoadingShimmer()
            .accessibilityHidden(true)
        }
        .padding(.vertical, 10)
    }

    private func line(fraction: CGFloat) -> some View {
        GeometryReader { geometry in
            Capsule().frame(width: geometry.size.width * fraction, height: 8)
        }
        .frame(height: 8)
    }
}

enum CoachToolCallStatus {
    case running, completed, failed, interrupted

    var label: String {
        switch self {
        case .running: "Calling tool"
        case .completed: "Called tool"
        case .failed: "Tool failed"
        case .interrupted: "Tool interrupted"
        }
    }
}

struct CoachToolCallRow<Details: View>: View {
    let name: String
    let status: CoachToolCallStatus
    @ViewBuilder let details: () -> Details
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isExpanded = false

    private var displayName: String {
        name.replacingOccurrences(of: "sgym_", with: "")
            .replacingOccurrences(of: "_", with: " ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
                    isExpanded.toggle()
                }
            } label: {
                HStack(spacing: 7) {
                    Text("\(status.label) · \(displayName)")
                        .font(.caption)
                        .multilineTextAlignment(.leading)
                        .coachLoadingShimmer(active: status == .running)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .medium))
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                    Spacer(minLength: 0)
                }
                .foregroundStyle(status == .failed ? Color.red : Color.secondary)
                .frame(minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")
            .accessibilityHint("Shows tool input and result")

            if isExpanded {
                details()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(.quinary, in: .rect(cornerRadius: 12))
                    .padding(.bottom, 10)
                    .transition(.opacity)
            }
            Divider().opacity(0.45)
        }
    }
}

struct CoachStreamingReveal: Transition {
    let reduceMotion: Bool

    func body(content: Content, phase: TransitionPhase) -> some View {
        content
            .opacity(phase.isIdentity ? 1 : 0)
            .blur(radius: reduceMotion || phase.isIdentity ? 0 : 3)
            .offset(y: reduceMotion || phase.isIdentity ? 0 : 5)
    }
}

/// Arrival times belong to the rendered characters, so a new delta never fades
/// text the reader has already seen. Markdown delimiters can change that prefix.
struct CoachTextRevealState {
    static let duration: TimeInterval = 0.24

    struct Arrival {
        var range: Range<Int>
        let date: Date
    }

    private(set) var attributedContent = AttributedString("")
    private(set) var arrivals: [Arrival] = []

    mutating func update(_ source: String, animated: Bool, at date: Date) {
        var options = AttributedString.MarkdownParsingOptions()
        options.interpretedSyntax = .inlineOnlyPreservingWhitespace
        let next = (try? AttributedString(markdown: source, options: options)) ?? AttributedString(source)
        let prefixCount = zip(attributedContent.characters, next.characters)
            .prefix(while: { $0 == $1 }).count
        arrivals = arrivals.compactMap { arrival in
            let end = min(arrival.range.upperBound, prefixCount)
            guard animated, arrival.range.lowerBound < end,
                  date.timeIntervalSince(arrival.date) < Self.duration else { return nil }
            return Arrival(range: arrival.range.lowerBound..<end, date: arrival.date)
        }
        if animated, prefixCount < next.characters.count {
            arrivals.append(Arrival(range: prefixCount..<next.characters.count, date: date))
        }
        attributedContent = next
    }

    var deadline: Date? { arrivals.last?.date.addingTimeInterval(Self.duration) }

    var text: Text {
        var result = Text("")
        var offset = 0
        var index = attributedContent.startIndex
        for arrival in arrivals {
            let start = attributedContent.characters.index(index, offsetBy: arrival.range.lowerBound - offset)
            let end = attributedContent.characters.index(start, offsetBy: arrival.range.count)
            result = Text("\(result)\(Text(AttributedString(attributedContent[index..<start])))")
            let incoming = Text(AttributedString(attributedContent[start..<end]))
                .customAttribute(CoachTextArrival(date: arrival.date))
            result = Text("\(result)\(incoming)")
            index = end
            offset = arrival.range.upperBound
        }
        return Text("\(result)\(Text(AttributedString(attributedContent[index...])))")
    }
}

private struct CoachTextArrival: TextAttribute {
    let date: Date
}

private struct CoachTextArrivalRenderer: TextRenderer {
    let date: Date
    let reduceMotion: Bool

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        for line in layout {
            for run in line {
                guard let arrival = run[CoachTextArrival.self] else {
                    context.draw(run)
                    continue
                }
                let progress = min(1, max(0, date.timeIntervalSince(arrival.date) / CoachTextRevealState.duration))
                let eased = 1 - pow(1 - progress, 3)
                var copy = context
                copy.opacity *= eased
                if !reduceMotion, progress < 1 {
                    copy.addFilter(.blur(radius: 3 * (1 - eased)))
                    copy.translateBy(x: 0, y: 3 * (1 - eased))
                }
                copy.draw(run)
            }
        }
    }
}

struct CoachStreamingMarkdownText: View {
    let content: String
    let isStreaming: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var presentation = CoachTextRevealState()
    @State private var renderedText = Text("")
    @State private var revealDeadline: Date?

    var body: some View {
        TimelineView(.animation(paused: revealDeadline == nil)) { timeline in
            renderedText
                .textRenderer(CoachTextArrivalRenderer(date: timeline.date, reduceMotion: reduceMotion))
                .textSelection(.enabled)
        }
        .accessibilityLabel(Text(String(presentation.attributedContent.characters)))
        .onChange(of: content, initial: true) { _, _ in
            presentation.update(content, animated: isStreaming, at: .now)
            renderedText = presentation.text
            revealDeadline = presentation.deadline
        }
        .task(id: revealDeadline) {
            guard let revealDeadline else { return }
            do {
                try await Task.sleep(for: .seconds(max(0, revealDeadline.timeIntervalSinceNow)))
                renderedText = Text(presentation.attributedContent)
                self.revealDeadline = nil
            } catch { /* A newer delta owns the settling task. */ }
        }
    }
}

struct CoachStreamingCardPlaceholder: View {
    let kind: String

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                bar(width: 108, height: 12)
                bar(width: 72, height: 8)
            }
            ForEach(0..<3) { _ in
                HStack(spacing: 12) {
                    Circle().fill(.quaternary).frame(width: 34, height: 34)
                    VStack(alignment: .leading, spacing: 8) {
                        bar(width: 126, height: 9)
                        bar(width: 88, height: 7)
                    }
                    Spacer(minLength: 0)
                }
                .padding(10)
                .background(.quinary, in: .rect(cornerRadius: 14))
            }
        }
        .coachLoadingShimmer()
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background, in: .rect(cornerRadius: 20))
        .overlay { RoundedRectangle(cornerRadius: 20).strokeBorder(.quaternary, lineWidth: 0.5) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Preparing \(kind.isEmpty ? "training card" : kind.replacingOccurrences(of: "-", with: " "))")
    }

    private func bar(width: CGFloat, height: CGFloat) -> some View {
        Capsule().fill(.quaternary).frame(width: width, height: height)
    }
}
