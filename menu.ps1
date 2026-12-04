[CmdletBinding()]
param(
    # WorkBuddy 安装目录。留空则自动探测，或读环境变量 WORKBUDDY_HOME。
    [string]$AppDir,
    [switch]$SelfTest
)

$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding } catch { }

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
    Write-Host '  未检测到 WorkBuddy 安装。' -ForegroundColor Red
    Write-Host ''
    Write-Host '  已查找以下位置：'
    foreach ($d in 'C', 'D', 'E', 'F') {
        foreach ($n in 'WorkBuddyAI', 'WorkBuddy') { Write-Host "    ${d}:\$n" }
    }
    Write-Host ''
    Write-Host '  如果你确认装过 WorkBuddy，可以改用命令行指定安装目录：' -ForegroundColor Yellow
    Write-Host '    .\switch.ps1 -Region cn -AppDir "C:\Users\你的名字\AppData\Local\Programs\WorkBuddy"'
    Write-Host '  或者先设环境变量 WORKBUDDY_HOME 再打开本菜单。'
    Write-Host '  安装目录的特征：里面有 WorkBuddyAI.exe（或 WorkBuddy.exe）和 resources 文件夹。'
    Write-Host ''
    Read-Host '  按回车退出' | Out-Null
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

$NameCn = @{ cn = '国内版'; ai = '国际版'; unknown = '未知'; missing = '文件缺失' }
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
    Write-Host '                  W o r k B u d d y   区域切换器'                 -ForegroundColor Cyan
    Write-Host '                  国内版  /  国际版   一键切换'                    -ForegroundColor DarkCyan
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
    $upd = '(未生成)'
    if (Test-Path -LiteralPath $UpdateFile) {
        try { $upd = [string](Get-Content -Raw -Encoding UTF8 -LiteralPath $UpdateFile | ConvertFrom-Json).endpoint } catch { }
    }

    Write-Host ''
    $color = if ($liveR -eq 'cn') { 'Yellow' } elseif ($liveR -eq 'ai') { 'Cyan' } else { 'Red' }
    Write-Host '   当前区域 : ' -NoNewline
    Write-Host ("{0}  ({1})" -f $NameCn[$liveR], $(if ($EpOf[$liveR]) { $EpOf[$liveR] } else { '?' })) -ForegroundColor $color

    Write-Host '   应用版本 : ' -NoNewline
    Write-Host ("{0}   product.json 更新于 {1}" -f $(if ($liveVer) { $liveVer } else { '?' }), $(if ($liveMod) { $liveMod } else { '?' })) -ForegroundColor Gray

    Write-Host '   运行状态 : ' -NoNewline
    if ($procs.Count -gt 0) {
        Write-Host ("运行中  ({0} 个进程)" -f $procs.Count) -ForegroundColor Green
    } else {
        Write-Host '未运行' -ForegroundColor DarkGray
    }

    Write-Host '   登录态   : ' -NoNewline
    $cnOk = Get-AuthState 'cn'; $aiOk = Get-AuthState 'ai'
    Write-Host '国内 ' -NoNewline
    if ($cnOk) { Write-Host '已登录' -NoNewline -ForegroundColor Green } else { Write-Host '未登录' -NoNewline -ForegroundColor DarkGray }
    Write-Host '   国际 ' -NoNewline
    if ($aiOk) { Write-Host '已登录' -ForegroundColor Green } else { Write-Host '未登录' -ForegroundColor DarkGray }

    Write-Host '   更新端点 : ' -NoNewline
    $updOk = ($upd -match 'workbuddy\.(cn|ai)')
    $updSame = ($liveR -ne 'unknown') -and ($upd -eq $EpOf[$liveR])
    if (-not $updOk) {
        Write-Host "$upd  (待生成)" -ForegroundColor DarkGray
    } elseif ($updSame) {
        Write-Host "$upd  一致" -ForegroundColor Green
    } else {
        Write-Host "$upd  与当前区域不一致，切换时会自动纠正" -ForegroundColor Yellow
    }
}

function Show-Menu {
    Write-Rule
    Write-Host ''
    Write-Host '     [1]  切换到  国内版   (www.workbuddy.cn)' -ForegroundColor Yellow
    Write-Host '     [2]  切换到  国际版   (www.workbuddy.ai)' -ForegroundColor Cyan
    Write-Host ''
    Write-Host '     [3]  查看详细状态       [R] 刷新       [Q] 退出' -ForegroundColor DarkGray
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
    Write-Host ('  >> 准备切换到 ' + $NameCn[$Target]) -ForegroundColor White

    $cur = Get-RegionOfPath $Live
    $profPath = Get-ProfilePath $Target

    # --- 防呆 1: 目标 profile 必须存在 ---
    if (-not (Test-Path -LiteralPath $profPath)) {
        Write-Host ('  [X] 找不到配置档：' + $profPath) -ForegroundColor Red
        Write-Host "      请先运行：node $ProfDir\build-profiles.mjs" -ForegroundColor Yellow
        return
    }
    $profR = Get-RegionOfPath $profPath
    if ($profR -ne $Target) {
        Write-Host ('  [X] 配置档内容异常：期望 ' + $Target + '，实际 ' + $profR) -ForegroundColor Red
        Write-Host '      请重新运行 build-profiles.mjs 生成' -ForegroundColor Yellow
        return
    }

    # --- 防呆 2: 已是目标区域 ---
    if ($cur -eq $Target) {
        Write-Host ('  [!] 当前已经是 ' + $NameCn[$Target] + '，无需切换。') -ForegroundColor Yellow
        $ans = Read-Host '      仍要强制重写一遍吗？(y/N)'
        if ($ans -notmatch '^[yY]$') { Write-Host '      已取消。' -ForegroundColor DarkGray; return }
    }

    # --- 防呆 3: 版本一致性 ---
    try {
        $liveVer = [string](Get-Content -Raw -Encoding UTF8 -LiteralPath $Live | ConvertFrom-Json).genieVersion
        $profVer = [string](Get-Content -Raw -Encoding UTF8 -LiteralPath $profPath | ConvertFrom-Json).genieVersion
    } catch {
        Write-Host '  [X] 读取版本号失败，product.json 可能损坏' -ForegroundColor Red
        return
    }
    if ($liveVer -ne $profVer) {
        Write-Host ('  [!] 版本不一致：已安装 ' + $liveVer + '，配置档 ' + $profVer) -ForegroundColor Yellow
        Write-Host '      应用可能已升级。建议先运行 build-profiles.mjs 重新生成配置档。' -ForegroundColor Yellow
        $ans = Read-Host '      仍要继续吗？(y/N)'
        if ($ans -notmatch '^[yY]$') { Write-Host '      已取消，请先重新生成配置档。' -ForegroundColor DarkGray; return }
    }

    # --- 防呆 4: 进程必须退净 ---
    $procs = Get-RunningProcs
    if ($procs.Count -gt 0) {
        Write-Host ('  [!] WorkBuddy 正在运行：' + (($procs | ForEach-Object { $_.ProcessName + '(' + $_.Id + ')' }) -join ', ')) -ForegroundColor Yellow
        Write-Host '      product.json 在启动时读入内存，运行中改写不会生效，' -ForegroundColor Yellow
        Write-Host '      而且退出时可能被内存里的旧值覆盖回去。' -ForegroundColor Yellow
        Write-Host ''
        Write-Host '      请先完全退出应用（含托盘图标右键 → 退出）。' -ForegroundColor White
        Write-Host '      或者输入 K 由本程序强制结束进程（未保存的内容会丢失）。' -ForegroundColor DarkYellow
        $ans = Read-Host '      强制结束并继续？(K=强制 / 其他=取消)'
        if ($ans -notmatch '^[kK]$') {
            Write-Host '      已取消。请手动退出 WorkBuddy 后再来。' -ForegroundColor DarkGray
            return
        }
        foreach ($p in $procs) {
            try { Stop-Process -Id $p.Id -Force -ErrorAction Stop } catch { }
        }
        Start-Sleep -Seconds 3
        $left = Get-RunningProcs
        if ($left.Count -gt 0) {
            Write-Host ('  [X] 仍有 ' + $left.Count + ' 个进程没退出，切换中止。') -ForegroundColor Red
            Write-Host '      请用任务管理器结束，或重启后再试。' -ForegroundColor Yellow
            return
        }
        Write-Host '      进程已全部结束。' -ForegroundColor Green
    }

    # --- 防呆 5: 最终确认 ---
    Write-Host ''
    Write-Host ('      即将把 ' + $NameCn[$cur] + ' 切换为 ' + $NameCn[$Target]) -ForegroundColor White
    Write-Host ('      endpoint : ' + $(if ($EpOf[$cur]) { $EpOf[$cur] } else { '?' }) + '  ->  ' + $EpOf[$Target]) -ForegroundColor Gray
    $ans = Read-Host '      确认执行？(y/N)'
    if ($ans -notmatch '^[yY]$') { Write-Host '      已取消。' -ForegroundColor DarkGray; return }

    # --- 执行 ---
    Write-Host ''
    $stamp  = Get-Date -Format 'yyyyMMdd-HHmmss'
    $backup = Join-Path $CliDir ("product.json.bak-$stamp")
    try {
        Copy-Item -LiteralPath $Live -Destination $backup -Force
        Write-Host ('  [ok]   已备份  -> ' + (Split-Path $backup -Leaf)) -ForegroundColor Green
    } catch {
        Write-Host '  [X] 备份失败，为安全起见中止切换。' -ForegroundColor Red
        Write-Host ('      ' + $_.Exception.Message) -ForegroundColor DarkRed
        return
    }

    try {
        Write-LiveFrom $profPath
        Write-Host ('  [ok]   已写入  ' + (Split-Path $profPath -Leaf) + '  ->  product.json') -ForegroundColor Green
    } catch {
        Write-Host '  [X] 写入失败，正在还原备份…' -ForegroundColor Red
        Copy-Item -LiteralPath $backup -Destination $Live -Force
        Write-Host '      已还原为切换前的状态。' -ForegroundColor Yellow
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
    Write-Host ('  [ok]   清理远端配置缓存  ' + $cleared + ' 个') -ForegroundColor Green

    # 纠正更新端点
    if (Test-Path -LiteralPath $UpdateFile) {
        $curEp = ''
        try { $curEp = [string](Get-Content -Raw -Encoding UTF8 -LiteralPath $UpdateFile | ConvertFrom-Json).endpoint } catch { }
        if ($curEp -ne $EpOf[$Target]) {
            [pscustomobject]@{ endpoint = $EpOf[$Target] } | ConvertTo-Json -Compress |
                Set-Content -Encoding UTF8 -NoNewline -LiteralPath $UpdateFile
            Write-Host ('  [ok]   更新端点  ' + $curEp + '  ->  ' + $EpOf[$Target]) -ForegroundColor Green
        } else {
            Write-Host '  [ok]   更新端点已正确，未改动' -ForegroundColor Green
        }
    } else {
        Write-Host '  [ok]   更新端点文件不存在（首次启动时自动生成）' -ForegroundColor Green
    }

    # --- 回读校验 ---
    $after = Get-RegionOfPath $Live
    if ($after -ne $Target) {
        Write-Host ('  [X] 校验失败：写入后读到的是 ' + $NameCn[$after]) -ForegroundColor Red
        Write-Host '      正在自动回滚…' -ForegroundColor Yellow
        Copy-Item -LiteralPath $backup -Destination $Live -Force
        Write-Host '      已回滚到切换前状态。' -ForegroundColor Yellow
        return
    }
    Write-Host ('  [ok]   校验通过  当前 = ' + $NameCn[$after]) -ForegroundColor Green

    if (-not (Get-AuthState $Target)) {
        Write-Host ''
        Write-Host ('  [!] ' + $NameCn[$Target] + ' 还没有登录态，启动后需要用' + $(if ($Target -eq 'cn') { '国内账号（微信 / QQ / 手机号）' } else { '国际账号（Google / 邮箱）' }) + '登录一次。') -ForegroundColor Yellow
        Write-Host ('      另一边的登录态不受影响（' + $(if ($Target -eq 'cn') { 'workbuddy-desktop-ai.info' } else { 'workbuddy-desktop.info' }) + ' 保持原样）。') -ForegroundColor DarkGray
    }

    Write-Host ''
    $ans = Read-Host '  现在启动 WorkBuddy 吗？(Y/n)'
    if ($ans -notmatch '^[nN]$') {
        Write-Host '  正在启动…' -NoNewline -ForegroundColor Gray
        if (Start-AppDetached) {
            Write-Host '  ok' -ForegroundColor Green
            Write-Host ''
            Write-Host '  已启动。它跑在独立进程里，不再挂在本窗口上。' -ForegroundColor Green
            Write-Host '  现在随时可以关掉本窗口，WorkBuddy 不会被连带关闭。' -ForegroundColor DarkGray
            Write-Host ''
            Read-Host '  按回车关闭本窗口'
            exit 0
        } else {
            Write-Host '  x' -ForegroundColor Red
            Write-Host ''
            Write-Host '  [!] 6 秒内没等到 WorkBuddy 进程，可能是启动失败了。' -ForegroundColor Yellow
            Write-Host ('      请手动双击：' + $Exe) -ForegroundColor Yellow
            Write-Host '      切换本身已完成，重启应用即生效。' -ForegroundColor DarkGray
        }
    } else {
        Write-Host '' 
        Write-Host ('  稍后手动启动（请直接双击，不要从本窗口带起）：' + $Exe) -ForegroundColor DarkGray
    }
    Write-Host ''
    Write-Host '  回滚命令：' -NoNewline -ForegroundColor DarkGray
    Write-Host ("pwsh -File $ProfDir\switch.ps1 -Region " + $(if ($Target -eq 'cn') { 'ai' } else { 'cn' })) -ForegroundColor DarkGray
}

function Show-Detail {
    Write-Host ''
    Write-Host '  ---- 详细状态 ----' -ForegroundColor Cyan
    $liveR = Get-RegionOfPath $Live
    Write-Host ('  product.json      : ' + $Live)
    Write-Host ('  当前区域           : ' + $NameCn[$liveR])
    if (Test-Path -LiteralPath $Live) {
        try {
            $j = Get-Content -Raw -Encoding UTF8 -LiteralPath $Live | ConvertFrom-Json
            Write-Host ('  endpoint          : ' + $j.endpoint)
            Write-Host ('  isOversea         : ' + $(if ($null -eq $j.isOversea) { '(无此键 → 中文版)' } else { [string]$j.isOversea }))
            Write-Host ('  authentication.id : ' + $j.authentication.id)
            Write-Host ('  dataFolderName    : ' + $j.dataFolderName)
            Write-Host ('  genieVersion      : ' + $j.genieVersion)
            Write-Host ('  startupForceAutoU : ' + $(if ($null -eq $j.updates.startupForceAutoUpdate) { '(无此键 → 不会强制更新)' } else { [string]$j.updates.startupForceAutoUpdate }))
            Write-Host ('  models            : ' + $j.models.Count + ' 个')
        } catch {
            Write-Host '  (解析失败)' -ForegroundColor Red
        }
    }
    Write-Host ''
    Write-Host '  配置档：' -ForegroundColor Cyan
    foreach ($r in @('cn', 'ai')) {
        $p = Get-ProfilePath $r
        if (Test-Path -LiteralPath $p) {
            $sz = [math]::Round((Get-Item -LiteralPath $p).Length / 1KB)
            $rr = Get-RegionOfPath $p
            $tag = if ($rr -eq $r) { 'ok' } else { '异常:' + $rr }
            Write-Host ('    product.{0}.json   {1,4} KB   {2}' -f $r, $sz, $tag) -ForegroundColor $(if ($rr -eq $r) { 'Gray' } else { 'Red' })
        } else {
            Write-Host ('    product.{0}.json   缺失' -f $r) -ForegroundColor Red
        }
    }
    Write-Host ''
    Write-Host '  备份文件（最近 5 个）：' -ForegroundColor Cyan
    $baks = Get-ChildItem -LiteralPath $CliDir -Filter 'product.json.bak-*' -ErrorAction SilentlyContinue |
        Sort-Object LastWriteTime -Descending | Select-Object -First 5
    if ($baks) {
        foreach ($b in $baks) {
            $r = Get-RegionOfPath $b.FullName
            Write-Host ('    {0}   {1}   {2}' -f $b.Name, $NameCn[$r], $b.LastWriteTime.ToString('MM-dd HH:mm')) -ForegroundColor DarkGray
        }
    } else {
        Write-Host '    (无)' -ForegroundColor DarkGray
    }
    Write-Host ''
    Read-Host '  按回车返回菜单'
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
    Write-Host '  SKELETON OK（不执行任何写操作）'
    exit 0
}

# ============ 主循环 ============
if (-not (Test-Path -LiteralPath $Live)) {
    Write-Host ''
    Write-Host ('  [X] 找不到 ' + $Live) -ForegroundColor Red
    Write-Host '      WorkBuddy 可能没装在这个路径。' -ForegroundColor Yellow
    Read-Host '  按回车退出'
    exit 1
}

while ($true) {
    try { Clear-Host } catch { }
    Show-Header
    Show-Status
    Show-Menu
    $key = Read-Host '  请选择'
    if ($null -eq $key) { Write-Host ''; Write-Host '  输入结束，退出。' -ForegroundColor DarkGray; exit 0 }
    $k = $key.Trim()

    switch -Regex ($k) {
        '^1$' { Invoke-Switch 'cn'; Write-Host ''; Read-Host '  按回车返回菜单' }
        '^2$' { Invoke-Switch 'ai'; Write-Host ''; Read-Host '  按回车返回菜单' }
        '^3$' { Show-Detail }
        '^[rR]$' { }
        '^[qQ]$' { Write-Host ''; Write-Host '  再见。' -ForegroundColor DarkGray; Write-Host ''; exit 0 }
        '^\s*$' { }
        default {
            Write-Host ''
            Write-Host ('  [X] 无效输入：「' + $k + '」，只能输入 1、2、3、R、Q') -ForegroundColor Red
            Start-Sleep -Milliseconds 900
        }
    }
}
