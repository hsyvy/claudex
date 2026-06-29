#!/bin/bash
# blast-radius.sh <proposal-file|-> — classify a /board-meeting proposal as
# auto-eligible (low blast radius, may auto-promote when autonomy is on) or
# human-gated (a human must approve). Pure function: reads a proposal, prints a
# verdict, exits 0 (auto-eligible) / 1 (human-gated) / 2 (usage/error).
#
# Roadmap #3 (docs/proposals/self-improving-factory.md): the classifier the
# autonomy dial reads. The never-auto list is HARDCODED here, not in policies.md —
# a policies typo must never be able to bless a one-way door (auth/secrets/schema/
# migration/release). Default-deny: anything not provably low-blast-radius is gated.
set -uo pipefail

SRC="${1:-}"
[ -z "$SRC" ] && { echo "usage: blast-radius.sh <proposal-file|->" >&2; exit 2; }
if [ "$SRC" = "-" ]; then BODY="$(cat)"; else
  [ -f "$SRC" ] || { echo "blast-radius.sh: no such file: $SRC" >&2; exit 2; }
  BODY="$(cat "$SRC")"
fi

# Low-blast-radius classes that MAY auto-promote. Small + explicit on purpose.
AUTO_ELIGIBLE="docs tests test lint dead-code dead_code deadcode dep-patch dep_patch dependency-patch typo comment refactor-internal"

# One-way doors — ALWAYS human, even when declared otherwise. Matched as whole
# words against the entire proposal body (declared field can lie or be optimistic;
# this is defense-in-depth, not a parse of one line).
NEVER_AUTO_WORDS='auth|authentication|authorization|login|password|credential|secret|token|api[-_ ]?key|encrypt|schema|migration|migrate|alter[-_ ]?table|drop[-_ ]?table|release|publish|deploy|ship|submit|payment|billing|charge|delete|rm[-_ ]|destroy|rotate|permission|sudo|chmod|prod|production'

# The declared blast-radius field (first token after the label), lowercased.
DECLARED="$(printf '%s\n' "$BODY" \
  | grep -iE '^\*\*blast.?radius:?\*\*' | head -1 \
  | sed -E 's/^[^:]*:?\*\*[[:space:]]*//I' \
  | tr '[:upper:]' '[:lower:]' \
  | grep -oE '[a-z][a-z0-9_-]*' | head -1)"

gate() { echo "human-gated: $1"; exit 1; }

# 1. Hard override: any one-way-door keyword anywhere in the body → gate, period.
HIT="$(printf '%s' "$BODY" | tr '[:upper:]' '[:lower:]' | grep -woiE "$NEVER_AUTO_WORDS" | head -1 || true)"
[ -n "$HIT" ] && gate "one-way-door signal in body ('$HIT') — always human, even if declared low-risk"

# 2. No declared class we recognize → default-deny.
[ -z "$DECLARED" ] && gate "no recognizable **Blast-radius:** class — default-deny"

# 3. Declared class must be on the small auto-eligible allowlist.
case " $AUTO_ELIGIBLE " in
  *" $DECLARED "*) echo "auto-eligible: $DECLARED"; exit 0 ;;
  *) gate "declared class '$DECLARED' is not on the auto-eligible allowlist" ;;
esac
