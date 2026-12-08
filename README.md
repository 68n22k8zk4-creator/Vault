# Vaultify

Private native iOS vault: gallery, folders, browser, player, encrypted `.vlt` backups.
Swift · SwiftUI · iOS 17+. All user data stays on the iPhone.

## Build pipeline

GitHub → Codemagic (workflow `vaultify-unsigned`) → `Vaultify.ipa` (unsigned) → GBox (own P12 + MobileProvision) → iPhone.

- The Xcode project is **generated** from `project.yml` by XcodeGen during the Codemagic build. Do not commit `.xcodeproj`.
- New Swift files placed under `Vaultify/` are picked up automatically.
- Bundle ID lives only in `project.yml` (`PRODUCT_BUNDLE_IDENTIFIER`). Keep it stable: GBox must sign every build with the same ID so updates keep the vault data.
- No certificates, profiles or passwords in this repository.

## Layout

```
project.yml          XcodeGen spec (targets, settings, Info.plist)
codemagic.yaml       CI workflow: unsigned archive → IPA → bundle checks
Vaultify/
  App/               entry point, root flow, router, main tabs
  Core/              services container, errors, haptics, local logging
  Models/            SwiftData models (schema v1)
  Database/          versioned schema, migration plan, store
  Storage/           vault directories, atomic file operations
  Security/          master key, PIN/Face ID, .vef encryption, lock screen
  Onboarding/        first launch flow
  Gallery/           collection screen, cells, viewer, info
  Folders/ Categories/  organisation
  ImportExport/      import, export, pickers, share sheet
  Search/            filters and sorting
  MediaPlayer/       player, PiP, encrypted streaming, playlists
  MiniPlayer/        floating mini-player
  Browser/           tabs, bookmarks, history, media detection
  Downloads/         background download manager
  Backup/            .vlt format (writer/reader), backup engine, restore, backup screens
  Maintenance/       storage overview, integrity tools, duplicate finder
  Settings/          settings, appearance, security, language, diagnostics
  Components/        tab bar, add menu, PIN pad, buttons, cards
  Theme/             themes, accents, palette
  Localization/      language manager + typed keys (L10n)
  Utilities/         helpers
  Resources/         assets, {en,ru,uk,cs,de,pl}.lproj (strings, plurals)
VaultifyTests/       unit tests (not part of the IPA)
```

## Codemagic workflows

- `vaultify-unsigned` — unsigned IPA for GBox (artifacts: `Vaultify.ipa`, `xcodebuild.log`).
- `vaultify-tests` — builds for the iOS simulator and runs the unit tests (artifacts: `xcodebuild-tests.log`,
  `VaultifyTests.xcresult`). Uses only an ad-hoc simulator signature; no certificate is involved.

Both pin `xcode: 26.4` (Mac mini M2). To move to a newer Xcode, change that line in both workflows.

## Stage status

- 2a — pipeline check: diagnostics screen.
- 2b — foundation (this build, 0.2.0): onboarding, PIN + Face ID lock with auto-lock and lockout, privacy cover,
  6 themes + 6 accents + motion/size/effects settings, in-app language switch, vault directories, SwiftData schema v1,
  master key wrapped by PIN, `.vef` chunked AES-256-GCM file format, extended diagnostics.
- 3 — gallery (0.3.0): import from Photos / Files / "Open in Vaultify" (encrypted copies, originals untouched),
  encrypted thumbnails, grid (2–6 columns) and list, filters, sort, search, multi-select with range selection,
  bulk actions (share, move, favorite, hide, categories, save to Photos / Files, ZIP, trash), viewer with zoom,
  GIF animation, video streaming from encrypted files, QuickLook for documents, info sheet, nested folders with
  covers, categories (many per file, stored once), smart collections, trash with auto-clean.
- 4 — media (0.4.0): browser (tabs, private tabs, bookmarks with quick access, history, search engines, homepage,
  clear history/cookies/cache), media detection on pages + "Save media" sheet (folder, favorite), background
  download manager (pause/resume/cancel, cookies/referer passed, encrypted import, waits for unlock), full player
  (speed 0.25–3×, audio tracks, subtitles, loop, autoplay next, resume position, frame capture, brightness /
  volume / seek gestures, double-tap jump, control lock), floating mini-player (drag, pinch, corner snap),
  Picture in Picture, playlists.
- 5 — protection (0.5.0): protected folders (Face ID / passcode, optional separate 4-digit folder PIN),
  hidden folders and hidden files revealed only after re-authentication (per session, reset on lock), items of
  hidden/protected folders excluded from gallery, collections and search, private viewing mode (no positions,
  no recents, private browser tabs; turning off needs Face ID), cover during screen recording / mirroring,
  optional alphanumeric vault password (8+ characters).
- 6 — backups and storage (0.6.0): `.vlt` backups encrypted with a separate password (PBKDF2-SHA256 600k →
  wrapped random AES-256 key), 4 MiB AES-GCM chunks in one stream across parts (2 / 4 / 10 GB or one file),
  per-file SHA-256 manifest, header HMAC, truncation / reordering / mixed-part detection; optional check after
  creating; destination folder remembered (Files, iCloud Drive, USB) or "Save to Files"; restore by "+",
  Settings or "Open in Vaultify" with merge (skip existing ids and checksums) or replace (old data set aside and
  only removed after the database switched; interrupted replace is undone at the next launch); reminder after
  14 days or 100 new files. Storage screen (usage by type, counts, free space), rebuild missing thumbnails,
  integrity check (orphan files / records without file, both only after confirmation), clear temporary files,
  duplicate finder (exact by SHA-256, similar photos/videos by on-device Vision feature prints; others go to the
  trash after confirmation).
  Known limits: an interrupted backup or restore starts over (no resume); a backup needs the app in the
  foreground for most of its run (iOS gives only a short background window).
- 7 — checks (0.7.0): unit tests — PBKDF2 against published vectors, AES-GCM seal/open, `.vef` round trip at
  chunk boundaries, random access, wrong key, tampering, streamed writer, encryption throughput; `.vlt`
  multi-part round trip in any order, single-part rename, wrong password, missing / mixed parts, tampered chunk
  and header, truncation, restore paths confined to Media/ and Thumbnails/; every language has every key with
  matching placeholders. Separate test workflow; Xcode pinned; backup reminder cached instead of counted on
  every tab-bar redraw.
- 8 — requested changes (0.8.0): long press on an image, GIF or video in the Vaultify browser opens a save
  menu (default folder, chosen folder, favorite; open image / link, copy link) — data: and blob: images are
  saved from the page, MediaSource / HLS video is not; optional removal of originals from Photos after import
  (on by default, only for files that were imported successfully, always confirmed by the iOS dialog, items go
  to "Recently Deleted"); gallery chip "Recent" replaced by "Duplicates" — scanned automatically, tap a
  duplicate to compare it with the original and answer "Delete the duplicate?" (yes → trash, no → never shown
  again, or keep the duplicate and delete the original).
- 9 — whole gallery (0.9.0): "+" → "Whole gallery" / "Hidden from gallery" through PhotoKit with Full Access
  (Hidden album = `smartAlbumAllHidden`, selectable grid); remembers imported assets so an interrupted import
  continues; keeps creation date and favorites; optional deletion of originals (one iOS confirmation at the end).
  Auto-sort (offered before importing the whole gallery): Photos/… and Videos/… subfolders from Photos
  metadata (screenshots, selfies), Vision face detection and scene labels; adult content into a hidden "18+"
  folder using the open-source NSFWDetector Core ML model (lovoo, BSD-3), downloaded during the Codemagic build —
  if it can't be fetched the app builds without it and 18+ sorting is switched off. All analysis is on-device.
- 10 — fixes (0.10.0): folder cards no longer spill over each other (fixed square cover, tiles clipped);
  smoother scrolling and taps — gallery/folder lists recomputed only when data or filters change (not on every
  redraw), protected-folder check without touching each item's relationship, folder stats and covers cached,
  no per-thumbnail fade animation; low-space backups — when the whole backup doesn't fit on the iPhone it is
  written part by part and each finished part is moved to Files / a cloud app before the next (only the last
  header carries the part count; readers handle both layouts).
- 11 — viewer speed (0.11.0): viewer pages are a lazy paging scroll view (only nearby pages exist), the
  swipe-down offset lives in its own wrapper (dragging no longer rebuilds the pager), photos decoded at screen
  resolution (was 1.5×) with the next/previous ones decoded ahead into a small cache; no library-wide @Query
  in the viewer, gallery and Folders (they re-fetched every file after each save) — lists are fetched when
  the repository's change counter moves, smart counts come from database counts; playback positions are saved
  a few seconds later in one go instead of on every open/close of a video.

