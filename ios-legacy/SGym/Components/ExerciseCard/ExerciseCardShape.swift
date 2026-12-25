import SwiftUI

enum ExerciseCardShape {
    static func roundedRectangle(isFirst: Bool, isLast: Bool) -> UnevenRoundedRectangle {
        let baseRadius: CGFloat = 13.277
        let outerRadius: CGFloat = 21

        return UnevenRoundedRectangle(
            topLeadingRadius: isFirst ? outerRadius : baseRadius,
            bottomLeadingRadius: isLast ? outerRadius : baseRadius,
            bottomTrailingRadius: isLast ? outerRadius : baseRadius,
            topTrailingRadius: isFirst ? outerRadius : baseRadius
        )
    }
}
