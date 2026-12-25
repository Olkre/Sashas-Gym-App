import SwiftUI
import UIKit

/// Labs flag: Ask Coach in settings lets the server try a Jev lookup before the model.
enum JevSettingsLookup {
    static let preferenceKey = "FastGym.jevSettingsLookup"
    static var enabled: Bool { UserDefaults.standard.bool(forKey: preferenceKey) }
}

/// Account tools use the same authenticated endpoints as SGym.
struct ProfileAdvancedSettings: View {
    enum Destination: CaseIterable {
        case aiUsage, mcp, signIn, blocked, environment, exercisePages, scrub, timer, components

        static var available: [Self] { allCases.filter { $0 != .aiUsage || AISettings.enabled } }

        var title: String { ProfileSettingRow.advancedDestination(self).title }

        var symbol: String {
            switch self {
            case .aiUsage: "chart.bar.fill"
            case .mcp: "link.badge.plus"
            case .signIn: "link"
            case .blocked: "person.crop.circle.badge.xmark"
            case .environment: "externaldrive"
            case .exercisePages: "rectangle.on.rectangle"
            case .scrub: "slider.horizontal.3"
            case .timer: "timer"
            case .components: "square.grid.2x2"
            }
        }

        @ViewBuilder func page(store: GymStore) -> some View {
            switch self {
            case .aiUsage: ProfileAIUsage(store: store)
            case .mcp: ProfileMCPConnections(store: store)
            case .signIn: ProfileSignInOptions(store: store)
            case .blocked: ProfileBlockedPeople(store: store)
            case .environment, .exercisePages: ProfileAdvancedSettings(store: store, focusedOn: self)
            case .scrub: LabView()
            case .timer: TimerRulerDemoPage()
            case .components: FastWorkoutLabs()
            }
        }
    }

    let store: GymStore
    var focusedOn: Destination? = nil
    @AppStorage(ExercisePresentationStyle.preferenceKey) private var exercisePresentation = ExercisePresentationStyle.sheet.rawValue
    @AppStorage(JevSettingsLookup.preferenceKey) private var jevSettingsLookup = false
    @State private var pendingEnvironment: Account.Environment?
    @State private var switching = false
    @State private var switchError: String?


    var body: some View {
        Form {
            if focusedOn == nil {
                Section("Account access") {
                    ForEach(Destination.available.filter { [.aiUsage, .mcp, .signIn, .blocked].contains($0) }, id: \.self) { destination in
                        NavigationLink { destination.page(store: store) } label: {
                            Label(AppLanguage.text(destination.title), systemImage: destination.symbol)
                        }
                    }
                }
            }
            if focusedOn == nil || focusedOn == .environment {
                Section("Data environment") {
                    LabeledContent("Current environment", value: Account.environment.title)
                    ForEach(Account.Environment.allCases, id: \.rawValue) { environment in
                        Button("Switch to \(environment.title)") { pendingEnvironment = environment }
                            .disabled(switching || environment == Account.environment)
                    }
                    if let switchError { Text(switchError).foregroundStyle(.red) }
                }
            }
            if focusedOn == nil || focusedOn == .exercisePages {
                Section("Exercise pages") {
                    Picker(AppLanguage.text(Destination.exercisePages.title), selection: $exercisePresentation) {
                        ForEach(ExercisePresentationStyle.allCases, id: \.rawValue) { style in Text(style.title).tag(style.rawValue) }
                    }
                }
            }
            if focusedOn == nil {
                Section("Labs") {
                    ForEach([Destination.scrub, .timer, .components], id: \.self) { destination in
                        NavigationLink(AppLanguage.text(destination.title)) { destination.page(store: store) }
                    }
                    Toggle(isOn: $jevSettingsLookup) {
                        Text("Jev settings lookup")
                        Text("Ask Coach in settings tries Jev first and asks the model only when Jev isn't sure.")
                    }
                }
                Section("Data & Privacy") {
                    Text("Account details, profile image, and workout records are stored to synchronize your account across devices. Profile and workout information may be visible where community features allow it. You can permanently delete your account from Profile.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color(uiColor: Theme.pageBackground))
        .confirmationDialog("Switch data environment?", isPresented: Binding(get: { pendingEnvironment != nil }, set: { if !$0 { pendingEnvironment = nil } }), titleVisibility: .visible) {
            if let environment = pendingEnvironment {
                Button("Sign out and switch to \(environment.title)", role: .destructive) {
                    Task { await switchEnvironment(environment) }
                }
            }
        } message: { Text("This signs you out. Test and production accounts and workouts are separate. Pending workout changes stay on this device in their original environment.") }
        .navigationTitle(AppLanguage.text(focusedOn?.title ?? "Advanced"))
        .navigationBarTitleDisplayMode(.inline)
    }
    @MainActor private func switchEnvironment(_ environment: Account.Environment) async {
        guard store.canSwitchAccount else { switchError = "Wait for the current save to finish before switching."; return }
        switching = true
        defer { switching = false; pendingEnvironment = nil }
        await store.signOut()
        Account.environment = environment
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let window = scenes.flatMap(\.windows).first(where: \.isKeyWindow) else { return }
        window.rootViewController = AuthViewController.makeRoot()
    }

}

private struct ProfileUsage: Decodable {
    let periodStart: Double
    let inputTokens, outputTokens, usedTokens, requestCount, weeklyLimit, remainingTokens: Int
}

private struct ProfileAIUsage: View {
    let store: GymStore
    @State private var usage: ProfileUsage?
    @State private var error: String?
    var body: some View {
        Group {
            if let usage {
                List {
                    Section("SGym Coach") {
                        Text(String(format: AppLanguage.text("Week of %@"), locale: AppLanguage.locale, Date(timeIntervalSince1970: usage.periodStart / 1000).formatted(.dateTime.year().month(.abbreviated).day().locale(AppLanguage.locale)))).foregroundStyle(.secondary)
                        LabeledContent("Used", value: usage.usedTokens.formatted())
                        LabeledContent("Left", value: usage.remainingTokens.formatted())
                        ProgressView(value: usage.weeklyLimit > 0 ? min(Double(usage.usedTokens) / Double(usage.weeklyLimit), 1) : 0)
                        Text("Usage resets every Monday at 00:00 UTC.").font(.footnote).foregroundStyle(.secondary)
                    }
                    Section("Token breakdown") {
                        LabeledContent("Input", value: usage.inputTokens.formatted())
                        LabeledContent("Output", value: usage.outputTokens.formatted())
                        LabeledContent("Model calls", value: usage.requestCount.formatted())
                    }
                }
            } else if let error { ContentUnavailableView("Couldn't load usage", systemImage: "chart.bar.xaxis", description: Text(error)) }
            else { ProgressView("Loading AI usage…") }
        }
        .scrollContentBackground(.hidden)
        .background(Color(uiColor: Theme.pageBackground))
        .navigationTitle("AI usage")
        .task {
            do { usage = try await store.featureQuery("aiUsage:myWeeklyUsage") }
            catch { self.error = error.localizedDescription }
        }
    }
}

private struct ProfileLinkedOptions: Decodable {
    let userEmail: String?
    let passwordEmail: String?
    let linkedEmail: String?
    let supportsPasswordSignIn: Bool
    let supportsAppleSignIn: Bool
    let supportsGoogleSignIn: Bool
}
private struct ProfileSignInOptions: View {
    let store: GymStore
    @State private var linking = false
    @State private var options: ProfileLinkedOptions?
    @State private var error: String?
    var body: some View {
        Group {
            if let options {
                List {
                    Section("Linked account") { LabeledContent("Email", value: options.linkedEmail ?? options.userEmail ?? "Unavailable") }
                    Section("Sign-in options") {
                        provider("Email / Password", options.supportsPasswordSignIn)
                        provider("Apple", options.supportsAppleSignIn)
                        provider("Google", options.supportsGoogleSignIn)
                    }
                    Section { Button("Link Apple or Google") { linking = true } }
                }
            } else if let error { ContentUnavailableView("Couldn't load sign-in options", systemImage: "link", description: Text(error)) }
            else { ProgressView("Loading sign-in options…") }
        }
        .scrollContentBackground(.hidden)
        .background(Color(uiColor: Theme.pageBackground))
        .sheet(isPresented: $linking, onDismiss: { Task { await loadOptions() } }) { LinkedProviderSheet(store: store) }
        .navigationTitle("Sign-in options")
        .task { await loadOptions() }
    }
    private func loadOptions() async {
        do {
            let result: ProfileLinkedOptions? = try await store.featureQuery("users:getLinkedSignInOptions")
            if let result { options = result; error = nil } else { error = "Sign in again to manage this account." }
        } catch { self.error = error.localizedDescription }
    }
    private func provider(_ title: String, _ linked: Bool) -> some View {
        LabeledContent(title) { Text(linked ? "Linked" : "Not linked").foregroundStyle(linked ? .green : .secondary) }
    }
}

private struct ProfileBlockedPerson: Decodable, Identifiable {
    let userId: String
    let name: String
    let blockedAt: Double
    var id: String { userId }
}
private struct ProfileBlockedPeople: View {
    let store: GymStore
    @State private var people: [ProfileBlockedPerson] = []
    @State private var loading = true
    @State private var error: String?
    @State private var selected: ProfileBlockedPerson?
    @State private var updating = false
    var body: some View {
        Group {
            if loading { ProgressView("Loading blocked people…") }
            else if people.isEmpty && error == nil { ContentUnavailableView("No blocked people", systemImage: "person.crop.circle.badge.checkmark", description: Text("People you block will appear here.")) }
            else {
                List {
                    if let error { Text(error).foregroundStyle(.secondary) }
                    ForEach(people) { person in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(person.name)
                                Text("Blocked \(Date(timeIntervalSince1970: person.blockedAt / 1000).formatted(date: .abbreviated, time: .omitted))").font(.footnote).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Unblock") { selected = person }.disabled(updating)
                        }
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color(uiColor: Theme.pageBackground))
        .navigationTitle("Blocked people")
        .task { await load() }
        .confirmationDialog("Unblock \(selected?.name ?? "person")?", isPresented: Binding(get: { selected != nil }, set: { if !$0 { selected = nil } }), titleVisibility: .visible) {
            Button("Unblock") { if let person = selected { Task { await unblock(person) } } }
        } message: { Text("You may see each other in community activity again.") }
    }
    private func load() async {
        do { people = try await store.featureQuery("users:listBlockedUsers") }
        catch { self.error = error.localizedDescription }
        loading = false
    }
    private func unblock(_ person: ProfileBlockedPerson) async {
        updating = true
        defer { updating = false; selected = nil }
        do {
            let _: Ack = try await store.featureMutation("users:unblockUser", args: ["userId": person.userId])
            people.removeAll { $0.id == person.id }
            error = nil
        } catch { self.error = error.localizedDescription }
    }
}

private struct ProfileMCPToken: Decodable, Identifiable {
    let id: String
    let label: String
    let expiresAt: Double
    enum CodingKeys: String, CodingKey { case id = "_id", label, expiresAt }
}
private struct ProfileCreatedToken: Decodable { let token: String }
private struct ProfileMCPConnections: View {
    let store: GymStore
    @State private var tokens: [ProfileMCPToken] = []
    @State private var newToken: String?
    @State private var loading = false
    @State private var error: String?
    @State private var pendingRevoke: ProfileMCPToken?
    @State private var usage = MCPUsage.LoadState.unavailable
    var body: some View {
        Form {
            MCPUsageSection(state: usage)
            Section {
                Text("Create a personal access token to connect Sasha's Gym to an MCP client.").font(.footnote).foregroundStyle(.secondary)
                Button("Create MCP access token") { Task { await create() } }.disabled(loading)
            }
            if let newToken {
                Section("Copy this token now") {
                    Text(newToken).font(.footnote.monospaced()).textSelection(.enabled)
                    Button("Copy token") { UIPasteboard.general.string = newToken }
                    Text("The token won't be shown again after leaving this screen. Treat it like a password.").font(.footnote).foregroundStyle(.orange)
                }
            }
            Section("Active tokens") {
                if tokens.isEmpty { Text(loading ? "Loading…" : "No active MCP tokens").foregroundStyle(.secondary) }
                ForEach(tokens) { token in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(token.label)
                            Text("Expires \(Date(timeIntervalSince1970: token.expiresAt / 1000).formatted(date: .abbreviated, time: .omitted))").font(.footnote).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Revoke", role: .destructive) { pendingRevoke = token }.disabled(loading)
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color(uiColor: Theme.pageBackground))
        .navigationTitle("MCP connections")
        .task { await load() }
        .task { usage = await MCPUsage.load(from: store) }
        .refreshable { usage = await MCPUsage.load(from: store) }
        .alert("MCP connection error", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) { Button("OK", role: .cancel) {} } message: { Text(error ?? "") }
        .confirmationDialog("Revoke this token?", isPresented: Binding(get: { pendingRevoke != nil }, set: { if !$0 { pendingRevoke = nil } }), titleVisibility: .visible) {
            Button("Revoke", role: .destructive) { if let token = pendingRevoke { Task { await revoke(token) } } }
        } message: { Text("Clients using this token will lose access.") }
    }
    private func load() async {
        loading = true
        defer { loading = false }
        do { tokens = try await store.featureQuery("mcp:listAccessTokens") }
        catch { self.error = error.localizedDescription }
    }
    private func create() async {
        loading = true
        defer { loading = false }
        do {
            let created: ProfileCreatedToken = try await store.featureMutation("mcp:createAccessToken", args: [:])
            newToken = created.token
            tokens = try await store.featureQuery("mcp:listAccessTokens")
        } catch { self.error = error.localizedDescription }
    }
    private func revoke(_ token: ProfileMCPToken) async {
        loading = true
        defer { loading = false; pendingRevoke = nil }
        do {
            let _: Ack = try await store.featureMutation("mcp:revokeAccessToken", args: ["tokenId": token.id])
            tokens.removeAll { $0.id == token.id }
        } catch { self.error = error.localizedDescription }
    }
}

struct LinkedProviderSheet: UIViewControllerRepresentable {
    let store: GymStore
    func makeUIViewController(context: Context) -> AuthViewController { AuthViewController(linking: store) }
    func updateUIViewController(_ controller: AuthViewController, context: Context) {}
}
