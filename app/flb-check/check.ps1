# Checks the site's ranking engine (flb-rank.ps1) against the "Forever Leveling BiS" addon's own code.
# run.lua loads the installed addon's real Lua files outside the game (bit.lua stands in for WoW's bit
# library) and asks it for its Best in slot set, as the addon plans it for a level 60 character still
# levelling (template talents). For every spec, weapon setup and faction this compares the picks and
# the set's total with flb-rank.ps1's whole-set plan.
# Random-suffix items ("of the Owl") are left out on the site (user's wish), so the addon runs without them too.
# Both of the site's plans are checked: the default one, and the "PvP Rank Items" one against the addon with PvP on (Honor gear only).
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
$diffs = 0; $runs = 0; $ties = 0
foreach ($k in ($FlbSpec.Keys | Sort-Object | Where-Object { $_ -like $Only })) {
    $cls, $spec = $FlbSpec[$k] -split '\.'
    foreach ($fac in 'Alliance', 'Horde') {
        $r = Get-FlbRanking $k $fac 0
        foreach ($pl0 in $r.plans) { foreach ($which in 'plan', 'planPvp') {
            $pl = @{ key = $pl0.key; plan = $pl0.$which }
            $env:FLB_NORAND = '1'; if ($which -eq 'planPvp') { $env:FLB_PVP = '1' } else { Remove-Item Env:FLB_PVP -ErrorAction SilentlyContinue }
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
                $diffs++; "{0} {1} {2}{6}: addon {3} ({4})  site {5}" -f $k, $fac, $pl.key, $tt, $head[1], $ot, $(if ($which -eq 'planPvp') { ' (PvP rank items)' } else { '' }); $bad
                if ($tt -lt 0) { "    addon run failed: $(@($out) -join ' / ')" } }
        } }
    }
}
"$runs runs, $diffs with differences$(if ($ties) { " ($ties with a different pick of equal score - a tie the addon settles at random)" })"
exit $(if ($diffs) { 1 } else { 0 })
