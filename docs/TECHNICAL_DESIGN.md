# Technical design

## Architecture

```text
SwiftUI Views
    └── Feature ViewModels (Observable)
          ├── MediaLibraryClient (PhotosPicker / file importer)
          ├── VideoMetadataService (AVFoundation)
          ├── CompressionService (AVAssetExportSession)
          ├── OutputRepository (temporary files, Photos save, Files export)
          └── EntitlementService (added only when monetization is validated)
```

Keep media processing behind protocols so export implementation and tests can be replaced independently. Keep UI state separate from AVFoundation objects. Use async/await wrappers where available and bridge progress/cancellation carefully.

## Platform baseline

- Swift + SwiftUI, native iOS.
- AVFoundation for asset inspection and export; PhotosUI for user-selected library media; UniformTypeIdentifiers and fileImporter for Files; ShareLink or UIActivityViewController wrapper for sharing.
- Choose the minimum iOS version after checking required APIs against the intended audience; do not hard-code a deployment target before the Xcode project is created.
- No server is required for the core product. A lightweight privacy-respecting analytics provider may be added after deciding what events are essential.

## Compression flow

1. User selects an asset through PhotosPicker or Files.
2. Inspect metadata and confirm the selected asset is locally available; if cloud-backed, request the original and display a waiting state.
3. Build a `CompressionJob` containing source URL, preset, output container, and destination policy.
4. Select a compatible export preset/file type based on the asset and device OS. Never assume every input can export to every container.
5. Estimate output size from duration, resolution, and a calibrated bitrate model; label it as an estimate.
6. Export to a unique temporary URL. Publish progress; support cancellation and clean up partial outputs.
7. Validate the completed file, compute actual size/savings, and generate a preview.
8. Let the user save to Photos, export to Files, share, or discard. Clean up temporary files on discard and through a bounded retention policy.

## Core models (proposed)

- `VideoAsset`: stable identifier, source URL or picker reference, duration, dimensions, file size, available tracks, source type.
- `CompressionPreset`: identifier, target dimensions/quality policy, audio policy, optional target-size hint.
- `CompressionJob`: job ID, input, preset, state, progress, output URL, failure reason.
- `CompressionResult`: output URL, actual bytes, source bytes, dimensions, duration, codec/container metadata.

## Error model

Represent recoverable errors explicitly: unavailable cloud original, unsupported media, insufficient disk space, export session unavailable, user cancellation, Photos save denied, and unexpected export failure. Show an actionable message and preserve the original. Never delete or overwrite source media.

## Privacy and security

- Process locally; do not upload user media. State this clearly in onboarding/settings and privacy policy.
- Prefer picker-mediated access over requesting broad library access. Request add-only Photos permission only when saving to Photos requires it.
- Do not log file names, paths, thumbnails, or media content. If analytics is added, send coarse operational events only.
- Store temporary exports in app-controlled temporary storage and remove them after sharing/saving or expiration.

## Performance and reliability

- Limit concurrent exports to one in MVP.
- Check available disk space before export; keep a safety margin.
- Avoid loading full-resolution frames into memory. Generate thumbnails through AVFoundation.
- Observe scene/background changes and export status; make UI state recoverable if the app is suspended.
- Test representative HEVC/H.264, HDR/SDR, portrait/landscape, high frame rate, long duration, cloud-backed assets, and low-storage cases before release.

## Monetization boundary

Keep the compressor usable without network access. When a paid tier is introduced, isolate entitlement checks from export code and ensure restore purchases works. StoreKit 2 is sufficient for a small product; use a subscription management service only if analytics/experimentation justify the cost.
