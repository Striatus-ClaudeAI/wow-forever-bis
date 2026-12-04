# Checks the site's ranking engine (flb-rank.ps1) against the "Forever Leveling BiS" addon's own code.
# run.lua loads the installed addon's real Lua files outside the game (bit.lua stands in for WoW's bit
# library) and asks it for its Best in slot set, as the addon plans it for a level 60 character still
# levelling (template talents). For every spec, weapon setup and faction this compares the picks and
# the set's total with flb-rank.ps1's whole-set plan.
# Both of the site's plans are checked: with random-suffix items ("of the Owl", the default) against the addon
# as it is, and without them (the "Random suffix" filter) against the addon with those items taken out.
# Battleground reputation rewards are never BiS on the site, as with the addon's default sources.
# Needs Lua 5.1 (luabinaries) in %LOCALAPPDATA%\WowForeverBis\lua51. Exit code 0 = everything matches.
param([string]$Only = '*', [string]$AddOn = 'E:\World of Warcraft\_forever_\Interface\AddOns\ForeverLevelingBiS')
$app = Split-Path $PSScriptRoot -Parent
Set-Location $app
. .\lib.ps1; . .\statweights.ps1; . .\flb-rank.ps1
$lua = Join-Path $env:LOCALAPPDATA 'WowForeverBis\lua51\lua5.1.exe'
if (-not (Test-Path $lua)) { Write-Output "no Lua 5.1 at $lua"; exit 2 }
$A = $AddOn -replace '\\', '/'
$map = @{ shoulder = 'shoulders'; finger = 'ring'; ranged = 'relic' }
$name = { param($id) $it = $FlbI.items."$id"; if ($it) { "$($it.name)$(if ($it.rand) { ' [random]' })" } else { "#$id" } }
$diffs = 0; $runs = 0
foreach ($k in ($FlbSpec.Keys | Sort-Object | Where-Object { $_ -like $Only })) {
    $cls, $spec = $FlbSpec[$k] -split '\.'
    foreach ($fac in 'Alliance', 'Horde') {
        $r = Get-FlbRanking $k $fac 0
        foreach ($pl0 in $r.plans) { foreach ($which in 'plan', 'planNR') {
            $pl = @{ key = $pl0.key; plan = $pl0.$which }
            if ($which -eq 'planNR') { $env:FLB_NORAND = '1' } else { Remove-Item Env:FLB_NORAND -ErrorAction SilentlyContinue }
            $runs++
            # Night Elf / Undead: no racial that changes scores (the site models no race)
            $out = & $lua (Join-Path $PSScriptRoot 'run.lua') $A $cls $spec $(if ($fac -eq 'Alliance') { 4 } else { 5 }) $pl.key 2>&1
            $head = "$(@($out | Where-Object { "$_" -like 'setup*' })[0])" -split "`t"
            $theirs = @{}
            foreach ($l in @($out | Where-Object { "$_" -like 'pick*' })) { $f = "$l" -split "`t"; $g = $(if ($map[$f[1]]) { $map[$f[1]] } else { $f[1] }); if (-not $theirs[$g]) { $theirs[$g] = @{} }; $theirs[$g][$f[2]] = $f[3] }
            $ours = @{}
            foreach ($gk in $pl.plan.picks.Keys) { $ps = @($pl.plan.picks[$gk])
                if ($gk -eq 'weapons') { $ours['mainhand'] = @("$($ps[0].id)"); if ($ps.Count -gt 1) { $ours['offhand'] = @("$($ps[1].id)") } }
                else { $ours[$gk] = @($ps | ForEach-Object { "$($_.id)" }) } }
            $bad = @()
            foreach ($g in @(@($theirs.Keys) + @($ours.Keys) | Sort-Object -Unique)) {
                $t = @(if ($theirs[$g]) { $theirs[$g].Values | Sort-Object -Unique }); $o = @($ours[$g] | Where-Object { $_ } | Sort-Object -Unique)
                if (($t -join ',') -ne ($o -join ',')) { $bad += "    $g : addon $((@($t | ForEach-Object { & $name $_ })) -join ' + ')  |  site $((@($o | ForEach-Object { & $name $_ })) -join ' + ')" } }
            $tt = $(if ($head.Count -gt 3) { [double]$head[3] } else { -1 }); $ot = [Math]::Round($pl.plan.total, 1)
            if ($bad.Count -or [Math]::Abs($tt - $ot) -gt 0.15 -or $head[1] -ne $pl.key) {
                $diffs++; "{0} {1} {2}{6}: addon {3} ({4})  site {5}" -f $k, $fac, $pl.key, $tt, $head[1], $ot, $(if ($which -eq 'planNR') { ' (no random)' } else { '' }); $bad
                if ($tt -lt 0) { "    addon run failed: $(@($out) -join ' / ')" } }
        } }
    }
}
"$runs runs, $diffs with differences"
exit $(if ($diffs) { 1 } else { 0 })
