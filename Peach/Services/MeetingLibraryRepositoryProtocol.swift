import Foundation

@MainActor
protocol MeetingLibraryRepositoryProtocol: AnyObject {
    var snapshot: MeetingLibrarySnapshot { get }
    var lastError: LibraryOperationError? { get }
    var undoAction: LibraryUndoAction? { get }
    @discardableResult func restoreMeeting(id: UUID) -> Bool
    @discardableResult func permanentlyDeleteMeeting(id: UUID) -> Bool
    func purgeExpiredMeetings()
    @discardableResult func undoLastOperation() -> Bool

    func insertMeeting(_ meeting: Meeting)
    @discardableResult func renameMeeting(id: UUID, title: String) -> Bool
    @discardableResult func togglePin(id: UUID) -> Bool
    @discardableResult func deleteMeeting(id: UUID) -> Meeting?
    @discardableResult func addAttachment(_ attachment: MeetingAttachment, to meetingID: UUID) -> Bool

    @discardableResult func createFolder(name: String, detail: String, accent: FolderAccent) -> MeetingFolder?
    @discardableResult func renameFolder(id: UUID, name: String) -> Bool
    @discardableResult func deleteFolder(id: UUID) -> Bool
    @discardableResult func moveMeeting(id: UUID, to folderID: UUID) -> Bool
    @discardableResult func removeMeeting(id: UUID, from folderID: UUID) -> Bool
}
