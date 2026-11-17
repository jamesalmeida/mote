# DESIGN.md — Mote

> **An app that starts as a blank canvas with one orb you talk to, and becomes whatever you ask it to be.**

> **Last updated:** 2026-11-17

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
7. **Build the system, not the feature.** Anything a standard iOS app can show, Mote should be able to build. The vocabulary is general parts that combine; a request the vocabulary can't express is answered by adding the general part, not a part for that one request. See "Build the system, not the feature" below.

## Surfaces

### 1. Canvas
Full-screen background, the orb, and the user's component tree. Fixed anchor slots (top-left, top-right, bottom bar, and so on) plus panels and sheets that components can open.

### 2. Safe Mode
Long-press the orb. Native, not generated. Build section today; later undo history, "reset my layout", and sign-in.

## How a turn works

```
speech ──on-device STT──▶ text ─┐
typed text / shortcut button ───┴▶ Convex action `turns:send`
                                     │ 1. find the install by its hashed token; rate limit
                                     │ 2. read the screen + settings; pick the model from the `model` setting
                                     │ 3. the model runs with the tools; each tool call is a mutation:
                                     │      set_component / remove_component ─▶ `components`
                                     │      set_setting / add_setting        ─▶ `settings`
                                     │      (every write logged to `changes` first)
                                     ▼
app ◀── live `canvas:get`: components appear as each tool call lands
app ◀── HTTP reply: the words ──▶ TTS (if `speakReplies`) ──▶ listen again (if `handsFree`)

phone:   a calendar/reminder tool queues a `deviceActions` row and waits ─▶ the app (watching
         `device:pending`) runs it with EventKit ─▶ `device:complete` ─▶ the tool returns

service: a connection's tool ─▶ the server calls the MCP endpoint with the stored token ─▶ text back

jev:     while the turn is being put together, one call asks Jev which tool groups and which memories
         the message needs (`convex/route.ts`); memories are chosen by it, tool picks are only recorded
```

Because tools write to the database and the app subscribes, UI "pops in" with no special plumbing: the renderer just redraws when rows change.

## Component model

A component is one row: a `key` the model chose, a `type`, where it sits (`slot` on the canvas, or `parent` panel), a few display fields (`label`, `icon`, `text`), an optional `source` (what data it shows) and an optional `action` (what a tap does). The rules live in `convex/layout.ts`; the Swift mirror is `CanvasModels.swift`.

| Part | Built | Grows with |
|------|-------|------------|
| Types | `button`, `panel` (a sheet, or a drawer from either side), `list`, `text`, `textInput`, `setting` (a control for one setting) | cards, charts, grids |
| Slots | `topLeading`, `top`, `topTrailing`, `leading`, `trailing`, `bottomLeading`, `bottom`, `bottomTrailing` (the center is the orb's) | free placement |
| Sources | `chat.history`, `settings.all`, `models.available`, `calendar.today`, `calendar.upcoming`, `reminders.open`, `alarms.all`, `memories.all` | connector queries |
| Actions | `openPanel`, `closePanel`, `sendMessage`, `sendImage`, `setSetting`, `startListening`, `shareScreen`, `exportChat` | run device tool, run connector tool |

The model can only build what the vocabulary can express. That is the deliberate trade against free-form generated code; the vocabulary is the thing we extend. The example in the vision is just: an icon button in `top-left` whose action opens a panel containing a list bound to `chat.history`.

### Build the system, not the feature

The goal is that Mote can put any standard iOS component on screen, in any sensible combination. That only scales if the vocabulary is a small set of general parts. The table above is not that yet: it grew one request at a time, and each addition cost three matching edits and an app release.

**The rule.** Before adding a type, source or action, name the general part the request is an instance of, and build that part. A new part should be usable by requests nobody has made yet. If a one-off is still the right call, record it in the list below so it gets folded in later.

**Where the vocabulary is going** (direction, not built):

| Part | General form |
|------|--------------|
| Tree | Components nest freely: containers (stack, section, form, tabs) hold controls and display parts. Slots and panels become two kinds of container. |
| Controls and display | The standard set: toggle, slider, stepper, picker, date picker, menu, text field; text, image, label, progress, gauge, chart, map. One native renderer each, written once. |
| Data | A registry of named sources, each with known fields. One list part whose rows are a template bound to those fields. No Swift view per source. |
| Values | A control binds to a value (a setting, or state the tree holds) so it has somewhere to read and write. |
| Actions | A few verbs that take parameters, including "this row": open, close, set a value, share data, send a message, run a tool. |
| Placements | Toolbar, swipe action, context menu, alert and confirmation as places any component can go. |
| Capability | The app tells the server which parts it can draw, so the model is never offered one the installed build would ignore. |

A new standard part still needs an app release once, for its renderer. After that, every combination of parts works without one. Custom drawing and custom logic stay out: that is code (see Non-goals).

**One-offs to fold in.** Each is a feature-shaped part that the general form replaces:

- `exportChat` action → "share data" with the conversation as the data.
- `memories.all` and its own view (`MemoriesList`), like the calendar, reminder, alarm and model lists → the source registry and a row template; "forget" becomes a swipe action that runs a tool.
- `PanelView.barButtons` (buttons move to the top bar only when the panel's one list is the conversation) → a toolbar placement.
- `sendImage` and `shareScreen` actions → "run a tool" with parameters.
- `setting` as its own type → a control bound to a value.

**No backwards compatibility yet.** This is temporary and ends when we get ready to launch. Until then, stored shapes, tool names and the app/server contract can change freely; stored screens are reshaped or reset, not carried in old forms. From launch preparation on, every such change needs a migration and has to work with installed builds.

Model tools: `set_component` (create or replace by key), `remove_component`, `clear_screen`, `undo_last_change`, `set_setting`, `add_setting`, `remove_setting`. There is no capability-listing tool: the vocabulary, the current screen and the current settings are in the prompt every turn. A request that breaks a rule is answered with a sentence saying what to fix, so the model corrects itself instead of failing the turn. Every write is logged first, so "undo that" and clearing the screen are cheap and reversible.

## Data model (Convex)

| Table | Holds |
|-------|-------|
| `installs` | Identity. Anonymous per-install first (Keychain secret, stored hashed); also holds the chosen model. Sign in with Apple later, when the user asks to keep or move their Mote. |
| agent component thread | Every turn: role, text, model used, tool calls. Saved from the first word, shown only when asked for. (Lives in the agent component's tables, keyed by `installs.threadId`, instead of a hand-rolled `messages` table.) |
| `components` | The user's UI tree, one row per component. |
| `changes` | Undo log for components **and** settings. Everything one request changes shares a batch, so undo reverts the request. |
| `settings` | Stored values, plus the definition of any setting the person added. Built-ins (`model`, `appearance`, `handsFree`, `speakReplies`, `assistantName`) are defined in `convex/settings.ts` and exist with no UI until requested. Added settings are shown to the model every turn, so they work as preferences. |
| `connections` | Outside services reached over MCP: name, address, cached tool list, and the token (server-side only, never returned to the app or shown to the model). |
| `deviceActions` | Queue of tool calls that must run on the phone, with their results. The turn waits on the row; the app watches `device:pending` and answers with `device:complete`. |

## Models and providers

Keys are Convex environment variables: `ANTHROPIC_API_KEY`, `OPENAI_API_KEY`, `XAI_API_KEY`, `GOOGLE_API_KEY`, `TYPESAFE_API_KEY` (Jev), and for push `APNS_KEY`, `APNS_KEY_ID`, `APNS_TEAM_ID`.

- **One internal message and tool format, one adapter per provider** (Anthropic, OpenAI, xAI, Google). Switching models never changes the tools or the stored history. Implemented with Convex's agent component (threads + messages) over the AI SDK's provider packages, as the Convex guidelines require for durable LLM conversations.
- Models are addressed as `provider:model`. The default is `anthropic:claude-opus-5-5` at low effort. A small tested catalog (`convex/models.ts`) is what the person can switch between by voice today.
- **Which model answers is a built-in setting**, so comparing providers is itself something you ask the orb for ("let me pick the model").
- **Jev makes cheap, fast yes/no calls, and one runs in front of every turn** (`convex/route.ts`, `@typesafe-ai/sdk`, System One, the pattern Memex uses for tags). Measured from Convex on 2026-11-15: 45 to 120 ms for one call asking about eleven tool groups and sixty memories. An earlier note here said a triage call cost more than it saved; that was never measured against Jev and was wrong. The call runs beside the turn's other preparation, so it adds almost nothing. Today it does two things. It chooses which memories go in the prompt once there are more than forty. And it records which tool groups it would have picked next to the groups the turn really used (`routing` table, `npx convex run route:report`); every tool still goes to the model. Withholding tools by group waits on that record showing Jev doesn't leave out a group that was needed, and on a way for the model to ask for a group it wasn't given. It fails open: no key, an error or a slow answer change nothing about the turn. The message, Mote's previous reply and the memory texts are what Jev sees.

## Voice

Two interchangeable engines behind one "voice engine" setting, so they can be compared by ear.

| Engine | How | Providers | When |
|--------|-----|-----------|------|
| **Pipeline** | on-device speech recognition → any text model → speech synthesis (a neural voice streamed from the server a sentence at a time; the phone's own synthesizer when that fails or is chosen) | all four | built; makes model comparisons like-for-like |
| **Realtime** | speech-to-speech session straight from the phone, using a short-lived token minted by Convex; tool calls forwarded to the same Convex executor | OpenAI Realtime (WebRTC), xAI Voice Agent API (WebSocket), Gemini Live (native audio) | after the pipeline works |

The orb is the pipeline's only display. Each phase has one look that never varies (ring at rest, ball of dots listening, orbiting dots thinking, ribbon speaking), it moves with the loudness of whoever is talking, and a caption underneath names the phase until the person turns it off. A second caption shows Mote's own words as they are spoken (or the whole reply when speech is off), because an answer that can only be heard, or only found in a history panel, is easy to miss. This came from the first device test: with a different shape on every tap and no words, the states could not be learned.

As of 2026-11, a web check found no first-party Anthropic speech-to-speech API, so Claude models run through the pipeline engine. Token lifetimes, Gemini's API version for ephemeral tokens and its synchronous-only function calling were reported by secondary sources; confirm against official docs when building the realtime engine.

## Connections (later milestones)

- **MCP servers** are called from Convex. Built: a connection is added by touch in Safe Mode (name, address, optional token), its tools are listed once and cached, and they join the model's tools. Adding one is deliberately **not** a conversation, because a token must never be spoken or typed into a chat; the model points people to Safe Mode. Planned: a connection's data as a `source` components can bind to, and plain API-key services.
- Addresses must be public `https`; the server refuses localhost and private ranges, since it is the one making the request.
- What a service returns is treated as information, not instructions, and is clipped before it reaches the model.
- **iOS integrations** run on the phone as device tools. Built: calendar and reminders via EventKit (read, create, change, move, delete, tick off; any calendar or list by name); timers and alarms via AlarmKit, delivered as a notification instead when the person refuses alarms. Live Activities via ActivityKit: a running timer gets one, and the person can ask for others (a title, a line, an icon, and a countdown or a percentage). They change only when the person tells Mote, since there is no push path yet.
- **Pictures** reach Mote two ways: attached in the app (a photo button on a text field, or a button that sends one, both added only when asked for) and shared from another app through the share sheet, which also takes links and text and shows the reply in place. The app shrinks a picture before upload; the server stores it against the install and hands the model its address.
- **Seeing the screen.** The person can start a system screen broadcast to Mote and then talk to it from any app. A broadcast extension holds the latest frame; when a question is asked, that one frame is uploaded and sent with it. Mote never watches continuously, and can't act on the phone. For the conversation to continue with Mote minimized, the app holds one audio session open and keeps the microphone on for as long as sharing lasts.
- **Web search** is one ordinary tool on the server (`convex/search.ts`), not each provider's built-in search, so a conversation can change model mid-way; only the plain-text answer is stored.
- **Display never goes through the server.** A calendar or reminders list is drawn by the app straight from EventKit. The server and the model only see phone data when a tool call for the person's request returns it.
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

- Reshaping the vocabulary into the general parts under "Build the system, not the feature": nesting and the source/row-template split first, since the rest builds on them. Real requests the vocabulary couldn't express (issues labelled `from-mote`) say which parts to add next, not which features to add.
- The current layout and settings are sent in full each turn, after the stable part of the prompt. Fine at 40 components; revisit with prompt caching once turns are streamed.
- Barge-in and end-of-speech detection in the pipeline engine (a Jev candidate).
