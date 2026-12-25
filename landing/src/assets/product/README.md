# Native product captures

Captured on October 15, 2026 with `xcrun simctl io booted screenshot` and `recordVideo`, using the iPhone 18 Pro simulator running iOS 27.0. Screens are genuine native SwiftUI views; no interface elements were reconstructed in HTML or added to the images.

- `progress-native.webp`: SGym's production `ProgressChartView`, displayed by the existing `VisualHiccupsFixture.swift` app with `--chart-loading`. The sessions are synthetic demo data, identified in the website caption. `progress-detail.webp` is its unretouched crop at x=0, y=850, width=1206, height=1000.
- `coach-native.webp`: the real SGym app's saved built-in Coach UI demo. All displayed exercises and targets are demo data. `coach-detail.webp` crops the recommendations, muscle usage, and targets at x=36, y=400, width=1134, height=1380.
- `linked-settings.webp` and `linked-invite.webp`: session settings and the invitation sheet in the real SGym app. No invitation was sent. The capture account has no mutual followers.
- `invite-flow.mp4`: 7.5 seconds of the native invitation-opening flow, trimmed from the original simulator recording and encoded as H.264 at 804 pixels wide. It has no audio. The page uses manual playback and a crop; the video's fullscreen control shows the full capture.

The full screenshots are preserved for the progress and Coach lightboxes. WebP conversion uses quality 90; detail crops use quality 92. The marketing components use the existing page fonts and palette.


- `coach-float-*.webp`: unretouched detail crops from `coach-native.webp` for the floating AI chat showcase, showing a recommendation, muscle usage, weekly targets, and the composer. All training values are demo data.

- `../screens-apple-mockups.png`: current native SGym screens composited into Apple’s iPhone 17 Pro Max product bezel PNGs for the landing page hero and lightbox. The bezel artwork is used only inside this iOS app mockup; do not redistribute the frame artwork separately. Source: [Apple Design Resources](https://developer.apple.com/design/resources/).
- `../screens/{home,library,workout,progress}.png`: the four individual device mockups used for the staggered hero entrance. Each image is a complete app-screen mockup, not a standalone bezel asset.
