# Peach V1 on-device meeting AI

## Current implementation

English speech recognition uses Apple's SpeechTranscriber. Speaker turns use FluidAudio's offline diarizer loaded directly from local Core ML files. Qwen3 1.7B 4-bit runs through MLX. Meeting chat remains deferred.

Settings → Prepare offline AI installs Apple's English assets and validated speaker/Qwen model files. Peach-managed downloads default to Wi-Fi; Apple manages its speech downloads separately. Downloads go to staging and become active only after size and SHA-256 validation. Validated files in staging are reused on retry; an interrupted individual file downloads again. The installation manifest pins exact repository revisions. No model-download helper is called from inference.

Peach-managed models are stored under Application Support/Peach/AIModels and excluded from automatic backups. Meeting backup packages contain meeting data and media, not models. Installed model files are verified at startup. Corrupt/missing assets return the setup UI to an unready state.

## Processing and recovery

Saving a new recording creates a durable queue entry in the meeting's SwiftData metadata. Existing recordings can be processed using their detail screen. One meeting runs at a time, and starting a recording or leaving the foreground cancels the current unit. Returning resumes from completed checkpoints. Memory pressure also pauses work. Heavy engine work runs away from the UI actor.

The audio files are joined into one timeline excluding pauses. Transcription runs in five-minute units with one-second context overlap; midpoint ownership avoids repeating words across boundaries. Completed units are persisted. Speaker detection uses the whole file through FluidAudio's disk-backed reader to maintain speaker consistency. Word timing is aligned to speaker intervals and grouped into readable passages. Ambiguous attribution remains Unknown speaker.

Qwen receives token-bounded sections with thinking disabled and bounded output. Each section's validated JSON is checkpointed. Section summaries are combined in order; decisions and tasks retain transcript references. Invalid JSON/references get one repair attempt. This version does not claim to verify semantic truth automatically: users should review generated content.

The SwiftData V2 migration retains the V1 store and adds optional AI metadata. Backup format V2 accepts V1 backups. AI results use optimistic comparison against the saved meeting: a stale task cannot overwrite an edit, deletion, or restored library. Manual sections remain intact, with generated replacements available in a review sheet. Personal notes are never overwritten by AI.

## Recording limit

The recorder uses AVAudioRecorder's timed recording API for the remaining portion of the 60-minute allowance. Pauses do not count. The recording workspace warns from 55 minutes. The timed completion finalizes audio and saves the meeting; save failures preserve the draft for retry. Older recordings exceeding one hour remain playable but are not processed by V1 AI.

## Verification

A full iOS simulator build passed. Automated tests also passed on a connected physical iPhone 17 Pro running iOS 27, covering repository behavior, migrations, backups, CAF recovery, model checksum validation, source-reference validation, speaker alignment, queue completion/failure/cancellation, and stale-result rejection. Queue tests inject deterministic engines; these tests do not measure real model quality.

The real-model smoke test passed on the physical iPhone 17 Pro: speech transcription, speaker detection, and validated Qwen generation completed on a synthetic sample. Qwen generation took about 5.3 seconds for that sample; this is not a one-hour meeting benchmark. The required models are now installed on that phone.

An opt-in `RealAIIntegrationTests` suite downloads/loads the real assets and uses synthesized speech (never the microphone or existing recordings). Run only that suite with the build setting `PEACH_AI_SMOKE=PEACH_AI_SMOKE`. Default test runs do not download model weights.

Before release, validate full one-hour capture including screen locking and pause/resume, airplane-mode processing, real multi-speaker audio, low-storage recovery, thermal behavior, battery usage, and peak memory on supported physical devices. A short successful inference smoke test does not establish those guarantees.

## Pinned references

- MLX Swift LM 3.31.4, MLX Swift 0.31.4; local model loading and ChatSession APIs.
- Swift Transformers 1.3.0 for local tokenization.
- FluidAudio revision 9830ce835881c0d0d40f90aabfaae3a6da5bebfb (v0.12.4).
- Qwen model: mlx-community/Qwen3-1.7B-4bit, revision 3b1b1768f8f8cf8351c712464f906e86c2b8269e.
- Speaker models: FluidInference/speaker-diarization-coreml, revision 1ed7a662fdc7109e36d822db793ee6eebdaf8594.
- Full file hashes and sizes: Peach/Services/AI/ModelManifest.json. Transitive dependency revisions: Package.resolved.

## Recording and AI feedback update (September 6, 2026)

- Recording uses one shared pulsing waveform in the workspace and minimized banner. Pausing switches to a still pause symbol; the effect is disabled offscreen, outside the active scene, and with Reduce Motion. It is a session indicator, not a level meter.
- AI status distinguishes queued work, missing setup, active stages, pauses, failures, and completion. Active stages show an indeterminate spinner. Retry uses `arrow.clockwise`, clears the failure immediately, preserves checkpoints, and rejects duplicate submissions.
- Generation may return an optional `suggestedTitle`. Missing, incorrectly typed, blank, or over-80-character titles are ignored without rejecting the summary. The first valid chunk title names only an untouched untitled meeting at completion. Concurrent manual title edits merge without invalidating the job; other stale changes retain the existing conflict protection. Older saved results decode without this field.
- Details show three transcript passages with three lines each. A separate full transcript screen uses a lazy stack, supports editing and meeting-wide speaker renaming, and leaves attachments immediately after the preview.
- Physical iPhone validation: 72 unit/integration tests passed, two opt-in real-model tests passed (including generated titles and synthesized audio through speech/diarization/Qwen), and the focused UI test passed for the 40-passage preview, full transcript speaker edit, attachment access, recording pause/resume, and minimized recording states. Screenshots were visually inspected. The UI fixture is DEBUG-only, uses an in-memory library, and does not access microphone input or alter saved meetings.
- Reduce Motion and background gating are implemented; a manual animation/accessibility check remains useful. These tests do not replace the existing one-hour thermal/battery release checks.

## Meeting conversations

Typed chat is now implemented; see [meeting-conversations.md](meeting-conversations.md) for behavior, shared scheduling, schema/backup changes, simulator measurements, and the physical-device checks still pending. This supersedes earlier statements that meeting chat is deferred.
