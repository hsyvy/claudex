---
remote: gh:hsyvy/zavi-mac
default_path: ~/Projects/zavi-mac
permission_mode: bypassPermissions
model: claude-opus-4-8
---
# zavi-mac

## Purpose
Native Swift macOS dictation app ("Zavi"). Hold a hotkey (PTT = Right Option) or tap hands-free (Ctrl+Opt+D) to record mic audio, transcribe it, and inject the text into whatever app has focus. Two engines: **Cloud** (streams audio over gRPC to a "gateway" — Google STT v2 + LLM — with live interim text) and **On-device** (local whisper.cpp, Metal-accelerated, one-shot, no network/auth). Ships as a menu-bar app with a floating status bubble and a dashboard (Home/History/Dictionary/Settings). Phases 0–5 done; Phase 6 (beta/migration) is non-code.

## Structure
- Swift 6.0, **SwiftPM** (not an Xcode project), macOS 15+. `Package.swift` ships 11 products: 2 executables (`zavi-app` SwiftUI GUI, `zavi-dictate` headless CLI) + 9 libs.
- `Sources/` modular: ZaviAudio (engine/pacer), ZaviNetwork (gRPC channel), ZaviProtocol (generated gRPC/protobuf), ZaviHotkey (CGEventTap), ZaviInject (AX→keystrokes→clipboard), ZaviStorage (JSON persistence), ZaviAuth, ZaviTelemetry, ZaviWhisper.
- Deps: grpc-swift-2, grpc-swift-nio-transport, grpc-swift-protobuf, swift-protobuf, swift-collections.
- `Frameworks/whisper.xcframework` — gitignored binary target; **`./scripts/fetch-whisper.sh` must run before any build/test/resolve** or SwiftPM hard-errors.
- `Protos/gateway.proto`, `Resources/` (Info.plist, entitlements, AppIcon, GoogleService-Info.plist), `scripts/`, `.github/workflows/ci.yml` (macos-15: build+test+artifact).

## Agents
none yet

## Skills
none yet

## Memory links
none

## Routing notes
- 2026-06-15 onboarded. **Build prereq:** `./scripts/fetch-whisper.sh` (needs cmake + Xcode) once, else SwiftPM errors on the gitignored `whisper.xcframework`. Build `swift build` · test `swift test` (README: 23 unit tests, 5 test targets) · package GUI `./scripts/make-app.sh` → `open .build/debug/Zavi.app` · CLI smoke `ZAVI_SESSION_SECONDS=5 swift run zavi-dictate`. CI mirrors this on macos-15.
- 2026-06-15 **Extracted-subtree repo** (only 8 commits). Carved from a larger monorepo: README shows a `mac/` prefix and references `../api/proto/gateway.proto` — the **gateway/API backend lives elsewhere, not in this repo**. README cites `docs/DESKTOP_DICTATION_NATIVE_PLAN.md` but no `docs/` dir was extracted.
- 2026-06-15 **Deliberate stubs / needs-credentials gaps:** `ZaviAuth.StubAuthProvider` (no real Firebase Auth), Sparkle auto-update + Sentry are no-op integrations gated on env vars, JSON persistence stands in for GRDB. ⚠️ `Resources/GoogleService-Info.plist` is committed and bundled as an app resource — audit it for live secrets before any public/release work.
