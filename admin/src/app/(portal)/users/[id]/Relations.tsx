import Link from "next/link";
import type { ReactNode } from "react";
import { ActionDialog } from "@/components/ActionDialog";
import { Card, Pill } from "@/components/ui";
import { When } from "@/components/When";
import { deleteRating, removeBlock, removeFollow, removeTip } from "../actions";

export interface RelationsData {
  followers: { id: string; username: string; status: string }[];
  following: { id: string; username: string; status: string }[];
  blocks: { id: string; username: string; created_at: string }[];
  blocked_by: { id: string; username: string; created_at: string }[];
  tips: { id: string; kind: string; bar_name: string; outcome: string; decided_at: string }[];
  ratings: { bar_id: string; bar_name: string; rating: number; updated_at: string }[];
}

function List({ title, empty, children }: { title: string; empty: string; children: ReactNode[] }) {
  return (
    <div>
      <h3 className="label">{title}</h3>
      {children.length === 0 ? <p className="text-sm text-foam-faint">{empty}</p> : <ul className="space-y-1 text-sm">{children}</ul>}
    </div>
  );
}

function Remove({ action, hidden, title, reason = "optional" }: { action: Parameters<typeof ActionDialog>[0]["action"]; hidden: Record<string, string>; title: string; reason?: "required" | "optional" }) {
  return <ActionDialog action={action} label="Remove" size="sm" tone="ghost" title={title} hidden={hidden} reason={reason} confirmLabel="Remove" confirmTone="danger" />;
}

/** Follows, blocks, bar tips and ratings, each removable by founders. */
export function Relations({ userId, username, data, mayManage }: { userId: string; username: string; data: RelationsData; mayManage: boolean }) {
  const row = (key: string, body: ReactNode, remove: ReactNode) => (
    <li key={key} className="flex items-center justify-between gap-2">
      <span className="min-w-0 truncate">{body}</span>
      {mayManage ? remove : null}
    </li>
  );
  const person = (id: string, name: string) => (
    <Link href={`/users/${id}`} className="hover:underline">
      @{name}
    </Link>
  );
  return (
    <Card title="Follows, blocks, tips and ratings" className="lg:col-span-3">
      <div className="grid gap-6 md:grid-cols-2 lg:grid-cols-3">
        <List title={`Followers (${data.followers.length})`} empty="No followers.">
          {data.followers.map((f) =>
            row(f.id, <>{person(f.id, f.username)} {f.status === "pending" ? <Pill tone="faint">request</Pill> : null}</>,
              <Remove action={removeFollow} hidden={{ user_id: userId, follower: f.id, followee: userId }} title={`Remove @${f.username}'s follow of @${username}?`} />),
          )}
        </List>
        <List title={`Following (${data.following.length})`} empty="Follows nobody.">
          {data.following.map((f) =>
            row(f.id, <>{person(f.id, f.username)} {f.status === "pending" ? <Pill tone="faint">request</Pill> : null}</>,
              <Remove action={removeFollow} hidden={{ user_id: userId, follower: userId, followee: f.id }} title={`Remove @${username}'s follow of @${f.username}?`} />),
          )}
        </List>
        <List title="Blocks" empty="No blocks either way.">
          {[
            ...data.blocks.map((b) =>
              row(`b-${b.id}`, <>blocked {person(b.id, b.username)}</>,
                <Remove action={removeBlock} hidden={{ user_id: userId, blocker: userId, blocked: b.id }} title={`Lift @${username}'s block of @${b.username}?`} />),
            ),
            ...data.blocked_by.map((b) =>
              row(`by-${b.id}`, <>blocked by {person(b.id, b.username)}</>,
                <Remove action={removeBlock} hidden={{ user_id: userId, blocker: b.id, blocked: userId }} title={`Lift @${b.username}'s block of @${username}?`} />),
            ),
          ]}
        </List>
        <List title="Bar tips" empty="No bar tips decided.">
          {data.tips.map((t) =>
            row(t.id, <><Pill tone={t.outcome === "rejected" ? "ruby" : "moss"}>{t.outcome === "rejected" ? "strike" : "confirmed"}</Pill> {t.kind} · {t.bar_name} · <When iso={t.decided_at} mode="date" /></>,
              <Remove action={removeTip} hidden={{ user_id: userId, tip_id: t.id }} reason="required" title={t.outcome === "rejected" ? "Remove this strike?" : "Remove this confirmed tip?"} />),
          )}
        </List>
        <List title="Ratings" empty="No ratings.">
          {data.ratings.map((r) =>
            row(r.bar_id, <><Link href={`/bars/${r.bar_id}`} className="hover:underline">{r.bar_name}</Link> · {r.rating}/10</>,
              <Remove action={deleteRating} hidden={{ user_id: userId, bar_id: r.bar_id }} title={`Remove @${username}'s rating of ${r.bar_name}?`} />),
          )}
        </List>
      </div>
    </Card>
  );
}
