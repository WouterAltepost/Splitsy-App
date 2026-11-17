"use server";

import { redirect } from "next/navigation";
import { sessionClient } from "@/lib/supabase/session";
import { service } from "@/lib/supabase/service";

export interface LoginState {
  step: "email" | "code";
  email: string;
  error?: string;
  info?: string;
}

const EMAIL = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;

/**
 * Step 1: email a 6-digit code, the same Supabase email code the app uses. Only people with a portal role get one;
 * everyone sees the same answer, so the form doesn't reveal who is staff. Never creates an account.
 */
export async function sendCode(_: LoginState, form: FormData): Promise<LoginState> {
  const email = String(form.get("email") ?? "").trim().toLowerCase();
  if (!EMAIL.test(email) || email.length > 254) {
    return { step: "email", email, error: "That doesn't look like an email address." };
  }
  const { data: allowed, error: checkError } = await service().rpc("staff_login_allowed", { email });
  if (checkError) {
    console.error("staff_login_allowed failed:", checkError.message);
    return { step: "email", email, error: "Couldn't reach Splitsy. Try again in a moment." };
  }
  if (allowed === true) {
    const supabase = await sessionClient();
    const { error } = await supabase.auth.signInWithOtp({ email, options: { shouldCreateUser: false } });
    if (error) {
      const waiting = error.status === 429 || /rate|seconds/i.test(error.message);
      return {
        step: waiting ? "code" : "email",
        email,
        error: waiting ? "A code was sent a moment ago. Use that one, or wait a minute and ask again." : "Couldn't send a code. Try again.",
      };
    }
  }
  return { step: "code", email, info: "If this email has portal access, a 6-digit code is on its way. It's the same kind of code the app sends." };
}

/** Step 2: check the code, then the role. Without a role the session is ended straight away. */
export async function verifyCode(_: LoginState, form: FormData): Promise<LoginState> {
  const email = String(form.get("email") ?? "").trim().toLowerCase();
  const token = String(form.get("code") ?? "").replace(/\s+/g, "");
  if (!/^\d{6,10}$/.test(token)) {
    return { step: "code", email, error: "Enter the code from the email: 6 digits." };
  }
  const supabase = await sessionClient();
  const { data, error } = await supabase.auth.verifyOtp({ email, token, type: "email" });
  if (error || !data.user) {
    return { step: "code", email, error: "That code didn't work. Check it, or ask for a new one." };
  }
  const { data: role } = await service().rpc("staff_role", { uid: data.user.id });
  if (!role) {
    await supabase.auth.signOut();
    return { step: "email", email: "", error: "This Splitsy account has no portal access. A founder can give it a role." };
  }
  redirect("/");
}

export async function signOut(): Promise<void> {
  const supabase = await sessionClient();
  await supabase.auth.signOut();
  redirect("/login");
}
