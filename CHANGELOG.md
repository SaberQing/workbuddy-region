# Changelog

本项目遵循 [Semantic Versioning](https://semver.org/lang/zh-CN/)。

## 未发布

### 破坏性变更

- `region-delta.mjs` 不再导出 `FEATURE_REFERENCE`，也不再写任何 `productFeatures` 键。
  实测云端 `/v3/config` 会下发 142 个键并覆盖本地那份（本地 131 个、70 个取值不同），
  写本地纯属噪音。切区后功能开关以服务端为准。

### 新增

- 支持 WorkBuddy 5.12.x 的 `versions/<版本号>/resources` 布局，多版本共存时取最高版本
- 自动探测补上 `Program Files (x86)`、`%LOCALAPPDATA%\\Programs` 与 `WorkBuddy*` 通配
- 探测不到安装目录时，交互式终端直接询问路径（可粘贴，自动清引号 / `\\\\?\\` 前缀 / 尾部反斜杠）
- `-AppDir` 现在接受安装根、`versions/<ver>`、`cli` 目录或 `product.json` 本身
- 新增 `-CfgDir` 参数，可显式钉死配置目录（测试隔离必需）
- `doctor.mjs` 改为并排显示「本地 vs 云端」的开关实际值，两侧不一致时标注
- `merge-models.mjs` —— 切换时用云端下发的模型清单覆盖配置档的 `models`（配置档的模型属于派生它的那个区域，换区后模型名在目标服务端可能不存在）

### 已修复

- `switch.ps1` 的进程检查漏了 5.12.x 的 `WorkBuddy-app`，应用还在跑却报「进程已全部退出」
- `switch.ps1` 备份与写入提示重复拼接文件名，显示成 `product.json.bak-product.json.bak-…`
- 配置目录推导只看 `dataFolderName`，在 5.12.3 上找不到真实缓存目录
- `menu.ps1` 启动应用后轮询进程只匹配旧名 `WorkBuddyAI`，5.12.x 上程序已起来却提示「6 秒内没等到」
- 切到国际版后选模型一直「思考中」：配置档带的是国内版 58 个模型名，而国际版云端只有 35 个（没有 `deepseek-v4-pro`）。现在切换时按目标 `endpoint` 从 `cache/acc-product-config-v3-*.json` 取云端清单覆盖

## [1.0.0] — 2026-12-04

首个公开版本。基于 WorkBuddy 5.11.7.44923190（Windows x64）实测。

### 新增

- `region-delta.mjs` —— 区域差异表。把两版的全部差异收敛成「6 组字段 + 22 个布尔开关」，不含任何原始配置。
- `build-profiles.mjs` —— 从用户本机 `product.json` 现场生成两份区域配置档，支持自动探测安装位置、`--check` 只读模式、`--models-from` 合并模型清单。
- `switch.ps1` —— 命令行切换，含进程检查、配置校验、备份、原子写入、清缓存、同步更新端点、回读生效值。
- `switch-menu.cmd` + `menu.ps1` —— 交互式菜单，六层防呆。
- `doctor.mjs` —— 只读体检，覆盖区域自洽性、更新链、手机连接门控、登录态、备份卫生。
- `tools/verify.mjs` —— 仓库自检：`.ps1` 的 BOM、`.mjs` 语法、入口脚本编码、硬编码路径、`.gitignore` 是否护住版权文件。
- `locale.ps1` —— 界面文案表（148 个 key × 中英两套）。首次打开菜单时询问一次语言，存进 `lang.txt`（已 gitignore）；菜单内按 `L` 随时切换，`-Lang zh|en` 可对单条命令临时覆盖。`switch.ps1` 在没有 `lang.txt` 时默认中文，避免命令行阻塞在提问上。

### 已修复

- **两个 `.ps1` 缺 UTF-8 BOM，PowerShell 5.1 下完全跑不起来。** PowerShell 5.1 读无 BOM 的 UTF-8 文件时按系统 ANSI 代码页解释，中文变乱码（`$NameCn = @{ cn = '鍥藉唴鐗?`），语法直接报错。而 `switch-menu.cmd` 恰好写了「没装 pwsh 就回退 powershell 5.1」的路径，等于没装 pwsh 的用户双击必崩。已补 BOM，并在 `tools/verify.mjs` 里加了检查防止回退。
- **未安装 / 路径错误 / 配置档异常的报错不友好。** 原来直接抛英文短语加 PowerShell 或 Node 原始堆栈，例如 `missing: D:\nope\resources\...`、`profile is not valid JSON`、`Node.js v24.14.1` 后跟 `ENOENT`。现在统一为中文说明加下一步动作：未安装时列出查过的全部路径和安装目录特征，配置档缺失时给出重新生成命令，`product.json` 损坏时给出从备份恢复的命令。
- **`--models-from` 的三种异常没有处理。** 文件不存在、不是合法 JSON 会抛原始堆栈；文件里没有 `models` 数组只有一行含糊提示。现在分别报「文件不存在」「不是合法的 JSON」「可以直接传一份 product.json 或字符串数组」。
- **关窗口会连带结束 WorkBuddy。** PowerShell 7 的 `Start-Process` 默认 `UseShellExecute=$false`，子进程继承 cmd 的控制台 Job，窗口关闭时整组被 `TerminateJobObject` 终结。改用 `explorer.exe` 传绝对路径拉起（失败兜底 WMI `Win32_Process.Create`），菜单拉起后即退出，不再驻留。
- **`switch -Regex` 空模式匹配一切。** `''` 会命中任何输入，导致 `default` 分支永不执行。改为 `'^\s*$'`。
- **stdin EOF 导致死循环。** `Read-Host` 在非交互输入下返回 `$null`，`.Trim()` 抛错后循环回到顶部反复读 EOF。改为先判空再退出。
- **`Clear-Host` 在重定向环境抛错。** 无句柄时报 `设置"CursorPosition"时出现异常`，包进 `try/catch`。

- **桌面快捷方式一直显示 cmd 的图标，重启也不变。** `assets/icon.ico` 的 7 个条目全部用 PNG 编码。Windows Shell 只对 256×256 接受 PNG，16–128 等小尺寸必须是 32 位 BMP（DIB），否则资源管理器取 48/32 px 时读不到对应条目，直接回退到宿主 `switch-menu.cmd` 的默认图标。已改为 6 个 BMP + 256 的 PNG（合计 107,430 B）：BMP 头 `biHeight` 写成高度的 2 倍（含 AND mask）、像素 BGRA 自下而上、AND mask 全 0。
- **改完图标桌面不刷新。** `ie4uinit.exe -show` 只重建缩略图，清不掉 `%LOCALAPPDATA%\Microsoft\Windows\Explorer\iconcache_*.db`，而桌面快捷方式的图标查找走的正是这批数据库。需停 Explorer、删掉 15 个 `iconcache_*.db`、重启 Explorer 让系统重建，桌面才会重读 ico。

### 实测记录

- 国际版 → 国内版切换：`main.log` 中 `CloudProductManager` 请求从 `www.workbuddy.ai/v3/config` 变为 `www.workbuddy.cn/v3/config`，`.ai` 请求在切换后清零。
- 手机远程连接：切换后用户确认可正常连接。
- 登录态：`workbuddy-desktop.info` 与 `workbuddy-desktop-ai.info` 并存，切回不需重新登录。
- 未被强制降级：`AppStartup.log` 记录 `appVersion=5.11.7`、`startup_type=cold`，删除 `startupForceAutoUpdate` 生效。
