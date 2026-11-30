# AGENTS.md This file provides guidance to CodeBuddy when working with code in this repository.

## Project Overview

This is a **GitHub Action** (repo: `emptylight370/jq-action`) that wraps the `jq` command-line JSON processor. It accepts JSON data (either as a file path or inline JSON string) and a jq filter expression, then returns the processed result via `result` and `multiline` outputs. It can additionally write the result to a file via the `output` input (overwrite semantics; pointing `output` at the same path as `data` updates the file in-place).

The action uses the `jq` version **preinstalled on the GitHub Actions runner** — it does not install jq itself. For the specific jq version, see the README of the corresponding runner image repository (e.g., [actions/runner-images](https://github.com/actions/runner-images)).

## Development Commands

### Prerequisites

Install mise (https://mise.jdx.dev/getting-started.html) and run `mise install` to set up dependencies. This also installs lefthook git hooks via the `[deps.lefthook]` section of `mise.toml`.

### Common Commands

| Command                       | Description                                                                                                                                               |
| ----------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `mise run changelog`          | Generates changelog from conventional commits with `git cliff`, formats with prettier, then stages `changelog.md` via `git add`                           |
| `mise run tag`                | Creates a signed version tag (`v1.2.1` style), deletes and re-creates a moving major tag (`v1`), pushes both to remote (defined in `.mise/tasks/tag.ps1`) |
| `lefthook install`            | Install git hooks defined in `lefthook.yml`                                                                                                               |
| `action-validator action.yml` | Validate composite action metadata (via mise shim, installed as `npm:@action-validator/cli`)                                                              |

Note: mise tasks are **PowerShell scripts** (`.mise/tasks/*.ps1`, `#!/usr/bin/env pwsh`) — they work cross-platform but require PowerShell.

### Testing

- Tests are defined in `.github/workflows/test.yml` and run **only on GitHub Actions** — there is no local test runner (local runs can be approximated with `act`, Linux matrix only)
- Triggered on push to main (only when `action.yml`, `scripts/`, or the test workflow itself changes), manual `workflow_dispatch`, or monthly schedule (cron: `0 0 1 * *`)
- Tests execute on matrix: ubuntu-latest, macos-latest, windows-latest (with `fail-fast: false`)
- 25 feature steps (+ read-back steps 10b/16b that chain "write then read via the action"): file input (`metadata.json`), inline JSON string, subfolder file path (`test/theme.json`), sorted output with options, multiline output (array iteration), null input with `--compact-output`, invalid filter syntax (**expected to fail**), type error filter (**expected to fail**), write to file, read back written file, overwrite file, in-place update (on a copy `test/theme.inplace.json`, keeping the `test/theme.json` fixture pristine), output to missing directory (**expected to fail**), multi-file query, multi-file with blank line/indent/CRLF, multi-file compact, multi-file with output, read back merged file, missing input file (**expected to fail**), `args` with space-containing value, `args` with typed values, `args` with object/array values, `args` invalid JSON (**expected to fail**), `args` non-object JSON (**expected to fail**), `args` invalid variable name (**expected to fail**), empty result (`result-empty=true`), raw empty string (`result-empty=false`)
- Steps 7/8/12/17/21/22/23 use `continue-on-error: true` and are followed by assertion steps that verify `outcome == failure`. As a designed side effect, **every run produces 14 expected `::error::` annotations** (7 per OS) in the Checks/Annotations panel — these are from the error-path tests, not real failures
- Assertions that read outputs via `${{ }}` must strip `\r` before comparing (`tr -d '\r'`): Windows runners join multiline output values with CRLF. File-based assertions (cat/grep) are immune and preferred when a file is available
- When touching the action, verify the error paths still fail correctly; the assert/verify steps will catch silent regressions

### Release Process

1. Update `version` in `metadata.json` (currently `1.3.0`)
2. Commit with conventional commit message (e.g., `feat: description`) — the pre-commit hook only regenerates `changelog.md` when `metadata.json`'s `version` changes
3. Run `mise run tag` to create and push version tag
4. GitHub Actions automatically triggers release workflow on tag push

## Architecture

This is a **GitHub Composite Action** (`runs.using: composite`), not a JavaScript or Docker action. There is no separate runtime, build step, or `node_modules` — the logic lives in a single bash script executed directly from the repo.

### `action.yml` (interface definition)

1. Defines 6 inputs: `data` (required), `filter` (required), `raw` (default: `"true"`), `options` (optional), `output` (optional file path), `args` (optional JSON object → jq variables via `--argjson`)
2. Defines 3 outputs: `result` (jq output, as-is single or multiline), `multiline` (boolean content line-count descriptor), `result-empty` (boolean, `true` when jq produced no output at all)
3. Single `runjq` step; inputs are passed via `env` (`INPUT_DATA`, `INPUT_FILTER`, `INPUT_RAW`, `INPUT_OPTIONS`, `INPUT_OUTPUT`, `INPUT_ARGS`) rather than direct interpolation — this avoids shell injection/quoting issues
4. The step body is a single line: `run: bash "${{ github.action_path }}/scripts/runjq.sh"`

### Core File: `scripts/runjq.sh`

All action logic resides in this bash script (invoked via `github.action_path`, so it works both for `uses: ./` local references and pinned remote usage):

- Starts with `set -e -o pipefail` to mirror GitHub's default flags for `shell: bash` inline scripts — a child `bash script.sh` process does **not** inherit them
- Unified `cleanup()` EXIT trap removes the stderr capture temp file and any in-flight output temp file
- Validates input as either valid JSON string (`printf | jq .`) or existing file path (`[ -f ... ]`)
- Normalizes `raw` with a `tr` pipeline (see Portability below), builds `JQ_ARGS` array (`-r` when raw; `options` split with `read -ra` to avoid glob expansion)
- Captures jq stderr into a temp file: on failure it replays the full stderr and emits a `::error::` annotation with a ~200-char single-line summary; on success with non-empty stderr it emits a `::warning::`
- If `INPUT_OUTPUT` is set: writes the result atomically (same-directory `mktemp` + `mv` rename), so a failed write never corrupts the target; `output == data` path is a safe in-place update because RESULT is already fully read into memory
- Writes `result`/`multiline` to `$GITHUB_OUTPUT` using the heredoc delimiter strategy for multiline results

### Configuration Files

- **`mise.toml`**: Defines tooling (git-cliff, lefthook, prettier, `node = "26"`, `npm:@action-validator/cli`) and declares the lefthook install dependency task. Tasks are auto-discovered from `.mise/tasks/` directory. Note: `node` is pinned explicitly because npm-backend tools (`npm:*`) depend on a Node.js runtime — without it, `mise install` fails to set up `npm:@action-validator/cli`
- **`lefthook.yml`**: Two pre-commit jobs — changelog generation (only when `metadata.json` version changes) and `action-validator` on staged `action.yml` (validates composite action metadata against JSON schema)
- **`cliff.toml`**: git-cliff configuration for conventional commit parsing, changelog output formatting with Tera templates, and commit group classification (features, fixes, docs, etc.)
- **`metadata.json`**: Package metadata including version number — used by both `mise run changelog` and `mise run tag`
- **`.github/dependabot.yml`**: Weekly GitHub Actions dependency updates

### Workflows

- **`test.yml`**: Runs comprehensive test matrix across 3 OSes with concurrency control (cancel-in-progress), exercises all action features via `uses: ./` to reference the local action
- **`release.yml`**: Triggered on `v*.*.*` tag push. Uses `jdx/mise-action` to install tools (git-cliff, prettier), generates release notes with `git cliff -l -o release.md` + prettier, then creates a GitHub release via `softprops/action-gh-release`

### Test Data

- `test/theme.json`: Sample JSON file used by test workflow for file path, nested key, and in-place update tests

## Key Patterns

### Portability: bash 3.2 compatibility (important)

macOS runners execute `shell: bash` with the system `/bin/bash`, which is **bash 3.2** (frozen by Apple's GPLv2 licensing). Ubuntu and Windows runners ship bash 5.x. Any bash 4.0+ feature will fail **silently** on macOS (e.g. `${var,,}` produces `bad substitution`, aborts the script, and the step may still be reported as success). Prohibited in `scripts/runjq.sh`:

- `${var,,}` / `${var^^}` case modification (use a `tr` pipeline)
- Associative arrays (`declare -A`), `mapfile`/`readarray`, `coproc`, `|&`

Test changes on all three OSes; the error-path assert steps are the safety net for silent regressions.

### Multiline Output Handling

GitHub Actions cannot directly output multiline strings. The output is **always** written in heredoc format regardless of content — runners do not append a trailing newline to heredoc bodies, so single- and multiline values are byte-identical to the former dual-mode behavior (implementation in `scripts/runjq.sh`):

```bash
DELIMITER="JQMULTILINE$$_${RANDOM}_$(date +%s)"
printf 'result<<%s\n' "$DELIMITER" >> "$GITHUB_OUTPUT"
printf '%s\n' "$RESULT" >> "$GITHUB_OUTPUT"
printf '%s\n' "$DELIMITER" >> "$GITHUB_OUTPUT"
IS_MULTILINE=false
if [[ "$RESULT" = *$'\n'* ]]; then
  IS_MULTILINE=true
fi
printf 'multiline=%s\n' "$IS_MULTILINE" >> "$GITHUB_OUTPUT"
```

`multiline` is a pure content line-count descriptor (`true` ⟺ value contains a newline), not a format-selection hint — the unified contract for consumers is "always read via heredoc, never interpolate directly". `result-empty` (`true` ⟺ jq stdout was zero bytes) is written alongside and is mutually exclusive with `multiline=true`.

**Windows caveat**: on Windows runners (a) the preinstalled `jq.exe` writes CRLF line endings (C-runtime text mode), so `scripts/runjq.sh` normalizes jq stdout at capture time with `sed 's/\r$//'` — this strips only line-end CR and preserves data-carriage returns inside raw strings; and (b) the runner joins multiline output values with CRLF (`\r\n`, platform newline) — consumers comparing values must normalize line endings (e.g. `tr -d '\r'`) before exact matching. Single-line values are unaffected by (b).

### Input Validation

Input is validated by attempting to parse as JSON with `jq .`. If that fails, checks if it's a file path with `[ -f "$INPUT_DATA" ]`; otherwise errors out. The "JSON string first" priority means a file whose name is valid JSON would be treated as a string — an accepted edge case.

### File Output

`output` writes with overwrite semantics (no confirmation); in-place update is the documented pattern of passing the same path as `data`. File content follows `raw`/`options` — for valid JSON files users must set `raw: "false"` (documented in README). Writes are atomic via same-directory `mktemp` + `mv`, guarded by `::error::` annotations.

### jq Options

- Raw mode (`-r`): Strips quotes from string output (enabled when `raw` input is `true` after normalization)
- Additional options passed via `options` input appended to jq command (e.g. `--indent 0 --sort-keys -c`); single-line compact output requires `-c` (`--indent 0` alone still emits newlines)
- Per README tip: to use `--null-input`, set the `data` input to `'null'` instead of passing the option
