# Design Doc: Output Model

**English**
| [简体中文](output-model.md)

> Status: Baseline design review (original v1.2.1, implemented) | Related: README (`output` input and multiline consumption examples), AGENTS.md

## 1. Scope

How jq's stdout is packaged into GitHub Actions outputs (`result`/`multiline`); the core is working around GITHUB_OUTPUT's single-line limitation.

## 2. Platform limitation

Each line of the `$GITHUB_OUTPUT` file is `key=value`; values must not contain raw newlines. jq's output is naturally multiline (pretty-printed objects, `.items[]` streaming, `--indent` greater than 0). **Multiline string round-tripping is the entire motivation of this design.**

## 3. Option selection

| Option                          | Approach                    | Drawback                                 | Verdict                                                                         |
| ------------------------------- | --------------------------- | ---------------------------------------- | ------------------------------------------------------------------------------- |
| **heredoc delimiter** (adopted) | `result<<DELIM\n...\nDELIM` | Theoretical delimiter collision          | ✅ Platform-native; values pass through unescaped, undistorted                  |
| base64 encoding                 | `result=\<base64>`          | Consumers must decode; poor experience   | ❌                                                                              |
| First line only + flag          | Discard remaining lines     | Information loss                         | ❌                                                                              |
| Write temp file, pass path      | Extra file convention       | Detached from the composite output model | ❌ (the later `output` file writing is an explicit feature, which is different) |

## 4. Delimiter collision protection

```powershell
$Delimiter = "JQMULTILINE-$([guid]::NewGuid().ToString())"
```

The delimiter follows the GitHub workflow-commands docs' recommendation for arbitrary values: a GUID (~122 bits of entropy; the bash version used the `$$`/`$RANDOM`/`date +%s` triple, same design goal). GITHUB_OUTPUT's heredoc syntax requires that the result body never contains the delimiter alone on a line — jq output hitting that combination is negligible. **Note: this is a theoretically collision-capable design, not a cryptographic guarantee**; for extreme cases, consumers can self-verify using the `multiline` flag.

## 5. The multiline flag and the downstream contract

Output is always written in heredoc format (single- and multiline values share one path; runners do not append a trailing newline to heredoc bodies, so value semantics are unchanged); `multiline` is a **content line-count descriptor** (`true` ⟺ the value contains a newline) and no longer carries a format-selection role. The unified downstream contract is **always read via heredoc, never interpolate directly**:

```yaml
- run: |
    result="${{ steps.x.outputs.result }}"        # ❌ direct multiline interpolation: injection risk, murky semantics
    result=$(cat <<'EOF'
    ${{ steps.x.outputs.result }}
    EOF
    )                                              # ✅ correct consumption
```

The risk of direct interpolation: if the value contains shell metacharacters they are interpreted once inside `run:`. This is a **downstream responsibility** (the action cannot enforce it); the README and the test workflow (`Show output` step) demonstrate the correct usage.

## 6. File output design decisions (the `output` input)

Key decisions made when file writing joined as a second output destination (implementation in `scripts/runjq.ps1`, usage in the README):

1. **Overwrite is the default semantics**: an existing target is replaced outright via `Move-Item -Force` (bash version's `mv -f`), without confirmation. "Whether to overwrite" is decided by the user's choice of path — consistent with shell redirection habits;
2. **No `in-place` boolean input**: in-place update = pointing `output` at the same path as `data`; one mechanism covers both scenarios, avoiding the mutual-exclusion validation burden of an "output + in-place combination" (dropped during design review);
3. **Write happens after RESULT is computed**: a jq failure produces no write side effects; it also makes in-place updates safe — when `data` is a file, the result is already fully read into memory, so overwriting the same path has no read/write race;
4. **Atomic three-stage write**: same-directory random-name temp file (same filesystem; the replace is an atomic rename) → write → replace; every stage emits `::error::` on failure and the `try`/`finally` cleans up the temp file, so the target stays intact on any failure path;
5. **Format fidelity**: file content follows `raw`/`options` directly (`raw: "false"` for valid JSON), bypassing the GITHUB_OUTPUT string round-trip; files are written as UTF-8 without BOM with LF endings on every platform; with `output` unset, behavior is identical to the feature not existing.

## 7. Known gaps and evolution

- The empty-string `result` vs "no output" distinction is now provided by the `result-empty` output (zero-byte stdout detection, see README).
