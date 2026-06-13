# Level Design Guide — Reflect: Arrow Out

This guide is the human-facing, less-ambiguous level-design instruction. The
established numeric ruleset lives in `memory/campaign-levels-spec.md`; this guide
restates it in plain rules anyone can follow. Where they overlap they must agree;
this guide is authoritative for the zero-reflection budget (see §4.4).

## 0. Vocabulary (use these exact terms)

- **Board** — a `cols × rows` grid, portrait (always taller than wide), `rows`
  counted top→bottom. (`LevelDefinition.cs`)
- **Arrow (piece)** — an ordered path of connected cells with a single **head**
  pointing Up / Right / Down / Left. The number of cells in the path is the
  arrow's **body length**. Arrows may be straight or bent (L-shaped or
  multi-bend "snakes"). (`LevelDefinition.cs`, `ArrowDir.cs`)
- **Mirror** — a single diagonal in one cell, either `/` (Slash) or `\` (Backslash). (`Mirror.cs`)
- **March** — when an arrow is tapped, its head travels in a straight line from
  the cell just past the head, in the head's direction.
- **Reflection** — when a marching head enters a mirror cell it turns 90°
  (`/` swaps Right↔Up & Left↔Down; `\` swaps Right↔Down & Left↔Up — grid Y is
  down). Each mirror the path crosses = one reflection.
- **Exit / "reflect out"** — the arrow leaves the board when its marching head
  reaches a board edge. That clears the arrow.
- **Blocked** — the march is stopped (and the tap does nothing) if the path hits
  any cell still occupied by another arrow before reaching an edge.
- **Solved** — every arrow has been cleared.

## 1. Rule 0 — every level MUST be solvable (non-negotiable)

A level is solvable if there exists an order in which to tap the arrows so that
each one, when tapped, marches off an edge without being blocked by an arrow
that is still on the board. Tapping an arrow removes it, which can unblock
others — so **order matters**.

- **Author for single-file solvability** (the established campaign standard): at
  every step exactly **one** arrow is tappable, giving one forced solution
  sequence. This is what makes the puzzle feel deliberate rather than random.
- **Always certify before shipping** with the solver, never by eye:
  `./tools/level-solver-cli/run.sh` (see `docs/level-certification.md`). An
  uncertified level does not ship.

## 2. Board size & the difficulty ramp

Levels get bigger and busier as the campaign progresses. Established ramp
(40-level campaign), interpolate between the anchors:

| Level | Board (cols×rows) | Mirrors | Avg arrow length |
|-------|-------------------|---------|------------------|
| ~01   | 11 × 14           | ~10     | ~7.5             |
| ~10   | 12 × 15           | ~15     | ~9               |
| ~20   | 15 × 19           | ~22     | ~11              |
| ~30   | 18 × 23           | ~30     | ~13              |
| ~40   | 21 × 27           | ~36     | ~14.6            |

Complexity rises along three independent axes — **board size**, **arrow count /
length**, and **mirror count**. Push them up gradually; never spike all three at
once.

## 3. Arrow rules

1. **Minimum body length 3.** Never place a 1- or 2-cell arrow.
2. **Maximum body length 15.** Longest arrows in late levels reach 10–15 cells.
   Don't exceed 15 (untested above that).
3. **Vary the lengths within a level.** Do not make all arrows the same size —
   mix short, medium, and long so the board looks authentic and hand-made.
4. **No same-direction clustering.** Do not place arrows whose heads point the
   same direction in adjacent or near-adjacent cells — repeated same-direction
   heads make the solution obvious and flatten the difficulty. Spread head
   directions around the board.

## 4. Mirror & reflection rules (the heart of the puzzle)

1. **Maximize reflections per exit.** Lay out each arrow + mirrors so the arrow's
   exit path bounces off **as many mirrors as it reasonably can**. A long
   bouncing trajectory is both harder and more satisfying to watch.
2. **Reflections scale with mirror count.** With few mirrors an exit may bounce
   0–7 times; with many mirrors aim for exits that bounce 10 or even ~15 times.
   More mirrors on the board = more reflections you can build in.
3. **Prefer multi-bounce exits.** An exit that crosses several mirrors before
   leaving the board is better than a single-bounce one — for both difficulty and
   visual appeal. There is no limit on how many mirrors one exit may cross.
4. **Zero-reflection arrows are a small budget, not the norm.** At most **10%** of
   the arrows in a level may exit with **zero** reflections (a straight shot off
   the edge). Every other arrow must reflect at least once.
5. **Mirror count is a difficulty dial — spend it deliberately.** More mirrors =
   harder. Keep early levels sparse and **back-load mirror density** toward later
   levels. Don't scatter mirrors that no arrow path ever uses.

## 5. Pre-ship checklist (every level)

- [ ] Board is portrait and sized for its campaign slot (§2).
- [ ] Every arrow body length is between 3 and 15, and lengths visibly vary (§3).
- [ ] No same-direction heads clustered in adjacent/near cells (§3.4).
- [ ] ≤10% of arrows exit with zero reflections; the rest reflect ≥1 (§4.4).
- [ ] Mirror count fits the difficulty slot and most exits are multi-bounce (§4).
- [ ] Level **certified solvable** by the solver CLI, ideally single-file (§1).
- [ ] The edited `.asset` is **committed** — uncommitted level edits silently ship
      stale (see `memory/campaign-levels-spec.md` commit hazard).
