# Design Doc: Execution Architecture

**English**
| [简体中文](execution-architecture.md)

> Status: Baseline design review (original v1.2.1, implemented) | Related: README, AGENTS.md (Architecture and Key Patterns sections)

## 1. Scope

Answers three architectural questions: why a composite action, why rely on the runner's preinstalled jq, and why a single step. This is the prerequisite constraint for all other baseline designs (input model, parameter passing, output model, error model).

## 2. Decision 1: composite instead of JS / Docker

| Option                                                  | Pros                                                                                   | Cons                                                                                                    | Verdict                            |
| ------------------------------------------------------- | -------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------- | ---------------------------------- |
| **Composite + pwsh script** (adopted; bash at baseline) | No build step, no runtime, fast startup (sub-second), the repo is the release artifact | Logic constrained by scripting capabilities and YAML string embedding                                   | ✅ Adopted                         |
| JavaScript (node24)                                     | Mature ecosystem (@actions/core), testable                                             | Requires dist build and a Node toolchain; conflicts with the "zero-dependency thin wrapper" positioning | ❌ Overkill for this action's size |
| Docker                                                  | Fully controlled environment (jq version could be pinned)                              | Image pull startup overhead, poor Windows runner support                                                | ❌ Cost out of proportion          |

Decisive argument: this action is a "thin wrapper" — all logic is constructing one jq command and forwarding its output; a script layer is sufficient, and jq and PowerShell 7 happen to be preinstalled on all three runner platforms.

## 3. Decision 2: rely on the runner's preinstalled jq (zero installation)

- **Benefits**: no download/install overhead, no version management burden; the README documents how to look up the jq version (runner image repositories);
- **Accepted cost**: jq version is not controllable across platforms — Ubuntu/Windows ship 1.8.x, macOS is older, local act images are older still. Visible as error message wording differences (`unexpected end of file` vs `unexpected $end`) and feature support differences;
- **Principle**: pinning jq versions is a non-goal. If a future filter needs a newer jq feature, declare a minimum version requirement rather than adding installation logic.

## 4. Decision 3: a single step, not split

Splitting into "validate → execute → output" steps (nicer log grouping) was considered and rejected: composite steps are separate processes, so in-memory state (`JQ_ARGS`, `RESULT`, stderr capture) would have to be serialized across steps via GITHUB_ENV/temp files — more complexity and failure points for only log grouping. Extracting the script to `scripts/runjq.sh` (now `scripts/runjq.ps1`) preserved the single-step structure, validating this judgment.

## 5. Evolution notes

- The script was extracted from the inline block in `action.yml` into `scripts/runjq.sh` (interface and architecture unchanged; renamed to `scripts/runjq.ps1` with the pwsh migration); see AGENTS.md;
- ~~The bash 3.2 portability constraint on macOS became a hard rule under this architecture~~ — removed by the pwsh migration; see AGENTS.md "Portability";
- ~~`shell: bash` default flags (`-e -o pipefail`) only apply to the runner-generated outer script; the extracted script must declare them itself~~ — implementation record from the extraction migration era;
- 2026-12: the calling script migrated to pwsh (`scripts/runjq.ps1`, `shell: pwsh`). PowerShell 7 is preinstalled on all three runner platforms, so the bash 3.2 portability constraint is gone; jq is now invoked directly via `Process` + `ArgumentList` (never through a shell parsing layer) with stdin/stdout/stderr explicitly decoded as UTF-8. The composite single-step decision is unchanged.
