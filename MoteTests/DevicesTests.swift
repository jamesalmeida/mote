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

@Suite struct PushTests {
    @Test func aRoutineIsHandedToTheServerInItsOwnTerms() {
        let weekdays = RoutineCenter.Routine(key: "brief", title: "Morning brief", prompt: "Tell them their day.", minuteOfDay: 480, weekdays: [2, 3, 4, 5, 6])
        let wire = RoutineCenter.wire(weekdays)
        #expect(wire["minuteOfDay"] as? Int == 480)
        #expect(wire["weekdays"] as? [Int] == [2, 3, 4, 5, 6])
        #expect(wire["at"] == nil)

        let daily = RoutineCenter.wire(.init(key: "d", title: "t", prompt: "p", minuteOfDay: 60))
        #expect(daily["weekdays"] == nil, "every day is said by leaving the days out")

        let once = RoutineCenter.wire(.init(key: "o", title: "t", prompt: "p", at: Date(timeIntervalSince1970: 1_800_000_000)))
        #expect(once["at"] as? Double == 1_800_000_000_000)
        #expect(once["minuteOfDay"] == nil)
        #expect(JSONSerialization.isValidJSONObject([weekdays, .init(key: "o", title: "t", prompt: "p", at: .now)].map(RoutineCenter.wire)))
    }

    @Test func aNudgedAppStaysAwakeOnlyAsLongAsItIsNeeded() {
        #expect(!PushCenter.canSleep(awakeFor: 3, quietFor: 100, busy: false), "requests may still be on their way")
        #expect(!PushCenter.canSleep(awakeFor: 12, quietFor: 2, busy: false), "it was asked something a moment ago")
        #expect(!PushCenter.canSleep(awakeFor: 12, quietFor: 100, busy: true), "it is in the middle of answering")
        #expect(PushCenter.canSleep(awakeFor: 12, quietFor: 7, busy: false))
        #expect(PushCenter.canSleep(awakeFor: 25, quietFor: 0, busy: true), "the system's patience runs out regardless")
    }

    @Test func theAddressIsSentAsHexAndTheRightServiceIsNamed() {
        #expect(PushCenter.hex(Data([0x00, 0xAB, 0x10, 0xFF])) == "00ab10ff")
        let development = "junk<key>aps-environment</key>\n\t\t<string>development</string>junk"
        let production = "junk<key>aps-environment</key>\n\t\t<string>production</string>junk"
        #expect(PushCenter.profileUsesSandbox(development))
        #expect(!PushCenter.profileUsesSandbox(production))
        #expect(!PushCenter.profileUsesSandbox("no such key"))
    }
}
