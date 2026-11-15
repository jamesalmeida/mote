# DESIGN.md — Mote

> **An app that starts as a blank canvas with one orb you talk to, and becomes whatever you ask it to be.**

> **Last updated:** 2026-11-14

## Product vision

On first launch Mote is an empty screen and an orb. You talk to it. Nothing else is visible, although chat history, settings and text input already exist underneath. You ask for the things you want to see ("put a menu in the top left that shows our chat history", "where are the settings?") and they appear, are saved, and are there next launch. Over time each person's Mote becomes their own layout, and eventually their one dashboard for every digital thing they use that can share data or a connection.

"Mote" is the product name. The character is named by the user; asking what to call it is a natural first conversation.

_Primary surface: the canvas (orb + whatever the user has asked for). Bundle ID: `com.gsv.mote`._

## Core principles

1. **Capabilities exist before UI does.** History, settings, typing, model choice and every connector are real from day one. UI is only ever a view the user asked for onto something that already works.
2. **The model describes UI; it never ships code.** UI is a tree of components from a fixed vocabulary, stored as data and drawn by a native renderer. This keeps the app inside App Review's rule against downloading code that changes features, and makes every change reversible.
3. **You can't brick it.** The orb can't be removed. A long press on it always opens Safe Mode, which is native UI outside the generated tree: build info now, undo and reset once there is something to undo.
4. **The server is the source of truth; the device keeps a copy.** Convex holds everything. The app caches the layout locally so launch draws the user's screen instantly, then catches up over a live subscription.
5. **Secrets never reach the app.** Provider keys live in Convex env. The app holds only its own session token, plus short-lived tokens Convex mints for realtime voice.
6. **Ask for permission when it's needed, never before.** Calendar, reminders, alarms and the rest are requested at the moment the user asks for something that needs them.

## Surfaces

### 1. Canvas
Full-screen background, the orb, and the user's component tree. Fixed anchor slots (top-left, top-right, bottom bar, and so on) plus panels and sheets that components can open.

### 2. Safe Mode
Long-press the orb. Native, not generated. Build section today; later undo history, "reset my layout", and sign-in.

## How a turn works

```
speech ──on-device STT──▶ text ──▶ Convex action
                                     │ 1. Jev triage: chat? UI change? connector? device action?
                                     │ 2. chosen model runs with the tool set triage picked
                                     │ 3. tool calls execute:
                                     │      UI tools      ─▶ write `components` / `settings`
                                     │      connector tools ─▶ MCP / HTTP from Convex
                                     │      device tools  ─▶ queue a `deviceActions` row
                                     ▼
app ◀── live subscription: new components appear, reply text arrives ──▶ TTS
app runs queued device actions (EventKit etc.) and writes results back
```

Because tools write to the database and the app subscribes, UI "pops in" with no special plumbing: the renderer just redraws when rows change.

## Component model

A component is one row: `type`, `slot` (where it sits), `props` (label, icon, style), an optional `source` (what data it shows) and an optional `action` (what a tap does).

| Part | First vocabulary | Grows with |
|------|------------------|------------|
| Types | icon button, text, list, text input, toggle, picker, panel/sheet | cards, charts, grids |
| Sources | `chat.history`, `settings.all` | `calendar.today`, `reminders.open`, connector queries |
| Actions | open panel, send message, set setting | run device tool, run connector tool |

The model can only build what the vocabulary can express. That is the deliberate trade against free-form generated code; the vocabulary is the thing we extend release by release. The example in the vision is just: an icon button in `top-left` whose action opens a panel containing a list bound to `chat.history`.

Model tools (first set): `add_component`, `update_component`, `remove_component`, `add_setting`, `set_setting`, `list_capabilities`. Every change is appended to an ops log so "undo that" and reset are cheap.

## Data model (Convex)

| Table | Holds |
|-------|-------|
| `installs` | Identity. Anonymous per-install first (Keychain secret, stored hashed); also holds the chosen model. Sign in with Apple later, when the user asks to keep or move their Mote. |
| agent component thread | Every turn: role, text, model used, tool calls. Saved from the first word, shown only when asked for. (Lives in the agent component's tables, keyed by `installs.threadId`, instead of a hand-rolled `messages` table.) |
| `components` | The user's UI tree, one row per component. |
| `layoutOps` | Append-only log of UI changes, for undo and reset. |
| `settings` | Built-in and user-added settings: key, type, value, label. Built-ins exist with no UI until requested. |
| `connections` | Outside sources: MCP servers, API-key services, iOS integrations; status and scopes. Credentials stored server-side only. |
| `deviceActions` | Queue of tool calls that must run on the phone, with their results. |

## Models and providers

Keys are Convex environment variables: `ANTHROPIC_API_KEY`, `OPENAI_API_KEY`, `XAI_API_KEY`, `GOOGLE_API_KEY`, `TYPESAFE_API_KEY` (Jev).

- **One internal message and tool format, one adapter per provider** (Anthropic, OpenAI, xAI, Google). Switching models never changes the tools or the stored history. Implemented with Convex's agent component (threads + messages) over the AI SDK's provider packages, as the Convex guidelines require for durable LLM conversations.
- Models are addressed as `provider:model`. The default is `anthropic:claude-opus-5-5` at low effort. A small tested catalog (`convex/models.ts`) is what the person can switch between by voice today.
- **Which model answers is a built-in setting**, so comparing providers is itself something you ask the orb for ("let me pick the model").
- **Jev makes the cheap, fast calls** before the expensive model runs: what kind of request this is, which tools to load, whether to ask a clarifying question. Same pattern as Memex's tag suggestions (`@typesafe-ai/sdk`, System One).

## Voice

Two interchangeable engines behind one "voice engine" setting, so they can be compared by ear.

| Engine | How | Providers | When |
|--------|-----|-----------|------|
| **Pipeline** | on-device speech recognition → any text model → speech synthesis | all four | first; makes model comparisons like-for-like |
| **Realtime** | speech-to-speech session straight from the phone, using a short-lived token minted by Convex; tool calls forwarded to the same Convex executor | OpenAI Realtime (WebRTC), xAI Voice Agent API (WebSocket), Gemini Live (native audio) | after the pipeline works |

As of 2026-11, a web check found no first-party Anthropic speech-to-speech API, so Claude models run through the pipeline engine. Token lifetimes, Gemini's API version for ephemeral tokens and its synchronous-only function calling were reported by secondary sources; confirm against official docs when building the realtime engine.

## Connections (later milestones)

- **MCP servers and API-key services** are called from Convex actions. Adding one is a conversation; its tools join the model's tool list and its data becomes a `source` components can bind to.
- **iOS integrations** (calendar and reminders via EventKit, alarms and timers via AlarmKit, Live Activities via ActivityKit, notifications) run on the phone as device tools.
- **Build-time constraint:** every iOS permission string and entitlement must be compiled into the app, and Live Activities need a widget extension target. So each integration ships in a build, and declaring one before it is used invites App Review questions. The capability registry tells the model what this build can actually do.

## Privacy / security architecture

- Provider keys and connector credentials: Convex only.
- Leaves the device: transcribed text (pipeline) or audio (realtime engine) to the chosen provider; the user's layout, settings and history to Convex.
- Stays on device: speech recognition in the pipeline engine; raw calendar/reminder stores (only what a tool call returns is sent).
- Debug builds talk to the Convex dev deployment, Release/TestFlight to prod. Never point Debug at prod.

## Non-goals

- Generating or downloading executable code (Swift, JS, web views as an escape hatch).
- A default tab bar, onboarding flow or settings screen. If it's visible, someone asked for it.
- Shipping every connector before the talk → build → persist loop feels good.

## Open design work

- Vocabulary v1: exact prop schema per component type, and how slots resolve collisions.
- How the model sees the current layout cheaply on every turn (cached prefix vs. `list_components` tool).
- Barge-in and end-of-speech detection in the pipeline engine (a Jev candidate).
- Dark mode: the canvas follows the system today; making it a built-in setting is the obvious first "change how you look" request.
