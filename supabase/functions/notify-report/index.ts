// notify-report: emails a founder about each new report, so it's handled within 24 hours (App Store guideline 1.2).
// Called by the notify_new_report trigger through pg_net with the worker secret; never by the app.
// Gmail SMTP on port 465 (Supabase blocks outbound 25 and 587). Secrets: REPORT_SMTP_USER, REPORT_SMTP_PASS
// (a Gmail app password), REPORT_NOTIFY_EMAIL, IMPORT_WORKER_SECRET (shared with import-bars). PORTAL_URL (phase 10,
// the founders portal's address) adds an "Open in portal" link to the report.

import { createClient } from "@supabase/supabase-js";
import nodemailer from "nodemailer";

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });
}

const KIND_LABELS: Record<string, string> = {
  profile: "a person",
  scan: "a split (photo)",
  avatar: "a profile photo",
  crew: "a crew",
  plan: "a plan",
};

async function send(subject: string, text: string) {
  const user = Deno.env.get("REPORT_SMTP_USER")?.trim();
  // Google shows app passwords in groups of four ("abcd efgh …"); the spaces aren't part of it.
  const pass = Deno.env.get("REPORT_SMTP_PASS")?.replace(/\s+/g, "");
  const to = Deno.env.get("REPORT_NOTIFY_EMAIL")?.trim();
  if (!user || !pass || !to) throw new Error("REPORT_SMTP_USER, REPORT_SMTP_PASS or REPORT_NOTIFY_EMAIL is not set");
  const transport = nodemailer.createTransport({ host: "smtp.gmail.com", port: 465, secure: true, auth: { user, pass } });
  await transport.sendMail({ from: `Splitsy reports <${user}>`, to, subject, text });
}

async function handle(req: Request): Promise<Response> {
  if (req.method !== "POST") return json({ error: "method_not_allowed" }, 405);
  const secret = Deno.env.get("IMPORT_WORKER_SECRET");
  if (!secret || req.headers.get("x-worker-secret") !== secret) return json({ error: "unauthorized" }, 401);

  const body = await req.json().catch(() => ({}));
  if (body.test === true) {
    try {
      await send("Splitsy: report emails work", "This is a test. New reports in Splitsy will arrive like this.");
    } catch (e) {
      // Only the worker can call this, so the reason is safe to return.
      return json({ error: "send_failed", message: e instanceof Error ? e.message : String(e) }, 500);
    }
    return json({ sent: true });
  }
  const { report_type: reportType, id } = body as { report_type?: string; id?: string };
  if ((reportType !== "user" && reportType !== "content") || typeof id !== "string") {
    return json({ error: "invalid_request" }, 400);
  }

  const admin = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, {
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const { data: items, error } = await admin.rpc("moderation_queue");
  if (error) throw error;
  const item = (items as { item: Record<string, any> }[]).map((row) => row.item).find((i) => i.id === id);
  if (!item) return json({ skipped: "not_open" });

  const who = (p: { username?: string; display_name?: string } | null) =>
    p ? `${p.display_name} (@${p.username})` : "a deleted account";
  const openCount = (items as unknown[]).length;
  const portal = Deno.env.get("PORTAL_URL")?.trim().replace(/\/+$/, "");
  const lines = [
    `${who(item.reporter)} reported ${KIND_LABELS[item.kind] ?? item.kind} by ${who(item.owner)}.`,
    `Reason: ${item.reason}${item.note ? ` · "${item.note}"` : ""}`,
    item.snapshot?.name ? `Crew: ${item.snapshot.emoji ?? ""} ${item.snapshot.name}` : null,
    item.snapshot?.note ? `Plan note: "${item.snapshot.note}"` : null,
    `This person has been reported ${item.reports_about_owner} time(s) in total.`,
    "",
    `Open reports now: ${openCount}. Apple expects action within 24 hours.`,
    portal ? `Open in portal: ${portal}/moderation?report=${encodeURIComponent(item.id)}` : null,
    portal ? "Or in the app: Profile → Settings → Reports." : "Handle it in Splitsy: Profile → Settings → Reports.",
  ].filter((line) => line !== null);
  await send(`Splitsy: new report (${KIND_LABELS[item.kind] ?? item.kind})`, lines.join("\n"));
  return json({ sent: true });
}

Deno.serve(async (req) => {
  try {
    return await handle(req);
  } catch (e) {
    console.error("notify-report failed:", e);
    return json({ error: "internal_error" }, 500);
  }
});
