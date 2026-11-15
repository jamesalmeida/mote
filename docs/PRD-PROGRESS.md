# Mote Progress Tracker

> **Last updated:** 2026-11-14

> Bundle ID: `com.gsv.mote`

---

## Milestone status

| # | Milestone | Status |
|---|---|---|
| M0 | Foundation + archive script | ✅ |
| M1 | First TestFlight | ✅ |
| M2 | Talk | 🟡 needs a real-device voice test |
| M3 | Build | ✅ in the simulator; not yet on TestFlight |
| M4 | Grow | 🟡 everything except Jev triage |
| M5 | Realtime voice | ⏳ |
| M6 | Device tools | 🟡 calendar and reminders work in the simulator; timers, alarms, Live Activities not started |
| M7 | Connections | 🟡 MCP over HTTP works; no data-bound components yet |
| M8 | Accounts | ⏳ |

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

_Shipped: `2026.11.14.1` (first build), `2026.11.14.2` (universal: iPad + iPhone Duo), `2026.11.14.3` (talk, build, settings, calendar and reminders, connections)._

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
- [ ] Jev: key is set; nothing calls it. Model routing was measured and rejected (Opus first words 1.4 s vs Haiku 1.0 s on chat turns; a triage call costs more than that). The promising use is end-of-speech detection, which needs a device
- [ ] Not verified on a real device: everything touch-related was driven through the simulator's accessibility layer

## M6 — Device tools (started)

- [x] Phone bridge: `deviceActions` queue; the model's tool waits while the app runs the request and reports back (`convex/device.ts`, `PhoneBridge.swift`); 5 backend tests
- [x] Calendar: read a range, create an event (EventKit, full access requested on first use)
- [x] Reminders: read open ones, create (with an alert when dated), mark done
- [x] List sources `calendar.today`, `calendar.upcoming`, `reminders.open`, drawn by the app straight from the phone
- [x] Each turn carries the phone's local date, time and UTC offset
- [x] Verified in the simulator: both permission prompts, creating and reading back an event and a reminder, the generated panel, ticking a reminder off
- [ ] Changing or deleting events; reminder lists other than the default
- [ ] Timers and alarms (AlarmKit), Live Activities (needs a widget extension target)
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
- [ ] No tests for the turn action itself (needs `mockModel`) or for any Swift code (`Conversation` phase transitions are the first candidate).
- [ ] Turns that build UI still take 4–10 s to finish (several tool calls); streaming only helps when the model says something before or between them.
- [ ] On an open Duo the centered bottom/top slots are centered in the safe area, a little left of the orb, because of the side status strip.
- [ ] A panel is always a sheet; there is no side drawer, so a "hamburger menu" slides up, not in from the side.
- [ ] `google:gemini-3.8-flash` never answers on the generateContent API (Google points to its Interactions API); the catalog uses `gemini-3.5-flash`.
- [ ] The speech listener is a second copy of Relay's; a third user means moving it to gsv-ios-kit.
- [ ] App icon is a generated placeholder.
- [ ] Duo fold behavior checked on the simulator only, not a physical Duo.
