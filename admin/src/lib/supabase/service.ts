import "server-only";
import { createClient, type SupabaseClient } from "@supabase/supabase-js";
import { env } from "@/lib/env";

let client: SupabaseClient | null = null;

/**
 * The service-role client: bypasses RLS. Server code only, and only after requireStaff()/authorize() checked the
 * session. Every write goes through an admin_* RPC that checks the actor's role again in SQL.
 */
export function service(): SupabaseClient {
  client ??= createClient(env.supabaseUrl, env.serviceRoleKey, {
    auth: { persistSession: false, autoRefreshToken: false, detectSessionInUrl: false },
  });
  return client;
}
