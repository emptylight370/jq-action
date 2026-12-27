# 设计文档：参数透传与注入防护（Parameter Passing & Injection Guard）

**简体中文**
| [English](parameter-passing.en.md)

> 状态：基线设计回顾（对应原版 v1.2.1，已实现） | 相关内容：README、AGENTS.md

## 1. 范围

用户输入（`raw`、`options`、`filter`）如何安全地进入 jq 命令行，覆盖三个机制：env 注入防护、raw 归一化、options 拆分。核心原则：**用户输入永不进入 shell 解析层**。

## 2. 决策一：env 映射而非 `${{ }}` 直接插值

GitHub Actions 中 `${{ inputs.* }}` 直接插入 `run:` 文本会构成命令注入面（恶意 input 可闭合引号执行任意命令）。采纳的标准防护：

```yaml
env:
  INPUT_RAW: ${{ inputs.raw }}
  ...
run: |
  # 脚本只读 $env:INPUT_* 环境变量
```

代价：脚本内变量名与 input 名解耦（`inputs.raw` → `INPUT_RAW`），增加一层间接。收益：注入面归零，且 env 值不经 shell 词法分析。

## 3. 决策二：raw 归一化

`raw` 是布尔语义但 GitHub inputs 均为字符串，用户可能传 `TRUE`、`true`、`True`。归一化策略：剥离全部空白 + 小写化，仅 `"true"` 启用 `-r`，其余值一律按非 raw 处理（而非报错）——**容错而非严格校验**，因为该输入的错误后果仅是输出带不带引号，报错的收益低于宽容。

> 演进注记：曾"简化"为 bash 4.0 的 `${var,,}` 展开，在 macOS 系统 bash 3.2 上以 `bad substitution` 静默失败（步骤假成功），最终回退为 `tr` 管道。教训曾固化到 AGENTS.md Portability 章节（当时的语法域受限于 bash 3.2）；该约束已随 pwsh 迁移移除，现为 `.ToLowerInvariant()` + 正则去空白。

## 4. 决策三：options 的空白拆分与防 glob

```powershell
foreach ($opt in ($InputOptions.Trim() -split '\s+')) { $JqArgs.Add($opt) }
```

三个决策点：

1. **按空白拆分**：options 是"flag 集合"语义（如 `--indent 0 --sort-keys -c`），空白拆分是自然模型。结构性代价：**参数值无法包含空格**（`--arg name "John Doe"` 会被拆碎）——已知限制，README 有说明；根治需引入结构化传参模型（见第 6 节）；
2. **无 glob 风险**：bash 版须用 `read -ra` 而非无引号展开 `JQ_ARGS+=($INPUT_OPTIONS)`，否则 `--sort-keys *` 类输入会被展开为文件名；pwsh 原生不展开参数中的通配符，`*` 恒为字面量（且经 `ArgumentList` 传给 jq，不经任何 shell 层）；
3. **空值跳过**：`if ($InputOptions.Trim())` 守卫使不传 options 时不产生空参数。

## 5. filter 的特殊地位

`filter` 不做任何拆分/归一化，作为**单个整体参数**传给 jq（`$env:INPUT_FILTER`，经 `ArgumentList` 透传）。jq filter 语法本身含空格、括号、引号——任何拆分都是破坏性的。这是五个输入中唯一"整体透传"的，也是 env 防护价值最直观的例证。

## 6. 已知差距与演进方向

- **含空格的参数值**：已由 `args` 输入支持（JSON 对象，键映射为 jq 变量、统一经 `--argjson` 传入，值保留 JSON 类型），见 README；
- **多文件路径**：已由 `data` 的换行分隔文件列表支持（见 `input-model.md` 第 3.4 节）；
- raw 归一化的 bash 3.2 兼容硬约束（`tr` 管道）已随 pwsh 迁移移除；
- pwsh 版的 `args` 经 `ConvertFrom-Json`/`ConvertTo-Json` 往返，个别字符以 `\uXXXX` 转义形式出现（JSON 语义等价），纯数字字面量的文本表示可能规范化（如 `1.10` → `1.1`）。
