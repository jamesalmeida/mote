# STRATEGY.md — How we're building Mote

> **"Where do I start tomorrow morning."** Milestones with done-when gates.

> **Last updated:** 2026-11-18

---

## Reality check

### ✅ What exists
- Repo at `~/dev/mote` from `template-ios-docs`; XcodeGen project; `com.gsv.mote`; team `WZRRA4NFBY`.
- App: blank canvas + orb (`ThinkingOrbsKit`), tap steps through idle/listening/thinking/speaking, long-press opens Safe Mode with `GSVBuildSection`.
- Debug build runs on the iOS 27.2 simulator; an unsigned Release archive compiles.
- `scripts/archive-testflight.sh`, placeholder app icon, bundled release notes.
- Convex backend on dev + prod: `turns:send`, four providers, voice model switching, anonymous installs, rate limits.
- App voice loop: listen (on-device) → think → speak → listen again.
- Generated UI: the model builds from 18 general parts, 8 sources, 3 list looks, 5 formats, 6 actions and 6 commands into slots and panels; the app renders them natively, live, with a disk cache; undo covers screen and settings. Calendar (agenda, month) and timeline looks; temporary panels that can be shown again from history; a permissions list with switches.
- Replies streamed over `POST /turn` and spoken sentence by sentence; muting mid-answer and talking over Mote on one echo-cancelled audio engine; a microphone setting that silences Mote without ending a conversation or call.
- Live speech-to-speech calls with OpenAI or Grok behind the `voiceMode` setting, whose voice hands anything it can't do to Mote on the person's model.
- Calendar and reminders through a phone bridge: the model asks, the app does it with EventKit and reports back; live calendar and reminder lists.
- Outside services over MCP: connected in Safe Mode, their tools available to whichever model is answering.
- Memory, location, routines that run by themselves and push the answer, one Mote across a person's devices via iCloud Keychain, chat export, and requests passed on as GitHub issues.
- A neural voice streamed from the server (`/speak`), with the phone's voice as fallback; an orb with one captioned look per phase that moves with the sound.
- Web search as one tool that works on every model; timers and alarms (AlarmKit, notification fallback); panels as side drawers; Live Activities.
- 165 backend tests (`npm test`) and 103 Swift tests (`MoteTests`).

### ❌ What we don't have yet
- A device check of live calls: speaking into a call, Grok from the app, echo cancellation and talking over Mote, and cost per minute.
- Gemini Live as a realtime engine.
- Live Activities that update by push (a push token per activity).
- Jev withholding tools by group; today it picks memories and records its tool-group picks for comparison.
- Sign in with Apple; multi-device works through iCloud Keychain without it.
- A tagged gsv-ios-kit release containing `ThinkingOrbsKit` (pinned by revision for now; see `GSV-IOS-KIT.md`).

---

## Milestones

| # | Milestone | Done when | Status |
|---|---|---|---|
| **M0** | Foundation + docs + TestFlight script | Simulator run; Release archive compiles; script present | ✅ |
| **M1** | First TestFlight | Bundle ID registered, ASC app created, build installable from TestFlight | ✅ |
| **M2** | Talk | Speak to the orb and hear an answer from any of the four providers; every turn saved in Convex; nothing new on screen | ✅ on a device in `.3`; neural voice shipped in `2026.11.15.1` |
| **M3** | Build | "Put a menu top left that shows our chat history" works, and is still there after a relaunch, drawn from the local cache before the network answers | ✅ shipped; general parts, calendar/timeline looks, temporary panels |
| **M4** | Grow | Built-in + user-added settings, typed input, model and voice pickers as askable settings, undo/reset in Safe Mode, Jev triage in front of the model | ✅ Jev triage is the `toolRouting` setting, with picks recorded and compared |
| **M5** | Realtime voice | OpenAI, xAI and Gemini speech-to-speech selectable as the voice engine, calling the same tools | 🟡 OpenAI and Grok live calls shipped in `2026.11.17.3`; Gemini Live to do |
| **M6** | Device tools | Calendar, reminders, timers/alarms, Live Activities, each requested just-in-time | 🟡 calendar/reminders, timers/alarms, Live Activities and permissions shipped; Live Activities can't update by push yet |
| **M7** | Connections | Add an MCP server or API-key service; bind components to its data | 🟡 MCP servers (added in Safe Mode); no data binding yet |
| **M8** | Accounts | Sign in with Apple; the same Mote on a second device | 🟡 one Mote across a person's devices via iCloud Keychain shipped in `2026.11.15.6`; Sign in with Apple pending |

**Legend:** ✅ done · 🟡 in progress · ⏳ pending

---

## Suggested next session

1. **Check build `2026.11.18.1` on a device**: live calls end to end (speaking into one, Grok from the app), echo cancellation and talking over Mote, the microphone setting, muting mid-answer, calendar month and timeline views, permissions switches, and the timeline opening at now. Earlier checklist, for reference: routines arriving by push with Mote closed, memories and settings shared between iPhone and iPad, the screen picture the right way up in landscape, and Mote offering to share again after a stop.
2. **Voice latency.** First sound is about a second after the first sentence is ready. Live calls with OpenAI and Grok (M5) are the realtime path; the pipeline could also start synthesis on the first clause instead of the first sentence. Gemini Live is the remaining engine to add.
3. **Jev.** It now reads every message (`convex/route.ts`, about 100 ms beside the turn's preparation), picks memories, and records its tool-group picks; the `toolRouting` setting can send only Jev's groups, with `load_abilities` as the way back. Next: read `npx convex run route:report --prod` after a week of real use; if `wouldHaveMissed` is near zero at the current bar, withholding tools by group by default is safe. Also still open: Jev for end of speech, replacing the fixed 1.7 s pause in `Conversation.swift`.
3a. **Push.** Done for routines on 2026-11-15: the APNs key is in Convex env (`APNS_KEY`, `APNS_KEY_ID`, `APNS_TEAM_ID`; team-scoped, sandbox and production), the server runs each routine at its time (`convex/routines.ts`) and pushes the answer (`convex/apns.ts`). Still open: checking it on a real device, and what to do for a routine that needs the phone when the app has been swiped away (a notification service extension could fetch calendar data even then).
3b. **Realtime voice, then a wake word.** The speech-to-speech engine shipped for OpenAI and Grok in `2026.11.17.3` and can be interrupted; it still needs a device test. Next: Gemini Live, then "hey Mote" for hands-free use while driving.
4. **Live Activities that update themselves**: an ActivityKit push token per activity and a server path to push to it, so a connection's data (a delivery, a score) can drive one. Then repeating alarms and pause/resume for timers.
5. **Grow the vocabulary from real misses:** a card, an image, and lists fed by a connection are the likely next component types.

---

## Explicit non-work (until M3 feels good)

- Gemini Live, and Sign-in.
- Polishing the orb, the icon or the voice.
