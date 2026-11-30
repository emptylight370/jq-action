# Design Doc: Error Model

**English**
| [简体中文](error-model.md)

> Status: Baseline design review (original v1.2.1, implemented) | Related: README, AGENTS.md

## 1. Scope

Definition, reporting, and exit semantics of failure scenarios. The original version covered three failure classes: `data` being neither valid JSON nor a file, jq execution failures (filter syntax/type errors), and (implicitly) `$GITHUB_OUTPUT` write failures.

## 2. Core decision: fail fast

All failure paths call `exit 1`; no best-effort degradation. Rationale:

- The action's product (the `result` output) feeds downstream decisions; silent degradation (e.g. emitting an empty string and continuing) lets downstream steps proceed on bad data, deferring and obscuring errors;
- GitHub Actions' job failure propagation is native; `continue-on-error` lets **callers** freely choose their tolerance strategy — control belongs upstream, not to the action on the user's behalf.

## 3. Reporting: the `::error::` workflow annotation

```bash
echo "::error::jq command failed on JSON input"
```

- Annotations appear in the Checks/Annotations panel even when logs are collapsed — stronger than a bare `echo` into the log;
- The original message was a **fixed summary** (without jq's own stderr details). Trade-off: concise vs locatable — debugging complex filters required digging through raw logs (jq's stderr still leaked into the step log, just unlinked from the annotation). The cost of this trade-off surfaced with complex filters and was addressed by the stderr capture + summary injection mechanism.

## 4. Blind spots of the original version (evolution drivers)

1. **Weak error localization**: `::error::` carried only the scenario category, no jq error detail — now solved via stderr temp-file capture, full replay, and a ~200-char single-line summary injected into the annotation (see `scripts/runjq.sh`);
2. **No failure-path testing**: whether the error branches actually fail had no automated guarantee — the test orchestration added expected-failure cases (`continue-on-error` + assertion steps, see `.github/workflows/test.yml`). This mechanism later caught the macOS bash 3.2 silent false-success (steps marked success while the script body never executed), proving its value;
3. **Silent failure risk**: an interruption under `set -e` semantics before writing `$GITHUB_OUTPUT` could end the step with "zero output" — the error-path assertions are the last line of defense against this class of risk.

## 5. Design decisions of the current implementation (stderr capture & summary)

The mechanisms resolving blind spot 1 (implementation in `scripts/runjq.sh`):

1. **Capture to a temp file, not read-on-failure**: `2>"$STDERR_FILE"` swallows stderr's real-time output — if only read in the failure branch, jq warnings on the success path (e.g. deprecation notices) would be silently dropped; persisting it lets the failure path replay the full text, and the success path detect non-emptiness and emit `::warning::`;
2. **Summary capped at 200 chars**: annotations render as single-line panel items; longer ones get truncated; 200 chars covers jq's error localization (type + line + fragment). The summary uses `sed` to drop empty lines and squeeze whitespace — not `grep -v`, whose non-zero exit on no-match would abort the script under `pipefail`;
3. **mktemp fallback**: on capture failure, degrade to `/dev/null` (losing only the summary, not the main flow); the annotation falls back to the `(no stderr captured)` wording;
4. **Replay full text on failure**: the length-capped summary loses multiline error layout (context lines + caret); therefore the failure branch first replays the full stderr into the log, then emits the annotation — the annotation is for quick localization, the log keeps every detail;
5. **Unified cleanup**: the stderr capture file and the output write temp file share one `cleanup()` EXIT trap; no residue on success or failure paths.

## 6. Failure taxonomy and ownership

| Failure                              | Layer            | Original handling                            | Current handling                                                |
| ------------------------------------ | ---------------- | -------------------------------------------- | --------------------------------------------------------------- |
| data invalid (neither JSON nor file) | Input validation | `::error::` fixed message                    | Same (stderr summary only covers jq execution failures)         |
| jq compile/type error                | Execution        | `::error::` fixed message + stderr in log    | Annotation carries stderr summary + full replay                 |
| Output write failure                 | Output           | (not handled explicitly; relied on `set -e`) | `output` input: explicit `::error::` for `mktemp`/`printf`/`mv` |
| Success but jq warned                | —                | Not distinguished                            | `::warning::` annotation                                        |
