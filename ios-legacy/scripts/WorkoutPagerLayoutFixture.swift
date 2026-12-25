// Domain/map doubles for testing the actual SessionMuscleMapSection layout.
import SwiftUI

final class PagerLayoutSettings: ObservableObject {
    @Published var goalsHeight: CGFloat = 360
}

struct MuscleUsageSummaryItem {
    static func merging(_ first: [Self], with second: [Self]) -> [Self] { first + second }
}
struct WeeklyTargetItem {}
enum WeeklyTargetSessionProgress {
    struct ProgressItem { let id: String }
}
enum BodyMapGender {
    case male
    init(profileValue: String) { self = .male }
}
enum AppTheme {
    static let primaryText = Color.primary
    static let secondaryText = Color.secondary
    static let surface = Color.gray.opacity(0.1)
}
struct LiquidGlassPillButtonStyle: ViewModifier {
    func body(content: Content) -> some View { content }
}
extension Calendar {
    func startOfWeek(containing date: Date) -> Date { date }
}
@MainActor
enum PagerContentProbe {
    static var mapBodyUpdates = 0
    static var activateIndicator: (() -> Void)?
    static var indicatorSize: CGSize = .zero
}
struct PagerIndicatorButton<Label: View>: View {
    let action: () -> Void
    let label: Label
    init(action: @escaping () -> Void, @ViewBuilder label: () -> Label) {
        self.action = action
        self.label = label()
        PagerContentProbe.activateIndicator = action
    }
    var body: some View {
        Button(action: action) {
            label.onGeometryChange(for: CGSize.self) { $0.size } action: {
                PagerContentProbe.indicatorSize = $0
            }
        }
    }
}
struct MuscleMapCardView: View {
    let items: [MuscleUsageSummaryItem]
    let weeklyTargets: [WeeklyTargetItem]?
    let periodLabel: String
    let gender: BodyMapGender
    let weekStart: Date?
    let onShowCurrentWeek: (() -> Void)?
    let showsMetadata: Bool
    let diagramHeight: CGFloat
    let cardHeight: CGFloat
    let diagramPadding: CGFloat
    let diagramVerticalOffset: CGFloat
    let showsCardBackground: Bool
    var body: some View {
        PagerContentProbe.mapBodyUpdates += 1
        return Color.gray.frame(height: cardHeight)
    }
}
struct SessionWeeklyGoalsCard: View {
    @EnvironmentObject private var settings: PagerLayoutSettings
    let items: [WeeklyTargetSessionProgress.ProgressItem]
    var onSelectCategory: ((WeeklyTargetSessionProgress.ProgressItem) -> Void)?
    // A taller goal page reproduces the real pager's cross-axis size change.
    var body: some View { Color.blue.frame(height: settings.goalsHeight) }
}
final class PagerLayoutMarker: UIView {}
struct PagerLayoutProbe: UIViewRepresentable {
    var markerName = "pager-end"
    func makeUIView(context: Context) -> PagerLayoutMarker {
        let marker = PagerLayoutMarker()
        marker.accessibilityIdentifier = markerName
        return marker
    }
    func updateUIView(_ view: PagerLayoutMarker, context: Context) {}
}
struct PagerLayoutFixture: View {
    var settings = PagerLayoutSettings()
    var body: some View {
        ScrollView(.vertical) {
            VStack(spacing: 0) {
                PagerLayoutProbe(markerName: "pager-start").frame(height: 0)
                SessionMuscleMapSection(items: [], weeklyTargetItems: [.init(id: "all")])
                PagerLayoutProbe().frame(height: 1)
                Color.clear.frame(height: 900)
            }
        }
        .environmentObject(settings)
    }
}
