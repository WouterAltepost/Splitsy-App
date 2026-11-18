"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { guarded, reason, text, uuid } from "@/lib/actions";
import type { ActionState } from "@/lib/action-state";
import { deleteObjects } from "@/lib/photos";
import { service } from "@/lib/supabase/service";

// Founders only (permission `manage`). Every RPC checks the role again and writes the log.

type Objects = { objects?: { bucket: string; path: string }[] };

function refresh(crew: string) {
  revalidatePath(`/crews/${crew}`);
  revalidatePath("/crews");
}

function iso(form: FormData, name: string): string {
  const v = text(form, name);
  if (!v || Number.isNaN(Date.parse(v))) throw new Error("invalid_round");
  return new Date(v).toISOString();
}

export async function createCrew(_: ActionState, form: FormData): Promise<ActionState> {
  let created: string | null = null;
  const result = await guarded("manage", async (staff) => {
    const { data, error } = await service().rpc("admin_create_crew", {
      actor: staff.id,
      name: text(form, "name"),
      emoji: text(form, "emoji"),
      owner_id: uuid(form, "owner_id"),
      prize_text: text(form, "prize_text") || null,
      round_length: text(form, "round_length") || "month",
      reason: reason(form, false),
    });
    if (error) throw error;
    created = data as string;
    return "Crew created.";
  });
  if (result.ok && created) {
    revalidatePath("/crews");
    redirect(`/crews/${created}`);
  }
  return result;
}

export async function updateCrew(_: ActionState, form: FormData): Promise<ActionState> {
  return guarded("manage", async (staff) => {
    const crew = uuid(form, "crew_id");
    const { error } = await service().rpc("admin_update_crew", {
      actor: staff.id,
      crew_id: crew,
      fields: { name: text(form, "name"), emoji: text(form, "emoji"), prize_text: text(form, "prize_text"), round_length: text(form, "round_length") },
      reason: reason(form, false),
    });
    if (error) throw error;
    refresh(crew);
    return "Crew saved.";
  });
}

export async function regenerateInvite(_: ActionState, form: FormData): Promise<ActionState> {
  return guarded("manage", async (staff) => {
    const crew = uuid(form, "crew_id");
    const { data, error } = await service().rpc("admin_regenerate_invite", { actor: staff.id, crew_id: crew, reason: reason(form, false) });
    if (error) throw error;
    refresh(crew);
    return `New code: ${data}. The old one stops working.`;
  });
}

export async function clearCrewPhoto(_: ActionState, form: FormData): Promise<ActionState> {
  return guarded("manage", async (staff) => {
    const crew = uuid(form, "crew_id");
    const { data, error } = await service().rpc("admin_clear_crew_photo", { actor: staff.id, crew_id: crew, reason: reason(form, false) });
    if (error) throw error;
    await deleteObjects((data as Objects).objects ?? []);
    refresh(crew);
    return "Photo removed.";
  });
}

export async function deleteCrew(_: ActionState, form: FormData): Promise<ActionState> {
  const result = await guarded("manage", async (staff) => {
    if (text(form, "confirm") !== "DELETE") throw new Error("confirm_delete");
    const { data, error } = await service().rpc("admin_delete_crew", { actor: staff.id, crew_id: uuid(form, "crew_id"), reason: reason(form) });
    if (error) throw error;
    await deleteObjects((data as Objects).objects ?? []);
    return "Deleted.";
  });
  if (result.ok) {
    revalidatePath("/crews");
    redirect("/crews?deleted=1");
  }
  return result;
}

export async function addMember(_: ActionState, form: FormData): Promise<ActionState> {
  return guarded("manage", async (staff) => {
    const crew = uuid(form, "crew_id");
    const user = uuid(form, "user_id");
    const { error } = await service().rpc("admin_add_member", { actor: staff.id, crew_id: crew, user_id: user, reason: reason(form, false) });
    if (error) throw error;
    refresh(crew);
    revalidatePath(`/users/${user}`);
    return "Added.";
  });
}

export async function removeMember(_: ActionState, form: FormData): Promise<ActionState> {
  let crewGone = false;
  const result = await guarded("manage", async (staff) => {
    const crew = uuid(form, "crew_id");
    const user = uuid(form, "user_id");
    const { data, error } = await service().rpc("admin_remove_member", { actor: staff.id, crew_id: crew, user_id: user, reason: reason(form, false) });
    if (error) throw error;
    crewGone = data === false;
    refresh(crew);
    revalidatePath(`/users/${user}`);
    return "Removed.";
  });
  if (result.ok && crewGone) redirect("/crews?deleted=1");
  return result;
}

export async function makeOwner(_: ActionState, form: FormData): Promise<ActionState> {
  return guarded("manage", async (staff) => {
    const crew = uuid(form, "crew_id");
    const { error } = await service().rpc("admin_set_crew_owner", { actor: staff.id, crew_id: crew, user_id: uuid(form, "user_id"), reason: reason(form, false) });
    if (error) throw error;
    refresh(crew);
    return "New owner set.";
  });
}

export async function saveRound(_: ActionState, form: FormData): Promise<ActionState> {
  return guarded("manage", async (staff) => {
    const crew = uuid(form, "crew_id");
    const roundId = text(form, "round_id");
    const { error } = await service().rpc("admin_save_round", {
      actor: staff.id,
      crew_id: crew,
      round_id: roundId ? uuid(form, "round_id") : null,
      title: text(form, "title"),
      prize_text: text(form, "prize_text"),
      starts_at: iso(form, "starts_at"),
      ends_at: iso(form, "ends_at"),
      reason: reason(form, false),
    });
    if (error) throw error;
    refresh(crew);
    return roundId ? "Round saved." : "Round created.";
  });
}

export async function endRound(_: ActionState, form: FormData): Promise<ActionState> {
  return guarded("manage", async (staff) => {
    const crew = uuid(form, "crew_id");
    const { error } = await service().rpc("admin_end_round", { actor: staff.id, round_id: uuid(form, "round_id"), reason: reason(form, false) });
    if (error) throw error;
    refresh(crew);
    return "Round ended.";
  });
}

export async function deleteRound(_: ActionState, form: FormData): Promise<ActionState> {
  return guarded("manage", async (staff) => {
    const crew = uuid(form, "crew_id");
    const { error } = await service().rpc("admin_delete_round", { actor: staff.id, round_id: uuid(form, "round_id"), reason: reason(form) });
    if (error) throw error;
    refresh(crew);
    return "Round deleted.";
  });
}

export async function updatePlan(_: ActionState, form: FormData): Promise<ActionState> {
  return guarded("manage", async (staff) => {
    const crew = uuid(form, "crew_id");
    const startsAt = text(form, "starts_at");
    // Only send the time when it changed (to the minute): moving a plan is checked against "not in the past".
    const minute = (v: string) => (v ? Math.floor(Date.parse(v) / 60_000) : NaN);
    const moved = startsAt !== "" && minute(startsAt) !== minute(text(form, "starts_at_was"));
    const { error } = await service().rpc("admin_update_plan", {
      actor: staff.id,
      plan_id: uuid(form, "plan_id"),
      fields: {
        title: text(form, "title"),
        note: text(form, "note"),
        location_text: text(form, "location_text"),
        bar_id: text(form, "bar_id"),
        ...(moved ? { starts_at: new Date(startsAt).toISOString() } : {}),
        cancelled: text(form, "cancelled") === "on",
      },
      reason: reason(form, false),
    });
    if (error) throw error;
    refresh(crew);
    return "Plan saved.";
  });
}

export async function deletePlan(_: ActionState, form: FormData): Promise<ActionState> {
  return guarded("manage", async (staff) => {
    const crew = uuid(form, "crew_id");
    const { error } = await service().rpc("admin_delete_plan", { actor: staff.id, plan_id: uuid(form, "plan_id"), reason: reason(form) });
    if (error) throw error;
    refresh(crew);
    return "Plan deleted.";
  });
}

export async function removeRsvp(_: ActionState, form: FormData): Promise<ActionState> {
  return guarded("manage", async (staff) => {
    const crew = uuid(form, "crew_id");
    const { error } = await service().rpc("admin_remove_rsvp", { actor: staff.id, plan_id: uuid(form, "plan_id"), user_id: uuid(form, "user_id"), reason: reason(form, false) });
    if (error) throw error;
    refresh(crew);
    return "RSVP removed.";
  });
}

export async function deleteDuel(_: ActionState, form: FormData): Promise<ActionState> {
  return guarded("manage", async (staff) => {
    const crew = uuid(form, "crew_id");
    const { error } = await service().rpc("admin_delete_duel", { actor: staff.id, duel_id: uuid(form, "duel_id"), reason: reason(form, false) });
    if (error) throw error;
    refresh(crew);
    return "Duel deleted.";
  });
}
