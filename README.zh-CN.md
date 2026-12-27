[English](README.md)
| **简体中文**

[![GitHub Actions Workflow Status](https://img.shields.io/github/actions/workflow/status/emptylight370/jq-action/test.yml?style=plastic&label=test&link=https%3A%2F%2Fgithub.com%2Femptylight370%2Fjq-action%2Factions%2Fworkflows%2Ftest.yml)](https://github.com/emptylight370/jq-action/actions/workflows/test.yml)
[![GitHub Release](https://img.shields.io/github/v/release/emptylight370/jq-action?style=plastic&link=https%3A%2F%2Fgithub.com%2Femptylight370%2Fjq-action)](https://github.com/emptylight370/jq-action/releases)
[![GitHub Repo stars](https://img.shields.io/github/stars/emptylight370/jq-action?link=https%3A%2F%2Fgithub.com%2Femptylight370%2Fjq-action)](https://github.com/emptylight370/jq-action)
[![GitHub commits since latest release](https://img.shields.io/github/commits-since/emptylight370/jq-action/latest?style=plastic&link=https%3A%2F%2Fgithub.com%2Femptylight370%2Fjq-action)](https://github.com/emptylight370/jq-action)
[![GitHub code size in bytes](https://img.shields.io/github/languages/code-size/emptylight370/jq-action?style=plastic&link=https%3A%2F%2Fgithub.com%2Femptylight370%2Fjq-action)](https://github.com/emptylight370/jq-action)

在 GitHub Actions 中运行 jq 命令并返回处理结果。

---

> ### 从 v2 升级到 v3
>
> v3 使用 PowerShell 7（`shell: pwsh`）执行，inputs/outputs 契约与 v2 一致。更新前请确认：
>
> - GitHub 托管 runner（ubuntu / macos / windows-latest）均预装 pwsh 7，无需任何操作
> - 自托管 runner 必须预装 PowerShell 7（不支持 Windows PowerShell 5.1）
> - 运行时长略有增加（pwsh 启动开销，亚秒级），输出行为不变

---

## 输入参数

| 参数名    | 必需  | 类型                | 默认值 | 描述                                                                                                                                                                                    |
| --------- | ----- | ------------------- | ------ | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `data`    | ✅ 是 | string              | -      | 优先作为 JSON 字符串处理；非 JSON 时作为文件路径处理，支持多文件（每行一个，容忍空行/缩进/CRLF）                                                                                        |
| `filter`  | ✅ 是 | string              | -      | jq 过滤器表达式，参考 [jq 文档](https://jqlang.org/manual/#basic-filters)                                                                                                               |
| `raw`     | ❌ 否 | boolean             | `true` | 原始输出模式。设置为 `true` 时输出非 JSON 字符串（使用 `-r` 标志）。<br/>多行 raw 输出在所有平台统一使用 LF 行尾（行尾位置的回车符会被归一化剥离）                                      |
| `options` | ❌ 否 | string              | -      | 追加到 jq 命令的额外选项。参考 [jq 选项](https://jqlang.org/manual/#invoking-jq)<br/>需注意：输入按空格分割，`"a b"->["a","b"]`                                                         |
| `args`    | ❌ 否 | string（JSON 对象） | -      | JSON 对象，键经 `--argjson` 映射为 jq 变量，值保留 JSON 类型。键须为合法 jq 变量名。示例：`'{"name": "John Doe"}'` 提供 `$name` 为字符串 `"John Doe"`                                   |
| `output`  | ❌ 否 | string              | -      | 将 jq 结果写入该文件（存在则覆盖）。结果仍会通过 `result` 输出返回。文件内容遵循 `raw`/`options` 设置（保持合法 JSON 需设 `raw: "false"`）。<br/>写入文件统一使用 LF 行尾（含 Windows） |

> [!TIP]
> 在需要传入 `--null-input` 选项时，请将 `data` 参数设置为 `'null'/"null"`。此时不需要再传入 `--null-input` 选项。

## 输出参数

| 输出名         | 描述                                                                              | 类型           |
| -------------- | --------------------------------------------------------------------------------- | -------------- |
| `result`       | jq 命令的执行结果，按原样输出（单行或多行）                                       | 字符串         |
| `multiline`    | jq 命令的执行结果是否为多行                                                       | `true`/`false` |
| `result-empty` | jq 命令是否未产生任何输出（stdout 为零字节时为 `true`；与 `multiline=true` 互斥） | `true`/`false` |

## 使用示例

### 基本用法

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

### 多文件输入

`data` 支持多个文件路径，每行一个：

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

### 写入文件 / 原地更新

```yaml
- name: Bump version in-place
  uses: emptylight370/jq-action@v2
  with:
    data: package.json
    filter: '.version = "2.0.0"'
    raw: "false" # 保持输出为合法 JSON
    output: package.json # 与 data 同路径即原地更新
```

### 多行结果

多行值不要直接插值（换行会破坏脚本结构，值也会被 shell 解析）。用单引号 heredoc 读取：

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
> 单行可信值（如版本号）可直接插值；处理不可信数据（如 PR 修改的文件）时，请一律使用 env 间接或上述 heredoc 模式。

### 复杂用法

见 [test.yml](.github/workflows/test.yml) 文件。相关输出见 [actions](https://github.com/emptylight370/jq-action/actions/workflows/test.yml)。

## jq 版本

本 action 使用 GitHub Actions 运行器中**预装**的 jq 版本与 PowerShell 7（`pwsh`）——不会自行安装任何一方。具体版本请参考对应运行器镜像仓库（如 [actions/runner-images](https://github.com/actions/runner-images)）的 README。
