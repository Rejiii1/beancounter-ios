# BeanCounter (iOS) — Project Guide for Claude

Native SwiftUI iPhone app: log home coffee, track savings against café prices and each machine's
payback. Ported from a self-hosted web app, with **no server**: Core Data on device, mirrored to
iCloud by `NSPersistentCloudKitContainer` (private store for my household, shared store for
households shared with me). Read README.md first.

## Hard rule: no personal data in this repo

The repo is public. Never commit emails, hostnames, IPs, paths from personal machines/servers,
secrets, real exports or databases, or git history from other repos. Use placeholder data
(`Sample Beans`, `Sample Person A`, `com.example`). Run `scripts/scan-personal-data.sh` before
every push (the pre-push hook does it; CI does it too). Commit with a GitHub noreply email.

## Build

- No local Swift toolchain on the dev machine: **CI is the compiler.** Push and check
  `gh run list -w CI` / `gh run view <id> --log-failed`. Keep changes compiling.
- `project.yml` is the source of truth (XcodeGen). The `.xcodeproj`, `Info.plist` and
  entitlements are generated and gitignored. Info.plist keys and entitlements go in `project.yml`.
- Bundle ID is `$(BUNDLE_ID_PREFIX).beancounter`, iCloud container `iCloud.$(BUNDLE_ID_PREFIX).beancounter`.
- Swift 5 language mode, minimal concurrency checking. iOS 17+.

## CloudKit schema (read before touching the model)

- TestFlight and App Store builds **always** use CloudKit's Production environment.
- The schema is **not** created by the app. `schema/cloudkit.ckdb` is imported into Development
  with the CloudKit schema workflow (cktool) and then deployed to Production in the Console.
- A deployed Production field can never change type or be removed. Types must match what
  `NSPersistentCloudKitContainer` writes: String/UUID → STRING, Int/Bool → INT64, Double → DOUBLE,
  Date → TIMESTAMP, Binary → BYTES (+ `_ckAsset` ASSET when external storage is allowed), to-one
  relationship → STRING, plus `CD_entityName` STRING and `CD_moveReceipt` BYTES on every type, and
  the `cloudkit.share` record type. `SchemaTests` enforces this; update the .ckdb with any model change.

## Invariants

- **Models must stay CloudKit-compatible**: every attribute optional or defaulted, every
  relationship optional with an inverse, no unique constraints, no Deny delete rules. The model
  is built in code (`CoreDataModel.model`). Adding is fine; renaming or removing breaks sync.
- The household is the share root; everything hangs off it. All writes go through `HouseStore`,
  and new objects go into their household's store (objects can't span private and shared stores).
- Each brew freezes its per-cup cost and baseline at log time; history never shifts. Dumped shots
  (any outcome but keeper) count for nothing in stats.
- Grams left in a bag is derived (bag − dose × cups of its brews + manual adjustment), never
  decremented, so two people logging at once can't conflict.
- Pure rules live in `Logic/` and get tests. Everything from a file goes through
  `BackupFile.sanitized()` and photos through `ImageTools.encode` (re-encode, strip metadata).
- Widgets never touch Core Data. The app writes `WidgetSnapshot` to the App Group (`WidgetSync`,
  on every data change); the extension compiles only `Logic/WidgetSnapshot`, `Stats`, `Format` and
  `Views/Palette`. Keep those free of Core Data and app-only APIs.
- No third-party dependencies, no network calls besides CloudKit, no analytics. If that changes,
  update `PrivacyInfo.xcprivacy` and the App Privacy answers.
