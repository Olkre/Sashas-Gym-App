import XCTest
@testable import FastGym

@MainActor
final class ProfileSettingsSearchTests: XCTestCase {
    private var previousLanguage = AppLanguage.current

    override func setUp() {
        super.setUp()
        previousLanguage = AppLanguage.current
        AppLanguage.current = .english
    }

    override func tearDown() {
        AppLanguage.current = previousLanguage
        super.tearDown()
    }

    private let candidates: [(row: ProfileSettingRow, section: String?)] = [
        (.privacy, nil), (.bodyWeight, nil), (.language, "Preferences"), (.weightUnit, "Preferences"),
        (.heightUnit, "Preferences"), (.anatomy, "Preferences"), (.trainingSetup, "Training"),
        (.restReminder, "Notifications"), (.importData, "Your data"), (.exportData, "Your data"),
        (.formRecordings, nil), (.activityColor, "Appearance"), (.signIn, nil), (.delete, "Danger zone"),
        (.displayName, nil),
    ]

    private func rank(_ query: String) -> [ProfileSettingRow] {
        ProfileSettingsSearch.rank(candidates, query: query)
    }

    func testBodyWeightSurvivesTyposAndRunTogetherSpellings() {
        for query in ["body weight", "Bosy weight", "bodywieght", "bodyweight", "BODY  WEIGHT"] {
            XCTAssertEqual(rank(query).first, .bodyWeight, query)
        }
        XCTAssertTrue(rank("wieght").prefix(3).contains(.bodyWeight))
        XCTAssertTrue(rank("weigh in").contains(.bodyWeight))
        XCTAssertTrue(rank("weigh-in").contains(.bodyWeight))
        for row in [ProfileSettingRow.bodyWeight, .weightUnit, .heightUnit] {
            XCTAssertTrue(rank("bmi").contains(row))
        }
        for row in [ProfileSettingRow.bodyWeight, .weightUnit, .heightUnit, .trainingSetup] {
            XCTAssertTrue(rank("body weight").contains(row))
        }
        XCTAssertTrue(rank("bosy weight").contains(.weightUnit))
        XCTAssertTrue(rank("profile").contains(.bodyWeight))
    }

    func testOtherSettingsToleratesTypos() {
        XCTAssertEqual(rank("lanugage").first, .language)
        XCTAssertEqual(rank("langauge").first, .language)
        XCTAssertEqual(rank("exprot").first, .exportData)
        XCTAssertEqual(rank("notifcations").first, .restReminder)
        XCTAssertEqual(rank("recrodings").first, .formRecordings)
        XCTAssertEqual(rank("privcy").first, .privacy)
        XCTAssertEqual(rank("delte account").first, .delete)
        XCTAssertEqual(rank("activty colour").first, .activityColor)
    }

    func testMatchClassesRankExactPrefixSubstringFuzzyThenSubsequence() {
        let score = ProfileSettingsSearch.tokenMatchScore
        let exact = score("weight", "weight")
        let prefix = score("weig", "weight")
        let substring = score("eigh", "weight")
        let fuzzy = score("wieght", "weight")
        let subsequence = score("wgt", "weight")
        XCTAssertGreaterThan(exact, prefix)
        XCTAssertGreaterThan(prefix, substring)
        XCTAssertGreaterThan(substring, fuzzy)
        XCTAssertGreaterThan(fuzzy, subsequence)
        XCTAssertGreaterThan(subsequence, 0)
    }

    func testEditBudgetIsOneUpToFourLettersAndTwoBeyond() {
        XCTAssertGreaterThan(ProfileSettingsSearch.tokenMatchScore("bosy", "body"), 0)
        XCTAssertEqual(ProfileSettingsSearch.tokenMatchScore("bsxy", "body"), 0)
        XCTAssertGreaterThan(ProfileSettingsSearch.tokenMatchScore("lnauage", "language"), 0)
        XCTAssertEqual(ProfileSettingsSearch.tokenMatchScore("kg", "kb"), 0)
    }

    func testBoundedDistanceCountsSwapsAsOneEditAndStopsAtTheLimit() {
        XCTAssertEqual(ProfileSettingsSearch.boundedEditDistance("weight", "weight", limit: 2), 0)
        XCTAssertEqual(ProfileSettingsSearch.boundedEditDistance("weight", "wieght", limit: 2), 1)
        XCTAssertEqual(ProfileSettingsSearch.boundedEditDistance("body", "bosy", limit: 2), 1)
        XCTAssertEqual(ProfileSettingsSearch.boundedEditDistance("abcdef", "uvwxyz", limit: 2), 3)
        XCTAssertEqual(ProfileSettingsSearch.boundedEditDistance("ab", "abcdef", limit: 2), 3)
        XCTAssertEqual(ProfileSettingsSearch.boundedEditDistance("", "ab", limit: 2), 2)
    }

    func testTitlesOutrankKeywordsAndDiacriticsAreFolded() {
        XCTAssertEqual(rank("weight unit").first, .weightUnit)
        XCTAssertEqual(rank("KG").first, .weightUnit)
        XCTAssertEqual(rank("csv export").first, .exportData)
        XCTAssertEqual(ProfileSettingsSearch.words("Café"), ["cafe"])
    }

    func testUnrelatedAndFillerQueriesFindNothing() {
        XCTAssertTrue(rank("unfindable test string").isEmpty)
        XCTAssertTrue(rank("   ").isEmpty)
        XCTAssertTrue(rank("please").isEmpty)
    }

    func testRankingStaysFastForEveryKeystroke() {
        let all = Array(repeating: candidates, count: 20).flatMap { $0 }
        measure {
            for query in ["b", "bo", "bos", "bosy", "bosy w", "bosy wi", "bosy wie", "bosy wieght"] {
                _ = ProfileSettingsSearch.rank(all, query: query)
            }
        }
    }

    func testRegistryDescribesEveryRowAndEveryCoachSetting() {
        let registry = SettingsRegistry.shared
        XCTAssertGreaterThan(registry.version, 0)
        for row in ProfileSettingRow.all {
            XCTAssertNotNil(registry.entry(row.id), "\(row.id) is missing from SettingsRegistry.json")
            XCTAssertEqual(ProfileSettingRow(id: row.id), row)
        }
        let coachIDs = Set(registry.settings.filter(\.coach).map(\.id))
        XCTAssertEqual(coachIDs, Set(ProfileSettingChange.Setting.allCases.map(\.profileRow.id)))
        for setting in ProfileSettingChange.Setting.allCases {
            let values = registry.entry(setting.profileRow.id)?.options.map(\.value) ?? []
            XCTAssertEqual(Set(values), Set(setting.options.filter { $0 != "Custom" }), "\(setting) options differ from the registry")
        }
        XCTAssertEqual(ProfileAdvancedSettings.Destination.exercisePages.title, "Open exercises as")
        XCTAssertEqual(ProfileSettingRow.gymCheckIn.title, GymCheckIn.title)
    }

    func testSynonymsFindSettingsByOtherWords() {
        XCTAssertEqual(rank("kilos").first, .weightUnit)
        XCTAssertEqual(rank("alerts").first, .restReminder)
        XCTAssertEqual(rank("theme").first, .activityColor)
        XCTAssertTrue(rank("logout").contains(.signIn))
        XCTAssertTrue(rank("remove account").contains(.delete))
        XCTAssertTrue(rank("backup").contains(.exportData))
        XCTAssertTrue(rank("nickname").contains(.displayName))
        XCTAssertEqual(SettingsRegistry.shared.synonyms(of: "alerts").contains("notifications"), true)
    }

    func testPlainRequestsBecomeAChangeOnDevice() {
        func change(_ request: String) -> String? {
            SettingsIntent.change(for: request).map { "\($0.setting.rawValue)=\($0.value)" }
        }
        XCTAssertEqual(change("switch to kilos"), "weightUnit=kg")
        XCTAssertEqual(change("kg"), "weightUnit=kg")
        XCTAssertEqual(change("change weight unit to pounds"), "weightUnit=lb")
        XCTAssertEqual(change("use centimeters"), "heightUnit=cm")
        XCTAssertEqual(change("turn off the streak reminder"), "streakReminder=off")
        XCTAssertEqual(change("dark mode"), "appearance=dark")
        XCTAssertEqual(change("switch to light theme"), "appearance=light")
        XCTAssertEqual(change("show gym check-in"), "gymCheckIn=on")
        XCTAssertEqual(change("enable live activities"), "liveActivities=on")
        XCTAssertEqual(change("make it blue"), "activityColor=Blue")
        XCTAssertEqual(change("ukranian"), "language=ukrainian")
        XCTAssertEqual(change("female body map"), "bodyMapAnatomy=female")
        XCTAssertEqual(change("open exercises as full screen"), "exercisePresentation=fullScreen")
        XCTAssertEqual(change("open exercises as fade"), "exercisePresentation=fade")
        XCTAssertNil(change("fade"), "a presentation style alone is too vague")
        XCTAssertNil(change("turn off notifications"), "three reminders match, so Coach asks")
        XCTAssertNil(change("weight unit"))
        XCTAssertNil(change("kg and blue"))
        XCTAssertNil(change("how do I export my data"))
    }
}
