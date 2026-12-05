# DSH 沙箱笔记：0xC0000142 与 %LOCALAPPDATA% 写入机制

SKILL.md 规则 G 的背景材料。错误码与机制来自本机观察，跨版本复核见 doc/roadmap.md 阶段 4。

## 0xC0000142 类问题

受限令牌下进程初始化失败（0xC0000142）与缓存目录写入失败同源：agent 若运行在写不进 `%LOCALAPPDATA%` 的令牌下，pwsh 的 ModuleAnalysisCache / StartupProfileData 写入失败，等于每次冷启动重新分析全部模块。前提：用非管理员身份、具备正常用户目录写权限的令牌运行 agent。

## 沙箱模式与 LanguageMode

- read-only / workspace-write 模式下 pwsh 进入 ConstrainedLanguage；策略探测有成本。
- 持久会话让探测只发生一次；一次性进程每次重新探测。
- 首条受限命令慢是 ACL 物化目录树所致，不是缓存失效——不要为提速反复放宽沙箱。

## 缓存写入在沙箱中的表现

- `%LOCALAPPDATA%` / HKCU 写入在沙箱内被拒，`ModuleAnalysisCache` 的父目录可写性探针返回 false。
- `verify-cache.ps1` 会给出 `cache parent dir not writable` 告警，这是**预期行为**，不是缺陷；非沙箱环境下基线记录为 true。
- 沙箱内规则 B 的缓存必然 miss，靠 L2 会话驻留（已导入模块、编码设置、变量/函数）补偿。

## 告警排查纪律

读到 WARNINGS 时按 L1→L2 顺序排查：
1. **L1**：运行令牌/权限（缓存目录是否可写、是否非管理员）；
2. **L2**：会话形态（是否每次新进程、是否重复导入模块）。

**不要用放宽沙箱来"修"警告**——那会让 agent 获得超出任务需要的权限，且掩盖真实的调用形态问题。

## 平台抓手（DSH 事实，随版本变化需复核）

- 持久 pwsh 工具 `@deepseek-ai/dsh-tool-pwsh-persistent`：保持 cwd/env/函数/后台作业，是规则 A 的实际杠杆；超时或退出即重置。
- 会话日志是唯一真源；插件状态须派生自事件，不要自建新事件类型。
- 扩展点强度从弱到强：`tools.restrict()` < `tools.guard()` < waterfall 监听 < `system-prompt/assemble`——用够用的最弱机制。
