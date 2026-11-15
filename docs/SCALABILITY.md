# SCALABILITY.md — Mote

> Track shortcuts that won't scale. Audit before multi-user / multi-device / paid tier.

> **Last updated:** 2026-11-14

---

## Operating principles

1. Single-user-now ≠ forever — migration story required.
2. Greppable debt: `// scale: …` at call sites.
3. Every model call is server-side and attributable to a user, so limits can be added in one place.

---

## Known debt

- [ ] No per-user rate limit or spend cap (required before any external tester).
- [ ] Anonymous identity only; losing the install loses the Mote until M8.
- [ ] Provider keys are shared app-wide; no bring-your-own-key.
- [ ] Layout sent to the model in full each turn; needs a summary once trees get large.
- [ ] gsv-ios-kit pinned by revision instead of a tag.

---

## Good patterns (keep)

- Bundle ID `com.gsv.*` + scripted TestFlight
- Secrets in Convex env, never in the binary
- UI as data + append-only ops log (cheap undo, cheap sync, cheap migration)
