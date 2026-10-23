// Pure logic for the bar import: Overpass parsing, the research prompt and verdict parsing.
// No I/O, so it's unit-tested in import_test.ts.

import { MODEL_PRICES, OSM_AMENITIES, RESEARCH_AMENITIES, WEB_SEARCH_PRICE_USD } from "./config.ts";

export interface Candidate {
  osm_ref: string;
  area: string;
  name: string;
  address: string | null;
  lat: number;
  lng: number;
  tags: Record<string, string>;
}

/** OSM tags worth keeping: they help the research and cost nothing. */
const KEPT_TAGS = ["amenity", "brewery", "cuisine", "website", "contact:website", "drink:stout", "beer", "opening_hours"];

interface OverpassElement {
  type: string;
  id: number;
  lat?: number;
  lon?: number;
  center?: { lat: number; lon: number };
  tags?: Record<string, string>;
}

export function overpassQuery(overpassArea: string): string {
  return `[out:json][timeout:90];
${overpassArea}->.a;
nwr(area.a)["amenity"~"^(${OSM_AMENITIES.join("|")})$"]["name"];
out tags center;`;
}

export function buildAddress(tags: Record<string, string>): string | null {
  const street = [tags["addr:street"], tags["addr:housenumber"]].filter(Boolean).join(" ");
  const parts = [street, tags["addr:city"]].filter((part) => part && part.trim().length > 0);
  return parts.length > 0 ? parts.join(", ").slice(0, 300) : null;
}

/** Overpass JSON → candidates. Skips elements without a name or a position. */
export function parseOverpass(json: unknown, area: string): Candidate[] {
  const elements = (json as { elements?: OverpassElement[] })?.elements ?? [];
  const seen = new Set<string>();
  const candidates: Candidate[] = [];
  for (const element of elements) {
    if (!["node", "way", "relation"].includes(element.type)) continue;
    const tags = element.tags ?? {};
    const name = tags.name?.replace(/\s+/g, " ").trim();
    const lat = element.lat ?? element.center?.lat;
    const lng = element.lon ?? element.center?.lon;
    if (!name || name.length > 120 || lat === undefined || lng === undefined) continue;
    const osmRef = `${element.type}/${element.id}`;
    if (seen.has(osmRef)) continue;
    seen.add(osmRef);
    candidates.push({
      osm_ref: osmRef,
      area,
      name,
      address: buildAddress(tags),
      lat,
      lng,
      tags: Object.fromEntries(KEPT_TAGS.filter((key) => tags[key]).map((key) => [key, tags[key]])),
    });
  }
  return candidates;
}

export const VERDICTS = ["yes", "likely", "no", "unknown"] as const;
export type Verdict = (typeof VERDICTS)[number];

export interface ResearchResult {
  verdict: Verdict;
  evidence_url: string | null;
  note: string;
}

/** The client tool the model calls once, at the end, with its verdict. */
export const REPORT_TOOL = {
  name: "report_verdict",
  description: "Report whether this bar serves Guinness on draught. Call this exactly once, after researching.",
  strict: true,
  input_schema: {
    type: "object" as const,
    properties: {
      verdict: {
        type: "string",
        enum: [...VERDICTS],
        description:
          "yes: a source shows Guinness on draught here. likely: an Irish pub or strong indirect evidence. " +
          "no: evidence it doesn't (e.g. a cocktail bar, a closed venue, a tap list without it). unknown: not enough evidence.",
      },
      evidence_url: {
        anyOf: [{ type: "string" }, { type: "null" }],
        description: "The page that best supports the verdict, or null",
      },
      note: { type: "string", description: "One short sentence on what the evidence says" },
    },
    required: ["verdict", "evidence_url", "note"],
    additionalProperties: false,
  },
};

export const RESEARCH_SYSTEM_PROMPT = `You research bars for a map of places that pour Guinness on draught.

You get one bar from OpenStreetMap. Use web search to find evidence: the bar's own website or menu, tap lists, Untappd, review sites, or photos described in reviews. Bottles or cans don't count; draught does. Irish pubs nearly always pour it.

You have one web search, so make it count: search for the bar's name, its street and the word Guinness. Then call report_verdict exactly once:
- yes: a source shows Guinness on draught at this bar.
- likely: an Irish pub, or strong indirect evidence (reviews mentioning a pint of Guinness, stout on tap at a pub known for it).
- no: evidence it doesn't serve it, or the place is permanently closed, or it's clearly a cocktail bar, club or restaurant without draught stout.
- unknown: you couldn't find enough either way.
Be careful with places that share a name with a bar elsewhere: the evidence must be about this address.`;

export function researchPrompt(candidate: Candidate, areaLabel: string): string {
  const lines = [
    `Bar: ${candidate.name}`,
    `Address: ${candidate.address ?? "unknown"}, ${areaLabel}`,
    `Coordinates: ${candidate.lat.toFixed(5)}, ${candidate.lng.toFixed(5)}`,
  ];
  for (const [key, value] of Object.entries(candidate.tags)) lines.push(`OSM ${key}: ${value}`);
  lines.push("", "Does this bar serve Guinness on draught? Research, then call report_verdict.");
  return lines.join("\n");
}

/** Checks the model's report_verdict input. Returns null when it doesn't fit the schema. */
export function parseVerdict(input: unknown): ResearchResult | null {
  if (typeof input !== "object" || input === null) return null;
  const v = input as Record<string, unknown>;
  if (typeof v.verdict !== "string" || !(VERDICTS as readonly string[]).includes(v.verdict)) return null;
  if (typeof v.note !== "string") return null;
  const url = typeof v.evidence_url === "string" && /^https?:\/\//i.test(v.evidence_url) ? v.evidence_url : null;
  return { verdict: v.verdict as Verdict, evidence_url: url, note: v.note.slice(0, 500) };
}

/** List-price cost of one research call, in US dollars. Unknown models are priced like Opus, to stay safe. */
export function estimatedCost(
  model: string,
  usage: { input_tokens: number; output_tokens: number; web_search_requests: number },
): number {
  const price = MODEL_PRICES[model] ?? MODEL_PRICES["claude-opus-5-5"];
  return (usage.input_tokens * price.input + usage.output_tokens * price.output) / 1e6
    + usage.web_search_requests * WEB_SEARCH_PRICE_USD;
}

const STOUT_TAG = /guinness|\bstout\b|murphy'?s|beamish/i;
const IRISH = /\birish\b|\bo'\w+|\bmulligans?\b|\bmolly malone|\bdubliner\b|\bshamrock\b|\bsl[aá]inte\b|\btemple bar\b|st\.? james'?s gate/i;

/**
 * A free verdict from OpenStreetMap alone, or null when the bar needs research.
 * OSM listing the stout on tap → yes; a recognisably Irish pub → likely.
 */
export function osmVerdict(candidate: Candidate): ResearchResult | null {
  const tags = candidate.tags;
  const taps = [tags.brewery, tags.beer, tags["drink:stout"] === "yes" ? "stout" : undefined].filter(Boolean).join(";");
  if (STOUT_TAG.test(taps)) {
    return { verdict: "yes", evidence_url: null, note: "OpenStreetMap lists the stout among this bar's beers." };
  }
  if (tags.cuisine?.toLowerCase().includes("irish") || IRISH.test(candidate.name)) {
    return { verdict: "likely", evidence_url: null, note: "An Irish pub, going by its OpenStreetMap name or tags." };
  }
  return null;
}

/** Budget mode: only these amenities are worth an AI call. */
export function shouldResearch(candidate: Candidate): boolean {
  return RESEARCH_AMENITIES.includes(candidate.tags.amenity ?? "");
}
