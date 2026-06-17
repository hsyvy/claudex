---
remote: no-remote
default_path: ~/Projects/clipforge
permission_mode: bypassPermissions
model:
---
# clipforge

## Purpose
CLI that turns a topic into an edited video sourced from YouTube. Searches YouTube (yt-dlp), pulls transcripts, has Claude pick the strongest timestamped segments, downloads only those sections, and assembles either a **supercut** (best moments, original audio) or a faceless **narrate** explainer (AI script → TTS voiceover → muted b-roll loop → captions). Clip selection is transcript+LLM, deliberately avoiding fragile vision/scene detection. Built as a one-off in the CEO session on 2026-06-14.

## Structure
- Python 3.9+; one hard dep `anthropic` (in `.venv`); yt-dlp + ffmpeg are external binaries.
- `clipforge/` — package: `cli.py` (argparse supercut|narrate), `pipeline.py` (shared search→transcript→select), `search.py`, `transcripts.py` (json3/vtt parse), `select.py` (LLM clip pick), `script.py` (LLM narration), `download.py` (yt-dlp `--download-sections`), `video.py` (ffmpeg normalize/concat/broll/mux), `tts.py` (say|openai), `captions.py` (proportional SRT / whisper), `supercut.py`, `narrate.py`, `llm.py`, `config.py`, `util.py`.
- `scripts/selftest.py` — offline smoke test (synthetic clips, no network/key); `setup.sh`, `requirements.txt`, `README.md`. Output → `output/<slug>-<mode>-<ts>/` (gitignored).

## Agents
none yet

## Skills
none yet

## Memory links
none

## Routing notes
- 2026-06-14 **Live end-to-end PROVEN (minus the API call):** produced a real 50.8s 1080p supercut ("how do volcanoes erupt", 4 clips across 4 sources) by driving clipforge's modules from an external script while the agent did clip selection in place of `select.py`'s API call. So `download.py` (`--download-sections`) + `video.normalize`/`concat` are now confirmed on real YouTube footage; only the actual Anthropic API call in `select.py`/`script.py` stays unexercised. **No-key pattern:** dump transcripts (`search`+`fetch_transcripts`) → agent picks segments → construct `Clip`s → `download_clips`+assemble. A future `--manual`/`--from-json` flag (export transcripts, ingest a picks JSON) would make this first-class.
- 2026-06-14 created (CEO one-off, ~1415 LOC). Model default `claude-opus-4-8` (override `--model` / `CLIPFORGE_MODEL`); selection + script use adaptive thinking + robust JSON extraction (NOT the structured-output API — chosen for SDK-version safety). **Both modes need `ANTHROPIC_API_KEY`** (selection is itself the LLM call). **Local-only: no git remote** — identity is `no-remote`; if a GitHub remote is added later, update `remote:` here / re-onboard, since claudex keys projects on remote URL.
- 2026-06-14 **Verification recipe (CEO CAN exercise this directly):** `./.venv/bin/python scripts/selftest.py` is GREEN offline (parsers + full ffmpeg/TTS assembly incl. soft-sub fallback); live yt-dlp search + transcript parse confirmed. The two Claude calls + real section download/assembly were NOT run live (need key). Before declaring any change `done`, run selftest AND a real `supercut --review` (LLM-only, no download) — don't pass on structure alone (cf. reflect web-tool lesson).
- 2026-06-14 **Env caveat:** host `/opt/homebrew/bin/ffmpeg` 8.1.1 is built WITHOUT libass (no `subtitles` filter) → `narrate` soft-embeds captions (mov_text track) instead of burning them. `video.has_filter('subtitles')` gates burn-vs-soft; for burned-in text the host needs an ffmpeg with libass (`brew reinstall ffmpeg`).
