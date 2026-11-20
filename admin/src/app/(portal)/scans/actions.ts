"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { guarded, reason, text, uuid } from "@/lib/actions";
import type { ActionState } from "@/lib/action-state";
import { deleteObjects } from "@/lib/photos";
import { service } from "@/lib/supabase/service";

/** Founders: a new score for a scored split. Points, leaderboards and crowns follow (they're read from scans). */
export async function overrideScore(_: ActionState, form: FormData): Promise<ActionState> {
  return guarded("override_score", async (staff) => {
    const scanId = uuid(form, "scan_id");
    const score = Number(text(form, "score"));
    if (!Number.isInteger(score) || score < 0 || score > 100) throw new Error("invalid_score");
    const { error } = await service().rpc("admin_override_score", {
      actor: staff.id,
      scan_id: scanId,
      new_score: score,
      reason: reason(form),
    });
    if (error) throw error;
    revalidatePath(`/scans/${scanId}`);
    return `Score set to ${score}.`;
  });
}

/** Founders and admins: deletes one split and its photo; the owner is told. */
export async function removeScan(_: ActionState, form: FormData): Promise<ActionState> {
  const result = await guarded("remove_scan", async (staff) => {
    const scanId = uuid(form, "scan_id");
    const { data, error } = await service().rpc("admin_remove_scan", { actor: staff.id, scan_id: scanId, reason: reason(form) });
    if (error) throw error;
    if (typeof data === "string" && data) await deleteObjects([{ bucket: "scans", path: data }]);
    return "Removed.";
  });
  if (result.ok) {
    revalidatePath("/scans");
    redirect("/scans?removed=1");
  }
  return result;
}

// ---------------------------------------------------------------------------
// Founders (permission `manage`): add a split by hand, change its bar, "at the bar" or time
// ---------------------------------------------------------------------------

const MAX_PHOTO_BYTES = 5 * 1024 * 1024;

export async function createScan(_: ActionState, form: FormData): Promise<ActionState> {
  let created: string | null = null;
  const result = await guarded("manage", async (staff) => {
    const userId = uuid(form, "user_id");
    const barId = text(form, "bar_id");
    const score = Number(text(form, "score"));
    if (!Number.isInteger(score) || score < 0 || score > 100) throw new Error("invalid_score");
    const takenAt = text(form, "taken_at");
    const file = form.get("photo");
    if (!(file instanceof File) || file.size === 0) throw new Error("photo_missing");
    if (file.size > MAX_PHOTO_BYTES) throw new Error("photo_too_big");
    const bytes = new Uint8Array(await file.arrayBuffer());
    // The scans bucket takes JPEG only, like the app's uploads.
    if (!(bytes[0] === 0xff && bytes[1] === 0xd8 && bytes[2] === 0xff)) throw new Error("photo_jpeg");
    const clientScanId = crypto.randomUUID();
    const key = `${userId}/${clientScanId}.jpg`;
    const db = service();
    const { error: uploadError } = await db.storage.from("scans").upload(key, bytes, { contentType: "image/jpeg", upsert: false });
    if (uploadError) throw new Error("photo_upload_failed");
    const { data, error } = await db.rpc("admin_create_scan", {
      actor: staff.id,
      user_id: userId,
      client_scan_id: clientScanId,
      bar_id: barId ? uuid(form, "bar_id") : null,
      score,
      taken_at: takenAt ? new Date(takenAt).toISOString() : null,
      timezone: text(form, "timezone") || "Europe/Amsterdam",
      at_bar: text(form, "at_bar") === "on",
      reason: reason(form),
    });
    if (error) {
      await deleteObjects([{ bucket: "scans", path: key }]);
      throw error;
    }
    created = data as string;
    return "Split added.";
  });
  if (result.ok && created) {
    revalidatePath("/scans");
    redirect(`/scans/${created}?added=1`);
  }
  return result;
}

export async function updateScan(_: ActionState, form: FormData): Promise<ActionState> {
  return guarded("manage", async (staff) => {
    const scanId = uuid(form, "scan_id");
    const takenAt = text(form, "taken_at");
    const minute = (v: string) => (v ? Math.floor(Date.parse(v) / 60_000) : NaN);
    const fields: Record<string, unknown> = {
      bar_id: text(form, "bar_id"),
      at_bar: text(form, "at_bar") === "on",
      // "" = all their crews (phase 11).
      counts_for_group: text(form, "counts_for_group"),
    };
    if (takenAt && minute(takenAt) !== minute(text(form, "taken_at_was"))) fields.created_at = new Date(takenAt).toISOString();
    const { error } = await service().rpc("admin_update_scan", { actor: staff.id, scan_id: scanId, fields, reason: reason(form) });
    if (error) throw error;
    revalidatePath(`/scans/${scanId}`);
    return "Split saved. Points, crowns and leaderboards follow.";
  });
}
