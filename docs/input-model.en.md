# Design Doc: Input Model

**English**
| [简体中文](input-model.md)

> Status: Baseline design review (original v1.2.1, implemented) | Related: README, AGENTS.md

## 1. Scope

Defines the semantics of the `data` input: one parameter carrying both a "JSON string" and a "file path" mode, and the trade-offs of that design.

## 2. Dual-mode semantics

```
data ──> valid JSON? ──yes──> treat as JSON string (printf | jq .)
              │
              no
              ▼
         existing file? ──yes──> treat as file path (jq filter "$INPUT_DATA")
              │
              no
              ▼
         ::error:: "Input is neither a valid JSON string nor an existing file."
```

## 3. Key decisions

### 3.1 Validation order: string first

The whole `data` is first JSON-parsed (`jq . > /dev/null`); on failure it falls back to the file branch. This order guarantees:

- The most common usages (`data: metadata.json`, `data: '{"a":1}'`) hit the first or second branch;
- **Multiline JSON strings** (pretty-printed objects) naturally fall into the string branch and are never misparsed as a file list — which is why any multi-file input extension must keep "string priority unchanged".

### 3.2 Accepted ambiguity at the edge

If a file whose name happens to be valid JSON exists (e.g. `null`, `123`), it is always treated as a string, never as a file. Assessment: such file names do not occur in practice; adding an existence-first check to remove the ambiguity would cost the main "pass a JSON string" path an extra filesystem call. **Accept the edge ambiguity in exchange for a simple main path.**

### 3.3 jq runs twice on string input

The string branch parses data twice (once for validation, once for execution). Merging into one run was considered but cannot attribute failures to "invalid JSON" vs "filter error"; error attribution is worth more than microseconds on MB-sized input. **Kept.**

### 3.4 Multi-file support

jq natively supports multiple input files (`jq filter a.json b.json`). `data` now accepts a newline-separated list of file paths (one per line, blank lines/indentation/CRLF tolerated), following the same principle as 3.1: string priority unchanged, and single-file invocations remain command-identical (implementation in `scripts/runjq.ps1`).

## 4. Boundary with parameter passing

`data` content goes into jq's input stream (stdin/file); `filter`/`raw`/`options` determine how jq processes it. The boundary is clear: data is "the data being processed", the rest are "processing instructions" — carried by the parameter passing mechanism (see `parameter-passing.en.md`).
