"use server";

import { revalidatePath } from "next/cache";
import { guarded, reason, text } from "@/lib/actions";
import type { ActionState } from "@/lib/action-state";
import { liveAppStoreVersion } from "@/lib/appstore";
import { service } from "@/lib/supabase/service";
import { compareVersions, isVersion } from "@/lib/version";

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

/**
 * Founders: the oldest app version allowed to run. Older builds from 1.2.0 on show "Time to update" and can't be
 * used until they update; 1.0.0 and 1.1.0 can't score splits (score-scan). Raising it above the version live on the App Store is refused; lowering always works.
 */
export async function setMinVersion(_: ActionState, form: FormData): Promise<ActionState> {
  return guarded("manage", async (staff) => {
    const version = text(form, "version");
    if (!isVersion(version)) throw new Error("invalid_version");
    const db = service();
    const { data: row, error: readError } = await db.from("app_versions").select("min_ios_version").maybeSingle();
    if (readError) throw readError;
    if (!row || compareVersions(version, row.min_ios_version) > 0) {
      const live = await liveAppStoreVersion();
      if (!live) throw new Error("app_store_unreachable");
      if (compareVersions(version, live) > 0) throw new Error("version_not_live");
    }
    const { error } = await db.rpc("admin_set_min_app_version", { actor: staff.id, version, reason: reason(form) });
    if (error) throw error;
    revalidatePath("/numbers");
    return compareVersions(version, "1.0.0") <= 0
      ? "Saved. No version is blocked now."
      : `Saved. Versions older than ${version} now ask to update when they open.`;
  });
}
