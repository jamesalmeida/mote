# GSV iOS Kit — shared UI across apps

Cross-app SwiftUI for GSV iOS lives in **[gsv-ios-kit](https://github.com/jamesalmeida/gsv-ios-kit)** (local clone: `~/dev/gsv-ios-kit`).

Sister apps: **Poaster**, **Sidney**, **Memex**, **Konteks** (and new apps from this template).

## Depend correctly

- SPM URL: `https://github.com/jamesalmeida/gsv-ios-kit.git`
- Pin with **`exactVersion`** (e.g. `0.1.0`) — bump when adopting a new tag
- **Mote exception (2026-11-14):** `project.yml` pins the kit by **`revision:`** `4014d753…` because `ThinkingOrbsKit` only exists on the unmerged kit branch `cursor/reexport-jakub-kits-eda3` (latest tag `v0.2.26` has no orb product, and that branch does not include `v0.2.26`'s `GSVChatUI` changes). When the branch is merged and tagged, switch to `exactVersion` and delete this line.
- Link the product you need (today: **`GSVAbout`**, **`GSVChatUI`**, plus re-exported upstream kits when needed)
- **Do not** use a local `path:` dependency. Xcode only allows one open project to own a path-local package (“already opened from another project”).

## What’s in the kit today

| Product | Use |
|---------|-----|
| `GSVAbout` | Settings → **Build**: marketing version, `YYYY.MM.DD.N` build, Release notes browser |
| `GSVChatUI` | Chat chrome: bubbles, action chips, in-field composer, header controls |
| `ThinkingOrbsKit` | Re-export of Jakubantalik thinking-orbs SwiftUI port — pin lives in the kit (`UPSTREAM.md`) |
| `BorderBeamKit` | Re-export of Jakubantalik border-beam SwiftUI/Metal port |

Bundle `RELEASE-NOTES.md` in the **app** target. Preferred headers:

```markdown
## 2026.07.17.5 — 2026-07-17
- What testers should notice
```

```swift
import GSVAbout
// inside Form / List:
GSVBuildSection()
```

## Upstream monorepo kits (no root Package.swift)

When an upstream library is a **monorepo without a root `Package.swift`**, SPM cannot add a git subdirectory. **Do not vendor copies into each app.**

**Pattern (required):**

1. Pin the upstream repo by **commit SHA** inside **gsv-ios-kit** under `Vendor/` (kit `*Kit` trees; see kit `UPSTREAM.md`).
2. Re-export each real iOS port as an **SPM product** on gsv-ios-kit (`path:` into the vendor tree — no duplicate under `Sources/`).
3. Apps depend on gsv-ios-kit via **git SPM** and link the product, e.g. `.product(name: "ThinkingOrbsKit", package: "gsv-ios-kit")`.
4. **Bump the pin SHA** in gsv-ios-kit (sync script + tag) to pull new kits — do not rewrite every consumer.
5. Only re-export ports that **actually exist** upstream (`packages/<name>/ports/ios/<Name>Kit` with a `Package.swift`). Do not invent iOS ports.

Prefer a full-repo git submodule under `Vendor/` when that works for consumers. Today SPM/Xcode does **not** initialize submodules when resolving a package URL, and some upstream trees ship large build artifacts — so gsv-ios-kit pins a **kit-tree snapshot** at the same relative paths and records the SHA in `UPSTREAM.md`. The product surface for apps is the same either way.

**Anti-pattern:** copying `ThinkingOrbsKit` (or any upstream port) into Konteks / Sidney / etc. Use the kit product instead.

## When to suggest adding to the kit

Agents **should proactively suggest** extracting into `gsv-ios-kit` when:

- You’re about to build UI/chrome that **another GSV app already has or will need** (chat bubbles/composer, settings rows, empty states, release-notes-style browsers, etc.)
- You’ve copy-pasted the same SwiftUI across two apps, or you’re about to
- A feature is **view-shell / presentation** with a clear protocol boundary — not product brain
- You’re about to vendor an upstream iOS port that lacks a root Package.swift (use the re-export pattern above)

**Keep in the app:** Convex, auth, HealthKit, LLM routers, rewrite/OCR pipelines, product themes (`KX`, `SidneyTheme`), domain models.

**Workflow:** propose → implement in `~/dev/gsv-ios-kit` → tag → bump `exactVersion` in consumers → adopt. Don’t silently change the kit mid-app-session without saying so; coordinate if other apps are open.

## `GSVChatUI` quick start

```swift
import GSVChatUI

GSVChatView(
    messages: displayMessages,
    draft: $draft,
    pendingAttachments: $attachments,
    isSending: isSending,
    focused: $focused,
    onSend: send,
    emptyState: { EmptyView() },
    menuTop: { /* e.g. Health toggle */ }
)
```

Action/tool chips: emit `GSVChatMessage(kind: .action(...))`. Kit displays only — apps run tools.

See the kit repo `README.md` / `UPSTREAM.md` for the source of truth.
