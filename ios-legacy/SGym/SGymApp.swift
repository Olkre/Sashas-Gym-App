//
//  SGymApp.swift
//  SGym
//
//  Created by Balaji Venkatesh on 07/04/26.
//

import SwiftUI

@main
struct SGymApp: App {
    init() {
        SentryMonitoring.start()
        PostHogConfiguration.start()
    }

    var body: some Scene {
        WindowGroup {
            AuthenticatedAppView()
                .launchSplash()
                .background(WorkoutInteractionObserver().allowsHitTesting(false))
                .onOpenURL { url in
                    UniversalLinkCenter.shared.receive(url)
                }
                .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { activity in
                    guard let url = activity.webpageURL else { return }
                    UniversalLinkCenter.shared.receive(url)
                }
        }
    }
}
