import type { Metadata } from "next";
import Link from "next/link";
import { ActionDialog } from "@/components/ActionDialog";
import { Avatar, EmptyState, ErrorNote, NotAllowedNote, PageHeader, Photo, Pill } from "@/components/ui";
import { When } from "@/components/When";
import { requireStaff } from "@/lib/auth";
import { firstParam, plural, REASON_LABELS } from "@/lib/format";
import { can } from "@/lib/permissions";
import { signedUrls, type Bucket } from "@/lib/photos";
import { service } from "@/lib/supabase/service";
import { decide } from "./actions";

export const metadata: Metadata = { title: "Moderation · Splitsy Portal" };

interface Brief {
  id: string;
  username: string;
  display_name: string;
  avatar_color: string;
  avatar_path: string | null;
  banned_at: string | null;
}

interface Item {
  report_type: "user" | "content";
  id: string;
  kind: "profile" | "scan" | "avatar" | "crew" | "plan";
  target_id: string;
  reason: string;
  note: string | null;
  snapshot: Record<string, string | number | null>;
  created_at: string;
  reporter: Brief | null;
  owner: Brief | null;
  reports_about_owner: number;
  owner_suspended: boolean;
  owner_role: string | null;
}

const KIND_LABELS: Record<Item["kind"], string> = {
  profile: "Person",
  scan: "Split photo",
  avatar: "Profile photo",
  crew: "Crew",
  plan: "Plan",
};

const REMOVE_EFFECT: Record<Item["kind"], string> = {
  profile: "Their name becomes “Splitsy player”, the username a neutral one, and the photo goes.",
  scan: "The split and its photo are deleted. Points and crowns follow.",
  avatar: "The profile photo is removed.",
  crew: "The crew photo goes, the name becomes “Crew” and the prize is cleared.",
  plan: "The plan's title, note and place text are cleared.",
};

function bucketFor(kind: Item["kind"]): Bucket | null {
  if (kind === "scan") return "scans";
  if (kind === "avatar" || kind === "profile") return "avatars";
  if (kind === "crew") return "crew-photos";
  return null;
}

function Snapshot({ item }: { item: Item }) {
  const s = item.snapshot ?? {};
  const lines: [string, string | number | null | undefined][] =
    item.kind === "crew"
      ? [
          ["Crew", `${s.emoji ?? ""} ${s.name ?? ""}`.trim()],
          ["Prize", s.prize_text],
        ]
      : item.kind === "plan"
        ? [
            ["Title", s.title],
            ["Note", s.note],
            ["Place", s.location_text],
          ]
        : item.kind === "profile"
          ? [
              ["Name", s.display_name],
              ["Username", s.username ? `@${s.username}` : null],
            ]
          : item.kind === "scan"
            ? [["Score", s.score]]
            : [["Name", s.display_name]];
  const shown = lines.filter(([, v]) => v !== null && v !== undefined && v !== "");
  if (shown.length === 0) return null;
  return (
    <dl className="grid grid-cols-[auto_1fr] gap-x-3 gap-y-1 text-sm">
      {shown.map(([k, v]) => (
        <div key={k} className="contents">
          <dt className="text-foam-muted">{k}</dt>
          <dd className="break-words">{String(v)}</dd>
        </div>
      ))}
    </dl>
  );
}

function Person({ brief, fallback }: { brief: Brief | null; fallback: string }) {
  if (!brief) return <span className="text-foam-faint">{fallback}</span>;
  return (
    <Link href={`/users/${brief.id}`} className="font-medium hover:underline">
      @{brief.username}
    </Link>
  );
}

export default async function ModerationPage({ searchParams }: PageProps<"/moderation">) {
  const staff = await requireStaff("view");
  const focus = firstParam((await searchParams).report);
  const { data, error } = await service().rpc("admin_moderation_queue", { actor: staff.id });
  const items = ((data ?? []) as { item: Item }[]).map((r) => r.item);
  // A report opened from an email goes first.
  items.sort((a, b) => Number(b.id === focus) - Number(a.id === focus));
  const focusMissing = focus && !items.some((i) => i.id === focus);

  const byBucket = new Map<Bucket, string[]>();
  for (const item of items) {
    const bucket = bucketFor(item.kind);
    const path = item.snapshot?.photo_path;
    if (bucket && typeof path === "string") byBucket.set(bucket, [...(byBucket.get(bucket) ?? []), path]);
  }
  const urls = new Map<string, string>();
  for (const [bucket, paths] of byBucket) for (const [k, v] of await signedUrls(bucket, paths)) urls.set(`${bucket}:${k}`, v);
  const avatarUrls = await signedUrls("avatars", items.flatMap((i) => [i.owner?.avatar_path, i.reporter?.avatar_path]));

  const mayModerate = can(staff.role, "moderate");
  const mayBan = can(staff.role, "ban");

  return (
    <>
      <PageHeader
        title="Moderation"
        subtitle={
          <>
            {items.length ? `${plural(items.length, "open report")}, oldest first.` : "Open reports about people, splits, photos, crews and plans."} The
            same queue as Settings › Reports in the app: a decision in one place closes it in the other.
          </>
        }
      />
      {focusMissing ? (
        <div className="mb-4">
          <ErrorNote message="The report from that link is already handled (here or in the app). It's in the log." />
        </div>
      ) : null}
      {!mayModerate ? (
        <div className="mb-4">
          <NotAllowedNote what="decide reports" />
        </div>
      ) : null}
      {error ? (
        <ErrorNote message="Couldn't load the queue. Refresh to try again." />
      ) : items.length === 0 ? (
        <EmptyState title="Nothing to look at" body="New reports show up here and are emailed to the founders." />
      ) : (
        <ul className="flex flex-col gap-4">
          {items.map((item) => {
            const bucket = bucketFor(item.kind);
            const photo = bucket && typeof item.snapshot?.photo_path === "string" ? urls.get(`${bucket}:${item.snapshot.photo_path}`) : null;
            const ownerName = item.owner?.display_name ?? "a deleted account";
            const hidden = { report_type: item.report_type, report_id: item.id };
            return (
              <li
                key={item.id}
                id={`report-${item.id}`}
                className={`rounded-[20px] border bg-surface p-4 sm:p-5 ${item.id === focus ? "border-gold/60" : "border-hairline"}`}
              >
                <div className="mb-3 flex flex-wrap items-center gap-2">
                  <Pill>{KIND_LABELS[item.kind]}</Pill>
                  <Pill tone={item.reason === "offensive" ? "ruby" : "faint"}>{REASON_LABELS[item.reason] ?? item.reason}</Pill>
                  <span className="text-sm text-foam-muted">
                    <When iso={item.created_at} mode="relative" />
                  </span>
                  {item.owner_suspended ? <Pill tone="ruby">Owner suspended</Pill> : null}
                </div>
                <div className="flex flex-col gap-4 sm:flex-row">
                  {bucket && (photo || item.kind === "scan") ? <Photo url={photo} alt={`Reported ${KIND_LABELS[item.kind].toLowerCase()}`} className="aspect-square w-full shrink-0 sm:w-44" /> : null}
                  <div className="min-w-0 flex-1 space-y-3">
                    <div className="flex items-center gap-3">
                      <Avatar
                        name={ownerName}
                        color={item.owner?.avatar_color}
                        url={avatarUrls.get(item.owner?.avatar_path ?? "")}
                        size={40}
                      />
                      <div className="min-w-0 text-sm">
                        <div className="font-semibold text-foam">{ownerName}</div>
                        <div className="text-foam-muted">
                          <Person brief={item.owner} fallback="deleted" /> · reported {plural(item.reports_about_owner, "time")} in total
                        </div>
                      </div>
                    </div>
                    <Snapshot item={item} />
                    <p className="text-sm text-foam-muted">
                      Reported by <Person brief={item.reporter} fallback="a deleted account" />
                      {item.note ? (
                        <>
                          : <span className="text-foam">“{item.note}”</span>
                        </>
                      ) : null}
                    </p>
                  </div>
                </div>
                {mayModerate ? (
                  <div className="mt-4 flex flex-wrap items-center gap-2 border-t border-hairline pt-4">
                    <ActionDialog
                      action={decide}
                      label="Dismiss"
                      size="sm"
                      title="Dismiss this report?"
                      description="Nothing changes for the owner. Every open report about the same thing closes."
                      hidden={{ ...hidden, decision: "dismiss" }}
                      confirmLabel="Dismiss"
                      confirmTone="primary"
                    />
                    <ActionDialog
                      action={decide}
                      label="Remove"
                      size="sm"
                      tone="danger"
                      title={`Remove this ${KIND_LABELS[item.kind].toLowerCase()}?`}
                      description={`${REMOVE_EFFECT[item.kind]} The owner sees a notice next time they open the app.`}
                      hidden={{ ...hidden, decision: "remove" }}
                      reason="required"
                      confirmLabel="Remove"
                    />
                    <ActionDialog
                      action={decide}
                      label="Warn"
                      size="sm"
                      title={`Warn ${ownerName}?`}
                      description="They see the warning once, when they next open the app."
                      hidden={{ ...hidden, decision: "warn" }}
                      confirmLabel="Send warning"
                      confirmTone="primary"
                    >
                      <label className="block">
                        <span className="label">Message to them (optional)</span>
                        <textarea
                          name="message"
                          rows={3}
                          maxLength={500}
                          className="field"
                          placeholder="A founder looked at a report about your account. Keep it friendly: repeated reports can get your account suspended."
                        />
                      </label>
                    </ActionDialog>
                    {mayBan && item.owner && !item.owner_role ? (
                      <ActionDialog
                        action={decide}
                        label="Ban"
                        size="sm"
                        tone="danger"
                        title={`Ban ${ownerName} for good?`}
                        description="The account leaves its crews, loses its follows, can't sign in and sees the suspended screen. Every open report about them closes. For a timed suspension, open their user page."
                        hidden={{ ...hidden, decision: "ban" }}
                        reason="required"
                        confirmLabel="Ban"
                      />
                    ) : null}
                    {item.owner ? (
                      <Link href={`/users/${item.owner.id}`} className="btn btn-ghost !min-h-[34px] !px-3 !text-[0.82rem]">
                        User page →
                      </Link>
                    ) : null}
                  </div>
                ) : null}
              </li>
            );
          })}
        </ul>
      )}
    </>
  );
}
