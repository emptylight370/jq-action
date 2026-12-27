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

```powershell
Write-Output '::error::jq command failed on JSON input'
```

- Annotations appear in the Checks/Annotations panel even when logs are collapsed — stronger than a bare `echo` into the log;
- The original message was a **fixed summary** (without jq's own stderr details). Trade-off: concise vs locatable — debugging complex filters required digging through raw logs (jq's stderr still leaked into the step log, just unlinked from the annotation). The cost of this trade-off surfaced with complex filters and was addressed by the stderr capture + summary injection mechanism.

## 4. Blind spots of the original version (evolution drivers)

1. **Weak error localization**: `::error::` carried only the scenario category, no jq error detail — now solved via stderr capture, full replay, and a ~200-char single-line summary injected into the annotation (see `scripts/runjq.ps1`);
2. **No failure-path testing**: whether the error branches actually fail had no automated guarantee — the test orchestration added expected-failure cases (`continue-on-error` + assertion steps, see `.github/workflows/test.yml`). This mechanism later caught the macOS bash 3.2 silent false-success (steps marked success while the script body never executed), proving its value;
3. **Silent failure risk**: an interruption under `set -e` semantics before writing `$GITHUB_OUTPUT` could end the step with "zero output" — the error-path assertions are the last line of defense against this class of risk.

## 5. Design decisions of the current implementation (stderr capture & summary)

The mechanisms resolving blind spot 1 (implementation in `scripts/runjq.ps1`; the early bash version persisted stderr to a temp file, the pwsh version captures it in memory via process pipes):

1. **Capture stderr throughout, not read-on-failure**: the bash version's `2>"$STDERR_FILE"` swallowed stderr's real-time output — if only read in the failure branch, jq warnings on the success path (e.g. deprecation notices) would be silently dropped; capturing throughout (the pwsh version reads asynchronously to avoid pipe-buffer deadlock) lets the failure path replay the full text, and the success path detect non-emptiness and emit `::warning::`;
2. **Summary capped at 200 chars**: annotations render as single-line panel items; longer ones get truncated; 200 chars covers jq's error localization (type + line + fragment). The summary squeezes whitespace via regex (`[regex]::Replace($Text, '\s+', ' ')`) and truncates — the bash version used `sed` to drop empty lines rather than `grep -v`, whose non-zero exit on no-match would abort the script under `pipefail`;
3. **No persisted temp file**: in-memory capture eliminates the bash version's mktemp capture file and its `/dev/null` degradation branch; when stderr is empty the annotation falls back to the `(no stderr captured)` wording;
4. **Message escaping per the workflow-command rules**: annotation messages escape `%`→`%25`, CR→`%0D`, LF→`%0A` — the runner unescapes on read; without escaping, literal `%0A`-style sequences in jq errors or `%`-containing paths would be wrongly restored as newlines and corrupt the annotation;
5. **Replay full text on failure**: the length-capped summary loses multiline error layout (context lines + caret); therefore the failure branch first replays the full stderr into the log, then emits the annotation — the annotation is for quick localization, the log keeps every detail. The replay is wrapped in `::stop-commands::<guid>` / `::<guid>::` (the documented approach): stderr is arbitrary content, and `::`-prefixed lines in it (e.g. `::add-mask::`) must never be executed as workflow commands (log injection);
6. **Unified cleanup**: the bash version shared one `cleanup()` EXIT trap for the stderr capture file and the output write temp file; in the pwsh version stderr is captured in memory, and a `try`/`finally` removes only the in-flight output temp file — no residue on success or failure paths.

## 6. Failure taxonomy and ownership

| Failure                              | Layer            | Original handling                            | Current handling                                                          |
| ------------------------------------ | ---------------- | -------------------------------------------- | ------------------------------------------------------------------------- |
| data invalid (neither JSON nor file) | Input validation | `::error::` fixed message                    | Same (stderr summary only covers jq execution failures)                   |
| jq compile/type error                | Execution        | `::error::` fixed message + stderr in log    | Annotation carries stderr summary + full replay                           |
| Output write failure                 | Output           | (not handled explicitly; relied on `set -e`) | `output` input: explicit `::error::` for temp-file creation/write/replace |
| Success but jq warned                | —                | Not distinguished                            | `::warning::` annotation                                                  |
