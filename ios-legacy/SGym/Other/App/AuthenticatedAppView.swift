import SwiftUI
import UIKit

struct AuthenticatedAppView: View {
    @AppStorage(ConvexConfiguration.dataEnvironmentKey)
    private var dataEnvironment = ConvexConfiguration.defaultEnvironment.rawValue

    var body: some View {
        AuthenticatedAppContent { environment in
            dataEnvironment = environment.rawValue
        }
        // A Convex client captures its deployment at initialization. Recreate
        // the authenticated tree after an environment change so every client
        // is built for the selected backend.
        .id(dataEnvironment)
        .modifier(SessionExerciseIconColorProvider())
    }
}

private struct AuthenticatedAppContent: View {
    @StateObject private var authViewModel = AuthViewModel()
    let setDataEnvironment: (DataEnvironment) -> Void

    var body: some View {
        Group {
            if let user = authViewModel.user {
                AuthenticatedHomeView(
                    user: user,
                    authToken: authViewModel.authToken,
                    isRestoringSession: authViewModel.isInitializing,
                    refreshAuthToken: authViewModel.refreshAuthSession,
                    refreshCurrentUser: authViewModel.refreshCurrentUser,
                    linkOAuth: authViewModel.signInWithOAuth,
                    logout: authViewModel.logout,
                    changeDataEnvironment: { environment in
                        authViewModel.switchDataEnvironment()
                        setDataEnvironment(environment)
                    }
                )
                .id(user.id)
            } else if authViewModel.isInitializing {
                AppInitializationLoader()
            } else {
                LoginView(
                    viewModel: authViewModel,
                    setDataEnvironment: { environment in
                        authViewModel.switchDataEnvironment()
                        setDataEnvironment(environment)
                    }
                )
            }
        }
        .modifier(ExerciseIconGenerationHost(
            authToken: authViewModel.authToken,
            ownerID: authViewModel.user?.id,
            refreshAuthToken: authViewModel.refreshAuthSession
        ))
        .animation(.easeInOut(duration: 0.2), value: authViewModel.isInitializing)
    }
}

private struct AppInitializationLoader: View {
    var body: some View {
        ZStack {
            AppTheme.dashboardBackground
                .ignoresSafeArea()

            VStack(spacing: AppTheme.Spacing.screen) {
                appIcon

                ProgressView()
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Initializing app")
    }

    @ViewBuilder
    private var appIcon: some View {
        if let image = Self.primaryAppIcon {
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .frame(width: 88, height: 88)
                .clipShape(RoundedRectangle(cornerRadius: 19, style: .continuous))
        } else {
            Image(systemName: "dumbbell.fill")
                .font(.system(size: 38, weight: .bold))
                .foregroundStyle(AppTheme.accent)
                .frame(width: 88, height: 88)
        }
    }

    private static var primaryAppIcon: UIImage? {
        let iconDictionaries = ["CFBundleIcons", "CFBundleIcons~ipad"]

        for key in iconDictionaries {
            guard let icons = Bundle.main.infoDictionary?[key] as? [String: Any],
                  let primary = icons["CFBundlePrimaryIcon"] as? [String: Any],
                  let files = primary["CFBundleIconFiles"] as? [String] else {
                continue
            }

            for filename in files.reversed() {
                if let image = UIImage(named: filename) {
                    return image
                }
            }
        }

        return nil
    }
}

#Preview {
    AuthenticatedAppView()
}
