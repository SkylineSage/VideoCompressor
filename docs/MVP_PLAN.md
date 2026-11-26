# MVP implementation plan

## Vertical slice 0: validate the hard part

Create a minimal SwiftUI app and prove a single local export on real devices. Compare AVFoundation presets on representative clips for file size, visual quality, export time, memory, and HDR behavior. Decide the supported input/output matrix before polishing UI.

## Milestones

### 1. App shell and import

- Create Xcode project and bundle identifiers.
- Add home screen, PhotosPicker and Files importer.
- Add metadata inspection and source preview.
- Define domain models and service protocols.

### 2. Compression engine

- Add presets and export compatibility selection.
- Add size estimate with confidence/approximation wording.
- Implement progress, cancel, cleanup, error mapping, and result validation.
- Verify output playback and preserve source media.

### 3. Result and handoff

- Show source/output comparison and saved space.
- Save to Photos with least-privilege access.
- Export to Files and share via system sheet.
- Add cleanup behavior for temporary files.

### 4. Quality and launch readiness

- Accessibility and Dynamic Type pass.
- English copy and Japanese localization plan.
- Privacy policy, support page, App Store screenshots, and store metadata.
- TestFlight feedback from users with varied devices and video sources.

### 5. Monetization experiment

Only after core completion and quality are acceptable: instrument funnel events, test free limits and Pro packaging, and compare subscription with lifetime purchase. Gate batch/custom size features behind the experiment.

## Definition of done for MVP

- A new user can complete import → preset → export → save/share without explanation.
- Cancellation and every expected failure leave the source untouched and no corrupt partial output.
- Output opens in Photos/Files and has correct orientation and audio behavior.
- The app explains that size estimates vary and that processing is local.
- No unexpected network traffic or media content analytics.
- TestFlight users can send actionable feedback from inside the app.

## Open questions to settle during implementation

1. Minimum supported iOS version and device range.
2. Which export presets preserve HDR acceptably; whether HDR is preserved or converted in v1.
3. Whether “fit under X MB” is an MVP requirement or a later feature.
4. Free export limit and Pro price after conversion/retention evidence.
5. Brand/name availability and localized keyword strategy for US and Japan.
