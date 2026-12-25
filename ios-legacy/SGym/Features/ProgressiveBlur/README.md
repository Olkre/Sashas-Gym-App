# Progressive Blur demo

Open Account settings → Labs → Progressive Blur, or use the SwiftUI preview in `ProgressiveBlurDemoPage.swift`.

Exercise cards are the default scrolling background: Recommended, Chest, Shoulders, Back, Arms, Legs, and Core sections provide sharp text, colorful dumbbell icons, and rounded card edges. The top-right background menu switches between this local fixture and four bundled photos. Cards and their grouped background adapt to light and dark appearances. Both renderers draw the same fixture; changing backgrounds resets the scroll position. A segmented control compares three approaches while retaining the same feed, scroll position, sliders, chips, and native search.

- **Native:** iOS manages the bottom scroll edge with `.scrollEdgeEffectStyle(.soft, for: .bottom)`. Custom shader passes are disabled, and the blur sliders and optimization switches are inactive; BG fade remains available.
- **Shader:** the original two-pass Gaussian shader runs on the composed scrolling feed. This is the comparison baseline.
- **Optimized:** the clean feed scrolls underneath a bounded, noninteractive copy used only for blur. **Bottom only** restricts that copy to the blur region plus a full sampling margin on all edges; turning it off renders the full viewport plus margins. **½ resolution** rasterizes the copy at half width and height before the shader, scales blur coordinates/radius accordingly, then upscales the result. Turning it off uses full resolution. The switches are independent and retain their values when switching modes.

Shader defaults are a 28-point sampling radius over the bottom 220 points of the viewport. The composed feed converts its local coordinates to viewport coordinates, so the effect stays at the screen edge. Card shapes are clipped before the feed is blurred, allowing their edges and the background gaps to soften together. Bottom padding lets the final photo scroll completely above the blur.

Three live sliders adjust height (60–420 points), strength (0–60 points), and easing (0.25–4). Easing applies a power curve to the smooth ramp: values below 1 spread blur earlier, while values above 1 concentrate it near the bottom. Strength 0 disables the blur. A separate **BG fade** slider (0–100%, default 25%) adds a screen-aligned gradient from clear to the current feed background color. It works in every mode and automatically switches between light and dark appearances. The gradient is composited above the blur and beneath the native chips/search, independently of blur strength.

The main session app’s exercise-type chips sit directly above a native bottom toolbar search field. The demo reuses `ExerciseTypeScopePicker` and its draggable glass selection with All, Dumbbell, Barbell, Machines, Cable, Smith, Calisthenics, Holds, Cardio, and Activity. Chip selection is local demo state; it does not filter the landscape photos. Both controls float above the blurred feed. Search filters exercise names and section headings, or photo titles and captions, with a native empty state for no matches. Scrolling dismisses the keyboard interactively.

Half resolution reduces the intermediate pixel count to one quarter and lowers the shader's tap count. The optimized renderer adds a second drawing of the feed and scroll-offset updates; it is an experimental comparison, not a measured performance guarantee. The offset includes the native content insets so the overlay stays aligned during scrolling and keyboard changes. Full sampling margins prevent a seam at the top of the bottom region. Native controls remain outside the shader.

For performance comparisons, profile the same scroll sequence on a physical iPhone with Instruments (Animation Hitches and Metal System Trace). Compare Shader with all four Optimized switch combinations and Native; include strength 0 and 60, search/keyboard, and both appearances. Simulator rendering verifies layout, not device GPU cost.

No network connection or additional dependencies are required.

Bundled photos from Unsplash:

- Coast: https://images.unsplash.com/photo-1518837695005-2083093ee35b
- Mountains: https://images.unsplash.com/photo-1464822759023-fed622ff2c3b
- Forest: https://images.unsplash.com/photo-1448375240586-882707db888b
- Desert: https://images.unsplash.com/photo-1509316785289-025f5b846b35

The real session catalog uses `SessionExerciseBottomBlur`: the selected 161-point / 31-point / 1.30 easing / 25% fade preset. It applies full-density shader passes inside live card rows, grids, and headings, avoiding a second live pager and recommendation tasks. Native horizontal scroll wrappers remain outside the shader so their cards render normally. This is distinct from the Labs half-resolution raster copy; only the Labs demo supports that experimental renderer. The native controls and session set editors remain outside the shader.
