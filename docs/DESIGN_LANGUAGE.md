# DESIGN_LANGUAGE.md — Mote

> **Last updated:** 2026-11-14

> Visual + interaction contract. Read `DESIGN.md` first. **This doc wins** over ad-hoc UI.

---

## 1. Foundations

### 1.1 Color tokens

```
--bg       system background (white in light, black in dark)
--ink      #1C1C1C light / #F5F5F5 dark   (AccentColor asset)
--accent   same as ink: Mote has no brand color of its own
```

The app is monochrome on purpose. Color belongs to the user: it arrives when they ask for it.

### 1.2 Type / radii / motion

- System fonts and Dynamic Type only.
- The orb is the only thing that moves unprompted. Generated components appear with a short fade and scale; nothing bounces.
- Respect Reduce Motion (the orb already freezes).

### 1.3 Materials (Liquid Glass / etc.)

- Glass for **chrome** the user asked for (corner buttons, bars), not for content.
- Interactive glass inside `GlassEffectContainer`.

---

## 2. Layout

- First launch: background and the orb, centered on the physical screen (not the safe area). Nothing else. No title, no hint text, no tab bar.
- Universal: iPhone, iPad and iPhone Duo all render natively. On a partly folded Duo the orb moves to the trailing half (book fold) or lower half (table fold) so it never sits across the hinge (`FoldAwareCenter`).
- Generated components sit in named anchor slots around the orb; panels and sheets open over it.
- The orb never moves off screen and is never covered permanently.

---

## 3. Components

| Component | Spec |
|-----------|------|
| Orb | `ThinkingOrb` sized to 42% of the shorter edge of its area, clamped 140–260 pt (≈168 on an iPhone). Phases: idle `.breathing`, listening `.listening`, thinking `.working`, speaking `.composing`. Tap: start/stop a turn (steps phases until voice lands). Long-press 0.6 s: Safe Mode. |
| Safe Mode | Standard sheet, `Form`, inline title, Done button. Plain system styling so it never looks like generated UI. |
| Generated components | Specified with the vocabulary in M3. |

**Cards:** default no cards unless they're the interaction container.

---

## 4. Copy / accessibility

- The orb is a single accessibility element labelled with its phase ("Mote, listening"), with a named action for Safe Mode.
- Mote's own words are spoken, not printed, unless the user has asked to see them.
- Never put instructions on the canvas to explain the app. If guidance is needed, the orb says it.
