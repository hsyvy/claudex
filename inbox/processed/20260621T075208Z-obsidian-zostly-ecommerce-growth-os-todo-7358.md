---
source: obsidian
captured: 2026-06-21T07:52:08Z
project: zostly-ecommerce-growth-os
title: TODO
status: done
owner: pid 55471 2026-06-21T07:53Z
usertask: U-0005
---
TODO

---
project: zostly-ecommerce-growth-os
claudex: new
---
Marketing page changes
remove all emdashes from page
Let’s keep only 1 Cta and text should be book demo (remove anything other cta)

---

## Outcome
**Done — delivered as a PR on the Zostly marketing site (`web/`).** Routed to **zostly-ecommerce-growth-os** (pre-declared). Scope confirmed interactively: one CTA, label **"Book a Demo"** (title case), kept in nav/hero/final with the two competing secondaries removed; em-dashes stripped **everywhere** (page copy + numbered eyebrows + browser-tab/SEO/social metadata).

Shipped via one ledger task — **T-0067** (child of U-0005), `delivery: branch-pr`:
- **PR #1** → https://github.com/hsyvy/zostly-ecommerce-growth-os/pull/1 (branch `web/single-book-a-demo-cta`, commits `11127a0`→`e1fd087`, base `main`). **Awaiting your merge** — the project's kit blocks automated pushes to `main`.
- Single **"Book a Demo"** CTA: exactly 4 instances (nav desktop+mobile, hero, final), all → live Calendly `DEMO_URL`. Removed "See How It Operates →" and "Join the Design Partner Program".
- **Zero em-dashes** under `web/src` (copy reworded naturally; eyebrows now use ` · `; titles use a colon).

Evidence: `grep $'—' web/src` empty; old CTA strings gone; `npm run lint`+`build` exit 0; `/browse` QA @1440/768/390 clean. Gates: verifier VERIFIED · code-reviewer PASS · memory-keeper FRESH.

Cost: T-0067 dispatches = **$9.67** (3 runs; one was a no-op `/goal` bail, since fixed). One correction cycle (stale in-repo memory line).
