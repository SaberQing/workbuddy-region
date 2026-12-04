#
#  WorkBuddy 区域切换（命令行版）
#
#  用法:
#    .\switch.ps1 -Region cn
#    .\switch.ps1 -Region ai -AppDir "D:\WorkBuddyAI"
#
#  执行前必须完全退出 WorkBuddy（含托盘图标）。
#
param(
  [Parameter(Mandatory = $true)]
  [ValidateSet('ai', 'cn')]
  [string]$Region,

  # WorkBuddy 安装目录。留空则自动探测，或读环境变量 WORKBUDDY_HOME。
  [string]$AppDir,

  # 登录态目录。留空则用默认位置。
  [string]$AuthDir,

  # 界面语言：zh | en。留空则用首次选择保存的语言。
  [string]$Lang
)

$ErrorActionPreference = 'Stop'

# ── 界面语言：读首次选择保存的 lang.txt，缺失时用中文 ───────────────────────
. (Join-Path $PSScriptRoot 'locale.ps1')
if ($Lang) {
    $script:UiLang = if ($Lang -like 'en*') { 'en' } else { 'zh' }
} else {
    $script:UiLang = Get-SavedLang
    if (-not $script:UiLang) { $script:UiLang = 'zh' }
}
$T = Get-UiText $script:UiLang

# ── 定位安装目录 ───────────────────────────────────────────────────────────
function Find-AppDir {
  $cands = @()
  if ($env:WORKBUDDY_HOME) { $cands += $env:WORKBUDDY_HOME }
  foreach ($d in 'C', 'D', 'E', 'F') {
    foreach ($n in 'WorkBuddyAI', 'WorkBuddy') {
      $cands += "${d}:\$n"
      $cands += "${d}:\Program Files\$n"
    }
  }
  foreach ($c in $cands) {
    if (Test-Path (Join-Path $c 'resources\app.asar.unpacked\cli\product.json')) { return $c }
  }
  return $null
}

if (-not $AppDir) {
  $AppDir = Find-AppDir
  if (-not $AppDir) {
    Write-Host ''
    Write-Host $T.no_install -ForegroundColor Red
    Write-Host ''
    Write-Host $T.searched
    foreach ($d in 'C', 'D', 'E', 'F') {
      foreach ($n in 'WorkBuddyAI', 'WorkBuddy') { Write-Host "    ${d}:\$n" }
    }
    Write-Host ''
    Write-Host $T.hint_appdir_cmd
    Write-Host $T.hint_usage
    Write-Host $T.hint_env_cmd
    Write-Host $T.hint_sig
    Write-Host ''
    exit 2
  }
}

$CliDir = Join-Path $AppDir 'resources\app.asar.unpacked\cli'
$Live   = Join-Path $CliDir 'product.json'
if (-not (Test-Path $Live)) {
  Write-Host ''
  Write-Host ($T.cw_no_product + $AppDir) -ForegroundColor Red
  Write-Host ($T.cw_expected + $Live)
  Write-Host ''
  Write-Host $T.cw_confirm_appdir
  Write-Host $T.cw_not_data
  Write-Host ''
  exit 2
}

# 配置档在脚本同目录，跟着仓库走
$ProfDir = $PSScriptRoot
$Profile = Join-Path $ProfDir "product.$Region.json"

# 数据目录名由 product.json 自己决定（dataFolderName / config.customUserDataDir），
# 这里读一次，避免把 .workbuddy 写死成 .workbuddy-ai。
try { $cfgJson = Get-Content -Raw -Encoding UTF8 $Live | ConvertFrom-Json }
catch {
  Write-Host ''
  Write-Host ($T.cw_live_bad + $Live) -ForegroundColor Red
  Write-Host $T.cw_file_broken
  Write-Host "    Copy-Item (Get-ChildItem '$CliDir\product.json.bak-*' | Sort-Object Name -Descending | Select-Object -First 1).FullName '$Live' -Force"
  Write-Host ''
  exit 2
}
$cfgName  = $cfgJson.config.customUserDataDir
if (-not $cfgName) { $cfgName = $cfgJson.dataFolderName }
if (-not $cfgName) { $cfgName = '.workbuddy-ai' }
$ConfigDir  = Join-Path $env:USERPROFILE $cfgName
$CacheDir   = Join-Path $ConfigDir 'cache'
$UpdateFile = Join-Path $CacheDir 'update-endpoint.json'

if (-not $AuthDir) { $AuthDir = Join-Path $env:LOCALAPPDATA 'CodeBuddyExtension\Data\Public\auth' }

function Write-Step($m) { Write-Host "  $m" }
function Write-Ok($m)   { Write-Host "  [ok]   $m" -ForegroundColor Green }
function Write-W($m)    { Write-Host "  [warn] $m" -ForegroundColor Yellow }

Write-Host ''
Write-Host ($T.cw_title + $Region) -ForegroundColor Cyan
Write-Host "  app: $AppDir"
Write-Host ''

# ── 1. 进程必须退净 ───────────────────────────────────────────────────────
$procs = Get-Process -Name 'WorkBuddyAI', 'WorkBuddy', 'workbuddy-editor-sdk-supervisor' -ErrorAction SilentlyContinue
if ($procs) {
  Write-Host ($T.cw_running_pid + ($procs.Id -join ', ') + ')') -ForegroundColor Yellow
  Write-Host $T.cw_quit1 -ForegroundColor Yellow
  Write-Host $T.cw_quit2 -ForegroundColor Yellow
  exit 1
}
Write-Ok $T.cw_procs_gone

# ── 2. 配置档校验 ─────────────────────────────────────────────────────────
if (-not (Test-Path $Profile)) {
  Write-Host ''
  Write-Host ($T.cw_no_profile + $Profile) -ForegroundColor Red
  Write-Host $T.cw_gen_once
  Write-Host '    node build-profiles.mjs'
  Write-Host ''
  exit 2
}

try { $json = Get-Content -Raw -Encoding UTF8 $Profile | ConvertFrom-Json }
catch {
  Write-Host ''
  Write-Host ($T.cw_bad_json + $Profile) -ForegroundColor Red
  Write-Host $T.cw_regen
  Write-Host ''
  exit 2
}
Write-Ok ($T.cw_profile_ok_pre + [math]::Round((Get-Item $Profile).Length / 1KB) + $T.cw_profile_ok_post)

$expect = if ($Region -eq 'cn') { 'https://www.workbuddy.cn' } else { 'https://www.workbuddy.ai' }
if ($json.endpoint -ne $expect) {
  Write-Host ''
  Write-Host ($T.cw_region_bad + $Profile) -ForegroundColor Red
  Write-Host ($T.cw_ep_file + $json.endpoint + $T.cw_ep_expect + $expect)
  Write-Host $T.cw_stale
  Write-Host ''
  exit 2
}
Write-Ok ($T.cw_target_ep + $json.endpoint)

# ── 3. 备份 ───────────────────────────────────────────────────────────────
$stamp  = Get-Date -Format 'yyyyMMdd-HHmmss'
$backup = Join-Path $CliDir "product.json.bak-$stamp"
Copy-Item -LiteralPath $Live -Destination $backup -Force
Write-Ok ($T.cw_backed + 'product.json.bak-' + $stamp)

# ── 4. 原子替换（写 .tmp 再改名，中途中断不会留半截文件）─────────────────
$tmp = "$Live.tmp"
Copy-Item -LiteralPath $Profile -Destination $tmp -Force
Move-Item -LiteralPath $tmp -Destination $Live -Force
Write-Ok ($T.cw_wrote + 'product.' + $Region + '.json')

# ── 5. 清服务端下发缓存（否则首屏还显示对方区域的模型/功能）──────────────
if (Test-Path $CacheDir) {
  $spill = Get-ChildItem -LiteralPath $CacheDir -Filter 'acc-product-config-v3-*.json' -ErrorAction SilentlyContinue
  if ($spill) {
    $spill | Remove-Item -Force
    Write-Ok ($T.cw_cleared_pre + @($spill).Count + $T.cw_cleared_post)
  } else { Write-Step $T.cw_no_cache }
}

# ── 6. 同步更新端点（更新域名跟随 endpoint 推导，不同步会打到旧域）──────
if (Test-Path $UpdateFile) {
  $cur = (Get-Content -Raw -Encoding UTF8 $UpdateFile | ConvertFrom-Json).endpoint
  if ($cur -ne $expect) {
    [pscustomobject]@{ endpoint = $expect } | ConvertTo-Json -Compress | Set-Content -Encoding UTF8 -NoNewline $UpdateFile
    Write-Ok "update-endpoint.json  $cur → $expect"
  } else { Write-Step ($T.cw_ep_already + $expect) }
} else { Write-Step $T.cw_ep_absent }

# ── 7. 登录态 ─────────────────────────────────────────────────────────────
Write-Host ''
Write-Host "  auth files in $AuthDir :" -ForegroundColor Cyan
$infos = Get-ChildItem -LiteralPath $AuthDir -Filter '*.info' -ErrorAction SilentlyContinue
if ($infos) {
  foreach ($f in $infos) {
    Write-Step ("{0,-34} {1,8} bytes   {2}" -f $f.Name, $f.Length, $f.LastWriteTime)
  }
} else { Write-Step $T.cw_none }

$wantedId = if ($Region -eq 'cn') { 'workbuddy-desktop' } else { 'workbuddy-desktop-ai' }
if (Test-Path (Join-Path $AuthDir "$wantedId.info")) { Write-Ok ($T.cw_login_exists + $wantedId) }
else { Write-W "no login for $wantedId -- sign in after launch" }

# ── 8. 回读生效值 ─────────────────────────────────────────────────────────
Write-Host ''
Write-Host $T.cw_effective -ForegroundColor Cyan
$now = Get-Content -Raw -Encoding UTF8 $Live | ConvertFrom-Json
Write-Step ("productName            = {0}" -f $now.productName)
Write-Step ("endpoint               = {0}" -f $now.endpoint)
Write-Step ("isOversea              = {0}" -f $(if ($null -eq $now.isOversea) { '(absent)' } else { $now.isOversea }))
Write-Step ("authentication.id      = {0}" -f $now.authentication.id)
Write-Step ("dataFolderName         = {0}" -f $now.dataFolderName)
Write-Step ("genieVersion           = {0}" -f $now.genieVersion)
Write-Step ("startupForceAutoUpdate = {0}" -f $(if ($null -eq $now.updates.startupForceAutoUpdate) { '(absent)' } else { $now.updates.startupForceAutoUpdate }))
Write-Step ("models                 = {0}" -f $now.models.Count)
Write-Step ("tools / prompts        = {0} / {1}" -f $now.tools.Count, $now.prompts.Count)

Write-Host ''
Write-Host ($T.cw_done_pre + $backup + $T.cw_done_post) -ForegroundColor Cyan
Write-Host ''
