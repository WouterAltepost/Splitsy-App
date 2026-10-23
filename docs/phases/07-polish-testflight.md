# Phase 07: Polish, account deletion and TestFlight readiness

## Goal

The MVP feels finished and is ready for friends on TestFlight.

## Read first

All docs. This phase is a pass over the whole app.

## Build

1. **Profile stats** via `profile_stats`:
   - personal best
   - perfect splits
   - average of the last 10 scans
   - splits scored
   - an edit profile screen
2. **`delete-account` edge function**, plus a Settings flow with a typed confirmation ("DELETE"). After deletion: sign out and return to onboarding.
3. **About / "Enjoy responsibly" screen.** Also add a "One scan per pint" house rule to the end of onboarding.
4. **Polish pass on every screen:**
   - loading skeletons instead of spinners where content has a known shape
   - empty and error states reviewed
   - all animations checked against DESIGN.md
   - Reduce Motion respected everywhere
   - Dynamic Type up to the largest accessibility size without broken layouts (scroll where needed)
   - VoiceOver labels on icons, scores ("Score 87, So close") and the map pins
   - haptics consistent
5. **Performance:**
   - signed-URL and image caching
   - no main-thread image work
   - map annotation updates don't stutter
   - the realtime subscriptions are cleaned up
   - **to do: pin clustering on the map.** Since the phase 03b import (~56 bars in Amsterdam), pins overlap around Dam and Rembrandtplein. Group nearby pins into a count bubble when zoomed out; tapping it zooms in. SPEC 4.2 says clustering isn't required for the MVP, so update that line when this is built.
6. **App icon** placeholder per DESIGN.md, generated as an image asset (a simple vector-based design is fine). Launch screen with the background color.
7. **Release-build hygiene:**
   - all DEBUG-only features are behind `#if DEBUG`
   - no library picker in release builds
   - `Secrets.xcconfig` is used for Release too
8. **When Wouter has the paid Apple Developer account** (ask first; skip this if not yet):
   - Sign in with Apple via Supabase (capability, Supabase Apple provider config, the button in onboarding, linking to the existing profile flow)
   - Write `docs/TESTFLIGHT.md` with the exact steps:
     - bundle ID in App Store Connect
     - archive in Xcode
     - upload
     - export compliance answer
     - internal and external testers
     - the beta review note explaining the 18+ app and quality-based scoring

## Acceptance (Wouter tests)

- [ ] A full run-through on a fresh install: onboarding, add bar, scan, create crew, competition, event. No dead ends, no placeholder text left.
- [ ] Largest Dynamic Type setting: every screen is usable.
- [ ] VoiceOver: you can scan and read the result.
- [ ] Deleting the account removes the data (check in the Supabase dashboard) and returns to onboarding.
- [ ] A release build (Product > Archive, or a Release configuration run) has no debug UI.
- [ ] With the paid account: a TestFlight build installs on a friend's phone.

## After this phase

Evaluate the open questions in `docs/SPEC.md` section 10 with real usage, then plan v1.1 (push notifications, scoring tweaks, "call BS", and anything else on the "and more" list).
