# Phase 02: Auth and onboarding

## Goal

A new user can go from first launch to a logged-in app with a profile. A returning user lands straight in the app.

## Read first

- `docs/SPEC.md` section 4.1 (onboarding), plus section 4.4 (the invite-code step and `gspot://join/<code>` handling).
- `docs/DESIGN.md` for styling and motion.
- `docs/API.md`.

## Build

1. **`AuthService`** (live implementation):
   - send email OTP
   - verify OTP
   - current session
   - session changes stream
   - sign out
2. **`ProfileService`:**
   - check username availability
   - create profile, writing `age_confirmed_at` (never the date of birth)
   - fetch own profile
   - update profile
3. **Root routing** on auth state:
   - no session: onboarding
   - session but no profile: profile setup
   - session and profile: main tabs
   - A short branded launch screen while restoring the session (no flicker of the wrong screen).
4. **Onboarding screens** exactly as SPEC section 4.1:
   1. Welcome pages (animated, swipeable)
   2. Age gate, blocking under-18 users
   3. Email
   4. 6-digit code entry with paste support (`.oneTimeCode` content type) and auto-advance
   5. Profile setup (username live check with debounce, display name, avatar color picker)
   6. Location primer, then the When In Use permission request
   7. Invite-code step (can be skipped; actual joining works once phase 05 exists, so for now store the code and show "Groups coming soon" if `GroupService` is still a stub)
5. **Validation and error states** for every field: invalid email, wrong or expired code with a resend after 30 s, username taken.
6. **Info.plist strings:** `NSLocationWhenInUseUsageDescription`, written in a friendly tone. Add `NSCameraUsageDescription` now too.
7. **Custom URL scheme `gspot`** registered, with `onOpenURL` captured into app state. The actual join is handled in phase 05.
8. **Profile tab:** show the real profile header and a Sign out button. Stats come later.

## Acceptance (Wouter tests on iPhone)

- [ ] Fresh install: welcome, age gate (picking an under-18 date blocks you), email, the code arrives by email, entering it works, then profile setup, location prompt, invite step, main app.
- [ ] Kill and reopen the app: you land directly in the app.
- [ ] Sign out returns you to onboarding.
- [ ] A taken username shows an inline error.
- [ ] Note: Supabase's built-in email sending has low rate limits, fine for a few testers. Claude Code mentions how to plug in custom SMTP later.

## Out of scope

Sign in with Apple (phase 07, once the paid developer account exists). Push notifications.
