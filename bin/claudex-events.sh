# claudex-events.sh — canonical event vocabulary (sourced, not executed).
# Single source of truth for the typed writer (claudex-event.sh) and the
# validator (claudex-validate.sh). When a bin/ script introduces a new event
# type, add it HERE so validate doesn't false-positive on it.
# Spec: docs/claudex-core.md §8.

CLAUDEX_EVENTS="task_created dispatch_started dispatch_resumed dispatch_finished run_usage status_changed question_opened question_answered usertask_created usertask_status codex_consult_started codex_consult_done codex_review_started codex_review_done sweep_completed"

# Events that are deliberately NOT task-scoped (no 'task' field required).
CLAUDEX_EVENTS_NO_TASK="sweep_completed"
