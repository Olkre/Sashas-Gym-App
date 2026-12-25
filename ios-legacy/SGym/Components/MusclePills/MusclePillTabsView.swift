import SwiftUI
import UIKit

// MARK: - Model
// Mirrors the "alerts." pill bar from the reference video,
// but each tab is a muscle group instead of a task status.

struct MusclePillTab: Identifiable, Hashable {
    let id: String
    let title: String
    let systemImage: String
    let accent: Color
    let exercises: [MuscleExercise]

    init(id: String, title: String, systemImage: String, accent: Color, exercises: [MuscleExercise]) {
        self.id = id
        self.title = title
        self.systemImage = systemImage
        self.accent = accent
        self.exercises = exercises
    }
}

struct MuscleExercise: Identifiable, Hashable {
    let id = UUID()
    let title: String
    let detail: String
}

// MARK: - Demo data

extension MusclePillTab {
    private static let muscleTabs: [MusclePillTab] = [
        MusclePillTab(
            id: "chest",
            title: "Pecs",
            systemImage: "plus",
            accent: Color(red: 0.22, green: 0.78, blue: 0.35),
            exercises: [
                .init(title: "Barbell Bench Press", detail: "4 sets · Best 5 @ 185 lb"),
                .init(title: "Incline Dumbbell Press", detail: "3 sets · 2 days ago"),
                .init(title: "Low-to-High Cable Fly", detail: "3 sets · Upper chest focus"),
                .init(title: "Push-Up", detail: "Bodyweight · Warm-up"),
                .init(title: "Dumbbell Bench Press", detail: "Dumbbells · Flat bench"),
                .init(title: "Pec Deck Fly", detail: "Machine · Chest isolation"),
                .init(title: "Cable Chest Press", detail: "Cable · Standing press"),
                .init(title: "Chest Dip", detail: "Bodyweight · Forward lean"),
            ]
        ),
        MusclePillTab(
            id: "back",
            title: "Lats",
            systemImage: "asterisk",
            accent: Color(red: 0.75, green: 0.29, blue: 0.95),
            exercises: [
                .init(title: "Lat Pulldown", detail: "4 sets · 12 @ 140 lb"),
                .init(title: "Bent-Over Row", detail: "4 sets · Strict form"),
                .init(title: "Seated Cable Row", detail: "3 sets · Pause at chest"),
                .init(title: "Straight-Arm Pulldown", detail: "3 sets · Full stretch"),
                .init(title: "Pull-Up", detail: "Bodyweight · Overhand grip"),
                .init(title: "Single-Arm Dumbbell Row", detail: "Dumbbell · Bench supported"),
                .init(title: "Chest-Supported Row", detail: "Dumbbells · Incline bench"),
                .init(title: "Single-Arm Cable Pulldown", detail: "Cable · Kneeling"),
            ]
        ),
        MusclePillTab(
            id: "shoulders",
            title: "Delts",
            systemImage: "circle.fill",
            accent: Color(red: 1.0, green: 0.68, blue: 0.15),
            exercises: [
                .init(title: "Overhead Press", detail: "4 sets · Best 5 @ 95 lb"),
                .init(title: "Lateral Raise", detail: "3 sets · Side delts"),
                .init(title: "Rear-Delt Fly", detail: "3 sets · Light + controlled"),
                .init(title: "Face Pull", detail: "3 sets · Controlled tempo"),
                .init(title: "Arnold Press", detail: "Dumbbells · Rotating press"),
                .init(title: "Cable Lateral Raise", detail: "Cable · Side delts"),
                .init(title: "Reverse Pec Deck", detail: "Machine · Rear delts"),
                .init(title: "Seated Dumbbell Press", detail: "Dumbbells · Vertical press"),
            ]
        ),
        MusclePillTab(
            id: "legs",
            title: "Quads",
            systemImage: "sparkles",
            accent: Color(red: 0.30, green: 0.62, blue: 1.0),
            exercises: [
                .init(title: "Back Squat", detail: "5 sets · 5 @ 225 lb"),
                .init(title: "Leg Press", detail: "3 sets · Controlled descent"),
                .init(title: "Walking Lunges", detail: "3 sets · 20 @ 35 lb"),
                .init(title: "Leg Extension", detail: "4 sets · Full range"),
                .init(title: "Front Squat", detail: "Barbell · Front rack"),
                .init(title: "Hack Squat", detail: "Machine · Deep knee bend"),
                .init(title: "Bulgarian Split Squat", detail: "Dumbbells · Rear foot elevated"),
                .init(title: "Goblet Squat", detail: "Dumbbell · Front loaded"),
            ]
        ),
        MusclePillTab(
            id: "biceps", title: "Biceps", systemImage: "bolt.fill",
            accent: Color(red: 0.98, green: 0.38, blue: 0.5),
            exercises: [
                .init(title: "Dumbbell Curl", detail: "Dumbbells · Supinated grip"),
                .init(title: "Barbell Curl", detail: "Barbell · Standing"),
                .init(title: "Incline Dumbbell Curl", detail: "Dumbbells · Incline bench"),
                .init(title: "Preacher Curl", detail: "Machine · Supported upper arms"),
                .init(title: "Cable Curl", detail: "Cable · Constant tension"),
                .init(title: "Hammer Curl", detail: "Dumbbells · Neutral grip"),
            ]
        ),
        MusclePillTab(
            id: "triceps", title: "Triceps", systemImage: "triangle.fill",
            accent: Color(red: 0.95, green: 0.48, blue: 0.22),
            exercises: [
                .init(title: "Cable Pushdown", detail: "Cable · Straight bar"),
                .init(title: "Rope Pushdown", detail: "Cable · Rope attachment"),
                .init(title: "Overhead Cable Extension", detail: "Cable · Long head focus"),
                .init(title: "Skull Crusher", detail: "EZ bar · Flat bench"),
                .init(title: "Close-Grip Bench Press", detail: "Barbell · Narrow grip"),
                .init(title: "Triceps Dip", detail: "Bodyweight · Upright torso"),
            ]
        ),
        MusclePillTab(
            id: "abs", title: "Abs", systemImage: "diamond.fill",
            accent: Color(red: 0.25, green: 0.82, blue: 0.74),
            exercises: [
                .init(title: "Cable Crunch", detail: "Cable · Kneeling"),
                .init(title: "Hanging Leg Raise", detail: "Bodyweight · Hanging"),
                .init(title: "Reverse Crunch", detail: "Bodyweight · Floor"),
                .init(title: "Ab Wheel Rollout", detail: "Ab wheel · Kneeling"),
                .init(title: "Dead Bug", detail: "Bodyweight · Alternating sides"),
                .init(title: "Plank", detail: "Bodyweight · Isometric hold"),
            ]
        ),
        MusclePillTab(
            id: "calves", title: "Calves", systemImage: "chevron.up",
            accent: Color(red: 0.48, green: 0.75, blue: 1.0),
            exercises: [
                .init(title: "Standing Calf Raise", detail: "Machine · Straight knees"),
                .init(title: "Seated Calf Raise", detail: "Machine · Bent knees"),
                .init(title: "Leg Press Calf Raise", detail: "Machine · Forefoot on platform"),
                .init(title: "Single-Leg Calf Raise", detail: "Bodyweight · One side at a time"),
                .init(title: "Donkey Calf Raise", detail: "Machine · Hip hinge"),
                .init(title: "Dumbbell Calf Raise", detail: "Dumbbells · Standing"),
            ]
        ),
        MusclePillTab(
            id: "hamstrings", title: "Hamstrings", systemImage: "line.3.horizontal",
            accent: Color(red: 0.58, green: 0.49, blue: 0.98),
            exercises: [
                .init(title: "Romanian Deadlift", detail: "Barbell · Hip hinge"),
                .init(title: "Seated Leg Curl", detail: "Machine · Knee flexion"),
                .init(title: "Lying Leg Curl", detail: "Machine · Prone"),
                .init(title: "Nordic Curl", detail: "Bodyweight · Eccentric control"),
                .init(title: "Single-Leg Romanian Deadlift", detail: "Dumbbell · One side at a time"),
                .init(title: "Good Morning", detail: "Barbell · Hip hinge"),
            ]
        ),
        MusclePillTab(
            id: "glutes", title: "Glutes", systemImage: "flame.fill",
            accent: Color(red: 0.96, green: 0.39, blue: 0.7),
            exercises: [
                .init(title: "Hip Thrust", detail: "Barbell · Bench supported"),
                .init(title: "Glute Bridge", detail: "Bodyweight · Floor"),
                .init(title: "Cable Kickback", detail: "Cable · Hip extension"),
                .init(title: "Step-Up", detail: "Dumbbells · Elevated platform"),
                .init(title: "Hip Abduction", detail: "Machine · Seated"),
                .init(title: "Reverse Lunge", detail: "Dumbbells · Backward step"),
            ]
        ),
        MusclePillTab(
            id: "traps", title: "Traps", systemImage: "mountain.2.fill",
            accent: Color(red: 0.74, green: 0.78, blue: 0.34),
            exercises: [
                .init(title: "Dumbbell Shrug", detail: "Dumbbells · Shoulder elevation"),
                .init(title: "Barbell Shrug", detail: "Barbell · Standing"),
                .init(title: "Cable Shrug", detail: "Cable · Low pulley"),
                .init(title: "Farmer Carry", detail: "Dumbbells · Loaded carry"),
                .init(title: "Prone Y Raise", detail: "Dumbbells · Incline bench"),
                .init(title: "Trap-Bar Shrug", detail: "Trap bar · Neutral grip"),
            ]
        ),
        MusclePillTab(
            id: "forearms", title: "Forearms", systemImage: "hand.raised.fill",
            accent: Color(red: 0.83, green: 0.62, blue: 0.43),
            exercises: [
                .init(title: "Wrist Curl", detail: "Dumbbells · Palms up"),
                .init(title: "Reverse Wrist Curl", detail: "Dumbbells · Palms down"),
                .init(title: "Reverse Curl", detail: "EZ bar · Overhand grip"),
                .init(title: "Wrist Roller", detail: "Wrist roller · Controlled turns"),
                .init(title: "Dead Hang", detail: "Bodyweight · Grip hold"),
                .init(title: "Plate Pinch", detail: "Weight plates · Pinch grip"),
            ]
        ),
    ]

    static let demoTabs: [MusclePillTab] = [
        MusclePillTab(
            id: "all", title: "All", systemImage: "square.grid.2x2.fill",
            accent: Color(red: 0.56, green: 0.65, blue: 0.78),
            exercises: muscleTabs.flatMap(\.exercises)
        )
    ] + muscleTabs
}

// MARK: - View
// The native pager and glass lens share a continuous page position, so the
// lens follows a swipe rather than waiting for the next page to settle.

struct MusclePillTabsView: View {
    let tabs: [MusclePillTab]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pagePosition: CGFloat = 0
    @State private var scrollPosition = ScrollPosition(x: 0)
    @State private var isPillDragging = false
    @State private var searchText = ""
    @FocusState private var isSearchFocused: Bool
    @State private var checkedIDs: Set<UUID> = []

    init(tabs: [MusclePillTab] = MusclePillTab.demoTabs) {
        self.tabs = tabs
    }

    private var activeIndex: Int {
        min(max(Int(pagePosition.rounded()), 0), max(tabs.count - 1, 0))
    }

    var body: some View {
        GeometryReader { geometry in
            VStack(alignment: .leading, spacing: 0) {
                header
                if tabs.isEmpty {
                    ContentUnavailableView("No muscles", systemImage: "figure.strengthtraining.traditional")
                } else {
                    pager(pageWidth: geometry.size.width)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if !tabs.isEmpty {
                    bottomControls(pageWidth: geometry.size.width)
                }
            }
        }
        .background(Color.black.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .navigationTitle("Muscle Pills")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text("muscles.")
                    .font(.system(size: 44, weight: .heavy, design: .rounded))
                Text("*")
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.5))
            }
            Text("Choose a muscle. Find your next exercise.")
                .font(.footnote)
                .foregroundStyle(.white.opacity(0.5))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 20)
        .padding(.top, 16)
        .padding(.bottom, 20)
    }

    private func pillBar(pageWidth: CGFloat) -> some View {
        GlassPillBar(
            tabs: tabs.map { GlassPillItem(id: $0.id, title: $0.title, accent: $0.accent) },
            position: pagePosition,
            reduceMotion: reduceMotion,
            onTrack: { position in
                isPillDragging = true
                var transaction = Transaction()
                transaction.animation = nil
                transaction.disablesAnimations = true
                withTransaction(transaction) {
                    pagePosition = clamped(position)
                    scrollPosition.scrollTo(x: pagePosition * pageWidth)
                }
            },
            onSelect: { index in
                isPillDragging = false
                settle(on: index, pageWidth: pageWidth)
            }
        )
        .frame(height: 64)
    }

    private func bottomControls(pageWidth: CGFloat) -> some View {
        VStack(spacing: 10) {
            pillBar(pageWidth: pageWidth)
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Search \(tabs[activeIndex].title.lowercased()) exercises", text: $searchText)
                    .focused($isSearchFocused)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .onSubmit { isSearchFocused = false }
                    .accessibilityLabel("Search exercises in selected muscle")
                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .accessibilityLabel("Clear search")
                }
            }
            .font(.body)
            .padding(.horizontal, 18)
            .frame(height: 52)
            .glassEffect(.regular, in: .capsule)
            .padding(.horizontal, 20)
        }
        .padding(.top, 14)
        .padding(.bottom, 10)
        .background {
            LinearGradient(colors: [.black.opacity(0), .black.opacity(0.95), .black], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea(edges: .bottom)
        }
    }

    private func filteredExercises(for tab: MusclePillTab) -> [MuscleExercise] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return tab.exercises }
        return tab.exercises.filter {
            $0.title.localizedCaseInsensitiveContains(query) || $0.detail.localizedCaseInsensitiveContains(query)
        }
    }

    private func clamped(_ position: CGFloat) -> CGFloat {
        min(max(position, 0), CGFloat(max(tabs.count - 1, 0)))
    }

    private func settle(on index: Int, pageWidth: CGFloat) {
        let target = clamped(CGFloat(index))
        withAnimation(reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.86)) {
            scrollPosition.scrollTo(x: target * pageWidth)
        }
    }

    private func pager(pageWidth: CGFloat) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: 0) {
                ForEach(tabs) { tab in
                    exerciseList(for: tab)
                        .frame(width: pageWidth)
                        .accessibilityHidden(tab.id != tabs[activeIndex].id)
                }
            }
            .scrollTargetLayout()
        }
        .scrollIndicators(.hidden)
        .scrollTargetBehavior(.paging)
        .scrollPosition($scrollPosition)
        .onScrollGeometryChange(for: CGFloat.self) { geometry in
            guard geometry.containerSize.width > 0 else { return 0 }
            return (geometry.contentOffset.x + geometry.contentInsets.leading) / geometry.containerSize.width
        } action: { _, position in
            guard !isPillDragging else { return }
            var transaction = Transaction()
            transaction.animation = nil
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                pagePosition = clamped(position)
            }
        }
        .onChange(of: pageWidth) { _, width in
            scrollPosition.scrollTo(x: CGFloat(activeIndex) * width)
        }
    }

    private func exerciseList(for tab: MusclePillTab) -> some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 24) {
                HStack(alignment: .firstTextBaseline) {
                    Text(tab.title)
                        .font(.title2.bold())
                    Spacer()
                    Text("\(filteredExercises(for: tab).count) exercises")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                if filteredExercises(for: tab).isEmpty {
                    ContentUnavailableView.search(text: searchText)
                } else {
                    ForEach(filteredExercises(for: tab)) { exercise in
                        exerciseRow(exercise, accent: tab.accent)
                    }
                }
                Text("DEMO · \(tab.title.uppercased())")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .tracking(2)
                    .foregroundStyle(.white.opacity(0.3))
                    .padding(.top, 16)
            }
            .padding(.horizontal, 24)
            .padding(.top, 10)
            .padding(.bottom, 40)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
    }

    private func exerciseRow(_ exercise: MuscleExercise, accent: Color) -> some View {
        let isChecked = checkedIDs.contains(exercise.id)
        return Button {
            withAnimation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.85)) {
                if isChecked {
                    checkedIDs.remove(exercise.id)
                } else {
                    checkedIDs.insert(exercise.id)
                }
            }
        } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: isChecked ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(isChecked ? accent : .white.opacity(0.85))
                    .padding(.top, 2)

                VStack(alignment: .leading, spacing: 5) {
                    Text(exercise.title)
                        .font(.system(size: 17, weight: .semibold, design: .rounded))
                        .foregroundStyle(isChecked ? .white.opacity(0.45) : .white)
                        .strikethrough(isChecked, color: .white.opacity(0.45))
                        .multilineTextAlignment(.leading)
                    Text(exercise.detail)
                        .font(.system(size: 13, weight: .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.5))
                }
                Spacer(minLength: 0)
            }
            .frame(minHeight: 44, alignment: .top)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(isChecked ? "Completed" : "Not completed")
        .accessibilityHint("Toggles this demo exercise")
    }
}

#Preview {
    NavigationStack {
        MusclePillTabsView()
    }
}
