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
  # the script only reads the $env:INPUT_* environment variables
```

Cost: variable names are decoupled from input names (`inputs.raw` → `INPUT_RAW`), adding one indirection. Benefit: the injection surface is eliminated, and env values never undergo shell lexical analysis.

## 3. Decision 2: raw normalization

`raw` is boolean in spirit but GitHub inputs are always strings; users may pass `TRUE`, `true`, `True`. Normalization strips all whitespace and lowercases; only `"true"` enables `-r`, everything else is treated as non-raw (rather than erroring) — **tolerant rather than strict**, because the worst outcome of a mistake is just quoted output, not worth a hard failure.

> Evolution note: this was once "simplified" to bash 4.0's `${var,,}` expansion, which failed silently on macOS's system bash 3.2 with `bad substitution` (steps falsely reported success). It was reverted to the `tr` pipeline, and the lesson was codified in AGENTS.md Portability (the script's syntax domain was then limited to bash 3.2). That constraint was removed by the pwsh migration; the current implementation is `.ToLowerInvariant()` plus regex whitespace stripping.

## 4. Decision 3: options splitting and glob protection

```powershell
foreach ($opt in ($InputOptions.Trim() -split '\s+')) { $JqArgs.Add($opt) }
```

Three decision points:

1. **Whitespace splitting**: options are a "flag set" (e.g. `--indent 0 --sort-keys -c`); whitespace splitting is the natural model. Structural cost: **flag values cannot contain spaces** (`--arg name "John Doe"` gets shredded) — a known limitation, documented in the README; a structured passing model (see section 6) is the root fix;
2. **No glob risk**: the bash version had to use `read -ra` instead of a bare unquoted `JQ_ARGS+=($INPUT_OPTIONS)`, or `--sort-keys *` would expand to file names; pwsh natively never expands wildcards in arguments — `*` is always literal (and reaches jq via `ArgumentList`, never through a shell layer);
3. **Empty-value guard**: `if ($InputOptions.Trim())` ensures no empty arguments are produced when options is unset.

## 5. The special status of filter

`filter` is never split or normalized; it is passed as **a single argument** (`$env:INPUT_FILTER`, via `ArgumentList`). jq filter syntax inherently contains spaces, brackets, and quotes — any splitting would be destructive. It is the only input "passed through whole", and the clearest demonstration of the env guard's value.

## 6. Known gaps and evolution directions

- **Space-containing argument values**: now supported by the `args` input (a JSON object whose keys map to jq variables via `--argjson`, values keep their JSON types), see README;
- **Multiple file paths**: now supported via the newline-separated file list in `data` (see `input-model.en.md` section 3.4);
- the bash 3.2 hard constraint on raw normalization (the `tr` pipeline) was removed by the pwsh migration;
- the pwsh version round-trips `args` through `ConvertFrom-Json`/`ConvertTo-Json`: some characters appear as `\uXXXX` escapes (JSON-semantically equivalent), and numeric literals may be normalized textually (e.g. `1.10` → `1.1`).
