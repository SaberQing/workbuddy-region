[CmdletBinding()]
param(
    # WorkBuddy 安装目录。留空则自动探测，或读环境变量 WORKBUDDY_HOME。
    [string]$AppDir,

    # 界面语言：zh | en。留空则用首次选择保存的语言。
    [string]$Lang,

    [switch]$SelfTest
)

$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding } catch { }

# ── 界面语言：首次打开时询问一次，之后读同目录的 lang.txt ───────────────────
. (Join-Path $PSScriptRoot 'locale.ps1')

function Read-LangChoice {
    Write-Host ''
    Write-Host '  ----------------------------------------------------------------' -ForegroundColor DarkGray
    Write-Host '              选择界面语言 / Choose your language' -ForegroundColor Cyan
    Write-Host '  ----------------------------------------------------------------' -ForegroundColor DarkGray
    Write-Host ''
    Write-Host '     [1]  中文' -ForegroundColor Yellow
    Write-Host '     [2]  English' -ForegroundColor Yellow
    Write-Host ''
    $a = Read-Host '  请选择 / Select [1]'
    if ($null -eq $a) { return $null }
    $a = $a.Trim().ToLower()
    if ($a -eq '2' -or $a -eq 'en') { return 'en' }
    return 'zh'
}

if ($Lang) {
    $script:UiLang = if ($Lang -like 'en*') { 'en' } else { 'zh' }
} else {
    $script:UiLang = Get-SavedLang
}
if (-not $script:UiLang) {
    if ($SelfTest) {
        $script:UiLang = 'zh'
    } else {
        try { Clear-Host } catch { }
        Write-Host ''
        Write-Host '  ================================================================' -ForegroundColor DarkCyan
        Write-Host '                  W o r k B u d d y   Region Switcher' -ForegroundColor Cyan
        Write-Host '  ================================================================' -ForegroundColor DarkCyan
        $pick = Read-LangChoice
        if (-not $pick) { $pick = 'zh' }
        $script:UiLang = $pick
        [void](Save-Lang $pick)
    }
}
$T = Get-UiText $script:UiLang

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

if (-not $AppDir) { $AppDir = Find-AppDir }
if (-not $AppDir) {
    Write-Host ''
    Write-Host $T.no_install -ForegroundColor Red
    Write-Host ''
    Write-Host $T.searched
    foreach ($d in 'C', 'D', 'E', 'F') {
        foreach ($n in 'WorkBuddyAI', 'WorkBuddy') { Write-Host "    ${d}:\$n" }
    }
    Write-Host ''
    Write-Host $T.hint_appdir_menu -ForegroundColor Yellow
    Write-Host $T.hint_usage
    Write-Host $T.hint_env_menu
    Write-Host $T.hint_sig
    Write-Host ''
    Read-Host $T.enter_exit | Out-Null
    exit 2
}

$Root       = $AppDir
$CliDir     = Join-Path $Root 'resources\app.asar.unpacked\cli'
$Live       = Join-Path $CliDir 'product.json'
$ProfDir    = $PSScriptRoot
# 数据目录名由 product.json 决定，别写死 .workbuddy-ai
$_cfgName   = '.workbuddy-ai'
if (Test-Path $Live) {
    try {
        $_cfg = Get-Content -Raw -Encoding UTF8 $Live | ConvertFrom-Json
        if ($_cfg.config.customUserDataDir) { $_cfgName = $_cfg.config.customUserDataDir }
        elseif ($_cfg.dataFolderName) { $_cfgName = $_cfg.dataFolderName }
    } catch { }
}
$ConfigDir  = Join-Path $env:USERPROFILE $_cfgName
$CacheDir   = Join-Path $ConfigDir 'cache'
$UpdateFile = Join-Path $CacheDir 'update-endpoint.json'
$AuthDir    = Join-Path $env:LOCALAPPDATA 'CodeBuddyExtension\Data\Public\auth'
$Exe        = Join-Path $Root 'WorkBuddyAI.exe'
if (-not (Test-Path $Exe)) { $Exe = Join-Path $Root 'WorkBuddy.exe' }
$ProcNames  = @('WorkBuddyAI', 'WorkBuddy', 'workbuddy-editor-sdk-supervisor')

$NameCn = @{ cn = $T.r_cn; ai = $T.r_ai; unknown = $T.r_unknown; missing = $T.r_missing }
$NameEn = @{ cn = 'CN'; ai = 'AI'; unknown = '???'; missing = 'MISSING' }
$EpOf   = @{ cn = 'https://www.workbuddy.cn'; ai = 'https://www.workbuddy.ai' }

function Get-RegionOfPath([string]$P) {
    if (-not (Test-Path -LiteralPath $P)) { return 'missing' }
    try { $o = Get-Content -Raw -Encoding UTF8 -LiteralPath $P | ConvertFrom-Json }
    catch { return 'unknown' }
    $ep = [string]$o.endpoint
    if ($ep -match 'workbuddy\.cn') { return 'cn' }
    if ($ep -match 'workbuddy\.ai') { return 'ai' }
    return 'unknown'
}

function Get-ProfilePath([string]$R) { Join-Path $ProfDir "product.$R.json" }

function Get-RunningProcs {
    $list = @()
    foreach ($n in $ProcNames) {
        $p = Get-Process -Name $n -ErrorAction SilentlyContinue
        if ($p) { $list += $p }
    }
    return $list
}

function Get-AuthState([string]$R) {
    $id = if ($R -eq 'cn') { 'workbuddy-desktop' } else { 'workbuddy-desktop-ai' }
    $f = Join-Path $AuthDir "$id.info"
    if (Test-Path -LiteralPath $f) { return $true } else { return $false }
}

function Write-Rule([string]$Color = 'DarkGray') {
    Write-Host ('  ' + ('-' * 66)) -ForegroundColor $Color
}

function Show-Header {
    Write-Host ''
    Write-Host '  ================================================================' -ForegroundColor Cyan
    Write-Host $T.hdr_title                 -ForegroundColor Cyan
    Write-Host $T.hdr_sub                    -ForegroundColor DarkCyan
    Write-Host '  ================================================================' -ForegroundColor Cyan
}

function Show-Status {
    $liveR   = Get-RegionOfPath $Live
    $procs   = Get-RunningProcs
    $liveVer = ''
    $liveMod = ''
    if (Test-Path -LiteralPath $Live) {
        try {
            $j = Get-Content -Raw -Encoding UTF8 -LiteralPath $Live | ConvertFrom-Json
            $liveVer = [string]$j.genieVersion
        } catch { }
        $liveMod = (Get-Item -LiteralPath $Live).LastWriteTime.ToString('MM-dd HH:mm')
    }
    $upd = $T.st_pending_full
    if (Test-Path -LiteralPath $UpdateFile) {
        try { $upd = [string](Get-Content -Raw -Encoding UTF8 -LiteralPath $UpdateFile | ConvertFrom-Json).endpoint } catch { }
    }

    Write-Host ''
    $color = if ($liveR -eq 'cn') { 'Yellow' } elseif ($liveR -eq 'ai') { 'Cyan' } else { 'Red' }
    Write-Host $T.st_region -NoNewline
    Write-Host ("{0}  ({1})" -f $NameCn[$liveR], $(if ($EpOf[$liveR]) { $EpOf[$liveR] } else { '?' })) -ForegroundColor $color

    Write-Host $T.st_version -NoNewline
    Write-Host ($T.st_ver_fmt -f $(if ($liveVer) { $liveVer } else { '?' }), $(if ($liveMod) { $liveMod } else { '?' })) -ForegroundColor Gray

    Write-Host $T.st_running -NoNewline
    if ($procs.Count -gt 0) {
        Write-Host ($T.st_running_n -f $procs.Count) -ForegroundColor Green
    } else {
        Write-Host $T.st_not_running -ForegroundColor DarkGray
    }

    Write-Host $T.st_auth -NoNewline
    $cnOk = Get-AuthState 'cn'; $aiOk = Get-AuthState 'ai'
    Write-Host $T.st_cn -NoNewline
    if ($cnOk) { Write-Host $T.st_signed -NoNewline -ForegroundColor Green } else { Write-Host $T.st_unsigned -NoNewline -ForegroundColor DarkGray }
    Write-Host $T.st_ai -NoNewline
    if ($aiOk) { Write-Host $T.st_signed -ForegroundColor Green } else { Write-Host $T.st_unsigned -ForegroundColor DarkGray }

    Write-Host $T.st_update -NoNewline
    $updOk = ($upd -match 'workbuddy\.(cn|ai)')
    $updSame = ($liveR -ne 'unknown') -and ($upd -eq $EpOf[$liveR])
    if (-not $updOk) {
        Write-Host ($upd + $T.st_pending) -ForegroundColor DarkGray
    } elseif ($updSame) {
        Write-Host ($upd + $T.st_match) -ForegroundColor Green
    } else {
        Write-Host ($upd + $T.st_mismatch) -ForegroundColor Yellow
    }
}

function Show-Menu {
    Write-Rule
    Write-Host ''
    Write-Host $T.m_cn -ForegroundColor Yellow
    Write-Host $T.m_ai -ForegroundColor Cyan
    Write-Host ''
    Write-Host $T.m_more -ForegroundColor DarkGray
    Write-Host ''
    Write-Rule
    Write-Host ''
}

function Write-LiveFrom([string]$Src) {
    # 先写同目录 .tmp 再原子改名，避免切换途中窗口被关掉留下半截文件
    $tmp = $Live + '.tmp'
    Copy-Item -LiteralPath $Src -Destination $tmp -Force
    Move-Item -LiteralPath $tmp -Destination $Live -Force
}

function Start-AppDetached {
    # 关键：不能直接 Start-Process 起 exe。
    # PowerShell 7 的 Start-Process 默认 UseShellExecute=$false，
    # 走 CreateProcess 直接建子进程 —— 它会继承 cmd 的控制台 Job。
    # 关窗口时 Console Host 会 TerminateJobObject，把 WorkBuddy 整组进程一起结束。
    # 走 explorer.exe 转一手（ShellExecuteEx），新进程的父是 explorer，不在这个 Job 里。
    # 实测（2026-12-04）：explorer 传完整绝对路径时新进程 parent=explorer.exe；
    # 只传相对名 notepad.exe 会失败，所以必须给绝对路径。
    $launched = $false
    try {
        Start-Process -FilePath 'explorer.exe' -ArgumentList ('"' + $Exe + '"') -WorkingDirectory $Root -ErrorAction Stop | Out-Null
        $launched = $true
    } catch { }

    if (-not $launched) {
        # 兜底：WMI 创建，父进程是 WmiPrvSE，同样不在本控制台 Job 里
        try {
            $r = Invoke-CimMethod -ClassName Win32_Process -MethodName Create -Arguments @{ CommandLine = ('"' + $Exe + '"') } -ErrorAction Stop
            if ($r.ReturnValue -eq 0) { $launched = $true }
        } catch { }
    }

    if (-not $launched) {
        # 最后兜底：能起来就行，代价是关窗口会带走它
        try { Start-Process -FilePath $Exe -WorkingDirectory $Root | Out-Null } catch { }
    }

    # 最多等 6 秒，确认主进程真的出现在进程表里
    for ($i = 0; $i -lt 12; $i++) {
        Start-Sleep -Milliseconds 500
        $p = @(Get-Process -Name 'WorkBuddyAI' -ErrorAction SilentlyContinue)
        if ($p.Count -gt 0) { return $true }
    }
    return $false
}

function Invoke-Switch([string]$Target) {
    Write-Host ''
    Write-Host ($T.sw_preparing + $NameCn[$Target]) -ForegroundColor White

    $cur = Get-RegionOfPath $Live
    $profPath = Get-ProfilePath $Target

    # --- 防呆 1: 目标 profile 必须存在 ---
    if (-not (Test-Path -LiteralPath $profPath)) {
        Write-Host ($T.sw_no_profile + $profPath) -ForegroundColor Red
        Write-Host ('      ' + $T.pls_run + 'node ' + $ProfDir + '\build-profiles.mjs') -ForegroundColor Yellow
        return
    }
    $profR = Get-RegionOfPath $profPath
    if ($profR -ne $Target) {
        Write-Host ($T.sw_profile_bad + $Target + $T.sw_actual + $profR) -ForegroundColor Red
        Write-Host $T.sw_regen -ForegroundColor Yellow
        return
    }

    # --- 防呆 2: 已是目标区域 ---
    if ($cur -eq $Target) {
        Write-Host ($T.sw_already + $NameCn[$Target] + $T.sw_no_need) -ForegroundColor Yellow
        $ans = Read-Host $T.sw_force
        if ($ans -notmatch '^[yY]$') { Write-Host $T.sw_cancelled -ForegroundColor DarkGray; return }
    }

    # --- 防呆 3: 版本一致性 ---
    try {
        $liveVer = [string](Get-Content -Raw -Encoding UTF8 -LiteralPath $Live | ConvertFrom-Json).genieVersion
        $profVer = [string](Get-Content -Raw -Encoding UTF8 -LiteralPath $profPath | ConvertFrom-Json).genieVersion
    } catch {
        Write-Host $T.sw_ver_fail -ForegroundColor Red
        return
    }
    if ($liveVer -ne $profVer) {
        Write-Host ($T.sw_ver_mismatch + $liveVer + $T.sw_profile_is + $profVer) -ForegroundColor Yellow
        Write-Host $T.sw_upgraded -ForegroundColor Yellow
        $ans = Read-Host $T.sw_cont
        if ($ans -notmatch '^[yY]$') { Write-Host $T.sw_cancel_regen -ForegroundColor DarkGray; return }
    }

    # --- 防呆 4: 进程必须退净 ---
    $procs = Get-RunningProcs
    if ($procs.Count -gt 0) {
        Write-Host ($T.sw_running + (($procs | ForEach-Object { $_.ProcessName + '(' + $_.Id + ')' }) -join ', ')) -ForegroundColor Yellow
        Write-Host $T.sw_mem1 -ForegroundColor Yellow
        Write-Host $T.sw_mem2 -ForegroundColor Yellow
        Write-Host ''
        Write-Host $T.sw_quit_app -ForegroundColor White
        Write-Host $T.sw_or_k -ForegroundColor DarkYellow
        $ans = Read-Host $T.sw_kill_prompt
        if ($ans -notmatch '^[kK]$') {
            Write-Host $T.sw_cancel_manual -ForegroundColor DarkGray
            return
        }
        foreach ($p in $procs) {
            try { Stop-Process -Id $p.Id -Force -ErrorAction Stop } catch { }
        }
        Start-Sleep -Seconds 3
        $left = Get-RunningProcs
        if ($left.Count -gt 0) {
            Write-Host ($T.sw_still_left + $left.Count + $T.sw_left_exit) -ForegroundColor Red
            Write-Host $T.sw_taskmgr -ForegroundColor Yellow
            return
        }
        Write-Host $T.sw_all_gone -ForegroundColor Green
    }

    # --- 防呆 5: 最终确认 ---
    Write-Host ''
    Write-Host ($T.sw_about + $NameCn[$cur] + $T.sw_to + $NameCn[$Target]) -ForegroundColor White
    Write-Host ('      endpoint : ' + $(if ($EpOf[$cur]) { $EpOf[$cur] } else { '?' }) + '  ->  ' + $EpOf[$Target]) -ForegroundColor Gray
    $ans = Read-Host $T.sw_confirm
    if ($ans -notmatch '^[yY]$') { Write-Host $T.sw_cancelled -ForegroundColor DarkGray; return }

    # --- 执行 ---
    Write-Host ''
    $stamp  = Get-Date -Format 'yyyyMMdd-HHmmss'
    $backup = Join-Path $CliDir ("product.json.bak-$stamp")
    try {
        Copy-Item -LiteralPath $Live -Destination $backup -Force
        Write-Host ($T.sw_backed + (Split-Path $backup -Leaf)) -ForegroundColor Green
    } catch {
        Write-Host $T.sw_backup_fail -ForegroundColor Red
        Write-Host ('      ' + $_.Exception.Message) -ForegroundColor DarkRed
        return
    }

    try {
        Write-LiveFrom $profPath
        Write-Host ($T.sw_written + (Split-Path $profPath -Leaf) + '  ->  product.json') -ForegroundColor Green
    } catch {
        Write-Host $T.sw_write_fail -ForegroundColor Red
        Copy-Item -LiteralPath $backup -Destination $Live -Force
        Write-Host $T.sw_restored -ForegroundColor Yellow
        return
    }

    # 清远端配置缓存
    $cleared = 0
    if (Test-Path -LiteralPath $CacheDir) {
        $spill = Get-ChildItem -LiteralPath $CacheDir -Filter 'acc-product-config-v3-*.json' -ErrorAction SilentlyContinue
        if ($spill) {
            $cleared = @($spill).Count
            $spill | Remove-Item -Force -ErrorAction SilentlyContinue
        }
    }
    Write-Host ($T.sw_cleared + $cleared + $T.sw_count_unit) -ForegroundColor Green

    # 纠正更新端点
    if (Test-Path -LiteralPath $UpdateFile) {
        $curEp = ''
        try { $curEp = [string](Get-Content -Raw -Encoding UTF8 -LiteralPath $UpdateFile | ConvertFrom-Json).endpoint } catch { }
        if ($curEp -ne $EpOf[$Target]) {
            [pscustomobject]@{ endpoint = $EpOf[$Target] } | ConvertTo-Json -Compress |
                Set-Content -Encoding UTF8 -NoNewline -LiteralPath $UpdateFile
            Write-Host ($T.sw_upd_moved + $curEp + '  ->  ' + $EpOf[$Target]) -ForegroundColor Green
        } else {
            Write-Host $T.sw_upd_ok -ForegroundColor Green
        }
    } else {
        Write-Host $T.sw_upd_missing -ForegroundColor Green
    }

    # --- 回读校验 ---
    $after = Get-RegionOfPath $Live
    if ($after -ne $Target) {
        Write-Host ($T.sw_verify_fail + $NameCn[$after]) -ForegroundColor Red
        Write-Host $T.sw_rolling -ForegroundColor Yellow
        Copy-Item -LiteralPath $backup -Destination $Live -Force
        Write-Host $T.sw_rolled -ForegroundColor Yellow
        return
    }
    Write-Host ($T.sw_verified + $NameCn[$after]) -ForegroundColor Green

    if (-not (Get-AuthState $Target)) {
        Write-Host ''
        Write-Host ('  [!] ' + $NameCn[$Target] + $T.sw_no_login_pre + $(if ($Target -eq 'cn') { $T.sw_acct_cn } else { $T.sw_acct_ai }) + $T.sw_login_once) -ForegroundColor Yellow
        Write-Host ($T.sw_other_pre + $(if ($Target -eq 'cn') { 'workbuddy-desktop-ai.info' } else { 'workbuddy-desktop.info' }) + $T.sw_other_post) -ForegroundColor DarkGray
    }

    Write-Host ''
    $ans = Read-Host $T.sw_launch_q
    if ($ans -notmatch '^[nN]$') {
        Write-Host $T.sw_launching -NoNewline -ForegroundColor Gray
        if (Start-AppDetached) {
            Write-Host '  ok' -ForegroundColor Green
            Write-Host ''
            Write-Host $T.sw_launched -ForegroundColor Green
            Write-Host $T.sw_can_close -ForegroundColor DarkGray
            Write-Host ''
            Read-Host $T.sw_enter_close
            exit 0
        } else {
            Write-Host '  x' -ForegroundColor Red
            Write-Host ''
            Write-Host $T.sw_timeout -ForegroundColor Yellow
            Write-Host ($T.sw_dblclick + $Exe) -ForegroundColor Yellow
            Write-Host $T.sw_switch_done -ForegroundColor DarkGray
        }
    } else {
        Write-Host '' 
        Write-Host ($T.sw_later + $Exe) -ForegroundColor DarkGray
    }
    Write-Host ''
    Write-Host $T.sw_rollback_cmd -NoNewline -ForegroundColor DarkGray
    Write-Host ("pwsh -File $ProfDir\switch.ps1 -Region " + $(if ($Target -eq 'cn') { 'ai' } else { 'cn' })) -ForegroundColor DarkGray
}

function Show-Detail {
    Write-Host ''
    Write-Host $T.dt_title -ForegroundColor Cyan
    $liveR = Get-RegionOfPath $Live
    Write-Host ('  product.json      : ' + $Live)
    Write-Host ($T.dt_region + $NameCn[$liveR])
    if (Test-Path -LiteralPath $Live) {
        try {
            $j = Get-Content -Raw -Encoding UTF8 -LiteralPath $Live | ConvertFrom-Json
            Write-Host ('  endpoint          : ' + $j.endpoint)
            Write-Host ('  isOversea         : ' + $(if ($null -eq $j.isOversea) { $T.dt_no_iso } else { [string]$j.isOversea }))
            Write-Host ('  authentication.id : ' + $j.authentication.id)
            Write-Host ('  dataFolderName    : ' + $j.dataFolderName)
            Write-Host ('  genieVersion      : ' + $j.genieVersion)
            Write-Host ('  startupForceAutoU : ' + $(if ($null -eq $j.updates.startupForceAutoUpdate) { $T.dt_no_force } else { [string]$j.updates.startupForceAutoUpdate }))
            Write-Host ('  models            : ' + $j.models.Count + $T.sw_count_unit)
        } catch {
            Write-Host $T.dt_parse_fail -ForegroundColor Red
        }
    }
    Write-Host ''
    Write-Host $T.dt_profiles -ForegroundColor Cyan
    foreach ($r in @('cn', 'ai')) {
        $p = Get-ProfilePath $r
        if (Test-Path -LiteralPath $p) {
            $sz = [math]::Round((Get-Item -LiteralPath $p).Length / 1KB)
            $rr = Get-RegionOfPath $p
            $tag = if ($rr -eq $r) { 'ok' } else { $T.dt_bad + $rr }
            Write-Host ('    product.{0}.json   {1,4} KB   {2}' -f $r, $sz, $tag) -ForegroundColor $(if ($rr -eq $r) { 'Gray' } else { 'Red' })
        } else {
            Write-Host ($T.dt_missing_fmt -f $r) -ForegroundColor Red
        }
    }
    Write-Host ''
    Write-Host $T.dt_backups -ForegroundColor Cyan
    $baks = Get-ChildItem -LiteralPath $CliDir -Filter 'product.json.bak-*' -ErrorAction SilentlyContinue |
        Sort-Object LastWriteTime -Descending | Select-Object -First 5
    if ($baks) {
        foreach ($b in $baks) {
            $r = Get-RegionOfPath $b.FullName
            Write-Host ('    {0}   {1}   {2}' -f $b.Name, $NameCn[$r], $b.LastWriteTime.ToString('MM-dd HH:mm')) -ForegroundColor DarkGray
        }
    } else {
        Write-Host $T.dt_none -ForegroundColor DarkGray
    }
    Write-Host ''
    Read-Host $T.dt_back
}

# ============ 自检模式 ============
if ($SelfTest) {
    Write-Host 'SELFTEST'
    Write-Host ('  live        = ' + (Get-RegionOfPath $Live))
    Write-Host ('  profile.cn  = ' + (Get-RegionOfPath (Get-ProfilePath 'cn')))
    Write-Host ('  profile.ai  = ' + (Get-RegionOfPath (Get-ProfilePath 'ai')))
    Write-Host ('  running     = ' + (Get-RunningProcs).Count)
    Write-Host ('  auth.cn     = ' + (Get-AuthState 'cn'))
    Write-Host ('  auth.ai     = ' + (Get-AuthState 'ai'))
    Write-Host ('  exe         = ' + (Test-Path -LiteralPath $Exe))
    Write-Host $T.mi_selftest_ok
    exit 0
}

# ============ 主循环 ============
if (-not (Test-Path -LiteralPath $Live)) {
    Write-Host ''
    Write-Host ($T.mi_no_live + $Live) -ForegroundColor Red
    Write-Host $T.mi_not_here -ForegroundColor Yellow
    Read-Host $T.enter_exit
    exit 1
}

while ($true) {
    try { Clear-Host } catch { }
    Show-Header
    Show-Status
    Show-Menu
    $key = Read-Host $T.m_prompt
    if ($null -eq $key) { Write-Host ''; Write-Host $T.mi_input_end -ForegroundColor DarkGray; exit 0 }
    $k = $key.Trim()

    switch -Regex ($k) {
        '^1$' { Invoke-Switch 'cn'; Write-Host ''; Read-Host $T.dt_back }
        '^2$' { Invoke-Switch 'ai'; Write-Host ''; Read-Host $T.dt_back }
        '^3$' { Show-Detail }
        '^[lL]$' {
            $nl = Read-LangChoice
            if ($nl) {
                [void](Save-Lang $nl)
                $script:UiLang = $nl
                $T = Get-UiText $nl
            }
            continue
        }
        '^[rR]$' { }
        '^[qQ]$' { Write-Host ''; Write-Host $T.mi_bye -ForegroundColor DarkGray; Write-Host ''; exit 0 }
        '^\s*$' { }
        default {
            Write-Host ''
            Write-Host ($T.mi_invalid + $k + $T.mi_invalid_tail) -ForegroundColor Red
            Start-Sleep -Milliseconds 900
        }
    }
}
