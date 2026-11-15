# TestFlight releases — Mote

> **Last updated:** 2026-11-14 — Scripted path is **primary** (Konteks / Memex / Sidney model).

`scripts/archive-testflight.sh` takes a committed build to TestFlight: **archive (Release, generic iOS device) → cloud-signed export → upload**.

## One-time setup

1. **ASC Team Key** with **ADMIN** role (App Manager keys fail cloud signing).
2. `.p8` → `~/.appstoreconnect/private_keys/AuthKey_<KEYID>.p8`
3. **`.env.local`** (gitignored):

```bash
MOTE_ASC_KEY_ID=<key id>
MOTE_ASC_ISSUER_ID=<issuer uuid>
```

See `.env.example`. Optional fallback: `KONTEKS_ASC_*` in this file or `../konteks-ios/.env.local`.

4. **Bundle ID** registered + ASC app created: **`com.gsv.mote`**. App ID registered 2026-11-14 (name "Mote", no extra capabilities). ASC app created 2026-11-14: listing name **"Mote AI"** (plain "Mote" was taken), SKU `mote-ios`, Apple ID `6835010483`. The home-screen name stays "Mote" (`CFBundleDisplayName`).
5. **Team** `WZRRA4NFBY` in project / script.
6. App icon 1024 opaque; all four interface orientations (ASC 90474 otherwise).

## Shipping a build

```bash
bash scripts/archive-testflight.sh --archive-only   # rehearsal
bash scripts/archive-testflight.sh --confirm        # archive → upload
```

### Rules (agents)

- **Announce + explicit approval before every `--confirm`** — a commit or push is not approval. Uploads are batched (daily limit); ask once enough commits have accumulated.
- Refuse dirty binary-affecting paths (`ALLOW_DIRTY_DEPLOY=1` to override)
- **Never bumps** — committed `YYYY.MM.DD.N` wins (`manageAppVersionAndBuildNumber=false`)
- Archives in `build/testflight/` (gitignored)
- **Ship reply always includes the TestFlight deep link** (next to the build number) so James can open the app’s beta page on his phone in one tap

## Deep link (open TestFlight → Mote)

After an upload, include this in the ship reply:

**https://testflight.apple.com/v1/app/6835010483**

(`6835010483` is this app’s App Store Connect numeric id. Lookup: ASC API
`GET /v1/apps?filter[bundleId]=com.gsv.mote`.) Opens TestFlight to
Mote’s beta page (Install / Update once Apple finishes processing).
Per-build deep links aren’t reliably public; app-level is the practical one.

## Compliance notes

- Set `ITSAppUsesNonExemptEncryption` appropriately
- Document Health / AI / third-party data in review notes if applicable
- The app declares microphone, speech recognition, calendar and reminders usage. Each is requested only when the person asks for something that needs it; say so in review notes.

## What's New

Draft tester notes into `docs/RELEASE-NOTES.md` from commits since last upload, and mirror them into `Mote/Resources/RELEASE-NOTES.md` (the copy the app bundles for Safe Mode → Build).

## Build number

`CURRENT_PROJECT_VERSION` is set in `project.yml` in two places (project `settings.base` and the `Mote` target). Bump both, run `xcodegen generate`, commit, then archive. The script reads the number from the generated `project.pbxproj`.
