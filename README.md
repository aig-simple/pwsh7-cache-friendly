# pwsh7-cache-friendly

面向 agent 环境（ZCode / DSH）的 pwsh7 缓存友好调用规范与自检工具。
目标：提高使用 pwsh7 时的**缓存命中概率**——进程冷启动缓存、会话状态驻留、LLM 前缀缓存三层全覆盖。

## 功能一览

| 组成 | 说明 |
|---|---|
| `SKILL.md` | 三层缓存模型（L1 进程级 / L2 会话级 / L3 LLM 前缀）+ 规则 A–G + 反模式速查表 |
| `scripts/verify-cache.ps1` | 缓存状态自检：ModuleAnalysisCache（单文件，与 5.1 共用）、StartupProfileData-*、父目录可写探针、冷/热 spawn 计时（3 次取中位）、LanguageMode、pwsh 安装枚举/PATH 解析/计时目标、会话已加载模块；`-Json` 为 ordered schema（键序稳定） |
| `scripts/measure-supplements.ps1` | 补测三组：默认 vs `-NoProfile` spawn 差值、双版本 spawn 对比、pwsh.exe PATH 解析顺序（where.exe/Get-Command） |
| `baselines/` | "改配置→重跑→落盘"度量数据落点（基线 JSON + 基线摘要 + 重测方法）；**本机度量数据，不入库**（.gitignore 排除，SKILL.md/ROADMAP 中的引用仅在本机生效） |
| `ROADMAP.md` | 五阶段发展路线（现状分析 / 里程碑 / 度量总则） |
| `README.md` | 本文件：功能一览 + 版本管理 |

### 规则索引

- **A 会话选型**：持久会话优先；一次性进程统一 `-NoLogo -NoProfile -NonInteractive`
- **B ModuleAnalysisCache 保活**：单文件路径、延迟落盘（预热后约 5s）、父目录可写、非管理员运行
- **C 显式一次导入**：模块/Add-Type 会话首导入，杜绝逐调用重复
- **D 合并调用 + 脚本文件优先**：`param` 化 .ps1 + `-File`；CWD 锚定
- **E 输出确定性**：编码/Culture/显式排序/禁易变值/显式输出格式/关进度流/关 ANSI/限幅，含 CL 沙箱替代路径
- **F LLM 前缀缓存**：同任务族同命令形状；禁易变值入命令文本；输出落在尾部且限幅
- **G DSH 沙箱专属**：ConstrainedLanguage 探测一次驻留；不依赖 %LOCALAPPDATA% 写入

## 用法

```text
# 触发 skill（ZCode 会按 description 自动触发；也可手动加载）
pwsh7-cache-friendly

# 运行自检
pwsh -NoProfile -File <skill目录>\scripts\verify-cache.ps1             # 人类可读报告，exit 0=OK / 1=WARNINGS
pwsh -NoProfile -File <skill目录>\scripts\verify-cache.ps1 -Json       # 单行 JSON（agent 解析用）
pwsh -NoProfile -File <skill目录>\scripts\verify-cache.ps1 -NoTiming   # 仅缓存检查（快路径）
pwsh -NoProfile -File <skill目录>\scripts\verify-cache.ps1 -Runs 5     # 自定义 spawn 采样数（1-20）
pwsh -NoProfile -File <skill目录>\scripts\verify-cache.ps1 -Json -SaveTo <path>  # JSON 落盘
```

兼容性：Windows PowerShell 5.1 与 PowerShell 7+ 均可运行；纯 ASCII（GBK 代码页安全）；**ConstrainedLanguage 安全**（零 CL 禁用构造，lockdown 下降级报告不崩溃）。

## 版本管理

### 0.3.2 — 2026-12-01 补丁版：稳定性 / 可控性 / 容错性 / 性能四维加固

规划先行：以 0.3.1 版本校验的实测发现为依据（culture 漂移、嵌套键序、版本头滞后、计时不可控），P0 + P1 一次落地，全量测试 13 项通过后做版本对比。

**稳定性（P0）**
- `verify-cache.ps1` 版本头对齐 0.3.2；人类可读报告的字节数去掉 `-f 'N0'` 千分位（de-DE 实测曾显示 `26.830`）——输出 culture 无关
- `measure-supplements.ps1` 内嵌 `resolution` / spawn 哈希表改 `[ordered]`——0.3.1 只修了顶层，本版全层级键序稳定（3 次重跑比对一致）
- `pwsh` PATH 解析在 5.1 分支复用 1b 的探测结果，去掉重复 `Get-Command`

**可控性（P1）**
- `verify-cache.ps1` 新增 `-SaveTo <path>`（JSON 落盘，父目录检查 + 失败降级为告警且单行输出）、`-NoTiming`（纯缓存快路径）、`-Runs N`（1–20，默认 3；中位数按样本数计算）
- 退出码语义明确进脚本头：0=OK / 1=WARNINGS（`-SaveTo` 失败亦归此类）

**容错性**
- 5.1 执行策略提示进脚本头（`-ExecutionPolicy Bypass`）；LOCALAPPDATA 早退路径统一走 `Write-Report`，`-SaveTo` 在早退路径同样可用
- 验证：CL 自约束完整 JSON、5.1 完整 16 字段、空 LOCALAPPDATA 早退、SaveTo 坏路径降级、参数范围校验——全部实测通过

**性能**
- `-NoTiming` 实测 450ms vs 完整调用 1124ms（约 60% 提速），高频缓存诊断场景可省去 3 次 spawn

### 0.3.1 — 2026-11-30 补丁版：键序漂移彻底清除 + 文档一致性

版本校验（0.3.0 自检）后执行的补丁版，延续 0.x.x SemVer。

**修复**
- `scripts/measure-supplements.ps1` `-Json` 键序漂移（与 0.3.0 在 verify-cache.ps1 修复的 ROADMAP #6 同源）：`$R` 改 `[ordered]`，3 次重跑键序逐字节一致（修前 3 次各不相同，已复现留证）
- `ROADMAP.md` 阶段 1 末尾重复的"验收（原定）"行删除
- 部署脚本（gitignored）API 路径与 remote 对齐；入库文档中的本机环境与账号细节已做泛化处理

### 0.3.0 — 2026-11-30 ROADMAP 阶段 1：pwsh7 适配修正 + 首次公开发布

- 首次公开发布；版本号自此采用 **0.x.x**（SemVer，以 SKILL.md frontmatter `version` 为准；历史版本按时间顺序保序重编号）
- 本机度量数据（`baselines/`）与本地会话元数据（`.zcode/`）不入库（.gitignore）；入库内容不含本机环境细节与账号信息

**修复**
- `-Json` 键序漂移（ROADMAP 0.2 #6）：`$report` 改 `[ordered]`——两轮基线键序程序化比对一致（16 字段定义序）；`[ordered]` 在 CL 下的可用性先行实测通过（自约束法）

**新增**
- 安装枚举与计时目标识别（ROADMAP 0.2 #3 保留部分）：`pwshInstalls`（stable/preview/Store 别名探测，VersionInfo 读版本零 spawn，SHA 截断）、`timingTarget`（计时节实际使用的 exe）、`pwshOnPath`（`Get-Command` 解析）；`pwshOnPath` 与 `timingTarget` 不一致时告警（别名遮蔽/PATH 漂移检测）
- SKILL.md frontmatter 新增 `version` 字段（0.2 #5）

**文档**
- 规则 E 新增 `$PSNativeCommandArgumentPassing`（7.3+）——原生命令参数拼接模式的会话级一致性
- 验证节：CL 安全从"构造保证"升级为"端到端实测保证"（自约束 LanguageMode 法，整脚本 CL 下 result OK / exit 0）
- README 功能一览补全（measure-supplements / baselines / ROADMAP / README 自身）
- "7-preview 与 stable 共享缓存"注记按实测纪律**撤回**：本机单安装（阶段 0 地面真值核查），无本机证据的断言不进 SKILL.md；多机器场景由 `pwshInstalls` 检测覆盖

### 0.2.1 — 2026-11-29 ROADMAP 阶段 0：基线实测落盘

**修复（先复现再修，证据见 `baselines/` 与 ROADMAP 0.2）**
- `StartupProfileData-*` 检测：`-Directory` → `-Force`——实测该实体可为**文件**形态，旧判定恒误报"未生成"（复现：旧检查 count=0 / 新检查 count=2）
- `-Json` 早退路径（LOCALAPPDATA 守卫）补填可填字段（languageMode / modulesLoaded）——经核实字段集因 `$report` 预初始化本已完整，ROADMAP 0.2 #2 描述已相应修正
- 新增发现（阶段 1 处理）：`$report` 为普通哈希表，`-Json` 输出**键序逐次漂移**（3 次基线键序各不相同），违反本 skill 自身规则 E——应改 `[ordered]`

**新增**
- `scripts/measure-supplements.ps1`：补测三组数据（默认 vs `-NoProfile` spawn 差值、双版本对比、pwsh.exe PATH 解析）
- `baselines/`：verify 基线 ×3 + 补测 JSON + `baselines/README.md` 说明（"改配置→重跑→落盘"数据落点）

**实测回写（2026-11-29，Windows + pwsh 7.x；具体环境数据见本地 baselines/，不入库）**
- `-NoProfile` spawn 中位 185–200ms（三轮），与文献值 150–250ms 吻合；默认 vs `-NoProfile` 差值 ≈0（无 profile 的机器）
- 环境事实修正：注册表与 WindowsApps 交叉核实无 7-preview / Store 别名，此前只读探测的"多份并存"为误判；部分 harness（cmd.exe）PATH 不含 pwsh，裸 `pwsh` 不可用，须绝对路径调用（SKILL.md 规则 A 已回写）

### 0.2.0 — 2026-11-29 专家级强化（可用性/稳定性/容错性/性能）

**容错性**
- 脚本全面 CL 化：移除 `[guid]::NewGuid()` 等 .NET 类型方法，改 `Get-Random` 探针名——在 ConstrainedLanguage lockdown 下可降级报告而非崩溃（此前会在其核心诊断场景中失效）
- `LOCALAPPDATA` 空/服务上下文前置守卫，优雅 exit 1
- 计时节整体 try/catch，异常降级为 warning；exe 解析改为 `$PSHOME`（Core）/`Get-Command`（5.1）双路径，找不到则跳过计时不崩溃

**稳定性**
- 计时目标 exe 解析不再依赖 `(Get-Process -Id $PID).Path` 与裸 PATH 回退
- 警告统一聚合 `$warnings`，RESULT 行含警告计数；`$warn`/`$script:warn` 混用清除

**可用性**
- 新增 `-Json` 机器可读输出模式（单行压缩 JSON，字段含 edition/languageMode/cache 状态/计时/警告数组）
- 输出标注运行 edition；5.1 运行语义明确化（计时节自动探测 pwsh7）

**性能**
- SKILL.md 新增：`$ProgressPreference='SilentlyContinue'`（Write-Progress 开销）、`$PSStyle.OutputRendering='PlainText'`、显式输出格式化（`ConvertTo-Json -Compress`/`Export-Csv`）替代宽度漂移的默认表格
- 规则 A 补 spawn 冷成本量化（约 150–250ms/次）与合并调用形态

**文档修正（随实机验证回写）**
- ModuleAnalysisCache 是**单个文件**而非目录（与 5.1 共用 `%LOCALAPPDATA%\Microsoft\Windows\PowerShell\`）
- 分析缓存**延迟落盘**：预热后需存活约 5 秒再检查/退出
- 可写性探针位置：父目录（非缓存文件内部）

### 0.1.0 — 2026-11-29 初版

- 三层缓存模型与规则 A–G 初稿
- `verify-cache.ps1` v1：缓存存在性/可写性/冷热启动计时/LanguageMode/已加载模块检查
- 实机验证（Windows + pwsh 7.x）发现缓存路径与文件形态误设，当版回写修正
