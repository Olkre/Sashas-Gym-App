// Built instead of SGymApp.swift in a disposable project by VisualHiccupsRegression.py.
// This uses production views and synthetic local data; it never signs in or writes a workout.
import SwiftUI
import UIKit

@main
struct SGymApp: App {
    var body: some Scene {
        WindowGroup {
            if ProcessInfo.processInfo.arguments.contains("--chart-loading") {
                ChartLoadingFixture()
            } else {
                VisualFixture()
            }
        }
    }
}

private struct PresentationProbe: UIViewControllerRepresentable {
    var appeared: () -> Void
    func makeUIViewController(context: Context) -> Controller { Controller(appeared: appeared) }
    func updateUIViewController(_ controller: Controller, context: Context) {}
    final class Controller: UIViewController {
        let appeared: () -> Void
        init(appeared: @escaping () -> Void) { self.appeared = appeared; super.init(nibName: nil, bundle: nil) }
        required init?(coder: NSCoder) { fatalError() }
        override func loadView() { view = UIView(); view.isUserInteractionEnabled = false }
        override func viewDidAppear(_ animated: Bool) { super.viewDidAppear(animated); appeared() }
    }
}

private struct VisualFixture: View {
    @Namespace private var namespace
    @StateObject private var store = WorkoutSessionStore()
    @State private var presented = false
    @State private var startedAt = 0.0
    @State private var didMeasure = false

    private let exercises = Self.makeExercises()
    private static func makeExercises() -> [Exercise] {
        (0..<240).map { i in
            let groups = AddExerciseMuscleGroup.allCases
            let category = groups[i % groups.count].rawValue
            return Exercise(id: "fixture-\(i)", name: "Exercise \(i)", exerciseType: "dumbbell",
                            isArchived: false, categories: [category], primaryMuscleCategoryName: category,
                            hasMuscleActivations: false, activationCount: 0, lastUsed: nil)
        }
    }

    var body: some View {
        Button("Start session") { start() }
            .fullScreenCover(isPresented: $presented) {
                CurrentSessionView(sessionStore: store, namespace: namespace,
                    cards: [], showsDismissButton: true, sessionStartDate: .now,
                    updateBreakEndDate: { _ in }, exercises: exercises)
                    .background(PresentationProbe {
                        guard !didMeasure else { return }
                        didMeasure = true
                        print("MEASURE session_presentation_seconds=\(CACurrentMediaTime() - startedAt)")
                        fflush(stdout)
                        if ProcessInfo.processInfo.arguments.contains("--inspect-scroll") {
                            Task { @MainActor in
                                try? await Task.sleep(for: .milliseconds(250))
                                inspectScroll()
                            }
                        }
                    })
            }
            .task {
                if ProcessInfo.processInfo.arguments.contains("--auto-start") {
                    try? await Task.sleep(for: .seconds(1))
                    start()
                }
            }
    }
    @MainActor private func inspectScroll() {
        let window = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows).first { $0.isKeyWindow }!
        func descendants(_ view: UIView) -> [UIView] { [view] + view.subviews.flatMap(descendants) }
        guard let scroll = descendants(window).compactMap({ $0 as? UIScrollView })
            .filter({ $0.contentSize.height > $0.bounds.height && $0.bounds.width > 300 })
            .max(by: { $0.bounds.height < $1.bounds.height }) else { fatalError("Vertical session scroll view missing") }
        let frame = scroll.convert(scroll.bounds, to: window)
        guard let searchField = descendants(window).compactMap({ $0 as? UITextField }).first else {
            fatalError("Native search field missing")
        }
        let searchFrame = searchField.convert(searchField.bounds, to: window)
        print("MEASURE viewport_bottom=\(frame.maxY) adjusted_bottom_inset=\(scroll.adjustedContentInset.bottom) window_height=\(window.bounds.height)")
        print("MEASURE search_field_top=\(searchFrame.minY)")
        precondition(frame.maxY <= searchFrame.minY - 8, "Session tiles can scroll behind Search")
        scroll.setContentOffset(CGPoint(x: 0, y: 220), animated: false)
        print("PASS: session scroll probe")
        fflush(stdout)
    }
    private func start() { startedAt = CACurrentMediaTime(); presented = true }
}

private struct ChartLoadingFixture: View {
    @State private var history: [ExerciseProgressSession] = []
    @State private var currentSets: [ExerciseProgressSet] = []
    @State private var axis: ProgressChartAxisMode = .weight
    @State private var loading = true
    @State private var measuredHeight: CGFloat = 0

    var body: some View {
        ProgressChartView(repHistory: history, currentSessionSets: currentSets,
            axisMode: $axis, showsTitle: false, showsControls: false,
            isLoadingHistory: loading)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { measuredHeight = $0 }
            .task {
                try? await Task.sleep(for: .milliseconds(500))
                let placeholderHeight = measuredHeight
                precondition(placeholderHeight >= 320, "Loading chart lost its reserved height")
                history = (0..<16).map { i in
                    ExerciseProgressSession(sessionID: "fixture-\(i)", date: "2026-09-\(String(format: "%02d", i + 1))",
                        sets: [ExerciseProgressSet(id: "set-\(i)", reps: 8 + i % 3, weight: 35,
                            comments: nil, startTime: "2026-09-01T12:00:00Z")])
                }
                loading = false
                try? await Task.sleep(for: .seconds(1))
                let loadedHeight = measuredHeight
                precondition(abs(loadedHeight - placeholderHeight) < 1, "Late history shifted surrounding content")
                let window = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows).first { $0.isKeyWindow }!
                func descendants(_ view: UIView) -> [UIView] { [view] + view.subviews.flatMap(descendants) }
                precondition(descendants(window).compactMap { $0 as? UIScrollView }.contains {
                    $0.contentSize.width > $0.bounds.width && $0.bounds.width > 100
                }, "Late history never produced the horizontally scrolling chart")
                currentSets = [ExerciseProgressSet(id: "current", reps: 10, weight: 40,
                    comments: nil, startTime: "2026-10-06T12:00:00Z")]
                axis = .reps
                try? await Task.sleep(for: .milliseconds(500))
                precondition(abs(measuredHeight - placeholderHeight) < 1, "Set edit/axis change shifted chart footprint")
                print("MEASURE chart_placeholder_height=\(placeholderHeight) loaded_height=\(loadedHeight) edited_height=\(measuredHeight)")
                print("PASS: delayed chart history and edits keep a stable footprint")
                fflush(stdout)
            }
    }
}
