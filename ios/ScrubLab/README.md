# Scrub Lab

Scrub Lab is a playground for drag-to-adjust input. Open it in Fast Gym under **Profile → Advanced settings → Labs → Scrub Lab**, or run the standalone app. Both use the same demo code. The lab uses sample workout data and saves its tuning locally.

The **Fast Gym today** preset matches the live set scrubber. Hold a number for 0.3 seconds to open its ruler. Move up one 46 pt lane for 2.5 lb or 1 kg, or down for larger steps. The digits roll during a quiet nudge and update directly while the ruler is open.

Open `ScrubLab.xcodeproj`, pick the `ScrubLab` scheme, and run it on a simulator or your phone (iOS 26+). Haptics only work on a real device.

## What you can change

- **Design (1–5)**, from cleanest to most detailed:
  1. Pill only: no popup; the pill grows and shows the current step under it.
  2. Value bubble: a glass bubble with just the number.
  3. Bubble + steps: adds − and + labels for the current step.
  4. Bubble + ruler: the number over a ruler. The ruler follows the iPhone's Camera Control zoom: dense ticks fading at both ends, one tick per step at a fixed spacing laid out from the current value, the current value's tick in the accent colour, and a wake, where each tick it leaves lights up tall and fades back over about half a second. Changing the step (moving down a lane) zooms around the current tick, which stays put: the old ticks squeeze in or spread out and fade while the new ones settle into the usual spacing. Turn on **Legacy ruler** for Fast Gym's labelled ruler. Design 5 uses the same toggle.
  5. Detailed panel: number, ruler, every step size, and a speed meter.
- **Sensitivity**, how finger movement becomes steps:
  - Fixed: one step size, fixed travel.
  - Height picks step: the row starts at 5 lb or 2.5 kg. Move above it for the finer step or below it for bigger steps.
  - Speed picks step: faster drags mean bigger steps.
  - Height or speed: whichever gives the bigger step.
  - Speed shortens travel: the finest step always, but a fast drag needs less travel per step.
  - Height slows down: the finest step always; moving the finger away slows it to ½, ¼ and ⅒ speed.
- **Height lanes**: for the height models, the step sizes show at their heights while you drag. Five styles, cleanest first: Tag, Dots, Rail, Labels, Sheet. Tune first lane height, lane growth (below 1 gives the fine steps more room) and slack before dropping back a step.
- **Display**: hide the − and + step labels; show "–" in the pill while the popup has the number; steady width, so 135 → 137.5 doesn't shift anything; quiet nudges, so a quick one- or two-step flick rolls the digits without opening the popup; and the popup number animation (Instant, Roll, Slide, Blur, Fade).
- **Hold at the edge**: holding the finger near the left screen edge keeps subtracting, the right edge keeps adding, faster the closer and longer you hold. The popup glows on that side.
- **States bar** above the row: Live, hold any lane, or Cycle through them, plus a button that steps through the lane styles. Handy for comparing designs without dragging.
- The legacy ruler zooms smoothly when the step changes: ticks ease to the new spacing, fading ones shrink away and new ones grow in.
- **Steps**: the finest step is 2.5 lb (1 kg). The row and lower lanes use 5, 10, 25 and 45 lb (2.5, 5, 10 and 20 kg). The lab can hide the finest step or mirror the lower lanes above the row. Reps always go one at a time.
- **Demo mode** (Demo button, top right): looks like a plain app screen for showing the scrub. The title becomes Bench Press, the states bar, readout and controls go away, and an Estimated 1RM chart of the last eight weekly sessions sits right above the set row, with today's set as the last point. The set starts at 7 @ 255 lb (115 kg), an estimated 315 lb max just above the last session. The row drops its chevron, and the remove button resets the weight and reps (in the lab too). Scrubbing the weight or reps moves that point and the headline number live; the popup rises over the chart's lower edge. The sliders icon brings the controls back; the mode is remembered.
- **Tuning** sliders for the chosen model (travel per step, band height, speed thresholds, smoothing, hold time, acceleration), plus haptics and the rubber band at the ends.
- **Presets** that pair a design with a model: Fast Gym today, Height lanes, Calm, Flick, Precise, Everything.

Settings are saved between launches. The line under the set row shows the live step, travel per step, finger speed and height band, so you can see why a drag behaved the way it did.

## Files

- `ScrubEngine.swift`: units, step grids, landmarks and the sensitivity models (no UI).
- `ScrubDesigns.swift`: the five designs and the ruler.
- `LabSettings.swift`: settings storage, presets and haptics.
- `LabView.swift`: the shared page, the set row, the drag gesture and the controls.
- `ScrubLabApp.swift`: the standalone app entry point.
- `DemoChart.swift`: demo mode's progress chart.
