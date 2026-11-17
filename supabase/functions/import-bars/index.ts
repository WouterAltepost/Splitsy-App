// import-bars: puts the bars that pour the stout on the map, cell by cell (docs/SPEC.md section 4.2).
//   { "action": "import_cells" }   → imports up to CELLS_PER_RUN queued cells from OpenStreetMap.
//   { "action": "research_cells" } → researches one imported cell with Claude, under the monthly cap.
//   { "action": "review_reports" } → checks one bar users reported as not pouring stout, under its own cap.
// Both are called by pg_cron every minute while there's work, and import_cells also right after the
// app queues a new cell (request_bar_cells). Not for clients: every request must carry the shared
// x-worker-secret (stored in Vault for pg_cron).

import { createClient, type SupabaseClient } from "@supabase/supabase-js";
import {
  CELLS_PER_RUN,
  MONTHLY_REPORT_CHECK_CAP_USD,
  MONTHLY_RESEARCH_CAP_USD,
  OVERPASS_TIMEOUT_MS,
  OVERPASS_URLS,
  OVERPASS_USER_AGENT,
  PRIOR_COUNTRIES,
  RUN_TIME_BUDGET_MS,
} from "./config.ts";
import { spendCap } from "../_shared/caps.ts";
import { type Cell, cellQuery, isAllowedCountry, parseArea, parseCandidates } from "./import.ts";
import { type ResearchCell, runCellResearch } from "./cell_research.ts";
import { checkReportedBar, researchCell } from "./claude.ts";
import { type ReportedBarRow, runReportCheck } from "./report_check.ts";
import type { UnknownCandidate } from "./research.ts";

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

/**
 * Tries each Overpass server once until one answers with complete JSON. The public servers are often
 * busy; the cell is then retried later with backoff (fail_bar_cell), so no long waits here.
 */
async function fetchOverpass(query: string, deadline: number): Promise<{ ok: true; json: unknown } | { ok: false; error: string }> {
  const attempts: string[] = [];
  for (const url of OVERPASS_URLS) {
    const left = deadline - Date.now();
    if (left < 5_000) break;
    const host = new URL(url).host;
    try {
      const response = await fetch(url, {
        method: "POST",
        headers: {
          "Content-Type": "application/x-www-form-urlencoded",
          "Accept": "application/json",
          "User-Agent": OVERPASS_USER_AGENT,
        },
        body: new URLSearchParams({ data: query }),
        signal: AbortSignal.timeout(Math.min(OVERPASS_TIMEOUT_MS, left)),
      });
      if (!response.ok) {
        attempts.push(`${host}: ${response.status}`);
        await response.body?.cancel();
        continue;
      }
      const body = await response.json();
      // A query that ran out of time still answers 200, with a "remark" and partial data.
      if (typeof body?.remark === "string" && /error|timed out/i.test(body.remark)) {
        attempts.push(`${host}: ${body.remark.slice(0, 80)}`);
        continue;
      }
      return { ok: true, json: body };
    } catch (e) {
      attempts.push(`${host}: ${e instanceof Error ? e.message : String(e)}`);
    }
  }
  return { ok: false, error: attempts.join("; ") || "out of time" };
}

async function importCells(admin: SupabaseClient): Promise<Response> {
  const deadline = Date.now() + RUN_TIME_BUDGET_MS;
  const { data: claimed, error: claimError } = await admin.rpc("claim_bar_cells", { n: CELLS_PER_RUN });
  if (claimError) throw claimError;
  const cells = (claimed ?? []) as Cell[];

  const results = [];
  for (const cell of cells) {
    const overpass = Date.now() < deadline - 5_000
      ? await fetchOverpass(cellQuery(cell), deadline)
      : { ok: false as const, error: "out of time this run" };
    if (!overpass.ok) {
      await admin.rpc("fail_bar_cell", { cell_id: cell.id, error: overpass.error });
      results.push({ cell: cell.id, status: "retry", error: overpass.error });
      continue;
    }

    const area = parseArea(overpass.json);
    // No country means no land area around the centre (sea, or a gap in OSM); the rough Europe box
    // already let the cell through, so it's treated as in the region.
    const inRegion = area.country === null || isAllowedCountry(area.country);
    const candidates = inRegion ? parseCandidates(overpass.json, cell, area.country) : [];
    const wantsResearch = !(area.country && PRIOR_COUNTRIES.includes(area.country));
    const { data: stored, error: storeError } = await admin.rpc("store_cell_import", {
      cell_id: cell.id,
      country: area.country,
      label: area.label,
      candidates,
      in_region: inRegion,
      wants_research: wantsResearch,
    });
    if (storeError) {
      console.error(`store_cell_import failed for ${cell.id}:`, storeError);
      await admin.rpc("fail_bar_cell", { cell_id: cell.id, error: storeError.message });
      results.push({ cell: cell.id, status: "retry", error: storeError.message });
      continue;
    }
    results.push({ cell: cell.id, status: inRegion ? "done" : "out_of_region", country: area.country, ...stored });
  }
  return json({ imported: results });
}

async function researchCells(admin: SupabaseClient): Promise<Response> {
  const result = await runCellResearch({
    capUsd: await spendCap(admin, "cell_research", MONTHLY_RESEARCH_CAP_USD),
    async claimCell() {
      const { data, error } = await admin.rpc("claim_research_cell");
      if (error) throw error;
      return ((data ?? []) as ResearchCell[])[0] ?? null;
    },
    async reserve(amountUsd, capUsd) {
      const { data, error } = await admin.rpc("reserve_paid_spend", { kind: "cell_research", amount_usd: amountUsd, cap_usd: capUsd });
      if (error) throw error;
      return (data as string | null) ?? null;
    },
    async settle(month, reservedUsd, actualUsd) {
      const { error } = await admin.rpc("settle_paid_spend", {
        kind: "cell_research",
        month,
        reserved_usd: reservedUsd,
        actual_usd: Number(actualUsd.toFixed(4)),
      });
      if (error) throw error;
    },
    async unknownCandidates(cellId) {
      const { data, error } = await admin.from("bar_candidates").select("osm_ref, name, address, tags")
        .eq("cell", cellId).eq("status", "unknown").limit(1000);
      if (error) throw error;
      return (data ?? []) as UnknownCandidate[];
    },
    research: researchCell,
    async finishCandidate(ref, verdict, evidenceUrl, note, model) {
      const { error } = await admin.rpc("finish_bar_candidate", {
        ref,
        verdict,
        evidence_url: evidenceUrl,
        evidence_note: note,
        model,
        // The cost is counted per cell in paid_usage.
        usage: { cost_usd: 0, via: "cell_research" },
      });
      if (error) throw error;
    },
    async finishCell(cellId, outcome, note) {
      const { error } = await admin.rpc("finish_cell_research", { cell_id: cellId, outcome, note });
      if (error) throw error;
    },
  });
  return json(result);
}

async function reviewReports(admin: SupabaseClient): Promise<Response> {
  const result = await runReportCheck({
    capUsd: await spendCap(admin, "bar_report_check", MONTHLY_REPORT_CHECK_CAP_USD),
    async claim() {
      const { data, error } = await admin.rpc("claim_bar_report_check");
      if (error) throw error;
      return ((data ?? []) as ReportedBarRow[])[0] ?? null;
    },
    async reserve(amountUsd, capUsd) {
      const { data, error } = await admin.rpc("reserve_paid_spend", { kind: "bar_report_check", amount_usd: amountUsd, cap_usd: capUsd });
      if (error) throw error;
      return (data as string | null) ?? null;
    },
    async settle(month, reservedUsd, actualUsd) {
      const { error } = await admin.rpc("settle_paid_spend", {
        kind: "bar_report_check",
        month,
        reserved_usd: reservedUsd,
        actual_usd: Number(actualUsd.toFixed(4)),
      });
      if (error) throw error;
    },
    check: checkReportedBar,
    async finish(barId, status, check, model, costUsd) {
      const { error } = await admin.rpc("finish_bar_report_check", {
        bar_id: barId,
        status,
        verdict: check?.verdict ?? null,
        confidence: check?.confidence ?? null,
        evidence_url: check?.evidence_url ?? null,
        note: check?.note ?? null,
        model,
        cost_usd: Number(costUsd.toFixed(4)),
      });
      if (error) throw error;
    },
  });
  return json(result);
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
    case "import_cells":
      return await importCells(admin);
    case "research_cells":
      return await researchCells(admin);
    case "review_reports":
      return await reviewReports(admin);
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
