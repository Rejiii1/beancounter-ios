# Releasing to TestFlight

Everything that builds and signs runs on GitHub's macOS runners, so no Mac is required.

## One-time setup

1. **Bundle ID.** Register the explicit App ID `<prefix>.beancounter` at developer.apple.com →
   Identifiers, with **iCloud** (CloudKit) and **Push Notifications** enabled.
2. **iCloud container.** Identifiers → iCloud Containers → **+** → `iCloud.<prefix>.beancounter`,
   then assign it to the App ID's iCloud capability.
3. **App Store Connect app.** New App → iOS → name "BeanCounter" (or "BeanCounter: Coffee
   Savings"), bundle ID from step 1.
4. **API key.** App Store Connect → Users and Access → Integrations → Team Keys → **+**, access
   Admin. Download the `.p8` once and note the Key ID and Issuer ID. One key can serve several apps.
5. **CloudKit management token.** CloudKit Console → Settings → Tokens → **+** management token.
6. **GitHub settings** (Settings → Secrets and variables → Actions):

   | Kind | Name | Value |
   |---|---|---|
   | Variable | `BUNDLE_ID_PREFIX` | your prefix from step 1 |
   | Secret | `APPLE_TEAM_ID` | Team ID (Membership page) |
   | Secret | `ASC_KEY_ID` | Key ID |
   | Secret | `ASC_ISSUER_ID` | Issuer ID |
   | Secret | `ASC_KEY_P8_BASE64` | the `.p8`, base64-encoded |
   | Secret | `CLOUDKIT_MANAGEMENT_TOKEN` | token from step 5 |
   | Secret | `PERSONAL_TERMS` | private words for the CI privacy scan, comma separated |

   Then Settings → Environments → create `release` (optionally with yourself as required reviewer).

## CloudKit schema (before the first TestFlight build, and after any model change)

TestFlight and App Store builds always use CloudKit's **Production** environment, and a field
deployed to Production can never change type. The schema is written by hand in
`schema/cloudkit.ckdb` to match what `NSPersistentCloudKitContainer` writes (CI's `SchemaTests`
check it against the model), so nothing depends on a Development build uploading it.

1. Actions → **CloudKit schema** → Run workflow with **validate**, then with **import**.
2. Optional: run it with **export** and read the log to see what Development holds now.
3. [CloudKit Console](https://icloud.developer.apple.com) → the container → Schema →
   **Deploy Schema Changes** → check the list → Deploy.

## Every release

Actions → **TestFlight** → Run workflow (enter a version like `0.2.0`, or leave blank). The build
number is the workflow run number. The workflow revokes the development certificates that
automatic signing makes on each CI run, before archiving and again at the end, so they never
pile up against Apple's limit. Distribution certificates are left alone.
