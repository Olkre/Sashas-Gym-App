import SwiftUI

struct AIUsageView: View {
    let authToken: String?
    let refreshAuthToken: () async -> String?

    @State private var usage: AIWeeklyUsage?
    @State private var errorMessage: String?

    private let client = ConvexClient(deploymentURL: ConvexConfiguration.deploymentURL)

    var body: some View {
        Group {
            if let usage {
                usageContent(usage)
            } else if let errorMessage {
                ContentUnavailableView("Couldn’t load usage", systemImage: "chart.bar.xaxis", description: Text(errorMessage))
            } else {
                ProgressView("Loading AI usage…")
            }
        }
        .navigationTitle("AI usage")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private func usageContent(_ usage: AIWeeklyUsage) -> some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Weekly usage")
                        .font(.headline)
                    Text("Week of \(usage.week.formatted(.dateTime.month(.wide).day()))")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)

                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Used")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(usage.usedTokens.formatted())
                                .font(.title2.weight(.semibold).monospacedDigit())
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 3) {
                            Text("Left")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(usage.remainingTokens.formatted())
                                .font(.title3.weight(.semibold).monospacedDigit())
                        }
                    }

                    ProgressView(value: min(Double(usage.usedTokens) / Double(usage.weeklyLimit), 1))
                        .tint(usage.usedTokens >= usage.weeklyLimit ? .orange : .accentColor)
                }
                .padding(.vertical, 6)
            } header: {
                Text("SGym Coach")
            } footer: {
                Text("Usage resets every Monday at 00:00 UTC.")
            }

            Section("Token breakdown") {
                LabeledContent("Input", value: usage.inputTokens.formatted())
                LabeledContent("Output", value: usage.outputTokens.formatted())
                LabeledContent("Model calls", value: usage.requestCount.formatted())
            }
        }
    }

    private func load() async {
        guard let token = await refreshAuthToken() ?? authToken else {
            errorMessage = "Sign in again to view AI usage."
            return
        }
        do {
            usage = try await client.query(
                path: "aiUsage:myWeeklyUsage",
                args: ConvexEmptyArgs(),
                authToken: token,
                as: AIWeeklyUsage.self
            )
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private struct AIWeeklyUsage: Decodable {
    let periodStart: Double
    let inputTokens: Int
    let outputTokens: Int
    let usedTokens: Int
    let requestCount: Int
    let weeklyLimit: Int
    let remainingTokens: Int

    var week: Date { Date(timeIntervalSince1970: periodStart / 1_000) }
}

struct LinkedSignInOptionsView: View {
    let authToken: String?
    let linkOAuth: (OAuthProvider) async -> Void
    @State private var options: LinkedSignInOptions?
    @State private var errorMessage: String?
    @State private var linkingProvider: OAuthProvider?

    private let client = ConvexClient(deploymentURL: ConvexConfiguration.deploymentURL)

    var body: some View {
        Group {
            if let options {
                List {
                    Section("Linked account") {
                        LabeledContent("Email", value: options.linkedEmail ?? options.userEmail ?? "Unavailable")
                        LabeledContent("Currently linked", value: options.providerNames)
                    }
                    Section("Sign-in options") {
                        providerRow("Email / Password", linked: options.supportsPasswordSignIn, detail: options.passwordEmail)
                        oauthRow("Apple", provider: .apple, linked: options.supportsAppleSignIn)
                        oauthRow("Google", provider: .google, linked: options.supportsGoogleSignIn)
                    }
                }
            } else if let errorMessage {
                ContentUnavailableView("Couldn’t load sign-in options", systemImage: "exclamationmark.triangle", description: Text(errorMessage))
            } else {
                ProgressView("Loading sign-in options…")
            }
        }
        .navigationTitle("Sign-in options")
        .task { await load() }
    }

    private func providerRow(_ name: String, linked: Bool, detail: String?) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(name)
                if let detail { Text(detail).font(.footnote).foregroundStyle(.secondary) }
            }
            Spacer()
            Text(linked ? "Linked" : "Not linked")
                .foregroundStyle(linked ? .green : .secondary)
        }
    }

    private func oauthRow(_ name: String, provider: OAuthProvider, linked: Bool) -> some View {
        HStack {
            Text(name)
            Spacer()
            if linked {
                Text("Linked").foregroundStyle(.green)
            } else if linkingProvider == provider {
                ProgressView()
            } else {
                Button("Link") {
                    Task {
                        linkingProvider = provider
                        await linkOAuth(provider)
                        linkingProvider = nil
                        await load()
                    }
                }
                .buttonStyle(.bordered)
                .disabled(linkingProvider != nil)
            }
        }
    }

    private func load() async {
        guard let authToken else { errorMessage = "Sign in again to manage this account."; return }
        do {
            options = try await client.query(path: "users:getLinkedSignInOptions", args: ConvexEmptyArgs(), authToken: authToken, as: LinkedSignInOptions?.self)
        } catch { errorMessage = error.localizedDescription }
    }
}

struct BlockedPeopleView: View {
    let authToken: String?
    @State private var people: [BlockedPerson] = []
    @State private var errorMessage: String?
    @State private var isLoading = true
    @State private var personPendingUnblock: BlockedPerson?

    private let client = ConvexClient(deploymentURL: ConvexConfiguration.deploymentURL)

    var body: some View {
        Group {
            if isLoading {
                ProgressView("Loading blocked people…")
            } else if let errorMessage {
                ContentUnavailableView("Couldn’t load blocked people", systemImage: "exclamationmark.triangle", description: Text(errorMessage))
            } else if people.isEmpty {
                ContentUnavailableView("No blocked people", systemImage: "person.crop.circle.badge.checkmark", description: Text("People you block will appear here."))
            } else {
                List {
                    ForEach(people, id: \.userId) { person in
                        HStack(spacing: 12) {
                            UserAvatarView(imageURLString: person.imageUrl, initials: person.initials, size: 42)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(person.name)
                                Text("Blocked \(person.blockedDate.formatted(date: .abbreviated, time: .omitted))")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Unblock") { personPendingUnblock = person }
                                .buttonStyle(.bordered)
                        }
                    }
                }
            }
        }
        .navigationTitle("Blocked people")
        .task { await load() }
        .confirmationDialog("Unblock \(personPendingUnblock?.name ?? "person")?", isPresented: unblockConfirmationBinding, titleVisibility: .visible) {
            Button("Unblock") {
                if let personPendingUnblock { Task { await unblock(personPendingUnblock) } }
            }
        } message: {
            Text("You may see each other in community activity again.")
        }
    }

    private var unblockConfirmationBinding: Binding<Bool> {
        Binding(get: { personPendingUnblock != nil }, set: { if !$0 { personPendingUnblock = nil } })
    }

    private func load() async {
        guard let authToken else { errorMessage = "Sign in again to manage blocked people."; isLoading = false; return }
        do {
            people = try await client.query(path: "users:listBlockedUsers", args: ConvexEmptyArgs(), authToken: authToken, as: [BlockedPerson].self)
        } catch { errorMessage = error.localizedDescription }
        isLoading = false
    }

    private func unblock(_ person: BlockedPerson) async {
        guard let authToken else { return }
        do {
            try await client.mutation(path: "users:unblockUser", args: ConvexUserIDArgs(userId: person.id), authToken: authToken)
            people.removeAll { $0.id == person.id }
        } catch { errorMessage = error.localizedDescription }
        personPendingUnblock = nil
    }
}

private struct LinkedSignInOptions: Decodable {
    let userEmail: String?
    let passwordEmail: String?
    let linkedEmail: String?
    let authProviders: [String]
    let supportsPasswordSignIn: Bool
    let supportsAppleSignIn: Bool
    let supportsGoogleSignIn: Bool

    var providerNames: String {
        authProviders.isEmpty ? "None yet" : authProviders.map { $0.uppercased() }.joined(separator: ", ")
    }
}

private struct BlockedPerson: Decodable, Identifiable {
    let userId: String
    let name: String
    let email: String?
    let imageUrl: String?
    let blockedAt: Double
    var id: String { userId }
    var blockedDate: Date { Date(timeIntervalSince1970: blockedAt / 1_000) }
    var initials: String {
        let letters = name.split(whereSeparator: { $0.isWhitespace }).prefix(2).compactMap(\.first)
        return String(letters).uppercased()
    }
}
