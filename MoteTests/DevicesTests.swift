import Foundation
import SwiftUI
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

    @Test func aConversationOnItsOwnGetsTheWholePanel() {
        let sources = ["chat": SourceInfo(title: "Conversation", empty: "", look: "messages"), "memories": SourceInfo(title: "Memories", empty: "", look: "rows")]
        let chat = Component(key: "history_list", type: "list", parent: "p", source: "chat")
        let memories = Component(key: "memory_list", type: "list", parent: "p", source: "memories")
        let note = Component(key: "note", type: "text", parent: "p", text: "Hello")
        #expect(PanelView.standaloneList(in: [chat], sources: sources) == chat)
        #expect(PanelView.standaloneList(in: [chat, note], sources: sources) == nil, "beside anything else it is one section of a list")
        #expect(PanelView.standaloneList(in: [memories], sources: sources) == nil)
        var asRows = chat
        asRows.look = "rows"
        #expect(PanelView.standaloneList(in: [asRows], sources: sources) == nil, "the look decides, not the source")
    }

    @Test func aSharedConversationReadsAsATranscript() {
        let zone = TimeZone(identifier: "America/Chicago")!
        let rows = [
            SourceRow(id: "1", fields: ["speaker": .text("You"), "text": .text("What's this?"), "at": .date(Date(timeIntervalSince1970: 1_794_800_000)), "images": .pictures(["https://example.com/a.jpg"])]),
            SourceRow(id: "2", fields: ["speaker": .text("Pip · Claude Opus 5.5"), "text": .text("A heron."), "at": .date(Date(timeIntervalSince1970: 1_794_800_005))]),
        ]
        let text = ShareExport.text(
            rows, title: "Conversation with Pip", look: "messages", row: nil,
            exported: Date(timeIntervalSince1970: 1_794_800_100), zone: zone, locale: Locale(identifier: "en_US")
        )
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        #expect(lines[0] == "Conversation with Pip")
        #expect(lines[1].hasSuffix("· 2 messages"))
        #expect(lines[3].hasPrefix("You · Nov 15, 2026"))
        #expect(lines[4] == "What's this?")
        #expect(lines[5] == "(1 picture)")
        #expect(lines[7].hasPrefix("Pip · Claude Opus 5.5 · "))
        #expect(!text.contains("example.com"), "picture addresses expire and are left out")
        #expect(ShareExport.fileName("conversation", Date(timeIntervalSince1970: 1_794_800_100), zone: zone) == "Mote conversation 2026-11-15.txt")
    }

    @Test func anyOtherListSharesARowALine() {
        let rows = [
            SourceRow(id: "r1", fields: ["title": .text("Floss"), "list": .text("Home")]),
            SourceRow(id: "r2", fields: ["title": .text("Call Sam"), "list": .text("Work")]),
        ]
        let text = ShareExport.text(rows, title: "Reminders", look: "rows", row: .init(title: "{title}", subtitle: "{list}"))
        #expect(text.contains("• Floss · Home"))
        #expect(text.contains("• Call Sam · Work"))
        #expect(text.contains("2 items"))
    }
}

@Suite struct TemplateTests {
    private let zone = TimeZone(identifier: "America/Chicago")!
    private let locale = Locale(identifier: "en_US")
    private var event: SourceRow {
        SourceRow(id: "e", fields: [
            "title": .text("Dentist"),
            "start": .date(Date(timeIntervalSince1970: 1_794_844_800)), // 10:00 AM in Chicago
            "end": .date(Date(timeIntervalSince1970: 1_794_848_400)),
            "allDay": .bool(false),
        ])
    }

    @Test func fieldsAndFormatsAreFilledIn() {
        #expect(Template.render("{title}", event) == "Dentist")
        // iOS puts a narrow no-break space before AM.
        let range = Template.render("{start|time} – {end|time}", event, locale: locale, zone: zone)?.replacingOccurrences(of: "\u{202F}", with: " ")
        #expect(range == "10:00 AM – 11:00 AM")
        #expect(Template.render("plain words", event) == "plain words")
    }

    @Test func emptyFieldsLeaveNoTraces() {
        #expect(Template.render("{location}", event) == nil, "nothing to show, so no line at all")
        #expect(Template.render("{title} at {location}", event) == "Dentist")
        var allDay = event
        allDay.fields["allDay"] = .bool(true)
        #expect(Template.render("{start|time} – {end|time}", allDay) == "All day")
        #expect(Template.tidy("Thursday, November 26 · All day – All day") == "Thursday, November 26 · All day", "within a part of a longer line too")
    }

    @Test func aCountdownIsDrawnLive() {
        #expect(Template.countdown("{firesAt|countdown}") == "firesAt")
        #expect(Template.countdown("rings {firesAt|countdown}") == nil)
    }

    @Test func anActionTakesTheRowsValues() {
        let action = Component.Action(kind: "run", command: "memory.forget", args: ["id": "{id}"])
        let row = SourceRow(id: "m1", fields: ["id": .text("m1")])
        #expect(Template.fill(action, row).args == ["id": "m1"])
        let pick = Component.Action(kind: "set", key: "model", value: .string("{value}"))
        #expect(Template.fill(pick, SourceRow(id: "x", fields: ["value": .text("xai:grok")])).value == .string("xai:grok"))
    }

    @MainActor @Test func aRowValueTakesTheSettingsKind() {
        let pages = Setting(key: "pages", label: "Pages", kind: "number", value: .number(1))
        #expect(CanvasActions.value(.string("40"), for: pages) == .number(40))
        let quiet = Setting(key: "q", label: "Q", kind: "toggle", value: .bool(false))
        #expect(CanvasActions.value(.string("true"), for: quiet) == .bool(true))
    }

    @Test func datesKeepTheirOffset() {
        let date = Date(timeIntervalSince1970: 1_794_844_800)
        let text = SettingControl.text(from: date, zone: zone)
        #expect(text == "2026-11-16T10:00:00-06:00")
        #expect(SettingControl.date(from: .string(text)) == date)
    }

    @Test func theMiddleOfARowLinesUpWithTheOrb() {
        // Three buttons on the left and two on the right: the middle still gets
        // equal room either side of the orb's line (issue #5).
        #expect(CenteredRow.centerRoom(width: 800, leading: 156, trailing: 100, spacing: 12) == CGFloat(800 - 2 * 168))
        #expect(CenteredRow.centerRoom(width: 300, leading: 200, trailing: 0, spacing: 12) == 0)
        // The orb 45 pt right of the row's middle (a Duo in landscape, its status
        // bar down one side): equal room either side of the orb, inside the row.
        #expect(CenteredRow.centerRoom(width: 800, leading: 0, trailing: 0, spacing: 12, offset: 45) == CGFloat(2 * (400 - 45)))
        // A book-folded Duo: the orb in the middle of the right half. The field
        // keeps to that half without any rule of its own about folds.
        #expect(CenteredRow.centerRoom(width: 800, leading: 0, trailing: 0, spacing: 12, offset: 200) == 400)
    }

    @Test func aLongReplyStopsAboveTheBottomRow() {
        #expect(OrbView.captionRoom(orbBottom: 600, floor: 900) == CGFloat(900 - 600 - 14 - 12))
        #expect(OrbView.captionRoom(orbBottom: 600, floor: 620) == 44, "always room for a line or two")
        #expect(OrbView.captionRoom(orbBottom: nil, floor: 900) == .infinity)
    }

    @Test func aRangeIsWhichDaysAListShows() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Chicago")!
        let today = calendar.date(from: DateComponents(year: 2026, month: 11, day: 17, hour: 15))!
        let todayOnly = Component.DayRange(days: 1).interval(today: today, calendar: calendar)
        #expect(todayOnly.start == calendar.date(from: DateComponents(year: 2026, month: 11, day: 17)))
        #expect(todayOnly.end == calendar.date(from: DateComponents(year: 2026, month: 11, day: 18)))
        let march = Component.DayRange(from: "2027-03-01", days: 31).interval(today: today, calendar: calendar)
        #expect(march.start == calendar.date(from: DateComponents(year: 2027, month: 3, day: 1)))
        #expect(march.end == calendar.date(from: DateComponents(year: 2027, month: 4, day: 1)))
    }

    @Test func dayGroupsAndDaysOfARange() {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: .now)
        let rows = [
            SourceRow(id: "a", fields: ["start": .date(start.addingTimeInterval(3_600)), "title": .text("A")]),
            SourceRow(id: "b", fields: ["start": .date(start.addingTimeInterval(86_400 + 3_600)), "title": .text("B")]),
            SourceRow(id: "c", fields: ["title": .text("No date")]),
        ]
        let byDay = CalendarLook<EmptyView>.byDay(rows, calendar: calendar)
        #expect(byDay[start]?.map(\.id) == ["a"])
        #expect(byDay.values.flatMap { $0 }.count == 2, "a row with no start isn't placed")
        let end = calendar.date(byAdding: .day, value: 7, to: start)!
        #expect(CalendarLook<EmptyView>.days(from: start, to: end, calendar: calendar).count == 7)
    }

    @Test func overlappingThingsSitSideBySideOnATimeline() {
        let base = Date(timeIntervalSince1970: 1_800_000_000)
        let hour: TimeInterval = 3_600
        // 4–5 and 4:30–5:30 overlap; 5–6 follows the first; 6–8 is on its own.
        let slots = TimelineLayout.place([
            ("lo", base, base + hour),
            ("angel", base + hour / 2, base + hour * 1.5),
            ("dinner", base + hour, base + hour * 2),
            ("bedtime", base + hour * 2, base + hour * 4),
        ])
        #expect(slots["lo"] == .init(column: 0, columns: 2))
        #expect(slots["angel"] == .init(column: 1, columns: 2))
        #expect(slots["dinner"] == .init(column: 0, columns: 2), "takes the first column free again")
        #expect(slots["bedtime"] == .init(column: 0, columns: 1), "on its own, the full width")
        #expect(TimelineItem.color("#FF8000") != nil)
        #expect(TimelineItem.color("orange") == nil)
    }

    @Test func aPartTakesItsWideFormOnAWideScreen() {
        let gear = Component(key: "settings", type: "button", slot: "topTrailing", wide: .init(slot: "trailing"))
        #expect(gear.shaped(wide: false)?.slot == "topTrailing")
        #expect(gear.shaped(wide: true)?.slot == "trailing")
        let bar = Component(key: "bar", type: "stack", slot: "top", wide: .init(look: "column"), look: "row")
        #expect(bar.shaped(wide: true)?.look == "column")
        let camera = Component(key: "cam", type: "button", slot: "bottomTrailing", wide: .init(hidden: true))
        #expect(camera.shaped(wide: true) == nil)
        #expect(camera.shaped(wide: false) != nil)
    }

    @Test func talkingOverMoteNeedsToBeThePerson() {
        let saying = "The tides come from the moon pulling on the oceans."
        #expect(BargeIn.counts("wait", saying: saying, settled: true), "a cue word on its own")
        #expect(BargeIn.counts("no I meant tomorrow", saying: saying, settled: true))
        #expect(!BargeIn.counts("um", saying: saying, settled: true), "one stray word that isn't a cue")
        #expect(!BargeIn.counts("pulling on the oceans", saying: saying, settled: true), "Mote's own words leaking back")
        #expect(!BargeIn.counts("no wait", saying: saying, settled: false), "not before echo cancellation has settled")
        #expect(BargeIn.counts("what about the sun", saying: saying, settled: true))
    }

    @Test func anIconToggleShowsWhichWayItIs() {
        #expect(IconToggle.symbol(isOn: true, icon: "speaker.wave.2.fill", iconOff: "speaker.slash.fill") == "speaker.wave.2.fill")
        #expect(IconToggle.symbol(isOn: false, icon: "speaker.wave.2.fill", iconOff: "speaker.slash.fill") == "speaker.slash.fill")
        #expect(IconToggle.symbol(isOn: false, icon: "bell.fill", iconOff: nil) == "bell.slash.fill", "the slashed symbol when there is one")
        #expect(IconToggle.symbol(isOn: false, icon: "moon", iconOff: "not.a.symbol.at.all") == "moon", "a symbol this OS lacks falls back")
    }

    @MainActor @Test func theServerIsToldEverythingThisBuildCanDraw() {
        let can = Vocabulary.capability
        #expect(can["parts"]?.contains("slider") == true)
        #expect(can["sources"]?.contains("memories") == true)
        #expect(can["commands"]?.contains("photo.send") == true)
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
