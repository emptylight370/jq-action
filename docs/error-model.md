# 设计文档：错误模型（Error Model）

**简体中文**
| [English](error-model.en.md)

> 状态：基线设计回顾（对应原版 v1.2.1，已实现） | 相关内容：README、AGENTS.md

## 1. 范围

失败场景的定义、报告方式与退出语义。原版覆盖三类失败：`data` 既非合法 JSON 也非文件、jq 执行失败（filter 语法/类型错误）、（隐式）`$GITHUB_OUTPUT` 写入失败。

## 2. 核心决策：失败即中断

所有失败路径 `exit 1`，不做尽力而为降级。理由：

- action 的产出（`result` 输出）是下游决策的输入，静默降级（如输出空串继续）会让下游在错误数据上继续执行，错误被推迟且更难定位；
- GitHub Actions 的 job 失败传播是原生机制，配合 `continue-on-error` 可由**调用方**自由选择容忍策略——控制权交给上游，而非 action 替用户决定。

## 3. 报告方式：`::error::` workflow annotation

```bash
echo "::error::jq command failed on JSON input"
```

- annotation 会出现在 Checks/Annotations 面板，即使日志被折叠也能被发现——比裸 `echo` 到日志强；
- 原版文案是**固定摘要**（不含 jq 自身的 stderr 详情）。取舍：简洁明确 vs 定位弱——复杂 filter 排错必须翻原始日志（jq 的 stderr 仍会漏到 step 日志，只是不关联 annotation）。这一取舍的代价在复杂 filter 场景暴露后，已通过 stderr 捕获与摘要注入机制补齐（见 `scripts/runjq.sh`）。

## 4. 原版的盲区（演进动因）

1. **错误定位弱**：`::error::` 只有场景类别，无 jq 错误详情——现已通过 stderr 临时文件捕获、完整回放与约 200 字符单行摘要注入 annotation 解决（见 `scripts/runjq.sh`）；
2. **无失败路径测试**：错误分支是否真的失败，无自动化保障——测试编排引入预期失败用例（`continue-on-error` + 断言步骤，见 `.github/workflows/test.yml`）。该机制后来实际捕获了 macOS bash 3.2 的静默假失败（步骤被标记 success 但脚本主体未执行），证明其价值；
3. **静默失败风险**：脚本在 `set -e` 语义下的中断若发生在写入 `GITHUB_OUTPUT` 之前，步骤可能以"零输出"收场——error-path 断言是对抗此类风险的最后一道网。

## 5. 现行实现的设计决策（stderr 捕获与摘要）

原版盲区 1 的解决机制及设计理由（实现见 `scripts/runjq.sh`）：

1. **捕获到临时文件而非仅在失败时读取**：`2>"$STDERR_FILE"` 会吞掉 stderr 的实时输出——若只在失败分支读取，成功路径上的 jq 警告（如弃用提示）会被静默丢弃；落盘后失败路径可回放全文，成功路径检测非空则发 `::warning::`；
2. **摘要限长 200 字符**：annotation 渲染为单行面板项，过长会被截断；200 字符足以容纳 jq 错误的定位信息（错误类型 + 行号 + 片段）。摘要用 `sed` 剔除空行并压缩空白——不用 `grep -v`，因其无匹配行时非零退出，在 `pipefail` 下会中断脚本；
3. **mktemp 失败退化**：捕获失败时退化为 `/dev/null`（仅丢失摘要能力，不影响主流程），annotation 回退为 `(no stderr captured)` 兜底文案；
4. **失败路径回放原文**：摘要受长度限制会损失多行错误（上下文行 + 指示箭头）的位置信息，故失败时先回放完整 stderr 到日志再发 annotation——annotation 用于快速定位，日志保留全部细节；
5. **统一清理**：stderr 捕获文件与输出写入临时文件由同一 `cleanup()` EXIT trap 兜底，成功/失败路径均不残留。

## 6. 错误分类与归属

| 失败                        | 归属层   | 原版处理                             | 当前处理                                                   |
| --------------------------- | -------- | ------------------------------------ | ---------------------------------------------------------- |
| data 非法（非 JSON 非文件） | 输入校验 | `::error::` 固定文案                 | 同左（stderr 摘要仅覆盖 jq 执行失败）                      |
| jq 编译/类型错误            | 执行层   | `::error::` 固定文案 + stderr 落日志 | annotation 含 stderr 摘要 + 完整回放                       |
| 输出写入失败                | 输出层   | （未显式处理，依赖 `set -e`）        | `output` 输入：`mktemp`/`printf`/`mv` 三段显式 `::error::` |
| 成功但 jq 有警告            | —        | 未区分                               | `::warning::` annotation                                   |
