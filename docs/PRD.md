# PRD — Mote

> **Status:** v0.1  
> **Last updated:** 2026-11-14  
> **Author:** James Almeida  
> **Domain:** TBD  
> **Bundle ID:** `com.gsv.mote`

Product strategy. Architecture → `docs/DESIGN.md`. Sequencing → `docs/ROADMAP.md`.

---

## 1. Vision

An app that starts as a blank canvas with one orb you talk to, and becomes whatever you ask it to be: eventually each person's ground-zero dashboard for every digital thing they use.

## 2. Problem

- Every app decides its own layout, and every service lives in its own app.
- Assistants can talk about your stuff but can't become the place you look at it.

## 3. Solution

- A canvas that is empty until you ask for something.
- A model that adds, changes and removes native UI by conversation, and remembers it.
- Connections to outside services and to iOS itself, added the same way: by asking.

## 4. Target user

**Primary:** James, dogfooding.  
**Not the user (yet):** anyone else. External testers wait for cost caps and accounts.

## 5. Success criteria

### v0 — personal validation
- [ ] Installed from TestFlight
- [ ] A week of daily use in which the layout was built entirely by voice
- [ ] At least one outside source on the canvas that replaces opening another app

## 6. Monetization

Deferred. Server-side model costs mean any public version needs a paid tier or bring-your-own-key.

## 7. Risks

| Risk | Likelihood | Impact | Mitigation |
|---|---|---|---|
| Voice latency makes the orb feel slow | High | High | Pipeline first for correctness, realtime engines in M5; Jev for fast routing |
| Component vocabulary too small to feel magical | Medium | High | Grow it from real requests that failed; log every "I can't build that yet" |
| App Review reads generated UI as downloaded code | Low | High | Declarative data + native renderer only; never ship or fetch code |
| A blank screen confuses reviewers and new users | Medium | Medium | The orb speaks first on a fresh install; review notes explain the concept |
| Unbounded model spend per user | Medium | Medium | Per-user caps in Convex before any external tester |

## 8. Out of scope (MVP)

- Web or Android clients, sharing layouts between users, a component marketplace.

## 9. Open questions

1. Does the orb speak first on a fresh install, or wait?
2. Is typed input available before the user asks for it (accessibility)? Leaning yes, behind Safe Mode.
3. Final App Store name: plain "Mote" is taken; the listing is "Mote AI" for now and can change until App Store submission.
