# Workspace skeleton

Seed files for a fresh claudex checkout. `bin/seed-workspace.sh` copies these
into place if the live operating-state dirs are missing. The real `ledger/`,
`registry/`, `inbox/`, and `.agent-memory/` dirs are gitignored — they hold a
single operator's private project data and are never committed.
