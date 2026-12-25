import SwiftUI

struct SessionInviteSheet: View {
    @ObservedObject var model: SessionInviteModel
    let sessionID: String?
    let authToken: () async -> String?
    let prepareSession: (String) async throws -> String
    var beforeUnlink: () async throws -> Void = {}
    @Environment(\.dismiss) private var dismiss
    @State private var searchText = ""
    @State private var signInError: String?

    private var people: [SessionInvitePerson] {
        model.candidates.filter { searchText.isEmpty || $0.name.localizedCaseInsensitiveContains(searchText) }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("Invite someone who follows you back to link your exercises immediately. Record both people’s sets from one phone. Weights and reps stay separate.")
                        .foregroundStyle(.secondary)
                }
                if let error = signInError ?? model.actionError ?? model.refreshError {
                    Section { Text(error).foregroundStyle(.red) }
                }
                if let invitation = model.state?.invitation {
                    Section("Training together") {
                        personLabel(invitation.person)
                        Text("Use the switch at the top of an exercise to record your partner’s sets.")
                            .font(.footnote).foregroundStyle(.secondary)
                        if model.state?.friendSessionStatus == "completed" {
                            Text("They finished. Your session stays open until you end it.")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                        Button("Stop linking sessions", role: .destructive) { remove(invitation) }
                    }
                } else {
                    Section("People who follow you back") {
                        if model.isLoadingCandidates {
                            ProgressView("Loading friends…")
                        } else if people.isEmpty {
                            Text(searchText.isEmpty ? "Follow each other from Community to invite a friend here." : "No matching friends.")
                                .foregroundStyle(.secondary)
                        }
                        ForEach(people) { person in
                            Button {
                                perform { token in await model.send(to: person, authToken: token, prepareSession: { try await prepareSession(token) }) }
                            } label: {
                                HStack { personLabel(person); Spacer(); Text("Invite").font(.subheadline.weight(.semibold)) }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .disabled(model.isWorking)
            .overlay { if model.isWorking { ProgressView().padding().background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14)) } }
            .searchable(text: $searchText, prompt: "Find a friend")
            .navigationTitle("Invite someone")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .task { await reload() }
            .refreshable { await reload() }
        }
    }

    private func personLabel(_ person: SessionInvitePerson) -> some View {
        HStack(spacing: 12) {
            UserAvatarView(imageURLString: person.imageUrl, initials: person.initials, size: 40, showsShadow: false)
            Text(person.name).foregroundStyle(AppTheme.primaryText)
        }
    }

    private func perform(_ action: @escaping (String) async -> Void) {
        Task {
            guard let token = await authToken() else { signInError = "Sign in to invite a friend."; return }
            signInError = nil
            await action(token)
        }
    }

    private func remove(_ invitation: SessionInvitation) {
        perform { token in
            do { try await beforeUnlink() }
            catch { signInError = error.localizedDescription; return }
            await model.remove(invitation, sessionID: sessionID, authToken: token)
        }
    }

    private func reload() async {
        guard let token = await authToken() else { signInError = "Sign in to invite a friend."; return }
        signInError = nil
        await model.refresh(sessionID: sessionID, authToken: token)
        await model.loadCandidates(authToken: token)
    }
}
