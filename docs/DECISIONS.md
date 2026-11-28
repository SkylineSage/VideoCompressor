# Decision log

## 2026-11-26 — Start with local-first iOS compression

**Decision:** Build the core as a native SwiftUI iOS app, using AVFoundation for on-device export.

**Reason:** This matches the original low-budget, solo-developer constraint, avoids per-video server costs, and gives a clear privacy story.

**Consequences:** Device/codec compatibility, export time, storage, and thermal behavior become core quality risks and must be tested early.

## 2026-11-26 — Narrow the first release

**Decision:** MVP focuses on compressing one selected video, clear presets, progress/cancel, and saving/sharing.

**Reason:** The keyword research favored specific utility intent and highlighted opportunities in email-size presets and batch handling. Single-video quality must be proven before building a broad toolbox.

**Consequences:** Batch, format conversion, GIF, audio extraction, and trim are later experiments.

## 2026-11-26 — iOS 18 minimum, system export presets, no HDR promise

**Decision:** Deployment target iOS 18.0. Use the async `AVAssetExportSession.export(to:as:)` and `states(updateInterval:)` APIs with four presets (Email 640×480, Messaging 960×540, 720p, 1080p HEVC). Single export at a time; the Xcode project is generated from `project.yml` with XcodeGen.

**Reason:** The async APIs give native cancellation and progress without deprecated callbacks. System presets keep encoder choice with the OS. HDR handling is unverified, so the UI only warns that HDR may be converted to SDR.

**Consequences:** Size estimates use an uncalibrated bits-per-pixel model (`SizeEstimator`) and must be tuned against real-device exports. Cancellation relies on task cancellation; do not call `cancelExport()` from a cancellation handler (it can trap if the export has not started).

## 2026-11-26 — v0.2: target size, batch, trim, Pro

**Decision:** Target-size mode re-encodes with `AVAssetReader`/`AVAssetWriter` using a planned bitrate (`TargetSizePlanner`: 93% budget, resolution ladder chosen by bits-per-pixel, 30 fps cap, HEVC when the source is HEVC or HDR, otherwise H.264). If the first pass overshoots, one corrective pass runs; if it still exceeds the target by more than 3% the export fails with a clear message. Presets keep using `AVAssetExportSession`. Free tier = 3 single-video preset exports per day; Pro (yearly, monthly, lifetime — placeholder prices $14.99 / $2.99 / $29.99) unlocks unlimited exports, batch (max 10, sequential), and target size. Entitlement checks live only in the view model, never in export code.

**Reason:** System presets can't hit a byte budget; "fit under X MB" is the strongest upgrade hook in the brief. Gating exports, batch, and custom size matches the planned monetization experiment.

**Consequences:** Target-size thresholds (`minimumBitsPerPixel`) and HDR (HEVC Main10 passthrough) are only verified on SDR clips in the simulator; tune on real devices. Prices, limits, and product IDs are hypotheses to test. `SizeEstimator` now self-calibrates per preset from recent real exports (median ratio, ≥2 samples) and stores only coarse numbers locally.

## 2026-11-28 — v0.3: feedback, legal links, static site

**Decision:** Feedback is a prefilled `mailto:` (device model, iOS/app version, optional last 10 estimate samples) rather than an in-app form or backend. Terms of Use link to Apple's standard EULA. Support and privacy pages live in `site/` and are published by a GitHub Actions Pages workflow, so planning docs in `docs/` are not published.

**Reason:** No server, no extra data collection, and the pages satisfy App Store Connect's required privacy-policy and support URLs.

**Consequences:** Devices without a configured mail app get a copy-address fallback. The privacy policy must be updated if analytics or any network use is added.

## 2026-11-26 — Treat business metrics as hypotheses

**Decision:** The cited keyword volumes, competitor estimates, and $10k MRR target are planning inputs, not guarantees.

**Reason:** The referenced research explicitly labels third-party search/revenue numbers as estimates; App Store search volume is not publicly exposed as exact counts.

**Consequences:** Validate demand and willingness to pay before investing in subscriptions or broad feature expansion.
