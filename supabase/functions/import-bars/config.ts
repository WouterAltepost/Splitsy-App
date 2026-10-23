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

/** The model that researches each candidate on the web. */
export const RESEARCH_MODEL = "claude-opus-5-5";
export const RESEARCH_EFFORT = "medium";
/** Web searches allowed per candidate. Each costs $0.01 on top of tokens. */
export const MAX_WEB_SEARCHES = 3;
export const RESEARCH_MAX_TOKENS = 16_000;
/** Per-candidate timeout. Retries happen through the candidate's attempts, not the SDK. */
export const RESEARCH_TIMEOUT_MS = 100_000;

/** Candidates researched per run, in parallel. A run must finish inside the function's time limit. */
export const RESEARCH_BATCH_SIZE = 3;

/** Cost cap: at most this many candidates researched per UTC day. */
export const MAX_RESEARCH_PER_DAY = 700;
