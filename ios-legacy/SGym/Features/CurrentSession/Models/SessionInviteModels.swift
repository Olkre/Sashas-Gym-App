import Combine
import Foundation

struct SessionInvitePerson: Decodable, Identifiable {
    let userId: String
    let name: String
    let imageUrl: String?
    var id: String { userId }
    var initials: String { String(name.split(separator: " ").prefix(2).compactMap(\.first)) }
}

struct SessionInvitation: Decodable, Identifiable {
    let id: String
    let status: String
    let person: SessionInvitePerson
    let isIncoming: Bool
}

struct SessionInviteState: Decodable {
    let sessionId: String?
    let startedAt: Double?
    let me: SessionInvitePerson?
    let invitation: SessionInvitation?
    let ownExercises: [SavedSessionExercise]
    let friendExercises: [SavedSessionExercise]
    let friendSessionStatus: String?

    var friend: SessionInvitePerson? {
        invitation?.status == "accepted" ? invitation?.person : nil
    }

    func withoutInvitation() -> SessionInviteState {
        SessionInviteState(
            sessionId: sessionId,
            startedAt: startedAt,
            me: me,
            invitation: nil,
            ownExercises: ownExercises,
            friendExercises: [],
            friendSessionStatus: nil
        )
    }
}

private struct SessionInviteStateArgs: Encodable { let sessionId: String? }
private struct SendSessionInviteArgs: Encodable { let sessionId: String; let friendUserId: String }
private struct RemoveSessionInviteArgs: Encodable { let invitationId: String }

@MainActor
final class SessionInviteModel: ObservableObject {
    @Published private(set) var state: SessionInviteState?
    @Published private(set) var candidates: [SessionInvitePerson] = []
    @Published private(set) var isLoadingCandidates = false
    @Published private(set) var isWorking = false
    @Published private(set) var refreshError: String?
    @Published private(set) var actionError: String?
    private var refreshRequestID = UUID()
    private let client = ConvexClient(deploymentURL: ConvexConfiguration.deploymentURL)

    func refresh(sessionID: String?, authToken: String) async {
        let requestID = UUID()
        refreshRequestID = requestID
        do {
            let updated = try await client.query(path: "sessionInvites:state", args: SessionInviteStateArgs(sessionId: sessionID), authToken: authToken, as: SessionInviteState.self)
            try Task.checkCancellation()
            guard requestID == refreshRequestID else { return }
            state = updated
            refreshError = nil
        } catch is CancellationError {
        } catch {
            guard requestID == refreshRequestID, !Task.isCancelled else { return }
            // A dropped connection is not an unlink. Keep the last confirmed partner
            // until a successful refresh says the link is gone.
            refreshError = "Couldn’t refresh your session invitations. Check your connection and try again."
        }
    }

    func loadCandidates(authToken: String) async {
        isLoadingCandidates = true
        defer { isLoadingCandidates = false }
        do {
            candidates = try await client.query(path: "sessionInvites:candidates", args: ConvexEmptyArgs(), authToken: authToken, as: [SessionInvitePerson].self)
            actionError = nil
        } catch is CancellationError {
        } catch {
            actionError = "Couldn’t load friends. Please try again."
        }
    }

    func send(to person: SessionInvitePerson, authToken: String, prepareSession: () async throws -> String) async {
        await perform {
            let sessionID = try await prepareSession()
            _ = try await self.client.mutation(path: "sessionInvites:invite", args: SendSessionInviteArgs(sessionId: sessionID, friendUserId: person.userId), authToken: authToken, as: String.self)
            await self.refresh(sessionID: sessionID, authToken: authToken)
        }
    }

    func remove(_ invitation: SessionInvitation, sessionID: String?, authToken: String) async {
        await perform {
            _ = try await self.client.mutation(path: "sessionInvites:remove", args: RemoveSessionInviteArgs(invitationId: invitation.id), authToken: authToken, as: ConvexOKResponse.self)
            if self.state?.invitation?.id == invitation.id {
                self.state = self.state?.withoutInvitation()
            }
            await self.refresh(sessionID: sessionID, authToken: authToken)
        }
    }

    private func perform(_ action: () async throws -> Void) async {
        guard !isWorking else { return }
        isWorking = true
        actionError = nil
        defer { isWorking = false }
        do { try await action() }
        catch is CancellationError { }
        catch { actionError = error.localizedDescription }
    }
}
