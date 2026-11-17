"use server";

import { revalidatePath } from "next/cache";
import { guarded, reason, text, uuid } from "@/lib/actions";
import type { ActionState } from "@/lib/action-state";
import { setAuthBan } from "@/lib/bans";
import { deleteObjects } from "@/lib/photos";
import { service } from "@/lib/supabase/service";

const DECISIONS = ["dismiss", "remove", "warn", "ban"] as const;
type Decision = (typeof DECISIONS)[number];

const DONE: Record<Decision, string> = {
  dismiss: "Dismissed.",
  remove: "Removed, and the owner was told.",
  warn: "Warning sent.",
  ban: "Banned. The account left its crews and can't sign in.",
};

/** The same decision as Settings > Reports in the app (moderation_resolve), plus storage and the Auth ban. */
export async function decide(_: ActionState, form: FormData): Promise<ActionState> {
  const decision = text(form, "decision") as Decision;
  return guarded(decision === "ban" ? "ban" : "moderate", async (staff) => {
    if (!DECISIONS.includes(decision)) throw new Error("invalid_action");
    const reportType = text(form, "report_type");
    if (reportType !== "user" && reportType !== "content") throw new Error("not_found");
    const message = text(form, "message").slice(0, 500) || null;
    const { data, error } = await service().rpc("admin_moderate", {
      actor: staff.id,
      report_type: reportType,
      report_id: uuid(form, "report_id"),
      decision,
      message,
      reason: reason(form, decision === "ban" || decision === "remove"),
    });
    if (error) throw error;
    const result = data as { objects?: { bucket: string; path: string }[]; banned_user?: string | null };
    await deleteObjects(result.objects ?? []);
    if (result.banned_user) await setAuthBan(result.banned_user, "876000h");
    revalidatePath("/moderation");
    revalidatePath("/", "layout");
    return DONE[decision];
  });
}
