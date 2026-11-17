import type { Metadata } from "next";
import Link from "next/link";
import { ActionDialog } from "@/components/ActionDialog";
import { Card, ErrorNote, KeyValues, PageHeader } from "@/components/ui";
import { UUID } from "@/lib/actions";
import { requireStaff } from "@/lib/auth";
import { firstParam, plural } from "@/lib/format";
import { messageFor } from "@/lib/errors";
import { service } from "@/lib/supabase/service";
import { mergeBars } from "../actions";

export const metadata: Metadata = { title: "Merge bars · Splitsy Portal" };

interface Found {
  id: string;
  name: string;
  address: string | null;
  scan_count: number;
}

interface Preview {
  keep: { id: string; name: string; address: string | null; osm_ref: string | null; scans: number; pending: boolean };
  drop: { id: string; name: string; address: string | null; osm_ref: string | null; scans: number; pending: boolean };
  distance_m: number;
  moves: Record<"scans" | "ratings" | "ratings_dropped" | "favourites" | "plans" | "reports" | "tips" | "photos", number>;
}

function Picker({ label, param, value, others }: { label: string; param: "keep" | "drop"; value: string; others: Record<string, string> }) {
  return (
    <form className="flex gap-2">
      {Object.entries(others).map(([k, v]) => (v ? <input key={k} type="hidden" name={k} value={v} /> : null))}
      <input name={`${param}_q`} defaultValue={value} placeholder={label} className="field" aria-label={label} />
      <button className="btn btn-secondary" type="submit">
        Find
      </button>
    </form>
  );
}

async function find(actor: string, q: string): Promise<Found[]> {
  if (q.length < 2) return [];
  const { data } = await service().rpc("admin_bars", { actor, query: q, max_rows: 8, skip: 0 });
  return (data ?? []) as Found[];
}

export default async function MergePage({ searchParams }: PageProps<"/bars/merge">) {
  const staff = await requireStaff("merge_bars");
  const sp = await searchParams;
  const keep = firstParam(sp.keep);
  const drop = firstParam(sp.drop);
  const keepQ = firstParam(sp.keep_q);
  const dropQ = firstParam(sp.drop_q);
  const [keepFound, dropFound] = await Promise.all([find(staff.id, keepQ), find(staff.id, dropQ)]);
  const both = UUID.test(keep) && UUID.test(drop);
  const preview = both ? await service().rpc("admin_merge_preview", { actor: staff.id, keep_id: keep, drop_id: drop }) : null;
  const p = preview?.data as Preview | null;
  const href = (k: string, d: string) => `/bars/merge?${new URLSearchParams({ ...(k ? { keep: k } : {}), ...(d ? { drop: d } : {}) })}`;

  return (
    <>
      <div className="mb-2 text-sm">
        <Link href="/bars" className="text-foam-muted hover:text-foam">
          ← Bars
        </Link>
      </div>
      <PageHeader title="Merge duplicate bars" subtitle="Pick the bar to keep and the duplicate. Everything at the duplicate moves over, then it goes." />
      <div className="mb-6 grid gap-4 lg:grid-cols-2">
        {(["keep", "drop"] as const).map((side) => {
          const found = side === "keep" ? keepFound : dropFound;
          const chosen = side === "keep" ? keep : drop;
          return (
            <Card key={side} title={side === "keep" ? "Keep this bar" : "Merge this duplicate into it"}>
              <Picker label="Search by name or address" param={side} value={side === "keep" ? keepQ : dropQ} others={{ keep, drop }} />
              <ul className="mt-3 divide-y divide-hairline text-sm">
                {found.map((f) => (
                  <li key={f.id} className="flex items-center justify-between gap-2 py-2">
                    <span className="min-w-0">
                      <span className="font-semibold">{f.name}</span>
                      <span className="block truncate text-foam-muted">
                        {f.address ?? "No address"} · {plural(f.scan_count, "split")}
                      </span>
                    </span>
                    <Link className={`btn ${chosen === f.id ? "btn-primary" : "btn-secondary"} !min-h-[34px] !text-[0.82rem]`} href={side === "keep" ? href(f.id, drop) : href(keep, f.id)}>
                      {chosen === f.id ? "Chosen" : "Choose"}
                    </Link>
                  </li>
                ))}
              </ul>
              {p ? (
                <p className="mt-3 text-sm">
                  Chosen: <strong>{p[side].name}</strong> <span className="text-foam-muted">({p[side].address ?? "no address"})</span>
                </p>
              ) : null}
            </Card>
          );
        })}
      </div>

      {preview?.error ? <ErrorNote message={messageFor(preview.error)} /> : null}
      {p ? (
        <Card title="What moves">
          <KeyValues
            rows={[
              ["Distance", `${p.distance_m} m apart`],
              ["Splits", `${p.moves.scans} move to ${p.keep.name}`],
              ["Ratings", `${p.moves.ratings} move${p.moves.ratings_dropped ? `, ${p.moves.ratings_dropped} dropped (they rated both; the kept bar's rating stays)` : ""}`],
              ["Favourites", String(p.moves.favourites)],
              ["Plans", String(p.moves.plans)],
              ["Reports", String(p.moves.reports)],
              ["Map tips", String(p.moves.tips)],
              ["Own photos", String(p.moves.photos)],
              ["OpenStreetMap link", p.keep.osm_ref ?? (p.drop.osm_ref ? `${p.drop.osm_ref} (from the duplicate)` : "none")],
            ]}
          />
          <p className="mt-3 text-sm text-foam-muted">Crowns and leaderboards follow the splits. {p.drop.name} is deleted afterwards. This can&apos;t be undone.</p>
          <div className="mt-4">
            {p.keep.pending ? (
              <ErrorNote message="The bar to keep is still a suggestion. Approve it first, or keep the other one." />
            ) : (
              <ActionDialog
                action={mergeBars}
                label={`Merge ${p.drop.name} into ${p.keep.name}`}
                tone="danger"
                title="Merge these bars?"
                description={`${plural(p.moves.scans, "split")} and everything else listed move to ${p.keep.name}; ${p.drop.name} is deleted.`}
                hidden={{ keep_id: keep, drop_id: drop }}
                reason="required"
                confirmLabel="Merge"
              />
            )}
          </div>
        </Card>
      ) : null}
    </>
  );
}
