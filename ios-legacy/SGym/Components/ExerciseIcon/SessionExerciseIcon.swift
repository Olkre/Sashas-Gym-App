import SwiftUI

/// The normalized outline supplied for the exercise detail badge.
struct ExerciseBadgeShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: 0, y: 136.392))
        path.addCurve(to: CGPoint(x: 13.7021, y: 33.1551), control1: CGPoint(x: 0, y: 80.7549), control2: CGPoint(x: 0, y: 52.9365))
        path.addCurve(to: CGPoint(x: 33.1551, y: 13.7021), control1: CGPoint(x: 18.9661, y: 25.5556), control2: CGPoint(x: 25.5556, y: 18.9661))
        path.addCurve(to: CGPoint(x: 136.392, y: 0), control1: CGPoint(x: 52.9365, y: 0), control2: CGPoint(x: 80.7549, y: 0))
        path.addCurve(to: CGPoint(x: 239.628, y: 13.7021), control1: CGPoint(x: 192.028, y: 0), control2: CGPoint(x: 219.847, y: 0))
        path.addCurve(to: CGPoint(x: 259.081, y: 33.1551), control1: CGPoint(x: 247.228, y: 18.9661), control2: CGPoint(x: 253.817, y: 25.5556))
        path.addCurve(to: CGPoint(x: 272.783, y: 136.392), control1: CGPoint(x: 272.783, y: 52.9365), control2: CGPoint(x: 272.783, y: 80.7549))
        path.addCurve(to: CGPoint(x: 259.081, y: 239.628), control1: CGPoint(x: 272.783, y: 192.028), control2: CGPoint(x: 272.783, y: 219.847))
        path.addCurve(to: CGPoint(x: 239.628, y: 259.081), control1: CGPoint(x: 253.817, y: 247.228), control2: CGPoint(x: 247.228, y: 253.817))
        path.addCurve(to: CGPoint(x: 136.392, y: 272.783), control1: CGPoint(x: 219.847, y: 272.783), control2: CGPoint(x: 192.028, y: 272.783))
        path.addCurve(to: CGPoint(x: 33.1551, y: 259.081), control1: CGPoint(x: 80.7549, y: 272.783), control2: CGPoint(x: 52.9365, y: 272.783))
        path.addCurve(to: CGPoint(x: 13.7021, y: 239.628), control1: CGPoint(x: 25.5556, y: 253.817), control2: CGPoint(x: 18.9661, y: 247.228))
        path.addCurve(to: CGPoint(x: 0, y: 136.392), control1: CGPoint(x: 0, y: 219.847), control2: CGPoint(x: 0, y: 192.028))
        path.closeSubpath()
        return path.applying(CGAffineTransform(scaleX: rect.width / 272.783, y: rect.height / 272.783))
            .applying(CGAffineTransform(translationX: rect.minX, y: rect.minY))
    }
}

struct ExerciseGlassBadge: View {
    var exercise: Exercise
    var size: CGFloat = 92
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let colors = pastelColors
        let shape = ExerciseBadgeShape()
        ZStack {
            if reduceTransparency {
                shape.fill(colors.background)
            } else {
                shape.fill(colors.background.opacity(0.8))
                    .glassEffect(.regular.tint(colors.background), in: shape)
            }
            SessionExerciseIcon(exercise: exercise, size: size)
                .foregroundStyle(colors.foreground.opacity(0.8))
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    // Keep this palette local to the standalone detail, independent of session cards.
    private var pastelColors: (background: Color, foreground: Color) {
        let palette: [(Color, Color)] = [
            (Color(red: 0.81, green: 0.98, blue: 0.87), Color(red: 0.20, green: 0.58, blue: 0.38)),
            (Color(red: 0.82, green: 0.95, blue: 0.96), Color(red: 0.07, green: 0.45, blue: 0.49)),
            (Color(red: 0.92, green: 0.88, blue: 0.98), Color(red: 0.47, green: 0.32, blue: 0.67)),
            (Color(red: 0.996, green: 0.949, blue: 0.773), Color(red: 0.65, green: 0.49, blue: 0.12)),
            (Color(red: 0.83, green: 0.93, blue: 0.99), Color(red: 0.18, green: 0.53, blue: 0.81)),
            (Color(red: 0.99, green: 0.84, blue: 0.85), Color(red: 0.79, green: 0.23, blue: 0.29))
        ]
        let seed = exercise.name.unicodeScalars.reduce(0) { $0 + Int($1.value) }
        return palette[seed % palette.count]
    }
}

private struct SessionExerciseIconColorKey: EnvironmentKey {
    static let defaultValue = ActivityColorSettings.defaultHigherHex
}

extension EnvironmentValues {
    var sessionExerciseIconColorHex: String {
        get { self[SessionExerciseIconColorKey.self] }
        set { self[SessionExerciseIconColorKey.self] = newValue }
    }
}

/// One preference subscription for the app tree instead of one for each tile.
struct SessionExerciseIconColorProvider: ViewModifier {
    @AppStorage(ActivityColorSettings.higherKey) private var higherActivityHex = ActivityColorSettings.defaultHigherHex

    func body(content: Content) -> some View {
        content.environment(\.sessionExerciseIconColorHex, higherActivityHex)
    }
}

struct SessionExerciseIcon: View {
    let title: String
    private var exerciseID: String? = nil
    @ObservedObject private var generation = ExerciseIconGeneration.shared
    let exerciseType: String?
    let selectedIconName: String?
    let size: CGFloat
    @Environment(\.sessionExerciseIconColorHex) private var higherActivityHex

    init(exercise: Exercise, size: CGFloat) {
        exerciseID = exercise.id
        self.title = exercise.name
        self.exerciseType = exercise.exerciseType
        selectedIconName = exercise.icon
        self.size = size
    }

    init(card: AppCardItem, size: CGFloat) {
        exerciseID = card.exerciseID
        title = card.title
        exerciseType = nil
        selectedIconName = card.icon
        self.size = size
    }

    init(sessionExercise: RecentSessionExercise, size: CGFloat) {
        exerciseID = sessionExercise.exerciseId
        title = sessionExercise.exerciseName
        exerciseType = sessionExercise.exerciseType
        selectedIconName = sessionExercise.icon
        self.size = size
    }

    init(title: String, exerciseType: String? = nil, selectedIconName: String? = nil, size: CGFloat = 36) {
        self.title = title
        self.exerciseType = exerciseType
        self.selectedIconName = selectedIconName
        self.size = size
    }

    var body: some View {
        Group {
            if let icon = generation.icon(for: exerciseID, original: selectedIconName),
               let url = ExerciseIconGeneration.imageURL(for: icon) {
                GeneratedExerciseIconImage(url: url, padding: size * 0.18)
                    .frame(width: size, height: size)
            } else if let assetName {
                Image(assetName)
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .padding(size * 0.18)
            } else if let systemIconName {
                Image(systemName: systemIconName)
                    .font(.system(size: size * 0.52, weight: .semibold))
            } else {
                Image(systemName: "dumbbell.fill")
                    .font(.system(size: size * 0.52, weight: .semibold))
            }
        }
        .modifier(CustomActivityIconTint(
            colorHex: higherActivityHex,
            exerciseName: title
        ))
    }

    private struct CustomActivityIconTint: ViewModifier {
        let colorHex: String
        let exerciseName: String

        @ViewBuilder
        func body(content: Content) -> some View {
            if ActivityColorSettings.isDefaultColor(colorHex) {
                content
            } else {
                content.foregroundStyle(
                    ActivityColorSettings.exerciseIconColor(for: exerciseName, from: colorHex)
                )
            }
        }
    }

    private var effectiveIconName: String? {
        if let selectedIconName { return selectedIconName }
        return Self.resolveDefaultIcon(title: title, exerciseType: exerciseType)
    }

    private var assetName: String? {
        if let effectiveIconName,
           effectiveIconName.hasPrefix("ExerciseIcons/"),
           effectiveIconName != "ExerciseIcons/cardio" {
            return effectiveIconName
        }

        return nil
    }

    private var systemIconName: String? {
        guard let effectiveIconName else {
            return exerciseType == "cardio" ? "figure.run" : nil
        }
        if effectiveIconName == "ExerciseIcons/cardio" {
            return "figure.run"
        }
        return effectiveIconName.hasPrefix("ExerciseIcons/") ? nil : effectiveIconName
    }

    static func resolveDefaultIcon(title: String, exerciseType: String?) -> String? {
        let t = title.lowercased()
        if t.contains("bench") { return "ExerciseIcons/benchpress" }
        if t.contains("overhead extension") || t.contains("overhead") { return "ExerciseIcons/tricepoverheadextension" }
        if t.contains("tricep") || t.contains("pushdown") { return "ExerciseIcons/tricepoverheadextension" }
        if t.contains("lat pull") || t.contains("pulldown") { return "ExerciseIcons/latpulldown" }
        if t.contains("barbell row") { return "ExerciseIcons/barbellrow" }
        if t.contains("cable row") || t.contains("seated row") { return "ExerciseIcons/cablerow" }
        if t.contains("cable lateral") || t.contains("lateral raise") { return "ExerciseIcons/cablelateralraise" }
        if t.contains("cable") { return "ExerciseIcons/cable" }
        if t.contains("face pull") { return "ExerciseIcons/facepull" }
        if t.contains("pec deck") || t.contains("fly") { return "ExerciseIcons/pecdeck" }
        if t.contains("dip") { return "ExerciseIcons/dipstation" }
        if t.contains("curl") { return "ExerciseIcons/hammercurl" }
        if t.contains("squat") { return "ExerciseIcons/squat" }
        if t.contains("leg press") { return "ExerciseIcons/legpress" }
        if t.contains("leg extension") { return "ExerciseIcons/legextension" }
        if t.contains("leg curl") || t.contains("hamstring") { return "ExerciseIcons/legcurl" }
        if t.contains("smith") { return "ExerciseIcons/smithmachine" }
        if t.contains("barbell") || t.contains("deadlift") { return "ExerciseIcons/barbell" }
        if t.contains("pull-up") || t.contains("chin-up") { return "ExerciseIcons/pullupbar" }
        if t.contains("push-up") || t.contains("bodyweight") { return "ExerciseIcons/bodyweight" }
        if t.contains("abs") || t.contains("crunch") { return "ExerciseIcons/absmachine" }
        if t.contains("run") || t.contains("treadmill") { return "figure.run" }
        if t.contains("walk") { return "figure.walk" }
        if t.contains("cycle") || t.contains("bike") { return "figure.outdoor.cycle" }
        if t.contains("machine") { return "ExerciseIcons/machine" }
        if let type = exerciseType?.lowercased() {
            switch type {
            case "barbell": return "ExerciseIcons/barbell"
            case "cable": return "ExerciseIcons/cable"
            case "machine": return "ExerciseIcons/machine"
            case "smith": return "ExerciseIcons/smithmachine"
            case "calisthenics": return "ExerciseIcons/bodyweight"
            case "cardio": return "figure.run"
            default: break
            }
        }
        return nil
    }
}

/// Generated PNG alpha is tinted just like the bundled template icons.
struct GeneratedExerciseIconImage: View {
    let url: URL
    var padding: CGFloat = 0

    var body: some View {
        AsyncImage(url: url) { phase in
            if let image = phase.image {
                image.renderingMode(.template).resizable().scaledToFit().padding(padding)
            } else {
                Image(systemName: "dumbbell.fill").resizable().scaledToFit().padding(padding)
            }
        }
    }
}
