import SwiftUI

struct OthersAreDoingTile: View {
    let exercise: RecentExerciseFromOther
    let card: AppCardItem
    let add: () -> Void

    var body: some View {
        Button {
            add()
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .center, spacing: 6) {
                    overlappingAvatars

                    Spacer(minLength: 0)

                    Text(exercise.relativeStartedAtText)
                        .font(.system(size: 11.5, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }

                Text(card.title)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(AppTheme.primaryText)
                    .lineLimit(3)
                    .minimumScaleFactor(0.72)
                    .multilineTextAlignment(.leading)
            }
            .padding(10)
            .frame(width: 124, height: 86, alignment: .topLeading)
            .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 15))
            .contentShape(RoundedRectangle(cornerRadius: 15))
        }
        .buttonStyle(AppStoreButtonStyle())
        .accessibilityLabel("Add \(card.title)")
    }

    private var overlappingAvatars: some View {
        HStack(spacing: -7) {
            ForEach(Array(exercise.activeUsers.prefix(4).enumerated()), id: \.element.id) { index, user in
                userAvatar(user)
                    .zIndex(Double(4 - index))
            }
        }
        .frame(height: 24, alignment: .leading)
    }

    @ViewBuilder
    private func userAvatar(_ user: RecentExerciseUser) -> some View {
        if let imageUrl = user.imageUrl, let url = URL(string: imageUrl) {
            AsyncImage(url: url) { phase in
                switch phase {
                case .success(let image):
                    image
                        .resizable()
                        .scaledToFill()
                default:
                    avatarFallback(user)
                }
            }
            .frame(width: 24, height: 24)
            .clipShape(Circle())
            .overlay {
                Circle()
                    .stroke(AppTheme.surface, lineWidth: 2)
            }
        } else {
            avatarFallback(user)
        }
    }

    private func avatarFallback(_ user: RecentExerciseUser) -> some View {
        Circle()
            .fill(card.iconColors.background)
            .overlay {
                Text(user.displayInitial)
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .foregroundStyle(card.iconColors.foreground)
            }
            .frame(width: 24, height: 24)
            .overlay {
                Circle()
                    .stroke(AppTheme.surface, lineWidth: 2)
            }
    }
}
