# Codex consult (challenge) — zavi-mac

- mode: challenge   project: zavi-mac   model: gpt-5.5   effort: xhigh   rc: 0   status: ok
- ts: 2026-06-19T17:40:20Z

## Prompt body

# Plan to challenge: Sparkle auto-update for Zavi (macOS, Swift 6, SwiftPM)

## Context (ground truth)
- Native Swift 6 SwiftPM macOS menu-bar dictation app "Zavi", macOS 15+. `origin/main` @ e669e75 (offline, whisper-only, notarized; v0.1.0 shipped as a manual DMG to GitHub Releases on a PRIVATE repo).
- App is NOT sandboxed (entitlements: mic + apple-events only). Hardened runtime ON. Signed `Developer ID Application: Himanshu Kumar (AR8U26HF34)`, notarized via ASC API key.
- Auto-update today = an 18-line NO-OP stub `Sources/zavi-app/Integrations.swift` gated on env `ZAVI_SPARKLE_FEED_URL`; logs "Add Sparkle SPM dep + EdDSA public key to enable." Called from `AppDelegate.applicationDidFinishLaunching` in `ZaviApp.swift`. NO real Sparkle, NO SUPublicEDKey, NO SUFeedURL.
- App entry: `ZaviApp.swift` (`@main`, MenuBarExtra + dashboard Window, `.commands{}`). Menu-bar dropdown in `MenuBar/MenuBarContent.swift`.
- Version source of truth = `Resources/Info.plist`: CFBundleShortVersionString=0.1.0, CFBundleVersion=1. make-app.sh copies Info.plist verbatim.
- `scripts/make-app.sh`: builds .app, codesign `--options runtime --timestamp --deep` with $ZAVI_SIGN_IDENTITY, optional notarize (ditto zip → notarytool submit --wait → stapler staple). NO DMG step anywhere (v0.1.0 DMG was made inline/manually). CI (.github/workflows/ci.yml) never triggers (path filter `mac/**` but sources are at repo root) and creates no release.
- CONVENTION (project memory): "No external SPM dependencies; functionality built in-house." Sparkle would be the FIRST external dep — deliberate exception.
- DEFECT CLASS #3 (recurring): on macOS 26, `swift_task_isCurrentExecutor` null-deref crashes the app when SwiftUI lays out DashboardView. Triggered historically by (a) linking llama (C++ global ctors destabilize Swift concurrency runtime) and (b) an @Observable coordinator owning actors. The crash fix (ObjC @try/@catch shims for AVFoundation NSExceptions, CObjCException) is on main via PR #14.

## Decision: USER chose
- Host appcast + update archives on an EXTERNAL public host (S3/R2/web) — base URL pending from user; SUFeedURL = <base>/appcast.xml, enclosure = <base>/Zavi-<version>.zip.
- "Done" = ship the feature + release tooling, verify MECHANICALLY (no real notarized test release now; true update-from-0.1.0 proven on next real release).

## Proposed implementation (single branch-PR task)
1. **Add Sparkle 2.x as SPM dependency** in Package.swift; link ONLY into the `zavi-app` executable target. (Deliberate exception to no-deps convention; documented in the existing stub + project memory.)
2. **Generate EdDSA key pair** with Sparkle's `generate_keys` tool (resolved from the SPM artifact under `.build/artifacts/.../Sparkle/bin/`). Private key stays in the user's login keychain (where `sign_update` reads it); public key → Info.plist. NEVER commit the private key. Done inside the (local, bypassPermissions) dispatch.
3. **Info.plist SU keys:** SUFeedURL=<host>/appcast.xml, SUPublicEDKey=<generated>, SUEnableAutomaticChecks=true, SUScheduledCheckInterval=86400, SUAutomaticallyUpdate=false (prompt before install). Establish a monotonic CFBundleVersion scheme (Sparkle compares CFBundleVersion).
4. **Replace the no-op stub** with a real `SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)` owned by AppDelegate. Add a "Check for Updates…" item in BOTH the SwiftUI `.commands` (CommandGroup after .appInfo) and the MenuBarExtra dropdown (MenuBarContent.swift) → `updater.checkForUpdates(_:)`. Keep `ZAVI_SPARKLE_FEED_URL` as a dev override of SUFeedURL.
5. **Release tooling:** extract the inline DMG flow into `scripts/make-dmg.sh` (hdiutil UDZO + /Applications symlink + codesign + notarize/staple) and add `scripts/make-appcast.sh` (ditto-zip the signed .app; run `sign_update` for the EdDSA signature; generate/update `appcast.xml` with version, shortVersionString, enclosure url/length, sparkle:edSignature, minimumSystemVersion=15.0). Orchestrate via `scripts/release.sh`. Feed/base URL read from env (default to the user's host base). Outputs to `dist/`; the script does NOT upload (keeps storage creds out) — prints exact upload instructions. Document a release runbook (docs/RELEASING.md).
6. **Verify mechanically (headless, no real notarized release):** fetch-whisper.sh → swift build + swift test green; make-app.sh release builds Zavi.app with Sparkle embedded (otool -L shows Sparkle.framework in Contents/Frameworks); **app launches on macOS 26 and DashboardView renders + a 3s dictation works without the executor crash** (defect #3 regression gate — new linked framework); both "Check for Updates…" items present and trigger a check; Info.plist SU keys correct; make-appcast.sh produces a well-formed appcast.xml whose sparkle:edSignature verifies against the public key.
7. **Update `.agent-memory/`** (Sparkle as deliberate dep exception in conventions.md; auto-update architecture as a new ADR; release/appcast tooling in repo-map.md; refresh current.md) and bump last_verified/source_commit.
8. delivery: branch-pr; small logical commits; security-reviewer + codex-review at the gate.

## Specific risks I want attacked
- Does linking Sparkle (ObjC/AppKit framework, load-time init, embedded XPC services Installer/Autoupdate) risk re-triggering the macOS-26 `swift_task_isCurrentExecutor` crash class (#3) the way llama did? How to de-risk / detect?
- **Code-signing nested Sparkle components:** make-app.sh uses `codesign --deep` (Apple-deprecated, known to mis-sign Sparkle's nested XPC services + Autoupdate.app + Updater.app). Do we need to sign each nested Sparkle component inside-out explicitly with hardened runtime + timestamp BEFORE signing the outer app? Will notarization reject `--deep`-signed Sparkle helpers? This is the biggest landmine.
- SwiftPM (not Xcode) + Sparkle: does `swift build` correctly EMBED Sparkle.framework + its XPC services into the .app bundle's Contents/Frameworks/XPCServices, or does make-app.sh need to manually copy + re-sign them? (SwiftPM does not embed frameworks into app bundles by default — make-app.sh hand-assembles the bundle.)
- EdDSA private-key handling: is generating it inside a headless (bypassPermissions) dispatch acceptable, or must key-gen be a human step? Where should the private key live for reproducible future releases (login keychain vs exported file)?
- CFBundleVersion currently "1": what monotonic scheme avoids Sparkle treating a new build as not-an-update? Interaction of CFBundleShortVersionString vs CFBundleVersion in appcast comparison.
- Mechanical verification gaps: without a real HTTPS-hosted appcast + a second notarized build, what is the STRONGEST update-path proof achievable headlessly? Is a localhost/file feed + signature-verify enough, or are we shipping something unproven?
- Sparkle security posture for an unsandboxed app downloading + executing an installer: anything beyond EdDSA + Developer-ID + hardened runtime we must enforce (e.g. appcast over HTTPS only, no http fallback, DSA legacy disabled)?
- Is a single task right, or should app-integration vs release-tooling be two tasks/PRs?

## Codex answer

**Findings**

- **Blocker, step 6:** v0.1.0 can never auto-update. It shipped with only the no-op stub in [Integrations.swift](/Users/h/Projects/zavi-mac/Sources/zavi-app/Integrations.swift:10), no Sparkle framework, no `SUFeedURL`, no public key. So “true update-from-0.1.0 proven on next real release” is impossible. The first Sparkle-enabled release must still be manually installed by existing users.

- **Blocker, steps 1/5/6:** adding the SPM dependency will not produce a runnable `.app` by itself. [make-app.sh](/Users/h/Projects/zavi-mac/scripts/make-app.sh:47) only copies the executable, Info.plist, resources, icon, models, and PkgInfo. It does not copy `Sparkle.framework`, preserve framework symlinks, or ensure the executable has a valid app-bundle rpath. Sparkle’s external-build docs explicitly require copying the framework into `Contents/Frameworks` and verifying `otool`/rpaths.

- **Blocker, steps 5/6:** current signing is exactly the Sparkle landmine. [make-app.sh](/Users/h/Projects/zavi-mac/scripts/make-app.sh:100) uses `codesign --deep`; Sparkle docs explicitly say not to use `--deep` for this and show inside-out signing of `Installer.xpc`, `Downloader.xpc`, `Autoupdate`, `Updater.app`, then `Sparkle.framework`. A notarized outer app can still leave updater helpers mis-signed or broken at install time.

- **High, steps 4/6:** the macOS 26 crash class is not cleanly contained. Current [SessionController.swift](/Users/h/Projects/zavi-mac/Sources/zavi-app/SessionController.swift:22) is `@Observable` and owns actors/tasks/stores, and it is injected directly into SwiftUI in [ZaviApp.swift](/Users/h/Projects/zavi-mac/Sources/zavi-app/ZaviApp.swift:26). That matches the repo’s own documented crash pattern. Sparkle itself is less llama-like, but adding updater KVO/delegates/UI around this graph is not covered by “DashboardView renders + 3s dictation.”

- **High, step 4:** `ZAVI_SPARKLE_FEED_URL` cannot remain a dev override with `updaterDelegate: nil`. Sparkle’s dynamic feed override is `SPUUpdaterDelegate.feedURLString(for:)`. As written, either the env override silently dies, or someone mutates Info.plist/runtime state in an unsupported way.

- **High, step 2:** generating the EdDSA key inside a headless agent run is a custody failure. Sparkle stores the private key in the login keychain and documents export/import for transfer or backup. If this key is created by automation on one Mac with no human-controlled backup, future releases can be stranded.

- **High, step 5:** hand-generating `appcast.xml` is easy to get subtly wrong. Sparkle recommends `generate_appcast`; manual XML must get namespaces, top-level `sparkle:version`, `sparkle:shortVersionString`, enclosure length/signature, release notes, and deltas right. The plan’s `minimumSystemVersion=15.0` is also suspect because Sparkle’s publishing docs call for a three-part value like `15.0.0`.

- **High, steps 3/5:** versioning is underspecified. Current [Info.plist](/Users/h/Projects/zavi-mac/Resources/Info.plist:23) has `CFBundleShortVersionString=0.1.0` and `CFBundleVersion=1`, copied verbatim by the build script. If the release script does not atomically bump the app’s signed Info.plist and appcast `sparkle:version` from the same value, Sparkle may decide the release is not an update.

- **Medium, step 3:** “prompt before install” is not fully enforced by `SUAutomaticallyUpdate=false`. Sparkle can still expose automatic-update choices unless `SUAllowsAutomaticUpdates=false` is used. Also, for an offline-first app, `SUEnableAutomaticChecks=true` means background network checks without Sparkle’s default second-launch permission prompt.

- **Medium, step 3/security:** baseline security is incomplete. HTTPS, Developer ID, notarization, and EdDSA archive signatures are necessary, but the plan omits `SUVerifyUpdateBeforeExtraction` and `SURequireSignedFeed`. Without signed feeds, a compromised host can still alter presented update metadata and links even if archive execution remains signature-protected.

- **Medium, step 6:** the proposed “mechanical verification” proves too little. Local XML validation plus EdDSA verification does not prove Sparkle can fetch, parse, download, extract, replace, relaunch, and satisfy Gatekeeper. Sparkle’s own testing guidance calls out using an old app plus hosted high-`CFBundleVersion` notarized build for production-like policy checks.

- **Medium, step 8:** the PR gate is currently imaginary. [.github/workflows/ci.yml](/Users/h/Projects/zavi-mac/.github/workflows/ci.yml:6) filters `mac/**` and uses `working-directory: mac`, but this repo’s SwiftPM package is at the root. CI will not reliably run or will fail if triggered.

- **Low, step 7:** the memory target looks wrong. The repo has `memory/`, while the plan says `.agent-memory/`. Creating or updating the wrong memory tree will make future agents trust stale architecture notes.

Sparkle references used: [basic setup](https://sparkle-project.org/documentation/), [programmatic setup](https://sparkle-project.org/documentation/programmatic-setup/), [sandbox/signing notes](https://sparkle-project.org/documentation/sandboxing/), [publishing updates](https://sparkle-project.org/documentation/publishing/), and [customization/security settings](https://sparkle-project.org/documentation/customization/).
