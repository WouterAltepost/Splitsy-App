import "server-only";
import { env } from "@/lib/env";
import { sessionClient } from "@/lib/supabase/session";

/**
 * Calls one of Splitsy's edge functions as the signed-in staff member (their own JWT, so the function checks their
 * role itself), never with the service role key.
 */
export async function callFunction<T>(name: string, body: unknown): Promise<{ ok: boolean; status: number; data: T | null }> {
  const supabase = await sessionClient();
  const { data: session } = await supabase.auth.getSession();
  const token = session.session?.access_token;
  if (!token) return { ok: false, status: 401, data: null };
  const response = await fetch(`${env.supabaseUrl}/functions/v1/${name}`, {
    method: "POST",
    headers: { Authorization: `Bearer ${token}`, apikey: env.anonKey, "Content-Type": "application/json" },
    body: JSON.stringify(body),
    cache: "no-store",
  });
  const data = (await response.json().catch(() => null)) as T | null;
  return { ok: response.ok, status: response.status, data };
}
