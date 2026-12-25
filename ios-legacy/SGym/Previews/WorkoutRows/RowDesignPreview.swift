import SwiftUI

struct RowDesignPreview: View {
    @State private var previewWidth: CGFloat = 390
    @State private var rowsStorage = WorkoutRowsStorage.preview
    @State private var resetSignal = 0
    @State private var showPRToast = false
    @State private var prToast = Toast.personalRecord(
        weight: "230",
        reps: "6",
        previousWeight: WorkoutPR.previousWeight,
        previousReps: WorkoutPR.previousReps,
        previousAchievedAt: WorkoutPR.lastAchievedAt
    )

    var body: some View {
        VStack(spacing: 20) {
            HStack {
                Text("\(Int(previewWidth))pt")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                Slider(value: $previewWidth, in: 150...430, step: 1)
            }
            .padding(.horizontal)

            WorkoutRowsContainer(
                previewWidth: previewWidth,
                resetSignal: resetSignal,
                load: { rowsStorage },
                save: { rowsStorage = $0 },
                showPersonalRecordToast: { toast in
                    prToast = toast
                    showPRToast = true
                }
            )

            Button("reset") {
                withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
                    rowsStorage = .preview
                    resetSignal += 1
                    showPRToast = false
                }
            }
            .buttonStyle(.borderedProminent)

            Spacer()
        }
        .padding(.top)
        .dynamicIslandToast(isPresented: $showPRToast, value: prToast, autoDismissAfter: 10)
    }
}

#Preview {
    RowDesignPreview()
}
