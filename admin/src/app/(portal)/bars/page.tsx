import type { Metadata } from "next";
import Link from "next/link";
import { EmptyState, ErrorNote, PageHeader, Pager, Pill, Table } from "@/components/ui";
import { requireStaff } from "@/lib/auth";
import { firstParam, pageParam, plural } from "@/lib/format";
import { can } from "@/lib/permissions";
import { service } from "@/lib/supabase/service";

export const metadata: Metadata = { title: "Bars · Splitsy Portal" };

const PAGE_SIZE = 50;

interface Row {
  id: string;
  name: string;
  address: string | null;
  country: string | null;
  status: string;
  stout_confidence: string | null;
  source: string;
  pending_review: boolean;
  rating_avg: number | null;
  rating_count: number;
  scan_count: number;
  open_reports: number;
  total_count: number;
}

export default async function BarsPage({ searchParams }: PageProps<"/bars">) {
  const staff = await requireStaff("view");
  const params = await searchParams;
  const q = firstParam(params.q);
  const country = firstParam(params.country).toUpperCase().slice(0, 2);
  const stout = firstParam(params.stout) || "any";
  const reported = firstParam(params.reported) === "1";
  const pending = firstParam(params.pending) === "1";
  const page = pageParam(params.page);
  const deleted = firstParam(params.deleted) === "1";

  const { data, error } = await service().rpc("admin_bars", {
    actor: staff.id,
    query: q,
    country_filter: country,
    stout_filter: ["any", "yes", "likely", "unknown"].includes(stout) ? stout : "any",
    reported_only: reported,
    pending_only: pending,
    max_rows: PAGE_SIZE,
    skip: (page - 1) * PAGE_SIZE,
  });
  const rows = (data ?? []) as Row[];
  const total = rows[0]?.total_count ?? 0;
  const makeHref = (p: number) => {
    const s = new URLSearchParams();
    if (q) s.set("q", q);
    if (country) s.set("country", country);
    if (stout !== "any") s.set("stout", stout);
    if (reported) s.set("reported", "1");
    if (pending) s.set("pending", "1");
    if (p > 1) s.set("page", String(p));
    return `/bars${s.size ? `?${s}` : ""}`;
  };

  return (
    <>
      <PageHeader
        title="Bars"
        subtitle={total ? `${plural(total, "bar")} match.` : "Every bar on the map, and suggestions waiting."}
        actions={
          <>
            {can(staff.role, "edit_bars") ? (
              <Link href="/bars/new" className="btn btn-primary">
                Add a bar
              </Link>
            ) : null}
            {can(staff.role, "merge_bars") ? (
              <Link href="/bars/merge" className="btn btn-secondary">
                Merge duplicates
              </Link>
            ) : null}
          </>
        }
      />
      {deleted ? <p className="mb-4 text-sm text-[#a6c493]">The bar was deleted with its splits. It&apos;s in the log.</p> : null}
      <form className="mb-4 grid grid-cols-2 gap-2 sm:grid-cols-[2fr_6rem_1fr_auto_auto_auto]">
        <input name="q" defaultValue={q} placeholder="Name, address or city" className="field col-span-2 sm:col-span-1" aria-label="Search bars" />
        <input name="country" defaultValue={country} placeholder="NL" maxLength={2} className="field uppercase" aria-label="Country code" />
        <select name="stout" defaultValue={stout} className="field" aria-label="Stout">
          <option value="any">Any stout status</option>
          <option value="yes">Confirmed pours stout</option>
          <option value="likely">Likely</option>
          <option value="unknown">Unknown</option>
        </select>
        <label className="flex items-center gap-2 text-sm text-foam-muted">
          <input type="checkbox" name="reported" value="1" defaultChecked={reported} className="accent-[#f3e9d7]" /> Reported
        </label>
        <label className="flex items-center gap-2 text-sm text-foam-muted">
          <input type="checkbox" name="pending" value="1" defaultChecked={pending} className="accent-[#f3e9d7]" /> Suggestions
        </label>
        <button className="btn btn-secondary" type="submit">
          Filter
        </button>
      </form>
      {error ? (
        <ErrorNote message="Couldn't load bars. Refresh to try again." />
      ) : rows.length === 0 ? (
        <EmptyState title="No bars match" />
      ) : (
        <Table
          head={
            <tr>
              <th className="px-4 py-3">Bar</th>
              <th className="px-4 py-3">Stout</th>
              <th className="px-4 py-3">Splits</th>
              <th className="px-4 py-3">Rating</th>
              <th className="px-4 py-3">Source</th>
            </tr>
          }
        >
          {rows.map((r) => (
            <tr key={r.id} className="hover:bg-white/[0.02]">
              <td className="px-4 py-3">
                <Link href={`/bars/${r.id}`} className="font-semibold hover:underline">
                  {r.name}
                </Link>{" "}
                {r.pending_review ? <Pill tone="gold">Suggestion</Pill> : null} {r.open_reports ? <Pill tone="ruby">{plural(r.open_reports, "report")}</Pill> : null}
                <div className="text-xs text-foam-muted">{[r.address, r.country].filter(Boolean).join(" · ") || "No address"}</div>
              </td>
              <td className="px-4 py-3">
                {r.stout_confidence === "yes" ? <Pill tone="moss">Confirmed</Pill> : r.stout_confidence === "likely" ? <Pill tone="faint">Likely</Pill> : <span className="text-foam-faint">Unknown</span>}
              </td>
              <td className="px-4 py-3 tabular-nums">{r.scan_count}</td>
              <td className="px-4 py-3 tabular-nums">{r.rating_avg ? `${r.rating_avg} (${r.rating_count})` : "–"}</td>
              <td className="px-4 py-3 text-foam-muted">{r.source === "osm" ? "OpenStreetMap" : "Added by hand"}</td>
            </tr>
          ))}
        </Table>
      )}
      <Pager page={page} hasMore={page * PAGE_SIZE < total} makeHref={makeHref} />
    </>
  );
}
