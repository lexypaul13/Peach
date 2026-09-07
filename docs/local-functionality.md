# Local functionality implementation

Update: on-device AI has since been connected. See [AI implementation and verification](on-device-ai.md) for the current pipeline, setup, and limits. The notes below describe the earlier local-functionality delivery.

Peach stores meeting metadata in a versioned SwiftData store under Application Support/Peach and keeps audio and imported attachments in its Media directory. CloudKit is disabled. Live app startup uses an empty local library, not sample meetings. Preview fixtures remain available.

## Implemented

- Transactional repository saves with in-memory rollback and visible errors on failure. Folder membership remains exclusive; counts derive from current membership.
- Real microphone capture with permission handling, pause/resume segments, interruptions, background audio configuration, and a recoverable recording draft. Draft references are saved before recording starts, with periodic progress checkpoints and debounced note saves.
- Recovery reads saved audio frame durations. Interrupted sessions reopen paused. Finishing uses the stable draft ID so retrying cannot duplicate a meeting.
- Segmented playback, seeking, meeting note editing, action-item completion, and real Photos/Files imports with previews and removal.
- Recently Deleted and restore retain media. Permanent deletion removes unreferenced media after metadata commits. Startup cleans unreferenced files older than 24 hours.
- Text/audio/attachment sharing and a local `.peachbackup` package export/import flow. Import validates and copies media under fresh names before replacing the library. Restoration is blocked during recording and aborts if the library changes during preparation.
- Settings explain local storage, backup, and microphone access. AI processing and assistant answers are explicitly unavailable in the live app; no fabricated transcription is produced.

## Deliberately deferred

On-device transcription, summarization, generated action items, and semantic assistant answers remain deferred AI work. No account, backend, cloud sync, or automatic cross-device transfer is implemented. Backup is user initiated. The initial schema has a migration-plan entry point; future schema changes require a new version and tested migration stages.

## Verification and limits

42 standalone checks passed across folder operations, save rollback, notes/actions, backup round trips and validation, orphan cleanup, routing/search, and CAF audio-frame recovery. Foundation/audio/model/view-model code typechecked using a temporary SwiftData-store stand-in; this does not validate SwiftData itself. All app/test Swift sources passed syntax parsing. The additional media UI typechecked against the macOS SDK with the iOS-only navigation-title modifier omitted.

A SwiftData store-reopen test is included in PeachTests but could not run here. The configured Xcode.app link points to a missing Xcode-beta.app, leaving only Command Line Tools without the required SwiftData macro/test plugins or iOS SDK. A complete app build and simulator/device tests are still required. No physical microphone session was started during automated verification.

## Required device acceptance checks

1. Build the app and run PeachTests with a complete Xcode installation. Verify real SwiftData reopen tests, then relaunch after creating, renaming, moving, pinning, deleting and restoring meetings/folders.
2. Deny microphone permission, retry from Settings, and verify errors preserve notes. Record, pause, resume, finish, play and seek across segment boundaries.
3. Record while locked/backgrounded; exercise phone/audio interruptions and input changes. Force quit during capture, reopen, and verify recovery preserves the playable audio and latest saved notes. A force quit stops capture; recovery does not imply recording continued while terminated.
4. Import a photo and a Files document, relaunch, preview, remove, delete and restore the meeting, then permanently delete it. Verify media is retained only as intended.
5. Export a backup, change the library, restore, and check folders, notes, trash and playable media. Test malformed/missing-file backups and insufficient storage; failed replacement must retain the original library.
6. Check empty states, long titles, Dynamic Type, VoiceOver, reduced motion, tab navigation, folder-detail transitions, and recording controls on an actual supported device.
7. Before release, verify privacy descriptions, signing, deployment targets and platform-specific capabilities in Xcode. Test storage failure and locked-device file access on hardware.
