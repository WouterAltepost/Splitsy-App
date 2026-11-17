# Phase 10: Founders portal

Scoped with Wouter on 17 Nov 2026, while 1.0.0 (10) waits for App Store review. Replaces the "Later" ideas in SPEC section 11. **Build it all in one session, in batches** (Wouter's choice).

Goal: a web app on Railway where founders, admins and managers run Splitsy from outside the iPhone app. They can moderate, handle bars, look things up and read the numbers. It uses the same Supabase project (gspot, ref `behrghxycoekezovzdjx`) and the same backend rules as the app.

## Decisions (Wouter, 17 Nov 2026)

| Topic | Decision |
|---|---|
| Stack | Next.js (App Router) + TypeScript, Tailwind. Server-side actions for every change. |
| Repo | This repo, folder `/admin`. Railway deploys only that folder. |
| Hosting | Railway, on Wouter's existing plan (no new spend). Railway's own `*.up.railway.app` URL for now; a custom domain comes later, once Wouter is happy with the portal. |
| Login | The Splitsy account: Supabase Auth email code (6-digit OTP, the same as the app). Only people with a portal role get in. No new passwords. |
| Roles | Founder, admin, manager (matrix below). Founders grant and revoke roles on a Team page. |
| Audit log | Every change is logged (who, what, to whom or what, when, reason) and shown on a Log page. |
| Look | Splitsy look and feel (`docs/DESIGN.md`: stout dark, cream accents, the app's typefaces), but clean and minimal. Easy to use, easy to read. Desktop first; the moderation queue and the user look-up must also work on a phone. |
| In-app queue | **Keep** Settings > Reports in the app. Both use the same backend, so a report handled in one place disappears in the other. |
| Report emails | `notify-report` emails get an "Open in portal" link to that report. |
| Adding a bar | Drop a pin, or search OpenStreetMap (free, Nominatim). No Google Places search. |

## Roles and permissions

Founders can do everything. Every rule is enforced **on the server** (server action and/or RPC), never only by hiding a button.

| Action | Founder | Admin | Manager |
|---|---|---|---|
| See everything: users (with email), crews, rounds, scans, photos, bars, reports, numbers, money, log | yes | yes | yes (read-only) |
| Moderation queue: dismiss, remove content, warn | yes | yes | no |
| Ban, unban, timed suspension (1, 7, 30 days) | yes | yes | no |
| Bar reports and bar tips: keep, remove the report, approve or reject a suggestion | yes | yes | no |
| Edit bar details and photos; add a bar by hand | yes | yes | no |
| Remove a single scan | yes | yes | no |
| Merge duplicate bars; delete a bar (with its scans, as `bar_reports.ts remove` does) | yes | no | no |
| Override a scan's score | yes | no | no |
| Delete an account | yes | no | no |
| Change spend caps | yes | no | no |
| Team page: give or take away roles | yes | no | no |

The in-app Settings > Reports keeps working for whoever can moderate (founders and admins). Managers don't get it.

## What to build

### 1. Foundation
- `/admin` Next.js app: login with the email code, a role check on every route and every server action, a side menu, and a signed-in user chip that shows the role.
- **Roles in the database:** a staff/roles table (user, role, granted by, granted at), RLS-locked so clients can't touch it. Migrate the current `profiles.is_admin = true` (Wouter) to founder. Keep the app's `is_admin` path working: either redefine `is_admin()` from the roles table, or keep `profiles.is_admin` in sync for founders and admins. The app reads `profile.isAdmin` to show Reports. The `moderate` function's check must follow the same rule.
- **Audit log** table plus a Log page, filterable by person, action and date. Every write action records a reason where it makes sense (bans, removals, score overrides, deletes).
- **Team page** (founders): search a Splitsy user by username or email, give a role, change it, take it away. A founder can't remove the last founder.
- Deployed on Railway from `/admin`, with env vars documented. Use the `railway` CLI (installed at `/opt/homebrew/bin/railway`). Wouter does the login and dashboard steps.

### 2. Moderation and look-ups
- **Moderation queue:** the same data and decisions as the app (`moderation_queue`, `moderation_resolve`, the `moderate` function). User and content reports show the photo or text, who reported whom, the reason and note, and how often that person was reported. Dismiss, remove, warn, ban. One decision closes every open report about the same thing.
- **Bans:** unban, and **timed suspension** (1, 7 or 30 days; it lifts itself). Today a ban sets `profiles.banned_at` and an Auth ban of 876000h; a timed one needs an end date in the profile and in Auth. Check that the app's suspended screen still makes sense for a suspension that ends. If it needs new copy ("until …"), that's an app change for build 11, kept small.
- **Users:** a list with search (username, display name, email) and filters (banned, reported, has strikes). The user page shows the profile, email, sign-in method, joined and last active, scans, crews, follows, reports made and received, warnings, bar-tip strikes, and ban state, with the allowed actions.
- **Crews and rounds:** a list with search. The crew page shows members, rounds (current and past), the leaderboard, plans and duels.
- **Scans:** recent scans with photo, measurements, score, bar, user and crew, plus filters (user, bar, date, score, rejected). Actions: remove (founders and admins) and **override score** (founders). An override stores the original score and a reason, marks the scan as adjusted, and points and leaderboards follow. Find out how points and standings are derived before choosing where the override lives. The client and RLS rules stay as they are: only the server writes score fields.

### 3. Bars
- **Bar reports and tips** (replaces `supabase/scripts/bar_reports.ts`): open reports with Claude's verdict (serves stout / no stout / unclear, confidence, evidence link, note), with keep and remove. Suggestions get approve and reject. The offenders list shows 3-strike pauses. Same outcomes as the script: strikes, Scout badges, notices shown once in the app, and an import candidate set to "no" on removal.
- **Bars editor:** search and filter (city, confirmed, has reports). Edit name, address, pin, opening hours, food and music, and "confirmed pours stout".
- **Add a bar by hand:** an OSM/Nominatim search, or drop a pin on a map, then fill in the details. Nominatim's usage policy applies: at most 1 request a second, a generic User-Agent naming Splitsy (never Wouter's name or email), and only searches a person types.
- **Merge duplicates** (founders): pick the bar to keep. Scans, ratings, favourites, plans and crowns move over, and the other bar goes. Show a preview of what moves before confirming.
- **Photos:** upload your own photo, pick another photo from the existing Google photo flow (`bar-photos`, staying under its monthly cap), or hide a bad one.

### 4. Numbers
One dashboard with a period picker (default: last 30 days).
- **Growth:** signups per day, daily and weekly active users, simple retention (who comes back after 1 and 4 weeks).
- **Scans:** scans per day, rejections and their reasons, average score, the busiest bars and cities.
- **Money:** spend per month per kind from `paid_usage` and `google_places_usage` (scans, bar research, report checks, Google photos), each against its cap (scans $50, research $10, report checks $3, Google photos 900). Founders can change the caps. Find where each cap lives today; `score-scan/config.ts` is a code constant, so changing it from the portal means moving it to a setting the function reads, keeping the code value as the default.
- **Social:** crews created, active rounds, plans, follows and reports per day.
- Compute the numbers in SQL (RPCs or views run server-side), not by pulling whole tables into Node.

## Rules

- **Security**
  - The service role key lives only in Railway env vars and server code, never in the browser bundle. Check the built client bundle for it.
  - Photos go through short-lived signed URLs made on the server.
  - Session cookies are httpOnly, using `@supabase/ssr`.
- **Login email:** the Supabase email templates are locked (see memory), so use the 6-digit code flow like the app, not magic links. Then no redirect URL setup is needed.
- **Allowed new dependencies** (Wouter OK'd these for `/admin` on 17 Nov 2026): `next`, `react`, `react-dom`, `@supabase/supabase-js`, `@supabase/ssr`, `tailwindcss`, one chart library (e.g. `recharts`), one map library with OSM tiles (e.g. `leaflet` + `react-leaflet`), and dev tooling (TypeScript, ESLint, a test runner). Ask before adding anything else.
- **Backend changes:**
  - Only through new migrations, pushed with `supabase db push`.
  - Functions go out with `supabase functions deploy`.
  - New RPCs follow the existing pattern: security definer, a role check inside, `revoke` from `anon`/`authenticated` where only the server calls them.
  - Never use the Supabase MCP (it points at another project).
- **Content rules** from CLAUDE.md hold here too: no "Guinness", harp or G logo, and no copy that pushes drinking more.
- **No new paid spend.** Railway runs on Wouter's existing plan. Any new paid API use needs a stated total and Wouter's yes.
- **Tests:**
  - pgTAP for every new RPC, role check and the merge/override/suspension logic.
  - Unit tests for the permission matrix.
  - `next build` and lint with zero warnings.
  - The existing pgTAP, Deno and iOS tests still pass.
  - If the app changes (suspension copy), build it with zero new warnings and bump the build number to 11.
- **Docs:**
  - Rewrite SPEC section 11 as built.
  - Add the new RPCs to `docs/API.md`.
  - Add `/admin` to the layout in `CLAUDE.md`.
  - Write how to run, deploy and grant roles in `admin/README.md`.
  - Mark this phase doc done, with decisions and known issues.

## Out of scope for now
- A custom domain (later, once Wouter is happy).
- Push notifications, and a web version of the app for players.
- Re-scoring a scan with Claude (Wouter chose a manual override only).
- Google Places search when adding bars.

## Wouter needs to do (expected)
- `railway login` in the terminal (interactive), and pick or create the Railway project if the CLI can't.
- Paste the Supabase service role key into Railway's variables if the session can't set it safely without printing it.
- After deploy: log in at the Railway URL with the Splitsy email code and check that the Founders view appears.

---

## Status: built 17 Nov 2026 (one session, four batches)

Live at **https://portal-production-c1d55154.up.railway.app** (Railway project `splitsy-portal`, service `portal`).
Commits: 69c4349 (foundation), 84acc38 (moderation and look-ups), 1d0cdec (bars), 8e24012 (numbers), then docs.
Migrations `20261117120000` … `20261117180000` are pushed to gspot; `moderate`, `delete-account`, `bar-photos`,
`score-scan`, `import-bars` and `notify-report` are deployed; the `PORTAL_URL` secret is set. App build 11 is
built (not uploaded). Tests: 507 pgTAP (4 new files), 38 Vitest (permission matrix), 63 Deno, iOS build with no
warnings.

### Decisions made while building
- **Admins may remove a reported bar** from Bar reports (the matrix gives them keep/remove there, with Claude's
  evidence). Deleting any bar from the editor and merging stay founder-only.
- **A timed suspension keeps crews and follows**; a permanent ban removes them, as a ban from a report always did.
  Lifting a ban doesn't restore crews.
- **Staff can't be suspended or deleted** until a founder takes their role away. Nobody can act on their own account.
- **Score override** changes `score` and `tier` in place and keeps the model's score in `original_score`, because
  points, standings, crowns, duels and badges are all computed from `scans.score` when read.
- **Google photo choices are stored as positions** in Google's list (their terms don't allow storing photo names).
- **Uploads only reach build 11** (`include_uploads`), so build 10 never shows a Splitsy photo credited to Google.
- **Spend caps** moved to the `spend_caps` table (seeded with the code values); the code constant is the fallback.
  Bounds: $500 a month, 5,000 Google calls (above Google's free allowance they cost money).
- **"Active"** on the Numbers page = a session refresh or any action that day (the app has no "opened" event).
  Days are counted in Amsterdam time.
- **Chart colours** (amber `#B3893A`, blue `#6C88D0`) were checked for contrast and colour blindness on the card
  surface; the cream and gold of DESIGN.md read as grey or too light in charts.
- Referrer-Policy is `strict-origin-when-cross-origin`: OpenStreetMap's tile servers refuse requests without a Referer.

### Known issues and limits
- I couldn't sign in to the live portal myself (the code goes to your email). Live checks: the login page, the
  non-staff path reaching Supabase, the security headers, every function booting, the caps and the founder role in
  the database. Every flow (all three roles) was tested end to end locally against a local Supabase with test data.
- Login needs the Magic Link email template to contain the 6-digit code (`{{ .Token }}`), the same as the app.
- A changed score keeps the measured line, so the app's scan detail text ("the line is 18% above the split") can
  disagree with an overridden score.
- Opening hours show in OpenStreetMap syntax in the app ("Mo-Th 16:00-01:00").
- Loading Google photos on a bar page (and saving photo choices, which reloads them) uses up to 7 Google calls.
- Nominatim's 1-per-second throttle is per server instance (Railway runs one).
- Times in the portal show in the viewer's time zone once the page has loaded (the first paint shows UTC).

### Wouter needs to do
See the end-of-phase report in the chat; repeated here:
1. Open https://portal-production-c1d55154.up.railway.app, type the email of your Splitsy account (the one that had
   Reports in the app), and enter the 6-digit code from the email. You land on the Overview as **Founder**.
2. If the email has no code in it: Supabase dashboard → Authentication → Emails → Templates → **Magic Link** → make
   sure the body contains `{{ .Token }}` → Save.
3. Team page → search a friend's username → **Give role** → Admin or Manager. They log in the same way.
4. App build 11: when you next upload, archive and upload as in `docs/TESTFLIGHT.md` (build number is already 11).
