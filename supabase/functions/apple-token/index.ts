// apple-token: stores the Sign in with Apple refresh token of the caller, so delete-account can revoke it
// (App Store guideline 5.1.1(v)). The app calls it right after signing in with Apple, with the one-time
// authorization code. The token is kept in apple_tokens, which no client can read.

import { createClient } from "@supabase/supabase-js";
import { APPLE_CLIENT_IDS, exchangeCode } from "../_shared/apple.ts";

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
  const jwt = req.headers.get("Authorization")?.replace(/^Bearer\s+/i, "");
  if (!jwt) return error(401, "unauthorized", "Sign in first");
  const { data: auth, error: authError } = await admin.auth.getUser(jwt);
  if (authError || !auth.user) return error(401, "unauthorized", "Sign in first");

  let body: Record<string, unknown>;
  try {
    body = await req.json();
  } catch {
    return error(400, "invalid_request", "Body must be JSON");
  }
  const code = body.authorization_code;
  const clientId = body.client_id;
  if (typeof code !== "string" || code.length === 0 || code.length > 2_000) {
    return error(400, "invalid_request", "authorization_code is missing");
  }
  if (typeof clientId !== "string" || !APPLE_CLIENT_IDS.includes(clientId)) {
    return error(400, "invalid_request", "Unknown client_id");
  }

  let refreshToken: string;
  try {
    refreshToken = await exchangeCode(code, clientId);
  } catch (e) {
    console.error(`apple-token for ${auth.user.id}: ${e instanceof Error ? e.message : e}`);
    return error(502, "apple_failed", "Apple didn't accept the code");
  }

  const { error: saveError } = await admin.from("apple_tokens").upsert({
    user_id: auth.user.id,
    client_id: clientId,
    refresh_token: refreshToken,
    updated_at: new Date().toISOString(),
  });
  if (saveError) throw saveError;
  return json({ stored: true });
}

Deno.serve(async (req) => {
  try {
    return await handle(req);
  } catch (e) {
    console.error("apple-token failed:", e);
    return error(500, "internal_error", "Something went wrong. Try again.");
  }
});
