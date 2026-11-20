# Mote

> **An app that starts as a blank canvas with one orb you talk to, and becomes whatever you ask it to be.**

On first launch Mote is an empty screen and an orb you talk to. You ask for the things you want to see, such as a menu with your chat history, a settings button or a text field, and they appear, are saved, and come back next launch. Each person's Mote ends up unique, and over time it becomes their one dashboard for every service they use.

> **Status:** On TestFlight (`2026.11.18.1`): talk or type, any of four AI providers answers in a natural voice, and asking for UI puts native components on screen that persist. Also live calls with OpenAI or Grok, talking over Mote and muting mid-answer, memory, location, routines that run by themselves, web search, pictures and the camera, the share sheet, screen sharing, timers and alarms with Live Activities, calendar and reminders (agenda, month and day-timeline views), a permissions list, one Mote across your devices, and outside services over MCP — see [`docs/DESIGN.md`](docs/DESIGN.md).

**Bundle ID:** `com.gsv.mote`

## What it is

- **Blank by default.** Nothing is on screen until you ask for it.
- **Built by talking.** A model adds, changes and removes native UI through tool calls.
- **Remembered.** The layout is data in Convex, cached on device, redrawn on every launch.
- **Unbrickable.** The orb can't be removed; long-press it for Safe Mode.
- **Connected, eventually.** MCP servers, API-key services and iOS itself (calendar, reminders, alarms, Live Activities).

## Tech stack

- **iOS:** Swift + SwiftUI, XcodeGen, iOS 26.0+
- **Shared UI:** [gsv-ios-kit](https://github.com/jamesalmeida/gsv-ios-kit) (`GSVAbout`, `ThinkingOrbsKit`)
- **Backend:** Convex (agent + rate-limiter components; `npm test` for the backend suite)
- **AI:** Anthropic, OpenAI, xAI, Google; Jev for routing. Keys in Convex env.

## Getting started

### Prerequisites

- Xcode (version for 26.0+)
- Apple Team `WZRRA4NFBY`
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`)
- Access to the private `gsv-ios-kit` repo (resolved over git by SwiftPM)

### Quick start

```bash
cd mote
npm install               # Convex CLI + backend deps
xcodegen generate
open Mote.xcodeproj
```

## Releasing to TestFlight

```bash
bash scripts/archive-testflight.sh --archive-only
bash scripts/archive-testflight.sh --confirm
```

See [`docs/TESTFLIGHT-RELEASE.md`](docs/TESTFLIGHT-RELEASE.md).

## Working with AI agents

- **[`CLAUDE.md`](CLAUDE.md)** is the agent entry point.
- Docs chain: `DESIGN` → `DESIGN_LANGUAGE` → `PRD` → `ROADMAP` → `STRATEGY` → `PRD-PROGRESS`.
- Update `docs/PRD-PROGRESS.md` when shipping.

## Project structure

```
mote/
├── project.yml             # XcodeGen source of truth
├── Mote/                   # app sources
├── scripts/archive-testflight.sh
├── docs/
├── CLAUDE.md
└── README.md
```

## License

Copyright © 2026 James Almeida. All rights reserved.
