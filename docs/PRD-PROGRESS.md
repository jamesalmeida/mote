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

---

## Known gaps

- [ ] gsv-ios-kit is pinned by **revision** (unmerged branch `cursor/reexport-jakub-kits-eda3`), not `exactVersion`. Move to the tag once it lands.
- [ ] No tests yet (nothing with logic to test until M2).
- [ ] App icon is a generated placeholder.
- [ ] Duo fold behavior checked on the simulator only, not a physical Duo.
