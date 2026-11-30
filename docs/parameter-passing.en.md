# Design Doc: Parameter Passing & Injection Guard

**English**
| [简体中文](parameter-passing.md)

> Status: Baseline design review (original v1.2.1, implemented) | Related: README, AGENTS.md

## 1. Scope

How user inputs (`raw`, `options`, `filter`) safely reach the jq command line, via three mechanisms: env mapping, raw normalization, and options splitting. Core principle: **user input never enters the shell parsing layer**.

## 2. Decision 1: env mapping instead of `${{ }}` direct interpolation

Inserting `${{ inputs.* }}` directly into `run:` text creates a command injection surface (a malicious input can close quotes and execute arbitrary commands). The adopted standard guard:

```yaml
env:
  INPUT_RAW: ${{ inputs.raw }}
  ...
run: |
  # the script only reads $INPUT_* environment variables
```

Cost: variable names are decoupled from input names (`inputs.raw` → `INPUT_RAW`), adding one indirection. Benefit: the injection surface is eliminated, and env values never undergo shell lexical analysis.

## 3. Decision 2: raw normalization

`raw` is boolean in spirit but GitHub inputs are always strings; users may pass `TRUE`, ` true `, `True`. Normalization strips all whitespace and lowercases; only `"true"` enables `-r`, everything else is treated as non-raw (rather than erroring) — **tolerant rather than strict**, because the worst outcome of a mistake is just quoted output, not worth a hard failure.

> Evolution note: this was once "simplified" to bash 4.0's `${var,,}` expansion, which failed silently on macOS's system bash 3.2 with `bad substitution` (steps falsely reported success). It was reverted to the `tr` pipeline. The lesson is codified in AGENTS.md Portability: this script's syntax domain is limited to bash 3.2.

## 4. Decision 3: options splitting and glob protection

```bash
read -ra OPTION_ARGS <<< "$INPUT_OPTIONS"
JQ_ARGS+=("${OPTION_ARGS[@]}")
```

Three decision points:

1. **Whitespace splitting**: options are a "flag set" (e.g. `--indent 0 --sort-keys -c`); whitespace splitting is the natural model. Structural cost: **flag values cannot contain spaces** (`--arg name "John Doe"` gets shredded) — a known limitation, documented in the README; a structured passing model (see section 6) is the root fix;
2. **`read -ra` instead of a bare `JQ_ARGS+=($INPUT_OPTIONS)`**: the latter is an unquoted expansion that triggers globbing (`--sort-keys *` would expand to file names); `read` does not glob, and `-r` prevents backslash escaping interference;
3. **Empty-value guard**: `[ -n "$INPUT_OPTIONS" ]` ensures no empty arguments are produced when options is unset.

## 5. The special status of filter

`filter` is never split or normalized; it is passed as **a single argument** (`"$INPUT_FILTER"`). jq filter syntax inherently contains spaces, brackets, and quotes — any splitting would be destructive. It is the only input "passed through whole", and the clearest demonstration of the env guard's value.

## 6. Known gaps and evolution directions

- **Space-containing argument values**: inputs like `--arg name "John Doe"` are destroyed by whitespace splitting; a possible evolution is structured input (a JSON object whose keys map to jq variables via `--argjson`), eliminating whitespace splitting at the model level;
- **Multiple file paths**: equally constrained by whitespace splitting; requires its own input model (e.g. a newline-separated list);
- raw normalization is hard-constrained to bash 3.2-compatible implementations (the `tr` pipeline).
