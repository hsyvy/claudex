# Codex consult (challenge) — zavi-mac

- mode: challenge   project: zavi-mac   model: gpt-5.5   effort: high   rc: 0   status: ok
- ts: 2026-06-20T07:16:12Z

## Prompt body

zavi-mac (offline macOS dictation app, Swift 6, SwiftPM, macOS 15+). BUG: offline whisper dictation transcribes the FIRST session after app launch, then every subsequent session captures ZERO audio (whisper gets empty samples -> final(text:"")), and it does NOT self-recover even across app relaunches. Not a crash. Permissions fine (mic authorized, accessibility granted).

CONFIRMED (on-device + reading Sources/ZaviAudio/AudioCapture.swift):
- A FRESH AVAudioEngine is built per dictation session (SessionController.beginSession does `capture = try AudioCapture()` each session). `private let engine = AVAudioEngine()`. Tap installed AFTER engine.start() on the hardware input format (inputFormat(forBus:0)). Config-change observer scoped object:engine.
- handleConfigChange already removeTap+reinstall+stop/start the engine when wasRunning, BUT early-returns when the input format is unchanged AND engine.isRunning (line 362).
- The AudioCapture os_log diagnostics (Logger subsystem "com.zavi.mac": "AudioCapture started", "capture summary: frames=N", "first frame emitted") DO NOT appear via `log show --info` and are NOT in the app's /tmp/zavi-perms.log file. We are currently BLIND to what session 2 does internally.
- The app's WORKING diagnostic channel is a FILE log at /tmp/zavi-perms.log (hotkey/stream/inject events); it shows session1 real text + inject-ok, then final(text:"") for all later sessions.

MY HYPOTHESES:
H1: session 1's AudioCapture (and its AVAudioEngine) is NOT deallocated before session 2 starts (retained by the frameStream AsyncStream / pump task), so two engines contend for the input HAL and session 2 gets silence.
H2: a config change fires during session 2 start() with unchanged format -> the line-362 early-return leaves I/O suspended.
H3: tearing down an AVAudioEngine leaves the shared CoreAudio input HAL in a state where the next engine starts but delivers no buffers.

MY PROPOSED FIX (one dispatch):
1. INSTRUMENT FIRST: route audio lifecycle breadcrumbs (start, config-change, first-frame, per-session frames=N/bytes, any CaptureError thrown) to the PROVEN /tmp/zavi-perms.log file channel so the on-device test reveals exactly where session 2 dies.
2. ROBUSTNESS: (a) switch to ONE long-lived AudioCapture/engine reused across sessions (start/stop tap per session, never rebuild the engine), OR ensure deterministic full teardown+release of the prior engine before the next start; (b) add a start() watchdog: if no first-frame within ~300-500ms, rebuild engine and retry once or twice; (c) fix the config-change early-return so it never leaves I/O suspended.
3. Keep format/converter/framing logic (correct). Don't touch whisper/model paths. Constraint: SessionController IS the injected @Observable env object - do NOT expand its surface (a known macOS-26 executor-crash class).
VERIFY on-device: side-by-side debug build; /tmp/zavi-perms.log shows frames=BIG on sessions 2..N across relaunches; real-mic test injects text on 10+ consecutive dictations.

ATTACK THIS: Which hypothesis is most/least likely and why? Is reusing ONE engine safer or riskier than per-session engines on macOS 15+ for repeated start/stop? Will the watchdog mask a deeper bug or is it a sound safety net? Any failure mode I'm missing (the AsyncStream unbounded buffer retaining self, the recursive lifecycleLock, the weak-self tap callback never firing, deinit ordering vs next start, removeObserver timing)? Is there a materially simpler / more-correct fix?

## Codex answer

Most damaging problems, tied to the proposed steps:

1. **Step 2(a): “reuse ONE long-lived `AudioCapture`” is not compatible with the current API.**  
   [AudioCapture.stop()](/Users/h/Projects/zavi-mac/Sources/ZaviAudio/AudioCapture.swift:164) finishes `frameContinuation` and `amplitudeContinuation` at lines 187-188. An `AsyncStream.Continuation` cannot be reopened. So a long-lived capture object cannot simply “start/stop tap per session”; it requires redesigning `AudioCapture` around per-session stream creation. Otherwise session 2 will be dead by construction.

2. **H1 is weaker than the plan assumes.**  
   [ActiveSession.stop()](/Users/h/Projects/zavi-mac/Sources/zavi-app/SessionController.swift:709) calls `capture.stop()`, then awaits `pumpTask.value` before ending capture. [endSession()](/Users/h/Projects/zavi-mac/Sources/zavi-app/SessionController.swift:560) awaits completion before `active = nil`. Since [beginSession()](/Users/h/Projects/zavi-mac/Sources/zavi-app/SessionController.swift:429) refuses to start while `active != nil`, session 2 should not begin while session 1’s pump is still draining. A short retain tail from `amplitudeTask` is possible, but “old capture still actively contending” is not the most likely explanation.

3. **The config-change bug may be the opposite of the plan’s stated fix.**  
   The line-362 guard only returns when `engine.isRunning`. If `engine.stop()` posts `AVAudioEngineConfigurationChange` after `isRunning` becomes false, [handleConfigChange()](/Users/h/Projects/zavi-mac/Sources/ZaviAudio/AudioCapture.swift:341) falls through, removes/reinstalls the tap, and does not restart because `wasRunning` is false. That can leave a tap installed on a stopped engine during teardown. “Fix the early-return so it never leaves I/O suspended” is too broad; removing the guard can create restart loops, while the more suspicious missing state is “ignore config changes while stopping/stopped/closed.”

4. **Step 2(c) can create a config-change loop.**  
   The existing comments at [AudioCapture.swift:350](/Users/h/Projects/zavi-mac/Sources/ZaviAudio/AudioCapture.swift:350) say the equality guard breaks the loop caused by stop/start posting more config changes. If the proposed fix means “always rebuild/restart even when unchanged,” it may churn indefinitely or race with teardown. This needs a real lifecycle state flag, not just deleting the early return.

5. **The watchdog is only safe as telemetry-backed recovery, not as the main fix.**  
   A 300-500ms no-frame watchdog can fire on cold HAL startup, route churn, Bluetooth/aggregate devices, or a busy main actor. Worse, rebuilding `AudioCapture` after `stop()` currently finishes the streams, so the pump/session wiring must be recreated too. A watchdog that silently retries can mask the lifecycle bug and make failures nondeterministic unless it logs attempt/session IDs, tap install result, format, config-change count, and whether any callback fired.

6. **Step 1 instrumentation is necessary but underspecified.**  
   Logging “start/config-change/first-frame/summary” is not enough. You need session IDs and exact transitions: init, prepare, engine.start returned, tap installed, input format, config-change object/session, stop entered, removeTap result, engine.stop result, stream finished, deinit. Also log stop reason and session duration. A bad hotkey/event ordering that stops immediately after start would also produce empty samples.

7. **Do not write file logs from the realtime tap path beyond one tiny breadcrumb.**  
   `process(buffer:)` runs on the audio I/O thread. Synchronous `/tmp` file appends from that path can cause dropouts or change timing. For “first frame emitted,” one guarded append is probably acceptable for diagnosis; per-frame or heavy logging is not.

8. **There is an unaddressed data race around audio state.**  
   `process(buffer:)` mutates `residual`, `seq`, `bytesCaptured`, and reads `converter` without `lifecycleLock`, while config-change/stop can replace `converter`, remove taps, and reset counters. The class is `@unchecked Sendable`, so Swift will not save you. This may not be the zero-audio root cause, but any restart/watchdog design will make this race more important.

Likelihood ranking:

- **Most likely:** config-change/lifecycle state bug, but not necessarily the exact H2 wording. The suspicious part is rebuild/reinstall during stopped or stopping states, plus `isRunning` being unreliable around suspended I/O.
- **Plausible:** H3, but as “teardown is incomplete or races with config-change,” not “per-session engines are inherently broken.”
- **Least likely:** H1 as stated. The controller mostly prevents session 2 from starting until session 1’s pump and finalization have completed.

One engine vs per-session engines: one long-lived engine is riskier in this codebase because `AudioCapture` is currently one-shot and closes its streams on stop. Per-session engines are not obviously wrong; the more correct simplification is deterministic teardown and config-change gating before redesigning around a permanent engine.

Materially simpler fix to test first: add file-backed lifecycle instrumentation, then fix `AudioCapture` so config changes are ignored during/after stop and teardown always removes the tap/observer deterministically. Only add a watchdog after that, and make it noisy when it fires.
