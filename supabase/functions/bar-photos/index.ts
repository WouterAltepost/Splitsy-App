// bar-photos: photos of a bar, inside and out, from Google Places (feedback round 2). The API key stays here.
//
// POST { "bar_id": uuid }           -> { photos: [{ name, width, height, author, author_uri }], source }
// POST { "photo_name": "places/…" } -> { uri }   (a short-lived image URL that carries no key)
//
// Google's terms allow storing the place ID, so it's kept on the bar; photo names and images aren't stored.
// Every paid call is counted against a monthly cap (config.ts); past a cap this returns no photos instead of
// spending money, and the app shows Apple's street view alone.

import { createClient, type SupabaseClient } from "@supabase/supabase-js";
import {
  MATCH_RADIUS_M,
  MAX_PHOTOS,
  MONTHLY_DETAILS_CAP,
  MONTHLY_PHOTO_CAP,
  MONTHLY_SEARCH_CAP,
  PHOTO_MAX_WIDTH,
} from "./config.ts";

const PLACES = "https://places.googleapis.com/v1";
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const PHOTO_NAME = /^places\/[A-Za-z0-9_-]{1,300}\/photos\/[A-Za-z0-9_-]{1,1000}$/;

type Admin = SupabaseClient;

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });
}

function error(status: number, code: string, message: string): Response {
  return json({ error: code, message }, status);
}

/** Counts one call against this month's cap. False: the cap is reached, don't call Google. */
async function claim(admin: Admin, kind: "search" | "details" | "photo", cap: number): Promise<boolean> {
  const { data, error: rpcError } = await admin.rpc("claim_google_call", { kind, cap });
  if (rpcError) {
    console.error(`claim_google_call(${kind}) failed: ${rpcError.message}`);
    return false;
  }
  return data === true;
}

function distanceM(lat1: number, lng1: number, lat2: number, lng2: number): number {
  const r = 6_371_000;
  const toRad = (d: number) => (d * Math.PI) / 180;
  const dLat = toRad(lat2 - lat1);
  const dLng = toRad(lng2 - lng1);
  const a = Math.sin(dLat / 2) ** 2 + Math.cos(toRad(lat1)) * Math.cos(toRad(lat2)) * Math.sin(dLng / 2) ** 2;
  return 2 * r * Math.asin(Math.sqrt(a));
}

/** The bar's Google place ID: stored, or found once by name near the bar. "" when Google has no match. */
async function placeId(
  admin: Admin,
  key: string,
  bar: { id: string; name: string; lat: number; lng: number; google_place_id: string | null },
): Promise<string | null> {
  if (bar.google_place_id !== null) return bar.google_place_id;
  if (!(await claim(admin, "search", MONTHLY_SEARCH_CAP))) return null;

  const response = await fetch(`${PLACES}/places:searchText`, {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      "X-Goog-Api-Key": key,
      // IDs and location only: the cheapest search.
      "X-Goog-FieldMask": "places.id,places.location",
    },
    body: JSON.stringify({
      textQuery: bar.name,
      maxResultCount: 3,
      locationBias: { circle: { center: { latitude: bar.lat, longitude: bar.lng }, radius: MATCH_RADIUS_M } },
    }),
  });
  if (!response.ok) {
    console.error(`searchText for ${bar.id} failed: ${response.status} ${await response.text()}`);
    return null;
  }
  const body = await response.json() as { places?: { id: string; location?: { latitude: number; longitude: number } }[] };
  const match = (body.places ?? []).find((p) =>
    p.location && distanceM(bar.lat, bar.lng, p.location.latitude, p.location.longitude) <= MATCH_RADIUS_M
  );
  const id = match?.id ?? "";
  await admin.from("bars").update({ google_place_id: id }).eq("id", bar.id);
  return id;
}

async function listPhotos(admin: Admin, key: string, barId: string): Promise<Response> {
  const { data: bar, error: barError } = await admin
    .from("bars").select("id, name, lat, lng, google_place_id").eq("id", barId).maybeSingle();
  if (barError) return error(500, "lookup_failed", "Couldn't load the bar. Try again.");
  if (!bar) return error(404, "not_found", "That bar isn't on the map.");

  const id = await placeId(admin, key, bar);
  if (!id) return json({ photos: [], source: id === "" ? "no_match" : "unavailable" });
  if (!(await claim(admin, "details", MONTHLY_DETAILS_CAP))) return json({ photos: [], source: "cap_reached" });

  const response = await fetch(`${PLACES}/places/${encodeURIComponent(id)}`, {
    headers: { "X-Goog-Api-Key": key, "X-Goog-FieldMask": "photos" },
  });
  if (!response.ok) {
    console.error(`details for ${barId} failed: ${response.status} ${await response.text()}`);
    // A place ID can go stale; search again next time.
    if (response.status === 404) await admin.from("bars").update({ google_place_id: null }).eq("id", barId);
    return json({ photos: [], source: "unavailable" });
  }
  const body = await response.json() as {
    photos?: { name: string; widthPx: number; heightPx: number; authorAttributions?: { displayName?: string; uri?: string }[] }[];
  };
  const photos = (body.photos ?? []).slice(0, MAX_PHOTOS).map((p) => ({
    name: p.name,
    width: p.widthPx,
    height: p.heightPx,
    author: p.authorAttributions?.[0]?.displayName ?? null,
    author_uri: p.authorAttributions?.[0]?.uri ?? null,
  }));
  return json({ photos, source: "google" });
}

async function photoURI(admin: Admin, key: string, name: string): Promise<Response> {
  if (!(await claim(admin, "photo", MONTHLY_PHOTO_CAP))) return error(429, "cap_reached", "No more photos this month.");
  const url = `${PLACES}/${name}/media?maxWidthPx=${PHOTO_MAX_WIDTH}&skipHttpRedirect=true`;
  const response = await fetch(url, { headers: { "X-Goog-Api-Key": key } });
  if (!response.ok) {
    console.error(`photo media failed: ${response.status} ${await response.text()}`);
    return error(502, "photo_failed", "Couldn't load that photo.");
  }
  const body = await response.json() as { photoUri?: string };
  if (!body.photoUri) return error(502, "photo_failed", "Couldn't load that photo.");
  return json({ uri: body.photoUri });
}

async function handle(req: Request): Promise<Response> {
  if (req.method !== "POST") return error(405, "method_not_allowed", "Use POST");

  const admin = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  // The function checks the JWT itself (verify_jwt = false in config.toml), like score-scan.
  const jwt = req.headers.get("Authorization")?.replace(/^Bearer\s+/i, "");
  if (!jwt) return error(401, "unauthorized", "Sign in first");
  const { data: auth, error: authError } = await admin.auth.getUser(jwt);
  if (authError || !auth.user) return error(401, "unauthorized", "Sign in first");

  const key = Deno.env.get("GOOGLE_PLACES_API_KEY");
  if (!key) return json({ photos: [], source: "not_configured" });

  let body: { bar_id?: unknown; photo_name?: unknown };
  try {
    body = await req.json();
  } catch {
    return error(400, "bad_request", "Send JSON");
  }
  if (typeof body.photo_name === "string") {
    if (!PHOTO_NAME.test(body.photo_name)) return error(400, "bad_request", "Unknown photo");
    return await photoURI(admin, key, body.photo_name);
  }
  if (typeof body.bar_id === "string" && UUID.test(body.bar_id)) {
    return await listPhotos(admin, key, body.bar_id.toLowerCase());
  }
  return error(400, "bad_request", "Send bar_id or photo_name");
}

Deno.serve(async (req) => {
  try {
    return await handle(req);
  } catch (e) {
    console.error("bar-photos failed:", e);
    return error(500, "internal_error", "Something went wrong. Try again.");
  }
});
