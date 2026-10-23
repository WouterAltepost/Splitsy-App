// Every tunable value for scoring and rate limits (docs/SPEC.md section 5, values marked [TUNE]).
// Change them here only; nothing else in the function hardcodes a threshold.

// --- Target line ---

/** Where the target sits inside the G: 0 = top of the G, 0.5 = exact middle, 1 = bottom. */
export const TARGET_WITHIN_G = 0.5;

/** Unbranded ("No-G") glasses: target position as a fraction of the glass height, from the rim. */
export const UNBRANDED_TARGET_FROM_RIM = 0.40;

/** Unbranded glasses: height of the virtual G as a fraction of the glass height. */
export const UNBRANDED_VIRTUAL_G_RATIO = 0.15;

// --- Score curve ---

/** |r| at or below this (in G heights) is a perfect 100. */
export const PERFECT_TOL = 0.06;

/**
 * |r| at or beyond this scores 0. Between PERFECT_TOL and here the score falls linearly from 99.
 * Was 0.75 in the spec; raised to 1.5 on 2026-10-23 after the first real photos: a line just above the G
 * (0.8 G-heights from the target) scored 0, the same as a pint nowhere near it.
 */
export const ZERO_AT = 1.5;

/** Lowest score per tier. Checked from the top down. */
export const TIER_MIN_SCORES = {
  perfect: 100,
  excellent: 85,
  good: 65,
  decent: 40,
  miss: 0,
} as const;

// --- Validation ---

/** Measurements with a lower self-reported confidence are rejected as `low_confidence`. */
export const MIN_CONFIDENCE = 0.5;

// --- Rate limits and anti-cheat ---

/** Minimum time between two scored scans of one user. Rejected and failed scans don't start it. */
export const COOLDOWN_MINUTES = 20;

/** Scan attempts per user per night, rejected and failed included. Also caps API cost. */
export const MAX_ATTEMPTS_PER_NIGHT = 30;

/** A scan counts as "at the bar" within this distance of the chosen bar (indoor GPS is rough). */
export const BAR_RADIUS_M = 150;

/** A "night" starts at this local hour and runs until just before it the next day. */
export const NIGHT_START_HOUR = 6;

// --- Model call ---

/** Used when the SCORING_MODEL secret isn't set. */
export const DEFAULT_MODEL = "claude-sonnet-5-5";

/** Used when the SCORING_EFFORT secret isn't set. Lower is faster; measurement quality is the trade-off. */
export const DEFAULT_EFFORT = "medium";

/** Per-attempt timeout for the Anthropic call. */
export const MODEL_TIMEOUT_MS = 30_000;

/** Retries on timeouts, 429 and 5xx. One retry, as the phase doc says. */
export const MODEL_MAX_RETRIES = 1;

/** Output cap for the measurement JSON. Generous, so thinking never truncates it. */
export const MODEL_MAX_TOKENS = 16_000;
