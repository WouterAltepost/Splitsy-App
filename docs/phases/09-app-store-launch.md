# Phase 09: App Store launch

Added on 12 Nov 2026, **updated 16 Nov 2026** with the current state and Wouter's decisions. Goal: Splitsy 1.0.0 submitted for App Store review, in one session where possible.

## Update 16 Nov 2026: read this first

**State since the brief was written:**
- TestFlight is at **build 9** (0.1.0). Feedback rounds 4–6 and crew crowns are in. The next build is **1.0.0 (10)**.
- **Already built, reuse it, don't rebuild it:**
  - `user_reports` + `report_user` (spam, offensive, impersonation, something else; 20 a day). These are stored only; no admin view yet.
  - `user_blocks` + `block_user` / `unblock_user`: both follows end, the blocked person can't find or follow you, and **crews you share are unaffected**.
  - `bar_reports` and bar suggestions, checked by Claude under a $3/month cap. A founder decides with `supabase/scripts/bar_reports.ts`.
  - Following with requests and `can_view_profile(viewer, owner)` (section 4.7 of SPEC.md).
- **Still missing** (all of section 1–5 below, adjusted):
  1. Sign in with Apple, plus token revoke on account deletion.
  2. Reporting **content**, not just people: a split (with its photo), a profile photo, a crew (name and photo), a plan note. The reporter stops seeing it right away.
  3. **Blocks must hide content in shared crews too.** Apple expects a block to hide the abuser's content: their splits, plans and duels. Keep leaderboard rows but anonymise them ("Blocked player"). The blocker can still leave the crew.
  4. A word filter (Dutch and English) on usernames, display names, crew names, prize text and plan notes.
  5. Terms of use (EULA) accepted at sign-up ("By continuing you agree to the Terms and Privacy Policy" with links), and also for existing users once, on the next launch.
  6. **An in-app admin queue** for founders, for user reports and content reports: hide or remove the content, warn, or ban the account. Founders are marked with a new `profiles.is_admin`, set by hand for Wouter.
  7. **Email to Wouter for each new report**, through Gmail SMTP (decided). Wouter gives the credentials as Supabase secrets `REPORT_SMTP_USER`, `REPORT_SMTP_PASS` (a Gmail app password) and `REPORT_NOTIFY_EMAIL`. Use one small, well-known Deno SMTP module or `npm:nodemailer`. Wouter OK'd this dependency on 16 Nov 2026. Send from a trigger or a webhook into an edge function `notify-report`. Never block reporting on a failed email.
  8. A **global monthly scan cap of $50** (decided).
     - Count real cost from the API's `usage` (input and output tokens times the model's price; look the price up, never from memory) in a `paid_usage`-style table.
     - Claim before the call, the same pattern as `claim_google_call`.
     - At the cap: no API call, and the scan screen shows "Scoring is paused until <1st of next month>". The scan isn't charged against the user's attempts.
     - Put the constant in `supabase/functions/score-scan/config.ts`.
  9. Privacy policy, terms and support pages: public URLs, linked in the app (onboarding and Settings) and in App Store Connect.
  10. The App Store listing via the App Store Connect API, screenshots, review notes, version 1.0.0, upload and **submit**.
- **Points stay uncapped (Wouter, 16 Nov 2026):** every counted scan adds its score, knowingly risking guideline 1.4.3.
  - Mitigate in the copy and the review notes:
    - the 20-minute cooldown and 30 attempts per night
    - points measure how well you split, not how much you drink
    - no copy that urges more scans
  - Re-read every leaderboard and notification string with 1.4.3 in mind.
  - If Apple rejects for 1.4.3, the fallback is the best split per night (build 5 rule, migration `20261112190000`). Report the rejection to Wouter before switching.
- **Decisions (16 Nov 2026):**

  | Decision | Answer |
  |---|---|
  | Scan cap | **$50 a month** |
  | Countries | **Europe**: EU, UK, Ireland, Norway, Switzerland, Iceland |
  | Report alerts | **email via Gmail SMTP** plus the in-app admin queue |
  | Photo moderation | **reports only**, no AI check |
  | Reviewer scan | the photo library, available in every build |

- **Copy for screenshots:** use `MarketingMode` samples. Never "Loser buys the first round" in store material.
- Wouter's checklist for this phase is in the chat of 16 Nov 2026 and mirrored under "Wouter needs to do" below. Check at the start that each item is done, and ask only for what's missing.


## Done on 16 Nov 2026 (phase 09 session)

Built, tested and live: Sign in with Apple with token revoke, content reports with hide-for-reporter, blocks that reach into shared crews ("Blocked player"), the Dutch/English word filter, terms of use at sign-up and once for existing users, the founders' Reports queue (dismiss, remove, warn, ban) with notices, report emails (`notify-report`), the $50/month scan cap with "Scoring is paused", policy, terms and support pages at https://wouteraltepost.github.io/splitsy/ (public repo `WouterAltepost/splitsy`), and the listing through `ios/scripts/asc.ts`. Version 1.0.0 (10) was uploaded and set up for review. Details: SPEC 4.1, 4.7b, 5.5a; API section 3 "App Store launch" and 5d.

**Decisions made in the session (not in the brief):**
- The store name stays "Splitsy: All Round Stout App", as Wouter set it in App Store Connect (plain "Splitsy" is taken); subtitle "Splitsy Group" (Wouter changed it from "Split the G with your crew").
- A block hides splits both ways (also from the blocked person); the "Blocked player" leaderboard row only for the blocker, so the blocked person isn't told.
- A reported plan is hidden whole for the reporter; a reported crew only loses its photo for the reporter (they can leave the crew).
- Admin actions run in an edge function (`moderate`) with the service role, so photos are deleted and bans reach Auth.
- Age rating: alcohol references "frequent", user-generated content and social media "yes", override 18+. Contests, gambling: none.

**Known issue in 1.0.0 (10), fixed in code for build 11:** an existing user who gets the terms screen right after updating could keep the profile cached by the older build for that session (for a founder: no Reports section) until the app is reopened. The terms screen now reloads the profile after "I agree". Harmless for new accounts, so for App Review.

### Wouter: what's left to click (App Store Connect)

1. **App Privacy** (Apps → Splitsy → sidebar **App Privacy** → **Get Started**):
   - "Yes, we collect data from this app" → **Next**.
   - Tick: **Contact Info → Name, Email Address**; **Location → Precise Location**; **User Content → Photos or Videos, Other User Content**; **Identifiers → User ID** → **Save**.
   - For each of the six types: purpose **App Functionality** only; **linked to the user: Yes**; **used for tracking: No** → **Save**.
   - Top right **Publish** → **Publish**.
2. **EU trader status** (top of the page **Business** → **Agreements** tab → **Compliance** → next to **Digital Services Act** click **Complete Compliance Requirements** → **"This is not a trader account."** → **Done**). Splitsy is free without income, so non-trader is the honest answer; if unsure, Apple suggests a legal advisor.
3. **Submit.** Build 10 is attached and everything else is filled in; on 16 Nov 2026 App Store Connect refused the submission only with `APP_DATA_USAGES_REQUIRED` (App Privacy not published). After step 1: Apps → Splitsy → **1.0.0 Prepare for Submission** → **Add for Review** → **Submit for Review**, or run `deno run -A ios/scripts/asc.ts submit` (it reuses the open draft submission).
4. **Make yourself a founder** (Supabase dashboard → SQL Editor):
   `update public.profiles set is_admin = true where id = (select id from auth.users where email = 'wout.altepost@gmail.com');`
   (use the email you sign in to Splitsy with). Settings → Reports then appears in the app.
5. **Report emails:** Gmail refused `REPORT_SMTP_USER` / `REPORT_SMTP_PASS` ("Username and Password not accepted"). Make a new app password at https://myaccount.google.com/apppasswords (2-step verification must be on) and run in Terminal:
   `supabase secrets set --project-ref behrghxycoekezovzdjx REPORT_SMTP_USER=wout.altepost@gmail.com REPORT_SMTP_PASS=<16 letters, no spaces>`
   Reports work without it (the in-app queue), but the email is how you hear about them within 24 hours.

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
5b. **Report emails (16 Nov 2026):** a Gmail app password set as Supabase secrets with `supabase secrets set REPORT_SMTP_USER=… REPORT_SMTP_PASS=… REPORT_NOTIFY_EMAIL=…`, run by Wouter in Terminal, never pasted in chat.
5c. **Legal details for the policy:** the controller's name and contact email. Wouter as a private person is fine; no home address is needed in the policy.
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
