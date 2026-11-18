# Splitsy founders portal

The web app where founders, admins and managers run Splitsy: moderation, bans, look-ups, bars, numbers, the team
and the log. Phase 10 (`docs/phases/10-founders-portal.md`). Next.js (App Router) + TypeScript + Tailwind, on
Railway, against the same Supabase project as the app (gspot).

Live: https://portal-production-c1d55154.up.railway.app (Railway project `splitsy-portal`, service `portal`).

## How it's put together

- **Login**: the Splitsy account's email code (Supabase Auth OTP, 6 digits). Only people with a role in
  `staff_roles` get a code; anyone else sees the same message and gets nothing. No new passwords.
- **Sessions**: `@supabase/ssr` cookies, httpOnly, Secure in production. `src/proxy.ts` refreshes them.
- **Two Supabase clients, both server-side**: `sessionClient()` (anon key, cookies) only signs in and tells who is
  signed in; `service()` (service role, `server-only`) reads and writes. The browser never talks to Supabase.
- **Permissions**: `src/lib/permissions.ts` is the brief's matrix. Every page calls `requireStaff(action)` and
  every server action `guarded(action, …)`. Every write is an `admin_*` RPC (service role only) that checks the
  actor's role again in SQL (`staff_can`) and writes `admin_audit_log`. Hiding a button is never the only guard.
- **Photos**: 10-minute signed URLs made on the server (`src/lib/photos.ts`).

## Run it locally

```sh
supabase start                       # from the repo root; local Postgres, Auth, Storage
cd admin
cp .env.example .env.local           # fill in the local keys from `supabase status`
npm install
npm run dev                          # http://localhost:3000
```

Give your local test account a role in the local database (SQL editor at http://127.0.0.1:54323):

```sql
insert into staff_roles (user_id, role) select id, 'founder' from auth.users where email = 'you@example.com';
```

The local email template has no code in it; Mailpit (http://127.0.0.1:54324) shows the link email. Get a code
with the Auth admin API (`POST /auth/v1/admin/generate_link` with `{"type":"magiclink","email":…}` and the local
service key: the reply's `email_otp`).

## Checks

```sh
npm run lint     # ESLint, zero warnings allowed
npm test         # Vitest: the permission matrix
npm run build    # next build
```

The pgTAP tests for the portal's SQL live in `supabase/tests/` (`founders_portal`, `portal_moderation`,
`portal_bars`, `portal_numbers`); run them from the repo root with `supabase test db --local`.

After a build, confirm no secret reached the browser bundle:

```sh
grep -rl "service_role\|SUPABASE_SERVICE_ROLE_KEY" .next/static && echo "LEAK" || echo "clean"
```

## Deploy (Railway)

The Railway service deploys only this folder. From `admin/`:

```sh
railway link            # once: project splitsy-portal, service portal
railway up -s portal --detach
```

Build and start commands are in `railway.json` (`npm run build`, `npm start`, health check on `/login`).

### Environment variables (Railway service variables)

| Name | What |
|---|---|
| `SUPABASE_URL` | `https://behrghxycoekezovzdjx.supabase.co` |
| `SUPABASE_ANON_KEY` | The project's anon (legacy) key. Used on the server for the email code. |
| `SUPABASE_SERVICE_ROLE_KEY` | The service role key. Server only; never commit or paste it anywhere else. |
| `NODE_ENV` | `production` |

None of them start with `NEXT_PUBLIC_`, so none can end up in the browser. To set a key without printing it:

```sh
supabase projects api-keys --project-ref behrghxycoekezovzdjx -o json \
  | python3 -c "import json,sys; print(next(k['api_key'] for k in json.load(sys.stdin) if k['name']=='service_role'), end='')" \
  | railway variable set SUPABASE_SERVICE_ROLE_KEY --stdin -s portal
```

The `notify-report` function's "Open in portal" link uses the Supabase secret `PORTAL_URL` (the Railway URL).

## Roles

| Role | Can |
|---|---|
| Founder | Everything, including the Team page, spend caps, merging and deleting bars, score overrides, deleting accounts, and creating, changing and deleting users, crews, members, rounds, plans, duels, splits, follows, blocks, strikes and ratings (permission `manage`). |
| Admin | Moderation, bans and suspensions, bar reports and suggestions, editing and adding bars and photos, removing a scan. Also Reports in the app. |
| Manager | Sees everything (emails, photos, money), changes nothing. No Reports in the app. |

Founders give and take roles on the Team page (search by username, name or email). The last founder can't be
removed. A person needs a Splitsy account (sign up in the app) before they can get a role.
