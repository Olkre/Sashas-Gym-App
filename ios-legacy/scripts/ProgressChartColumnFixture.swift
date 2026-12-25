import SwiftUI
import UIKit

@main
final class ChartColumnRegressionApp: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let config = UISceneConfiguration(name: "Chart", sessionRole: session.role)
        config.delegateClass = ChartColumnRegressionScene.self
        return config
    }
}

final class ChartColumnRegressionScene: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let root = UIViewController()
        root.view.backgroundColor = .systemBackground
        let window = UIWindow(windowScene: scene)
        window.rootViewController = root
        self.window = window
        window.makeKeyAndVisible()
        Task { @MainActor in
            func check(_ condition: Bool, _ message: String) {
                if !condition { print("FAIL: \(message)"); fflush(stdout); exit(1) }
            }
            func makeSet(_ id: String, _ reps: Int, _ weight: Double) -> ExerciseProgressSet {
                ExerciseProgressSet(id: id, reps: reps, weight: weight, comments: nil, startTime: "")
            }
            let history = [ExerciseProgressSession(sessionID: "previous", date: "2026-11-01",
                sets: [makeSet("a", 8, 135), makeSet("b", 10, 95), makeSet("c", 12, 65)])]
            let current = [makeSet("d", 6, 155), makeSet("e", 8, 135)]
            let layout = ProgressChartLayout.build(repHistory: history, currentSessionSets: current,
                historicalSessionLimit: 12, allowsLoadingMoreHistory: true,
                axisMode: .reps, metricStyle: .strength, chartHeight: 200)
            check(ProgressChartLayout.estimatedOneRepMax(makeSet("single", 1, 200)) == 200, "Single-rep estimate changed actual load")
            check(abs(ProgressChartLayout.estimatedOneRepMax(makeSet("ten", 10, 150)) - 200) < 0.001, "Epley estimate is incorrect")
            check(ProgressChartLayout.estimatedOneRepMax(makeSet("zero", 10, 0)) == 0, "Bodyweight-only set got a load estimate")
            let estimated = ProgressChartLayout.build(repHistory: history, currentSessionSets: current,
                historicalSessionLimit: 12, allowsLoadingMoreHistory: false,
                axisMode: .oneRepMax, metricStyle: .strength, chartHeight: 200)
            check(estimated.barModels.allSatisfy { $0.segments.count == 1 && $0.segments[0].estimatedOneRepMax != nil },
                  "1RM chart must show one best estimated set per session")
            check(ProgressChartAxisMode.available(for: .timed(intensityTitle: "Effort")) == [.reps, .weight], "Timed chart exposed 1RM")
            let stats = ExerciseProgressStats(totalSessions: 2, totalSets: 6, totalReps: 30, averageWeight: 100)
            let base = ExerciseProgressResponse(exercise: .init(id: "bench", name: "Bench"), highestWeight: nil,
                stats: stats, repHistory: history, hasMoreHistory: true)
            let older = ExerciseProgressSession(sessionID: "older", date: "2026-10-01", sets: current)
            let page = ExerciseProgressResponse(exercise: base.exercise, highestWeight: nil, stats: stats,
                repHistory: history + [older], hasMoreHistory: false)
            let merged = base.appendingHistoryPage(page)
            check(merged.repHistory.map(\.id) == ["previous", "older"] && merged.hasMoreHistory == false,
                  "History pages were not deduplicated or exhaustion was lost")
            let otherExercise = ExerciseProgressResponse(exercise: .init(id: "squat", name: "Squat"), highestWeight: nil,
                stats: stats, repHistory: [older], hasMoreHistory: false)
            check(base.appendingHistoryPage(otherExercise).repHistory == base.repHistory, "History from another exercise was merged")
            let colors: [UIColor] = [.systemBlue, .systemCyan, .systemTeal, .systemMint]
            var columns: [ProgressChartColumnView] = []
            for (index, model) in layout.barModels.enumerated() {
                let column = ProgressChartColumnView(frame: CGRect(x: 32 + index * 76, y: 160, width: 56, height: 200))
                root.view.addSubview(column)
                let config = ProgressChartColumnView.Configuration(model: model, metricStyle: .strength,
                    colors: colors, currentColor: .label, textColor: .label)
                column.update(config)
                column.layoutIfNeeded()
                let layers = column.layer.sublayers ?? []
                let labels = column.subviews
                check(!layers.isEmpty && !labels.isEmpty, "Column was not rendered")
                for _ in 0..<100 {
                    column.update(config)
                    column.layoutIfNeeded()
                }
                check(column.layer.sublayers == layers && column.subviews == labels,
                      "Unchanged inputs rebuilt chart layers or labels")
                check(column.layer.animationKeys() == nil, "Column update started an implicit animation")
                check(labels.compactMap { ($0 as? UILabel)?.attributedText?.string }.joined().contains("lb"),
                      "Strength label units were lost")
                columns.append(column)
            }
            let currentColumn = columns[1]
            let oldLayers = currentColumn.layer.sublayers!
            let weightLayout = ProgressChartLayout.build(repHistory: history, currentSessionSets: current + [makeSet("f", 10, 175)],
                historicalSessionLimit: 12, allowsLoadingMoreHistory: true,
                axisMode: .weight, metricStyle: .strength, chartHeight: 200)
            currentColumn.update(.init(model: weightLayout.barModels[1], metricStyle: .strength,
                                      colors: colors, currentColor: .label, textColor: .label))
            currentColumn.layoutIfNeeded()
            check(currentColumn.layer.sublayers != oldLayers, "Live set/axis change failed to redraw")
            check(currentColumn.subviews.contains { $0 is UIImageView }, "Personal record trophy was lost")
            let timedSets = [makeSet("t", 90, 75)]
            let timed = ProgressChartLayout.build(repHistory: [], currentSessionSets: timedSets,
                historicalSessionLimit: 12, allowsLoadingMoreHistory: false,
                axisMode: .reps, metricStyle: .timed(intensityTitle: "Effort"), chartHeight: 200)
            let timedColumn = ProgressChartColumnView(frame: CGRect(x: 220, y: 160, width: 56, height: 200))
            root.view.addSubview(timedColumn)
            timedColumn.update(.init(model: timed.barModels[0], metricStyle: .timed(intensityTitle: "Effort"),
                                     colors: colors, currentColor: .label, textColor: .label))
            timedColumn.layoutIfNeeded()
            check(timedColumn.subviews.compactMap { ($0 as? UILabel)?.attributedText?.string }.joined().contains("1:30@75%"),
                  "Timed duration/intensity labels changed")
            let beforeResize = timedColumn.layer.sublayers!
            timedColumn.frame.size.width = 70
            timedColumn.layoutIfNeeded()
            check(timedColumn.layer.sublayers != beforeResize, "Resizing retained stale geometry")
            let empty = ProgressChartBarModel(session: .init(id: "empty", label: "Empty", dateValue: nil,
                sets: [], isCurrent: false), totalHeight: 0, segments: [])
            timedColumn.update(.init(model: empty, metricStyle: .strength, colors: [], currentColor: .label, textColor: .label))
            timedColumn.layoutIfNeeded()
            check(timedColumn.subviews.isEmpty && (timedColumn.layer.sublayers ?? []).isEmpty, "Empty data retained stale content: \(timedColumn.subviews.count) views, \(timedColumn.layer.sublayers?.count ?? 0) layers")
            let estimateColumn = ProgressChartColumnView(frame: CGRect(x: 290, y: 160, width: 56, height: 200))
            root.view.addSubview(estimateColumn)
            estimateColumn.update(.init(model: estimated.barModels.last!, metricStyle: .strength, colors: colors,
                                        currentColor: .label, textColor: .label))
            estimateColumn.layoutIfNeeded()
            check(estimateColumn.subviews.compactMap { ($0 as? UILabel)?.attributedText?.string }.joined().contains("lb"),
                  "Estimated column lost its load label")
            // A real SwiftUI Button/representable also exercises resolved theme colors.
            let swiftUI = UIHostingController(rootView: HStack(spacing: 20) {
                ForEach(weightLayout.barModels) { model in
                    ProgressChartBar(model: model, chartHeight: 200, barWidth: 56,
                        stackColors: [.blue, .cyan, .teal, .mint], currentColor: .primary,
                        isSelected: model.session.isCurrent, onPress: {})
                }
            }.environment(\.colorScheme, .dark).padding(24).background(Color.black))
            root.addChild(swiftUI)
            swiftUI.view.frame = CGRect(x: 16, y: 420, width: 330, height: 280)
            root.view.addSubview(swiftUI.view)
            swiftUI.didMove(toParent: root)
            try? await Task.sleep(for: .milliseconds(500))
            let renderer = UIGraphicsImageRenderer(bounds: window.bounds)
            let image = renderer.image { _ in window.drawHierarchy(in: window.bounds, afterScreenUpdates: true) }
            let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("chart.png")
            try? image.pngData()?.write(to: url)
            print("PASS: 100 unchanged updates reuse layers/labels; live sets, axes, records, timed metrics, resizing, empty data, 1RM, deduplicated history paging and SwiftUI theme rendering")
            fflush(stdout)
            exit(0)
        }
    }
}
