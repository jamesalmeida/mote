import Foundation
import Testing
@testable import Mote

@Suite struct CanvasModelsTests {
    private func decode(_ json: String) throws -> CanvasState {
        try JSONDecoder().decode(CanvasState.self, from: Data(json.utf8))
    }

    @Test func decodesWhatTheServerSends() throws {
        let state = try decode("""
        {"components":[
          {"key":"history_panel","type":"panel","order":0,"text":"Chat History"},
          {"key":"history_list","type":"list","order":0,"parent":"history_panel","source":"chat","look":"messages"},
          {"key":"menu_button","type":"button","order":0,"slot":"topLeading","icon":"line.3.horizontal",
           "action":{"kind":"open","panel":"history_panel"}},
          {"key":"dark","type":"button","order":1,"slot":"trailing","icon":"moon",
           "action":{"kind":"set","key":"appearance","value":"dark"}},
          {"key":"quiet","type":"button","order":2,"slot":"trailing","label":"Quiet",
           "action":{"kind":"set","key":"speakReplies","value":false}},
          {"key":"pages","type":"slider","order":3,"slot":"bottom","bind":"pages"},
          {"key":"memories","type":"list","order":1,"parent":"history_panel","source":"memories","look":"rows",
           "row":{"title":"{text}"},"swipe":[{"label":"Forget","destructive":true,
           "action":{"kind":"run","command":"memory.forget","args":{"id":"{id}"}}}]}
        ],
        "settings":[
          {"key":"appearance","label":"Appearance","kind":"choice","value":"system","custom":false,
           "options":[{"value":"system","label":"Match the device"},{"value":"dark","label":"Dark"}]},
          {"key":"handsFree","label":"Keep listening","kind":"toggle","value":true,"custom":false},
          {"key":"pirateTalk","label":"Talk like a pirate","kind":"toggle","value":false,"custom":true},
          {"key":"pages","label":"Pages","kind":"number","value":120,"min":0,"max":400,"step":10,"custom":true}
        ],
        "sources":{"chat":{"title":"Conversation","empty":"Nothing said yet.","look":"messages"}}}
        """)

        #expect(state.components.count == 7)
        let button = try #require(state.components.first { $0.key == "menu_button" })
        #expect(button.kind == .button)
        #expect(button.canvasSlot == .topLeading)
        #expect(button.action?.kind == "open")
        #expect(button.action?.panel == "history_panel")
        #expect(state.components.first { $0.key == "dark" }?.action?.value == .string("dark"))
        #expect(state.components.first { $0.key == "quiet" }?.action?.value == .bool(false))

        #expect(state.settings.first { $0.key == "handsFree" }?.value == .bool(true))
        #expect(state.settings.first { $0.key == "appearance" }?.options?.count == 2)
        #expect(state.settings.first { $0.key == "pirateTalk" }?.custom == true)
        #expect(state.settings.first { $0.key == "pages" }?.value == .number(120))
        #expect(state.settings.first { $0.key == "pages" }?.max == 400)
        #expect(state.components.first { $0.key == "pages" }?.kind == .slider)
        let memories = try #require(state.components.first { $0.key == "memories" })
        #expect(memories.row?.title == "{text}")
        #expect(memories.swipe?.first?.action.args?["id"] == "{id}")
        #expect(state.sources?["chat"]?.look == "messages")
    }

    @Test func aNewerServerDoesNotBreakAnOlderApp() throws {
        // A type, slot, source and action this build has never heard of.
        let state = try decode("""
        {"components":[
          {"key":"weather","type":"chart","order":0,"slot":"floating","source":"weather.today",
           "action":{"kind":"runConnector","connector":"weather"},"somethingNew":{"nested":[1,2,3]}},
          {"key":"note","type":"text","order":1,"slot":"top","text":"Hello"}
        ],
        "settings":[{"key":"volume","label":"Volume","kind":"slider","value":"0.5","custom":false}]}
        """)

        #expect(state.components.count == 2, "unknown components still decode, so the rest of the canvas loads")
        let unknown = try #require(state.components.first { $0.key == "weather" })
        #expect(unknown.kind == nil)
        #expect(unknown.canvasSlot == nil)
        #expect(state.components.first { $0.key == "note" }?.kind == .text)
        #expect(state.settings.first?.kind == "slider")
    }

    @Test func survivesItsOwnDiskCache() throws {
        let original = try decode("""
        {"components":[{"key":"b","type":"button","order":0,"slot":"top","label":"Hi",
          "action":{"kind":"set","key":"handsFree","value":true}}],
         "settings":[{"key":"handsFree","label":"Keep listening","kind":"toggle","value":true,"custom":false}]}
        """)
        let restored = try JSONDecoder().decode(CanvasState.self, from: JSONEncoder().encode(original))
        #expect(restored == original)
    }

    @Test func historyDecodes() throws {
        let json = #"[{"id":"m1","role":"user","text":"Hi","at":1794721184214.5,"model":null},{"id":"m2","role":"assistant","text":"Hello","at":1794721185000,"model":"grok-4.7"}]"#
        let messages = try JSONDecoder().decode([HistoryMessage].self, from: Data(json.utf8))
        #expect(messages.map(\.isFromPerson) == [true, false])
        #expect(messages[1].model == "grok-4.7")
    }
}
