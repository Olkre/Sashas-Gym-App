import Foundation

/// Presentation experiments share the live session editor and persistence.
enum SessionExerciseDetailStyle: String, CaseIterable, Identifiable {
    case smoothSheet
    case current
    case push
    case sheet
    case fade

    var id: String { rawValue }

    var title: String {
        switch self {
        case .smoothSheet: "Smooth Sheet"
        case .current: "Current"
        case .push: "Push"
        case .sheet: "Sheet"
        case .fade: "Fade"
        }
    }

    var description: String {
        switch self {
        case .smoothSheet: "Instant open · fluid dismiss without hitch"
        case .current: "Card zoom · swipe down to close"
        case .push: "Full screen · swipe from the left edge to go back"
        case .sheet: "Native sheet · pull down to close"
        case .fade: "Quick fade · tap Close to return"
        }
    }
}


