# SGym Mockup Studio

A standalone local Three.js tool for presenting screen recordings inside a rounded 3D phone. It has full-phone and close-up compositions, drag rotation, zoom, lighting, background color, depth of field, subtle camera motion, and image/video export. It does not connect to Convex or deploy with the web app.

## Start

```sh
cd tools/mockup-studio
npm install
npm run dev
```

Open http://127.0.0.1:5178. The supplied recording is available locally as `public/recording.mp4`; recordings and renders are ignored by Git. A fresh checkout needs a recording placed at that path. Alternatively, use **Replace recording** to select a local video. The studio copies that file into the local, Git-ignored `.mockup-recordings/` folder. The selected recording returns after reload and automatically updates the selected named preset. Use **Use default recording** to switch back. Replacement videos are center-cropped to the phone screen without stretching.

The default recording is `ios_demo1.mp4` (1206 × 2622, approximately 22 seconds, 44.26 fps). To prepare another HEVC recording without changing its frame rate:

```sh
ffmpeg -i input.MP4 -c:v libx264 -preset fast -crf 19 -pix_fmt yuv420p -an -movflags +faststart public/recording.mp4
```

## Rotation and camera controls

The Blender-style transform panel exposes Euler X, Y, and Z rotation in degrees. Click a number to type, or drag horizontally across a field to scrub it. Hold Shift for one-tenth speed, or Ctrl to snap rotation to 15-degree steps. Front, Right, and Top align the phone to standard views; Reset clears all three angles. Manual rotation stops automatic motion so entered angles stay fixed.

A 3D cube and colored axis handles sit at the top-right of the viewport. Drag the cube to rotate, or click a visible face to align the view. Click X, Y, or Z on the gizmo or rotation panel to constrain viewport/gizmo dragging to that Euler axis; the other angles stay fixed. Click the selected axis again, click the lock status, or press Escape to return to free rotation. X/Y/Z keyboard shortcuts toggle the same locks when a text field is not being edited. The gizmo is excluded from image and video exports.

Camera view exposes Pan X, Pan Y, distance, and focal length in millimeters. Changing focal length automatically scales camera distance in proportion to preserve the phone’s apparent size (a dolly zoom). Distance remains independently editable. If the distance limit is reached, the focal length stops at the corresponding value. Drag the viewport to rotate, Shift-drag to pan, and scroll to change distance. Camera Reset restores the framing of the selected composition; the composition buttons restore all rotation and camera fields.

Named presets are stored in `.mockup-presets.json` beside the studio files through the local Vite server, so browsers on this computer can share them. The JSON is local and ignored by Git. Keep the server running to save, load, and delete presets. Each named preset captures your composition, camera distance and focal length, focus offset/transition/blur, depth-of-field toggle, full lighting rig, background, frame aspect ratio, motion, axis lock, export quality, and legacy rendering. Changes automatically update the selected preset after a short pause, including recording changes. Selecting another preset loads it and completes pending writes to the previous preset first. **Update** saves immediately. **Load** restores the saved settings. The selected preset is remembered after a reload.

Visual settings automatically save in this browser’s local storage and return after a reload, including the composition, rotation, camera, lens, lighting, frame, motion, and axis lock. **Reset all settings** restores and saves the full default composition. The selected recording is saved; playback position is not saved. CLI renders use their explicit configuration rather than browser settings.

Control ranges support pan ±1,000, distance 0.2–1,000, focal length 1–2,000 mm, focus offset ±1,000, focus transition 0.1–1,000, blur strength 0–10, and studio light 0–50. Rotation angles have no fixed limit. Focus and lighting readouts use one decimal place and 0.1 increments, and are editable without dragging a wide slider. Hold Shift while dragging focus, transition, blur, or master light sliders for fine dragging (0.1 per 10 pixels); Shift can be pressed or released during a drag without jumping the value. The camera’s far clipping plane adapts to distance.

## Export

By default, browser video exports bake the lit phone/background once, then render only the recording on its fixed perspective display. A cached visibility mask preserves rounded corners and bezel occlusion. Optimized exports freeze the camera and keep the screen sharp, while retaining the baked mockup’s depth of field. Turn on **Legacy rendering** for camera motion and full depth of field across the changing screen. The toggle saves with your settings and presets. Both modes render one frame for each frame of the recording, at that recording’s frame rate. A frame that takes longer to draw delays the export instead of being skipped. CLI exports use the same optimized mode by default; pass `--legacy true` for full scene rendering.

**Export quality** selects Standard (1350 pixels tall, H.264 CRF 18), High (2160 pixels tall, CRF 16), or Ultra (3240 pixels tall, CRF 14). High is the default. Higher settings increase render cost and file size; they cannot restore detail missing from the source recording. Quality saves with your settings and presets. **Save PNG** uses the same selected resolution. **Export video** starts at the beginning and renders every source frame at the recording’s frame rate; **Stop & save** finishes the frames rendered so far. The browser sends those frames to the local Vite server, which uses `ffmpeg` to produce standard avc1 H.264 MP4 with yuv420p, that same frame rate, and fast-start metadata for QuickTime compatibility. Every rendered frame is kept. `ffmpeg` must be on PATH for browser exports as well as CLI exports. Encoding stays on your computer; the server removes temporary files after sending the finished video. Keep the tab visible while rendering. Video exports are silent. Output dimensions depend on the selected aspect ratio, with even pixel dimensions for encoding.

For reproducible H.264 MP4 exports, use the local renderer. It requires Google Chrome and `ffmpeg` on PATH. It seeks the video for each frame, renders the scene with Three.js, then encodes the frames. It uses `public/recording.mp4`, rather than a browser-selected replacement or unsaved UI settings.

```sh
# Six-second full-phone clip at 1080 × 1350, at the recording’s frame rate
npm run render -- --duration 6

# Reference-style close-up from a later part of the recording
npm run render -- --preset closeup --start 20 --duration 8 --blur .4 --focus -.4 --output renders/closeup.mp4

# Entire recording; larger renders can take several minutes
npm run render -- --duration 111 --output renders/full.mp4

# Story format
npm run render -- --width 1080 --height 1920 --duration 8
```

The renderer defaults to an eight-second clip and clamps duration to the source video. Frames are written to a temporary directory and removed after encoding. Outputs go to `renders/`.

## Lighting

Seven lighting setups are available: Soft studio, Dramatic side light, Warm sunset, Cool editorial, Neon cyan / magenta, Rim silhouette, and Overhead softbox. Each uses real rectangular area lights for broad reflections on the matte metal frame. Customize each key, fill, and rim light’s enabled state, color, intensity, azimuth, elevation, softbox size, and distance. Rig rotation turns all three sources around the phone. Reflections controls the room environment strength; Ambient fill controls diffuse fill; Master light multiplies the entire rig. Presets keep your framing and background. Editing a source marks the setup Custom. Reset lights returns the rig to Soft studio; Reset all settings also resets the master intensity. All lighting fields save locally and apply to image/video exports.

For CLI exports, choose a setup with `npm run render -- --lighting neon --duration 6`. Supported names: `studio`, `dramatic`, `warm`, `cool`, `neon`, `rim`, `overhead`.

## Focus controls

Focus offset adjusts the focus plane relative to the camera's distance from the phone. Negative values focus nearer to the camera; positive values focus farther away. Blur strength adjusts the bokeh radius of pmndrs `postprocessing`'s multi-pass DepthOfFieldEffect. It separates foreground/background circles of confusion and renders the effect at full resolution. Focus transition sets how gradually blur increases away from the focus distance; a larger value keeps more of the phone sharp. Use **Pick focus on phone**, then click the part of the phone you want in focus. This sets focus from a raycast hit on the device surface. Turn off depth of field for maximum screen readability.

The phone uses **Apple iPhone 15 Pro Max Black** by [Polyman](https://sketchfab.com/Polyman_3D), distributed under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). Its embedded metadata records the original author, source and license. The compressed GLB is sourced from the [JavaScript Mastery iPhone project](https://github.com/adrianhajdin/iphone/blob/main/public/models/scene.glb).

The studio preserves the detailed device geometry, camera hardware, antenna bands and buttons. Changes include a matte black frame finish, normalization of scale/orientation, and a replacement display surface carrying the recording. A continuous display replaces the model's fixed island cutout because the recording already contains the Dynamic Island and its animations. The scene uses multisampled rendering and neutral color output to keep edges smooth and screen colors accurate. Depth of field uses full-resolution real-time bokeh postprocessing; it is not an offline lens/path-tracing simulation.

When publishing exports, include the model credit with the work, such as in its video description. [Full attribution](public/models/ATTRIBUTION.txt) is bundled with the model and copied alongside CLI exports. Decoder license files are in `public/draco/`.

```sh
npm run build
```
