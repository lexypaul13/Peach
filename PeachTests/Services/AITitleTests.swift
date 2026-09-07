import Foundation
import Testing
@testable import Peach

struct AITitleTests {
    @Test func optionalTitleNeverRejectsValidSummary() throws {
        for field in ["", ",\"suggestedTitle\":null", ",\"suggestedTitle\":42", ",\"suggestedTitle\":{}", ",\"suggestedTitle\":\"   \"", ",\"suggestedTitle\":\"" + String(repeating: "x", count: 81) + "\""] {
            let result = try LocalMeetingGenerator.decode("{\"summary\":\"Saved summary\"" + field + "}", sources: [:])
            #expect(result.summary == "Saved summary")
            #expect(result.suggestedTitle == nil)
        }
    }
    @Test func titleIsNormalizedAndOlderResultsDecode() throws {
        let result = try LocalMeetingGenerator.decode(#"{"summary":"Summary","suggestedTitle":"  Planning   the launch  "}"#, sources: [:])
        #expect(result.suggestedTitle == "Planning the launch")
        let old = try JSONDecoder().decode(AIGeneratedResult.self, from: Data(#"{"summary":"Old summary","decisions":[],"actions":[]}"#.utf8))
        #expect(old.suggestedTitle == nil)
        #expect(try JSONDecoder().decode(AIGeneratedResult.self, from: JSONEncoder().encode(result)) == result)
    }
}
