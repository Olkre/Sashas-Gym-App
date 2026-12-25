import SwiftUI

struct SessionParticipantSwitch: View {
    let me: SessionInvitePerson?
    let friend: SessionInvitePerson
    @Binding var showsFriend: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var selection

    var body: some View {
        HStack(spacing: 4) {
            participantButton(person: me, title: "Me", isFriend: false)
            participantButton(person: friend, title: friend.name, isFriend: true)
        }
        .padding(4)
        .background(AppTheme.dashboardBackground, in: Capsule())
        .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 1), value: showsFriend)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Session participant")
    }

    private func participantButton(person: SessionInvitePerson?, title: String, isFriend: Bool) -> some View {
        Button {
            guard showsFriend != isFriend else { return }
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
            WorkoutHaptics.selection()
            showsFriend = isFriend
        } label: {
            HStack(spacing: 8) {
                UserAvatarView(imageURLString: person?.imageUrl, initials: person?.initials ?? "Me", size: 30, showsShadow: false)
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .foregroundStyle(AppTheme.primaryText)
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .padding(.horizontal, 8)
            .background {
                if showsFriend == isFriend {
                    Capsule()
                        .fill(AppTheme.surface)
                        .matchedGeometryEffect(id: "participant", in: selection)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isFriend ? "Record \(friend.name)’s sets" : "Record my sets")
        .accessibilityAddTraits(showsFriend == isFriend ? .isSelected : [])
    }
}

/// Both participants use the current user's editor margins and legacy surface.
struct SessionSetEditorStyle: ViewModifier {
    @AppStorage("SashasGym.useLegacySetControls") private var useLegacySetControls = false
    let isTimedActivity: Bool

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 2)
            .padding(.vertical, isTimedActivity ? 0 : 2)
            .background {
                if !isTimedActivity && useLegacySetControls {
                    RoundedRectangle(cornerRadius: 16)
                        .fill(AppTheme.dashboardBackground)
                }
            }
            .padding(.bottom, 6)
    }
}

struct PartnerSetEditorView: View {
    @ObservedObject var editor: PartnerSetEditor
    let timedMode: TimedActivitySetRow.Mode?
    var startBreakTimer: () -> Void = {}
    @State private var showsToast = false
    @State private var toast = Toast.editModeRequired

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            CardRowDesignPreview(card: editor.card, sessionStore: editor.rowsStore, timedMode: timedMode,
                persistStorage: { _, storage in editor.save(storage) }, startBreakTimer: startBreakTimer,
                isSessionActive: editor.canEdit, showPRToast: $showsToast, prToast: $toast)
                .id(editor.remoteRevision)
                .modifier(SessionSetEditorStyle(isTimedActivity: timedMode != nil))
            if let error = editor.saveError {
                Text(error).font(.footnote).foregroundStyle(.red)
                Button("Retry saving") { editor.retry() }.font(.subheadline.weight(.semibold))
            }
        }
        .dynamicIslandToast(isPresented: $showsToast, value: toast, autoDismissAfter: 4)
        .onAppear { editor.isVisible = true }
        .onDisappear { editor.isVisible = false }
        .task { editor.retry() }
    }
}
