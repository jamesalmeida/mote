# ROADMAP — Mote

> **Last updated:** 2026-11-14  
> **Status:** Stage 0 complete locally; first TestFlight pending Apple-side setup.

See `PRD.md` / `DESIGN.md` / `STRATEGY.md` (milestone table lives in `STRATEGY.md`).

---

## Where we are

The app is a blank canvas with an orb that animates through its four states and a hidden Safe Mode sheet. It builds and runs. There is no backend, model or voice yet.

---

## Stage 0 — Foundation (M0–M1)

- [x] Bundle ID `com.gsv.mote` + team `WZRRA4NFBY` in the project
- [x] Docs chain + `scripts/archive-testflight.sh`
- [x] Canvas + orb + Safe Mode on the simulator
- [x] Bundle ID registered
- [x] ASC app created ("Mote AI")
- [ ] First TestFlight build

**Done when:** James installs Mote from TestFlight.

---

## Stage 1 — The core loop (M2–M4)

- [ ] Talk: voice in, any provider, voice out, history saved in Convex
- [ ] Build: UI by request, persisted, restored instantly from local cache
- [ ] Grow: settings, typing, model/voice pickers, undo/reset, Jev triage

**Done when:** a new install can be talked into a personal layout that survives relaunch, and broken layouts can be undone.

---

## Stage 2 — Ground zero (M5–M8)

- [ ] Realtime voice engines (OpenAI, xAI, Gemini)
- [ ] Device tools: calendar, reminders, alarms/timers, Live Activities
- [ ] Connections: MCP servers and API-key services, data-bound components
- [ ] Accounts and multi-device

**Done when:** Mote is the first thing James opens to see his day across services.

---

## Later

- External testers (needs per-user rate limits and cost caps first; see `SCALABILITY.md`)
- iPad layout, widgets that mirror canvas components
