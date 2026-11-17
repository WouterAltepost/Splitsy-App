import "server-only";
import { service } from "@/lib/supabase/service";

/**
 * Bans or unbans the account in Supabase Auth too, so it can't sign in or refresh a session. Auth's ban ends by
 * itself after the duration ("24h", "168h", "720h"; "876000h" is about 100 years, Auth has no permanent ban;
 * "none" lifts it). A failure is logged: the profile's banned_at already blocks every RPC.
 */
export async function setAuthBan(userId: string, duration: string): Promise<boolean> {
  const { error } = await service().auth.admin.updateUserById(userId, { ban_duration: duration });
  if (error) {
    console.error(`setting the Auth ban (${duration}) of ${userId} failed: ${error.message}`);
    return false;
  }
  return true;
}
