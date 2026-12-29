import Foundation
import Testing
@testable import HarborKit

@Suite struct PackedTests {
    @Test func givesBackWhatItWasGiven() throws {
        let json = try JSON(parsing: #"{"page":1,"results":[{"id":7,"title":"Élan \"x\"","vote":8.25,"none":null,"ok":true}]}"#)
        #expect(Packed(json).json?.serialized == json.serialized)
        #expect(Packed(.array([])).json?.array?.isEmpty == true)
    }
}
