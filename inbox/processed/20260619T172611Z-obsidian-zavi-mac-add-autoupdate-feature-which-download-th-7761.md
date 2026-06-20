---
source: obsidian
captured: 2026-06-19T17:26:11Z
project: zavi-mac
title: Add autoupdate feature which download the app and install
status: done
owner: pid user-task-session 2026-06-19
usertask: U-0002
---
Add autoupdate feature which download the app and install

## Outcome
**DONE** (2026-06-20) — UserTask **U-0002**, two child tasks, both merged-ready/merged on `hsyvy/zavi-mac`.

Zavi (macOS) now has real Sparkle auto-update (download + install), replacing the prior 18-line no-op stub. Decisions confirmed with the user up front: **Sparkle** (the codebase already intended it), updates hosted on an **external host** (URL is a release-time parameter, not hardcoded), EdDSA key **worker-generated into the login keychain + user backs up**, acceptance = **ship + verify mechanically**.

- **T-0058** (PR #16 — **MERGED**, merge commit `168f77c`): in-app updater. Sparkle 2.9.3 (first external SPM dep, `zavi-app` only), `SPUStandardUpdaterController` + "Check for Updates…" in both menus (disabled when no feed configured), `SU*` Info.plist keys (prompt-before-install), `make-app.sh` embeds + inside-out Developer-ID signs `Sparkle.framework` (no `--deep`) and stamps an https-validated `SUFeedURL` from `ZAVI_SPARKLE_FEED_URL`. macOS-26 crash-class #3 regression gate passed. Cost ~$6.95 + 1 resume.
- **T-0059** (PR #17 — open, stacked on #16, HEAD `0177e9c`): release/distribution pipeline — `make-dmg.sh`, `make-appcast.sh` (Sparkle `generate_appcast` → EdDSA-signed appcast), `release.sh` (atomic: validate-all + clean-tree → bump uncommitted under revert-trap → build/notarize/dmg/appcast → commit-plist-last), `verify-ed-signature.sh` (OpenSSL ed25519, proven fail-closed), `e2e-update-proof.sh` (localhost-HTTPS, fails-closed), `docs/RELEASING.md`. Cost ~$5.6 + 4 resumes (~$15) — the cross-model + multi-gate review caught real bugs each cycle (e2e fail-open; non-atomic release; a `git commit -m`/`--` arg-order regression that would have silently rolled back every successful release; an untracked-input gap).

Evidence: PR #16 merged to `main`; PR #17 open. Gates: verifier VERIFIED, code-reviewer PASS, security-reviewer PASS (verify-ed-signature.sh empirically proven cryptographically sound), memory-keeper FRESH, 4 codex (gpt-5.5) rounds. Full trail in `ledger/archive/T-0058.md` + `ledger/archive/T-0059.md`.

**User actions:** (1) back up `~/zavi-sparkle-private-key-BACKUP.pem` (CEO chmod 600'd) to a password manager + delete it — losing it means no verifiable updates ever; (2) v0.1.0 can't auto-update (shipped pre-Sparkle) — the first Sparkle build is installed manually, auto-update works forward; (3) merge PR #17; (4) at release time, set `ZAVI_FEED_BASE` to your host and run `scripts/release.sh` per `docs/RELEASING.md`.

**Follow-ups (out of scope, tracked):** CI revival + feed-secret wiring (chip `task_f96351ae`); `memory-sync` can't parse zavi-mac's metadata-nested `.agent-memory` frontmatter (kit concern — semantic checks unaffected).
