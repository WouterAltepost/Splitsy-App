"use client";

import { useActionState, type ReactNode } from "react";
import { idle, type ActionState } from "@/lib/action-state";

/** An inline form for a server action, with a save button and the result next to it. */
export function SaveForm({
  action,
  children,
  submitLabel = "Save",
  hidden,
  className = "",
}: {
  action: (state: ActionState, form: FormData) => Promise<ActionState>;
  children: ReactNode;
  submitLabel?: string;
  hidden?: Record<string, string>;
  className?: string;
}) {
  const [state, formAction, pending] = useActionState(action, idle);
  return (
    <form action={formAction} className={`flex flex-col gap-4 ${className}`}>
      {hidden ? Object.entries(hidden).map(([k, v]) => <input key={k} type="hidden" name={k} value={v} />) : null}
      {children}
      <div className="flex flex-wrap items-center gap-3">
        <button type="submit" className="btn btn-primary" disabled={pending}>
          {pending ? "Saving…" : submitLabel}
        </button>
        {state.at ? (
          <span role={state.ok ? "status" : "alert"} className={`text-sm ${state.ok ? "text-[#a6c493]" : "text-[#efa08e]"}`}>
            {state.message}
          </span>
        ) : null}
      </div>
    </form>
  );
}
