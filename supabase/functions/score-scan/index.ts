// score-scan: measure a pint photo with Claude, score it in code and store the scan (docs/SPEC.md section 8).
// Only this function writes `scans`; it uses the service role, after checking the caller's JWT itself.

import { createClient, type SupabaseClient } from "@supabase/supabase-js";
import { BAR_RADIUS_M, MAX_ATTEMPTS_PER_NIGHT, MONTHLY_SCAN_CAP_USD, SCAN_RESERVE_USD } from "./config.ts";
import { spendCap } from "../_shared/caps.ts";
import { BUILDS_WITHOUT_UPDATE_SCREEN, buildFromUserAgent, outdatedVersion, UPDATE_REQUIRED_MESSAGE } from "./app_version.ts";
import { MeasureError, measure, scoringModel } from "./measure.ts";
import {
  attemptsLeft,
  cooldownUntil,
  displayFor,
  haversineM,
  isValidTimeZone,
  libraryPhotoProblem,
  nextMonthStart,
  nightKey,
  parseExemptUserIds,
  parseTakenAt,
  type PhotoSource,
  photoSource,
  rateLimit,
  score,
  validate,
} from "./score.ts";

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

interface ScoreRequest {
  client_scan_id: string;
  photo_path: string;
  bar_id: string | null;
  lat: number | null;
  lng: number | null;
  timezone: string;
  /** "library" for a photo picked from the library; older builds send nothing (treated as camera). */
  source: PhotoSource;
  /** A library photo's capture date, read by the phone. */
  taken_at: Date | null;
}

type ScanRow = Record<string, unknown> & {
  id: string;
  user_id: string;
  status: "scored" | "rejected" | "failed";
  offset_ratio: number | null;
  direction: "on" | "above" | "below" | null;
  tier: "perfect" | "excellent" | "good" | "decent" | "miss" | null;
};

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });
}

function error(status: number, code: string, message: string): Response {
  return json({ error: code, message }, status);
}

/** The minimum app version from the portal; null (stop nobody) when it can't be read. */
async function minimumAppVersion(admin: SupabaseClient): Promise<string | null> {
  const { data, error } = await admin.rpc("min_app_version");
  if (error || typeof data !== "string") {
    console.error("min_app_version failed", error?.message);
    return null;
  }
  return data;
}

function isNumberOrNull(value: unknown): value is number | null {
  return value === null || (typeof value === "number" && Number.isFinite(value));
}

function parseRequest(body: Record<string, unknown>): ScoreRequest | null {
  const { client_scan_id, photo_path, timezone } = body;
  const bar_id = body.bar_id ?? null;
  const lat = body.lat ?? null;
  const lng = body.lng ?? null;
  if (typeof client_scan_id !== "string" || !UUID.test(client_scan_id)) return null;
  if (typeof photo_path !== "string" || typeof timezone !== "string") return null;
  if (bar_id !== null && (typeof bar_id !== "string" || !UUID.test(bar_id))) return null;
  if (!isNumberOrNull(lat) || !isNumberOrNull(lng) || (lat === null) !== (lng === null)) return null;
  return {
    client_scan_id: client_scan_id.toLowerCase(),
    photo_path,
    bar_id: bar_id?.toLowerCase() ?? null,
    lat,
    lng,
    timezone,
    source: photoSource(body.source),
    taken_at: parseTakenAt(body.taken_at),
  };
}

function displayForRow(row: ScanRow) {
  if (row.status !== "scored" || row.offset_ratio === null || !row.direction || !row.tier) return null;
  return displayFor({ r: row.offset_ratio, direction: row.direction, tier: row.tier });
}

/** Last scored scan and tonight's attempts, for the rate limits. */
async function usage(admin: SupabaseClient, userId: string, tonight: string) {
  const [last, attempts] = await Promise.all([
    admin.from("scans").select("created_at").eq("user_id", userId).eq("status", "scored")
      .order("created_at", { ascending: false }).limit(1).maybeSingle(),
    admin.from("scans").select("id", { count: "exact", head: true }).eq("user_id", userId).eq("night_key", tonight),
  ]);
  if (last.error) throw last.error;
  if (attempts.error) throw attempts.error;
  return {
    lastScoredAt: last.data ? new Date(last.data.created_at as string) : null,
    attemptsTonight: attempts.count ?? 0,
  };
}

/** When the monthly cap leaves no room for one more scan: the time scoring resumes, else null. */
async function pausedUntil(admin: SupabaseClient, now: Date): Promise<Date | null> {
  const month = new Date(Date.UTC(now.getUTCFullYear(), now.getUTCMonth(), 1)).toISOString().slice(0, 10);
  const { data, error } = await admin.from("paid_usage").select("cost_usd").eq("month", month).eq("kind", "scan").maybeSingle();
  if (error) throw error;
  const spent = Number(data?.cost_usd ?? 0);
  return spent + SCAN_RESERVE_USD > await spendCap(admin, "scan", MONTHLY_SCAN_CAP_USD) ? nextMonthStart(now) : null;
}

/** Reserves one scan's worst case under the monthly cap. Returns the month to settle against, or null at the cap. */
async function reserveScan(admin: SupabaseClient): Promise<string | null> {
  const { data, error } = await admin.rpc("reserve_paid_spend", {
    kind: "scan",
    amount_usd: SCAN_RESERVE_USD,
    cap_usd: await spendCap(admin, "scan", MONTHLY_SCAN_CAP_USD),
  });
  if (error) throw error;
  return (data as string | null) ?? null;
}

/** Replaces the reservation with the real cost. A failure is logged, never shown to the user. */
async function settleScan(admin: SupabaseClient, month: string, actual: number) {
  const { error } = await admin.rpc("settle_paid_spend", {
    kind: "scan",
    month,
    reserved_usd: SCAN_RESERVE_USD,
    actual_usd: Math.round(actual * 10_000) / 10_000,
  });
  if (error) console.error(`settling scan spend failed: ${error.message}`);
}

/** Inserts a new row, or overwrites the failed row being retried. Returns the stored row. */
async function save(admin: SupabaseClient, existing: ScanRow | null, row: Record<string, unknown>): Promise<ScanRow> {
  const query = existing
    ? admin.from("scans").update({ ...row, created_at: new Date().toISOString() }).eq("id", existing.id)
    : admin.from("scans").insert(row);
  const { data, error } = await query.select().single();
  if (error) throw error;
  return data as ScanRow;
}

async function handle(req: Request): Promise<Response> {
  if (req.method !== "POST") return error(405, "method_not_allowed", "Use POST");

  const supabaseUrl = Deno.env.get("SUPABASE_URL")!;
  const admin = createClient(supabaseUrl, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  // 1. Who's calling.
  const jwt = req.headers.get("Authorization")?.replace(/^Bearer\s+/i, "");
  if (!jwt) return error(401, "unauthorized", "Sign in first");
  const { data: auth, error: authError } = await admin.auth.getUser(jwt);
  if (authError || !auth.user) return error(401, "unauthorized", "Sign in first");
  const userId = auth.user.id.toLowerCase();
  const isExempt = parseExemptUserIds(Deno.env.get("RATE_LIMIT_EXEMPT_USER_IDS")).has(userId);

  let body: Record<string, unknown>;
  try {
    body = await req.json();
  } catch {
    return error(400, "invalid_request", "Body must be JSON");
  }
  const now = new Date();

  // Preflight: what the scanner shows before a photo is taken.
  if (body.preflight === true) {
    const timeZone = typeof body.timezone === "string" && isValidTimeZone(body.timezone) ? body.timezone : "UTC";
    const { lastScoredAt, attemptsTonight } = await usage(admin, userId, nightKey(now, timeZone));
    const until = cooldownUntil(lastScoredAt);
    const paused = await pausedUntil(admin, now);
    return json({
      cooldown_until: !isExempt && until && until > now ? until.toISOString() : null,
      attempts_left: isExempt ? MAX_ATTEMPTS_PER_NIGHT : attemptsLeft(attemptsTonight),
      scoring_paused_until: paused?.toISOString() ?? null,
    });
  }

  const request = parseRequest(body);
  if (!request) return error(400, "invalid_request", "Missing or malformed fields");
  if (!isValidTimeZone(request.timezone)) return error(400, "invalid_timezone", "Unknown time zone");
  if (request.photo_path !== `scans/${userId}/${request.client_scan_id}.jpg`) {
    return error(403, "photo_not_owned", "photo_path must be scans/<your user id>/<client_scan_id>.jpg");
  }

  // 2. Idempotency. A failed scan is scored again in place; anything else is returned as it was.
  const { data: found, error: findError } = await admin.from("scans").select().eq("client_scan_id", request.client_scan_id).maybeSingle();
  if (findError) throw findError;
  const existing = found as ScanRow | null;
  if (existing && existing.user_id !== userId) return error(409, "client_scan_id_taken", "That scan id belongs to someone else");

  const tonight = nightKey(now, request.timezone);
  const { lastScoredAt, attemptsTonight } = await usage(admin, userId, tonight);
  if (existing && existing.status !== "failed") {
    return json({ scan: existing, display: displayForRow(existing), cooldown_until: cooldownUntil(lastScoredAt)?.toISOString() ?? null });
  }

  // 3b. 1.0.0 and 1.1.0 have no update screen: past the minimum version they can't score, and say why. Nothing is
  // stored or counted, and a fresh photo is removed again.
  const build = buildFromUserAgent(req.headers.get("user-agent"));
  if (build !== null && BUILDS_WITHOUT_UPDATE_SCREEN[build]) {
    const outdated = outdatedVersion(build, await minimumAppVersion(admin));
    if (outdated) {
      if (!existing) await admin.storage.from("scans").remove([request.photo_path.replace(/^scans\//, "")]);
      console.log(`update_required: build ${build} (${outdated})`);
      return error(426, "update_required", UPDATE_REQUIRED_MESSAGE);
    }
  }

  // 4. Rate limits. A retried failed scan is already counted in tonight's attempts.
  const limit = isExempt ? null : rateLimit({
    now,
    timeZone: request.timezone,
    lastScoredAt,
    attemptsTonight: existing ? attemptsTonight - 1 : attemptsTonight,
  });
  if (limit) return json({ retry_after_seconds: limit.retryAfterSeconds, reason: limit.reason }, 429);

  // 3. The photo must exist in the caller's folder.
  const objectKey = request.photo_path.replace(/^scans\//, "");
  const { data: photo, error: photoError } = await admin.storage.from("scans").download(objectKey);
  if (photoError || !photo) return error(404, "photo_not_found", "Upload the photo before scoring it");

  // 5. At the bar?
  let bar: { id: string; lat: number; lng: number; status: string; pending_review: boolean; created_by: string | null } | null = null;
  if (request.bar_id) {
    const { data, error: barError } = await admin.from("bars").select("id, lat, lng, status, pending_review, created_by")
      .eq("id", request.bar_id).maybeSingle();
    if (barError) throw barError;
    // A suggested bar still in review only exists for the person who suggested it.
    if (!data || (data.pending_review && data.created_by !== userId)) return error(400, "unknown_bar", "That bar doesn't exist");
    bar = data;
  }
  const distance = bar && request.lat !== null && request.lng !== null
    ? haversineM(request.lat, request.lng, bar.lat, bar.lng)
    : null;
  // At a bar still in review the split waits: approve_suggested_bar sets at_bar from the stored distance.
  const atBar = distance !== null && distance <= BAR_RADIUS_M && !bar?.pending_review;

  const base = {
    client_scan_id: request.client_scan_id,
    user_id: userId,
    bar_id: bar?.id ?? null,
    photo_path: request.photo_path,
    lat: request.lat,
    lng: request.lng,
    distance_to_bar_m: distance,
    at_bar: atBar,
    timezone: request.timezone,
    night_key: tonight,
    photo_source: body.source === undefined ? null : request.source,
    photo_taken_at: request.taken_at?.toISOString() ?? null,
  };
  const clearedResult = {
    reject_reason: null,
    mode: null,
    measurements: null,
    offset_ratio: null,
    direction: null,
    score: null,
    tier: null,
  };

  // 5b. A library photo must be recent (phase 11). Rejected without a model call, so it costs nothing.
  const photoProblem = libraryPhotoProblem(request.source, request.taken_at, now);
  if (photoProblem) {
    const rejected = await save(admin, existing, { ...base, ...clearedResult, status: "rejected", reject_reason: photoProblem });
    return json({ scan: rejected, display: null, cooldown_until: cooldownUntil(lastScoredAt)?.toISOString() ?? null });
  }

  // 6. The monthly cap. At the cap nothing is called or stored, so the attempt doesn't count against the user.
  const spendMonth = await reserveScan(admin);
  if (!spendMonth) {
    return json({
      error: "scoring_paused",
      message: "Scoring is paused until the start of next month.",
      resumes_at: nextMonthStart(now).toISOString(),
    }, 503);
  }

  // 7. Measure.
  let measured;
  try {
    measured = await measure(new Uint8Array(await photo.arrayBuffer()));
  } catch (e) {
    await settleScan(admin, spendMonth, e instanceof MeasureError ? e.cost_usd : 0);
    if (!(e instanceof MeasureError)) throw e;
    console.error(`measure failed (${e.kind}): ${e.message}`);
    const failed = await save(admin, existing, { ...base, ...clearedResult, status: "failed", model: scoringModel() });
    return json({ error: "scoring_unavailable", message: "Scoring is unavailable right now. Try again.", scan: failed }, 502);
  }

  await settleScan(admin, spendMonth, measured.cost_usd);

  // 8. Validate and score.
  const { measurements, model } = measured;
  const validation = validate(measurements);
  let row: ScanRow;
  try {
    if (!validation.ok) {
      row = await save(admin, existing, {
        ...base,
        ...clearedResult,
        status: "rejected",
        reject_reason: validation.reason,
        measurements,
        model,
      });
    } else {
      const result = score(measurements, validation.mode);
      row = await save(admin, existing, {
        ...base,
        status: "scored",
        reject_reason: null,
        mode: result.mode,
        measurements: { ...measurements, derived: { target_y: result.targetY, g_h: result.gH } },
        offset_ratio: result.r,
        direction: result.direction,
        score: result.score,
        tier: result.tier,
        model,
      });
    }
  } catch (e) {
    const code = (e as { code?: string }).code;
    // A double submit raced us to the insert: return whichever row won.
    if (code === "23505") {
      const { data } = await admin.from("scans").select().eq("client_scan_id", request.client_scan_id).single();
      const winner = data as ScanRow;
      return json({ scan: winner, display: displayForRow(winner), cooldown_until: cooldownUntil(lastScoredAt)?.toISOString() ?? null });
    }
    if (code === "23503") return error(400, "profile_required", "Finish setting up your profile first");
    throw e;
  }

  // 9. The first scored scan at a bar confirms it.
  if (row.status === "scored" && atBar && bar?.status === "unconfirmed") {
    const { error: confirmError } = await admin.from("bars")
      .update({ status: "confirmed", confirmed_at: now.toISOString() })
      .eq("id", bar.id).eq("status", "unconfirmed");
    if (confirmError) console.error(`confirming bar ${bar.id} failed: ${confirmError.message}`);
  }

  // 10. Respond.
  const lastScored = row.status === "scored" ? new Date(row.created_at as string) : lastScoredAt;
  const until = isExempt ? null : cooldownUntil(lastScored);
  return json({ scan: row, display: displayForRow(row), cooldown_until: until?.toISOString() ?? null });
}

Deno.serve(async (req) => {
  try {
    return await handle(req);
  } catch (e) {
    console.error("score-scan failed:", e);
    return error(500, "internal_error", "Something went wrong. Try again.");
  }
});
