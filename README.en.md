# workbuddy-region

**English** | [简体中文](README.md)

Switch the WorkBuddy desktop app between its China and international regions by patching **a single file**.

No second install. No re-downloaded runtime. About 380 KB per switch, and switching back costs the same.

> Tested on WorkBuddy 5.11.7.44923190 (Windows x64)
> Status: verified end-to-end on real hardware, including mobile remote connection.

---

## The problem

WorkBuddy desktop ships one set of code. The China and international builds share the same `app.asar`; the differences live entirely in a product config file:

```
<install dir>/resources/app.asar.unpacked/cli/product.json
```

Server endpoint, auth flow, update feed, model list, feature gates, UI language — all read from this one file.

That produces a concrete failure: **the mobile app cannot reach a desktop running the international build.** The phone discovers desktops through the China backend, while the international build points at the `.ai` domain. Two backends, no path between them. To use mobile remote connection, the desktop has to go back to the China region.

The official answer is installing a second client: 1.3 GB of install plus 517 MB of runtime, two logins, two update tracks.

This project takes a different route: **only one file decides the region, so only replace that file.**

| Approach | Extra space | Login state | Switch time |
| --- | --- | --- | --- |
| Second install | ~1.8 GB | sign in again | download + install |
| This project | ~0.4 MB | both kept, neither overwritten | ~2 s |

## How it works

**Field-level patch, not wholesale replacement.** Region differences are data, not code. The tool only touches fields that genuinely differ — six scalar/object groups and 22 boolean switches — so everything version-specific survives an update.

**Install-time identity is left alone.** `productName`, `applicationName`, `win32x64AppId`, `win32MutexName`, `deepLinkSchemes`, `dataFolderName` stay untouched. Changing them makes Windows treat it as a second product and throws away the point of reusing the existing runtime.

**Each region gets its own auth id.** `workbuddy-desktop` for China, `workbuddy-desktop-ai` for international. Login files are named after that id, so both accounts coexist:

```
%LOCALAPPDATA%\CodeBuddyExtension\Data\Public\auth\
├── workbuddy-desktop.info        ← China account
└── workbuddy-desktop-ai.info     ← international account
```

Switching back does **not** require signing in again.

### Six structural fields only

A local `product.json` carries 130+ `productFeatures` switches, but **they are not authoritative locally**. On startup the client fetches `<endpoint>/v3/config` and overwrites the local copy with the server's full product config, cached at `~/.workbuddy-*/cache/acc-product-config-v3-*.json`.

Measured on 5.12.3: the cloud sends 142 keys, the local file has 131, and 70 of them differ. A telling case is `ChannelWechatKf` — local `false`, cloud `true`, and the phone did connect, so the cloud copy is what actually takes effect.

That is why this tool writes only six structural fields:

| Field | Purpose |
|---|---|
| `endpoint` / `stagingEndpoint` | API and update-check domains |
| `officialEndpoints` | Domain allowlist (login redirects, external links) |
| `isOversea` | The one hard switch: `true` forces the staging endpoint and the international skin |
| `authentication.{id,type,attributes}` | Auth mechanism and login-state filename |
| `config.turingSdk.channelId` | Analytics channel id |

No `productFeatures` key is touched — writing them is pure noise, the cloud overwrites them anyway. The trade-off: if the vendor adds or renames a region switch, this tool will not notice.

### Model list follows the cloud

The `models` array in a profile belongs to the region it was derived from. After switching, those model ids may not exist on the target backend — the symptom is a model that sits on "thinking" forever and never answers.

On switch, the script looks for a cached cloud config under `<data dir>/cache/acc-product-config-v3-*.json` whose `endpoint` matches the target, and replaces `models` with it:

```
  [ok]   Using the cloud model list (35 models)
```

The first time you enter a region the cache may not hold the other side yet — you will see "No cached model list for this region; profile models kept as-is". Let the app start once (it fetches `/v3/config` after sign-in) and switch again to pick it up.

`merge-models.mjs` also runs standalone:

```bash
node merge-models.mjs --profile product.ai.json --out product.ai.merged.json \
  --cache-dir "C:/Users/<you>/.workbuddy-ai/cache" --endpoint https://www.workbuddy.ai
```

### Install layout and versioned directories

Since 5.12.x, `resources/` moved into `versions/<version>/`, and the entry point split into `WorkBuddy.exe` plus `versions/<ver>/WorkBuddy-app.exe` (replacing the old `WorkBuddyAI.exe`). Both layouts are supported. Probe order:

1. `WORKBUDDY_HOME` environment variable
2. `-AppDir` — accepts the install root, a `versions/<ver>` directory, the `cli` directory, or `product.json` itself
3. Auto-probe: drive roots `C/D/E/F`, `Program Files`, `Program Files (x86)`, `%LOCALAPPDATA%\Programs`, plus a `WorkBuddy*` wildcard
4. If nothing is found, an interactive terminal asks for the path (paste is fine), up to 3 tries

When several versions coexist, the highest version wins.

## Quick start

Requires Node.js 18+ and PowerShell 5.1+ (Windows).

```powershell
git clone https://github.com/SaberQing/workbuddy-region.git
cd workbuddy-region

# 1. Read the locally installed product.json, emit two region profiles
node build-profiles.mjs

# 2. Quit WorkBuddy completely (including the tray icon), then switch
pwsh -File .\switch.ps1 -Region cn

# 3. Launch WorkBuddy and verify
node doctor.mjs
```

Or use the interactive menu (Windows):

```powershell
.\switch-menu.cmd
```

The menu has six guard rails: missing profile blocks, already-in-target-region is a no-op, version drift warns, running process is refused (type `K` to force), final confirmation, and automatic rollback if the write fails.

> Want a desktop entry? `assets/icon.ico` is the matching icon — point a shortcut at `switch-menu.cmd`.

## Commands

### `build-profiles.mjs`

```bash
node build-profiles.mjs                                  # auto-detect install location
node build-profiles.mjs --app-dir "D:\WorkBuddyAI"
node build-profiles.mjs --check                          # report region only, write nothing
node build-profiles.mjs --models-from cn-product.json    # optional: merge a China model list
```

Emits `product.ai.json` and `product.cn.json`. These derive from *your* installation and are **gitignored** — do not commit them.

### `switch.ps1`

```powershell
.\switch.ps1 -Region cn
.\switch.ps1 -Region ai
.\switch.ps1 -Region cn -AppDir "D:\WorkBuddyAI"
```
| Option | Meaning |
|---|---|
| `-Region cn\|ai` | Required. Target region |
| `-AppDir <path>` | Install directory — accepts the install root, a `versions/<ver>` directory, the `cli` directory, or `product.json` itself. Auto-probed when omitted |
| `-CfgDir <path>` | Config directory (the one holding `cache/`). Derived from `product.json` when omitted; **pin it in tests** so nothing lands in your real `~/.workbuddy-*` |
| `-AuthDir <path>` | Login-state directory, defaults to `%LOCALAPPDATA%\CodeBuddyExtension\Data\Public\auth` |
| `-Lang zh\|en` | One-off UI language override, does not write `lang.txt` |


In order: refuse if the app still runs → validate the profile → back up `product.json` → write `.tmp` then atomically rename → clear `acc-product-config-v3-*.json` → sync `cache/update-endpoint.json` → print auth state and effective values.

### `doctor.mjs`

```bash
node doctor.mjs
```

Read-only. Checks region consistency, the update chain, the mobile-connection gates, login state, and backup hygiene. Run it before and after a switch. Exit code `0` = healthy, `1` = something needs attention.

## Mobile remote connection

Four `productFeatures` keys decide whether the phone can connect and over which channel:

| Key | International | China | Effect |
| --- | --- | --- | --- |
| `MobileConnectAppOnly` | `true` | absent | China does not restrict to the official app |
| `DisableWechatMiniProgramIntegration` | `false` | absent | China enables the WeChat mini-program channel |
| `DisableAutomationWechatMiniProgramPush` | `true` | absent | China restores the push channel |
| `DisableWecomBotIntegration` | `true` | absent | China enables the WeCom bot |
| `ChannelWechatKf` | `false` | `true` | China enables WeChat customer service |

The China build simply omits the first four; the default resolution path happens to mean "mini-program allowed". The international build sets them to `true`, which closes the channel.

Flipping the switches is not enough on its own: the phone finds the desktop through the `.cn` backend, so `endpoint` has to move too — and moving `endpoint` drags the auth domains, update feed, and model list with it. That is why a switch touches a group of fields rather than one.

After switching, "Settings → Device connections" in the app should offer the mobile connection toggle.

## Interface language

The first time you open the menu it asks which language you want, then remembers it in `lang.txt` next to the scripts (`.gitignore`d, so it never travels with the repo). The picker itself is bilingual on purpose — it is the one screen you see *before* a language has been chosen, so both options have to be readable at once.

```
  ----------------------------------------------------------------
              选择界面语言 / Choose your language
  ----------------------------------------------------------------

     [1]  中文
     [2]  English

  请选择 / Select [1]:
```

To change it later press **`L`** in the menu, or just delete `lang.txt` and you will be asked again.

Override for a single command (does not touch `lang.txt`):

```powershell
.\switch.ps1 -Region cn -Lang en
```

Behaviour:

| Situation | Result |
|---|---|
| `lang.txt` exists | whatever it says |
| no `lang.txt`, launched from the menu | asks once, then writes the file |
| no `lang.txt`, `switch.ps1` run directly | Chinese (a CLI call must not block on a prompt) |
| explicit `-Lang zh/en` | applies to that one command only |

The language only swaps UI strings — **not a single byte of `product.json` is affected**. Region switching and interface language are completely independent.

---

## Known limitations

1. **Runtime identity only.** Executable name, installer, shortcuts, Windows AppId, and protocol registration are fixed at install time. Not changed here, and not needed.
2. **Model list is not swapped by default.** `models` gets overwritten by the server's `/v3/config`; the local copy is only a first-paint fallback. Pass `--models-from` if you want a China model list baked in.
3. **Remote config can override local.** If the server pushes conflicting `productFeatures`, the server wins. You are changing the local default.
4. **Do not click in-app update.** The China feed may be older than your local build; updating downgrades and replaces the whole install, taking `product.json` with it. Upgrade first, then re-run `switch.ps1`.
5. **Regenerate after a major upgrade.** If `genieVersion` no longer matches the profile, the menu warns you. Re-run `node build-profiles.mjs`.
6. **Switching interrupts sessions.** Both logins coexist, but session data shares one data directory, so context does not carry across regions.
7. **Backups accumulate.** About 380 KB per switch. Prune with:

   ```powershell
   Get-ChildItem 'D:\WorkBuddyAI\resources\app.asar.unpacked\cli\product.json.bak-*' |
     Sort-Object Name -Descending | Select-Object -Skip 2 | Remove-Item -Force
   ```

8. **If the vendor renames or adds a region switch, this tool will not notice.** It writes six structural fields only and never touches `productFeatures`. Should Tencent rename a mobile-connection gate, switching still reports success while the phone fails to connect. `node doctor.mjs` prints local vs cloud values side by side and marks `← mismatch` — that is the only warning you get.
9. **Since 5.12.x, `dataFolderName` no longer decides where the runtime lands.** It says `.workbuddy`, yet the binaries (260 MB+) and userData still live in `~/.workbuddy-ai`. This tool therefore **leaves the field alone** — changing it saves no space and may split logs from the runtime.


10. **The first launch after switching regions may fail to initialise plugins.** Symptom: the chat keeps spinning with no reply, and `~/.workbuddy/logs/main.log` shows `Failed to initialize plugins` / `daemon unavailable`. The plugin marketplace and extension declarations still belong to the old region until the new region's cloud config is fetched once. **Quit completely (tray included) and start again** — the second launch reads the cached config and recovers.

## Rollback

Every switch backs up first and prints the path. To roll back, copy that `.bak-*` back over `product.json`. Worst case, reinstall WorkBuddy — the config returns to factory state.

## Compatibility

| Target | Status |
| --- | --- |
| Windows 10/11 x64 | ✅ verified (5.11.7.44923190) |
| macOS | ⚠️ path detection implemented, untested |
| Linux | ⚠️ path detection implemented, untested |
| 5.11.x line | ✅ field table extracted from this version |
| Other major versions | ⚠️ run `--check` first |

The field table lives in `region-delta.mjs`. If the region fields ever change upstream, that is the only file to edit.

### PowerShell version

`switch.ps1` and `menu.ps1` are tested on both PowerShell 5.1 (bundled with Windows) and PowerShell 7.

Both files are saved as **UTF-8 with BOM**. This is a hard requirement: PowerShell 5.1 interprets UTF-8 without a BOM using the system ANSI code page, which turns every Chinese string into mojibake and makes the script fail to parse — and since `switch-menu.cmd` falls back to PowerShell 5.1 when `pwsh` is absent, that fallback path is exactly what breaks first. Many editors save UTF-8 without a BOM by default, so after touching either file run:

```bash
node tools/verify.mjs
```

It checks four things: both `.ps1` files carry a BOM, every `.mjs` parses, `switch-menu.cmd` is pure ASCII (cmd reads the ANSI code page, non-ASCII turns to garbage), and no hard-coded absolute paths crept back in.

## Self-check

```bash
node tools/verify.mjs            # repo health — for people changing the code
node doctor.mjs                  # current installation — for users
node build-profiles.mjs --check  # which region is active, writes nothing
```

`verify.mjs` is for maintainers, `doctor.mjs` is for users. They do not overlap.

## Disclaimer

Unofficial third-party tool. Not affiliated with, authorized by, or endorsed by Tencent.

It modifies a local configuration file to change the client's runtime region setting. Doing so:

- may conflict with the software's terms of service
- may break after a client upgrade
- may behave unexpectedly if server-side policy changes

Before using it, confirm for yourself that the region you are switching to is available in your jurisdiction, that your account is valid there, and that you accept these risks.

Provided under the MIT license, without warranty of any kind. The author is not liable for account issues, data loss, or service interruption arising from its use.

If you simply want the China build, installing it through official channels is always the more robust option. This project targets the case where you have one installation and need to move between two region settings.

## License

[MIT](LICENSE)
