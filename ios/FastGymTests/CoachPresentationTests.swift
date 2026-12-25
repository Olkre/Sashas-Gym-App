import XCTest
import UIKit
@testable import FastGym

@MainActor
final class CoachPresentationTests: XCTestCase {
    func testMarkdownTablesPreserveCellsAndSurroundingText() {
        let blocks = CoachMarkdownBlocks.parse("""
        Here is your progress:

        | Exercise | Sets | Note |
        | :--- | ---: | :---: |
        | **Bench** | 3 | Light \\| controlled |
        | Row | 2 |

        Keep going.
        """)
        XCTAssertEqual(blocks.count, 3)
        guard case .table(let table) = blocks[1] else { return XCTFail("Expected table") }
        XCTAssertEqual(table.header, ["Exercise", "Sets", "Note"])
        XCTAssertEqual(table.rows, [["**Bench**", "3", "Light | controlled"], ["Row", "2", ""]])
        XCTAssertEqual(blocks[2], .text("\nKeep going."))
    }

    func testMarkdownIgnoresPipesWithoutTableDelimiterAndInCodeFences() {
        let text = "A | B\nnot | a table\n\n```\nA | B\n--- | ---\n```"
        XCTAssertEqual(CoachMarkdownBlocks.parse(text), [.text(text)])
    }

    func testMarkdownTableLaysOutAndScrollsOnPhone() throws {
        let view = CoachMarkdownView()
        view.setMarkdown("| Exercise | Sets | Reps |\n| --- | --- | --- |\n| Bench Press | 3 | 8–12 |")
        let host = UIView(frame: CGRect(x: 0, y: 0, width: 320, height: 700))
        host.addSubview(view)
        view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([view.leadingAnchor.constraint(equalTo: host.leadingAnchor), view.trailingAnchor.constraint(equalTo: host.trailingAnchor), view.topAnchor.constraint(equalTo: host.topAnchor)])
        host.layoutIfNeeded()
        let table = try XCTUnwrap(view.subviews.flatMap(\.subviews).compactMap { $0 as? CoachMarkdownTableView }.first)
        XCTAssertGreaterThan(table.bounds.height, 0)
        XCTAssertGreaterThan(table.contentSize.width, table.bounds.width)
        XCTAssertFalse(table.hasAmbiguousLayout)
    }

    func testCoachMarkdownPreservesLinks() {
        let links = [
            ("https://sgym.fyi/app/exercises/abc", "https://sgym.fyi/app/exercises/abc"),
            ("https://example.com/app/sessions/abc", "https://example.com/app/sessions/abc"),
        ]
        for (source, expected) in links {
            let text = CoachMarkdown.attributed("[Open](\(source))")
            XCTAssertEqual(text.attribute(.link, at: 0, effectiveRange: nil) as? URL, URL(string: expected))
        }
    }

    func testBodyMapLoadingUsesMuscleContext() {
        XCTAssertTrue(CoachActivity.isMuscleFocused("Which muscles does bench press work?"))
        XCTAssertTrue(CoachActivity.isMuscleFocused("How many sets did my triceps get?"))
        XCTAssertFalse(CoachActivity.isMuscleFocused("Can you bring back my last workout?"))
        XCTAssertFalse(CoachActivity.isMuscleFocused("Build me a 45-minute workout."))

        let muscle = CoachActivityStep(kind: .tool, title: "Activation", tool: "sgym_get_muscle_activation")
        let recent = CoachActivityStep(kind: .tool, title: "Recent", tool: "sgym_recent_workouts")
        XCTAssertTrue(CoachActivity.showsMuscleActivity([muscle], parts: []))
        XCTAssertTrue(CoachActivity.showsMuscleActivity([], parts: [.placeholder("body-map")]))
        XCTAssertFalse(CoachActivity.showsMuscleActivity([recent], parts: []))
    }

    func testLiveStatusBecomesToolDisclosureWhenResponseFinishes() throws {
        let summary = CoachToolSummaryView()
        let header = try XCTUnwrap(summary.subviews.first?.subviews.compactMap { $0 as? UIControl }.first)
        func update(_ steps: [CoachActivityStep] = [], sending: Bool, writing: Bool = false, planning: Bool = false) {
            summary.update(steps, isSending: sending, isWriting: writing, isPlanning: planning, usesBodyMap: false, animated: false)
        }

        update(sending: true)
        XCTAssertFalse(summary.isHidden)
        XCTAssertEqual(header.accessibilityLabel, AppLanguage.text("Preparing response"))
        XCTAssertEqual(header.accessibilityTraits, .staticText)

        var tool = CoachActivityStep(kind: .tool, title: "Reading workout history", tool: "sgym_workout_history")
        update([tool], sending: true)
        XCTAssertEqual(header.accessibilityLabel, "\(AppLanguage.text("Using a tool")), Workout history")
        XCTAssertEqual(header.accessibilityTraits, .button)
        header.sendActions(for: .touchUpInside)
        XCTAssertEqual(header.accessibilityValue, "Expanded")

        tool.status = .done
        update([tool], sending: true, writing: true)
        XCTAssertEqual(header.accessibilityLabel, AppLanguage.text("Writing response"))
        update([tool], sending: true, planning: true)
        XCTAssertEqual(header.accessibilityLabel, AppLanguage.text("Tool activity"))
        update([tool], sending: false)
        XCTAssertEqual(header.accessibilityLabel, AppLanguage.text("1 tool used"))
        XCTAssertEqual(header.accessibilityValue, "Expanded")

        update(sending: false)
        XCTAssertTrue(summary.isHidden)
    }

    func testReturnKeepsDraftWhileCoachIsResponding() {
        let composer = CoachComposerView()
        var sends = 0
        composer.onSend = { sends += 1 }
        composer.text = "Keep this draft"
        composer.isSending = true
        XCTAssertFalse(composer.textView(composer.textView, shouldChangeTextIn: NSRange(location: 0, length: 0), replacementText: "\n"))
        XCTAssertEqual(sends, 0)
        XCTAssertEqual(composer.text, "Keep this draft")
        composer.isSending = false
        _ = composer.textView(composer.textView, shouldChangeTextIn: NSRange(location: 0, length: 0), replacementText: "\n")
        XCTAssertEqual(sends, 1)
    }

    func testWelcomeCanLayOutOnPhone() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [CoachPresentationURLProtocol.self]
        let client = ConvexClient(deployment: URL(string: "https://coach-presentation.invalid")!, configuration: configuration)
        let controller = CoachViewController(store: GymStore(client: client))
        controller.loadViewIfNeeded()
        controller.view.frame = CGRect(x: 0, y: 0, width: 393, height: 852)
        controller.view.layoutIfNeeded()
        XCTAssertFalse(controller.view.hasAmbiguousLayout)
    }

    /// Ask Coach in settings search is this same screen; a plain request is answered on the device with a setting card.
    func testSettingsCoachUsesTheChatScreen() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [CoachPresentationURLProtocol.self]
        let client = ConvexClient(deployment: URL(string: "https://coach-presentation.invalid")!, configuration: configuration)
        let request = WeightUnit.current == .kilograms ? "switch to pounds" : "switch to kilos"
        let controller = CoachViewController(store: GymStore(client: client), settingsCoach: ProfileSettingsCoach(request: request, onApplied: { _ in }, onOpen: { _, _ in }))
        controller.loadViewIfNeeded()
        controller.view.frame = CGRect(x: 0, y: 0, width: 393, height: 852)
        controller.view.layoutIfNeeded()
        func contains<V: UIView>(_ type: V.Type, in view: UIView) -> Bool { view is V || view.subviews.contains { contains(type, in: $0) } }
        XCTAssertTrue(contains(CoachUserBubbleView.self, in: controller.view))
        XCTAssertTrue(contains(CoachAppSettingCardView.self, in: controller.view))
        XCTAssertTrue(contains(CoachComposerView.self, in: controller.view))
    }

    func testSettingsReplyBecomesChatCards() throws {
        func reply(_ json: String) throws -> ProfileSettingsCoach.Reply { try JSONDecoder().decode(ProfileSettingsCoach.Reply.self, from: Data(json.utf8)) }
        func cards(_ json: String) throws -> [CoachCard] {
            CoachInlineContent.parse(try reply(json).message, isStreaming: false).compactMap { if case .card(let card) = $0 { card } else { nil } }
        }
        XCTAssertEqual(try cards(#"{"content":"Review it.","settingChange":{"setting":"trainingSetup","value":"","updates":{"days":"4"}}}"#),
                       [.appSetting(CoachAppSettingBlock(setting: "trainingSetup", value: "", updates: ["days": "4"]))])
        XCTAssertEqual(try cards(#"{"content":"Here.","openSetting":"exportData"}"#), [.openSetting(CoachOpenSettingBlock(id: "exportData"))])
        XCTAssertEqual(try cards(#"{"content":"Later.","settingChange":{"setting":"somethingNew","value":"on"}}"#), [])
        XCTAssertEqual(try reply(#"{"content":"","settingChange":{"setting":"gymCheckIn","value":"on"}}"#).card,
                       .appSetting(CoachAppSettingBlock(setting: "gymCheckIn", value: "on")))
        XCTAssertEqual(try reply(#"{"content":"","openSetting":"exportData"}"#).card,
                       .openSetting(CoachOpenSettingBlock(id: "exportData")))
        XCTAssertNil(try reply(#"{"content":"Later.","settingChange":{"setting":"somethingNew","value":"on"}}"#).card)
        let used = try reply(#"{"content":"","traces":[{"tool":"sgym_get_app_settings","query":"{}","returned":"{}","ms":3,"selectedBy":"coach"}]}"#).activity
        XCTAssertEqual(used.map(\.status), [.done])
    }

    func testSuggestedPromptsMatchCoachWelcome() {
        XCTAssertEqual(CoachSuggestionStrip.prompts.first, "What should I train today?")
        XCTAssertFalse(CoachSuggestionStrip.prompts.contains(CoachDemo.prompt))
    }
}

private final class CoachPresentationURLProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(#"{"status":"success","value":[]}"#.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
