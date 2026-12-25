import SwiftUI

struct ExerciseProgressChartCard: View {
    let exerciseID: String
    let authToken: String?
    let currentSessionSets: [WorkoutSet]
    @Binding var axisMode: ProgressChartAxisMode
    var metricStyle: ProgressChartMetricStyle = .strength
    var showsTitle = true
    var showsControls = true
    var chartHorizontalPadding: CGFloat = 16
    var showsEmptyState = false
    /// When false, the parent is responsible for choosing the initial axis mode.
    var appliesPreferredAxisMode = true

    @State private var progress: ExerciseProgressResponse?
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var didApplyPreferredAxisMode = false
    @State private var hasUserManuallySelectedAxisMode = false
    @State private var didFinishLoading = false

    private let client = ConvexClient(deploymentURL: ConvexConfiguration.deploymentURL)

    var body: some View {
        Group {
            if showsEmptyState && shouldShowEmptyState {
                noHistoryView
                    .transition(.opacity)
            } else {
                ProgressChartView(
                    repHistory: progress?.repHistory ?? [],
                    currentSessionSets: currentProgressSets,
                    axisMode: $axisMode,
                    metricStyle: metricStyle,
                    showsTitle: showsTitle,
                    showsControls: showsControls,
                    chartHorizontalPadding: chartHorizontalPadding,
                    isLoadingHistory: authToken != nil && !didFinishLoading && progress == nil
                )
            }
        }
        .onAppear {
            applyPreferredAxisMode(animated: false)
        }
        .task(id: "\(exerciseID)-\(authToken ?? "guest")") {
            hasUserManuallySelectedAxisMode = false
            applyPreferredAxisMode(animated: false)
            await loadProgress()
        }
        .onChange(of: currentProgressSets) { _, _ in
            guard !hasUserManuallySelectedAxisMode else { return }
            applyPreferredAxisMode(animated: true)
        }
    }

    private var currentProgressSets: [ExerciseProgressSet] {
        currentSessionSets.compactMap { $0.progressChartSet(usesTimedMetrics: metricStyle.usesTimedMetrics) }
    }

    @MainActor
    private func loadProgress() async {
        guard let authToken else {
            progress = nil
            didFinishLoading = true
            return
        }

        didFinishLoading = false
        isLoading = true
        errorMessage = nil

        do {
            let loaded = try await client.query(
                path: "sessions:getExerciseProgress",
                args: ExerciseProgressArgs(exerciseId: exerciseID),
                authToken: authToken,
                as: ExerciseProgressResponse?.self
            )
            guard !Task.isCancelled else { return }
            progress = loaded
            applyPreferredAxisMode(animated: false)
        } catch {
            guard !Task.isCancelled else { return }
            errorMessage = error.localizedDescription
        }

        isLoading = false
        didFinishLoading = true
    }

    private var shouldShowEmptyState: Bool {
        didFinishLoading
            && !isLoading
            && errorMessage == nil
            && (progress?.repHistory.isEmpty ?? true)
            && currentProgressSets.isEmpty
    }

    private var noHistoryView: some View {
        VStack(spacing: 10) {
            Image(systemName: "chart.bar.xaxis")
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(AppTheme.accent)
                .frame(width: 44, height: 44)
                .background(AppTheme.accent.opacity(0.12), in: Circle())

            VStack(spacing: 3) {
                Text("No history yet")
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .foregroundStyle(AppTheme.primaryText)
                Text("Complete this exercise to see your progress here.")
                    .font(.system(size: 13, weight: .regular, design: .rounded))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(minHeight: 150)
        .padding(.horizontal, 18)
        .background(AppTheme.dashboardBackground.opacity(0.55), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    @MainActor
    private func applyPreferredAxisMode(animated: Bool = false) {
        guard appliesPreferredAxisMode, !hasUserManuallySelectedAxisMode else {
            return
        }
        guard let progress, !progress.repHistory.isEmpty || !currentProgressSets.isEmpty else {
            return
        }

        didApplyPreferredAxisMode = true
        let preferred = ProgressChartAxisMode.preferredDefault(
            repHistory: progress.repHistory,
            currentSessionSets: currentProgressSets,
            metricStyle: metricStyle
        )
        if axisMode != preferred {
            if animated {
                withAnimation(.snappy(duration: 0.38, extraBounce: 0.05)) {
                    axisMode = preferred
                }
            } else {
                axisMode = preferred
            }
        }
    }
}
