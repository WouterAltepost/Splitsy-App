import "server-only";
import { createServerClient } from "@supabase/ssr";
import { cookies } from "next/headers";
import { env } from "@/lib/env";
import { sessionCookieOptions } from "@/lib/supabase/cookies";

/**
 * The signed-in person's Supabase client (anon key + the session cookies). Used only for signing in and out and to
 * learn who is signed in; data comes from service() after a role check.
 */
export async function sessionClient() {
  const store = await cookies();
  return createServerClient(env.supabaseUrl, env.anonKey, {
    cookieOptions: sessionCookieOptions(),
    cookies: {
      getAll: () => store.getAll(),
      setAll: (list) => {
        try {
          for (const { name, value, options } of list) {
            store.set(name, value, { ...options, ...sessionCookieOptions() });
          }
        } catch {
          // Called from a Server Component, where cookies are read-only: the proxy refreshes the session instead.
        }
      },
    },
  });
}
