# L1 机制深潜：进程级缓存与 spawn 成本

本文承载 SKILL.md 规则 A/B 的机制细节与实测数字。SKILL.md 只保留主干规则；本文按需读取。
实测数字均为本机观察（Windows + pwsh 7.x，2026-11-29 起），具体环境数据存于本地 `baselines/`（不入库）。

## 1. 冷启动构成

一次 `pwsh -NoProfile` spawn 的开销由三部分构成：

- **ModuleAnalysisCache 分析**：缓存每个模块导出哪些命令；文件形态（不是目录），Windows 上 pwsh7 与 5.1 共用。缓存命中失败时每次 spawn 重新分析全部模块。
- **.NET JIT / 启动画像**：`StartupProfileData-*` 是 JIT 优化数据（首次运行后生成，可能是文件或目录形态，取决于版本）。
- **ConstrainedLanguage 策略探测**：沙箱/AppLocker/WDAC 下每次新进程都要重新探测语言模式；持久会话让探测只发生一次。

## 2. 量化参考

- 文献参考：典型桌面机一次 `-NoProfile` 冷 spawn 约 150–250ms。
- 本机实测（2026-11-29，三轮重跑）：中位 185–200ms、首启 193–223ms，波动 ±4%；与文献值吻合。
- 本机实测（2026-12-11，**7.6.10**）：warm spawn 中位 **209.9ms**（3 连测，`-NoLogo -NoProfile`）——与 11-29 读数持平，无版本回归；冷 spawn 中位 211.4ms。
- 结论：3 条独立 spawn ≈0.6s 纯启动税；合并调用是零成本拿回的最大杠杆。
- 单次一次性进程的完整自检实测约 1.1s（其中 3 次 spawn 计时占约 0.6s）；`-NoTiming` 快路径约 0.48s（含约 0.18s 进程冷启动）。

## 3. ModuleAnalysisCache 保活（规则 B 细节）

- 路径：`%LOCALAPPDATA%\Microsoft\Windows\PowerShell\ModuleAnalysisCache`（单文件）。
- 不要让 pwsh 在写不进 `%LOCALAPPDATA%` 的令牌下运行——受限令牌下写缓存失败等于每次冷启动都重新分析。用非管理员身份运行 agent 是前提。
- **预热一次**：新机器/新装 pwsh7 后，在正常权限会话跑 `Get-Module -ListAvailable`，缓存**延迟落盘**（等约 5 秒再退出/检查，别跑完立即杀进程）。大模块库机器上首次预热耗时数秒属一次性正常成本，不要反复预热。
- **可写性探针放在父目录**：pwsh 重建/轮转缓存文件需要父目录写权限，不要往缓存文件"内部"写。
- 沙箱中父目录不可写时 `verify-cache.ps1` 会告警，这是预期行为（`cacheParentWritable=false`），不应用放宽沙箱来"修"。

## 4. ConstrainedLanguage 环境实测（CL 安全）

- 系统级 lockdown（AppLocker / WDAC 或系统环境变量 `__PSLockdownPolicy`）下 pwsh 进入 CL；**进程级设置该变量不生效**（实测 5.1/7.x 均维持 FullLanguage）。
- **会话内自约束生效**：`$ExecutionContext.SessionState.LanguageMode='ConstrainedLanguage'`（pwsh 7 实测）。
- `verify-cache.ps1` 的 CL 安全已端到端实测：自约束后整脚本照常输出完整 JSON（result OK / exit 0），CL 安全从"构造保证"升级为"实测保证"。
- 全文零 CL 禁用构造：`[ordered]`、`VersionInfo` 属性访问均经 CL 实测允许。
- 自约束手法可用来验证其他脚本的 CL 安全性。

## 5. 安装枚举与计时目标

- `pwshInstalls`：从 stable / preview 安装路径与 Store 别名枚举，版本号用 `VersionInfo.ProductVersion` 读取（零 spawn）。
- `timingTarget`：计时节实际使用的 exe。
- `pwshOnPath`：`Get-Command pwsh.exe` 的解析结果；与 `timingTarget` 不一致时告警（别名遮蔽/PATH 漂移检测）。
- 教训（2026-11-29 地面真值核查）：只读探测曾误判"多份 pwsh 并存"，经目录 + 注册表交叉核实否证。只读探测结论必须交叉验证。
- 部分 harness 的 cmd.exe PATH 不含 pwsh——裸 `pwsh` 可能不可用，一次性进程须用 pwsh 安装目录的绝对路径。

## 6. 验证与基线

- 自检脚本：`scripts/verify-cache.ps1`（`-Json` / `-NoTiming` / `-Runs N` / `-SaveTo <path>`）。
- "改配置 → 重跑 → 落盘"节奏的度量数据存于本地 `baselines/`（gitignore，不入库）；说明见 `baselines/README.md`。
- agent 读到 WARNINGS 时按 L1→L2 顺序排查（先查运行令牌/权限，再查会话形态），不要用放宽沙箱来"修"警告。

## 7. 稳定性专题：持久会话工具箱（2026-12-11 上游学习）

- **ThreadJob 模块移除**：7.6.0-preview 起 ThreadJob 不再是 pwsh 内置（上游 changelog）。持久会话里做轻量并行不要用 `Start-ThreadJob`——改用 `Start-Job`（重但稳）、`ForEach-Object -Parallel`（7.0+，或 Runspaces），避免在会话里留 Job 句柄。
- **RunspaceBase.Pulse 竞态**（PR #28633，open，2026-12-10）：`Pulse` 竞态可致宿主元进程终止，旧构建上长驻 runspace 并发 pulse 有崩溃风险。**工程对策**：持久会话内串行化 pipeline 工作；把并行任务交给外部进程/任务队列，而不是在长驻 runspace 里堆并发 runspace。该修复落地后应复核本段措辞。
- **Update Notification 特性移除**（#28242，7.6.8+7.7）：不再有更新通知后台噪音，无需为它写规避逻辑。
- **PATH 处理修复**（#28091/#28108，7.6.7）：MSIX/全局工具安装器的 PATH 修饰更健壮——PATH 探测一次复用（verify-cache.ps1 已如此）不受影响。
- **CL 属性赋值保护**（#28206/#28207，7.7-rc）：ConstrainedLanguage 下对非核心类型 NoteProperty 赋值的保护增强——升级 7.7 后复查 `cl-policy-matrix.md` 措辞。
- **版本升级提示**：本机 7.6.10，LTS 分支最新 7.6.11；preview 分支 7.7.1（2026-12-08，.NET 11）。升级是 L1 层的外部变量：升级后重跑 `verify-cache.ps1`，ModuleAnalysisCache 形态不变（5.1 共用文件），但 `StartupProfileData-*` 与 `PSApplicationOutputEncoding` 等新形态需重新观测。
