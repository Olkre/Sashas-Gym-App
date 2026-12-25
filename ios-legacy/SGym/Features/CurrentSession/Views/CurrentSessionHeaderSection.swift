import SwiftUI

struct CurrentSessionHeaderSection: View {
    let title: String
    let headerDetails: [SessionHeaderDetail]
    let showsHeaderOverviewCard: Bool
    var showsTitle = true
    var sessionImageURL: String? = nil
    var isUploadingSessionImage = false
    var onAddSessionPhoto: (() -> Void)? = nil
    var onRemoveSessionPhoto: (() -> Void)? = nil
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage(ActivityColorSettings.higherKey) private var higherActivityHex = ActivityColorSettings.defaultHigherHex

    private var selectedKeyColor: Color {
        ActivityColorSettings.color(hex: higherActivityHex)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if showsTitle {
                Text(title)
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .tracking(-0.45)
                    .foregroundStyle(AppTheme.primaryText)
                    .padding(.top, 4)
            }

            if !headerDetails.isEmpty {
                if showsHeaderOverviewCard {
                    sessionOverviewCard
                } else {
                    HStack(alignment: .top, spacing: 10) {
                        ForEach(headerDetails) { detail in
                            CompactSessionHeaderDetail(detail: detail)
                        }
                    }
                }
            }

            if onAddSessionPhoto != nil || sessionImageURL != nil {
                sessionPhotoSection
            }
        }
    }

    private var sessionPhotoSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let sessionImageURL, let url = URL(string: sessionImageURL) {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .scaledToFill()
                    case .failure:
                        photoPlaceholder(systemImage: "exclamationmark.triangle")
                    case .empty:
                        ProgressView()
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    @unknown default:
                        photoPlaceholder(systemImage: "photo")
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 220)
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))

                HStack(spacing: 12) {
                    if let onAddSessionPhoto {
                        Button("Replace photo", action: onAddSessionPhoto)
                            .font(.system(size: 15, weight: .semibold, design: .rounded))
                            .disabled(isUploadingSessionImage)
                    }
                    if let onRemoveSessionPhoto {
                        Button("Remove", role: .destructive, action: onRemoveSessionPhoto)
                            .font(.system(size: 15, weight: .semibold, design: .rounded))
                            .disabled(isUploadingSessionImage)
                    }
                    if isUploadingSessionImage {
                        ProgressView()
                    }
                    Spacer(minLength: 0)
                }
            } else if let onAddSessionPhoto {
                Button(action: onAddSessionPhoto) {
                    HStack(spacing: 12) {
                        Image(systemName: "camera.fill")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(selectedKeyColor)
                            .frame(width: 40, height: 40)
                            .modifier(LiquidGlassCircleStyle(colorScheme: colorScheme, tint: selectedKeyColor))

                        VStack(alignment: .leading, spacing: 2) {
                            Text(isUploadingSessionImage ? "Uploading photo…" : "Add session photo")
                                .font(.system(size: 16, weight: .semibold, design: .rounded))
                                .foregroundStyle(AppTheme.primaryText)
                            Text("Compressed before upload")
                                .font(.system(size: 13, weight: .medium, design: .rounded))
                                .foregroundStyle(AppTheme.secondaryText)
                        }

                        Spacer(minLength: 0)

                        if isUploadingSessionImage {
                            ProgressView()
                        } else {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(AppTheme.secondaryText)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                    .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(isUploadingSessionImage)
            }
        }
    }

    private func photoPlaceholder(systemImage: String) -> some View {
        ZStack {
            AppTheme.surface
            Image(systemName: systemImage)
                .font(.system(size: 28, weight: .medium))
                .foregroundStyle(AppTheme.secondaryText)
        }
    }

    private var sessionOverviewCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(headerDetails.enumerated()), id: \.element.id) { index, detail in
                HStack(alignment: .center, spacing: 14) {
                    if let systemImage = detail.systemImage {
                        Image(systemName: systemImage)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(selectedKeyColor)
                            .frame(width: 40, height: 40)
                            .modifier(LiquidGlassCircleStyle(colorScheme: colorScheme, tint: selectedKeyColor))
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text(detail.value)
                            .font(.system(size: 18, weight: .bold, design: .rounded))
                            .foregroundStyle(AppTheme.primaryText)
                            .fixedSize(horizontal: false, vertical: true)

                        if let secondaryValue = detail.secondaryValue {
                            Text(secondaryValue)
                                .font(.system(size: 14, weight: .medium, design: .rounded))
                                .foregroundStyle(AppTheme.secondaryText)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 16)

                if index < headerDetails.count - 1 {
                    Divider()
                        .overlay(AppTheme.secondaryText.opacity(0.14))
                }
            }
        }
        .padding(.horizontal, 18)
        .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
}

private struct CompactSessionHeaderDetail: View {
    let detail: SessionHeaderDetail

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(detail.label)
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .textCase(.uppercase)
                .foregroundStyle(AppTheme.secondaryText)

            Text(detail.value)
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .foregroundStyle(AppTheme.primaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

struct EmptySessionStateView: View {
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage(ActivityColorSettings.higherKey) private var higherActivityHex = ActivityColorSettings.defaultHigherHex

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            exerciseIcon

            VStack(alignment: .leading, spacing: 4) {
                Text("No exercises yet")
                    .font(.headline.weight(.semibold))
                    .foregroundStyle(AppTheme.primaryText)

                Text("Add exercises below to build this workout.")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(AppTheme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 16)
        .overlay {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(AppTheme.primaryText.opacity(0.14), lineWidth: 1)
        }
    }

    private var exerciseIcon: some View {
        Image(systemName: "dumbbell.fill")
            .font(.system(size: 22, weight: .semibold))
            .foregroundStyle(exerciseIconTint)
            .frame(width: 56, height: 56)
            .modifier(LiquidGlassCircleStyle(colorScheme: colorScheme, tint: exerciseIconTint))
    }

    private var exerciseIconTint: Color {
        ActivityColorSettings.isDefaultColor(higherActivityHex)
            ? AppTheme.accent
            : ActivityColorSettings.bodyMapColor(at: 0.82, from: higherActivityHex)
    }
}

private struct LiquidGlassCircleStyle: ViewModifier {
    let colorScheme: ColorScheme
    var tint: Color = AppTheme.accent

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.glassEffect(
                .regular.tint(tint.opacity(0.18)).interactive(),
                in: Circle()
            )
        } else {
            content
                .background(.ultraThinMaterial, in: Circle())
                .overlay {
                    Circle()
                        .fill(tint.opacity(colorScheme == .dark ? 0.15 : 0.1))
                }
                .overlay {
                    Circle()
                        .stroke(.white.opacity(colorScheme == .dark ? 0.18 : 0.52), lineWidth: 0.8)
                }
        }
    }
}
