import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { Avatar, Card, EmptyState, PageHeader, Photo, Pill } from "@/components/ui";
import { When } from "@/components/When";
import { UUID } from "@/lib/actions";
import { requireStaff } from "@/lib/auth";
import { firstParam, plural } from "@/lib/format";
import { signedUrls, signedUrl } from "@/lib/photos";
import { service } from "@/lib/supabase/service";

export const metadata: Metadata = { title: "Crew · Splitsy Portal" };

interface Detail {
  crew: { id: string; name: string; emoji: string; invite_code: string; prize_text: string | null; photo_path: string | null; round_length: string; created_at: string };
  members: { id: string; username: string; display_name: string; avatar_color: string; avatar_path: string | null; role: string; joined_at: string; suspended: boolean }[];
  rounds: { id: string; title: string; prize_text: string | null; starts_at: string; ends_at: string; round_kind: string; round_number: number | null; state: "upcoming" | "running" | "finished" }[];
  plans: { id: string; title: string; starts_at: string; cancelled_at: string | null; bar_name: string | null; location_text: string | null; note: string | null; created_by: string | null; going: number; declined: number }[];
  duels: { id: string; status: string; length: string; created_at: string; starts_at: string | null; ends_at: string | null; challenger: string | null; opponent: string | null; challenger_best: number | null; opponent_best: number | null }[];
}

interface Standing {
  user_id: string;
  username: string;
  display_name: string;
  avatar_color: string;
  points: number | null;
  perfect_count: number;
  best_score: number | null;
  split_count: number;
  rank: number;
}

export default async function CrewPage({ params, searchParams }: PageProps<"/crews/[id]">) {
  const staff = await requireStaff("view");
  const { id } = await params;
  if (!UUID.test(id)) notFound();
  const db = service();
  const { data, error } = await db.rpc("admin_crew_detail", { actor: staff.id, crew_id: id });
  if (error?.message === "not_found" || (!error && !data)) notFound();
  if (error) throw new Error("crew_detail_failed");
  const d = data as Detail;
  const chosen = firstParam((await searchParams).round);
  const round = d.rounds.find((r) => r.id === chosen) ?? d.rounds.find((r) => r.state === "running") ?? d.rounds[0];
  const [standings, photo, avatars] = await Promise.all([
    round ? db.rpc("admin_round_standings", { actor: staff.id, competition_id: round.id }) : null,
    signedUrl("crew-photos", d.crew.photo_path),
    signedUrls("avatars", d.members.map((m) => m.avatar_path)),
  ]);
  const rows = (standings?.data ?? []) as Standing[];

  return (
    <>
      <div className="mb-2 text-sm">
        <Link href="/crews" className="text-foam-muted hover:text-foam">
          ← Crews
        </Link>
      </div>
      <PageHeader
        title={`${d.crew.emoji} ${d.crew.name}`}
        subtitle={`${plural(d.members.length, "member")} · invite code ${d.crew.invite_code}${d.crew.prize_text ? ` · prize: ${d.crew.prize_text}` : ""}`}
      />
      <div className="grid gap-4 lg:grid-cols-3">
        <Card title="Members">
          {photo ? <Photo url={photo} alt="Crew photo" className="mb-4 aspect-video w-full" /> : null}
          <ul className="space-y-2">
            {d.members.map((m) => (
              <li key={m.id} className="flex items-center gap-3">
                <Avatar name={m.display_name} color={m.avatar_color} url={avatars.get(m.avatar_path ?? "")} size={32} />
                <Link href={`/users/${m.id}`} className="min-w-0 flex-1 truncate text-sm hover:underline">
                  {m.display_name} <span className="text-foam-muted">@{m.username}</span>
                </Link>
                {m.role === "owner" ? <Pill tone="faint">owner</Pill> : null}
                {m.suspended ? <Pill tone="ruby">suspended</Pill> : null}
              </li>
            ))}
          </ul>
        </Card>

        <Card title={round ? `Leaderboard · ${round.title}` : "Leaderboard"} className="lg:col-span-2">
          {!round ? (
            <EmptyState title="No rounds yet" />
          ) : (
            <>
              <p className="mb-3 text-sm text-foam-muted">
                <When iso={round.starts_at} mode="date" /> to <When iso={round.ends_at} mode="date" /> ·{" "}
                {round.state === "running" ? "running now" : round.state}. Points are the sum of every split at a bar in the round.
              </p>
              <ol className="divide-y divide-hairline">
                {rows.map((s) => (
                  <li key={s.user_id} className="flex items-center gap-3 py-2 text-sm">
                    <span className={`w-6 text-right font-bold tabular-nums ${s.rank === 1 && s.points ? "text-gold" : "text-foam-muted"}`}>{s.rank}</span>
                    <span className="min-w-0 flex-1 truncate">{s.display_name}</span>
                    <span className="text-foam-muted tabular-nums">{plural(s.split_count, "split")}</span>
                    <span className="w-16 text-right font-[family-name:var(--font-rounded)] font-bold tabular-nums">{s.points ?? "–"}</span>
                  </li>
                ))}
              </ol>
            </>
          )}
        </Card>

        <Card title="Rounds" className="lg:col-span-1">
          {d.rounds.length === 0 ? (
            <p className="text-sm text-foam-muted">None yet.</p>
          ) : (
            <ul className="space-y-1.5 text-sm">
              {d.rounds.map((r) => (
                <li key={r.id}>
                  <Link href={`/crews/${id}?round=${r.id}`} className={`flex justify-between gap-2 hover:underline ${round?.id === r.id ? "text-foam" : "text-foam-muted"}`}>
                    <span>{r.title}</span>
                    <span>{r.state}</span>
                  </Link>
                </li>
              ))}
            </ul>
          )}
        </Card>

        <Card title="Plans">
          {d.plans.length === 0 ? (
            <p className="text-sm text-foam-muted">No plans.</p>
          ) : (
            <ul className="space-y-2 text-sm">
              {d.plans.map((e) => (
                <li key={e.id}>
                  <div className="flex justify-between gap-2">
                    <span className={e.cancelled_at ? "line-through text-foam-muted" : ""}>
                      {e.title} · {e.bar_name ?? e.location_text ?? "no place"}
                    </span>
                    <span className="text-foam-muted">
                      <When iso={e.starts_at} />
                    </span>
                  </div>
                  <div className="text-xs text-foam-faint">
                    by @{e.created_by ?? "deleted"} · {e.going} going · {e.declined} declined{e.note ? ` · “${e.note}”` : ""}
                  </div>
                </li>
              ))}
            </ul>
          )}
        </Card>

        <Card title="Duels">
          {d.duels.length === 0 ? (
            <p className="text-sm text-foam-muted">No duels.</p>
          ) : (
            <ul className="space-y-2 text-sm">
              {d.duels.map((x) => (
                <li key={x.id} className="flex justify-between gap-2">
                  <span>
                    @{x.challenger ?? "?"} vs @{x.opponent ?? "?"}
                  </span>
                  <span className="text-foam-muted">
                    {x.status} · {x.challenger_best ?? "–"}:{x.opponent_best ?? "–"}
                  </span>
                </li>
              ))}
            </ul>
          )}
        </Card>
      </div>
    </>
  );
}
