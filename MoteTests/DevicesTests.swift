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
        // Already together, but its screen only came across now.
        #expect(PersonLink.note(for: .init(status: "same", screen: 2))?.contains("2 parts of the screen") == true)
    }

    @Test func buttonsBesideTheConversationGoInThePanelsTopBar() {
        let history = Component(key: "history_list", type: "list", parent: "p", source: "chat.history")
        let export = Component(key: "export_button", type: "button", parent: "p", icon: "square.and.arrow.up", action: .init(kind: "exportChat"))
        let note = Component(key: "note", type: "text", parent: "p", text: "Hello")
        let memories = Component(key: "memory_list", type: "list", parent: "p", source: "memories.all")
        #expect(PanelView.barButtons(among: [history]) == [])
        #expect(PanelView.barButtons(among: [history, export]) == [export])
        #expect(PanelView.barButtons(among: [history, export, note]) == nil, "anything else and it is an ordinary list of sections")
        #expect(PanelView.barButtons(among: [memories, export]) == nil)
        #expect(PanelView.barButtons(among: [export]) == nil)
    }

    @Test func anExportReadsAsATranscript() {
        let zone = TimeZone(identifier: "America/Chicago")!
        let messages = [
            HistoryMessage(id: "1", role: "user", text: "What's this?", at: 1_794_800_000_000, model: nil, images: ["https://example.com/a.jpg"]),
            HistoryMessage(id: "2", role: "assistant", text: "A heron.", at: 1_794_800_005_000, model: "claude-opus-5-5", images: nil),
        ]
        let text = ChatExport.text(
            messages,
            name: "Pip",
            exported: Date(timeIntervalSince1970: 1_794_800_100),
            zone: zone,
            locale: Locale(identifier: "en_US")
        ) { $0.isFromPerson ? "You" : "Pip · Claude Opus 5.5" }
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        #expect(lines[0] == "Conversation with Pip")
        #expect(lines[1].hasSuffix("· 2 messages"))
        #expect(lines[2] == "")
        #expect(lines[3].hasPrefix("You · Nov 15, 2026"))
        #expect(lines[4] == "What's this?")
        #expect(lines[5] == "(1 picture)")
        #expect(lines[7].hasPrefix("Pip · Claude Opus 5.5 · "))
        #expect(lines[8] == "A heron.")
        #expect(!text.contains("example.com"), "picture addresses expire and are left out")
        #expect(ChatExport.fileName(Date(timeIntervalSince1970: 1_794_800_100), zone: zone) == "Mote conversation 2026-11-15.txt")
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
