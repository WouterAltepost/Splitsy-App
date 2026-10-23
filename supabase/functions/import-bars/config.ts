// Tunable values for the bar import pipeline (docs/SPEC.md section 4.2).

/** Areas that can be imported, by key. Each is an OpenStreetMap area selector for Overpass. */
export const AREAS: Record<string, { label: string; country: string; overpassArea: string }> = {
  amsterdam: {
    label: "Amsterdam",
    country: "NL",
    overpassArea: 'area["name"="Amsterdam"]["boundary"="administrative"]["admin_level"="8"]',
  },
};

/** The kinds of places imported as candidates. */
export const OSM_AMENITIES = ["pub", "bar", "biergarten"];

/** Public Overpass servers, tried in order. The main one sometimes refuses cloud IPs or is overloaded. */
export const OVERPASS_URLS = [
  "https://overpass-api.de/api/interpreter",
  "https://overpass.kumi.systems/api/interpreter",
  "https://maps.mail.ru/osm/tools/overpass/api/interpreter",
];
export const OVERPASS_USER_AGENT = "GSPOT bar import (contact via app store listing)";

// --- Research ---
// Budget mode (2026-10-23): Wouter capped spend at $10–20. The first 33 bars ran on Opus 5.5 ($6.06);
// the rest use Haiku 5.5 with one search, pubs only, under a hard total cap.

/** The model that researches each candidate on the web. */
export const RESEARCH_MODEL = "claude-haiku-5-5";
export const RESEARCH_EFFORT = "low";
/** The basic web search tool (the dynamic-filtering variant needs Opus or Sonnet). */
export const WEB_SEARCH_TOOL = "web_search_20250305";
/** Web searches allowed per candidate. Each costs $0.01 on top of tokens. */
export const MAX_WEB_SEARCHES = 1;
export const RESEARCH_MAX_TOKENS = 8_000;
/** Per-candidate timeout. Retries happen through the candidate's attempts, not the SDK. */
export const RESEARCH_TIMEOUT_MS = 60_000;

/** Candidates researched per run, in parallel. A run must finish inside the function's time limit. */
export const RESEARCH_BATCH_SIZE = 5;

/** Only these OSM amenities get an AI call; the others are marked "not researched" for free. */
export const RESEARCH_AMENITIES = ["pub"];

/** Hard cap on total research spend (all candidates, all models, list prices). The worker stops at it. */
export const RESEARCH_BUDGET_USD = 16;

/** Cost cap by count: at most this many candidates researched per UTC day. */
export const MAX_RESEARCH_PER_DAY = 700;

/** List prices in US dollars per million tokens, for the cost estimate and the budget cap. */
export const MODEL_PRICES: Record<string, { input: number; output: number }> = {
  "claude-opus-5-5": { input: 4, output: 20 },
  "claude-sonnet-5-5": { input: 2, output: 10 },
  "claude-haiku-5-5": { input: 0.1, output: 0.5 },
};
export const WEB_SEARCH_PRICE_USD = 0.01;
