# Phase 00: Project setup, design system, app shell

## Goal

A running app on the Simulator and on Wouter's iPhone with:
- the dark theme
- the four tabs with placeholder screens
- the full design system with a component gallery
- a working Supabase client connection
- the Supabase project wired into the repo

## Wouter needs to do first (manual, before Claude Code starts)

1. **Git repo:** create a folder `gspot`, run `git init`, and copy in `CLAUDE.md` and `docs/`.
2. **Xcode project:**
   1. Xcode > File > New > Project > iOS App.
   2. Settings: Product Name `GSPOT`, Interface SwiftUI, Language Swift, Storage None, Testing System Swift Testing.
   3. Organization Identifier: e.g. `com.altepost` (gives bundle ID `com.altepost.GSPOT`).
   4. Save inside `gspot/ios/`, so you get `gspot/ios/GSPOT/GSPOT.xcodeproj`. Uncheck "Create Git repository", since the repo already exists.
   5. Set the deployment target to iOS 26.
3. **Swift package:** File > Add Package Dependencies, then `https://github.com/supabase/supabase-swift`, product **Supabase**, added to the GSPOT target.
4. **Signing:**
   1. Target > Signing & Capabilities, select your Personal Team (a free Apple ID works for now).
   2. Plug in your iPhone and enable Developer Mode on it (Settings > Privacy & Security).
   3. Note: free-account installs expire after 7 days. Friends need TestFlight, which needs the paid account.
5. **Supabase project:**
   1. Create a project at supabase.com. Pick an EU region.
   2. Save the database password.
   3. Note the project URL and the anon/publishable key (Project Settings > API).
6. **Supabase CLI:**
   1. `brew install supabase/tap/supabase`
   2. `supabase login`
   3. In `gspot/`: `supabase init`, then `supabase link --project-ref <ref>`.
7. **Anthropic key:**
   1. Create an API key in the Anthropic Console.
   2. Run `supabase secrets set ANTHROPIC_API_KEY=<key> SCORING_MODEL=claude-sonnet-5-5`.
8. Open Claude Code in `gspot/` and give it the kickoff prompt from `docs/HOW_TO_RUN_PHASES.md`.

## Claude Code builds

1. **`.gitignore`**: Xcode user data, DerivedData, `.DS_Store`, `Secrets.xcconfig`, `supabase/.env*`, `supabase/.temp`.
2. **Config:**
   - `GSPOT/Config/Secrets.example.xcconfig` (committed) and `Secrets.xcconfig` (gitignored) with `SUPABASE_URL` and `SUPABASE_ANON_KEY`.
   - Wire them through Info.plist keys and read them in `Core/Config.swift`. If a value is missing, crash early with a clear message in DEBUG.
   - Note: in xcconfig, `//` starts a comment. Store the URL as `https:/$()/xxx.supabase.co`, or use separate host and scheme keys.
   - Tell Wouter exactly which project setting to change in Xcode to attach the xcconfig to the target, if it can't be done by editing files safely.
3. **Folder structure** exactly as in `CLAUDE.md`.
4. **`Core/SupabaseClient.swift`**: a single shared client.
5. **`AppEnvironment`**: service container injected via the environment, with protocol stubs and mock implementations for all services named in `CLAUDE.md`. Only the stubs for now; they get implemented in later phases.
6. **Full design system** from `docs/DESIGN.md`:
   - colors, typography, spacing, radii, motion and haptics helpers
   - every listed component, each with previews
   - `ScanPhotoOverlay` and `PintLoader` can be fully built now, previewed with a sample image and fake coordinates
7. **App shell:**
   - `TabView` with Map, Scan, Groups and Profile.
   - Scan opens a full-screen cover placeholder and returns to the previous tab when closed.
   - Dark mode forced.
   - Placeholder screens use `EmptyState`.
8. **DEBUG settings:** a screen reachable from the Profile tab containing:
   - the Component Gallery
   - a "Ping Supabase" button that performs a trivial request (e.g. `auth` session check or a `select` on a health RPC) and shows success or failure
9. **`supabase/`:** `config.toml` from `supabase init` (Wouter runs it), empty `migrations/` and `functions/` folders. No schema yet; that's phase 01.

## Acceptance (Wouter tests)

- [ ] `xcodebuild ... build` succeeds with no warnings from the new code.
- [ ] The app runs on the Simulator and on the iPhone, dark themed, with 4 tabs.
- [ ] Scan opens full screen and closes back to the previous tab.
- [ ] The Component Gallery shows every component, and the scan overlay and loader animate smoothly.
- [ ] Enabling Reduce Motion (Settings > Accessibility > Motion) replaces the bubbles and shimmer with fades.
- [ ] "Ping Supabase" shows success.
- [ ] `git status` shows no secrets.

## Out of scope

Auth, database schema, any real features.

## Report back

Use the standard report from `CLAUDE.md`, including exact Xcode GUI steps if any were needed.
