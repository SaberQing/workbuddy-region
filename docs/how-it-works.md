# 原理说明

这份文档记录的是逆向分析结论，也就是本项目所有判断的依据。如果将来客户端改了结构，从这里开始查。

分析对象：WorkBuddy 5.11.7.44923190（Windows x64，国际版）与 5.11.3.43806934（Windows x64，国内版）。

---

## 1. 为什么只有一个文件起作用

安装目录结构：

```
WorkBuddyAI/
├── WorkBuddyAI.exe                      204,590,360 B  ← launcher，会自解析参数
├── resources/
│   ├── app.asar                         主进程与渲染层
│   └── app.asar.unpacked/
│       ├── cli/
│       │   └── product.json             ← 区域配置（本项目改的就是它）
│       └── node_modules/@genie/agent-harness/
│           └── cli/product.json         daemon 侧配置（与区域无关，不用动）
└── RepairApp.exe                        自愈程序
```

两个 `product.json` 的分工：

- **`app.asar.unpacked/cli/product.json`** —— 桌面端主进程读的那份。endpoint、认证、更新源、模型、功能开关全在这里。
- **`@genie/agent-harness/cli/product.json`** —— daemon 侧那份。两版对比只差 3 处（`prompts` 内容、`commit`、`date`），**不承担区域区别**。

所以切换只碰第一个文件。

### 为什么改它不会触发完整性校验

Electron 的 asar 完整性检查只作用于**打包进 asar 的条目**。`cli/product.json` 在 asar header 里标记为 `unpacked: true`：

```json
{"size": 0, "unpacked": true, ...}
```

`asar-fs-wrapper` 里对应的校验逻辑是：

```js
validateBufferIntegrity(t, e) {
  ...
  s !== e.hash && (console.error('ASAR Integrity Violation: got a hash mismatch'), process.exit(1))
}
```

`unpacked` 条目走文件系统直读，不做哈希比对。同一个 asar 里另外 11,589 个打包条目各自带 `integrity` 字段，那些动一个就退出。

`install-manifest.json` 也帮不上忙：它记录 118 个文件，但只有文件名、没有哈希，是给 `RepairApp.exe` 做存在性修复用的。改 `product.json` 不会触发修复。

---

## 2. 字段分区：哪些能改，哪些不能

把 `product.json` 当成两半看。

**运行期身份 —— 可以改，区域切换改的就是这一半：**

| 字段 | 作用 |
| --- | --- |
| `endpoint` | 服务端地址。同时决定更新源。 |
| `stagingEndpoint` | `isOversea=true` 时更新会强制走这里。 |
| `officialEndpoints` | 官方端点白名单，影响网络代理的直连判断。 |
| `isOversea` | 总开关。存在且为 `true` 时：更新源走 staging、渲染层标为国际皮肤。 |
| `authentication.id` | 决定登录态文件名，**改它就能让两套登录并存**。 |
| `authentication.type` | `cli-external-link` / `account-scoped-external-link`。 |
| `authentication.attributes` | 认证域名表（internal / external / iOA / cloudHosted）与 `platform` 标识。 |
| `config.turingSdk.channelId` | 风控埋点渠道号（国际 `400111` / 国内 `109144`）。 |
| `models` | 模型清单。服务端会下发覆盖，本地是兜底。 |
| `productFeatures` | 功能门控，见下一节。 |
| `updates.*` | 更新策略。 |

**安装期身份 —— 不要改：**

| 字段 | 为什么不改 |
| --- | --- |
| `productName` / `applicationName` | Windows 用它做产品识别，改了像是装了第二个软件。 |
| `win32x64AppId` / `win32x64UserAppId` | 安装器与卸载项绑定，改动会让卸载程序找不到自己。 |
| `win32MutexName` | 单实例锁标识。 |
| `deepLinkSchemes` | 协议注册（`workbuddy` vs `workbuddy-ai`），已写进注册表。 |
| `dataFolderName` | 数据目录名。改了会触发约 517 MB 运行时重新下载。 |
| `genieVersion` | 必须与二进制一致，否则插件版本串对不上。 |

本项目对第二组一律保持原值——这也正是「不装第二份」能成立的原因。

---

## 3. 区域差异全清单

两版 `product.json` 共 145 处差异，收敛下来只有这些需要处理。

### 3.1 标量与对象（6 组）

| 字段 | 国际版 | 国内版 |
| --- | --- | --- |
| `endpoint` | `https://www.workbuddy.ai` | `https://www.workbuddy.cn` |
| `stagingEndpoint` | `https://staging-codebuddy.tencent.com` | `https://staging.workbuddy.cn` |
| `officialEndpoints` | 4 条 | 7 条（多 `workbuddy.cn` / `wb.tencentbuddy.com`） |
| `isOversea` | `true` | 不存在 |
| `authentication.id` | `workbuddy-desktop-ai` | `workbuddy-desktop` |
| `authentication.type` | `cli-external-link` | `account-scoped-external-link` |
| `authentication.attributes.platform` | `workbuddy-ai` | `workbuddy` |
| `config.turingSdk.channelId` | `400111` | `109144` |

注意 `stagingEndpoint` 这里有个坑：国际版的 staging **不在 `.ai` 域**，而是 `staging-codebuddy.tencent.com`。写错会导致 `isOversea=true` 时的更新检查 404。

### 3.2 `productFeatures`（22 个布尔开关）

| 键 | 国际 | 国内 | 含义 |
| --- | --- | --- | --- |
| `MobileConnectAppOnly` | `true` | — | 仅允许官方 App 连接 |
| `DisableWechatMiniProgramIntegration` | `false` | — | 禁用微信小程序集成 |
| `DisableAutomationWechatMiniProgramPush` | `true` | — | 禁用小程序推送 |
| `DisableWecomBotIntegration` | `true` | — | 禁用企业微信 bot |
| `ChannelWechatKf` | `false` | `true` | 微信客服渠道 |
| `ChannelSlack` | `true` | `false` | Slack 渠道 |
| `ChannelTelegram` | `true` | `false` | Telegram 渠道 |
| `ChannelDiscord` | `true` | `false` | Discord 渠道 |
| `TencentDocsKnowledge` | `false` | `true` | 腾讯文档知识源 |
| `TencentNetDriveKnowledge` | `false` | `true` | 微云知识源 |
| `TencentLexiangKnowledge` | `false` | `true` | 乐享知识源 |
| `ImaKnowledge` | `false` | `true` | ima 知识源 |
| `EnableArdot` | `false` | `true` | Ardot 设计能力 |
| `DisableYuanbaoSearchEntry` | `true` | `false` | 元宝搜索入口 |
| `gaokaoEnabled` | `false` | `true` | 高考相关入口 |
| `InternationalChangelog` | `true` | `false` | 国际版更新日志 |
| `EnableFrenchLocale` | `true` | `false` | 法语 |
| `EnableIndonesianLocale` | `true` | `false` | 印尼语 |
| `EnableJapaneseLocale` | `true` | `false` | 日语 |
| `EnableKoreanLocale` | `true` | `false` | 韩语 |
| `EnablePortugueseLocale` | `true` | `false` | 葡萄牙语 |
| `EnableTraditionalChineseLocale` | `true` | `false` | 繁体中文 |

表里的「—」表示该键在国内版根本不存在，切换时要 `delete`。

---

## 4. `productFeatures` 的解析规则

这是全项目最反直觉的部分。四个手机连接相关键的判定不只看值，还看**键是否存在**。

从渲染层 `product-features-*.js` 里读到的三种解析器：

```js
// 正向特性：缺省走 fallback
resolveEnableFeature(features, key, name, fallback)

// 反向特性：有键看值取反，没键看是否海外版
resolveDisableFeature(features, key, name) {
  return hasOwnProperty(features, key)
    ? features[key] !== true                              // 有键：false 表示不禁用
    : (isOverseas === undefined ? !getIsOverseas() : undefined)  // 没键：海外版则禁用
}
```

于是同一个「手机能不能连」，两版走完全不同的分支：

| 键 | 国际版 | 国内版 | 解析结果 |
| --- | --- | --- | --- |
| `MobileConnectAppOnly` | `true` | 缺省 | 国际仅 App；国内不限制 |
| `DisableWechatMiniProgramIntegration` | `false` | 缺省 | 国内走默认分支 `!isOversea = true`，即启用 |
| `DisableAutomationWechatMiniProgramPush` | `true` | 缺省 | 国际显式关闭；国内启用 |
| `DisableWecomBotIntegration` | `true` | 缺省 | 国际显式关闭；国内启用 |

结论：**国内版不是「打开了某个开关」，而是「没有关」**。所以切到国内版必须 `delete` 这些键，而不是把它们设成 `false`——设成 `false` 与缺省在部分解析器里不等价。

### 手机连接的调用链

```
设置页
└── DeviceConnectionsPanel.js
    └── d.extensions.invoke('remote-desktop', 'getStatus' | 'install' | 'setAuthorization' | ...)
        └── 手机开关 → e.emit('claw:get-wechatmp-enabled')
                    ← e.on('claw:wechatmp-enabled-result')
```

`remote-desktop` 是**运行时下载的扩展（Beta）**，不在 `app.asar` 里，也不在 `resources/extensions/`（那里只有 `edge-sync` / `global-search` / `library`）。首次使用需要在应用内安装。

---

## 5. 更新源：跟着 endpoint 走

更新 URL 由 endpoint 推导：

```js
resolveUpdateBaseUrl(e) {
  let t = normalizeEndpoint(e);
  return t && t !== 'https://copilot.tencent.com'
    ? (rememberResolvedUpdateEndpoint(t), t)
    : readRememberedUpdateEndpoint() ?? t;
}
```

请求形如：

```
<endpoint>/v2/update?platform=workbuddy-win32-x64-user
```

两个域都返回安装包，但版本不同。实测：

| 域 | 返回版本 |
| --- | --- |
| `www.workbuddy.ai` | 5.11.7.44923190 |
| `www.workbuddy.cn` | 5.11.3.43806934 |

推导结果还会**写入缓存**：`<数据目录>/cache/update-endpoint.json`，内容形如 `{"endpoint":"https://www.workbuddy.ai"}`。

所以切换时必须同步改写这个文件，否则首轮更新检查还会打到旧域。

### 为什么必须删 `startupForceAutoUpdate`

国内版的 `updates` 块里多一个键：

```json
"updates": { "apiVersion": "v2", "download": {"scene": "saas"}, "checkVersion": {"scene": "saas"}, "startupForceAutoUpdate": true }
```

本地是 5.11.7，国内 feed 是 5.11.3。如果保留这个键，启动时会被强制「更新」到更低版本，整个安装目录被替换，`product.json` 一并被覆盖——单文件开关方案当场失效。

删掉它之后，实测 `AppStartup.log` 记录 `appVersion=5.11.7`、`startup_type=cold`，未被降级。

---

## 6. 数据目录与登录态

### 数据目录

数据目录名由 `product.json` 决定：

```js
resolveWorkbuddyConfigDir() {
  return process.env.WORKBUDDY_CONFIG_DIR?.trim()
      || process.env.CODEBUDDY_CONFIG_DIR?.trim()
      || join(os.homedir(), resolveWorkbuddyDataFolderName());
}
```

| 版本 | `dataFolderName` | 实测体积 |
| --- | --- | --- |
| 国际版 | `.workbuddy-ai` | 614 MB |
| 国内版 | `.workbuddy` | —（新建时 148 KB） |

那 614 MB 的构成：

```
binaries/                    330 MB   node 运行时
plugins/                     187 MB   插件（版本串按构建钉死）
app/                          43 MB   Electron userData（CodeCache / Crashpad / lockfile）
connectors-marketplace-sources 18 MB
external-packages/            11 MB
security/                    9.4 MB
logs/                        7.1 MB
storage/                     6.7 MB
cache/                       2.2 MB
local_storage/               484 KB
```

**插件版本串形如 `5.11.7-wb.44923190.g525fde10.hbd7e261fad1e`，与区域无关**，只与构建版本有关。所以保持同一个数据目录不会触发插件重新下载。

这就是「不改 `dataFolderName`」能省下 517 MB 的原因。

### 登录态

认证文件按 `authentication.id` 命名：

```js
getWorkbuddyAuthFilePath() {
  let e = getWorkbuddyAuthenticationConfiguration()?.id;
  return join(getSharedAuthDirectory(), e + '.info');
}
```

目录是 `%LOCALAPPDATA%\CodeBuddyExtension\Data\Public\auth\`。因为两版 id 不同，所以：

```
workbuddy-desktop.info       国内账号   10,798 B
workbuddy-desktop-ai.info    国际账号    7,295 B
```

两份同时存在，切换只会读取对应的那一份。**切回不需要重新登录。**

---

## 7. 界面区域判定

渲染层在首帧时会先猜一次，再按真实配置纠正：

```js
var Or = 'build/patches/workbuddy-ai';        // 国内版同位置是 'build/patches/workbuddy-desktop'
var Rr = Or.includes('workbuddy-ai');
document.body.setAttribute('data-is-chinese-version', String(!Rr));

Z.getProductConfiguration().then(e => {
  let n = e?.isOversea === true;
  Rr = n;
  document.body.setAttribute('data-is-chinese-version', String(!n));
});
```

`isInternationalVersion()` 优先读 `data-is-chinese-version` 属性，缺失时按 hostname 白名单兜底（`.ai` / `.cc` 判为国际版）。

因为桌面端的 hostname 不是那些域名，所以**白名单不会生效，只有 `isOversea` 说话**。删掉这个键，`e?.isOversea` 得 `undefined`，`n` 为 `false`，属性写成 `"true"`——界面回到中文版。

F12 里可以直接验证：

```js
document.body.getAttribute('data-is-chinese-version')   // 期望 "true"
```

---

## 8. 实测记录

2026-12-04，国际版 → 国内版：

| 检查项 | 切换前 | 切换后 |
| --- | --- | --- |
| `CloudProductManager` 请求 | `www.workbuddy.ai/v3/config` | `www.workbuddy.cn/v3/config` |
| `wb.js` 拦截来源 | — | `https://www.workbuddy.cn/wb.js` |
| `.ai` 域请求 | 持续 | 切换后 0 条 |
| 微信客服事件 | — | `renderer.log` 出现 `claw:wechatkf` |
| `appVersion` | 5.11.7 | 5.11.7（未降级） |
| 登录态文件 | `-ai.info` | `-ai.info` + `.info` 并存 |
| 手机远程连接 | 不可用 | 可正常连接 |

`update-endpoint.json` 变成 `{"endpoint":"https://www.workbuddy.cn"}`，未被回写。

---

## 9. 如果要适配新版本

1. `node build-profiles.mjs --check` 确认能读到配置、`genieVersion` 是多少
2. 如果区域切换失效，先看 `region-delta.mjs` 里的字段还在不在
3. 拿一份新版的国内版安装包，解出 `cli/product.json`，与当前国际版逐字段对比
4. 把差异收敛进 `region-delta.mjs`，其余脚本不用动
5. 跑 `node doctor.mjs` 验证，再实机切换一次
