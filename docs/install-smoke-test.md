# Install smoke test

The `InstallSmokeTest` scheme builds a minimal counter app as an update to the
existing Sashas Gym Convex App Store record.

## Identity

- Bundle ID: `com.oleksandrkre.sashasgymconvex`
- Version: `2.0.3`
- Build: `35`
- Minimum OS: iOS 15.0
- Devices: iPhone
- Capabilities and entitlements: none
- Extensions: none

Because the bundle ID matches the production app, installing this build replaces
the existing Sashas Gym Convex binary on that device. Do not distribute this
build to customers. Use an internal TestFlight group with only the intended test
Apple Accounts.

## Upload through Xcode

1. Open `ios-legacy/SGym.xcodeproj`.
2. Select the `InstallSmokeTest` scheme and `Any iOS Device (arm64)`.
3. Choose Product > Archive.
4. In Organizer, choose Distribute App > TestFlight & App Store > Upload.
5. In App Store Connect, wait for build 35 to finish processing.
6. Add build 35 only to a small Internal Testing group.
7. Install it from TestFlight on a physical iPhone.

Xcode 27 beta builds are currently suitable for TestFlight testing, not a
production App Store release. For a production-path archive, use a currently
accepted stable Xcode version on CI.

## Interpreting the result

- If the smoke build installs from TestFlight, the original app binary and its
  features are not the cause of the App Store availability message.
- If TestFlight also says the app is unavailable, inspect the tester assignment,
  build status, public-link criteria, Apple Account storefront, and any existing
  development-signed copy on the phone.
- If installation works only after deleting the development build, the failure
  is the development-to-distribution replacement or version downgrade path.

Do not submit build 35 for production App Review or release it to the App Store.
