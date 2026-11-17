"use client";

import { useActionState, useEffect, useId, useRef, type ReactNode } from "react";
import { idle, type ActionState } from "@/lib/action-state";

type Tone = "primary" | "secondary" | "danger" | "ghost";

interface Props {
  /** A server action taking (previous state, form data). */
  action: (state: ActionState, form: FormData) => Promise<ActionState>;
  /** The button that opens the dialog. */
  label: ReactNode;
  title: string;
  /** What will happen, in plain words. */
  description?: ReactNode;
  /** Extra fields inside the form. */
  children?: ReactNode;
  /** Hidden inputs (ids). */
  hidden?: Record<string, string>;
  reason?: "required" | "optional" | "none";
  reasonPlaceholder?: string;
  confirmLabel?: string;
  tone?: Tone;
  /** The confirm button's tone, when it differs from the opening button. */
  confirmTone?: Tone;
  disabled?: boolean;
  size?: "sm" | "md";
}

const TONES: Record<Tone, string> = {
  primary: "btn-primary",
  secondary: "btn-secondary",
  danger: "btn-danger",
  ghost: "btn-ghost",
};

/**
 * A button that opens a small dialog with the action's fields, a reason for the log, and a confirm button.
 * Every portal change goes through one of these, so nothing destructive happens on a single click.
 */
export function ActionDialog({
  action,
  label,
  title,
  description,
  children,
  hidden,
  reason = "optional",
  reasonPlaceholder = "Why? This goes in the log.",
  confirmLabel = "Confirm",
  tone = "secondary",
  confirmTone,
  disabled,
  size = "md",
}: Props) {
  const dialog = useRef<HTMLDialogElement>(null);
  const form = useRef<HTMLFormElement>(null);
  const [state, formAction, pending] = useActionState(action, idle);
  const titleId = useId();

  useEffect(() => {
    if (state.at && state.ok) {
      dialog.current?.close();
      form.current?.reset();
    }
  }, [state]);

  return (
    <>
      <button
        type="button"
        className={`btn ${TONES[tone]} ${size === "sm" ? "!min-h-[34px] !px-3 !text-[0.82rem]" : ""}`}
        disabled={disabled}
        onClick={() => dialog.current?.showModal()}
      >
        {label}
      </button>
      {state.at && state.ok && state.message ? (
        <span role="status" className="self-center text-sm text-[#a6c493]">
          {state.message}
        </span>
      ) : null}
      <dialog
        ref={dialog}
        aria-labelledby={titleId}
        className="m-auto w-[min(32rem,calc(100vw-2rem))] rounded-[24px] border border-hairline-strong bg-surface p-0 text-foam shadow-2xl"
      >
        <form ref={form} action={formAction} className="flex flex-col gap-4 p-5 sm:p-6">
          <div>
            <h2 id={titleId} className="font-serif text-xl font-semibold">
              {title}
            </h2>
            {description ? <div className="mt-1 text-sm text-foam-muted">{description}</div> : null}
          </div>
          {hidden ? Object.entries(hidden).map(([name, value]) => <input key={name} type="hidden" name={name} value={value} />) : null}
          {children}
          {reason !== "none" ? (
            <label className="block">
              <span className="label">Reason {reason === "optional" ? "(optional)" : ""}</span>
              <textarea
                name="reason"
                rows={2}
                maxLength={1000}
                required={reason === "required"}
                minLength={reason === "required" ? 3 : undefined}
                placeholder={reasonPlaceholder}
                className="field resize-y"
              />
            </label>
          ) : null}
          {state.at && !state.ok ? (
            <p role="alert" className="text-sm text-[#efa08e]">
              {state.message}
            </p>
          ) : null}
          <div className="flex justify-end gap-2">
            <button type="button" className="btn btn-ghost" onClick={() => dialog.current?.close()} disabled={pending}>
              Cancel
            </button>
            <button type="submit" className={`btn ${TONES[confirmTone ?? (tone === "ghost" ? "primary" : tone)]}`} disabled={pending}>
              {pending ? "Working…" : confirmLabel}
            </button>
          </div>
        </form>
      </dialog>
    </>
  );
}
