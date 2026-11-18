"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { guarded, reason, text, uuid } from "@/lib/actions";
import type { ActionState } from "@/lib/action-state";
import { setAuthBan } from "@/lib/bans";
import { env } from "@/lib/env";
import { deleteObjects } from "@/lib/photos";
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

// ---------------------------------------------------------------------------
// Founders: create, change and delete everything about a user (permission `manage`)
// ---------------------------------------------------------------------------

const EMAIL = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;

/** A new Splitsy account: the Auth user (email confirmed, no password; they sign in with the email code) and its profile. */
export async function createUser(_: ActionState, form: FormData): Promise<ActionState> {
  let created: string | null = null;
  const result = await guarded("manage", async (staff) => {
    const email = text(form, "email").toLowerCase();
    if (!EMAIL.test(email)) throw new Error("invalid_email");
    const db = service();
    const { data, error } = await db.auth.admin.createUser({ email, email_confirm: true });
    if (error || !data.user) throw new Error(/already/i.test(error?.message ?? "") ? "email_taken" : "create_failed");
    const { error: profileError } = await db.rpc("admin_create_profile", {
      actor: staff.id,
      user_id: data.user.id,
      username: text(form, "username"),
      display_name: text(form, "display_name"),
      avatar_color: text(form, "avatar_color"),
      reason: reason(form, false),
    });
    if (profileError) {
      await db.auth.admin.deleteUser(data.user.id);
      throw profileError;
    }
    created = data.user.id;
    return "Account created.";
  });
  if (result.ok && created) {
    revalidatePath("/users");
    redirect(`/users/${created}?created=1`);
  }
  return result;
}

export async function updateProfile(_: ActionState, form: FormData): Promise<ActionState> {
  return guarded("manage", async (staff) => {
    const target = uuid(form, "user_id");
    const { data, error } = await service().rpc("admin_update_profile", {
      actor: staff.id,
      target,
      fields: {
        username: text(form, "username"),
        display_name: text(form, "display_name"),
        avatar_color: text(form, "avatar_color"),
        clear_avatar: text(form, "clear_avatar") === "on",
      },
      reason: reason(form, false),
    });
    if (error) throw error;
    await deleteObjects((data as { objects?: { bucket: string; path: string }[] }).objects ?? []);
    revalidatePath(`/users/${target}`);
    return "Profile saved.";
  });
}

export async function changeEmail(_: ActionState, form: FormData): Promise<ActionState> {
  return guarded("manage", async (staff) => {
    const target = uuid(form, "user_id");
    const email = text(form, "email").toLowerCase();
    if (!EMAIL.test(email)) throw new Error("invalid_email");
    const db = service();
    const { data: before } = await db.auth.admin.getUserById(target);
    const { error } = await db.auth.admin.updateUserById(target, { email, email_confirm: true });
    if (error) throw new Error(/already/i.test(error.message) ? "email_taken" : "update_failed");
    await db.rpc("admin_note_email_change", {
      actor: staff.id,
      target,
      old_email: before?.user?.email ?? null,
      new_email: email,
      reason: reason(form, false),
    });
    revalidatePath(`/users/${target}`);
    return "Email changed. They sign in with the new address from now on.";
  });
}

export async function sendNotice(_: ActionState, form: FormData): Promise<ActionState> {
  return guarded("manage", async (staff) => {
    const target = uuid(form, "user_id");
    const { error } = await service().rpc("admin_send_notice", {
      actor: staff.id,
      target,
      message: text(form, "message"),
      reason: reason(form, false),
    });
    if (error) throw error;
    revalidatePath(`/users/${target}`);
    return "Sent. They see it when they next open the app.";
  });
}

export async function addToCrew(_: ActionState, form: FormData): Promise<ActionState> {
  return guarded("manage", async (staff) => {
    const target = uuid(form, "user_id");
    const crew = uuid(form, "crew_id");
    const { error } = await service().rpc("admin_add_member", { actor: staff.id, crew_id: crew, user_id: target, reason: reason(form, false) });
    if (error) throw error;
    revalidatePath(`/users/${target}`);
    revalidatePath(`/crews/${crew}`);
    return "Added to the crew.";
  });
}

export async function removeFromCrew(_: ActionState, form: FormData): Promise<ActionState> {
  return guarded("manage", async (staff) => {
    const target = uuid(form, "user_id");
    const crew = uuid(form, "crew_id");
    const { error } = await service().rpc("admin_remove_member", { actor: staff.id, crew_id: crew, user_id: target, reason: reason(form, false) });
    if (error) throw error;
    revalidatePath(`/users/${target}`);
    revalidatePath(`/crews/${crew}`);
    revalidatePath("/crews");
    return "Removed from the crew.";
  });
}

export async function removeTip(_: ActionState, form: FormData): Promise<ActionState> {
  return guarded("manage", async (staff) => {
    const { error } = await service().rpc("admin_delete_map_tip", { actor: staff.id, tip_id: uuid(form, "tip_id"), reason: reason(form) });
    if (error) throw error;
    revalidatePath(`/users/${uuid(form, "user_id")}`);
    return "Removed.";
  });
}

export async function removeFollow(_: ActionState, form: FormData): Promise<ActionState> {
  return guarded("manage", async (staff) => {
    const { error } = await service().rpc("admin_remove_follow", {
      actor: staff.id,
      follower: uuid(form, "follower"),
      followee: uuid(form, "followee"),
      reason: reason(form, false),
    });
    if (error) throw error;
    revalidatePath(`/users/${uuid(form, "user_id")}`);
    return "Follow removed.";
  });
}

export async function removeBlock(_: ActionState, form: FormData): Promise<ActionState> {
  return guarded("manage", async (staff) => {
    const { error } = await service().rpc("admin_remove_block", {
      actor: staff.id,
      blocker: uuid(form, "blocker"),
      blocked: uuid(form, "blocked"),
      reason: reason(form, false),
    });
    if (error) throw error;
    revalidatePath(`/users/${uuid(form, "user_id")}`);
    return "Block removed.";
  });
}

export async function deleteRating(_: ActionState, form: FormData): Promise<ActionState> {
  return guarded("manage", async (staff) => {
    const bar = uuid(form, "bar_id");
    const { error } = await service().rpc("admin_delete_rating", { actor: staff.id, bar_id: bar, user_id: uuid(form, "user_id"), reason: reason(form, false) });
    if (error) throw error;
    revalidatePath(`/users/${uuid(form, "user_id")}`);
    revalidatePath(`/bars/${bar}`);
    return "Rating removed.";
  });
}
