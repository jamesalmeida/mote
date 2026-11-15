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

### ❌ What we don't have yet
- Git history and a GitHub remote (nothing committed).
- Convex project, any model call, any voice, any generated UI.
- A tagged gsv-ios-kit release containing `ThinkingOrbsKit` (pinned by revision for now; see `GSV-IOS-KIT.md`).

---

## Milestones

| # | Milestone | Done when | Status |
|---|---|---|---|
| **M0** | Foundation + docs + TestFlight script | Simulator run; Release archive compiles; script present | ✅ |
| **M1** | First TestFlight | Bundle ID registered, ASC app created, build installable from TestFlight | ⏳ needs James (browser steps) |
| **M2** | Talk | Speak to the orb and hear an answer from any of the four providers; every turn saved in Convex; nothing new on screen | ⏳ |
| **M3** | Build | "Put a menu top left that shows our chat history" works, and is still there after a relaunch, drawn from the local cache before the network answers | ⏳ |
| **M4** | Grow | Built-in + user-added settings, typed input, model and voice pickers as askable settings, undo/reset in Safe Mode, Jev triage in front of the model | ⏳ |
| **M5** | Realtime voice | OpenAI, xAI and Gemini speech-to-speech selectable as the voice engine, calling the same tools | ⏳ |
| **M6** | Device tools | Calendar, reminders, timers/alarms, Live Activities, each requested just-in-time | ⏳ |
| **M7** | Connections | Add an MCP server or API-key service by asking; bind components to its data | ⏳ |
| **M8** | Accounts | Sign in with Apple; the same Mote on a second device | ⏳ |

**Legend:** ✅ done · 🟡 in progress · ⏳ pending

---

## Suggested next session

1. **M1:** App ID and ASC app ("Mote AI", Apple ID `6835010483`) exist. Remaining: initial commit, then `bash scripts/archive-testflight.sh --confirm`.
2. **M2 setup:** `npx convex dev` to create project `mote` in team `gsv` (dev + prod deployments), then `npx convex env set` for the five keys. Read `convex/_generated/ai/guidelines.md` before writing backend code.
3. **M2 slice:** anonymous identity → `messages` table → one provider adapter end to end → on-device speech in and out → the other three adapters.

---

## Explicit non-work (until M3 feels good)

- Connectors, MCP, iOS integrations, realtime voice engines.
- Sign-in. Anonymous identity is enough for one tester.
- Polishing the orb, the icon or the voice.
