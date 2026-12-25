import UIKit

struct ProfileSettingChange: Decodable, Equatable {
    enum Setting: String, CaseIterable, Decodable {
        case weightUnit, heightUnit, language, activityColor, exercisePresentation, liveActivities
        case restReminder, streakReminder, weeklyTargetReminder
        case bodyMapAnatomy, appearance, gymCheckIn, recentSearches

        var title: String {
            switch self {
            case .weightUnit: ProfileSettingRow.weightUnit.title
            case .heightUnit: ProfileSettingRow.heightUnit.title
            case .language: ProfileSettingRow.language.title
            case .activityColor: ProfileSettingRow.activityColor.title
            case .exercisePresentation: ProfileAdvancedSettings.Destination.exercisePages.title
            case .liveActivities: ProfileSettingRow.liveActivities.title
            case .restReminder: ProfileSettingRow.restReminder.title
            case .streakReminder: ProfileSettingRow.streakReminder.title
            case .weeklyTargetReminder: ProfileSettingRow.weeklyTargetReminder.title
            case .bodyMapAnatomy: ProfileSettingRow.anatomy.title
            case .appearance: ProfileSettingRow.theme.title
            case .gymCheckIn: ProfileSettingRow.gymCheckIn.title
            case .recentSearches: ProfileSettingRow.recentSearches.title
            }
        }

        fileprivate var reminder: WorkoutReminder? {
            switch self {
            case .restReminder: .restTimer
            case .streakReminder: .streak
            case .weeklyTargetReminder: .weeklyTargets
            default: nil
            }
        }

        var isToggle: Bool {
            switch self {
            case .liveActivities, .restReminder, .streakReminder, .weeklyTargetReminder, .gymCheckIn, .recentSearches: true
            default: false
            }
        }

        /// Where the setting lives on Profile, for Open in Settings.
        var profileRow: ProfileSettingRow {
            switch self {
            case .weightUnit: .weightUnit
            case .heightUnit: .heightUnit
            case .language: .language
            case .activityColor: .activityColor
            case .exercisePresentation: .advancedDestination(.exercisePages)
            case .liveActivities: .liveActivities
            case .restReminder: .restReminder
            case .streakReminder: .streakReminder
            case .weeklyTargetReminder: .weeklyTargetReminder
            case .bodyMapAnatomy: .anatomy
            case .appearance: .theme
            case .gymCheckIn: .gymCheckIn
            case .recentSearches: .recentSearches
            }
        }

        /// Picker values; a custom activity color stays selectable so the picker has a match.
        @MainActor var options: [String] {
            var values: [String] = switch self {
            case .weightUnit: WeightUnit.allCases.map(\.rawValue)
            case .heightUnit: HeightUnit.allCases.map(\.rawValue)
            case .language: AppLanguage.allCases.map(\.rawValue)
            case .activityColor: WeeklyProgress.activityColors.map(\.0)
            case .exercisePresentation: ExercisePresentationStyle.allCases.map(\.rawValue)
            case .liveActivities, .restReminder, .streakReminder, .weeklyTargetReminder, .gymCheckIn, .recentSearches: ["on", "off"]
            case .bodyMapAnatomy: ["male", "female"]
            case .appearance: AppAppearance.allCases.map(\.rawValue)
            }
            if !values.contains(currentValue) { values.append(currentValue) }
            return values
        }

        @MainActor var currentValue: String {
            switch self {
            case .weightUnit: WeightUnit.current.rawValue
            case .heightUnit: HeightUnit.current.rawValue
            case .language: AppLanguage.current.rawValue
            case .activityColor: WeeklyProgress.activityColorName
            case .exercisePresentation: ExercisePresentationStyle.current.rawValue
            case .liveActivities: WorkoutLiveActivity.enabled ? "on" : "off"
            case .restReminder, .streakReminder, .weeklyTargetReminder: reminder?.isEnabled == true ? "on" : "off"
            case .bodyMapAnatomy: BodyMapPreference.current.rawValue
            case .appearance: AppAppearance.current.rawValue
            case .gymCheckIn: GymCheckIn.showsDuringWorkouts ? "on" : "off"
            case .recentSearches: SearchHistorySettings.enabled ? "on" : "off"
            }
        }

        @MainActor func label(for value: String) -> String? {
            switch self {
            case .weightUnit: WeightUnit(rawValue: value).map { AppLanguage.text($0.title) }
            case .heightUnit: HeightUnit(rawValue: value).map { AppLanguage.text($0.title) }
            case .language: AppLanguage(rawValue: value)?.title
            case .activityColor: WeeklyProgress.activityColors.contains { $0.0 == value } ? AppLanguage.text(value) : nil
            case .exercisePresentation: ExercisePresentationStyle(rawValue: value).map { AppLanguage.text($0.title) }
            case .liveActivities, .restReminder, .streakReminder, .weeklyTargetReminder, .gymCheckIn, .recentSearches:
                value == "on" ? AppLanguage.text("On") : value == "off" ? AppLanguage.text("Off") : nil
            case .appearance: AppAppearance(rawValue: value).map { AppLanguage.text($0.title) }
            case .bodyMapAnatomy:
                BodyMapGender(rawValue: value).map { $0 == .male ? AppLanguage.text("Male") : AppLanguage.text("Female") }
            }
        }
    }

    let setting: Setting
    let value: String

    @MainActor var valueLabel: String? { setting.label(for: value) }
    @MainActor var isCurrent: Bool { value == setting.currentValue }

    @MainActor func apply() async throws {
        try AISettings.requireEnabled()
        guard valueLabel != nil else {
            throw ConvexError(message: AppLanguage.text("This setting change is unavailable."))
        }
        guard value != setting.currentValue else { return }
        switch setting {
        case .weightUnit:
            if let unit = WeightUnit(rawValue: value) { WeightUnit.current = unit }
        case .heightUnit:
            if let unit = HeightUnit(rawValue: value) { HeightUnit.current = unit }
        case .language:
            if let language = AppLanguage(rawValue: value) { AppLanguage.current = language }
        case .activityColor:
            if let preset = WeeklyProgress.activityColors.first(where: { $0.0 == value }) {
                WeeklyProgress.setActivityColor(hex: preset.1)
            }
        case .exercisePresentation:
            UserDefaults.standard.set(value, forKey: ExercisePresentationStyle.preferenceKey)
        case .liveActivities:
            WorkoutLiveActivity.setEnabled(value == "on")
        case .restReminder, .streakReminder, .weeklyTargetReminder:
            if let reminder = setting.reminder, !(await WorkoutReminders.shared.setEnabled(value == "on", for: reminder)) {
                throw ConvexError(message: AppLanguage.text("Allow notifications for SGym in Settings to get reminders."))
            }
        case .bodyMapAnatomy:
            if let gender = BodyMapGender(rawValue: value) { BodyMapPreference.current = gender }
        case .appearance:
            if let appearance = AppAppearance(rawValue: value) { AppAppearance.current = appearance }
        case .gymCheckIn:
            try GymCheckIn.setShownDuringWorkouts(value == "on")
        case .recentSearches:
            SearchHistorySettings.enabled = value == "on"
        }
    }
}

/// Ask Coach for settings, as on web: Coach chat itself in a sheet, limited to settings.
/// Plain requests are answered on the device; the rest go to Coach in settings mode,
/// and a proposed change shows the same card Coach chat shows.
struct ProfileSettingsCoach {
    static let suggestions = ["Switch to kilograms", "Turn on dark mode", "Where do I export my data?", "Turn off the streak reminder"]

    /// What was typed in settings search; sent as soon as the sheet opens.
    let request: String
    /// Called with the setting key after a card saves a change.
    let onApplied: (String) -> Void
    /// Opens a setting's row; `true` also does what tapping it does.
    let onOpen: (ProfileSettingRow, Bool) -> Void

    struct Reply: Decodable {
        struct Trace: Decodable {
            let tool: String
            let query: String?
            let returned: String?
            let ms: Double?
        }

        let content: String
        let followUps: [String]
        let model: String?
        let settingChange: CoachAppSettingBlock?
        /// A registry id Coach pointed to for a where/how question, shown with an Open row.
        let openSetting: String?
        let traces: [Trace]

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            content = try container.decodeIfPresent(String.self, forKey: .content) ?? ""
            followUps = (try? container.decodeIfPresent([String].self, forKey: .followUps)) ?? []
            model = try? container.decodeIfPresent(String.self, forKey: .model)
            settingChange = try? container.decodeIfPresent(CoachAppSettingBlock.self, forKey: .settingChange)
            openSetting = try? container.decodeIfPresent(String.self, forKey: .openSetting)
            traces = (try? container.decodeIfPresent([Trace].self, forKey: .traces)) ?? []
        }

        private enum CodingKeys: String, CodingKey { case content, followUps, model, settingChange, openSetting, traces }

        /// The card Coach proposed for the change or settings place, if supported in this build.
        @MainActor var card: CoachCard? {
            if let settingChange, CoachAppSettingMetadata.forBlock(settingChange).profileRow != .header {
                return .appSetting(settingChange)
            }
            if let openSetting, let row = ProfileSettingRow(id: openSetting), ![.header, .askCoach].contains(row) {
                return .openSetting(CoachOpenSettingBlock(id: openSetting))
            }
            return nil
        }

        /// The answer as Coach chat writes one: prose, then the card for the change or place.
        @MainActor var message: String {
            switch card {
            case .appSetting(let block): return content + ProfileSettingsCoach.card("app-setting", block)
            case .openSetting(let block): return content + ProfileSettingsCoach.card("open-setting", block)
            default: return content
            }
        }

        /// The tools Coach used, as finished rows.
        var activity: [CoachActivityStep] {
            var steps: [CoachActivityStep] = []
            for trace in traces {
                CoachActivity.apply(["type": "tool_start", "tool": trace.tool, "args": trace.query ?? ""], to: &steps)
                CoachActivity.apply(["type": "tool_done", "tool": trace.tool, "ms": Int(trace.ms ?? 0), "result": trace.returned ?? ""], to: &steps)
            }
            return steps
        }
    }

    static func card(_ type: String, _ block: some Encodable) -> String {
        guard let data = try? JSONEncoder().encode(block) else { return "" }
        return "\n\n:::sgym-ui \(type)\n\(String(decoding: data, as: UTF8.self))\n:::"
    }

    /// A plain request like "switch to kilos", parsed into a setting card block on the device.
    @MainActor static func localSettingBlock(for question: String) -> CoachAppSettingBlock? {
        SettingsIntent.change(for: question).map {
            CoachAppSettingBlock(setting: $0.setting.rawValue, value: $0.value)
        }
    }

    /// A plain request like "switch to kilos", answered at once without the model.
    @MainActor static func localAnswer(to question: String) -> String? {
        localSettingBlock(for: question).map { card("app-setting", $0) }
    }

    /// `appSettings` holds the current values; the registry adds where every row lives and what it accepts.
    @MainActor static func ask(store: GymStore, question: String, model: String, history: [[String: String]], appSettings: [String: Any]) async throws -> Reply {
        let context = String(decoding: try JSONSerialization.data(
            withJSONObject: ["appSettings": appSettings, "settingsRegistry": SettingsRegistry.coachContext()],
            options: [.sortedKeys]
        ), as: UTF8.self)
        return try await store.featureAction("coach:chat", args: [
            "message": question, "model": model, "mode": "settings",
            "history": history, "context": context, "useJev": JevSettingsLookup.enabled,
        ], slow: true)
    }

    /// "Settings › Preferences" for a row, as the registry lists it.
    static func location(of row: ProfileSettingRow) -> String {
        (SettingsRegistry.shared.entry(row.id)?.location ?? []).map(AppLanguage.text).joined(separator: " › ")
    }
}

/// A Settings row that opens the place Coach pointed to, matching the setting card.
final class CoachOpenSettingCardView: PressableControl {
    init(block: CoachOpenSettingBlock, actions: CoachAppSettingActions?) {
        super.init(frame: .zero)
        let row = ProfileSettingRow(id: block.id)
        var content = UIListContentConfiguration.cell()
        content.text = AppLanguage.text(row?.title ?? "Open in Settings")
        content.secondaryText = row.map(ProfileSettingsCoach.location)
        content.secondaryTextProperties.color = .secondaryLabel
        content.image = UIImage(systemName: "gearshape")
        let label = UIListContentView(configuration: content)
        let chevron = UIImageView(image: UIImage(systemName: "chevron.forward", withConfiguration: UIImage.SymbolConfiguration(textStyle: .footnote).applying(UIImage.SymbolConfiguration(weight: .semibold))))
        chevron.tintColor = .tertiaryLabel
        chevron.setContentHuggingPriority(.required, for: .horizontal)
        chevron.setContentCompressionResistancePriority(.required, for: .horizontal)
        let stack = CoachStyle.stack([label, chevron], axis: .horizontal, spacing: 8, alignment: .center)
        stack.isUserInteractionEnabled = false
        pin(stack, insets: .init(top: 0, leading: 0, bottom: 0, trailing: 16))
        backgroundColor = Theme.surface
        layer.cornerRadius = 26
        layer.cornerCurve = .continuous
        clipsToBounds = true
        addAction(UIAction { _ in if let row { actions?.openSetting(row) } }, for: .touchUpInside)
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityLabel = [content.text, content.secondaryText].compactMap { $0 }.joined(separator: ", ")
        accessibilityHint = AppLanguage.text("Open in Settings")
    }
    required init?(coder: NSCoder) { nil }
}

/// Hosts a Coach setting preview card directly inside Profile's inset-grouped search list.
final class ProfileSettingsPreviewCell: UITableViewCell {
    private var cardView: UIView?

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        selectionStyle = .none
        backgroundConfiguration = .clear()
        isAccessibilityElement = false
        contentView.isAccessibilityElement = false
    }

    required init?(coder: NSCoder) { nil }

    func configure(with view: UIView) {
        guard cardView !== view else { return }
        cardView?.removeFromSuperview()
        cardView = view
        contentView.pin(view)
    }
}
