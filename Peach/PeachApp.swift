import SwiftUI

@main
struct PeachApp: App {
    var body: some Scene {
        // The beige palette is light-only; adaptive system colors would turn white on it.
        WindowGroup { LibraryStartupView().preferredColorScheme(.light) }
    }
}

private struct LibraryStartupView: View {
    @State private var viewModel: PeachAppViewModel?
    @State private var loadError: String?
    var body: some View {
        Group {
            if let viewModel {
                PeachInteractiveAppFlow(viewModel: viewModel)
                    .task { await viewModel.cleanupUnusedFiles() }
            } else if let loadError {
                VStack(alignment: .leading, spacing: 20) {
                    Text("Your library couldn’t open").font(.title.bold())
                    Text(loadError)
                    Text("Your saved files have been left in place. Free up storage if needed, then try again.")
                    Button("Retry", action: load)
                }
                .padding(24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(MeetingPalette.beige)
            } else {
                ProgressView("Opening your library…").task { load() }
            }
        }
    }
    private func load() {
        #if DEBUG
        // UI tests use an isolated in-memory library and never touch recordings or the microphone.
        if ProcessInfo.processInfo.arguments.contains("--feedback-ui-tests") {
            viewModel = PeachAppViewModel(dependencies: .preview(feedbackFixture: true))
            return
        }
        #endif
        do {
            let model = PeachAppViewModel(dependencies: try .live())
            try model.recoverLocalDraft()
            viewModel = model
            loadError = nil
        } catch { loadError = error.localizedDescription }
    }
}
