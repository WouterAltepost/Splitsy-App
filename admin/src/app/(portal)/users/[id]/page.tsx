import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { ActionDialog } from "@/components/ActionDialog";
import { Avatar, Card, EmptyState, KeyValues, PageHeader, Photo, Pill, ScoreBadge } from "@/components/ui";
import { When } from "@/components/When";
import { UUID } from "@/lib/actions";
import { requireStaff } from "@/lib/auth";
import { plural, REASON_LABELS, REJECT_LABELS } from "@/lib/format";
import { can, ROLE_LABELS, type Role } from "@/lib/permissions";
import { signedUrls } from "@/lib/photos";
import { service } from "@/lib/supabase/service";
import { RoleSelect } from "@/components/RoleSelect";
import { setRole } from "../../team/actions";
import { deleteAccount, removeFromCrew, suspend, unban } from "../actions";
import { FounderTools } from "./FounderTools";
import { Relations, type RelationsData } from "./Relations";

export const metadata: Metadata = { title: "User · Splitsy Portal" };

interface Detail {
  profile: {
    id: string;
    username: string;
    display_name: string;
    avatar_color: string;
    avatar_path: string | null;
    banned_at: string | null;
    banned_until: string | null;
    terms_accepted_at: string | null;
    created_at: string;
  };
  email: string | null;
  providers: string[];
  signed_up_at: string | null;
  last_sign_in_at: string | null;
  last_active_at: string | null;
  suspended: boolean;
  role: Role | null;
  scans: { scored: number; rejected: number; failed: number; average: number | null; best: number | null; adjusted: number };
  recent_scans: {
    id: string;
    score: number | null;
    tier: string | null;
    status: string;
    reject_reason: string | null;
    at_bar: boolean;
    photo_path: string;
    created_at: string;
    score_adjusted_at: string | null;
    bar_name: string | null;
  }[];
  crews: { id: string; name: string; emoji: string; role: string; joined_at: string; members: number }[];
  follows: { followers: number; following: number; pending_in: number; blocked_by: number; blocks: number };
  reports_received: { report_type: string; id: string; kind: string; reason: string; note: string | null; status: string; resolution: string | null; created_at: string; reporter: string | null }[];
  reports_made: { kind: string; reason: string; status: string; created_at: string; about: string | null }[];
  notices: { kind: string; message: string; created_at: string; seen_at: string | null }[];
  map_tips: { confirmed: number; strikes: number; locked_until: string | null };
  log: { action: string; actor_label: string | null; reason: string | null; created_at: string }[];
}

const PROVIDERS: Record<string, string> = { email: "Email code", apple: "Sign in with Apple" };

export default async function UserPage({ params, searchParams }: PageProps<"/users/[id]">) {
  const staff = await requireStaff("view");
  const { id } = await params;
  if (!UUID.test(id)) notFound();
  const { data, error } = await service().rpc("admin_user_detail", { actor: staff.id, target: id });
  if (error?.message === "not_found" || (!error && !data)) notFound();
  if (error) throw new Error("user_detail_failed");
  const d = data as Detail;
  const p = d.profile;
  const [avatar, scanPhotos, relations] = await Promise.all([
    signedUrls("avatars", [p.avatar_path]),
    signedUrls("scans", d.recent_scans.map((s) => s.photo_path)),
    service().rpc("admin_user_relations", { actor: staff.id, target: id }),
  ]);
  const created = (await searchParams).created === "1";
  const isSelf = p.id === staff.id;
  const mayBan = can(staff.role, "ban") && !isSelf && !d.role;
  const mayDelete = can(staff.role, "delete_account") && !isSelf && !d.role;
  const mayChangeRole = can(staff.role, "team");
  const mayManage = can(staff.role, "manage");

  return (
    <>
      <div className="mb-2 text-sm">
        <Link href="/users" className="text-foam-muted hover:text-foam">
          ← Users
        </Link>
      </div>
      <PageHeader
        title={p.display_name}
        subtitle={
          <span className="flex flex-wrap items-center gap-2">
            @{p.username}
            {d.role ? <Pill tone={d.role === "founder" ? "gold" : "neutral"}>{ROLE_LABELS[d.role]}</Pill> : null}
            {d.suspended ? (
              <Pill tone="ruby">
                {p.banned_until ? (
                  <>
                    Suspended until <When iso={p.banned_until} />
                  </>
                ) : (
                  "Banned"
                )}
              </Pill>
            ) : null}
          </span>
        }
        actions={
          <>
            {mayChangeRole && !d.suspended ? (
              <ActionDialog
                action={setRole}
                label={d.role ? "Change role" : "Give a portal role"}
                title={d.role ? `Change ${p.display_name}'s role` : `Give ${p.display_name} a portal role`}
                description={
                  isSelf
                    ? "This is your own account. You can't step down if you're the last founder."
                    : "They sign in to the portal with their Splitsy email code. Founders and admins also get Reports in the app."
                }
                hidden={{ user_id: p.id }}
                confirmLabel={d.role ? "Save role" : "Give role"}
                confirmTone="primary"
              >
                <RoleSelect current={d.role} />
              </ActionDialog>
            ) : null}
            {mayChangeRole && d.role ? (
              <ActionDialog
                action={setRole}
                label="Take role away"
                tone="danger"
                title={`Take away ${p.display_name}'s role?`}
                description="They can no longer sign in to the portal. Founders and admins also lose Reports in the app."
                hidden={{ user_id: p.id, role: "none" }}
                confirmLabel="Take away"
              />
            ) : null}
            {mayBan && d.suspended ? (
              <ActionDialog
                action={unban}
                label="Lift ban"
                title={`Let ${p.display_name} back in?`}
                description="They can sign in again right away. Crews left by a permanent ban aren't restored."
                hidden={{ user_id: p.id }}
                confirmLabel="Lift ban"
                confirmTone="primary"
              />
            ) : null}
            {mayBan && !d.suspended ? (
              <ActionDialog
                action={suspend}
                label="Suspend or ban"
                tone="danger"
                title={`Suspend ${p.display_name}`}
                description="They see the suspended screen and can't sign in. A timed suspension lifts itself and keeps their crews and follows; a permanent ban removes them."
                hidden={{ user_id: p.id }}
                reason="required"
                confirmLabel="Suspend"
              >
                <fieldset className="grid grid-cols-2 gap-2">
                  <legend className="label">How long</legend>
                  {[
                    ["1", "1 day"],
                    ["7", "7 days"],
                    ["30", "30 days"],
                    ["ban", "For good"],
                  ].map(([value, label]) => (
                    <label key={value} className="flex cursor-pointer items-center gap-2 rounded-[12px] border border-hairline p-3 has-[:checked]:border-foam/40 has-[:checked]:bg-raised">
                      <input type="radio" name="length" value={value} required defaultChecked={value === "7"} className="accent-[#f3e9d7]" />
                      <span className="text-sm">{label}</span>
                    </label>
                  ))}
                </fieldset>
              </ActionDialog>
            ) : null}
            {mayDelete ? (
              <ActionDialog
                action={deleteAccount}
                label="Delete account"
                tone="danger"
                title={`Delete ${p.display_name}'s account?`}
                description="Their splits, photos, ratings, follows and memberships go for good, as when they delete it themselves in the app. This can't be undone."
                hidden={{ user_id: p.id }}
                reason="required"
                confirmLabel="Delete for good"
              >
                <label className="block">
                  <span className="label">Type DELETE to confirm</span>
                  <input name="confirm" required pattern="DELETE" autoComplete="off" className="field" />
                </label>
              </ActionDialog>
            ) : null}
          </>
        }
      />

      {created ? <p className="mb-4 text-sm text-[#a6c493]">Account created. They sign in to the app with the email code and accept the terms there.</p> : null}
      {mayManage ? (
        <FounderTools userId={p.id} username={p.username} displayName={p.display_name} avatarColor={p.avatar_color} hasPhoto={!!p.avatar_path} email={d.email} />
      ) : null}

      <div className="grid gap-4 lg:grid-cols-3">
        <Card className="lg:col-span-1">
          <div className="mb-4 flex items-center gap-3">
            <Avatar name={p.display_name} color={p.avatar_color} url={avatar.get(p.avatar_path ?? "")} size={64} />
            <div className="min-w-0 text-sm">
              <div className="truncate font-semibold">{d.email ?? "no email"}</div>
              <div className="text-foam-muted">{d.providers.map((x) => PROVIDERS[x] ?? x).join(", ") || "–"}</div>
            </div>
          </div>
          <KeyValues
            rows={[
              ["Joined", <When key="j" iso={p.created_at} mode="date" />],
              ["Last sign-in", <When key="s" iso={d.last_sign_in_at} />],
              ["Last active", <When key="a" iso={d.last_active_at} />],
              ["Terms", p.terms_accepted_at ? <When key="t" iso={p.terms_accepted_at} mode="date" /> : "Not accepted yet"],
              ["Followers", `${d.follows.followers} · following ${d.follows.following}`],
              ["Requests", `${d.follows.pending_in} waiting`],
              ["Blocks", `blocked by ${d.follows.blocked_by} · blocks ${d.follows.blocks}`],
              ["Bar tips", `${d.map_tips.confirmed} confirmed · ${plural(d.map_tips.strikes, "strike")}`],
              ["Tips locked", d.map_tips.locked_until ? <When key="l" iso={d.map_tips.locked_until} /> : "No"],
              ["Banned", p.banned_at ? <When key="b" iso={p.banned_at} /> : "No"],
            ]}
          />
          {isSelf ? <p className="mt-4 text-xs text-foam-faint">This is you.</p> : null}
          {d.role && !isSelf ? <p className="mt-4 text-xs text-foam-faint">Staff accounts can&apos;t be suspended or deleted. A founder takes the role away first.</p> : null}
        </Card>

        <Card className="lg:col-span-2" title="Splits">
          <div className="mb-4 flex flex-wrap gap-2 text-sm">
            <Pill>{plural(d.scans.scored, "scored split")}</Pill>
            <Pill tone="faint">{d.scans.rejected} rejected</Pill>
            <Pill tone="faint">{d.scans.failed} failed</Pill>
            {d.scans.average !== null ? <Pill tone="faint">avg {d.scans.average}</Pill> : null}
            {d.scans.best !== null ? <Pill tone="faint">best {d.scans.best}</Pill> : null}
            {d.scans.adjusted ? <Pill tone="gold">{d.scans.adjusted} adjusted</Pill> : null}
          </div>
          {d.recent_scans.length === 0 ? (
            <EmptyState title="No splits yet" />
          ) : (
            <ul className="grid grid-cols-3 gap-2 sm:grid-cols-4 lg:grid-cols-6">
              {d.recent_scans.map((s) => (
                <li key={s.id}>
                  <Link href={`/scans/${s.id}`} className="group block">
                    <Photo url={scanPhotos.get(s.photo_path)} alt="Split" link={false} className="aspect-square" />
                    <div className="mt-1 flex flex-wrap items-center justify-between gap-x-1">
                      {s.status === "scored" ? (
                        <ScoreBadge score={s.score} tier={s.tier} />
                      ) : (
                        <Pill tone="faint">{s.status === "rejected" ? (REJECT_LABELS[s.reject_reason ?? ""] ?? "Rejected") : "Failed"}</Pill>
                      )}
                      <span className="whitespace-nowrap text-[0.7rem] text-foam-faint">
                        <When iso={s.created_at} mode="date" />
                      </span>
                    </div>
                  </Link>
                </li>
              ))}
            </ul>
          )}
          <Link href={`/scans?user=${encodeURIComponent(p.username)}`} className="mt-3 inline-block text-sm text-foam-muted hover:text-foam">
            All their splits →
          </Link>
        </Card>

        <Card title="Crews">
          {d.crews.length === 0 ? (
            <p className="text-sm text-foam-muted">Not in a crew.</p>
          ) : (
            <ul className="space-y-2 text-sm">
              {d.crews.map((c) => (
                <li key={c.id} className="flex items-center justify-between gap-2">
                  <Link href={`/crews/${c.id}`} className="hover:underline">
                    {c.emoji} {c.name}
                  </Link>
                  <span className="flex items-center gap-2 text-foam-muted">
                    {c.role === "owner" ? "owner · " : ""}
                    {plural(c.members, "member")}
                    {mayManage ? (
                      <ActionDialog
                        action={removeFromCrew}
                        label="Remove"
                        size="sm"
                        tone="ghost"
                        title={`Remove ${p.display_name} from ${c.name}?`}
                        description={
                          c.members <= 1
                            ? "They're the only member, so the crew is deleted with its rounds and plans."
                            : c.role === "owner"
                              ? "The longest-standing member becomes the owner."
                              : "Their splits stay; they no longer count in this crew."
                        }
                        hidden={{ user_id: p.id, crew_id: c.id }}
                        confirmLabel="Remove"
                        confirmTone="danger"
                      />
                    ) : null}
                  </span>
                </li>
              ))}
            </ul>
          )}
        </Card>

        <Card title="Reports about them" className="lg:col-span-2">
          {d.reports_received.length === 0 ? (
            <p className="text-sm text-foam-muted">Never reported.</p>
          ) : (
            <ul className="divide-y divide-hairline text-sm">
              {d.reports_received.map((r) => (
                <li key={r.id} className="flex flex-wrap items-center gap-2 py-2">
                  <Pill tone={r.status === "open" ? "ruby" : "faint"}>{r.status === "open" ? "Open" : (r.resolution ?? "handled")}</Pill>
                  <span>{r.kind}</span>
                  <span className="text-foam-muted">{REASON_LABELS[r.reason] ?? r.reason}</span>
                  {r.note ? <span className="text-foam">“{r.note}”</span> : null}
                  <span className="ml-auto text-foam-faint">
                    by @{r.reporter ?? "deleted"} · <When iso={r.created_at} mode="date" />
                  </span>
                  {r.status === "open" ? (
                    <Link className="text-foam-muted underline" href={`/moderation?report=${r.id}`}>
                      Decide
                    </Link>
                  ) : null}
                </li>
              ))}
            </ul>
          )}
        </Card>

        <Card title="Reports they made">
          {d.reports_made.length === 0 ? (
            <p className="text-sm text-foam-muted">None.</p>
          ) : (
            <ul className="space-y-1.5 text-sm">
              {d.reports_made.map((r, i) => (
                <li key={i} className="flex justify-between gap-2">
                  <span>
                    {r.kind} · {r.about ?? "deleted"}
                  </span>
                  <span className="text-foam-faint">
                    {r.status} · <When iso={r.created_at} mode="date" />
                  </span>
                </li>
              ))}
            </ul>
          )}
        </Card>

        <Card title="Warnings and notices" className="lg:col-span-2">
          {d.notices.length === 0 ? (
            <p className="text-sm text-foam-muted">No warnings or removals.</p>
          ) : (
            <ul className="space-y-2 text-sm">
              {d.notices.map((n, i) => (
                <li key={i}>
                  <Pill tone={n.kind === "warning" ? "gold" : "ruby"}>{n.kind === "warning" ? "Warning" : "Removed"}</Pill>{" "}
                  <span className="text-foam-muted">
                    <When iso={n.created_at} mode="date" /> · {n.seen_at ? "seen" : "not seen yet"}
                  </span>
                  <p className="mt-1 text-foam">{n.message}</p>
                </li>
              ))}
            </ul>
          )}
        </Card>

        <Card title="Log">
          {d.log.length === 0 ? (
            <p className="text-sm text-foam-muted">Nothing logged about them.</p>
          ) : (
            <ul className="space-y-2 text-sm">
              {d.log.map((l, i) => (
                <li key={i}>
                  <span className="text-foam">{l.action}</span> <span className="text-foam-muted">by @{l.actor_label ?? "deleted"}</span>
                  <div className="text-xs text-foam-faint">
                    <When iso={l.created_at} />
                    {l.reason ? ` · “${l.reason}”` : ""}
                  </div>
                </li>
              ))}
            </ul>
          )}
        </Card>
        {relations.data ? <Relations userId={p.id} username={p.username} data={relations.data as RelationsData} mayManage={mayManage} /> : null}
      </div>
    </>
  );
}
