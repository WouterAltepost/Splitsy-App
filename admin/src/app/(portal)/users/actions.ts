"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { guarded, reason, text, uuid } from "@/lib/actions";
import type { ActionState } from "@/lib/action-state";
import { setAuthBan } from "@/lib/bans";
import { env } from "@/lib/env";
import { sessionClient } from "@/lib/supabase/session";
import { service } from "@/lib/supabase/service";

/** 1, 7 or 30 days, or "ban" for good. Auth gets the same length, so a timed suspension lifts itself. */
export async function suspend(_: ActionState, form: FormData): Promise<ActionState> {
  return guarded("ban", async (staff) => {
    const target = uuid(form, "user_id");
    const length = text(form, "length");
    const days = length === "ban" ? null : Number.parseInt(length, 10);
    if (days !== null && ![1, 7, 30].includes(days)) throw new Error("invalid_days");
    const { data, error } = await service().rpc("admin_suspend", {
      actor: staff.id,
      target,
      days,
      reason: reason(form),
    });
    if (error) throw error;
    await setAuthBan(target, (data as { ban_duration: string }).ban_duration);
    revalidatePath(`/users/${target}`);
    return days === null ? "Banned for good." : `Suspended for ${days === 1 ? "a day" : `${days} days`}.`;
  });
}

export async function unban(_: ActionState, form: FormData): Promise<ActionState> {
  return guarded("ban", async (staff) => {
    const target = uuid(form, "user_id");
    const { error } = await service().rpc("admin_unban", { actor: staff.id, target, reason: reason(form, false) });
    if (error) throw error;
    await setAuthBan(target, "none");
    revalidatePath(`/users/${target}`);
    return "They can sign in again.";
  });
}

/**
 * Founders: deletes the account through the delete-account function (the same clean-up as in the app: photos,
 * Apple token, then the auth user and everything by cascade). The function checks the founder's role again.
 */
export async function deleteAccount(_: ActionState, form: FormData): Promise<ActionState> {
  const result = await guarded("delete_account", async () => {
    const target = uuid(form, "user_id");
    if (text(form, "confirm") !== "DELETE") throw new Error("confirm_delete");
    const why = reason(form);
    const supabase = await sessionClient();
    const { data: session } = await supabase.auth.getSession();
    const token = session.session?.access_token;
    if (!token) throw new Error("not_allowed");
    const response = await fetch(`${env.supabaseUrl}/functions/v1/delete-account`, {
      method: "POST",
      headers: { Authorization: `Bearer ${token}`, apikey: env.anonKey, "Content-Type": "application/json" },
      body: JSON.stringify({ user_id: target, reason: why }),
    });
    if (!response.ok) {
      const body = (await response.json().catch(() => ({}))) as { error?: string };
      throw new Error(body.error ?? "delete_failed");
    }
    return "deleted";
  });
  if (result.ok) {
    revalidatePath("/users");
    redirect("/users?deleted=1");
  }
  return result;
}
