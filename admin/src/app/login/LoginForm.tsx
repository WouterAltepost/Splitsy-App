"use client";

import { useActionState } from "react";
import { sendCode, verifyCode, type LoginState } from "./actions";

const start: LoginState = { step: "email", email: "" };

export function LoginForm() {
  const [emailState, emailAction, sending] = useActionState(sendCode, start);
  const [codeState, codeAction, verifying] = useActionState(verifyCode, start);

  // The code step's own result wins once it has run (an error, or "no access" back to step 1).
  const state = codeState.error || codeState.email ? codeState : emailState;
  const onCodeStep = state.step === "code";
  const email = state.email || emailState.email;

  if (!onCodeStep) {
    return (
      <form action={emailAction} className="flex flex-col gap-4">
        <label className="block">
          <span className="label">Email</span>
          <input
            name="email"
            type="email"
            autoComplete="email"
            required
            defaultValue={email}
            placeholder="you@example.com"
            className="field !py-3"
          />
        </label>
        {state.error ? (
          <p role="alert" className="text-sm text-[#efa08e]">
            {state.error}
          </p>
        ) : null}
        <button type="submit" className="btn btn-primary !min-h-[48px]" disabled={sending}>
          {sending ? "Sending…" : "Send me a code"}
        </button>
        <p className="text-center text-xs text-foam-faint">Use the email of your Splitsy account. No new password.</p>
      </form>
    );
  }

  return (
    <form action={codeAction} className="flex flex-col gap-4">
      <input type="hidden" name="email" value={email} />
      {emailState.info ? <p className="text-sm text-foam-muted">{emailState.info}</p> : null}
      <label className="block">
        <span className="label">Code for {email}</span>
        <input
          name="code"
          inputMode="numeric"
          autoComplete="one-time-code"
          pattern="[0-9 ]{6,12}"
          required
          autoFocus
          placeholder="123456"
          className="field !py-3 text-center font-[family-name:var(--font-rounded)] text-2xl tracking-[0.4em]"
        />
      </label>
      {state.error ? (
        <p role="alert" className="text-sm text-[#efa08e]">
          {state.error}
        </p>
      ) : null}
      <button type="submit" className="btn btn-primary !min-h-[48px]" disabled={verifying}>
        {verifying ? "Checking…" : "Sign in"}
      </button>
      <a href="/login" className="text-center text-sm text-foam-muted hover:text-foam">
        Use another email
      </a>
    </form>
  );
}
