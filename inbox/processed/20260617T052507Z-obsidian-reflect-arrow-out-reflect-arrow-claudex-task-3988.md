---
source: obsidian
captured: 2026-06-17T05:25:07Z
project: reflect-arrow-out
title: Reflect arrow claudex task
status: done
owner: pid 50858 2026-06-17T05:33:10Z
---
Reflect arrow claudex task

---
project: reflect-arrow-out
claudex: new
---

### onboarding changes

initially black screen -> should show reflect arrow out animation and then logo while background is loading

Onboaring games screen
1 arrow (keep)
3 arrow (remove)
2 arrow (remove)
3 arrow (remove)
1 arrow + 1 mirror (keep)
2 arrow + 2 mirror (add extra and make sure one collides with other if tap)

### game sound when arrow reflected
the sound of getting out is not selected right one or it seems we are using the old one. the new sound never introduced at right place I guess, please check the issue and fix it 

### screen safe area rendering issue
on phone the game is render under camera notch we need to fix it![[simulator_screenshot_8CFBE1D3-ADE4-40EC-85B2-F7EBEC5F2325.png|474]]


Speed of arrow reflect out is too fast let's slow it down a little.

---

## Progress — 2026-06-17 (code-complete, all automated gates GREEN; pending user on-device play-test)

All 5 asks delivered as 3 dispatched ledger tasks → **14 commits on `main`, unpushed** (reflect-arrow-out). Each task: code + assets landed headless, then verifier + code-reviewer + memory-keeper gates passed. Runtime behavior is human-verified (no test runner; Unity build required) — that's the only remaining step.

- **T-0036** — polish trio: koto exit cue (`arrow-out.wav`, your phrase trimmed 4.72s→0.90s) wired in place of ink-scratch; real `Screen.safeArea` insets on the HUD chrome so the top bar clears the Dynamic Island (board camera stays full-bleed); arrow exit slide slowed ~30% (`Arrow.prefab`+`ArrowView.cs`). Gates: verifier VERIFIED, code-reviewer PASS (caught + fixed a scrim-shrink blocker), memory-keeper FRESH. Cost ≈ $8.9 (3 dispatch rounds incl. a `/goal`-bail retry).
- **T-0037** — onboarding trimmed 5→3 demos (Verb · Bend · new 2-arrow+2-mirror "TwoBends" capstone where the wrong first tap collides; geometry traced + solver-verified, unique order). Unity batchmode regenerated the assets, so no generator step for you. Gates all green. Cost ≈ $1.9.
- **T-0038** — runtime IMGUI boot splash (cream → reflect-arrow mark → "REFLECT ARROW OUT" wordmark → fade into game), no black screen, skippable, no scene/prefab edits. Splash art generated via image-gen. Gates all green. Cost ≈ $5.8 (incl. cleanup round). Deviation: image-gen baked an opaque bg (no alpha), so the hero is the clean lockup + a dissolving wordmark mask; a richer separate-arrow motion is a noted follow-up.

App-Store-submission WIP in the tree (ProjectSettings, docs/store, Build Profiles) was left untouched throughout; every commit was scoped.

**Remaining:** user builds in Unity + play-tests (no black screen → branded intro; HUD clears the notch; new exit sound; slower slide; 3-demo onboarding + the tap-collision). Then tasks → `done` and push. (Concurrency note: another session landed T-0041 memory read-path on the same repo, interleaved cleanly.)

## Outcome — DONE 2026-06-18

All 5 asks shipped to `origin/main` (gh:hsyvy/reflect-arrow-out) across 3 ledger tasks; user verified on device and said "commit and push whatever we have."

- **T-0036** (~$10) — exit cue swapped to the trimmed koto/piano hit (`arrow-out.wav`, 0.90s from the user's 4.72s phrase); real `Screen.safeArea` insets on the HUD chrome so it clears the Dynamic Island (board stays full-bleed); arrow exit slowed ~30% then a further ~25% over 2 play-test passes (0.105/0.45/1.15). verifier/code-reviewer/memory-keeper green (code-reviewer caught + we fixed a scrim-shrink blocker before it reached the user).
- **T-0037** (~$2) — onboarding trimmed 5→3 demos (Verb · Bend · new 2-arrow+2-mirror "TwoBends" capstone where the wrong first tap collides; geometry traced against the engine + solver-verified unique order). Assets regenerated via Unity batchmode. Gates green.
- **T-0038** (~$18, 5 rounds) — runtime IMGUI boot splash (cream → logo → fade into game) + the iOS launch-screen black fix. The launch black was layered: the launch placeholder is tinted by `m_SplashScreenBackgroundColor` (not the iOS-specific field), AND the "Image and background" launch type needs BOTH portrait+landscape images or it falls back to the near-black Default. Resolved live with the user: cream+logo launch image, relative-size, both orientations. Also fixed a brief splash→game flash (reveal the first screen behind the fade, not after it clears).

Pushed: `origin/main` → `5341a6c` (includes an App-Store-submission WIP checkpoint committed at the user's request). Splash art generated via image-gen; exit cue trimmed from the user's koto/piano phrase via ffmpeg.

Durable lessons live in-repo `.agent-memory/` (iOS launch-screen gotchas; "a comment/doc claiming work is already handled is not evidence" defect class) + dossier routing notes.
