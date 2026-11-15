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
- 40 backend tests (`npm test`) and 14 Swift tests (`MoteTests`).

### ❌ What we don't have yet
- A real-device test of anything: the voice loop can't run in the simulator, and the generated UI has only been driven there.
- A TestFlight build containing any of this (last upload is `2026.11.14.2`, the blank canvas).
- Jev in the loop, components fed by connection data, and the rest of the device tools (timers, alarms, Live Activities).
- A tagged gsv-ios-kit release containing `ThinkingOrbsKit` (pinned by revision for now; see `GSV-IOS-KIT.md`).

---

## Milestones

| # | Milestone | Done when | Status |
|---|---|---|---|
| **M0** | Foundation + docs + TestFlight script | Simulator run; Release archive compiles; script present | ✅ |
| **M1** | First TestFlight | Bundle ID registered, ASC app created, build installable from TestFlight | ✅ |
| **M2** | Talk | Speak to the orb and hear an answer from any of the four providers; every turn saved in Convex; nothing new on screen | 🟡 code complete; needs a real-device voice test |
| **M3** | Build | "Put a menu top left that shows our chat history" works, and is still there after a relaunch, drawn from the local cache before the network answers | ✅ simulator |
| **M4** | Grow | Built-in + user-added settings, typed input, model and voice pickers as askable settings, undo/reset in Safe Mode, Jev triage in front of the model | 🟡 all but Jev triage and a voice picker |
| **M5** | Realtime voice | OpenAI, xAI and Gemini speech-to-speech selectable as the voice engine, calling the same tools | ⏳ |
| **M6** | Device tools | Calendar, reminders, timers/alarms, Live Activities, each requested just-in-time | 🟡 calendar + reminders (simulator) |
| **M7** | Connections | Add an MCP server or API-key service; bind components to its data | 🟡 MCP servers (added in Safe Mode); no data binding yet |
| **M8** | Accounts | Sign in with Apple; the same Mote on a second device | ⏳ |

**Legend:** ✅ done · 🟡 in progress · ⏳ pending

---

## Suggested next session

1. **Put it on a phone.** Everything since `2026.11.14.2` is untested on hardware. Ship a build (ask James first) or install Debug on a connected device, then fix what real speech and real touch turn up. Tune `endOfSpeechPause` / `noSpeechTimeout` in `Conversation.swift`.
2. **Make build turns feel faster:** replies are streamed now, but a request that builds UI is still several tool calls. Options: a faster default model for those, or having the model say a few words before it starts.
3. **Jev, where it pays.** Routing chat to a faster model does not: measured 2026-11-14 on short chat turns, time to first words was 1.4 s on Claude Opus 5.5, 1.1 s on Sonnet 5.5 and 1.0 s on Haiku 5.5, so a Jev call in front (a few hundred ms plus a runtime hop) would cost more than it saves. The place a cheap, fast yes/no is worth it is **end of speech**: "has this person finished their sentence?" could replace the fixed 1.7 s pause in `Conversation.swift`. That needs a real device to tune, so it waits for the first hardware test. The `TYPESAFE_API_KEY` is set on both deployments; Memex's `convex/tags.ts` shows the SDK call (`"use node"`, `TypeSafeClient.systemOne`, `noul`).
4. **Grow the vocabulary from real misses:** log every "I can't build that yet" and pick the next component types from that list (a side drawer and a card are the likely first two).

---

## Explicit non-work (until M3 feels good)

- Connectors, MCP, iOS integrations, realtime voice engines.
- Sign-in. Anonymous identity is enough for one tester.
- Polishing the orb, the icon or the voice.
