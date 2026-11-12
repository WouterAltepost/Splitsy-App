# Phase 09: App Store launch

Added on 12 Nov 2026. Goal: Splitsy 1.0 submitted for App Store review, in one session where possible.

## Where things stand

- **TestFlight works.**
  - Build 0.1.0 (1) was uploaded on 12 Nov 2026 with the paid team `9752MHU3V4`.
  - The App Store Connect app is "Splitsy", bundle ID `com.altepost.GSPOT`.
  - [docs/TESTFLIGHT.md](../TESTFLIGHT.md) has the archive and upload commands; `ios/GSPOT/ExportOptions.plist` is committed.
- **Demo data is removed from live.** Only the real accounts remain.
- **Phase 08 is live:** bars appear by map cell, **Europe only**.
- **Account deletion exists** (`delete-account` function). The age gate (18+) is in onboarding. `PrivacyInfo.xcprivacy` exists. `ITSAppUsesNonExemptEncryption = NO`.
- **No GitHub remote** for this repo. `gh` is logged in as WouterAltepost.
- **Wouter's instructions for this phase:**
  - "Do everything on our end yourself, in one go."
  - No separate testing round.
  - Wouter takes care of Supabase and other costs.
- Normal `CLAUDE.md` rules still apply: build cleanly, commit, report. Wouter has OK'd this phase, so remote pushes and deploys are allowed without asking again. **New paid spend still needs a stated total and a yes.**

- **Email login needs custom SMTP (found 12 Nov 2026 on TestFlight).**
  - Without it, Supabase's built-in mailer sends about 2 emails an hour, only to organisation members, and the template doesn't contain the 6-digit code.
  - Wouter was asked to set up Gmail SMTP and the code templates (see the 12 Nov chat).
  - Check that it works (Auth → SMTP set, "Magic Link" and "Confirm signup" templates contain `{{ .Token }}`, email rate limit raised) before submitting.
  - Before launch, consider a sender on a Splitsy domain.

## What Apple will check, and what to build

### 1. A way for the reviewer to sign in: Sign in with Apple
Reviewers can't receive our email codes, so without another login the review fails.
- **Login:**
  - Use the native `AuthenticationServices` button.
  - Sign in through supabase-swift `signInWithIdToken(provider: .apple, idToken:, nonce:)` with a hashed nonce.
  - Add the Sign in with Apple entitlement.
- **Onboarding:**
  - New Apple users go through the same age gate and username steps as email users.
  - Apple may hand out a private relay email; that's fine.
- **Account deletion must revoke the Apple token** (guideline 5.1.1(v)):
  - At sign-in, send Apple's `authorizationCode` to a small edge function.
  - The function exchanges the code for a refresh token. It signs a client-secret JWT with the Sign in with Apple key (secrets below).
  - It stores the token server-side only: a table without client access, or encrypted.
  - `delete-account` calls `https://appleid.apple.com/auth/revoke` before deleting the user.
- Keep the email code login. Sign in with Apple is added alongside it.
- The DEBUG password sign-in stays DEBUG-only.

### 2. Report, block and filter (guideline 1.2, user-generated content)
Users post usernames, profile photos, crew names, crew photos, splits with photos, and plan notes.
- **Report:**
  - Anyone can report a user, a crew, a split, or a photo, with a short reason.
  - The reporter stops seeing that item right away.
  - Reports land in a `reports` table that only the service role and admins can read.
- **Block:**
  - Blocking a user hides their content from the blocker: leaderboards, recent splits, duels, plans and profiles.
  - It also stops them from challenging the blocker to a duel.
  - Decide what a block means for a shared crew. A suggestion: the blocker can leave or remove; content in shared views is hidden or anonymised.
  - Blocks can be undone in settings.
- **Moderation for Wouter:**
  - A minimal in-app admin queue for accounts flagged as admin (for example a `profiles.is_admin` column set by hand), so Wouter can review reports and remove content or ban a user.
  - Apple expects action within 24 hours. Pick the cheapest way to notify Wouter of new reports; there is no email provider yet, so propose one, or use a badge in the admin queue.
- **Filter:**
  - A server-side check on usernames, crew names and plan notes against a word list (Dutch and English), with a friendly error.
  - Photos: a report is enough at minimum. If cheap, check new profile and crew photos with a small model under a hard monthly cap; propose it with the cost.
- **Terms:** the terms of use (EULA) must say objectionable content and abusive users aren't tolerated. Users accept them at onboarding with a checkbox or a "By continuing…" line linking to the terms.

### 3. A monthly cap on scan costs
Every scan calls the Anthropic API, and the limits today are only per user.
- Add a global monthly counter and cap in `supabase/functions/score-scan/config.ts`, the same pattern as `claim_google_call`.
- When the cap is reached, the scan screen shows a calm "Scoring is paused until <date>" state, and no API call is made.
- Measure the real cost per scan from recent usage, then **ask Wouter for the cap amount** with a suggestion.

### 4. Privacy policy, terms and support pages
- **Write** a privacy policy (GDPR: controller, purposes, legal bases, retention, rights, deletion, processors) and terms of use.
  - Processors: Supabase, Anthropic, Google Places, Apple Maps and Look Around, OpenStreetMap.
  - The terms include the 18+ rule and the content rules above.
- **Write** a support page with a contact email.
- **Host them** at a stable public URL. Suggestion: a separate small **public** GitHub repo (for example `splitsy-site`) with GitHub Pages, via `gh`. Keep the app repo private and untouched.
- **Link them** from onboarding and from the profile or settings screen.

### 5. App Store listing, built in code where possible
- **App icon:** Wouter's artwork (12 Nov 2026), already in the build (`AppIcon`, source `ios/GSPOT/Tools/AppIconSource.png`). Use it on the policy, terms and support pages too (`AppMark.png` as favicon and header).
- **Text:** name "Splitsy" plus a subtitle, promotional text, description, keywords, category Food & Drink (secondary: Social Networking), and copyright line.
- **Screenshots:** iPhone 6.9" (1320×2868), 3 to 6 of them, made in the Simulator with mock data through `-GSPOTScreen` DEBUG screens (there's no demo data on live anymore). Map, scan result, crew leaderboard, profile charts and bar sheet are good candidates. Add a short caption on each only if it stays clean.
- **Age rating:** answer the questionnaire honestly. Alcohol references make it **18+**. No gambling or contests run by the app.
- **Content rights:** the app shows third-party content (Google Places photos, OSM data, Apple Look Around) with attribution.
- **Price:** free. **Availability:** see the open decisions below.
- **Review notes, drafted** for App Review:
  - Explain that the app scores how well a pint is split by photo.
  - Explain 18+, scoring by quality not quantity, and that crew prizes are private agreements between friends, not run or paid out by the app (guideline 5.3).
  - Bar data is for Europe only; a reviewer elsewhere can pan to Amsterdam.
  - How to try a scan without a real pint (see the open decisions).
  - Sign in with Apple works for the reviewer.
- **Upload:** use the **App Store Connect API** (key from Wouter, see below) for metadata, screenshots, age rating, review details, build selection and submission, with a small Deno script in `supabase/scripts/` or `ios/scripts/`. Never commit the key.
  - Whatever the API can't set (likely the **App Privacy** answers and the **EU trader status**), write as exact click-by-click answers for Wouter.
- **Version:** 1.0.0, a new build number, archive and upload as in TESTFLIGHT.md, then submit.

### 6. Copy and brand check before submitting
- No "Guinness", harp or G logo anywhere: UI, screenshots, keywords, description or review notes. Apple also rejects other brands' names in keywords.
- Nothing encourages drinking more, faster or more often (guideline 1.4.3). Re-read onboarding, notifications, badges, crew rounds (for example "min nights") and empty states with that in mind.
- The "prize" wording in crew rounds reads as a private agreement between friends.

## Open decisions: ask Wouter at the start, with a recommendation each

1. **Scan cost cap per month:** the amount, from the measured cost per scan.
2. **Countries:**
   - Recommendation: the EU, UK, Ireland, Norway and Switzerland, matching the Europe-only bar data and an 18+ drinking age.
   - Leave the US out (drinking age 21, and no bars there anyway).
3. **How the reviewer tries a scan without a pint:** decided 12 Nov 2026: the photo library is available in every build (Wouter), so the reviewer can pick any pint photo; mention this in the review notes. The options below are kept for context only.
   - (a) Allow picking from the photo library in Release too. Scans from the library would then never count for competitions; this changes the DEBUG-only rule in `CLAUDE.md`.
   - (b) Attach a sample pint photo in the review notes for the reviewer to photograph on another screen. Check first that scoring accepts a photo of a screen.
   - (c) Rely on the review notes alone.
4. **Report notifications** (section 2): how Wouter hears about new reports.
5. **Photo moderation:** a word list and reports only, or also an AI check on photos (cost).

## Wouter needs to do (collect this at the start, so the rest runs in one go)

1. **Turn on Sign in with Apple for the app ID:**
   - Open https://developer.apple.com/account/resources/identifiers/list → `com.altepost.GSPOT`.
   - Tick **Sign in with Apple**, then click **Save** and **Confirm**.
   - Do the same for `com.altepost.GSPOT.dev`, if it can be edited.
2. **Create the Sign in with Apple key:**
   - Under **Keys**, click **+**, name it `Splitsy Sign in with Apple` and tick **Sign in with Apple**.
   - Click **Configure**, choose the primary App ID `com.altepost.GSPOT`, then **Save** → **Continue** → **Register**.
   - **Download** the `.p8` file (this is possible only once) and note the **Key ID**.
3. **Create the App Store Connect API key:**
   - Go to https://appstoreconnect.apple.com/access/integrations/api → **Team Keys** and click **+** (the first time, Apple asks to request access).
   - Name it `Splitsy CLI` with access **Admin**.
   - **Download** the `.p8` file (possible only once). Note the **Key ID** and the **Issuer ID**, shown above the list.
   - Save the file as `~/.appstoreconnect/private_keys/AuthKey_<KeyID>.p8`.
4. **Enable Apple in Supabase:**
   - In the dashboard → Authentication → Sign In / Providers → **Apple**, turn it on.
   - **Client IDs:** `com.altepost.GSPOT,com.altepost.GSPOT.dev`. Leave the secret empty, because the app uses native sign-in only.
   - Click **Save**.
5. **Provide:** a support or contact email for the policy and the store, and a phone number and email for App Review's contact details (these aren't public).
6. **In App Store Connect, the steps the API can't do**, with exact answers from the session:
   - App Privacy.
   - EU trader status. As a free app without income, Wouter can declare himself a non-trader, so his address isn't shown publicly.
   - Anything else the session reports.
7. **Put the key files where the session expects them.** They're secrets: never paste them into chat and never put them in the repo. The session sets the Sign in with Apple key as a Supabase secret with `supabase secrets set` and reads the file path.

## Done when

- A 1.0.0 build with Sign in with Apple, report, block and filter, the admin queue, the monthly scan cap and the legal links is uploaded and **submitted for review**.
- Policy, terms and support pages are live at public URLs, entered in App Store Connect.
- `docs/SPEC.md`, `docs/API.md`, `docs/TESTFLIGHT.md` and this file are updated. `CLAUDE.md` is updated if a rule changed, such as the library picker.
- pgTAP tests cover reports, blocks, the word filter and the scan cap. Everything builds without warnings and is committed.
- The phase report lists exactly what Wouter still has to click, if anything.
