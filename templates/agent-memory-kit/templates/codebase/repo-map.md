---
last_verified: __LAST_VERIFIED__
source_commit: __SOURCE_COMMIT__
tracks: __TRACKS__
owner: agent
---

# Repo Map

> A compact map of where code lives and what each area owns, so agents do not
> rescan the whole repo for every task. Set `tracks:` above to the **git pathspecs**
> (repo-root-relative path globs like `src/**`, `bin/`, `Makefile` — NOT bare labels
> like `content`) this file summarizes — that is what staleness detection compares
> against (`git log <source_commit>..HEAD -- <tracks>`). An entry that matches no
> path is warned by `memory-sync` and can never flag stale.

## Top-level layout

- `_path/_` — _what lives here._

## Entry points

- _Where execution starts._

## Test locations

- _Where tests live and how they are named._

## Generated / vendored (avoid)

- _Directories not worth scanning._
