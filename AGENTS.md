# AGENTS.md This file provides guidance to CodeBuddy when working with code in this repository.

## Project Overview

This is a **GitHub Action** (repo: `emptylight370/jq-action`) that wraps the `jq` command-line JSON processor. It accepts JSON data (either as a file path or inline JSON string) and a jq filter expression, then returns the processed result via `result` and `multiline` outputs. It can additionally write the result to a file via the `output` input (overwrite semantics; pointing `output` at the same path as `data` updates the file in-place).

The action uses the `jq` version and PowerShell 7 (`pwsh`) **preinstalled on the GitHub Actions runner** — it does not install either itself. For the specific jq version, see the README of the corresponding runner image repository (e.g., [actions/runner-images](https://github.com/actions/runner-images)).

## Development Commands

### Prerequisites

Install mise (https://mise.jdx.dev/getting-started.html) and run `mise install` to set up dependencies. This also installs lefthook git hooks via the `[deps.lefthook]` section of `mise.toml`.

### Common Commands

| Command                       | Description                                                                                                                                               |
| ----------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `mise run changelog`          | Generates changelog from conventional commits with `git cliff`, formats with prettier, then stages `changelog.md` via `git add`                           |
| `mise run tag`                | Creates a signed version tag (`v2.0.0` style), deletes and re-creates a moving major tag (`v2`), pushes both to remote (defined in `.mise/tasks/tag.ps1`) |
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

1. Update `version` in `metadata.json` (currently `2.0.0`)
2. Commit with conventional commit message (e.g., `feat: description`) — the pre-commit hook only regenerates `changelog.md` when `metadata.json`'s `version` changes
3. Run `mise run tag` to create and push version tag
4. GitHub Actions automatically triggers release workflow on tag push

## Architecture

This is a **GitHub Composite Action** (`runs.using: composite`), not a JavaScript or Docker action. There is no separate runtime, build step, or `node_modules` — the logic lives in a single PowerShell 7 script executed directly from the repo.

### `action.yml` (interface definition)

1. Defines 6 inputs: `data` (required), `filter` (required), `raw` (default: `"true"`), `options` (optional), `output` (optional file path), `args` (optional JSON object → jq variables via `--argjson`)
2. Defines 3 outputs: `result` (jq output, as-is single or multiline), `multiline` (boolean content line-count descriptor), `result-empty` (boolean, `true` when jq produced no output at all)
3. Single `runjq` step; inputs are passed via `env` (`INPUT_DATA`, `INPUT_FILTER`, `INPUT_RAW`, `INPUT_OPTIONS`, `INPUT_OUTPUT`, `INPUT_ARGS`) rather than direct interpolation — this avoids shell injection/quoting issues
4. The step body is a single line: `run: '& "${{ github.action_path }}/scripts/runjq.ps1"'` with `shell: pwsh` (PowerShell 7 is preinstalled on all three runner platforms; `powershell` would be Windows PowerShell 5.1 and must not be used)

### Core File: `scripts/runjq.ps1`

All action logic resides in this pwsh script (invoked via `github.action_path`, so it works both for `uses: ./` local references and pinned remote usage):

- jq is invoked via `System.Diagnostics.Process` + `ArgumentList` — user input never passes through any shell parsing layer; arguments (including filters with quotes/spaces) are passed verbatim (Win32 escaping on Windows, direct `execve` on Unix)
- stdin/stdout/stderr of the jq process are decoded as UTF-8 explicitly (`StandardOutputEncoding` etc.) — avoids the Windows console code-page trap
- No `set -e` equivalent exists in pwsh: every failure path explicitly emits a `::error::` annotation and calls `exit 1` — missing a `$LASTEXITCODE`/exit-code check means silent success, so the error-path assert steps are the safety net
- Validates input as either valid JSON string (`jq empty` probe via stdin) or existing file path (`Test-Path -LiteralPath -PathType Leaf`)
- Normalizes `raw` by lowercasing and stripping all whitespace; builds the jq argument list (`-r` when raw; `options` split on whitespace — pwsh natively never globs arguments)
- Captures jq stderr in memory (async read to avoid pipe-buffer deadlock): on failure it replays the full stderr (wrapped in `::stop-commands::`/resume so `::`-prefixed lines in arbitrary stderr are never executed as workflow commands) and emits a `::error::` annotation with an escaped ~200-char single-line summary; on success with non-empty stderr it emits a `::warning::`
- If `INPUT_OUTPUT` is set: writes the result atomically (same-directory random-name temp file + `Move-Item -Force` rename), so a failed write never corrupts the target; `output == data` path is a safe in-place update because the result is already fully read into memory
- Writes `result`/`multiline` to `$GITHUB_OUTPUT` using the heredoc delimiter strategy for multiline results, appended as UTF-8 without BOM with explicit LF endings
- The whole body runs in a `try`/`finally`; the `finally` removes any in-flight output temp file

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

### Portability: pwsh version assumptions (important)

The script runs under `shell: pwsh` (PowerShell 7, .NET-based) which is version-consistent across all three runner platforms — the historical bash 3.2 portability constraints no longer apply. Current assumptions:

- `ProcessStartInfo.StandardInputEncoding` requires .NET 5+ (pwsh 7.0+ is fine); runner images ship pwsh 7.4+
- Do NOT switch to `shell: powershell` (Windows PowerShell 5.1): different default encodings (no-BOM files parsed as ANSI) and native-argument behaviors
- pwsh has no `set -e`: every failure path must explicitly check the jq exit code and `exit 1`; rely on the error-path assert steps to catch silent regressions
- Beware `-split` with a `, -1` limit — the comma makes the pattern+limit an array and silently disables splitting; use `String.Split()` when trailing empty segments must be preserved

### Multiline Output Handling

GitHub Actions cannot directly output multiline strings. The output is **always** written in heredoc format regardless of content — runners do not append a trailing newline to heredoc bodies, so single- and multiline values are byte-identical to the former dual-mode behavior (implementation in `scripts/runjq.ps1`):

```powershell
$Delimiter = "JQMULTILINE-$([guid]::NewGuid().ToString())"
$IsMultiline = $Result.Contains("`n")
$ResultEmpty = ($StdoutByteCount -eq 0)
# bool interpolation renders as "True"/"False" — outputs contract requires lowercase
$MultilineText = if ($IsMultiline) { 'true' } else { 'false' }
$ResultEmptyText = if ($ResultEmpty) { 'true' } else { 'false' }
$OutputBlock = "result<<$Delimiter`n$Result`n$Delimiter`nmultiline=$MultilineText`nresult-empty=$ResultEmptyText`n"
[System.IO.File]::AppendAllText($env:GITHUB_OUTPUT, $OutputBlock, $Utf8)
```

The file is appended as UTF-8 without BOM with explicit LF endings, so the written bytes are identical on every platform. `multiline` is a pure content line-count descriptor (`true` ⟺ value contains a newline), not a format-selection hint — the unified contract for consumers is "always read via heredoc, never interpolate directly". `result-empty` (`true` ⟺ jq stdout was zero bytes) is written alongside and is mutually exclusive with `multiline=true`. Per the workflow-commands docs, the heredoc delimiter for arbitrary values uses a GUID (collision probability negligible). Annotation messages emitted as workflow commands are escaped per the documented rules (`%`→`%25`, CR→`%0D`, LF→`%0A`) so runner-side unescaping preserves the text verbatim.

**Windows caveat**: on Windows runners (a) the preinstalled `jq.exe` writes CRLF line endings (C-runtime text mode), so `scripts/runjq.ps1` normalizes jq stdout at capture time — each line's trailing CR is stripped only at line ends (the equivalent of the former `sed 's/\r$//'`), preserving data-carriage returns inside raw strings; and (b) the runner joins multiline output values with CRLF (`\r\n`, platform newline) — consumers comparing values must normalize line endings (e.g. `tr -d '\r'`) before exact matching. Single-line values are unaffected by (b).

### Input Validation

Input is validated by attempting to parse as JSON with a `jq empty` probe (piping the whole `data` via stdin). If that fails, checks if it's a file path with `Test-Path -LiteralPath -PathType Leaf`; otherwise errors out. The "JSON string first" priority means a file whose name is valid JSON would be treated as a string — an accepted edge case. Whitespace-only `data` parses as an empty JSON stream (exit 0), landing in the string branch with `result-empty=true`.

### File Output

`output` writes with overwrite semantics (no confirmation); in-place update is the documented pattern of passing the same path as `data`. File content follows `raw`/`options` — for valid JSON files users must set `raw: "false"` (documented in README). Writes are atomic via a same-directory random-name temp file + `Move-Item -Force`, guarded by `::error::` annotations. Files are written as UTF-8 without BOM with LF endings on every platform.

### jq Options

- Raw mode (`-r`): Strips quotes from string output (enabled when `raw` input is `true` after normalization)
- Additional options passed via `options` input appended to jq command (e.g. `--indent 0 --sort-keys -c`); single-line compact output requires `-c` (`--indent 0` alone still emits newlines)
- Per README tip: to use `--null-input`, set the `data` input to `'null'` instead of passing the option
