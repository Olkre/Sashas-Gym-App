import UIKit

/// Shared settings snapshot & metadata used by both main Coach chat and Profile Settings Coach.
@MainActor
enum AppSettingsSnapshot {
    static func dictionary(
        user: UserProfile?,
        trainingSetup: [String: String]?
    ) -> [String: Any] {
        var dict: [String: Any] = [
            "weightUnit": WeightUnit.current.rawValue,
            "heightUnit": HeightUnit.current.rawValue,
            "language": AppLanguage.current.rawValue,
            "activityColor": WeeklyProgress.activityColorName,
            "exercisePresentation": ExercisePresentationStyle.current.rawValue,
            "liveActivities": WorkoutLiveActivity.enabled ? "on" : "off",
            "restReminder": WorkoutReminder.restTimer.isEnabled ? "on" : "off",
            "streakReminder": WorkoutReminder.streak.isEnabled ? "on" : "off",
            "weeklyTargetReminder": WorkoutReminder.weeklyTargets.isEnabled ? "on" : "off",
            "bodyMapAnatomy": BodyMapPreference.current.rawValue,
            "appearance": AppAppearance.current.rawValue,
            "gymCheckIn": GymCheckIn.showsDuringWorkouts ? "on" : "off",
            // Whether a link is saved, never the link: tells Coach this app can save one from a card.
            "gymCheckInLink": GymCheckIn.hasSavedLink ? "saved" : "none",
            "appIcon": AppIconSettingsViewController.currentLabel,
            "appleHealth": FastHealthExport.enabled ? "on" : "off",
            "aiFeatures": AISettings.enabled ? "on" : "off",
            // Settings rows Coach can run from a card; listing them tells Coach this build can.
            "settingActions": CoachAppSettingMetadata.actionIDs,
            "recentSearches": SearchHistorySettings.enabled ? "on" : "off",
        ]
        if let user {
            dict["privateProfile"] = (user.isPrivate ?? false) ? "on" : "off"
            dict["displayName"] = user.displayName
        }
        if let trainingSetup, !trainingSetup.isEmpty {
            dict["trainingSetup"] = trainingSetup
        }
        return dict
    }

    static func trainingSetupLabel(for key: String, heightUnit: HeightUnit = .current) -> String {
        switch key {
        case "goal": return AppLanguage.text("Primary goal")
        case "experience": return AppLanguage.text("Experience")
        case "days": return AppLanguage.text("Days / week")
        case "equipment": return AppLanguage.text("Equipment")
        case "favorites": return AppLanguage.text("Favorite exercises")
        case "weightLb": return AppLanguage.text("Body weight (lb)")
        case "heightCm": return AppLanguage.text("Height (\(heightUnit.rawValue))")
        default: return key
        }
    }
}

struct CoachAppSettingMetadata {
    let title: String
    let subtitle: String
    let section: String
    let symbol: String
    let tint: UIColor
    let profileRow: ProfileSettingRow

    /// Settings rows a Coach card can run, with the card's button title.
    static let actions: [(row: ProfileSettingRow, symbol: String, subtitle: String, button: String)] = [
        (.exportData, "square.and.arrow.up", "Share your completed workouts as CSV and JSON", "Export"),
        (.importData, "square.and.arrow.down", "CSV, JSON, or paste from Notes", "Choose what to import"),
        (.healthHistory, "heart.text.clipboard", "Save up to 100 recent workouts in Apple Health", "Save to Apple Health"),
        (.profilePhoto, "person.crop.circle", "Shown on your profile", "Choose photo"),
    ]
    static var actionIDs: [String] { actions.map(\.row.id) }

    /// The card's metadata: Settings actions are described by the row they run.
    @MainActor
    static func forBlock(_ block: CoachAppSettingBlock) -> CoachAppSettingMetadata {
        block.setting == "settingAction" ? forAction(block.value) : forKey(block.setting, muscle: block.muscle)
    }

    @MainActor
    static func forAction(_ id: String) -> CoachAppSettingMetadata {
        guard let action = actions.first(where: { $0.row.id == id }) else { return forKey(id) }
        let section = SettingsRegistry.shared.entry(id)?.location.map(AppLanguage.text).joined(separator: " → ")
        return CoachAppSettingMetadata(
            title: AppLanguage.text(action.row.title),
            subtitle: AppLanguage.text(action.subtitle),
            section: section ?? AppLanguage.text("Settings"),
            symbol: action.symbol,
            tint: .systemBlue,
            profileRow: action.row
        )
    }

    @MainActor
    static func forKey(_ key: String, muscle: String? = nil) -> CoachAppSettingMetadata {
        switch key {
        case "weightUnit":
            return CoachAppSettingMetadata(
                title: AppLanguage.text("Weight unit"),
                subtitle: AppLanguage.text("Default units for loads and calculations"),
                section: AppLanguage.text("Settings → Preferences"),
                symbol: "scalemass",
                tint: .systemBlue,
                profileRow: .weightUnit
            )
        case "heightUnit":
            return CoachAppSettingMetadata(
                title: AppLanguage.text("Height unit"),
                subtitle: AppLanguage.text("Display height in inches or centimeters"),
                section: AppLanguage.text("Settings → Preferences"),
                symbol: "ruler",
                tint: .systemBlue,
                profileRow: .heightUnit
            )
        case "language":
            return CoachAppSettingMetadata(
                title: AppLanguage.text("Language"),
                subtitle: AppLanguage.text("App language"),
                section: AppLanguage.text("Settings → Preferences"),
                symbol: "globe",
                tint: .systemTeal,
                profileRow: .language
            )
        case "activityColor":
            return CoachAppSettingMetadata(
                title: AppLanguage.text("Activity color"),
                subtitle: AppLanguage.text("Accent color for charts and progress"),
                section: AppLanguage.text("Settings → Appearance"),
                symbol: "paintpalette",
                tint: .systemIndigo,
                profileRow: .activityColor
            )
        case "exercisePresentation":
            return CoachAppSettingMetadata(
                title: AppLanguage.text("Open exercises as"),
                subtitle: AppLanguage.text("Exercise page transition style"),
                section: AppLanguage.text("Settings → Advanced"),
                symbol: "rectangle.stack",
                tint: .systemGray,
                profileRow: .advancedDestination(.exercisePages)
            )
        case "liveActivities":
            return CoachAppSettingMetadata(
                title: AppLanguage.text("Live Activities"),
                subtitle: AppLanguage.text("Workout progress on Lock Screen"),
                section: AppLanguage.text("Settings → Workout"),
                symbol: "platter.filled.bottom.iphone",
                tint: .systemOrange,
                profileRow: .liveActivities
            )
        case "restReminder":
            return CoachAppSettingMetadata(
                title: AppLanguage.text("Rest timer"),
                subtitle: AppLanguage.text("Alert when your rest ends"),
                section: AppLanguage.text("Settings → Notifications"),
                symbol: "timer",
                tint: .systemOrange,
                profileRow: .restReminder
            )
        case "streakReminder":
            return CoachAppSettingMetadata(
                title: AppLanguage.text("Streak reminder"),
                subtitle: AppLanguage.text("Reminder before your streak ends"),
                section: AppLanguage.text("Settings → Notifications"),
                symbol: "flame",
                tint: .systemOrange,
                profileRow: .streakReminder
            )
        case "weeklyTargetReminder":
            return CoachAppSettingMetadata(
                title: AppLanguage.text("Weekly target nudge"),
                subtitle: AppLanguage.text("Thursday nudge for muscles behind goal"),
                section: AppLanguage.text("Settings → Notifications"),
                symbol: "flag.checkered",
                tint: .systemOrange,
                profileRow: .weeklyTargetReminder
            )
        case "appearance":
            return CoachAppSettingMetadata(
                title: AppLanguage.text("Theme"),
                subtitle: AppLanguage.text("Keep the app light or dark, or follow your iPhone"),
                section: AppLanguage.text("Settings → Appearance"),
                symbol: "circle.lefthalf.filled",
                tint: .systemIndigo,
                profileRow: .theme
            )
        case "gymCheckIn":
            return CoachAppSettingMetadata(
                title: AppLanguage.text("Gym check-in"),
                subtitle: AppLanguage.text("Check-in button on your active workout"),
                section: AppLanguage.text("Settings → Workout"),
                symbol: GymCheckIn.symbol,
                tint: .systemOrange,
                profileRow: .gymCheckIn
            )
        case "gymCheckInLink":
            return CoachAppSettingMetadata(
                title: AppLanguage.text("Gym check-in"),
                subtitle: AppLanguage.text("Open your gym app from a workout"),
                section: AppLanguage.text("Settings → Workout"),
                symbol: GymCheckIn.symbol,
                tint: .systemOrange,
                profileRow: .gymCheckIn
            )
        case "appIcon":
            return CoachAppSettingMetadata(
                title: AppLanguage.text("App icon"),
                subtitle: AppLanguage.text("Your Home Screen icon on this iPhone"),
                section: AppLanguage.text("Settings → Appearance"),
                symbol: "app.dashed",
                tint: .systemBlue,
                profileRow: .appIcon
            )
        case "appleHealth":
            return CoachAppSettingMetadata(
                title: AppLanguage.text("Save completed workouts"),
                subtitle: AppLanguage.text("Apple Health"),
                section: AppLanguage.text("Settings → Apple Health"),
                symbol: "heart.fill",
                tint: .systemPink,
                profileRow: .health
            )
        case "aiFeatures":
            return CoachAppSettingMetadata(
                title: AppLanguage.text("AI features"),
                subtitle: AppLanguage.text("Coach, workout planning, and exercise generation on this device"),
                section: AppLanguage.text("Settings → Preferences"),
                symbol: "sparkles",
                tint: .systemPurple,
                profileRow: .ai
            )
        case "recentSearches":
            return CoachAppSettingMetadata(
                title: AppLanguage.text("Recent searches"),
                subtitle: AppLanguage.text("Show previous queries when you open search"),
                section: AppLanguage.text("Settings → Preferences"),
                symbol: "clock.arrow.circlepath",
                tint: .systemBlue,
                profileRow: .recentSearches
            )
        case "bodyMapAnatomy":
            return CoachAppSettingMetadata(
                title: AppLanguage.text("Body-map anatomy"),
                subtitle: AppLanguage.text("Muscle diagram appearance"),
                section: AppLanguage.text("Settings → Preferences"),
                symbol: "figure.stand",
                tint: .systemPink,
                profileRow: .anatomy
            )
        case "privateProfile":
            return CoachAppSettingMetadata(
                title: AppLanguage.text("Private profile"),
                subtitle: AppLanguage.text("Hides workouts from community activity"),
                section: AppLanguage.text("Settings → Profile"),
                symbol: "lock.shield",
                tint: .systemGreen,
                profileRow: .privacy
            )
        case "weeklyTarget":
            let name = muscle.map { AppLanguage.displayName($0, category: "muscle") }
            return CoachAppSettingMetadata(
                title: name.map { "\($0) " + AppLanguage.text("weekly target") } ?? AppLanguage.text("Weekly target"),
                subtitle: AppLanguage.text("Sets per muscle group each week"),
                section: AppLanguage.text("Settings → Training"),
                symbol: "target",
                tint: .systemRed,
                profileRow: .weeklyTargets
            )
        case "trainingSetup":
            return CoachAppSettingMetadata(
                title: AppLanguage.text("Training setup"),
                subtitle: AppLanguage.text("Goal, experience, schedule, equipment, and stats"),
                section: AppLanguage.text("Settings → Training"),
                symbol: "list.clipboard",
                tint: .systemIndigo,
                profileRow: .trainingSetup
            )
        case "displayName":
            return CoachAppSettingMetadata(
                title: AppLanguage.text("Display name"),
                subtitle: AppLanguage.text("Your name shown on your profile"),
                section: AppLanguage.text("Settings → Profile"),
                symbol: "person.text.rectangle",
                tint: .systemBlue,
                profileRow: .displayName
            )
        case "coachMemory":
            return CoachAppSettingMetadata(
                title: AppLanguage.text("Coach memory"),
                subtitle: AppLanguage.text("Facts, preferences, and constraints Coach remembers"),
                section: AppLanguage.text("Settings → Training"),
                symbol: "brain.head.profile",
                tint: .systemPurple,
                profileRow: .coachMemory
            )
        default:
            return CoachAppSettingMetadata(
                title: key,
                subtitle: "",
                section: AppLanguage.text("Settings"),
                symbol: "gearshape",
                tint: .secondaryLabel,
                profileRow: .header
            )
        }
    }
}
