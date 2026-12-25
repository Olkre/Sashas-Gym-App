import SwiftUI
import UIKit

/// Local fixtures use the production controls without creating or editing a workout.
struct FastWorkoutLabs: View {
    @State private var anatomy = BodyMapPreference.current.rawValue
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("Weight & Reps").font(.headline)
                RulerLab().frame(height: 252)
                SetSummaryText(sets: [
                    .init(reps: 6, weightLb: 135),
                    .init(reps: 4, weightLb: 205),
                    .init(reps: 2, weightLb: 245),
                ], style: .compact)
                Text("Activity").font(.headline)
                ActivityLab().frame(height: 470)
                Text("Body map").font(.headline)
                Picker("Anatomy", selection: $anatomy) {
                    Text("Male").tag("male")
                    Text("Female").tag("female")
                }.pickerStyle(.segmented)
                BodyMapLab(anatomy: anatomy).frame(height: 280)
            }.padding(20)
        }
        .background(Color(uiColor: Theme.pageBackground))
        .navigationTitle("Workout components")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct RulerLab: UIViewRepresentable {
    func makeUIView(context: Context) -> RulerSetComposer {
        let composer = RulerSetComposer(frame: .zero)
        composer.exerciseType = "barbell"
        return composer
    }
    func updateUIView(_ view: RulerSetComposer, context: Context) {}
}

/// An open activity set: effort on the scrub tape, the note typed in place.
private struct ActivityLab: UIViewRepresentable {
    func makeUIView(context: Context) -> TimedSetEditorView {
        let row = TimedSetEditorView(setId: "lab", mode: .activity, number: 1, seconds: 1800, load: 70, hasLoad: true)
        row.onSaveNote = { [weak row] note in row?.setNote(note) }
        row.setExpanded(true, animated: false)
        return row
    }
    func updateUIView(_ view: TimedSetEditorView, context: Context) {}
}

private struct BodyMapLab: UIViewRepresentable {
    let anatomy: String
    func makeUIView(context: Context) -> BodyMapCanvasView { BodyMapCanvasView(frame: .zero) }
    func updateUIView(_ view: BodyMapCanvasView, context: Context) {
        view.gender = BodyMapGender(profileValue: anatomy)
        view.setUsage(regions: WeeklyProgress.regions(from: [MuscleUsage(name: "Chest", sets: 8, activationWeightedSets: 8), MuscleUsage(name: "Quads", sets: 4, activationWeightedSets: 4)]), targets: nil, animated: false)
    }
}
