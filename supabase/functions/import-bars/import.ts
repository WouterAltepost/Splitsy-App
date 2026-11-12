// Pure logic for importing a map cell from OpenStreetMap: the Overpass query, parsing, the area's
// country and name, and the free verdicts. No I/O, so it's unit-tested in import_test.ts.

import { ALLOWED_COUNTRIES, OSM_AMENITIES, OVERPASS_QUERY_TIMEOUT_S, PRIOR_COUNTRIES, PRIOR_EXCLUDED_OPERATORS } from "./config.ts";

export interface Cell {
  id: string;
  min_lat: number;
  min_lng: number;
  max_lat: number;
  max_lng: number;
}

export type FreeVerdict = "yes" | "likely" | "unknown";

/** One OSM pub or bar, as sent to store_cell_import. */
export interface Candidate {
  osm_ref: string;
  name: string;
  address: string | null;
  lat: number;
  lng: number;
  tags: Record<string, string>;
  verdict: FreeVerdict;
  note: string;
}

/** The area a cell lies in, from Overpass is_in. */
export interface CellArea {
  country: string | null;
  label: string | null;
}

/** OSM tags worth keeping: they help the research and cost nothing. */
const KEPT_TAGS = [
  "amenity", "brewery", "beer", "drink:stout", "cuisine", "theme", "pub", "micropub", "operator", "brand",
  "website", "contact:website", "opening_hours", "outdoor_seating", "addr:street",
  // Seeds for the food and live music map filters (place_candidate_bar).
  "food", "kitchen", "live_music",
];

interface OverpassElement {
  type: string;
  id: number;
  lat?: number;
  lon?: number;
  center?: { lat: number; lon: number };
  tags?: Record<string, string>;
}

const round = (n: number) => Number(n.toFixed(6));

/**
 * One query per cell: its named pubs, bars and beer gardens, then the administrative areas around
 * the cell's centre (for the country code and the town name).
 */
export function cellQuery(cell: Cell): string {
  const box = `${round(cell.min_lat)},${round(cell.min_lng)},${round(cell.max_lat)},${round(cell.max_lng)}`;
  const centerLat = round((cell.min_lat + cell.max_lat) / 2);
  const centerLng = round((cell.min_lng + cell.max_lng) / 2);
  return `[out:json][timeout:${OVERPASS_QUERY_TIMEOUT_S}];
nwr["amenity"~"^(${OSM_AMENITIES.join("|")})$"]["name"](${box});
out tags center;
is_in(${centerLat},${centerLng})->.a;
area.a["boundary"="administrative"]["admin_level"~"^(2|4|5|6|7|8|9|10)$"];
out tags;`;
}

export function buildAddress(tags: Record<string, string>): string | null {
  const street = [tags["addr:street"], tags["addr:housenumber"]].filter(Boolean).join(" ");
  const parts = [street, tags["addr:city"]].filter((part) => part && part.trim().length > 0);
  return parts.length > 0 ? parts.join(", ").slice(0, 300) : null;
}

/** Town names by preference: municipality first, then smaller and larger units. */
const LABEL_LEVELS = ["8", "7", "9", "10", "6", "5", "4"];

/** The country code and a readable area name from the is_in areas in an Overpass answer. */
export function parseArea(json: unknown): CellArea {
  const elements = (json as { elements?: OverpassElement[] })?.elements;
  const areas = (Array.isArray(elements) ? elements : []).filter((e) => e?.type === "area" && e.tags);
  const countryArea = areas.find((a) => a.tags!["admin_level"] === "2");
  const code = countryArea?.tags?.["ISO3166-1:alpha2"] ?? countryArea?.tags?.["ISO3166-1"] ?? null;
  const country = code && /^[A-Z]{2}$/.test(code) ? code : null;

  let town: string | null = null;
  for (const level of LABEL_LEVELS) {
    const area = areas.find((a) => a.tags!["admin_level"] === level && a.tags!["name"]);
    if (area) {
      town = area.tags!["name:en"] ?? area.tags!["name"];
      break;
    }
  }
  const countryName = countryArea?.tags?.["name:en"] ?? countryArea?.tags?.["name"] ?? null;
  const label = [town, countryName].filter(Boolean).join(", ").slice(0, 200) || null;
  return { country, label };
}

export function isAllowedCountry(country: string | null): boolean {
  return country !== null && ALLOWED_COUNTRIES.includes(country);
}

const STOUT = /guinness|\bstout\b|murphy'?s|beamish/i;
const IRISH = /\birish\b|\bo'\w+|\bmulligans?\b|\bmolly malone|\bdubliner\b|\bshamrock\b|\bsl[aá]inte\b|\btemple bar\b|st\.? james'?s gate/i;
const PRIOR_NOTE: Record<string, string> = {
  IE: "Most pubs in Ireland pour stout.",
  GB: "Most pubs in the UK pour stout.",
};

/**
 * The free verdict from OpenStreetMap alone (full tags, before trimming):
 * the stout in any tag → yes; a recognisably Irish pub → likely; the country prior → likely.
 */
export function freeVerdict(name: string, tags: Record<string, string>, country: string | null): { verdict: FreeVerdict; note: string } {
  for (const [key, value] of Object.entries(tags)) {
    if (key === "name" || key.startsWith("name:") || /^(no|false)$/i.test(value)) continue;
    if (STOUT.test(key) || STOUT.test(value)) {
      return { verdict: "yes", note: "OpenStreetMap lists the stout at this bar." };
    }
  }
  const irishTag = [tags.cuisine, tags.theme, tags.pub].some((v) => v?.toLowerCase().includes("irish"));
  if (irishTag || IRISH.test(name)) {
    return { verdict: "likely", note: "An Irish pub, going by its OpenStreetMap name or tags." };
  }
  if (country && PRIOR_COUNTRIES.includes(country) && tags.amenity === "pub") {
    const tied = [tags.brewery, tags.operator, tags.brand].some((v) => v && PRIOR_EXCLUDED_OPERATORS.test(v));
    if (!tied && tags.micropub !== "yes") {
      return { verdict: "likely", note: PRIOR_NOTE[country] ?? "Most pubs in this country pour stout." };
    }
  }
  return { verdict: "unknown", note: "No free signal." };
}

/**
 * Overpass JSON → candidates whose position lies inside the cell (a way crossing the edge belongs
 * to the cell its centre is in). Skips elements without a name or a position.
 */
export function parseCandidates(json: unknown, cell: Cell, country: string | null): Candidate[] {
  const elements = (json as { elements?: OverpassElement[] })?.elements;
  const seen = new Set<string>();
  const candidates: Candidate[] = [];
  for (const element of Array.isArray(elements) ? elements : []) {
    if (!["node", "way", "relation"].includes(element?.type)) continue;
    const tags = element.tags ?? {};
    const name = tags.name?.replace(/\s+/g, " ").trim();
    const lat = element.lat ?? element.center?.lat;
    const lng = element.lon ?? element.center?.lon;
    if (!name || name.length > 120 || lat === undefined || lng === undefined) continue;
    if (lat < cell.min_lat || lat >= cell.max_lat || lng < cell.min_lng || lng >= cell.max_lng) continue;
    const osmRef = `${element.type}/${element.id}`;
    if (seen.has(osmRef)) continue;
    seen.add(osmRef);
    const { verdict, note } = freeVerdict(name, tags, country);
    candidates.push({
      osm_ref: osmRef,
      name,
      address: buildAddress(tags),
      lat,
      lng,
      tags: Object.fromEntries(KEPT_TAGS.filter((key) => tags[key]).map((key) => [key, tags[key].slice(0, 200)])),
      verdict,
      note,
    });
  }
  return candidates;
}
