import "server-only";
import { authorize, NotAllowedError, type Staff } from "@/lib/auth";
import { messageFor } from "@/lib/errors";
import type { Action } from "@/lib/permissions";
import type { ActionState } from "@/lib/action-state";

/**
 * Runs a server action for someone allowed to do `action`, turning errors into a message for the form. RPC errors
 * are thrown as-is by the caller and mapped through messageFor; anything unexpected is logged without details.
 */
export async function guarded(action: Action, run: (staff: Staff) => Promise<string>): Promise<ActionState> {
  try {
    const staff = await authorize(action);
    const message = await run(staff);
    return { ok: true, message, at: Date.now() };
  } catch (error) {
    if (error instanceof NotAllowedError) return { ok: false, message: messageFor("not_allowed"), at: Date.now() };
    const known = messageFor(error);
    if (known === messageFor("")) console.error("portal action failed:", error instanceof Error ? error.message : error);
    return { ok: false, message: known, at: Date.now() };
  }
}

export function text(form: FormData, name: string): string {
  const value = form.get(name);
  return typeof value === "string" ? value.trim() : "";
}

/** A reason, required for changes that the brief asks to justify (bans, removals, overrides, deletes). */
export function reason(form: FormData, required = true): string | null {
  const value = text(form, "reason").slice(0, 1000);
  if (required && value.length < 3) throw new Error("reason_required");
  return value || null;
}

export const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

export function uuid(form: FormData, name: string): string {
  const value = text(form, name);
  if (!UUID.test(value)) throw new Error("not_found");
  return value;
}
