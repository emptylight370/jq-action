# Design Doc: Execution Architecture

**English**
| [简体中文](execution-architecture.md)

> Status: Baseline design review (original v1.2.1, implemented) | Related: README, AGENTS.md (Architecture and Key Patterns sections)

## 1. Scope

Answers three architectural questions: why a composite action, why rely on the runner's preinstalled jq, and why a single step. This is the prerequisite constraint for all other baseline designs (input model, parameter passing, output model, error model).

## 2. Decision 1: composite instead of JS / Docker

| Option                         | Pros                                                                                   | Cons                                                                                                    | Verdict                            |
| ------------------------------ | -------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------- | ---------------------------------- |
| **Composite + bash** (adopted) | No build step, no runtime, fast startup (sub-second), the repo is the release artifact | Logic constrained by bash capabilities and YAML string embedding                                        | ✅ Adopted                         |
| JavaScript (node24)            | Mature ecosystem (@actions/core), testable                                             | Requires dist build and a Node toolchain; conflicts with the "zero-dependency thin wrapper" positioning | ❌ Overkill for this action's size |
| Docker                         | Fully controlled environment (jq version could be pinned)                              | Image pull startup overhead, poor Windows runner support                                                | ❌ Cost out of proportion          |

Decisive argument: this action is a "thin wrapper" — all logic is constructing one jq command and forwarding its output; bash is sufficient, and jq happens to be preinstalled on all three runner platforms.

## 3. Decision 2: rely on the runner's preinstalled jq (zero installation)

- **Benefits**: no download/install overhead, no version management burden; the README documents how to look up the jq version (runner image repositories);
- **Accepted cost**: jq version is not controllable across platforms — Ubuntu/Windows ship 1.8.x, macOS is older, local act images are older still. Visible as error message wording differences (`unexpected end of file` vs `unexpected $end`) and feature support differences;
- **Principle**: pinning jq versions is a non-goal. If a future filter needs a newer jq feature, declare a minimum version requirement rather than adding installation logic.

## 4. Decision 3: a single step, not split

Splitting into "validate → execute → output" steps (nicer log grouping) was considered and rejected: composite steps are separate bash processes, so in-memory state (`JQ_ARGS`, `RESULT`, stderr capture file) would have to be serialized across steps via GITHUB_ENV/temp files — more complexity and failure points for only log grouping. Extracting the script to `scripts/runjq.sh` preserved the single-step structure, validating this judgment.

## 5. Evolution notes

- The script was extracted from the inline block in `action.yml` into `scripts/runjq.sh` (interface and architecture unchanged); see AGENTS.md;
- The bash 3.2 portability constraint on macOS became a hard rule under this architecture; see AGENTS.md "Portability";
- `shell: bash` default flags (`-e -o pipefail`) only apply to the runner-generated outer script; the extracted script must declare them itself — see the extraction migration record.
