---
name: pwsh7-cache-friendly
version: 0.3.4
description: >
  pwsh7 缓存友好调用规范：提高 agent 环境（ZCode/DSH）中使用 PowerShell 7 时的缓存命中率，
  覆盖三层缓存——pwsh7 进程冷启动缓存（ModuleAnalysisCache/JIT/ConstrainedLanguage 策略探测）、
  持久会话状态驻留、LLM 前缀缓存（调用形状与输出确定性）。
  只要要用 pwsh/pwsh7 执行命令、讨论 PowerShell 启动慢、ModuleAnalysisCache、
  ConstrainedLanguage、持久 shell 选型、或关心 shell 调用对 LLM 缓存/成本的影响，就使用本 skill——
  即使没提"缓存"两个字。
---

# pwsh7 缓存友好调用规范

核心思路：**让昂贵的初始化只发生一次，让重复调用复用已热的缓存，让输出形状稳定可预测。**
三层缓存对应三类手段，先判断当前场景属于哪层，再套用对应规则。

| 层 | 缓存实体 | 失效代价 | 控制手段 | 规则 |
|---|---|---|---|---|
| L1 进程级 | ModuleAnalysisCache、.NET JIT、CL 策略探测 | 每次 spawn 全部重来（冷启动数百 ms 至数秒） | 会话选型 + 缓存目录保活 | A B |
| L2 会话级 | 已导入模块、编码设置、变量/函数、探测结果 | 会话退出即失 | 持久会话 + 显式一次导入 | A C |
| L3 LLM 前缀 | 上下文 KV/prompt cache | TTFT 升高、token 成本上升 | 调用形状稳定 + 输出确定性 | D E F |

## 规则 A：会话选型（L1 最大的杠杆）

- **优先持久 pwsh 会话**，而不是每条命令新起进程——策略探测、模块导入、编码前导只在持久会话里发生一次。
  - DSH：优先 `@deepseek-ai/dsh-tool-pwsh-persistent`；ZCode：同一任务多条命令合并进一次 Bash 工具调用内的一个 pwsh 进程（见规则 D）。
- **一次性进程**统一用最小确定形态：`pwsh -NoLogo -NoProfile -NonInteractive -Command "<命令>"`；需要 profile 内容时显式 dot-source，不依赖隐式加载。
  - **profiling 专用形态** `pwsh -NoProfileLoadTime`（7.6+，实测接受）：计时 profile 加载、绕过慢 profile，与 `-NoProfile` 组合使用；本机无 profile 时两者同效。
- 冷启动量级参考与本机实测见 `references/l1-cache-mechanics.md`。

## 规则 B：ModuleAnalysisCache 保活（L1）

- `ModuleAnalysisCache` 是**单文件**（与 5.1 共用），缓存"每个模块导出哪些命令"；`StartupProfileData-*` 是 JIT 画像（形态因版本而异）。
- **非管理员运行 agent**——令牌写不进 `%LOCALAPPDATA%` 等于每次冷启动重新分析全部模块。
- 新机器**预热一次**：`Get-Module -ListAvailable` 后存活约 5 秒再退出（缓存延迟落盘），不要反复预热。
- **可写性探针放父目录**，不要写进缓存文件内部。
- 机制细节、CL 实测、安装枚举见 `references/l1-cache-mechanics.md`；沙箱表现见 `references/dsh-sandbox-notes.md`。

## 规则 C：显式一次导入，会话内复用（L2）

- 反模式：每条命令 `Import-Module X; ...`——每次触发模块查找与分析。
- 正确做法：会话开始导入一次本任务所需全部模块，后续直接用；`Add-Type` 同理，不要重复编译同一段 C#。

## 规则 D：合并调用 + 脚本文件优先（L1+L3）

- 相关联的操作合并为一次调用：3 条独立 spawn = 3 次冷启动；1 条管道 = 1 次。
- 重复逻辑写成 `param` 化的 `.ps1` 用 `pwsh -File` 跑；调用只传变化的参数，保持形状逐字节稳定。
- **消除 CWD 依赖**：脚本内锚定路径（`Set-Location $PSScriptRoot` / 绝对路径），或 pwsh 7.4+ 用 `-WorkingDirectory`。

## 规则 E：输出确定性（L3 的核心）

- **编码**：会话首设一次 `[Console]::OutputEncoding` / `$OutputEncoding` 为 UTF8；7.7+ 可用 `PSApplicationOutputEncoding` 覆盖原生命令输出编码（本机 7.6.10 实测不存在，`verify-cache.ps1` 的 `psAppEncodingSupported` 门控）。
- **Culture**：FullLanguage 下设 `InvariantCulture`；CL 下用 `Get-Date -Format`、先 `[math]::Round` 再输出字符串，禁用依赖区域的 `-f 'N2'`。
- **不依赖隐式顺序**：显式 `Sort-Object`；哈希表遍历 `GetEnumerator() | Sort-Object Name`。
- **禁止易变值进入输出**：时间戳、随机 GUID、机器特定路径——不输出或格式化成稳定表示。
- **显式输出格式**：机器消费用 `ConvertTo-Json -Compress` / `Export-Csv`，禁止默认表格（列宽漂移）；默认限幅 `Select-Object -First N`。
- **关进度流**：`$ProgressPreference='SilentlyContinue'`；**关 ANSI**：`$PSStyle.OutputRendering='PlainText'`（CL 下跳过即可）。
- **原生参数传递模式固定**：pwsh 7.3+ 的 `$PSNativeCommandArgumentPassing` 同一任务族保持一致。
- CL 下的策略矩阵与可用构造见 `references/cl-policy-matrix.md`。

## 规则 F：LLM 前缀缓存专项（L3）

- 前缀缓存按**逐字节相同的前缀**命中；harness 层改不了，但调用层能做到：
- **同一任务族用同一命令形状**（参数顺序、引用风格、脚本路径一致）。
- **别把易变值注入命令文本**（日期注释、随机临时名）——破坏模型复用与自我一致性。
- **大输出落在会话尾部**，控制体积；工具结果的状态标记保持 harness 默认格式，不要自定义变体。
- 确定性收益的对照实验见 `references/determinism-experiment.md`。

## 规则 G：DSH 沙箱专属

- read-only / workspace-write 模式下 pwsh 进入 **ConstrainedLanguage**：持久会话让策略探测只发生一次（呼应 A）。
- 沙箱内不依赖写 `%LOCALAPPDATA%`/HKCU 的缓存机制——规则 B 必然 miss，靠 L2 驻留补偿。
- 首条受限命令慢是 ACL 物化目录树所致，不是缓存失效；**不要用放宽沙箱来"修"警告**。
- 0xC0000142 机制、沙箱表现、扩展点事实见 `references/dsh-sandbox-notes.md`。

## 反模式速查

| 反模式 | 代价 | 替代 |
|---|---|---|
| 每命令 `pwsh -Command` 新进程 | 反复冷启动+策略探测 | 持久会话 / 合并调用 |
| 管理员身份运行 agent | 缓存目录/令牌异常 | 普通用户运行 |
| 每调用重复 `Import-Module`/`Add-Type` | 重复分析/编译 | 会话首导入一次 |
| 输出含时间戳/随机值/区域格式 | 模型不敢复用，token 膨胀 | 固定 Culture+稳定表示 |
| 超长内联 `-Command` | 难复用、形状漂移 | `param` 化 .ps1 + `-File` |
| 无 Sort 依赖隐式顺序 | 输出不稳定 | 显式 `Sort-Object` |
| 依赖默认表格格式输出 | 列宽随控制台缓冲漂移 | `ConvertTo-Json -Compress` / `Export-Csv` |
| 把 GUID/随机数当熵源输出（v7 GUID 同样可预测） | 模型不敢复用 | 固定种子生成或格式化成稳定表示（`New-Guid` 的 v7 变体是时间基） |
| 不关 Write-Progress | 进度渲染开销 + 捕获噪声 | 会话首 `$ProgressPreference='SilentlyContinue'` |

## 验证

跑 `scripts/verify-cache.ps1`（pwsh7 下执行；5.1 可用 `-ExecutionPolicy Bypass` 运行）检查缓存状态、可写性、spawn 计时、LanguageMode、安装枚举与已加载模块。`-Json` 单行输出；`-NoTiming` 快路径；`-Runs N` 采样数；`-SaveTo <path>` 落盘。WARNINGS 按 L1→L2 顺序排查。
完整参数、CL 实测、基线方法见 `references/l1-cache-mechanics.md`；本机度量数据在 `baselines/`（不入库）。

## 按需参考（references/）

| 文件 | 何时读取 |
|---|---|
| `references/l1-cache-mechanics.md` | 需要冷启动量化、缓存预热时序、安装枚举/计时目标细节、CL 端到端实测时 |
| `references/cl-policy-matrix.md` | 处理 ConstrainedLanguage / AppLocker / WDAC / 沙箱语言模式问题时 |
| `references/dsh-sandbox-notes.md` | DSH 沙箱告警排查、0xC0000142、扩展点选型时 |
| `references/determinism-experiment.md` | 需要验证规则 E/F 的收益、设计输出确定性对照实验时 |
