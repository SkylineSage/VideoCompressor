# Product brief

## Working name

Video Compressor (name and App Store brand to validate).

## Problem

People record high-resolution videos that are too large to send, upload, or keep. Existing editors often bury compression behind editing workflows, require accounts, or make privacy and output quality hard to understand.

## Target users

1. iPhone users trying to send a clip through email or messaging.
2. Travelers and families managing large camera-roll videos.
3. Creators who need a smaller export for a specific platform or upload limit.

## Positioning

“Shrink a video to the size you need, privately on your iPhone, with quality and file-size tradeoffs made clear.”

## Differentiators to test

- Task-first presets: Smaller file, Email, Messaging, 720p, 1080p, and custom size/quality.
- Clear estimated size before processing and actual size saved after processing.
- Reliable background-safe progress, cancellation, and recovery from interruptions.
- Local processing by default, with explicit explanation that videos stay on device.
- Batch compression as a paid productivity feature after single-video flow is solid.

## MVP scope

### Must have

- Import from Photos and Files using system pickers.
- Read source duration, dimensions, codec, and file size.
- Select output resolution/quality preset; preserve orientation and audio by default.
- Compress using AVFoundation export APIs with progress and cancellation.
- Show before/after size, estimated savings, and output preview.
- Save to Photos or Files and invoke the system share sheet.
- Handle insufficient space, unsupported input, export failure, and permission denial.
- English UI, privacy policy, basic accessibility labels, and App Store-ready privacy disclosures.

### Later, based on evidence

- Batch queue and batch presets.
- “Fit under X MB” target-size mode.
- MOV/MP4 container selection where supported by the source and OS.
- GIF conversion, audio extraction, trimming, and social presets.
- Japanese localization and localized App Store metadata.
- Subscription or one-time Pro unlock.

### Explicitly out of MVP

- Full timeline video editor, filters, effects, cloud rendering, social network, user account, AI features.
- Promises to hit an exact output size: codec complexity and source content make size estimates approximate.

## Monetization hypothesis

Test a useful free tier with a small number of exports or a modest maximum source duration, then offer Pro for unlimited exports, batch processing, and custom target size. Validate willingness to pay before committing to a subscription. Candidate tests: annual subscription, monthly subscription, or lifetime purchase. Do not use a weekly subscription as the default.

## Success measures

- First successful export rate and median time to first export.
- Export completion/failure/cancellation rate by device and source format.
- Median compression ratio and user-rated quality.
- Share/save action after export.
- Paywall view-to-purchase and 30-day refund/cancellation signals once monetization is added.
- Crash-free sessions and support requests per 1,000 exports.

## Key product risks

- Compression quality and speed vary by device, codec, resolution, and thermal state.
- “Target file size” can only be an estimate unless multiple encoding passes are used; repeated passes cost time and battery.
- App Store search competition is established; keywords alone do not guarantee ranking or revenue. Validate organic acquisition with store experiments and a simple landing page.
- App Store media-library access should stay purpose-limited and use system pickers where possible.
