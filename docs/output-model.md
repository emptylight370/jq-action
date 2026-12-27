# 设计文档：输出模型（Output Model）

**简体中文**
| [English](output-model.en.md)

> 状态：基线设计回顾（对应原版 v1.2.1，已实现） | 相关内容：README（`output` 输入与多行消费示例）、AGENTS.md

## 1. 范围

jq 的 stdout 如何封装为 GitHub Actions 可用的 outputs（`result`/`multiline`），核心是绕过 GITHUB_OUTPUT 的单行限制。

## 2. 平台限制

`$GITHUB_OUTPUT` 文件的每行是 `key=value`，值中不允许裸换行。而 jq 的输出天然多行（对象 pretty-print、`.items[]` 流式输出、`--indent` 大于 0）。**多行字符串的往返是多行输出设计的全部动机。**

## 3. 方案选型

| 方案                       | 做法                        | 缺点                       | 结论                                                   |
| -------------------------- | --------------------------- | -------------------------- | ------------------------------------------------------ |
| **heredoc 分隔符**（采纳） | `result<<DELIM\n...\nDELIM` | 分隔符可能碰撞（理论上的） | ✅ 平台原生支持，值零转义、零失真                      |
| base64 编码                | `result=\<base64>`          | 下游必须解码，消费体验差   | ❌                                                     |
| 只输出首行 + 标志          | 丢弃后续行                  | 信息丢失                   | ❌                                                     |
| 写临时文件传路径           | 多一步文件约定              | 与 composite 输出模型割裂  | ❌（后来新增的 `output` 文件写入是显式功能，与此不同） |

## 4. 分隔符防碰撞设计

```powershell
$Delimiter = "JQMULTILINE-$([guid]::NewGuid().ToString())"
```

分隔符按 GitHub 工作流命令文档对"任意值"的建议采用 GUID（约 122 位熵；bash 版曾为 `$$`/`$RANDOM`/`date +%s` 三重熵源，语义目标一致）。GITHUB_OUTPUT 文件的 heredoc 语法要求"结果体中不出现独立成行的分隔符"——jq 输出出现该组合的概率可忽略。**注意：这是理论上的可碰撞设计，不是密码学保证**；对极端场景，下游可用 `multiline` 标志自行校验。

## 5. multiline 标志与下游消费契约

输出统一采用 heredoc 格式（单行/多行值路径一致，runner 对 heredoc 体不附加尾随换行，值语义不变）；`multiline` 为**内容行数描述符**（`true` ⟺ 值含换行），不再隐含格式选择职能。下游消费的统一契约是**永远用 heredoc 语法、永远不直接插值**：

```yaml
- run: |
    result="${{ steps.x.outputs.result }}"        # ❌ 多行直接插值有注入风险且语义混乱
    result=$(cat <<'EOF'
    ${{ steps.x.outputs.result }}
    EOF
    )                                              # ✅ 正确消费方式
```

直接插值多行输出的风险：值中若含 shell 元字符，进入 `run:` 后被解释。这是**下游责任**（action 无法强制），README 与测试用例（`Show output` 步骤）演示了正确用法。

## 6. 文件输出设计决策（`output` 输入）

文件写入作为第二种输出去向加入后的关键决策（实现见 `scripts/runjq.ps1`，用法见 README）：

1. **覆盖即默认语义**：目标存在则 `Move-Item -Force`（bash 版 `mv -f`）直接替换，不做确认。"是否覆盖"由用户选择路径自行决定——与 shell 重定向的既有习惯一致；
2. **不设 `in-place` 布尔输入**：原地更新 = 把 `output` 指向 `data` 的同一路径，一种机制覆盖两种场景，避免"output 与 in-place 组合语义"的互斥校验负担（设计评审时收敛掉的第二套机制）；
3. **写入置于 RESULT 计算成功之后**：jq 失败时不产生任何写副作用；同时使原地更新安全——`data` 为文件时结果已完整读入内存，覆盖同一路径不存在读写竞争；
4. **原子写入三段式**：同目录随机名临时文件（保证同分区，替换为原子 rename）→ 写入 → 替换，每段失败均发 `::error::` 并由 `try`/`finally` 清理临时文件，目标在任何失败路径下保持原样；
5. **格式保真**：写入内容由 `raw`/`options` 直接决定（保持合法 JSON 需 `raw: "false"`），不经 GITHUB_OUTPUT 的字符串往返；文件统一 UTF-8 无 BOM + LF 行尾；未指定 `output` 时行为与无此功能完全一致。

## 7. 遗留与演进

- `result` 为空字符串与"无输出"的区分已由 `result-empty` 输出解决（jq stdout 零字节判定，见 README）。
