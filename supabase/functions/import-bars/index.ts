// import-bars: puts the bars that pour the stout on the map (docs/SPEC.md section 4.2).
//   { "action": "import", "area": "amsterdam" }  → OpenStreetMap pubs and bars become pending candidates.
//   { "action": "research" }                     → researches a small batch; pg_cron calls this every minute.
// Not for clients: every request must carry the shared x-worker-secret (stored in Vault for pg_cron).

import { createClient, type SupabaseClient } from "@supabase/supabase-js";
import { AREAS, MAX_RESEARCH_PER_DAY, OVERPASS_URL, OVERPASS_USER_AGENT, RESEARCH_BATCH_SIZE } from "./config.ts";
import { type Candidate, estimatedCost, overpassQuery, parseOverpass } from "./import.ts";
import { research } from "./research.ts";

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });
}

/** Constant-time comparison, so the secret can't be guessed byte by byte. */
function sameSecret(given: string, expected: string): boolean {
  const a = new TextEncoder().encode(given);
  const b = new TextEncoder().encode(expected);
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a[i] ^ b[i];
  return diff === 0;
}

async function importArea(admin: SupabaseClient, areaKey: string): Promise<Response> {
  const area = AREAS[areaKey];
  if (!area) return json({ error: "unknown_area", areas: Object.keys(AREAS) }, 400);

  const response = await fetch(OVERPASS_URL, {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded", "User-Agent": OVERPASS_USER_AGENT },
    body: new URLSearchParams({ data: overpassQuery(area.overpassArea) }),
  });
  if (!response.ok) return json({ error: "overpass_failed", status: response.status }, 502);

  const candidates = parseOverpass(await response.json(), areaKey);
  // Known candidates keep their research state; only new ones are added.
  for (let i = 0; i < candidates.length; i += 200) {
    const { error } = await admin.from("bar_candidates")
      .upsert(candidates.slice(i, i + 200), { onConflict: "osm_ref", ignoreDuplicates: true });
    if (error) throw error;
  }
  const { count } = await admin.from("bar_candidates").select("osm_ref", { count: "exact", head: true })
    .eq("area", areaKey).eq("status", "pending");
  return json({ area: areaKey, found: candidates.length, pending: count ?? 0 });
}

async function researchBatch(admin: SupabaseClient): Promise<Response> {
  const startOfDay = new Date();
  startOfDay.setUTCHours(0, 0, 0, 0);
  const { count: today, error: countError } = await admin.from("bar_candidates")
    .select("osm_ref", { count: "exact", head: true })
    .gte("researched_at", startOfDay.toISOString());
  if (countError) throw countError;
  if ((today ?? 0) >= MAX_RESEARCH_PER_DAY) return json({ skipped: "daily_cap", researched_today: today });

  const { data: claimed, error: claimError } = await admin.rpc("claim_bar_candidates", { n: RESEARCH_BATCH_SIZE });
  if (claimError) throw claimError;
  const batch = (claimed ?? []) as Candidate[];

  const results = await Promise.all(batch.map(async (candidate) => {
    const area = AREAS[candidate.area] ?? { label: candidate.area, country: "" };
    try {
      const outcome = await research(candidate, area);
      const { error } = await admin.rpc("finish_bar_candidate", {
        ref: candidate.osm_ref,
        verdict: outcome.result.verdict,
        evidence_url: outcome.result.evidence_url,
        evidence_note: outcome.result.note,
        model: outcome.model,
        usage: { ...outcome.usage, cost_usd: Number(estimatedCost(outcome.usage).toFixed(4)) },
      });
      if (error) throw error;
      return { ref: candidate.osm_ref, verdict: outcome.result.verdict };
    } catch (e) {
      const message = e instanceof Error ? e.message : String(e);
      console.error(`research failed for ${candidate.osm_ref}: ${message}`);
      await admin.rpc("finish_bar_candidate", {
        ref: candidate.osm_ref,
        verdict: "error",
        evidence_url: null,
        evidence_note: null,
        model: null,
        usage: null,
        error: message,
      });
      return { ref: candidate.osm_ref, verdict: "error" };
    }
  }));
  return json({ researched: results });
}

async function handle(req: Request): Promise<Response> {
  if (req.method !== "POST") return json({ error: "method_not_allowed" }, 405);
  const expected = Deno.env.get("IMPORT_WORKER_SECRET");
  const given = req.headers.get("x-worker-secret") ?? "";
  if (!expected || !sameSecret(given, expected)) return json({ error: "unauthorized" }, 401);

  const admin = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, {
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const body = await req.json().catch(() => ({}));
  switch (body.action) {
    case "import":
      return await importArea(admin, String(body.area ?? ""));
    case "research":
      return await researchBatch(admin);
    default:
      return json({ error: "invalid_action" }, 400);
  }
}

Deno.serve(async (req) => {
  try {
    return await handle(req);
  } catch (e) {
    console.error("import-bars failed:", e);
    return json({ error: "internal_error" }, 500);
  }
});
