---
name: pwsh7-cache-friendly
version: 0.1.0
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

| 层 | 缓存实体 | 失效代价 | 控制手段 |
|---|---|---|---|
| L1 进程级 | ModuleAnalysisCache、.NET JIT、AppLocker→ConstrainedLanguage 策略探测 | 每次 spawn 全部重来（冷启动数百 ms 至数秒） | 会话选型 + 缓存目录保活 |
| L2 会话级 | 已导入模块、编码设置、变量/函数、探测结果 | 会话退出即失 | 持久会话 + 显式一次导入 |
| L3 LLM 前缀 | 上下文 KV/prompt cache | TTFT 升高、token 成本上升 | 调用形状稳定 + 输出确定性 |

## 规则 A：会话选型（L1 最大的杠杆）

- **优先持久 pwsh 会话**，而不是每次 `pwsh -Command` 新起进程。原因：模块分析缓存与 JIT 固然在磁盘/进程间共享，但 **ConstrainedLanguage 策略探测、模块导入、编码前导只在新进程里反复发生**；持久会话让这些一次驻留。
  - DSH 环境：选 `tool-pwsh-persistent`（或 dsh-multi-shell 的 powershell 后端 + 后台驻留）。
  - ZCode 环境：同一任务的多条 pwsh 命令尽量合并进一次 Bash 工具调用内的一个 pwsh 进程（见规则 D）。
- **必须用一次性进程时**，统一用最小确定形态：
  ```
  pwsh -NoLogo -NoProfile -NonInteractive -Command "<命令>"
  ```
  原因：不加载 profile（消除用户环境差异与启动耗时）、无 logo、无交互等待。需要 profile 里的东西时**显式 dot-source 具体文件**，不要依赖隐式加载。

量化参考：典型桌面机上一次 `-NoProfile` 冷 spawn 约 150–250ms——**本机实测（Windows 10 LTSC 21H2 + pwsh 7.6.10，2026-11-29，基线 `baselines/baseline-2026-11-29.json`）：中位 185–200ms、首启 193–223ms**，三轮重跑波动 ±4%，与文献值吻合；3 条独立 spawn 就是约 0.6s 纯启动税，**合并调用是零成本拿回的最大杠杆**。本机"默认加载 profile"与 `-NoProfile` 差值 ≈0（本机无 profile 文件；有 profile 的机器差值取决于 profile 内容）。**ZCode 实测注意**：harness Bash 工具（cmd.exe）PATH 不含 pwsh，裸 `pwsh` 直接报"不是内部或外部命令"——一次性进程须用绝对路径（如 `"C:\Program Files\PowerShell\7\pwsh.exe"`）。ZCode 场景的合并形态：在**一次** Bash 工具调用里用单个 pwsh 进程跑多条语句（分号/管道连接），而不是每条语句起一个 pwsh。

## 规则 B：ModuleAnalysisCache 保活（L1）

缓存是**单个文件** `%LOCALAPPDATA%\Microsoft\Windows\PowerShell\ModuleAnalysisCache`（Windows 上 pwsh7 与 5.1 共用；注意是文件不是目录），缓存"每个模块导出哪些命令"的分析结果。pwsh7 另有启动画像缓存 `%LOCALAPPDATA%\Microsoft\PowerShell\StartupProfileData-*`（JIT 优化数据，首次运行后自动生成）。
- **不要让 pwsh 在写不进 %LOCALAPPDATA% 的令牌下运行**——受限令牌下写缓存失败，等于每次冷启动都重新分析全部模块（这正是 DSH 沙箱 0xC0000142 类问题的同源机制）。用非管理员身份运行 agent 是前提。
- 新机器/新装 pwsh7 后**预热一次**：在正常权限会话跑 `Get-Module -ListAvailable`，分析缓存在进程内**延迟落盘**（等约 5 秒再退出/检查，别跑完立即杀进程）。大模块库机器上首次预热耗时数秒属**一次性正常成本**，不要反复预热。
- 检测时可写性探针要放在**父目录**（pwsh 重建/轮转缓存文件需要父目录写权限），不要往缓存文件"内部"写。
- 验证方法见 `scripts/verify-cache.ps1`。

## 规则 C：显式一次导入，会话内复用（L2）

- 反模式：每条命令都 `Import-Module X; ...`——每次都触发模块查找与分析。
- 正确做法：会话开始时导入一次本任务需要的全部模块；后续调用直接用。
  ```powershell
  Import-Module Microsoft.PowerShell.Archive, Pester -ErrorAction Stop
  # …后续所有命令直接使用，不再重复 Import-Module
  ```
- `Add-Type` 同理：类型在会话内驻留，不要重复编译同一段 C#。

## 规则 D：合并调用 + 脚本文件优先（L1+L3）

- **相关联的操作合并为一次调用**：3 条独立 spawn = 3 次冷启动；1 条管道 = 1 次。
  ```powershell
  # 好：一次进程完成取值+过滤+汇总
  pwsh -NoProfile -NonInteractive -Command "Get-ChildItem $env:TEMP -Filter '*.log' | Sort-Object LastWriteTime -Desc | Select-Object -First 5 Name,Length"
  ```
- **重复执行的逻辑写成磁盘上的 .ps1，用 `pwsh -File` 跑**，而不是每次内联超长 `-Command`。原因：脚本文本稳定（对 LLM 是可复用的稳定调用形状）、可单测、改参数不改脚本本体。
- 同一脚本反复调用时只传**变化的参数**（param 化），保持命令形状逐字节稳定。
- **消除 CWD 依赖**：脚本内部自行锚定路径（`Set-Location $PSScriptRoot` 或一律绝对路径），或在 pwsh 7.4+ 用 `pwsh -WorkingDirectory <目录>` 固定工作目录——工作目录漂移既影响执行结果，也让"相同逻辑"的调用产生不同输出。

## 规则 E：输出确定性（L3 的核心）

LLM 前缀缓存对"字节级相同的前缀"才命中；同时确定性输出让模型敢于复用上一轮结果。

- **固定编码**（会话开始设一次）：`[Console]::OutputEncoding = [Text.Encoding]::UTF8; $OutputEncoding = [Text.Encoding]::UTF8`；经 cmd 包裹的一次性调用可加 `chcp 65001` 等价前导。
- **Culture 稳定（仅 FullLanguage 会话）**：`[System.Threading.Thread]::CurrentThread.CurrentCulture = [cultureinfo]::InvariantCulture`。
  **ConstrainedLanguage 沙箱替代路径**（.NET 类型方法被禁，cmdlet 级做法）：
  - 日期一律 `Get-Date -Format 'yyyy-MM-ddTHH:mm:ss'`（模式固定，与区域无关）
  - 数值先 `[math]::Round $x 2` 再输出字符串；禁用依赖区域的 `-f 'N2'` 千分位/货币格式
- **不依赖隐式顺序**：凡是顺序有意义的地方显式 `Sort-Object`；哈希表遍历用 `GetEnumerator() | Sort-Object Name`。
- **禁止让易变值进入输出**：时间戳、随机 GUID、机器特定临时路径——要么不输出，要么格式化成稳定表示（如相对路径）。
- **输出格式显式化**：机器消费的输出用 `ConvertTo-Json -Compress` 或 `Export-Csv`，**禁止依赖默认表格格式**——Format-Table 列宽随控制台缓冲宽度漂移，是不确定性的真实来源。
- **关掉进度流**：会话首设 `$ProgressPreference = 'SilentlyContinue'`（Write-Progress 有可测开销，且捕获输出会混入进度噪声）；一次性命令作前导：`pwsh -NoProfile -NonInteractive -Command "$ProgressPreference='SilentlyContinue'; <命令>"`。
- **PS7 关闭 ANSI 渲染**：`$PSStyle.OutputRendering = 'PlainText'`（保证捕获输出无转义序列；CL 模式下若受限则跳过——重定向输出默认已无 ANSI）。
- **原生命令参数传递模式固定（pwsh 7.3+）**：`$PSNativeCommandArgumentPassing`（Windows 平台默认 `Windows`）决定含空格/引号的参数如何拼接传给原生命令——同一任务族保持同一模式（会话前导显式声明一次，如 `$PSNativeCommandArgumentPassing = 'Windows'`），否则"同形"调用实际执行的命令行不同，是调用形状确定性的隐藏变量。
- **输出限幅**：默认 `Select-Object -First N` / 截断长行；超长输出先聚合摘要再输出。

## 规则 F：LLM 前缀缓存专项（L3）

前缀缓存按"逐字节相同的前缀"命中。harness 层（system prompt/工具 schema）你改不了，但调用层能做到：
- **同一任务族用同一命令形状**：相同的参数顺序、相同的引用风格、相同的脚本路径。同形状的调用在会话历史里形成稳定模式，模型也更容易生成同形状的后续调用。
- **别把易变值注入命令文本**：`# generated 2026-11-29` 这类注释、随机临时文件名，会让"逻辑相同"的两次调用产生不同 args——不破坏前缀缓存（历史是追加的），但破坏模型复用与自我一致性，还浪费 token。
- **大输出落在会话尾部**，控制体积（见规则 E 限幅）：token 少 = 缓存回报高、成本低。
- 工具结果里的状态标记（`[exit code: N]`）保持 harness 默认格式，不要自定义变体。

## 规则 G：DSH 沙箱专属

- read-only/workspace-write 模式下 pwsh 会进入 **ConstrainedLanguage**：策略探测有成本，**持久会话让探测只发生一次**（呼应规则 A）。
- 沙箱内禁止依赖"写 %LOCALAPPDATA%/HKCU"的缓存机制——此时规则 B 的缓存必然 miss，就更要靠 L2 会话驻留补偿。
- 首条受限命令慢是 ACL 物化目录树所致，不是缓存失效；不要为提速反复放宽沙箱。

## 反模式速查

| 反模式 | 代价 | 替代 |
|---|---|---|
| 每命令 `pwsh -Command` 新进程 | 反复冷启动+策略探测 | 持久会话 / 合并调用 |
| 管理员身份运行 agent | 缓存目录/令牌异常（0xC0000142 类） | 普通用户运行 |
| 每调用重复 `Import-Module`/`Add-Type` | 重复分析/编译 | 会话首导入一次 |
| 输出含时间戳/随机值/区域格式 | 模型不敢复用，token 膨胀 | 固定 Culture+稳定表示 |
| 超长内联 `-Command` | 难复用、形状漂移 | `param` 化 .ps1 + `-File` |
| 无 Sort 依赖隐式顺序 | 输出不稳定 | 显式 `Sort-Object` |
| 依赖默认表格格式输出 | 列宽随控制台缓冲漂移 | `ConvertTo-Json -Compress` / `Export-Csv` |
| 不关 Write-Progress | 进度渲染开销 + 捕获噪声 | 会话首 `$ProgressPreference='SilentlyContinue'` |

## 验证

跑 `scripts/verify-cache.ps1`（路径以本 skill 目录为基准；pwsh7 下执行，5.1 亦可运行——计时节会自动改为探测 pwsh7 可执行文件）检查：缓存文件存在性、父目录可写、冷/热启动中位耗时、当前 LanguageMode、pwsh 安装枚举/PATH 解析/计时目标、会话已加载模块。加 `-Json` 参数输出单行 JSON 供 agent 程序化解析。改完配置后重跑对比，对比基线存于 `baselines/`（说明见 `baselines/README.md`）。

- **ConstrainedLanguage 环境实测**：系统级 lockdown（AppLocker 或系统环境变量 `__PSLockdownPolicy`）下 pwsh 会进入 CL——注意**进程级设置该变量不生效**（本机 5.1/7.6 实测均维持 FullLanguage），但**会话内自约束生效**：`$ExecutionContext.SessionState.LanguageMode='ConstrainedLanguage'`（7.6 实测）。本脚本 CL 安全已**端到端实测**（v1.2.0）：自约束后整脚本照常输出完整 JSON（result OK / exit 0），CL 安全从"构造保证"升级为"实测保证"；该自约束手法亦可验证其他脚本的 CL 安全性。全文零 CL 禁用构造（`[ordered]`、`VersionInfo` 属性访问均经 CL 实测允许）。
- agent 读到 WARNINGS 时按 L1→L2 顺序排查（先查运行令牌/权限，再查会话形态），**不要用放宽沙箱来"修"警告**。
