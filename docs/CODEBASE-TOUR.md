# Codebase tour — Mote

> Engineering mental model + traps. Product: `DESIGN.md`. Visual: `DESIGN_LANGUAGE.md`. Start: `CLAUDE.md`.

> **Last updated:** 2026-11-18

## One-paragraph mental model

Mote is a native renderer for a UI tree the user builds by talking. The canvas, the orb and Safe Mode are fixed and native; everything else on screen is rows in Convex that the model wrote through tools. Three ideas hold it together: capabilities exist before UI, the model edits a stored component tree and never sends code, and Convex is the source of truth with a local cache for instant launch.

## Data flow

```
words:   tap orb → SpeechListener (on-device text)  ─┐
         text field / shortcut / Safe Mode ──────────┴→ Conversation → MoteBackend POST <site>/turn
         → Convex http.ts: prepareTurn (hash token → install + thread + undo batch → rate limit)
         → Agent.streamText → NDJSON text lines → SentenceSplitter → SpeechVoice queue (if speakReplies)
voice:   each sentence → MoteBackend POST <site>/speak → speech.ts (limits, voice setting) → OpenAI TTS
         → raw PCM streamed back → StreamedAudioPlayer; on any failure the phone's synthesizer says it
         → listen again (if handsFree)
screen:  tool call → mutation (layout.ts validates, changes.ts logs) → components / settings rows
         → canvas:get re-runs → MoteConvex stream → CanvasStore (+ disk cache) → SwiftUI redraws
touch:   control → CanvasStore.set (optimistic) → settings:setFromApp → same query → same redraw
phone:   tool call → device.askPhone queues a deviceActions row and polls → device:pending re-runs
         → PhoneBridge → PhoneTools (EventKit) → device:complete → the tool returns to the model
```

## Where things live

| Path | Why |
|------|-----|
| `project.yml` | XcodeGen source of truth. Edit this, then `xcodegen generate`; never hand-edit the `.xcodeproj`. |
| `Mote/App/MoteApp.swift` | Entry point; shows `CanvasView`. |
| `Mote/Features/Canvas/CanvasView.swift` | The canvas and the orb's gestures. |
| `Mote/Features/Canvas/OrbPhase.swift` | The conversation phases; each has exactly one orb look and one caption. |
| `Mote/Features/Canvas/OrbView.swift` | The orb as drawn: crossfade between looks, scale with the sound level, and what sits under it (Mote's words, else the phase or heard words, else a running timer). |
| `Mote/Features/Canvas/FoldAwareCenter.swift` | Centers content on the physical screen and moves it off an active Duo fold. |
| `Mote/Features/Conversation/Conversation.swift` | The voice loop state machine; owns the orb's phase; speaks every failure. |
| `Mote/Services/SpeechListener.swift` | On-device speech recognition (`SpeechAnalyzer`), adapted from Relay. |
| `Mote/Services/SpeechVoice.swift` | Speaks a queue of sentences: the server's neural voice, or the phone's synthesizer when that fails or is chosen. |
| `Mote/Services/StreamedAudioPlayer.swift` | Plays PCM as it arrives (`AVAudioEngine`); `drain()` reads the player clock instead of trusting callbacks. |
| `Mote/Services/PCMChunker.swift`, `AudioLevel.swift` | Bytes → samples across chunk boundaries; loudness as 0...1 for the orb. |
| `Mote/Services/AlarmCenter.swift` | Timers and alarms: AlarmKit fixed-date alarms, local notifications when alarms are refused. Also the app's notification delegate, so it passes a tapped routine on. |
| `Mote/Services/RoutineCenter.swift` | Routines: a title, a schedule and a prompt. Keeps the list, copies it to the server (`sync`), and schedules the phone's own notification to tap when the server can't deliver. |
| `Mote/Services/PushCenter.swift` | The device's push address, handed to the server; and the silent push that wakes the app so a routine running on the server can read the calendar or reminders. |
| `Mote/Services/LocationFinder.swift` | Where the phone is, one reading per question, with a place name from MapKit. |
| `Mote/Services/LiveActivityCenter.swift` | Starts, updates and ends Live Activities by key; the rules for what the model may ask for; `TimerStoppedIntent`. |
| `Shared/MoteActivityAttributes.swift` | The one Live Activity shape, compiled into the app and the widget. Changing it changes both. |
| `MoteScreen/` | The broadcast extension (`com.gsv.mote.screen`): `SampleHandler` receives the screen's frames from the system, `FrameKeeper` holds the latest one. Runs in its own process with very little memory. |
| `Shared/ScreenSignals.swift` | The messages between app and broadcast extension, and the Keychain record of the last uploaded frame. |
| `Mote/Services/ScreenShare.swift` | The app's side of screen sharing: whether it is on, the system sheet, asking for a frame. |
| `Mote/Services/Breadcrumbs.swift` | A persisted list of recent events, shown in Safe Mode, for the parts that only run on a phone away from a debugger. |
| `Mote/Services/AudioRoute.swift` | Turn-by-turn audio versus one session held open for listening and speaking both (companion mode). |
| `MoteShare/` | The share extension (`com.gsv.mote.share`): `ShareSession` reads what was shared and sends it, `ShareView` shows the note field and the reply. Compiles `MoteBackend`, `InstallIdentity`, `ConvexConfig` and `CanvasModels` from the app's sources. |
| `Shared/ImagePrep.swift`, `Shared/ShareText.swift` | Shrinking a picture to a JPEG with ImageIO (low memory, for the extension); how shared text and a note become one message. |
| `Mote/Features/Components/PickedPhoto.swift` | A photo chosen in the app, ready to send. |
| `MoteWidgets/` | The widget extension (`com.gsv.mote.widgets`): lock screen and Dynamic Island layouts. Takes its version and build number from the project-level settings. |
| `Mote/Services/SentenceSplitter.swift` | Cuts streamed text into chunks worth speaking. |
| `Mote/Services/PhoneTools.swift` | Everything Mote can do on the phone itself: calendar and reminders via EventKit (read, add, change, delete), and the entry points for timers and Live Activities. Access requested on first use. |
| `Mote/Services/PhoneBridge.swift` | Watches the server's request queue and runs each request once through `PhoneTools`. |
| `Mote/Services/MoteBackend.swift` | HTTP to Convex: the streamed turn (`/turn`), and touch changes (setting, undo, clear). |
| `Mote/Services/InstallIdentity.swift` | Anonymous Keychain secret; the app's only credential. |
| `Mote/Services/PersonIdentity.swift` | The secret a person's devices share through iCloud Keychain, and `PersonLink`, which presents it to the server so they get one Mote: the same screen, conversation, settings, memories and connections. |
| `Mote/Services/ConvexConfig.swift` | Debug → dev deployment, Release → prod. |
| `Mote/Models/CanvasModels.swift` | Swift mirror of the canvas JSON: components (any part), settings, and each source's title, empty text and default rows. Lenient on purpose: anything unknown decodes and is skipped. |
| `Mote/Services/CanvasStore.swift` | The screen as data: live query, disk cache, setting reads, optimistic setting writes. |
| `Mote/Services/MoteConvex.swift` | WebSocket client; `live(path)` turns a JSON-string query into a decoded stream. |
| `Mote/Features/Components/` | Renderer: `SlotsOverlay` (layout), `ComponentView` (one part, recursing into stacks), `SettingControl` (any control bound to a setting), `CanvasActions` (the six actions and the commands) + `PanelRouter`, `Vocabulary` (what this build can draw, sent with each turn). |
| `Mote/Features/Panels/` | `PanelView` (a panel: top bar, sections, lists, rows), `SourceList` (any source in any look, with tap and swipe), `TimelineLook` (hours, timed blocks with tints, overlaps, all-day rows and a now line; `TimelineLayout` is pure and tested), `DrawerOverlay` (panels that slide in from a side). |
| `Mote/Services/Sources.swift` | One provider per list source: live server queries (chat, memories), the phone (calendar, reminders, alarms) and the canvas (settings, models), all as rows of named fields. |
| `Mote/Services/RealtimeCall.swift` | A live speech-to-speech call (OpenAI or Grok, same protocol): WebSocket, microphone out, voice in, `ask_mote` handed to `turns:fromCall`. |
| `convex/realtime.ts` | Starts a live call: mints the provider's short-lived key and writes the session; saves what was said (`note`). |
| `Mote/Services/VoiceIO.swift` | The one audio engine: microphone in, Mote's voice out, voice processing on so the person can talk over Mote. `heldOpen` for a conversation or screen sharing; `release` otherwise. |
| `Mote/Features/Conversation/BargeIn.swift` | Whether words heard while Mote answers are the person talking over it. Pure. |
| `Mote/Services/PermissionCenter.swift` | Every permission Mote uses and its state (allowed, partly, off, not asked), read again when the app comes to the front; `request` asks or opens Settings. Behind the `permissions` source and the `get_permissions` tool. |
| `Mote/Services/Template.swift` | Fills `{field}` and `{field|format}` in row templates and actions. |
| `Mote/Services/ShareExport.swift` | Any source as a text file for the share sheet (the `share` action), and `Presenter`, which shows a share sheet, alert or confirmation over whatever is in front. |
| `Mote/Features/SafeMode/SafeModeView.swift` | Native escape hatch: undo, clear the screen, type to Mote, connections, status, `GSVBuildSection`. |
| `Mote/Features/SafeMode/ConnectionsSection.swift` | List, connect and disconnect outside services. |
| `Mote/Resources/` | Assets, generated `Info.plist`, entitlements, bundled `RELEASE-NOTES.md`. |
| `scripts/archive-testflight.sh` | TestFlight upload. |
| `convex/turns.ts` | The turn's brain: the prompt as a core plus one section per tool group, per-turn tools, `prepareTurn` (limits, model choice, routing mode, capability), `load_abilities` for held-back groups, `recordTurn`, and `send`, the one-piece action for the CLI and tests (`routing: "all" | "jev"` overrides the setting). |
| `convex/http.ts` | `POST /turn`: the same turn, streamed as NDJSON. `POST /speak`: one sentence as streamed audio. |
| `convex/speech.ts`, `convex/voices.ts` | Voice synthesis (limits, the request, the upstream call) and the voice list. The list is its own file because settings and speech import each other. |
| `convex/attachments.ts` | Pictures: the upload check, ownership, and the addresses a turn hands the model. |
| `convex/search.ts` | Web search as one tool for every model: a separate small request whose plain-text answer is all that enters the thread. |
| `convex/memories.ts` | What Mote remembers about a person: storing, forgetting, and choosing which memories go in the prompt. |
| `convex/route.ts` | Jev in front of a turn: the tool groups, the one call that asks about groups and memories, the record of each turn (picks, used, mode, tokens, timings), and `report`, which compares the two routing modes. |
| `convex/requests.ts` | Passing on what Mote couldn't do: the `request_feature` tool opens an issue in the repo named in Convex env, or comments on the one already open for the same request. |
| `convex/routines.ts` | Routines that run by themselves: the server's copy of each device's list, when each next runs (time-zone aware), the run itself (an ordinary turn on the `routine` surface) and the notification that carries the answer. |
| `convex/apns.ts` | Sending to Apple's push service (Node, HTTP/2, signed with the key in Convex env). |
| `convex/vocabulary.ts` | The registry: every part, look, source, format, action and command, the capability check, and the vocabulary text for the prompt. |
| `convex/layout.ts` | The vocabulary's rules as pure functions, read from the registry: `buildComponent` returns the row to store or a sentence saying what's wrong; `resolved` fills a list's defaults for the app. |
| `convex/migrations.ts` | One-time conversion of stored screens from the first vocabulary. Delete once every deployment is converted. |
| `convex/canvas.ts` | Component storage, the live `get` query, clear, and the Safe Mode mutations. |
| `convex/settings.ts` | Built-in setting definitions, added settings, value coercion. |
| `convex/changes.ts` | The undo log. **Every** write to `components` or `settings` goes through `writeComponent` / `writeSetting`. |
| `convex/connections.ts` | Outside services over MCP: add (lists and caches tools), list, remove, and the call a turn makes. |
| `convex/connectionRules.ts` | Pure rules: which addresses are allowed, slugs and tool names, what gets cached, how results become text. |
| `convex/device.ts` | The phone bridge: `askPhone` (queue + wait), the app's `pending` query and `complete` mutation. |
| `convex/history.ts` | The conversation for a list of the `chat` source. |
| `convex/identity.ts` | Token hashing and install lookup for public functions. |
| `convex/*.test.ts` | `npm test`. |
| `MoteTests/` | Swift Testing suite. Run: `xcodebuild test -project Mote.xcodeproj -scheme Mote -destination 'platform=iOS Simulator,id=<udid>'`. |
| `convex/models.ts` | `provider:model` resolution and the switchable catalog. |
| `convex/installs.ts` | Install lookup/creation by token hash; hands out the turn's undo batch. `join` is how a person's devices become one Mote (`identity.ownerOf` says whose screen, conversation, settings, memories and connections a device uses), and moves a joining device's own things across. |
| `convex/providers.ts` | `providers:listModels`: what each key can use; doubles as a key check. |
| `convex/convex.config.ts` | Mounts the agent (threads/messages) and rate-limiter components. |

## Invariants

1. Bundle ID `com.gsv.mote`.
2. The orb and Safe Mode are never part of the generated component tree and can never be removed by the model.
3. No provider key, connector credential or model call in the iOS binary or its extensions. All of it goes through Convex.
4. Generated UI is data rendered natively. No downloaded code, no web view fallback.
5. A connection's `authorization` never leaves the server: not in a public query, not in a tool result, not in the prompt.
6. Never write to `components` or `settings` with `ctx.db` directly; go through `convex/changes.ts`, or the change can't be undone.
7. Phone data is only ever read by `PhoneTools` (alarms through `AlarmCenter`). A new phone ability is a tool in `convex/turns.ts` that calls `askPhone`, a case in `PhoneTools.run`, and the usage string in `project.yml`.
8. Adding a part, source, look or command is an entry in `convex/vocabulary.ts` plus its renderer, provider or handler in the app (see `docs/DESIGN.md` → "Build the system, not the feature"). The prompt text, tool schema and rules come from the registry. The app tells the server what it can draw with each turn, so an older build is never offered something it would show as nothing.
9. Build number lives in `project.yml` in **two** places (project base and the `Mote` target). Bump both, then regenerate.

## Traps

- All audio goes through `VoiceIO`. A second `AVAudioEngine`, or `AVSpeechSynthesizer.speak`, plays outside the echo reference and Mote will hear itself while listening for interruptions.

- Anything centred on the canvas lines up on the orb's reported middle (`FoldAwareCenter.onCenterChange` → `SlotsOverlay.orbAxis`), never on its own idea of the screen's middle. The orb ignores the safe area and moves to one side of a fold; the slots sit in the safe area.

- ASC only lists registered bundle IDs.
- Portrait-only → upload 90474. All four orientations are declared; the app is universal (iPhone, iPad, Duo).
- `Info.plist` is regenerated by XcodeGen from `project.yml`. Add permission strings in `project.yml`, not the plist.
- `ThinkingOrbsKit` is not in any tagged gsv-ios-kit release yet; the package is pinned by commit. A fresh clone resolves it only while that commit stays reachable on the kit's remote.
- `ThinkingOrb` ships two tuned sizes (64 and 20). Use `displaySize:` to scale; `scaleEffect` rasterises it.
- The simulator has no on-device speech model, so tapping the orb there ends in a spoken error. Use the Debug launch argument `-moteDebugSay "text"` to run a turn without the mic.
- Live queries return JSON **strings**, decoded with `JSONDecoder`, to stay clear of ConvexMobile's number encoding.
- Undo batches come from `nextBatch`, never `Date.now()` alone: two changes in one millisecond would undo together (a test covers this).
- Never give the chat model a provider's built-in (provider-executed) tool. Its record in the thread is not portable: the next turn on another provider fails with "item not found". Wrap it as an ordinary tool, as `search.ts` does.
- `agent-device screenshot` does not capture the Dynamic Island; the T3 `device_screenshot` tool does. Reinstalling the app ends its Live Activities.
- In an expanded Dynamic Island, a live countdown wraps one character per line unless its width is pinned (`fixedSize` on a hidden widest-value text), and `maxHeight: .infinity` in a region makes the island as tall as it can go.
- An `AVAudioEngine` remembers the microphone's format from when it first looked. After the audio session's category or route changes, installing a tap on that engine aborts the app with an Objective-C exception Swift can't catch. Use `closeMicrophone(fresh: true)` (a new engine) across any such change; this crashed build `2026.11.15.3`.
- TestFlight crash reports the tester chose to send are readable: `GET /v1/apps/{id}/betaFeedbackCrashSubmissions`, then `/v1/betaFeedbackCrashSubmissions/{id}/crashLog` (`logText`).
- `-moteDebugPanel <key>` opens a panel at launch (Debug). Use it when UI automation's taps don't register on the canvas's glass buttons; buttons inside sheets and bars respond normally.
- A device's own rows are not where its things are once it has a `homeId`. Anything keyed by `installId` that belongs to the person must go through `identity.ownerOf`; only what belongs to the device (`deviceActions`, `routines`, `pushTargets`, `attachments`) uses the install directly.
- `-moteDebugCompanion YES` forces the held-open audio mode in the simulator; with `-moteDebugSay` and `-moteDebugSayAfter <seconds>` a turn can be run after minimizing the app.
- Companion mode exists because iOS suspends an app that lets go of audio in the background and won't let it start audio again from there. Anything that deactivates the session or stops the microphone engine while `Conversation.companion` is true ends the conversation silently.
- The app, the share extension and the broadcast extension must all name the same Keychain group (`keychain-access-groups` in each entitlements file, `AppIdentifierPrefix` in each Info.plist). Change one without the other and things shared to Mote arrive as a stranger.
- A share sheet's app row scrolls: a newly installed extension is usually off to the right, not missing.
- The iOS simulator denies AlarmKit permission instantly without showing a prompt, so only the notification fallback runs there.
- Drive `agent-device` from the repo directory; from another directory it reports the simulator as owned by a different workspace.
- A phone tool must do its waiting (permission prompts) in `PhoneTools.prepare`, not in `run`: `PhoneBridge` checks the request is still wanted between the two, which is what stops a timed-out request from being carried out after the model has already retried it.
- A phone request is only answered while the app is open; the tool waits up to 30 s (long enough for a permission prompt) and then tells the model the phone didn't answer.
- `SlotsOverlay` rows must contain a `Spacer` when their center is empty: an empty view with `maxWidth: .infinity` takes no space, and the corner buttons collapse into the middle.
- HTTP actions live on the `.convex.site` host, everything else on `.convex.cloud` (`ConvexConfig`).
- A reply can come in several steps (words, tool calls, more words). `http.ts` puts a line break between steps; without it the text runs together and the splitter can't find the sentence end.
- `AVSpeechSynthesizer` reports cancellations late. `SpeechVoice` tracks utterances by identity so an interrupted reply can't end the next one early.
- SwiftUI's `.inactive` scene phase includes permission prompts. Only `.background` stands the conversation down.
- ConvexMobile's simulator library is arm64 only, hence `EXCLUDED_ARCHS[sdk=iphonesimulator*] = x86_64`.
- In UI automation, a `Form` toggle only flips when the switch itself is tapped, and a menu picker only opens from its trailing label.
- A Release build talks to **prod** Convex. New backend code needs `npx convex deploy` before a TestFlight build that depends on it.
- History holds other providers' reasoning blocks; each provider SDK skips the foreign ones with a warning. Harmless, noisy in logs.
- The simulator can't be targeted by name from `xcodebuild` on this Mac; build with `-destination 'generic/platform=iOS Simulator'` and install the `.app`.
