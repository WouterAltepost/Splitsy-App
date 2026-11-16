# Splitsy App Store screenshots

Six iPhone 6.9" screenshots (1320 × 2868) in the Instagram look, uploaded with `ios/scripts/asc.ts screenshots`.

```
src/*.html        One slide each; store.css imports ../instagram/src/styles.css
screens/          scan-8300/8301.png: Wouter's scan screenshots with the brand print removed (tools/clean_screen.py);
                  groupDetail, leaderboard, profileInsights: Simulator, marketing mode (16 Nov 2026)
render.sh         HTML -> export/*.png with headless Chrome
```

No brand name, harp or G artwork may appear in store material (CLAUDE.md). The scan screenshots show a branded
glass, so `tools/clean_screen.py` finds the pint photo inside each screenshot and carries over the print removal
already made for Instagram (`../instagram/photos/pint-1.jpg` from `prototype-screenshots/stout-1.jpg`):

```sh
P=marketing/instagram/.venv/bin/python
$P marketing/appstore/tools/clean_screen.py prototype-screenshots/stout-1.jpg marketing/instagram/photos/pint-1.jpg \
  prototype-screenshots/IMG_8301.PNG marketing/appstore/screens/scan-8301.png
```

Upload: `cp marketing/appstore/export/*.png build/appstore/screenshots/` (clear it first), then
`deno run -A ios/scripts/asc.ts screenshots`. Headlines stay about the quality of a split (guideline 1.4.3):
never "every split counts" or anything that rewards more scans.
