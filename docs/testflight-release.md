# TestFlight delivery

Pushes are built by **Xcode Cloud** (product SGym). Two workflows open `SGym.xcodeproj` at the repo root and archive the `SGym` scheme: **Default** runs on `main` and sends builds to TestFlight Internal Testing; **public build** runs on `prod` and archives for App Store Connect distribution. That root project is a symlink to `ios/FastGym.xcodeproj` (the UIKit app that ships as SGym 3.0), and `ios` has a shared `SGym` scheme that matches `FastGym`. To build SGym 2.x (`ios-legacy/`) for an emergency fix, open `ios-legacy/SGym.xcodeproj` and archive locally; its version must stay above the last shipped build.

The `TestFlight` GitHub Actions workflow is a manual alternative (Actions → TestFlight → Run workflow). It archives the `FastGym` scheme with fastlane (`ios/fastlane/Fastfile`) and needs the secrets below, which are not set up yet.

## One-time App Store Connect setup

1. Use the existing SGym App Store Connect app with bundle ID `com.oleksandrkre.sashasgymconvex`. Its widget extension uses `com.oleksandrkre.sashasgymconvex.ExpoWidgetsTarget`, and both targets use app group `group.com.oleksandrkre.sashasgymconvex`. Do not create a new app record; this project is configured to ship as an update to it.
2. In App Store Connect, create an API key with **App Manager** access. Store its key ID, issuer ID, and the downloaded `.p8` file as these GitHub repository secrets:
   - `APP_STORE_CONNECT_KEY_ID`
   - `APP_STORE_CONNECT_ISSUER_ID`
   - `APP_STORE_CONNECT_API_KEY` — the base64-encoded contents of the `.p8` file, with no line breaks.
3. Export an **Apple Distribution** certificate as a password-protected `.p12` and download the matching App Store provisioning profile. Add these repository secrets:
   - `BUILD_CERTIFICATE_BASE64` — base64-encoded `.p12`
   - `P12_PASSWORD` — the `.p12` export password
   - `BUILD_PROVISION_PROFILE_BASE64` — base64-encoded app `.mobileprovision`
   - `WIDGET_PROVISION_PROFILE_BASE64` — base64-encoded widget `.mobileprovision`
   - `KEYCHAIN_PASSWORD` — a new random password used only for the temporary CI keychain
   The app and widget have different bundle IDs and therefore need separate App Store provisioning profiles.
4. In App Store Connect, open the TestFlight tab and create an **External Testing** group. Enable its public link and submit the first build to Beta App Review. Apple must approve that first external build before the public link can distribute it.

## Run a release

**Automatic:** push to `main`. Xcode Cloud archives the `SGym` scheme and assigns its own build number.

**Manual:** In GitHub: **Actions → TestFlight → Run workflow**. Optionally pass a marketing version and/or build number; leave either blank to use the automatic behavior above. Provided values apply only to the CI archive, so a new App Store Connect release train can be selected without modifying the project during the workflow.

## Local use

With Xcode selected, signing installed, and the three App Store Connect environment variables exported:

```sh
cd ios
bundle install
bundle exec fastlane ios beta
```

This project targets iOS 26, so the host must have an Xcode release containing the iOS 26 SDK. On `macos-15` runners the default Xcode is still 16.4, so the workflow selects the newest installed Xcode 26.x before archiving. The job fails early when that SDK is unavailable rather than producing an incompatible archive.
