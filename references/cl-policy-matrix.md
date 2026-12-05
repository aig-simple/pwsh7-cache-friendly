# ConstrainedLanguage 策略矩阵

SKILL.md 规则 G 的背景材料。**本表为单机观察，待多机复核（doc/roadmap.md 阶段 4）**——不要当成跨环境通用断言。

## 策略来源与实测结论

| 来源 | 效果 | 实测状态 |
|---|---|---|
| AppLocker | 系统级 lockdown 时 pwsh 进入 ConstrainedLanguage | 机制性结论；本机未部署域策略，未直接验证 |
| WDAC | 同上 | 机制性结论；本机未部署，未直接验证 |
| 系统环境变量 `__PSLockdownPolicy` | 进程启动时读取可进入 CL | **进程级设置不生效**（实测 5.1/7.x 维持 FullLanguage）——只有启动前已存在于环境中的设置有效 |
| 会话内自约束 `$ExecutionContext.SessionState.LanguageMode='ConstrainedLanguage'` | 立即进入 CL | **生效**（pwsh 7 实测）；5.1 亦生效（待复核） |

## 为什么进程级设置无效

`__PSLockdownPolicy` 在 pwsh 进程初始化时读取；进程启动后再设置该环境变量，对已运行的进程无影响。系统级/用户级环境变量需在**启动 pwsh 之前**设置，或用会话内自约束替代。

## CL 下的可用构造（实测允许）

- `[ordered]` 哈希表（本 skill 0.3.0 的 JSON 键序修复依赖此点）
- `VersionInfo` 属性访问（安装枚举依赖此点）
- `[math]::Round`、cmdlet、类型转换等 cmdlet 级操作

## CL 下的禁用构造 / 替代路径

- .NET 类型方法（如 `[guid]::NewGuid()`）被禁 → 用 `Get-Random` 生成探针名
- `[System.Threading.Thread]::CurrentThread.CurrentCulture` 赋值在 CL 下不可用 → 日期用 `Get-Date -Format`，数值先 `[math]::Round` 再输出字符串，禁用依赖区域的 `-f 'N2'` 千分位/货币格式
- `$PSStyle.OutputRendering` 在 CL 下受限则跳过——重定向输出默认已无 ANSI

## 验证方法

```powershell
$ExecutionContext.SessionState.LanguageMode='ConstrainedLanguage'
& .\scripts\verify-cache.ps1 -Json   # 自约束下整脚本应输出完整 JSON，result OK / exit 0
```

该手法可用于验证任意脚本的 CL 安全性；本 skill 的 `verify-cache.ps1` 已用此法端到端实测通过。

## 沙箱与 CL 的关系

DSH read-only / workspace-write 模式下 pwsh 会进入 ConstrainedLanguage；策略探测有成本，持久会话让探测只发生一次（呼应规则 A）。沙箱内 `%LOCALAPPDATA%` / HKCU 写入被拒，依赖这些位置的缓存机制必然 miss——靠 L2 会话驻留补偿。首条受限命令慢是 ACL 物化目录树所致，不是缓存失效；不要为提速反复放宽沙箱。
