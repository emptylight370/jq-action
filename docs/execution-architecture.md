# 设计文档：执行架构（Execution Architecture）

**简体中文**
| [English](execution-architecture.en.md)

> 状态：基线设计回顾（对应原版 v1.2.1，已实现） | 相关内容：README、AGENTS.md（Architecture 与 Key Patterns 章节）

## 1. 范围

回答三个架构级问题：为什么选 composite action、为什么依赖 runner 预装 jq、为什么单 step 不拆分。这是其余基线设计（输入模型、参数透传、输出模型、错误模型）的前置约束。

## 2. 决策一：composite 而非 JS / Docker

| 方案                                               | 优点                                                 | 缺点                                                  | 结论                    |
| -------------------------------------------------- | ---------------------------------------------------- | ----------------------------------------------------- | ----------------------- |
| **Composite + pwsh 脚本**（采纳；基线时期为 bash） | 无构建步骤、无运行时、启动快（亚秒级）、仓库即发布物 | 逻辑受脚本能力与 YAML 字符串约束                      | ✅ 采纳                 |
| JavaScript (node24)                                | 生态完善（@actions/core）、可测试性强                | 需要 dist 构建、Node 工具链，违背"零依赖轻量包装"定位 | ❌ 对本 action 体量过重 |
| Docker                                             | 环境完全可控（可固定 jq 版本）                       | 每次拉镜像的启动开销、Windows runner 支持差           | ❌ 成本不成比例         |

判决性论据：本 action 是"薄包装"——全部逻辑是构造一条 jq 命令并转发其输出，脚本层足以承载；且 jq 与 PowerShell 7 恰好是三大平台 runner 的预装软件。

## 3. 决策二：依赖 runner 预装 jq（零安装）

- **收益**：无下载/安装开销；无版本管理负担；仓库 README 单独声明版本查询方式（runner 镜像仓库）；
- **代价（接受）**：jq 版本跨平台不可控——Ubuntu/Windows 为 1.8.x，macOS 较旧，本地 act 镜像更旧。表现为错误措辞差异（如 `unexpected end of file` vs `unexpected $end`）与新语法支持差异；
- **原则**：版本固定列为非目标。若未来某 filter 依赖新 jq 特性，应显式声明最低版本要求而非引入安装逻辑。

## 4. 决策三：单 step 不拆分

曾考虑拆分为"校验 → 执行 → 输出"多 step（日志分组更清晰），否决。理由：composite 的各 step 是独立进程，`JQ_ARGS` 数组、`RESULT`、stderr 捕获等内存状态跨 step 必须经 GITHUB_ENV/临时文件序列化，复杂度与失败点上升，收益只有日志分组。后续外置脚本（现为 `scripts/runjq.ps1`）保持了单 step 结构，验证了该判断。

## 5. 演进记录

- 脚本从 action.yml 内联块外置至 `scripts/runjq.sh`（接口与架构不变；后随 pwsh 迁移更名为 `scripts/runjq.ps1`），见 AGENTS.md；
- ~~macOS 系统 bash 3.2 的可移植性约束在此架构下成为硬性规则~~——已随 pwsh 迁移移除，详见 AGENTS.md "Portability" 章节；
- ~~`shell: bash` 的默认 flag（`-e -o pipefail`）只作用于 runner 生成的外层脚本，外置脚本需自行声明~~——外置迁移时期的实现记录；
- 2026-12：调用脚本迁移至 pwsh（`scripts/runjq.ps1`，`shell: pwsh`）。三平台 runner 均预装 PowerShell 7，bash 3.2 可移植性约束随之移除；jq 经 `Process` + `ArgumentList` 直接调起、stdin/stdout/stderr 显式 UTF-8，不经任何 shell 解析层。composite 单 step 决策不变。
