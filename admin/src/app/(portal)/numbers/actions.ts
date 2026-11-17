"use server";

import { revalidatePath } from "next/cache";
import { guarded, reason, text } from "@/lib/actions";
import type { ActionState } from "@/lib/action-state";
import { service } from "@/lib/supabase/service";

/** Founders: a new monthly cap. The functions read it on their next call. */
export async function setCap(_: ActionState, form: FormData): Promise<ActionState> {
  return guarded("spend_caps", async (staff) => {
    const kind = text(form, "kind");
    const cap = Number(text(form, "cap").replace(",", "."));
    if (!Number.isFinite(cap)) throw new Error("invalid_cap");
    const { error } = await service().rpc("admin_set_spend_cap", { actor: staff.id, kind, cap, reason: reason(form) });
    if (error) throw error;
    revalidatePath("/numbers");
    return "Cap saved. It applies from the next call.";
  });
}
