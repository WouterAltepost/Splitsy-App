/** Numbers and short text helpers shared by server and client components. */

export function plural(n: number, one: string, many = `${one}s`): string {
  return `${n.toLocaleString("en-GB")} ${n === 1 ? one : many}`;
}

export function usd(value: number | string | null | undefined, digits = 2): string {
  const n = Number(value ?? 0);
  return `$${n.toFixed(digits)}`;
}

export function percent(part: number, whole: number): string {
  if (!whole) return "–";
  return `${Math.round((part / whole) * 100)}%`;
}

export function initials(name: string): string {
  const parts = name.trim().split(/\s+/).filter(Boolean);
  if (parts.length === 0) return "?";
  return (parts.length > 1 ? parts[0][0] + parts[parts.length - 1][0] : parts[0].slice(0, 2)).toUpperCase();
}

export function firstParam(value: string | string[] | undefined): string {
  return (Array.isArray(value) ? value[0] : value)?.trim() ?? "";
}

export function pageParam(value: string | string[] | undefined): number {
  const n = Number.parseInt(firstParam(value), 10);
  return Number.isFinite(n) && n > 0 ? n : 1;
}

/** "2026-11-17" for date inputs, in UTC. */
export function isoDay(date: Date): string {
  return date.toISOString().slice(0, 10);
}

export const TIER_LABELS: Record<string, string> = {
  perfect: "Perfect",
  excellent: "Excellent",
  good: "Good",
  decent: "Decent",
  miss: "Miss",
};

/** score-scan's reject reasons (supabase/functions/score-scan/score.ts). */
export const REJECT_LABELS: Record<string, string> = {
  not_a_real_photo: "Screenshot or photo of a screen",
  old_photo: "Library photo too old or undated",
  not_a_stout: "Not a stout",
  low_confidence: "Unclear photo",
  line_not_visible: "Line not visible",
  g_not_found: "No G or glass found",
  bad_measurements: "Measurements didn't add up",
};

export const REASON_LABELS: Record<string, string> = {
  spam: "Spam",
  offensive: "Offensive",
  impersonation: "Impersonation",
  other: "Something else",
};

/** The app's 8 avatar colours (docs/DESIGN.md). */
export const AVATAR_COLORS: [string, string][] = [
  ["#B5654A", "Terracotta"],
  ["#C9A24B", "Gold"],
  ["#7FA06A", "Moss"],
  ["#5F8A8B", "Teal"],
  ["#6C7BB5", "Blue"],
  ["#9A6FB0", "Violet"],
  ["#B56A86", "Rose"],
  ["#8C7B6B", "Taupe"],
];
