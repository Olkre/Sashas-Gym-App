# Training icons

Six transparent SVGs traced from the first two rows of `reference.png`: flame,
deadlift, checkered flag, calendar, bed, and bolt. The three circular badge
variants are omitted; the app supplies its own themed badge backgrounds.

The glyphs use a 256 × 256 view box, matching optical padding, and even-odd
fills so the flame, flag, calendar and bed cutouts remain transparent.

Android uses matching `ic_training_*.xml` VectorDrawables in
`android/core/designsystem/src/main/res/drawable/`. Home highlights use the
flame, deadlift and flag. The Home calendar uses the calendar, bed and bolt,
with runtime tints for selected days and light/dark appearance.

To regenerate both formats from the retained reference, install Pillow,
numpy and opencv-python, then run from the repository root:

```sh
python3 scripts/trace-training-icons.py
```

SVGs and Android resources are generated together from the same paths; edit
the tracing script or reference and regenerate both formats to keep them in sync.
