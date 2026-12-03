# The BiS lists, picked and ordered the way the "Forever Leveling BiS" addon (by Thunder, used with permission) does
# at level 60: its items (app/flb-items.json), its level 60 stat weights, item effect values, set bonus values and hit
# caps (app/flb-weights.json, statweights.ps1). Both files come from the installed addon (import-flb.ps1).
# Dot-source after statweights.ps1. Keep it ASCII-only.
#
# Per spec and faction, every item the class can equip at 60 and the faction can get is scored; per slot the best
# ones are kept (BiS, 2nd best, 4 alternatives). Like the addon's defaults: PvP sources (honor gear, battleground
# reputation vendors) are left out, and raid gear is not in its data. Hit is priced against the hit cap with the
# hit of the BiS picks in the other slots, worked out in a few rounds.

$FlbI = $null
$flbItemsFile = Join-Path $PSScriptRoot 'flb-items.json'
if (Test-Path $flbItemsFile) { $FlbI = [IO.File]::ReadAllText($flbItemsFile) | ConvertFrom-Json }

$FlbClassId = @{ WARRIOR = 1; PALADIN = 2; HUNTER = 3; ROGUE = 4; PRIEST = 5; SHAMAN = 7; MAGE = 8; WARLOCK = 9; DRUID = 11 }
$FlbSetups = @{
    'WARRIOR.arms' = @('twohand'); 'WARRIOR.fury' = @('dualwield'); 'WARRIOR.protection' = @('shield')
    'PALADIN.holy' = @('held', 'twohand'); 'PALADIN.protection' = @('shield'); 'PALADIN.retribution' = @('twohand')
    'HUNTER.beastmastery' = @('twohand', 'dualwield'); 'HUNTER.marksmanship' = @('twohand', 'dualwield'); 'HUNTER.survival' = @('twohand', 'dualwield'); 'HUNTER.survivalmelee' = @('twohand', 'dualwield')
    'ROGUE.assassination' = @('dualwield'); 'ROGUE.combat' = @('dualwield'); 'ROGUE.subtlety' = @('dualwield')
    'SHAMAN.elemental' = @('held', 'twohand'); 'SHAMAN.enhancement' = @('twohand', 'shield'); 'SHAMAN.restoration' = @('held', 'twohand')
}
$FlbOneHand = @(15, 7, 4, 13, 0); $FlbTwoHand = @(8, 5, 1, 6, 10)
$FlbRepSide = @{ 2798 = 2; 2799 = 1; 509 = 1; 510 = 2; 729 = 2; 730 = 1; 889 = 2; 890 = 1 }
$FlbArmorSlot = @{ 1 = 'head'; 2 = 'neck'; 3 = 'shoulders'; 5 = 'chest'; 20 = 'chest'; 6 = 'waist'; 7 = 'legs'; 8 = 'feet'; 9 = 'wrist'; 10 = 'hands'; 11 = 'ring'; 12 = 'trinket'; 16 = 'back' }

# can a class equip it at 60 (the addon's EquipProblem, at level 60)
function Test-FlbEquip($it, [int]$cid, [string]$specKey) {
    if ($null -ne $it.cmask -and -not ([long]$it.cmask -band [long][Math]::Pow(2, $cid - 1))) { return $false }
    if ($it.notTank -and $specKey -in 'WARRIOR.protection', 'PALADIN.protection', 'DRUID.bear') { return $false }
    if ($it.cls -eq 2) {
        if ($it.sub -eq 14) { return $true }
        if ($it.sub -eq 20) { return $false }
        return (@($FlbI.weaponProf."$cid") -contains [int]$it.sub)
    }
    $sc = [int]$it.sub
    if ($it.slot -eq 16 -or $sc -le 0) { return $true }
    if ($sc -eq 6) { return $cid -in 1, 2, 7 }
    if ($sc -in 7, 8, 9) { return (@{ 7 = 2; 8 = 11; 9 = 7 })[$sc] -eq $cid }
    if ($sc -ge 1 -and $sc -le 4) { return $sc -le [int]$FlbI.armorProf."c$cid" }
    return $false
}
# can this faction get it from a source the addon counts by default (no PvP sources)
function Test-FlbSource($it, [int]$side) {
    foreach ($s in @($it.src)) {
        if (-not $s -or $s.t -eq 'pvp') { continue }
        if ($s.side -and $s.side -ne 3 -and $s.side -ne $side) { continue }
        if ($s.rep -and $FlbRepSide[[int]$s.rep] -and $FlbRepSide[[int]$s.rep] -ne $side) { continue }
        return $true
    }
    return $false
}
# the stats an item scores with (its own, plus its effect's worth to the spec); $off = in the off hand
function Get-FlbItemVec($it, [string]$id, $SW, [bool]$off) {
    $v = @{}; foreach ($p in $it.stats.PSObject.Properties) { $v[$p.Name] = [double]$p.Value }
    $ef = $FlbI.effects.$id; if ($ef) { $ef = $ef.($SW.cls) }; if ($ef) { $ef = $ef.($SW.spec) }
    if ($ef) {
        $src = if ($off -and $ef.oh) { $ef.oh } else { $ef.s }
        foreach ($p in $src.PSObject.Properties) { $v[$p.Name] = [double]$v[$p.Name] + [double]$p.Value }
    }
    return $v
}
# score without hit (hit is priced on its own against the cap); returns @(score, hit)
function Get-FlbItemScore($it, [string]$id, $SW, [string]$hand) {
    $w = $SW.flb; $vec = Get-FlbItemVec $it $id $SW ($hand -eq 'off')
    $hit = [double]$vec['hitPct']; $vec.Remove('hitPct'); $vec.Remove('rhitPct')
    $sc = 0.0; foreach ($k in $vec.Keys) { if ($w.ContainsKey($k)) { $sc += $vec[$k] * $w[$k] } }
    if (-not $SW.caps.Count) { $sc += $hit * [double]$w['hitPct']; $hit = 0.0 }
    if ($it.dps) {
        $ranged = $it.slot -in 15, 25, 26
        if ($ranged) { $dw = [double]$w['rangedDps']; $sk = 'rangedSpeed'; $ref = $(if ($w.rangedSpeedRef) { $w.rangedSpeedRef } else { 2.8 }) }
        elseif ($hand -eq 'off') { $dw = $(if ($w.ContainsKey('ohDps')) { $w.ohDps } else { 0.5 * [double]$w['dps'] }); $sk = 'ohSpeed'; $ref = $(if ($w.ohSpeedRef) { $w.ohSpeedRef } else { 2.4 }) }
        else { $dw = [double]$w['dps']; $sk = 'speed'; $ref = $(if ($w.speedRef) { $w.speedRef } elseif ($it.slot -eq 17) { 3.3 } else { 2.4 }) }
        $ws = [double]$it.dps * $dw
        if ($it.speed -and $w.ContainsKey($sk)) { $ws += ([double]$it.speed - $ref) * 10 * $w[$sk] }
        if ($it.cls -eq 2 -and $it.sub -eq 15 -and -not $ranged) { $dk = $(if ($hand -eq 'off') { 'ohDagger' } else { 'dagger' }); if ($w.ContainsKey($dk)) { $ws += $w[$dk] } }
        $sc += [Math]::Max(0, $ws)
    }
    $sc += Get-FlbSetShare $id $SW
    return @($sc, $hit)
}

# per slot the best items for one spec and faction: @{ slot = @( @{ id; st; twoHand; oh } ... ) }, plus the hit total
function Get-FlbRanking([string]$specKey, [string]$fac, [int]$keep = 4) {
    $SW = Get-StatWeights $specKey
    if (-not $SW -or -not $SW.flb -or -not $FlbI) { return $null }
    $fk = "$($SW.cls).$($SW.spec)"; $cid = $FlbClassId[$SW.cls]; $side = $(if ($fac -eq 'Alliance') { 1 } else { 2 })
    $setups = $(if ($FlbSetups[$fk]) { $FlbSetups[$fk] } else { @('twohand', 'held') })
    $dagger = @{ 'ROGUE.assassination' = 'both'; 'ROGUE.subtlety' = 'main' }[$fk]
    $relicOnly = $cid -in 2, 7, 11; $wands = $cid -in 5, 8, 9
    $mainTypes = @{}; $offKinds = @{}
    foreach ($s in $setups) {
        switch ($s) {
            'twohand'   { $mainTypes['2h'] = 1 }
            'dualwield' { $mainTypes['1h'] = 1; $offKinds['weapon'] = 1 }
            'shield'    { $mainTypes['1h'] = 1; $offKinds['shield'] = 1; if ($fk -notin 'WARRIOR.protection', 'PALADIN.protection') { $offKinds['held'] = 1 } }
            'held'      { $mainTypes['1h'] = 1; $offKinds['held'] = 1; if ($cid -in 1, 2, 7) { $offKinds['shield'] = 1 } }
        }
    }
    # candidates per slot: @{ id; it; slot; hand; score; hit }
    $cand = @{}
    $add = { param($slot, $id, $it, $hand) $r = Get-FlbItemScore $it $id $SW $hand
             if (-not $cand.ContainsKey($slot)) { $cand[$slot] = [Collections.ArrayList]@() }
             [void]$cand[$slot].Add(@{ id = $id; it = $it; score = $r[0]; hit = $r[1]; twoHand = ($it.slot -eq 17) }) }
    foreach ($p in $FlbI.items.PSObject.Properties) {
        $id = $p.Name; $it = $p.Value
        if ([int]$it.req -gt 60 -or -not (Test-FlbEquip $it $cid $fk) -or -not (Test-FlbSource $it $side)) { continue }
        $is = [int]$it.slot
        if ($FlbArmorSlot.ContainsKey($is)) { & $add $FlbArmorSlot[$is] $id $it 'main'; continue }
        if ($it.cls -eq 2 -and $is -in 13, 17, 21, 22) {
            $sub = [int]$it.sub
            if ($is -eq 17) { if ($mainTypes['2h'] -and $FlbTwoHand -contains $sub) { & $add 'mainhand' $id $it 'main' }; continue }
            $oneType = ($FlbOneHand -contains $sub) -or $sub -eq 14
            if ($is -in 13, 21 -and $mainTypes['1h'] -and $oneType -and -not ($dagger -and $sub -ne 15)) { & $add 'mainhand' $id $it 'main' }
            if ($is -in 13, 22 -and $offKinds['weapon'] -and $oneType -and -not ($dagger -eq 'both' -and $sub -ne 15)) { & $add 'offhand' $id $it 'off' }
            continue
        }
        if ($is -eq 14 -and $offKinds['shield']) { & $add 'offhand' $id $it 'off'; continue }
        if ($is -eq 23 -and $offKinds['held']) { & $add 'offhand' $id $it 'off'; continue }
        if ($is -eq 28) { & $add 'relic' $id $it 'main'; continue }
        if ($is -in 15, 25, 26 -and -not $relicOnly) {
            $sub = [int]$it.sub
            if ($wands) { if ($sub -eq 19) { & $add 'relic' $id $it 'main' } }
            elseif ($sub -ne 19 -and -not ($cid -eq 3 -and $sub -eq 16)) { & $add 'relic' $id $it 'main' }
        }
    }
    # rank, pricing hit against the cap with the hit of the BiS picks in the other slots (a few rounds)
    $capped = $SW.caps.Count -gt 0
    $bisHit = @{}; $gear = 0.0; $out = $null
    for ($round = 0; $round -lt $(if ($capped) { 3 } else { 1 }); $round++) {
        $val = { param($c, $slot) $c.score + $(if ($capped) { Get-FlbHitValue ($SW.baseHit + $gear - [double]$bisHit[$slot]) $c.hit $SW } else { 0 }) }
        $ohBest = 0.0; $ohBestHit = 0.0
        foreach ($c in @($cand['offhand'])) { if (-not $c) { continue }; $v = & $val $c 'offhand'; if ($v -gt $ohBest) { $ohBest = $v; $ohBestHit = $c.hit } }
        $out = [ordered]@{}; $newHit = @{}
        foreach ($slot in $SlotOrder) {
            if (-not $cand.ContainsKey($slot)) { continue }
            $n = if ($PerSlot.ContainsKey($slot)) { $PerSlot[$slot] } else { 1 }
            $rows = @(foreach ($c in $cand[$slot]) {
                $v = & $val $c $slot; $oh = ($slot -eq 'mainhand' -and -not $c.twoHand -and $offKinds.Count -gt 0)
                @{ id = $c.id; name = $c.it.name; key = $v + $(if ($oh) { $ohBest } else { 0 }); st = $v; oh = $oh; twoHand = $c.twoHand; hit = $c.hit + $(if ($oh) { $ohBestHit } else { 0 }) } })
            $rows = @($rows | Sort-Object @{ e = { $_.key }; Descending = $true }, @{ e = { [int]$_.id } })
            # one of each name (an item with several versions, e.g. by reputation level, keeps its best)
            $seen = @{}; $rows = @($rows | Where-Object { if ($seen.ContainsKey($_.name)) { $false } else { $seen[$_.name] = 1; $true } })
            $out[$slot] = @($rows | Select-Object -First (2 * $n + $keep))
            $picks = @($rows | Select-Object -First $n)
            $hs = @($picks | ForEach-Object { [double]$_.hit })
            $newHit[$slot] = $(if ($hs.Count -ge $n) { ($hs | Measure-Object -Minimum).Minimum } else { 0.0 })
        }
        # the BiS weapons: a two-hander, or a one-hander with the best off hand (its hit then counts in the main hand)
        if ($out.Contains('mainhand') -and $out['mainhand'].Count) {
            $mh = $out['mainhand'][0]
            $newHit['offhand'] = 0.0
            if ($mh.twoHand) { $newHit['mainhand'] = [double]$mh.hit } else { $newHit['mainhand'] = [double]$mh.hit }
        }
        $g2 = 0.0; foreach ($slot in $SlotOrder) {
            if (-not $out.Contains($slot)) { continue }
            $n = if ($PerSlot.ContainsKey($slot)) { $PerSlot[$slot] } else { 1 }
            if ($slot -eq 'offhand') { continue }
            if ($slot -eq 'mainhand') { $g2 += $newHit['mainhand']; continue }
            foreach ($x in @($out[$slot] | Select-Object -First $n)) { $g2 += [double]$x.hit }
        }
        $bisHit = $newHit; $gear = $g2
    }
    return @{ slots = $out; hit = $(if ($capped) { [ordered]@{ total = [Math]::Round($SW.baseHit + $gear, 1); talents = $SW.baseHit; cap = $SW.caps[0] } } else { $null }); ohBest = $ohBest }
}
