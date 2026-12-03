# Runs every time the app starts:
#  1. downloads the guides (Icy Veins + Method) for every class / spec and reads their lists,
#  2. verifies any item it has not seen before (Wowhead + Icy Veins DB + Warcraft Wiki) into data\library.json,
#  3. per spec: drops items the spec cannot use (Test-Fit), merges both guides into one ranking per slot
#     (BiS, 2nd best, alternatives) - once for Alliance and once for Horde,
#  4. compares with the previous fetch and writes data\data.js for the viewer.
# Keep this file ASCII-only (PowerShell 5.1).
param([switch]$Quiet, [string]$Only = '')
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'lib.ps1')
. (Join-Path $PSScriptRoot 'statweights.ps1')

# ---------------------------------------------------------------------------
# Specs. iv = Icy Veins gear page slug, set = which gear set on pages with several,
# skip = option headings that belong to the other sets, method = Method.gg guide slug.
# role: caster | healer | melee | ranged | tank. spell = also uses spell power.
# schools = spell schools the spec casts (items that only boost other schools are left out).
# ---------------------------------------------------------------------------
$Specs = @(
    @{ key = 'balance-druid';      cls = 'Druid';   spec = 'Balance';               iv = 'balance-druid-ranged-dps';        method = 'balance-druid';        role = 'caster'; schools = @() }
    @{ key = 'feral-cat-druid';    cls = 'Druid';   spec = 'Feral (Cat)';           iv = 'feral-druid-melee-dps-and-tank'; set = 0; method = 'feral-dps-druid';  role = 'melee' }
    @{ key = 'feral-bear-off-druid'; cls = 'Druid'; spec = 'Feral (Bear, offensive)'; iv = 'feral-druid-melee-dps-and-tank'; set = 1; method = 'feral-tank-druid'; role = 'tank' }
    @{ key = 'feral-bear-def-druid'; cls = 'Druid'; spec = 'Feral (Bear, defensive)'; iv = 'feral-druid-melee-dps-and-tank'; set = 2; method = 'feral-tank-druid'; role = 'tank' }
    @{ key = 'restoration-druid';  cls = 'Druid';   spec = 'Restoration';           iv = 'restoration-druid-healer';        method = 'restoration-druid';    role = 'healer' }
    @{ key = 'beast-mastery-hunter'; cls = 'Hunter'; spec = 'Beast Mastery';        iv = 'beast-mastery-hunter-ranged-dps'; method = 'beast-mastery-hunter'; role = 'ranged' }
    @{ key = 'marksmanship-hunter'; cls = 'Hunter';  spec = 'Marksmanship';         iv = 'marksmanship-hunter-ranged-dps';  method = 'marksmanship-hunter';  role = 'ranged' }
    @{ key = 'survival-weave-hunter'; cls = 'Hunter'; spec = 'Survival (Weaving)';  iv = 'survival-hunter-melee-dps'; set = 0; skip = 'weapons_melee'; method = 'survival-hunter'; role = 'melee' }
    @{ key = 'survival-melee-hunter'; cls = 'Hunter'; spec = 'Survival (Pure melee)'; iv = 'survival-hunter-melee-dps'; set = 1; skip = 'weapons_weaving'; method = 'survival-hunter'; role = 'melee' }
    @{ key = 'arcane-mage';        cls = 'Mage';    spec = 'Arcane';                iv = 'arcane-mage-ranged-dps';          method = 'arcane-mage';          role = 'caster'; schools = @('Arcane') }
    @{ key = 'fire-mage';          cls = 'Mage';    spec = 'Fire';                  iv = 'fire-mage-ranged-dps';            method = 'fire-mage';            role = 'caster'; schools = @('Fire') }
    @{ key = 'frost-mage';         cls = 'Mage';    spec = 'Frost';                 iv = 'frost-mage-ranged-dps';           method = 'frost-mage';           role = 'caster'; schools = @('Frost') }
    @{ key = 'holy-paladin';       cls = 'Paladin'; spec = 'Holy';                  iv = 'holy-paladin-healer';             method = 'holy-paladin';         role = 'healer' }
    @{ key = 'protection-paladin'; cls = 'Paladin'; spec = 'Protection';            iv = 'protection-paladin-tank';         method = 'protection-paladin';   role = 'tank'; spell = $true; schools = @('Holy') }
    @{ key = 'retribution-paladin'; cls = 'Paladin'; spec = 'Retribution (Unsealed Wrath)'; iv = 'retribution-paladin-melee-dps'; set = 0; skip = 'shockadin'; method = 'retribution-paladin'; role = 'melee' }
    @{ key = 'shockadin-paladin';  cls = 'Paladin'; spec = 'Retribution (Shockadin)'; iv = 'retribution-paladin-melee-dps'; set = 1; skip = 'unseal'; method = 'retribution-paladin'; role = 'melee'; spell = $true; schools = @('Holy') }
    @{ key = 'discipline-priest';  cls = 'Priest';  spec = 'Discipline';            iv = 'discipline-priest-healer';        method = '';                     role = 'healer' }
    @{ key = 'holy-priest';        cls = 'Priest';  spec = 'Holy';                  iv = 'holy-priest-healer';              method = 'holy-priest';          role = 'healer' }
    @{ key = 'shadow-priest';      cls = 'Priest';  spec = 'Shadow';                iv = 'shadow-priest-ranged-dps';        method = 'shadow-priest';        role = 'caster'; schools = @('Shadow') }
    @{ key = 'assassination-rogue'; cls = 'Rogue';  spec = 'Assassination';         iv = 'assassination-rogue-melee-dps';   method = 'assassination-rogue';  role = 'melee' }
    @{ key = 'combat-rogue';       cls = 'Rogue';   spec = 'Combat';                iv = 'combat-rogue-melee-dps';          method = 'combat-rogue';         role = 'melee' }
    @{ key = 'subtlety-rogue';     cls = 'Rogue';   spec = 'Subtlety';              iv = 'subtlety-rogue-melee-dps';        method = 'subtlety-rogue';       role = 'melee' }
    @{ key = 'elemental-shaman';   cls = 'Shaman';  spec = 'Elemental';             iv = 'elemental-shaman-ranged-dps';     method = 'elemental-shaman';     role = 'caster'; schools = @('Nature', 'Fire', 'Frost') }
    @{ key = 'enhancement-shaman'; cls = 'Shaman';  spec = 'Enhancement';           iv = 'enhancement-shaman-melee-dps';    method = 'enhancement-shaman';   role = 'melee'; spell = $true; schools = @('Nature', 'Fire', 'Frost') }
    @{ key = 'restoration-shaman'; cls = 'Shaman';  spec = 'Restoration';           iv = 'restoration-shaman-healer';       method = 'restoration-shaman';   role = 'healer' }
    @{ key = 'affliction-warlock'; cls = 'Warlock'; spec = 'Affliction';            iv = 'affliction-warlock-ranged-dps';   method = 'affliction-warlock';   role = 'caster'; schools = @('Shadow') }
    @{ key = 'demonology-warlock'; cls = 'Warlock'; spec = 'Demonology';            iv = 'demonology-warlock-ranged-dps';   method = 'demonology-warlock';   role = 'caster'; schools = @('Shadow', 'Fire') }
    @{ key = 'destruction-warlock'; cls = 'Warlock'; spec = 'Destruction';          iv = 'destruction-warlock-ranged-dps';  method = 'destruction-warlock';  role = 'caster'; schools = @('Shadow', 'Fire') }
    @{ key = 'arms-warrior';       cls = 'Warrior'; spec = 'Arms';                  iv = 'arms-warrior-melee-dps';          method = 'arms-warrior';         role = 'melee' }
    @{ key = 'fury-warrior';       cls = 'Warrior'; spec = 'Fury';                  iv = 'fury-warrior-melee-dps';          method = 'fury-warrior';         role = 'melee' }
    @{ key = 'protection-warrior'; cls = 'Warrior'; spec = 'Protection (Balanced)'; iv = 'protection-warrior-tank'; set = 0; method = 'protection-warrior'; role = 'tank' }
    @{ key = 'prot-threat-warrior'; cls = 'Warrior'; spec = 'Protection (Threat)';  iv = 'protection-warrior-tank'; set = 1; method = 'protection-warrior'; role = 'tank' }
    @{ key = 'prot-surv-warrior';  cls = 'Warrior'; spec = 'Protection (Survivability)'; iv = 'protection-warrior-tank'; set = 2; method = 'protection-warrior'; role = 'tank' }
)
foreach ($sp in $Specs) {
    if (-not $sp.Contains('set')) { $sp.set = 0 }; if (-not $sp.Contains('skip')) { $sp.skip = '' }
    if (-not $sp.Contains('schools')) { $sp.schools = @() }; if (-not $sp.Contains('spell')) { $sp.spell = $false }
    $base = ($sp.spec -split ' [(]')[0]
    $sp.title = $base + ' ' + $sp.cls
    if ($sp.spec -match '[(](.+)[)]') { $sp.title += ' (' + $Matches[1] + ')' }
    # guides of the same kind (caster / healer / physical / tank) can top up thin slots
    $sp.group = @{ caster = 'caster'; healer = 'healer'; melee = 'physical'; ranged = 'physical'; tank = 'tank' }[$sp.role]
}
# ForeverDB.net (the data behind the ForeverBiS addon): its own BiS list per spec. Data GPL-3.0, "Data from ForeverDB.net".
# Specs ForeverDB has no list for (bear, shockadin, the other prot warrior sets) get none.
$FdbSlug = @{ 'balance-druid' = 'druid/balance'; 'feral-cat-druid' = 'druid/feral'; 'restoration-druid' = 'druid/restoration'
    'beast-mastery-hunter' = 'hunter/beast-mastery'; 'marksmanship-hunter' = 'hunter/marksmanship'; 'survival-weave-hunter' = 'hunter/survival'; 'survival-melee-hunter' = 'hunter/survival'
    'arcane-mage' = 'mage/arcane'; 'fire-mage' = 'mage/fire'; 'frost-mage' = 'mage/frost'
    'holy-paladin' = 'paladin/holy'; 'protection-paladin' = 'paladin/protection'; 'retribution-paladin' = 'paladin/retribution'
    'discipline-priest' = 'priest/discipline'; 'holy-priest' = 'priest/holy'; 'shadow-priest' = 'priest/shadow'
    'assassination-rogue' = 'rogue/assassination'; 'combat-rogue' = 'rogue/combat'; 'subtlety-rogue' = 'rogue/subtlety'
    'elemental-shaman' = 'shaman/elemental'; 'enhancement-shaman' = 'shaman/enhancement'; 'restoration-shaman' = 'shaman/restoration'
    'affliction-warlock' = 'warlock/affliction'; 'demonology-warlock' = 'warlock/demonology'; 'destruction-warlock' = 'warlock/destruction'
    'arms-warrior' = 'warrior/arms'; 'fury-warrior' = 'warrior/fury'; 'protection-warrior' = 'warrior/protection' }
foreach ($sp in $Specs) { $sp.fdb = $FdbSlug[$sp.key] }
if ($Only) { $Specs = @($Specs | Where-Object { $_.key -like $Only }) }
$RelicLabel = @{ Druid = 'Idol'; Paladin = 'Libram'; Shaman = 'Totem'; Mage = 'Wand'; Priest = 'Wand'; Warlock = 'Wand'; Hunter = 'Ranged'; Rogue = 'Ranged'; Warrior = 'Ranged' }
$Factions = @('Alliance', 'Horde')

function Say($m) { if (-not $Quiet) { Write-Host $m } }
$SlotOrder = 'head','neck','shoulders','back','chest','wrist','hands','waist','legs','feet','ring','trinket','mainhand','offhand','relic'
$PerSlot = @{ ring = 2; trinket = 2 }
$ArmorSlots = 'head','neck','shoulders','back','chest','wrist','hands','waist','legs','feet','ring','trinket'
# Wowhead slot name -> our slot key
$WhSlot = @{ Head = 'head'; Neck = 'neck'; Shoulder = 'shoulders'; Back = 'back'; Chest = 'chest'; Robe = 'chest'; Wrist = 'wrist'; Hands = 'hands'
             Waist = 'waist'; Legs = 'legs'; Feet = 'feet'; Finger = 'ring'; Trinket = 'trinket'
             'Main Hand' = 'mainhand'; 'Two-Hand' = 'mainhand'; 'Off Hand' = 'offhand'; 'Held In Off-hand' = 'offhand'; Shield = 'offhand'
             Ranged = 'relic'; Thrown = 'relic'; Relic = 'relic'; Wand = 'relic' }

function Get-StatLine($s) {
    if (-not $s) { return '' }
    $map = [ordered]@{ SpellPower = '{0} SP'; Healing = '{0} healing'; ArcanePower = '{0} Arcane SP'; NaturePower = '{0} Nature SP'; FirePower = '{0} Fire SP'; FrostPower = '{0} Frost SP'
                       ShadowPower = '{0} Shadow SP'; HolyPower = '{0} Holy SP'; Intellect = '{0} Int'; Spirit = '{0} Spi'; Strength = '{0} Str'; Agility = '{0} Agi'; AttackPower = '{0} AP'
                       Stamina = '{0} Sta'; Hit = '{0}% hit'; SpellHit = '{0}% spell hit'; Crit = '{0}% crit'; SpellCrit = '{0}% spell crit'; MP5 = '{0} mp5'; Defense = '{0} def' }
    return (@($map.Keys | Where-Object { $s.Contains($_) } | ForEach-Object { $map[$_] -f $s[$_] }) -join ' / ')
}
# ranking: each guide counts once per item, at its best placement (kept in per[guide]); the points are given
# later by Set-Scores, once the items this faction / spec cannot use are gone
function Add-Rank($R, [string]$slot, $id, [double]$pos, [string]$ref, $extra) {
    if (-not $R.Contains($slot)) { $R[$slot] = [ordered]@{} }
    # the guide lists the other faction's copy: rank this faction's copy (same stats) in its place
    if ($script:CurFac -and $ref -notlike 'Other*' -and -not $script:CurFitEx.Contains("$id")) { $tw = Get-Twin $script:CurFac "$id"; if ($tw) { $extra = $(if ($extra) { $extra.Clone() } else { @{} }); $extra.swapOf = [int]$id; $id = $tw } }
    $k = "$id"
    if (-not $R[$slot].Contains($k)) { $R[$slot][$k] = [ordered]@{ id = [int]$id; score = 0.0; best = 99.0; refs = @(); variant = ''; twoHand = $false; ench = $null; per = @{} } }
    $e = $R[$slot][$k]
    $guide = if ($ref -like 'Icy*') { 'iv' } elseif ($ref -like 'Other*') { 'extra' } elseif ($ref -like 'ForeverDB*') { 'fdb' } else { 'method' }
    if (-not $e.per.ContainsKey($guide) -or $pos -lt $e.per[$guide]) { $e.per[$guide] = $pos }
    if ($pos -lt $e.best) { $e.best = $pos }
    $e.refs += $ref
    if ($extra) { foreach ($f in $extra.Keys) { if ($extra[$f] -and -not $e[$f]) { $e[$f] = $extra[$f] } } }
}
# Score one slot. Each guide ranks only the items still in the list (an excluded pick moves the rest up):
# rank = 1 + items that guide puts higher. Points = 0.7 ^ steps down (steps = higher items / items per slot,
# so the 3rd ring is one step down). Gentle steps on purpose: an item both guides like beats one that is
# BiS in one guide but 6th in the other (1 + 0.17 = 1.17 vs 2nd + 2nd = 0.7 + 0.7 = 1.4).
# "Other guides" top-ups keep their small fixed score.
# Bump RankVersion whenever the ranking rules change: the next fetch then does not report the reshuffle
# as guide changes ("NEW" labels are only for real guide updates).
$RankVersion = 5
# RankVersion 5: ForeverDB (ForeverBiS addon) is a third source for the pre-raid list; its BiS picks join the BiS row.
# RankVersion 4: faction copies (Mindfang -> Sageclaw) take the guide's place; shared AV / WSG rewards are no longer one-faction.
# Since RankVersion 3 only the guides' BiS picks are taken from the guides' order (Icy Veins' "Best in Slot Gear"
# table, Method's BiS table, first item per row). Everything else (Icy Veins' "Other Options by Slot", Method's
# alternatives, budget picks, top-ups) is ordered by stat score for the spec (statweights.ps1), because the guides
# do not order their alternatives. Trinkets and idols / librams / totems stay in guide order: they are all effects.
$GuideOrderSlots = @{ trinket = $true }
$RelicByEffect = @{ Druid = $true; Paladin = $true; Shaman = $true }
function Set-Scores($list, [int]$n) {
    foreach ($e in $list) {
        if ($e.per.ContainsKey('extra')) { continue }
        $e.score = 0.0; $e.g = [ordered]@{}
        foreach ($gk in 'iv', 'method', 'fdb') {
            if (-not $e.per.ContainsKey($gk)) { continue }
            $p = $e.per[$gk]
            $better = @($list | Where-Object { $_.per.ContainsKey($gk) -and $_.per[$gk] -lt $p }).Count
            $e.g[$gk] = 1 + $better
            $e.score += [Math]::Pow(0.7, $better / $n)
        }
    }
}
# the slot an item really goes in: weapons / ranged from the item itself, a wrong armour slot from Wowhead
function Get-ItemSlot($lib, $id, [string]$guideSlot) {
    $it = $lib.items["$id"]; if (-not $it -or -not $it.slot) { return @($guideSlot, ($guideSlot -eq 'twohand')) }
    $ws = "$($it.slot)"; if ($it.armor -eq 'Shield') { $ws = 'Shield' }; if ($it.armor -eq 'Wand') { $ws = 'Wand' }
    if ($ws -eq 'Two-Hand') { return @('mainhand', $true) }
    if ($ws -eq 'One-Hand') { return @($(if ($guideSlot -eq 'offhand') { 'offhand' } else { 'mainhand' }), $false) }
    if ($WhSlot.ContainsKey($ws)) { return @($WhSlot[$ws], $false) }
    return @($(if ($guideSlot -eq 'twohand') { 'mainhand' } else { $guideSlot }), ($guideSlot -eq 'twohand'))
}

$lib = Get-Library
$prevFile = Join-Path $DataDir 'data.js'
$prev = $null
$prevTxt = Read-Text $prevFile
if ($prevTxt) { try { $prev = ($prevTxt -replace '^\s*window\.BIS_DATA\s*=\s*', '' -replace ';\s*$', '') | ConvertFrom-Json } catch { $prev = $null } }

$script:out = [ordered]@{ fetchedAt = (Get-Date).ToString('yyyy-MM-dd HH:mm'); libraryChecked = ''; faction = 'Alliance'; factions = $Factions; rankVersion = $RankVersion; specs = [ordered]@{}; items = [ordered]@{}; sets = [ordered]@{}; instances = @(); errors = @() }
$out = $script:out

# ---- 1. download every guide page at once (on failure keep the saved copy)
Say "Checking $(@($Specs).Count) specs on Icy Veins and Method..."
$ivSlugs = @($Specs | ForEach-Object { $_.iv } | Sort-Object -Unique)
$mSlugs  = @($Specs | Where-Object { $_.method } | ForEach-Object { $_.method } | Sort-Object -Unique)
$ivFile = @{}; foreach ($s in $ivSlugs) { $ivFile[$s] = Join-Path $CacheDir "iv-$s.html" }
$mFile  = @{}; foreach ($s in $mSlugs)  { $mFile[$s]  = Join-Path $CacheDir "method-$s.html" }
Get-Pages @($ivSlugs | ForEach-Object { @{ url = "https://www.icy-veins.com/wow-forever/$_-pve-gear-best-in-slot"; file = "$($ivFile[$_]).part" } }) $UA
Get-Pages @($mSlugs  | ForEach-Object { @{ url = "https://www.method.gg/wow-forever/class-guides/$_/bis-gear-and-stats"; file = "$($mFile[$_]).part" } }) $WikiUA
$fSlugs = @($Specs | Where-Object { $_.fdb } | ForEach-Object { $_.fdb } | Sort-Object -Unique)
$fFile  = @{}; foreach ($s in $fSlugs) { $fFile[$s] = Join-Path $CacheDir ("fdb-" + ($s -replace '/', '-') + ".html") }
Get-Pages @($fSlugs | ForEach-Object { @{ url = "https://foreverdb.net/bis/$_"; file = "$($fFile[$_]).part" } }) $WikiUA
foreach ($pair in @(@($ivFile, 'Icy Veins'), @($mFile, 'Method'), @($fFile, 'ForeverDB'))) {
    foreach ($s in $pair[0].Keys) {
        $f = $pair[0][$s]; $part = "$f.part"
        if ((Test-Path $part) -and (Get-Item $part).Length -gt 20000) { Move-Item -Force $part $f }
        else {
            if (Test-Path $part) { Remove-Item -Force $part }
            $out.errors += "$($pair[1]) ($s): download failed - " + $(if (Test-Path $f) { 'using the last saved copy' } else { 'no saved copy' })
        }
    }
}

# ---- 2. read the guides
$ivHtml = @{}; foreach ($s in $ivSlugs) { $ivHtml[$s] = Read-Text $ivFile[$s] }
$mParsed = @{}; foreach ($s in $mSlugs) { $mParsed[$s] = Parse-Method (Read-Text $mFile[$s]) }
$fParsed = @{}; foreach ($s in $fSlugs) { $fParsed[$s] = @(Parse-ForeverDB (Read-Text $fFile[$s])) }
$IvG = @{}
foreach ($sp in $Specs) {
    if (-not $ivHtml[$sp.iv]) { continue }
    $IvG[$sp.key] = Parse-IcyVeins $ivHtml[$sp.iv] $sp.set $sp.skip
}

# ---- 3. verify every item not seen before (one pass for all specs)
$guideText = @{}; $methodText = @{}; $have = @{}; $req = @()
foreach ($sp in $Specs) {
    $g = $IvG[$sp.key]; if (-not $g) { continue }
    foreach ($r in @(Get-GuideRequests $g)) { $k = "$($r.id)"; if ($r.text -and -not $guideText.ContainsKey($k)) { $guideText[$k] = $r.text }; if (-not $have.ContainsKey($k)) { $have[$k] = 1; $req += $r } }
}
foreach ($s in $mSlugs) {
    foreach ($r in @(Get-MethodRequests $mParsed[$s] $have)) { $have["$($r.id)"] = 1; $req += $r }
    foreach ($e in @($mParsed[$s].main) + @($mParsed[$s].alts)) { if ($e -and $e.text -and -not $methodText.ContainsKey("$($e.id)")) { $methodText["$($e.id)"] = $e.text } }
}
foreach ($s in $fSlugs) { foreach ($e in $fParsed[$s]) { $k = "$($e.id)"; if (-not $have.ContainsKey($k)) { $have[$k] = 1; $req += @{ id = $e.id; name = $e.name; text = '' } } } }
$new = @($req | Where-Object { -not $lib.items.Contains("$($_.id)") })
$libChanged = $false
if ($new.Count) {
    Say "  $($new.Count) new item(s) - verifying (first run takes a while)..."
    $n = Update-Library $lib $new -Log { param($m) Say $m }
    if ($n -gt 0) { $libChanged = $true }
}
Apply-Overrides $lib
foreach ($s in $mSlugs) { Apply-MethodHints $lib $mParsed[$s] }
# item sets, full stats and every reputation requirement, from the Wowhead tooltip
# (once per item; a failed download is tried again next run)
function Update-Tooltips {
$needSet = @($lib.items.Keys | Where-Object { -not $lib.items[$_].Contains('setCk') -or "$($lib.items[$_].svVer)" -ne "$StatsVersion" })
if ($needSet.Count) {
    Say "  reading stats / item sets of $($needSet.Count) item(s)..."
    $u = @{}; foreach ($k in $needSet) { $u[$k] = "https://nether.wowhead.com/forever/tooltip/item/$k" }
    $pages = Get-Texts $u
    foreach ($k in $needSet) {
        if (-not $pages[$k] -or $pages[$k] -notmatch '"tooltip"') { continue }
        $st = Parse-WhSet $pages[$k]
        $lib.items[$k].setCk = 1
        if ($st) { $lib.items[$k].set = $st.id; $lib.sets["$($st.id)"] = [ordered]@{ name = $st.name; size = $st.size; pieces = $st.pieces; bonuses = $st.bonuses } }
        $sv = Parse-WhStats $pages[$k]
        if ($sv) { $lib.items[$k].sv = $sv.s; $lib.items[$k].fx = @($sv.fx); $lib.items[$k].reps = @($sv.reps); $lib.items[$k].svVer = $StatsVersion }
        $script:libChanged = $true
    }
    if ($script:libChanged) { Save-Json $LibFile $lib -Pretty }
}
}
Update-Tooltips

# ---- source per faction (cached)
$srcCache = @{}
function Get-Src([string]$fac, [string]$id) {
    $ck = "$fac|$id"
    if (-not $srcCache.ContainsKey($ck)) {
        $script:OtherFaction = if ($fac -eq 'Alliance') { 'Horde' } else { 'Alliance' }
        $s = Resolve-ItemSource $lib $id $(if ($guideText[$id]) { "$($guideText[$id]) $($methodText[$id])" } else { $methodText[$id] })
        if ($s -and -not $s.seasonal -and "$($methodText[$id])" -match '(?i)darkmoon') { $s.seasonal = 'Darkmoon Faire' }
        $srcCache[$ck] = $s
    }
    return $srcCache[$ck]
}
# a quest / rep item that only the other faction can get
function Test-OtherFaction([string]$fac, [string]$id, $methodFac) {
    $other = if ($fac -eq 'Alliance') { 'Horde' } else { 'Alliance' }
    $s = Get-Src $fac $id
    if ($s -and $s.faction -eq $other) { return "$other only ($($s.label))" }
    if ($methodFac["$id"] -eq $other) { return "$other only (Method's guide: $($methodText["$id"]))" }
    return $null
}

# ---- faction twins: a guide item only one faction can get (Arathi Basin / Warsong Gulch rewards, city quests)
# often has a copy for the other faction with its own item id and identical stats (Mindfang = Sageclaw).
# Look once near the item id for an item with the same quality, slot, item type (dagger / sword ...) and stats that the other faction can get;
# that copy is then ranked in its place for the other faction. Result kept in the library (twin / twinCk).
$methodFacAll = @{}; foreach ($s in $mSlugs) { foreach ($e in @($mParsed[$s].main) + @($mParsed[$s].alts)) { if ($e -and $e.faction) { $methodFacAll["$($e.id)"] = $e.faction } } }
$locked = @{}   # item id -> faction that cannot get it
foreach ($k in @($have.Keys)) { if (-not $lib.items.Contains($k)) { continue }; foreach ($fac in $Factions) { if (Test-OtherFaction $fac $k $methodFacAll) { $locked[$k] = $fac } } }
$todo = @($locked.Keys | Where-Object { -not $lib.items[$_].Contains('twinCk') -and $lib.items[$_].sv })
if ($todo.Count) {
    $range = @{}; foreach ($k in $todo) { for ($i = [int]$k - 200; $i -le [int]$k + 200; $i++) { if ($i -gt 0 -and "$i" -ne $k) { $range["$i"] = 1 } } }
    $u = @{}; foreach ($i in $range.Keys) { if (-not ($lib.items.Contains($i) -and $lib.items[$i].sv)) { $u[$i] = "https://nether.wowhead.com/forever/tooltip/item/$i" } }
    Say "  looking for the other faction's copy of $($todo.Count) item(s) ($($u.Count) tooltips)..."
    $pages = Get-Texts $u
    $cand = @{}
    foreach ($i in $range.Keys) {
        if ($lib.items.Contains($i) -and $lib.items[$i].sv) { $x = $lib.items[$i]; $cand[$i] = @{ name = $x.name; q = $x.q; slot = "$($x.slot)"; armor = "$($x.armor)"; sv = (Get-SvKey $x.sv); reps = @($x.reps) }; continue }
        $p = $pages[$i]; if (-not $p -or $p -notmatch '"tooltip"') { continue }
        $wi = Parse-WhItem $p; $ws = Parse-WhStats $p; if (-not $wi -or -not $ws) { continue }
        $cand[$i] = @{ name = $wi.name; q = $wi.q; slot = "$($wi.slot)"; armor = "$($wi.armor)"; sv = (Get-SvKey $ws.s); reps = @($ws.reps) }
    }
    $found = @{}
    foreach ($k in $todo) {
        $it = $lib.items[$k]; $need = $locked[$k]; $key = Get-SvKey $it.sv; $side = Get-RepSide @($it.reps)
        $hits = @($cand.Keys | Where-Object { $c = $cand[$_]; $_ -ne $k -and $c.q -eq $it.q -and $c.slot -eq "$($it.slot)" -and $c.armor -eq "$($it.armor)" -and $c.sv -eq $key -and $key -and
                                             $(if ($side) { (Get-RepSide $c.reps) -eq $need } else { (Get-RepSide $c.reps) -ne $(if ($need -eq 'Horde') { 'Alliance' } else { 'Horde' }) }) } |
                  Sort-Object { [Math]::Abs([int]$_ - [int]$k) })
        if ($hits.Count) { $found[$k] = $hits[0] } else { $lib.items[$k].twinCk = 1; $lib.items[$k].twin = 0; $libChanged = $true }
    }
    # verify the copies like any guide item, then check the other faction really can get them
    $newT = @($found.Values | Sort-Object -Unique | Where-Object { -not $lib.items.Contains($_) } | ForEach-Object { @{ id = [int]$_; name = $cand[$_].name; text = '' } })
    if ($newT.Count) { if ((Update-Library $lib $newT -Log { param($m) Say $m }) -gt 0) { $libChanged = $true }; Apply-Overrides $lib; Update-Tooltips }
    foreach ($k in $found.Keys) {
        $c = $found[$k]; $ok = $lib.items.Contains($c) -and -not (Test-OtherFaction $locked[$k] $c $methodFacAll)
        $lib.items[$k].twinCk = 1; $lib.items[$k].twin = $(if ($ok) { [int]$c } else { 0 }); $libChanged = $true
        if ($ok) { $lib.items[$c].twin = [int]$k; $lib.items[$c].twinCk = 1; Say "    $($lib.items[$k].name) ($k) -> $($lib.items[$c].name) ($c) for $($locked[$k])" }
    }
    Save-Json $LibFile $lib -Pretty
}
# the twin to rank instead of $id for faction $fac (or $null)
function Get-Twin([string]$fac, [string]$id) {
    $it = $lib.items[$id]; if (-not $it -or -not $it.twin) { return $null }
    if ($locked[$id] -ne $fac) { return $null }
    if (Test-OtherFaction $fac "$($it.twin)" $methodFacAll) { return $null }
    return [int]$it.twin
}

# ---- 4. per spec
foreach ($sp in $Specs) {
    $g = $IvG[$sp.key]; if (-not $g) { continue }
    $mg = if ($sp.method) { $mParsed[$sp.method] } else { $null }
    $SW = Get-StatWeights $sp.key
    $fitCache = @{}
    $fit = { param($id, $variant) $k = "$id"; if (-not $fitCache.ContainsKey($k)) { $it = $lib.items[$k]; $fitCache[$k] = $(if ($it) { Test-Fit $it $sp $variant } else { @{ ok = $null; why = '' } }) }; $fitCache[$k] }

    # items the spec cannot use (both factions)
    $excludedWhy = [ordered]@{}
    $ids = @{}
    foreach ($T in $g.tabs) { foreach ($e in $T.items) { $ids["$($e.item.id)"] = '' } }
    foreach ($s in $g.alts.Keys) { foreach ($a in $g.alts[$s]) { $ids["$($a.item.id)"] = $a.variant } }
    if ($mg) { foreach ($e in @($mg.main) + @($mg.alts)) { if ($e) { $ids["$($e.id)"] = $e.variant } } }
    $fg = if ($sp.fdb) { $fParsed[$sp.fdb] } else { $null }
    foreach ($e in @($fg)) { if ($e -and -not $ids.ContainsKey("$($e.id)")) { $ids["$($e.id)"] = '' } }
    foreach ($k in $ids.Keys) {
        $it = $lib.items[$k]; if (-not $it) { continue }
        if ($it.random) { $excludedWhy[$k] = 'Random enchantment ("of ..." suffix) - you would have to farm for one specific suffix'; continue }
        $f = & $fit $k $ids[$k]
        if ($f.ok -eq $false) { $excludedWhy[$k] = "Not $($sp.title) gear: $($f.why)" }
    }
    $methodFac = @{}; if ($mg) { foreach ($e in @($mg.main) + @($mg.alts)) { if ($e -and $e.faction) { $methodFac["$($e.id)"] = $e.faction } } }

    # other guides of the same kind -> extra candidates for thin armour / jewellery slots
    $extraCand = @{}
    foreach ($xs in $Specs) {
        if ($xs.key -eq $sp.key -or $xs.group -ne $sp.group -or $xs.iv -eq $sp.iv -or -not $IvG[$xs.key]) { continue }
        $xg = $IvG[$xs.key]; $who = $xs.title
        $add = { param($slot, $link, $w)
            if ($ArmorSlots -notcontains $slot -or $link.kind -ne 'item') { return }
            $k = "$($link.id)"
            if (-not $extraCand.ContainsKey($k)) { $extraCand[$k] = @{ id = $link.id; slot = $slot; per = @{}; who = @() } }
            $c = $extraCand[$k]
            if (-not $c.per.ContainsKey($xs.cls) -or $w -gt $c.per[$xs.cls]) { $c.per[$xs.cls] = $w }     # one opinion per class
            if ($c.who -notcontains $who) { $c.who += $who } }
        foreach ($T in $xg.tabs) { if ($T.name -match '(?i)raid' -and $T.name -notmatch '(?i)pre') { continue }
            $w = if ($T.name -match '(?i)affordable|budget') { 0.6 } else { 1.0 }
            foreach ($e in $T.items) { & $add $e.slot $e.item $w } }
        foreach ($s in $xg.alts.Keys) { foreach ($a in $xg.alts[$s]) { & $add $s $a.item 0.3 } }
    }
    foreach ($k in @($extraCand.Keys)) {
        $it = $lib.items[$k]
        $ok = $it -and -not $it.random -and -not $ids.ContainsKey($k) -and ($WhSlot["$($it.slot)"] -eq $extraCand[$k].slot) -and ((& $fit $k '').ok -eq $true)
        if (-not $ok) { $extraCand.Remove($k) }
    }

    # tiers from Icy Veins tabs; "Affordable"-style tabs belong to the tier before them
    $tiers = @()
    foreach ($T in $g.tabs) {
        foreach ($e in $T.items) { if ($e.enchant) { $out.items["$($e.enchant.id)"] = [ordered]@{ name = $e.enchant.name; q = $e.enchant.q; icon = $e.enchant.icon; enchant = $true } } }
        if ($T.name -match '(?i)affordable|budget|obtainable|accessible' -and $tiers.Count) { $tiers[-1].afford = $T.items; continue }
        $tiers += [ordered]@{ name = $T.name; desc = $T.desc; items = $T.items; afford = @() }
    }

    $facOut = [ordered]@{}
    $pspec = $null; if ($prev -and $prev.specs) { $pspec = $prev.specs.($sp.key) }
    foreach ($fac in $Factions) {
        $script:CurFac = $fac; $script:CurFitEx = $excludedWhy
        $exWhy = [ordered]@{}; foreach ($k in $excludedWhy.Keys) { $exWhy[$k] = $excludedWhy[$k] }
        foreach ($k in $ids.Keys) { if (-not $exWhy.Contains($k) -and $lib.items.Contains($k)) { $why = Test-OtherFaction $fac $k $methodFac
            if ($why) { $tw = Get-Twin $fac $k; $exWhy[$k] = $(if ($tw) { "$why - the $fac copy $($lib.items["$tw"].name) (same stats) is ranked in its place" } else { $why }) } } }
        $extraOk = @($extraCand.Values | Where-Object { -not (Test-OtherFaction $fac "$($_.id)" @{}) -and (Get-Src $fac "$($_.id)").type -ne 'other' })
        $outTiers = @(); $first = $true
        foreach ($t in $tiers) {
            $R = [ordered]@{}
            $slotOf = { param($id, $gs) Get-ItemSlot $lib $id $gs }
            if (@($t.items).Count) {
                foreach ($e in $t.items) { $s2 = & $slotOf $e.item.id $e.slot; Add-Rank $R $s2[0] $e.item.id 0 'Icy Veins BiS' @{ ench = $(if ($e.enchant) { $e.enchant.id } else { $null }); twoHand = [bool]$s2[1] } }
                foreach ($e in $t.afford) { $s2 = & $slotOf $e.item.id $e.slot; Add-Rank $R $s2[0] $e.item.id 1 'Icy Veins affordable pick' @{ ench = $(if ($e.enchant) { $e.enchant.id } else { $null }); twoHand = [bool]$s2[1] } }
                if ($first) {
                    # "Other options" and Method's lists are pre-raid lists: they go with the first tier
                    foreach ($s in $g.alts.Keys) { $i = 0; foreach ($a in $g.alts[$s]) { $i++; $s2 = & $slotOf $a.item.id $s; Add-Rank $R $s2[0] $a.item.id $i 'Icy Veins other options' @{ variant = $a.variant; twoHand = [bool]($a.twoHand -or $s2[1]) } } }
                    if ($mg) {
                        foreach ($e in $mg.main) { $s2 = & $slotOf $e.id $e.slot; Add-Rank $R $s2[0] $e.id $e.rank $(if ($e.rank -eq 0) { 'Method BiS' } else { "Method BiS (option $($e.rank + 1))" }) @{ variant = $e.variant; twoHand = [bool]($e.twoHand -or $s2[1]) } }
                        foreach ($e in $mg.alts) { $s2 = & $slotOf $e.id $e.slot; Add-Rank $R $s2[0] $e.id $e.rank 'Method alternatives' @{ variant = $e.variant; twoHand = [bool]($e.twoHand -or $s2[1]) } }
                    }
                    # ForeverDB: per row the best item and the next two. It also lists raid items: those are left out
                    # (raids are not part of the pre-raid list), so its BiS is the first item of the row still usable.
                    if ($fg) {
                        foreach ($grp in @($fg | Group-Object { "$($_.slot)|$($_.row)" })) {
                            $isBis = $true
                            foreach ($e in @($grp.Group | Sort-Object { $_.rank })) {
                                $k = "$($e.id)"; $it = $lib.items[$k]
                                if (-not $it -or -not $it.slot -or -not @($it.sources).Count) { continue }   # no known source = not in the game yet (Naxxramas, AQ)
                                $s = Get-Src $fac $k
                                $raid = $s -and ($s.type -eq 'raid' -or ($s.instance -and $RaidZones -contains $s.instance) -or @($s.also | Where-Object { $_.kind -eq 'component' -and $RaidZones -contains $_.instance }).Count)
                                if ($raid) { continue }
                                $ok = -not $exWhy.Contains($k) -or (-not $excludedWhy.Contains($k) -and (Get-Twin $fac $k))
                                $s2 = & $slotOf $e.id $e.slot
                                Add-Rank $R $s2[0] $e.id $e.rank $(if ($isBis -and $ok) { 'ForeverDB BiS' } else { 'ForeverDB alternatives' }) @{ twoHand = [bool]($e.twoHand -or $s2[1]) }
                                if ($ok) { $isBis = $false }
                            }
                        }
                    }
                    # top up thin slots from the other guides of the same kind (always ranked below this spec's own picks)
                    foreach ($sl in $ArmorSlots) {
                        $n = if ($PerSlot.ContainsKey($sl)) { $PerSlot[$sl] } else { 1 }
                        $want = 2 * $n + 3        # BiS + 2nd best + at least 3 alternatives
                        $have2 = @(if ($R.Contains($sl)) { $R[$sl].Values | Where-Object { -not $exWhy.Contains("$($_.id)") -and $lib.items.Contains("$($_.id)") } }).Count
                        if ($have2 -ge $want) { continue }
                        $pool = @($extraOk | Where-Object { $_.slot -eq $sl -and -not ($R.Contains($sl) -and $R[$sl].Contains("$($_.id)")) } |
                                  ForEach-Object { $p = 0.0; foreach ($v in $_.per.Values) { $p += $v }; $_.pts = $p; $_ } | Sort-Object @{ e = { $_.pts }; Descending = $true })
                        foreach ($c in ($pool | Select-Object -First ($want - $have2))) {
                            $sc = [Math]::Min(0.24, 0.04 + 0.05 * $c.pts)
                            Add-Rank $R $sl $c.id 0 ("Other guides: " + ($c.who -join ', ')) $null
                            $R[$sl]["$($c.id)"].score = $sc; $R[$sl]["$($c.id)"].per = @{ extra = $sc }; $R[$sl]["$($c.id)"].best = 50
                        }
                    }
                }
                $first = $false
            }
            $ranked = [ordered]@{}; $bis = @(); $obt = @()
            $usable = { param($sl) @(if ($R.Contains($sl)) { $R[$sl].Values | Where-Object { -not $exWhy.Contains("$($_.id)") -and $lib.items.Contains("$($_.id)") -and $lib.items["$($_.id)"].slot } }) }   # no gear slot = an enchant / armor kit a guide listed as a row
            # a one-hander is compared with two-handers together with the best off-hand in the list
            $ohBest = 0.0; foreach ($e in (& $usable 'offhand')) { $v = Get-StatScore $lib.items["$($e.id)"].sv $SW 'offhand'; if ($v -gt $ohBest) { $ohBest = $v } }
            foreach ($sl in $SlotOrder) {
                if (-not $R.Contains($sl)) { continue }
                $n = if ($PerSlot.ContainsKey($sl)) { $PerSlot[$sl] } else { 1 }
                $list = & $usable $sl
                Set-Scores $list $n
                $byGuide = $GuideOrderSlots[$sl] -or ($sl -eq 'relic' -and $RelicByEffect[$sp.cls]) -or -not $SW
                foreach ($e in $list) {
                    $it = $lib.items["$($e.id)"]
                    $e.st = Get-StatScore $it.sv $SW $sl
                    $e.oh = ($sl -eq 'mainhand' -and -not $e.twoHand -and "$($it.slot)" -ne 'Two-Hand' -and $ohBest -gt 0)
                    $e.key = $e.st + $(if ($e.oh) { $ohBest } else { 0 })
                    $e.gb = @(@(if ($e.refs -contains 'Icy Veins BiS') { 'iv' }) + @(if ($e.refs -contains 'Method BiS') { 'method' }) + @(if ($e.refs -contains 'ForeverDB BiS') { 'fdb' }))
                }
                # stat place among all items of the slot (1 = best stats)
                $i = 0; foreach ($e in @($list | Sort-Object @{ e = { $_.key }; Descending = $true })) { $i++; $e.sr = $i }
                $top = @($list | Where-Object { $_.gb.Count } | Sort-Object @{ e = { $_.gb.Count }; Descending = $true }, @{ e = { $_.key }; Descending = $true })
                $rest = @($list | Where-Object { -not $_.gb.Count })
                $rest = if ($byGuide) { @($rest | Sort-Object @{ e = { $_.score }; Descending = $true }, @{ e = { $_.best } }) }
                        else { @($rest | Sort-Object @{ e = { $_.key }; Descending = $true }, @{ e = { $_.score }; Descending = $true }) }
                $list = @($top) + @($rest)
                $list = @($list | ForEach-Object { $x = [ordered]@{}; foreach ($kk in $_.Keys) { if ($kk -notin 'best', 'per', 'key', 'gb') { $x[$kk] = $_[$kk] } }
                                                   $x.score = [Math]::Round($x.score, 3); $x.st = [Math]::Round($_.key); if ($x.oh) { $x.oh = [Math]::Round($ohBest) } else { $x.Remove('oh') }
                                                   $x.gl = [ordered]@{}; if ($_.g) { foreach ($gk in @($_.g.Keys)) { $x.gl[$gk] = $(if ($_.gb -contains $gk) { 'bis' } else { 'alt' }) } }
                                                   if ($byGuide) { $x.byGuide = 1 }
                                                   $f = & $fit $x.id $x.variant; if ($f.why) { $x.fit = $f.why }; $x })
                $ranked[$sl] = $list
                # default picks (no filters): seasonal items never take a BiS / 2nd-best spot
                $ok = @($list | Where-Object { -not (Get-Src $fac "$($_.id)").seasonal })
                $bis += @($ok | Select-Object -First $n | ForEach-Object { [ordered]@{ slot = $sl; id = $_.id; ench = $_.ench } })
                $obt += @($ok | Select-Object -Skip $n -First $n | ForEach-Object { [ordered]@{ slot = $sl; id = $_.id; ench = $_.ench } })
            }
            $outTiers += [ordered]@{ name = $t.name; desc = $t.desc; bis = $bis; obt = $obt; ranked = $ranked }
        }
        $excluded = @($exWhy.Keys | ForEach-Object { [ordered]@{ id = [int]$_; reason = $exWhy[$_] } })

        # change detection against the previous fetch (same data format only)
        $changes = @(); $changeDate = $null
        $pf = $null; if ($pspec -and $pspec.fac) { $pf = $pspec.fac.$fac }
        $comparable = $pf -and $pf.tiers -and @($pf.tiers | Where-Object { $_.ranked }).Count
        $sameRules = $prev -and ("$($prev.rankVersion)" -eq "$RankVersion")
        if ($comparable -and $sameRules) {
            foreach ($t in $outTiers) {
                $pt = @($pf.tiers | Where-Object { $_.name -eq $t.name }) | Select-Object -First 1
                foreach ($role in 'bis', 'obt') {
                    foreach ($sl in $SlotOrder) {
                        $now = @($t[$role] | Where-Object { $_.slot -eq $sl } | ForEach-Object { $_.id } | Sort-Object)
                        $was = @(if ($pt) { $pt.$role | Where-Object { $_.slot -eq $sl } | ForEach-Object { $_.id } | Sort-Object })
                        if (($now -join ',') -ne ($was -join ',')) {
                            $changes += [ordered]@{ list = "$($t.name) $(if ($role -eq 'bis') { 'BiS' } else { '2nd best' })"; slot = $sl
                                                    added = @($now | Where-Object { $was -notcontains $_ }); removed = @($was | Where-Object { $now -notcontains $_ }) }
                        }
                    }
                }
                foreach ($sl in $SlotOrder) {
                    $now = @(@(if ($t.ranked.Contains($sl)) { $t.ranked[$sl] | ForEach-Object { $_.id } }) | Sort-Object)
                    $was = @(@(if ($pt -and $pt.ranked -and $pt.ranked.$sl) { $pt.ranked.$sl | ForEach-Object { $_.id } }) | Sort-Object)
                    $add = @($now | Where-Object { $was -notcontains $_ }); $rem = @($was | Where-Object { $now -notcontains $_ })
                    if ($add.Count -or $rem.Count) { $changes += [ordered]@{ list = "$($t.name) alternatives"; slot = $sl; added = $add; removed = $rem } }
                }
            }
            if ($changes.Count) { $changeDate = $out.fetchedAt } else { $changes = @($pf.changes); $changeDate = $pf.changeDate }
        }
        $facOut[$fac] = [ordered]@{ tiers = $outTiers; excluded = $excluded; changes = $changes; changeDate = $changeDate; firstFetch = (-not $comparable) }
    }

    $ivUrl = "https://www.icy-veins.com/wow-forever/$($sp.iv)-pve-gear-best-in-slot"
    $sources = @([ordered]@{ name = 'Icy Veins'; url = $ivUrl; updated = $g.updated })
    if ($mg) { $sources += [ordered]@{ name = 'Method'; url = "https://www.method.gg/wow-forever/class-guides/$($sp.method)/bis-gear-and-stats"; updated = $mg.updated } }
    if ($fg) { $sources += [ordered]@{ name = 'ForeverDB'; url = "https://foreverdb.net/bis/$($sp.fdb)"; updated = '' } }
    $out.specs[$sp.key] = [ordered]@{
        title = $sp.title; cls = $sp.cls; spec = $sp.spec; role = $sp.role; relic = $RelicLabel[$sp.cls]
        source = [ordered]@{ name = 'Icy Veins'; url = $ivUrl; updated = $g.updated; changelog = $g.changelog }
        sources = $sources; fac = $facOut; statPri = $(if ($SW) { $SW.pri } else { '' })
    }
    $a = $facOut['Alliance']; $t0 = @($a.tiers | Where-Object { @($_.bis).Count }) | Select-Object -First 1
    Say ("  {0,-34} {1} BiS, {2} 2nd best, {3} ranked, {4} left out{5}" -f $sp.title, @($t0.bis).Count, @($t0.obt).Count, $(if ($t0) { ($t0.ranked.Values | ForEach-Object { @($_).Count } | Measure-Object -Sum).Sum } else { 0 }), @($a.excluded).Count,
        $(if (-not $a.firstFetch -and $a.changeDate -eq $out.fetchedAt) { "  ** $(@($a.changes).Count) change(s) **" } else { '' }))
}

# ---- 5. item table for the viewer (verified facts only); src = Alliance view, srcH only where Horde differs
$ids = @{}
foreach ($k in $out.specs.Keys) { foreach ($fac in $Factions) {
    $fo = $out.specs[$k].fac[$fac]
    foreach ($t in $fo.tiers) { foreach ($sl in $t.ranked.Keys) { foreach ($e in $t.ranked[$sl]) { $ids["$($e.id)"] = 1 } } }
    foreach ($x in $fo.excluded) { $ids["$($x.id)"] = 1 }
    foreach ($c in $fo.changes) { foreach ($r in @($c.removed) + @($c.added)) { if ($r) { $ids["$r"] = 1 } } }
} }
$used = @{}
foreach ($id in @($ids.Keys)) {
    $it = $lib.items[$id]
    if (-not $it) { if ($prev -and $prev.items -and $prev.items.$id) { $out.items[$id] = $prev.items.$id }; continue }
    $s = Get-Src 'Alliance' $id; $sh = Get-Src 'Horde' $id
    $notes = @(@($it.checks) | Where-Object { $_ } | ForEach-Object { $_.t })
    $o = [ordered]@{ name = $it.name; q = $it.q; icon = $it.icon; bind = $it.bind; stats = (Get-StatLine $it.stats); status = $it.status; notes = $notes; src = $s
                     rep = ''; repStanding = '' }
    # the reputation to earn, per faction (AV / WSG rewards take either side's reputation)
    $repA = if ($s -and $s.type -eq 'rep') { $s.label } elseif ($it.req) { $it.req -replace '^The ', '' } else { '' }
    $repHo = if ($sh -and $sh.type -eq 'rep') { $sh.label } else { $repA }
    if ($repA) { $o.rep = ($repA -split ' - ')[0]; $o.repStanding = ($repA -split ' - ')[1] }
    if ($repHo -ne $repA) { $o.repH = ($repHo -split ' - ')[0]; $o.repStandingH = ($repHo -split ' - ')[1] }
    if (($sh | ConvertTo-Json -Depth 8 -Compress) -ne ($s | ConvertTo-Json -Depth 8 -Compress)) { $o.srcH = $sh }
    if (@($it.fx).Count) { $o.fx = @($it.fx) }
    if ($it.set -and $lib.sets.Contains("$($it.set)")) { $o.set = $it.set; $out.sets["$($it.set)"] = $lib.sets["$($it.set)"] }
    $out.items[$id] = $o
    foreach ($x in @($s, $sh)) { if ($x.instance) { $used[$x.instance] = $x.type }; foreach ($a in @($x.also)) { if ($a.instance) { $used[$a.instance] = 'dungeon' } } }
}
$out.instances = @($used.Keys | Sort-Object | ForEach-Object {
    [ordered]@{ name = $_; short = (Get-Short $_); type = $(if ($RaidZones -contains $_) { 'raid' } else { 'dungeon' }) } })
$out.libraryChecked = $lib.updated

if ($out.specs.Count -eq 0) {
    Say 'Nothing could be fetched and there is no saved copy yet. Check your internet connection.'
    if ($prevTxt) { exit 0 } else { exit 1 }
}
if ($libChanged) { Save-Json $LibFile $lib -Pretty }
foreach ($e in $out.errors) { Say "  ! $e" }
Write-Text $prevFile ('window.BIS_DATA = ' + ($out | ConvertTo-Json -Depth 14 -Compress) + ';')
Say 'Saved.'
