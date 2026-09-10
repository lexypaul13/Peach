import Foundation

@MainActor
struct AppDependencies {
    let repository: any MeetingLibraryRepositoryProtocol
    let processor: any MeetingProcessingProtocol
    let dateProvider: any DateProviding
    let assistantService: any MeetingAssistantServiceProtocol

    var localStore: LocalLibraryStore? = nil
    var localFiles: LocalFileStore? = nil

    static func live() throws -> AppDependencies {
        let files = try LocalFileStore.live()
        let store = try LocalLibraryStore(url: files.root.appendingPathComponent("Library.store"))
        let repository = InMemoryMeetingLibraryRepository(snapshot: try store.load(), save: store.save, saveConversations: store.saveConversations)
        if let error = repository.lastError { throw error }
        return AppDependencies(repository: repository, processor: UnavailableMeetingProcessor(),
                               dateProvider: SystemDateProvider(), assistantService: UnavailableAIService(),
                               localStore: store, localFiles: files)
    }

    static func preview(feedbackFixture: Bool = false) -> AppDependencies {
        var meetings = MeetingMockData.recentMeetings
        if feedbackFixture {
            meetings[0].title = "Feedback test meeting"
            meetings[0].summary = (1...12).map { index in
                "Topic \(index). The team reviewed the proposed recording flow, discussed why clear feedback matters, and compared the options for making saved meeting content easier to read. The next step is to test the updated experience before deciding whether further changes are needed."
            }.joined(separator: "\n\n") + "\n\nEnd of detailed summary."
            meetings[0].personalNotes = ""
            meetings[0].actionItems = []
            meetings[0].transcript = (0..<40).map { index in
                TranscriptSegment(speaker: "Speaker 1", timestamp: "00:\(String(format: "%02d", index))", text: "Passage \(index + 1). " + String(repeating: "We discussed the next steps and the meeting agenda. ", count: 8))
            }
        }
        let folders = MeetingMockData.folders
        let contents = Dictionary(uniqueKeysWithValues: folders.enumerated().map { index, folder in
            (folder.id, index < meetings.count ? Set([meetings[index].id]) : [])
        })

        let snapshot = MeetingLibrarySnapshot(
            meetings: meetings,
            folders: folders,
            folderContents: contents,
            recentlyDeleted: []
        )

        return AppDependencies(
            repository: InMemoryMeetingLibraryRepository(snapshot: snapshot),
            processor: TimedMockMeetingProcessor(),
            dateProvider: SystemDateProvider(),
            assistantService: MockMeetingAssistantService()
        )
    }
}
