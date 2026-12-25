"""Exercise production card parsing at every stream boundary and text arrivals.
Run: python3 ios-legacy/scripts/CoachStreamingPresentationRegression.py (macOS + Xcode)
"""
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
view = (root / 'SGym/Other/App/Views/CoachChatView.swift').read_text()
# Keep the actual parser and payload decoders; the session-to-dashboard adapter
# is outside this presentation check and needs the rest of the application.
parser = view[view.index('private enum CoachInlineContent {'):
              view.index('private struct CoachPlannedWorkoutBlockView: View {')]
session = view[view.index('private struct CoachSessionOverviewBlock: Codable {'):
               view.index('    func makeFallbackRecentSession()')]
program = 'import SwiftUI\n' + parser + session + '}\n' + r'''
@main
struct Regression {
    static func main() {
        let card = ":::sgym-ui exercise-list\n{\"title\":\"Strength 🏋️\",\"items\":[{\"name\":\"Row {wide}\"}]}\n:::"
        let source = "Your next exercises.\n" + card + "\nKeep going.\n" + card + "\nDone."
        for length in 0...source.count {
            let parts = CoachInlineContent.parse(String(source.prefix(length)), isStreaming: true)
            for part in parts {
                if case .text(let text) = part {
                    precondition(!text.contains("sgym-ui") && !text.contains("\"items\"") && !text.contains("\"title\""),
                                 "Leaked card protocol at character \(length): \(text)")
                }
            }
        }
        let finished = CoachInlineContent.parse(source)
        precondition(finished.count == 5, "Lost text or a card between closing fences")
        guard case .text("Your next exercises.") = finished[0],
              case .exerciseList(let first) = finished[1],
              case .text("Keep going.") = finished[2],
              case .exerciseList = finished[3],
              case .text("Done.") = finished[4] else { fatalError("Changed content ordering") }
        precondition(first.items.first?.name == "Row {wide}", "Brace inside JSON string broke framing")
        precondition(CoachInlineContent.parse("Hi :", isStreaming: true).count == 1)
        guard case .text("Hi :") = CoachInlineContent.parse("Hi :")[0] else { fatalError("Lost completed punctuation") }
        guard case .placeholder = CoachInlineContent.parse(":::sgym-ui exercise-list\n{", isStreaming: true).last else {
            fatalError("Missing skeleton while a card is arriving")
        }
        guard case .text = CoachInlineContent.parse(":::sgym-ui exercise-list\n{").last else {
            fatalError("A stopped/truncated response must not leave an endless skeleton")
        }
        let fenced = ":::sgym-ui exercise-list\n```json\n{\"title\":\"Rows\",\"items\":[]}\n```\n:::\nAfter."
        let fencedParts = CoachInlineContent.parse(fenced, isStreaming: true)
        precondition(fencedParts.count == 2)
        guard case .exerciseList = fencedParts[0], case .text("After.") = fencedParts[1] else {
            fatalError("Code fence swallowed following text")
        }

        let now = Date(timeIntervalSinceReferenceDate: 100)
        var state = CoachTextRevealState()
        state.update("Hello 🏋️", animated: true, at: now)
        precondition(state.arrivals.count == 1 && state.arrivals[0].range == 0..<7)
        state.update("Hello 🏋️ **Coach**", animated: true, at: now.addingTimeInterval(0.1))
        precondition(String(state.attributedContent.characters) == "Hello 🏋️ Coach")
        precondition(state.arrivals[0].date == now, "A later chunk restarted earlier text")
        precondition(state.arrivals[1].range == 7..<13)
        _ = state.text // Build the real attributed Text, including every arrival range.
        state.update("Hello 🏋️ **Coach**!", animated: true, at: now.addingTimeInterval(0.4))
        precondition(state.arrivals.count == 1 && state.arrivals[0].range == 13..<14,
                     "Settled text kept animating")
        state.update("**Rewritten**", animated: true, at: now.addingTimeInterval(0.5))
        precondition(state.arrivals.count == 1 && state.arrivals[0].range == 0..<9)
        _ = state.text
        state.update("Saved history", animated: false, at: now.addingTimeInterval(1))
        precondition(state.arrivals.isEmpty && state.deadline == nil, "Replayed animation on chat history")
        _ = state.text
        print("Coach streaming presentation passed (every character boundary, multiple cards, Markdown, emoji, arrival retention, history).")
    }
}
'''
with tempfile.TemporaryDirectory(prefix='coach-streaming-presentation-') as directory:
    path = Path(directory) / 'Regression.swift'
    path.write_text(program)
    executable = Path(directory) / 'regression'
    subprocess.run(['xcrun', 'swiftc', '-parse-as-library',
                    str(root / 'SGym/Other/App/Views/CoachStreamingPresentation.swift'),
                    str(path), '-o', str(executable)], check=True)
    subprocess.run([str(executable)], check=True)
