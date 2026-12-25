import XCTest
@testable import FastGym

final class FeatureParityTests: XCTestCase {
    private func exercise(_ id: String, _ name: String, archived: Bool = false) -> CatalogExercise {
        .init(id: id, name: name, exerciseType: "barbell", categories: [], activations: [], isArchived: archived)
    }
    private func suggestion(_ reps: Int = 8, _ weight: Double = 135) -> SuggestedSet {
        .init(role: .working, kind: "strength", reps: reps, weight: weight)
    }
    func testPlanNamesNeverGuessBetweenEquipmentVariants() {
        let catalog = [exercise("bar", "Bench Press (Barbell)"), exercise("db", "Bench Press (Dumbbell)")]
        XCTAssertNil(PlanExerciseMatcher.resolve("Bench Press", catalog: catalog))
        XCTAssertEqual(PlanExerciseMatcher.resolve("bench press (barbell)", catalog: catalog)?.id, "bar")
        XCTAssertEqual(PlanExerciseMatcher.resolve("Bench Press", catalog: [catalog[0]])?.id, "bar")
        XCTAssertNil(PlanExerciseMatcher.resolve("", catalog: catalog))
        XCTAssertNil(PlanExerciseMatcher.resolve("Bench Press", catalog: [exercise("old", "Bench Press", archived: true)]))
    }
    func testPlanImportKeepsRepeatedSetsAndSubtractsLoggedAndQueuedSetsOnce() {
        let incoming = [suggestion(), suggestion(), suggestion()]
        let first = PlanExerciseMatcher.merge(logged: [suggestion()], existing: [], incoming: incoming)
        XCTAssertEqual(first.count, 2)
        XCTAssertEqual(PlanExerciseMatcher.merge(logged: [suggestion()], existing: first, incoming: incoming), first, "Retrying import must not add three more sets")
        XCTAssertEqual(PlanExerciseMatcher.merge(logged: [], existing: [], incoming: incoming), incoming)
        XCTAssertEqual(PlanExerciseMatcher.merge(logged: [suggestion(10)], existing: [], incoming: incoming).count, 3)
    }
    func testPlanTargetsRoundTripWithoutLosingTimedKinds() throws {
        let plan = try JSONDecoder().decode(WorkoutPlan.self, from: Data(#"{"id":"p","title":"Legs","exercises":[{"exerciseName":"Plank","sets":[{"durationSeconds":45,"weightLb":25}]},{"exerciseName":"Run","sets":[{"durationMinutes":20,"distanceMiles":2}]}]}"#.utf8))
        let hold = plan.exercises[0].sets[0].suggestion(type: "holds")
        let cardio = plan.exercises[1].sets[0].suggestion(type: "cardio")
        XCTAssertEqual(hold.kind, "holds"); XCTAssertEqual(hold.reps, 45)
        XCTAssertEqual(hold.weightLb, 25)
        XCTAssertEqual(cardio.reps, 20); XCTAssertEqual(cardio.weight, 2)
        let fractional = try JSONDecoder().decode(WorkoutPlan.PlannedSet.self, from: Data(#"{"durationMinutes":2.5}"#.utf8)).suggestion(type: "cardio")
        XCTAssertEqual(fractional.duration, 2.5, "Do not truncate fractional timed targets")
        XCTAssertEqual(try JSONDecoder().decode([SuggestedSet].self, from: JSONEncoder().encode([hold, cardio])), [hold, cardio])
    }
    func testHistoryDecodesCompletionTimeRatherThanUsingTodayForDuration() throws {
        let workout = try JSONDecoder().decode(WorkoutSession.self, from: Data(#"{"_id":"s","startedAt":1000,"endedAt":61000,"status":"completed","exercises":[]}"#.utf8))
        XCTAssertEqual(workout.endedAt, 61000)
    }
    func testPartnerPayloadUsesTheSameSessionExerciseAndSetDecoders() throws {
        let state = try JSONDecoder().decode(PartnerWorkoutState.self, from: Data(#"{"sessionId":"mine","invitation":{"id":"link","status":"accepted","person":{"userId":"friend","name":"Friend","imageUrl":null}},"friendSessionStatus":"active","friendExercises":[{"_id":"friend-exercise","exerciseId":"bench","exerciseName":"Bench","exerciseType":"barbell","sets":[{"_id":"friend-set","order":1,"metrics":{"kind":"strength","reps":8,"weightLb":135},"notes":"Wide grip"}]}]}"#.utf8))
        XCTAssertEqual(state.sessionId, "mine")
        XCTAssertEqual(state.friendExercises[0].id, "friend-exercise")
        XCTAssertEqual(state.friendExercises[0].sets[0].id, "friend-set")
        XCTAssertEqual(state.friendExercises[0].sets[0].notes, "Wide grip")
    }
    /// A partner's set shown before SGym confirms it carries the same
    /// numbers the save sends.
    func testPartnerSetShownBeforeSavingUsesTheFieldsOfItsKind() {
        var strength = SetMetrics.empty
        strength.set(kind: "strength", reps: 7.6, load: 135)
        XCTAssertEqual(SessionSet(id: "new", order: 1, metrics: strength).historySet, HistorySet(kind: "strength", reps: 8, weight: 135))
        var cardio = SetMetrics.empty
        cardio.set(kind: "cardio", reps: 12.5, load: 1.2)
        XCTAssertEqual(SessionSet(id: "new", order: 1, metrics: cardio).historySet, HistorySet(kind: "cardio", reps: 12.5, weight: 1.2))
        XCTAssertEqual(cardio.reps, 0)
        var hold = SetMetrics.empty
        hold.set(kind: "holds", reps: 45, load: 80, weightLb: 25)
        XCTAssertTrue(SessionSet(id: "new", order: 1, metrics: hold).isLogged)
        XCTAssertEqual(hold.quality, 80)
        XCTAssertEqual(SessionSet(id: "new", order: 1, metrics: hold).historySet.weightLb, 25)
    }
    func testSharedExercisesShowBothPeopleInPartnerOrder() throws {
        let json = #"{"sessionId":"mine","invitation":{"id":"link","status":"accepted","person":{"userId":"friend","name":"Sasha K","imageUrl":null}},"friendSessionStatus":"active","ownExercises":[{"_id":"own-row","exerciseId":"row","exerciseName":"Row","exerciseType":"barbell","sets":[]},{"_id":"own-bench","exerciseId":"bench","exerciseName":"Bench","exerciseType":"barbell","sets":[{"_id":"a","order":1,"metrics":{"kind":"strength","reps":8,"weightLb":135}},{"_id":"b","order":2,"metrics":{"kind":"strength","reps":8,"weightLb":135}}]}],"friendExercises":[{"_id":"friend-bench","exerciseId":"bench","exerciseName":"Bench","exerciseType":"barbell","sets":[{"_id":"c","order":1,"metrics":{"kind":"strength","reps":5,"weightLb":95}}]}]}"#
        let state = try JSONDecoder().decode(PartnerWorkoutState.self, from: Data(json.utf8))
        // An older server sends one partner without `partners`.
        XCTAssertEqual(state.allPartners.map(\.person.userId), ["friend"])
        XCTAssertTrue(state.allPartners[0].isActive)
        let shared = SharedExercise.merge(own: state.ownExercises ?? [], partners: state.allPartners)
        XCTAssertEqual(shared.map(\.exerciseId), ["bench", "row"])
        XCTAssertEqual(shared[0].own?.id, "own-bench")
        XCTAssertEqual(shared[0].partners["friend"]?.id, "friend-bench")
        XCTAssertNil(shared[1].partners["friend"])
        let partner = try XCTUnwrap(state.invitation?.person)
        XCTAssertEqual(shared[0].summary(partners: [partner]), "You 2 sets · Sasha 1 set")
        XCTAssertEqual(shared[1].summary(partners: [partner]), "You 0 sets · Sasha not added")
    }
    /// A group of four: every partner's sets, in join order, with who can still be recorded.
    func testSharedWorkoutWithThreePartnersListsEveryoneAndTheirSets() throws {
        func person(_ id: String, _ name: String) -> String { #"{"userId":"\#(id)","name":"\#(name)","imageUrl":null}"# }
        func exercise(_ row: String, sets: Int) -> String {
            let list = (0..<sets).map { #"{"_id":"\#(row)-\#($0)","order":\#($0 + 1),"metrics":{"kind":"strength","reps":5,"weightLb":100}}"# }.joined(separator: ",")
            return #"{"_id":"\#(row)","exerciseId":"bench","exerciseName":"Bench","exerciseType":"barbell","sets":[\#(list)]}"#
        }
        let json = #"{"sessionId":"mine","invitation":{"id":"link","status":"accepted","person":\#(person("a", "Sasha K"))},"friendSessionStatus":"active","isHost":true,"canInvite":false,"maxParticipants":4,"ownExercises":[\#(exercise("own", sets: 2))],"friendExercises":[\#(exercise("a-row", sets: 1))],"partners":[{"person":\#(person("a", "Sasha K")),"sessionId":"sa","sessionStatus":"active","isHost":false,"exercises":[\#(exercise("a-row", sets: 1))]},{"person":\#(person("b", "Max")),"sessionId":"sb","sessionStatus":"active","isHost":false,"exercises":[\#(exercise("b-row", sets: 3))]},{"person":\#(person("c", "Ira")),"sessionId":"sc","sessionStatus":"completed","isHost":false,"exercises":[]}]}"#
        let state = try JSONDecoder().decode(PartnerWorkoutState.self, from: Data(json.utf8))
        XCTAssertEqual(state.allPartners.map(\.person.userId), ["a", "b", "c"])
        XCTAssertFalse(state.roomForMore)
        XCTAssertEqual(state.partner("b")?.exercises.first?.sets.count, 3)
        XCTAssertEqual(state.allPartners.filter(\.isActive).map(\.person.firstName), ["Sasha", "Max"])
        let shared = SharedExercise.merge(own: state.ownExercises ?? [], partners: state.allPartners)
        XCTAssertEqual(shared.count, 1)
        XCTAssertEqual(shared[0].summary(partners: state.allPartners.map(\.person)), "You 2 sets · Sasha 1 set · Max 3 sets · Ira not added")
        XCTAssertEqual(WorkoutPartner.names(state.allPartners.map(\.person)), "Sasha, Max & Ira")
        XCTAssertEqual(WorkoutPartner.names(Array(state.allPartners.prefix(1)).map(\.person)), "Sasha")
    }
    func testRevokedPartnerLinkDecodesWithoutRetainingFriendData() throws {
        let state = try JSONDecoder().decode(PartnerWorkoutState.self, from: Data(#"{"sessionId":"mine","invitation":null,"friendSessionStatus":null,"friendExercises":[]}"#.utf8))
        XCTAssertNil(state.invitation)
        XCTAssertTrue(state.friendExercises.isEmpty)
    }
    func testAcknowledgmentsAcceptConvexNullAndMutationObjects() throws {
        _ = try JSONDecoder().decode(Ack.self, from: Data("null".utf8))
        _ = try JSONDecoder().decode(Ack.self, from: Data(#"{"ok":true}"#.utf8))
    }
    func testCoachParserHandlesFragmentedUTF8AndCRLFWithoutDroppingBoundaries() {
        var parser = CoachEventStreamParser()
        var events: [CoachEventStreamParser.Event] = []
        let stream = "\u{FEFF}: heartbeat\r\nevent: chunk\r\ndata: {\"content\":\"Let’s train 💪\"}\r\n\r\nevent: done\ndata: {}\n\n"
        for byte in stream.utf8 { if let event = parser.append(byte) { events.append(event) } }
        XCTAssertEqual(events.map(\.name), ["chunk", "done"])
        XCTAssertTrue(events[0].data.contains("💪"))
    }
    func testCoachParserPreservesMultilineDataAndFlushesLastEvent() {
        var parser = CoachEventStreamParser()
        for byte in "event: error\ndata: first\ndata: second".utf8 { XCTAssertNil(parser.append(byte)) }
        let event = parser.finish()
        XCTAssertEqual(event?.name, "error")
        XCTAssertEqual(event?.data, "first\nsecond")
    }
    func testCoachStructuredPlansAreReadableAndPartialJSONIsHidden() {
        let text = CoachReadableContent.text("Plan\n:::sgym-ui workout-plan\n{\"title\":\"Upper body\",\"exercises\":[{\"exerciseName\":\"Bench\",\"sets\":[{\"reps\":8,\"weightLb\":135}]}]}\n:::\nReady")
        XCTAssertTrue(text.contains("Upper body")); XCTAssertTrue(text.contains("Bench")); XCTAssertTrue(text.contains("8@135lb"))
        XCTAssertFalse(text.contains("sgym-ui")); XCTAssertFalse(text.contains("exerciseName"))
        XCTAssertFalse(CoachReadableContent.text(":::sgym-ui workout-plan\n{\"tit").contains("{\"tit"))
    }
    func testCoachInlineContentSplitsProseAndCards() {
        let content = "Intro\n:::sgym-ui weekly-targets\n{\"title\":\"Week\",\"items\":[{\"name\":\"Chest\",\"currentSets\":4,\"targetSets\":10}]}\n:::\nOutro"
        let parts = CoachInlineContent.parse(content, isStreaming: false)
        XCTAssertEqual(parts.count, 3)
        XCTAssertEqual(parts.first, .text("Intro")); XCTAssertEqual(parts.last, .text("Outro"))
        guard case .card(.weeklyTargets(let block)) = parts[1] else { return XCTFail("Expected a weekly targets card") }
        XCTAssertEqual(block.items.first?.targetSets, 10)
    }
    func testCoachStreamingHidesPartialMarkersAndShowsPlaceholders() {
        XCTAssertEqual(CoachInlineContent.parse("Hello :::sgym", isStreaming: true), [.text("Hello")])
        let partial = CoachInlineContent.parse("Plan\n:::sgym-ui workout-plan\n{\"title\":\"Up", isStreaming: true)
        XCTAssertEqual(partial, [.text("Plan"), .placeholder("workout-plan")])
        // Two cards back to back keep the prose between them.
        let two = CoachInlineContent.parse(":::sgym-ui body-map\n{\"muscles\":[]}\n:::\nMid\n:::sgym-ui body-map\n{\"muscles\":[]}\n:::", isStreaming: false)
        XCTAssertEqual(two.map(\.kindKey), ["card:bodymap", "text", "card:bodymap"])
    }
    func testCoachActivityTracksToolLifecycle() {
        var steps: [CoachActivityStep] = []
        CoachActivity.apply(["type": "tool_start", "tool": "sgym_exercise_progress", "args": ["exercise": "Bench"]], to: &steps)
        XCTAssertEqual(steps.count, 1); XCTAssertEqual(steps[0].status, .running); XCTAssertEqual(steps[0].args, "{\"exercise\":\"Bench\"}")
        CoachActivity.apply(["type": "tool_done", "tool": "sgym_exercise_progress", "ms": 420, "result": "ok"], to: &steps)
        XCTAssertEqual(steps[0].status, .done); XCTAssertEqual(steps[0].milliseconds, 420); XCTAssertEqual(steps[0].result, "ok")
        CoachActivity.apply(["type": "tool_start", "tool": "sgym_bodymap"], to: &steps)
        CoachActivity.settle(&steps)
        XCTAssertEqual(steps[1].status, .error); XCTAssertEqual(steps[1].detail, "Interrupted")
    }
    func testCoachSetTokensParseCommonFormats() {
        XCTAssertEqual(CoachSetFormat.parseToken("8@135lb")?.reps, "8")
        XCTAssertEqual(CoachSetFormat.parseToken("8 reps @ 135 lbs")?.weight, "135")
        XCTAssertEqual(CoachSetFormat.parseToken("135 x 8")?.reps, "8")
        XCTAssertNil(CoachSetFormat.parseToken("warm-up"))
    }
}

/// Feature endpoint contracts are exercised through the actual HTTP envelope,
/// with all traffic intercepted. These tests never sign in or write live data.
@MainActor
final class FeatureEndpointTests: XCTestCase {
    private func client(body: String, status: Int = 200, inspect: @escaping (URLRequest) -> Void = { _ in }) -> ConvexClient {
        FeatureURLProtocol.respond = { request in
            inspect(request)
            return (status, Data(body.utf8))
        }
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [FeatureURLProtocol.self]
        let client = ConvexClient(deployment: URL(string: "https://fastgym-tests.invalid")!, configuration: config)
        client.token = "test-only-token"
        return client
    }
    func testFeatureReadUsesExistingBearerAuthenticationAndOwnedPlanEndpoint() async throws {
        let expected = expectation(description: "Authenticated plan request")
        let api = client(body: #"{"status":"success","value":{"page":[],"continueCursor":"","isDone":true}}"#) { request in
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer test-only-token")
            XCTAssertEqual(request.url?.path, "/api/query")
            // URLSession may stream the body after copying the request.
            if let data = request.httpBody,
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                XCTAssertEqual(json["path"] as? String, "plannedWorkouts:listMine")
            }
            expected.fulfill()
        }
        let store = GymStore(client: api)
        let result: LibraryPage<UpcomingPlan> = try await store.featureQuery("plannedWorkouts:listMine", args: ["paginationOpts": ["numItems": 20, "cursor": NSNull()]])
        XCTAssertTrue(result.isDone)
        await fulfillment(of: [expected], timeout: 1)
    }
    func testNullMutationAcknowledgmentIsNotReportedAsAFailedWrite() async throws {
        let api = client(body: #"{"status":"success","value":null}"#)
        let _: Ack = try await api.mutation("exerciseIcons:acknowledge", args: ["jobId": "test-job"])
    }
    func testIconQuotaShowsStructuredConvexError() async throws {
        let api = client(body: #"{"status":"error","errorMessage":"[Request ID: test] Server Error","errorData":"You can generate up to 6 exercise icons per day. Try again tomorrow."}"#, status: 560)
        do {
            let _: String = try await api.mutation("exerciseIcons:start", args: ["exerciseId": "test"])
            XCTFail("The quota must reject the request")
        } catch {
            XCTAssertEqual(error.localizedDescription, "You can generate up to 6 exercise icons per day. Try again tomorrow.")
        }
    }
    func testPartnerAccessFailureIsSurfacedInsteadOfBecomingSuccess() async throws {
        let api = client(body: #"{"status":"error","errorMessage":"Your sessions are no longer linked"}"#)
        do {
            let _: Ack = try await api.mutation("sessionInvites:savePartnerSets", args: [:])
            XCTFail("Revoked partner access must fail")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("no longer linked"))
        }
    }
    func testSignInFailureCannotSilentlyReadAnotherAccountsPlans() async throws {
        let api = client(body: #"{"status":"error","errorMessage":"Unauthorized"}"#)
        do {
            let _: LibraryPage<UpcomingPlan> = try await api.query("plannedWorkouts:listMine")
            XCTFail("An unauthorized response must not decode as an empty owned library")
        } catch { XCTAssertTrue(error is AuthExpired) }
    }

    func testRejectedOIDCTokenRequestsSessionRenewal() async throws {
        let api = client(body: #"{"code":"Unauthenticated","message":"Could not verify OIDC token claim. Check that the token signature is valid and the token hasn't expired."}"#, status: 401)
        do {
            let _: CalendarSummary = try await api.query("home:calendarSummary", args: ["days": 365])
            XCTFail("A rejected token must request renewal before the Year in training screen fails")
        } catch {
            XCTAssertTrue(error is AuthExpired)
            XCTAssertEqual(error.localizedDescription, "Your session expired. Please sign in again.")
        }
    }

    func testYearInTrainingUsesSessionRecoveryForRejectedToken() async throws {
        let api = client(body: #"{"code":"Unauthenticated","message":"Could not verify OIDC token claim"}"#, status: 401)
        let store = GymStore(client: api)
        defer { store.deactivate() }
        // No stored refresh credential: recovery must ask for sign-in rather
        // than exposing the server's OIDC diagnostics or loading another user.
        do {
            let _: CalendarSummary = try await store.featureQuery("home:calendarSummary", args: ["days": 365])
            XCTFail("An unauthenticated summary must not succeed")
        } catch {
            XCTAssertEqual(error.localizedDescription, "Please sign in again.")
            XCTAssertEqual(store.phase, .failed("Please sign in again."))
        }
    }

    func testForbiddenResponseDoesNotRequestSessionRenewal() async throws {
        let api = client(body: #"{"code":"Forbidden","message":"You do not own this workout"}"#, status: 403)
        do {
            let _: CalendarSummary = try await api.query("home:calendarSummary")
            XCTFail("A forbidden request must fail")
        } catch {
            XCTAssertFalse(error is AuthExpired)
            XCTAssertTrue(error.localizedDescription.contains("You do not own this workout"))
        }
    }
}

private final class FeatureURLProtocol: URLProtocol {
    nonisolated(unsafe) static var respond: ((URLRequest) -> (Int, Data))?
    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "fastgym-tests.invalid" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        guard let result = Self.respond?(request), let url = request.url,
              let response = HTTPURLResponse(url: url, statusCode: result.0, httpVersion: nil, headerFields: ["Content-Type": "application/json"]) else { return }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: result.1)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
