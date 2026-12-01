# Frame hitches by cause, from the raw reports of tools/device_bench.ps1
# (perf/perf_run.gd "hitch" lines: every frame over 50 ms with what happened
# in it and where the time went). One rule set, so before / after tables
# compare like with like:
#   shader compile   pipelines were compiled in that frame
#   GPU load         the GPU took >= 80% of the frame (or >= 60% with no event):
#                    the scene's own cost (High on an A24), not a spike
#   spawn / death/ragdoll / drop / effect / UI / audio   what happened in it
#   (a frame with no event right after one of those, < 0.2 s, counts for it)
#   objects freed    > 200 objects deleted
#   else the biggest part: AI/physics scripts, process scripts, render CPU,
#   physics server/other (physics step, animation trees, deferred calls, OS)
#
#   powershell -File tools\hitch_report.ps1 -Raw builds\perf\raw_hitches_before [-Summary]

param(
    [Parameter(Mandatory = $true)][string]$Raw,
    [switch]$Summary
)

function Get-Parts([string]$s) {
    if ($s -match "proc (\d+) phys (\d+) render (\d+) gpu (\d+)") {
        return @([double]$Matches[1], [double]$Matches[2], [double]$Matches[3], [double]$Matches[4])
    }
    return @(0, 0, 0, 0)
}

function Get-Cause($h, $prev) {
    $ev = $h.events
    if ($ev -match "pipelines \+") { return "shader compile" }
    $gpu = [math]::Max($h.own[3], $h.next[3])
    if ($gpu -ge 0.8 * $h.ms) { return "GPU load" }
    if ($ev -match "spawn") { return "spawn" }
    if ($ev -match "death|ragdoll") { return "death/ragdoll" }
    if ($ev -match "drop ") { return "drop" }
    if ($ev -match "effect|grenade") { return "effect" }
    if ($ev -match "ui ") { return "UI" }
    if ($ev -match "audio") { return "audio" }
    if ($ev -match "objects -(\d+)" -and [int]$Matches[1] -gt 200) { return "objects freed" }
    if ($prev -and ($h.t - $prev.t) -lt 0.2 -and $prev.cause -in @("spawn", "death/ragdoll", "effect", "drop")) { return $prev.cause }
    if ($gpu -ge 0.6 * $h.ms) { return "GPU load" }
    $p = $h.own
    $rest = $h.ms - $p[0] - $p[1] - $p[2]
    $max = [math]::Max([math]::Max($p[0], $p[1]), [math]::Max($p[2], $rest))
    if ($max -eq $p[1]) { return "AI/physics scripts" }
    if ($max -eq $p[0]) { return "process scripts" }
    if ($max -eq $p[2]) { return "render CPU" }
    return "physics server/other"
}

$out = @()
$table = @("| spec | frames > 50 ms | per min | worst ms | causes |", "|---|---|---|---|---|")
$details = @()
foreach ($f in Get-ChildItem $Raw -Filter *.txt | Sort-Object Name) {
    $lines = Get-Content $f.FullName
    $j = ($lines | Where-Object { $_.Trim().StartsWith("{") } | Select-Object -First 1) | ConvertFrom-Json
    $spec = $j.spec
    $hs = @()
    $prev = $null
    foreach ($l in ($lines | Where-Object { $_ -like "hitch *" })) {
        if ($l -notmatch "^hitch ([\d.]+) s\s+(\d+) ms\s+(.*?)\s+\[(.*?)\](\s+next\[(.*?)\])?") { continue }
        $h = [pscustomobject]@{ t = [double]$Matches[1]; ms = [double]$Matches[2]; events = $Matches[3];
            own = (Get-Parts $Matches[4]); next = (Get-Parts $Matches[6]); cause = "" }
        $h.cause = Get-Cause $h $prev
        $hs += $h
        $prev = $h
    }
    $counts = @{}
    foreach ($h in $hs) { $counts[$h.cause] = 1 + [int]$counts[$h.cause] }
    $causes = ($counts.GetEnumerator() | Sort-Object Value -Descending | ForEach-Object { "$($_.Key) $($_.Value)" }) -join ", "
    $mins = [math]::Max($j.frames / [math]::Max($j.avg_fps, 1) / 60.0, 0.01)
    $table += "| {0} | {1} | {2:N1} | {3} | {4} |" -f $spec, $j.over50, ($j.over50 / $mins), $j.worst_ms, $causes
    $details += ""; $details += "### $spec"; $details += ""; $details += '```'
    foreach ($h in $hs) {
        $ev = ($h.events -replace "audio player, ", "" -replace "audio player", "").Trim(" ", ",")
        $details += "{0,5:N1} s {1,4} ms  {2,-22} {3}  [scripts {4}/{5} render {6} gpu {7}]" -f $h.t, $h.ms, $h.cause, $ev, $h.own[0], $h.own[1], $h.own[2], $h.own[3]
    }
    $details += '```'
}
$out += "## Hitches (frames over 50 ms) by cause"
$out += ""
$out += "Causes from tools/hitch_report.ps1 (one rule set for every table). 'scripts a/b' = every node's _process / _physics_process that frame (ms)."
$out += ""
$out += $table
if (-not $Summary) {
    $out += ""
    $out += "## Every frame over 50 ms"
    $out += $details
}
$out
