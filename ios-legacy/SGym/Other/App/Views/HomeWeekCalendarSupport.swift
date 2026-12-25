import SwiftUI

struct CalendarHeaderButtonStyle: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content
                .glassEffect(.regular.tint(colorScheme == .dark ? .black.opacity(0.48) : .white.opacity(0.2)).interactive(), in: Circle())
        } else {
            content
                .background(.ultraThinMaterial, in: Circle())
                .overlay {
                    Circle()
                        .fill(colorScheme == .dark ? .black.opacity(0.38) : .white.opacity(0.28))
                }
                .overlay {
                    Circle()
                        .stroke(.white.opacity(colorScheme == .dark ? 0.15 : 0.42), lineWidth: 0.8)
                }
        }
    }
}

struct LiquidGlassPillButtonStyle: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content
                .glassEffect(
                    .regular.tint(colorScheme == .dark ? .black.opacity(0.42) : .white.opacity(0.24)).interactive(),
                    in: Capsule()
                )
        } else {
            content
                .background(.ultraThinMaterial, in: Capsule())
                .overlay {
                    Capsule()
                        .stroke(.white.opacity(colorScheme == .dark ? 0.14 : 0.38), lineWidth: 0.8)
                }
        }
    }
}

/// Transparent capsule glass used by profile "Following" and similar secondary actions.
struct TransparentLiquidGlassCapsuleStyle: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content.glassEffect(
                .regular.tint(AppTheme.dashboardBackground.opacity(colorScheme == .dark ? 0.72 : 0.56)).interactive(),
                in: Capsule()
            )
        } else {
            content
                .background(.ultraThinMaterial, in: Capsule())
                .overlay {
                    Capsule().fill(AppTheme.dashboardBackground.opacity(colorScheme == .dark ? 0.76 : 0.58))
                }
                .overlay {
                    Capsule().stroke(.white.opacity(colorScheme == .dark ? 0.14 : 0.38), lineWidth: 0.8)
                }
        }
    }
}

struct PassiveLiquidGlassCircleStyle: ViewModifier {
    let colorScheme: ColorScheme
    var tint: Color = AppTheme.accent

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.glassEffect(
                .regular.tint(tint.opacity(colorScheme == .dark ? 0.15 : 0.10)),
                in: Circle()
            )
        } else {
            content
                .background(.ultraThinMaterial, in: Circle())
                .overlay {
                    Circle()
                        .fill(tint.opacity(colorScheme == .dark ? 0.15 : 0.10))
                }
                .overlay {
                    Circle()
                        .stroke(.white.opacity(colorScheme == .dark ? 0.18 : 0.52), lineWidth: 0.8)
                }
        }
    }
}

struct CalendarSkeletonRows: View {
    var body: some View {
        VStack(spacing: 14) {
            HStack {
                Capsule().fill(AppTheme.skeletonFill).frame(width: 132, height: 18)
                Spacer()
                Circle().fill(AppTheme.skeletonFillSubtle).frame(width: 32, height: 32)
                Circle().fill(AppTheme.skeletonFillSubtle).frame(width: 32, height: 32)
            }

            HStack(spacing: 10) {
                ForEach(0..<7, id: \.self) { index in
                    Circle()
                        .fill(index.isMultiple(of: 3) ? .blue.opacity(0.12) : AppTheme.skeletonFillSubtle)
                        .frame(width: 38, height: 38)
                        .frame(maxWidth: .infinity)
                }
            }
        }
        .padding(16)
    }
}

extension Calendar {
    func startOfWeek(containing date: Date) -> Date {
        let startOfDay = startOfDay(for: date)
        let weekday = component(.weekday, from: startOfDay)
        return self.date(byAdding: .day, value: -(weekday - firstWeekday), to: startOfDay) ?? startOfDay
    }
}
