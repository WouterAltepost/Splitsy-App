import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { ActionDialog } from "@/components/ActionDialog";
import { DateTimeInput } from "@/components/DateTimeInput";
import { Picker } from "@/components/Picker";
import { Avatar, Card, EmptyState, PageHeader, Photo, Pill } from "@/components/ui";
import { When } from "@/components/When";
import { UUID } from "@/lib/actions";
import { requireStaff } from "@/lib/auth";
import { firstParam, plural } from "@/lib/format";
import { can } from "@/lib/permissions";
import { signedUrls, signedUrl } from "@/lib/photos";
import { service } from "@/lib/supabase/service";
import { findBars, findUsers } from "../../pickers";
import {
  addMember,
  clearCrewPhoto,
  deleteCrew,
  deleteDuel,
  deletePlan,
  deleteRound,
  endRound,
  makeOwner,
  regenerateInvite,
  removeMember,
  removeRsvp,
  saveRound,
  updateCrew,
  updatePlan,
} from "../actions";

export const metadata: Metadata = { title: "Crew · Splitsy Portal" };

interface Round {
  id: string;
  title: string;
  prize_text: string | null;
  starts_at: string;
  ends_at: string;
  round_kind: string;
  round_number: number | null;
  state: "upcoming" | "running" | "finished";
}

interface Plan {
  id: string;
  title: string;
  starts_at: string;
  cancelled_at: string | null;
  bar_id: string | null;
  bar_name: string | null;
  location_text: string | null;
  note: string | null;
  created_by: string | null;
  going: number;
  declined: number;
  rsvps: { user_id: string; username: string; status: string }[];
}

interface Detail {
  crew: { id: string; name: string; emoji: string; invite_code: string; prize_text: string | null; photo_path: string | null; round_length: string; created_at: string };
  members: { id: string; username: string; display_name: string; avatar_color: string; avatar_path: string | null; role: string; joined_at: string; suspended: boolean }[];
  rounds: Round[];
  plans: Plan[];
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

const ROUND_LENGTHS: [string, string][] = [
  ["week", "A week"],
  ["two_weeks", "Two weeks"],
  ["month", "A month"],
  ["ongoing", "Ongoing (never ends)"],
  ["custom", "Custom dates"],
];

function RoundFields({ round }: { round?: Round }) {
  return (
    <>
      <label className="block">
        <span className="label">Title</span>
        <input name="title" required maxLength={60} defaultValue={round?.title ?? ""} className="field" />
      </label>
      <label className="block">
        <span className="label">Prize</span>
        <input name="prize_text" required maxLength={140} defaultValue={round?.prize_text ?? ""} className="field" />
      </label>
      <div className="grid gap-3 sm:grid-cols-2">
        <DateTimeInput name="starts_at" label="Starts" value={round?.starts_at} required />
        <DateTimeInput name="ends_at" label="Ends" value={round?.ends_at} required />
      </div>
    </>
  );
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
  const manage = can(staff.role, "manage");
  const crewHidden = { crew_id: d.crew.id };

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
        actions={
          manage ? (
            <>
              <ActionDialog action={updateCrew} label="Edit crew" title="Edit the crew" hidden={crewHidden} confirmLabel="Save" confirmTone="primary">
                <div className="grid grid-cols-[5rem_1fr] gap-3">
                  <label className="block">
                    <span className="label">Emoji</span>
                    <input name="emoji" required maxLength={16} defaultValue={d.crew.emoji} className="field text-center text-xl" />
                  </label>
                  <label className="block">
                    <span className="label">Name</span>
                    <input name="name" required maxLength={30} defaultValue={d.crew.name} className="field" />
                  </label>
                </div>
                <label className="block">
                  <span className="label">Prize (empty for none)</span>
                  <input name="prize_text" maxLength={140} defaultValue={d.crew.prize_text ?? ""} className="field" />
                </label>
                <label className="block">
                  <span className="label">Round length (for rounds that start after this)</span>
                  <select name="round_length" defaultValue={d.crew.round_length} className="field">
                    {ROUND_LENGTHS.map(([v, l]) => (
                      <option key={v} value={v}>
                        {l}
                      </option>
                    ))}
                  </select>
                </label>
              </ActionDialog>
              <ActionDialog
                action={regenerateInvite}
                label="New invite code"
                title="Make a new invite code?"
                description="The old code stops working at once. Members stay."
                hidden={crewHidden}
                confirmLabel="New code"
                confirmTone="primary"
              />
              {d.crew.photo_path ? (
                <ActionDialog action={clearCrewPhoto} label="Remove photo" title="Remove the crew photo?" hidden={crewHidden} confirmLabel="Remove" confirmTone="danger" />
              ) : null}
              <ActionDialog
                action={deleteCrew}
                label="Delete crew"
                tone="danger"
                title={`Delete ${d.crew.name}?`}
                description="The crew goes with its members list, rounds, plans and duels. Everyone's splits stay with them. This can't be undone."
                hidden={crewHidden}
                reason="required"
                confirmLabel="Delete for good"
              >
                <label className="block">
                  <span className="label">Type DELETE to confirm</span>
                  <input name="confirm" required pattern="DELETE" autoComplete="off" className="field" />
                </label>
              </ActionDialog>
            </>
          ) : null
        }
      />
      <div className="grid gap-4 lg:grid-cols-3">
        <Card
          title="Members"
          actions={
            manage && d.members.length < 20 ? (
              <ActionDialog action={addMember} label="Add" size="sm" title="Add someone to the crew" hidden={crewHidden} confirmLabel="Add" confirmTone="primary">
                <Picker name="user_id" label="Person" search={findUsers} placeholder="Username, name or email" required />
              </ActionDialog>
            ) : null
          }
        >
          {photo ? <Photo url={photo} alt="Crew photo" className="mb-4 aspect-video w-full" /> : null}
          <ul className="space-y-2">
            {d.members.map((m) => (
              <li key={m.id} className="flex flex-wrap items-center gap-x-3 gap-y-1">
                <Avatar name={m.display_name} color={m.avatar_color} url={avatars.get(m.avatar_path ?? "")} size={32} />
                <Link href={`/users/${m.id}`} className="min-w-0 flex-1 truncate text-sm hover:underline">
                  {m.display_name} <span className="text-foam-muted">@{m.username}</span>
                </Link>
                {m.role === "owner" ? <Pill tone="faint">owner</Pill> : null}
                {m.suspended ? <Pill tone="ruby">suspended</Pill> : null}
                {manage ? (
                  <span className="flex gap-1">
                    {m.role !== "owner" ? (
                      <ActionDialog
                        action={makeOwner}
                        label="Make owner"
                        size="sm"
                        tone="ghost"
                        title={`Make @${m.username} the owner?`}
                        description="The current owner becomes a member. A crew has one owner."
                        hidden={{ ...crewHidden, user_id: m.id }}
                        confirmLabel="Make owner"
                        confirmTone="primary"
                      />
                    ) : null}
                    <ActionDialog
                      action={removeMember}
                      label="Remove"
                      size="sm"
                      tone="ghost"
                      title={`Remove @${m.username} from the crew?`}
                      description={
                        d.members.length <= 1
                          ? "They're the only member, so the crew is deleted."
                          : m.role === "owner"
                            ? "The longest-standing member becomes the owner. Their splits stay with them."
                            : "Their splits stay with them; they no longer count in this crew."
                      }
                      hidden={{ ...crewHidden, user_id: m.id }}
                      confirmLabel="Remove"
                      confirmTone="danger"
                    />
                  </span>
                ) : null}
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
                {round.state === "running" ? "running now" : round.state}. Points are the sum of every scored split in the round (at a bar or not; splits set to count for another crew don&rsquo;t).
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

        <Card
          title="Rounds"
          actions={
            manage ? (
              <ActionDialog
                action={saveRound}
                label="New round"
                size="sm"
                title="New round"
                description="A custom round for this crew. Rounds can't overlap: end or move the running one first."
                hidden={crewHidden}
                confirmLabel="Create"
                confirmTone="primary"
              >
                <RoundFields />
              </ActionDialog>
            ) : null
          }
        >
          {d.rounds.length === 0 ? (
            <p className="text-sm text-foam-muted">None yet.</p>
          ) : (
            <ul className="space-y-2 text-sm">
              {d.rounds.map((r) => (
                <li key={r.id}>
                  <div className="flex items-center justify-between gap-2">
                    <Link href={`/crews/${id}?round=${r.id}`} className={`hover:underline ${round?.id === r.id ? "text-foam" : "text-foam-muted"}`}>
                      {r.title}
                    </Link>
                    <span className="text-xs text-foam-muted">{r.state}</span>
                  </div>
                  {manage ? (
                    <div className="mt-1 flex flex-wrap gap-1">
                      <ActionDialog action={saveRound} label="Edit" size="sm" tone="ghost" title={`Edit ${r.title}`} hidden={{ ...crewHidden, round_id: r.id }} confirmLabel="Save" confirmTone="primary">
                        <RoundFields round={r} />
                      </ActionDialog>
                      {r.state === "running" ? (
                        <ActionDialog
                          action={endRound}
                          label="End now"
                          size="sm"
                          tone="ghost"
                          title={`End ${r.title} now?`}
                          description="Its leaderboard is final from now on. The app starts the next round as usual."
                          hidden={{ ...crewHidden, round_id: r.id }}
                          confirmLabel="End round"
                          confirmTone="primary"
                        />
                      ) : null}
                      <ActionDialog
                        action={deleteRound}
                        label="Delete"
                        size="sm"
                        tone="ghost"
                        title={`Delete ${r.title}?`}
                        description="The round and its leaderboard go. Splits stay; they just no longer count in this round."
                        hidden={{ ...crewHidden, round_id: r.id }}
                        reason="required"
                        confirmLabel="Delete"
                        confirmTone="danger"
                      />
                    </div>
                  ) : null}
                </li>
              ))}
            </ul>
          )}
        </Card>

        <Card title="Plans">
          {d.plans.length === 0 ? (
            <p className="text-sm text-foam-muted">No plans.</p>
          ) : (
            <ul className="space-y-3 text-sm">
              {d.plans.map((e) => (
                <li key={e.id}>
                  <div className="flex justify-between gap-2">
                    <span className={e.cancelled_at ? "text-foam-muted line-through" : ""}>
                      {e.title} · {e.bar_name ?? e.location_text ?? "no place"}
                    </span>
                    <span className="shrink-0 text-foam-muted">
                      <When iso={e.starts_at} />
                    </span>
                  </div>
                  <div className="text-xs text-foam-faint">
                    by @{e.created_by ?? "deleted"} · {e.going} going · {e.declined} declined{e.note ? ` · “${e.note}”` : ""}
                  </div>
                  {manage ? (
                    <div className="mt-1 flex flex-wrap gap-1">
                      <ActionDialog action={updatePlan} label="Edit" size="sm" tone="ghost" title={`Edit ${e.title}`} hidden={{ ...crewHidden, plan_id: e.id, starts_at_was: e.starts_at }} confirmLabel="Save" confirmTone="primary">
                        <label className="block">
                          <span className="label">Title</span>
                          <input name="title" required maxLength={60} defaultValue={e.title} className="field" />
                        </label>
                        <DateTimeInput name="starts_at" label="Starts" value={e.starts_at} required />
                        <Picker name="bar_id" label="Bar (or leave empty and type a place)" search={findBars} initial={e.bar_id ? { id: e.bar_id, label: e.bar_name ?? "Bar" } : null} clearable />
                        <label className="block">
                          <span className="label">Place (when there&apos;s no bar)</span>
                          <input name="location_text" maxLength={120} defaultValue={e.location_text ?? ""} className="field" />
                        </label>
                        <label className="block">
                          <span className="label">Note</span>
                          <input name="note" maxLength={200} defaultValue={e.note ?? ""} className="field" />
                        </label>
                        <label className="flex items-center gap-2 text-sm">
                          <input type="checkbox" name="cancelled" defaultChecked={!!e.cancelled_at} className="accent-[#f3e9d7]" /> Cancelled
                        </label>
                      </ActionDialog>
                      {e.rsvps.length ? (
                        <ActionDialog action={removeRsvp} label="RSVPs" size="sm" tone="ghost" title={`Remove an RSVP from ${e.title}`} hidden={{ ...crewHidden, plan_id: e.id }} confirmLabel="Remove" confirmTone="danger">
                          <fieldset className="space-y-1">
                            <legend className="label">Who</legend>
                            {e.rsvps.map((r) => (
                              <label key={r.user_id} className="flex items-center gap-2 text-sm">
                                <input type="radio" name="user_id" value={r.user_id} required className="accent-[#f3e9d7]" /> @{r.username} · {r.status}
                              </label>
                            ))}
                          </fieldset>
                        </ActionDialog>
                      ) : null}
                      <ActionDialog action={deletePlan} label="Delete" size="sm" tone="ghost" title={`Delete ${e.title}?`} hidden={{ ...crewHidden, plan_id: e.id }} reason="required" confirmLabel="Delete" confirmTone="danger" />
                    </div>
                  ) : null}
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
                <li key={x.id} className="flex items-center justify-between gap-2">
                  <span>
                    @{x.challenger ?? "?"} vs @{x.opponent ?? "?"}
                  </span>
                  <span className="flex items-center gap-2 text-foam-muted">
                    {x.status} · {x.challenger_best ?? "–"}:{x.opponent_best ?? "–"}
                    {manage ? (
                      <ActionDialog action={deleteDuel} label="Delete" size="sm" tone="ghost" title="Delete this duel?" hidden={{ ...crewHidden, duel_id: x.id }} confirmLabel="Delete" confirmTone="danger" />
                    ) : null}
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
