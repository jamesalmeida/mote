# Mote Context Map

**What user context exists, where it lives, how it reaches AI / features.**

_Last updated: 2026-11-14 — the turn model sees its thread, the screen and the settings; Jev triage and connector context are still plan._

---

## 1. Consumers

| Consumer | Where built | Entry |
|---|---|---|
| Turn model (any provider) | Convex action | `convex/turns.ts` (`send`) — system prompt in `INSTRUCTIONS` |
| Jev triage | Convex action, before the turn model | planned |
| Realtime voice session | provider session configured by Convex | planned (M5) |

---

## 2. Storage layers

| Layer | Holds | Canonical? |
|---|---|---|
| Convex | users, messages, components, layoutOps, settings, connections, deviceActions | Yes |
| On-device cache (`canvas.json` in Application Support) | last known component tree and settings, for instant launch | No (mirror) |
| Keychain | session token | Yes, for identity only |
| iOS stores (EventKit) | calendar, reminders | Yes; read by `PhoneTools` for a tool call or an on-screen list |

---

## 3. What reaches prompts / models

| Signal | Storage | → Prompt |
|---|---|---|
| Capability registry (what this build can do) | _planned_: compiled in, reported to Convex | stable system prefix |
| Component vocabulary + tool definitions | `convex/turns.ts` (`INSTRUCTIONS`, `toolsFor`) | stable system prefix |
| Current layout | `components` | full JSON each turn, after the stable prefix (`situation()`) |
| Recent conversation | agent component thread | the component's default recent-message window |
| Which model is answering | `installs.model` | one line appended to the system prompt |
| Settings, built-in and added (incl. the character's name) | `settings` + definitions in code | full JSON each turn (`situation()`); added settings are how the person gives standing preferences |
| Calendar events, reminders | the phone (EventKit) | only what a calendar/reminder tool call returns, for that turn (and then the thread history) |
| The phone's local date, time, UTC offset | sent with each turn | one line at the top of `situation()` |
| Data from a connected service | the service | only what one of its tools returns, clipped to 20k characters (and then the thread history) |
| Which services are connected | `connections` | labels and tool-name prefixes in `situation()`; tool descriptions via the tool list. Never the token |

---

## 4. Egress / privacy rules

1. Text or audio of a turn goes only to the provider selected for that turn.
2. Calendar, reminder and connector data leave the device or Convex only as the result of a tool call made for a request the user just made.
3. Keys and credentials are never sent to the app or included in prompts.

---

## 5. Drift checklist

- [ ] Update this doc
- [ ] Update assembler(s)
- [ ] Update privacy labels if needed
