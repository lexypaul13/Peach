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
