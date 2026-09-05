import Foundation

@MainActor
struct AppDependencies {
    let repository: any MeetingLibraryRepositoryProtocol
    let processor: any MeetingProcessingProtocol
    let dateProvider: any DateProviding
    let assistantService: any MeetingAssistantServiceProtocol

    static func live() -> AppDependencies {
        AppDependencies(repository: InMemoryMeetingLibraryRepository(), processor: TimedMockMeetingProcessor(), dateProvider: SystemDateProvider(), assistantService: MockMeetingAssistantService())
    }

    static func preview() -> AppDependencies {
        let meetings = MeetingMockData.recentMeetings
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
