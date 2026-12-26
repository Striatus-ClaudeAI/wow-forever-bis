# Checks the site's ranking engine (flb-rank.ps1) against the "Forever Leveling BiS" addon's own code.
# run.lua loads the installed addon's real Lua files outside the game (bit.lua stands in for WoW's bit
# library) and asks it for its Best in slot set, as the addon plans it for a level 60 character still
# levelling (template talents). For every spec, weapon setup and faction this compares the picks and
# the set's total with flb-rank.ps1's whole-set plan.
# Random-suffix items ("of the Owl") are left out on the site (user's wish), so the addon runs without them too.
# Both of the site's plans are checked against the addon with its PvP source on: the default one with Honor off (battleground
# reputation rewards count like any other item), the "PvP Rank Items" one with Honor on too.
# Phase I (raid loot, the addon's Raid source on) is checked the same way, with and without PvP rank items.
# Bind-on-pickup crafts count on the site (its BoP crafts source, on by default): the addon runs with every profession.
# The addon runs with every file that can change a score (app/flb-files.json "check"); a file its .toc lists that
# flb-files.json does not know is reported first ("NEW FILE") - it may be a new rule the site does not have yet.
# Needs Lua 5.1 (luabinaries) in tools\lua51 (or %LOCALAPPDATA%\WowForeverBis\lua51).
# Exit code 0 = everything matches, 1 = differences, 2 = cannot run, 4 = the addon has files flb-files.json does not know.
param([string]$Only = '*', [string]$AddOn = '', [int]$Jobs = 0)
# No -AddOn given: use the World of Warcraft folder on whichever drive it is on
if (-not $AddOn) { $AddOn = Get-PSDrive -PSProvider FileSystem | ForEach-Object { Join-Path $_.Root 'World of Warcraft\_forever_\Interface\AddOns\ForeverLevelingBiS' } | Where-Object { Test-Path $_ } | Select-Object -First 1; if (-not $AddOn) { throw 'Forever Leveling BiS addon not found in X:\World of Warcraft\_forever_ on any drive: pass -AddOn <folder>' } }
$app = Split-Path $PSScriptRoot -Parent
Set-Location $app
. .\lib.ps1; . .\statweights.ps1; . .\flb-rank.ps1
# the site's own deliberate rule that differs from the addon is left out here, so this compares the two engines: Spell Pierce
# under 6 points in all is worth nothing on the site (flb-rank.ps1 $FlbPenMin, user 2026-12-16), the addon prices every point
$FlbPenMin = 0
# Lua: in the project's tools folder (the scheduled task sees it there; Claude's copy of AppData it does not), else AppData
$lua = @((Join-Path (Split-Path $app -Parent) 'tools\lua51\lua5.1.exe'), (Join-Path $env:LOCALAPPDATA 'WowForeverBis\lua51\lua5.1.exe')) | Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $lua) { Write-Output "no Lua 5.1 in tools\lua51 or %LOCALAPPDATA%\WowForeverBis\lua51"; exit 2 }
if (-not (Test-Path (Join-Path $AddOn 'ForeverLevelingBiS.toc'))) { Write-Output "no Forever Leveling BiS addon at $AddOn"; exit 2 }
# the addon's files: every one must be known (flb-files.json); the 'check' ones are loaded, in the .toc's order
$known = [IO.File]::ReadAllText((Join-Path $app 'flb-files.json')) | ConvertFrom-Json
$toc = @(Get-Content (Join-Path $AddOn 'ForeverLevelingBiS.toc') | ForEach-Object { ($_ -replace '\[.*\]', '').Trim() } | Where-Object { $_ -and $_ -notlike '#*' })
$isSkip = { param($f) foreach ($pat in @($known.skip)) { if ($f -like $pat) { return $true } }; $false }
$newFiles = @($toc | Where-Object { $_ -notin @($known.check) -and $_ -notin @($known.ui) -and -not (& $isSkip $_) })
$missing = @($known.check | Where-Object { $_ -notin $toc })
if ($newFiles.Count) { $newFiles | ForEach-Object { "NEW FILE in the addon: $_ - may be a new rule; add it to app/flb-files.json (check or ui)" }; "$($newFiles.Count) new file(s) - not checked further"; exit 4 }
# every spec: one process each, a few side by side (-Jobs; by default all cores on GitHub, half of them on a PC in use)
if ($Only -eq '*') {
    if (-not $Jobs) { $Jobs = $(if ($env:CI) { [Environment]::ProcessorCount } else { [Math]::Max(1, [Math]::Min(8, [int]([Environment]::ProcessorCount / 2))) }) }
    $tmp = Join-Path ([IO.Path]::GetTempPath()) "flb-check-$PID"; New-Item -ItemType Directory -Force $tmp | Out-Null
    $todo = [Collections.Queue]@($FlbSpec.Keys | Sort-Object); $run = @(); $done = @{}
    while ($todo.Count -or $run.Count) {
        while ($todo.Count -and $run.Count -lt $Jobs) { $k = $todo.Dequeue(); $f = Join-Path $tmp "$k.txt"
            $p = Start-Process powershell -NoNewWindow -PassThru -RedirectStandardOutput $f -RedirectStandardError "$f.err" -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`" -Only $k -AddOn `"$AddOn`""
            $null = $p.Handle; if (-not $env:CI) { try { $p.PriorityClass = 'BelowNormal' } catch { } }
            $run += @{ k = $k; p = $p; f = $f } }
        Start-Sleep -Milliseconds 300
        foreach ($r in @($run | Where-Object { $_.p.HasExited })) { $done[$r.k] = $r.p.ExitCode }
        $run = @($run | Where-Object { -not $done.ContainsKey($_.k) })
    }
    $runs = 0; $diffs = 0; $bad = @()
    foreach ($k in ($done.Keys | Sort-Object)) { $l = @(Get-Content (Join-Path $tmp "$k.txt")); $m = [regex]::Match("$(@($l)[-1])", '^(\d+) runs, (\d+) with differences')
        if ($m.Success -and $done[$k] -in 0, 1) { $runs += [int]$m.Groups[1].Value; $diffs += [int]$m.Groups[2].Value; if ([int]$m.Groups[2].Value) { $l[0..($l.Count - 2)] } }
        else { $bad += $k; "$k could not be checked: $(@($l)[-1]) $(@(Get-Content (Join-Path $tmp "$k.txt.err") | Select-Object -First 3) -join ' ')" } }
    Remove-Item $tmp -Recurse -Force -Confirm:$false
    if ($bad.Count -or -not $runs) { "$($bad.Count) spec(s) could not be checked: $($bad -join ', ')"; exit 2 }
    "$runs runs, $diffs with differences"
    exit $(if ($diffs) { 1 } else { 0 })
}
$env:FLB_FILES = (@($toc | Where-Object { $_ -in @($known.check) }) -join ';')
if ($missing.Count) { "(no longer in the addon: $($missing -join ', '))" }
$A = $AddOn -replace '\\', '/'
$map = @{ shoulder = 'shoulders'; finger = 'ring'; ranged = 'relic' }
$name = { param($id) $it = $FlbI.items."$id"; if ($it) { "$($it.name)$(if ($it.rand) { ' [random]' })" } else { "#$id" } }
$diffs = 0; $runs = 0; $ties = 0
foreach ($k in ($FlbSpec.Keys | Sort-Object | Where-Object { $_ -like $Only })) {
    $cls, $spec = $FlbSpec[$k] -split '\.'
    foreach ($fac in 'Alliance', 'Horde') {
        $r = Get-FlbRanking $k $fac 0
        foreach ($pl0 in $r.plans) { foreach ($which in 'plan', 'planPvp', 'planRaid', 'planRaidPvp') {
            $pl = @{ key = $pl0.key; plan = $pl0.$which }
            $env:FLB_NORAND = '1'; $env:FLB_BOP = '1'; $env:FLB_PVP = $(if ($which -like '*Pvp') { 'all' } else { 'bg' }); $env:FLB_RAID = $(if ($which -like 'planRaid*') { '1' } else { '' })
            $runs++
            # Night Elf / Undead: no racial that changes scores (the site models no race)
            $out = & $lua (Join-Path $PSScriptRoot 'run.lua') $A $cls $spec $(if ($fac -eq 'Alliance') { 4 } else { 5 }) $pl.key 2>&1
            $head = "$(@($out | Where-Object { "$_" -like 'setup*' })[0])" -split "`t"
            $theirs = @{}; $tsc = @{}   # addon picks per slot, and their scores
            foreach ($l in @($out | Where-Object { "$_" -like 'pick*' })) { $f = "$l" -split "`t"; $g = $(if ($map[$f[1]]) { $map[$f[1]] } else { $f[1] }); if (-not $theirs[$g]) { $theirs[$g] = @{} }; $theirs[$g][$f[2]] = $f[3]; if (-not $tsc[$g]) { $tsc[$g] = @{} }; $tsc[$g][$f[2]] = "$($f[4])" }
            $ours = @{}; $osc = @{}
            foreach ($gk in $pl.plan.picks.Keys) { $ps = @($pl.plan.picks[$gk])
                $sc = { param($c) '{0:0.0}' -f [Math]::Round($c.score, 1, [MidpointRounding]::AwayFromZero) }
                if ($gk -eq 'weapons') { $ours['mainhand'] = @("$($ps[0].id)"); $osc['mainhand'] = @(& $sc $ps[0]); if ($ps.Count -gt 1) { $ours['offhand'] = @("$($ps[1].id)"); $osc['offhand'] = @(& $sc $ps[1]) } }
                else { $ours[$gk] = @($ps | ForEach-Object { "$($_.id)" }); $osc[$gk] = @($ps | ForEach-Object { & $sc $_ }) } }
            $bad = @(); $tie = @()
            foreach ($g in @(@($theirs.Keys) + @($ours.Keys) | Sort-Object -Unique)) {
                $t = @(if ($theirs[$g]) { $theirs[$g].Values | Sort-Object -Unique }); $o = @($ours[$g] | Where-Object { $_ } | Sort-Object -Unique)
                if (($t -join ',') -ne ($o -join ',')) {
                    # items with exactly the same score: the addon's order among them is arbitrary (Lua's table.sort over a hash table)
                    if (((@(if ($tsc[$g]) { $tsc[$g].Values }) | Sort-Object) -join ',') -eq ((@($osc[$g]) | Sort-Object) -join ',')) { $tie += $g; continue }
                    $bad += "    $g : addon $((@($t | ForEach-Object { & $name $_ })) -join ' + ')  |  site $((@($o | ForEach-Object { & $name $_ })) -join ' + ')" } }
            $tt = $(if ($head.Count -gt 3) { [double]$head[3] } else { -1 }); $ot = [Math]::Round($pl.plan.total, 1)
            if ($tie.Count) { $ties++ }
            if ($bad.Count -or [Math]::Abs($tt - $ot) -gt 0.15 -or $head[1] -ne $pl.key) {
                $diffs++; "{0} {1} {2}{6}: addon {3} ({4})  site {5}" -f $k, $fac, $pl.key, $tt, $head[1], $ot, (@($(if ($which -like 'planRaid*') { ' Phase I' } else { ' Pre-Raid' }), $(if ($which -like '*Pvp') { ' (PvP rank items)' })) -join ''); $bad
                if ($tt -lt 0) { "    addon run failed: $(@($out) -join ' / ')" } }
        } }
    }
}
# nothing compared is not a pass (an engine that does not load would otherwise look like one)
if (-not $runs) { "no list was compared - the ranking engine did not load, or no spec is called $Only"; exit 2 }
"$runs runs, $diffs with differences$(if ($ties) { " ($ties with a different pick of equal score - a tie the addon settles at random)" })"
exit $(if ($diffs) { 1 } else { 0 })
