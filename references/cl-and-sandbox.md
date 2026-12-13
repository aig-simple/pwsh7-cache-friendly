# ConstrainedLanguage 与沙箱参考

CL 策略矩阵 + DSH 沙箱机制（原 cl-policy-matrix.md 与 dsh-sandbox-notes.md 合并，消除重叠）。**单机观察，标注待多机复核。**

## 策略来源与实测

| 来源 | 效果 | 状态 |
|---|---|---|
| AppLocker / WDAC 系统级 lockdown | pwsh 进入 ConstrainedLanguage | 机制性结论，本机未部署 |
| 系统环境变量 `__PSLockdownPolicy` | 启动时读取可进 CL | **进程级设置不生效**（5.1/7.x 实测维持 FullLanguage）——须在启动前设置 |
| 会话内自约束 `$ExecutionContext.SessionState.LanguageMode='ConstrainedLanguage'` | 立即进 CL | **生效**（pwsh 7 实测，5.1 待复核） |

## CL 下可用 / 禁用构造

- 可用：`[ordered]` 哈希表（JSON 键序稳定依赖此点）、`VersionInfo` 属性访问（安装枚举依赖）、`[math]::Round`、cmdlet、类型转换
- 禁用：.NET 类型方法（`[guid]::NewGuid()`）→ 探针名用 `Get-Random`；CL 下不能设 `CurrentCulture` → 日期用 `Get-Date -Format`、数值先 Round 再转字符串，禁区域依赖的 `-f 'N2'`；`$PSStyle.OutputRendering` 受限则跳过（重定向输出默认已无 ANSI）
- 7.7-rc 起 CL 对非核心类型 NoteProperty 赋值保护增强——升级 7.7 后复查本表

## 验证手法（可复用于任意脚本）

```powershell
$ExecutionContext.SessionState.LanguageMode='ConstrainedLanguage'
& .\scripts\verify-cache.ps1 -Json   # 应输出完整 JSON，result OK / exit 0
```

`verify-cache.ps1` 已用此法端到端实测通过（CL 安全从构造保证升级为实测保证）。

## DSH 沙箱事实

- read-only / workspace-write 下 pwsh 进 ConstrainedLanguage；策略探测有成本，持久会话让探测只发生一次（呼应规则 A）
- 沙箱内 `%LOCALAPPDATA%`/HKCU 写入被拒：规则 B 必然 miss，`cacheParentWritable=false` 告警是**预期行为**——靠 L2 会话驻留补偿，**不要用放宽沙箱修警告**
- 首条受限命令慢是 ACL 物化目录树所致，不是缓存失效
- 0xC0000142（受限令牌进程初始化失败）与缓存目录写入失败同源：写不进 `%LOCALAPPDATA%` 的令牌下 pwsh 每次冷启动重新分析全部模块
- 扩展点强度从弱到强：`tools.restrict()` < `tools.guard()` < waterfall 监听 < `system-prompt/assemble`——用够用的最弱机制；会话日志是唯一真源，插件状态派生自事件
- 持久 pwsh 工具 `@deepseek-ai/dsh-tool-pwsh-persistent`：保持 cwd/env/函数/后台作业（规则 A 实际杠杆）；超时或退出即重置

## 排查纪律

WARNINGS 按 L1→L2：① 运行令牌/权限（缓存目录可写、是否非管理员）→ ② 会话形态（是否每命令新进程、是否重复导入模块）。