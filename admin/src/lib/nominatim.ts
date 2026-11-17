import "server-only";

// OpenStreetMap's Nominatim, for adding a bar by hand. Its usage policy (operations.osmfoundation.org/policies/nominatim):
// at most one request a second, an identifying User-Agent, no automated or bulk searches. The portal only searches
// when a person submits the search form, and waits between requests. The User-Agent names Splitsy, never a person.

const ENDPOINT = "https://nominatim.openstreetmap.org/search";
const USER_AGENT = "SplitsyFoundersPortal/1.0 (bar lookup by the Splitsy team)";
const MIN_GAP_MS = 1100;

let last = 0;
let queue: Promise<void> = Promise.resolve();

/** Waits its turn so two searches are never less than a second apart (one Railway instance). */
function throttle(): Promise<void> {
  const turn = queue.then(async () => {
    const wait = last + MIN_GAP_MS - Date.now();
    if (wait > 0) await new Promise((r) => setTimeout(r, wait));
    last = Date.now();
  });
  queue = turn.catch(() => undefined);
  return turn;
}

export interface Place {
  osmRef: string | null;
  name: string;
  address: string;
  lat: number;
  lng: number;
  country: string | null;
  kind: string;
  openingHours: string | null;
  servesFood: boolean | null;
}

interface Raw {
  osm_type?: string;
  osm_id?: number;
  lat: string;
  lon: string;
  name?: string;
  display_name: string;
  category?: string;
  type?: string;
  address?: Record<string, string>;
  extratags?: Record<string, string> | null;
}

function shortAddress(a: Record<string, string> | undefined, fallback: string): string {
  if (!a) return fallback;
  const street = [a.road ?? a.pedestrian ?? a.street, a.house_number].filter(Boolean).join(" ");
  const city = a.city ?? a.town ?? a.village ?? a.suburb ?? "";
  return [street, city].filter(Boolean).join(", ") || fallback;
}

function food(tags: Record<string, string> | null | undefined): boolean | null {
  if (!tags) return null;
  if (tags.food === "yes" || tags.kitchen === "yes" || tags.cuisine) return true;
  if (tags.food === "no") return false;
  return null;
}

export function toPlace(raw: Raw): Place {
  const type = raw.osm_type && raw.osm_id ? `${raw.osm_type}/${raw.osm_id}` : null;
  return {
    osmRef: type && /^(node|way|relation)\/\d+$/.test(type) ? type : null,
    name: raw.name || raw.display_name.split(",")[0],
    address: shortAddress(raw.address, raw.display_name.split(",").slice(1, 3).join(",").trim()),
    lat: Number(raw.lat),
    lng: Number(raw.lon),
    country: raw.address?.country_code ? raw.address.country_code.toUpperCase() : null,
    kind: [raw.category, raw.type].filter(Boolean).join(" · "),
    openingHours: raw.extratags?.opening_hours ?? null,
    servesFood: food(raw.extratags),
  };
}

/** Up to 8 places for a typed search, pubs and bars first. */
export async function searchPlaces(query: string): Promise<Place[]> {
  const q = query.trim().slice(0, 200);
  if (q.length < 3) return [];
  await throttle();
  const url = new URL(ENDPOINT);
  url.search = new URLSearchParams({
    q,
    format: "jsonv2",
    addressdetails: "1",
    extratags: "1",
    limit: "8",
    "accept-language": "en",
  }).toString();
  const response = await fetch(url, { headers: { "User-Agent": USER_AGENT, Accept: "application/json" }, cache: "no-store" });
  if (!response.ok) throw new Error(`nominatim_${response.status}`);
  const rows = (await response.json()) as Raw[];
  const places = rows.map(toPlace).filter((p) => Number.isFinite(p.lat) && Number.isFinite(p.lng));
  const barLike = (p: Place) => /pub|bar|biergarten|restaurant|cafe/.test(p.kind);
  return places.sort((a, b) => Number(barLike(b)) - Number(barLike(a)));
}
