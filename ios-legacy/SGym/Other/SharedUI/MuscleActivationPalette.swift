import SwiftUI

enum MuscleActivationPalette {
    private static let stops: [(red: Double, green: Double, blue: Double)] = [
        (236 / 255.0, 241 / 255.0, 242 / 255.0), // #ECF1F2
        (255 / 255.0, 253 / 255.0, 191 / 255.0), // #FFFDBF
        (255 / 255.0, 250 / 255.0, 112 / 255.0), // #FFFA70
        (255 / 255.0, 228 / 255.0, 90 / 255.0),  // #FFE45A
        (255 / 255.0, 218 / 255.0, 28 / 255.0),  // #FFDA1C
        (199 / 255.0, 227 / 255.0, 0 / 255.0),    // #C7E300
        (162 / 255.0, 221 / 255.0, 32 / 255.0),   // #A2DD20
        (125 / 255.0, 214 / 255.0, 64 / 255.0),   // #7DD640
        (87 / 255.0, 173 / 255.0, 31 / 255.0),    // #57AD1F
        (56 / 255.0, 144 / 255.0, 0 / 255.0),     // #389000
        (56 / 255.0, 144 / 255.0, 0 / 255.0)      // #389000
    ]

    static func color(for percent: Double, activityHex: String = ActivityColorSettings.defaultHigherHex) -> Color {
        if !ActivityColorSettings.isDefaultColor(activityHex) {
            let level = (min(max(percent, 0), 100) / 10).rounded() / 10
            return ActivityColorSettings.bodyMapColor(at: level, from: activityHex)
        }
        let ratio = min(max(percent / 100, 0), 1)
        let index = min(
            Int((ratio * Double(stops.count - 1)).rounded()),
            stops.count - 1
        )
        let stop = stops[index]

        return Color(red: stop.red, green: stop.green, blue: stop.blue)
    }

    static func interpolatedColor(for percent: Double, activityHex: String = ActivityColorSettings.defaultHigherHex) -> Color {
        if !ActivityColorSettings.isDefaultColor(activityHex) {
            return ActivityColorSettings.bodyMapColor(at: percent / 100, from: activityHex)
        }
        let ratio = min(max(percent / 100, 0), 1)
        let scaledPosition = ratio * Double(stops.count - 1)
        let lowerIndex = min(Int(scaledPosition.rounded(.down)), stops.count - 2)
        let upperIndex = lowerIndex + 1
        let fraction = scaledPosition - Double(lowerIndex)
        let lower = stops[lowerIndex]
        let upper = stops[upperIndex]

        return Color(
            red: lower.red + (upper.red - lower.red) * fraction,
            green: lower.green + (upper.green - lower.green) * fraction,
            blue: lower.blue + (upper.blue - lower.blue) * fraction
        )
    }
}
