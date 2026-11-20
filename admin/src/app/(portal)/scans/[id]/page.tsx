import type { Metadata } from "next";
import Image from "next/image";
import Link from "next/link";
import { notFound } from "next/navigation";
import { ActionDialog } from "@/components/ActionDialog";
import { Card, KeyValues, PageHeader, Pill, ScoreBadge } from "@/components/ui";
import { When } from "@/components/When";
import { UUID } from "@/lib/actions";
import { requireStaff } from "@/lib/auth";
import { REASON_LABELS, REJECT_LABELS, TIER_LABELS } from "@/lib/format";
import { can } from "@/lib/permissions";
import { signedUrl } from "@/lib/photos";
import { service } from "@/lib/supabase/service";
import { DateTimeInput } from "@/components/DateTimeInput";
import { Picker } from "@/components/Picker";
import { firstParam } from "@/lib/format";
import { findBars } from "../../pickers";
import { overrideScore, removeScan, updateScan } from "../actions";

export const metadata: Metadata = { title: "Scan · Splitsy Portal" };

interface Detail {
  scan: {
    id: string;
    status: string;
    reject_reason: string | null;
    score: number | null;
    tier: string | null;
    mode: string | null;
    direction: string | null;
    offset_ratio: number | null;
    at_bar: boolean;
    distance_to_bar_m: number | null;
    timezone: string;
    night_key: string;
    model: string | null;
    photo_path: string;
    measurements: Record<string, unknown> | null;
    created_at: string;
    original_score: number | null;
    score_adjusted_at: string | null;
    score_adjust_reason: string | null;
    counts_for_group: string | null;
    photo_source: string | null;
    photo_taken_at: string | null;
  };
  user: { id: string; username: string; display_name: string };
  bar: { id: string; name: string; address: string | null } | null;
  adjusted_by: string | null;
  crews: { id: string; name: string; emoji: string }[];
  reports: { reason: string; note: string | null; status: string; created_at: string }[];
}

function fraction(value: unknown): number | null {
  return typeof value === "number" && value >= 0 && value <= 1 ? value : null;
}

/** The target line (gold, dashed) and the measured line (cream), as the app draws them. */
function Overlay({ measurements }: { measurements: Record<string, unknown> | null }) {
  const derived = (measurements?.derived ?? {}) as Record<string, unknown>;
  const target = fraction(derived.target_y);
  const boundary = fraction(measurements?.boundary_y);
  if (target === null && boundary === null) return null;
  return (
    <svg className="pointer-events-none absolute inset-0 h-full w-full" viewBox="0 0 100 100" preserveAspectRatio="none" aria-hidden>
      {target !== null ? <line x1="8" x2="92" y1={target * 100} y2={target * 100} stroke="#c9a24b" strokeWidth="0.6" strokeDasharray="2 1.5" vectorEffect="non-scaling-stroke" /> : null}
      {boundary !== null ? <line x1="8" x2="92" y1={boundary * 100} y2={boundary * 100} stroke="#f3e9d7" strokeWidth="0.6" vectorEffect="non-scaling-stroke" /> : null}
    </svg>
  );
}

export default async function ScanPage({ params, searchParams }: PageProps<"/scans/[id]">) {
  const staff = await requireStaff("view");
  const { id } = await params;
  if (!UUID.test(id)) notFound();
  const { data, error } = await service().rpc("admin_scan_detail", { actor: staff.id, scan_id: id });
  if (error?.message === "not_found" || (!error && !data)) notFound();
  if (error) throw new Error("scan_detail_failed");
  const d = data as Detail;
  const s = d.scan;
  const chosenCrew = d.crews.find((c) => c.id === s.counts_for_group);
  const countsFor = s.counts_for_group ? (chosenCrew ? `${chosenCrew.emoji} ${chosenCrew.name} only` : "One crew only") : "All their crews";
  const photoOrigin =
    s.photo_source === "library"
      ? `From the library${s.photo_taken_at ? `, taken ${new Date(s.photo_taken_at).toLocaleString("en-GB", { dateStyle: "medium", timeStyle: "short", timeZone: s.timezone })}` : ""}`
      : s.photo_source === "camera"
        ? "Camera"
        : "Not recorded (older app)";
  const photo = await signedUrl("scans", s.photo_path);
  const added = firstParam((await searchParams).added) === "1";

  return (
    <>
      <div className="mb-2 text-sm">
        <Link href="/scans" className="text-foam-muted hover:text-foam">
          ← Scans
        </Link>
      </div>
      <PageHeader
        title={s.status === "scored" ? `${/^(8|11|18|8\d)$/.test(String(s.score)) ? "An" : "A"} ${s.score} split` : s.status === "rejected" ? "A rejected scan" : "A failed scan"}
        subtitle={
          <>
            by{" "}
            <Link href={`/users/${d.user.id}`} className="text-foam hover:underline">
              @{d.user.username}
            </Link>{" "}
            · <When iso={s.created_at} />
          </>
        }
        actions={
          <>
            {can(staff.role, "manage") ? (
              <ActionDialog
                action={updateScan}
                label="Edit"
                title="Edit this split"
                description="Change its bar, whether it was at the bar, which crew it counts for, or when it was taken (the night it counts on follows). Points, crowns and leaderboards follow."
                hidden={{ scan_id: s.id, taken_at_was: s.created_at }}
                reason="required"
                confirmLabel="Save"
                confirmTone="primary"
              >
                <Picker name="bar_id" label="Bar" search={findBars} initial={d.bar ? { id: d.bar.id, label: d.bar.name, sub: d.bar.address ?? undefined } : null} clearable />
                <label className="flex items-center gap-2 text-sm">
                  <input type="checkbox" name="at_bar" defaultChecked={s.at_bar} className="accent-[#f3e9d7]" /> At the bar (counts for bar crowns; every scored split counts for rounds)
                </label>
                <label className="block">
                  <span className="label">Counts for</span>
                  <select name="counts_for_group" defaultValue={s.counts_for_group ?? ""} className="field">
                    <option value="">All their crews</option>
                    {d.crews.map((c) => (
                      <option key={c.id} value={c.id}>
                        {c.emoji} {c.name}
                      </option>
                    ))}
                  </select>
                </label>
                <DateTimeInput name="taken_at" label="Taken at (your time)" value={s.created_at} required />
              </ActionDialog>
            ) : null}
            {can(staff.role, "override_score") && s.status === "scored" ? (
              <ActionDialog
                action={overrideScore}
                label="Change score"
                title="Change this split's score"
                description="Points, leaderboards, crowns and badges follow at once. The model's score stays on record next to it."
                hidden={{ scan_id: s.id }}
                reason="required"
                reasonPlaceholder="Why? For example: the line sits right on the middle of the G."
                confirmLabel="Save score"
                confirmTone="primary"
              >
                <label className="block">
                  <span className="label">New score (0 to 100)</span>
                  <input name="score" type="number" min={0} max={100} step={1} required defaultValue={s.score ?? undefined} className="field" />
                </label>
              </ActionDialog>
            ) : null}
            {can(staff.role, "remove_scan") ? (
              <ActionDialog
                action={removeScan}
                label="Remove"
                tone="danger"
                title="Remove this split?"
                description="The split and its photo are deleted for good, and the owner sees a notice. Points and crowns follow."
                hidden={{ scan_id: s.id }}
                reason="required"
                confirmLabel="Remove"
              />
            ) : null}
          </>
        }
      />
      {added ? <p className="mb-4 text-sm text-[#a6c493]">Split added. It counts like any scored split.</p> : null}
      <div className="grid gap-4 lg:grid-cols-5">
        <div className="lg:col-span-3">
          {photo ? (
            <a href={photo} target="_blank" rel="noreferrer" className="relative block overflow-hidden rounded-[28px] border border-hairline bg-raised">
              <Image src={photo} alt={`Split by @${d.user.username}`} width={900} height={1200} unoptimized className="h-auto w-full" />
              <Overlay measurements={s.measurements} />
            </a>
          ) : (
            <div className="flex h-64 items-center justify-center rounded-[28px] bg-raised text-foam-faint">The photo is gone</div>
          )}
          <p className="mt-2 text-xs text-foam-faint">Gold dashed: the target (middle of the G). Cream: where the line was measured.</p>
        </div>
        <div className="space-y-4 lg:col-span-2">
          <Card title="Result">
            <div className="mb-3 flex flex-wrap items-center gap-2">
              {s.status === "scored" ? <ScoreBadge score={s.score} tier={s.tier} /> : <Pill tone="faint">{REJECT_LABELS[s.reject_reason ?? ""] ?? s.status}</Pill>}
              {s.tier ? <span className="text-sm text-foam-muted">{TIER_LABELS[s.tier] ?? s.tier}</span> : null}
              {s.mode === "unbranded" ? <Pill tone="faint">No-G</Pill> : null}
            </div>
            {s.score_adjusted_at ? (
              <div className="mb-3 rounded-[14px] border border-[rgb(201_162_75_/_0.35)] bg-[rgb(201_162_75_/_0.08)] p-3 text-sm">
                Changed from <strong>{s.original_score}</strong> by @{d.adjusted_by ?? "deleted"} on <When iso={s.score_adjusted_at} />
                {s.score_adjust_reason ? <div className="mt-1 text-foam-muted">“{s.score_adjust_reason}”</div> : null}
              </div>
            ) : null}
            <KeyValues
              rows={[
                ["Bar", d.bar ? <Link key="b" href={`/bars/${d.bar.id}`} className="hover:underline">{d.bar.name}</Link> : "None chosen"],
                ["At the bar", s.at_bar ? "Yes, counts for bar crowns" : `No${s.distance_to_bar_m !== null ? ` (${Math.round(s.distance_to_bar_m)} m away)` : ""}, counts for rounds only`],
                ["Counts for", countsFor],
                ["Photo", photoOrigin],
                ["Direction", s.direction ?? "–"],
                ["Offset", s.offset_ratio !== null ? `${Math.round(Math.abs(s.offset_ratio) * 100)}% of a G` : "–"],
                ["Night", `${s.night_key} (${s.timezone})`],
                ["Model", s.model ?? "–"],
                ["Crews", d.crews.length ? d.crews.map((c) => `${c.emoji} ${c.name}`).join(", ") : "None"],
              ]}
            />
          </Card>
          {d.reports.length ? (
            <Card title="Reports">
              <ul className="space-y-2 text-sm">
                {d.reports.map((r, i) => (
                  <li key={i}>
                    <Pill tone={r.status === "open" ? "ruby" : "faint"}>{r.status}</Pill> {REASON_LABELS[r.reason] ?? r.reason}
                    {r.note ? <span className="text-foam-muted"> · “{r.note}”</span> : null}
                  </li>
                ))}
              </ul>
            </Card>
          ) : null}
          <Card>
            <details>
              <summary className="cursor-pointer text-sm font-semibold text-foam-muted">Measurements (raw)</summary>
              <pre className="mt-3 max-h-96 overflow-auto rounded-[12px] bg-stout p-3 text-xs text-foam-muted">{JSON.stringify(s.measurements, null, 2)}</pre>
            </details>
          </Card>
        </div>
      </div>
    </>
  );
}
