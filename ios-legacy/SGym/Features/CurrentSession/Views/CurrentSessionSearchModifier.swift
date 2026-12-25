import Combine
import SwiftUI

enum ExerciseTypeScope: String, CaseIterable, Identifiable, Hashable {
    case all = "All"
    case dumbbell = "Dumbbell"
    case barbell = "Barbell"
    case machine = "Machine"
    case cable = "Cable"
    case smith = "Smith"
    case calisthenics = "Calisthenics"
    case holds = "Holds"
    case cardio = "Cardio"
    case activity = "Activity"

    var id: String { rawValue }

    var filterLabel: String {
        self == .machine ? "Machines" : rawValue
    }

    /// The raw `Exercise.exerciseType` value this scope filters by,
    /// or nil when the scope shows every exercise.
    var typeValue: String? {
        switch self {
        case .all:
            nil
        case .dumbbell:
            "dumbbell"
        case .barbell:
            "barbell"
        case .machine:
            "machine"
        case .cable:
            "cable"
        case .smith:
            "smith"
        case .calisthenics:
            "calisthenics"
        case .holds:
            "holds"
        case .cardio:
            "cardio"
        case .activity:
            "activity"
        }
    }
}

enum ExerciseFilterMode: String {
    case types, muscles
}

struct ExerciseFilterScope: Identifiable, Hashable {
    let id: String
    let filterLabel: String
    var typeValue: String? = nil
    var muscleName: String? = nil

    static let all = ExerciseFilterScope(id: "all", filterLabel: "All")
    static let types = ExerciseTypeScope.allCases.map { scope in
        scope == .all ? all : ExerciseFilterScope(id: "type-\(scope.id)", filterLabel: scope.filterLabel, typeValue: scope.typeValue)
    }

    static func muscle(_ name: String) -> ExerciseFilterScope {
        ExerciseFilterScope(id: "muscle-\(name)", filterLabel: name, muscleName: name)
    }
}

/// Only the lightweight chip view observes continuous scroll progress.
/// The session catalog updates when the selected category changes.
@MainActor
final class ExercisePageProgress: ObservableObject {
    @Published var position: CGFloat = 0
}

struct CurrentSessionSearchModifier: ViewModifier {
    @Binding var text: String
    @Binding var isPresented: Bool
    @Binding var scope: ExerciseFilterScope
    @AppStorage(ActivityColorSettings.higherKey) private var higherActivityHex = ActivityColorSettings.defaultHigherHex
    let progress: ExercisePageProgress
    let scopes: [ExerciseFilterScope]
    var isEnabled: Bool

    private var pickerAccentColor: Color {
        ActivityColorSettings.isDefaultColor(higherActivityHex)
            ? .blue
            : ActivityColorSettings.color(hex: higherActivityHex)
    }

    func body(content: Content) -> some View {
        if isEnabled {
            content
                .searchable(
                    text: $text,
                    isPresented: $isPresented,
                    prompt: "Search exercises"
                )
                // Keep the scrolling exercise cards visible behind the floating
                // search and create controls at the bottom of the screen.
                .toolbarBackground(.hidden, for: .bottomBar)
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    ExerciseTypeScopePicker(
                        selection: $scope,
                        progress: progress,
                        scopes: scopes,
                        accentColor: pickerAccentColor
                    )
                }
        } else {
            content
        }
    }
}

/// Shared exercise chips for session search and the Progressive Blur Labs demo.
struct ExerciseTypeScopePicker: View {
    @Binding var selection: ExerciseFilterScope
    @ObservedObject var progress: ExercisePageProgress
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isShowingScopeMenu = false

    let scopes: [ExerciseFilterScope]
    var accentColor: Color = .blue

    var body: some View {
        GlassPillBar(
            tabs: scopes.map {
                GlassPillItem(id: $0.id, title: $0.filterLabel, accent: accentColor)
            },
            position: progress.position,
            reduceMotion: reduceMotion,
            indicatorHeight: 36,
            followsPageProgress: true,
            onTrack: { _ in },
            onSelect: { index in
                guard scopes.indices.contains(index) else { return }
                // The UIKit capsule owns its spring. Animating this binding also
                // scrolls through every intervening catalog and animates their
                // different heights inside the session's vertical scroll view.
                var transaction = Transaction(animation: nil)
                transaction.disablesAnimations = true
                withTransaction(transaction) {
                    selection = scopes[index]
                }
            },
            onReselect: {
                guard selection == .all else { return }
                isShowingScopeMenu = true
            }
        )
        .frame(height: 44)
        .accessibilityLabel("Exercise filters")
        .confirmationDialog("Choose a category", isPresented: $isShowingScopeMenu, titleVisibility: .visible) {
            ForEach(scopes.dropFirst()) { scope in
                Button(scope.filterLabel) {
                    selection = scope
                }
            }
        }
    }
}
