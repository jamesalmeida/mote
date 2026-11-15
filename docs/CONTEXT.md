# Mote Context Map

**What user context exists, where it lives, how it reaches AI / features.**

_Last updated: 2026-11-14 — the turn model and its thread are built; Jev triage, layout and connector context are still plan._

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
| On-device cache | last known component tree and settings, for instant launch | No (mirror) |
| Keychain | session token | Yes, for identity only |
| iOS stores (EventKit etc.) | calendar, reminders, alarms | Yes; read through device tools on demand |

---

## 3. What reaches prompts / models

| Signal | Storage | → Prompt |
|---|---|---|
| Capability registry (what this build can do) | compiled in, reported to Convex | stable system prefix |
| Component vocabulary + tool definitions | Convex code | stable system prefix |
| Current layout | `components` | compact summary each turn |
| Recent conversation | agent component thread | the component's default recent-message window |
| Which model is answering | `installs.model` | one line appended to the system prompt |
| Settings (incl. the character's name) | `settings` | short block |
| Connector / device data | fetched by tool call | only when a tool returns it |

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
