# workbuddy-region

[English](README.en.md) | **简体中文**

用**一个文件**把 WorkBuddy 桌面端在国内版与国际版之间来回切换。

不改代码、不装第二份客户端、不重新下载运行时。切换成本约 380 KB，切回去是同样一个动作。

> 实测版本：WorkBuddy 5.11.7.44923190（Windows x64）
> 状态：已在真机验证通过（切换 + 手机远程连接）

---

## 它解决什么问题

WorkBuddy 桌面端其实只有一套代码。国内版和国际版共用同一个 `app.asar`，区别全在一份产品配置里：

```
<安装目录>/resources/app.asar.unpacked/cli/product.json
```

所有区域判定——服务端地址、认证方式、更新源、模型清单、功能开关、界面语言——都从这一份文件读出来。

于是会出现这种局面：**手机 App 连不上装在电脑上的国际版**。原因是手机端靠国内服务端发现桌面，而国际版把端点指向了 `.ai` 域，两个服务端不通。想用手机远程连接，就得让桌面端回到国内版。

官方做法是再装一份国内版客户端。代价是 1.3 GB 安装 + 517 MB 运行时重下，两份客户端还要分别登录、分别更新。

这个项目换个思路：**既然只有一份配置在起作用，那就只换这一份配置。**

| 方案 | 额外占用 | 登录态 | 切换耗时 |
| --- | --- | --- | --- |
| 再装一份客户端 | ≈ 1.8 GB | 要重新登录 | 下载 + 安装 |
| 本项目 | ≈ 0.4 MB | 两套并存，互不覆盖 | 2 秒 |

## 工作原理

```mermaid
flowchart LR
    A[你本机的 product.json] --> B[build-profiles.mjs]
    B -->|字段级 patch| C[product.cn.json]
    B -->|字段级 patch| D[product.ai.json]
    C --> E[switch.ps1 -Region cn]
    D --> E
    E -->|备份 + 原子替换| F[product.json]
    F --> G[启动 WorkBuddy]
```

三个设计决定值得说明：

**1. 做字段 patch，不做整份替换。**
区域差异是数据差异，不是代码差异。本项目只改真正有差异的字段（6 组标量/对象 + 22 个布尔开关），版本自带的其它内容原样保留。所以升级到新版也不会因为字段缺失而炸。

**2. 保持安装期身份不动。**
`productName`、`applicationName`、`win32x64AppId`、`win32MutexName`、`deepLinkSchemes`、`dataFolderName` 全部保持不变。这些是安装时固化的东西，改了会让 Windows 把它当成第二个产品，也失去复用现有运行时的意义。

**3. 认证 id 两版不同。**
国内版用 `workbuddy-desktop`，国际版用 `workbuddy-desktop-ai`。登录态文件按这个 id 命名，所以两套账号可以同时存在：

```
%LOCALAPPDATA%\CodeBuddyExtension\Data\Public\auth\
├── workbuddy-desktop.info        ← 国内账号
└── workbuddy-desktop-ai.info     ← 国际账号
```

**切回去不用重新登录。**

## 快速开始

需要 Node.js 18+ 与 PowerShell 5.1+。

```powershell
git clone https://github.com/SaberQing/workbuddy-region.git
cd workbuddy-region

# 1. 从本机安装的 WorkBuddy 读取配置，生成两份区域配置档
node build-profiles.mjs

# 2. 完全退出 WorkBuddy（含托盘图标），然后切换
pwsh -File .\switch.ps1 -Region cn

# 3. 启动 WorkBuddy，验证
node doctor.mjs
```

想更省事就用交互式菜单（Windows）：

```powershell
.\switch-menu.cmd
```

```
  WorkBuddy 区域切换

  当前区域 : 国际版 (https://www.workbuddy.ai)
  应用版本 : 5.11.7
  运行状态 : 未运行
  登录态   : 国内 已登录   国际 已登录
  更新端点 : https://www.workbuddy.ai 一致

  [1] 切换到国内版
  [2] 切换到国际版
  [3] 查看详细状态
  [R] 刷新
  [Q] 退出
```

菜单带六层防呆：配置档缺失会拦、已是目标区域会提示、应用升级过会警告、进程没退净会拒绝（要输入 `K` 才强杀）、最终二次确认、写入失败自动回滚。

> 想在桌面放个入口？`assets/icon.ico` 是配套图标，创建快捷方式时把目标指向 `switch-menu.cmd` 即可。

## 命令参考

### `build-profiles.mjs` —— 生成两份配置档

```bash
node build-profiles.mjs                    # 自动探测安装位置
node build-profiles.mjs --app-dir "D:\WorkBuddyAI"
node build-profiles.mjs --check            # 只看当前是哪个区域，不写文件
node build-profiles.mjs --models-from cn-product.json   # 可选：合并国内模型清单
```

产物是 `product.ai.json` 与 `product.cn.json`，都在当前目录。这两个文件从你自己的安装派生，**已被 `.gitignore` 排除**，不要提交。

### `switch.ps1` —— 执行切换

```powershell
.\switch.ps1 -Region cn          # 切到国内版
.\switch.ps1 -Region ai          # 切回国际版
.\switch.ps1 -Region cn -AppDir "D:\WorkBuddyAI"
```

脚本做的事，按顺序：

1. 检查 WorkBuddy 进程是否退净（没退净直接拒绝，避免运行中改启动期配置）
2. 校验配置档 JSON 与 endpoint
3. 备份现有 `product.json` → `product.json.bak-<时间戳>`
4. 写入 `.tmp` 再原子改名（中途中断不会留半截文件）
5. 清掉 `acc-product-config-v3-*.json`（服务端下发的产品配置缓存）
6. 同步 `cache/update-endpoint.json`（更新域名跟随 endpoint 推导）
7. 列出登录态、回读生效值

### `doctor.mjs` —— 体检

```bash
node doctor.mjs
```

只读，不改任何文件。检查区域自洽性、更新链、手机连接门控、登录态、备份卫生。切换前后各跑一次就能确认真的切过去了。

退出码：`0` 正常，`1` 有需要处理的问题。

## 手机远程连接

这是本项目存在的原因，所以单独说清楚。

桌面端「允不允许手机连、走哪条通道」由四个 `productFeatures` 键决定：

| 键 | 国际版 | 国内版 | 解析结果 |
| --- | --- | --- | --- |
| `MobileConnectAppOnly` | `true` | 缺省 | 国内版不限制为「仅 App」 |
| `DisableWechatMiniProgramIntegration` | `false` | 缺省 | 国内版启用微信小程序通道 |
| `DisableAutomationWechatMiniProgramPush` | `true` | 缺省 | 国内版恢复推送通道 |
| `DisableWecomBotIntegration` | `true` | 缺省 | 国内版启用企业微信 bot |
| `ChannelWechatKf` | `false` | `true` | 国内版启用微信客服 |

国内版这几个键**根本没有**，走的是默认分支——而默认分支的解析结果恰好等于「允许小程序连接」。国际版把它们显式写成 `true`，通道就关了。

光改开关还不够：手机端要通过 `.cn` 服务端发现这台桌面，所以 `endpoint` 必须一起换。而 endpoint 一旦换了，认证域、更新源、模型清单都得跟着换——这就是为什么切换要改一组字段而不是一个。

切换完成后，在应用内「设置 → 设备连接」里应该能看到手机连接开关。

## 界面语言

脚本第一次打开时会问你用哪种语言，选一次就记住，写进同目录的 `lang.txt`（已加入 `.gitignore`，不会跟着仓库跑）。选择界面本身固定双语并列——那一刻还没定语言，两种都得认得出来。

```
  ----------------------------------------------------------------
              选择界面语言 / Choose your language
  ----------------------------------------------------------------

     [1]  中文
     [2]  English

  请选择 / Select [1]:
```

之后想换，在菜单里按 **`L`**；或者直接删掉 `lang.txt`，下次打开又会问一遍。

命令行临时指定（不改 `lang.txt`）：

```powershell
.\switch.ps1 -Region cn -Lang en
```

默认行为：

| 场景 | 结果 |
|---|---|
| 有 `lang.txt` | 按里面记的来 |
| 没有 `lang.txt`，从菜单进 | 先问一次，再写入 |
| 没有 `lang.txt`，直接跑 `switch.ps1` | 用中文（命令行不阻塞提问） |
| 显式 `-Lang zh/en` | 这一条命令生效，不写文件 |

英文界面只是把提示文案换成英文，**`product.json` 里的东西一个字节都不影响** —— 区域切换逻辑与界面语言完全无关。

---

## 已知限制

诚实地列出来：

1. **只换运行期身份，换不了安装期身份。** 可执行文件名、安装器、快捷方式、Windows AppId、协议注册都是安装时固化的。本项目不改这些，也没必要改。
2. **模型清单默认不换。** `models` 数组由服务端 `/v3/config` 下发覆盖，本地那份只是首屏兜底。如果你需要国内模型清单，用 `--models-from` 传入自备的国内 `product.json`。
3. **远端配置可能覆盖本地。** 切到国内版后，服务端下发的 `productFeatures` 如果与本地冲突，以服务端为准。改开关能改的是「本地默认值」。
4. **别点应用内更新。** 国内 feed 的最新版本可能低于你本地版本，点更新会降级并整包替换安装目录，`product.json` 一并被覆盖。真要升级就升完再跑一次 `switch.ps1`。
5. **版本漂移需重新生成。** 如果 WorkBuddy 大版本升级后 `genieVersion` 与配置档不一致，`menu.ps1` 会警告。这时重跑 `node build-profiles.mjs` 即可。
6. **切换会中断会话。** 两套登录态虽然并存，但会话数据在同一个数据目录里，跨区不连续。本项目按「日常轻量使用」设计，不保证切换前后的任务上下文可延续。
7. **备份会累积。** 每次切换产生一份约 380 KB 的 `product.json.bak-*`。清理：

   ```powershell
   Get-ChildItem 'D:\WorkBuddyAI\resources\app.asar.unpacked\cli\product.json.bak-*' |
     Sort-Object Name -Descending | Select-Object -Skip 2 | Remove-Item -Force
   ```

## 回滚

一切都留了退路：

- `switch.ps1` 每次切换前自动备份，路径打印在输出里
- 想回滚就把那份 `.bak-*` 复制回 `product.json`
- 最坏的情况：重装 WorkBuddy，配置会回到出厂状态

## 兼容性

| 项目 | 状态 |
| --- | --- |
| Windows 10/11 x64 | ✅ 已实测（5.11.7.44923190） |
| macOS | ⚠️ 路径探测已实现，未实测 |
| Linux | ⚠️ 路径探测已实现，未实测 |
| 5.11.x 系列 | ✅ 字段表按此版本提取 |
| 其它大版本 | ⚠️ 先跑 `--check` 确认字段还在 |

`region-delta.mjs` 里的字段表是按 5.11.x 提取的。如果将来腾讯改了区域字段，只需要改那一个文件——所有脚本都从它读。

### PowerShell 版本

`switch.ps1` 和 `menu.ps1` 在 PowerShell 5.1（Windows 自带）和 PowerShell 7 上都实测通过。

两个脚本保存为 **UTF-8 with BOM**。这一点是硬要求：PowerShell 5.1 读没有 BOM 的 UTF-8 文件时会按系统 ANSI 代码页解释，中文全部乱码，脚本直接语法报错。很多编辑器默认保存为无 BOM 的 UTF-8，所以改动这两个文件之后跑一次自检：

```bash
node tools/verify.mjs
```

它检查四件事：两个 `.ps1` 是否带 BOM、四个 `.mjs` 是否语法正确、`switch-menu.cmd` 是否纯 ASCII（cmd 按 ANSI 读，非 ASCII 会乱码）、代码里有没有写回硬编码的绝对路径。

## 自检

```bash
node tools/verify.mjs       # 仓库自身健康度，改代码后跑
node doctor.mjs             # 当前安装的状态体检
node build-profiles.mjs --check   # 只看当前是哪个区域，不写文件
```

`verify.mjs` 是给改代码的人用的，`doctor.mjs` 是给用户用的，两者不重叠。

## 免责

这是一个**非官方**的第三方工具，与腾讯公司无关，未获其授权或背书。

它通过修改本地配置文件来改变客户端的运行期区域设定。这样做：

- 可能与软件的服务条款相冲突
- 可能在你升级客户端后失效
- 可能因服务端策略调整而表现异常

用之前请自行确认：你要切换的区域对你可用、你的账号在该区域合法有效、你接受以上风险。

代码按 MIT 协议提供，不附带任何担保。因使用本工具导致的账号问题、数据丢失或服务中断，作者不承担责任。

如果你只是想用国内版，**官方渠道安装国内版客户端永远是更稳的选择**。本项目面向的场景是：你只有一份安装，却需要在两种区域设定之间来回。

## 许可

[MIT](LICENSE)

## English

See [README.en.md](README.en.md).
