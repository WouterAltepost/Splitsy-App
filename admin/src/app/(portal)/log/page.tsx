import type { Metadata } from "next";
import Link from "next/link";
import { EmptyState, ErrorNote, PageHeader, Pager, Pill, Table } from "@/components/ui";
import { When } from "@/components/When";
import { requireStaff } from "@/lib/auth";
import { firstParam, pageParam } from "@/lib/format";
import { service } from "@/lib/supabase/service";

export const metadata: Metadata = { title: "Log · Splitsy Portal" };

const PAGE_SIZE = 50;

/** Action groups for the filter, by prefix (the part before the dot). */
const GROUPS: Record<string, string> = {
  role: "Roles",
  report: "Reports (portal and app)",
  user: "Bans and accounts",
  scan: "Scans",
  bar: "Bars",
  bar_report: "Bar reports",
  suggestion: "Bar suggestions",
  cap: "Spend caps",
};

const ACTION_LABELS: Record<string, string> = {
  "role.grant": "Gave a role",
  // Duels were archived on 20 Nov 2026; old entries stay readable.
  "duel.delete": "Deleted a duel",
  "role.change": "Changed a role",
  "role.revoke": "Took a role away",
  "report.dismiss": "Dismissed a report",
  "report.remove": "Removed reported content",
  "report.warn": "Warned",
  "report.ban": "Banned (report)",
  "user.suspend": "Suspended",
  "user.ban": "Banned",
  "user.unban": "Lifted a ban",
  "user.delete": "Deleted an account",
  "scan.remove": "Removed a scan",
  "scan.override": "Changed a score",
  "bar.update": "Edited a bar",
  "bar.add": "Added a bar",
  "bar.merge": "Merged bars",
  "bar.delete": "Deleted a bar",
  "bar.photo_upload": "Added a bar photo",
  "bar.photo_hide": "Hid a bar photo",
  "bar.photo_show": "Showed a bar photo",
  "bar.google_photos": "Changed Google photos",
  "bar_report.keep": "Kept a reported bar",
  "bar_report.remove": "Removed a reported bar",
  "suggestion.approve": "Approved a suggestion",
  "suggestion.reject": "Rejected a suggestion",
  "cap.set": "Changed a spend cap",
  "app.min_version": "Changed the minimum app version",
};

interface Entry {
  id: number;
  actor_id: string | null;
  actor_label: string | null;
  actor_role: string | null;
  action: string;
  target_type: string | null;
  target_id: string | null;
  target_label: string | null;
  reason: string | null;
  details: Record<string, unknown>;
  source: "portal" | "app";
  created_at: string;
}

function targetHref(e: Entry): string | null {
  if (!e.target_id) return null;
  switch (e.target_type) {
    case "user":
      return `/users/${e.target_id}`;
    case "scan":
      return `/scans/${e.target_id}`;
    case "bar":
      return `/bars/${e.target_id}`;
    case "crew":
      return `/crews/${e.target_id}`;
    default:
      return null;
  }
}

function summary(details: Record<string, unknown>): string {
  const parts = Object.entries(details)
    .filter(([, v]) => v !== null && v !== undefined && v !== "")
    .slice(0, 6)
    .map(([k, v]) => `${k.replace(/_/g, " ")}: ${typeof v === "object" ? JSON.stringify(v) : String(v)}`);
  return parts.join(" · ");
}

export default async function LogPage({ searchParams }: PageProps<"/log">) {
  const staff = await requireStaff("view");
  const params = await searchParams;
  const person = firstParam(params.person);
  const group = firstParam(params.group);
  const from = firstParam(params.from);
  const to = firstParam(params.to);
  const page = pageParam(params.page);

  const db = service();
  let query = db
    .from("admin_audit_log")
    .select("*")
    .order("created_at", { ascending: false })
    .range((page - 1) * PAGE_SIZE, page * PAGE_SIZE);
  if (/^[0-9a-f-]{36}$/i.test(person)) query = query.eq("actor_id", person);
  if (group && GROUPS[group]) query = query.like("action", `${group}.%`);
  if (/^\d{4}-\d{2}-\d{2}$/.test(from)) query = query.gte("created_at", `${from}T00:00:00Z`);
  if (/^\d{4}-\d{2}-\d{2}$/.test(to)) query = query.lt("created_at", new Date(Date.parse(`${to}T00:00:00Z`) + 86_400_000).toISOString());

  const [{ data, error }, { data: team }] = await Promise.all([query, db.rpc("admin_staff_list", { actor: staff.id })]);
  const entries = (data ?? []) as Entry[];
  const hasMore = entries.length > PAGE_SIZE;
  const shown = entries.slice(0, PAGE_SIZE);
  const people = (team ?? []) as { user_id: string; username: string }[];

  const makeHref = (p: number) => {
    const s = new URLSearchParams();
    if (person) s.set("person", person);
    if (group) s.set("group", group);
    if (from) s.set("from", from);
    if (to) s.set("to", to);
    if (p > 1) s.set("page", String(p));
    return `/log${s.size ? `?${s}` : ""}`;
  };

  return (
    <>
      <PageHeader title="Log" subtitle="Every change made in the portal, and every report decision made in the app." />
      <form className="mb-4 grid gap-2 sm:grid-cols-[1fr_1fr_auto_auto_auto]">
        <select name="person" defaultValue={person} className="field" aria-label="Person">
          <option value="">Everyone</option>
          {people.map((p) => (
            <option key={p.user_id} value={p.user_id}>
              @{p.username}
            </option>
          ))}
        </select>
        <select name="group" defaultValue={group} className="field" aria-label="Action">
          <option value="">All actions</option>
          {Object.entries(GROUPS).map(([k, label]) => (
            <option key={k} value={k}>
              {label}
            </option>
          ))}
        </select>
        <input type="date" name="from" defaultValue={from} className="field" aria-label="From" />
        <input type="date" name="to" defaultValue={to} className="field" aria-label="To" />
        <button className="btn btn-secondary" type="submit">
          Filter
        </button>
      </form>

      {error ? (
        <ErrorNote message="Couldn't load the log. Refresh to try again." />
      ) : shown.length === 0 ? (
        <EmptyState title="Nothing logged here" body="Changes show up as soon as someone makes one." />
      ) : (
        <Table
          head={
            <tr>
              <th className="px-4 py-3">When</th>
              <th className="px-4 py-3">Who</th>
              <th className="px-4 py-3">What</th>
              <th className="px-4 py-3">About</th>
              <th className="px-4 py-3">Reason and details</th>
            </tr>
          }
        >
          {shown.map((e) => {
            const href = targetHref(e);
            return (
              <tr key={e.id} className="align-top">
                <td className="whitespace-nowrap px-4 py-3 text-foam-muted">
                  <When iso={e.created_at} />
                </td>
                <td className="px-4 py-3">
                  <div>{e.actor_label ? `@${e.actor_label}` : "deleted account"}</div>
                  <div className="text-xs text-foam-faint">
                    {e.actor_role ?? ""} {e.source === "app" ? <Pill tone="faint">in the app</Pill> : null}
                  </div>
                </td>
                <td className="px-4 py-3">{ACTION_LABELS[e.action] ?? e.action}</td>
                <td className="px-4 py-3">
                  {href ? (
                    <Link className="hover:underline" href={href}>
                      {e.target_label ?? e.target_id}
                    </Link>
                  ) : (
                    (e.target_label ?? "–")
                  )}
                </td>
                <td className="max-w-sm px-4 py-3">
                  {e.reason ? <div className="text-foam">“{e.reason}”</div> : null}
                  <div className="break-words text-xs text-foam-faint">{summary(e.details)}</div>
                </td>
              </tr>
            );
          })}
        </Table>
      )}
      <Pager page={page} hasMore={hasMore} makeHref={makeHref} />
    </>
  );
}
