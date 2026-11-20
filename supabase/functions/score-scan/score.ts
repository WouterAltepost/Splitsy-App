// Pure scoring logic (docs/SPEC.md sections 5.3 to 5.6). No I/O, so it's fully unit-tested in score_test.ts.
// The model only measures; everything that decides a score lives here.

import {
  COOLDOWN_MINUTES,
  LIBRARY_PHOTO_CLOCK_SKEW_MINUTES,
  MAX_LIBRARY_PHOTO_AGE_HOURS,
  MAX_ATTEMPTS_PER_NIGHT,
  MIN_CONFIDENCE,
  NIGHT_START_HOUR,
  PERFECT_TOL,
  TARGET_WITHIN_G,
  TIER_MIN_SCORES,
  UNBRANDED_TARGET_FROM_RIM,
  UNBRANDED_VIRTUAL_G_RATIO,
  ZERO_AT,
} from "./config.ts";

export const ISSUES = [
  "blurry",
  "too_dark",
  "glass_cut_off",
  "multiple_glasses",
  "not_stout",
  "boundary_unclear",
  "extreme_angle",
] as const;
export type Issue = (typeof ISSUES)[number];

/** The model's output, exactly as the `report_measurements` schema defines it. Coordinates are 0..1 from the top. */
export interface Measurements {
  /** False for a screenshot, a photo of a screen or a photo of a printed photo (phase 11). */
  is_live_photo_of_real_glass: boolean;
  is_stout_pint: boolean;
  glass_fully_visible: boolean;
  g_logo_visible: boolean;
  g_top_y: number | null;
  g_bottom_y: number | null;
  glass_rim_y: number | null;
  glass_base_y: number | null;
  boundary_y: number | null;
  confidence: number;
  issues: Issue[];
}

export type RejectReason =
  | "not_a_real_photo"
  | "not_a_stout"
  | "low_confidence"
  | "line_not_visible"
  | "g_not_found"
  | "bad_measurements"
  | "old_photo";
export type Mode = "branded" | "unbranded";
export type Direction = "on" | "above" | "below";
export type Tier = keyof typeof TIER_MIN_SCORES;

export type Validation = { ok: true; mode: Mode } | { ok: false; reason: RejectReason };

export interface Offset {
  /** Where the line should be, 0..1 from the top of the photo. */
  targetY: number;
  /** Height of the (real or virtual) G, in the same units. */
  gH: number;
  /** Signed offset in G heights. > 0: line below the target (overshot). < 0: above (not there yet). */
  r: number;
}

export interface ScoreResult extends Offset {
  mode: Mode;
  score: number;
  direction: Direction;
  tier: Tier;
}

export interface Display {
  tier_label: string;
  message: string;
  offset_percent: number;
}

const COORDINATE_KEYS = ["g_top_y", "g_bottom_y", "glass_rim_y", "glass_base_y", "boundary_y"] as const;
const FLAG_KEYS = ["is_live_photo_of_real_glass", "is_stout_pint", "glass_fully_visible", "g_logo_visible"] as const;

/**
 * Checks the shape of the model's JSON. Structured outputs already guarantee it,
 * but the score must never rest on an unchecked value. Unknown issues are dropped.
 * Returns null when anything is missing or has the wrong type.
 */
export function parseMeasurements(value: unknown): Measurements | null {
  if (typeof value !== "object" || value === null) return null;
  const v = value as Record<string, unknown>;
  if (!FLAG_KEYS.every((key) => typeof v[key] === "boolean")) return null;
  if (!COORDINATE_KEYS.every((key) => v[key] === null || typeof v[key] === "number")) return null;
  if (typeof v.confidence !== "number" || !Array.isArray(v.issues)) return null;
  return {
    is_live_photo_of_real_glass: v.is_live_photo_of_real_glass as boolean,
    is_stout_pint: v.is_stout_pint as boolean,
    glass_fully_visible: v.glass_fully_visible as boolean,
    g_logo_visible: v.g_logo_visible as boolean,
    g_top_y: v.g_top_y as number | null,
    g_bottom_y: v.g_bottom_y as number | null,
    glass_rim_y: v.glass_rim_y as number | null,
    glass_base_y: v.glass_base_y as number | null,
    boundary_y: v.boundary_y as number | null,
    confidence: v.confidence,
    issues: v.issues.filter((issue): issue is Issue => (ISSUES as readonly unknown[]).includes(issue)),
  };
}

function hasUsableG(m: Measurements): boolean {
  return m.g_logo_visible && m.g_top_y !== null && m.g_bottom_y !== null;
}

function hasUsableGlass(m: Measurements): boolean {
  return m.glass_fully_visible && m.glass_rim_y !== null && m.glass_base_y !== null;
}

function isUnitInterval(value: number): boolean {
  return Number.isFinite(value) && value >= 0 && value <= 1;
}

/** Rejection rules in the order of SPEC 5.3. The first one that holds wins. */
export function validate(m: Measurements): Validation {
  if (!m.is_live_photo_of_real_glass) return { ok: false, reason: "not_a_real_photo" };
  if (!m.is_stout_pint) return { ok: false, reason: "not_a_stout" };
  if (!(m.confidence >= MIN_CONFIDENCE)) return { ok: false, reason: "low_confidence" };
  if (m.boundary_y === null) return { ok: false, reason: "line_not_visible" };
  if (!hasUsableG(m) && !hasUsableGlass(m)) return { ok: false, reason: "g_not_found" };

  const outOfRange = COORDINATE_KEYS.some((key) => {
    const value = m[key];
    return value !== null && !isUnitInterval(value);
  });
  const gInverted = m.g_top_y !== null && m.g_bottom_y !== null && m.g_top_y >= m.g_bottom_y;
  const glassInverted = m.glass_rim_y !== null && m.glass_base_y !== null && m.glass_rim_y >= m.glass_base_y;
  if (outOfRange || !isUnitInterval(m.confidence) || gInverted || glassInverted) {
    return { ok: false, reason: "bad_measurements" };
  }

  return { ok: true, mode: hasUsableG(m) ? "branded" : "unbranded" };
}

/** SPEC 5.4. Call only after `validate` passed, with the mode it returned. */
export function computeOffset(m: Measurements, mode: Mode): Offset {
  const boundary = m.boundary_y!;
  if (mode === "branded") {
    const gH = m.g_bottom_y! - m.g_top_y!;
    const targetY = m.g_top_y! + TARGET_WITHIN_G * gH;
    return { targetY, gH, r: (boundary - targetY) / gH };
  }
  const glassH = m.glass_base_y! - m.glass_rim_y!;
  const targetY = m.glass_rim_y! + UNBRANDED_TARGET_FROM_RIM * glassH;
  const gH = UNBRANDED_VIRTUAL_G_RATIO * glassH;
  return { targetY, gH, r: (boundary - targetY) / gH };
}

export function scoreFor(r: number): number {
  const a = Math.abs(r);
  if (a <= PERFECT_TOL) return 100;
  const raw = Math.round(99 * (1 - (a - PERFECT_TOL) / (ZERO_AT - PERFECT_TOL)));
  return Math.min(99, Math.max(0, raw));
}

export function directionFor(r: number): Direction {
  if (Math.abs(r) <= PERFECT_TOL) return "on";
  return r < 0 ? "above" : "below";
}

export function tierFor(score: number): Tier {
  if (score >= TIER_MIN_SCORES.perfect) return "perfect";
  if (score >= TIER_MIN_SCORES.excellent) return "excellent";
  if (score >= TIER_MIN_SCORES.good) return "good";
  if (score >= TIER_MIN_SCORES.decent) return "decent";
  return "miss";
}

export function score(m: Measurements, mode: Mode): ScoreResult {
  const offset = computeOffset(m, mode);
  const value = scoreFor(offset.r);
  return { ...offset, mode, score: value, direction: directionFor(offset.r), tier: tierFor(value) };
}

export const TIER_LABELS: Record<Tier, string> = {
  perfect: "Perfect split",
  excellent: "So close",
  good: "Solid",
  decent: "Not bad",
  miss: "Missed the G",
};

/** The user-facing summary. The app's `ScanCopy` mirrors this wording for history rows. */
export function displayFor(result: Pick<ScoreResult, "r" | "direction" | "tier">): Display {
  const percent = Math.round(Math.abs(result.r) * 100);
  let message: string;
  switch (result.direction) {
    case "on":
      message = "Spot on: the line sits right in the middle of the G";
      break;
    case "below":
      message = `Overshot: the line is ${percent}% of a G below the split`;
      break;
    case "above":
      message = `Not there yet: the line is ${percent}% of a G above the split`;
      break;
  }
  return { tier_label: TIER_LABELS[result.tier], message, offset_percent: percent };
}

// --- Where the photo came from (phase 11) ---

export type PhotoSource = "camera" | "library";

/** The request's `source`; anything but "library" (older builds send nothing) is treated as a camera photo. */
export function photoSource(value: unknown): PhotoSource {
  return value === "library" ? "library" : "camera";
}

/** The request's `taken_at` as a date, or null when it's missing or not a date. */
export function parseTakenAt(value: unknown): Date | null {
  if (typeof value !== "string") return null;
  const date = new Date(value);
  return Number.isNaN(date.getTime()) ? null : date;
}

/**
 * A library photo must carry its capture date, taken at most MAX_LIBRARY_PHOTO_AGE_HOURS ago (and not later than
 * a little clock drift from now). Returns the rejection, or null when the photo may be scored. Camera photos pass.
 */
export function libraryPhotoProblem(source: PhotoSource, takenAt: Date | null, now: Date): "old_photo" | null {
  if (source !== "library") return null;
  if (!takenAt) return "old_photo";
  const ageMs = now.getTime() - takenAt.getTime();
  if (ageMs > MAX_LIBRARY_PHOTO_AGE_HOURS * 3_600_000) return "old_photo";
  if (-ageMs > LIBRARY_PHOTO_CLOCK_SKEW_MINUTES * 60_000) return "old_photo";
  return null;
}

// --- Nights, distances and rate limits ---

export function isValidTimeZone(timeZone: string): boolean {
  try {
    new Intl.DateTimeFormat("en-US", { timeZone });
    return true;
  } catch {
    return false;
  }
}

interface LocalParts {
  year: number;
  month: number;
  day: number;
  hour: number;
  minute: number;
  second: number;
}

function localParts(date: Date, timeZone: string): LocalParts {
  const parts = new Intl.DateTimeFormat("en-US", {
    timeZone,
    hourCycle: "h23",
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
    hour: "2-digit",
    minute: "2-digit",
    second: "2-digit",
  }).formatToParts(date);
  const get = (type: Intl.DateTimeFormatPartTypes) => Number(parts.find((p) => p.type === type)!.value);
  return { year: get("year"), month: get("month"), day: get("day"), hour: get("hour"), minute: get("minute"), second: get("second") };
}

function isoDate(year: number, month: number, day: number): string {
  // Date.UTC normalizes day 0 or 32 into the neighbouring month.
  return new Date(Date.UTC(year, month - 1, day)).toISOString().slice(0, 10);
}

/**
 * The night a moment belongs to, as "YYYY-MM-DD": nights run from NIGHT_START_HOUR local time
 * until just before it the next day, so 01:30 on Saturday still belongs to Friday night.
 * Throws a RangeError for an unknown time zone.
 */
export function nightKey(date: Date, timeZone: string): string {
  const local = localParts(date, timeZone);
  const day = local.hour < NIGHT_START_HOUR ? local.day - 1 : local.day;
  return isoDate(local.year, local.month, day);
}

/** Minutes the zone is ahead of UTC at that moment. */
function offsetMinutes(date: Date, timeZone: string): number {
  const p = localParts(date, timeZone);
  const asUTC = Date.UTC(p.year, p.month - 1, p.day, p.hour, p.minute, p.second);
  return Math.round((asUTC - Math.floor(date.getTime() / 1000) * 1000) / 60_000);
}

/** When the night after the one `date` belongs to starts. */
export function nextNightStart(date: Date, timeZone: string): Date {
  const [year, month, day] = nightKey(date, timeZone).split("-").map(Number);
  const wallClock = Date.UTC(year, month - 1, day + 1, NIGHT_START_HOUR);
  // Convert local wall-clock time to UTC; a second pass settles DST changes.
  let guess = wallClock - offsetMinutes(new Date(wallClock), timeZone) * 60_000;
  guess = wallClock - offsetMinutes(new Date(guess), timeZone) * 60_000;
  return new Date(guess);
}

export function haversineM(lat1: number, lng1: number, lat2: number, lng2: number): number {
  const R = 6_371_000;
  const toRad = (deg: number) => (deg * Math.PI) / 180;
  const dLat = toRad(lat2 - lat1);
  const dLng = toRad(lng2 - lng1);
  const a = Math.sin(dLat / 2) ** 2 + Math.cos(toRad(lat1)) * Math.cos(toRad(lat2)) * Math.sin(dLng / 2) ** 2;
  return 2 * R * Math.asin(Math.min(1, Math.sqrt(a)));
}

export function cooldownUntil(lastScoredAt: Date | null): Date | null {
  return lastScoredAt ? new Date(lastScoredAt.getTime() + COOLDOWN_MINUTES * 60_000) : null;
}

export type RateLimit = { reason: "cooldown" | "nightly_limit"; retryAfterSeconds: number };

/**
 * SPEC 5.6. `attemptsTonight` counts every scan row of this night, rejected and failed included.
 * Returns null when a new scan may start.
 */
export function rateLimit(input: {
  now: Date;
  timeZone: string;
  lastScoredAt: Date | null;
  attemptsTonight: number;
}): RateLimit | null {
  const until = cooldownUntil(input.lastScoredAt);
  if (until && until > input.now) {
    return { reason: "cooldown", retryAfterSeconds: Math.ceil((until.getTime() - input.now.getTime()) / 1000) };
  }
  if (input.attemptsTonight >= MAX_ATTEMPTS_PER_NIGHT) {
    const next = nextNightStart(input.now, input.timeZone);
    return { reason: "nightly_limit", retryAfterSeconds: Math.max(1, Math.ceil((next.getTime() - input.now.getTime()) / 1000)) };
  }
  return null;
}

/**
 * Test accounts that skip the cooldown and the nightly limit, from the RATE_LIMIT_EXEMPT_USER_IDS secret:
 * comma- or whitespace-separated user ids. Meant for accuracy testing; remove the secret before launch.
 */
export function parseExemptUserIds(raw: string | undefined): Set<string> {
  return new Set((raw ?? "").split(/[\s,]+/).map((id) => id.trim().toLowerCase()).filter((id) => id.length > 0));
}

export function attemptsLeft(attemptsTonight: number): number {
  return Math.max(0, MAX_ATTEMPTS_PER_NIGHT - attemptsTonight);
}

/** The 1st of next month (UTC), when scoring paused by the monthly cap resumes. */
export function nextMonthStart(now: Date): Date {
  return new Date(Date.UTC(now.getUTCFullYear(), now.getUTCMonth() + 1, 1));
}
