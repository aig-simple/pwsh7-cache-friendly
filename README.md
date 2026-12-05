# pwsh7-cache-friendly

面向 agent 环境（ZCode / DSH）的 pwsh7 缓存友好调用规范与自检工具。
目标：提高使用 pwsh7 时的**缓存命中概率**——进程冷启动缓存、会话状态驻留、LLM 前缀缓存三层全覆盖。

## 效果一览

| 层 | 目标手段 | 效果指标（实测环境见 references/） |
|---|---|---|
| L1 进程级 | 持久会话选型 + ModuleAnalysisCache 保活 | 冷 spawn 中位 185–200ms（文献参考 150–250ms）；3 条独立 spawn ≈0.6s 启动税 → 合并调用归零 |
| L2 会话级 | 显式一次导入 + 会话驻留 | 模块查找/分析/编译只发生一次，逐调用重复导入归零 |
| L3 LLM 前缀 | 调用形状稳定 + 输出确定性 | 显式 JSON 输出字节级一致；单个易变时间戳即破坏一致性——对照实验见 `references/determinism-experiment.md` |

## 功能一览

| 组成 | 说明 |
|---|---|
| `SKILL.md` | 三层缓存模型（L1 进程级 / L2 会话级 / L3 LLM 前缀）+ 规则 A–G + 反模式速查表（稳定主干与路由表） |
| `scripts/verify-cache.ps1` | 缓存状态自检：ModuleAnalysisCache（单文件，与 5.1 共用）、StartupProfileData-*、父目录可写探针、冷/热 spawn 计时（3 次取中位）、LanguageMode、pwsh 安装枚举/PATH 解析/计时目标、会话已加载模块；`-Json` 为 ordered schema（键序稳定） |
| `scripts/measure-supplements.ps1` | 补测三组：默认 vs `-NoProfile` spawn 差值、双版本 spawn 对比、pwsh.exe PATH 解析顺序（where.exe/Get-Command） |
| `scripts/measure-determinism.ps1` | 对照实验：显式 JSON / 默认表格 / 含易变时间戳三种输出形态的字节稳定性量化 |
| `references/` | 按需细节层：L1 缓存机制、CL 策略矩阵、DSH 沙箱笔记、确定性对照实验；SKILL.md 只留稳定主干与路由表 |
| `doc/` | 项目文档：版本更新记录（changelog）+ 发展路线（roadmap） |
| `baselines/` | "改配置→重跑→落盘"度量数据落点（基线 JSON + 基线摘要 + 重测方法）；**本机度量数据，不入库**（.gitignore 排除） |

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

## 文档结构

| 文档 | 定位 |
|---|---|
| `SKILL.md` | 稳定主干：规则 A–G + 反模式速查 + 按需路由 |
| `references/` | 按需细节：机制深潜、策略矩阵、实验设计 |
| `doc/changelog.md` | 版本更新记录（0.1.0 → 当前） |
| `doc/roadmap.md` | 五阶段发展路线与度量总则 |