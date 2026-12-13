# 输出确定性对照实验（规则 E/F 的定量验证）

脚本 `scripts/measure-determinism.ps1`；本机实测 2026-12-05（5 次），数据在 `baselines/determinism-2026-12-05.json`（不入库）。

## 设计

同一数据、同一逻辑，对照三种输出形态：

| 组 | 输出方式 | 判定 |
|---|---|---|
| A 稳定 | `ConvertTo-Json -Compress`（显式格式、有序键、无易变字节） | 必须 `uniqueOutputs=1`，否则脚本自身违规则 E |
| B 默认格式 | `Format-Table \| Out-String -Width N`（N 跨运行变化） | 如实记录，不预设结论 |
| C 易变 | A 形态 + `Get-Date -Format '...fff'` 时间戳 | 必须 `uniqueOutputs>1`（对照组按设计漂移） |

指标：`uniqueOutputs`、`stableBytes`、长度范围、`firstSnippet`。

## 实测结果（5 次）

| 组 | uniqueOutputs | 字节稳定 | 长度范围 |
|---|---|---|---|
| A 稳定 | 1 | 是 | 164..164 |
| B 默认格式 | 1 | 是 | 441..441 |
| C 易变 | 3 | 否 | 211..211 |

CL 自约束下 3 次同样通过（A 稳定、C 漂移、exit 0）——脚本 CL 安全。

## 结论与边界

- **已证实**：显式 JSON 字节级确定；单个易变字节即破坏一致——直接证实规则 E"禁易变值入输出"、F"禁易变值入命令文本"
- **未证实（诚实记录）**：默认表格在本机单会话样本内未漂移——原断言"列宽随缓冲宽度漂移"是机制推断，待多机复核
- 本实验只量化字节稳定性；token/工具调用成本属 L3 配对实验，未在本范围

## 复现

```powershell
pwsh -NoProfile -File scripts\measure-determinism.ps1 -Json -Runs 5
# CL 安全验证：
pwsh -NoProfile -Command "$ExecutionContext.SessionState.LanguageMode='ConstrainedLanguage'; & scripts\measure-determinism.ps1 -Json -Runs 3"
```