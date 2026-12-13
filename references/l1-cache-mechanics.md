# L1 机制深潜：进程级缓存与 spawn 成本

SKILL.md 规则 A/B 的机制细节与实测数字。本机观察（Windows + pwsh 7.x，2026-11-29 起），原始数据在 `baselines/`（不入库）。

## 冷启动构成（`pwsh -NoProfile`）

- **ModuleAnalysisCache**：单文件（与 5.1 共用）缓存"每个模块导出哪些命令"；未命中时每次 spawn 重析全部模块
- **StartupProfileData-*******：JIT 画像（7.6.10 上为文件形态，位于 `%LOCALAPPDATA%\Microsoft\Windows\PowerShell\`，不同版本形态可能不同）
- **CL 策略探测**：沙箱/AppLocker/WDAC 下每个新进程重新探测语言模式；持久会话只探测一次

## 量化参考

- 文献值：典型桌面机 `-NoProfile` 冷 spawn 约 150–250ms
- 本机 7.6.10：warm 中位 209.9ms、冷 211.4ms（2026-12-11）；11-29 三轮 185–200ms，波动 ±4%——无版本回归
- **3 条独立 spawn ≈ 0.6s 纯启动税；合并调用是零成本拿回的最大杠杆**
- 完整自检约 1.1s（3 次 spawn 计时占 0.6s）；`-NoTiming` 快路径约 0.48s

## ModuleAnalysisCache 保活（规则 B 细节）

- 路径：`%LOCALAPPDATA%\Microsoft\Windows\PowerShell\ModuleAnalysisCache`（单文件）
- 受限令牌写不进 `%LOCALAPPDATA%` = 每次冷启动全量重析——非管理员运行 agent 是前提
- **预热一次**：`Get-Module -ListAvailable` 后存活约 5s 再退出（缓存延迟落盘），大模块库首次预热数秒属正常，不要反复预热
- 可写性探针放**父目录**（pwsh 重建/轮转缓存文件需要父目录写权限）

## 安装枚举与计时目标

- `pwshInstalls`：stable/preview 安装路径 + Store 别名，版本用 `VersionInfo.ProductVersion` 读（零 spawn，SHA 截断）
- `pwshOnPath`：`Get-Command pwsh.exe` 解析；与 `timingTarget` 不一致告警（别名遮蔽/PATH 漂移）
- 教训：只读探测曾误判"多份 pwsh 并存"，经目录+注册表交叉核实否证——只读探测结论必须交叉验证
- 部分 harness 的 cmd.exe PATH 不含 pwsh——裸 `pwsh` 不可用，一次性进程用安装目录绝对路径

## 持久会话稳定性专题（2026-12-11 上游学习）

- **ThreadJob 移除**（7.6.0-preview 起非内置）：轻量并行改用 `Start-Job`（重但稳）或 `ForEach-Object -Parallel`（7.0+），不在会话留 Job 句柄
- **RunspaceBase.Pulse 竞态**（PR #28633，open）：旧构建上长驻 runspace 并发 pulse 有崩溃风险——持久会话内串行化 pipeline，并行交给外部进程；修复落地后复核本段
- Update Notification 特性移除（#28242）：无后台噪音，无需规避
- 升级是 L1 外部变量：升级后重跑 `verify-cache.ps1`——ModuleAnalysisCache 形态不变，但 `StartupProfileData-*` 与 `PSApplicationOutputEncoding` 等新形态需重新观测

## 验证

- `scripts/verify-cache.ps1`（`-Json`/`-NoTiming`/`-Runs N`/`-SaveTo`）；"改配置→重跑→落盘"节奏的度量落 `baselines/`（gitignore）
- 自约束验证手法与 CL 可用构造见 `references/cl-and-sandbox.md`