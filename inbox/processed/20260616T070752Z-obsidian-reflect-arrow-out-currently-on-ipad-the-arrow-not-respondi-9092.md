---
source: obsidian
captured: 2026-06-16T07:07:52Z
project: reflect-arrow-out
title: currently on ipad the arrow not responding with apple pencil click, could you fi
status: done
owner: pid 56414 2026-06-16T07:08:39Z
---
currently on ipad the arrow not responding with apple pencil click, could you find the reason and fix it

## Outcome
Routed to **reflect-arrow-out**. Root cause: on iPad the Apple Pencil enumerates as a separate `Pen` input device (new Input System), but `BoardInput` only read finger touches + mouse — so Pencil taps were silently dropped (finger taps worked). Fixed in **T-0031** — 2 commits: `36deb74` (add `HandlePen` Pen branch in `BoardInput.cs`, mirroring the mouse tap path → shared `TryTap`) and `895f9ab` (Pencil-aware onboarding "try me" nudge dismissal in `OnboardingHintView.cs`). Verified: `verifier` VERIFIED + `code-reviewer` PASS (no blockers), then user confirmed on-device — "It's working with apple pencil." Cost ≈ $0.68 (haiku+opus, 186s, 12 turns).
