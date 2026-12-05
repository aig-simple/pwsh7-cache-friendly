# C3：输出确定性对照实验（规则 E/F 的定量验证）

本文是规则 E（输出确定性）、F（LLM 前缀缓存）的可复现实验设计。脚本：`scripts/measure-determinism.ps1`。
实测环境：Windows + pwsh 7.x，2026-12-05；`baselines/determinism-2026-12-05.json` 为落盘数据（本机数据，不入库）。

## 实验目的

规则 E/F 长期只有定性断言（"表格列宽漂移"、"易变值破坏模型复用"），没有数字。本实验在同一数据、同一逻辑上对照三种输出形态，量化各自的字节稳定性。

## 实验设计

| 组 | 输出方式 | 变量 | 预期 |
|---|---|---|---|
| A 稳定组 | `ConvertTo-Json -Compress`（显式格式，有序键，无易变字节） | 仅重复运行次数 | 字节级一致 |
| B 默认格式组 | `Format-Table \| Out-String -Width N`（N 随运行变化，模拟不同控制台宽度） | 渲染宽度 | 可能随环境漂移（本机样本内未复现，见下） |
| C 易变组 | A 的形态 + 一个 `Get-Date -Format '...fff'` 时间戳 | 每次运行一个时间戳 | 逻辑相同、字节不同 |

指标：`uniqueOutputs`（去重后不同输出数）、`stableBytes`、`minLength/maxLength/lengthSpread`、`firstSnippet`。

判定标准：
- A 组必须 `uniqueOutputs=1`（否则脚本自身违规则 E，报 WARNINGS）；
- C 组必须 `uniqueOutputs>1`（对照组按设计漂移）；
- B 组漂移与否如实记录，**不预设结论**。

## 本机实测结果（2026-12-05，5 次运行）

| 组 | uniqueOutputs | 字节稳定 | 长度范围 | 观察 |
|---|---|---|---|---|
| A 稳定 | 1 | 是 | 164..164 | 逐字节一致 ✅ |
| B 默认格式 | 1 | 是 | 441..441 | 本机样本内未漂移；列宽渲染受环境影响，但单会话固定宽度下稳定 |
| C 易变 | 3 | 否 | 211..211 | 仅一个时间戳就让 5 次输出分成 3 种 ✅ |

CL 自约束下（3 次运行）同样通过：A 稳定、C 漂移、exit 0——脚本 CL 安全。

## 结论与边界

- **已证实**：显式 JSON 输出字节级确定（A）；单个易变字节足以破坏字节一致性（C）——这正是规则 E"禁止易变值进入输出"、规则 F"别把易变值注入命令文本"的直接证据。
- **未证实（诚实记录）**：默认表格输出在本机样本内没有漂移。规则 E 原断言"Format-Table 列宽随控制台缓冲宽度漂移"是机制性推断，本机单会话未复现，不写成"实测"；B 组保留为观察项，待多机/多缓冲宽度复核（doc/roadmap.md 阶段 4）。
- **对下游成本的意义**：A 组输出可直接被下游消费（`ConvertFrom-Json`），C 组输出每次不同，下游需额外解析与归一化——但本实验只量化字节稳定性，未量化 token/工具调用成本；后者属 L3 配对实验（路线 C1），不在本实验范围。

## 复现方法

```text
pwsh -NoProfile -File scripts\measure-determinism.ps1            # 人类可读
pwsh -NoProfile -File scripts\measure-determinism.ps1 -Json -Runs 5  # 机器消费
# 落盘到 baselines/（本机数据，不入库）：
pwsh -NoProfile -File scripts\measure-determinism.ps1 -Json -Runs 5 > baselines\determinism-<date>.json
# CL 安全验证：
pwsh -NoProfile -Command "$ExecutionContext.SessionState.LanguageMode='ConstrainedLanguage'; & scripts\measure-determinism.ps1 -Json -Runs 3"
```
