# On-device meeting conversations

Implemented September 6, 2026. English typed chat uses the installed Qwen3-1.7B-4bit model, with no remote inference or new model downloads. Dedicated voice interaction and attachment-content extraction are not enabled.

## Behavior

Home exposes Ask Peach; meeting details expose Ask about this meeting. Conversations have a visible all-meetings or single-meeting scope. Changing scope starts a new conversation. History, new chat, deletion, send, stop, and retry are available. Responses stream with stage feedback, and validated source buttons open current supporting text. Edited or removed sources are marked. Past answers remain historical records and do not become evidence for future answers.

Sources include transcript passages, summary, decisions, saved action items, and personal notes. SQLite FTS5 indexes ranked text matches, with explicit meeting filtering and date filtering for today/yesterday, this/last week or month, and ISO dates/ranges. Saved action counts are computed from structured data. Broad results are capped and labeled as selected passages rather than exhaustive results. Differently phrased questions may miss evidence: semantic/vector retrieval remains deferred.

A fresh bounded ChatSession is built for each answer, using recent conversation context and current retrieved evidence. Input content is capped below 4,096 tokens with space reserved for the template and repair instruction; questions over 512 tokens are rejected for inference. Answers are capped at 768 generated tokens. Thinking mode is disabled. Every answer paragraph must contain a supplied source label; unknown or missing labels allow one fresh repair attempt. Length-limited and unvalidated answers are marked incomplete. Reference validation establishes that a cited source exists; it does not prove every generated claim is entailed by the source.

## Scheduling and storage

MeetingAICoordinator now grants a single chat lease and shares LocalMeetingGenerator with automatic processing. Chat requests cancel and await the current processing task before entering inference. Recording, backgrounding, and memory pressure interrupt chat. ChatSession caches are drained before releasing the lease; automatic processing then resumes. Model weights are retained for up to 30 idle seconds between chat requests, and released for interruptions or before the next automatic audio stage.

SwiftData schema V3 adds conversation payloads. Backup format V3 includes history and accepts V1/V2 backups without conversations. The user question and pending answer are persisted before inference. Streaming text checkpoints occur at most once per second, with finalization and interruption saved explicitly. A dedicated chat-row write path avoids re-encoding the meeting library at every checkpoint. Failed saves retain the previous committed data and expose retry. Pending messages become interrupted on relaunch.

The search database is a disposable cache excluded from backups. Edits refresh it asynchronously; a query also synchronizes against its current meeting snapshot. Recently Deleted meetings are excluded. Content edits, deletion, or library restoration invalidate active results. Pin changes and AI stage metadata do not invalidate an answer.

## Validation completed

- Signed iPhone build-for-testing succeeded using Xcode 27 beta.
- 85 unit/integration tests passed on the **iPhone 17 Pro Max, iOS 27 simulator**.
- All three UI tests passed: chat history/scope/sources, transcript/recording controls, and launch performance. Chat screenshots were inspected.
- Tests cover scoped retrieval, notes, source updates/removal, date filtering, missing evidence, action counts, follow-up context, invalid references, cancellation/retry, source edits, saved history, low-storage rollback, chat-only checkpoints, V2-to-V3 migration, older backups, and recording/chat/processing priority.
- Synthetic scale test: 500 one-hour meetings containing 60,000 passages. One measured simulator run built the index in **4.859 seconds** and performed a single-meeting query in **0.051 seconds**. These are simulator measurements, not iPhone inference timings.

## Physical-device validation still pending

The paired iPhone was unavailable during this implementation. The new `realLocalChatUsesEvidenceAndReportsMemory` test compiled but has **not run on the phone**. Airplane-mode chat, real Qwen answer/citation quality, peak device memory, and real-device responsiveness remain unverified. Previous recording-summary smoke results do not validate this new conversation path.

Once the phone is connected and unlocked, with Qwen already installed, run:

```sh
DEVELOPER_DIR='/Applications/Xcode-beta 2.app/Contents/Developer' xcodebuild \
  -project Peach.xcodeproj -scheme Peach \
  -destination 'platform=iOS,id=00008150-001E39861188401C' \
  -derivedDataPath /tmp/peach-ai-device \
  -clonedSourcePackagesDirPath /tmp/peach-packages \
  -allowProvisioningUpdates PEACH_AI_SMOKE=PEACH_AI_SMOKE \
  -only-testing:PeachTests/RealAIIntegrationTests/realLocalChatUsesEvidenceAndReportsMemory test
```

Then manually test with Airplane Mode enabled and Wi-Fi disabled: a single meeting, a library-wide question, a follow-up, source navigation, interruption by recording/backgrounding, and retry. Do not declare the conversation pipeline device-ready until these checks pass.
