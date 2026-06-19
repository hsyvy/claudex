---
source: obsidian
captured: 2026-06-19T17:26:11Z
project: zavi-mac
title: currently we only show the transcript, let's add the audio recording too into da
status: done
owner: pid user-task session 2026-06-19
usertask: U-0003
---
currently we only show the transcript, let's add the audio recording too into data which you can listens through our history ui

## Outcome
**Done** — shipped as **PR #15** (zavi-mac): https://github.com/hsyvy/zavi-mac/pull/15 — open + mergeable, awaiting your merge.

Child task: **T-0057** (ledger/archive/T-0057.md). Now, each offline dictation's mic audio is saved as a 16 kHz WAV under `~/Library/Application Support/Zavi/audio/` and is playable per-row in the History UI. Behind a default-ON "Save audio recordings" Settings toggle; size-capped retention (~500 MB / ~200, oldest auto-deleted, transcripts always kept); a write failure never loses a transcript.

Verified: `swift test` green (74 tests, 12 new), no llama linkage; 5/5 review gates green (verifier, code-reviewer, security-reviewer, memory-keeper, codex-review gpt-5.5). On-device record→playback acceptance is yours on merge (needs live mic; the macOS-26 crash class can't be exercised headlessly but its mitigation is code-confirmed). Cost: ~$4.49 + 2 small resume turns + reviews.
