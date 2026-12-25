import Foundation

enum SessionMapScrollState {
    static let expansionThreshold: CGFloat = 72
    static let snapRange: CGFloat = 220

    enum SnapDestination: Equatable {
        case expandedTop
        case compactRest
    }

    static func isCompact(offset: CGFloat, hasReachedCompactRest: Bool) -> Bool {
        guard hasReachedCompactRest else { return true }
        return offset > expansionThreshold
    }

    static func snapDestination(offset: CGFloat) -> SnapDestination? {
        guard offset < snapRange else { return nil }
        return offset <= expansionThreshold ? .expandedTop : .compactRest
    }
}
