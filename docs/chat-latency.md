# Local chat latency

Measured September 9, 2026 on the connected iPhone 17 Pro using installed Qwen3-1.7B-4bit. Both runs used the same isolated transcript fixture and four-question sequence. These are single-run comparisons, not library-wide benchmarks or guaranteed response times. No model downloads or user-library writes occur in this test.

| Request | Before: complete | After: complete | After: first visible text |
| --- | ---: | ---: | ---: |
| First greeting | 1.985 s | 1.881 s | 1.675 s |
| Cited fact from a recording | 4.593 s | 2.143 s | 1.225 s |
| Missing detail, including repair | 5.091 s | 3.387 s | 1.952 s |
| Greeting with weights still loaded | 1.212 s | 0.386 s | 0.242 s |

The baseline did not measure first-visible latency. First visible text can be an unvalidated draft; the missing-detail case was subsequently repaired. Cold means weights were not retained by the model container, not that iOS file/GPU caches were cleared. The optimized run's cumulative MLX allocator peak was 1,449,486,432 bytes; this is not total process memory. These measurements do not characterize thermal behavior, battery use, or a large library.

## Changes

- Conservative shortcuts bypass Qwen classification for clear requests. Ambiguous/compound questions retain classification; meeting scope alone never forces retrieval.
- Retrieval requests Qwen release only immediately before actual MiniLM work. Structured counts, summary lookups and existing-source follow-ups retain loaded weights.
- A one-entry tokenizer cache and model reuse use a canonical immutable installation-directory key. Answer sessions still clear inference caches after each request. The 30-second model idle timer cannot unload a newer request.
- The coordinator incrementally prepares passage embeddings while foreground and idle. Chat, recording, memory pressure, edits and restoration cancel preparation. Chat/automatic processing await its resource release before starting. Idle resource cleanup participates in the same barrier.
- Unchanged searches no longer rewrite the entire vector cache. Completed passages survive cancellation; stale revisions are excluded.

Preparation runs outside a question's critical path in the live app. The four-question microbenchmark starts with a fresh vector cache, so it does not measure the additional benefit of a prepared large library. No speculative preload or persistent conversation KV cache was enabled.

## Reproduce

Run `PeachTests/InstalledModelChatTests` in the Peach Xcode scheme on a physical device with offline AI already prepared. The test prints total duration, first-visible duration, stage starts and MLX allocator memory. DEBUG generator logs separately report cold/reused weights, routing duration, prompt tokens/prefill and generation tokens/time.

Behavior checks: `ConversationalChatTests`, `MeetingSearchPreparationTests`, `ChatPreparationSchedulingTests`, `LocalTokenizerCacheTests`, `MeetingSemanticSearchTests`, `MeetingRetrievalQualityTests`, `AIQueueTests`, `MeetingChatLifecycleTests`, `MeetingChatFeedbackTests`, `CitationPresentationTests`.

Results from this run:

- Baseline: `/tmp/peach-chat-latency-baseline.xcresult`
- Optimized hardware: `/tmp/peach-chat-optimized-phone.xcresult`
- 72 passing automated checks: `/tmp/peach-chat-optimized-verified.xcresult`

## References

- [MLX loaded-model cache example](https://github.com/ml-explore/mlx-swift-examples/blob/main/Applications/MLXChatExample/Services/MLXService.swift)
- [Pinned MLX ChatSession implementation](https://github.com/ml-explore/mlx-swift-lm/blob/3.31.4/Libraries/MLXLMCommon/ChatSession.swift)
- [MLX prompt-processing controls](https://github.com/ml-explore/mlx-swift-lm/blob/3.31.4/Libraries/MLXLMCommon/Evaluate.swift)
