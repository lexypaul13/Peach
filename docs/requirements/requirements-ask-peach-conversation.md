# Ask Peach Conversation Requirements

## Purpose

Ask Peach is a dummy, read-only conversation prototype for exploring the meetings already held in the app’s in-memory library. It demonstrates the intended interaction without microphone capture, speech recognition, text-to-speech, persistence, or a production AI service.

## Home entry points

- Replace the production Home screen’s large recording actions with a keyboard-safe composer labeled “Ask anything about your meetings.”
- Tapping the field opens Ask Peach in typing mode.
- Tapping the microphone opens Ask Peach in simulated listening mode.
- Tapping the separate pink plus button starts the existing dummy recording flow.
- While a recording is active, hide the plus button and show the existing recording pill above the Ask Peach composer. The pill reopens the same recording session.
- Historical design explorations keep their existing controls.

## Conversation behavior

- Present Ask Peach as a full-screen overlay over a blurred and dimmed Home screen.
- Keep the current navigation path and recording session unchanged while opening and closing the overlay.
- Show a close action, an “Ask Peach” title, and a noninteractive “All meetings · mock” scope label.
- Offer three initial suggestions:
  - Summarize my meetings this week.
  - What follow-ups are still open?
  - What did we decide about local-first capture?
- Keep conversation history for the current app session when the overlay closes and reopens.
- Support typing, simulated listening, thinking, and brief speaking presentation states.
- The first microphone tap starts simulated listening. The second tap stops and submits “What follow-ups are still open?”
- Conversation is read-only and must never edit meetings, notes, transcripts, folders, or action items.

## Mock answer contract

- Summary questions combine the current saved meeting summaries.
- Follow-up questions list incomplete action items from current saved meetings.
- Local-first questions use meetings whose title, summary, notes, or transcript mention local-first ideas.
- Unsupported questions direct the user toward the three supported categories.
- Answers are deterministic and require no disk, network, microphone, or delayed processing.

## State and architecture

- `AssistantConversationViewModel` owns the draft, messages, and presentation phase.
- `MeetingAssistantServiceProtocol` defines asynchronous answer generation.
- `MockMeetingAssistantService` is injected through `AppDependencies`.
- `PeachAppViewModel` owns one conversation view model for the app session and updates its meeting snapshot when the library changes.
- `AppRouter` presents Ask Peach idempotently without changing its navigation path.

## Accessibility and previews

- Interactive controls have at least 44-point targets and descriptive labels.
- Text supports Dynamic Type; message content can be selected.
- The sticky composer follows the keyboard and supports an explicit send action.
- Named previews cover the Home composer, active-recording stack, empty, listening, populated, speaking, keyboard, compact-device, and accessibility states.

## Deferred

- Semantic retrieval across arbitrary content.
- General-purpose AI responses.
- Real audio capture, speech recognition, or text-to-speech.
- Conversation persistence across app launches.
- Ask Peach entry points outside Home.
