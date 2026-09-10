import Foundation
import Testing
@testable import Peach

struct CitationPresentationTests {
    private let meetingID = UUID()

    private func sources(_ count: Int) -> [ChatSource] {
        (1...count).map { number in
            let text = "Passage \(number)"
            return ChatSource(id: "passage-\(number)", meetingID: meetingID, meetingTitle: "Meeting",
                              section: "Transcript", timestamp: "00:\(number)", text: text,
                              revision: ChatSource.revision(of: text))
        }
    }

    @Test func savedAnswersOnlyShowCitedSourcesWithoutRenumbering() throws {
        let original = ChatMessage(isUser: false, text: "They changed course in 2006 [s9].", sources: sources(12))
        let saved = try JSONEncoder().encode(original)
        let restored = try JSONDecoder().decode(ChatMessage.self, from: saved)

        let citations = ChatCitationValidator.citedSources(in: restored.text, sources: restored.sources)

        #expect(citations.count == 1)
        let citation = try #require(citations.first)
        #expect(citation.number == 9)
        #expect(citation.source.id == "passage-9")
        #expect(restored.sources.count == 12)
    }

    @Test func repeatedReferencesAppearOnceAndKeepOriginalOrder() {
        let citations = ChatCitationValidator.citedSources(in: "First [s3], then [s1]. Again [s3] and [s1].", sources: sources(3))

        #expect(citations.map(\.number) == [1, 3])
        #expect(citations.map(\.source.id) == ["passage-1", "passage-3"])
    }

    @Test(arguments: ["[s0]", "[s4]", "[s999999999999999999999999999999]"])
    func invalidReferencesNeverBecomeButtonsAndFailValidation(_ invalid: String) {
        let text = "Supported point [s2], invalid point \(invalid)."
        let supplied = sources(3)

        #expect(ChatCitationValidator.citedSources(in: text, sources: supplied).map(\.number) == [2])
        do {
            _ = try ChatCitationValidator.validate(text, sources: supplied)
            Issue.record("An invalid source reference passed validation.")
        } catch AIError.message(let message) {
            #expect(message == "An answer referenced a source that was not supplied.")
        } catch {
            Issue.record("Unexpected validation error: \(error)")
        }
    }

    @Test func validationPreservesOriginalNumberingForPersistence() throws {
        let supplied = sources(3)
        let validated = try ChatCitationValidator.validate("The relevant detail [s3].", sources: supplied)

        #expect(validated == supplied)
        #expect(ChatCitationValidator.citedSources(in: "The relevant detail [s3].", sources: validated).first?.source == supplied[2])
    }

    @Test func followUpHistoryRemapsCitationsWithoutChangingSavedAnswers() {
        let original = ChatMessage(isUser: false, text: "The relevant detail [s7].", sources: sources(12))
        let current = [original.sources[6]]

        let context = ChatResponsePolicy.history([original], currentSources: current).joined()

        #expect(context.contains("The relevant detail [s1]."))
        #expect(!context.contains("[s7]"))
        #expect(original.text == "The relevant detail [s7].")
        #expect(original.sources.count == 12)
    }

    @Test func reorderedHistoryCitationsAreRewrittenInOnePass() {
        let original = ChatMessage(isUser: false, text: "First [s1], second [s2], first again [s1].", sources: sources(2))
        #expect(ChatCitationValidator.contextText(original, currentSources: Array(original.sources.reversed()))
                == "First [s2], second [s1], first again [s2].")
    }

    @Test func removedChangedAndUnrelatedSourcesCannotKeepActionableHistoryLabels() {
        let original = ChatMessage(isUser: false, text: "The detail [s1]. Invalid [s99].", sources: sources(1))
        var changed = original.sources[0]
        changed.text = "A revised detail"
        changed.revision = ChatSource.revision(of: changed.text)
        var duplicateText = original.sources[0]
        duplicateText.id = "another-passage"
        var otherMeeting = original.sources[0]
        otherMeeting.meetingID = UUID()

        for current in [[], [changed], [duplicateText], [otherMeeting]] {
            #expect(ChatCitationValidator.contextText(original, currentSources: current) == "The detail . Invalid .")
        }
        #expect(!ChatResponsePolicy.history([original]).joined().contains("[s"))
    }

    @Test func uncitedAnswersHaveNoSourceButtonsAndStillRequireEvidenceByDefault() throws {
        let supplied = sources(2)
        #expect(ChatCitationValidator.citedSources(in: "Hello!", sources: supplied).isEmpty)
        #expect(try ChatCitationValidator.validate("Hello!", sources: [], requiresSources: false).isEmpty)
        do {
            _ = try ChatCitationValidator.validate("An uncited meeting claim.", sources: supplied)
            Issue.record("A meeting answer passed validation without citing evidence.")
        } catch AIError.message(let message) {
            #expect(message == "The answer did not cite its sources.")
        } catch {
            Issue.record("Unexpected validation error: \(error)")
        }
    }
}
