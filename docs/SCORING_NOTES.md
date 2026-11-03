# Scoring notes: judging accuracy and tuning

How to check whether the measurements are good, and which knob to turn when they're not. Every tunable value lives in `supabase/functions/score-scan/config.ts`. After a change, redeploy:

```
supabase functions deploy score-scan --project-ref behrghxycoekezovzdjx
```

## 1. Collect photos and look at the overlay

**Skip the cooldown while testing.** Exempt your test accounts from the 20-minute cooldown and the nightly limit (find the ids under Authentication → Users in the dashboard):

```
supabase secrets set RATE_LIMIT_EXEMPT_USER_IDS=<user-id>,<user-id> --project-ref behrghxycoekezovzdjx
```

Remove it before TestFlight: `supabase secrets unset RATE_LIMIT_EXEMPT_USER_IDS --project-ref behrghxycoekezovzdjx`.

1. Collect 15 to 20 real pint photos. Mix them up: different bars, light levels and angles, at least 3 or 4 without a G, and at least one that isn't a stout.
2. In the Simulator, drag the photos into the Photos app (or run `xcrun simctl addmedia booted *.jpg`).
3. Open the scanner and tap **Pick from library** (bottom left, DEBUG builds only), then **Use photo**.
4. Open each scan from **Profile → Your splits** and switch on **Show measurements**. This draws every line the model reported and shows the raw JSON.

For each photo, write down:

| Check | Good | Off |
|---|---|---|
| `line` (cream) | on the dark/cream boundary, at the middle of the glass | on the top of the head, or on the rim |
| `G top` / `G bottom` | hugging the letter G itself | around the whole logo, or the harp |
| `rim` / `base` | top edge of the glass / bottom of the liquid | the glass foot, a coaster, or the table |
| `target` (gold) | the middle of the G | follows automatically from G top and bottom |
| Result | matches what you see by eye, roughly within half a G | clearly wrong direction, or way off |

A simple tally works fine: "line within ~2 mm on 14 of 18, G box too big on 3".

## 2. What to change

| You see | Change | Effect |
|---|---|---|
| Lines are right, but scores feel too harsh | Raise `ZERO_AT` (1.5; was 0.75), for example to 2.0 | Bigger misses still get points |
| Too many 100s for splits that clearly aren't perfect | Lower `PERFECT_TOL` (0.06), for example to 0.04 | Tighter perfect window |
| Perfect splits score 97 or 98 | Raise `PERFECT_TOL` slightly | More forgiving at the top |
| Good photos rejected as `low_confidence` | Lower `MIN_CONFIDENCE` (0.5) to 0.4 | Fewer rejections, more noisy scores |
| Bad photos (blurry, dark) still get scored | Raise `MIN_CONFIDENCE` | More rejections |
| The target should sit a bit higher or lower in the G | `TARGET_WITHIN_G` (0.5): lower is higher up | Moves every branded target |
| No-G scores feel off compared to branded ones | Calibrate (section 3) | Places the virtual G where real G's sit |

The score falls linearly: 100 up to `PERFECT_TOL` G-heights away, then down to 0 at `ZERO_AT`. With the current values, 0.18 of a G off scores 91, a line right at the edge of the G (0.5 off) scores 69, and a full G off scores 34.

**If the lines themselves are off** (not the scores), constants won't fix that. Try these in order:
1. Higher effort: `supabase secrets set SCORING_EFFORT=high --project-ref behrghxycoekezovzdjx`. Slower, often more precise.
2. Another model: `SCORING_MODEL=claude-opus-5-5`. More expensive, usually better at locating things in images.
3. The SPEC 5.4 fallback: crop the glass first, then measure on the crop. That's a code change; ask Claude Code.

Secrets take effect right away; you don't need to redeploy.

## 3. Calibrating No-G scoring

Run `supabase/sql/calibrate_unbranded.sql` in the Supabase SQL editor. Once `enough_data` is true (20 or more scored branded scans), put the medians in `config.ts`:
- `median_target_from_rim` → `UNBRANDED_TARGET_FROM_RIM`
- `median_virtual_g_ratio` → `UNBRANDED_VIRTUAL_G_RATIO`

If you changed `TARGET_WITHIN_G`, set the same value in the query's `params` first.

Then redeploy.

## 4. Tests

The scoring math has unit tests. Run them after any change to `config.ts` or `score.ts`:

```
cd supabase/functions/score-scan && deno task test
```

Some tests pin exact scores for the current constants, so they fail when you change a constant. Update the expected numbers in `score_test.ts` to match.

## 5. Report back

Before phase 05, share your tally and any constants you changed. "Accurate enough" for the MVP means: the cream line sits on the boundary in most photos, and the direction (above or below) is never wrong on a clear photo.

## Feedback round 1 measurement check (2026-11-03)

Wouter reported that the G and the line weren't found well. On the stored scans the model's error was only about 0.5–1% of the photo's height, but the G was just 40–90 px tall, so that error was a large share of a G height. Changes in `measure.ts` and the app:

- Photos go up at 2576 px / 3.6 MP instead of 1568 px (the most the model reads at full detail).
- The model reports pixel rows instead of fractions, and is told to zoom in before answering.
- The line is measured where it crosses the G (Wouter's rule), not at the centre of the glass.

`supabase/scripts/scan_eval.ts` compares the previous and the current `measure.ts` on hand-marked photos (`build/scan-eval/`, not committed) with a hard dollar cap. On 5 photos of 4 pints (stored at 1568 px or less, so this measures the prompt change only), mean error in G heights went from **0.21** (worst 0.71) to **0.03** (worst 0.09). The outdoor photo from Wouter's screenshot, a near-perfect split, scored 49 before and 98–100 after. Run cost: $0.17. The resolution gain only shows on new photos from the updated app.
