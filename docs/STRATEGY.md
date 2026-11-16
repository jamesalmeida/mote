# STRATEGY.md — How we're building Mote

> **"Where do I start tomorrow morning."** Milestones with done-when gates.

> **Last updated:** 2026-11-14

---

## Reality check

### ✅ What exists
- Repo at `~/dev/mote` from `template-ios-docs`; XcodeGen project; `com.gsv.mote`; team `WZRRA4NFBY`.
- App: blank canvas + orb (`ThinkingOrbsKit`), tap steps through idle/listening/thinking/speaking, long-press opens Safe Mode with `GSVBuildSection`.
- Debug build runs on the iOS 27.2 simulator; an unsigned Release archive compiles.
- `scripts/archive-testflight.sh`, placeholder app icon, bundled release notes.
- Convex backend on dev + prod: `turns:send`, four providers, voice model switching, anonymous installs, rate limits.
- App voice loop: listen (on-device) → think → speak → listen again.
- Generated UI: the model builds from six component types into slots and panels; the app renders them natively, live, with a disk cache; undo covers screen and settings.
- Replies streamed over `POST /turn` and spoken sentence by sentence.
- Calendar and reminders through a phone bridge: the model asks, the app does it with EventKit and reports back; live calendar and reminder lists.
- Outside services over MCP: connected in Safe Mode, their tools available to whichever model is answering.
- A neural voice streamed from the server (`/speak`), with the phone's voice as fallback; an orb with one captioned look per phase that moves with the sound.
- Web search as one tool that works on every model; timers and alarms (AlarmKit, notification fallback); panels as side drawers.
- 51 backend tests (`npm test`) and 32 Swift tests (`MoteTests`).

### ❌ What we don't have yet
- A real-device check of AlarmKit (the simulator refuses it) and a listen by ear to the neural voice.
- A device check of build `2026.11.15.5`: routines arriving by push with Mote closed, memories and settings shared between iPhone and iPad, the screen picture the right way up in landscape, and Mote offering to share again after a stop.
- A device check of screen sharing in build `2026.11.15.4`: does Mote hear and answer with the app minimized. The event list in Safe Mode says how far it got. (`.3` crashed there; the camera and plain tap-and-talk were fine.)
- A device check of build `2026.11.15.2`: Live Activities, the share sheet, pictures, captions and the keyboard on an iPad.
- Jev in the loop, components fed by connection data, Live Activities that update by push, realtime speech-to-speech.
- A tagged gsv-ios-kit release containing `ThinkingOrbsKit` (pinned by revision for now; see `GSV-IOS-KIT.md`).

---

## Milestones

| # | Milestone | Done when | Status |
|---|---|---|---|
| **M0** | Foundation + docs + TestFlight script | Simulator run; Release archive compiles; script present | ✅ |
| **M1** | First TestFlight | Bundle ID registered, ASC app created, build installable from TestFlight | ✅ |
| **M2** | Talk | Speak to the orb and hear an answer from any of the four providers; every turn saved in Convex; nothing new on screen | ✅ on a device in `.3`; neural voice unshipped |
| **M3** | Build | "Put a menu top left that shows our chat history" works, and is still there after a relaunch, drawn from the local cache before the network answers | ✅ simulator |
| **M4** | Grow | Built-in + user-added settings, typed input, model and voice pickers as askable settings, undo/reset in Safe Mode, Jev triage in front of the model | 🟡 all but Jev |
| **M5** | Realtime voice | OpenAI, xAI and Gemini speech-to-speech selectable as the voice engine, calling the same tools | ⏳ |
| **M6** | Device tools | Calendar, reminders, timers/alarms, Live Activities, each requested just-in-time | 🟡 all but Live Activities; AlarmKit unverified on a device |
| **M7** | Connections | Add an MCP server or API-key service; bind components to its data | 🟡 MCP servers (added in Safe Mode); no data binding yet |
| **M8** | Accounts | Sign in with Apple; the same Mote on a second device | ⏳ |

**Legend:** ✅ done · 🟡 in progress · ⏳ pending

---

## Suggested next session

1. **Check build `2026.11.15.2` on a device**: Mote in the share sheet as the same person (history intact after the update), a picture sent from a text field, the keyboard closing on an iPad, a timer's Live Activity and whether tapping Stop clears it. Build `2026.11.15.1` was confirmed good: timer, voice, drawer. Earlier checklist, for reference: the voice by ear, the timer permission prompt and a ring with the app closed, the orb following your voice, a drawer menu.
2. **Voice latency.** First sound is about a second after the first sentence is ready. Options: a realtime speech-to-speech engine (M5), or starting synthesis on the first clause instead of the first sentence.
3. **Jev.** It now reads every message (`convex/route.ts`, about 100 ms beside the turn's preparation), picks memories, and records its tool-group picks. Next: read `npx convex run route:report --prod` after a week of real use; if `wouldHaveMissed` is near zero, withhold tools by group (AI SDK `activeTools`) with a `load_tools` tool as the way back, which matters once connections add dozens of tools. Also still open: Jev for end of speech, replacing the fixed 1.7 s pause in `Conversation.swift`.
3a. **Push.** Done for routines on 2026-11-15: the APNs key is in Convex env (`APNS_KEY`, `APNS_KEY_ID`, `APNS_TEAM_ID`; team-scoped, sandbox and production), the server runs each routine at its time (`convex/routines.ts`) and pushes the answer (`convex/apns.ts`). Still open: checking it on a real device, and what to do for a routine that needs the phone when the app has been swiped away (a notification service extension could fetch calendar data even then).
3b. **Realtime voice, then a wake word.** Agreed with James on 2026-11-15 as the next voice work: a speech-to-speech engine that can be interrupted, and "hey Mote" for hands-free use while driving. Both need a device to test.
4. **Live Activities that update themselves**: an ActivityKit push token per activity and a server path to push to it, so a connection's data (a delivery, a score) can drive one. Then repeating alarms and pause/resume for timers.
5. **Grow the vocabulary from real misses:** a card, an image, and lists fed by a connection are the likely next component types.

---

## Explicit non-work (until M3 feels good)

- Connectors, MCP, iOS integrations, realtime voice engines.
- Sign-in. Anonymous identity is enough for one tester.
- Polishing the orb, the icon or the voice.
