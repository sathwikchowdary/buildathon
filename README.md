# PhotoPulse

**PhotoPulse** is a privacy-first iPhone app that tracks how you actually *use* your photos and helps you safely delete the ones you don't — freeing up storage without the fear of losing a profile picture, a favorite, or that photo you share every month.

Everything runs on-device. No backend, no analytics, no upload. Your photos never leave your phone.

- **Platform:** iOS 17.0+, Swift 5.9+, SwiftUI
- **Frameworks:** PhotoKit, SwiftData, Swift Charts, UserNotifications
- **Targets:** `PhotoPulse` (app) + `ShareExtension` (share-sheet tracker), sharing one SwiftData database through an App Group

---

## Project structure

```
PhotoPulse.xcodeproj          Xcode 16 project (two targets, folder-synchronized groups)
├── PhotoPulse/               App target
│   ├── PhotoPulseApp.swift   Entry point: builds the shared ModelContainer + LibraryModel
│   ├── Services/             PhotoKit wrapper, scoring engine, LibraryModel, notifications
│   ├── Views/                Onboarding, Dashboard, Grid, Detail, Swipe Review, Report, Settings
│   └── Utilities/            Haptics, byte formatting
├── Shared/                   Compiled into BOTH targets
│   ├── AppConfig.swift       App Group ID, protected album names, tuning constants
│   ├── Models/               SwiftData models: UsageEvent, ProtectedAssetRecord,
│   │                         AssetScoreRecord (score cache), AssetHashRecord (hash index)
│   ├── Persistence/          SharedStore (App-Group ModelContainer), UsageEventLogger
│   └── Utilities/            PerceptualHash (dHash)
├── ShareExtension/           Share extension: ShareViewController + AssetMatcher
└── Config/                   Info.plists + entitlements for both targets
```

## Getting started

1. Open `PhotoPulse.xcodeproj` in **Xcode 16 or newer** (the project uses folder-synchronized groups).
2. Select the **PhotoPulse** target → Signing & Capabilities → set your **Team**.
   Do the same for the **ShareExtension** target.
3. If you change the bundle identifiers (default `com.photopulse.app` / `com.photopulse.app.ShareExtension`), also change the App Group in **three** places so they stay in sync:
   - `Config/PhotoPulse.entitlements`
   - `Config/ShareExtension.entitlements`
   - `AppConfig.appGroupID` in `Shared/AppConfig.swift`
4. Build & run on a device or simulator with photos in the library.

> The share extension and the app communicate only through the App-Group SwiftData store — if the App Group isn't configured for your team, the extension silently degrades (it still shows its UI, it just can't persist events).

## How usage tracking works

iOS does not expose how photos are used in *other* apps, so PhotoPulse observes the touchpoints it can:

| Signal | How it's captured |
|---|---|
| **View** | Opening a photo full-screen inside PhotoPulse logs a `view` event |
| **Share** | Sharing from the in-app share button, or through the **PhotoPulse share extension** from *any* app's share sheet |
| **Export** | "Save a Copy" / "Copy" actions inside the app |

Events are stored on-device in SwiftData as `(assetLocalIdentifier, eventType, timestamp, destination)`. A view alone never counts as being "in use" — see [How buckets and scoring work](#how-buckets-and-scoring-work) below.

**Where a photo was used.** When you share from the in-app share sheet, `UIActivityViewController`'s completion handler reports which activity the user picked; PhotoPulse maps that to a friendly name (WhatsApp, Instagram, Telegram, Mail, AirDrop, …) and stores it as the event's `destination`. Photo Detail then shows "Used in WhatsApp ×2, Instagram" chips, and the grid/review captions show "Shared → WhatsApp" instead of a generic timestamp once a destination is known. iOS never reveals what happens *inside* another app, so destinations only exist for shares PhotoPulse itself mediates — shares logged by the share extension (from other apps' share sheets) count as usage but have no destination.

## How the share extension matches assets

When you share photos through the PhotoPulse entry in the system share sheet, the extension receives raw image data — **not** a `PHAsset`. Matching works like this:

1. **Perceptual hash (dHash).** The extension decodes a ≤64 px thumbnail of the shared image (memory-safe within extension limits) and computes a 64-bit *difference hash*: the image is scaled to a 9×8 grayscale grid and each bit records whether a pixel is brighter than its right-hand neighbor. Small recompressions, resizes, and format conversions barely change the hash.
2. **Index lookup.** The main app maintains an `AssetHashRecord` index (built incrementally in the background from 64 px thumbnails of library images). The extension scans that index for the record with the smallest Hamming distance; a distance ≤ 6 is a match, and the event is logged against that asset's `localIdentifier`.
3. **Deferred reconciliation.** If no match is found (e.g. the index hasn't reached that photo yet), the event is stored as `unmatched-dhash:<16-hex-hash>`. The next time the app extends its hash index, it re-scans unmatched events and rewrites them to the correct asset when a match appears.
4. **Videos** can't be perceptually hashed cheaply, so shared videos are logged as unmatched events — they still count as "activity," just not against a specific asset.

One honest platform limitation: an iOS share extension **cannot forward the content to another app's share sheet**. PhotoPulse records the share and offers a "Copy Image" convenience button; to send the photo somewhere, users pick the destination app directly in the share sheet (and PhotoPulse still learns usage whenever its extension is used).

## How buckets and scoring work

**Buckets come from usage recency** over a 3-month window (`AppConfig.recentUsageWindowMonths`) — and usage has two tiers. A plain **view** (opening a photo — say, to check a shot right after taking it) or an **export** (saving a copy) only proves you *looked*. A **share** — the photo actually going to another app like WhatsApp, Instagram, or Mail — proves you *used* it. Only app shares can promote a photo to In Use or trigger auto-protection, which means every usage-promoted In Use photo carries a share trail — and, for in-app shares, the app it went to.

| Bucket | Rule |
|---|---|
| **Never Used** | Never viewed, shared, or exported at all, and the photo is older than 3 months |
| **Probably Unused** | Viewed or exported at some point but never actually shared to an app, *or* last shared more than 3 months ago |
| **In Use / Protected** | Shared to an app within the last 3 months, protected, or newer than 3 months (grace period — too new to judge) |

This is what makes a burst of near-duplicate shots useful: if you take ten photos of the same subject and only share one to WhatsApp, all ten get a `view` event when you check them, but only the shared one ever reaches In Use — with a "Used in WhatsApp" chip proving why — while the other nine settle into Probably Unused (or Never Used) where cleanup can find them.

**Protection short-circuits everything** (score = 0, shown with a shield):

- Manually protected (long-press → *Protect Forever*, or a right-swipe in Review mode)
- Marked **Favorite** (toggleable in Settings)
- In an album named **"Keep"** or **"Protected"** (toggleable)
- Shared to another app (not just viewed or saved) in the **last 3 months** (toggleable, "Protect Recently Shared")

Each unprotected asset also carries an **UnusedScore (0–100)** — a severity signal shown on its badge and used for ranking:

| Signal | Points |
|---|---|
| Not marked Favorite | +20 |
| Never edited (no adjustment data) | +15 |
| Not in any user-created album | +20 |
| Age ≥ 12 months / ≥ 24 / ≥ 36 | +10 / +12 / +15 |
| Is a screenshot | +15 |

**File size never changes the score** — it changes *ordering*: within every list, the biggest files come first, so the top of "Never Used" is always the fastest way to reclaim space.

Expensive per-asset metadata (file size, edited-state via `PHAssetResource`) is cached in `AssetScoreRecord` and only recomputed when an asset's `modificationDate` changes, so rescans of 50,000+ libraries stay fast. Scanning runs off the main actor in batches of 500 with progress reporting, and a `PHPhotoLibraryChangeObserver` triggers incremental rescans when the library changes.

## Safety model

- Deletion uses `PHAssetChangeRequest.deleteAssets` — **iOS itself shows the confirmation dialog**, and deleted items go to **Recently Deleted** with 30-day recovery. The UI reminds you of this everywhere deletion happens.
- Review mode is opt-in per photo: swipe left to stage a delete, right to protect forever, with undo.
- Settings → *Reset tracking data* wipes all usage events, cached scores, and the hash index.

## Privacy

All processing — scanning, scoring, hashing, tracking — happens on-device in an App-Group container. The app has no network code at all.
