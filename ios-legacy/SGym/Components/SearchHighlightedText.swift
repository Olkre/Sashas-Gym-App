import SwiftUI

struct SearchHighlightedText: View {
    let title: String
    let query: String
    @State private var cachedTitle: AttributedString?
    @State private var cachedKey: Key?

    private struct Key: Hashable {
        let title: String
        let query: String
    }
    private var key: Key { Key(title: title, query: query) }

    var body: some View {
        Group {
            if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text(title)
            } else if cachedKey == key, let cachedTitle {
                Text(cachedTitle)
            } else {
                Text(title)
            }
        }
        .task(id: key) {
            guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
            var result = AttributedString(title)
            for range in ExerciseSearchMatcher.highlightedRanges(in: title, query: query) {
                if let attributedRange = Range(range, in: result) {
                    result[attributedRange].foregroundColor = AppTheme.accent
                }
            }
            guard !Task.isCancelled else { return }
            cachedTitle = result
            cachedKey = key
        }
    }
}
