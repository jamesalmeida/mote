# ROADMAP — Mote

> **Last updated:** 2026-11-18  
> **Status:** Stage 0 and Stage 1 shipped. Stage 2 is under way: device tools, memory, routines, multi-device, live calls with OpenAI and Grok, calendar views and timelines.

See `PRD.md` / `DESIGN.md` / `STRATEGY.md` (milestone table lives in `STRATEGY.md`).

---

## Where we are

On TestFlight through `2026.11.18.1`: the core loop (talk or type, any of four providers answers, asking for UI puts native components on screen that persist), live calls with OpenAI or Grok, talking over Mote and muting mid-answer, memory, location, routines that run by themselves, web search, pictures and the share sheet, screen sharing, timers and alarms with Live Activities, calendar and reminders with agenda/month/timeline views, a permissions list, and one Mote across a person's devices. What remains in Stage 2 is Gemini Live, self-updating Live Activities, data-bound connections, a wake word and Sign in with Apple.

---

## Stage 0 — Foundation (M0–M1)

- [x] Bundle ID `com.gsv.mote` + team `WZRRA4NFBY` in the project
- [x] Docs chain + `scripts/archive-testflight.sh`
- [x] Canvas + orb + Safe Mode on the simulator
- [x] Bundle ID registered
- [x] ASC app created ("Mote AI")
- [x] First TestFlight build (`2026.11.14.1`)

**Done when:** James installs Mote from TestFlight.

---

## Stage 1 — The core loop (M2–M4)

- [x] Talk: voice in, any provider, voice out (neural voice), history saved in Convex
- [x] Build: UI by request, persisted, restored instantly from local cache
- [x] Grow: settings ✓, typing ✓, model picker ✓, undo/reset ✓, voice picker ✓, web search ✓, Jev in front of every turn ✓ (picks memories; tool picks recorded, not yet acted on)

**Done when:** a new install can be talked into a personal layout that survives relaunch, and broken layouts can be undone.

---

## Stage 2 — Ground zero (M5–M8)

- [x] Realtime voice engines: OpenAI and Grok live calls (`2026.11.17.3`); Gemini Live to do
- [x] Device tools: calendar ✓, reminders ✓, alarms/timers ✓, Live Activities ✓ (self-updating ones still to do)
- [x] Pictures in, and Mote in the share sheet
- [x] Memory ✓, location ✓, routines ✓ (run by themselves and push the answer; a notification to tap where push isn't available)
- [x] Push: APNs key in Convex env, routines that answer on their own ✓
- [ ] Live Activities that update themselves (the same key; needs a push token per activity)
- [ ] Wake word for hands-free use
- [ ] Connections: MCP servers ✓, API-key services, data-bound components
- [x] Accounts and multi-device: one Mote across a person's devices via iCloud Keychain (`2026.11.15.6`); Sign in with Apple still open

**Done when:** Mote is the first thing James opens to see his day across services.

---

## Later

- External testers (needs per-user rate limits and cost caps first; see `SCALABILITY.md`)
- iPad layout, widgets that mirror canvas components
