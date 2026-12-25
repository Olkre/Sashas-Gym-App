import XCTest
@testable import FastGym

final class GymCheckInTests: XCTestCase {
    private var defaults: UserDefaults!
    private let suite = "GymCheckInTests"

    override func setUp() {
        super.setUp()
        defaults = UserDefaults(suiteName: suite)
        defaults.removePersistentDomain(forName: suite)
        defaults.set(true, forKey: GymCheckIn.visibleKey)
        defaults.set("https://gym.example.com/checkin", forKey: GymCheckIn.linkKey)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
        super.tearDown()
    }

    func testRemovingTheOnlyExerciseDoesNotBringCheckInBack() {
        XCTAssertTrue(GymCheckIn.isOffered(forSession: "s1", startedAt: 1000, hasExercises: false, defaults: defaults))
        XCTAssertFalse(GymCheckIn.isOffered(forSession: "s1", startedAt: 1000, hasExercises: true, defaults: defaults))
        XCTAssertFalse(GymCheckIn.isOffered(forSession: "s1", startedAt: 1000, hasExercises: false, defaults: defaults))
        // The local id becoming the server id keeps it retired.
        XCTAssertFalse(GymCheckIn.isOffered(forSession: "server1", startedAt: 1000, hasExercises: false, defaults: defaults))
    }

    func testNextWorkoutOffersCheckInAgain() {
        _ = GymCheckIn.isOffered(forSession: "s1", startedAt: 1000, hasExercises: true, defaults: defaults)
        XCTAssertTrue(GymCheckIn.isOffered(forSession: "s2", startedAt: 2000, hasExercises: false, defaults: defaults))
    }

    func testHiddenButtonOrMissingLinkIsNotOffered() {
        defaults.set(false, forKey: GymCheckIn.visibleKey)
        XCTAssertFalse(GymCheckIn.isOffered(forSession: "s1", startedAt: 1000, hasExercises: false, defaults: defaults))
        XCTAssertNotNil(GymCheckIn.savedURL(defaults: defaults))
        defaults.removeObject(forKey: GymCheckIn.linkKey)
        defaults.set(true, forKey: GymCheckIn.visibleKey)
        XCTAssertFalse(GymCheckIn.isOffered(forSession: "s1", startedAt: 1000, hasExercises: false, defaults: defaults))
    }

    func testCheckInLinkParses() {
        XCTAssertEqual(FastGymLink.parse(GymCheckIn.quickActionURL), .gymCheckIn)
        XCTAssertEqual(FastGymLink.parse(URL(string: "sgymapp://check-in")!), .gymCheckIn)
    }

    func testEveryPresetSavesAndMatchesItsOwnGym() {
        for preset in GymCheckIn.presets {
            XCTAssertNotNil(GymCheckIn.appLink(preset.link), preset.name)
            XCTAssertEqual(GymCheckIn.preset(for: preset.link), preset)
        }
    }
}
