// Demo data for testing (feedback round 2): 16 made-up users with scans, ratings, crews, rounds, plans and duels,
// so the app feels lived-in. Everything is tied to demo accounts (email domain DEMO_DOMAIN), so `remove` takes it
// all out again. Run `remove` before TestFlight or the App Store.
//
//   SUPABASE_URL=… SUPABASE_SERVICE_ROLE_KEY=… deno run -A supabase/scripts/demo_data.ts seed --member tinho,admin_splitsy
//   SUPABASE_URL=… SUPABASE_SERVICE_ROLE_KEY=… deno run -A supabase/scripts/demo_data.ts remove
//
// `--member <usernames>`: comma-separated real users added to every demo crew (each gets an open duel challenge),
// so they see it. The first one's username is also checked before anything is written. `--fixtures`: for a local database
// only, also creates that member and a handful of bars. Scan photos reuse the hand-marked test pints in
// build/scan-eval (local, gitignored), each one cropped differently. Scores come from the real scoring code
// (functions/score-scan/score.ts); the measured line on a demo scan is placed to match its score, so the
// measurement overlay can sit a little off the real line in the photo.

import { createClient, type SupabaseClient } from "npm:@supabase/supabase-js@2.118.0";
import { decode, Image } from "https://deno.land/x/imagescript@1.3.0/mod.ts";
import { type Measurements, nightKey, score } from "../functions/score-scan/score.ts";

const DEMO_DOMAIN = "demo.splitsy.invalid";
const TIME_ZONE = "Europe/Amsterdam";
const WEEKS = 10;
const EVAL_DIR = new URL("../../build/scan-eval/", import.meta.url);

// ---------------------------------------------------------------------------
// Setup
// ---------------------------------------------------------------------------

const [command, ...rest] = Deno.args;
const flag = (name: string) => rest.includes(`--${name}`);
const option = (name: string) => {
  const index = rest.indexOf(`--${name}`);
  return index >= 0 ? rest[index + 1] : undefined;
};

const url = Deno.env.get("SUPABASE_URL");
const key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
if (!url || !key || !["seed", "remove"].includes(command)) {
  console.error("Usage: SUPABASE_URL=… SUPABASE_SERVICE_ROLE_KEY=… deno run -A demo_data.ts seed --member <username> | remove");
  Deno.exit(1);
}
const db: SupabaseClient = createClient(url, key, { auth: { persistSession: false, autoRefreshToken: false } });

/** Deterministic, so a re-seed after `remove` looks the same. */
let seed = 20261104;
function random(): number {
  seed = (seed + 0x6d2b79f5) | 0;
  let t = Math.imul(seed ^ (seed >>> 15), 1 | seed);
  t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
  return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
}
const between = (min: number, max: number) => min + random() * (max - min);
const int = (min: number, max: number) => Math.floor(between(min, max + 1));
const pick = <T>(items: T[]): T => items[Math.floor(random() * items.length)];
const chance = (p: number) => random() < p;
function normal(): number {
  const u = Math.max(random(), 1e-9);
  return Math.sqrt(-2 * Math.log(u)) * Math.cos(2 * Math.PI * random());
}

async function must<T>(label: string, promise: PromiseLike<{ data: T; error: { message: string } | null }>): Promise<T> {
  const { data, error } = await promise;
  if (error) throw new Error(`${label}: ${error.message}`);
  return data;
}

// ---------------------------------------------------------------------------
// People and crews
// ---------------------------------------------------------------------------

/** skill: spread of the distance from the target in G heights (lower is better; a 0.2 hits about 1 in 4 perfect). nights: how often they're out per week. */
const PEOPLE = [
  { name: "Sanne de Jong", username: "sannedj", color: "#B56A86", skill: 0.20, nights: 1.4 },
  { name: "Daan Visser", username: "daanv", color: "#5F8A8B", skill: 0.54, nights: 1.1 },
  { name: "Lotte Bakker", username: "lotteb", color: "#9A6FB0", skill: 0.37, nights: 0.8 },
  { name: "Bram Mulder", username: "brammulder", color: "#7FA06A", skill: 0.77, nights: 1.3 },
  { name: "Fleur Smit", username: "fleur_s", color: "#C9A24B", skill: 0.31, nights: 0.6 },
  { name: "Thijs Meijer", username: "thijsm", color: "#6C7BB5", skill: 0.65, nights: 0.9 },
  { name: "Noa de Boer", username: "noadeboer", color: "#B5654A", skill: 0.44, nights: 1.0 },
  { name: "Jesse Kok", username: "jessekok", color: "#8C7B6B", skill: 0.94, nights: 0.7 },
  { name: "Isa van Dijk", username: "isavd", color: "#5F8A8B", skill: 0.34, nights: 1.2 },
  { name: "Ruben Jansen", username: "rubenj", color: "#C9A24B", skill: 0.51, nights: 1.0 },
  { name: "Mila Peters", username: "milap", color: "#B56A86", skill: 0.71, nights: 0.5 },
  { name: "Sem Hendriks", username: "semh", color: "#7FA06A", skill: 0.27, nights: 0.9 },
  { name: "Eva Dekker", username: "evadekker", color: "#9A6FB0", skill: 0.58, nights: 0.8 },
  { name: "Lars de Vries", username: "larsdv", color: "#6C7BB5", skill: 1.02, nights: 1.1 },
  { name: "Julia Bos", username: "juliabos", color: "#B5654A", skill: 0.41, nights: 0.7 },
  { name: "Finn Vos", username: "finnvos", color: "#8C7B6B", skill: 0.48, nights: 0.6 },
];

const CREWS = [
  {
    name: "Thursday Club", emoji: "🍻", prize: "Loser buys the first round", length: "two_weeks",
    members: ["sannedj", "daanv", "lotteb", "brammulder", "fleur_s", "thijsm", "noadeboer"],
  },
  {
    name: "Office Pints", emoji: "🎯", prize: null, length: "month",
    members: ["isavd", "rubenj", "milap", "semh", "jessekok"],
  },
  {
    name: "De Vaste Kern", emoji: "⚓️", prize: "Winner picks the next bar", length: "week",
    members: ["evadekker", "larsdv", "juliabos", "finnvos", "daanv", "isavd"],
  },
];

// ---------------------------------------------------------------------------
// Photos
// ---------------------------------------------------------------------------

interface BasePhoto {
  image: Image;
  gTop: number;
  gBottom: number;
  rim: number;
  base: number;
}

async function loadBasePhotos(): Promise<BasePhoto[]> {
  const truth = JSON.parse(await Deno.readTextFile(new URL("truth.json", EVAL_DIR)));
  const scans = JSON.parse(await Deno.readTextFile(new URL("scans.json", EVAL_DIR))).rows as {
    id: string;
    measurements: { glass_rim_y: number; glass_base_y: number };
  }[];
  const photos: BasePhoto[] = [];
  for (const [prefix, marks] of Object.entries(truth)) {
    if (prefix.startsWith("_")) continue;
    const row = scans.find((s) => s.id.startsWith(prefix));
    if (!row) continue;
    const bytes = await Deno.readFile(new URL(`photos/${prefix}.jpg`, EVAL_DIR));
    const image = await decode(bytes) as Image;
    const m = marks as { g_top: number; g_bottom: number };
    photos.push({ image, gTop: m.g_top, gBottom: m.g_bottom, rim: row.measurements.glass_rim_y, base: row.measurements.glass_base_y });
  }
  if (photos.length === 0) throw new Error("No test pints in build/scan-eval");
  return photos;
}

/** A different crop of a test pint, with its G and glass moved into the crop's coordinates. */
async function variant(photo: BasePhoto): Promise<{ jpeg: Uint8Array; gTop: number; gBottom: number; rim: number; base: number }> {
  const { width, height } = photo.image;
  const zoom = between(0.86, 1);
  const w = Math.round(width * zoom);
  const h = Math.round(height * zoom);
  // Keep the whole glass in view.
  const minY = Math.max(0, (photo.base + 0.01) * height - h);
  const maxY = Math.max(minY, Math.min(height - h, (photo.rim - 0.02) * height));
  const y0 = Math.round(between(minY, maxY));
  const x0 = Math.round(between(0, width - w));
  const cropped = photo.image.clone().crop(x0, y0, w, h);
  const longEdge = Math.max(w, h);
  if (longEdge > 1100) cropped.resize(w >= h ? 1100 : Image.RESIZE_AUTO, w >= h ? Image.RESIZE_AUTO : 1100);
  const map = (y: number) => (y * height - y0) / h;
  return {
    jpeg: await cropped.encodeJPEG(74),
    gTop: map(photo.gTop),
    gBottom: map(photo.gBottom),
    rim: map(photo.rim),
    base: map(photo.base),
  };
}

// ---------------------------------------------------------------------------
// Seed
// ---------------------------------------------------------------------------

interface Bar {
  id: string;
  name: string;
  lat: number;
  lng: number;
}

/** Local only: a member and some bars, so the script can be tried on an empty database. */
async function fixtures(username: string) {
  const email = `${username}@local.test`;
  const { data: created } = await db.auth.admin.createUser({ email, email_confirm: true });
  if (created?.user) {
    await must("fixture profile", db.from("profiles").insert({
      id: created.user.id, username, display_name: "Wouter Altepost", avatar_color: "#B5654A",
    }));
  }
  const bars = [
    ["The Tara", 52.3713, 4.8956], ["Mulligans", 52.3667, 4.8973], ["The Dubliner", 52.3611, 4.9078],
    ["O'Reilly's", 52.3731, 4.8925], ["Molly Malone's", 52.3783, 4.8999], ["The Shamrock", 52.3664, 4.8893],
    ["Café Belgique", 52.3741, 4.8929], ["Cafe Hoppe", 52.3686, 4.8893],
  ];
  const { count } = await db.from("bars").select("id", { count: "exact", head: true });
  if (!count) {
    await must("fixture bars", db.from("bars").insert(
      bars.map(([name, lat, lng]) => ({ name, lat, lng, status: "confirmed", confirmed_at: new Date().toISOString() })),
    ));
  }
}

/** "Thu" for a day `daysAgo` days back, in Amsterdam. */
function localWeekday(daysAgo: number): string {
  return new Date(Date.now() - daysAgo * 86_400_000).toLocaleString("en-US", { timeZone: TIME_ZONE, weekday: "short" });
}

function inviteCode(): string {
  const alphabet = "ABCDEFGHJKMNPQRSTUVWXYZ23456789";
  return Array.from({ length: 6 }, () => alphabet[Math.floor(random() * alphabet.length)]).join("");
}

/** A night out at local time `hour:minute` on `day` (days ago), as a UTC instant. */
function localInstant(daysAgo: number, hour: number, minute: number): Date {
  const now = new Date();
  const local = new Date(now.toLocaleString("en-US", { timeZone: TIME_ZONE }));
  const offset = now.getTime() - local.getTime();
  const day = new Date(local);
  day.setDate(day.getDate() - daysAgo);
  day.setHours(hour, minute, int(0, 59), 0);
  return new Date(day.getTime() + offset);
}

async function seedAll() {
  const memberName = option("member");
  if (!memberName) throw new Error("Pass --member <username>");
  if (flag("fixtures")) await fixtures(memberName);

  const existing = await demoUserIds();
  if (existing.length > 0) throw new Error(`There are already ${existing.length} demo users. Run remove first.`);

  const names = memberName.split(",").map((n) => n.trim()).filter(Boolean);
  const found = await must("members", db.from("profiles").select("id, username").in("username", names)) as { id: string; username: string }[];
  const missing = names.filter((n) => !found.some((f) => f.username === n));
  if (missing.length > 0) throw new Error(`No profile with username ${missing.join(", ")}`);
  const realMembers = names.map((n) => found.find((f) => f.username === n)!);
  const member = realMembers[0];

  const bars = await must("bars", db.from("bars").select("id, name, lat, lng").eq("status", "confirmed").limit(200)) as Bar[];
  if (bars.length < 4) throw new Error("Need at least 4 confirmed bars");
  const photos = await loadBasePhotos();
  console.log(`${bars.length} bars, ${photos.length} test pints, members ${realMembers.map((m) => "@" + m.username).join(", ")}`);

  // People
  const ids = new Map<string, string>();
  for (const person of PEOPLE) {
    const { data, error } = await db.auth.admin.createUser({
      email: `${person.username}@${DEMO_DOMAIN}`,
      email_confirm: true,
      user_metadata: { demo: true },
    });
    if (error || !data.user) throw new Error(`user ${person.username}: ${error?.message}`);
    ids.set(person.username, data.user.id);
    await must(`profile ${person.username}`, db.from("profiles").insert({
      id: data.user.id,
      username: person.username,
      display_name: person.name,
      avatar_color: person.color,
      created_at: new Date(Date.now() - (WEEKS * 7 + int(1, 20)) * 86_400_000).toISOString(),
    }));
  }
  console.log(`created ${ids.size} demo users`);

  // Each crew drinks around a few home bars; people sometimes go elsewhere.
  const crewBars = CREWS.map(() => Array.from({ length: 3 }, () => pick(bars)));
  const homeBars = new Map<string, Bar[]>();
  CREWS.forEach((crew, index) => {
    for (const username of crew.members) homeBars.set(username, [...(homeBars.get(username) ?? []), ...crewBars[index]]);
  });

  // Scans
  let scanCount = 0;
  for (const person of PEOPLE) {
    const userId = ids.get(person.username)!;
    const regulars = homeBars.get(person.username) ?? [pick(bars)];
    const rows = [];
    const uploads: Promise<unknown>[] = [];
    for (let week = WEEKS - 1; week >= 0; week--) {
      const nightsOut = Math.max(0, Math.round(person.nights + normal() * 0.6));
      // Thursday to Saturday mostly, sometimes another day of that week.
      const weekDays = Array.from({ length: 7 }, (_, i) => week * 7 + i);
      const weekend = weekDays.filter((d) => ["Thu", "Fri", "Sat"].includes(localWeekday(d)));
      const days = new Set<number>();
      for (let n = 0; n < nightsOut; n++) days.add(chance(0.8) && weekend.length > 0 ? pick(weekend) : pick(weekDays));
      const starts = [...days].map((daysAgo) => localInstant(daysAgo, int(19, 22), int(0, 59)));
      // The running rounds need some life too: most people split once in the last two days.
      if (week === 0 && chance(0.7)) starts.push(new Date(Date.now() - between(2, 40) * 3_600_000));
      for (const nightStart of starts) {
        const bar = chance(0.85) ? pick(regulars) : pick(bars);
        const atBar = chance(0.92);
        const splits = int(1, 3);
        let start = nightStart;
        if (start.getTime() > Date.now()) continue;
        // People get a bit better over the weeks.
        const skill = person.skill * (0.8 + 0.4 * (week / WEEKS));
        for (let s = 0; s < splits; s++) {
          if (start.getTime() > Date.now()) break;
          const photo = pick(photos);
          const v = await variant(photo);
          const gH = v.gBottom - v.gTop;
          const r = (chance(0.6) ? 1 : -1) * Math.abs(normal() * skill);
          const target = v.gTop + gH / 2;
          const measurements: Measurements = {
            is_stout_pint: true, glass_fully_visible: true, g_logo_visible: true,
            g_top_y: round(v.gTop), g_bottom_y: round(v.gBottom), glass_rim_y: round(v.rim), glass_base_y: round(v.base),
            boundary_y: round(Math.min(v.base - 0.02, Math.max(v.rim + 0.02, target + r * gH))),
            confidence: round(between(0.66, 0.92), 2), issues: [],
          };
          const result = score(measurements, "branded");
          const clientScanId = crypto.randomUUID();
          const key = `${userId}/${clientScanId}.jpg`;
          uploads.push(must(`upload ${key}`, db.storage.from("scans").upload(key, v.jpeg, { contentType: "image/jpeg" })));
          const lat = bar.lat + (atBar ? normal() * 0.0002 : 0.01 + random() * 0.01);
          const lng = bar.lng + (atBar ? normal() * 0.0003 : 0.01 + random() * 0.01);
          rows.push({
            client_scan_id: clientScanId,
            user_id: userId,
            bar_id: atBar ? bar.id : null,
            photo_path: `scans/${key}`,
            lat, lng,
            distance_to_bar_m: atBar ? round(between(4, 70), 1) : null,
            at_bar: atBar,
            timezone: TIME_ZONE,
            night_key: nightKey(start, TIME_ZONE),
            status: "scored",
            mode: "branded",
            measurements: { ...measurements, derived: { g_h: round(result.gH, 4), target_y: round(result.targetY, 4) } },
            offset_ratio: round(result.r, 4),
            direction: result.direction,
            score: result.score,
            tier: result.tier,
            model: "demo",
            created_at: start.toISOString(),
          });
          start = new Date(start.getTime() + int(25, 70) * 60_000);
        }
      }
    }
    await Promise.all(uploads);
    if (rows.length > 0) await must(`scans ${person.username}`, db.from("scans").insert(rows));
    scanCount += rows.length;
    console.log(`  ${person.username}: ${rows.length} splits`);
  }
  console.log(`created ${scanCount} splits`);

  // Ratings: of bars they've been to, mostly kind.
  const ratings = [];
  for (const person of PEOPLE) {
    const visited = [...new Set((homeBars.get(person.username) ?? []).map((b) => b.id))];
    for (const barId of visited) {
      if (chance(0.75)) ratings.push({ bar_id: barId, user_id: ids.get(person.username)!, rating: Math.min(10, Math.max(4, Math.round(7.6 + normal() * 1.3))) });
    }
  }
  if (ratings.length > 0) await must("ratings", db.from("bar_ratings").insert(ratings));
  console.log(`created ${ratings.length} ratings`);

  // Crews, their rounds, plans and duels
  for (const [index, crew] of CREWS.entries()) {
    const ownerId = ids.get(crew.members[0])!;
    const createdAt = new Date(Date.now() - (WEEKS * 7 + 2) * 86_400_000);
    const group = await must(`crew ${crew.name}`, db.from("groups").insert({
      name: crew.name, emoji: crew.emoji, invite_code: inviteCode(), created_by: ownerId,
      created_at: createdAt.toISOString(), prize_text: crew.prize, round_length: crew.length,
    }).select("id").single()) as { id: string };
    const members = crew.members.map((username, i) => ({
      group_id: group.id, user_id: ids.get(username)!, role: i === 0 ? "owner" : "member",
      joined_at: new Date(createdAt.getTime() + i * 3_600_000).toISOString(),
    }));
    for (const real of realMembers) {
      members.push({ group_id: group.id, user_id: real.id, role: "member", joined_at: new Date(createdAt.getTime() + 86_400_000).toISOString() });
    }
    await must(`members ${crew.name}`, db.from("group_members").insert(members));

    // The first round from when the crew started; the server walks forward from there like it does for real crews.
    const interval = { week: 7, two_weeks: 14, month: 30 }[crew.length]! * 86_400_000;
    const topN = { week: 3, two_weeks: 4, month: 5 }[crew.length]!;
    const minNights = { week: 1, two_weeks: 2, month: 3 }[crew.length]!;
    await must(`first round ${crew.name}`, db.from("competitions").insert({
      group_id: group.id, title: "Round", prize_text: crew.prize, starts_at: createdAt.toISOString(),
      ends_at: new Date(createdAt.getTime() + interval).toISOString(), top_n: topN, min_nights: minNights,
      created_by: ownerId, created_at: createdAt.toISOString(),
    }));
    await must(`rounds ${crew.name}`, db.rpc("start_due_rounds", { for_group: group.id }));

    // Plans: two coming up, with answers from most of the crew.
    for (const [p, daysAhead] of [2, 6 + index].entries()) {
      const startsAt = new Date(localInstant(-daysAhead, p === 0 ? 20 : 19, p === 0 ? 30 : 0).getTime());
      const event = await must(`plan ${crew.name}`, db.from("events").insert({
        group_id: group.id, created_by: ids.get(pick(crew.members))!, title: p === 0 ? "Pints" : pick(["Friday pints", "After work", "Quiz night"]),
        bar_id: pick(crewBars[index]).id, starts_at: startsAt.toISOString(),
        note: p === 0 ? null : pick(["First round on the winner", "Table for 8 booked", null]),
      }).select("id").single()) as { id: string };
      const rsvps = crew.members.filter(() => chance(0.7)).map((username) => ({
        event_id: event.id, user_id: ids.get(username)!, status: chance(0.8) ? "going" : "declined",
      }));
      if (rsvps.length > 0) await must("rsvps", db.from("event_rsvps").upsert(rsvps));
    }

    // Duels: a challenge for the member, one running, one finished.
    const [a, b, c, d] = crew.members.map((u) => ids.get(u)!);
    const now = Date.now();
    const challenges = realMembers.map((real, i) => ({
      group_id: group.id, challenger_id: i === 0 ? b : a, opponent_id: real.id, length: i === 0 ? "week" : "day",
      status: "pending", created_at: new Date(now - 3 * 3_600_000).toISOString(),
    }));
    const duels = [
      {
        group_id: group.id, challenger_id: a, opponent_id: c, length: "week", status: "accepted",
        created_at: new Date(now - 3 * 86_400_000).toISOString(), responded_at: new Date(now - 3 * 86_400_000 + 3_600_000).toISOString(),
        starts_at: new Date(now - 3 * 86_400_000 + 3_600_000).toISOString(), ends_at: new Date(now + 4 * 86_400_000).toISOString(),
      },
      {
        group_id: group.id, challenger_id: d ?? c, opponent_id: b, length: "week", status: "accepted",
        created_at: new Date(now - 20 * 86_400_000).toISOString(), responded_at: new Date(now - 20 * 86_400_000 + 7_200_000).toISOString(),
        starts_at: new Date(now - 20 * 86_400_000 + 7_200_000).toISOString(), ends_at: new Date(now - 13 * 86_400_000 + 7_200_000).toISOString(),
      },
    ];
    // One open challenge per member in total, not one per crew.
    await must(`duels ${crew.name}`, db.from("duels").insert(index === 0 ? [...challenges, ...duels] : duels));
    console.log(`created crew ${crew.name}`);
  }
  console.log("Done. Remove it all with: demo_data.ts remove");
}

function round(value: number, digits = 4): number {
  const f = 10 ** digits;
  return Math.round(value * f) / f;
}

// ---------------------------------------------------------------------------
// Remove
// ---------------------------------------------------------------------------

async function demoUserIds(): Promise<string[]> {
  const found: string[] = [];
  for (let page = 1; page <= 50; page++) {
    const { data, error } = await db.auth.admin.listUsers({ page, perPage: 200 });
    if (error) throw new Error(`listUsers: ${error.message}`);
    found.push(...data.users.filter((u) => u.email?.endsWith(`@${DEMO_DOMAIN}`)).map((u) => u.id));
    if (data.users.length < 200) break;
  }
  return found;
}

async function removeFolder(bucket: string, folder: string) {
  for (let i = 0; i < 100; i++) {
    const objects = await must(`list ${bucket}/${folder}`, db.storage.from(bucket).list(folder, { limit: 100 }));
    const paths = (objects ?? []).filter((o) => o.id !== null).map((o) => `${folder}/${o.name}`);
    if (paths.length === 0) return;
    await must(`remove ${bucket}/${folder}`, db.storage.from(bucket).remove(paths));
  }
}

async function removeAll() {
  const ids = await demoUserIds();
  if (ids.length === 0) {
    console.log("No demo users.");
    return;
  }
  // Crews first: deleting their owners would only clear created_by and lose track of them.
  const crews = await must("demo crews", db.from("groups").select("id, name, photo_path").in("created_by", ids)) as { id: string; name: string; photo_path: string | null }[];
  for (const crew of crews) {
    await removeFolder("crew-photos", crew.id);
    await must(`delete ${crew.name}`, db.from("groups").delete().eq("id", crew.id));
    console.log(`removed crew ${crew.name}`);
  }
  for (const id of ids) {
    await removeFolder("scans", id);
    await removeFolder("avatars", id);
    const { error } = await db.auth.admin.deleteUser(id);
    if (error) throw new Error(`delete user ${id}: ${error.message}`);
  }
  console.log(`removed ${ids.length} demo users with their splits, ratings, answers and duels`);
}

if (command === "seed") await seedAll();
else await removeAll();
