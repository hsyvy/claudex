# claudex-events.sh — canonical event vocabulary (sourced, not executed).
# Single source of truth for the typed writer (claudex-event.sh) and the
# validator (claudex-validate.sh). When a bin/ script introduces a new event
# type, add it HERE so validate doesn't false-positive on it.
# Spec: docs/claudex-core.md §8.

CLAUDEX_EVENTS="task_created dispatch_started dispatch_resumed dispatch_finished run_usage status_changed question_opened question_answered usertask_created usertask_status codex_consult_started codex_consult_done codex_review_started codex_review_done fusion_started fusion_done review_started review_run board_meeting autonomy_run loop_audit sweep_completed"

# Events that are deliberately NOT task-scoped (no 'task' field required).
# codex_consult_* are planning consults (project-scoped, often pre-task or repo-less);
# codex_review_* stay task-scoped (they review a specific task's diff).
# fusion_* are panel runs (project/repo-less); review_* ARE task-scoped (a task's diff);
# board_meeting + autonomy_run are project-scoped (a self-backlog / autonomy-lane run,
# not tied to one ledger task); loop_audit is a whole-harness open-loop scan
# (bin/loop-audit.sh — neither project- nor task-scoped).
CLAUDEX_EVENTS_NO_TASK="sweep_completed codex_consult_started codex_consult_done fusion_started fusion_done board_meeting autonomy_run loop_audit"
