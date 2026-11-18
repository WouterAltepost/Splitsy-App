// The permission matrix of docs/phases/10-founders-portal.md. Mirrored in SQL by staff_can() (migration
// 20261117120000_founders_portal.sql), which every admin_* RPC checks again: hiding a button is never the only guard.

export const ROLES = ["founder", "admin", "manager"] as const;
export type Role = (typeof ROLES)[number];

export const ACTIONS = [
  "view",
  "moderate",
  "ban",
  "bar_tips",
  "edit_bars",
  "remove_scan",
  "merge_bars",
  "delete_bar",
  "override_score",
  "delete_account",
  "spend_caps",
  "team",
  // Create, change and delete anything (users, crews, members, rounds, plans, duels, splits, follows, ...).
  "manage",
] as const;
export type Action = (typeof ACTIONS)[number];

const MATRIX: Record<Role, readonly Action[]> = {
  founder: ACTIONS,
  admin: ["view", "moderate", "ban", "bar_tips", "edit_bars", "remove_scan"],
  manager: ["view"],
};

export function isRole(value: unknown): value is Role {
  return typeof value === "string" && (ROLES as readonly string[]).includes(value);
}

export function can(role: Role | null | undefined, action: Action): boolean {
  if (!role || !isRole(role)) return false;
  return MATRIX[role].includes(action);
}

export const ROLE_LABELS: Record<Role, string> = {
  founder: "Founder",
  admin: "Admin",
  manager: "Manager",
};

export const ROLE_DESCRIPTIONS: Record<Role, string> = {
  founder: "Everything, including the team, spend caps, merges, score overrides and deleting accounts.",
  admin: "Moderation, bans, bar reports and edits, removing scans. No team, caps, merges, overrides or deletes.",
  manager: "Sees everything, changes nothing.",
};
