# Codex consult (challenge) — zavi-mac

- mode: challenge   project: zavi-mac   model: gpt-5.5   effort: high   rc: 0   status: ok
- ts: 2026-06-19T17:38:22Z

## Prompt body

FEATURE: zavi-mac — persist dictation audio to disk + play it back in the History UI.

CONTEXT (offline-only macOS dictation app, Swift 6, SwiftPM, macOS 15+):
- At end of an offline whisper session the full utterance is ALREADY in memory as `[Float]` 16kHz mono in `OfflineDictationSession.samples` (an actor).
- `SessionController.recordHistory(text:source:)` builds a `HistoryEntry` (Codable; persisted in a single `history.json`, capped 1000 entries newest-first, atomic rewrite on each change) and calls `HistoryStore.add`. That is the single end-of-dictation hook.
- `HistoryView` renders entries in a plain SwiftUI List/ForEach. No AVAudioPlayer anywhere yet.
- macOS-26 EXECUTOR-CRASH DEFECT CLASS (this codebase burned ~5x on it): a `@MainActor @Observable` coordinator that ALSO stores actors/Tasks/persistent stores trips a `swift_task_isCurrentExecutor` null-deref when SwiftUI lays out the dashboard. Fixed by splitting a slim value-only `@Observable SessionViewState` (the env object) from a non-`@Observable SessionController` (owns infra, sole writer). Also: AVAudioEngine ObjC throwers must be wrapped in CObjCException @try/@catch shims (now on main).

USER DECISIONS (FIXED — do not relitigate): (1) Settings toggle "Save audio recordings", default ON. (2) Retention: cap total audio by SIZE, auto-delete oldest, transcript always survives; budget ~500MB or ~200 recordings whichever hits first. (3) Format: WAV 16kHz mono PCM16.

PLAN:
1. HistoryEntry: add `audioFilename: String?` — additive optional, old records decode as nil, no migration.
2. WAV encoder: `[Float]` (-1..1) -> 16kHz mono PCM16 WAV. Prefer a manual WAV byte-writer or AVAudioFile (both Swift-throwing); NEVER AVAudioEngine. Runs inside recordHistory, post-session, OFF the audio IO thread.
3. Audio store: write to ~/Library/Application Support/Zavi/audio/<entry.id>.wav; an AudioStore actor (or extend HistoryStore) owns the dir.
4. Hook: in recordHistory, if toggle ON, capture the session `samples` BEFORE `active` is nil'd, encode+write WAV async, set entry.audioFilename, then add. Must not block dictation or touch the audio thread.
5. Retention/prune: after add, prune audio dir to budget (size primary, count secondary), oldest-first, delete FILES only (transcripts stay). Also delete audio on history-entry remove(), on clear(), and when the 1000-entry cap truncates an entry (else orphaned files).
6. Settings: persist toggle in the existing settings store, default ON. OFF stops NEW saves; does NOT delete existing audio.
7. HistoryView: per-row play/pause button gated on `audioFilename != nil`; one AVAudioPlayer owner. CRITICAL: the player must NOT be stored in the `@Observable SessionViewState` env object (defect class #3) — keep it in the non-@Observable controller or local @State.
8. Tests: extend ZaviStorageTests (audio-field round-trip; cleanup on remove/clear; prune-by-size drops oldest + keeps transcript); WAV encode/decode round-trip within tolerance.

ATTACK THIS PLAN. Where are the holes, races, defect-#3 violations, retention/size-accounting bugs, Codable/migration risks, concurrency hazards reading `samples` across the actor boundary, file-naming/cleanup gaps, privacy issues, or a materially simpler approach? Be specific and concrete.

## Codex answer

Findings, most damaging first:

1. **Step 7 violates the known crash class in this repo.** The plan says keep playback in the “non-`@Observable` controller”, but the actual controller is still `@MainActor @Observable` and owns stores/tasks/actors directly: [SessionController.swift](/Users/h/Projects/zavi-mac/Sources/zavi-app/SessionController.swift:22). Views inject `SessionController` itself: [ZaviApp.swift](/Users/h/Projects/zavi-mac/Sources/zavi-app/ZaviApp.swift:32), [HistoryView.swift](/Users/h/Projects/zavi-mac/Sources/zavi-app/Dashboard/HistoryView.swift:5). Adding an `AudioStore`, settings store, or `AVAudioPlayer` to that object expands the exact executor-crash surface the plan warns about.

2. **Step 4’s sample capture is not implementable as stated.** `recordHistory(text:source:)` has only text/source and builds the entry synchronously: [SessionController.swift](/Users/h/Projects/zavi-mac/Sources/zavi-app/SessionController.swift:582). `OfflineDictationSession.samples` is private with no accessor: [OfflineDictationSession.swift](/Users/h/Projects/zavi-mac/Sources/ZaviWhisper/OfflineDictationSession.swift:19). If the implementation reads `active` inside the async task, `endSession()` can nil it first: [SessionController.swift](/Users/h/Projects/zavi-mac/Sources/zavi-app/SessionController.swift:544). It must capture the session reference before spawning work, and needs an actor snapshot API.

3. **Step 4 can lose transcripts, contradicting “transcript always survives.”** The plan says encode/write WAV, set `entry.audioFilename`, then add. If encoding, directory creation, disk write, or pruning fails, the transcript may never be added. Current history persistence already ignores write failures (`try?`): [HistoryStore.swift](/Users/h/Projects/zavi-mac/Sources/ZaviStorage/HistoryStore.swift:81). Audio save must be best-effort, with history added even when audio fails.

4. **Step 5 leaves broken playback buttons after retention pruning.** It says prune by deleting files only, but `HistoryView` will gate playback on `audioFilename != nil`. If pruning deletes a WAV without clearing that field, old transcripts still render playable rows pointing at missing files. Retention needs to mutate affected `HistoryEntry.audioFilename` values and rewrite `history.json`, not just delete files.

5. **Step 5 cannot clean up capacity truncation with the current store API.** `HistoryStore.add` silently drops entries past capacity and returns nothing: [HistoryStore.swift](/Users/h/Projects/zavi-mac/Sources/ZaviStorage/HistoryStore.swift:48). `remove` and `clear` also return no removed entries: [HistoryStore.swift](/Users/h/Projects/zavi-mac/Sources/ZaviStorage/HistoryStore.swift:55). A separate `AudioStore` cannot reliably delete audio for truncated/removed entries unless `HistoryStore` returns evictions/removals or owns the audio cleanup transaction.

6. **Step 6 has a migration trap.** The “existing settings store” is `StoredEngineSettings` with only `offlineModelId`: [EngineSettingsStore.swift](/Users/h/Projects/zavi-mac/Sources/ZaviStorage/EngineSettingsStore.swift:8). Adding a non-optional `saveAudioRecordings: Bool` without a custom decoder will make old `engine.json` fail decoding, and the store will silently fall back to `.default`, resetting the selected model: [EngineSettingsStore.swift](/Users/h/Projects/zavi-mac/Sources/ZaviStorage/EngineSettingsStore.swift:46).

7. **Step 3/5 lack startup reconciliation.** Any crash between WAV write and history add creates orphan files. Any crash after history add but before WAV write creates stale references. The plan only prunes “after add”; it does not reconcile `audio/` against `history.json` on bootstrap, so storage and UI can stay wrong indefinitely.

8. **Step 2 overcomplicates and risks the audio path.** The capture pipeline already emits 16 kHz mono Int16 PCM frames: [AudioFrame.swift](/Users/h/Projects/zavi-mac/Sources/ZaviAudio/AudioFrame.swift:8), [AudioCapture.swift](/Users/h/Projects/zavi-mac/Sources/ZaviAudio/AudioCapture.swift:6). Converting Int16 to Float for whisper and then Float back to Int16 for WAV adds clipping/NaN/rounding edge cases and extra memory copying. The simpler persistence source is the PCM data before conversion, or at least a validated actor snapshot with clamp rules.

9. **Step 2’s “AVAudioFile is Swift-throwing” assumption is too casual for this codebase.** The repo already wraps AVFoundation/Core Audio calls because ObjC exceptions crossing Swift are fatal. Manual WAV writing avoids that entire class. If AVAudioFile is used in storage code, the plan also muddies target layering by pulling AVFoundation into `ZaviStorage`.

10. **Step 7 underspecifies playback state.** One `AVAudioPlayer` owner must also track `playingEntryID`, stop on delete/clear/prune, handle missing files, and reset state when playback ends. `AVAudioPlayerDelegate` requires a reference object; a bare local `@State` player in a SwiftUI row/list will be fragile.

11. **Step 1’s filename field needs validation.** Storing only `audioFilename` is fine, but playback/delete must treat it as a basename/UUID-derived value. If `history.json` is edited to contain `../../...`, naive path appending can escape the audio directory.

12. **Privacy UX is missing despite default ON.** The app currently tells users audio does not leave the Mac in Settings: [SettingsView.swift](/Users/h/Projects/zavi-mac/Sources/zavi-app/Dashboard/SettingsView.swift:122). With default-on disk persistence, the UI needs to make local retention explicit, and “OFF stops new saves but does not delete existing audio” must be visible or users will reasonably misunderstand it.
