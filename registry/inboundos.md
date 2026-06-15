---
remote: no-remote
default_path: ~/Projects/inboundOS
permission_mode: bypassPermissions
model:
---
# inboundos

## Purpose
Autonomous inbound-marketing operator (product name candidate: **Forage**). Give it your
product, audience, competitors, tone, and goal; it builds a marketing profile (ICP,
positioning, keywords, content themes, objections), discovers relevant conversations across
communities (Reddit/X/LinkedIn/HN/Indie Hackers/PH), drafts platform-specific content and
replies, runs a human-approval workflow before anything posts, tracks engaged people as
leads, and reports which content/conversations actually generated leads. Positioning: "not a
content scheduler — an autonomous inbound marketing operator." **v0 "local core" built**
(the marketing brain, approval-gated, NO live posting/integration — see Structure).

## Structure
Next.js 16 (App Router) + TS strict + Tailwind v4 + ESLint; better-sqlite3 (server-only, in
`serverExternalPackages`); `@anthropic-ai/sdk`; vitest. Local-only, no remote. 16 commits, 5 test files / 61 tests.
- `src/lib/` (DB access ONLY in db.ts): `db.ts` — sole SQLite boundary, tables `projects`, `profiles`,
  `content_plans`, `content_items`, `conversations`, `leads`; lazy `CREATE … IF NOT EXISTS` + guarded ALTER
  migrations; all parameterized; `getProjectStats` aggregation; `foreign_keys=ON`. `llm.ts` (injectable
  Anthropic client + brace-scanning `extractJson` + `MissingApiKeyError` — REUSED by all engines).
  `profile.ts`, `content.ts` (plan+draft), `engagement.ts` (analyze); `types.ts`; `*.test.ts`.
- `src/app/` routes: `/` dashboard · `/setup` · `/projects/[id]` profile · `…/content` (plan+drafts) ·
  `…/queue` (approval lifecycle) · `…/conversations` (paste→classify→reply) · `…/leads` · `…/analytics`.
  `nav.tsx` = project-scoped links (aria-disabled only when no active project — NOT feature-disabled).
  Server actions in `actions.ts` ({ok,error} + visible-error). Engines reuse llm.ts; "scheduled" is a MOCK (posts nothing).
- `docs/prd.md`, `docs/brief.md`. DB `data/inboundos.db` (gitignored). README + .env.example.
- Env: `ANTHROPIC_API_KEY` (required to generate), `INBOUNDOS_MODEL` (default `claude-sonnet-4-6`).

## Agents
none yet

## Skills
none yet

## Memory links
none

## Routing notes
<!-- newest first, max 30 lines -->
- 2026-06-14 **v0 LOCAL CORE COMPLETE** — T-0016 foundation ✅ · T-0017 content ✅ · T-0018 approval ✅ ·
  T-0019 engagement ✅ · T-0020 leads+analytics ✅ (all archived). Each verified verifier+code-reviewer+
  security-reviewer PASS + CEO ran lint/test/build green. Total dispatch cost ≈ **$24.0** (5 slices). Build
  facts: create-next-app → **Next 16 + Tailwind v4**; **better-sqlite3 compiled clean on Node 26**.
  **Verification recipe:** node_modules persists in the checkout post-dispatch, so CEO runs
  `npm run lint && npm test && npm run build` directly (don't pass on structure alone).
  **Deferred hardening bucket (NOT v0 blockers — address on the slice that adds auth/multi-tenant/remote
  deploy; feed to reviewers then):** IDOR on all client-supplied ids (no ownership checks); unbounded free-text
  inputs (no length caps); self-XSS — `conversation-card.tsx` renders pasted `source_url` as href w/ no
  http(s) scheme allow-list; llm.ts `extractJson` multi-fence robustness; `generateProfileAction` raw-error-to-client.
- 2026-06-14 **NEXT (not started):** real discovery (Reddit read-only API — a READ fetch, still no posting) is the
  natural follow-up; live posting/OAuth remains deliberately deferred (ToS/ban risk; user pref simple+reliable).
- 2026-06-14 **Decisions:** scope = "Local core, NO live posting" (user); stack Next.js+TS+Tailwind+SQLite,
  AI via @anthropic-ai/sdk. Live posting / OAuth / Reddit-X-LinkedIn write APIs DEFERRED (ToS/ban risk; user
  pref simple+reliable). `permission_mode: bypassPermissions` — greenfield scaffold needs unattended npm/npx
  (local-only, no remote; deny-list still blocks pushes).
- 2026-06-14 Onboarded (was spec-only: prd.md+brief.md → now docs/).
