import SwiftUI

struct UserAvatarView: View {
    let imageURLString: String?
    let initials: String
    var size: CGFloat = 56
    var showsShadow = true
    var showsBorder = true
    @Environment(\.colorScheme) private var colorScheme

    private static let pastelBackgrounds: [Color] = [
        Color(red: 1.00, green: 0.84, blue: 0.65), // Apricot
        Color(red: 0.95, green: 0.78, blue: 0.86), // Rose
        Color(red: 0.88, green: 0.79, blue: 0.96), // Lavender
        Color(red: 0.76, green: 0.90, blue: 0.78), // Mint
        Color(red: 1.00, green: 0.94, blue: 0.68), // Butter
        Color(red: 0.80, green: 0.90, blue: 1.00), // Powder blue
        Color(red: 1.00, green: 0.79, blue: 0.72), // Peach
        Color(red: 0.85, green: 0.83, blue: 1.00), // Periwinkle
        Color(red: 0.85, green: 0.91, blue: 0.71), // Pistachio
        Color(red: 1.00, green: 0.82, blue: 0.88), // Blush
        Color(red: 0.77, green: 0.92, blue: 0.89), // Seafoam
        Color(red: 0.96, green: 0.86, blue: 0.68), // Sand
    ]

    private var imageURL: URL? {
        guard let imageURLString,
              let url = URL(string: imageURLString.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            return nil
        }

        return url
    }

    private var backgroundColor: Color {
        let seed = imageURLString?.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = (seed?.isEmpty == false ? seed : initials) ?? initials
        var hash: UInt64 = 14_695_981_039_346_656_037

        for byte in key.utf8 {
            hash ^= UInt64(byte)
            hash &*= 1_099_511_628_211
        }

        return Self.pastelBackgrounds[Int(hash % UInt64(Self.pastelBackgrounds.count))]
    }

    var body: some View {
        ZStack {
            Circle()
                .fill(backgroundColor)

            if let imageURL {
                AsyncImage(url: imageURL, transaction: Transaction(animation: .smooth(duration: 0.2))) { phase in
                    switch phase {
                    case .empty:
                        ProgressView()
                            .controlSize(.small)
                            .tint(.black.opacity(0.48))
                    case .success(let image):
                        image
                            .resizable()
                            .scaledToFill()
                    case .failure:
                        initialsView
                    @unknown default:
                        initialsView
                    }
                }
            } else {
                initialsView
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay {
            if showsBorder && colorScheme != .dark {
                Circle()
                    .stroke(.white.opacity(0.78), lineWidth: max(1, size / 28))
            }
        }
        .shadow(
            color: showsShadow ? .black.opacity(0.08) : .clear,
            radius: showsShadow ? 8 : 0,
            y: showsShadow ? 4 : 0
        )
        .accessibilityHidden(true)
    }

    private var initialsView: some View {
        Text(initials)
            .font(.system(size: max(12, size * 0.34), weight: .bold, design: .rounded))
            .foregroundStyle(.black.opacity(0.62))
            .lineLimit(1)
            .minimumScaleFactor(0.6)
    }
}

struct ExerciseRow: View {
    let exercise: Exercise
    let isAdded: Bool
    let addExercise: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Text(exercise.name)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(AppTheme.primaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.74)

            Spacer(minLength: 0)

            Button(action: addExercise) {
                Image(systemName: "plus")
                    .font(.system(size: 15, weight: .bold))
                    .labelStyle(.iconOnly)
                    .frame(width: 37, height: 27)
            }
            .buttonStyle(.plain)
            .foregroundStyle(isAdded ? .green : AppTheme.accent)
            .background(isAdded ? Color.green.opacity(0.06) : AppTheme.accentBackground, in: .rect(cornerRadius: 13.5))
            .accessibilityLabel(isAdded ? "Add set for \(exercise.name)" : "Add \(exercise.name) to workout")
        }
        .padding(10)
        .frame(maxWidth: .infinity, minHeight: 58, alignment: .leading)
        .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 13.277))
    }
}

struct ExerciseTypeIcon: View {
    let type: String

    var symbolName: String {
        switch type {
        case "cardio":
            "figure.run"
        case "activity":
            "figure.outdoor.cycle"
        case "dumbbell", "barbell", "smith":
            "dumbbell"
        case "holds":
            "timer"
        case "calisthenics":
            "figure.core.training"
        default:
            "figure.strengthtraining.traditional"
        }
    }

    var body: some View {
        Image(systemName: symbolName)
            .font(.title3.weight(.semibold))
            .foregroundStyle(.white)
            .frame(width: 42, height: 42)
            .background {
                RoundedRectangle(cornerRadius: 8)
                    .fill(.teal.gradient)
            }
            .accessibilityHidden(true)
    }
}

struct TagView: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.teal)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background {
                Capsule()
                    .fill(.teal.opacity(0.12))
            }
    }
}

struct LoadingStateView: View {
    let message: String

    var body: some View {
        VStack(spacing: 14) {
            ProgressView()
                .controlSize(.large)

            Text(message)
                .font(.headline)
        }
        .padding(24)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
    }
}

struct ErrorStateView: View {
    let message: String
    let retry: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "exclamationmark.triangle")
                .font(.largeTitle)
                .foregroundStyle(.orange)

            Text("Could not load exercises")
                .font(.headline)

            Text(message)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            Button("Try Again", action: retry)
                .buttonStyle(.borderedProminent)
        }
        .padding(24)
        .frame(maxWidth: 320)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
    }
}

struct EmptyStateView: View {
    var body: some View {
        ContentUnavailableView(
            "No exercises",
            systemImage: "dumbbell",
            description: Text("Convex returned an empty exercise library.")
        )
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
    }
}

struct AppBackground: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Group {
            if colorScheme == .dark {
                LinearGradient(
                    colors: [
                        Color(red: 0.05, green: 0.06, blue: 0.08),
                        Color(red: 0.04, green: 0.05, blue: 0.05),
                        Color(red: 0.06, green: 0.05, blue: 0.07),
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            } else {
                LinearGradient(
                    colors: [
                        Color(red: 0.93, green: 0.97, blue: 0.96),
                        Color(red: 0.88, green: 0.93, blue: 0.90),
                        Color(red: 0.98, green: 0.95, blue: 0.90),
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
        }
        .ignoresSafeArea()
    }
}
