"""Exercise the production controller with an in-memory ActivityKit boundary."""
from pathlib import Path
import subprocess
import os
import tempfile

root = Path(__file__).resolve().parents[2]
stubs = r'''
import Foundation
protocol ActivityAttributes { associatedtype ContentState }
struct ActivityContent<State> { let state: State; let staleDate: Date? }
struct ActivityAuthorizationInfo { var areActivitiesEnabled: Bool { true } }
struct AlertConfiguration {
    enum Sound { case `default` }
    let title: String; let body: String; let sound: Sound
}
enum DismissalPolicy { case immediate }
@MainActor var storedActivities: [Any] = []
@MainActor final class Activity<A: ActivityAttributes> {
    let id = UUID().uuidString
    var content: ActivityContent<A.ContentState>
    init(_ content: ActivityContent<A.ContentState>) { self.content = content }
    static var activities: [Activity<A>] { storedActivities.compactMap { $0 as? Activity<A> } }
    static func request(attributes: A, content: ActivityContent<A.ContentState>, pushType: String?) throws -> Activity<A> {
        let result = Activity(content); storedActivities.append(result); return result
    }
    func update(_ content: ActivityContent<A.ContentState>) async { self.content = content }
    func update(_ content: ActivityContent<A.ContentState>, alertConfiguration: AlertConfiguration) async { self.content = content }
    func end(_ content: ActivityContent<A.ContentState>, dismissalPolicy: DismissalPolicy) async {
        storedActivities.removeAll { ($0 as? Activity<A>)?.id == id }
    }
}
final class AnyCancellable {
    let token: NSObjectProtocol
    init(_ token: NSObjectProtocol) { self.token = token }
    deinit { NotificationCenter.default.removeObserver(token) }
}
struct MockPublisher {
    let name: Notification.Name
    func sink(_ handler: @escaping (Notification) -> Void) -> AnyCancellable {
        AnyCancellable(NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) {
            handler($0)
        })
    }
}
extension NotificationCenter {
    func publisher(for name: Notification.Name) -> MockPublisher { MockPublisher(name: name) }
}
enum UIApplication { static let didBecomeActiveNotification = Notification.Name("active") }
'''
tests = r'''
@main struct Regression {
    @MainActor static func main() async throws {
        let start = Date()
        let state = WorkoutSessionAttributes.ContentState(
            sessionStartDate: start, sessionEndDate: nil, exerciseCount: 3,
            setCount: 8, breakEndDate: nil, breakDurationSeconds: 180,
            inactivityDeadline: Date().addingTimeInterval(0.15))
        let oldActivity = try Activity<WorkoutSessionAttributes>.request(
            attributes: .init(workoutName: "Test"),
            content: .init(state: state, staleDate: state.inactivityDeadline), pushType: nil)
        let controller = WorkoutLiveActivityController()
        func sync(_ date: Date) {
            controller.startOrUpdate(sessionStartDate: date, exerciseCount: 3, setCount: 9,
                                     breakEndDate: nil, breakDurationSeconds: 180)
        }
        sync(start)
        await Task.yield()
        assert(oldActivity.content.state.inactivityDeadline == state.inactivityDeadline,
               "Passive updates extended the inactivity timeout")
        try await Task.sleep(for: .milliseconds(300))
        assert(Activity<WorkoutSessionAttributes>.activities.isEmpty, "Expired activity was not dismissed")
        sync(start)
        assert(Activity<WorkoutSessionAttributes>.activities.isEmpty, "Passive sync recreated expired activity")
        let relaunched = WorkoutLiveActivityController()
        relaunched.startOrUpdate(sessionStartDate: start, exerciseCount: 3, setCount: 9,
                                 breakEndDate: nil, breakDurationSeconds: 180)
        assert(Activity<WorkoutSessionAttributes>.activities.isEmpty, "Relaunch recreated expired activity")
        sync(start.addingTimeInterval(1))
        assert(Activity<WorkoutSessionAttributes>.activities.count == 1, "New workout could not start an activity")
        let next = Activity<WorkoutSessionAttributes>.activities[0].content.state
        assert(abs(next.inactivityDeadline!.timeIntervalSinceNow - 25 * 60) < 2)
        assert(next.sessionEndDate == nil && next.setCount == 9)
        NotificationCenter.default.post(name: WorkoutLiveActivityController.interactionNotification, object: nil)
        try await Task.sleep(for: .milliseconds(20))
        let refreshed = Activity<WorkoutSessionAttributes>.activities[0].content.state
        assert(refreshed.inactivityDeadline! > next.inactivityDeadline!, "App interaction did not reset deadline")
        // A widget action may extend the deadline while the app is suspended.
        var widgetState = refreshed
        widgetState.inactivityDeadline = Date().addingTimeInterval(26 * 60)
        await Activity<WorkoutSessionAttributes>.activities[0].update(
            .init(state: widgetState, staleDate: widgetState.inactivityDeadline))
        NotificationCenter.default.post(name: UIApplication.didBecomeActiveNotification, object: nil)
        try await Task.sleep(for: .milliseconds(20))
        sync(start.addingTimeInterval(1))
        try await Task.sleep(for: .milliseconds(20))
        assert(Activity<WorkoutSessionAttributes>.activities[0].content.state.inactivityDeadline == widgetState.inactivityDeadline,
               "Foreground reconciliation lost widget interaction")
        // Optional deadline remains compatible with activity payloads from older builds.
        let data = try JSONEncoder().encode(state)
        var json = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        json.removeValue(forKey: "inactivityDeadline")
        let legacy = try JSONDecoder().decode(WorkoutSessionAttributes.ContentState.self,
            from: JSONSerialization.data(withJSONObject: json))
        assert(legacy.inactivityDeadline == nil)
        print("Live Activity inactivity regression passed.")
    }
}
'''
with tempfile.TemporaryDirectory() as temp:
    folder = Path(temp)
    sources = []
    for relative in ["ios-legacy/SashasGymShared/WorkoutSessionAttributes.swift",
                     "ios-legacy/SGym/Other/Workout/WorkoutLiveActivityController.swift"]:
        sources.append("\n".join(line for line in (root / relative).read_text().splitlines()
                                 if not line.startswith("import ")).replace("nonisolated struct", "struct"))
    source = folder / "Regression.swift"
    source.write_text(stubs + "\n" + "\n".join(sources) + tests)
    binary = folder / "regression"
    subprocess.run(["swiftc", "-parse-as-library", str(source), "-o", str(binary)], check=True)
    subprocess.run([str(binary)], check=True, env=os.environ | {"HOME": str(folder)})
