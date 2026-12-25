import SwiftUI
import UIKit

enum GymCheckIn {
    static let visibleKey = "FastGym.gymCheckIn.visible"
    static let linkKey = "FastGym.gymCheckIn.link"
    static let checkedInSessionKey = "FastGym.gymCheckIn.checkedInSession"
    static let title = "Gym check-in"
    static let symbol = "qrcode"
    static let failureTitle = "Couldn’t open gym check-in"
    static let failureMessage = "Make sure your gym app is installed and the app link or iPhone Shortcut is still valid."

    /// "on" when the button shows on workouts; Coach reads and proposes it like a toggle.
    static var showsDuringWorkouts: Bool { workoutLink() != nil }

    /// Whether a gym app link or Shortcut is saved, which showing the button needs.
    static var hasSavedLink: Bool { UserDefaults.standard.string(forKey: linkKey).flatMap(savedLink) != nil }

    /// Turns the workout button on or off; turning it on needs a saved link.
    static func setShownDuringWorkouts(_ show: Bool) throws {
        if show, !hasSavedLink {
            throw ConvexError(message: AppLanguage.text("Add your gym app link or iPhone Shortcut in Gym check-in first."))
        }
        UserDefaults.standard.set(show, forKey: visibleKey)
    }

    /// Gyms whose app opens from a link. Each domain's apple-app-site-association
    /// was checked to name that gym's App Store app (Dec 2026); other gyms use an
    /// iPhone Shortcut with Open App.
    struct Preset: Hashable {
        let name: String
        let link: String
        /// The App Store app the link opens, for its icon.
        let bundleID: String
        let storefront: String
    }

    static let presets: [Preset] = [
        Preset(name: "Planet Fitness", link: "https://planetfitness.app.link/", bundleID: "com.planetfitness.lunkinator", storefront: "us"),
        Preset(name: "YMCA", link: "https://www.ymca360.org/my_y", bundleID: "org.ymca360.omni", storefront: "us"),
        Preset(name: "24 Hour Fitness", link: "https://24go.app.link/", bundleID: "com.yourtrainer.go24", storefront: "us"),
        Preset(name: "Life Time", link: "https://my.lifetime.life/myclub.go", bundleID: "com.lifetimefitness.interests.ltfitness", storefront: "us"),
        Preset(name: "VASA Fitness", link: "https://www.vasafitness.com/my-card", bundleID: "com.vasafitness.members", storefront: "us"),
        Preset(name: "Equinox", link: "https://equinoxplus.app.link/", bundleID: "com.equinoxfitness.Equinox", storefront: "us"),
        Preset(name: "Club Pilates", link: "https://clubpilates.app.link/", bundleID: "com.xponential.clubpilates", storefront: "us"),
        Preset(name: "Pure Barre", link: "https://purebarre.app.link/", bundleID: "com.xponential.purebarre", storefront: "us"),
        Preset(name: "CycleBar", link: "https://cyclebar.app.link/", bundleID: "com.cyclebar.ride", storefront: "us"),
        Preset(name: "The Gym Group", link: "https://www.thegymgroup.com/mobile/", bundleID: "com.thegymgroup.fitness", storefront: "gb"),
        Preset(name: "David Lloyd", link: "https://links.davidlloyd.co.uk/", bundleID: "uk.co.davidlloyd.mobile-app", storefront: "gb"),
        Preset(name: "McFIT", link: "https://mcfit.app.link/", bundleID: "com.heroworkout.mamba.mcfit", storefront: "de"),
    ]

    /// The preset a saved link came from; older links keep matching their gym.
    static func preset(for link: String) -> Preset? {
        guard let host = URL(string: link)?.host()?.lowercased() else { return nil }
        return presets.first { URL(string: $0.link)?.host()?.lowercased() == host }
    }

    private static let iconCacheKey = "FastGym.gymCheckIn.presetIcons"

    /// The gym apps' current App Store icons by bundle id, looked up once and
    /// remembered. One request per storefront: the App Store turns away a burst
    /// of single lookups.
    @MainActor static func iconURLs() async -> [String: URL] {
        var cache = UserDefaults.standard.dictionary(forKey: iconCacheKey) as? [String: String] ?? [:]
        struct Lookup: Decodable {
            struct App: Decodable { let bundleId: String?; let artworkUrl512: String? }
            let results: [App]
        }
        let missing = Dictionary(grouping: presets.filter { cache[$0.bundleID] == nil }, by: \.storefront)
        for (storefront, gyms) in missing {
            var components = URLComponents(string: "https://itunes.apple.com/lookup")!
            components.queryItems = [URLQueryItem(name: "bundleId", value: gyms.map(\.bundleID).joined(separator: ",")),
                                     URLQueryItem(name: "country", value: storefront)]
            guard let url = components.url,
                  let (data, _) = try? await URLSession.shared.data(from: url),
                  let found = try? JSONDecoder().decode(Lookup.self, from: data) else { continue }
            for app in found.results {
                if let id = app.bundleId, let artwork = app.artworkUrl512 { cache[id] = artwork }
            }
        }
        if !missing.isEmpty { UserDefaults.standard.set(cache, forKey: iconCacheKey) }
        return cache.compactMapValues(URL.init(string:))
    }

    /// Saves a check-in link (from Gym check-in or a Coach card). The first saved
    /// link turns the workout button on, since that's why it was added.
    @MainActor static func saveLink(_ url: URL, defaults: UserDefaults = .standard) {
        let isFirstLink = savedURL(defaults: defaults) == nil
        defaults.set(url.absoluteString, forKey: linkKey)
        if isFirstLink { defaults.set(true, forKey: visibleKey) }
        updateQuickAction()
    }

    static func workoutLink(defaults: UserDefaults = .standard) -> URL? {
        guard defaults.bool(forKey: visibleKey), let saved = defaults.string(forKey: linkKey) else { return nil }
        return savedLink(saved)
    }

    /// Once a check-in opens for a workout, the button stays hidden until the
    /// next workout. The stored session survives the local id becoming the
    /// server id, so it matches on either the id or the start time.
    static func isDismissed(forSession id: String?, startedAt: Double?, defaults: UserDefaults = .standard) -> Bool {
        guard let saved = defaults.string(forKey: checkedInSessionKey) else { return false }
        let parts = saved.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
        let savedID = parts.first.map(String.init) ?? ""
        let savedStart = parts.dropFirst().first.map(String.init) ?? ""
        return (id != nil && savedID == id) || (startedAt != nil && savedStart == startedAt.map { String($0) })
    }

    static func dismiss(forSession id: String?, startedAt: Double?, defaults: UserDefaults = .standard) {
        defaults.set("\(id ?? "")|\(startedAt.map { String($0) } ?? "")", forKey: checkedInSessionKey)
    }

    /// Whether the workout still offers the check-in button (on the workout
    /// screen and its Live Activity). It helps only before training starts:
    /// the first exercise retires it for the rest of that workout, so removing
    /// the exercise again doesn't bring it back.
    static func isOffered(forSession id: String?, startedAt: Double?, hasExercises: Bool,
                          defaults: UserDefaults = .standard) -> Bool {
        guard id != nil || startedAt != nil, workoutLink(defaults: defaults) != nil,
              !isDismissed(forSession: id, startedAt: startedAt, defaults: defaults) else { return false }
        if hasExercises {
            dismiss(forSession: id, startedAt: startedAt, defaults: defaults)
            return false
        }
        return true
    }

    /// The saved gym app link or Shortcut, whether or not the workout button shows.
    static func savedURL(defaults: UserDefaults = .standard) -> URL? {
        defaults.string(forKey: linkKey).flatMap(savedLink)
    }

    /// Opens the saved check-in from anywhere in the app (workout menu, Live
    /// Activity, Home Screen quick action). A successful check-in retires the
    /// workout button for the live workout; a failure shows the usual alert.
    @MainActor static func openSaved(for session: WorkoutSession?, from presenter: UIViewController?,
                                     completion: ((Bool) -> Void)? = nil) {
        guard let url = savedURL() else { completion?(false); return }
        Task { @MainActor in
            // From the Live Activity or a quick action this runs while SGym is
            // still coming to the front, when iOS won't hand a link to another app.
            await untilActive()
            let opened = await open(url)
            if opened, let session { dismiss(forSession: session.id, startedAt: session.startedAt) }
            if !opened, let presenter, presenter.view.window != nil, presenter.presentedViewController == nil {
                let alert = UIAlertController(title: AppLanguage.text(failureTitle),
                                              message: AppLanguage.text(failureMessage), preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: "OK", style: .default))
                presenter.present(alert, animated: true)
            }
            completion?(opened)
        }
    }

    // MARK: Home Screen quick action

    static let quickActionType = "FastGym.gymCheckIn"
    static let quickActionURL = URL(string: "fastgym://checkin")!

    /// Puts "Gym check-in" on the app icon's long-press menu while a link is saved.
    @MainActor static func updateQuickAction() {
        var items = UIApplication.shared.shortcutItems?.filter { $0.type != quickActionType } ?? []
        if savedURL() != nil {
            items.insert(UIApplicationShortcutItem(type: quickActionType, localizedTitle: AppLanguage.text(title),
                                                   localizedSubtitle: nil, icon: UIApplicationShortcutIcon(systemImageName: symbol)), at: 0)
        }
        UIApplication.shared.shortcutItems = items
    }

    static func savedLink(_ value: String) -> URL? {
        if let url = appLink(value) { return url }
        guard let url = URL(string: value, encodingInvalidCharacters: false), shortcutName(in: url) != nil else { return nil }
        return url
    }

    static func appLink(_ value: String) -> URL? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed, encodingInvalidCharacters: false), url.scheme?.lowercased() == "https",
              let host = url.host(), !host.isEmpty, url.user() == nil, url.password() == nil else { return nil }
        return url
    }

    static func shortcut(named name: String) -> URL? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        var components = URLComponents()
        components.scheme = "shortcuts"
        components.host = "run-shortcut"
        components.queryItems = [URLQueryItem(name: "name", value: trimmed)]
        components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return components.url
    }

    static func shortcutName(in url: URL) -> String? {
        guard url.scheme == "shortcuts", url.host() == "run-shortcut", url.path().isEmpty, url.user() == nil,
              url.password() == nil, url.port == nil, url.fragment() == nil,
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
              items.count == 1, items.first?.name == "name", let name = items.first?.value,
              !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return name
    }

    @MainActor private static func untilActive() async {
        guard UIApplication.shared.applicationState != .active else { return }
        for await _ in NotificationCenter.default.notifications(named: UIApplication.didBecomeActiveNotification) { break }
        // Let the launch transition finish before leaving again.
        try? await Task.sleep(for: .milliseconds(300))
    }

    @MainActor static func open(_ url: URL) async -> Bool {
        if url.scheme?.lowercased() == "https" {
            return await UIApplication.shared.open(url, options: [.universalLinksOnly: true])
        }
        return await UIApplication.shared.open(url)
    }
}

struct GymCheckInSettingsView: View {
    private enum Destination: Hashable {
        case appLink, shortcut
    }

    @AppStorage(GymCheckIn.visibleKey) private var isVisible = false
    @AppStorage(GymCheckIn.linkKey) private var savedLink = ""
    @State private var destination: Destination
    @State private var appLink: String
    @State private var shortcutName: String
    @State private var openFailed = false
    @State private var iconURLs: [String: URL] = [:]
    @FocusState private var isEditing: Bool

    init() {
        // The first Planet Fitness preset pointed at its referral page; its app opens from the bare link.
        if UserDefaults.standard.string(forKey: GymCheckIn.linkKey) == "https://planetfitness.app.link/refer" {
            UserDefaults.standard.set("https://planetfitness.app.link/", forKey: GymCheckIn.linkKey)
        }
        let url = UserDefaults.standard.string(forKey: GymCheckIn.linkKey).flatMap(GymCheckIn.savedLink)
        let name = url.flatMap(GymCheckIn.shortcutName)
        _destination = State(initialValue: name == nil ? .appLink : .shortcut)
        _appLink = State(initialValue: name == nil ? url?.absoluteString ?? "" : "")
        _shortcutName = State(initialValue: name ?? "")
    }

    private var editedLink: URL? {
        switch destination {
        case .appLink: GymCheckIn.appLink(appLink)
        case .shortcut: GymCheckIn.shortcut(named: shortcutName)
        }
    }

    var body: some View {
        Form {
            Section {
                Toggle(AppLanguage.text("Show during workouts"), isOn: $isVisible)
                    .disabled(GymCheckIn.savedLink(savedLink) == nil)
            } footer: {
                Text(AppLanguage.text(GymCheckIn.savedLink(savedLink) != nil
                    ? "Shows at the top of a new workout and on its Live Activity until you add the first exercise. Check-in also stays in the workout’s menu and when you touch and hold the app icon."
                    : "Save a link to show the check-in button on your active workout."))
            }

            Section {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8, alignment: .top), count: 4), spacing: 20) {
                    ForEach(GymCheckIn.presets, id: \.self) { preset in
                        GymPresetTile(preset: preset, iconURL: iconURLs[preset.bundleID], isSelected: GymCheckIn.preset(for: savedLink) == preset) {
                            destination = .appLink
                            appLink = preset.link
                            isEditing = false
                            UISelectionFeedbackGenerator().selectionChanged()
                        }
                    }
                }
                .padding(.vertical, 10)
            } header: {
                Text(AppLanguage.text("Your gym"))
            } footer: {
                Text(AppLanguage.text("Not listed? Paste your gym app’s link or use an iPhone Shortcut below."))
            }

            Section {
                Picker(AppLanguage.text("Open with"), selection: $destination) {
                    Text(AppLanguage.text("App link")).tag(Destination.appLink)
                    Text(AppLanguage.text("iPhone Shortcut")).tag(Destination.shortcut)
                }
                if destination == .appLink {
                    TextField(AppLanguage.text("Gym app link"), text: $appLink)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($isEditing)
                } else {
                    TextField(AppLanguage.text("Shortcut name"), text: $shortcutName)
                        .autocorrectionDisabled()
                        .focused($isEditing)
                }
                Button(AppLanguage.text("Test link")) {
                    guard let editedLink else { return }
                    isEditing = false
                    Task { openFailed = !(await GymCheckIn.open(editedLink)) }
                }
                .disabled(editedLink == nil)
            } footer: {
                Text(AppLanguage.text(destination == .appLink
                    ? "Paste an HTTPS link that opens your gym’s iPhone app. It saves as you go."
                    : "In Apple Shortcuts, create a shortcut with the Open App action, choose your gym app, then enter the shortcut’s name here."))
            }
        }
        .task { iconURLs = await GymCheckIn.iconURLs() }
        // The link saves as soon as it's valid, so the workout's Check in opens
        // the same link Test link just tried.
        .onChange(of: editedLink) { _, link in
            guard let link, link.absoluteString != savedLink else { return }
            GymCheckIn.saveLink(link)
        }
        .scrollContentBackground(.hidden)
        .background(Color(uiColor: Theme.pageBackground))
        .navigationTitle(AppLanguage.text(GymCheckIn.title))
        .navigationBarTitleDisplayMode(.inline)
        .alert(AppLanguage.text(GymCheckIn.failureTitle), isPresented: $openFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(AppLanguage.text(GymCheckIn.failureMessage))
        }
    }
}

/// A gym app's icon and name, like a Home Screen app, for picking a preset.
private struct GymPresetTile: View {
    let preset: GymCheckIn.Preset
    let iconURL: URL?
    let isSelected: Bool
    let action: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                icon
                    .frame(width: 60, height: 60)
                    .clipShape(RoundedRectangle(cornerRadius: 13.5, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 13.5, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
                    }
                    .padding(3)
                    .overlay {
                        RoundedRectangle(cornerRadius: 16.5, style: .continuous)
                            .strokeBorder(Color(uiColor: Theme.accent), lineWidth: isSelected ? 2.5 : 0)
                    }
                    .overlay(alignment: .topTrailing) {
                        if isSelected {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 20, weight: .semibold))
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(.white, Color(uiColor: Theme.accent))
                                .background(Circle().fill(Color(uiColor: .systemBackground)).padding(1))
                                .offset(x: 6, y: -6)
                        }
                    }
                Text(preset.name)
                    .font(.caption2.weight(isSelected ? .semibold : .regular))
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.center)
                    // One line keeps every row the same height; large text may wrap.
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                    .minimumScaleFactor(0.8)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(preset.name)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .animation(.easeOut(duration: 0.2), value: isSelected)
    }

    @ViewBuilder private var icon: some View {
        AsyncImage(url: iconURL) { phase in
            if let image = phase.image {
                image.resizable().scaledToFill()
            } else {
                ZStack {
                    Color(uiColor: .tertiarySystemFill)
                    Text(String(preset.name.prefix(1)))
                        .font(.title2.weight(.bold))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}
