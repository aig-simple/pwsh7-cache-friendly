---
name: pwsh7-cache-friendly
version: 0.4.1
description: >
  pwsh7 缓存友好调用规范：提高 agent 环境（ZCode/DSH）中使用 PowerShell 7 的缓存命中率，
  覆盖三层缓存——pwsh7 进程冷启动缓存（ModuleAnalysisCache/JIT/ConstrainedLanguage 策略探测）、
  持久会话状态驻留、LLM 前缀缓存（调用形状与输出确定性）。
  只要要用 pwsh/pwsh7 执行命令、讨论 PowerShell 启动慢、ModuleAnalysisCache、
  ConstrainedLanguage、持久 shell 选型、或关心 shell 调用对 LLM 缓存/成本的影响，就使用本 skill——
  即使没提"缓存"两个字。
---

# pwsh7 缓存友好调用规范

**让昂贵初始化只发生一次，重复调用复用已热缓存，输出形状稳定可预测。**

| 层 | 缓存实体 | 失效代价 | 规则 |
|---|---|---|---|
| L1 进程级 | ModuleAnalysisCache / JIT / CL 策略探测 | 每次 spawn 重来（实测 ~200ms） | A B |
| L2 会话级 | 模块导入、编码、变量、探测结果 | 会话退出即失 | A C |
| L3 LLM 前缀 | 上下文 KV/prompt cache | TTFT 升、token 成本升 | D E F |

## 规则

- **A 会话选型（L1 最大杠杆）**：优先持久会话——策略探测、模块导入、编码前导只发生一次（DSH 用 `dsh-tool-pwsh-persistent`；ZCode 把多条命令合并进一次 Bash 调用内的一个 pwsh 进程）。一次性进程统一 `pwsh -NoLogo -NoProfile -NonInteractive -Command`；7.6+ 计时 profile 加载用 `-NoProfileLoadTime`。
- **B ModuleAnalysisCache 保活**：单文件、与 5.1 共用；agent 用非管理员身份运行（令牌写不进 `%LOCALAPPDATA%` = 每次冷启动全量重析）；新机预热一次（`Get-Module -ListAvailable` 后存活 ~5s 再退出，缓存延迟落盘）；可写性探针放父目录。
- **C 一次导入**：模块、`Add-Type` 会话首导入一次，后续直接用——反模式是每条命令重复 `Import-Module`。
- **D 合并调用 + 脚本文件优先**：关联操作合并为一次调用（3 次独立 spawn = 3 次冷启动）；重复逻辑写成 param 化 `.ps1` 用 `-File` 跑，只传变化参数、保持调用形状逐字节稳定；脚本内锚定路径消除 CWD 依赖。
- **E 输出确定性（L3 核心）**：编码/`InvariantCulture` 会话首设一次（CL 下用 `Get-Date -Format`、`[math]::Round`，禁区域依赖的 `-f 'N2'`）；显式 `Sort-Object`；**禁时间戳/随机值/机器路径入输出**；机器消费用 `ConvertTo-Json -Compress`/`Export-Csv` + `Select-Object -First N`（默认表格列宽漂移）；会话首 `$ProgressPreference='SilentlyContinue'`、`$PSStyle.OutputRendering='PlainText'`；`$PSNativeCommandArgumentPassing` 同任务族固定。
- **F LLM 前缀缓存**：前缀缓存按逐字节相同前缀命中——同任务族用同一命令形状（参数顺序、引用风格、脚本路径一致）；易变值（日期注释、随机临时名）不入命令文本；大输出落会话尾部并限幅；工具结果状态标记保持 harness 默认格式。
- **G DSH 沙箱专属**：read-only/workspace-write 下 pwsh 进 ConstrainedLanguage，持久会话让探测只发生一次；沙箱内规则 B 必然 miss，靠 L2 驻留补偿；首条受限命令慢是 ACL 物化目录树所致、不是缓存失效——**不用放宽沙箱修警告**。

## 反模式速查

| 反模式 | 替代 |
|---|---|
| 每命令新起 `pwsh -Command` | 持久会话 / 合并调用 |
| 管理员身份运行 agent | 普通用户 |
| 每调用重复 `Import-Module`/`Add-Type` | 会话首导入一次 |
| 输出含时间戳/随机 GUID/区域格式 | 固定 Culture + 稳定表示 |
| 超长内联 `-Command` | param 化 `.ps1` + `-File` |
| 依赖隐式顺序 / 默认表格 | 显式 `Sort-Object` / `ConvertTo-Json -Compress` |
| 不关 `Write-Progress` | 会话首 `$ProgressPreference='SilentlyContinue'` |

## 验证

`scripts/verify-cache.ps1`（pwsh7 执行；5.1 加 `-ExecutionPolicy Bypass`）：`-Json` 单行输出、`-NoTiming` 快路径、`-Runs N` 采样、`-SaveTo <path>` 落盘；exit 0=OK / 1=WARNINGS。WARNINGS 按 L1→L2 排查（先令牌/权限，后会话形态）。机制细节、CL 实测、基线方法见 references/；本机度量在 `baselines/`（不入库）。

## 按需参考

| 文件 | 何时读取 |
|---|---|
| `references/l1-cache-mechanics.md` | 冷启动量化、缓存预热时序、安装枚举/计时目标、CL 端到端实测、持久会话稳定性专题 |
| `references/cl-and-sandbox.md` | ConstrainedLanguage 策略矩阵（AppLocker/WDAC/锁策略）、DSH 沙箱 0xC0000142、扩展点选型 |
| `references/determinism-experiment.md` | 验证规则 E/F 收益、输出确定性对照实验设计与结果 |