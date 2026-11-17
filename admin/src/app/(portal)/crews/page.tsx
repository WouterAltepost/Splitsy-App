import type { Metadata } from "next";
import Link from "next/link";
import { EmptyState, ErrorNote, PageHeader, Pager, Pill, Table } from "@/components/ui";
import { When } from "@/components/When";
import { requireStaff } from "@/lib/auth";
import { firstParam, pageParam, plural } from "@/lib/format";
import { service } from "@/lib/supabase/service";

export const metadata: Metadata = { title: "Crews · Splitsy Portal" };

const PAGE_SIZE = 50;

interface Row {
  id: string;
  name: string;
  emoji: string;
  invite_code: string;
  created_at: string;
  member_count: number;
  owner_username: string | null;
  round_kind: string | null;
  current_round: string | null;
  round_ends_at: string | null;
  scans_30d: number;
  total_count: number;
}

export default async function CrewsPage({ searchParams }: PageProps<"/crews">) {
  const staff = await requireStaff("view");
  const params = await searchParams;
  const q = firstParam(params.q);
  const page = pageParam(params.page);
  const { data, error } = await service().rpc("admin_crews", {
    actor: staff.id,
    query: q,
    max_rows: PAGE_SIZE,
    skip: (page - 1) * PAGE_SIZE,
  });
  const rows = (data ?? []) as Row[];
  const total = rows[0]?.total_count ?? 0;
  const makeHref = (p: number) => `/crews?${new URLSearchParams({ ...(q ? { q } : {}), ...(p > 1 ? { page: String(p) } : {}) })}`;

  return (
    <>
      <PageHeader title="Crews and rounds" subtitle={total ? `${plural(total, "crew")}.` : "Every crew, with its current round."} />
      <form className="mb-4 flex gap-2" role="search">
        <input name="q" defaultValue={q} placeholder="Crew name, invite code or a member's @username" className="field" aria-label="Search crews" />
        <button className="btn btn-secondary" type="submit">
          Search
        </button>
      </form>
      {error ? (
        <ErrorNote message="Couldn't load crews. Refresh to try again." />
      ) : rows.length === 0 ? (
        <EmptyState title="No crews found" />
      ) : (
        <Table
          head={
            <tr>
              <th className="px-4 py-3">Crew</th>
              <th className="px-4 py-3">Members</th>
              <th className="px-4 py-3">Current round</th>
              <th className="px-4 py-3">Splits, 30 days</th>
              <th className="px-4 py-3">Created</th>
            </tr>
          }
        >
          {rows.map((r) => (
            <tr key={r.id} className="hover:bg-white/[0.02]">
              <td className="px-4 py-3">
                <Link href={`/crews/${r.id}`} className="font-semibold hover:underline">
                  {r.emoji} {r.name}
                </Link>
                <div className="text-xs text-foam-muted">
                  owner @{r.owner_username ?? "–"} · code {r.invite_code}
                </div>
              </td>
              <td className="px-4 py-3 tabular-nums">{r.member_count}</td>
              <td className="px-4 py-3">
                {r.current_round ? (
                  <>
                    {r.current_round} {r.round_kind === "ongoing" ? <Pill tone="faint">ongoing</Pill> : null}
                    <div className="text-xs text-foam-muted">
                      ends <When iso={r.round_ends_at} mode="date" />
                    </div>
                  </>
                ) : (
                  <span className="text-foam-faint">No round running</span>
                )}
              </td>
              <td className="px-4 py-3 tabular-nums">{r.scans_30d}</td>
              <td className="px-4 py-3 text-foam-muted">
                <When iso={r.created_at} mode="date" />
              </td>
            </tr>
          ))}
        </Table>
      )}
      <Pager page={page} hasMore={page * PAGE_SIZE < total} makeHref={makeHref} />
    </>
  );
}
