// delete-account: deletes the caller's account (docs/SPEC.md section 8, App Store requirement).
// First the user's photos in Storage (scans and profile photo; the auth user can't be deleted while it owns
// objects), then the auth user.
// Every table row follows by cascade; see migration 20261029100000_account_deletion.sql for plans and competitions.
// An account that signed in with Apple first has its Apple token revoked (guideline 5.1.1(v), phase 09).

import { createClient } from "@supabase/supabase-js";
import { revokeToken } from "../_shared/apple.ts";

/// Buckets whose objects live in a "<user_id>/" folder.
const BUCKETS = ["scans", "avatars"];
/// Storage lists at most this many objects per call.
const PAGE_SIZE = 100;
const MAX_PAGES = 200;

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });
}

function error(status: number, code: string, message: string): Response {
  return json({ error: code, message }, status);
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
  const userId = auth.user.id.toLowerCase();

  // 1. Photos. Objects live at <user_id>/<file>.jpg. Removing shrinks the folder, so always list page one.
  let removed = 0;
  for (const bucket of BUCKETS) {
    for (let page = 0; ; page++) {
      // 30 scans a night at most: this many pages is far beyond any real account, and stops a stuck loop.
      if (page >= MAX_PAGES) return error(500, "storage_failed", "Couldn't delete your photos. Try again.");
      const { data: objects, error: listError } = await admin.storage.from(bucket).list(userId, { limit: PAGE_SIZE });
      if (listError) {
        console.error(`listing ${bucket} of ${userId} failed: ${listError.message}`);
        return error(500, "storage_failed", "Couldn't delete your photos. Try again.");
      }
      const paths = (objects ?? []).filter((o) => o.id !== null).map((o) => `${userId}/${o.name}`);
      if (paths.length === 0) break;
      const { error: removeError } = await admin.storage.from(bucket).remove(paths);
      if (removeError) {
        console.error(`removing ${bucket} of ${userId} failed: ${removeError.message}`);
        return error(500, "storage_failed", "Couldn't delete your photos. Try again.");
      }
      removed += paths.length;
    }
  }

  // 2. Sign in with Apple: revoke the stored refresh token. A failed revoke is logged and doesn't stop the
  //    deletion: the account and its data still go, which is what the user asked for.
  const { data: apple } = await admin.from("apple_tokens").select("client_id, refresh_token").eq("user_id", userId)
    .maybeSingle();
  if (apple) {
    try {
      await revokeToken(apple.refresh_token, apple.client_id);
    } catch (e) {
      console.error(`revoking the Apple token of ${userId} failed: ${e instanceof Error ? e.message : e}`);
    }
  }

  // 3. The auth user. Profiles, scans, memberships, RSVPs, ratings and the Apple token go by cascade.
  const { error: deleteError } = await admin.auth.admin.deleteUser(userId);
  if (deleteError && deleteError.status !== 404) {
    console.error(`deleting user ${userId} failed: ${deleteError.message}`);
    return error(500, "delete_failed", "Couldn't delete your account. Try again.");
  }

  console.log(`deleted account ${userId} (${removed} photos)`);
  return json({ deleted: true });
}

Deno.serve(async (req) => {
  try {
    return await handle(req);
  } catch (e) {
    console.error("delete-account failed:", e);
    return error(500, "internal_error", "Something went wrong. Try again.");
  }
});
