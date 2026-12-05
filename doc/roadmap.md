# 发展路线 — pwsh7-cache-friendly（doc/roadmap.md）

面向 agent 环境（ZCode / DSH）的 pwsh7 缓存友好调用规范，后续演进路线。
以适配 **pwsh 7.x 为主**；Windows PowerShell 5.1 降级为"可运行但不扩展"。

- 基线版本：0.3.3（2026-12-05，阶段 1 后补丁：文本拆层 + 输出确定性对照实验）
- 本文件为项目规划文档；README 聚焦功能与效果，版本更新记录见 `doc/changelog.md`
- 现状探测日期：2026-11-29（只读探测 + SKILL.md 既有实测记录）
- 度量重心：**L1 优先，L3 探索性**

## 0. 现状基线与效果分析

### 0.1 三层缓存成熟度

| 层 | 机制验证 | 量化 | 主要缺口 |
|---|---|---|---|
| L1 进程级 | 已实机验证成立：ModuleAnalysisCache 单文件存在且热；0.1.0→0.2.0 两处实机回写修正（"目录→单文件"、CL 构造清除）证明验证闭环真实跑过 | 未量化：150–250ms 为文献参考值，基线从未落盘（脚本有 `-Json` 输出但从未保存过结果） | 无基线 JSON、无双版本对比、pwsh 安装识别缺失 |
| L2 会话级 | 机制成立（Import-Module / Add-Type 会话驻留是 pwsh 基本语义） | 未量化：驻留收益无数字 | 无"会话内复用 vs 逐调用重导入"的对照测量 |
| L3 LLM 前缀 | 纯设计断言，零度量 | 未量化：无命中率 / TTFT / token 数据 | 96–99% 目标只存在于 context-compress；无对照实验 |

### 0.2 已确认问题清单（按优先级）

| # | 优先级 | 问题 | 修复方向 |
|---|---|---|---|
| 1 | P0 | `scripts/verify-cache.ps1:80` 用 `-Directory` 过滤 `StartupProfileData-*`，而实测该实体为**文件**（`StartupProfileData-NonInteractive` / `-Interactive`）→ 恒误报"未生成" | 去掉 `-Directory` 改 `-Force`，兼容文件/目录两种形态（不同 pwsh 版本形态可能不同）。**已修复（0.2.1，2026-11-29）**：复现证据旧检查 count=0 / 新检查 count=2 |
| 2 | P0 | ~~字段集与正常路径不一致~~ **2026-11-29 实测修正**：字段集因 `$report` 预初始化本已完整；真实差距是早退路径未填可填字段（languageMode / modulesLoaded） | **已修复（0.2.1）**：早退路径补填两字段，前后 JSON 对照见阶段 0 执行记录 |
| 3 | P1 | ~~多份 pwsh 并存~~ **前提被否证（2026-11-29 地面真值核查）**：注册表 `InstalledVersions` 单记录、WindowsApps 为空——只读探测误判。真发现：**部分 harness（cmd.exe）PATH 不含 pwsh，裸 `pwsh` 不可用**；教训：只读探测结论须经 dir/注册表交叉验证 | PATH 事实已回写规则 A；**枚举已实现（0.3.0，2026-11-30）**：`pwshInstalls`（VersionInfo 零 spawn）/`timingTarget`/`pwshOnPath` + 不一致告警 |
| 4 | P1 | 部分机器无任何 profile 文件 → 规则 A"消除 profile 差异与启动耗时"在该环境不构成差异源 | **已关闭（2026-11-30）**：差值实测 ≈0（-8ms，噪声内）；"视机器而定"标注已由阶段 0 规则 A 回写覆盖（量化参考段注明"有 profile 的机器差值取决于 profile 内容"） |
| 5 | P2 | SKILL.md frontmatter 无 version 字段（版本只在 README）；README 组成表漏 README.md 自身 | **已完成（0.3.0，2026-11-30）**：frontmatter `version: 0.3.0`；README 功能一览补全（measure-supplements / baselines / doc/roadmap / README 自身） |
| 6 | P2 | **新增（2026-11-29 实测）**：`$report` 为普通哈希表，`-Json` 输出**键序逐次漂移**（3 次基线键序各不相同）——违反本 skill 自身规则 E 的输出确定性，且阻碍基线 diff | **已修复（0.3.0，2026-11-30）**：`[ordered]`；CL 下 `[ordered]` 允许性先行实测通过；两轮基线键序程序化比对一致 |

### 0.3 环境事实存档（探测日期 2026-11-29）

> 本机细节不入库；本表仅保留可复用的机制性结论与探测方法。具体 OS 版本、安装路径、注册表项、错误码等原始数据留存于本地 `baselines/`（gitignored）。

- pwsh 安装枚举方法：注册表 `InstalledVersions` + 安装目录 + Store 别名交叉核实——初版"7-preview / Store 别名并存"为只读探测误判，已否证；脚本 `pwshInstalls` 已实现该枚举
- 版本 / LanguageMode：SKILL.md 记录 pwsh 7.x 与 5.1 实测均 FullLanguage（阶段 0 复测确认）
- 缓存实体：`ModuleAnalysisCache`（单文件，与 5.1 共用）；`StartupProfileData-{NonInteractive,Interactive}`（**文件形态**，非目录）
- profile：部分机器无 profile 文件——规则 A 的 profile 差值"视机器而定"
- harness PATH：部分 harness 的 Bash 工具（cmd.exe）PATH 不含 pwsh——裸 `pwsh` 可能不可用，须绝对路径调用
- pwsh7 陷阱：`Get-AppxPackage` 在 Core 下不受支持，Appx 模块不随 Core 加载
- 来源说明：本表来自只读探测 + SKILL.md 既有实测记录；版本号与 LanguageMode 以阶段 0 复测为准

## 1. 总纲：pwsh7-first 适配原则

1. **版本策略**：主目标 pwsh 7.x，优先采用 7.4+ 特性（`-WorkingDirectory`、`$PSStyle`、`PSNativeCommandArgumentPassing`——后者 7.3+ 引入，Windows 平台默认 `Windows`，直接影响原生命令参数传递形状，与规则 D/E 的"调用形状确定性"相关）。5.1 保留"可运行"（脚本兼容、CL 现象仍可参考），新特性一律不再为 5.1 设计。
2. **工具映射**：每个动作绑定常用工具，不引入新依赖。

| 常用工具 | 在本路线中的角色 |
|---|---|
| ZCode Bash 工具 | 规则 A/D 合并调用形态的落地场（单进程多语句） |
| DSH `tool-pwsh-persistent` | 持久会话选型（规则 A/G），阶段 4 补触发约定 |
| `scripts/verify-cache.ps1` | 基线与漂移度量核心（阶段 0/3） |
| pwsh 7 stable + 7-preview 双安装 | 双版本对比与缓存共享实验对象（阶段 1） |
| `context-compress`（含 acp_status） | 仅 L3 探索联动的命中率观测源（阶段 3，工具可用才接） |

3. **演进纪律**：沿用探针驱动方式（每阶段**先实测后落盘**），无本机实测证据的断言不进 SKILL.md；所有数字标注"实测环境 + 日期"。

## 2. 五阶段路线

### 阶段 0（P0）：基线实测落盘

**执行状态：已完成（2026-11-29，0.2.1）**——产物：脚本修复 ×2、`baselines/` 基线 ×3 + 补测 ×1 + 说明、规则 A 回写；遗留项：`[ordered]` 键序修复（新 #6）移入阶段 1。

**为什么先修再测**：问题 #1 不修，StartupProfileData 恒误报会污染基线。

| 步骤 | 内容 | 产物 |
|---|---|---|
| 0.1 | 修问题 #1（verify-cache.ps1:80 `-Directory` → `-Force`）与 #2（JSON 早退路径全字段） | 脚本 0.2.1 |
| 0.2 | `pwsh -NoProfile -File scripts\verify-cache.ps1 -Json` 结果存 `baselines\baseline-<date>.json` | 可 diff 的本机基线 |
| 0.3 | 补测三组：①默认 vs `-NoProfile` spawn 差值（**实测 ≈0**）；②7 stable vs 7-preview（**单安装环境 N/A**——存在性已核查落盘）；③PATH 解析（`where.exe`/`Get-Command` 均唯一解析到 MSI，无别名遮蔽；另发现 harness PATH 无 pwsh） | `baselines/supplements-2026-11-29.json` + `baselines/README.md` |
| 0.4 | 本机实测 spawn 数字回写 SKILL.md 规则 A（替换/补充文献值，标注实测环境 + 日期） | SKILL.md 数字为本机实测 |

验收：`baselines/` 下有 JSON 基线；重跑两次数字在噪声带内；SKILL.md 规则 A 含本机值。

### 阶段 1（P1）：pwsh7 适配修正

**执行状态：已完成（2026-11-30，0.3.0）**——`[ordered]` 键序修复（CL 可用性先行实测）、安装枚举/计时目标/PATH 解析 + 漂移告警、规则 E 补 `PSNativeCommandArgumentPassing`、#5 一致性清理；CL 安全升级为端到端实测保证（自约束手法）。"多版本并存"注记**撤回**（单安装环境，无本机证据的断言不进 SKILL.md——演进纪律；多机器场景由 `pwshInstalls` 检测覆盖）。

- 脚本：安装枚举（`pwshInstalls`，VersionInfo 读版本零 spawn，SHA 截断）+ 计时目标（`timingTarget`）+ PATH 解析（`pwshOnPath`），三者不一致告警——**已实现**；"5.1 共享 vs pwsh7 独有"沿用既有输出标签（第 2/2b 节），无代码改动
- 文档：~~"多版本并存"注记~~ **撤回**（理由见上）；规则 A profile"视机器而定"已由阶段 0 回写覆盖（#4 关闭）
- 规则 E 补 `$PSNativeCommandArgumentPassing`（7.3+）——**已加入**
- 一致性清理（#5）——**已完成**

验收：在双安装机器上脚本输出能区分计时目标；文档无"单机事实当通用规则"的表述。

**0.3.1 补丁（2026-11-30）**：版本校验发现 `$R`（measure-supplements.ps1）仍为普通哈希表、键序漂移（与 #6 同源）——已改 `[ordered]` 并 3 次重跑比对一致；本文件末尾重复的"验收（原定）"行删除。入库文档中的本机环境细节已泛化处理。

**0.3.2 补丁（2026-12-01）**：以 0.3.1 实测发现为依据做四维加固——P0（版本头对齐、culture 无关字节输出、嵌套键序有序、PATH 探测复用）+ P1（`-SaveTo` / `-NoTiming` / `-Runs` / 退出码语义）。全量测试 13 项通过（JSON / CL / 5.1 / 早退 / 键序 / 参数 / ASCII / 沙箱）；`-NoTiming` 快路径实测约 60% 提速。阶段 3 的 `-SaveTo` 与"改配置→重跑→落盘"节奏部分落地；基线对比告警与 L3 实验设计仍属阶段 3 未完成项。

**0.3.3 补丁（2026-12-05）**：发散规划后的 A3 + C3 落地——A3 将 SKILL.md 瘦身为稳定 bootstrap，四篇细节移入 `references/`（本文件阶段 2 的 references/ 部分提前完成）；C3 新增 `measure-determinism.ps1` 与确定性对照实验，首次为规则 E/F 提供定量证据（显式 JSON 字节稳定、单时间戳即破坏一致性）。诚实边界：默认表格输出本机未复现漂移，仍标注待多机复核。阶段 3 的 L3 配对实验设计（路线 C1）仍未完成；本版未触及平台层（AGENTS.md / preset / plugin）与探针 TTL 缓存（路线 A1/A2）。

### 阶段 2（P2）：examples/ 与 references/ 分层

- `examples/` 四件套：
  1. ZCode Bash 单进程合并调用 good/bad 对照（规则 A/D 落地）
  2. param 化 .ps1 模板 + `-File` 调用形态（规则 D）
  3. 输出确定性 before/after：同逻辑两调用，一个含易变字节（时间戳/随机值），一个稳定（规则 E/F）
  4. ModuleAnalysisCache 预热正确时序（含约 5s 延迟落盘等待）
- `references/` 三篇：
  1. L1 机制深潜：ModuleAnalysisCache 延迟落盘与轮转、StartupProfileData JIT 画像、.NET 分层 JIT 与冷启动构成
  2. ConstrainedLanguage 策略矩阵：AppLocker / WDAC / 系统级环境变量 / 进程级无效——**标注单机观察，待多机复核**（阶段 4）
  3. DSH 沙箱 0xC0000142 与 %LOCALAPPDATA% 写入机制笔记（规则 G 背后）
- SKILL.md 保持现有规模：新细节一律进 references/（渐进披露），SKILL.md 只留触发面 + 规则主干

### 阶段 3（L1 部分 P2，L3 部分 P3）：度量闭环

- L1 闭环（度量重心）：
  - verify-cache.ps1 加 `-SaveTo <path>`（可默认写 `baselines/`）
  - 新增对比能力：当前值 vs 基线——`spawnMedianMs` 回归 >50% 告警、`cacheAgeDays` 异常增长、`cacheFile` 缺失
  - 约定节奏："改配置 → 重跑 → 落盘"，写进 README
- L3 探索性（不阻塞、不侵入 harness）：
  - 先产出**双调用对照实验设计文档**（入 references/）：同任务族"前缀友好 vs 含易变字节"两个调用对的构造方法、观测指标（模型复用行为、token 花费）、判定标准
  - 与 context-compress 的 acp_status / 命中率观测联动：**仅当工具可用时接入**，取数脚本化

### 阶段 4（远期）：多机验证与生态整合

- 多机验证清单：AppLocker 域策略机、无 %LOCALAPPDATA% 写权限的受限令牌、5.1-only 机器、CI/服务上下文（LOCALAPPDATA 空）
- ZCode/DSH 生态：AGENTS.md / hook 挂"改 shell 配置后跑 verify-cache"提示；规则 A 的 `tool-pwsh-persistent` 选型补触发约定
- 随 pwsh 7.7/8 演进复核全部缓存机制假设（本文档 0.3 环境事实逐条重验）

## 3. 度量与验收总则

1. 每阶段产出**可 diff 的产物**（JSON 基线 / 示例对照 / 文档 diff），不做无法对比的"改进"
2. 数字进文档必须带"实测环境 + 日期"；文献值保留原标注，不冒充实测
3. 不用放宽沙箱/权限换速度（沿用 SKILL.md 既有原则）
4. 修复一律先复现再修，修完重跑基线对比

## 4. 里程碑总览

| 阶段 | 优先级 | 核心产物 | 依赖 |
|---|---|---|---|
| 0 基线实测落盘 | P0 | 脚本 0.2.1 + `baselines/*.json` + 规则 A 实测数字——**已完成（2026-11-29）** | 无 |
| 1 pwsh7 适配修正 | P1 | 安装识别 + 键序修复 + 规则 E 补强 + 一致性清理——**已完成（2026-11-30）**（多版本注记撤回） | 阶段 0 |
| 2 分层 | P2 | `examples/` ×4 + `references/` ×3 | 阶段 0（示例数据用实测） |
| 3 度量闭环 | L1: P2 / L3: P3 | `-SaveTo` + 对比告警 + L3 实验设计 | 阶段 0/1 |
| 4 多机 + 生态 | 远期 | 验证清单 + 触发约定 + 假设复核 | 阶段 1–3 |
