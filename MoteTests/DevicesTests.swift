import Foundation
import Testing
@testable import Mote

@MainActor
@Suite struct DevicesTests {
    @Test func theSharedSecretStaysTheSameAndIsNotTheInstallToken() throws {
        let first = try #require(PersonIdentity.secret())
        #expect(first.count == 64)
        #expect(PersonIdentity.secret() == first, "made once, then read")
        #expect(first != InstallIdentity.token(), "one says which device, the other which person")
    }

    @Test func joiningIsOnlyMentionedWhenSomethingChanged() {
        let joined = PersonLink.note(for: .init(status: "joined", memories: 3, settings: 1))
        #expect(joined?.contains("3 memories") == true)
        #expect(PersonLink.note(for: .init(status: "first")) != nil)
        #expect(PersonLink.note(for: .init(status: "same")) == nil)
    }
}
