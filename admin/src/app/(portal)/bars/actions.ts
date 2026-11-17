"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { guarded, reason, text, uuid } from "@/lib/actions";
import type { ActionState } from "@/lib/action-state";
import { authorize, NotAllowedError } from "@/lib/auth";
import { searchPlaces, type Place } from "@/lib/nominatim";
import { deleteObjects } from "@/lib/photos";
import { service } from "@/lib/supabase/service";

type Objects = { objects?: { bucket: string; path: string }[] };

function tri(form: FormData, name: string): boolean | null {
  const v = text(form, name);
  return v === "yes" ? true : v === "no" ? false : null;
}

function coord(form: FormData, name: string): number {
  const n = Number(text(form, name));
  if (!Number.isFinite(n)) throw new Error("invalid_bar");
  return n;
}

// ---------------------------------------------------------------------------
// Reports and suggestions (replacing supabase/scripts/bar_reports.ts)
// ---------------------------------------------------------------------------

export async function resolveReport(_: ActionState, form: FormData): Promise<ActionState> {
  return guarded("bar_tips", async (staff) => {
    const decision = text(form, "decision");
    const { data, error } = await service().rpc("admin_resolve_bar_report", {
      actor: staff.id,
      bar_id: uuid(form, "bar_id"),
      decision,
      reason: reason(form, decision === "remove"),
    });
    if (error) throw error;
    await deleteObjects((data as Objects).objects ?? []);
    revalidatePath("/bar-reports");
    revalidatePath("/", "layout");
    return decision === "keep" ? "Kept. The reporters got a strike." : "Removed with its splits. The reporters earned a tip.";
  });
}

export async function decideSuggestion(_: ActionState, form: FormData): Promise<ActionState> {
  return guarded("bar_tips", async (staff) => {
    const decision = text(form, "decision");
    const { data, error } = await service().rpc("admin_decide_suggestion", {
      actor: staff.id,
      bar_id: uuid(form, "bar_id"),
      decision,
      reason: reason(form, false),
    });
    if (error) throw error;
    await deleteObjects((data as Objects).objects ?? []);
    revalidatePath("/bar-reports");
    revalidatePath("/", "layout");
    return decision === "approve" ? "Approved: on the map, and the waiting splits count." : "Rejected: deleted, a strike for the suggester.";
  });
}

// ---------------------------------------------------------------------------
// Editor
// ---------------------------------------------------------------------------

export async function updateBar(_: ActionState, form: FormData): Promise<ActionState> {
  return guarded("edit_bars", async (staff) => {
    const barId = uuid(form, "bar_id");
    const stout = text(form, "stout");
    const fields = {
      name: text(form, "name"),
      address: text(form, "address"),
      lat: coord(form, "lat"),
      lng: coord(form, "lng"),
      country: text(form, "country"),
      opening_hours: text(form, "opening_hours"),
      serves_food: tri(form, "serves_food"),
      has_live_music: tri(form, "has_live_music"),
      has_terrace: tri(form, "has_terrace"),
      shows_football: tri(form, "shows_football"),
      stout: stout === "yes" || stout === "likely" ? stout : null,
    };
    const { error } = await service().rpc("admin_update_bar", { actor: staff.id, bar_id: barId, fields, reason: reason(form, false) });
    if (error) throw error;
    revalidatePath(`/bars/${barId}`);
    return "Saved. The app shows it on the next map load.";
  });
}

export async function addBar(_: ActionState, form: FormData): Promise<ActionState> {
  let created: string | null = null;
  const result = await guarded("edit_bars", async (staff) => {
    const { data, error } = await service().rpc("admin_add_bar", {
      actor: staff.id,
      name: text(form, "name"),
      address: text(form, "address") || null,
      lat: coord(form, "lat"),
      lng: coord(form, "lng"),
      country: text(form, "country") || null,
      osm_ref: text(form, "osm_ref") || null,
      opening_hours: text(form, "opening_hours") || null,
      serves_food: tri(form, "serves_food"),
      has_live_music: tri(form, "has_live_music"),
      pours_stout: text(form, "pours_stout") !== "likely",
      reason: reason(form, false),
    });
    if (error) throw error;
    const r = data as { bar_id: string; duplicate: boolean };
    created = r.bar_id;
    return r.duplicate ? "duplicate" : "added";
  });
  if (result.ok && created) {
    revalidatePath("/bars");
    redirect(`/bars/${created}?${result.message === "duplicate" ? "duplicate=1" : "added=1"}`);
  }
  return result;
}

export async function mergeBars(_: ActionState, form: FormData): Promise<ActionState> {
  let keep = "";
  const result = await guarded("merge_bars", async (staff) => {
    keep = uuid(form, "keep_id");
    const { error } = await service().rpc("admin_merge_bars", {
      actor: staff.id,
      keep_id: keep,
      drop_id: uuid(form, "drop_id"),
      reason: reason(form),
    });
    if (error) throw error;
    return "Merged.";
  });
  if (result.ok) {
    revalidatePath("/bars");
    redirect(`/bars/${keep}?merged=1`);
  }
  return result;
}

export async function deleteBar(_: ActionState, form: FormData): Promise<ActionState> {
  const result = await guarded("delete_bar", async (staff) => {
    if (text(form, "confirm") !== "DELETE") throw new Error("confirm_delete");
    const { data, error } = await service().rpc("admin_delete_bar", { actor: staff.id, bar_id: uuid(form, "bar_id"), reason: reason(form) });
    if (error) throw error;
    await deleteObjects((data as Objects).objects ?? []);
    return "Deleted.";
  });
  if (result.ok) {
    revalidatePath("/bars");
    redirect("/bars?deleted=1");
  }
  return result;
}

// ---------------------------------------------------------------------------
// Photos
// ---------------------------------------------------------------------------

const MAX_BYTES = 5 * 1024 * 1024;
const TYPES: Record<string, { ext: string; magic: (b: Uint8Array) => boolean }> = {
  "image/jpeg": { ext: "jpg", magic: (b) => b[0] === 0xff && b[1] === 0xd8 && b[2] === 0xff },
  "image/png": { ext: "png", magic: (b) => b[0] === 0x89 && b[1] === 0x50 && b[2] === 0x4e && b[3] === 0x47 },
  "image/webp": { ext: "webp", magic: (b) => b[8] === 0x57 && b[9] === 0x45 && b[10] === 0x42 && b[11] === 0x50 },
};

function dimension(form: FormData, name: string): number | null {
  const n = Number.parseInt(text(form, name), 10);
  return Number.isFinite(n) && n > 0 && n <= 20000 ? n : null;
}

export async function uploadPhoto(_: ActionState, form: FormData): Promise<ActionState> {
  return guarded("edit_bars", async (staff) => {
    const barId = uuid(form, "bar_id");
    const file = form.get("photo");
    if (!(file instanceof File) || file.size === 0) throw new Error("photo_missing");
    if (file.size > MAX_BYTES) throw new Error("photo_too_big");
    const type = TYPES[file.type];
    const bytes = new Uint8Array(await file.arrayBuffer());
    if (!type || !type.magic(bytes)) throw new Error("photo_type");
    const path = `${barId}/${crypto.randomUUID()}.${type.ext}`;
    const db = service();
    const { error: uploadError } = await db.storage.from("bar-photos").upload(path, bytes, { contentType: file.type, upsert: false });
    if (uploadError) throw new Error("photo_upload_failed");
    const { error } = await db.rpc("admin_add_bar_upload", {
      actor: staff.id,
      bar_id: barId,
      path,
      width: dimension(form, "width"),
      height: dimension(form, "height"),
    });
    if (error) {
      await deleteObjects([{ bucket: "bar-photos", path }]);
      throw error;
    }
    revalidatePath(`/bars/${barId}`);
    return "Photo added. The app (build 11 and later) shows it first.";
  });
}

export async function setUploadHidden(_: ActionState, form: FormData): Promise<ActionState> {
  return guarded("edit_bars", async (staff) => {
    const hide = text(form, "hide") === "true";
    const { error } = await service().rpc("admin_set_bar_upload_hidden", {
      actor: staff.id,
      upload_id: uuid(form, "upload_id"),
      hide,
      reason: reason(form, false),
    });
    if (error) throw error;
    revalidatePath(`/bars/${uuid(form, "bar_id")}`);
    return hide ? "Hidden." : "Showing again.";
  });
}

export async function setGooglePhotos(_: ActionState, form: FormData): Promise<ActionState> {
  return guarded("edit_bars", async (staff) => {
    const barId = uuid(form, "bar_id");
    const hidden = form
      .getAll("hidden")
      .map((v) => Number.parseInt(String(v), 10))
      .filter((n) => Number.isInteger(n) && n >= 0 && n <= 20);
    const coverRaw = text(form, "cover");
    const cover = coverRaw === "" ? null : Number.parseInt(coverRaw, 10);
    const { error } = await service().rpc("admin_set_google_photos", {
      actor: staff.id,
      bar_id: barId,
      hidden,
      cover: Number.isInteger(cover) ? cover : null,
      reason: reason(form, false),
    });
    if (error) throw error;
    revalidatePath(`/bars/${barId}`);
    return "Saved.";
  });
}

// ---------------------------------------------------------------------------
// OpenStreetMap search (typed searches only)
// ---------------------------------------------------------------------------

export interface SearchState {
  query: string;
  places: Place[];
  error?: string;
  at: number;
}

export async function searchOsm(_: SearchState, form: FormData): Promise<SearchState> {
  const query = text(form, "q");
  try {
    await authorize("edit_bars");
  } catch (e) {
    if (e instanceof NotAllowedError) return { query, places: [], error: "Your role can't add bars.", at: Date.now() };
    throw e;
  }
  if (query.length < 3) return { query, places: [], error: "Type at least 3 letters.", at: Date.now() };
  try {
    return { query, places: await searchPlaces(query), at: Date.now() };
  } catch (e) {
    console.error("nominatim search failed:", e instanceof Error ? e.message : e);
    return { query, places: [], error: "OpenStreetMap didn't answer. Try again in a moment, or drop a pin.", at: Date.now() };
  }
}
