# Codex consult (plan) — -

- mode: plan   project: -   model: gpt-5.5   effort: high   rc: 0   status: ok
- ts: 2026-06-21T13:56:34Z

## Prompt body

You are an independent design panelist. Draft your own answer from scratch — do not assume any other answer exists. Design the v1 architecture for "viki", a PERSONAL, LOCAL, TERMINAL-CLI knowledge-base agent (single user, markdown KB on disk, likely built on the Claude Agent SDK). I want a concrete architecture AND a "what am I missing" blind-spot pass.

VISION (from the owner):
- INGEST: owner provides raw knowledge as text or a link -> viki stores it, adds it to the KB, processes it, critically verifies it, and teaches the owner.
- RETRIEVE: owner asks about anything -> viki answers from the KB if the knowledge is there; if not, it fetches from the internet, explains it, AND saves that new knowledge into the KB.
- TRUST: knowledge must come only from verified sources, and be critically analyzed for facts before it is accepted as "correct knowledge."
- ORGANIZATION: fully agent-managed -- the owner never files or categorizes anything by hand.
- ARTIFACTS: knowledge is stored as markdown by default; HTML only when explicitly requested.

HARD CONSTRAINTS / STEER:
- Single user, local-first, terminal CLI. No multi-tenancy, no hosting, no web UI.
- Keep verification SIMPLE initially. The owner explicitly wants to start lightweight and NOT over-engineer the trust/verification system in v1. Favor robust + simple over clever. Mark clearly what to build now vs. defer.
- Prefer a file-based / markdown-on-disk knowledge store over a heavy database unless there's a compelling reason otherwise.

DELIVER:
1. CONCRETE V1 ARCHITECTURE: the components, the on-disk KB layout (folder/file/frontmatter scheme), the INGEST pipeline (text or link -> stored, organized, verified), and the RETRIEVE pipeline (KB-first, internet-fallback, save-back). Be specific enough to start building.
2. SIMPLEST VERIFICATION that still honors "verified sources + critically analyzed": what minimal mechanism to ship in v1, and what richer trust machinery (multi-model cross-check, confidence scoring, conflict adjudication) to explicitly DEFER.
3. THE 3-5 HARDEST DESIGN DECISIONS / BLIND SPOTS where this class of system usually fails -- duplicate/conflicting knowledge, staleness, hallucinated "facts" entering the KB as truth, KB sprawl / bad agent-driven organization, retrieval quality, and whether "teach me" actually produces learning. For each, give a concrete recommendation.
4. MINIMAL V1 SCOPE CUT: the smallest end-to-end slice that delivers the core ingest->organize->retrieve->teach loop, and what to consciously leave out of v1.

## Codex answer

Repo note: the workspace is empty under the allowed paths, so this plan assumes a new v1 project scaffold. I did not read any prohibited Claude/agents paths.

**V1 Architecture**
Build `viki` as a local Python CLI with markdown as the source of truth and small generated indexes.

Suggested files/components:

- `pyproject.toml`: package, CLI entrypoint `viki`
- `src/viki/cli.py`: commands
- `src/viki/config.py`: KB path, model settings, search settings
- `src/viki/kb/store.py`: read/write markdown notes and frontmatter
- `src/viki/kb/index.py`: local search index builder
- `src/viki/ingest/pipeline.py`: ingest orchestration
- `src/viki/ingest/fetch.py`: URL/text acquisition
- `src/viki/verify/simple.py`: v1 verification gate
- `src/viki/organize.py`: agent-managed placement, tags, linking
- `src/viki/retrieve.py`: KB-first retrieval
- `src/viki/agent.py`: Claude Agent SDK wrapper, isolated behind an interface
- `src/viki/teach.py`: converts answer into teaching/checkpoint format
- `tests/`: pipeline tests with fixture markdown

On-disk KB layout:

```text
~/.viki/
  config.toml
  kb/
    inbox/
      raw/
        2026-06-21T140000Z-source-slug.md
    notes/
      people/
      concepts/
      projects/
      references/
      uncategorized/
    sources/
      web/
        example.com/
          2026-06-21-source-slug.md
      user/
        2026-06-21-source-slug.md
    daily/
      2026-06-21.md
    _system/
      taxonomy.md
      conflicts.md
      review-queue.md
      glossary.md
  index/
    chunks.jsonl
    embeddings.jsonl
    manifest.json
```

Canonical note frontmatter:

```yaml
---
id: note_20260621_slug
title: "Readable title"
type: concept | reference | project | person | source | synthesis
status: draft | verified | needs_review | stale | conflicted
created: 2026-06-21
updated: 2026-06-21
sources:
  - id: source_abc
    url: https://...
    title: "..."
    retrieved_at: 2026-06-21
    source_type: primary | official | reputable_secondary | user_supplied
verification:
  status: verified | needs_review | rejected
  checked_at: 2026-06-21
  method: simple_source_check
  notes: "Why accepted/rejected"
tags: []
aliases: []
related: []
---
```

Each accepted knowledge note should contain:

```markdown
# Title

## Summary

## Key Facts
- Fact sentence. Source: [source title](../sources/...)

## Critical Notes
- Caveats, uncertainty, missing context, disagreement, or assumptions.

## Teach Me
- Plain explanation.
- 3 recall questions.
- 1 practical example.

## Source Notes
```

**Ingest Pipeline**
Commands:

```bash
viki ingest "raw text..."
viki ingest --url https://example.com/page
viki ingest --file notes.txt
```

Ordered flow:

1. `cli.py` accepts text, URL, or file.
2. `ingest/fetch.py` stores original material under `kb/inbox/raw/` and, for URLs, stores fetched page snapshot under `kb/sources/web/...`.
3. `verify/simple.py` applies v1 verification:
   - URL must be reachable.
   - Source metadata captured.
   - Prefer official, primary, standards docs, papers, docs, reputable publications.
   - User-supplied text is allowed but marked `needs_review` unless it contains cited sources.
   - Extracted facts must include source references.
4. `agent.py` asks the agent to summarize, extract facts, caveats, tags, aliases, and likely folder.
5. `organize.py` writes or updates notes under `kb/notes/...`.
6. `kb/index.py` chunks changed markdown and refreshes `index/chunks.jsonl` and `index/embeddings.jsonl`.
7. `teach.py` appends the “Teach Me” section.
8. CLI prints what was added, what was rejected, and what needs review.

**Retrieve Pipeline**
Command:

```bash
viki ask "question"
```

Flow:

1. `retrieve.py` searches local KB first:
   - lexical search over markdown
   - embedding search over `index/embeddings.jsonl`
   - merge/rerank top chunks
2. If enough verified KB evidence exists, answer from KB only.
3. If KB evidence is missing or weak:
   - say what is missing
   - fetch internet sources
   - run the same simple verification gate
   - save accepted source/notes back into KB
   - answer using saved material
4. Response format:
   - direct answer
   - sources used
   - uncertainty/caveats
   - “teach me” explanation
   - saved note paths

**Simplest Verification**
Build now:

- Require every accepted factual note to have at least one source entry.
- Classify source as:
  - `primary`
  - `official`
  - `reputable_secondary`
  - `user_supplied`
  - `unknown`
- Accept automatically only `primary`, `official`, or clearly reputable secondary sources.
- Mark user text, unknown blogs, scraped snippets, or uncited claims as `needs_review`.
- Store quoted evidence snippets or concise source notes.
- Keep a `_system/review-queue.md` for anything uncertain.
- Never let the model invent citations. If no source exists, the note cannot be `verified`.

Defer:

- multi-model cross-checking
- numeric confidence scoring
- complex source reputation graph
- automatic conflict adjudication
- claim-level provenance database
- browser automation for paywalled/dynamic pages
- continuous background revalidation

**Implementation Plan**
1. Scaffold package  
   Touch: `pyproject.toml`, `src/viki/cli.py`, `src/viki/config.py`  
   Add `viki init`, `viki ingest`, `viki ask`, `viki reindex`.

2. Create markdown KB store  
   Touch: `src/viki/kb/store.py`, `src/viki/kb/schema.py`  
   Implement frontmatter parsing/writing, slug generation, ID generation, safe file updates.

3. Add source capture  
   Touch: `src/viki/ingest/fetch.py`, `src/viki/ingest/pipeline.py`  
   Support raw text, local files, and URLs. Preserve originals before any model processing.

4. Add simple verification gate  
   Touch: `src/viki/verify/simple.py`, `kb/_system/review-queue.md`  
   Classify source type, require citations, reject/queue weak claims.

5. Add agent wrapper  
   Touch: `src/viki/agent.py`  
   Hide Claude Agent SDK details behind methods like `extract_knowledge()`, `organize_note()`, `answer_with_context()`.

6. Add organization logic  
   Touch: `src/viki/organize.py`, `kb/_system/taxonomy.md`  
   Let the agent propose path/tags/related notes, but enforce valid folders and avoid destructive rewrites.

7. Add local retrieval  
   Touch: `src/viki/kb/index.py`, `src/viki/retrieve.py`  
   Start with markdown chunking plus lexical search. Add embeddings only if needed for v1 quality.

8. Add save-back internet fallback  
   Touch: `src/viki/retrieve.py`, `src/viki/ingest/pipeline.py`  
   Reuse ingest pipeline for newly fetched web material so retrieval does not bypass verification.

9. Add teaching output  
   Touch: `src/viki/teach.py`, note template  
   Generate explanation, examples, and recall questions for each accepted note and each answer.

10. Add tests  
   Touch: `tests/test_ingest.py`, `tests/test_verify.py`, `tests/test_retrieve.py`  
   Cover URL/text ingest, weak-source queueing, duplicate note handling, KB-first answers, fallback save-back.

**Hard Decisions / Blind Spots**
1. Duplicate and conflicting knowledge  
   Recommendation: use aliases, source URLs, title similarity, and embedding similarity to detect likely duplicates. Never auto-delete. If conflict is detected, mark both notes `conflicted` and append to `_system/conflicts.md`.

2. Staleness  
   Recommendation: add `retrieved_at`, `updated`, and optional `expires_at`. For fast-moving domains like APIs, pricing, laws, and health, mark stale after a short default window.

3. Hallucinated facts entering the KB  
   Recommendation: only `Key Facts` with explicit source links can become `verified`. Agent summaries without source evidence stay in `Critical Notes` or `needs_review`.

4. Agent-managed organization becoming messy  
   Recommendation: keep a small fixed folder taxonomy in v1. Let the agent choose among existing folders, not create arbitrary new top-level categories.

5. Retrieval quality  
   Recommendation: ship lexical search first only if the KB is tiny. For anything serious, add local embeddings early, but keep them as rebuildable cache, not the authoritative store.

**Least-Sure Decisions**
- Whether Python is the right runtime if the Claude Agent SDK used here is materially better supported in TypeScript. I would still isolate this behind `agent.py` so the rest of viki is unaffected.
- Whether embeddings belong in v1. For a tiny KB, lexical search is simpler. For a useful personal KB, retrieval quality may be the first thing that disappoints.

**Minimal V1 Scope Cut**
Ship this smallest loop:

```text
viki init
viki ingest --url URL
viki ingest "raw text"
viki ask "question"
```

V1 must do:

- store raw source
- create one organized markdown note
- attach source metadata
- mark verified vs needs_review
- answer from KB first
- fetch web only when KB is insufficient
- save fetched knowledge back into KB
- produce a short teaching section

Leave out of v1:

- multi-user anything
- web UI
- heavy database
- background crawlers
- full claim graph
- confidence scoring
- automatic conflict resolution
- complex spaced repetition
- HTML artifacts unless explicitly requested
