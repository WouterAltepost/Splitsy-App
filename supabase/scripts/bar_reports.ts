// Bar reports (feedback round 5): people tap "Doesn't serve stout" on a bar, Claude checks the bar on the web
// (import-bars, action review_reports), and a founder decides here. Until the founders web app exists, this is the
// tool. Removing a bar deletes it with every split scanned there (and their photos); it can't be undone.
//
//   SUPABASE_URL=… SUPABASE_SERVICE_ROLE_KEY=… deno run -A supabase/scripts/bar_reports.ts list
//   SUPABASE_URL=… SUPABASE_SERVICE_ROLE_KEY=… deno run -A supabase/scripts/bar_reports.ts remove <bar_id> [--yes]
//   SUPABASE_URL=… SUPABASE_SERVICE_ROLE_KEY=… deno run -A supabase/scripts/bar_reports.ts keep <bar_id>
//
// `remove` shows what will go and asks for confirmation, unless --yes.

import { createClient } from "npm:@supabase/supabase-js@2.118.0";

interface OpenReport {
  bar_id: string;
  bar_name: string;
  address: string | null;
  report_count: number;
  first_reported_at: string;
  notes: string[];
  check_status: string | null;
  verdict: string | null;
  confidence: string | null;
  evidence_url: string | null;
  check_note: string | null;
  split_count: number;
}

const [command, barId, ...rest] = Deno.args;
const url = Deno.env.get("SUPABASE_URL");
const key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
if (!url || !key || !["list", "remove", "keep"].includes(command) || (command !== "list" && !barId)) {
  console.error("Usage: SUPABASE_URL=… SUPABASE_SERVICE_ROLE_KEY=… deno run -A bar_reports.ts list | remove <bar_id> [--yes] | keep <bar_id>");
  Deno.exit(1);
}
const db = createClient(url, key, { auth: { persistSession: false, autoRefreshToken: false } });

async function openReports(): Promise<OpenReport[]> {
  const { data, error } = await db.rpc("open_bar_reports");
  if (error) throw error;
  return (data ?? []) as OpenReport[];
}

function describe(r: OpenReport): string {
  const check = r.check_status === "done"
    ? `Claude: ${r.verdict} (${r.confidence})${r.check_note ? `. ${r.check_note}` : ""}${r.evidence_url ? `\n    ${r.evidence_url}` : ""}`
    : `Claude: ${r.check_status ?? "not queued"}`;
  const notes = r.notes.length ? `\n    Reporters: ${r.notes.map((n) => `"${n}"`).join(", ")}` : "";
  return `${r.bar_name}${r.address ? `, ${r.address}` : ""}\n    ${r.bar_id}\n    ${r.report_count} report(s) since ${r.first_reported_at.slice(0, 10)}, ${r.split_count} split(s) at this bar${notes}\n    ${check}`;
}

if (command === "list") {
  const reports = await openReports();
  if (reports.length === 0) console.log("No open bar reports.");
  for (const r of reports) console.log(`\n${describe(r)}`);
  Deno.exit(0);
}

const report = (await openReports()).find((r) => r.bar_id === barId);
if (!report) {
  console.error(`No open report for bar ${barId}. Run \`list\` for the open ones.`);
  Deno.exit(1);
}

if (command === "keep") {
  const { error } = await db.rpc("keep_reported_bar", { bar_id: barId });
  if (error) throw error;
  console.log(`Kept ${report.bar_name}; its reports are closed.${report.verdict === "serves_stout" ? " Marked as pouring stout." : ""}`);
  Deno.exit(0);
}

// remove
console.log(describe(report));
if (!rest.includes("--yes")) {
  const answer = prompt(`\nRemove ${report.bar_name} and its ${report.split_count} split(s) for good? Type "remove" to confirm:`);
  if (answer?.trim() !== "remove") {
    console.log("Nothing changed.");
    Deno.exit(0);
  }
}
const { data, error } = await db.rpc("remove_reported_bar", { bar_id: barId });
if (error) throw error;
const paths = ((data ?? []) as { photo_path: string }[]).map((row) => row.photo_path);
for (let i = 0; i < paths.length; i += 100) {
  const { error: storageError } = await db.storage.from("scans").remove(paths.slice(i, i + 100));
  if (storageError) console.error(`Some scan photos weren't deleted: ${storageError.message}`);
}
console.log(`Removed ${report.bar_name}, ${paths.length} split(s) and their photos.`);
