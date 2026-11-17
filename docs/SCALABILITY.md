# SCALABILITY.md — Mote

> Track shortcuts that won't scale. Audit before multi-user / multi-device / paid tier.

> **Last updated:** 2026-11-17

---

## Operating principles

1. Single-user-now ≠ forever — migration story required **from launch preparation on**. Until then, and only until then, there is no backwards compatibility to keep: reshape or reset stored data instead of migrating it (James, 2026-11-17; see `docs/DESIGN.md`).
2. Greppable debt: `// scale: …` at call sites.
3. Every model call is server-side and attributable to a user, so limits can be added in one place.

---

## Known debt

- [ ] Rate limits exist (20 turns/min per install, 600/hour global) but there is no dollar spend cap, and anyone who extracts the deployment URL can mint installs. Needs App Attest or sign-in before external testers.
- [ ] Anonymous identity only; losing the install loses the Mote until M8.
- [ ] Provider keys are shared app-wide; no bring-your-own-key.
- [ ] Connection tokens are plain fields in Convex. Each tool call opens a fresh MCP session; nothing is pooled. A connection's tool list is only refreshed by re-adding it.
- [ ] Layout and settings sent to the model in full each turn (capped at 40 components, 30 added settings).
- [ ] The `changes` undo log and finished `deviceActions` rows are never pruned.
- [ ] Phone tool results (calendar titles, reminder text) are stored in the thread history like any tool result.
- [ ] `history:list` returns the newest 200 messages in one page; no paging in the list UI.
- [ ] Thread context is whatever the agent component's default window includes; no summarisation of long histories yet.
- [ ] gsv-ios-kit pinned by revision instead of a tag.

---

## Good patterns (keep)

- Bundle ID `com.gsv.*` + scripted TestFlight
- Secrets in Convex env, never in the binary
- UI as data + append-only ops log (cheap undo, cheap sync, cheap migration)
