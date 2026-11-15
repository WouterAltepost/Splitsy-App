// Tunable values for the bar import pipeline (docs/SPEC.md section 4.2).
// The SQL side (cell size, request limits, the rough Europe box) is in bar_cell_settings(),
// migration 20261111120000_bar_cells.sql.

// --- Region ---

/**
 * Europe only for now (Wouter, 2026-11-11). Cells whose country (from Overpass is_in) isn't listed
 * are marked out_of_region and store nothing. ISO 3166-1 alpha-2.
 */
export const ALLOWED_COUNTRIES = [
  // EU 27
  "AT", "BE", "BG", "HR", "CY", "CZ", "DK", "EE", "FI", "FR", "DE", "GR", "HU", "IE", "IT", "LV", "LT", "LU",
  "MT", "NL", "PL", "PT", "RO", "SK", "SI", "ES", "SE",
  // Rest of Western Europe and the microstates
  "GB", "IS", "NO", "CH", "LI", "AD", "MC", "SM", "VA", "GI", "IM", "JE", "GG", "FO",
  // Western Balkans, Ukraine, Moldova
  "AL", "BA", "ME", "MK", "RS", "XK", "UA", "MD",
];

// --- Import ---

/** The kinds of places imported as candidates. */
export const OSM_AMENITIES = ["pub", "bar", "biergarten"];

/** Cells imported per run. One: a busy Overpass server can take most of a minute for a dense cell. */
export const CELLS_PER_RUN = 1;

/** Public Overpass servers, tried in order. They are often busy: a failed cell is retried with backoff. */
export const OVERPASS_URLS = [
  "https://overpass-api.de/api/interpreter",
  "https://overpass.private.coffee/api/interpreter",
  "https://maps.mail.ru/osm/tools/overpass/api/interpreter",
];
export const OVERPASS_USER_AGENT = "Splitsy bar import (GSPOT; contact via app store listing)";
/** Per-server timeout for one cell (measured 2026-11-11: a dense Dublin cell took 46 s on a busy day). */
export const OVERPASS_TIMEOUT_MS = 55_000;
/** The query's own time limit on the server, in seconds. */
export const OVERPASS_QUERY_TIMEOUT_S = 50;
/** A run stops starting new fetches after this long, so it ends inside the function's 150 s limit. */
export const RUN_TIME_BUDGET_MS = 125_000;

// --- Free signals ---

/**
 * Country prior (Wouter, 2026-11-11): in these countries nearly every pub pours stout, so every
 * amenity=pub is "likely" for free. GB includes Northern Ireland.
 */
export const PRIOR_COUNTRIES = ["IE", "GB"];
/** Pubs the prior skips: brewery-tied pubs that pour only their own beer. Matched on brewery, operator and brand. */
export const PRIOR_EXCLUDED_OPERATORS = /samuel smith/i;

// --- Paid research per cell ---

/** Switched on by Wouter on 2026-11-11, under the cap below. With it off, cells are imported for free and never researched. */
export const PAID_RESEARCH_ENABLED = true;

/** Hard cap on paid research per UTC month, in US dollars (Wouter, 2026-11-11: $10, about €9). */
export const MONTHLY_RESEARCH_CAP_USD = 10;

/**
 * Reserved before each call; the real cost (about $0.02–0.04) is settled after. Covers the worst case:
 * two searches ($0.02) plus up to ~150K input tokens at the long-prompt price.
 */
export const RESEARCH_RESERVE_USD = 0.12;

/** The model that researches a cell on the web. */
export const RESEARCH_MODEL = "claude-haiku-5-5";
export const RESEARCH_EFFORT = "low";
/** The basic web search tool (the dynamic-filtering variant needs Opus or Sonnet). */
export const WEB_SEARCH_TOOL = "web_search_20250305";
/** Web searches allowed per cell. Each costs $0.01 on top of tokens. */
export const MAX_WEB_SEARCHES = 2;
export const RESEARCH_MAX_TOKENS = 4_000;
export const RESEARCH_TIMEOUT_MS = 90_000;
/** Candidates listed in the prompt (pubs first). Bars named outside the list are matched by name. */
export const RESEARCH_LIST_LIMIT = 150;

/**
 * List prices in US dollars per million tokens, for the cost estimate (checked 2026-11-11).
 * Haiku 5.5 costs more for a request whose prompt is over 100K tokens.
 */
export const MODEL_PRICES: Record<string, { input: number; output: number; longInput?: number; longOutput?: number; longFrom?: number }> = {
  "claude-opus-5-5": { input: 4, output: 20 },
  "claude-sonnet-5-5": { input: 2, output: 10 },
  "claude-haiku-5-5": { input: 0.1, output: 0.5, longInput: 0.5, longOutput: 2.5, longFrom: 100_000 },
};
export const WEB_SEARCH_PRICE_USD = 0.01;

// --- Reported bars (feedback round 5) ---

/**
 * Claude checks a bar people reported as not pouring stout, so a founder can remove or keep it with the evidence in
 * front of them. Only reported bars are checked, one call each, under their own hard monthly cap.
 */
export const REPORT_CHECKS_ENABLED = true;

/** Hard cap on report checks per UTC month, in US dollars. One check costs about $0.02–0.04. */
export const MONTHLY_REPORT_CHECK_CAP_USD = 3;

/** Reserved before each check, settled to the real cost after: three searches plus a generous token count. */
export const REPORT_CHECK_RESERVE_USD = 0.1;

/** Web searches allowed per reported bar. */
export const REPORT_CHECK_MAX_SEARCHES = 3;
export const REPORT_CHECK_MAX_TOKENS = 2_000;
