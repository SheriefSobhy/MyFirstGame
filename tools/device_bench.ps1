# Phone benchmark: runs perf/perf_run.gd on the device over adb, one app
# launch per run, and writes a markdown table.
#
#   powershell -ExecutionPolicy Bypass -File tools\device_bench.ps1 -Suite full -Out builds\perf\after.md -Compare builds\perf\baseline.md
#   ... -Suite quick                      (5 Medium runs, ~8 min)
#   ... -Suite heat -Out builds\perf\heat.md   (10 min Combat, Medium)
#   ... -Specs "combat town medium fpp scope","zombies yard low fpp"
#   ... -Compare builds\perf\baseline.md -Out builds\perf\after.md -CompareOnly
#
# Needs a debug APK installed (build_all.bat; adb install -r builds\DeadPerimeter.apk).
# Between runs it waits (up to 4 min) for the battery to cool below -CoolC,
# so later runs aren't slowed by the heat of earlier ones.
# -Compare flags every spec whose average or 1% low fps is more than
# -Threshold % below the same spec in the compared table (exit code 2).

param(
    [string]$Suite = "quick",
    [string[]]$Specs = @(),
    [string]$Out = "builds\perf\bench.md",
    [string]$Compare = "",
    [double]$Threshold = 10,
    [double]$CoolC = 35.0,
    [string]$Title = "",
    [switch]$CompareOnly,
    # Fresh save: settings.cfg is deleted before every run (defaults: Auto
    # quality, 30 FPS cap, dynamic resolution); the player's copy is restored after.
    [switch]$Fresh,
    # Add the frames over 50 ms by cause (tools/hitch_report.ps1).
    [switch]$Hitches
)

$ErrorActionPreference = "Continue"
$pkg = "com.sheriefsobhy.laststand"
$adb = "adb"
if (-not (Get-Command adb -ErrorAction SilentlyContinue)) {
    $adb = Join-Path $env:LOCALAPPDATA "Android\Sdk\platform-tools\adb.exe"
}

$suites = @{
    "quick" = @(
        "combat yard medium fpp scope", "combat town medium tpp scope", "zombies warehouse medium fpp",
        "mission town medium fpp", "training yard medium fpp scope")
    "full" = @(
        "zombies yard medium fpp", "zombies town medium fpp", "zombies warehouse medium fpp",
        "combat yard medium fpp scope", "combat town medium fpp scope", "combat warehouse medium fpp scope",
        "mission yard medium fpp", "mission town medium fpp", "mission warehouse medium fpp",
        "training yard medium fpp scope",
        "combat yard medium tpp scope", "combat town medium tpp scope", "combat warehouse medium tpp",
        "combat yard low fpp", "combat town low fpp", "combat warehouse low fpp",
        "combat yard high fpp scope", "combat town high tpp scope", "combat warehouse high fpp",
        "zombies town high fpp")
    "heat" = @("combat town medium fpp scope cap=30 secs=600")
    # Frame hitches (run with -Fresh): shipped defaults (Auto, 30 FPS cap) and High, third person.
    "hitches" = @(
        "combat yard auto tpp cap=30", "combat town auto tpp cap=30", "combat warehouse auto tpp cap=30",
        "mission yard auto tpp cap=30", "mission town auto tpp cap=30", "mission warehouse auto tpp cap=30",
        "zombies yard auto tpp cap=30",
        "combat yard high tpp cap=30", "combat town high tpp cap=30", "combat warehouse high tpp cap=30",
        "mission yard high tpp cap=30", "mission town high tpp cap=30", "mission warehouse high tpp cap=30",
        "zombies yard high tpp cap=30")
    # The shipped defaults: 30 FPS cap, dynamic resolution on; "auto" shows
    # what Graphics Auto picks on this phone (the quality column).
    "defaults" = @(
        "combat yard medium fpp scope cap=30", "combat town medium tpp scope cap=30",
        "zombies warehouse medium fpp cap=30", "mission town medium fpp cap=30",
        "training yard medium fpp scope cap=30", "combat warehouse auto fpp cap=30")
}

function Get-TempC {
    $line = (& $adb shell dumpsys battery) | Select-String -Pattern "^\s*temperature:" | Select-Object -First 1
    if ($line) { return [double]($line.ToString().Split(":")[1].Trim()) / 10.0 }
    return 0.0
}

# spec -> @{avg; low1} from a table written by this script.
function Read-Table([string]$path) {
    $map = @{}
    foreach ($l in Get-Content $path) {
        if ($l -notmatch "^\| *[a-z]+ [a-z]+ ") { continue }
        $c = $l.Split("|") | ForEach-Object { $_.Trim() }
        if ($c.Count -lt 14 -or $c[2] -eq "FAILED") { continue }   # only the main table
        $map[$c[1]] = @{ avg = [double]$c[3]; low1 = [double]$c[4]; worst = [double]$c[5] }
    }
    return $map
}

function Write-Compare([string]$basePath, $rows) {
    $base = Read-Table $basePath
    $out = @("", "## Compared with $basePath (regression = more than $Threshold% lower)", "",
        "| spec | avg before | avg after | change | 1% low before | 1% low after | change | |",
        "|---|---|---|---|---|---|---|---|")
    $bad = 0
    foreach ($r in $rows) {
        if (-not $base.ContainsKey($r.spec)) { continue }
        $b = $base[$r.spec]
        $da = if ($b.avg -gt 0) { 100.0 * ($r.avg - $b.avg) / $b.avg } else { 0 }
        $dl = if ($b.low1 -gt 0) { 100.0 * ($r.low1 - $b.low1) / $b.low1 } else { 0 }
        $flag = ""
        if ($da -lt -$Threshold -or $dl -lt -$Threshold) { $flag = "**REGRESSION**"; $bad++ }
        $out += "| {0} | {1} | {2} | {3:+0;-0}% | {4} | {5} | {6:+0;-0}% | {7} |" -f $r.spec, $b.avg, $r.avg, $da, $b.low1, $r.low1, $dl, $flag
    }
    $out += ""
    $out += if ($bad -gt 0) { "$bad regression(s)." } else { "No regressions." }
    return @{ lines = $out; bad = $bad }
}

if ($CompareOnly) {
    $t = Read-Table $Out
    $rows = foreach ($k in $t.Keys) { [pscustomobject]@{ spec = $k; avg = $t[$k].avg; low1 = $t[$k].low1 } }
    $c = Write-Compare $Compare $rows
    $c.lines | Write-Output
    exit ([int]($c.bad -gt 0) * 2)
}

$devices = (& $adb devices) | Select-String -Pattern "\tdevice$"
if (-not $devices) { Write-Error "No device connected over adb."; exit 1 }
# (-File joins an array into one "a,b" string: split it again.)
$Specs = @($Specs | ForEach-Object { $_ -split "," } | ForEach-Object { $_.Trim() } | Where-Object { $_ })
$list = if ($Specs.Count -gt 0) { $Specs } else { $suites[$Suite] }
$model = ((& $adb shell getprop ro.product.model) | Out-String).Trim()
$rawDir = Join-Path (Split-Path $Out) ("raw_" + [IO.Path]::GetFileNameWithoutExtension($Out))
New-Item -ItemType Directory -Force $rawDir | Out-Null

# The runs change settings (quality, camera...) for the run only, but Auto
# saves what it picks: keep the player's settings file and put it back.
$backup = Join-Path $env:TEMP "dp_settings_backup.cfg"
$cfgText = (& $adb exec-out run-as $pkg cat files/settings.cfg 2>$null) -join "`n"
$hadSettings = ($LASTEXITCODE -eq 0) -and $cfgText.Contains("[")
if ($hadSettings) { [IO.File]::WriteAllText($backup, $cfgText + "`n", (New-Object Text.UTF8Encoding $false)) }

$rows = @()
$i = 0
foreach ($spec in $list) {
    $i++
    $wait = 0
    while ((Get-TempC) -gt $CoolC -and $wait -lt 240) { Start-Sleep -Seconds 15; $wait += 15 }
    $t0 = Get-TempC
    & $adb shell am force-stop $pkg | Out-Null
    & $adb shell "run-as $pkg rm -f files/perf_report.txt" | Out-Null
    if ($Fresh) { & $adb shell "run-as $pkg rm -f files/settings.cfg" | Out-Null }
    & $adb shell "run-as $pkg sh -c 'echo $spec > files/perf_run'" | Out-Null
    & $adb shell monkey -p $pkg -c android.intent.category.LAUNCHER 1 2>&1 | Out-Null
    $secs = 60
    if ($spec -match "secs=(\d+)") { $secs = [int]$Matches[1] }
    $deadline = (Get-Date).AddSeconds($secs + 120)
    $report = $null
    $temps = @()
    while ((Get-Date) -lt $deadline) {
        Start-Sleep -Seconds 5
        if ($secs -gt 120) { $temps += "{0:N1}" -f (Get-TempC) }
        $txt = (& $adb shell "run-as $pkg cat files/perf_report.txt 2>/dev/null") | Out-String
        if ($txt.Trim().StartsWith("{")) { $report = $txt; break }
    }
    $t1 = Get-TempC
    if (-not $report) {
        Write-Host ("[{0}/{1}] {2}: no report (crash or timeout)" -f $i, $list.Count, $spec)
        $rows += [pscustomobject]@{ spec = $spec; failed = $true }
        continue
    }
    $report | Set-Content -Encoding utf8 (Join-Path $rawDir ("{0:D2}_{1}.txt" -f $i, ($spec -replace "[ =]", "_")))
    $j = ($report -split "`n")[0] | ConvertFrom-Json
    $row = [pscustomobject]@{
        spec = ($spec -replace " secs=\d+", ""); quality = $j.quality; avg = $j.avg_fps; low1 = $j.low1_fps
        worst = $j.worst_ms; over34 = $j.over34; over50 = $j.over50; warm = $j.warmup_worst_ms
        draws = $j.draws; prims = $j.prims; scale = $j.scale; enemies = $j.max_enemies
        temp = "{0:N1}->{1:N1}" -f $t0, $t1; failed = $false; temps = $temps
        per_second = ((($report -split "`n") | Where-Object { $_ -like "per_second *" }) -replace "^per_second ", "")
    }
    $rows += $row
    Write-Host ("[{0}/{1}] {2}: avg {3} fps, 1% low {4}, worst {5} ms, >50 ms x{6}, temp {7}" -f $i, $list.Count, $spec, $row.avg, $row.low1, $row.worst, $row.over50, $row.temp)
}
& $adb shell am force-stop $pkg | Out-Null
if ($hadSettings -and (Test-Path $backup) -and (Get-Item $backup).Length -gt 0) {
    & $adb push $backup /data/local/tmp/dp_settings.cfg | Out-Null
    & $adb shell "run-as $pkg sh -c 'cat /data/local/tmp/dp_settings.cfg > files/settings.cfg'" | Out-Null
    & $adb shell rm /data/local/tmp/dp_settings.cfg | Out-Null
}

$title = if ($Title) { $Title } else { [IO.Path]::GetFileNameWithoutExtension($Out) }
$lines = @("# Phone performance: $title", "",
    "Device: $model. $(Get-Date -Format 'yyyy-MM-dd HH:mm'), commit $((git rev-parse --short HEAD).Trim()).",
    "Each run: autopilot (perf/perf_run.gd), 60 s measured after a 3 s warm-up, invincible, AK Rifle,",
    "sprints + 3 grenades; 'scope' = 4x scope on the AK, aimed in 18-30 s and 42-50 s. New animations.",
    "1% low = frame rate of the slowest 1% of frames. >34 / >50 = frames over 34 / 50 ms. scale = average 3D render scale.",
    "", "| spec | quality | avg fps | 1% low | worst ms | >34 ms | >50 ms | warm-up worst ms | draws | tris | scale | enemies | temp C |",
    "|---|---|---|---|---|---|---|---|---|---|---|---|---|")
foreach ($r in $rows) {
    if ($r.failed) { $lines += "| $($r.spec) | FAILED | | | | | | | | | | | |"; continue }
    $lines += "| {0} | {1} | {2} | {3} | {4} | {5} | {6} | {7} | {8} | {9} | {10} | {11} | {12} |" -f $r.spec, $r.quality, $r.avg, $r.low1, $r.worst, $r.over34, $r.over50, $r.warm, $r.draws, $r.prims, $r.scale, $r.enemies, $r.temp
}
if ($Hitches) {
    # Every frame over 50 ms by cause (tools/hitch_report.ps1, from the raw reports).
    $lines += ""
    $lines += (& (Join-Path $PSScriptRoot "hitch_report.ps1") -Raw $rawDir)
}
foreach ($r in $rows) {
    if (-not $r.failed -and $r.temps.Count -gt 0) {
        $lines += ""; $lines += "## Over time: $($r.spec)"; $lines += ""
        $lines += "Per-second fps (JSON [fps, worst ms, scale]):"; $lines += ""; $lines += '```'; $lines += $r.per_second; $lines += '```'
        $lines += ""; $lines += "Battery temperature every 5 s: $($r.temps -join ', ')"
    }
}
$exit = 0
if ($Compare -and (Test-Path $Compare)) {
    $c = Write-Compare $Compare ($rows | Where-Object { -not $_.failed })
    $lines += $c.lines
    if ($c.bad -gt 0) { $exit = 2 }
}
New-Item -ItemType Directory -Force (Split-Path $Out) | Out-Null
$lines | Set-Content -Encoding utf8 $Out
Write-Host "Wrote $Out"
exit $exit
