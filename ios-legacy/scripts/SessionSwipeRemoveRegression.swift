import Foundation

@main
struct SessionSwipeRemoveRegression {
    static func main() {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let sessionViewPath = root.appendingPathComponent(
            "ios-legacy/SGym/Features/CurrentSession/CurrentSessionView.swift"
        )

        guard let sessionView = try? String(contentsOf: sessionViewPath, encoding: .utf8) else {
            fputs("FAIL: could not read CurrentSessionView\n", stderr)
            exit(1)
        }

        let requirements: [(String, String)] = [
            (".onDelete(perform: removeSessionCards)", "session cards must use system onDelete swipe removal"),
            ("private func removeSessionCards(at offsets: IndexSet)", "must implement IndexSet-based removal"),
            ("persistRemovedExercise?(card)", "swipe remove must persist through the existing removal path"),
            ("sessionStore.removeStorage(for: card)", "swipe remove must clear local set storage"),
            ("allowsRemovingSessionExercises", "removal swipe must be gated for editable sessions"),
            ("scrollDisabled(true)", "nested List must not fight the parent session ScrollView"),
            ("sessionCardHeights[card.id]", "wrapped set summaries must contribute their measured card height"),
            ("sessionCards.reduce(CGFloat.zero)", "List height must sum individual cards instead of assuming fixed-height rows"),
            ("sessionCardsListHeight", "nested List must use an explicit height so cards remain visible"),
            (".frame(height: sessionCardsListHeight, alignment: .top)", "List height must be driven by sessionCardsListHeight"),
        ]

        let listStart = sessionView.range(of: "} else if allowsRemovingSessionExercises {")
        let listEnd = sessionView.range(of: "} else {\n            VStack(alignment: .leading, spacing: 4)")
        guard let listStart, let listEnd else {
            fputs("FAIL: could not find the nested session card List\n", stderr)
            exit(1)
        }
        let listSource = sessionView[listStart.lowerBound..<listEnd.lowerBound]
        if listSource.contains("SessionSwipeRemovalRow") || listSource.contains("DragGesture(") {
            fputs("FAIL: editable exercise rows must use native List gesture arbitration, not a drag competing with navigation\n", stderr)
            exit(1)
        }
        if listSource.contains(".fixedSize(horizontal: false, vertical: true)") {
            fputs("FAIL: fixedSize collapses nested List height inside the session ScrollView\n", stderr)
            exit(1)
        }

        if sessionView.contains("SessionScrollOffsetPreferenceKey") || sessionView.contains("snapDestination(offset:") {
            fputs("FAIL: session scrolling must not snap back to obsolete map anchors at idle\n", stderr)
            exit(1)
        }

        for (needle, message) in requirements where !sessionView.contains(needle) {
            fputs("FAIL: \(message)\n", stderr)
            exit(1)
        }

        print("Session swipe-to-remove regression passed.")
    }
}
