# Splitsy Instagram

Posts and stories built from real app screens. Captions, alt text, schedule and Instagram settings are in `captions.md`.

```
capture.sh        Simulator screenshots of the DEBUG launch screens (mock data, marketing mode)  -> screens/
screens-device/   Real iPhone screenshots, used as taken
photos/           Real stout photos, brand print removed
tools/retouch/    device-screens.sh: copies the screenshots in and cleans the pint photo (OpenCV)
render.sh         HTML slides -> PNG with headless Chrome                                       -> export/
src/styles.css    Shared tokens (from docs/DESIGN.md), fonts, phone frame, layouts
src/posts/<post>/<n>.html   One file per slide (1080 × 1350)
src/stories/<story>.html    One file per story (1080 × 1920)
src/data/         bars.js (bar coordinates only, from the live map), countries-50m.js (Natural Earth)
src/vendor/       d3 7.9.0 and topojson-client 3.1.0, for the map slide
tools/symbols.swift   Renders the SF Symbols used on slides -> assets/symbols/
assets/icon.png   The app icon (from AppIconSource.png via prepare-app-icon.swift)
```

## Tweak a slide

Edit the HTML (text, sizes, which screen), then re-render just that post:

```sh
marketing/instagram/render.sh 05-crew
```

Fonts are the Mac's own New York and SF Pro, loaded from `/System/Library/Fonts`, so render on a Mac with Google Chrome installed.

## New screenshots

Build the app for the booted Simulator, then:

```sh
marketing/instagram/capture.sh <DerivedData>/Build/Products/Debug-iphonesimulator/GSPOT.app            # all screens
marketing/instagram/capture.sh <…>/GSPOT.app leaderboard map                                           # a few
```

The script passes `-GSPOTMarketing YES`, a DEBUG-only flag (`Features/Debug/MarketingMode.swift`). It swaps the mock user to "Daan Visser", gives the four mock pubs made-up names, and makes the mock prize "Loser picks the next bar". Release builds ignore it. Never capture screens from a signed-in live account.

## Real photos and phone screenshots

`screens-device/` holds Wouter's iPhone screenshots exactly as taken. The originals live in `prototype-screenshots/` and, for the maps, filters and favourites retaken on 15 Nov 2026, `new-screenshots/`, both at the repo root and not in git.
`tools/retouch/device-screens.sh` copies them in, and makes the one edited image, `photos/pint-1.jpg`: the pint photo with the glass print removed, used on the hero post and the poll story.

```sh
python3 -m venv marketing/instagram/.venv && marketing/instagram/.venv/bin/pip install opencv-python-headless numpy   # once, for the photo
marketing/instagram/tools/retouch/device-screens.sh
```

`clean_pint.py` needs rectangles and foam-line points measured per photo, so a new photo needs its own numbers.
Before using a new screenshot, check it for faces, real people's names and crew prize text.
