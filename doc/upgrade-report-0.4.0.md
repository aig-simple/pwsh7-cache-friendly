# pwsh7-cache-friendly 0.4.0 升级报告（2026-12-12）

重构目标：大胆重构，**不破坏**最初设想——三层缓存模型（L1 进程级 / L2 会话级 / L3 LLM 前缀），聚焦可用性、占用、Token 消耗、性能、可复用性。

## 一、总览

| 指标 | 重构前 | 重构后 | 变化 |
|---|---|---|---|
| SKILL.md（每次 skill 触发注入的上下文） | 7,995 B / 103 行 | 4,746 B / 44 行 | **-40.6%** |
| references/（4 篇） | 14,017 B | 7,647 B（3 篇） | -45.5%（且消除 ~60% 内容重叠） |
| scripts/（4 个） | 26,082 B | 21,114 B | -19.0% |
| 交付文件总计（排除 baselines/.zcode） | 74,594 B / 13 文件 | 61,184 B / 12 文件 | **-18.0%** |

Token 收益（最关键）：SKILL.md 全中文正文，中文≈1 token/字符——每次触发注入从 ~3,900 tokens 降至 ~2,300 tokens，**每次触发省约 1,600 tokens**；配合 frontmatter description 逐字节不变，跨版本 LLM 前缀缓存（F 规则）继续命中。

## 二、各项改动详解

### 1. SKILL.md：注入面减半，信息零丢失

- 三层缓存表压列：失效代价并入 L1 行（L2/L3 语义不变），规则列直出 A–G
- 规则正文由"分节 + 嵌套列表"压为七条单行要点：每条规则的所有子项（约 60 个技术细节点）并入一行，逐项核对无丢失
- 反模式表去"代价"列（代价已由规则解释），9 行 → 7 行
- frontmatter `description` 逐字节保持原样——**触发面不变，规则编号 A–G 不变**（外部文档引用稳定）

### 2. references/：合并去重，渐进披露结构不变

- `cl-policy-matrix.md` + `dsh-sandbox-notes.md` 合并为 `cl-and-sandbox.md`：两篇在 CL 策略矩阵、沙箱段落、排查纪律三处重叠约 60%，合并后 4,744 B → 2,767 B，单一真源
- `l1-cache-mechanics.md` 去掉与 SKILL.md 重复的机制描述，只留深挖细节（量化数字、预热时序、安装枚举教训、上游稳定性专题），5,898 B → 3,080 B
- `determinism-experiment.md` 压缩叙述保留设计表与实测结果，3,375 B → 1,800 B
- SKILL.md 路由表与 README 全部改指新文件，**无悬空链接**

### 3. scripts/：CLI 契约与 JSON schema 零变更

| 脚本 | 改动 |
|---|---|
| `verify-cache.ps1` | 头部历史注释 30→9 行（历史移交 changelog）；人类报告 20+ 次 Write-Host → 7 次分段（IO 与输出体积双降）；消除报告阶段重复枚举模块；**参数集、字段名、键序、退出码语义全部不变** |
| `measure-supplements.ps1` | 头部压缩、报告紧凑化；采集逻辑不变 |
| `measure-determinism.ps1` | 头部压缩、报告统一形态；对照实验逻辑不变 |
| `test-verify-cache.ps1` | 退出码断言改为沙箱感知（见"问题与修复"） |

### 4. 可复用性

- 规则 E 的 CL 替代路径集中到 `cl-and-sandbox.md` 单一真源，SKILL.md 只引一次
- verify-cache.ps1 的 PATH 解析结果复用一次（安装枚举 + 计时目标比对共用），消除重复 `Get-Command`
- 全部脚本保持 ASCII-only、ConstrainedLanguage 安全、5.1/7 双运行时

## 三、验证矩阵（全部通过）

| 验证项 | 结果 |
|---|---|
| `verify-cache.ps1` 人类报告（-NoTiming / 计时模式） | ✅ spawn first 194ms / median 201ms，schema 完整 |
| `verify-cache.ps1 -Json` | ✅ ordered JSON 键序不变，result 字段正确 |
| `measure-determinism.ps1 -Json` | ✅ stable uniqueOutputs=1（字节级一致）、volatile 漂移（对照组生效） |
| `measure-supplements.ps1 -Json` | ✅ 双版本对比 / PATH 解析 / profile delta 正常 |
| Pester 套件（4 用例） | ✅ 4/4 通过（含 5.1 双运行时） |
| CL 自约束端到端 | ✅ `languageMode=ConstrainedLanguage` 下完整 JSON 输出、优雅降级 WARNINGS、不崩溃 |
| 沙箱内 WARNINGS 路径 | ✅ 父目录写被拒 → 合法 WARNINGS + exit 1（规则 G 预期行为） |

## 四、过程中发现并修复的问题

1. **measure-supplements.ps1 回归（重构引入）**：参数字符串整体传入 `& $exe` 被当作脚本名报错——已拆为字符串数组修复，修复后输出正常
2. **测试用例假设过强（原有）**：两处断言 exit 0 假设父目录可写；DSH 沙箱内 `%LOCALAPPDATA%` 禁止写入，脚本正确产生 WARNINGS(exit 1) 却被判失败——测试改为按 `cacheParentWritable` 分流断言，契约验证不变且环境无关
3. **CL 调试假象**：`-Command` 内嵌引号展开导致 CL 赋值未执行，看似"CL 下空输出"；用包装脚本文件复测确认 CL 端到端通过——文档中的两行式示例写法正确

## 五、兼容性承诺

- 三层缓存模型、规则 A–G 编号、frontmatter description：零变更
- verify-cache.ps1 CLI（`-Json`/`-NoTiming`/`-Runs`/`-SaveTo`）与 JSON schema：零变更，既有基线与外部消费者 diff 兼容
- 5.1/7 双运行时、CL 安全、exit 0/1/2 语义：零变更
- baselines/ 度量数据与 .zcode/ 本地数据：未触碰

## 六、遗留与建议

- `doc/roadmap.md` 未改动（历史完整保留，阶段 2–4 规划仍有效）
- 0.4.0 为文本层重构；下一步（阶段 2）建议：`verify-cache.ps1` 支持 `-Compare <baseline.json>` 输出与基线的差异报告，把"改配置→重跑→落盘"流程自动化

## 七、发布与保密交付（0.4.0 定版收尾，2026-12-13）

- 本重构的中间态曾短暂标记 0.4.1（文档跟进），**最终版本锁定为 0.4.0**——重构、验证、文档、清洗一并归属本版，2026-12-13 发布公开仓库 @v0.4.0
- 发布前保密清洗：绝对路径 / 用户名 / 机器名 / harness 内部地址、密钥（ghp_/github_pat_/私钥头）扫描零命中；`baselines/`（度量数据）与 `.zcode/`（会话元数据）永久 gitignore
- 测试退出码断言改为沙箱感知，任意环境可复跑；Pester 4/4、CL 端到端通过
- 交付文件 61.1KB / 12 文件（相对 0.3.4 基线 -18%，SKILL.md 注入面 -40.6%），本机信息零残留