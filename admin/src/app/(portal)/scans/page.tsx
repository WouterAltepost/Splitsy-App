import type { Metadata } from "next";
import Link from "next/link";
import { EmptyState, ErrorNote, PageHeader, Pager, Photo, Pill, ScoreBadge } from "@/components/ui";
import { When } from "@/components/When";
import { requireStaff } from "@/lib/auth";
import { firstParam, pageParam, plural, REJECT_LABELS } from "@/lib/format";
import { signedUrls } from "@/lib/photos";
import { can } from "@/lib/permissions";
import { service } from "@/lib/supabase/service";

export const metadata: Metadata = { title: "Scans · Splitsy Portal" };

const PAGE_SIZE = 48;

interface Row {
  id: string;
  username: string;
  bar_name: string | null;
  status: string;
  reject_reason: string | null;
  score: number | null;
  tier: string | null;
  original_score: number | null;
  score_adjusted_at: string | null;
  at_bar: boolean;
  photo_path: string;
  created_at: string;
  total_count: number;
}

function int(value: string): number | null {
  const n = Number.parseInt(value, 10);
  return Number.isFinite(n) ? Math.max(0, Math.min(100, n)) : null;
}

export default async function ScansPage({ searchParams }: PageProps<"/scans">) {
  const staff = await requireStaff("view");
  const params = await searchParams;
  const f = {
    user: firstParam(params.user),
    bar: firstParam(params.bar),
    from: firstParam(params.from),
    to: firstParam(params.to),
    min: firstParam(params.min),
    max: firstParam(params.max),
    status: firstParam(params.status) || "any",
    adjusted: firstParam(params.adjusted) === "1",
  };
  const page = pageParam(params.page);
  const removed = firstParam(params.removed) === "1";
  const day = /^\d{4}-\d{2}-\d{2}$/;
  const { data, error } = await service().rpc("admin_scans", {
    actor: staff.id,
    user_query: f.user,
    bar_query: f.bar,
    crew_id: null,
    from_at: day.test(f.from) ? `${f.from}T00:00:00Z` : null,
    to_at: day.test(f.to) ? new Date(Date.parse(`${f.to}T00:00:00Z`) + 86_400_000).toISOString() : null,
    min_score: int(f.min),
    max_score: int(f.max),
    status_filter: ["any", "scored", "rejected", "failed"].includes(f.status) ? f.status : "any",
    adjusted: f.adjusted,
    max_rows: PAGE_SIZE,
    skip: (page - 1) * PAGE_SIZE,
  });
  const rows = (data ?? []) as Row[];
  const total = rows[0]?.total_count ?? 0;
  const photos = await signedUrls("scans", rows.map((r) => r.photo_path));
  const makeHref = (p: number) => {
    const s = new URLSearchParams();
    for (const [k, v] of Object.entries(f)) if (v && v !== "any") s.set(k, v === true ? "1" : String(v));
    if (p > 1) s.set("page", String(p));
    return `/scans${s.size ? `?${s}` : ""}`;
  };

  return (
    <>
      <PageHeader
        title="Scans"
        subtitle={total ? `${plural(total, "scan")} match, newest first.` : "Every scan, newest first."}
        actions={
          can(staff.role, "manage") ? (
            <Link href="/scans/new" className="btn btn-primary">
              Add a split
            </Link>
          ) : null
        }
      />
      {removed ? <p className="mb-4 text-sm text-[#a6c493]">The split was removed and its owner told.</p> : null}
      <form className="mb-5 grid grid-cols-2 gap-2 sm:grid-cols-4 lg:grid-cols-8">
        <input name="user" defaultValue={f.user} placeholder="@username or name" className="field col-span-2" aria-label="User" />
        <input name="bar" defaultValue={f.bar} placeholder="Bar" className="field col-span-2" aria-label="Bar" />
        <input type="date" name="from" defaultValue={f.from} className="field" aria-label="From" />
        <input type="date" name="to" defaultValue={f.to} className="field" aria-label="To" />
        <input name="min" defaultValue={f.min} inputMode="numeric" placeholder="Min score" className="field" aria-label="Minimum score" />
        <input name="max" defaultValue={f.max} inputMode="numeric" placeholder="Max score" className="field" aria-label="Maximum score" />
        <select name="status" defaultValue={f.status} className="field col-span-2" aria-label="Status">
          <option value="any">Scored and rejected</option>
          <option value="scored">Scored</option>
          <option value="rejected">Rejected</option>
          <option value="failed">Failed</option>
        </select>
        <label className="col-span-2 flex items-center gap-2 text-sm text-foam-muted">
          <input type="checkbox" name="adjusted" value="1" defaultChecked={f.adjusted} className="accent-[#f3e9d7]" /> Only adjusted scores
        </label>
        <button className="btn btn-secondary col-span-2 sm:col-span-1" type="submit">
          Filter
        </button>
      </form>
      {error ? (
        <ErrorNote message="Couldn't load scans. Refresh to try again." />
      ) : rows.length === 0 ? (
        <EmptyState title="No scans match" body="Loosen a filter, or clear them all." action={<Link className="btn btn-secondary" href="/scans">Clear filters</Link>} />
      ) : (
        <ul className="grid grid-cols-2 gap-3 sm:grid-cols-3 lg:grid-cols-4 xl:grid-cols-6">
          {rows.map((r) => (
            <li key={r.id}>
              <Link href={`/scans/${r.id}`} className="block rounded-[18px] border border-hairline bg-surface p-2 transition-colors hover:border-hairline-strong">
                <Photo url={photos.get(r.photo_path)} alt={`Split by @${r.username}`} link={false} className="aspect-square" />
                <div className="mt-2 flex items-center justify-between gap-1">
                  {r.status === "scored" ? (
                    <ScoreBadge score={r.score} tier={r.tier} />
                  ) : (
                    <Pill tone="faint">{r.status === "rejected" ? (REJECT_LABELS[r.reject_reason ?? ""] ?? "Rejected") : "Failed"}</Pill>
                  )}
                  {r.score_adjusted_at ? <Pill tone="gold">was {r.original_score}</Pill> : null}
                </div>
                <div className="mt-1 truncate text-sm">@{r.username}</div>
                <div className="truncate text-xs text-foam-muted">
                  {r.bar_name ?? "No bar"}
                  {r.bar_name && !r.at_bar ? " (not at the bar)" : ""}
                </div>
                <div className="text-xs text-foam-faint">
                  <When iso={r.created_at} />
                </div>
              </Link>
            </li>
          ))}
        </ul>
      )}
      <Pager page={page} hasMore={page * PAGE_SIZE < total} makeHref={makeHref} />
    </>
  );
}
