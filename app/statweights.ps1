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
function Get-StatScore($sv, $SW, [string]$slot) {
    if (-not $sv -or -not $SW) { return 0.0 }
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
