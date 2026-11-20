# Mote Progress Tracker

> **Last updated:** 2026-11-18

> Bundle ID: `com.gsv.mote`

---

## Milestone status

| # | Milestone | Status |
|---|---|---|
| M0 | Foundation + archive script | ✅ |
| M1 | First TestFlight | ✅ |
| M2 | Talk | 🟡 works on a device (James, build .3); neural voice, live calls with OpenAI and Grok, talking over Mote and mute shipped |
| M3 | Build | ✅ shipped; general parts, calendar and timeline looks, temporary panels and permissions in `2026.11.17.1`–`2026.11.18.1` |
| M4 | Grow | ✅ shipped; Jev triage is the `toolRouting` setting (`all` or `jev`), with tool picks recorded and compared |
| M5 | Realtime voice | 🟡 OpenAI and Grok live calls shipped in `2026.11.17.3`; Gemini Live still to do |
| M6 | Device tools | 🟡 calendar and reminders (full editing, agenda/month/timeline views), timers and alarms (AlarmKit confirmed on a device), Live Activities, permissions list |
| M7 | Connections | 🟡 MCP over HTTP works; no data-bound components yet |
| M8 | Accounts | 🟡 one Mote across a person's devices via iCloud Keychain (`2026.11.15.6`); Sign in with Apple pending |

**Legend:** ✅ done · 🟡 in progress · ⏳ pending

---

## M0 — Foundation

- [x] Repo scaffold from `template-ios-docs`
- [x] XcodeGen project, bundle ID `com.gsv.mote`, team `WZRRA4NFBY`, build `2026.11.14.1`
- [x] Canvas + orb (four phases) + Safe Mode with `GSVBuildSection`
- [x] Placeholder 1024 opaque app icon; all four orientations; `ITSAppUsesNonExemptEncryption = false`
- [x] `scripts/archive-testflight.sh`
- [x] Docs chain
- [x] Debug build verified on simulator (iPhone 18 Pro, iOS 27.2)
- [x] Unsigned Release archive compiles

## M1 — First TestFlight

_Shipped: `2026.11.14.1` (first build), `2026.11.14.2` (universal: iPad + iPhone Duo), `2026.11.14.3` (talk, build, settings, calendar and reminders, connections), `2026.11.15.1` (natural voice, captioned orb, web search, timers and alarms, drawers), `2026.11.15.2` (Live Activities, calendar and reminder editing, captions of replies, keyboard fix, pictures, share sheet), `2026.11.15.3` (camera, screen sharing with conversation from other apps), `2026.11.15.4` (screen-sharing crash and background silence fixed, event log), `2026.11.15.5` (memory, location, routines that run by themselves and push the answer, memories and settings shared across devices, Jev in front of every turn, screen-sharing fixes), `2026.11.15.6` (one Mote across a person's devices, memories list, chat export, requests passed on), `2026.11.17.1` (component vocabulary as general parts, prompt caching), `2026.11.17.2` (permissions list, icon toggle, rows centred on the orb, issues filed on request), `2026.11.17.3` (live calls with OpenAI or Grok, talking over Mote, muting mid-answer, wide-screen layouts), `2026.11.17.4` (calendar views, temporary panels shown again from history, microphone setting, one voice on calls), `2026.11.18.1` (day timeline)._

- [x] Initial commit `9b60143`; private GitHub repo `jamesalmeida/mote`
- [x] Register App ID `com.gsv.mote` (name "Mote", registered 2026-11-14 via ASC API; no capabilities enabled yet)
- [x] Create ASC app — listing name "Mote AI", SKU `mote-ios`, Apple ID `6835010483`; filled into `docs/TESTFLIGHT-RELEASE.md`, `CLAUDE.md`, `scripts/archive-testflight.sh`
- [x] `bash scripts/archive-testflight.sh --archive-only` (signed rehearsal)
- [x] `bash scripts/archive-testflight.sh --confirm` — build `2026.11.14.1` uploaded 2026-11-14
- [x] James added as internal tester; build installed (confirmed on iPad 2026-11-14)
- [x] Universal app: native on iPad and iPhone Duo; fold-aware orb (verified on simulators: iPad Pro 11", Duo open / half-open / closed)

## M2 — Talk (code complete, not yet on TestFlight)

- [x] Convex project `mote` in team `gsv`; five keys set on dev + prod; backend deployed to both
- [x] `turns:send`: words in, spoken-style reply out, stored in the install's agent thread
- [x] Four providers behind `provider:model` (Anthropic, OpenAI, xAI, Google), each run through a real turn on dev
- [x] Switch models by voice; choice persists per install (now the built-in `model` setting, changed with `set_setting`)
- [x] Anonymous install identity (Keychain secret, stored hashed); per-install + global rate limits; 40 s timeout; fallback to the default model
- [x] App: on-device speech recognition → server → system speech synthesis; orb phases driven for real; failures spoken
- [x] Verified in the simulator: typed test turn end to end (~3 s), spoken error path, Safe Mode status
- [ ] **Not verified: the microphone path on a real device.** The simulator has no on-device speech model ("No compatible on-device speech audio format"), so listening, end-of-speech detection and the hands-free loop are untested
- [ ] Not verified: how the system voice sounds; Jev key (set, unused until M4)

## M3 — Build (code complete, not yet on TestFlight)

- [x] `components` table and the vocabulary: button, panel, list, text, textInput, setting; eight canvas slots; five button actions
- [x] Model tools: `set_component`, `remove_component`, `clear_screen`, `undo_last_change`; invalid requests come back as fixable errors
- [x] Native renderer: glass controls in slots around the orb; panels as sheets; live lists for chat history, all settings, and models
- [x] Live `canvas:get` subscription (components appear mid-turn) + disk cache (layout drawn at launch before the network answers)
- [x] Unknown component types / slots / actions from a newer server are ignored, not fatal
- [x] Verified in the simulator: the original request ("hamburger menu top left → chat history") end to end, relaunch from cache, all four providers building UI, Duo open / half-open / closed

## M4 — Grow

- [x] Built-in settings with no UI until asked for: `model`, `appearance`, `handsFree`, `speakReplies`, `assistantName`; the app honours the middle three, the server the other two
- [x] Settings the person adds (`add_setting`): shown to the model every turn, so they act as preferences
- [x] Typed input (`textInput` component) and shortcut buttons (`sendMessage` action) run a turn without the microphone
- [x] Undo log (`changes`) covering components **and** settings, one batch per request; Safe Mode can undo and clear without the model
- [x] 40 backend tests (`npm test`): layout rules, undo, settings, install isolation, the phone request queue, connection rules
- [x] 14 Swift tests (`MoteTests`): sentence splitting for speech, lenient canvas decoding, cache round trip, date parsing, the local-time string
- [x] Streamed replies (`POST /turn`): speech starts at the first sentence. Simulator timing: first words after ~1.7 s on a four-sentence answer
- [x] Safe Mode typing fallback with the reply shown as text; time-to-first-words in Status; history labelled per model
- [x] `preparing` orb phase until the microphone is really open
- [x] Jev: in front of every turn since 2026-11-15 (see "Memory, location, routines and Jev"). Routing chat to a cheaper model was measured and rejected (Opus first words 1.4 s vs Haiku 1.0 s); the old note that a triage call cost more than that was not a measurement of Jev and was wrong
- [ ] Not verified on a real device: everything touch-related was driven through the simulator's accessibility layer

## Build `2026.11.15.1` — after the first device session

Feedback from the first real-device session (2026-11-15): the orb changing shape on every tap was confusing, and the system voice was "super robotic". Both addressed, plus three roadmap items.

- [x] **Orb**: one look per phase (`OrbPhase.orbState`), crossfaded; `preparing` is the listening look faded; scales with the microphone or output level (`AudioLevel`); a caption under it names the phase and shows the words heard while listening (`OrbView`). Setting `statusText` turns the caption off
- [x] **Neural voice**: `POST /speak` (`convex/speech.ts`) streams one sentence as 24 kHz PCM from OpenAI `gpt-4o-mini-tts`; `StreamedAudioPlayer` plays it as it arrives; the next sentence is fetched while the current one plays. Setting `voice` (eight voices + `system`). Falls back to `AVSpeechSynthesizer` per reply when the endpoint fails. Simulator: first sound 0.6–1.2 s after the sentence is ready
- [x] **Web search**: one `web_search` tool for every model (`convex/search.ts`), run as a separate Haiku request with Anthropic's search tool. Provider-native search was tried first and rejected: its records in the thread broke the next turn on a different provider
- [x] Text before a tool call is flushed with a line break when the call starts, and the app speaks up to a line break at once ("Let me check." is heard during the search)
- [x] **Drawers**: panel `style` = `sheet` | `drawerLeading` | `drawerTrailing` (`DrawerOverlay`); half-width on an open Duo
- [x] **Timers and alarms**: `AlarmCenter` schedules a fixed-date AlarmKit alarm (alert only, so no Live Activity or widget target is needed); falls back to a local notification when alarms are refused. Tools `start_timer`, `set_alarm`, `get_timers_and_alarms`, `cancel_timer_or_alarm`; list source `alarms.all`; countdown under the resting orb
- [x] 51 backend tests, 32 Swift tests
- [x] AlarmKit confirmed on a device by James (2026-11-15). The iOS 27.2 simulator still answers the permission request with an immediate denial, so only the notification fallback runs there
- [ ] **Not verified by ear:** the neural voice. Audio was confirmed by level metering at the mixer (peak ~0.8) and by playback length, not by listening
- [ ] Not verified on a device: the level-driven orb motion, listen → speak → listen with the new audio engine, a route change mid-reply
- [ ] No repeating alarms, no pausing a timer

## Live Activities (shipped in `2026.11.15.2`)

James confirmed on build `2026.11.15.1` (2026-11-15): the timer rings through AlarmKit on a real phone, the voice is good enough for now, captions and drawers work. He asked for Live Activities next.

- [x] Widget extension target `MoteWidgets` (`com.gsv.mote.widgets`), sharing `Shared/MoteActivityAttributes.swift` with the app; `NSSupportsLiveActivities`
- [x] One activity shape: title, optional second line, SF Symbol, and either a countdown or a percentage. Lock screen, Dynamic Island compact / minimal / expanded
- [x] Timers get one automatically (`AlarmCenter` → `LiveActivityCenter.showTimer`); ended on cancel, on the next refresh after ringing, and by `TimerStoppedIntent` when Stop is tapped on a ringing AlarmKit timer
- [x] Asked-for activities: tools `set_live_activity` (create or merge-update by key), `end_live_activity`, `get_live_activities`; three at once; eight-hour ceiling
- [x] Verified in the simulator (iPhone 18 Pro): compact and expanded island, lock screen, the system's first-time allow prompt, update in place, a countdown to a clock time, a timer finishing with the app in the background
- [x] 59 Swift tests, 57 backend tests
- [ ] **Not verified: `TimerStoppedIntent`** (needs AlarmKit, which the simulator refuses). If it doesn't run, a finished timer's activity shows "Done" until Mote is next opened
- [ ] Not verified: the percentage layout by eye, iPad lock screen, StandBy
- [ ] An activity can't update itself: no push token, so nothing changes unless the person tells Mote while it is open. Following a delivery or a score needs ActivityKit push from the server

## Captions and the keyboard (shipped in `2026.11.15.2`)

Reported by James from an iPad on build `2026.11.15.1`: the keyboard stayed up after sending and tapping the canvas didn't close it; nothing on the main screen showed what Mote had said; and Mote, asked to fix either, could do neither.

- [x] The keyboard closes on send and on a tap on the empty canvas or the orb
- [x] Setting `captions` (on by default): the sentence being spoken shows under the orb, following the player's clock so a sentence fetched ahead isn't shown early; with `speakReplies` off the whole reply shows, for a reading time of 0.45 s a word (6–60 s)
- [x] The model is told about captions and about the keyboard, so it stops offering workarounds
- [x] Verified in the simulator (iPhone): tap-away, send, spoken captions sentence by sentence, a silent three-sentence reply. 52 Swift tests
- [ ] Not verified on an iPad, where it was reported

## Memory, location, routines and Jev (shipped in `2026.11.15.5`)

Asked for by James on 2026-11-15, with questions about how Jev should route a turn.

- [x] **Memory** (`convex/memories.ts`): short facts per install, up to 300. Tools `remember`, `forget_memory` (one, or all), `search_memories`. Listed in the prompt every turn with their ids. The model saves when asked and when told something lasting, and says so
- [x] **Jev in front of every turn** (`convex/route.ts`): one System One call asks which of twelve tool groups and which memories the message needs. Measured from Convex: 45 to 120 ms with sixty memories. Past forty memories its answer chooses what is shown (the newest eight always are); a 600 ms wait, then the newest forty instead
- [x] **Tool picks are recorded, not acted on**: the `routing` table keeps Jev's picks beside the groups whose tools the turn called. `npx convex run route:report` gives latency and `wouldHaveMissed`. First seven turns on dev: median 101 ms, no misses, six groups picked a turn at the 0.2 bar, so the bar would need raising for withholding to save much
- [x] A test fails if a tool is added without a group
- [x] **Location** (`LocationFinder`, `get_location`): when-in-use only, one reading per question, reverse-geocoded with MapKit. Coordinates rounded; approximate-only permission is said to the model
- [x] **Routines** (`RoutineCenter`, `set_routine` / `remove_routine` / `get_routines`): daily, chosen days, or once. A local notification at the time; tapping it hands Mote the prompt as a message beginning "Routine:". Stored on the phone. Twenty at most, forty scheduled notifications
- [x] Verified in the simulator (iPhone 18 Pro) against dev: two facts remembered and then used unprompted in a later answer ("for you and Dana… it's vegetarian"); "where am I" after the permission prompt ("San Francisco City Hall, on Van Ness"); a one-off routine notified on the minute and, tapped, read the reminders and answered. 78 backend tests, 80 Swift tests
- [ ] Not verified: a routine tapped while Mote is closed (the delegate is set in `MoteApp.init` for this); repeating schedules firing on later days; location on a device; Jev on production
- [x] The limit that a routine does nothing until tapped is gone where push works; see the next section
- [ ] Limit: no screen for reviewing memories yet; ask Mote

## Routines that run by themselves (shipped in `2026.11.15.5`)

James supplied the APNs key on 2026-11-15 (key id `28HDSUZNC2`, team-scoped, sandbox and production; an existing key renamed "GSV").

- [x] Key stored in Convex env on dev and prod as `APNS_KEY` (base64 body), `APNS_KEY_ID`, `APNS_TEAM_ID`. Apple accepted it on both the sandbox and the live service (a made-up device token came back `BadDeviceToken`, not an auth error)
- [x] `convex/apns.ts`: one Node action that signs a provider token and posts over HTTP/2. Reports `gone` when Apple no longer knows a device
- [x] App registers for push at launch (`AppDelegate`, `PushCenter`), sends the address with which of Apple's two services issued it (`routines:register`). Entitlement `aps-environment`, background mode `remote-notification`
- [x] The phone's list of routines is copied to the server on every change and each time the app comes forward (`routines:sync`). The server answers whether it will deliver; if so the app removes its own notifications so nothing arrives twice, and if not they stay
- [x] `convex/routines.ts`: next run worked out in the phone's time zone (tested across both clock changes and a half-hour zone), lined up with the scheduler, started 8 s early. The run is an ordinary turn on a new `routine` surface, stored in the conversation; the answer is the notification body. If the turn fails, the notification is the old one to tap
- [x] Calendar and reminders during a run: a silent push wakes the app, which answers the phone queue for up to 25 s (`PushCenter.woken`). The turn waits 15 s for the phone and, once it has failed to answer, stops asking
- [x] The model is told by `set_routine` and `get_routines` which way a routine will be delivered, and says so
- [x] Verified in the simulator against dev over Apple's real sandbox service: a one-off routine set by asking, app sent to the background, and at its minute a banner "Reminder count: Your reminders list is clear. You have no open reminders." The server's log of phone requests shows `reminders.list` answered during the run
- [ ] Not verified: on a real device, and on the live (TestFlight) push service; a run while the app has been swiped away (the silent push won't wake it, so phone data will be missing); repeating routines on later days
- [ ] Limit: location can't be read in the background. Live Activities don't update by push yet
- [ ] Limit: routines are per device, so the same routine made on iPhone and iPad runs twice

## Memories and settings across a person's devices (shipped in `2026.11.15.5`)

Asked for by James on 2026-11-15: "Can we sync memories and settings via iCloud for multiple devices?"

- [x] iCloud carries one thing, a random secret, and the server does the rest. `PersonIdentity` keeps the secret in the Keychain marked synchronizable, so iCloud Keychain takes it to the person's other devices. No iCloud capability, container or entitlement is involved, so signing is unchanged
- [x] `installs:join` (`convex/installs.ts`): the app presents the secret at launch and whenever it changes. The first device to present it becomes the home (`people` table, hash only); each later one gets `homeId` and from then on reads and writes the home's memories and settings (`identity.ownerOf`). Its own are moved across: memories combined without duplicates, settings kept only where the home had none
- [x] In this build the screen, the conversation, the undo log and requests to the phone stayed with each device (changed since: see "One Mote across a person's devices")
- [x] Two devices that each made a secret before iCloud had carried either across end up together once iCloud settles on one (covered by a test)
- [x] Verified on dev with two made-up devices and a real model: a fact and the assistant's name set on one were known on the other, and forgetting on the second removed it for both. In the simulator the app checked in at launch
- [ ] Not verified: iCloud Keychain actually carrying the secret between two real devices. Needs the iPhone and iPad on the same build
- [ ] Limit: needs iCloud Keychain on. Without it a device stays on its own, silently
- [ ] Later: Sign in with Apple would attach to the same `people` row for someone without iCloud Keychain

## Timeline look (shipped in `2026.11.18.1`)

- [x] A `timeline` list look for any rows with a time: row template parts `at` and `until` (each one date field; default `{start}`, `{end}`) and `tint` (#RRGGBB or a field; the calendar source now has each calendar's `color`). Hours down the side, blocks tinted with a bar, overlapping rows side by side (`TimelineLayout.place`, tested), all-day rows along the top, a red now line with the time. Several days: a timeline per day. One day of the `calendar` look draws as a timeline. Alone in a panel it fills it and opens at now (or the first thing on); beside other parts, only the hours that matter. Modelled on James's Planner example
- [x] Found while testing: a left-over temporary panel cleared at launch was also marked seen, so a new one under the same key didn't open; left-over ones now have their own set, ignored only until they are gone. The scroll target was placed by offset, which scrolling ignores; it is now laid out at its height
- [x] Verified on the simulator: five events with two overlapping, side by side; the now line; opening at now. 165 server tests, 103 app tests

## Calendar views, temporary panels, the microphone setting, and one voice on calls (shipped in `2026.11.17.4`; issues #11–#15)

- [x] #12/#13: the call instructions described Mote as a separate helper behind `ask_mote`. Now the voice is the assistant (by its name), speaks of everything in the first person, and never mentions a tool, another model or a hand-off; its one tool is `act`, described as its own abilities; `turns:fromCall` replies in the first person. The app forwards whichever function the session defines. Probed against both providers and through Claude on dev: "One sec, I'm adding that now", "I added a star button…", "I've filed that as an issue…"
- [x] #14: a built-in `microphone` setting ("Mote can hear you"). Off, `MicrophoneTap` hands sound to nobody, for every way Mote listens (conversation or call), without ending either; the orb says "Microphone off" while listening. The model built a mic / mic.slash icon toggle bound to it from James's words
- [x] #11/#15, as general parts: ranged list sources (`range: { from, days }`; one `calendar` source replaces `calendar.today` and `calendar.upcoming`, converted by `migrations:rangeCalendars`); a `calendar` list look for any source with a `start` (an agenda grouped by day up to a week, a month grid beyond, tapping a day shows its rows), with its own default row; and temporary panels (`temporary: true`) that open by themselves, need no button, and are removed when closed (`canvas:dismissFromApp`); left-over ones are cleared at launch. Verified on the simulator: "this month" opened a month grid, tapping the 26th showed Thanksgiving, closing removed the panel from the server; "November 24 to 30" opened a week by day; a panel left open across a relaunch was cleared
- [x] Shown again from the history: a closed temporary panel is kept (`shown`: its components and when it was made); `history:list` attaches it to the first answer after it (`attachShown`); the history draws a chip under that answer, and a tap (`canvas:showAgainFromApp`) puts the panel back, temporary, with live data. A panel put back remembers its record (`shownFrom`), so closing it again keeps nothing new. Verified on the simulator: chips under the week and December answers; tapping December reopened the month grid; closing it again added no record
- [x] 163 server tests, 102 app tests

## Live calls with OpenAI or Grok (shipped in `2026.11.17.3`; issue #10, part C)

- [x] `voiceMode` setting: standard, openai, grok. Tapping the orb in openai or grok starts a `RealtimeCall`; tapping again hangs up
- [x] `realtime:session` mints a short-lived client key (OpenAI `/v1/realtime/client_secrets` with the session's model and voice; xAI `/v1/realtime/client_secrets` with `expires_after`) and returns the URL, WebSocket subprotocols and the `session.update` to send. Provider keys stay on the server. Models: `gpt-realtime-2.1` (voice marin) and `grok-voice-latest` (voice eve), overridable with `OPENAI_REALTIME_MODEL` / `XAI_REALTIME_MODEL`
- [x] The voice model has one tool, `ask_mote`; the app runs it as `turns:fromCall`, a normal turn on the person's model with every tool (surface "call", which isn't saved separately). Both sides of the call are saved with `realtime:note`
- [x] Audio through `VoiceIO` (24 kHz PCM16 both ways), so echo cancellation and talking over the voice work as in part A; `input_audio_buffer.speech_started` stops what is already queued
- [x] Verified against both providers from the Mac with the server's real session: each said "one sec", called `ask_mote` with the request, and spoke the result. On the simulator (OpenAI): a call connected, two typed requests went through `ask_mote` to Claude, a heart button was built, and the call's lines were saved to the conversation. 155 server tests, 100 app tests
- [ ] Not verified: speaking into a call on a real device, Grok from the app, and cost per minute

## Muting mid-reply, and layouts for wide screens (shipped in `2026.11.17.3`; issues #8, #9)

- [x] #8: a reply decided once, at its start, whether to speak. Now each sentence is spoken or shown as text as it arrives, by whether speech is on at that moment, so voice is only made while it can be heard (James: no paying for audio nobody hears). Muting mid-answer sets the player's volume to zero: what was already made into speech plays out silently with its captions in step, then the rest shows as text. Unmuting speaks from the next sentence. `CanvasStore.whenSettingChanges` tells the conversation when the setting changes (a control here, or another device). While muted the captions show whatever the captions setting says. Verified on the simulator both ways. Note: an answer usually arrives faster than it is spoken, so muting late tends to leave little as text, and unmuting after the whole answer has arrived starts the voice with the next answer
- [x] #9: any part can have a `wide` form (another slot, another look, or hidden) used when the canvas is wider than tall. `CanvasStore.isWide` is set in one place from the canvas's own size; every placement lookup goes through `Component.shaped(wide:)`. The model built "top-right buttons into a column down the right in landscape" from James's words; checked on the simulator with `-moteDebugWide YES`
- [x] 153 server tests, 100 app tests

## Talking over Mote (shipped in `2026.11.17.3`; issue #10, part A)

- [x] `VoiceIO`: one audio engine for the microphone and everything Mote says, with voice processing (echo cancellation) on the input. Echo cancellation only works when the played audio goes through the same voice-processing unit, so the three separate paths (listener's engine, the neural voice's engine, `AVSpeechSynthesizer` playing on its own) are now one. The phone's voice renders to buffers (`AVSpeechSynthesizer.write`) and plays through the same player. The engine is rebuilt on a route change and tells its users (`whenRebuilt`). The voice ramps up for 200 ms while echo cancellation settles
- [x] `AudioRoute`: one session, `.playAndRecord` / `.voiceChat`, speaker, mixing with other audio
- [x] `Conversation`: a conversation keeps the microphone open while Mote thinks and speaks (`converse`, `sendReply`). Words heard during an answer interrupt it (`BargeIn`: two words, or a cue word like "wait"; not Mote's own sentence leaking back; not before echo cancellation has settled; never where voice processing couldn't start). Words heard while it is still thinking are sent with the original message as a correction. Screen sharing is the same conversation, held in the background
- [x] Simulator: replies speak through the new engine (thinking → speaking → idle); starting a conversation fails as before for want of a speech model, with no crash. 99 app tests
- [ ] Not verified on a device: echo cancellation, talking over Mote, corrections, the microphone indicator while a typed reply is spoken (the engine has the microphone too), Bluetooth headsets, and screen sharing on the new engine. Needs TestFlight

## Rows centred on the orb, and captions above the bottom row (shipped in `2026.11.17.3`)

- [x] Still off centre on James's iPhone Duo in landscape after `2026.11.17.2`. Root cause: two places each worked out "the middle" (the orb from the physical screen or the fold's usable side, the slots from the safe area). Now there is one: `FoldAwareCenter` reports where it put the orb (`onCenterChange`), and `SlotsOverlay` lines the top and bottom centers up on that line (`CenteredRow.centerOffset`), with equal room either side up to the nearer corner. The book-fold special case (`centerWidth`, `centerBesideTrailing`) is gone: centring on the orb keeps the field on its page by itself. The generated vocabulary tells the model the rule. (A first attempt recomputed the screen's middle from safe-area insets, a second copy of the orb's maths; replaced, at James's request, by this.)
- [x] A long caption ran behind the bottom row. `SlotsOverlay` reports where the bottom row starts (`canvasFloor`); the caption gets the room between the orb and it, shows whole when it fits, and otherwise scrolls, anchored at the newest words, with the top faded
- [x] Verified on the Duo simulator (portrait; the simulator's screenshots don't rotate, so the lopsided landscape case is covered by a unit test): a 200-word answer stops above the message field and scrolls
- [x] 98 app tests

## Middle of a row centred under the orb (shipped in `2026.11.17.2`; issue #5)

- [x] A row's middle slot was centred in the space the corners left, so three buttons on the left and two on the right pushed it right, and a button in one bottom corner pushed the message field the other way. `CenteredRow` now centres it on the screen and gives it equal room either side of the wider corner; on a book-folded Duo it still sits against the trailing corner, on the orb's page
- [x] Verified on the iPad simulator: the top-centre button moved from 23 pt right of centre to centre; the message field stays centred alone and with a camera button in the bottom-right corner
- [ ] Not reproduced: the field "left of centre when alone" in #5. Alone in its row it measured centred in portrait and landscape; on an iPhone the trade-off is a narrower field when a corner holds a button

## Filing issues on request (shipped in `2026.11.17.2`)

- [x] Mote told James a request it had filed (#5) was "not a GitHub issue" because it had no GitHub connection. Its instructions never said where requests go. Now the tool's result (`filedAs`) and the prompt say it is an issue in Mote's GitHub repository, needing no connection on the person's side. Mote still just says it passed it on to the people who make Mote, mentions GitHub only if asked, and never denies it (James, 2026-11-17). It is also for "file an issue", bug reports and feedback, not only things Mote can't do
- [x] Verified on dev in both routing modes: "Make a GitHub issue that…" filed one and said so; asked again, it said it was already filed

## Permissions list (shipped in `2026.11.17.2`)

James asked Mote for "all of the things it has permission to access as well as things it can ask for permission but hasn't yet, with toggles" and it couldn't.

- [x] `permissions` source (`PermissionCenter`): nine permissions, each allowed, partly allowed, off or not asked; refreshed when the app comes to the front
- [x] General row option `toggle`: a switch for any yes/no field, whose flip runs the row's tap action
- [x] `permission.request` command: asks if not yet asked, otherwise opens the Settings app (iOS lets an app ask once; only Settings changes the answer)
- [x] `get_permissions` tool in a new `permissions` tool group, so Mote can say what it may use
- [x] Verified in the iPad simulator against dev: Mote built a Permissions section in the settings drawer from James's words; flipping Calendar showed the system prompt and the row turned to Allowed; flipping an answered one opened Settings (the simulator landed on the Apps list rather than Mote's page); asked "what do you have permission to access", Mote called the tool and listed them correctly
- [x] 151 server tests, 96 app tests

## Icon toggle (shipped in `2026.11.17.2`; issue #2)

- [x] `toggle` gains look `button` and an `iconOff` field: a round glass icon button that flips its setting, showing `icon` when on and `iconOff` (or the slashed form of `icon`) when off. General: any toggle setting, not just speech
- [x] Verified: the model built it from "a single round button that mutes and unmutes your spoken answers"; in the iPad simulator a tap (by James) muted it on the server and the icon became a crossed-out speaker, and "turn your spoken answers back on" brought the speaker back
- [x] 149 server tests, 96 app tests

## Component vocabulary as general parts (shipped in `2026.11.17.1`; issue #3)

- [x] One registry, `convex/vocabulary.ts`: 18 parts, 8 sources, 3 list looks, 5 formats, 6 actions, 6 commands. The rules, the `set_component` schema and the prompt's vocabulary text are generated from it
- [x] Nesting (panel, section, stack; 4 deep), toolbar placement, controls bound to settings (number and date settings added), row templates with formats, tap and swipe on rows, `confirm` on any action, `share` for any source
- [x] App: one renderer per part, `SourceList` for every source and look, `Sources` providers, `Template`; the per-source list views, `ChatExport`, `barButtons`, `exportChat`/`sendImage`/`shareScreen`/`startListening` and the `setting` type are gone
- [x] Capability: the app sends what it can draw with each turn; the model is offered only that and `set_component` refuses the rest with "needs an app update"
- [x] Prompt split into a core plus one section per tool group. `toolRouting` setting ("all" or "jev") and `routing` override on `turns:send`; "jev" sends only Jev's groups, with `load_abilities` as the way back. Each turn records mode, tokens, time to first words and total time; `route:report` compares the modes
- [x] `migrations:convertScreens` converts stored screens (run on dev: 51 components across 7 installs, none dropped; undo log cleared)
- [x] Verified against dev with a real model: settings panel, slider bound to a new number setting, a row of three buttons, a memories panel with a toolbar share button, a confirming button, and a refusal filed as a request. In the iPad simulator: the converted screen, a built panel with a section, slider, progress ring and reminders list, the slider saving to the server, sharing reminders as a file, and the converted conversation drawer
- [x] 147 server tests, 95 app tests
- [x] Prompt caching: the instructions go as their own system message marked for Anthropic's cache, ahead of the per-turn situation, and the request is cached as a whole so each step reads the ones before it. Measured on dev: 85% of input tokens read from the cache on the second and later messages, about half on the first (OpenAI, Google and xAI cache a repeated opening by themselves)
- [ ] No `screen.clear` command: "a button that clears the screen" is built as a `say` with `confirm`
- [x] Production converted on 2026-11-17: deployed with `schemaValidation: false`, ran `migrations:convertScreens`, deployed again with validation on

## One Mote across a person's devices (shipped in `2026.11.15.6`)

Asked for by James on 2026-11-15 after trying `2026.11.15.5` on an iPhone and an iPad: "nothing seems to be syncing besides my memories. The UI is different between devices and the chat history is different."

- [x] `identity.ownerOf` now decides whose screen, conversation, undo log and connections a device uses, as well as its settings and memories. `changes.ts` and `canvas.ts` resolve it for every read and write, `identity.threadOf` gives the home's conversation to turns, history and routines, and `connections.ts` goes by it too. There is no switch: joining is automatic
- [x] What stays with each device: requests to the phone (`deviceActions`), its routines and push address, the pictures it uploads, its rate limits
- [x] A joining device brings its screen (`installs.moveScreen`): components the home doesn't have by key, as long as the panel they sit in or open comes too, written as one undo batch. Its own rows are then deleted, so checking in again moves nothing. Connections come across where the name is free; a token that isn't needed is deleted
- [x] A device that joined under `2026.11.15.5` (memories and settings only) still had a screen of its own. `join` now brings it across on the next check-in even when the answer is "same" (covered by a test)
- [x] Verified on dev with two made-up devices and a real model: each built something alone, then joined; both showed the union, the second device was told what the first had asked, and the first undid the second's change
- [ ] A joining device's earlier conversation can't be merged into the home's. It stays stored and is no longer shown
- [ ] No way to keep one device apart, and no way to leave. If wanted: a per-device flag that `ownerOf` respects; the home device is the hard case, since the others point at it
- [ ] Routines are still per device. One list for the person needs the server to own it and to choose which device answers for the phone
- [ ] Two devices open at once both follow the screen live, but only the one being spoken to hears the reply

## Memories list, chat export, and passing on what Mote can't do (shipped in `2026.11.15.6`)

Three things James asked Mote for on `2026.11.15.5` that it had to refuse.

- [x] `memories.all` list source: `memories:list` (live) and `memories:forgetFromApp`; `MemoriesList` draws it, swipe to forget
- [x] `exportChat` button action: `ChatExport` fetches up to 1,000 messages (`history:list` takes a `limit`), writes a text file and hands it to the share sheet. `Presenter` shows the sheet from whatever is in front, with a popover anchor on iPad
- [x] A panel holding the conversation and otherwise only buttons keeps the conversation full height and puts the buttons in its top bar (`PanelView.barButtons`)
- [x] `request_feature` tool (`convex/requests.ts`): opens an issue in the repo named by `REQUESTS_REPO` with the token in `REQUESTS_GITHUB_TOKEN`, labelled `from-mote`. The same request again (titles compared by their meaningful words) comments on the existing issue. A hundred a day per device, three hundred a day in all; mentions are defused; without both env values the model isn't given the tool
- [x] Verified in the simulator (iPhone and iPad): the model built both from a spoken request, a swiped memory was forgotten on the server, and the export opened the share sheet with the file
- [ ] An older build ignores `memories.all` and `exportChat`, so a button built for it there does nothing until the app is updated
- [ ] Repeat requests are matched by title words only; two wordings of one idea can still open two issues
- [ ] `-moteDebugPanel <key>` opens a panel at launch in Debug builds: on this Mac, UI automation's taps did not register on the canvas's glass buttons (true of `2026.11.15.5` as well), so panels could not be opened by tapping

## Screen sharing believed on after it stopped (shipped in `2026.11.15.5`)

James, build `2026.11.15.4`: after stopping a share, asking Mote to look at the screen got "still sharing" and no picture; he had to ask for the Start Broadcast sheet by name.

- [x] Cause one: the model was never told whether sharing is on, so it went by the conversation, which still showed a shared screen. Every turn from the app now carries `sharing` and the prompt ends with "Screen sharing now: off / on, but no picture arrived" (`screenNote` in `convex/turns.ts`). Off plus a request to look means `share_screen` at once. A build that doesn't send `sharing` is treated as off, since it would have sent a picture
- [x] Cause two: `ScreenShare.isActive` could stay true after the broadcast was gone. Stopping from Mote ends the broadcast with `finishBroadcastWithError`, which doesn't reliably reach `broadcastFinished`, so the `stopped` signal could go missing. The extension now sends it before finishing, and `ScreenShare.stop()` marks sharing over itself
- [x] `ScreenShare.isAlive()` pings the extension (1.5 s) and `confirm()` ends companion mode if nothing answers: on returning to the app, before `screen.share` answers "already sharing", and after a turn whose picture never came. Covers the system ending the extension for memory
- [x] Verified: both prompt branches against a real model on dev (on with no picture asks to repeat; off calls `share_screen`); in the simulator "look at my screen" brings up the sheet request and says to tap Start Broadcast. 61 backend tests, 69 Swift tests
- [ ] Not verifiable in the simulator: anything with a real broadcast, including the stop signal and the ping

## Screen sharing: first device report and fix (shipped in `2026.11.15.4`)

James, build `2026.11.15.3`, iPhone on iOS 27.3: the photo button and camera path worked; the broadcast started; with Mote minimized it never answered; back in the app the orb said Listening, and tapping it crashed. He sent the crash through TestFlight.

- [x] Crash report read through App Store Connect (`betaFeedbackCrashSubmissions/{id}/crashLog`): an NSException in `SpeechListener.installMicrophoneTap()` from the companion loop. The audio configuration had changed, the handler added in `.3` stopped the engine and removed the tap, and the next turn reinstalled a tap on the same engine with a format that was no longer true
- [x] That handler is also why Mote was deaf in the background: it closed the microphone and nothing reopened it until a turn that could never start
- [x] Fix: `closeMicrophone(fresh:)` replaces the engine whenever the setup has changed under it; a change while held open reopens the microphone at once onto the same recognizer; a format that disagrees with the hardware is a thrown error and a retry, not an abort; three changes in five seconds hands back to the conversation to start over
- [x] The speaker engine is also held open in companion mode (`StreamedAudioPlayer.staysRunning`), started while the app is on screen, so nothing has to start from the background
- [x] `Breadcrumbs`: a persisted event list shown in Safe Mode, because none of this can be watched from a debugger
- [x] Verified in the simulator with `-moteDebugCompanion YES`: the app minimized, a turn ran ten seconds later and was spoken for 8 s through the held-open speaker; back in the app, tapping the orb twice did not crash. 66 Swift tests
- [x] Confirmed by James on a device (iPad, landscape, build `2026.11.15.4`): with Mote minimized it heard the question, was shown the screen, and answered about what was on it. Recognition does keep running in the background

## Screen pictures upside down in landscape (shipped in `2026.11.15.5`)

James, build `2026.11.15.4`, iPad held in landscape: screen sharing worked, but the frame in chat history was upside down and the model said so ("it comes through upside down on my end, but I can still read it").

- [x] Cause: the system delivers every frame in the device's upright shape with `RPVideoSampleOrientationKey` noting how it is held. That note is the direction the device was turned, the opposite of the EXIF orientation that undoes it, so applying it as written turned a sideways screen the wrong way: 180° out
- [x] Fix: `ScreenFrameTurn.upright(_:)` swaps left and right before the frame is turned (`MoteScreen/SampleHandler.swift`). Portrait was never affected
- [x] The frame record now carries the delivered size and noted orientation (`ScreenFrameStore.Record.shape`), logged as `screen: frame 1668x2388 turned 8`, so a wrong turn can be read from Safe Mode instead of guessed
- [ ] Not verifiable in the simulator (no broadcast there). The mapping matches what others report for broadcast extensions and the one device observation; landscape the other way round and upside-down portrait are untested. 69 Swift tests

## Camera and screen sharing (shipped in `2026.11.15.3`)

Asked for by James on 2026-11-15: camera as a way to attach, and "a screen recording option so it can see my screen if I minimize the app and just talk with it".

- [x] **Camera**: `CameraCapture` (UIImagePickerController); the field's photo button is a menu (camera / library); `sendImage` takes `from: camera | library`, or asks. `NSCameraUsageDescription`
- [x] **Broadcast extension** `MoteScreen` (`com.gsv.mote.screen`): keeps the latest frame in memory as a 1568 px JPEG, one a second. Uploads one only on request
- [x] **App ↔ extension** with no shared container: Darwin notifications for the signals (`ScreenSignals.swift`), the shared Keychain group for the id of the uploaded frame (`ScreenFrameStore`)
- [x] **Companion mode** (`Conversation.setCompanion`): entered when the broadcast starts. One `.playAndRecord` session held open (`AudioRoute`), the microphone tap left running between turns (`SpeechListener.staysOpen`), the listening loop never goes idle, replies always spoken, the app not stood down on backgrounding. `UIBackgroundModes: audio`
- [x] Each turn in that mode asks the extension for a frame (4 s limit) and sends it with `surface: "screen"`, which tells the model what the picture is
- [x] Started by voice (`share_screen` shows the system sheet), a `shareScreen` button, or Safe Mode; stopped by voice, the same button, or the system's indicator
- [x] Verified: the server side with a stand-in picture on dev; the normal voice path still works in the simulator after the listener changes; 58 backend tests, 64 Swift tests; a signed archive with four targets
- [ ] **Not verified at all on a device, and none of it can run in the simulator:** the camera (no camera there), the broadcast (the system sheet doesn't open there), and listening in the background (no speech model there). Specific unknowns: whether pressing the system picker's button programmatically still opens the sheet on iOS 27; whether on-device speech recognition keeps running with the app in the background; whether audio can start playing from the background on the held-open session; whether the extension's upload finishes inside the 4 s wait
- [ ] Known limit: with the microphone open continuously, a video or another person talking is heard as the person and answered. No wake word, no voice isolation
- [ ] Known limit: no continuous view; Mote sees one frame per question
- [ ] App Review will want this explained (background audio, screen broadcast) before any public release

## Pictures and the share sheet (shipped in `2026.11.15.2`)

Asked for by James on 2026-11-15: Mote in the iOS share sheet for text and images, and attaching an image in the app when the person asks for that on a text field or a button.

- [x] `POST /upload` (`convex/attachments.ts`): a JPEG the app has shrunk to 1568 px goes into Convex file storage against the install; a turn names up to four (`attachments`). Rate-limited per install and globally
- [x] Turns carry pictures as image parts; all four providers run on a real picture, including a follow-up on a different provider
- [x] Vocabulary: `textInput.attach` (a photo button beside the field) and the `sendImage` button action (pick a photo, send it with optional words). `PhotosPicker`, so no photo-library permission is needed
- [x] Share extension `MoteShare` (`com.gsv.mote.share`): pictures, links and text; a note; the reply streamed as text in the sheet. `surface: "share"` tells the model where it is and makes the phone tools answer at once that they need the app
- [x] One identity for app and extension: both name the Keychain group `<team>.com.gsv.mote`, which is the group the app's item was already in; `InstallIdentity` still looks outside the group before ever minting a new token
- [x] History shows thumbnails
- [x] Verified in the simulator (iPhone): attach in the field and send, the photo button, sharing a photo from Photos, sharing a page from Safari, the shared exchange appearing in the app's history. 57 backend tests, 59 Swift tests
- [ ] Not verified on a device: that an install upgraded from `2026.11.15.1` keeps its identity (the design says yes; the simulator test was a reinstall over the old build, which kept it)
- [ ] No PDFs or other files; a shared link is sent as its address and title, and Mote doesn't fetch the page unless it searches
- [ ] Uploaded pictures are never deleted, and every picture in the recent conversation is re-sent to the model on each turn, which costs tokens. Both need a policy before more testers
- [ ] Phone tools (calendar, timers) can't run from the share sheet; Mote says to open the app

## M6 — Device tools (started)

- [x] Phone bridge: `deviceActions` queue; the model's tool waits while the app runs the request and reports back (`convex/device.ts`, `PhoneBridge.swift`); 5 backend tests
- [x] Calendar: read a range, create an event (EventKit, full access requested on first use)
- [x] Reminders: read open ones, create (with an alert when dated), mark done
- [x] List sources `calendar.today`, `calendar.upcoming`, `reminders.open`, drawn by the app straight from the phone
- [x] Each turn carries the phone's local date, time and UTC offset
- [x] Verified in the simulator: both permission prompts, creating and reading back an event and a reminder, the generated panel, ticking a reminder off
- [x] Changing, moving and deleting events (one occurrence or all future ones of a series) and reminders; choosing a calendar or reminders list by name; read-only calendars refused with a reason (shipped in `2026.11.15.2`; verified in the simulator)
- [x] A request the server stopped waiting for is no longer carried out late: `PhoneBridge` asks for access first, then checks the request is still pending. Before this, a permission prompt left up for more than 30 s produced duplicates on retry
- [x] Timers and alarms; [x] Live Activities (see above)
- [ ] The app must be open for a phone request to be answered; there is no background path

## M7 — Connections (started)

- [x] `connections` table; `connections:add` (public https only, lists and caches the service's tools), `list` (no secrets), `remove`
- [x] Each cached tool becomes a model tool for that install; calls go out from the server with the stored token
- [x] Added and removed by touch in Safe Mode, never through the model; the model is told to send people there
- [x] Verified: a public MCP server connected from Safe Mode in the simulator, used by Claude, GPT and Gemini; 7 backend tests (40 total)
- [ ] Not tried: a server that needs a token (the path is unit-tested, not exercised live), OAuth-based servers, SSE-only servers
- [ ] Components bound to connection data (a list fed by a service); plain API-key services that aren't MCP
- [ ] Tokens are stored as plain fields in Convex; no per-install encryption

---

## Known gaps

- [ ] gsv-ios-kit is pinned by **revision** (unmerged branch `cursor/reexport-jakub-kits-eda3`), not `exactVersion`. Move to the tag once it lands.
- [ ] No tests for the turn action itself (needs `mockModel`) or for `Conversation` phase transitions.
- [ ] A searched answer takes 8–10 s (the search is a second model request); "let me check" covers the wait.
- [ ] First sound of a reply is ~1 s later than with the system voice (the synthesis round trip).
- [ ] `/speak` and `web_search` each cost a provider call per use; limits are in `speech.ts` (per install and global) and the turn limiter.
- [ ] Turns that build UI still take 4–10 s to finish (several tool calls); streaming only helps when the model says something before or between them.
- [ ] On an open Duo the centered bottom/top slots are centered in the safe area, a little left of the orb, because of the side status strip.
- [ ] `google:gemini-3.8-flash` never answers on the generateContent API (Google points to its Interactions API); the catalog uses `gemini-3.5-flash`.
- [ ] The speech listener is a second copy of Relay's; a third user means moving it to gsv-ios-kit.
- [ ] App icon is a generated placeholder.
- [ ] Duo fold behavior checked on the simulator only, not a physical Duo.
