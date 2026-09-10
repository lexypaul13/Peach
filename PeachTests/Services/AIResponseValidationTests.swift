import Foundation
import Testing
@testable import Peach

struct AIResponseValidationTests {
    @Test func acceptsWrappedJSONAndResolvesShortReferences() throws {
        let id = UUID()
        let text = """
        <think>Preparing the response.</think>
        Here is the result:
        ```json
        {"summary":"Discussed {draft} revisions.","decisions":[],"actions":[{"title":"Send draft","owner":null,"deadline":null,"sourceIDs":["S1"]}]}
        ```
        """
        let result = try LocalMeetingGenerator.decode(text, sources: ["s1": id])
        #expect(result.actions[0].sourceIDs == [id])
        #expect(result.summary == "Discussed {draft} revisions.")
    }
    @Test func preservesTagsInsideSummaryText() throws {
        let result = try LocalMeetingGenerator.decode("{\"summary\":\"Discussed the </think> marker.\"}", sources: [:])
        #expect(result.summary == "Discussed the </think> marker.")
    }
    @Test func supportsSummaryWithoutInventingTasks() throws {
        let result = try LocalMeetingGenerator.decode("{\"summary\":\"A microphone test.\"}", sources: [:])
        #expect(result.actions.isEmpty)
        #expect(result.decisions.isEmpty)
    }
    @Test(arguments: [
        ("{\"summary\":[\"Topic one\"]}", "summary", "String"),
        ("{\"summary\":\"A discussion\",\"actions\":[{\"title\":\"Send draft\",\"sourceIDs\":\"s1\"}]}", "sourceIDs", "an array"),
        ("{\"summary\":\"A discussion\",\"decisions\":[{\"text\":\"Keep it simple\"}]}", "decisions.[0].sourceIDs", "missing"),
        ("{\"summary\":\"A discussion\",\"decisions\":[{\"sourceIDs\":[\"s1\"]}]}", "text", "missing")
    ]) func repairFeedbackIdentifiesInvalidField(_ example: (String, String, String)) {
        do {
            _ = try LocalMeetingGenerator.decode(example.0, sources: ["s1": UUID()])
            Issue.record("Expected invalid fields to fail validation")
        } catch {
            #expect(error.localizedDescription.contains(example.1))
            #expect(error.localizedDescription.contains(example.2))
        }
    }
    @Test func repairFeedbackDistinguishesInvalidJSONSyntax() {
        let response = "{\"summary\":\"First paragraph.\nSecond paragraph.\"}"
        do {
            _ = try LocalMeetingGenerator.decode(response, sources: [:])
            Issue.record("Unescaped newlines must be rejected")
        } catch {
            #expect(error.localizedDescription.contains("Escape quotes and paragraph breaks"))
        }
    }
    @Test func repairUsesQuotedDataAndRequiresDecisionSources() throws {
        let invalid = "{\"summary\":\"Discussed the design.\",\"decisions\":[{\"text\":\"Keep it simple\"}],\"actions\":[]}"
        let prompt = try LocalMeetingGenerator.repairPrompt(originalPrompt: "SOURCE PASSAGES: [s1] Keep it simple.",
            invalidResponse: invalid, reason: "The required field decisions.[0].sourceIDs is missing.")
        #expect(prompt.contains("Every decision and action MUST have a sourceIDs array"))
        #expect(prompt.contains("or remove that decision"))
        let quoted = try #require(prompt.components(separatedBy: "INVALID RESULT: ").last?.components(separatedBy: "\n").first)
        #expect(try JSONDecoder().decode(String.self, from: Data(quoted.utf8)) == invalid)
    }
    @Test func repairedDecisionsMustStillResolveToRealPassages() throws {
        let id = UUID()
        let result = try LocalMeetingGenerator.decode("{\"summary\":\"Discussed the design.\",\"decisions\":[{\"text\":\"Keep it simple\",\"sourceIDs\":[\"s1\"]}],\"actions\":[]}", sources: ["s1": id])
        #expect(result.decisions.first?.sourceIDs == [id])
    }
    @Test(arguments: [
        "{\"summary\":\"cut off",
        "<think>unfinished {\"summary\":\"not a result\"}",
        "{\"summary\":\"\"}",
        "{\"summary\":\"One\"} {\"summary\":\"Two\"}",
        "{\"summary\":\"Test\",\"actions\":[{\"title\":\"Task\",\"sourceIDs\":[\"s9\"]}]}",
        "{\"summary\":\"Test\",\"actions\":[{\"title\":\"Task\",\"sourceIDs\":[]}]}",
        "{\"summary\":\"Test\",\"actions\":\"none\"}"
    ]) func rejectsIncompleteOrUnsupportedResults(_ response: String) {
        #expect(throws: (any Error).self) { try LocalMeetingGenerator.decode(response, sources: ["s1": UUID()]) }
    }
}
