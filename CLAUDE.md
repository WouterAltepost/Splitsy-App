# Splitsy: Claude Code briefing

## What this is

**Splitsy** (working title GSPOT; code, paths, the Xcode project, bundle IDs and the Supabase project keep that name) is a native iOS app for friend groups who drink stout and play "split the G": after the first sip, the line between the dark stout and the cream head should sit exactly in the middle of the G printed on the glass. The app has four pillars:

1. **Map** of bars that serve stout, around the user's location.
2. **Scan**: photograph your pint, the backend measures how well you split the G and gives a score.
3. **Groups and competitions**: private friend groups with a leaderboard, a deadline and an agreed prize.
4. **Events**: plan a night out in the group ("Friday 19:00 at X"), members accept or decline.

The MVP is for Wouter and his friends via TestFlight. If it works, an App Store launch follows. Build it with App Store quality in mind anyway: clean architecture, polished UI, smooth motion.

## Read before any work

- `docs/SPEC.md`: product spec, data model, scoring, flows. **Source of truth.**
- `docs/DESIGN.md`: visual design system and motion rules.
- `docs/phases/`: the build is split into phases. **Only do the phase you are asked to do.** Do not start the next phase on your own.

## Stack

- **iOS app**: Swift, SwiftUI, deployment target **iOS 26**, Xcode 26 or newer. Use Observation (`@Observable`) and Swift concurrency (async/await). Use UIKit only where SwiftUI can't do it (the camera preview via AVFoundation wrapped in `UIViewRepresentable` is fine).
- **Apple frameworks**: MapKit (SwiftUI `Map`), CoreLocation, AVFoundation, UserNotifications (local notifications only for now), PhotosUI (photo library in every build: the scanner's library picker since 12 Nov 2026, only photos taken in the last 12 hours since phase 11 (EXIF date via ImageIO), profile and crew photos since feedback round 2), CoreMotion (the scanner's level, device motion only, no permission prompt). Swift Charts draws the profile's split line chart (feedback round 4, 2026-11-15).
- **Backend**: Supabase. Postgres, Auth (email OTP code), Storage, Realtime, Edge Functions (TypeScript on Deno).
- **iOS client SDK**: `supabase-swift` via Swift Package Manager (`https://github.com/supabase/supabase-swift`, product `Supabase`).
- **Scoring**: the Supabase Edge Function `score-scan` sends the photo to the Anthropic Messages API, gets structured measurements back via forced tool use, and computes the score deterministically in code. The model never decides the score.
- **Founders portal** (`/admin`, phase 10): Next.js (App Router), React, TypeScript, Tailwind, `@supabase/supabase-js`, `@supabase/ssr`, `recharts`, `leaflet` + `react-leaflet` (OSM tiles), ESLint and Vitest. The service role key lives only in Railway variables and server code; never `NEXT_PUBLIC_`. Check `next build` and `npm run lint` with zero warnings, and that `.next/static` holds no key.
- **No other third-party dependencies** without asking Wouter first.

## Repository layout

```
/CLAUDE.md
/docs/SPEC.md
/docs/DESIGN.md
/docs/API.md                     RPC reference, written in phase 01, kept up to date after
/docs/HOW_TO_RUN_PHASES.md       For Wouter: how to kick off each phase
/docs/phases/00-setup.md ... 07-polish-testflight.md
/ios/GSPOT/                      Xcode project (hand-written project.pbxproj, no Xcode GUI needed; uses synchronized
                                 folders, so new files in these folders are picked up automatically)
  GSPOT/App/                     App entry, root navigation, dependency container
  GSPOT/Core/                    Supabase client, config, models, services, location, camera helpers
  GSPOT/DesignSystem/            Colors, typography, spacing, motion, haptics, reusable components
  GSPOT/Features/<Feature>/      Auth, Onboarding, Map, Scan, Groups, Competitions, Events, Profile
  GSPOT/Config/                  Secrets.xcconfig (gitignored), Secrets.example.xcconfig
/ios/scripts/                    App Store Connect API scripts (asc.ts: listing, screenshots, build, submit)
/admin/                          Founders portal (phase 10): Next.js App Router + TypeScript + Tailwind, deployed on
                                 Railway (project splitsy-portal, service portal). Own package.json; see admin/README.md
  src/app/(portal)/<section>/    page.tsx + actions.ts per section (moderation, users, crews, scans, bars, bar-reports,
                                 numbers, team, log); every write is an admin_* RPC (service role, role check inside)
  src/lib/                       auth (requireStaff/guarded), permissions matrix (+ Vitest), Supabase clients, photos
/supabase/
  config.toml
  migrations/                    SQL migrations. Never edit an applied migration; add a new one.
  functions/score-scan/
  functions/delete-account/
  functions/apple-token/, moderate/, notify-report/, import-bars/, bar-photos/
  functions/_shared/             Code shared by functions (Sign in with Apple client secret, revoke; spend caps)
  tests/                         pgTAP tests where feasible
```

## Architecture rules

- **Feature folders**: each screen has a SwiftUI view plus an `@Observable @MainActor` model. Views stay presentational; logic lives in the model.
- **Services**: backend access goes through protocol-based services (`AuthService`, `ProfileService`, `SocialService`, `ModerationService`, `BarService`, `ScanService`, `GroupService`, `CompetitionService`, `EventService`, `AppVersionService`), each with a live implementation and a mock for previews. Views never call Supabase directly.
- **Dependency container**: a single `AppEnvironment` holding the services, injected via SwiftUI environment.
- **Models**: `Codable` structs mirroring the database rows. snake_case mapping: **explicit `CodingKeys` on every model** (no `convertFromSnakeCase`), because PostgREST, Functions and Realtime each use their own decoder. Mark models `nonisolated` (the app target defaults to `@MainActor` isolation).
- **All scoring math lives in the edge function.** The app only displays results.
- **The client never writes score fields or scan rows directly.** Scans are created only by the `score-scan` function. RLS enforces this.
- **Tunable constants** (scoring thresholds, cooldown, bar radius, attempt limits) live in one file: `supabase/functions/score-scan/config.ts`. Monthly spend caps are in the `spend_caps` table since phase 10 (founders edit them in the portal); the `config.ts` values are the fallback.
- **Staff roles** (founder, admin, manager) live in `staff_roles`; `profiles.is_admin` follows them. Never set `is_admin` by hand: give the role on the portal's Team page.
- Every screen has **loading, empty and error states**.
- Every main view has a **SwiftUI preview** using mock services.
- Dates are stored in UTC; display in the device's time zone.

## Content and brand rules

- Never use the word "Guinness", the harp, or the G logo artwork in UI text, assets, the app icon or any store material. Use generic words: "stout", "pint", "the G", "split".
  **Exception (Wouter, 23 Nov 2026, "we take the risk"):** the scanner's target is the letter G (`TargetG` in `ScanFlowView.swift`, a heavy serif G from a system font, about the size of the G on the glass). Don't remove it without asking Wouter; the rule still holds everywhere else.
- Never write copy that encourages drinking more, faster or more often. Rewards are about the **quality** of the split, never the quantity of pints.
- The app is 18+. Users confirm at onboarding.
- User-generated content (App Store guideline 1.2, phase 09): anything users can post must be reportable from its ⋯ menu, hidden for the reporter, checked by the word filter where it's text, and hidden by blocks. Policy, terms and support pages live in the public repo `WouterAltepost/splitsy` (GitHub Pages); links are in `Core/Legal.swift`.

## Workflow rules

1. Start each phase in **plan mode**: read the relevant docs, propose a plan with the files you will create or change, then build.
2. After code changes, **build from the terminal** and fix every error and every warning you introduced:
   `xcodebuild -project ios/GSPOT/GSPOT.xcodeproj -scheme GSPOT -destination 'platform=iOS Simulator,name=<available iPhone>' build`
   Find an available simulator with `xcrun simctl list devices available`.
   To check a screen visually, install the build and launch it with a DEBUG launch argument, then screenshot:
   `xcrun simctl launch booted com.altepost.GSPOT.dev -GSPOTScreen gallery` (values in `Features/Debug/DebugLaunchScreen.swift`;
   Debug builds use the bundle ID `com.altepost.GSPOT.dev`, Release keeps `com.altepost.GSPOT`),
   `xcrun simctl io booted screenshot <file>.png`. Wouter works in VS Code, so SwiftUI previews are not visible to him.
   **Physical iPhone** (free Personal Team signing, cable, Developer Mode on): find the device with
   `xcrun devicectl list devices`, build with
   `xcodebuild -project ios/GSPOT/GSPOT.xcodeproj -scheme GSPOT -destination 'platform=iOS,id=<udid>' -allowProvisioningUpdates build`,
   then `xcrun devicectl device install app --device <udid> <DerivedData>/Build/Products/Debug-iphoneos/GSPOT.app`.
   Free signing expires after 7 days; reinstalling renews it.
3. **Database changes** only through new migration files, applied with `supabase db push`. Deploy functions with `supabase functions deploy <name>`. Ask Wouter before the first remote push in a session.
4. **Never commit secrets.** `ios/GSPOT/GSPOT/Config/Secrets.xcconfig` and `supabase/.env*` are gitignored.
5. For steps you cannot do yourself (Xcode GUI, Apple account, Supabase dashboard, running on a physical device), list them clearly under **"Wouter needs to do"** at the end of your report.
6. If the spec is ambiguous or contradicts itself, **ask. Don't guess.**
7. End every phase with a report:
   - what was built
   - how to test it on the iPhone, step by step
   - known issues and limitations
   - any deviation from the spec, and why
8. **Commit** at the end of each phase with a clear message.
