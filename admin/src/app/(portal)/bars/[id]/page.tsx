import type { Metadata } from "next";
import Image from "next/image";
import Link from "next/link";
import { notFound } from "next/navigation";
import { ActionDialog } from "@/components/ActionDialog";
import { PhotoInput } from "@/components/PhotoInput";
import { PinPicker } from "@/components/PinPicker";
import { SaveForm } from "@/components/SaveForm";
import { Card, KeyValues, PageHeader, Photo, Pill, ScoreBadge } from "@/components/ui";
import { When } from "@/components/When";
import { UUID } from "@/lib/actions";
import { requireStaff } from "@/lib/auth";
import { firstParam, plural } from "@/lib/format";
import { callFunction } from "@/lib/functions";
import { can } from "@/lib/permissions";
import { signedUrls } from "@/lib/photos";
import { service } from "@/lib/supabase/service";
import { deleteBar, setGooglePhotos, setUploadHidden, updateBar, uploadPhoto } from "../actions";
import { BarFields, type BarValues } from "../BarFields";

export const metadata: Metadata = { title: "Bar · Splitsy Portal" };

interface Detail {
  bar: BarValues & {
    id: string;
    status: string;
    source: string;
    pending_review: boolean;
    rating_avg: number | null;
    rating_count: number;
    google_place_id: string | null;
    created_at: string;
    confirmed_at: string | null;
    stout_evidence_url: string | null;
  };
  created_by: { id: string; username: string } | null;
  scans: { total: number; scored: number; at_bar: number; best: number | null; average: number | null; last_at: string | null; people: number };
  recent_scans: { id: string; score: number | null; tier: string | null; status: string; photo_path: string; created_at: string; username: string }[];
  favourites: number;
  plans: number;
  reports: { status: string; note: string | null; created_at: string; reporter: string | null }[];
  check: { kind: string; status: string; verdict: string | null; confidence: string | null; note: string | null; evidence_url: string | null } | null;
  uploads: { id: string; path: string; hidden: boolean; created_at: string }[];
  candidate: { status: string; evidence_url: string | null; evidence_note: string | null } | null;
  log: { action: string; actor_label: string | null; reason: string | null; created_at: string }[];
}

interface GooglePhoto {
  index: number;
  name: string;
  author: string | null;
}

/** Google's photos for managing: the list (one Place Details call) and a thumbnail link each (one photo call each). */
async function googlePhotos(barId: string) {
  const list = await callFunction<{ google: GooglePhoto[]; source: string; hidden: number[]; cover: number | null }>("bar-photos", { bar_id: barId, manage: true });
  if (!list.ok || !list.data) return { photos: [], source: "unavailable", hidden: [] as number[], cover: null as number | null };
  const photos = await Promise.all(
    list.data.google.map(async (p) => {
      const uri = await callFunction<{ uri: string }>("bar-photos", { photo_name: p.name, manage: true });
      return { ...p, uri: uri.ok ? (uri.data?.uri ?? null) : null };
    }),
  );
  return { photos, source: list.data.source, hidden: list.data.hidden ?? [], cover: list.data.cover };
}

const SOURCE_COPY: Record<string, string> = {
  no_match: "Google has no match for this bar.",
  cap_reached: "This month's Google cap is reached. Photos come back on the 1st.",
  not_configured: "Google photos aren't set up (no API key).",
  unavailable: "Google didn't answer. Try again later.",
};

export default async function BarPage({ params, searchParams }: PageProps<"/bars/[id]">) {
  const staff = await requireStaff("view");
  const { id } = await params;
  if (!UUID.test(id)) notFound();
  const sp = await searchParams;
  const { data, error } = await service().rpc("admin_bar_detail", { actor: staff.id, bar_id: id });
  if (error?.message === "not_found" || (!error && !data)) notFound();
  if (error) throw new Error("bar_detail_failed");
  const d = data as Detail;
  const b = d.bar;
  const mayEdit = can(staff.role, "edit_bars");
  const showGoogle = firstParam(sp.google) === "1";
  const [uploadUrls, scanUrls, google] = await Promise.all([
    signedUrls("bar-photos", d.uploads.map((u) => u.path)),
    signedUrls("scans", d.recent_scans.map((s) => s.photo_path)),
    showGoogle ? googlePhotos(id) : null,
  ]);
  const notice = firstParam(sp.added) ? "Added to the map." : firstParam(sp.duplicate) ? "A bar with that name was already here; this is it." : firstParam(sp.merged) ? "Merged. The other bar's splits, ratings and plans are here now." : null;

  return (
    <>
      <div className="mb-2 text-sm">
        <Link href="/bars" className="text-foam-muted hover:text-foam">
          ← Bars
        </Link>
      </div>
      <PageHeader
        title={b.name}
        subtitle={
          <span className="flex flex-wrap items-center gap-2">
            {[b.address, b.country].filter(Boolean).join(" · ") || "No address"}
            {b.pending_review ? <Pill tone="gold">Suggestion, waiting</Pill> : null}
            {b.stout_confidence === "yes" ? <Pill tone="moss">Pours stout</Pill> : b.stout_confidence === "likely" ? <Pill tone="faint">Likely stout</Pill> : null}
          </span>
        }
        actions={
          <>
            {can(staff.role, "merge_bars") ? (
              <Link className="btn btn-secondary" href={`/bars/merge?keep=${b.id}`}>
                Merge another into this
              </Link>
            ) : null}
            {can(staff.role, "delete_bar") ? (
              <ActionDialog
                action={deleteBar}
                label="Delete bar"
                tone="danger"
                title={`Delete ${b.name}?`}
                description={`The bar goes off the map with its ${plural(d.scans.total, "split")} and their photos, ratings and favourites. Plans keep their time and lose the bar. A later import won't bring it back. This can't be undone.`}
                hidden={{ bar_id: b.id }}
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
      {notice ? <p className="mb-4 text-sm text-[#a6c493]">{notice}</p> : null}

      <Card title={mayEdit ? "Details" : "Details (read-only)"} className="mb-4">
        {mayEdit ? (
          <SaveForm action={updateBar} hidden={{ bar_id: b.id }} submitLabel="Save changes">
            <BarFields
              // Remount the fields with the saved values after a save (React resets uncontrolled fields after an action).
              key={JSON.stringify([b.name, b.address, b.lat, b.lng, b.country, b.opening_hours, b.serves_food, b.has_live_music, b.has_terrace, b.shows_football, b.stout_confidence])}
              values={b}
            />
            <label className="block max-w-xl">
              <span className="label">Note for the log (optional)</span>
              <input name="reason" maxLength={1000} className="field" placeholder="What changed and why" />
            </label>
          </SaveForm>
        ) : (
          <div className="grid gap-4 lg:grid-cols-2">
            <KeyValues
              rows={[
                ["Opening hours", b.opening_hours ?? "Unknown"],
                ["Food", b.serves_food === null ? "Unknown" : b.serves_food ? "Yes" : "No"],
                ["Live music", b.has_live_music === null ? "Unknown" : b.has_live_music ? "Yes" : "No"],
                ["Terrace", b.has_terrace === null ? "Unknown" : b.has_terrace ? "Yes" : "No"],
                ["Football", b.shows_football === null ? "Unknown" : b.shows_football ? "Yes" : "No"],
              ]}
            />
            <PinPicker lat={b.lat} lng={b.lng} height={260} />
          </div>
        )}
      </Card>

      <div className="grid gap-4 lg:grid-cols-3">
        <Card title="Photos" className="lg:col-span-2">
          <p className="mb-3 text-sm text-foam-muted">
            Your own photos show first in the app (build 11 and later), credited to Splitsy. Hidden ones aren&apos;t shown.
          </p>
          {d.uploads.length ? (
            <ul className="mb-4 grid grid-cols-2 gap-3 sm:grid-cols-3">
              {d.uploads.map((u) => (
                <li key={u.id} className={u.hidden ? "opacity-50" : ""}>
                  <Photo url={uploadUrls.get(u.path)} alt={`Photo of ${b.name}`} className="aspect-[4/3]" />
                  <div className="mt-1 flex items-center justify-between gap-2">
                    {u.hidden ? <Pill tone="faint">Hidden</Pill> : <Pill tone="moss">Shown</Pill>}
                    {mayEdit ? (
                      <ActionDialog
                        action={setUploadHidden}
                        label={u.hidden ? "Show" : "Hide"}
                        size="sm"
                        tone="ghost"
                        title={u.hidden ? "Show this photo again?" : "Hide this photo?"}
                        hidden={{ upload_id: u.id, bar_id: b.id, hide: String(!u.hidden) }}
                        confirmLabel={u.hidden ? "Show" : "Hide"}
                      />
                    ) : null}
                  </div>
                </li>
              ))}
            </ul>
          ) : null}
          {mayEdit ? (
            <SaveForm action={uploadPhoto} hidden={{ bar_id: b.id }} submitLabel="Upload photo" className="mb-6">
              <PhotoInput />
            </SaveForm>
          ) : null}

          <div className="border-t border-hairline pt-4">
            <h3 className="mb-2 font-semibold">Google photos</h3>
            {!showGoogle ? (
              <p className="text-sm text-foam-muted">
                Loading them counts against the monthly Google caps (1 details call and up to 6 photo calls).{" "}
                <Link href={`/bars/${b.id}?google=1`} className="text-foam underline">
                  Load Google photos
                </Link>
              </p>
            ) : google && google.photos.length ? (
              mayEdit ? (
                <SaveForm action={setGooglePhotos} hidden={{ bar_id: b.id }} submitLabel="Save photo choices">
                  <ul key={JSON.stringify([google.hidden, google.cover])} className="grid grid-cols-2 gap-3 sm:grid-cols-3">
                    {google.photos.map((p) => (
                      <li key={p.index} className="space-y-1">
                        <div className="relative aspect-[4/3] overflow-hidden rounded-[16px] bg-raised">
                          {p.uri ? <Image src={p.uri} alt={`Google photo ${p.index + 1}`} fill unoptimized sizes="300px" className="object-cover" /> : null}
                        </div>
                        <div className="text-xs text-foam-faint">Google Maps · {p.author ?? "unknown"}</div>
                        <label className="flex items-center gap-2 text-sm">
                          <input type="checkbox" name="hidden" value={p.index} defaultChecked={google.hidden.includes(p.index)} className="accent-[#f3e9d7]" /> Hide
                        </label>
                        <label className="flex items-center gap-2 text-sm">
                          <input type="radio" name="cover" value={p.index} defaultChecked={google.cover === p.index} className="accent-[#f3e9d7]" /> Show first
                        </label>
                      </li>
                    ))}
                  </ul>
                  <label className="flex items-center gap-2 text-sm text-foam-muted">
                    <input type="radio" name="cover" value="" defaultChecked={google.cover === null} className="accent-[#f3e9d7]" /> Keep Google&apos;s order
                  </label>
                  <p className="text-xs text-foam-faint">Saved by position in Google&apos;s list: if Google reorders its photos, check again.</p>
                </SaveForm>
              ) : (
                <p className="text-sm text-foam-muted">{plural(google.photos.length, "Google photo")}.</p>
              )
            ) : (
              <p className="text-sm text-foam-muted">{SOURCE_COPY[google?.source ?? "unavailable"] ?? "No Google photos."}</p>
            )}
          </div>
        </Card>

        <Card title="At this bar">
          <KeyValues
            rows={[
              ["Splits", `${d.scans.total} (${d.scans.at_bar} at the bar)`],
              ["People", String(d.scans.people)],
              ["Best", d.scans.best ?? "–"],
              ["Average", d.scans.average ?? "–"],
              ["Last split", <When key="l" iso={d.scans.last_at} />],
              ["Rating", b.rating_avg ? `${b.rating_avg} from ${plural(b.rating_count, "rating")}` : "Not rated"],
              ["Favourites", String(d.favourites)],
              ["Plans", String(d.plans)],
              ["Source", b.source === "osm" ? `OpenStreetMap${b.osm_ref ? ` (${b.osm_ref})` : ""}` : "Added by hand"],
              ["Added by", d.created_by ? <Link key="c" href={`/users/${d.created_by.id}`} className="hover:underline">@{d.created_by.username}</Link> : "–"],
              ["Added", <When key="a" iso={b.created_at} mode="date" />],
            ]}
          />
          {b.stout_evidence_url ? (
            <a href={b.stout_evidence_url} target="_blank" rel="noreferrer" className="mt-3 block break-all text-xs text-foam-muted underline">
              Evidence: {b.stout_evidence_url}
            </a>
          ) : null}
        </Card>

        <Card title="Recent splits" className="lg:col-span-2">
          {d.recent_scans.length === 0 ? (
            <p className="text-sm text-foam-muted">No splits here yet.</p>
          ) : (
            <ul className="grid grid-cols-3 gap-2 sm:grid-cols-6">
              {d.recent_scans.map((s) => (
                <li key={s.id}>
                  <Link href={`/scans/${s.id}`} className="block">
                    <Photo url={scanUrls.get(s.photo_path)} alt="Split" link={false} className="aspect-square" />
                    <div className="mt-1 flex items-center justify-between">
                      <ScoreBadge score={s.score} tier={s.tier} />
                      <span className="truncate text-[0.7rem] text-foam-faint">@{s.username}</span>
                    </div>
                  </Link>
                </li>
              ))}
            </ul>
          )}
          <Link href={`/scans?bar=${encodeURIComponent(b.name)}`} className="mt-3 inline-block text-sm text-foam-muted hover:text-foam">
            All splits here →
          </Link>
        </Card>

        <Card title="Reports and checks">
          {d.check ? (
            <p className="mb-2 text-sm">
              Claude ({d.check.kind}): {d.check.verdict ?? d.check.status}
              {d.check.confidence ? `, ${d.check.confidence}` : ""}
              {d.check.note ? <span className="block text-foam-muted">{d.check.note}</span> : null}
            </p>
          ) : null}
          {d.reports.length === 0 ? (
            <p className="text-sm text-foam-muted">Never reported.</p>
          ) : (
            <ul className="space-y-1.5 text-sm">
              {d.reports.map((r, i) => (
                <li key={i}>
                  <Pill tone={r.status === "open" ? "ruby" : "faint"}>{r.status}</Pill> @{r.reporter ?? "deleted"}
                  {r.note ? <span className="text-foam-muted"> · “{r.note}”</span> : null}
                </li>
              ))}
            </ul>
          )}
          {d.reports.some((r) => r.status === "open") ? (
            <Link href="/bar-reports" className="mt-3 inline-block text-sm text-foam-muted underline">
              Decide in Bar reports
            </Link>
          ) : null}
          {d.log.length ? (
            <div className="mt-4 border-t border-hairline pt-3">
              <h3 className="label">Log</h3>
              <ul className="space-y-1 text-xs text-foam-muted">
                {d.log.map((l, i) => (
                  <li key={i}>
                    {l.action} by @{l.actor_label ?? "deleted"} · <When iso={l.created_at} />
                    {l.reason ? ` · “${l.reason}”` : ""}
                  </li>
                ))}
              </ul>
            </div>
          ) : null}
        </Card>
      </div>
    </>
  );
}
