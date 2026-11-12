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
3. Apple processes the build in 10–30 minutes and emails Wouter.
   With automatic distribution on, the "Friends" group gets the build without any further step.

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
- **External testers or a public link** (later): this needs Beta App Review, a privacy policy URL and a way for the reviewer to sign in. Email codes don't work for Apple's reviewers, so add Sign in with Apple first (phase 07, step 8).

## Before each upload

- No demo data on the live database. It was removed on 12 Nov 2026; `supabase/scripts/demo_data.ts remove` takes it out again if someone re-seeds it.
- The Release build must compile. Debug-only screens and tools sit inside `#if DEBUG`.
