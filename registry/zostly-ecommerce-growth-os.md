---
remote: no-remote
default_path: ~/Projects/zostly-ecommerce-growth-os
permission_mode: bypassPermissions
model:
---
# zostly-ecommerce-growth-os

## Purpose
Zostly is building the AI Commerce Operating System for Shopify brands. It connects to Shopify, Klaviyo, Meta, Google, GA4, and inventory systems to build a real-time understanding of a business, then runs a team of AI agents (Merchandising, Inventory, Retention, Growth) that continuously identify revenue opportunities, prioritize actions, and help execute them across merchandising, retention, inventory, storefront optimization, and growth. Positioning: not another dashboard or recommendation engine — an operating layer that continuously helps run the business. Every Shopify growth initiative reduces to three problems — getting traffic, converting traffic, maximizing revenue — and Zostly's agents optimize all three (including GEO/AI-search presence on Claude & Gemini). Tagline: "Every Shopify brand will have an AI E-commerce Team."

## Structure
- `vision.md` — founding vision (source of truth for messaging).
- `web/` — marketing site (shipped T-0061): **Next.js 16 App Router + React 19 + TS + Tailwind v4**. Sections one-per-component in `web/src/components/`; `web/src/lib/site.ts` holds `DEMO_URL` (the single CTA constant) + nav/integration data; code-driven canvas hero (`HeroCanvas`), Lenis smooth scroll, Framer Motion reveals; render screenshots in `web/.design/`. Run: `cd web && npm install && npm run dev`.
- Motion stack is **Lenis + Framer Motion** (NOT GSAP; no Three.js — hero is canvas-2D). Branch `master`, no remote (commit, never push/PR). Deep facts live in-repo at `.agent-memory/` (architecture/conventions/repo-map + recurring-failures).

## Agents
none yet

## Skills
none yet

## Memory links
- In-repo `.agent-memory/` is the source of truth for code facts (kept FRESH by memory-keeper). Defect classes recorded: Tailwind-v4 `font-[var(--token)]`→font-weight (use `@theme font-display`/`font-[family-name:...]`); Next-16 `next build` skips lint (run `npm run lint` separately).

## Routing notes
- 2026-06-20: **T-0061 done** — flagship landing page shipped to `web/` on `master` (commits 34ccfa9→8dea156). Verifier VERIFIED, code-reviewer PASS, memory-keeper FRESH. `DEMO_URL` = `https://calendly.com/zostly/demo` placeholder in `web/src/lib/site.ts` (swap one constant when scheduler is live). No remote yet → next deploy step needs a host (Vercel) + real Calendly link; ask before assuming. Code-driven visuals only (no generate-image used). 2 corrections needed (font-utility bug, then a dangling memory source_commit) — both now defect classes in-repo.
- 2026-06-20: Onboarded. First task = flagship marketing landing page (Next.js + Tailwind), primary CTA "Book a demo" → Calendly placeholder (swappable constant). Brief: highest-impact "Awwwards-grade" design, derived from vision.md. Dispatch trust = bypassPermissions.
