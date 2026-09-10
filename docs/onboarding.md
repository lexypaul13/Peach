# Onboarding and offline AI setup

New installations see three animated, fictional feature previews, then required AI setup. No microphone, inference, or download is started by a preview. The download button requires an explicit tap. The final button remains disabled until English speech and all Peach model files are verified.

`OnboardingStore` saves `Peach.onboarding.v1.step` in local preferences before the live database is opened: 0–2 introduction, 3 setup pending, 4 complete. A database that predates this preference marks an existing installation complete. An interrupted new installation keeps its saved step even though a database now exists. These preferences are not added to manual meeting backups; the SwiftData schema is unchanged.

Existing users keep library access. Home offers Finish AI setup when models are missing; unavailable chat/processing actions open the same dismissible setup screen. Settings no longer contains download controls. About Peach replays only the introduction.

The setup screen also explains microphone access before an explicit **Allow microphone** tap. It uses the same system permission as the recorder without starting audio capture. Granted access shows **Microphone ready**; denial offers an app Settings link, and returning refreshes the status. Restricted access gets an explanation. Permission remains optional for library access and can also be granted at first recording. Speaker playback requires no separate permission. Introduction replay never requests access. `MicrophonePermissionServing` isolates system permissions from UI fixtures and unit tests.

## Installation behavior

The existing manifest, staging directories, checksums, atomic activation, and Apple-managed speech installation remain authoritative. `AIInstallationServing` makes availability, installation, and verification injectable. `AIModelInstaller` publishes checking, idle, waiting, downloading, verifying, pausing, paused, failed, unavailable, and ready states. Late callbacks cannot overwrite a finished or cancelled operation. Continue requires verified readiness and no active installer operation.

Download/pause and Continue controls remain pinned below scrollable content. Wi-Fi is preferred; cellular is opt-in for Peach-managed downloads. Apple manages speech connectivity separately. URLSession reports waiting for connectivity; measured byte progress is shown while downloading. Verification has no invented percentage. Leaving the setup screen or backgrounding cancels active setup. Validated files are reused; an incomplete file can restart on retry. No background completion promise is made.

Download progress stays above the controls alongside elapsed time for the current attempt. After at least four seconds of measurable transfer, Peach estimates the remaining time for that component only; verification is excluded. Estimates reset between transfers, on connectivity waits, pause/retry, or validation, and disappear after ten seconds without a sample. Apple speech has a measured percentage when available, but no estimated finish time. The timer stops when the attempt ends and its UI updates stop in the background.

## Validation

- `OnboardingTests`: first-launch persistence, interrupted introduction, existing installations, invalid preferences, required readiness, and existing-library access when chat needs setup.
- `AISetupTests`: checking without downloads, duplicate requests, unsupported devices, storage-error retry, partial readiness, cellular opt-in, corrupt installations, waiting, cancellation, and late callbacks.
- `OnboardingUITests`: required setup, pause/relaunch, retry, unsupported devices, existing-user bypass, large text/static previews, entering the library, and About Peach replay. Fixtures use isolated preferences and simulated installation; no user recordings or network downloads.
- Existing AI queue and migration tests plus recording/chat navigation tests passed on the iPhone 17 Pro Max simulator (`4270A22E-E05C-4445-AAF9-DD098CCCA246`).
- The physical iPhone passed the complete onboarding UI fixture. A separate opt-in `RealAIIntegrationTests.installedSetupReadinessWithoutDownloading` test verified 1,005,612,661 bytes of installed model files and installed English speech. Enable with the test process environment variable `PEACH_VERIFY_INSTALLED_AI=1`; it never downloads or modifies models.

Download failures/connectivity and accessibility motion variants were exercised through injected fixtures. This run did not remove or freshly download the physical phone’s existing 1 GB installation, nor manually test VoiceOver. Native Xcode builds passed for simulator and device without changing deployment targets.
