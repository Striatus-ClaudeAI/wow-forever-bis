# Reads the installed "Forever Leveling BiS" addon (by Thunder, used with the author's permission) and saves its
# level 60 stat weights and set bonus values to app/flb-weights.json, which fetch.ps1 uses to order the lists.
# Run it by hand after updating the addon:  powershell -ExecutionPolicy Bypass -File app\import-flb.ps1
param([string]$AddOn = '')
# No -AddOn given: use the World of Warcraft folder on whichever drive it is on
if (-not $AddOn) { $AddOn = Get-PSDrive -PSProvider FileSystem | ForEach-Object { Join-Path $_.Root 'World of Warcraft\_forever_\Interface\AddOns\ForeverLevelingBiS' } | Where-Object { Test-Path $_ } | Select-Object -First 1; if (-not $AddOn) { throw 'Forever Leveling BiS addon not found in X:\World of Warcraft\_forever_ on any drive: pass -AddOn <folder>' } }
$ErrorActionPreference = 'Stop'
$out = Join-Path $PSScriptRoot 'flb-weights.json'
$toc = Get-Content (Join-Path $AddOn 'ForeverLevelingBiS.toc')
$version = (($toc | Where-Object { $_ -match '^## Version:' }) -replace '^## Version:\s*', '').Trim()

function Read-Pairs([string]$s) {
    $h = [ordered]@{}
    foreach ($m in [regex]::Matches($s, '(\w+)\s*=\s*(-?[\d.]+)')) { $h[$m.Groups[1].Value] = [double]$m.Groups[2].Value }
    return $h
}

# 1. the model's level 60 row per spec (default weapon setup), and per weapon setup where the spec has its own
#    ("enhancement@shield": Enhancement with a one-hander and shield)
$specs = [ordered]@{}; $caps = [ordered]@{}; $baseHit = [ordered]@{}; $cls = ''; $spec = ''; $inSetups = $false; $setup = ''
foreach ($line in [IO.File]::ReadAllLines((Join-Path $AddOn 'Data\ModelWeights.lua'))) {
    if ($line -match '^    ([A-Z]+) = \{') { $cls = $Matches[1]; $specs[$cls] = [ordered]@{}; $caps[$cls] = [ordered]@{}; $baseHit[$cls] = [ordered]@{}; continue }
    if ($line -match '^        (\w+) = \{ source') { $spec = $Matches[1]; $inSetups = $false; $setup = ''; continue }
    if ($line -match 'setups = \{') { $inSetups = $true; continue }
    if ($inSetups -and $line -match '^\s+(\w+) = \{ brackets') { $setup = $Matches[1]; continue }
    if (-not $spec -or $line -notmatch 'upTo = 60\b' -or ($inSetups -and -not $setup)) { continue }
    $key = $(if ($inSetups) { "$spec@$setup" } else { $spec })
    if ($specs[$cls].Contains($key)) { continue }
    $w = Read-Pairs ([regex]::Match($line, 'stats = \{([^}]*)\}').Groups[1].Value)
    $ref = Read-Pairs ([regex]::Match($line, 'speedRef = \{([^}]*)\}').Groups[1].Value)
    foreach ($k in @($ref.Keys)) { $w[$k + 'Ref'] = $ref[$k] }
    $specs[$cls][$key] = $w
    # a level 60 build's hit from talents before gear (v1.18: the row's talentHit; Hit.lua's TEMPLATE_HIT before)
    $th = [regex]::Match($line, 'talentHit = \{([^}]*)\}'); if ($th.Success) { $baseHit[$cls][$key] = Read-Pairs $th.Groups[1].Value }
    $hc = [regex]::Match($line, 'hitCaps = \{([^}]*)\}'); if ($hc.Success) { $caps[$cls][$key] = @([regex]::Matches($hc.Groups[1].Value, '"(\w+)"') | ForEach-Object { $_.Groups[1].Value }) }
}

# 2. +1% crit / hit when the model row has none (the addon's level 60 defaults)
$wt = [IO.File]::ReadAllText((Join-Path $AddOn 'Weights.lua'))
foreach ($key in 'critPct', 'hitPct') {
    $tbl = [regex]::Match($wt, '(?s)local ' + $(if ($key -eq 'critPct') { 'CRIT_PCT' } else { 'HIT_PCT' }) + ' = \{(.*?)\n\}').Groups[1].Value
    foreach ($m in [regex]::Matches($tbl, '([A-Z]+)\s*=\s*\{([^}]*)\}')) {
        $c = $m.Groups[1].Value; $d = Read-Pairs $m.Groups[2].Value
        foreach ($s in $d.Keys) { if (-not $specs[$c]) { continue }
            foreach ($k2 in @($specs[$c].Keys | Where-Object { $_ -eq $s -or $_ -like "$s@*" })) { if (-not $specs[$c][$k2].Contains($key)) { $specs[$c][$k2][$key] = $d[$s] } } }
    }
}

# 2b. hit caps (total hit per kind) and a level 60 build's hit from talents before gear (Hit.lua)
$hit = [IO.File]::ReadAllText((Join-Path $AddOn 'Hit.lua'))
$capVal = Read-Pairs ([regex]::Match($hit, 'ns\.HIT_CAPS = \{([^}]*)\}').Groups[1].Value)
$tb = [regex]::Match($hit, '(?s)local TEMPLATE_HIT = \{(.*?)\n\}').Groups[1].Value
foreach ($m in [regex]::Matches($tb, '(?s)([A-Z]+) = \{(.*?)\},\s*(?=[A-Z]+ = |--|$)')) {
    $c = $m.Groups[1].Value; if (-not $baseHit[$c]) { $baseHit[$c] = [ordered]@{} }
    foreach ($sm in [regex]::Matches($m.Groups[2].Value, '(\w+) = \{([^}]*)\}')) { if (-not $baseHit[$c].Contains($sm.Groups[1].Value)) { $baseHit[$c][$sm.Groups[1].Value] = Read-Pairs $sm.Groups[2].Value } }
}

# 3. set bonuses: per set its items and, per class / spec, the stats each piece count gives
$sets = @()
$sb = [IO.File]::ReadAllText((Join-Path $AddOn 'Data\SetBonuses.lua'))
foreach ($m in [regex]::Matches($sb, '(?s)\["([^"]+)"\] = \{ id = (\d+), size = (\d+), items = \{([^}]*)\}, values = \{(.*?)\n    \} \}')) {
    $vals = [ordered]@{}
    foreach ($cm in [regex]::Matches(($m.Groups[5].Value -replace '\["([\w:]+)"\] =', '$1 ='), '(?m)^\s+([A-Z]+) = \{(.*)\},?\s*$')) {
        $c = $cm.Groups[1].Value; $vals[$c] = [ordered]@{}
        foreach ($sm in [regex]::Matches($cm.Groups[2].Value, '([\w:]+) = \{((?:\s*\[\d+\] = \{[^}]*\},?)+)\s*\}')) {
            $tiers = [ordered]@{}
            foreach ($tm in [regex]::Matches($sm.Groups[2].Value, '\[(\d+)\] = \{([^}]*)\}')) { $tiers[$tm.Groups[1].Value] = Read-Pairs $tm.Groups[2].Value }
            $vals[$c][$sm.Groups[1].Value] = $tiers
        }
    }
    $sets += [ordered]@{ name = $m.Groups[1].Value; items = @([regex]::Matches($m.Groups[4].Value, '\d+') | ForEach-Object { [int]$_.Value }); values = $vals }
}

$n = 0; foreach ($c in $specs.Keys) { $n += @($specs[$c].Keys | Where-Object { $_ -notlike '*@*' }).Count }
if ($n -lt 27 -or $sets.Count -lt 20) { throw "Read only $n specs and $($sets.Count) sets - the addon's files changed; not saving." }
$doc = [ordered]@{ source = "Forever Leveling BiS $version by Thunder (curseforge.com/wow/addons/forever-leveling-bis), used with permission"
                   imported = (Get-Date).ToString('yyyy-MM-dd'); specs = $specs; hitCaps = $caps; capValues = $capVal; baseHit = $baseHit; sets = $sets }
[IO.File]::WriteAllText($out, ($doc | ConvertTo-Json -Depth 8 -Compress), (New-Object Text.UTF8Encoding $false))
Write-Host "Saved $n specs and $($sets.Count) sets from Forever Leveling BiS $version to $out"

# 4. the items the BiS lists are picked from (gear a level 60 can use: level 40+ or item level 45+, green or better),
#    with the manual fixes of Data/Overrides.lua, plus what item effects are worth per spec (Data/ItemEffects.lua)
#    and the class weapon / armor rules (Data/Tables.lua). Raid sources (addon v1.16+) are marked raid = 1.
$outItems = Join-Path $PSScriptRoot 'flb-items.json'
function Read-Stats([string]$s) { $h = [ordered]@{}; foreach ($m in [regex]::Matches($s, '(\w+)\s*=\s*(-?[\d.]+)')) { $h[$m.Groups[1].Value] = [double]$m.Groups[2].Value }; $h }
$ovStats = @{}; $notTank = @{}; $hide = @{}
foreach ($line in [IO.File]::ReadAllLines((Join-Path $AddOn 'Data\Overrides.lua'))) {
    if ($line -match '^\s*\[(\d+)\]\s*=\s*false') { $hide[$Matches[1]] = 1 }
    elseif ($line -match '^\s*\[(\d+)\]\s*=\s*\{.*stats\s*=\s*\{([^}]*)\}') { $ovStats[$Matches[1]] = Read-Stats $Matches[2] }
    if ($line -match '^\s*\[(\d+)\]\s*=\s*\{.*notTank\s*=\s*true') { $notTank[$Matches[1]] = 1 }
}
$items = [ordered]@{}
foreach ($line in [IO.File]::ReadAllLines((Join-Path $AddOn 'Data\Items.lua'))) {
    if ($line -notmatch '^\[(\d+)\]=\{name="((?:[^"\\]|\\.)*)"') { continue }
    $id = $Matches[1]; $name = $Matches[2] -replace '\\"', '"'
    if ($hide[$id]) { continue }
    $num = { param($k) $m = [regex]::Match($line, "[{,]$k=(-?\d+)"); if ($m.Success) { [long]$m.Groups[1].Value } else { $null } }
    $q = & $num 'quality'; $slot = & $num 'slot'; $cls = & $num 'class'; $req = & $num 'reqLevel'; $ilvl = & $num 'itemLevel'
    if ($cls -notin 2, 4 -or $slot -in $null, 0, 4, 18, 19 -or $q -lt 2) { continue }
    if ($req -lt 40 -and $ilvl -lt 45) { continue }
    $it = [ordered]@{ name = $name; q = $q; slot = $slot; cls = $cls; sub = (& $num 'subclass'); req = $req; ilvl = $ilvl }
    $lim = & $num 'limit'; if ($null -ne $lim) { $it.limit = $lim }
    $rd = & $num 'rand'; if ($null -ne $rd) { $it.rand = $rd }        # random suffix ("of the Owl"): its suffix tree (suffixes / trees below)
    if ($line -match '[{,]reqSkill=') { $it.reqSkill = 1 }                 # needs a profession to wear (engineering goggles)
    $cm = & $num 'classMask'; if ($null -ne $cm) { $it.cmask = $cm }
    $st = [regex]::Match($line, 'stats=\{([^}]*)\}'); $it.stats = $(if ($ovStats[$id]) { $ovStats[$id] } elseif ($st.Success) { Read-Stats $st.Groups[1].Value } else { [ordered]@{} })
    $wp = [regex]::Match($line, 'weapon=\{([^}]*)\}'); if ($wp.Success) { $w = Read-Stats $wp.Groups[1].Value; $it.dps = $w.dps; $it.speed = $w.speed; if ($w.Contains('cdps')) { $it.cdps = $w.cdps } }
    if ($line -match '[{,]unique=true') { $it.unique = 1 }
    if ($notTank[$id]) { $it.notTank = 1 }
    # sources: type, side (1 Alliance, 2 Horde), pvp = honor gear, bgrep = battleground reputation reward
    $srcs = @()
    $sp = [regex]::Match($line, 'sources=\{(.*)\}\},?\s*$')
    if ($sp.Success) {
        foreach ($chunk in ($sp.Groups[1].Value -split '\{type="' | Select-Object -Skip 1)) {
            $t = ($chunk -split '"')[0]; $s = [ordered]@{ t = $t }
            if ($chunk -match '[{,]side=(\d)') { $s.side = [int]$Matches[1] }
            $rep = $(if ($chunk -match '[{,]repFaction=(\d+)') { [int]$Matches[1] } else { 0 }); if ($rep) { $s.rep = $rep }
            $npc = $(if ($chunk -match '[{,]npcId=(\d+)') { [int]$Matches[1] } else { 0 })
            # the addon calls all of these PvP; we keep honor gear out ('pvp') but rank battleground reputation
            # rewards ('bgrep': Arathi Basin / Warsong Gulch reputation, Alterac Valley quartermasters) - user's wish
            if ($t -eq 'vendor' -and $chunk -match 'currency=1792\b') { $s.t = 'pvp' }
            elseif ($t -eq 'vendor' -and ($rep -in 509, 510, 729, 730, 889, 890 -or $npc -in 13216, 13217, 13218, 13219)) { $s.t = 'bgrep'; if ($npc) { $s.npc = $npc } }
            if ($chunk -match '[{,]dungeon=true') { $s.dungeon = 1 }
            if ($chunk -match '[{,]raid=true') { $s.raid = 1 }               # raid loot, or a craft needing raid materials (only in Phase I)
            if ($chunk -match '[{,]bop=true') { $s.bop = 1 }                # a bind-on-pickup craft: only for its crafter
            if ($chunk -match '[{,]reqClass=(\d+)') { $s.rc = [int]$Matches[1] }
            if ($chunk -match '[{,]reqRace=(\d+)') { $s.rr = [long]$Matches[1] }
            # a dungeon in one faction's land (Hall of Thanes, the Stockade: Alliance; Ragefire Chasm: Horde)
            # the boss that drops it (used when the databases know no source, e.g. Forever's own raid bosses)
            if ($t -eq 'drop' -and $npc -and $chunk -match '[{,]npc="([^"]+)"') { $s.npc = $npc; $s.nm = $Matches[1] }
            if ($t -eq 'drop' -and $chunk -match '[{,]zoneId=(\d+)') { $z = [int]$Matches[1]; if ($z -in 16919, 717) { $s.side = 1 } elseif ($z -eq 2437) { $s.side = 2 } }
            # where to get it when the databases know no source (user 2026-12-16: no item may show "Other"): the zone and
            # boss name of a drop (also "Trash", "Unknown boss"), a quest's id / name / zone, a reputation's standing
            if ($chunk -match '[{,]zoneId=(\d+)') { $s.z = [int]$Matches[1] }
            if ($chunk -match '[{,]zone="([^"]+)"') { $s.zn = $Matches[1] }
            if ($chunk -match '[{,]raidZoneId=(\d+)') { $s.rz = [int]$Matches[1] }
            if ($t -eq 'drop' -and -not $s.nm -and $chunk -match '[{,]npc="([^"]+)"') { $s.nm = $Matches[1] }
            if ($t -eq 'quest' -and $chunk -match '[{,]id=(\d+)') { $s.q = [int]$Matches[1] }
            if ($t -eq 'quest' -and $chunk -match '[{,]name="([^"]+)"') { $s.qn = $Matches[1] }
            if ($chunk -match '[{,]repStanding=(\d+)') { $s.rs = [int]$Matches[1] }
            $srcs += $s
        }
    }
    $it.src = $srcs
    $items[$id] = $it
}
# item effects: per class / spec the stats an effect is worth (offHand: its worth in the off hand)
$effects = [ordered]@{}; $cur = $null
foreach ($line in [IO.File]::ReadAllLines((Join-Path $AddOn 'Data\ItemEffects.lua'))) {
    $line = $line -replace '\["([\w:]+)"\] =', '$1 ='   # a weapon setup's own row: ["fury:twohand"] (v1.18)
    if ($line -match '^    \[(\d+)\] = \{') { $cur = [ordered]@{}; $effects[$Matches[1]] = $cur; continue }
    if (-not $cur -or $line -notmatch '^\s+([A-Z]+) = \{(.*)\},?\s*$') { continue }
    $c = $Matches[1]; $cur[$c] = [ordered]@{}
    foreach ($sm in [regex]::Matches($Matches[2], '([\w:]+) = \{((?:[^{}]|\{[^{}]*\})*)\}')) {
        $body = $sm.Groups[2].Value; $off = [regex]::Match($body, 'offHand = \{([^}]*)\}')
        $e = [ordered]@{ s = (Read-Stats ($body -replace 'offHand = \{[^}]*\},?', '')) }
        if ($off.Success) { $e.oh = Read-Stats $off.Groups[1].Value }
        $cur[$c][$sm.Groups[1].Value] = $e
    }
}
# effects the addon's own model prices (Data/ModelEffects.lua), added to the ones above (Core.lua does the same)
$cur = $null
foreach ($line in [IO.File]::ReadAllLines((Join-Path $AddOn 'Data\ModelEffects.lua'))) {
    $line = $line -replace '\["([\w:]+)"\] =', '$1 ='
    if ($line -match '^    \[(\d+)\] = \{') { $id = $Matches[1]; if (-not $effects.Contains($id)) { $effects[$id] = [ordered]@{} }; $cur = $effects[$id]; continue }
    if (-not $cur -or $line -notmatch '^\s+([A-Z]+) = \{(.*)\},?\s*$') { continue }
    $c = $Matches[1]; if (-not $cur.Contains($c)) { $cur[$c] = [ordered]@{} }
    foreach ($sm in [regex]::Matches($Matches[2], '([\w:]+) = \{([^{}]*)\}')) {
        $sp2 = $sm.Groups[1].Value; $add = Read-Stats $sm.Groups[2].Value
        if (-not $cur[$c].Contains($sp2)) { $cur[$c][$sp2] = [ordered]@{ s = [ordered]@{} } }
        foreach ($k in $add.Keys) { $cur[$c][$sp2].s[$k] = [double]$cur[$c][$sp2].s[$k] + $add[$k] }
    }
}
$tables = [IO.File]::ReadAllText((Join-Path $AddOn 'Data\Tables.lua'))
$weaponProf = [ordered]@{}; foreach ($m in [regex]::Matches([regex]::Match($tables, 'ns\.WeaponProficiencies = \{(.*)').Groups[1].Value, '\[(\d+)\]=\{([\d,]*)\}')) { $weaponProf[$m.Groups[1].Value] = @($m.Groups[2].Value -split ',' | Where-Object { $_ } | ForEach-Object { [int]$_ }) }
$armorProf = Read-Pairs ([regex]::Match($tables, 'ns\.ArmorProficiencies = \{([^}]*)\}').Groups[1].Value -replace '\[(\d+)\]', 'c$1')
# random suffixes (Scoring.lua ItemSuffixes): each suffix's stats as shares (/ 10000) of a stat budget by item level,
# quality and slot type; trees = the suffixes an item's rand drops with; a caster suffix cuts a weapon's DPS to cdps
$sfxNames = @{}; foreach ($m in [regex]::Matches([regex]::Match($tables, 'ns\.SuffixNames = \{([^\n]*)\}').Groups[1].Value, '\[(\d+)\]="([^"]*)"')) { $sfxNames[$m.Groups[1].Value] = $m.Groups[2].Value }
$suffixes = [ordered]@{}
foreach ($m in [regex]::Matches([regex]::Match($tables, '(?s)ns\.Suffixes = \{(.*?)\n\}').Groups[1].Value, '\[(\d+)\]=\{name=(\d+),stats=\{([^}]*)\}(,caster=true)?\}')) {
    $s = [ordered]@{ n = $sfxNames[$m.Groups[2].Value]; s = (Read-Stats $m.Groups[3].Value) }; if ($m.Groups[4].Success) { $s.c = 1 }; $suffixes[$m.Groups[1].Value] = $s }
$trees = [ordered]@{}; foreach ($m in [regex]::Matches([regex]::Match($tables, 'ns\.SuffixTrees = \{([^\n]*)\}').Groups[1].Value, '\[(\d+)\]=\{([\d,]*)\}')) { $trees[$m.Groups[1].Value] = @($m.Groups[2].Value -split ',' | ForEach-Object { [int]$_ }) }
$budget = [ordered]@{}
foreach ($m in [regex]::Matches([regex]::Match($tables, '(?s)ns\.StatBudget = \{(.*?)\n\}').Groups[1].Value, '(?m)^\[(\d+)\]=\{(.*)\},?\s*$')) {
    $b = [ordered]@{}; foreach ($q in [regex]::Matches($m.Groups[2].Value, '\[(\d)\]=\{([\d,]*)\}')) { $b[$q.Groups[1].Value] = @($q.Groups[2].Value -split ',' | ForEach-Object { [int]$_ }) }; $budget[$m.Groups[1].Value] = $b }
if ($suffixes.Count -lt 100 -or $trees.Count -lt 20 -or $budget.Count -lt 40) { throw "Read only $($suffixes.Count) suffixes / $($trees.Count) trees / $($budget.Count) budget levels - not saving." }
if ($items.Count -lt 1000 -or $effects.Count -lt 50 -or $weaponProf.Count -lt 9) { throw "Read only $($items.Count) items / $($effects.Count) effects / $($weaponProf.Count) classes - not saving." }
$doc = [ordered]@{ source = "Forever Leveling BiS $version by Thunder, used with permission"; imported = (Get-Date).ToString('yyyy-MM-dd')
                   items = $items; effects = $effects; weaponProf = $weaponProf; armorProf = $armorProf; suffixes = $suffixes; trees = $trees; budget = $budget }
[IO.File]::WriteAllText($outItems, ($doc | ConvertTo-Json -Depth 8 -Compress), (New-Object Text.UTF8Encoding $false))
Write-Host "Saved $($items.Count) items and $($effects.Count) item effects to $outItems"

# enchants (Data/Enchants.lua: an enchanter's enchants and the kits, scopes, spikes and arcanums you apply) and what
# the proc ones are worth per spec (Data/EnchantEffects.lua): fetch.ps1 picks each slot's best enchant with the
# spec's weights, as the addon's Enchants.lua does (user 2026-12-13: the BiS enchant from Forever Leveling BiS)
$outEnch = Join-Path $PSScriptRoot 'flb-enchants.json'
$ench = [ordered]@{}
foreach ($line in [IO.File]::ReadAllLines((Join-Path $AddOn 'Data\Enchants.lua'))) {
    if ($line -notmatch '^\[(\d+)\]=\{') { continue }
    $id = $Matches[1]; $e = [ordered]@{}
    foreach ($k in 'effect', 'skill', 'reqLevel', 'itemLevel', 'item') { if ($line -match "[{,]$k=(\d+)") { $e[$k] = [int]$Matches[1] } }
    $e.name = [regex]::Match($line, 'name="([^"]*)"').Groups[1].Value
    $e.slots = @([regex]::Matches([regex]::Match($line, 'slots=\{([^}]*)\}').Groups[1].Value, '"(\w+)"') | ForEach-Object { $_.Groups[1].Value })
    $st = [regex]::Match($line, '[{,]stats=\{([^}]*)\}'); if ($st.Success) { $e.stats = Read-Stats $st.Groups[1].Value }
    if ($line -match '[{,]hand="(\w+)"') { $e.hand = $Matches[1] }
    $cl = [regex]::Match($line, '[{,]classes=\{([^}]*)\}'); if ($cl.Success) { $e.classes = @([regex]::Matches($cl.Groups[1].Value, '"(\w+)"') | ForEach-Object { $_.Groups[1].Value }) }
    $ench[$id] = $e
}
$fx = [IO.File]::ReadAllText((Join-Path $AddOn 'Data\EnchantEffects.lua'))
$body = [regex]::Match($fx, '(?s)ns\.EnchantEffects = (\{.*\})').Groups[1].Value
$body = $body -replace '--[^\n]*', '' -replace '\["([^"]+)"\]\s*=', '"$1":' -replace '\[(\d+)\]\s*=', '"$1":' -replace '\b([A-Za-z_]\w*)\s*=', '"$1":' -replace ',(\s*\})', '$1'
$enchFx = $body | ConvertFrom-Json
if ($ench.Count -lt 100 -or @($enchFx.PSObject.Properties).Count -lt 15) { throw "Read only $($ench.Count) enchants / $(@($enchFx.PSObject.Properties).Count) enchant effects - not saving." }
[IO.File]::WriteAllText($outEnch, ([ordered]@{ source = "Forever Leveling BiS $version by Thunder, used with permission"; enchants = $ench; effects = $enchFx } | ConvertTo-Json -Depth 10 -Compress), (New-Object Text.UTF8Encoding $false))
Write-Host "Saved $($ench.Count) enchants and $(@($enchFx.PSObject.Properties).Count) enchant effects to $outEnch"
