# 版本更新记录 — pwsh7-cache-friendly

版本号以 `SKILL.md` frontmatter `version` 为准（0.3.0 起采用 SemVer 0.x.x）。

## 0.4.1 — 2026-12-13 文档跟进版：重构全量沉淀 + 发布保密清洗

以 0.4.0 重构成果为基线，完成落地收尾与发布前清洗：

**文档跟进（本次重构变更全量沉淀）**
- 0.4.0 重构改动全部进入文档：三层表压列说明、规则单行化（子项并入）、references 合并去重（cl-and-sandbox.md 单一真源）、反模式表瘦身逐项记录
- 新增 `doc/upgrade-report-0.4.0.md`：完整重构报告（改动前后量化、验证矩阵、修复记录、兼容性承诺、遗留建议）
- 脚本头部版本注释、README 文档结构表同步至当前结构（references 3 篇、doc 分解）

**发布保密清洗**
- 全量扫描 SKILL.md / references / doc / README：绝对路径、用户名、机器名、harness 内部地址零命中——文档全部机器无关
- 测试用例退出码断言改为沙箱感知（父目录不可写 → exit 1 为规则 G 预期行为），环境无关、可在任何机器复跑
- baselines/（度量数据）与 .zcode/（会话元数据）保持 gitignore，不入库

**验证**
- Pester 套件 4/4（含 5.1 双运行时、沙箱感知断言）
- CL 自约束端到端通过；verify-cache/determinism/supplements 三脚本 JSON 输出完整

## 0.4.0 — 2026-12-12 大胆重构版：注入面减半、文档去重、脚本瘦身

以"skill 自身要缓存友好"延续 0.3.3 思路，聚焦**可用性 / 占用 / 可复用性**：

**注入面（SKILL.md）**
- 103 行 → ~60 行、8.0KB → ~4.7KB：规则正文由"分节+嵌套列表"压为七条单行要点，信息零丢失（每条规则的所有子项并入一行）
- 三层缓存表压列（失效代价并入 L1 行，规则列直出 A–G）；反模式表去"代价"列（代价已由规则解释），9 行 → 7 行
- frontmatter description 保持原样——**触发面逐字节不变，跨版本 LLM 前缀缓存继续命中**

**文档去重（references/）**
- `cl-policy-matrix.md` + `dsh-sandbox-notes.md` → 合并为 `cl-and-sandbox.md`（两篇重叠度 ~60%：CL 矩阵、沙箱段落、排查纪律三处重复）；总篇幅 4.7KB → 4.3KB
- `l1-cache-mechanics.md` 去与 SKILL.md 重复的机制描述，只留深挖细节（8.9KB → 5.9KB）
- `determinism-experiment.md` 压缩实验结果叙述，设计表保留

**脚本瘦身（scripts/）**
- `verify-cache.ps1`：头部历史注释 30 行 → 9 行（历史移 changelog）；人类报告 20+ 次 Write-Host → 7 次分段（IO 与输出体积双降）；消除报告时重复枚举模块（模块计数字符串解析而非二次 Get-Module）
- **CLI 契约与 JSON schema 零变更**：参数集、字段名、键序、退出码语义全部保持——既有测试与基线 diff 兼容
- `measure-supplements.ps1` / `measure-determinism.ps1`：头部注释压缩、报告统一为紧凑形态；采集逻辑与 JSON 输出不变

**可复用性**
- 规则 E 的 CL 替代路径集中到 cl-and-sandbox.md 单一真源，SKILL.md 规则只引一次
- 旧 references 引用（cl-policy-matrix / dsh-sandbox-notes）在 SKILL.md/README 中全部改指新合并文件，无悬空链接

## 0.3.3 — 2026-12-05 补丁版：文本拆层（A3）+ 输出确定性对照实验（C3）

以"skill 自身也要缓存友好"为出发点：把易变内容移出注入文本，把长期定性断言变成可复现对照实验。

**A3 文本拆层**
- `SKILL.md` 瘦身为稳定 bootstrap：规则 A–G 主干 + 反模式速查 + 按需路由表；版本相关数字、实测值、CL 长段移入 `references/`
- 新增 `references/` 四篇：`l1-cache-mechanics.md`（冷启动量化/缓存预热/安装枚举/CL 实测）、`cl-policy-matrix.md`（CL 策略矩阵，单机观察标注）、`dsh-sandbox-notes.md`（沙箱机制/0xC0000142/扩展点）、`determinism-experiment.md`（C3 实验设计与结果）
- 触发面 description 与规则编号保持不变，保证跨版本前缀稳定；版本号只在 frontmatter 出现，正文不再随版本漂移

**C3 确定性对照实验**
- 新增 `scripts/measure-determinism.ps1`：同一数据对照显式 JSON / 默认表格 / 含时间戳三种形态的字节稳定性；CL 安全（自约束下 exit 0）
- 本机实测（5 次）：显式 JSON 字节一致（uniqueOutputs=1）；单个时间戳使输出分成 3 种（uniqueOutputs=3）——直接证实规则 E/F 的易变值断言
- 诚实边界：默认表格输出在本机单会话样本内未漂移，不写成"实测漂移"；机制性推断标注待多机复核

**文档结构重组**
- README 聚焦项目功能与效果；版本记录迁入本文件，发展路线迁至 `doc/roadmap.md`
- 版本记录与规划文档拆分，减少注入文本中的版本/规划噪声

## 0.3.2 — 2026-12-01 补丁版：稳定性 / 可控性 / 容错性 / 性能四维加固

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

## 0.3.1 — 2026-11-30 补丁版：键序漂移彻底清除 + 文档一致性

版本校验（0.3.0 自检）后执行的补丁版，延续 0.x.x SemVer。

**修复**
- `scripts/measure-supplements.ps1` `-Json` 键序漂移（与 0.3.0 在 verify-cache.ps1 修复的 roadmap #6 同源）：`$R` 改 `[ordered]`，3 次重跑键序逐字节一致（修前 3 次各不相同，已复现留证）
- `ROADMAP` 阶段 1 末尾重复的"验收（原定）"行删除
- 部署脚本（gitignored）API 路径与 remote 对齐；入库文档中的本机环境与账号细节已做泛化处理

## 0.3.0 — 2026-11-30 roadmap 阶段 1：pwsh7 适配修正 + 首次公开发布

- 首次公开发布；版本号自此采用 **0.x.x**（SemVer，以 SKILL.md frontmatter `version` 为准；历史版本按时间顺序保序重编号）
- 本机度量数据（`baselines/`）与本地会话元数据（`.zcode/`）不入库（.gitignore）；入库内容不含本机环境细节与账号信息

**修复**
- `-Json` 键序漂移（roadmap 0.2 #6）：`$report` 改 `[ordered]`——两轮基线键序程序化比对一致（16 字段定义序）；`[ordered]` 在 CL 下的可用性先行实测通过（自约束法）

**新增**
- 安装枚举与计时目标识别（roadmap 0.2 #3 保留部分）：`pwshInstalls`（stable/preview/Store 别名探测，VersionInfo 读版本零 spawn，SHA 截断）、`timingTarget`（计时节实际使用的 exe）、`pwshOnPath`（`Get-Command` 解析）；`pwshOnPath` 与 `timingTarget` 不一致时告警（别名遮蔽/PATH 漂移检测）
- SKILL.md frontmatter 新增 `version` 字段（roadmap 0.2 #5）

**文档**
- 规则 E 新增 `$PSNativeCommandArgumentPassing`（7.3+）——原生命令参数拼接模式的会话级一致性
- 验证节：CL 安全从"构造保证"升级为"端到端实测保证"（自约束 LanguageMode 法，整脚本 CL 下 result OK / exit 0）
- README 功能一览补全（measure-supplements / baselines / roadmap / README 自身）
- "7-preview 与 stable 共享缓存"注记按实测纪律**撤回**：本机单安装（阶段 0 地面真值核查），无本机证据的断言不进 SKILL.md；多机器场景由 `pwshInstalls` 检测覆盖

## 0.2.1 — 2026-11-29 roadmap 阶段 0：基线实测落盘

**修复（先复现再修，证据见 `baselines/` 与 roadmap 0.2）**
- `StartupProfileData-*` 检测：`-Directory` → `-Force`——实测该实体可为**文件**形态，旧判定恒误报"未生成"（复现：旧检查 count=0 / 新检查 count=2）
- `-Json` 早退路径（LOCALAPPDATA 守卫）补填可填字段（languageMode / modulesLoaded）——经核实字段集因 `$report` 预初始化本已完整，roadmap 0.2 #2 描述已相应修正
- 新增发现（阶段 1 处理）：`$report` 为普通哈希表，`-Json` 输出**键序逐次漂移**（3 次基线键序各不相同），违反本 skill 自身规则 E——应改 `[ordered]`

**新增**
- `scripts/measure-supplements.ps1`：补测三组数据（默认 vs `-NoProfile` spawn 差值、双版本对比、pwsh.exe PATH 解析）
- `baselines/`：verify 基线 ×3 + 补测 JSON + `baselines/README.md` 说明（"改配置→重跑→落盘"数据落点）

**实测回写（2026-11-29，Windows + pwsh 7.x；具体环境数据见本地 baselines/，不入库）**
- `-NoProfile` spawn 中位 185–200ms（三轮），与文献值 150–250ms 吻合；默认 vs `-NoProfile` 差值 ≈0（无 profile 的机器）
- 环境事实修正：注册表与 WindowsApps 交叉核实无 7-preview / Store 别名，此前只读探测的"多份并存"为误判；部分 harness（cmd.exe）PATH 不含 pwsh，裸 `pwsh` 不可用，须绝对路径调用（SKILL.md 规则 A 已回写）

## 0.2.0 — 2026-11-29 专家级强化（可用性/稳定性/容错性/性能）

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
- SKILL.md 新增：`$ProgressPreference='SilentlyContinue'`（Write-Progress 开销）、`PSStyle.OutputRendering='PlainText'`、显式输出格式化（`ConvertTo-Json -Compress`/`Export-Csv`）替代宽度漂移的默认表格
- 规则 A 补 spawn 冷成本量化（约 150–250ms/次）与合并调用形态

**文档修正（随实机验证回写）**
- ModuleAnalysisCache 是**单个文件**而非目录（与 5.1 共用 `%LOCALAPPDATA%\Microsoft\Windows\PowerShell\`）
- 分析缓存**延迟落盘**：预热后需存活约 5 秒再检查/退出
- 可写性探针位置：父目录（非缓存文件内部）

## 0.1.0 — 2026-11-29 初版

- 三层缓存模型与规则 A–G 初稿
- `verify-cache.ps1` v1：缓存存在性/可写性/冷热启动计时/LanguageMode/已加载模块检查
- 实机验证（Windows + pwsh 7.x）发现缓存路径与文件形态误设，当版回写修正