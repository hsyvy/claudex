---
remote: no-remote
default_path: ~/Projects/pahar-marketing
permission_mode: bypassPermissions
model:
---
# pahar-marketing

## Purpose
Growth-marketing project for **Pahar** — a **premium, art-forward apparel brand** (debut
product: "the best t-shirt ever designed"). Brand thesis: a garment becomes *Art* only when
all three components are engineered to their best — **fabric** (a feel that "becomes part of
you"), **dye** (natural / non-toxic, "safe enough for a newborn to touch"), and **design**
(art that elevates the wearer's aura). Stated marketing goal (`docs/product/Pahar marketing
rules.md`): publish on **blog + social media to build an audience**. Project scope is
full-funnel growth — social posting, email, SEO, inbound content, outbound, geo/local.
Deliverables are **content artifacts, NOT code**. **NOT CTO-driven**: routes through a `cmo`
officer (authored on first task). Outward actions (posting / emailing / publishing) require
explicit human approval before any dispatch executes them.

Onboarded product-blind (owner robustness test); product knowledge arrived right after via
the **reference lane** (`/reference` → `bin/vault-sync.sh`) as `docs/product/Vision.md` +
`docs/product/Pahar marketing rules.md`, synced one-way from the owner's Obsidian vault.

## Brand brief (for content) — source: docs/product/Vision.md
- **Positioning:** premium, soulful, artisanal apparel; product-as-Art; anti-fast-fashion.
- **Pillars:** (1) Fabric = feel/soul; (2) Dye = natural, safe, non-carcinogenic; (3)
  Design = inspirational Art that "elevates your aura."
- **Voice:** poetic, sincere, elevated, craft-proud; emotive, not salesy. ("Beauty is what
  Art creates — the only question is whether you have the eyes to behold it.")
- **Guardrails:** premium brand → no hype/discount-speak; any material/safety claim (natural
  dye, non-toxic) must be truthful + substantiable; no greenwashing.

## Structure
- `docs/product/` — owner's vision + marketing rules, synced from Obsidian (read-only here;
  edit at the vault source, then re-sync). Provenance header on each file.
- No product source tree (content/ops project). Suggested artifact layout, created on first
  task: `social/`, `blog/`, `email/`, `seo/`, `outbound/`, `strategy/`.
- Baseline commit `a75b469` = claudex kit only. `.agent-memory/` + `.claude/` installed.

## Agents
none yet

## Skills
none yet (project-local). Governed by the CEO-level **`cmo` officer** (`~/Projects/claudex/.claude/skills/cmo/`), authored on this first social-content task — marketing decomposition, brand-voice + claim-safety guardrails, brand-consistency review gate, drafts-only/human-approval-to-publish.

## Memory links
- [[dispatch-acceptedits-cant-bash]] — why `bypassPermissions` (content sessions git-commit
  deliverables; headless acceptEdits stalls on Bash).
- [[ceo-orchestrate-dont-do]] — marketing deliverables produced by dispatched sessions under
  the cmo officer, not hand-written in the CEO session.
- [[prefer-simple-reliable]] — keep the first content task lean (a grounded starter plan +
  ready-to-post drafts), not a marketing-automation rabbit hole.

## Routing notes
- 2026-06-22 — **T-0078 dispatched** (officer: cmo, bypassPermissions): first social content —
  positioning brief + 2-wk calendar + ready-to-post drafts across all six surfaces
  (IG/Pinterest/TikTok/X/LinkedIn/blog), **pre-launch** (no product photos → brand-philosophy /
  craft content from the Vision), **drafts-only / human-approval-to-publish**. `cmo` officer
  authored. On completion: brand-consistency (CMO §6) + `verifier` + `memory-keeper` gates
  before review→done. Owner confirmed channels=all-major, assets=pre-launch.
- 2026-06-22 — Onboarded product-blind (owner robustness test); product vision then arrived
  via the **reference lane** (Obsidian → `docs/product/`). Pahar = premium art-forward
  t-shirt brand; goal = build audience via blog + social. First task "what to post across
  all social media" is now **unblocked** by the Vision. Remaining forks confirmed with owner
  before dispatch: exact channel set + whether any product/design visuals exist yet
  (pre-launch brand-building either way). Next: author `cmo` officer, write a lean task spec
  (brand-philosophy / craft content, no product photos required), dispatch. NOT CTO.
