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
