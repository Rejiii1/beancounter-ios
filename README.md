# BeanCounter (iOS)

Log the coffee you make at home, see what it would have cost at a café, and watch your machine
pay for itself. Native SwiftUI port of the self-hosted *BeanCounter* web app, with **no server**:
data lives on the phone (Core Data) and syncs through the user's own iCloud. A household shares
one log with CloudKit sharing (invites through Messages), with no server of ours in between.

## Status

Milestone 1 (first TestFlight build):

- [x] Quick log: machine, cups, drink, who made it, bag of beans
- [x] Detailed shot: method, tap timer with first-drip split, dose/yield/ratio, grind, temp,
      TDS and extraction yield, rating, flavors, keeper/dump, photo, dial-in tip
- [x] Savings: today / 7 days / month / year / all time, each machine's payback with a projected
      date, café comparisons, streaks, charts, who's brewing
- [x] Bean library: freshness window, grams left (derived from logged cups), restock, archive
- [x] History with edit and delete
- [x] Household sharing (CloudKit `CKShare`), read-write or read-only people
- [x] Backup export/import and a one-time import from the web version's JSON export
- [ ] TestFlight build

Widgets: Savings (small, medium), Machine payoff (small, Lock Screen circular and rectangular),
Today (Lock Screen inline and rectangular), fed by a JSON snapshot in the App Group.

Later: a Live Activity shot timer, Siri/Shortcuts, iPad kiosk, Pro unlock, insights.

## Layout

```
BeanCounter/
  App/        entry point, tabs, share acceptance
  Model/      Core Data entities, model built in code (CloudKit-compatible)
  Logic/      pure, tested: Stats, Shot, Cost, Inventory, Freshness, BackupFile, WebImport
  Store/      Persistence (private + shared iCloud stores, local fallback), HouseStore (all writes),
              Identity, ImageTools, SyncLog
  Views/      SwiftUI
BeanCounterTests/ XCTest, placeholder data only
schema/       cloudkit.ckdb, the CloudKit schema (imported with cktool)
Config/       Base.xcconfig (public placeholder bundle ID) + Local.xcconfig (gitignored)
scripts/      personal-data scan, hook installer, CI certificate cleanup, export options
```

## Build

There is no local Mac requirement: GitHub Actions is the compiler.

- `project.yml` is the source of truth ([XcodeGen](https://github.com/yonaskolb/XcodeGen)).
  The `.xcodeproj`, `Info.plist` and entitlements are generated and gitignored.
- CI (`.github/workflows/ci.yml`) runs the personal-data scan, then builds and tests on a
  simulator for every PR and push to `main`. A test checks `schema/cloudkit.ckdb` against the
  Core Data model.
- On a Mac: `brew install xcodegen && xcodegen generate && open BeanCounter.xcodeproj`.

The public repo uses the placeholder bundle ID prefix `com.example`. Put your own in
`Config/Local.xcconfig` (see `Config/Local.xcconfig.example`) for device builds; the release
workflow writes it from the `BUNDLE_ID_PREFIX` repository variable.

## Privacy rules for this repo

No personal data, ever: no emails, hostnames, IP addresses, file paths from personal machines or
servers, secrets, or real exports. Tests and samples use obviously fake placeholder data.

```bash
scripts/install-hooks.sh          # pre-push hook that runs the scan
scripts/scan-personal-data.sh     # run it by hand
```

List extra private words in `.personal-terms`, one per line; the file is gitignored. CI reads
the same list from the `PERSONAL_TERMS` repository secret.

## Releasing

See [docs/RELEASING.md](docs/RELEASING.md).
