# Peach

**Private meeting notes, powered by on-device AI.**

Peach is a native iPhone and iPad app for recording meetings, reading transcripts and summaries, and asking questions about what was discussed. Built with SwiftUI, it runs speech recognition and language-model inference on the device, without an account or a remote inference server.

## Features

- **Record and revisit:** pause and resume recordings, watch microphone-responsive recording bars, and play back saved audio.
- **Transcribe and summarize:** turn English meeting audio into timestamped transcripts, speaker labels, editable summaries, and suggested meeting titles.
- **Ask Peach:** chat about one meeting or search across saved meetings, with links back to supporting sources.
- **Stay organized:** create folders, move meetings, pin important recordings, search your library, and restore meetings from Recently Deleted.
- **Keep context together:** add notes and attachments alongside recordings.
- **Export and back up:** export conversations as PDF or Markdown with cited excerpts, and create or restore local library backups.

## How it works

```mermaid
flowchart TD
    A[Saved recording] --> B[Apple SpeechTranscriber]
    A --> C[FluidAudio speaker detection]
    B --> D[Timestamped, speaker-labeled transcript]
    C --> D
    D --> E[Local Qwen model through MLX]
    E --> F[Meeting summary and suggested title]
    D --> G[Saved meeting library]
    F --> G
    H[Your question] --> I[SQLite keyword search + MiniLM semantic search]
    G --> I
    I --> J[Relevant passages + bounded conversation context]
    J --> K[Local Qwen answer with source links]
```

Meeting processing runs through a persistent queue. Recording takes priority over chat, and chat takes priority over automatic meeting processing. AI work pauses when the app leaves the foreground or a recording starts, and resumes from saved progress when available.

Retrieval filters meeting content by scope before ranking it. Recent chat messages help interpret follow-up questions; saved meeting content supplies the evidence. Source links help users check answers, but citation validation does not establish that an answer is factually correct.

## Privacy and offline setup

Recordings, transcripts, summaries, and chat history are stored locally. No sign-in is required, and meeting content is not sent to a remote AI service. Users choose when to share exports or backups.

The first-run setup requires an internet connection and an explicit download choice:

| Component | Purpose | Installation |
| --- | --- | --- |
| Apple English speech assets | Transcription | Managed by Apple; size varies |
| FluidAudio models | Speaker detection | Downloaded during setup |
| Qwen3 1.7B, 4-bit | Summaries and conversations | Downloaded during setup |
| MiniLM-L6-v2 | Semantic retrieval | Bundled with the app |

Peach-managed setup downloads total approximately **1.01 GB**, plus the separate Apple speech assets. Additional space is needed for installation and recordings. Model revisions, file sizes, and checksums are recorded in the [model manifest](Peach/Services/AI/ModelManifest.json). Processing uses installed local files after setup.

## Technology

| Area | Implementation |
| --- | --- |
| Interface | SwiftUI and Observation |
| Recording and playback | AVFoundation |
| Local persistence | SwiftData and app-managed audio/attachment files |
| Speech recognition | Apple SpeechTranscriber |
| Speaker detection | FluidAudio / Core ML |
| Language model | `mlx-community/Qwen3-1.7B-4bit` through MLX Swift |
| Retrieval | SQLite FTS5 and MiniLM embeddings through MLXEmbedders |
| Testing | Swift Testing and XCTest UI tests |

Dependency versions are pinned in [Package.resolved](Peach.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved).

## Build and run

### Requirements

- Xcode 27 with the iOS 27 SDK; the project's deployment target is iOS/iPadOS 27.0.
- A supported physical iPhone or iPad for microphone, speech, and Metal-backed AI testing.
- An Apple development team configured for device signing.
- Internet access for initial Swift package resolution and in-app model installation.

### Setup

1. Clone the repository:

   ```sh
   git clone https://github.com/lexypaul13/Peach.git
   cd Peach
   open Peach.xcodeproj
   ```

2. Let Xcode resolve the pinned Swift packages.
3. Select the **Peach** target and configure your development team and bundle identifier under **Signing & Capabilities**.
4. Select the **Peach** scheme and your device, then build and run.
5. Complete onboarding, confirm the AI download, and grant microphone access to record.

The MiniLM resources are included under `Resources/MeetingEmbeddings`. If they need to be recreated, the development-only script downloads the pinned revision:

```sh
python3 scripts/fetch-meeting-embeddings.py
```

This script is not used by the running app.

### Tests

Use **Product → Test** in Xcode to run `PeachTests` and `PeachUITests`. Simulators support interface and mock-service tests; real AI behavior and audio capture require physical-device checks. Real-model tests are opt-in and may require installed assets or downloads—see the [AI implementation notes](docs/on-device-ai.md).

## Project layout

```text
Peach/
  Models/         Meeting, conversation, and persistence types
  ViewModels/     Recording, library, and conversation state
  Views/          SwiftUI screens and onboarding
  DesignSystem/   Shared colors, typography, and controls
  Services/
    AI/           Model installation and meeting processing
    Chat/         Retrieval, local generation, and export
PeachTests/       Unit and integration tests
PeachUITests/     UI tests
Resources/       Bundled embedding model and notices
docs/            Architecture and implementation notes
scripts/         Development utilities
```

## Current scope

- English-language meeting processing.
- Up to **60 minutes of recorded audio**, excluding pauses.
- Local storage and manual backups; no cross-device sync.
- Keep Peach open during AI processing; background AI completion is not promised.
- Attachments can be stored with meetings but are not read by the chat model.
- Retrieval and generated answers can miss details or make mistakes. Review the linked source passages before relying on an answer.

## Further reading

- [On-device AI pipeline](docs/on-device-ai.md)
- [Meeting conversations](docs/meeting-conversations.md)
- [Keyword and semantic retrieval](docs/meeting-semantic-search.md)
- [Onboarding](docs/onboarding.md)
- [Local functionality and persistence](docs/local-functionality.md)

## Support

[Support](https://peach-meeting-help.jkts6i5rvbog.chatgpt.site/support/) · [Privacy policy](https://peach-meeting-help.jkts6i5rvbog.chatgpt.site/privacy/)

Contact: [lexypaul14@gmail.com](mailto:lexypaul14@gmail.com)
