---
source: obsidian
captured: 2026-06-19T05:28:56Z
project: zavi-mac
title: let's add all the models available in our app from here for user to download and
status: done
owner: pid 37477 2026-06-19T05:29:38Z
usertask: U-0001
---
let's add all the models available in our app from here for user to download and use: https://github.com/ggml-org/whisper.cpp/tree/master/models

## Progress
- 2026-06-19 Claimed → U-0001. Routed to zavi-mac (pre-routed; confirmed).
- Scout finding: the in-app model browser + downloader + picker ALREADY exists end-to-end; it's just hard-capped to a 3-case enum (tiny/base/small) with `.en` auto-resolved by language. Download URL already points at the same HF repo (`ggerganov/whisper.cpp`) that hosts the full catalog. So this is "open up the catalog + handle a long list," not "build downloading."
- Clarified scope with user → **"Everything (~30 files)"**: every whisper.cpp entry as its own downloadable item, grouped by size tier, all `.en`/quantized variants, user picks `.en` vs multilingual explicitly.
- Dispatched **T-0051** (zavi-mac, branch-pr): data-driven catalog of all 30 models, grouped Settings UI, explicit per-file selection (drop auto-`.en`), tdrz akashmjn host, tests. Verified by build/test green + live URL HEAD checks + PR.
- Finding (out of scope, to flag): the curated `.agent-memory/` layer + `CHANGELOG.agent.md` are NOT on `main` — they live only on the `stable-offline-no-llm`/`fix-audio-nsexception-crash` branches. The harness believed the memory rollout reached zavi-mac; it didn't reach the released branch.

## Outcome
**Done — shipped as the first release.** The ask grew from "add the models" into shipping zavi-mac's first release. All ground-truth verified.

- **Catalog (T-0051):** data-driven 30-model whisper.cpp catalog, grouped Settings UI, explicit per-id selection (dropped auto-`.en`), tdrz→akashmjn host. Gates green (verifier/code-reviewer/security-reviewer). Merged to main (**PR #12** → `3b9e9cc`).
- **Device-verify build (T-0053):** installed the catalog build for the user → it crashed.
- **Crash diagnosis (read-only):** NOT the feature. The macOS-26 `swift_task_isCurrentExecutor` crash (AVAudioEngine NSException → corrupted executor → SIGSEGV on next render) — because the build lacked the NSException crash fix. **Root cause: `main` had drifted off the fix.** PR #11 (the fix) merged into `stable-offline-no-llm`, but `main` was cut from an earlier point and never re-merged. A build off `main` crashes.
- **Integration build (T-0054):** rebuilt catalog on the fixed base → user soak-confirmed stable.
- **Reconcile (T-0055):** re-landed the crash fix onto main as **PR #14** (byte-identical to reviewed PR #11 + Package.swift union) → user merged → `main` `e669e75` = catalog + fix.
- **Release (T-0056):** `-c release` build from `e669e75`, Developer-ID signed + hardened runtime, **DMG notarized (Accepted, submission `3b47dc3b…`) + stapled + Gatekeeper-accepted**. Notarized via ASC API key `UN269JBZ6R` / issuer `d660bd7e-…`.
- **Shipped:** **https://github.com/hsyvy/zavi-mac/releases/tag/v0.1.0** (tag → `e669e75`, asset `Zavi-0.1.0.dmg`). Published 2026-06-19T15:15Z with user sign-off.

**Children:** T-0051 (catalog, $3.13), T-0053 (verify build, $0.50), T-0054 (integration build, $0.90), T-0055 (crash fix→main, $0.91), T-0056 (release build, $0.84). Total dispatch spend ≈ **$6.28**.

**Open follow-up (out of scope, flagged):** the in-app model downloader self-throttles to ~0.4 MB/s (vs ~2 MB/s curl on the same CDN) with no resume/retry/ETA — a robustness fix worth a separate task (chip spawned). Earlier finding about `.agent-memory`/CHANGELOG not on main is now moot for the memory layer (PR #13 landed it on main); the crash fix was the real gap, now reconciled.
