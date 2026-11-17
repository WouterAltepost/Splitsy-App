import type { Metadata } from "next";
import Link from "next/link";
import { ActionDialog } from "@/components/ActionDialog";
import { Card, EmptyState, ErrorNote, NotAllowedNote, PageHeader, Pill } from "@/components/ui";
import { When } from "@/components/When";
import { requireStaff } from "@/lib/auth";
import { plural } from "@/lib/format";
import { can } from "@/lib/permissions";
import { service } from "@/lib/supabase/service";
import { decideSuggestion, resolveReport } from "../bars/actions";

export const metadata: Metadata = { title: "Bar reports and tips · Splitsy Portal" };

interface Report {
  bar_id: string;
  bar_name: string;
  address: string | null;
  country: string | null;
  report_count: number;
  first_reported_at: string;
  notes: string[];
  reporters: string[];
  check_status: string | null;
  verdict: "serves_stout" | "no_stout" | "unclear" | null;
  confidence: string | null;
  evidence_url: string | null;
  check_note: string | null;
  split_count: number;
  stout_confidence: string | null;
}

interface Suggestion {
  bar_id: string;
  bar_name: string;
  address: string | null;
  country: string | null;
  suggested_by: string | null;
  suggested_by_id: string | null;
  suggested_at: string;
  check_status: string | null;
  verdict: Report["verdict"];
  confidence: string | null;
  evidence_url: string | null;
  check_note: string | null;
  split_count: number;
  strikes: number;
}

interface Offender {
  user_id: string;
  username: string;
  strikes: number;
  confirmed: number;
  locked_until: string | null;
}

const VERDICTS = {
  serves_stout: { label: "Serves stout", tone: "moss" },
  no_stout: { label: "No stout", tone: "ruby" },
  unclear: { label: "Unclear", tone: "faint" },
} as const;

function Verdict({ status, verdict, confidence, note, url }: { status: string | null; verdict: Report["verdict"]; confidence: string | null; note: string | null; url: string | null }) {
  if (status !== "done" || !verdict) {
    return (
      <p className="text-sm text-foam-muted">
        Claude&apos;s check: {status === "checking" ? "running now" : status === "failed" ? "failed (it retries)" : status === "queued" ? "waiting in the queue" : "not queued"}
      </p>
    );
  }
  const v = VERDICTS[verdict];
  return (
    <div className="space-y-1 text-sm">
      <div className="flex flex-wrap items-center gap-2">
        <span className="text-foam-muted">Claude&apos;s check:</span>
        <Pill tone={v.tone}>{v.label}</Pill>
        {confidence ? <span className="text-foam-muted">{confidence} confidence</span> : null}
      </div>
      {note ? <p className="text-foam">{note}</p> : null}
      {url ? (
        <a href={url} target="_blank" rel="noreferrer" className="break-all text-foam-muted underline hover:text-foam">
          {url}
        </a>
      ) : null}
    </div>
  );
}

export default async function BarReportsPage() {
  const staff = await requireStaff("view");
  const { data, error } = await service().rpc("admin_bar_tips", { actor: staff.id });
  const tips = (data ?? { reports: [], suggestions: [], offenders: [] }) as { reports: Report[]; suggestions: Suggestion[]; offenders: Offender[] };
  const mayDecide = can(staff.role, "bar_tips");

  return (
    <>
      <PageHeader
        title="Bar reports and tips"
        subtitle="“Doesn't serve stout” reports and suggested bars, with Claude's web check. Nothing is removed or added until someone decides here."
      />
      {!mayDecide ? (
        <div className="mb-4">
          <NotAllowedNote what="decide reports or suggestions" />
        </div>
      ) : null}
      {error ? <ErrorNote message="Couldn't load bar reports. Refresh to try again." /> : null}

      <h2 className="mb-3 font-serif text-xl font-semibold">Reported bars</h2>
      {tips.reports.length === 0 ? (
        <div className="mb-8">
          <EmptyState title="No open bar reports" body="When someone reports that a bar doesn't pour stout, it shows up here with Claude's check." />
        </div>
      ) : (
        <ul className="mb-8 flex flex-col gap-4">
          {tips.reports.map((r) => (
            <li key={r.bar_id} className="rounded-[20px] border border-hairline bg-surface p-4 sm:p-5">
              <div className="flex flex-wrap items-baseline justify-between gap-2">
                <Link href={`/bars/${r.bar_id}`} className="font-serif text-lg font-semibold hover:underline">
                  {r.bar_name}
                </Link>
                <span className="text-sm text-foam-muted">
                  {plural(r.report_count, "report")} since <When iso={r.first_reported_at} mode="date" />
                </span>
              </div>
              <p className="text-sm text-foam-muted">
                {[r.address, r.country].filter(Boolean).join(" · ") || "No address"} · {plural(r.split_count, "split")} here
              </p>
              <div className="mt-3 space-y-3">
                <Verdict status={r.check_status} verdict={r.verdict} confidence={r.confidence} note={r.check_note} url={r.evidence_url} />
                <p className="text-sm text-foam-muted">
                  Reported by {r.reporters.map((u) => `@${u}`).join(", ") || "deleted accounts"}
                  {r.notes.length ? <>: {r.notes.map((n) => `“${n}”`).join(", ")}</> : null}
                </p>
              </div>
              {mayDecide ? (
                <div className="mt-4 flex flex-wrap gap-2 border-t border-hairline pt-4">
                  <ActionDialog
                    action={resolveReport}
                    label="Keep the bar"
                    size="sm"
                    title={`Keep ${r.bar_name}?`}
                    description={`The reports close and each reporter gets a strike (3 in 90 days pause their tips for 30 days).${r.verdict === "serves_stout" ? " Claude found stout, so the bar is marked as pouring it." : ""}`}
                    hidden={{ bar_id: r.bar_id, decision: "keep" }}
                    confirmLabel="Keep"
                    confirmTone="primary"
                  />
                  <ActionDialog
                    action={resolveReport}
                    label="Remove the bar"
                    size="sm"
                    tone="danger"
                    title={`Remove ${r.bar_name} and its ${plural(r.split_count, "split")}?`}
                    description="The bar goes off the map with every split scanned there (and their photos). Each reporter earns a tip toward the Scout badge. A later import won't bring it back. This can't be undone."
                    hidden={{ bar_id: r.bar_id, decision: "remove" }}
                    reason="required"
                    confirmLabel="Remove for good"
                  />
                </div>
              ) : null}
            </li>
          ))}
        </ul>
      )}

      <h2 className="mb-3 font-serif text-xl font-semibold">Suggested bars</h2>
      {tips.suggestions.length === 0 ? (
        <div className="mb-8">
          <EmptyState title="No suggestions waiting" body="Claude approves clear “serves stout” suggestions by itself; the rest wait here." />
        </div>
      ) : (
        <ul className="mb-8 flex flex-col gap-4">
          {tips.suggestions.map((s) => (
            <li key={s.bar_id} className="rounded-[20px] border border-hairline bg-surface p-4 sm:p-5">
              <div className="flex flex-wrap items-baseline justify-between gap-2">
                <Link href={`/bars/${s.bar_id}`} className="font-serif text-lg font-semibold hover:underline">
                  {s.bar_name}
                </Link>
                <span className="text-sm text-foam-muted">
                  by{" "}
                  {s.suggested_by_id ? (
                    <Link href={`/users/${s.suggested_by_id}`} className="hover:underline">
                      @{s.suggested_by}
                    </Link>
                  ) : (
                    "a deleted account"
                  )}{" "}
                  · <When iso={s.suggested_at} mode="date" />
                </span>
              </div>
              <p className="text-sm text-foam-muted">
                {[s.address, s.country].filter(Boolean).join(" · ") || "No address"} · {plural(s.split_count, "split")} waiting ·{" "}
                {plural(s.strikes, "strike")}
              </p>
              <div className="mt-3">
                <Verdict status={s.check_status} verdict={s.verdict} confidence={s.confidence} note={s.check_note} url={s.evidence_url} />
              </div>
              {mayDecide ? (
                <div className="mt-4 flex flex-wrap gap-2 border-t border-hairline pt-4">
                  <ActionDialog
                    action={decideSuggestion}
                    label="Approve"
                    size="sm"
                    title={`Approve ${s.bar_name}?`}
                    description="It goes on the map as confirmed, the suggester's waiting splits count, and they earn a tip toward the Scout badge."
                    hidden={{ bar_id: s.bar_id, decision: "approve" }}
                    confirmLabel="Approve"
                    confirmTone="primary"
                  />
                  <ActionDialog
                    action={decideSuggestion}
                    label="Reject"
                    size="sm"
                    tone="danger"
                    title={`Reject ${s.bar_name}?`}
                    description="The bar is deleted; its splits stay as “not at a bar”. The suggester gets a strike."
                    hidden={{ bar_id: s.bar_id, decision: "reject" }}
                    confirmLabel="Reject"
                  />
                </div>
              ) : null}
            </li>
          ))}
        </ul>
      )}

      <Card title="People with strikes">
        {tips.offenders.length === 0 ? (
          <p className="text-sm text-foam-muted">Nobody has strikes in the last 90 days.</p>
        ) : (
          <ul className="divide-y divide-hairline text-sm">
            {tips.offenders.map((o) => (
              <li key={o.user_id} className="flex flex-wrap items-center justify-between gap-2 py-2">
                <Link href={`/users/${o.user_id}`} className="hover:underline">
                  @{o.username}
                </Link>
                <span className="flex items-center gap-2 text-foam-muted">
                  {plural(o.strikes, "strike")} · {o.confirmed} confirmed
                  {o.locked_until ? (
                    <Pill tone="ruby">
                      Paused until <When iso={o.locked_until} mode="date" />
                    </Pill>
                  ) : null}
                </span>
              </li>
            ))}
          </ul>
        )}
      </Card>
    </>
  );
}
