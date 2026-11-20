import { assertAlmostEquals, assertEquals, assertThrows } from "@std/assert";
import {
  cooldownUntil,
  displayFor,
  haversineM,
  isValidTimeZone,
  libraryPhotoProblem,
  type Measurements,
  nextNightStart,
  nightKey,
  parseExemptUserIds,
  parseMeasurements,
  parseTakenAt,
  photoSource,
  rateLimit,
  score,
  scoreFor,
  tierFor,
  validate,
} from "./score.ts";

/** A clean branded pint: G from 0.40 to 0.60 (target 0.50, G height 0.20), glass from 0.10 to 0.90. */
function pint(overrides: Partial<Measurements> = {}): Measurements {
  return {
    is_live_photo_of_real_glass: true,
    is_stout_pint: true,
    glass_fully_visible: true,
    g_logo_visible: true,
    g_top_y: 0.4,
    g_bottom_y: 0.6,
    glass_rim_y: 0.1,
    glass_base_y: 0.9,
    boundary_y: 0.5,
    confidence: 0.9,
    issues: [],
    ...overrides,
  };
}

/** Same glass without a G: target 0.42 (rim + 0.40 × 0.80), virtual G height 0.12. */
function unbranded(overrides: Partial<Measurements> = {}): Measurements {
  return pint({ g_logo_visible: false, g_top_y: null, g_bottom_y: null, boundary_y: 0.42, ...overrides });
}

function scored(m: Measurements) {
  const v = validate(m);
  if (!v.ok) throw new Error(`expected a valid scan, got ${v.reason}`);
  return score(m, v.mode);
}

// --- Branded scoring ---

Deno.test("line exactly on the target is a perfect 100", () => {
  const result = scored(pint());
  assertEquals(result.mode, "branded");
  assertAlmostEquals(result.targetY, 0.5);
  assertAlmostEquals(result.gH, 0.2);
  assertAlmostEquals(result.r, 0);
  assertEquals(result.score, 100);
  assertEquals(result.direction, "on");
  assertEquals(result.tier, "perfect");
});

Deno.test("within the perfect tolerance still scores 100; just beyond drops to 99", () => {
  assertEquals(scoreFor(0.06), 100);
  assertEquals(scoreFor(-0.06), 100);
  assertEquals(scoreFor(0.0601), 99);
  assertEquals(scoreFor(-0.0601), 99);
});

Deno.test("line below the target is overshot", () => {
  const result = scored(pint({ boundary_y: 0.536 })); // r = +0.18
  assertAlmostEquals(result.r, 0.18);
  assertEquals(result.direction, "below");
  assertEquals(result.score, 91); // round(99 × (1 − 0.12 / 1.44))
  assertEquals(result.tier, "excellent");
  assertEquals(displayFor(result), {
    tier_label: "So close",
    message: "Overshot: the line is 18% of a G below the split",
    offset_percent: 18,
  });
});

Deno.test("line above the target is not there yet", () => {
  const result = scored(pint({ boundary_y: 0.476 })); // r = −0.12
  assertAlmostEquals(result.r, -0.12);
  assertEquals(result.direction, "above");
  assertEquals(result.score, 95); // round(99 × (1 − 0.06 / 1.44))
  assertEquals(result.tier, "excellent");
  assertEquals(displayFor(result).message, "Not there yet: the line is 12% of a G above the split");
});

Deno.test("score falls linearly and clamps at 0", () => {
  assertEquals(scoreFor(1.5), 0);
  assertEquals(scoreFor(2), 0);
  assertEquals(scoreFor(-5), 0);
  assertEquals(scoreFor(0.42), 74); // a quarter of the way from 0.06 to 1.5 → round(74.25)
  assertEquals(scoreFor(0.5), 69); // the line right at the top or bottom edge of the G
  const far = scored(pint({ boundary_y: 0.95 })); // r = +2.25
  assertEquals(far.score, 0);
  assertEquals(far.tier, "miss");
});

Deno.test("first real photo: line just above the G is a near miss, not a zero", () => {
  // Measured 23 Oct 2026: the boundary sits just above the lettering's G.
  const result = scored(pint({ g_top_y: 0.418, g_bottom_y: 0.462, glass_rim_y: 0.13, glass_base_y: 0.88, boundary_y: 0.405, confidence: 0.6 }));
  assertAlmostEquals(result.r, -0.795, 0.001);
  assertEquals(result.direction, "above");
  assertEquals(result.score, 48);
  assertEquals(result.tier, "decent");
});

Deno.test("perfect message", () => {
  assertEquals(displayFor(scored(pint())), {
    tier_label: "Perfect split",
    message: "Spot on: the line sits right in the middle of the G",
    offset_percent: 0,
  });
});

// --- Unbranded scoring ---

Deno.test("no G but a full glass is scored unbranded against a virtual G", () => {
  const result = scored(unbranded());
  assertEquals(result.mode, "unbranded");
  assertAlmostEquals(result.targetY, 0.42);
  assertAlmostEquals(result.gH, 0.12);
  assertEquals(result.score, 100);
});

Deno.test("unbranded offsets are measured in virtual G heights", () => {
  const result = scored(unbranded({ boundary_y: 0.4416 })); // 0.0216 / 0.12 = +0.18
  assertAlmostEquals(result.r, 0.18);
  assertEquals(result.score, 91);
  assertEquals(result.direction, "below");
});

Deno.test("a visible G without coordinates falls back to unbranded", () => {
  const result = scored(unbranded({ g_logo_visible: true }));
  assertEquals(result.mode, "unbranded");
});

Deno.test("a usable G wins over a usable glass", () => {
  assertEquals(validate(pint()), { ok: true, mode: "branded" });
});

Deno.test("a usable G works even when the glass is cut off", () => {
  assertEquals(validate(pint({ glass_fully_visible: false, glass_rim_y: null })), { ok: true, mode: "branded" });
});

// --- Rejections ---

Deno.test("rejects a photo that isn't a stout, before anything else", () => {
  assertEquals(validate(pint({ is_stout_pint: false, confidence: 0.1, boundary_y: null })), {
    ok: false,
    reason: "not_a_stout",
  });
});

Deno.test("rejects a screenshot or a photo of a screen first, for any source", () => {
  assertEquals(validate(pint({ is_live_photo_of_real_glass: false })), { ok: false, reason: "not_a_real_photo" });
  assertEquals(validate(pint({ is_live_photo_of_real_glass: false, is_stout_pint: false })), {
    ok: false,
    reason: "not_a_real_photo",
  });
});

Deno.test("rejects low confidence; exactly the minimum passes", () => {
  assertEquals(validate(pint({ confidence: 0.49 })), { ok: false, reason: "low_confidence" });
  assertEquals(validate(pint({ confidence: 0.5 })).ok, true);
});

Deno.test("rejects when the line isn't visible", () => {
  assertEquals(validate(pint({ boundary_y: null })), { ok: false, reason: "line_not_visible" });
});

Deno.test("rejects with no usable G and no usable glass", () => {
  const noG = { g_logo_visible: false, g_top_y: null, g_bottom_y: null };
  assertEquals(validate(pint({ ...noG, glass_fully_visible: false })), { ok: false, reason: "g_not_found" });
  assertEquals(validate(pint({ ...noG, glass_rim_y: null })), { ok: false, reason: "g_not_found" });
  assertEquals(validate(pint({ ...noG, glass_base_y: null })), { ok: false, reason: "g_not_found" });
});

Deno.test("rejects coordinates outside 0..1", () => {
  assertEquals(validate(pint({ boundary_y: 1.2 })), { ok: false, reason: "bad_measurements" });
  assertEquals(validate(pint({ glass_rim_y: -0.01 })), { ok: false, reason: "bad_measurements" });
  assertEquals(validate(pint({ g_top_y: Number.NaN })), { ok: false, reason: "bad_measurements" });
  assertEquals(validate(pint({ confidence: 1.5 })), { ok: false, reason: "bad_measurements" });
});

Deno.test("rejects an inverted or zero-height G or glass", () => {
  assertEquals(validate(pint({ g_top_y: 0.6, g_bottom_y: 0.4 })), { ok: false, reason: "bad_measurements" });
  assertEquals(validate(pint({ g_top_y: 0.5, g_bottom_y: 0.5 })), { ok: false, reason: "bad_measurements" });
  assertEquals(validate(pint({ glass_rim_y: 0.9, glass_base_y: 0.1 })), { ok: false, reason: "bad_measurements" });
});

// --- Parsing the model's JSON ---

Deno.test("parses well-formed measurements and drops unknown issues", () => {
  const raw = { ...pint(), issues: ["blurry", "sticky_table"] };
  assertEquals(parseMeasurements(raw), { ...pint(), issues: ["blurry"] });
});

Deno.test("refuses measurements with a missing or mistyped field", () => {
  const { boundary_y: _, ...missing } = pint();
  assertEquals(parseMeasurements(missing), null);
  assertEquals(parseMeasurements({ ...pint(), g_top_y: "0.4" }), null);
  assertEquals(parseMeasurements({ ...pint(), is_stout_pint: "yes" }), null);
  const { is_live_photo_of_real_glass: _real, ...noRealFlag } = pint();
  assertEquals(parseMeasurements(noRealFlag), null);
  assertEquals(parseMeasurements({ ...pint(), issues: "none" }), null);
  assertEquals(parseMeasurements(null), null);
});

// --- Tiers ---

Deno.test("tier boundaries", () => {
  const cases: [number, string][] = [
    [100, "perfect"],
    [99, "excellent"],
    [85, "excellent"],
    [84, "good"],
    [65, "good"],
    [64, "decent"],
    [40, "decent"],
    [39, "miss"],
    [0, "miss"],
  ];
  for (const [value, tier] of cases) assertEquals(tierFor(value), tier, `score ${value}`);
});

// --- Nights ---

Deno.test("a night runs from 06:00 to 05:59 local time", () => {
  // Amsterdam is UTC+2 in summer time.
  assertEquals(nightKey(new Date("2026-10-23T03:59:00Z"), "Europe/Amsterdam"), "2026-10-22"); // 05:59
  assertEquals(nightKey(new Date("2026-10-23T04:00:00Z"), "Europe/Amsterdam"), "2026-10-23"); // 06:00
  assertEquals(nightKey(new Date("2026-10-22T21:30:00Z"), "Europe/Amsterdam"), "2026-10-22"); // 23:30
});

Deno.test("night key across month and year boundaries", () => {
  assertEquals(nightKey(new Date("2027-01-01T02:00:00Z"), "Europe/Amsterdam"), "2026-12-31"); // 03:00 on New Year's Day
  assertEquals(nightKey(new Date("2026-11-01T01:00:00Z"), "Europe/Amsterdam"), "2026-10-31");
});

Deno.test("night key on the night the clocks go back", () => {
  // 25 Oct 2026: 03:00 CEST becomes 02:00 CET (UTC+1).
  assertEquals(nightKey(new Date("2026-10-25T04:30:00Z"), "Europe/Amsterdam"), "2026-10-24"); // 05:30 CET
  assertEquals(nightKey(new Date("2026-10-25T05:00:00Z"), "Europe/Amsterdam"), "2026-10-25"); // 06:00 CET
});

Deno.test("next night starts at 06:00 local, DST included", () => {
  assertEquals(nextNightStart(new Date("2026-10-24T22:00:00Z"), "Europe/Amsterdam").toISOString(), "2026-10-25T05:00:00.000Z");
  assertEquals(nextNightStart(new Date("2026-10-22T20:00:00Z"), "Europe/Amsterdam").toISOString(), "2026-10-23T04:00:00.000Z");
  assertEquals(nextNightStart(new Date("2026-10-22T20:00:00Z"), "America/New_York").toISOString(), "2026-10-23T10:00:00.000Z");
});

Deno.test("unknown time zones are rejected", () => {
  assertEquals(isValidTimeZone("Europe/Amsterdam"), true);
  assertEquals(isValidTimeZone("Mars/Olympus_Mons"), false);
  assertThrows(() => nightKey(new Date(), "Mars/Olympus_Mons"), RangeError);
});

// --- Rate limits ---

Deno.test("cooldown runs 20 minutes after the last scored scan", () => {
  const last = new Date("2026-10-22T20:00:00Z");
  assertEquals(cooldownUntil(last)?.toISOString(), "2026-10-22T20:20:00.000Z");
  assertEquals(cooldownUntil(null), null);
  assertEquals(
    rateLimit({ now: new Date("2026-10-22T20:07:20Z"), timeZone: "Europe/Amsterdam", lastScoredAt: last, attemptsTonight: 3 }),
    { reason: "cooldown", retryAfterSeconds: 760 },
  );
  assertEquals(
    rateLimit({ now: new Date("2026-10-22T20:20:00Z"), timeZone: "Europe/Amsterdam", lastScoredAt: last, attemptsTonight: 3 }),
    null,
  );
});

Deno.test("the nightly attempt limit blocks until the next night", () => {
  const now = new Date("2026-10-22T22:00:00Z"); // 00:00 local, night of the 22nd
  assertEquals(rateLimit({ now, timeZone: "Europe/Amsterdam", lastScoredAt: null, attemptsTonight: 29 }), null);
  assertEquals(rateLimit({ now, timeZone: "Europe/Amsterdam", lastScoredAt: null, attemptsTonight: 30 }), {
    reason: "nightly_limit",
    retryAfterSeconds: 6 * 3600, // until 06:00 local
  });
});

Deno.test("exempt test accounts are read from a comma or space separated list", () => {
  assertEquals(parseExemptUserIds(undefined).size, 0);
  assertEquals(parseExemptUserIds("").size, 0);
  const ids = parseExemptUserIds(" 6F1C2B0E-8C4F-4F4B-9E59-2D3A1B7C9E01, abc \n def ");
  assertEquals([...ids], ["6f1c2b0e-8c4f-4f4b-9e59-2d3a1b7c9e01", "abc", "def"]);
});

// --- Distance ---

Deno.test("haversine distance", () => {
  assertEquals(haversineM(52.37, 4.89, 52.37, 4.89), 0);
  assertAlmostEquals(haversineM(52, 4.89, 53, 4.89), 111_195, 1);
});

Deno.test("scoring resumes on the 1st of next month, in UTC", async () => {
  const { nextMonthStart } = await import("./score.ts");
  assertEquals(nextMonthStart(new Date("2026-11-16T12:00:00Z")).toISOString(), "2026-12-01T00:00:00.000Z");
  assertEquals(nextMonthStart(new Date("2026-12-31T23:59:00Z")).toISOString(), "2027-01-01T00:00:00.000Z");
});

// --- Library photos (phase 11) ---

Deno.test("only an explicit library source counts as a library photo", () => {
  assertEquals(photoSource("library"), "library");
  assertEquals(photoSource("camera"), "camera");
  assertEquals(photoSource(undefined), "camera");
  assertEquals(photoSource("LIBRARY"), "camera");
});

Deno.test("taken_at parses ISO dates and refuses anything else", () => {
  assertEquals(parseTakenAt("2026-11-20T20:15:00Z")?.toISOString(), "2026-11-20T20:15:00.000Z");
  assertEquals(parseTakenAt("yesterday"), null);
  assertEquals(parseTakenAt(1732133700), null);
  assertEquals(parseTakenAt(undefined), null);
});

Deno.test("a library photo must be at most 12 hours old and carry its date", () => {
  const now = new Date("2026-11-20T22:00:00Z");
  const hoursAgo = (h: number) => new Date(now.getTime() - h * 3_600_000);
  assertEquals(libraryPhotoProblem("library", hoursAgo(1), now), null);
  assertEquals(libraryPhotoProblem("library", hoursAgo(12), now), null);
  assertEquals(libraryPhotoProblem("library", hoursAgo(12.01), now), "old_photo");
  assertEquals(libraryPhotoProblem("library", null, now), "old_photo");
  // A little clock drift is fine, a date well in the future isn't.
  assertEquals(libraryPhotoProblem("library", hoursAgo(-0.1), now), null);
  assertEquals(libraryPhotoProblem("library", hoursAgo(-1), now), "old_photo");
});

Deno.test("camera photos never need a date", () => {
  assertEquals(libraryPhotoProblem("camera", null, new Date()), null);
  assertEquals(libraryPhotoProblem("camera", new Date(0), new Date()), null);
});
