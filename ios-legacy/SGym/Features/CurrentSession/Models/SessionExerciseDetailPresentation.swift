import Observation

/// Modal selection is observed by the detail container rather than rebuilding
/// the session's exercise library for every open, page change, and dismissal.
@Observable
final class SessionExerciseDetailPresentation {
    var activeIndex: Int?
    var style: SessionExerciseDetailStyle
    var lastIndex = 0
    var isSheetPresented = false

    init(style: SessionExerciseDetailStyle = .sheet) {
        self.style = style
    }

    var isFadePresented: Bool {
        style == .fade && activeIndex != nil
    }

    var usesSheetPresentation: Bool {
        style == .sheet || style == .smoothSheet
    }

    func select(_ index: Int, cardCount: Int) {
        guard activeIndex != nil, (0..<cardCount).contains(index) else { return }
        guard !usesSheetPresentation || isSheetPresented else { return }
        activeIndex = index
    }

    func presentSheet(at index: Int) {
        lastIndex = index
        activeIndex = index
        isSheetPresented = true
    }

    func requestSheetDismissal() {
        // Keep the selected page and its bindings stable until it is offscreen.
        isSheetPresented = false
    }

    func finishSheetDismissal() {
        lastIndex = activeIndex ?? lastIndex
        activeIndex = nil
        isSheetPresented = false
    }
}

