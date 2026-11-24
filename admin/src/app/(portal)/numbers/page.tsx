import type { Metadata } from "next";
import Link from "next/link";
import type { ReactNode } from "react";
import { ActionDialog } from "@/components/ActionDialog";
import { TimeChart } from "@/components/TimeChart";
import { Card, ErrorNote, PageHeader, Stat } from "@/components/ui";
import { requireStaff } from "@/lib/auth";
import { firstParam, isoDay, percent, plural, REJECT_LABELS, usd } from "@/lib/format";
import { can } from "@/lib/permissions";
import { liveAppStoreVersion } from "@/lib/appstore";
import { service } from "@/lib/supabase/service";
import { compareVersions } from "@/lib/version";
import { setCap, setMinVersion } from "./actions";

export const metadata: Metadata = { title: "Numbers · Splitsy Portal" };

type Row = Record<string, string | number | null>;

interface Growth {
  days: { day: string; signups: number; dau: number; wau: number }[];
  total_users: number;
  signups: number;
  active: number;
  retention: { week1_cohort: number; week1_back: number; week4_cohort: number; week4_back: number };
}
interface Scans {
  days: { day: string; scored: number; rejected: number; failed: number; average: number | null }[];
  totals: { all: number; scored: number; rejected: number; failed: number; average: number | null; perfect: number; at_bar: number; people: number; adjusted: number };
  reasons: { reason: string; count: number }[];
  bars: { id: string; name: string; country: string | null; scans: number; average: number | null }[];
  cities: { city: string; country: string | null; scans: number; bars: number }[];
}
interface Social {
  days: { day: string; crews: number; follows: number; plans: number; reports: number }[];
  totals: { crews: number; crews_new: number; active_rounds: number; plans_new: number; follows_new: number; follow_requests_new: number; duels_new: number; reports_new: number };
}
interface Money {
  caps: { kind: string; cap: number; unit: "usd" | "calls"; updated_at: string; updated_by: string | null }[];
  months: { month: string; kind: string; calls: number; cost_usd: number | null }[];
}

const PERIODS = [
  ["7", "7 days"],
  ["30", "30 days"],
  ["90", "90 days"],
  ["365", "A year"],
] as const;

/** What each cap is, where its default lives and what it costs. */
const CAPS: Record<string, { label: string; usage: string; detail: string }> = {
  scan: { label: "Scan scoring", usage: "scan", detail: "Claude scores every split, about $0.03–0.05 each. At the cap the scanner pauses until the 1st." },
  cell_research: { label: "Bar research", usage: "cell_research", detail: "Claude researches newly imported map cells for stout." },
  bar_report_check: { label: "Report checks", usage: "bar_report_check", detail: "Claude checks reported and suggested bars, about $0.03 each." },
  google_photo: { label: "Google photos", usage: "google_photo", detail: "One call per photo shown. Google's free monthly allowance is about 1,000." },
  google_details: { label: "Google place details", usage: "google_details", detail: "One call per bar gallery opened." },
  google_search: { label: "Google place search", usage: "google_search", detail: "Finding a bar's Google place, once per bar." },
};

function Section({ title, children }: { title: string; children: ReactNode }) {
  return (
    <section className="mb-10">
      <h2 className="mb-3 font-serif text-2xl font-semibold">{title}</h2>
      {children}
    </section>
  );
}

function DataTable({ rows, columns }: { rows: Row[]; columns: [string, string][] }) {
  return (
    <details className="mt-3">
      <summary className="cursor-pointer text-xs text-foam-muted hover:text-foam">Show as a table</summary>
      <div className="mt-2 max-h-64 overflow-auto rounded-[12px] border border-hairline">
        <table className="w-full text-left text-xs tabular-nums">
          <thead className="sticky top-0 bg-raised text-foam-muted">
            <tr>
              {columns.map(([, label]) => (
                <th key={label} className="px-3 py-1.5 font-medium">
                  {label}
                </th>
              ))}
            </tr>
          </thead>
          <tbody className="divide-y divide-hairline">
            {rows.map((r, i) => (
              <tr key={i}>
                {columns.map(([key]) => (
                  <td key={key} className="px-3 py-1">
                    {r[key] ?? "–"}
                  </td>
                ))}
              </tr>
            ))}
          </tbody>
        </table>
      </div>
    </details>
  );
}

function Meter({ value, max }: { value: number; max: number }) {
  const share = max > 0 ? Math.min(1, value / max) : 1;
  const tone = share >= 0.9 ? "bg-ruby" : share >= 0.7 ? "bg-[#B3893A]" : "bg-moss";
  return (
    <div className="h-2 overflow-hidden rounded-full bg-raised" role="meter" aria-valuemin={0} aria-valuemax={max} aria-valuenow={value}>
      <div className={`h-full rounded-full ${tone}`} style={{ width: `${Math.max(2, share * 100)}%` }} />
    </div>
  );
}

function capValue(kind: string, unit: "usd" | "calls", value: number) {
  return unit === "usd" ? usd(value) : `${Math.round(value).toLocaleString("en-GB")} calls`;
}

export default async function NumbersPage({ searchParams }: PageProps<"/numbers">) {
  const staff = await requireStaff("view");
  const sp = await searchParams;
  const preset = firstParam(sp.days) || "30";
  const day = /^\d{4}-\d{2}-\d{2}$/;
  const customFrom = firstParam(sp.from);
  const customTo = firstParam(sp.to);
  const today = new Date();
  const toDay = day.test(customTo) ? customTo : isoDay(today);
  const fromDay = day.test(customFrom)
    ? customFrom
    : isoDay(new Date(Date.parse(`${toDay}T00:00:00Z`) - (Math.max(1, Math.min(400, Number(preset) || 30)) - 1) * 86_400_000));
  const db = service();
  const args = { actor: staff.id, from_day: fromDay, to_day: toDay };
  const [growthRes, scansRes, socialRes, moneyRes, versionRes, liveVersion, boardRes] = await Promise.all([
    db.rpc("admin_stats_growth", args),
    db.rpc("admin_stats_scans", args),
    db.rpc("admin_stats_social", args),
    db.rpc("admin_stats_money", { actor: staff.id, months: 6 }),
    db.from("app_versions").select("min_ios_version, updated_at, profiles(username)").maybeSingle(),
    liveAppStoreVersion(),
    db.rpc("admin_global_leaderboard", { actor: staff.id }),
  ]);
  const board = (boardRes.data ?? []) as { rank: number; user_id: string; username: string; display_name: string; points: number; split_count: number; best_score: number }[];
  const appVersion = versionRes.data as { min_ios_version: string; updated_at: string; profiles: { username: string } | null } | null;
  const growth = growthRes.data as Growth | null;
  const scans = scansRes.data as Scans | null;
  const social = socialRes.data as Social | null;
  const money = moneyRes.data as Money | null;
  const anyError = growthRes.error || scansRes.error || socialRes.error || moneyRes.error;
  const thisMonth = isoDay(new Date(Date.UTC(today.getUTCFullYear(), today.getUTCMonth(), 1)));
  const usageFor = (kind: string, month: string) => money?.months.find((m) => m.kind === kind && m.month === month);
  const pastMonths = [...new Set((money?.months ?? []).map((m) => m.month))].filter((m) => m !== thisMonth);

  return (
    <>
      <PageHeader
        title="Numbers"
        subtitle={`${fromDay} to ${toDay}, counted in Amsterdam time.`}
        actions={
          <nav className="flex flex-wrap gap-1" aria-label="Period">
            {PERIODS.map(([d, label]) => (
              <Link key={d} href={`/numbers?days=${d}`} className={`btn !min-h-[34px] !text-[0.82rem] ${!customFrom && preset === d ? "btn-primary" : "btn-secondary"}`}>
                {label}
              </Link>
            ))}
          </nav>
        }
      />
      <form className="mb-6 flex flex-wrap items-center gap-2 text-sm">
        <span className="text-foam-muted">Or pick dates:</span>
        <input type="date" name="from" defaultValue={customFrom || fromDay} className="field !w-auto" aria-label="From" />
        <input type="date" name="to" defaultValue={customTo || toDay} className="field !w-auto" aria-label="To" />
        <button className="btn btn-secondary !min-h-[38px]" type="submit">
          Show
        </button>
      </form>
      {anyError ? <ErrorNote message="Some numbers couldn't load. Check the dates (at most 400 days), or refresh." /> : null}

      {growth ? (
        <Section title="Growth">
          <div className="mb-4 grid gap-3 sm:grid-cols-2 lg:grid-cols-4">
            <Stat label="Users" value={growth.total_users.toLocaleString("en-GB")} hint="All accounts now" />
            <Stat label="New in this period" value={growth.signups} hint="Signups" />
            <Stat label="Active in this period" value={growth.active} hint="Signed in or did something" />
            <Stat
              label="Came back"
              value={growth.retention.week1_cohort ? percent(growth.retention.week1_back, growth.retention.week1_cohort) : "–"}
              hint={`after 1 week (${growth.retention.week1_back}/${growth.retention.week1_cohort}) · after 4 weeks ${
                growth.retention.week4_cohort ? `${percent(growth.retention.week4_back, growth.retention.week4_cohort)} (${growth.retention.week4_back}/${growth.retention.week4_cohort})` : "–"
              }`}
            />
          </div>
          <div className="grid gap-4 lg:grid-cols-2">
            <Card title="Signups per day">
              <TimeChart data={growth.days} series={[{ key: "signups", label: "Signups" }]} />
              <DataTable rows={growth.days} columns={[["day", "Day"], ["signups", "Signups"]]} />
            </Card>
            <Card title="Active people">
              <TimeChart data={growth.days} kind="line" series={[{ key: "dau", label: "That day" }, { key: "wau", label: "In the 7 days up to it" }]} />
              <DataTable rows={growth.days} columns={[["day", "Day"], ["dau", "Daily"], ["wau", "Weekly"]]} />
            </Card>
          </div>
          <p className="mt-2 text-xs text-foam-faint">
            Came back: of the people who joined in this period (and long enough ago), how many were active 7–13 days and 28–34 days after joining.
          </p>
        </Section>
      ) : null}

      {scans ? (
        <Section title="Scans">
          <div className="mb-4 grid gap-3 sm:grid-cols-2 lg:grid-cols-4">
            <Stat label="Scored splits" value={scans.totals.scored} hint={`${plural(scans.totals.people, "person", "people")} · ${scans.totals.at_bar} at a bar`} />
            <Stat label="Average score" value={scans.totals.average ?? "–"} hint={`${plural(scans.totals.perfect, "perfect split")}`} />
            <Stat label="Rejected" value={percent(scans.totals.rejected, scans.totals.all)} hint={`${scans.totals.rejected} of ${scans.totals.all} scans · ${scans.totals.failed} failed`} />
            <Stat label="Adjusted" value={scans.totals.adjusted} hint="Scores changed by a founder" />
          </div>
          <div className="grid gap-4 lg:grid-cols-2">
            <Card title="Scans per day">
              <TimeChart data={scans.days} series={[{ key: "scored", label: "Scored" }, { key: "rejected", label: "Rejected" }]} />
              <DataTable rows={scans.days} columns={[["day", "Day"], ["scored", "Scored"], ["rejected", "Rejected"], ["failed", "Failed"]]} />
            </Card>
            <Card title="Average score per day">
              <TimeChart data={scans.days} kind="line" series={[{ key: "average", label: "Average score" }]} domain={[0, 100]} />
              <DataTable rows={scans.days} columns={[["day", "Day"], ["average", "Average"]]} />
            </Card>
            <Card title="Why scans were rejected">
              {scans.reasons.length === 0 ? (
                <p className="text-sm text-foam-muted">No rejections in this period.</p>
              ) : (
                <ul className="space-y-2.5">
                  {scans.reasons.map((r) => (
                    <li key={r.reason}>
                      <div className="mb-1 flex justify-between text-sm">
                        <span>{REJECT_LABELS[r.reason] ?? r.reason}</span>
                        <span className="tabular-nums text-foam-muted">{r.count}</span>
                      </div>
                      <div className="h-2 overflow-hidden rounded-full bg-raised">
                        <div className="h-full rounded-full bg-[#B3893A]" style={{ width: `${(r.count / scans.reasons[0].count) * 100}%` }} />
                      </div>
                    </li>
                  ))}
                </ul>
              )}
            </Card>
            <Card title="Busiest bars and cities">
              <div className="grid gap-4 sm:grid-cols-2">
                <ol className="space-y-1.5 text-sm">
                  {scans.bars.map((b) => (
                    <li key={b.id} className="flex justify-between gap-2">
                      <Link href={`/bars/${b.id}`} className="truncate hover:underline">
                        {b.name}
                      </Link>
                      <span className="shrink-0 tabular-nums text-foam-muted">{b.scans}</span>
                    </li>
                  ))}
                  {scans.bars.length === 0 ? <li className="text-foam-muted">No splits at bars yet.</li> : null}
                </ol>
                <ol className="space-y-1.5 text-sm">
                  {scans.cities.map((c) => (
                    <li key={`${c.city}-${c.country}`} className="flex justify-between gap-2">
                      <span className="truncate">
                        {c.city}
                        {c.country ? <span className="text-foam-faint"> · {c.country}</span> : null}
                      </span>
                      <span className="shrink-0 tabular-nums text-foam-muted">{c.scans}</span>
                    </li>
                  ))}
                </ol>
              </div>
            </Card>
          </div>
        </Section>
      ) : null}

      {money ? (
        <Section title="Money">
          <p className="mb-3 text-sm text-foam-muted">
            This month&apos;s paid use against each monthly cap (UTC months). The functions stop at the cap.
            {can(staff.role, "spend_caps") ? " Founders can change a cap; the code's value stays the fallback." : ""}
          </p>
          <div className="grid gap-3 md:grid-cols-2 lg:grid-cols-3">
            {[...money.caps].sort((a, b) => Object.keys(CAPS).indexOf(a.kind) - Object.keys(CAPS).indexOf(b.kind)).map((c) => {
              const info = CAPS[c.kind];
              const use = usageFor(info?.usage ?? c.kind, thisMonth);
              const used = c.unit === "usd" ? Number(use?.cost_usd ?? 0) : Number(use?.calls ?? 0);
              return (
                <div key={c.kind} className="flex flex-col gap-2 rounded-[20px] border border-hairline bg-surface p-4">
                  <div className="flex items-start justify-between gap-2">
                    <div>
                      <div className="font-semibold">{info?.label ?? c.kind}</div>
                      <div className="text-xs text-foam-faint">{info?.detail}</div>
                    </div>
                  </div>
                  <div className="font-[family-name:var(--font-rounded)] text-2xl font-bold tabular-nums">
                    {capValue(c.kind, c.unit, used)} <span className="text-base font-semibold text-foam-muted">of {capValue(c.kind, c.unit, Number(c.cap))}</span>
                  </div>
                  <Meter value={used} max={Number(c.cap)} />
                  <div className="flex items-center justify-between gap-2 text-xs text-foam-faint">
                    <span>{c.updated_by ? `Cap set by @${c.updated_by}` : "Cap from the code"}</span>
                    {can(staff.role, "spend_caps") ? (
                      <ActionDialog
                        action={setCap}
                        label="Change cap"
                        size="sm"
                        tone="ghost"
                        title={`${info?.label ?? c.kind}: monthly cap`}
                        description={
                          c.unit === "usd"
                            ? "In US dollars per month, up to $500. Raising it means more paid spend on the Anthropic account."
                            : "In calls per month, up to 5,000. Above Google's free allowance (about 1,000 a month) calls cost money."
                        }
                        hidden={{ kind: c.kind }}
                        reason="required"
                        confirmLabel="Save cap"
                        confirmTone="primary"
                      >
                        <label className="block">
                          <span className="label">New cap ({c.unit === "usd" ? "$" : "calls"})</span>
                          <input name="cap" type="number" min={0} max={c.unit === "usd" ? 500 : 5000} step={c.unit === "usd" ? 0.5 : 1} required defaultValue={Number(c.cap)} className="field" />
                        </label>
                      </ActionDialog>
                    ) : null}
                  </div>
                </div>
              );
            })}
          </div>
          {pastMonths.length ? (
            <Card title="Earlier months" className="mt-4">
              <div className="overflow-x-auto">
                <table className="w-full min-w-[520px] text-left text-sm tabular-nums">
                  <thead className="text-xs uppercase tracking-wide text-foam-muted">
                    <tr>
                      <th className="py-2">Month</th>
                      {Object.entries(CAPS).map(([k, v]) => (
                        <th key={k} className="py-2">
                          {v.label}
                        </th>
                      ))}
                    </tr>
                  </thead>
                  <tbody className="divide-y divide-hairline">
                    {pastMonths.map((m) => (
                      <tr key={m}>
                        <td className="py-2">{m.slice(0, 7)}</td>
                        {Object.entries(CAPS).map(([k]) => {
                          const u = usageFor(k, m);
                          return (
                            <td key={k} className="py-2 text-foam-muted">
                              {!u ? "–" : u.cost_usd !== null ? usd(u.cost_usd) : u.calls}
                            </td>
                          );
                        })}
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            </Card>
          ) : null}
        </Section>
      ) : null}

      <Section title="Splitsy leaderboard">
        <p className="mb-3 text-sm text-foam-muted">
          Everyone in the app this month (Amsterdam time), by total points of their scored splits. People who switched
          it off in Settings and suspended accounts are left out.
        </p>
        {boardRes.error ? (
          <ErrorNote message="The leaderboard couldn't load. Refresh to try again." />
        ) : board.length === 0 ? (
          <p className="text-sm text-foam-faint">No scored splits yet this month.</p>
        ) : (
          <div className="max-h-[420px] overflow-auto rounded-[20px] border border-hairline bg-surface">
            <table className="w-full min-w-[480px] text-left text-sm tabular-nums">
              <thead className="sticky top-0 bg-raised text-xs uppercase tracking-wide text-foam-muted">
                <tr>
                  <th className="px-4 py-2">#</th>
                  <th className="py-2">Person</th>
                  <th className="py-2">Points</th>
                  <th className="py-2">Splits</th>
                  <th className="px-4 py-2">Best</th>
                </tr>
              </thead>
              <tbody className="divide-y divide-hairline">
                {board.map((row) => (
                  <tr key={row.user_id}>
                    <td className="px-4 py-2 text-foam-muted">{row.rank}</td>
                    <td className="py-2">
                      <Link href={`/users/${row.user_id}`} className="hover:underline">
                        {row.display_name}
                      </Link>{" "}
                      <span className="text-foam-faint">@{row.username}</span>
                    </td>
                    <td className="py-2 font-semibold">{row.points.toLocaleString("en-GB")}</td>
                    <td className="py-2 text-foam-muted">{row.split_count}</td>
                    <td className="px-4 py-2 text-foam-muted">{row.best_score}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
      </Section>

      {appVersion ? (
        <Section title="App updates">
          <p className="mb-3 text-sm text-foam-muted">
            Apps older than the minimum show &ldquo;Time to update&rdquo; when they open, with no way past it except
            the App Store; that&rsquo;s every version from 1.2.0 on. 1.0.0 and 1.1.0 can&rsquo;t show it: below the
            minimum they can no longer score splits and are told to update. Raise it once a new version is live and
            you want everyone on it; 1.0.0 means nobody is blocked.
          </p>
          <div className="grid gap-3 md:grid-cols-2 lg:grid-cols-3">
            <div className="flex flex-col gap-2 rounded-[20px] border border-hairline bg-surface p-4">
              <div className="font-semibold">Live on the App Store</div>
              <div className="font-[family-name:var(--font-rounded)] text-2xl font-bold tabular-nums">{liveVersion ?? "–"}</div>
              <div className="text-xs text-foam-faint">
                {liveVersion ? "Apple's lookup can lag a few hours behind a release." : "Couldn't reach the App Store just now."}
              </div>
            </div>
            <div className="flex flex-col gap-2 rounded-[20px] border border-hairline bg-surface p-4">
              <div className="font-semibold">Minimum version</div>
              <div className="font-[family-name:var(--font-rounded)] text-2xl font-bold tabular-nums">{appVersion.min_ios_version}</div>
              <div className="flex items-center justify-between gap-2 text-xs text-foam-faint">
                <span>
                  {compareVersions(appVersion.min_ios_version, "1.0.0") <= 0
                    ? "Nobody is blocked."
                    : appVersion.profiles
                      ? `Set by @${appVersion.profiles.username}`
                      : "Older versions must update."}
                </span>
                {can(staff.role, "manage") ? (
                  <ActionDialog
                    action={setMinVersion}
                    label="Change minimum"
                    size="sm"
                    tone="ghost"
                    title="Minimum app version"
                    description="Everyone on an older version is stopped by an update screen the next time they open Splitsy (from 1.2.0 on), or can no longer score splits (1.0.0 and 1.1.0), until they update. It can't be higher than the version live on the App Store. Type 1.0.0 to switch it off."
                    reason="required"
                    confirmLabel="Save minimum"
                    confirmTone="primary"
                  >
                    <label className="block">
                      <span className="label">Minimum version</span>
                      <input name="version" required pattern="[0-9]{1,3}(\.[0-9]{1,3}){1,2}" defaultValue={liveVersion ?? appVersion.min_ios_version} className="field" />
                    </label>
                  </ActionDialog>
                ) : null}
              </div>
            </div>
          </div>
        </Section>
      ) : null}

      {social ? (
        <Section title="Social">
          <div className="mb-4 grid gap-3 sm:grid-cols-2 lg:grid-cols-4">
            <Stat label="Crews" value={social.totals.crews} hint={`${social.totals.crews_new} new in this period`} />
            <Stat label="Rounds running" value={social.totals.active_rounds} hint="Right now" />
            <Stat label="Plans made" value={social.totals.plans_new} hint="Nights planned in crews" />
            <Stat label="Reports" value={social.totals.reports_new} hint={`${social.totals.follow_requests_new} follow requests sent`} />
          </div>
          <div className="grid gap-4 md:grid-cols-2">
            {(
              [
                ["crews", "Crews created per day"],
                ["follows", "Follow requests per day"],
                ["plans", "Plans per day"],
                ["reports", "Reports per day"],
              ] as const
            ).map(([key, title]) => (
              <Card key={key} title={title}>
                <TimeChart data={social.days} series={[{ key, label: title.replace(" per day", "") }]} height={160} />
                <DataTable rows={social.days} columns={[["day", "Day"], [key, title.replace(" per day", "")]]} />
              </Card>
            ))}
          </div>
        </Section>
      ) : null}
    </>
  );
}
