**English**
| [简体中文](README.zh-CN.md)

[![GitHub Actions Workflow Status](https://img.shields.io/github/actions/workflow/status/emptylight370/jq-action/test.yml?style=plastic&label=test&link=https%3A%2F%2Fgithub.com%2Femptylight370%2Fjq-action%2Factions%2Fworkflows%2Ftest.yml)](https://github.com/emptylight370/jq-action/actions/workflows/test.yml)
[![GitHub Release](https://img.shields.io/github/v/release/emptylight370/jq-action?style=plastic&link=https%3A%2F%2Fgithub.com%2Femptylight370%2Fjq-action)](https://github.com/emptylight370/jq-action/releases)
[![GitHub Repo stars](https://img.shields.io/github/stars/emptylight370/jq-action?link=https%3A%2F%2Fgithub.com%2Femptylight370%2Fjq-action)](https://github.com/emptylight370/jq-action)
[![GitHub commits since latest release](https://img.shields.io/github/commits-since/emptylight370/jq-action/latest?style=plastic&link=https%3A%2F%2Fgithub.com%2Femptylight370%2Fjq-action)](https://github.com/emptylight370/jq-action)
[![GitHub code size in bytes](https://img.shields.io/github/languages/code-size/emptylight370/jq-action?style=plastic&link=https%3A%2F%2Fgithub.com%2Femptylight370%2Fjq-action)](https://github.com/emptylight370/jq-action)

Run jq command in GitHub Actions and return process result.

---

> ### Upgrading from v2 to v3
>
> v3 runs on PowerShell 7 (`shell: pwsh`) with the inputs/outputs contract unchanged from v2. Before updating, verify that:
>
> - GitHub-hosted runners (ubuntu / macos / windows-latest) all ship pwsh 7 preinstalled — no action needed
> - Self-hosted runners have PowerShell 7 installed (Windows PowerShell 5.1 is not supported)
> - Step duration increases slightly (pwsh startup overhead, sub-second); output behavior is unchanged

## Inputs

| Name      | Required | Type                 | Default | Description                                                                                                                                                                                                                                                      |
| --------- | -------- | -------------------- | ------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `data`    | ✅ Yes   | string               | -       | Processed as a JSON string first, then as one or more file paths (one per line, blank lines/indentation/CRLF tolerated) if not valid JSON                                                                                                                        |
| `filter`  | ✅ Yes   | string               | -       | jq filter expression, see [jq documentation](https://jqlang.org/manual/#basic-filters)                                                                                                                                                                           |
| `raw`     | ❌ No    | boolean              | `true`  | Raw output mode. Set to `true` to return non-JSON string(with `-r` symbol).<br/>Multiline raw output always uses LF line endings on every platform (CR at line ends is normalized).                                                                              |
| `options` | ❌ No    | string               | -       | Extra options appended to the jq command. see [jq options](https://jqlang.org/manual/#invoking-jq)<br/>Note: the input is split by spaces, `"a b"->["a","b"]`                                                                                                    |
| `args`    | ❌ No    | string (JSON object) | -       | JSON object whose keys become jq variables via `--argjson`, values keep their JSON types. Keys must be valid jq variable names. Example: `'{"name": "John Doe"}'` provides `$name` as the string `"John Doe"`                                                    |
| `output`  | ❌ No    | string               | -       | Write the jq result to this file (overwritten if it exists). The result is still returned via the `result` output. File content follows `raw`/`options` (set `raw: "false"` to keep valid JSON).<br/>Written files always use LF line endings (Windows included) |

> [!TIP]
> When you need to pass `--null-input` option, please set `data` parameter to `'null'/"null"`. Then you don't need to pass `--null-input` option.

## Outputs

| Name           | Description                                                                                                                              | Type           |
| -------------- | ---------------------------------------------------------------------------------------------------------------------------------------- | -------------- |
| `result`       | The result of jq command, output as-is(single line or multiline)                                                                         | String         |
| `multiline`    | Whether the result of jq command is multiline                                                                                            | `true`/`false` |
| `result-empty` | Whether the jq command produced no output at all (`true` when stdout was zero bytes; always `false` when combined with `multiline=true`) | `true`/`false` |

## Examples

### Basic usage

```yaml
name: Process JSON

on: [push]

jobs:
  process:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v7

      - name: Run jq
        uses: emptylight370/jq-action@v2
        id: version
        with:
          data: "package.json"
          filter: ".version"

      - name: Output
        run: echo "Version is ${{ steps.version.outputs.result }}"
```

### Multi-file input

`data` accepts multiple file paths, one per line:

```yaml
- name: Merge config files
  uses: emptylight370/jq-action@v2
  id: merged
  with:
    data: |
      config/base.json
      config/override.json
    filter: .
    options: "-c"
```

### Write to file / in-place update

```yaml
- name: Bump version in-place
  uses: emptylight370/jq-action@v2
  with:
    data: package.json
    filter: '.version = "2.0.0"'
    raw: "false" # keep the output valid JSON
    output: package.json # same path as data updates the file in-place
```

### Multiline results

Multiline values must not be interpolated directly (line breaks break the script, and the value gets shell-parsed). Read them via a quoted heredoc:

```yaml
- name: Consume multiline result
  run: |
    result=$(cat <<'EOF'
    ${{ steps.extract.outputs.result }}
    EOF
    )
    echo "$result"
```

> [!NOTE]
> Single-line trusted values (e.g. version numbers) may be interpolated directly. When processing untrusted data (e.g. files modified in a PR), always use the env indirection or the heredoc pattern above.

### Complex usage

See [test.yml](.github/workflows/test.yml) file. The outputs are in [actions](https://github.com/emptylight370/jq-action/actions/workflows/test.yml).

## jq Version

This action uses the `jq` version and PowerShell 7 (`pwsh`) **preinstalled on the GitHub Actions runner** — it does not install either itself. For the specific jq version, see the README of the corresponding runner image repository (e.g., [actions/runner-images](https://github.com/actions/runner-images)).
