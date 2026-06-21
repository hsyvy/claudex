---
source: obsidian
captured: 2026-06-20T06:59:52Z
project: zavi-mac
title: after working once or twice it stops working could you check the issue
status: done
owner: pid 85838 20260620T070035Z
usertask: U-0004
---
after working once or twice it stops working could you check the issue

## Outcome
**Fixed + installed to the daily app; on-device verified.** (T-0062 / U-0004)

The report was exact: Zavi (offline dictation) transcribed the FIRST dictation after launch, then every later session captured zero audio → empty text. Diagnosed read-only from the user's own `/tmp/zavi-perms.log` + `AudioCapture.swift` (not a crash; permissions fine). **Root cause:** an `AVAudioEngineConfigurationChange` firing just after `engine.start()` wedged the per-session `AVAudioEngine` (`isRunning` unreliable) → no mic buffers. The shipped v0.2.0's config-change handler keyed off `isRunning` and didn't recover it.

**Fix** ([PR #20](https://github.com/hsyvy/zavi-mac/pull/20) → merged to `main` `02f1537`): explicit lifecycle state + deterministic teardown + a load-bearing `CaptureWatchdog` (rebuilds the engine on no-first-frame) + on-device breadcrumbs + an end-of-speech-clip/data-race fix (`FrameAccumulator`). Hardened pre-dispatch by a Codex planning challenge; reviewed by verifier + code-reviewer ×2 + security-reviewer + memory-keeper (FRESH) + Codex review (which caught a last-word-clipping regression).

**On-device verified:** user dictated on a side-by-side debug build — 6 consecutive real dictations all captured (frames 84–1412), and session 2 hit the exact old failure and was *recovered by the watchdog*. Then a Developer-ID-signed release build (off `main`) was swapped into `/Applications/Zavi.app` (installed binary sha hash-matched the fresh build — no stale copy), running healthy, mic/accessibility grants carried over.

**Evidence:** T-0062 (done, archived). Commits f5e4ecd · b027e1d · d5d9485 · b8b4026 · 5d2789c. ~$10.46 dispatch cost (incl. one no-op resume from a CEO goal-wiring slip).

**⚠️ Correction (2026-06-21) — first install was stale; re-fixed + pipeline hardened.** The "hash-matched, no stale copy" claim above was wrong: that first release build (`c59a2bba`) was a **stale pre-fix binary** — `make-app.sh` packages without compiling, so it bundled an old binary; the fix only ran in the *debug* build and the user's real app silently still broke, which they reported ("it stopped working"). Caught by a CONTENT check (the fix's symbols were absent from the release binary). Re-fixed: clean rebuild off `main` (`87d4faaf`, content-verified — `watchdog`/`FrameAccumulator` present), reinstalled, and **behavior-verified on the release build** (dictation captured `frames=76`). The root enabler was hardened in **T-0066 ([PR #21](https://github.com/hsyvy/zavi-mac/pull/21) merged `2694307`):** `make-app.sh` now compiles before packaging. Verification-method lesson saved (verify the ACTUAL artifact's content + behavior, never sha/signature/proxy). The user's `/Applications/Zavi.app` is now genuinely fixed and working.

**Open follow-ups (non-blocking, in the zavi-mac dossier):** confirm session 2+ on the release build from continued use; tighten watchdog recovery latency (~1.5 s at the start of a wedged session); cut a formal `v0.2.1` (installed build still reports `0.2.0`); supersede stale T-0030 via `/sweep`.
