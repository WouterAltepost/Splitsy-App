"use server";

import { revalidatePath } from "next/cache";
import { guarded, reason, text, uuid } from "@/lib/actions";
import type { ActionState } from "@/lib/action-state";
import { isRole, ROLE_LABELS } from "@/lib/permissions";
import { service } from "@/lib/supabase/service";

export async function setRole(_: ActionState, form: FormData): Promise<ActionState> {
  return guarded("team", async (staff) => {
    const target = uuid(form, "user_id");
    const raw = text(form, "role");
    const role = raw === "none" ? null : raw;
    if (role !== null && !isRole(role)) throw new Error("invalid_role");
    const { error } = await service().rpc("admin_set_role", {
      actor: staff.id,
      target,
      new_role: role,
      reason: reason(form, false),
    });
    if (error) throw error;
    revalidatePath("/team");
    revalidatePath(`/users/${target}`);
    return role ? `Now ${ROLE_LABELS[role].toLowerCase()}.` : "Role taken away.";
  });
}
