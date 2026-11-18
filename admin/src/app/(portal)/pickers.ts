"use server";

import { authorize, NotAllowedError } from "@/lib/auth";
import { service } from "@/lib/supabase/service";

export interface PickerOption {
  id: string;
  label: string;
  sub?: string;
}

async function staffId(): Promise<string | null> {
  try {
    return (await authorize("view")).id;
  } catch (e) {
    if (e instanceof NotAllowedError) return null;
    throw e;
  }
}

/** For pickers: users by username, name or email. */
export async function findUsers(query: string): Promise<PickerOption[]> {
  const actor = await staffId();
  if (!actor || query.trim().length < 2) return [];
  const { data } = await service().rpc("admin_search_users", { actor, query: query.trim(), filter: "all", max_rows: 8, skip: 0 });
  return ((data ?? []) as { id: string; username: string; display_name: string; email: string | null }[]).map((u) => ({
    id: u.id,
    label: `@${u.username}`,
    sub: [u.display_name, u.email].filter(Boolean).join(" · "),
  }));
}

/** For pickers: bars by name or address. */
export async function findBars(query: string): Promise<PickerOption[]> {
  const actor = await staffId();
  if (!actor || query.trim().length < 2) return [];
  const { data } = await service().rpc("admin_bars", { actor, query: query.trim(), max_rows: 8, skip: 0 });
  return ((data ?? []) as { id: string; name: string; address: string | null; country: string | null }[]).map((b) => ({
    id: b.id,
    label: b.name,
    sub: [b.address, b.country].filter(Boolean).join(" · "),
  }));
}

/** For pickers: crews by name, invite code or a member's username. */
export async function findCrews(query: string): Promise<PickerOption[]> {
  const actor = await staffId();
  if (!actor || query.trim().length < 2) return [];
  const { data } = await service().rpc("admin_crews", { actor, query: query.trim(), max_rows: 8, skip: 0 });
  return ((data ?? []) as { id: string; name: string; emoji: string; member_count: number; invite_code: string }[]).map((c) => ({
    id: c.id,
    label: `${c.emoji} ${c.name}`,
    sub: `${c.member_count} member${c.member_count === 1 ? "" : "s"} · ${c.invite_code}`,
  }));
}
