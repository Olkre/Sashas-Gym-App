import XCTest
@testable import FastGym

/// iOS reads the same server history and card blocks as web
/// (docs/coach-card-contract.md, convex/sharedCoach.ts).
final class SharedCoachHistoryTests: XCTestCase {
    private func cards(in content: String) -> [CoachCard] {
        CoachInlineContent.parse(content, isStreaming: false).compactMap { part in
            if case .card(let card) = part { return card }
            return nil
        }
    }

    func testSettingAliasMatchesWeb() {
        let content = """
        :::sgym-ui setting
        {"setting":"weightUnit","value":"kg"}
        :::
        """
        guard case .appSetting(let block)? = cards(in: content).first else {
            return XCTFail("Expected an app setting card")
        }
        XCTAssertEqual(block.setting, "weightUnit")
        XCTAssertEqual(block.value, "kg")
    }

    func testServerMessagesMapToTranscript() throws {
        let json = """
        {"page":[
          {"id":"7C4E0D1A-0000-4000-8000-000000000001:assistant","role":"assistant","content":"Done","scopeUserId":"u",
           "tools":[{"id":"t1","name":"sgym_recent_sessions","status":"done","input":"{}","output":"ok","ms":120},
                    {"id":"t2","name":"sgym_session_details","status":"error","error":"Not found"}],
           "followUps":["Plan my next leg day"],"timing":{"model":"model-a","spans":[]}},
          {"id":"7C4E0D1A-0000-4000-8000-000000000001","role":"user","content":"Hi","scopeUserId":"u"}],
         "isDone":true,"continueCursor":"","pending":null,"running":false,"error":null}
        """
        let page = try JSONDecoder().decode(SharedCoachMessagePage.self, from: Data(json.utf8))
        let messages = page.page.reversed().map(\.chatMessage)
        XCTAssertEqual(messages.map(\.role), [.user, .assistant])
        XCTAssertEqual(messages[0].id, UUID(uuidString: "7C4E0D1A-0000-4000-8000-000000000001"), "A user turn keeps the ID iOS sent as its request ID")
        XCTAssertNotEqual(messages[1].id, messages[0].id)
        XCTAssertEqual(messages[1].followUps, ["Plan my next leg day"])
        XCTAssertEqual(messages[1].model, "model-a")
        XCTAssertEqual(messages[1].activity.map(\.status), [.done, .error])
        XCTAssertEqual(messages[1].activity.first?.milliseconds, 120)
        XCTAssertEqual(messages[1].activity.last?.detail, "Not found")
        XCTAssertFalse(page.running)
        XCTAssertNil(page.pending)
    }

    func testAttachmentTextSplitsBackIntoNames() {
        var message = CoachChatMessage(role: .user, content: "Check this\n\n--- lifts.csv ---\ndate,lift\n1,bench\n\n--- Screenshot 1 (text read from the screenshot) ---\nSquat 5x5")
        message.splitAttachmentText()
        XCTAssertEqual(message.content, "Check this")
        XCTAssertEqual(message.attachmentNames, ["lifts.csv", "Screenshot 1"])
        XCTAssertEqual(message.requestContent, "Check this\n\n--- lifts.csv ---\ndate,lift\n1,bench\n\n--- Screenshot 1 (text read from the screenshot) ---\nSquat 5x5")

        var plain = CoachChatMessage(role: .user, content: "Plan my leg day")
        plain.splitAttachmentText()
        XCTAssertEqual(plain.content, "Plan my leg day")
        XCTAssertTrue(plain.attachmentNames.isEmpty)
        XCTAssertNil(plain.attachedText)
    }

    func testThreadListDecodes() throws {
        let json = """
        {"page":[{"scopeUserId":"u","id":"chat-1","title":"Leg day","updatedAt":1763400000000,"model":"model-a","running":false}],"isDone":true,"continueCursor":""}
        """
        let page = try JSONDecoder().decode(SharedCoachThreadPage.self, from: Data(json.utf8))
        XCTAssertEqual(page.page.map(\.id), ["chat-1"])
        XCTAssertEqual(page.page.first?.title, "Leg day")
    }

    func testSyncedChatWithoutLocalMessagesIsKept() {
        let key = "FastGymTests.sharedCoach.\(UUID().uuidString)"
        defer { UserDefaults.standard.removeObject(forKey: key + ".threads") }
        let store = CoachThreadStore(key: key)
        store.save([
            CoachThread(id: "remote", title: "From web", messages: [], updatedAt: Date(), synced: true),
            CoachThread(id: "empty-local", title: "New chat", messages: [], updatedAt: Date()),
        ])
        XCTAssertEqual(store.load().map(\.id), ["remote"])
    }

    /// The server saves tool charts with each session's sets, not points.
    func testSavedProgressChartWithSessionsRenders() {
        let content = """
        Bench is up.

        :::sgym-ui progress-chart
        {"title":"Bench Press","metric":"Working weight","chartType":"working-weights","unit":"lb","sessions":[{"label":"Nov 1","sets":[{"weightLb":135,"reps":8,"kind":"working"},{"weightLb":95,"reps":10,"kind":"warmup"}]},{"label":"Nov 8","sets":[{"weightLb":145,"reps":6}]}]}
        :::
        """
        guard case .progressChart(let block)? = cards(in: content).first else { return XCTFail("Expected a progress chart") }
        XCTAssertEqual(block.points.map(\.value), [135, 145])
        XCTAssertEqual(block.metric, "Working weight")
    }

    /// Same fallbacks as CARD_TITLE_DEFAULTS in web/src/features/coach/card-contract.ts.
    func testCardTitlesFallBackLikeWeb() {
        let content = """
        :::sgym-ui exercise-list
        {"items":[{"name":"Squat"}]}
        :::

        :::sgym-ui progress-chart
        {"points":[{"label":"Nov 1","value":100}]}
        :::

        :::sgym-ui weekly-targets
        {"title":"  ","items":[{"name":"Chest","currentSets":4,"targetSets":10}]}
        :::

        :::sgym-ui workout-plan
        {"exercises":[{"exerciseName":"Squat","sets":[{"reps":5}]}]}
        :::

        :::sgym-ui body-map
        {"muscles":[{"name":"Quads","activation":1}]}
        :::
        """
        let parsed = cards(in: content)
        XCTAssertEqual(parsed.count, 5)
        for card in parsed {
            switch card {
            case .exerciseList(let block): XCTAssertEqual(block.title, "Exercises")
            case .progressChart(let block):
                XCTAssertEqual(block.title, "Progress")
                XCTAssertEqual(block.metric, "Progress")
            case .weeklyTargets(let block): XCTAssertEqual(block.title, "Weekly targets")
            case .workoutPlan(let block): XCTAssertEqual(block.title, "Workout plan")
            case .bodyMap(let block): XCTAssertEqual(block.title, "Muscle map")
            default: XCTFail("Unexpected card \(card.kind)")
            }
        }
    }
}
