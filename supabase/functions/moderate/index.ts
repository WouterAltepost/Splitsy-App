// moderate: the in-app report queue (phase 09). For founders and admins (staff_roles since phase 10).
//
//   { "action": "list" }  → { reports: [...] }, each with a short-lived photo_url for the reported photo
//   { "action": "resolve", "report_type": "user"|"content", "report_id": uuid,
//     "decision": "dismiss"|"remove"|"warn"|"ban", "message"?: string } → { resolved: true }
//
// The SQL (moderation_queue, moderation_resolve) does the database side; this function also deletes removed
// photos from storage and bans a banned account in Auth, so it can't sign in again.

import { createClient } from "@supabase/supabase-js";

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
/** About 100 years: Auth has no permanent ban. */
const BAN_DURATION = "876000h";

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });
}

function error(status: number, code: string, message: string): Response {
  return json({ error: code, message }, status);
}

/** Where the photo in a report's snapshot lives. */
function photoLocation(kind: string, path: unknown): { bucket: string; path: string } | null {
  if (typeof path !== "string" || path.length === 0) return null;
  switch (kind) {
    case "scan":
      return { bucket: "scans", path: path.replace(/^scans\//, "") };
    case "avatar":
    case "profile":
      return { bucket: "avatars", path };
    case "crew":
      return { bucket: "crew-photos", path };
    default:
      return null;
  }
}

async function handle(req: Request): Promise<Response> {
  if (req.method !== "POST") return error(405, "method_not_allowed", "Use POST");

  const admin = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, {
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const jwt = req.headers.get("Authorization")?.replace(/^Bearer\s+/i, "");
  if (!jwt) return error(401, "unauthorized", "Sign in first");
  const { data: auth, error: authError } = await admin.auth.getUser(jwt);
  if (authError || !auth.user) return error(401, "unauthorized", "Sign in first");
  // Founders and admins (staff_roles, phase 10), not while suspended: the same rule as moderation_resolve.
  const { data: allowed, error: roleError } = await admin.rpc("is_admin", { uid: auth.user.id });
  if (roleError) throw roleError;
  if (allowed !== true) return error(403, "not_allowed", "Only founders and admins can moderate");

  const body = await req.json().catch(() => ({})) as Record<string, unknown>;

  if (body.action === "list") {
    const { data, error: queueError } = await admin.rpc("moderation_queue");
    if (queueError) throw queueError;
    const reports = await Promise.all((data as { item: Record<string, any> }[]).map(async ({ item }) => {
      const location = photoLocation(item.kind, item.snapshot?.photo_path);
      let photoUrl: string | null = null;
      if (location) {
        const { data: signed } = await admin.storage.from(location.bucket).createSignedUrl(location.path, 600);
        photoUrl = signed?.signedUrl ?? null;
      }
      return { ...item, photo_url: photoUrl };
    }));
    return json({ reports });
  }

  if (body.action === "resolve") {
    const { report_type: reportType, report_id: reportId, decision, message } = body;
    if ((reportType !== "user" && reportType !== "content") || typeof reportId !== "string" || !UUID.test(reportId)
        || !["dismiss", "remove", "warn", "ban"].includes(decision as string)
        || (message !== undefined && message !== null && (typeof message !== "string" || message.length > 500))) {
      return error(400, "invalid_request", "Missing or malformed fields");
    }
    const { data, error: resolveError } = await admin.rpc("moderation_resolve", {
      admin: auth.user.id,
      report_type: reportType,
      report_id: reportId,
      action: decision,
      message: typeof message === "string" && message.trim() ? message.trim() : null,
    });
    if (resolveError) {
      if (resolveError.message === "not_found") return error(404, "not_found", "That report is gone");
      if (resolveError.message === "already_handled") return error(409, "already_handled", "Someone already handled it");
      throw resolveError;
    }
    const result = data as { objects: { bucket: string; path: string }[]; banned_user: string | null };
    for (const object of result.objects ?? []) {
      const { error: removeError } = await admin.storage.from(object.bucket).remove([object.path]);
      if (removeError) console.error(`removing ${object.bucket}/${object.path} failed: ${removeError.message}`);
    }
    if (result.banned_user) {
      const { error: banError } = await admin.auth.admin.updateUserById(result.banned_user, { ban_duration: BAN_DURATION });
      if (banError) console.error(`banning ${result.banned_user} in Auth failed: ${banError.message}`);
    }
    return json({ resolved: true });
  }

  return error(400, "invalid_request", "Unknown action");
}

Deno.serve(async (req) => {
  try {
    return await handle(req);
  } catch (e) {
    console.error("moderate failed:", e);
    return error(500, "internal_error", "Something went wrong. Try again.");
  }
});
