# Stat priorities per spec -> stat weights, used to order everything below the guides' BiS picks.
# Dot-source after lib.ps1. Keep it ASCII-only.
#
# Sources (checked 2026-12-03): Icy Veins "<spec>-pve-stat-priority" pages and the "Stat Priorities" part of
# Method's "bis-gear-and-stats" pages. Where they differ, Icy Veins' order wins and Method fills in the stats
# Icy Veins leaves out. Hit / expertise caps are ignored: pre-raid gear does not reach them.
#
# How a priority becomes weights:
#  1. every stat has a budget size (what one point costs an item): 1 for Str/Agi/Sta/Int/Spi/spell power,
#     10 per 1% of hit / crit / expertise / dodge / parry / block (Forever gives these in 0.1% steps, and
#     Method counts 0.1% as one point of spell power), 2 per MP5, 0.5 per attack power (2 AP = 1 Str),
#     7 per weapon DPS (14 AP = 1 DPS), 0.05 per armour point;
#  2. that is multiplied by the stat's place in the priority: 1st 1.0, 2nd 0.85, 3rd 0.7 ... (never below 0.2);
#     "=" shares a place;
#  3. stats not in the priority count 0, except Stamina (0.1: a little survival for everyone).
# Score of an item = sum of its stats x weights.

$StatUnit = @{ Str = 1; Agi = 1; Sta = 1; Int = 1; Spi = 1; SpellDmg = 1; Healing = 1; Pierce = 1; MP5 = 2
               Hit = 10; Crit = 10; Expertise = 10; Dodge = 10; Parry = 10; Block = 10; Haste = 10
               Defense = 1; BlockValue = 0.3; Armor = 0.05; AP = 0.5; RAP = 0.5; WeaponSkill = 2; MeleeDPS = 7; RangedDPS = 7 }
$StatName = @{ Str = 'Strength'; Agi = 'Agility'; Sta = 'Stamina'; Int = 'Intellect'; Spi = 'Spirit'; SpellDmg = 'Spell damage'; Healing = 'Healing power'
               Pierce = 'Spell pierce'; MP5 = 'MP5'; Hit = 'Hit'; Crit = 'Crit'; Expertise = 'Expertise'; Dodge = 'Dodge'; Parry = 'Parry'; Block = 'Block'
               Haste = 'Haste'; Defense = 'Defense'; BlockValue = 'Block value'; Armor = 'Armor'; AP = 'Attack power'; RAP = 'Ranged attack power'
               WeaponSkill = 'Weapon skill'; MeleeDPS = 'Weapon DPS'; RangedDPS = 'Ranged weapon DPS' }

# pri = priority (best first); schools = school-only spell damage and how much of it counts
$StatPriority = @{
    'balance-druid'        = @{ pri = 'Hit > Crit > SpellDmg = Pierce > Int > MP5 > Spi'; schools = @{ Arcane = 0.5; Nature = 0.5 } }
    'feral-cat-druid'      = @{ pri = 'MeleeDPS > Expertise > Hit > Agi > Str = AP > Crit' }
    'feral-bear-off-druid' = @{ pri = 'MeleeDPS > Expertise > Hit > Agi > Str = AP > Sta > Armor > Defense > Crit' }
    'feral-bear-def-druid' = @{ pri = 'Armor > Defense > Sta > Agi > Dodge > MeleeDPS > Expertise > Hit > Str = AP' }
    'restoration-druid'    = @{ pri = 'Healing > Int > Spi > MP5 > Crit' }
    'beast-mastery-hunter' = @{ pri = 'RangedDPS > Hit > Crit > Agi = Int > AP = RAP > Str' }
    'marksmanship-hunter'  = @{ pri = 'RangedDPS > Hit > Crit > Agi = Int > AP = RAP > Str' }
    'survival-weave-hunter' = @{ pri = 'MeleeDPS = RangedDPS > Hit > Crit > Agi = Int > AP = RAP > Str' }
    'survival-melee-hunter' = @{ pri = 'MeleeDPS > Hit > Crit > Agi = Int > AP > Str' }
    'arcane-mage'          = @{ pri = 'Hit = SpellDmg > Crit > Pierce > Int > Spi > MP5'; schools = @{ Arcane = 1 } }
    'fire-mage'            = @{ pri = 'Hit = SpellDmg > Crit > Pierce > Int > Spi > MP5'; schools = @{ Fire = 1 } }
    'frost-mage'           = @{ pri = 'Hit = SpellDmg > Crit > Int > Pierce > MP5 > Spi'; schools = @{ Frost = 1 } }
    'holy-paladin'         = @{ pri = 'Healing > Int > Crit > Spi > MP5' }
    'protection-paladin'   = @{ pri = 'Sta = Defense > Hit > SpellDmg > Expertise > Int > Str = AP > Block > Crit > Armor'; schools = @{ Holy = 1 } }
    'retribution-paladin'  = @{ pri = 'MeleeDPS > Hit > Expertise > Str = AP > SpellDmg > Crit > Agi > Int'; schools = @{ Holy = 1 } }
    'shockadin-paladin'    = @{ pri = 'MeleeDPS > Hit > SpellDmg > Crit > Expertise > Str = AP > Int'; schools = @{ Holy = 1 } }
    'discipline-priest'    = @{ pri = 'Healing > MP5 > Int = Spi > Crit' }
    'holy-priest'          = @{ pri = 'Healing > MP5 > Spi = Int > Crit' }
    'shadow-priest'        = @{ pri = 'Hit > SpellDmg > Crit > Pierce > Spi > Int'; schools = @{ Shadow = 1 } }
    'assassination-rogue'  = @{ pri = 'MeleeDPS > Expertise > Hit > Agi > Crit > Str = AP > WeaponSkill' }
    'combat-rogue'         = @{ pri = 'MeleeDPS > Expertise > Hit > Agi > Crit > Str = AP > WeaponSkill' }
    'subtlety-rogue'       = @{ pri = 'MeleeDPS > Expertise = Hit > WeaponSkill > Agi > Crit > Str = AP' }
    'elemental-shaman'     = @{ pri = 'SpellDmg = Hit > Crit > Int > MP5 > Spi'; schools = @{ Nature = 1; Fire = 0.5; Frost = 0.3 } }
    'enhancement-shaman'   = @{ pri = 'MeleeDPS > Hit > Expertise > Crit > Str = Int = AP > SpellDmg > Agi > MP5'; schools = @{ Nature = 0.5; Fire = 0.3; Frost = 0.3 } }
    'restoration-shaman'   = @{ pri = 'Healing > Crit > Int > MP5 > Spi' }
    'affliction-warlock'   = @{ pri = 'Hit > SpellDmg > Crit = Pierce > Int > MP5 > Spi'; schools = @{ Shadow = 1; Fire = 0.2 } }
    'demonology-warlock'   = @{ pri = 'Hit > SpellDmg > Crit = Pierce > Int > MP5 > Spi'; schools = @{ Shadow = 0.8; Fire = 0.6 } }
    'destruction-warlock'  = @{ pri = 'Hit > SpellDmg = Pierce > Crit > Int > MP5 > Spi'; schools = @{ Shadow = 0.8; Fire = 0.6 } }
    'arms-warrior'         = @{ pri = 'MeleeDPS > Hit > Expertise > Crit > Str = AP > Agi' }
    'fury-warrior'         = @{ pri = 'MeleeDPS > Hit > Expertise > Crit > Str = AP > Agi' }
    'protection-warrior'   = @{ pri = 'Sta > Expertise > Hit > Defense > Armor > Crit > Agi > Str = AP > Parry = Dodge = Block > MeleeDPS' }
    'prot-threat-warrior'  = @{ pri = 'Expertise > Hit > Agi > Str = AP > Sta > MeleeDPS > Crit > Defense > Armor' }
    'prot-surv-warrior'    = @{ pri = 'Sta > Armor > Agi > Dodge = Parry = Block > Defense > Expertise > Hit > BlockValue' }
}

# spec key -> @{ w = weights per stat point; pri = readable priority; schools }
function Get-StatWeights([string]$key) {
    $f = Get-FlbWeights $key; if ($f) { return $f }
    $p = $StatPriority[$key]; if (-not $p) { return $null }
    $w = @{}; $place = 0
    foreach ($grp in ($p.pri -split '>')) {
        $f = [Math]::Max(0.2, 1 - 0.15 * $place)
        foreach ($st in ($grp -split '=')) { $st = $st.Trim(); if ($st) { $w[$st] = $StatUnit[$st] * $f } }
        $place++
    }
    if (-not $w.ContainsKey('Sta')) { $w['Sta'] = 0.1 }
    $nice = (($p.pri -split '>') | ForEach-Object { (($_ -split '=') | ForEach-Object { $StatName[$_.Trim()] }) -join ' = ' }) -join ' > '
    return @{ w = $w; pri = $nice; schools = $(if ($p.schools) { $p.schools } else { @{} }) }
}

# score of one item for one spec in one slot ($sv = stat vector from Parse-WhStats)
function Get-StatScore($sv, $SW, [string]$slot, $it = $null, [string]$id = '') {
    if (-not $sv -or -not $SW) { return 0.0 }
    if ($SW.flb) { return Get-FlbScore $sv $SW $slot $it $id }
    $w = $SW.w; $sc = 0.0
    foreach ($k in @($sv.Keys)) {
        $v = [double]$sv[$k]
        if ($k -eq 'DPS') {
            if ($slot -eq 'relic') { if ($w.ContainsKey('RangedDPS')) { $sc += $v * $w['RangedDPS'] } }
            elseif ($w.ContainsKey('MeleeDPS')) { $sc += $v * $w['MeleeDPS'] * $(if ($slot -eq 'offhand') { 0.5 } else { 1 }) }
            continue
        }
        if ($k -match '^(Arcane|Nature|Fire|Frost|Shadow|Holy)Dmg$') {
            $part = $SW.schools[$Matches[1]]
            if ($part -and $w.ContainsKey('SpellDmg')) { $sc += $v * $w['SpellDmg'] * $part }
            continue
        }
        if ($k -eq 'Speed') { continue }
        if ($w.ContainsKey($k)) { $sc += $v * $w[$k] }
    }
    return $sc
}

# ---- Forever Leveling BiS weights (preferred) -----------------------------------------------------------------
# flb-weights.json holds the level 60 stat weights and set bonus values of the "Forever Leveling BiS" addon by Thunder
# (used with the author's permission; import-flb.ps1 reads them from the installed addon). Its weights come from
# simulated level 60 boss fights, so they replace the priority-based weights above for every spec the addon has.
# Specs the addon does not split out (Shockadin, Protection Warrior Threat / Survivability) keep the weights above.
$FlbSpec = @{ 'balance-druid' = 'DRUID.balance'; 'feral-cat-druid' = 'DRUID.feral'; 'feral-bear-off-druid' = 'DRUID.bear'; 'feral-bear-def-druid' = 'DRUID.bear'
    'restoration-druid' = 'DRUID.restoration'; 'beast-mastery-hunter' = 'HUNTER.beastmastery'; 'marksmanship-hunter' = 'HUNTER.marksmanship'
    'survival-weave-hunter' = 'HUNTER.survival'; 'survival-melee-hunter' = 'HUNTER.survivalmelee'; 'arcane-mage' = 'MAGE.arcane'; 'fire-mage' = 'MAGE.fire'
    'frost-mage' = 'MAGE.frost'; 'holy-paladin' = 'PALADIN.holy'; 'protection-paladin' = 'PALADIN.protection'; 'retribution-paladin' = 'PALADIN.retribution'
    'discipline-priest' = 'PRIEST.discipline'; 'holy-priest' = 'PRIEST.holy'; 'shadow-priest' = 'PRIEST.shadow'; 'assassination-rogue' = 'ROGUE.assassination'
    'combat-rogue' = 'ROGUE.combat'; 'subtlety-rogue' = 'ROGUE.subtlety'; 'elemental-shaman' = 'SHAMAN.elemental'; 'enhancement-shaman' = 'SHAMAN.enhancement'
    'restoration-shaman' = 'SHAMAN.restoration'; 'affliction-warlock' = 'WARLOCK.affliction'; 'demonology-warlock' = 'WARLOCK.demonology'
    'destruction-warlock' = 'WARLOCK.destruction'; 'arms-warrior' = 'WARRIOR.arms'; 'fury-warrior' = 'WARRIOR.fury'; 'protection-warrior' = 'WARRIOR.protection' }
$Flb = $null; $FlbSetOf = @{}
$flbFile = Join-Path $PSScriptRoot 'flb-weights.json'
if (Test-Path $flbFile) {
    $Flb = [IO.File]::ReadAllText($flbFile) | ConvertFrom-Json
    foreach ($s in $Flb.sets) { foreach ($i in $s.items) { $FlbSetOf["$i"] = $s } }
}
# our stat keys -> the addon's (per point; hit, crit, expertise, dodge, parry, block per 1%)
$FlbKey = @{ Str = 'str'; Agi = 'agi'; Sta = 'sta'; Int = 'int'; Spi = 'spi'; MP5 = 'manargn'; Hit = 'hitPct'; Crit = 'critPct'; Expertise = 'expPct'
             Dodge = 'dodgePct'; Parry = 'parryPct'; Block = 'blockPct'; Defense = 'defrtng'; BlockValue = 'block'; Armor = 'armor'; AP = 'atkpwr'
             RAP = 'rgdatkpwr'; Pierce = 'splpen'; ArcaneDmg = 'arcsplpwr'; NatureDmg = 'natsplpwr'; FireDmg = 'firsplpwr'; FrostDmg = 'frosplpwr'
             ShadowDmg = 'shasplpwr'; HolyDmg = 'holsplpwr' }
$FlbName = @{ hitPct = 'Hit (1%)'; critPct = 'Crit (1%)'; expPct = 'Expertise (1%)'; dodgePct = 'Dodge (1%)'; parryPct = 'Parry (1%)'; blockPct = 'Block (1%)'
              splpwr = 'Spell power'; spldmg = 'Spell damage'; splheal = 'Healing'; splpen = 'Spell pierce'; int = 'Intellect'; spi = 'Spirit'; sta = 'Stamina'
              str = 'Strength'; agi = 'Agility'; manargn = 'MP5'; atkpwr = 'Attack power'; rgdatkpwr = 'Ranged attack power'; defrtng = 'Defense'
              block = 'Block value'; armor = 'Armor'; dps = 'Weapon DPS'; ohDps = 'Off-hand DPS'; rangedDps = 'Ranged DPS'
              arcsplpwr = 'Arcane damage'; natsplpwr = 'Nature damage'; firsplpwr = 'Fire damage'; frosplpwr = 'Frost damage'; shasplpwr = 'Shadow damage'; holsplpwr = 'Holy damage' }

function Get-FlbWeights([string]$key) {
    if (-not $Flb -or -not $FlbSpec[$key]) { return $null }
    $c, $s = $FlbSpec[$key] -split '\.'
    $o = $Flb.specs.$c.$s; if (-not $o) { return $null }
    $w = @{}; foreach ($p in $o.PSObject.Properties) { $w[$p.Name] = [double]$p.Value }
    $shown = @($w.Keys | Where-Object { $FlbName[$_] -and $w[$_] -gt 0 } | Sort-Object @{ e = { $w[$_] }; Descending = $true } | ForEach-Object { "$($FlbName[$_]) $([Math]::Round($w[$_], 2))" })
    # hit caps: +1% hit is worth hitPct up to the first cap, hitPctOver up to the second, nothing past it.
    # baseHit = the hit a level 60 build of the spec has from talents, before gear.
    $kinds = @($Flb.hitCaps.$c.$s); $caps = @($kinds | Where-Object { $_ } | ForEach-Object { [double]$Flb.capValues.$_ })
    $base = 0.0; if ($kinds.Count -and $Flb.baseHit.$c.$s) { $base = [double]$Flb.baseHit.$c.$s.($kinds[0]) }
    $capTxt = if ($caps.Count) { " Hit counts up to the $($kinds[0]) hit cap of $($caps[0])% (talents give $base%), using the hit of the guides' BiS gear in the other slots." } else { '' }
    return @{ flb = $w; cls = $c; spec = $s; caps = $caps; baseHit = $base; hitRest = $base
              pri = 'Stat weights per point: ' + ($shown -join ', ') + '. From Forever Leveling BiS (simulated level 60 fights).' + $capTxt; schools = @{} }
}
# the worth of an item's +$h% hit on top of $rest% hit from talents and the other gear
function Get-FlbHitValue([double]$rest, [double]$h, $SW) {
    $w = $SW.flb; $c1 = $SW.caps[0]; $c2 = $(if ($SW.caps.Count -gt 1) { $SW.caps[1] } else { [double]::MaxValue })
    $over = $(if ($w.ContainsKey('hitPctOver')) { $w.hitPctOver } else { 0.0 })
    $a = [Math]::Max(0, [Math]::Min($rest + $h, $c1) - $rest)                                   # below the first cap
    $b = [Math]::Max(0, [Math]::Min($rest + $h, $c2) - [Math]::Max($rest, $c1))                 # between the caps
    return $a * [double]$w.hitPct + $b * $over
}
function Get-FlbVecScore($vec, $w) { $t = 0.0; foreach ($k in @($vec.Keys)) { if ($w.ContainsKey($k)) { $t += [double]$vec[$k] * $w[$k] } }; $t }
# a set piece's share of its set bonus: the best "bonus / pieces needed" of the set's bonus steps for this spec
function Get-FlbSetShare($id, $SW) {
    $set = $FlbSetOf["$id"]; if (-not $set) { return 0.0 }
    $v = $set.values.($SW.cls); if ($v) { $v = $v.($SW.spec) }; if (-not $v) { return 0.0 }
    $best = 0.0
    foreach ($t in $v.PSObject.Properties) { $vec = @{}; foreach ($p in $t.Value.PSObject.Properties) { $vec[$p.Name] = $p.Value }; $sh = (Get-FlbVecScore $vec $SW.flb) / [int]$t.Name; if ($sh -gt $best) { $best = $sh } }
    return $best
}
function Get-FlbScore($sv, $SW, [string]$slot, $it, [string]$id) {
    $w = $SW.flb; $vec = @{}
    foreach ($k in @($sv.Keys)) { if ($FlbKey.ContainsKey($k)) { $vec[$FlbKey[$k]] = [double]$sv[$k] } }
    # spell power: "damage and healing" = splpwr; damage only = spldmg; healing only = splheal
    $sd = [double]$sv['SpellDmg']; $he = [double]$sv['Healing']
    if ($sd -gt 0 -and $sd -eq $he) { $vec['splpwr'] = $sd } else { if ($sd) { $vec['spldmg'] = $sd }; if ($he) { $vec['splheal'] = $he } }
    if ($SW.caps.Count -and $vec.Contains('hitPct')) { $h = $vec['hitPct']; $vec.Remove('hitPct'); $sc = (Get-FlbVecScore $vec $w) + (Get-FlbHitValue $SW.hitRest $h $SW) }
    else { $sc = Get-FlbVecScore $vec $w }
    # weapons: DPS, speed (per 0.1 s from the speed the weight was measured at), daggers
    $dps = [double]$sv['DPS']; $spd = [double]$sv['Speed']
    if ($dps) {
        $two = $it -and "$($it.slot)" -eq 'Two-Hand'; $dagger = $it -and "$($it.armor)" -eq 'Dagger'
        if ($slot -eq 'relic') { $sc += $dps * $(if ($w.rangedDps) { $w.rangedDps } else { 0 }); $sk = 'rangedSpeed'; $ref = $(if ($w.rangedSpeedRef) { $w.rangedSpeedRef } else { 2.8 }) }
        elseif ($slot -eq 'offhand') { $sc += $dps * $(if ($w.ContainsKey('ohDps')) { $w.ohDps } else { 0.5 * [double]$w.dps }); $sk = 'ohSpeed'; $ref = $(if ($w.ohSpeedRef) { $w.ohSpeedRef } else { 2.4 }); if ($dagger -and $w.ohDagger) { $sc += $w.ohDagger } }
        else { $sc += $dps * [double]$w.dps; $sk = 'speed'; $ref = $(if ($w.speedRef) { $w.speedRef } elseif ($two) { 3.3 } else { 2.4 }); if ($dagger -and $w.dagger) { $sc += $w.dagger } }
        if ($spd -and $w.ContainsKey($sk)) { $sc += ($spd - $ref) * 10 * $w[$sk] }
    }
    if ($id) { $sc += Get-FlbSetShare $id $SW }
    return $sc
}
