# SGym App Store header and search videos

Renders the looping product page header (3840 x 1646) and search results video (3:2) from simulator recordings, with the iPhone model from `../mockup-studio`. Copy, timing and framing live in `timeline.js`.

Apple's limits: https://developer.apple.com/help/app-store-connect/reference/app-information/creative-assets-specifications

    node render.mjs header                        # full loop into out/
    node render.mjs search --scale 2880:1920
    node render.mjs header --stills 0,1.6,4.4     # PNG checks

Install the dependencies with `npm install --prefix ../mockup-studio` from this directory. Rendering requires Google Chrome and FFmpeg. Side screens come from `../appstore-screenshots/captures`.

The original simulator recordings are local inputs. Either copy an existing `seq/` directory here or prepare these clips on a demo account and export them at 60 fps. Keep the full 1206 × 2622 simulator frame so the crops in `timeline.js` line up.

| Clip | Directory | Frames used |
| --- | --- | ---: |
| Log a set | `seq/log/` | 90 |
| Adjust a set by sliding | `seq/sl/` | 207 |
| Personal record | `seq/pr2/` | 255 |
| Weekly body map | `seq/map/` | 112 |

Trim the clips to the start of each corresponding shot. Run this from `tools/appstore-video` for each clip, substituting its directory name and recording path.

    mkdir -p seq/log
    ffmpeg -i /path/to/trimmed-log.mov -vf fps=60 -q:v 2 -start_number 1 seq/log/%04d.jpg

The `seq/` and `out/` directories are ignored by Git.

Phone model: Apple iPhone 15 Pro Max Black by Polyman (Sketchfab), CC BY 4.0. Credit it where the videos are published.
