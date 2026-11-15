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

### ❌ What we don't have yet
- A real-device test of the voice loop (the simulator can't do on-device speech recognition).
- Any generated UI.
- A tagged gsv-ios-kit release containing `ThinkingOrbsKit` (pinned by revision for now; see `GSV-IOS-KIT.md`).

---

## Milestones

| # | Milestone | Done when | Status |
|---|---|---|---|
| **M0** | Foundation + docs + TestFlight script | Simulator run; Release archive compiles; script present | ✅ |
| **M1** | First TestFlight | Bundle ID registered, ASC app created, build installable from TestFlight | ✅ |
| **M2** | Talk | Speak to the orb and hear an answer from any of the four providers; every turn saved in Convex; nothing new on screen | 🟡 code complete; needs a real-device voice test |
| **M3** | Build | "Put a menu top left that shows our chat history" works, and is still there after a relaunch, drawn from the local cache before the network answers | ⏳ |
| **M4** | Grow | Built-in + user-added settings, typed input, model and voice pickers as askable settings, undo/reset in Safe Mode, Jev triage in front of the model | ⏳ |
| **M5** | Realtime voice | OpenAI, xAI and Gemini speech-to-speech selectable as the voice engine, calling the same tools | ⏳ |
| **M6** | Device tools | Calendar, reminders, timers/alarms, Live Activities, each requested just-in-time | ⏳ |
| **M7** | Connections | Add an MCP server or API-key service by asking; bind components to its data | ⏳ |
| **M8** | Accounts | Sign in with Apple; the same Mote on a second device | ⏳ |

**Legend:** ✅ done · 🟡 in progress · ⏳ pending

---

## Suggested next session

1. **Finish M2:** try the voice loop on a real device (next TestFlight build, or a direct Debug install on a connected phone). Tune `endOfSpeechPause` / `noSpeechTimeout` in `Conversation.swift` from how it feels.
2. **M3 slice 1:** `components` table + `add_component` / `remove_component` tools on the existing agent; ConvexMobile subscription; a renderer for one type (icon button in a corner slot) and one panel (list bound to chat history).
3. **M3 slice 2:** local cache of the tree for instant launch; undo via `layoutOps`.

---

## Explicit non-work (until M3 feels good)

- Connectors, MCP, iOS integrations, realtime voice engines.
- Sign-in. Anonymous identity is enough for one tester.
- Polishing the orb, the icon or the voice.
