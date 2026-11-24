# TestFlight

How a build gets from this repo to testers' phones. First done on 12 Nov 2026 (build 0.1.0 (1)).

## Accounts and IDs

- **Apple Developer Program:** Wouter, individual. Team ID `9752MHU3V4`. Apple kept the ID when the free team became paid.
- **App Store Connect app:** "Splitsy", bundle ID `com.altepost.GSPOT` (Release), SKU `splitsy-ios`.
- **Debug builds** keep `com.altepost.GSPOT.dev`, so a cable install never clashes with the TestFlight app.
- **Xcode** must be signed in with Wouter's Apple ID (Settings → Apple Accounts). The terminal commands below use that sign-in.
- **Encryption:** `ITSAppUsesNonExemptEncryption = NO` is set in the build settings (HTTPS only), so App Store Connect doesn't ask about export compliance.

## Upload a new build

1. Raise the build number. Every upload needs a new `CURRENT_PROJECT_VERSION` in `project.pbxproj` (app target, Debug and Release).
   Raise `MARKETING_VERSION` (0.1.0) only for a new version.
2. Archive and upload, from the repo root:

   ```
   xcodebuild -project ios/GSPOT/GSPOT.xcodeproj -scheme GSPOT -configuration Release \
     -destination 'generic/platform=iOS' -archivePath build/GSPOT.xcarchive -allowProvisioningUpdates archive
   xcodebuild -exportArchive -archivePath build/GSPOT.xcarchive \
     -exportOptionsPlist ios/GSPOT/ExportOptions.plist -exportPath build/export -allowProvisioningUpdates
   ```

   The second command ends with "Upload succeeded".
   If it fails with "Failed to Use Accounts" (Xcode's Apple ID sign-in expired), add the App Store Connect API key to
   the export command: `-authenticationKeyPath ~/.appstoreconnect/private_keys/AuthKey_BCFK7L5766.p8
   -authenticationKeyID BCFK7L5766 -authenticationKeyIssuerID <issuer from ios/scripts/asc_client.ts>` (23 Nov 2026).
   Status -19235 ("did not receive a response") is Apple's side: just run the export again.
3. Apple processes the build in 10–30 minutes and emails Wouter.
   With automatic distribution on, the "Friends" group gets the build without any further step.

## App Store (phase 09)

- **Version 1.0.0, build 10** was uploaded on 16 Nov 2026 and submitted for review. The next build number is **11**; raise `MARKETING_VERSION` for the next store version (1.0.1 or 1.1.0).
- **Version 1.1.0, build 11** (phase 11) was uploaded on 20 Nov 2026, submitted for review the same day and released
  automatically on approval (live 21 Nov 2026). The next build number is **12**.
- **Version 1.2.0, build 12** (feedback round 7) was uploaded on 23 Nov 2026 and submitted for review on 24 Nov 2026
  (`asc.ts version`, `metadata`, `build 12`, `submit`), released automatically on approval. The 1.1.0 screenshots
  carried over. The next build number is **13**.
- **Forced updates** (from 1.2.0): once a new version is live and everyone should be on it, a founder raises the minimum
  on the portal's Numbers page → App updates → Change minimum. Older builds (1.2.0 and later) then show "Time to update"
  with no way past it. The portal refuses a minimum above the App Store's live version; 1.0.0 switches it off.
  1.0.0 and 1.1.0 don't have that screen: past the minimum, `score-scan` refuses to score for them with "This version of
  Splitsy is no longer supported. Update it in the App Store…" (rest of the app keeps working).
- `asc.ts version` creates the next store version (set `VERSION` and `WHATS_NEW` first), then `metadata`, `screenshots`
  if they changed, `build <n>` and `submit`.
- The listing is set from code with the App Store Connect API: `ios/scripts/asc.ts` (`metadata`, `pricing`, `screenshots`, `build <n>`, `submit`; `asc_inspect.ts` prints the current state). The API key is `~/.appstoreconnect/private_keys/AuthKey_BCFK7L5766.p8` (Admin, issuer `7bcd4bd0-…`), never in the repo.
- Store name: "Splitsy: All Round Stout App" (set by Wouter; plain "Splitsy" isn't free), subtitle "Splitsy Group" (Wouter, 16 Nov 2026), primary language English (UK), Food & Drink + Social Networking, free, 31 countries in Europe (EU, UK, Norway, Switzerland, Iceland), age rating 18+.
- **Screenshots** (6.9", 1320×2868): six slides in the Instagram look, built in `marketing/appstore/` (see its README: HTML slides rendered with headless Chrome; scan screens with the brand print replaced by a plain G). Upload with `deno run -A ios/scripts/asc.ts screenshots` from `build/appstore/screenshots/`.
- App Privacy and the EU trader status can't be set through the API; the answers are in `docs/phases/09-app-store-launch.md`.

## When the upload fails

- **`errSecInternalComponent` while signing:** the Mac's keychain is locked, for example after sleep. Wouter runs
  `security unlock-keychain ~/Library/Keychains/login.keychain-db` in Terminal. If a "codesign wants to access key" popup appears, he clicks **Always Allow**.
- **"App Store Connect access … is required":** Xcode's sign-in expired. Sign in again under Xcode → Settings → Apple Accounts.
- **`FORBIDDEN_ERROR.ROLE_NOT_VALID`:** Xcode used an Apple ID without upload rights, such as a tester with the Marketing role. On 12 Nov 2026 the cause was Rens's Apple ID, still in Xcode from the free-signing days. Keep only wout.altepost@icloud.com in Xcode's Apple Accounts.

## Testers

- **Internal testers** (now):
  - Up to 100, no Apple review, builds arrive within minutes.
  - Each tester is a user on the App Store Connect team: Users and Access → +, role **Marketing**, apps limited to Splitsy.
  - They're in the TestFlight group "Friends", with automatic distribution on.
  - They install the TestFlight app and accept the email invite on their iPhone.
- **Builds expire after 90 days.** Upload a new one before then.
- **Testers need iOS 26.**
- **External testers or a public link** (later): this needs Beta App Review. Since phase 09 there is a privacy policy URL and Sign in with Apple for the reviewer.

## Before each upload

- No demo data on the live database. It was removed on 12 Nov 2026; `supabase/scripts/demo_data.ts remove` takes it out again if someone re-seeds it.
- The Release build must compile. Debug-only screens and tools sit inside `#if DEBUG`.
