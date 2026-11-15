# Mote Progress Tracker

> **Last updated:** 2026-11-14

> Bundle ID: `com.gsv.mote`

---

## Milestone status

| # | Milestone | Status |
|---|---|---|
| M0 | Foundation + archive script | ✅ |
| M1 | First TestFlight | ✅ |
| M2 | Talk | 🟡 |
| M3 | Build | ⏳ |
| M4 | Grow | ⏳ |
| M5 | Realtime voice | ⏳ |
| M6 | Device tools | ⏳ |
| M7 | Connections | ⏳ |
| M8 | Accounts | ⏳ |

**Legend:** ✅ done · 🟡 in progress · ⏳ pending

---

## M0 — Foundation

- [x] Repo scaffold from `template-ios-docs`
- [x] XcodeGen project, bundle ID `com.gsv.mote`, team `WZRRA4NFBY`, build `2026.11.14.1`
- [x] Canvas + orb (four phases) + Safe Mode with `GSVBuildSection`
- [x] Placeholder 1024 opaque app icon; all four orientations; `ITSAppUsesNonExemptEncryption = false`
- [x] `scripts/archive-testflight.sh`
- [x] Docs chain
- [x] Debug build verified on simulator (iPhone 18 Pro, iOS 27.2)
- [x] Unsigned Release archive compiles

## M1 — First TestFlight

_Shipped: `2026.11.14.1` (first build), `2026.11.14.2` (universal: iPad + iPhone Duo)._

- [x] Initial commit `9b60143`; private GitHub repo `jamesalmeida/mote`
- [x] Register App ID `com.gsv.mote` (name "Mote", registered 2026-11-14 via ASC API; no capabilities enabled yet)
- [x] Create ASC app — listing name "Mote AI", SKU `mote-ios`, Apple ID `6835010483`; filled into `docs/TESTFLIGHT-RELEASE.md`, `CLAUDE.md`, `scripts/archive-testflight.sh`
- [x] `bash scripts/archive-testflight.sh --archive-only` (signed rehearsal)
- [x] `bash scripts/archive-testflight.sh --confirm` — build `2026.11.14.1` uploaded 2026-11-14
- [x] James added as internal tester; build installed (confirmed on iPad 2026-11-14)
- [x] Universal app: native on iPad and iPhone Duo; fold-aware orb (verified on simulators: iPad Pro 11", Duo open / half-open / closed)

## M2 — Talk (code complete, not yet on TestFlight)

- [x] Convex project `mote` in team `gsv`; five keys set on dev + prod; backend deployed to both
- [x] `turns:send`: words in, spoken-style reply out, stored in the install's agent thread
- [x] Four providers behind `provider:model` (Anthropic, OpenAI, xAI, Google), each run through a real turn on dev
- [x] Switch models by voice (`list_models`, `set_model`); choice persists per install
- [x] Anonymous install identity (Keychain secret, stored hashed); per-install + global rate limits; 40 s timeout; fallback to the default model
- [x] App: on-device speech recognition → server → system speech synthesis; orb phases driven for real; failures spoken
- [x] Verified in the simulator: typed test turn end to end (~3 s), spoken error path, Safe Mode status
- [ ] **Not verified: the microphone path on a real device.** The simulator has no on-device speech model ("No compatible on-device speech audio format"), so listening, end-of-speech detection and the hands-free loop are untested
- [ ] Not verified: how the system voice sounds; Jev key (set, unused until M4)

---

## Known gaps

- [ ] gsv-ios-kit is pinned by **revision** (unmerged branch `cursor/reexport-jakub-kits-eda3`), not `exactVersion`. Move to the tag once it lands.
- [ ] No automated tests yet. First candidates: `resolveModel`, the turn action with `mockModel`, and `Conversation` phase transitions.
- [ ] `google:gemini-3.8-flash` never answers on the generateContent API (Google points to its Interactions API); the catalog uses `gemini-3.5-flash`.
- [ ] The speech listener is a second copy of Relay's; a third user means moving it to gsv-ios-kit.
- [ ] App icon is a generated placeholder.
- [ ] Duo fold behavior checked on the simulator only, not a physical Duo.
