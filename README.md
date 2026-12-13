# pwsh7-cache-friendly

面向 agent 环境（ZCode / DSH）的 pwsh7 缓存友好调用规范与自检工具。
目标：提高使用 pwsh7 时的**缓存命中概率**——进程冷启动缓存、会话状态驻留、LLM 前缀缓存三层全覆盖。

## 效果一览

| 层 | 目标手段 | 效果指标（实测环境见 references/） |
|---|---|---|
| L1 进程级 | 持久会话选型 + ModuleAnalysisCache 保活 | 冷 spawn 中位 185–211ms（文献参考 150–250ms）；3 条独立 spawn ≈0.6s 启动税 → 合并调用归零 |
| L2 会话级 | 显式一次导入 + 会话驻留 | 模块查找/分析/编译只发生一次，逐调用重复导入归零 |
| L3 LLM 前缀 | 调用形状稳定 + 输出确定性 | 显式 JSON 输出字节级一致；单个易变时间戳即破坏一致性——见 `references/determinism-experiment.md` |

## 组成

| 组成 | 说明 |
|---|---|
| `SKILL.md` | 稳定主干：三层缓存模型 + 规则 A–G + 反模式速查 + 验证入口（trigger 时全量注入，已压缩至最小可执行形态） |
| `scripts/verify-cache.ps1` | 缓存状态自检：ModuleAnalysisCache、StartupProfileData-*、父目录可写探针、冷/热 spawn 计时、LanguageMode、pwsh 安装枚举/PATH 解析、已加载模块；`-Json` 为 ordered schema（键序稳定）；5.1+7 双运行时、CL 安全 |
| `scripts/measure-supplements.ps1` | 补测：默认 vs `-NoProfile` spawn 差值、双版本对比、pwsh.exe PATH 解析（绝对目标，不依赖 harness PATH） |
| `scripts/measure-determinism.ps1` | 确定性对照实验：显式 JSON / 默认表格 / 含时间戳三种输出形态的字节稳定性量化 |
| `references/` | 按需细节层（渐进披露）：L1 机制、CL+沙箱合并参考、确定性实验——SKILL.md 不重复其内容 |
| `doc/` | changelog（版本记录）+ roadmap（演进路线，已完成阶段归档） |
| `baselines/` | "改配置→重跑→落盘"度量数据落点；**本机数据，不入库**（.gitignore） |

## 用法

```text
# 触发 skill（ZCode/DSH 会按 description 自动触发；或手动加载）
pwsh7-cache-friendly

# 自检
pwsh -NoProfile -File <skill目录>\scripts\verify-cache.ps1              # 人类可读报告，exit 0=OK / 1=WARNINGS
pwsh -NoProfile -File <skill目录>\scripts\verify-cache.ps1 -Json        # 单行 JSON（agent 解析用）
pwsh -NoProfile -File <skill目录>\scripts\verify-cache.ps1 -NoTiming    # 仅缓存检查（快路径）
pwsh -NoProfile -File <skill目录>\scripts\verify-cache.ps1 -Runs 5      # 自定义 spawn 采样数（1-20）
pwsh -NoProfile -File <skill目录>\scripts\verify-cache.ps1 -Json -SaveTo <path>   # JSON 落盘

# 测试（CL 自约束 + 5.1 双运行时 + JSON 契约）
pwsh -NoProfile -File <skill目录>\scripts\test-verify-cache.ps1
```

兼容性：Windows PowerShell 5.1 与 PowerShell 7+ 均可运行；**ConstrainedLanguage 安全**（零 CL 禁用构造，lockdown 下降级报告不崩溃；自约束法端到端实测通过）。

## 文档结构

| 文档 | 定位 |
|---|---|
| `SKILL.md` | 稳定主干：规则 A–G + 反模式速查 + 验证入口，最小注入面 |
| `references/` | 按需细节：机制深潜、CL+沙箱参考、实验设计 |
| `doc/changelog.md` | 版本更新记录（0.1.0 → 当前） |
| `doc/roadmap.md` | 演进路线（阶段 0–1 已完成归档，阶段 2–4 规划） |