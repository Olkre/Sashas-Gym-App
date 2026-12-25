import SwiftUI
import Combine

// MARK: - TimerRulerDemoPage
//
// New page showcasing the recreated Control Center timer ruler
// (`TimerRulerPicker`). Reachable from Account → Labs → Timer Ruler.
// Demonstrates:
// - scroll-to-scrub with center snap + proximity glow on ticks/labels,
// - coarse / fine / adaptive densities observed in the recording,
// - Start/Cancel driving a live countdown readout.

struct TimerRulerDemoPage: View {
    @State private var selectionSeconds: TimeInterval = 15 * 60
    @State private var density: TimerRulerDensity = .adaptive
    @State private var isRunning = false
    @State private var remainingSeconds: TimeInterval = 0
    @State private var endDate: Date?

    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("Drag the ruler to scrub. The tick under the triangle snaps into place and glows — nearby ticks stay bright orange while distant ones dim and blur toward the edges, just like the recording.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                TimerRulerPicker(
                    selectionSeconds: $selectionSeconds,
                    density: density,
                    isRunning: isRunning,
                    runningSecondsRemaining: remainingSeconds,
                    onStart: startTimer,
                    onCancel: cancelTimer
                )

                Picker("Density", selection: $density) {
                    ForEach(TimerRulerDensity.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .disabled(isRunning)
                .accessibilityLabel("Ruler density")

                densityExplanation

                statusCard
            }
            .padding(20)
        }
        .background(Color(uiColor: Theme.pageBackground))
        .navigationTitle("Timer Ruler")
        .navigationBarTitleDisplayMode(.inline)
        .onReceive(timer) { now in
            guard isRunning, let endDate else { return }
            let left = endDate.timeIntervalSince(now)
            if left <= 0 {
                remainingSeconds = 0
                isRunning = false
                self.endDate = nil
            } else {
                remainingSeconds = left
            }
        }
    }

    private var densityExplanation: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(densityTitle)
                .font(.headline)
            Text(densityDetail)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var densityTitle: String {
        switch density {
        case .coarse: "Coarse — 1-minute ticks, labels every 5"
        case .fine: "Fine — 15-second ticks, labels every minute"
        case .adaptive: "Adaptive — coarse below 50, fine above (as recorded)"
        }
    }

    private var densityDetail: String {
        switch density {
        case .coarse:
            "Matches the 5 / 10 / 15 region of the video. Scrubbing snaps to whole minutes."
        case .fine:
            "Matches the 51 / 52 / 53 region. Quarter-minute ticks let you land on values like 58:30."
        case .adaptive:
            "Single continuous ruler: 60-second steps with 5-minute labels up to 50:00, then 15-second steps with every-minute labels up to 65:00."
        }
    }

    private var statusCard: some View {
        HStack {
            Label(
                isRunning ? "Counting down from \(TimerRulerPicker.format(seconds: remainingSeconds))" : "Selected \(TimerRulerPicker.format(seconds: selectionSeconds))",
                systemImage: isRunning ? "timer" : "hand.draw.fill"
            )
            .font(.subheadline)
            Spacer(minLength: 0)
            Stepper(
                "Duration",
                value: $selectionSeconds,
                in: 0...(65 * 60),
                step: density == .coarse ? 60 : 15
            )
            .labelsHidden()
            .disabled(isRunning)
            .accessibilityLabel("Adjust duration")
        }
        .padding(14)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func startTimer() {
        guard selectionSeconds > 0 else { return }
        remainingSeconds = selectionSeconds
        endDate = Date().addingTimeInterval(selectionSeconds)
        isRunning = true
    }

    private func cancelTimer() {
        isRunning = false
        endDate = nil
    }
}

#Preview {
    NavigationStack {
        TimerRulerDemoPage()
    }
}
