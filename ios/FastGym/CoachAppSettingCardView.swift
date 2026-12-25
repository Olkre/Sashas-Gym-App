import UIKit

@MainActor
struct CoachAppSettingActions {
    var store: () -> GymStore?
    var userProfile: () -> UserProfile?
    var updateUserProfile: ((inout UserProfile) -> Void) -> Void
    var trainingSetup: () -> [String: String]?
    var updateTrainingSetup: ([String: String]) -> Void
    var openSetting: (ProfileSettingRow) -> Void
    /// Opens a setting's row and does what tapping it does (export, choose a photo…).
    var runSetting: ((ProfileSettingRow) -> Void)? = nil
    /// Called with the setting key after a change from this card is saved.
    var settingApplied: (String) -> Void = { _ in }
    /// Called when the card's layout changes after initial presentation (e.g. applied or error state).
    var onLayoutChange: () -> Void = {}
}

/// Inline interactive control card for `:::sgym-ui app-setting` blocks in Coach chat.
@MainActor
final class CoachAppSettingCardView: UIView {
    private let block: CoachAppSettingBlock
    private let actions: CoachAppSettingActions?
    private let meta: CoachAppSettingMetadata

    private var busy = false
    private var applied = false
    private var errorText: String?

    private struct MemoryEntry: Decodable {
        let id: String
        let kind: String
        let text: String
    }

    private var nameDraft: String
    private var setupDraft: [String: String]
    private var heightInDraft: String
    private var memoryEntries: [MemoryEntry] = []
    private var memoryLoaded = false
    private var memoryTextDraft = ""

    private let headerControlContainer = UIView()
    private let group = UIView()
    private let rowsStack = UIStackView()
    private let mainRowContent = UIListContentView(configuration: .cell())
    private let actionRow = UIButton(type: .system)
    private let statusContainer = UIView()
    private let errorLabel = CoachStyle.label("", font: .preferredFont(forTextStyle: .caption1), color: .systemRed, lines: 0)
    private var observers: [NSObjectProtocol] = []

    init(block: CoachAppSettingBlock, actions: CoachAppSettingActions?) {
        self.block = block
        self.actions = actions
        self.meta = CoachAppSettingMetadata.forBlock(block)
        self.nameDraft = block.setting == "displayName" ? block.value : (actions?.userProfile()?.displayName ?? "")
        self.setupDraft = block.updates ?? [:]
        if let rawCm = block.updates?["heightCm"], let cm = Double(rawCm) {
            let inches = (cm / 2.54 * 10).rounded() / 10
            self.heightInDraft = Format.load(inches)
        } else {
            self.heightInDraft = ""
        }
        super.init(frame: .zero)
        buildUI()
        observeChanges()
        if block.setting == "coachMemory" {
            Task { await loadMemories() }
        }
    }

    private func loadMemories() async {
        guard let store = actions?.store() else { return }
        struct Snapshot: Decodable { let entries: [MemoryEntry] }
        if let result: Snapshot = try? await store.featureQuery("coachMemory:list") {
            memoryEntries = result.entries
            memoryLoaded = true
            refresh()
        }
    }

    required init?(coder: NSCoder) { nil }

    deinit {
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    private func observeChanges() {
        let center = NotificationCenter.default
        for name in [WeightUnit.didChange, HeightUnit.didChange, BodyMapPreference.didChange, AppAppearance.didChange, SearchHistorySettings.didChange] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.refresh()
                }
            })
        }
    }

    // Laid out like a Profile & Settings row: a white grouped cell with the row's
    // icon, title, summary and control, extra rows below hairlines, and a footer.
    private static let groupRadius: CGFloat = 26
    private static let rowInset: CGFloat = 16

    private func buildUI() {
        var content = UIListContentConfiguration.cell()
        content.text = meta.title
        content.secondaryText = meta.subtitle
        content.secondaryTextProperties.color = .secondaryLabel
        content.image = UIImage(systemName: meta.symbol)
        content.directionalLayoutMargins.trailing = 4
        mainRowContent.configuration = content
        mainRowContent.setContentHuggingPriority(.defaultLow, for: .horizontal)
        mainRowContent.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        headerControlContainer.setContentHuggingPriority(.required, for: .horizontal)
        headerControlContainer.setContentCompressionResistancePriority(.required, for: .horizontal)
        let controlWrap = UIView()
        controlWrap.pin(headerControlContainer, insets: .init(top: 0, leading: 0, bottom: 0, trailing: Self.rowInset))
        let mainRow = CoachStyle.stack([mainRowContent, controlWrap], axis: .horizontal, spacing: 8, alignment: .center)

        rowsStack.axis = .vertical
        rowsStack.addArrangedSubview(mainRow)

        group.backgroundColor = Theme.surface
        group.layer.cornerRadius = Self.groupRadius
        group.layer.cornerCurve = .continuous
        group.clipsToBounds = true
        group.pin(rowsStack)

        actionRow.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            if self.block.setting == "settingAction" {
                // Runs the Settings row itself (share sheet, file or photo picker), where the user finishes it.
                (self.actions?.runSetting ?? self.actions?.openSetting)?(self.meta.profileRow)
                return
            }
            Task { await self.apply(value: self.block.value) }
        }, for: .touchUpInside)

        let settingsButton = UIButton(type: .system)
        var linkConfig = UIButton.Configuration.plain()
        linkConfig.title = meta.section
        linkConfig.baseForegroundColor = .secondaryLabel
        linkConfig.image = UIImage(systemName: "chevron.forward", withConfiguration: UIImage.SymbolConfiguration(pointSize: 10, weight: .semibold))
        linkConfig.imagePlacement = .trailing
        linkConfig.imagePadding = 4
        linkConfig.contentInsets = .init(top: 6, leading: 0, bottom: 6, trailing: 0)
        linkConfig.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var out = incoming
            out.font = UIFont.preferredFont(forTextStyle: .footnote)
            return out
        }
        settingsButton.configuration = linkConfig
        settingsButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        settingsButton.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            self.actions?.openSetting(self.meta.profileRow)
        }, for: .touchUpInside)

        let footerRow = CoachStyle.stack([statusContainer, UIView(), settingsButton], axis: .horizontal, spacing: 8, alignment: .center)
        errorLabel.isHidden = true
        let footer = CoachStyle.stack([footerRow, errorLabel], spacing: 2)
        let footerWrap = UIView()
        footerWrap.pin(footer, insets: .init(top: 0, leading: Self.rowInset + 4, bottom: 0, trailing: Self.rowInset + 4))

        let root = CoachStyle.stack([group, footerWrap], spacing: 4)
        pin(root)
        refresh()
    }

    /// Re-reads current setting values and updates controls, e.g. after returning from Settings.
    func reload() {
        refresh()
    }

    private func refresh() {
        rebuildHeaderControl()
        rebuildRows()
        rebuildFooter()
        errorLabel.text = errorText
        errorLabel.isHidden = errorText == nil
        if window != nil {
            actions?.onLayoutChange()
        }
    }

    private var matchedTarget: WeeklyTarget? {
        guard block.setting == "weeklyTarget", let muscle = block.muscle?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              let targets = actions?.store()?.weeklyTargets else { return nil }
        return targets.first { $0.name.lowercased() == muscle } ?? targets.first { $0.name.lowercased().contains(muscle) }
    }

    private var currentValue: String {
        switch block.setting {
        case "weightUnit": return WeightUnit.current.rawValue
        case "heightUnit": return HeightUnit.current.rawValue
        case "language": return AppLanguage.current.rawValue
        case "activityColor": return WeeklyProgress.activityColorName
        case "exercisePresentation": return ExercisePresentationStyle.current.rawValue
        case "liveActivities": return WorkoutLiveActivity.enabled ? "on" : "off"
        case "restReminder": return WorkoutReminder.restTimer.isEnabled ? "on" : "off"
        case "streakReminder": return WorkoutReminder.streak.isEnabled ? "on" : "off"
        case "weeklyTargetReminder": return WorkoutReminder.weeklyTargets.isEnabled ? "on" : "off"
        case "bodyMapAnatomy": return BodyMapPreference.current.rawValue
        case "appearance": return AppAppearance.current.rawValue
        case "gymCheckIn": return GymCheckIn.showsDuringWorkouts ? "on" : "off"
        case "gymCheckInLink": return GymCheckIn.savedURL()?.absoluteString ?? ""
        case "appIcon": return AppIconSettingsViewController.currentLabel
        case "appleHealth": return FastHealthExport.enabled ? "on" : "off"
        case "aiFeatures": return AISettings.enabled ? "on" : "off"
        case "recentSearches": return SearchHistorySettings.enabled ? "on" : "off"
        case "privateProfile": return (actions?.userProfile()?.isPrivate ?? false) ? "on" : "off"
        case "displayName": return actions?.userProfile()?.displayName ?? ""
        case "weeklyTarget": return matchedTarget.map { String($0.targetSets) } ?? ""
        default: return ""
        }
    }

    private var isCurrent: Bool {
        switch block.setting {
        case "trainingSetup":
            if applied { return true }
            guard !setupDraft.isEmpty, let existing = actions?.trainingSetup() else { return false }
            return setupDraft.allSatisfy { existing[$0.key] == $0.value }
        case "displayName":
            let trimmed = nameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
            return applied || (!trimmed.isEmpty && currentValue == trimmed)
        case "gymCheckInLink":
            return applied || (proposedCheckInLink.map { $0.absoluteString == currentValue } ?? false)
        case "settingAction":
            return false
        default:
            return currentValue == block.value
        }
    }

    /// The link a gymCheckInLink card proposes, if the app accepts it.
    private var proposedCheckInLink: URL? {
        block.setting == "gymCheckInLink" ? GymCheckIn.savedLink(block.value) : nil
    }

    private func rebuildHeaderControl() {
        headerControlContainer.subviews.forEach { $0.removeFromSuperview() }
        let control: UIView?
        switch block.setting {
        case "weightUnit":
            let seg = UISegmentedControl(items: WeightUnit.allCases.map(\.rawValue))
            seg.selectedSegmentIndex = WeightUnit.allCases.firstIndex(of: WeightUnit.current) ?? 0
            for index in 0..<seg.numberOfSegments { seg.setWidth(56, forSegmentAt: index) }
            seg.isEnabled = !busy
            seg.addAction(UIAction { [weak self] _ in
                Task { await self?.apply(value: WeightUnit.allCases[seg.selectedSegmentIndex].rawValue) }
            }, for: .valueChanged)
            control = seg
        case "heightUnit":
            let seg = UISegmentedControl(items: HeightUnit.allCases.map(\.rawValue))
            seg.selectedSegmentIndex = HeightUnit.allCases.firstIndex(of: HeightUnit.current) ?? 1
            for index in 0..<seg.numberOfSegments { seg.setWidth(56, forSegmentAt: index) }
            seg.isEnabled = !busy
            seg.addAction(UIAction { [weak self] _ in
                Task { await self?.apply(value: HeightUnit.allCases[seg.selectedSegmentIndex].rawValue) }
            }, for: .valueChanged)
            control = seg
        case "appearance":
            let seg = UISegmentedControl(items: AppAppearance.allCases.map { AppLanguage.text($0.title) })
            seg.selectedSegmentIndex = AppAppearance.allCases.firstIndex(of: AppAppearance.current) ?? 0
            for index in 0..<seg.numberOfSegments { seg.setWidth(56, forSegmentAt: index) }
            seg.isEnabled = !busy
            seg.addAction(UIAction { [weak self] _ in
                Task { await self?.apply(value: AppAppearance.allCases[seg.selectedSegmentIndex].rawValue) }
            }, for: .valueChanged)
            control = seg
        case "privateProfile", "liveActivities", "restReminder", "streakReminder", "weeklyTargetReminder", "gymCheckIn", "recentSearches",
             "appleHealth", "aiFeatures":
            let sw = UISwitch()
            sw.isOn = currentValue == "on"
            sw.isEnabled = !busy
            sw.addAction(UIAction { [weak self] _ in
                Task { await self?.apply(value: sw.isOn ? "on" : "off") }
            }, for: .valueChanged)
            control = sw
        case "weeklyTarget":
            if let target = matchedTarget {
                let countLabel = CoachStyle.label("\(target.targetSets) " + AppLanguage.text("sets"), font: .monospacedDigitSystemFont(ofSize: UIFont.preferredFont(forTextStyle: .body).pointSize, weight: .regular), color: .secondaryLabel, lines: 1)
                let stepper = UIStepper()
                stepper.minimumValue = 0
                stepper.maximumValue = 40
                stepper.value = Double(target.targetSets)
                stepper.isEnabled = !busy
                stepper.addAction(UIAction { [weak self] _ in
                    Task { await self?.apply(value: String(Int(stepper.value))) }
                }, for: .valueChanged)
                control = CoachStyle.stack([countLabel, stepper], axis: .horizontal, spacing: 10, alignment: .center)
            } else {
                control = nil
            }
        case "language", "activityColor", "exercisePresentation", "appIcon":
            // A pop-up value, like the value and chevron on a Settings row.
            let btn = UIButton(type: .system)
            var config = UIButton.Configuration.plain()
            config.title = currentValue
            config.baseForegroundColor = .secondaryLabel
            config.image = UIImage(systemName: "chevron.up.chevron.down", withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .semibold))
            config.imagePlacement = .trailing
            config.imagePadding = 5
            config.contentInsets = .init(top: 8, leading: 8, bottom: 8, trailing: 0)
            config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
                var out = incoming
                out.font = UIFont.preferredFont(forTextStyle: .body)
                return out
            }
            btn.configuration = config
            btn.showsMenuAsPrimaryAction = true
            btn.isEnabled = !busy
            let options: [String] = switch block.setting {
            case "language": AppLanguage.allCases.map(\.rawValue)
            case "activityColor": WeeklyProgress.activityColors.map(\.0)
            case "appIcon": AppIconSettingsViewController.choices.map(\.title)
            default: ExercisePresentationStyle.allCases.map(\.rawValue)
            }
            btn.menu = UIMenu(children: options.map { option in
                UIAction(title: option, state: option == currentValue ? .on : .off) { [weak self] _ in
                    Task { await self?.apply(value: option) }
                }
            })
            control = btn
        default:
            control = nil
        }
        if let control {
            headerControlContainer.pin(control)
        }
        headerControlContainer.superview?.isHidden = control == nil
    }

    /// Rows under the main one: fields, saved memories and the Apply action.
    private func rebuildRows() {
        rowsStack.arrangedSubviews.dropFirst().forEach { $0.removeFromSuperview() }
        switch block.setting {
        case "bodyMapAnatomy":
            // Too wide to sit beside the title on a phone, so it gets its own row.
            let seg = UISegmentedControl(items: [AppLanguage.text("Male"), AppLanguage.text("Female")])
            seg.selectedSegmentIndex = BodyMapPreference.current == .male ? 0 : 1
            seg.isEnabled = !busy
            seg.addAction(UIAction { [weak self] _ in
                Task { await self?.apply(value: seg.selectedSegmentIndex == 0 ? "male" : "female") }
            }, for: .valueChanged)
            addRow(seg)
        case "displayName":
            let field = makeTextField(value: nameDraft, placeholder: AppLanguage.text("Display name"))
            field.addAction(UIAction { [weak self, weak field] _ in
                self?.nameDraft = field?.text ?? ""
                self?.applied = false
                self?.rebuildFooter()
                self?.updateActionRow()
            }, for: .editingChanged)
            addRow(field)
        case "gymCheckInLink":
            // The exact link, so it's clear what Save stores.
            let kind = CoachStyle.label(AppLanguage.text(proposedCheckInLink.flatMap(GymCheckIn.shortcutName) != nil ? "iPhone Shortcut" : "App link"),
                                        font: .preferredFont(forTextStyle: .body), lines: 1)
            kind.setContentHuggingPriority(.required, for: .horizontal)
            kind.setContentCompressionResistancePriority(.required, for: .horizontal)
            let shown = proposedCheckInLink.map(GymCheckIn.shortcutName).flatMap { $0 } ?? block.value
            let link = CoachStyle.label(shown, font: .preferredFont(forTextStyle: .body), color: .secondaryLabel, lines: 2)
            link.textAlignment = .right
            link.lineBreakMode = .byTruncatingMiddle
            addRow(CoachStyle.stack([kind, link], axis: .horizontal, spacing: 12, alignment: .center))
        case "trainingSetup":
            let orderedKeys = ["goal", "experience", "days", "equipment", "favorites", "weightLb", "heightCm"]
            let keys = orderedKeys.filter { setupDraft[$0] != nil } + setupDraft.keys.filter { !orderedKeys.contains($0) }.sorted()
            for key in keys {
                let isHeightIn = key == "heightCm" && HeightUnit.current == .inches
                let title = AppSettingsSnapshot.trainingSetupLabel(for: key)
                let label = CoachStyle.label(title, font: .preferredFont(forTextStyle: .body), lines: 1)
                label.setContentHuggingPriority(.required, for: .horizontal)
                label.setContentCompressionResistancePriority(.required, for: .horizontal)
                let field = makeTextField(value: isHeightIn ? heightInDraft : (setupDraft[key] ?? ""), placeholder: title)
                field.textAlignment = .right
                field.textColor = .secondaryLabel
                if key == "days" || key == "weightLb" || key == "heightCm" {
                    field.keyboardType = .decimalPad
                }
                field.addAction(UIAction { [weak self, weak field] _ in
                    guard let self, let text = field?.text else { return }
                    if isHeightIn {
                        self.heightInDraft = text
                        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                        if let inches = Double(trimmed.replacingOccurrences(of: ",", with: ".")), inches > 0 {
                            let cm = ((inches * 2.54) * 100).rounded() / 100
                            self.setupDraft["heightCm"] = String(cm)
                        } else if trimmed.isEmpty {
                            self.setupDraft["heightCm"] = ""
                        }
                    } else {
                        self.setupDraft[key] = text
                    }
                    self.applied = false
                    self.rebuildFooter()
                    self.updateActionRow()
                }, for: .editingChanged)
                addRow(CoachStyle.stack([label, field], axis: .horizontal, spacing: 12, alignment: .center))
            }
        case "coachMemory":
            if !memoryLoaded || memoryEntries.isEmpty {
                let text = AppLanguage.text(memoryLoaded ? "No saved memories yet." : "Loading memories…")
                addRow(CoachStyle.label(text, font: .preferredFont(forTextStyle: .subheadline), color: .secondaryLabel, lines: 1))
            } else {
                for entry in memoryEntries {
                    let kindLabel = CoachStyle.label(entry.kind.capitalized, font: .preferredFont(forTextStyle: .caption1), color: .secondaryLabel, lines: 1)
                    let textLabel = CoachStyle.label(entry.text, font: .preferredFont(forTextStyle: .body), lines: 0)
                    let deleteBtn = UIButton(type: .system)
                    deleteBtn.setImage(UIImage(systemName: "trash", withConfiguration: UIImage.SymbolConfiguration(textStyle: .body)), for: .normal)
                    deleteBtn.tintColor = .systemRed
                    deleteBtn.isEnabled = !busy
                    deleteBtn.accessibilityLabel = AppLanguage.text("Delete")
                    deleteBtn.setContentHuggingPriority(.required, for: .horizontal)
                    deleteBtn.addAction(UIAction { [weak self] _ in
                        Task { await self?.removeMemory(id: entry.id) }
                    }, for: .touchUpInside)
                    let textStack = CoachStyle.stack([textLabel, kindLabel], spacing: 2)
                    addRow(CoachStyle.stack([textStack, deleteBtn], axis: .horizontal, spacing: 12, alignment: .center))
                }
            }
            let addField = makeTextField(value: memoryTextDraft, placeholder: AppLanguage.text("Add a memory note…"))
            addField.addAction(UIAction { [weak self, weak addField] _ in
                self?.memoryTextDraft = addField?.text ?? ""
            }, for: .editingChanged)
            let addBtn = UIButton(type: .system)
            var addConfig = UIButton.Configuration.plain()
            addConfig.title = AppLanguage.text("Add")
            addConfig.contentInsets = .init(top: 8, leading: 8, bottom: 8, trailing: 0)
            addBtn.configuration = addConfig
            addBtn.isEnabled = !busy
            addBtn.setContentHuggingPriority(.required, for: .horizontal)
            addBtn.addAction(UIAction { [weak self] _ in
                Task { await self?.addMemory() }
            }, for: .touchUpInside)
            addRow(CoachStyle.stack([addField, addBtn], axis: .horizontal, spacing: 8, alignment: .center))
        default:
            break
        }
        addRow(actionRow)
        updateActionRow()
    }

    /// Adds a row under a hairline that starts where the row titles start, as in Settings.
    private func addRow(_ content: UIView) {
        let row = UIView()
        let line = UIView()
        line.backgroundColor = .separator
        line.translatesAutoresizingMaskIntoConstraints = false
        content.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(line)
        row.addSubview(content)
        rowsStack.addArrangedSubview(row)
        let textLeading = mainRowContent.textLayoutGuide?.leadingAnchor ?? row.leadingAnchor
        NSLayoutConstraint.activate([
            line.topAnchor.constraint(equalTo: row.topAnchor),
            line.heightAnchor.constraint(equalToConstant: 1 / max(1, traitCollection.displayScale)),
            line.leadingAnchor.constraint(equalTo: textLeading),
            line.trailingAnchor.constraint(equalTo: row.trailingAnchor),
            content.topAnchor.constraint(equalTo: row.topAnchor, constant: 6),
            content.bottomAnchor.constraint(equalTo: row.bottomAnchor, constant: -6),
            content.leadingAnchor.constraint(equalTo: textLeading),
            content.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -Self.rowInset),
            row.heightAnchor.constraint(greaterThanOrEqualToConstant: 48),
        ])
    }

    /// The Apply row, tinted like an action row in Settings; hidden once the value is set.
    private func updateActionRow() {
        let hidden = block.setting == "coachMemory" || (isCurrent && !busy)
        actionRow.superview?.isHidden = hidden
        guard !hidden else { return }
        let applyLabel: String = switch block.setting {
        case "trainingSetup": AppLanguage.text("Apply setup")
        case "weeklyTarget": AppLanguage.text("Apply") + " \(block.value) " + AppLanguage.text("sets")
        case "privateProfile", "liveActivities", "restReminder", "streakReminder", "weeklyTargetReminder", "gymCheckIn", "recentSearches",
             "appleHealth", "aiFeatures":
            AppLanguage.text(block.value == "on" ? "Turn on" : "Turn off")
        case "settingAction":
            AppLanguage.text(CoachAppSettingMetadata.actions.first { $0.row.id == block.value }?.button ?? "Open")
        case "appearance":
            AppLanguage.text("Apply") + " " + (AppAppearance(rawValue: block.value).map { AppLanguage.text($0.title) } ?? block.value)
        case "bodyMapAnatomy": AppLanguage.text("Apply") + " " + AppLanguage.text(block.value.capitalized)
        case "gymCheckInLink": AppLanguage.text("Save link")
        default: AppLanguage.text("Apply") + " \(block.value)"
        }
        var config = actionRow.configuration ?? .plain()
        config.title = busy ? AppLanguage.text("Applying…") : applyLabel
        config.contentInsets = .init(top: 8, leading: 0, bottom: 8, trailing: 0)
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var out = incoming
            out.font = UIFont.preferredFont(forTextStyle: .body)
            return out
        }
        actionRow.configuration = config
        actionRow.contentHorizontalAlignment = .leading
        actionRow.isEnabled = !busy
    }

    private func makeTextField(value: String, placeholder: String) -> UITextField {
        let field = UITextField()
        field.text = value
        field.placeholder = placeholder
        field.font = .preferredFont(forTextStyle: .body)
        field.adjustsFontForContentSizeCategory = true
        field.clearButtonMode = .whileEditing
        field.heightAnchor.constraint(greaterThanOrEqualToConstant: 36).isActive = true
        field.isEnabled = !busy
        return field
    }

    private func rebuildFooter() {
        statusContainer.subviews.forEach { $0.removeFromSuperview() }
        let done = block.setting == "coachMemory" ? applied : isCurrent
        guard done else { return }
        let icon = UIImageView(image: UIImage(systemName: "checkmark.circle.fill", withConfiguration: UIImage.SymbolConfiguration(textStyle: .footnote)))
        icon.tintColor = .systemGreen
        let message = block.setting == "coachMemory" ? "Memories updated"
            : block.setting == "gymCheckInLink" ? (applied ? "Link saved" : "Already saved")
            : (applied ? "Setting updated" : "Already set")
        let text = CoachStyle.label(AppLanguage.text(message), font: .preferredFont(forTextStyle: .footnote), color: .secondaryLabel, lines: 1)
        statusContainer.pin(CoachStyle.stack([icon, text], axis: .horizontal, spacing: 5, alignment: .center))
    }

    private func apply(value: String) async {
        guard !busy else { return }
        if block.setting != "trainingSetup", block.setting != "displayName", value == currentValue { return }
        busy = true
        errorText = nil
        refresh()
        defer { busy = false; refresh() }

        do {
            try AISettings.requireEnabled()
            switch block.setting {
            case "weightUnit":
                if let unit = WeightUnit(rawValue: value) { WeightUnit.current = unit }
            case "heightUnit":
                if let unit = HeightUnit(rawValue: value) { HeightUnit.current = unit }
            case "language":
                if let language = AppLanguage(rawValue: value) { AppLanguage.current = language }
            case "activityColor":
                if let preset = WeeklyProgress.activityColors.first(where: { $0.0 == value }) {
                    WeeklyProgress.setActivityColor(hex: preset.1)
                }
            case "exercisePresentation":
                UserDefaults.standard.set(value, forKey: ExercisePresentationStyle.preferenceKey)
            case "liveActivities":
                WorkoutLiveActivity.setEnabled(value == "on")
            case "appearance":
                if let appearance = AppAppearance(rawValue: value) { AppAppearance.current = appearance }
            case "gymCheckIn":
                try GymCheckIn.setShownDuringWorkouts(value == "on")
            case "recentSearches":
                SearchHistorySettings.enabled = value == "on"
            case "appIcon":
                try await AppIconSettingsViewController.setIcon(titled: value)
            case "appleHealth":
                if value == "on" { try await FastHealthExport.authorize() }
                FastHealthExport.enabled = value == "on"
            case "aiFeatures":
                AISettings.enabled = value == "on"
                NotificationCenter.default.post(name: AISettings.didChange, object: nil)
            case "gymCheckInLink":
                guard let url = GymCheckIn.savedLink(value) else {
                    throw ConvexError(message: AppLanguage.text("This link can’t open a gym app. Use an HTTPS app link or an iPhone Shortcut name."))
                }
                GymCheckIn.saveLink(url)
            case "restReminder":
                if !(await WorkoutReminders.shared.setEnabled(value == "on", for: .restTimer)) {
                    throw ConvexError(message: AppLanguage.text("Allow notifications for SGym in Settings to get reminders."))
                }
            case "streakReminder":
                if !(await WorkoutReminders.shared.setEnabled(value == "on", for: .streak)) {
                    throw ConvexError(message: AppLanguage.text("Allow notifications for SGym in Settings to get reminders."))
                }
            case "weeklyTargetReminder":
                if !(await WorkoutReminders.shared.setEnabled(value == "on", for: .weeklyTargets)) {
                    throw ConvexError(message: AppLanguage.text("Allow notifications for SGym in Settings to get reminders."))
                }
            case "bodyMapAnatomy":
                guard let gender = BodyMapGender(rawValue: value), let store = actions?.store() else { break }
                let _: Ack = try await store.featureMutation("users:setProfileGender", args: ["gender": gender.rawValue])
                BodyMapPreference.current = gender
                actions?.updateUserProfile { $0.gender = gender.rawValue }
            case "privateProfile":
                guard let store = actions?.store() else { break }
                let isPrivate = value == "on"
                let _: Ack = try await store.featureMutation("users:setProfilePrivacy", args: ["isPrivate": isPrivate])
                actions?.updateUserProfile { $0.isPrivate = isPrivate }
            case "displayName":
                guard let store = actions?.store() else { break }
                let trimmed = (nameDraft.isEmpty ? value : nameDraft).trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { throw ConvexError(message: AppLanguage.text("Enter a display name.")) }
                let _: Ack = try await store.featureMutation("users:updateDisplayName", args: ["name": trimmed])
                actions?.updateUserProfile { $0.name = trimmed }
            case "weeklyTarget":
                guard let store = actions?.store(), let target = matchedTarget, let parsed = Int(value) else { break }
                let clamped = min(40, max(0, parsed))
                let updated = store.weeklyTargets.map { item in
                    MuscleGoal(
                        categoryId: item.id,
                        name: item.name,
                        description: "",
                        targetSets: item.id == target.id ? clamped : item.targetSets
                    )
                }
                try await store.saveMuscleGoals(updated)
            case "trainingSetup":
                guard let store = actions?.store() else { break }
                var merged = actions?.trainingSetup() ?? [:]
                for (k, v) in setupDraft { merged[k] = v }
                let _: Bool = try await store.featureMutation("coachMemory:saveTrainingSetup", args: ["answers": merged])
                actions?.updateTrainingSetup(merged)
            default:
                break
            }
            applied = true
            actions?.settingApplied(block.setting)
        } catch {
            errorText = error.localizedDescription
        }
    }

    private func addMemory() async {
        let trimmed = memoryTextDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !busy, !trimmed.isEmpty, let store = actions?.store() else { return }
        busy = true; errorText = nil; refresh()
        defer { busy = false; refresh() }
        do {
            let _: MemoryEntry? = try await store.featureMutation("coachMemory:save", args: ["kind": "preference", "text": trimmed])
            memoryTextDraft = ""
            applied = true
            await loadMemories()
        } catch { errorText = error.localizedDescription }
    }

    private func removeMemory(id: String) async {
        guard !busy, let store = actions?.store() else { return }
        busy = true; errorText = nil; refresh()
        defer { busy = false; refresh() }
        do {
            let _: Bool = try await store.featureMutation("coachMemory:remove", args: ["id": id])
            applied = true
            await loadMemories()
        } catch { errorText = error.localizedDescription }
    }
}
