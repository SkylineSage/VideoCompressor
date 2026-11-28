# Video Compressor

A privacy-first iOS video compression and conversion utility for people who need to shrink large clips for sharing, messaging, email, or storage.

## Project status

v0.2 builds on the first vertical slice (import → inspect → preset → compress with progress/cancel → compare → save/share) and adds:

- **Target size**: fit a video under X MB (10/25/50/100 MB chips or custom). Uses an `AVAssetReader`/`AVAssetWriter` encoder with a planned bitrate and resolution, plus one corrective pass if the first result overshoots.
- **Trim** a single video before compressing.
- **Batch** compression of up to 10 videos, processed one at a time.
- **Pro (StoreKit 2)**: free tier is 3 single-video preset exports per day; Pro unlocks unlimited exports, batch, and target size. Local test products are in [Configuration/Products.storekit](Configuration/Products.storekit), wired to the scheme's Run action.
- **Localization**: English, Simplified Chinese, Japanese (String Catalogs in `VideoCompressor/Resources`).
- **Polish**: interruption detection with a clear message, background-time assertion, Dynamic Type–friendly layouts, and self-calibrating size estimates (menu → Estimate Accuracy Data).

v0.3 adds a **Settings** screen (privacy summary, Send Feedback email with device/app info, help, Restore/Manage subscription, version), Terms/Privacy links on the paywall, and a static support + privacy site in [site/](site) (English, Japanese, Chinese) deployed to GitHub Pages by [.github/workflows/pages.yml](.github/workflows/pages.yml). In the repo's Settings → Pages, set Source to **GitHub Actions**; the app links to `https://skylinesage.github.io/VideoCompressor/`.

Not yet done: real-device tuning of the size model and target-size quality thresholds, HDR verification on device, App Store assets, in-app feedback.

## Build

Requires Xcode 26+ and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

```sh
xcodegen generate
open VideoCompressor.xcodeproj
xcodebuild -scheme VideoCompressor -destination 'platform=iOS Simulator,name=iPhone 17' test
```

Set your team and bundle identifier in [project.yml](project.yml) before running on a device. To try the paywall, run from Xcode (the scheme loads the local StoreKit configuration); a plain install has no products to load.

## Product direction

- Native iOS app built with Swift and SwiftUI.
- Core media processing runs on device; no video upload or recurring backend cost for compression.
- Start with one clear job: make a video smaller and export/share the result.
- Target global users, with English first and Japanese next; localize store metadata separately from UI.

## Documents

- [Product brief](docs/PRODUCT_BRIEF.md)
- [Technical design](docs/TECHNICAL_DESIGN.md)
- [MVP plan](docs/MVP_PLAN.md)
- [Decisions](docs/DECISIONS.md)

## Suggested first implementation milestone

Build the local compression flow end to end: pick a video, choose a target preset, preview estimated output settings, compress with progress/cancel, compare before/after, save or share. Keep analytics and paywall out of the first vertical slice until the core quality and performance are proven.
