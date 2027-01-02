# Runs every time the app starts:
#  1. downloads the guides (Icy Veins + Method) for every class / spec and reads their lists,
#  2. verifies any item it has not seen before (Wowhead + Icy Veins DB + Warcraft Wiki) into data\library.json,
#  3. per spec and faction: the lists are Forever Leveling BiS's ranking (flb-rank.ps1); the guides' BiS picks
#     only flag slots where they disagree,
#  4. compares with the previous fetch and writes data\data.js for the viewer.
# Keep this file ASCII-only (PowerShell 5.1).
param([switch]$Quiet, [string]$Only = '')
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'lib.ps1')
. (Join-Path $PSScriptRoot 'statweights.ps1')
. (Join-Path $PSScriptRoot 'flb-rank.ps1')
. (Join-Path $PSScriptRoot 'wowhead-guard.ps1')
$flbEnchUsed = @{}
# a list of @(Enchants.lua id, points) as @(site key, points); every enchant in it gets its name and icon
function Convert-EnchList($l) { @(@($l) | Where-Object { $_ } | ForEach-Object { $flbEnchUsed["$($_[0])"] = 1; ,@((Get-FlbEnchKey $_[0]), $_[1]) }) }
function Get-FlbEnchKey($id) { $en = $FlbE.enchants."$id"; if ($en -and $en.item) { return "$($en.item)" }; return "s$id" }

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
if ($Only) { $Specs = @($Specs | Where-Object { $_.key -like $Only }) }
$RelicLabel = @{ Druid = 'Idol'; Paladin = 'Libram'; Shaman = 'Totem'; Mage = 'Wand'; Priest = 'Wand'; Warlock = 'Wand'; Hunter = 'Ranged'; Rogue = 'Ranged'; Warrior = 'Ranged' }
$Factions = @('Alliance', 'Horde')

function Say($m) { if (-not $Quiet) { Write-Host $m } }
$SlotOrder = 'head','neck','shoulders','back','chest','wrist','hands','waist','legs','feet','ring','trinket','twohand','mainhand','offhand','relic'
$PerSlot = @{ ring = 2; trinket = 2 }
# Wowhead slot name -> our slot key
$WhSlot = @{ Head = 'head'; Neck = 'neck'; Shoulder = 'shoulders'; Back = 'back'; Chest = 'chest'; Robe = 'chest'; Wrist = 'wrist'; Hands = 'hands'
             Waist = 'waist'; Legs = 'legs'; Feet = 'feet'; Finger = 'ring'; Trinket = 'trinket'
             'Main Hand' = 'mainhand'; 'Two-Hand' = 'twohand'; 'Off Hand' = 'offhand'; 'Held In Off-hand' = 'offhand'; Shield = 'offhand'
             Ranged = 'relic'; Thrown = 'relic'; Relic = 'relic'; Wand = 'relic' }

function Get-StatLine($s) {
    if (-not $s) { return '' }
    $map = [ordered]@{ SpellPower = '{0} SP'; Healing = '{0} healing'; ArcanePower = '{0} Arcane SP'; NaturePower = '{0} Nature SP'; FirePower = '{0} Fire SP'; FrostPower = '{0} Frost SP'
                       ShadowPower = '{0} Shadow SP'; HolyPower = '{0} Holy SP'; Intellect = '{0} Int'; Spirit = '{0} Spi'; Strength = '{0} Str'; Agility = '{0} Agi'; AttackPower = '{0} AP'
                       Stamina = '{0} Sta'; Hit = '{0}% hit'; SpellHit = '{0}% spell hit'; Crit = '{0}% crit'; SpellCrit = '{0}% spell crit'; MP5 = '{0} mp5'; Defense = '{0} def'; Pierce = '{0} spell pen' }
    return (@($map.Keys | Where-Object { $s.Contains($_) } | ForEach-Object { $map[$_] -f $s[$_] }) -join ' / ')
}
# collects guide items per slot (used for specs Forever Leveling BiS has no model for); refs = where the guides list it
function Add-Rank($R, [string]$slot, $id, [double]$pos, [string]$ref, $extra) {
    if (-not $R.Contains($slot)) { $R[$slot] = [ordered]@{} }
    # the guide lists the other faction's copy: rank this faction's copy (same stats) in its place
    if ($script:CurFac -and -not $script:CurFitEx.Contains("$id")) { $tw = Get-Twin $script:CurFac "$id"; if ($tw) { $extra = $(if ($extra) { $extra.Clone() } else { @{} }); $extra.swapOf = [int]$id; $id = $tw } }
    $k = "$id"
    if (-not $R[$slot].Contains($k)) { $R[$slot][$k] = [ordered]@{ id = [int]$id; refs = @(); variant = ''; twoHand = $false } }
    $e = $R[$slot][$k]
    $e.refs += $ref
    if ($extra) { foreach ($f in $extra.Keys) { if ($extra[$f] -and -not $e[$f]) { $e[$f] = $extra[$f] } } }
}
# Bump RankVersion whenever the ranking rules change: the next fetch then does not report the reshuffle
# as guide changes ("NEW" labels are only for real guide updates).
$RankVersion = 17
# (2026-12-11, same rules: Pre-Raid leaves out the raid loot Forever Leveling BiS v1.16 added, which gets a Phase I list of its own)
# RankVersion 17: back to battleground reputation rewards in the default lists (user 2026-12-04: "default with reputation
#   rewards on, but with PvP Rank Items off") = the addon with its PvP source on and Honor off; the "PvP Rank Items" switch adds honor gear.
# RankVersion 16: the default lists are the in-game addon's with its default filters (user 2026-12-04): its PvP source is off,
#   so battleground reputation rewards are left out like honor gear; the "PvP Items" switch turns the whole PvP source on.
# RankVersion 15: battleground reputation rewards can be Best in slot like any other item (user's rule, final); only PvP rank items wait for their switch.
# RankVersion 14: a "PvP Rank Items" switch (user's wish 2026-12-04) adds honor gear with a Best in slot plan of its own;
#   battleground reputation rewards are an ordinary source with no chip of their own.
# RankVersion 13: random-suffix items are left out again (user's wish 2026-12-04: they took over the lists); no filter chip.
# RankVersion 12: random-suffix items count with their best suffix, like the addon (user's wish 2026-12-04; a "Random suffix"
#   filter chip hides them and shows the addon's set without them).
# RankVersion 11: checked against the addon's own code (run outside the game) for every spec, setup and faction: weapon
#   scores keep their decimals, the same one-hander can go in both hands, equal scores in the addon's order;
#   battleground reputation rewards are listed by points but never BiS.
# RankVersion 10: the addon's whole-set plan (WholeSet.lua: set bonuses and hit cap over the whole set, no per-piece share) picks BiS;
#   battleground reputation rewards are ranked by points but never picked as BiS (the plan leaves them out, like the addon);
#   points with one decimal like the addon; weapons as a Two-Hand row and a Main Hand + Off Hand row, each setup's total shown.
# RankVersion 9: battleground reputation rewards (AB / WSG / AV) are ranked again (the addon counts them as PvP); honor gear stays out.
# RankVersion 8: the lists are Forever Leveling BiS's own ranking (its score over all items in its data, PvP sources off,
#   like the addon); BiS / 2nd best / 4 alternatives per slot. Icy Veins and Method only flag "Guides disagree".
# RankVersion 7: hit counts only up to the hit cap (Forever Leveling BiS caps, talent hit + the guides' BiS gear in the other slots).
# RankVersion 6: stat scores use Forever Leveling BiS's simulated level 60 weights and count set bonuses (ForeverDB, tried in 5, is gone).
# RankVersion 4: faction copies (Mindfang -> Sageclaw) take the guide's place; shared AV / WSG rewards are no longer one-faction.
# the slot an item really goes in: weapons / ranged from the item itself, a wrong armour slot from Wowhead
function Get-ItemSlot($lib, $id, [string]$guideSlot) {
    $it = $lib.items["$id"]; if (-not $it -or -not $it.slot) { return @($guideSlot, ($guideSlot -eq 'twohand')) }
    $ws = "$($it.slot)"; if ($it.armor -eq 'Shield') { $ws = 'Shield' }; if ($it.armor -eq 'Wand') { $ws = 'Wand' }
    if ($ws -eq 'Two-Hand') { return @('twohand', $true) }
    if ($ws -eq 'One-Hand') { return @($(if ($guideSlot -eq 'offhand') { 'offhand' } else { 'mainhand' }), $false) }
    if ($WhSlot.ContainsKey($ws)) { return @($WhSlot[$ws], $false) }
    return @($guideSlot, ($guideSlot -eq 'twohand'))
}

# Wowhead stat guard: items Wowhead changed after Forever Leveling BiS's data rank with Wowhead's stats (wowhead-guard.ps1)
[void](Update-WhStats -Log { param($m) Say $m }); [void](Apply-WhOverrides -Log { param($m) Say $m })
$lib = Get-Library; $hoverNew = Update-HoverDrops $lib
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
foreach ($pair in @(@($ivFile, 'Icy Veins'), @($mFile, 'Method'))) {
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
$IvG = @{}
foreach ($sp in $Specs) {
    if (-not $ivHtml[$sp.iv]) { continue }
    $IvG[$sp.key] = Parse-IcyVeins $ivHtml[$sp.iv] $sp.set $sp.skip
}

# ---- 2b. the lists themselves: Forever Leveling BiS's score over every item in its data (flb-rank.ps1),
# per spec and faction. Its items are verified below like guide items (sources, icons).
$FlbRes = @{}
# BiS + 2nd best + 10 more: 4 alternatives stay visible even when filters hide some items; lower items are not looked up.
# A few specs at the same time, each thread with data of its own (Wowhead's stats put in as above): all cores on GitHub,
# up to 8 on a PC in use
$rankPool = [RunspaceFactory]::CreateRunspacePool(1, $(if ($env:CI) { [Environment]::ProcessorCount } else { [Math]::Max(1, [Math]::Min(8, [int]([Environment]::ProcessorCount / 2))) }))
$rankPool.Open()
$rankJob = {
    param($rankDir, $rankKey, $rankFacs)
    $ErrorActionPreference = 'Stop'
    foreach ($f in 'lib.ps1', 'statweights.ps1', 'flb-rank.ps1', 'wowhead-guard.ps1') { . (Join-Path $rankDir $f) }
    [void](Apply-WhOverrides -Log { })
    foreach ($fac in $rankFacs) { $r = Get-FlbRanking $rankKey $fac 10; if ($r) { @{ k = "$rankKey|$fac"; r = $r } } }
}
$rankRuns = @(foreach ($sp in $Specs) { if (-not $IvG[$sp.key]) { continue }
    $ps = [PowerShell]::Create(); $ps.RunspacePool = $rankPool
    [void]$ps.AddScript($rankJob.ToString()).AddArgument($PSScriptRoot).AddArgument($sp.key).AddArgument($Factions)
    @{ key = $sp.key; ps = $ps; h = $ps.BeginInvoke() } })
foreach ($j in $rankRuns) {
    foreach ($o in @($j.ps.EndInvoke($j.h))) { $FlbRes[$o.k] = $o.r }          # (an error in a thread is thrown here)
    if ($j.ps.Streams.Error.Count) { throw "ranking $($j.key): $($j.ps.Streams.Error[0])" }
    $j.ps.Dispose()
}
$rankPool.Close()
Say "  Forever Leveling BiS lists: $($FlbRes.Count) spec/faction views"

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
$flbHave = @{}
foreach ($r in @($FlbRes.Values) + @($FlbRes.Values | ForEach-Object { $_.pvp; $_.raid; if ($_.raid) { $_.raid.pvp } } | Where-Object { $_ })) { foreach ($sl in $r.slots.Keys) { foreach ($e in $r.slots[$sl]) { $k = "$($e.id)"
    if (-not $have.ContainsKey($k) -and -not $flbHave.ContainsKey($k)) { $flbHave[$k] = 1; $req += @{ id = [int]$e.id; name = $e.name; boss = ''; place = ''; text = ''; variant = '' } } } } }
# an id the game gave to another item since it was looked up (279498 was Footpads of Final Judgment, now Locket of Forbidden
# Love: 2026-12-26), or one Wowhead had nothing on yet: look it up again. The old entry comes back if Wowhead does not answer
$plain = { param($t) "$t".ToLower() -replace '[^a-z0-9]', '' }; $again = @{}
if ($FlbI) { foreach ($r in $req) { $k = "$($r.id)"; $li = $lib.items[$k]; $fi = $FlbI.items.$k; if (-not $li -or -not $fi -or $again.ContainsKey($k)) { continue }
    if (-not $li.icon -or (& $plain $li.name) -ne (& $plain $fi.name)) { $again[$k] = $li; $lib.items.Remove($k) } } }
if ($again.Count) { Say "  $($again.Count) item(s) looked up again: $(@($again.Values | ForEach-Object { $_.name }) -join ', ')" }
$new = @($req | Where-Object { -not $lib.items.Contains("$($_.id)") })
$libChanged = $false
if ($new.Count) {
    Say "  $($new.Count) new item(s) - verifying (first run takes a while)..."
    $n = Update-Library $lib $new -Log { param($m) Say $m }
    if ($n -gt 0) { $libChanged = $true }
    foreach ($k in $again.Keys) { if (-not $lib.items.Contains($k) -or -not $lib.items[$k].icon) { $lib.items[$k] = $again[$k] } }
}
Apply-Overrides $lib
# items only Forever Leveling BiS gives a boss for (Forever's own raid bosses)
if ((Add-FlbDropSources $lib) -gt 0) { $libChanged = $true }
# bosses Wowhead names without an NPC id: their raid / dungeon from Wowhead Forever's search and NPC tooltip
if ((Update-IdlessDropNpcs $lib -Log { param($m) Say $m }) -gt 0) { $libChanged = $true }
# bosses whose place Wowhead did not know at the first check: ask again
if ((Update-PlacelessNpcs $lib -Log { param($m) Say $m }) -gt 0) { $libChanged = $true }
if ((Update-StaleStats $lib $FlbI -Log { param($m) Say $m }) -gt 0) { $libChanged = $true }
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
    if ($newT.Count) { if ((Update-Library $lib $newT -Log { param($m) Say $m }) -gt 0) { $libChanged = $true }; Apply-Overrides $lib; [void](Add-FlbDropSources $lib); [void](Update-IdlessDropNpcs $lib -Log { param($m) Say $m }); Update-Tooltips }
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

    # guide items this spec cannot use (both factions). With Forever Leveling BiS lists the guides only name
    # their BiS picks (for the "Guides disagree" flag); the specs it has no model for (Prot Warrior
    # Threat / Survivability) still rank guide items, without random-suffix ones (no suffix model there).
    $useFlb = $FlbRes.ContainsKey("$($sp.key)|Alliance")
    $excludedWhy = [ordered]@{}
    $ids = @{}
    foreach ($T in $g.tabs) { foreach ($e in $T.items) { $ids["$($e.item.id)"] = '' } }
    foreach ($s in $g.alts.Keys) { foreach ($a in $g.alts[$s]) { $ids["$($a.item.id)"] = $a.variant } }
    if ($mg) { foreach ($e in @($mg.main) + @($mg.alts)) { if ($e) { $ids["$($e.id)"] = $e.variant } } }
    foreach ($k in $ids.Keys) {
        $it = $lib.items[$k]; if (-not $it) { continue }
        if ($it.random) { $excludedWhy[$k] = 'Random enchantment ("of ..." suffix) - you would have to farm for one specific suffix'; continue }
        if ($useFlb) { continue }
        $f = & $fit $k $ids[$k]
        if ($f.ok -eq $false) { $excludedWhy[$k] = "Not $($sp.title) gear: $($f.why)" }
    }
    $methodFac = @{}; if ($mg) { foreach ($e in @($mg.main) + @($mg.alts)) { if ($e -and $e.faction) { $methodFac["$($e.id)"] = $e.faction } } }

    # tiers from Icy Veins tabs; "Affordable"-style tabs belong to the tier before them
    $tiers = @()
    foreach ($T in $g.tabs) {
        foreach ($e in $T.items) { if ($e.enchant) { $out.items["$($e.enchant.id)"] = [ordered]@{ name = $e.enchant.name; q = $e.enchant.q; icon = $e.enchant.icon; enchant = $true } } }
        if ($T.name -match '(?i)affordable|budget|obtainable|accessible' -and $tiers.Count) { $tiers[-1].afford = $T.items; continue }
        $tiers += [ordered]@{ name = $T.name; desc = $T.desc; items = $T.items; afford = @() }
    }
    # Forever Leveling BiS specs: Pre-Raid (the guides' first tier), then Phase I = the addon's ranking with raid loot
    # (user 2026-12-11), in place of the guides' later tabs (their "Raid" tab is empty)
    if ($useFlb -and $tiers.Count) { $tiers[0].name = 'Pre-Raid'; $tiers = @($tiers[0]) + @([ordered]@{ name = 'Phase I'; desc = 'Phase I: the raids open on WoW Forever so far, their loot ranked like everything else'; items = @(); afford = @(); phase = 'raid' }) }

    $facOut = [ordered]@{}
    $pspec = $null; if ($prev -and $prev.specs) { $pspec = $prev.specs.($sp.key) }
    foreach ($fac in $Factions) {
        $script:CurFac = $fac; $script:CurFitEx = $excludedWhy
        $exWhy = [ordered]@{}; foreach ($k in $excludedWhy.Keys) { $exWhy[$k] = $excludedWhy[$k] }
        foreach ($k in $ids.Keys) { if (-not $exWhy.Contains($k) -and $lib.items.Contains($k)) { $why = Test-OtherFaction $fac $k $methodFac
            if ($why) { $tw = Get-Twin $fac $k; $exWhy[$k] = $(if ($tw) { "$why - the $fac copy $($lib.items["$tw"].name) (same stats) is ranked in its place" } else { $why }) } } }
        $outTiers = @(); $first = $true
        $flbR = $FlbRes["$($sp.key)|$fac"]
        $enchSlAll = @{}   # a later tier with no guide enchants (Phase I) keeps the earlier tier's enchant per slot
        foreach ($t in $tiers) {
            $ranked = [ordered]@{}; $bis = @(); $obt = @(); $hit = $null; $setups = $null; $pvp = $null
            # the guides' BiS picks per slot (this faction's copy; items it cannot get are left out)
            $gb = [ordered]@{}; $ench = @{}
            $addG = { param($sl, $id, $guide) $id = "$id"
                if ($exWhy.Contains($id)) { $tw = Get-Twin $fac $id; if (-not $tw) { return }; $id = "$tw" }
                if (-not $lib.items.Contains($id) -or -not $lib.items[$id].slot) { return }
                if ((Get-Src $fac $id).seasonal) { return }   # seasonal picks (Darkmoon Faire ...) never count as a disagreement
                if (-not $gb.Contains($sl)) { $gb[$sl] = [ordered]@{ iv = @(); method = @() } }
                if ($gb[$sl][$guide] -notcontains [int]$id) { $gb[$sl][$guide] += [int]$id } }
            $enchSl = @{}
            foreach ($e in $t.items) { $s2 = Get-ItemSlot $lib $e.item.id $e.slot; & $addG $s2[0] $e.item.id 'iv'; if ($e.enchant) { $ench["$($e.item.id)"] = $e.enchant.id; if (-not $enchSl[$s2[0]]) { $enchSl[$s2[0]] = @() }; $enchSl[$s2[0]] += $e.enchant } }
            foreach ($k in @($enchSlAll.Keys)) { if (-not $enchSl[$k]) { $enchSl[$k] = $enchSlAll[$k] } }; foreach ($k in @($enchSl.Keys)) { $enchSlAll[$k] = $enchSl[$k] }
            # the guide's enchant for a slot goes on whatever item ranks there (user 2026-12-13), when it fits that item
            $enchFor = { param($id, $sl) $id = "$id"; if ($ench[$id]) { return $ench[$id] }
                $it = $lib.items[$id]; if (-not $it) { return $null }
                foreach ($en in @($enchSl[$sl])) { if (-not $en) { continue }; $nm = "$($en.name)"
                    if ($nm -match '2H Weapon' -and "$($it.slot)" -ne 'Two-Hand') { continue }
                    if ($nm -match 'Shield' -and "$($it.armor)" -ne 'Shield') { continue }
                    if ($nm -match 'Off-Hand' -and "$($it.slot)" -ne 'Held In Off-hand') { continue }
                    if ($nm -match 'Scope' -and "$($it.armor)" -notin 'Bow', 'Gun', 'Crossbow') { continue }
                    if ($nm -match 'Weapon' -and "$($it.slot)" -in 'Held In Off-hand', 'Off Hand', 'Ranged', 'Relic') { continue }
                    return $en.id }
                $null }
            if ($first -and $mg) { foreach ($e in $mg.main) { if ($e.rank -eq 0) { $s2 = Get-ItemSlot $lib $e.id $e.slot; & $addG $s2[0] $e.id 'method' } } }

            $flbT = $(if (-not $flbR) { $null } elseif ($t.phase) { $flbR.($t.phase) } elseif ($first) { $flbR } else { $null })
            if ($flbT) {
                # Forever Leveling BiS: its score decides everything (BiS, 2nd best, the 4 best alternatives)
                # an entry: random-suffix items carry their best suffix as the variant shown beside the name
                $entry = { param($e, [int]$i, $sl) $x = [ordered]@{ id = [int]$e.id; refs = @('Forever Leveling BiS'); twoHand = [bool]$e.twoHand; ench = $(if ($e.ench) { $flbEnchUsed["$($e.ench)"] = 1; Get-FlbEnchKey $e.ench } else { $null }); st = $e.st; sr = $i }
                    if ($e.plan) { $x.plan = 1 }; if ($e.sfx) { $x.variant = $e.sfx }; if ($e.h) { $x.h = $e.h }; if ($e.set) { $x.set = $e.set }
                    if ($e.ea) { $x.ea = Convert-EnchList $e.ea }
                    # the site's place / time / enemy picks: its points there (px), and listed only for a pick (po)
                    if ($e.px) { $x.px = $e.px }; if ($e.po) { $x.po = 1 }; $x }
                foreach ($sl in $SlotOrder) {
                    $i = 0
                    $lst = @(@($flbT.slots[$sl]) | Where-Object { $_ } | ForEach-Object { $i++; & $entry $_ $i $sl })
                    if ($lst.Count) { $ranked[$sl] = $lst }
                }
                $hit = $flbT.hit; $setups = $flbT.setups
                # with PvP rank items (the "PvP Rank Items" switch): its own lists, picks and totals
                if ($flbT.pvp) { $pvp = [ordered]@{ setups = $flbT.pvp.setups; hit = $flbT.pvp.hit; slots = [ordered]@{} ; eo = $(if ($flbT.pvp.eo -and $flbT.pvp.eo.Count) { $o = [ordered]@{}; foreach ($k in $flbT.pvp.eo.Keys) { $o[$k] = Convert-EnchList $flbT.pvp.eo[$k] }; $o } else { $null }) }
                    foreach ($sl in $SlotOrder) { $i = 0; $lst = @(@($flbT.pvp.slots[$sl]) | Where-Object { $_ } | ForEach-Object { $i++; & $entry $_ $i $sl }); if ($lst.Count) { $pvp.slots[$sl] = $lst } } }
            }
            elseif (@($t.items).Count) {
                # no Forever Leveling BiS model for this spec (or a later tier): the guides' items, ordered by stat score
                $R = [ordered]@{}
                $put = { param($id, $gs, $ref, $tw2) $s2 = Get-ItemSlot $lib $id $gs; Add-Rank $R $s2[0] $id 0 $ref @{ twoHand = [bool]($tw2 -or $s2[1]) } }
                foreach ($e in $t.items) { & $put $e.item.id $e.slot 'Icy Veins BiS' $false }
                foreach ($e in $t.afford) { & $put $e.item.id $e.slot 'Icy Veins affordable pick' $false }
                if ($first) {
                    foreach ($s in $g.alts.Keys) { foreach ($a in $g.alts[$s]) { & $put $a.item.id $s 'Icy Veins other options' $a.twoHand } }
                    if ($mg) { foreach ($e in @($mg.main) + @($mg.alts)) { if ($e) { & $put $e.id $e.slot $(if ($e.rank -eq 0) { 'Method BiS' } else { 'Method alternatives' }) $e.twoHand } } }
                }
                $usable = { param($sl) @(if ($R.Contains($sl)) { $R[$sl].Values | Where-Object { -not $exWhy.Contains("$($_.id)") -and $lib.items.Contains("$($_.id)") -and $lib.items["$($_.id)"].slot } }) }
                if ($SW -and $SW.caps -and $SW.caps.Count) { $SW.hitRest = $SW.baseHit }
                $ohBest = 0.0; foreach ($e in (& $usable 'offhand')) { $v = Get-StatScore $lib.items["$($e.id)"].sv $SW 'offhand' $lib.items["$($e.id)"] "$($e.id)"; if ($v -gt $ohBest) { $ohBest = $v } }
                foreach ($sl in $SlotOrder) {
                    $n = if ($PerSlot.ContainsKey($sl)) { $PerSlot[$sl] } else { 1 }
                    $list = & $usable $sl; if (-not $list.Count) { continue }
                    foreach ($e in $list) {
                        $it = $lib.items["$($e.id)"]
                        $e.st = Get-StatScore $it.sv $SW $sl $it "$($e.id)"
                        $e.oh = ($sl -eq 'mainhand' -and -not $e.twoHand -and "$($it.slot)" -ne 'Two-Hand' -and $ohBest -gt 0)
                        $e.key = $e.st + $(if ($e.oh) { $ohBest } else { 0 })
                    }
                    $i = 0
                    $ranked[$sl] = @($list | Sort-Object @{ e = { $_.key }; Descending = $true } | Select-Object -First (2 * $n + 10) | ForEach-Object { $i++
                        $x = [ordered]@{ id = [int]$_.id; refs = @($_.refs | Sort-Object -Unique); twoHand = [bool]$_.twoHand; ench = (& $enchFor $_.id $sl); st = [Math]::Round($_.key); sr = $i }
                        if ($_.oh) { $x.oh = [Math]::Round($ohBest) }
                        $f = & $fit $x.id $_.variant; if ($f.why) { $x.fit = $f.why }; $x })
                }
            }
            # BiS = the first n, 2nd best = the next n; a slot where a guide's BiS is not in the BiS row is flagged
            $disagree = @()
            foreach ($sl in $SlotOrder) {
                if (-not $ranked.Contains($sl)) { continue }
                $n = if ($PerSlot.ContainsKey($sl)) { $PerSlot[$sl] } else { 1 }
                $top = @($ranked[$sl] | Select-Object -First $n)
                $bis += @($top | ForEach-Object { [ordered]@{ slot = $sl; id = $_.id; ench = $_.ench } })
                $obt += @($ranked[$sl] | Select-Object -Skip $n -First $n | ForEach-Object { [ordered]@{ slot = $sl; id = $_.id; ench = $_.ench } })
                $topIds = @($top | ForEach-Object { $_.id })
                if ($gb.Contains($sl) -and @(@($gb[$sl].iv) + @($gb[$sl].method) | Where-Object { $topIds -notcontains $_ }).Count) { $disagree += $sl }
            }
            $eo = $null; if ($flbT -and $flbT.eo -and $flbT.eo.Count) { $eo = [ordered]@{}; foreach ($k in $flbT.eo.Keys) { $eo[$k] = Convert-EnchList $flbT.eo[$k] } }
            $outTiers += [ordered]@{ name = $t.name; desc = $t.desc; bis = $bis; obt = $obt; ranked = $ranked; hit = $hit; setups = $setups; pvp = $pvp; eo = $eo; guides = [ordered]@{}; disagree = @() }   # Icy Veins / Method picks are out of date: only Forever Leveling BiS counts (user 2026-12-18)
            if (@($t.items).Count) { $first = $false }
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
                if (-not $pt -or -not @($pt.bis).Count) { continue }   # a new list (Phase I): nothing to compare it with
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
                    $now = @(@(if ($t.ranked.Contains($sl)) { $t.ranked[$sl] | Where-Object { -not $_.po } | ForEach-Object { $_.id } }) | Sort-Object)   # (not the items only a pick lists)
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
    $out.specs[$sp.key] = [ordered]@{
        title = $sp.title; cls = $sp.cls; spec = $sp.spec; role = $sp.role; relic = $RelicLabel[$sp.cls]
        source = [ordered]@{ name = 'Icy Veins'; url = $ivUrl; updated = $g.updated; changelog = $g.changelog }
        sources = $sources; fac = $facOut; statPri = $(if ($SW) { $SW.pri } else { '' }); statSrc = $(if ($SW -and $SW.flb) { $Flb.source } else { '' })
    }
    # set bonuses that give hit: the hit bar adds them for the pieces worn. From the set bonus texts ("Improves your
    # chance to hit by 1.0%", user 2026-12-12: Forever Leveling BiS turns e.g. Grovekeeper Eclipse's into spell damage),
    # and Forever Leveling BiS's own hit steps for sets the library has no text for
    if ($SW -and $SW.flb) {
        $hs = @(); $seen = @{}
        if (-not $setItems) { $setItems = @{}; foreach ($k in @($lib.items.Keys)) { $st = $lib.items[$k].set; if ($st) { if (-not $setItems["$st"]) { $setItems["$st"] = @() }; $setItems["$st"] += [int]$k } } }
        foreach ($sid in @($lib.sets.Keys)) { $set = $lib.sets[$sid]; $at = [ordered]@{}; $run = 0.0
            foreach ($b in @($set.bonuses | Sort-Object { [int]$_.n })) { if ("$($b.text)" -match '(?i)improves your chance to hit by ([\d.]+)%') { $run += [double]$Matches[1] }; if ($run -gt 0) { $at["$($b.n)"] = $run } }
            if (-not $at.Count) { continue }
            # the pieces' ids, plus the library items marked with this set (some sets have no piece list)
            $ids = @(@($set.pieces | ForEach-Object { $_.ids } | Where-Object { $_ } | ForEach-Object { [int]$_ }) + @($setItems[$sid]) | Where-Object { $_ } | Sort-Object -Unique)
            if (-not $ids.Count) { continue }; foreach ($i in $ids) { $seen["$i"] = 1 }
            # a class set (Demonheart: Warlock, Manaflare: Mage ...) only counts for its own class (user 2026-12-18: a balance druid's hit bar listed warlock sets)
            $ids = @($ids | Where-Object { $c = "$($lib.items["$_"].classes)"; -not $c -or $c -match "\b$($SW.cls)\b" }); if (-not $ids.Count) { continue }
            $hs += [ordered]@{ items = $ids; at = $at } }
        foreach ($set in @($Flb.sets)) { $v = $set.values.($SW.cls); if ($v) { $v = $v.($SW.spec) }; if (-not $v) { continue }
            if (@($set.items | Where-Object { $seen.ContainsKey("$_") }).Count) { continue }
            $sit = @($set.items | Where-Object { $c = "$($lib.items["$_"].classes)"; -not $c -or $c -match "\b$($SW.cls)\b" }); if (-not $sit.Count) { continue }
            $at = [ordered]@{}; foreach ($p in $v.PSObject.Properties) { if ($p.Value.hitPct) { $at[$p.Name] = [double]$p.Value.hitPct } }
            if ($at.Count) { $hs += [ordered]@{ items = @($sit | ForEach-Object { [int]$_ }); at = $at } } }
        if ($hs.Count) { $out.specs[$sp.key].hitSets = $hs }
    }
    $a = $facOut['Alliance']; $t0 = @($a.tiers | Where-Object { @($_.bis).Count }) | Select-Object -First 1
    Say ("  {0,-34} {1} BiS, {2} 2nd best, {3} ranked, {4} left out{5}" -f $sp.title, @($t0.bis).Count, @($t0.obt).Count, $(if ($t0) { ($t0.ranked.Values | ForEach-Object { @($_).Count } | Measure-Object -Sum).Sum } else { 0 }), @($a.excluded).Count,
        $(if (-not $a.firstFetch -and $a.changeDate -eq $out.fetchedAt) { "  ** $(@($a.changes).Count) change(s) **" } else { '' }))
}

# ---- 5. item table for the viewer (verified facts only); src = Alliance view, srcH only where Horde differs
$ids = @{}
foreach ($k in $out.specs.Keys) { foreach ($fac in $Factions) {
    $fo = $out.specs[$k].fac[$fac]
    foreach ($t in $fo.tiers) { foreach ($sl in $t.ranked.Keys) { foreach ($e in $t.ranked[$sl]) { $ids["$($e.id)"] = 1 } }
        if ($t.pvp) { foreach ($sl in $t.pvp.slots.Keys) { foreach ($e in $t.pvp.slots[$sl]) { $ids["$($e.id)"] = 1 } } } }
    foreach ($x in $fo.excluded) { $ids["$($x.id)"] = 1 }
    foreach ($c in $fo.changes) { foreach ($r in @($c.removed) + @($c.added)) { if ($r) { $ids["$r"] = 1 } } }
    foreach ($t in $fo.tiers) { foreach ($sl in $t.guides.Keys) { foreach ($r in @($t.guides[$sl].iv) + @($t.guides[$sl].method)) { if ($r) { $ids["$r"] = 1 } } } }
} }
# Forever Leveling BiS's BiS enchants: name from its data, icon and quality from Wowhead (cached in data/enchant-icons.json);
# an applied item (kit, arcanum, scope) is shown as that item, an enchanter's enchant as its spell ("s" + spell id)
$eiFile = Join-Path $DataDir 'enchant-icons.json'
$eic = [ordered]@{}; if (Test-Path $eiFile) { foreach ($p in ([IO.File]::ReadAllText($eiFile) | ConvertFrom-Json).PSObject.Properties) { $eic[$p.Name] = $p.Value } }
$need = @{}; foreach ($k in @($flbEnchUsed.Keys)) { $key = Get-FlbEnchKey $k; if (-not $eic.Contains($key)) { $need[$key] = "https://nether.wowhead.com/forever/tooltip/$(if ($key -like 's*') { 'spell/' + $key.Substring(1) } else { 'item/' + $key })" } }
if ($need.Count) { $pg = Get-Texts $need; foreach ($key in $need.Keys) { try { $j = $pg[$key] | ConvertFrom-Json; if ($j.icon) { $eic[$key] = [ordered]@{ icon = "$($j.icon)"; q = $(if ($null -ne $j.quality) { [int]$j.quality } else { 1 }) } } } catch {} }
    [IO.File]::WriteAllText($eiFile, ($eic | ConvertTo-Json -Depth 4 -Compress), (New-Object Text.UTF8Encoding $false)) }
foreach ($k in @($flbEnchUsed.Keys)) { $en = $FlbE.enchants."$k"; $key = Get-FlbEnchKey $k; $ic = $eic[$key]
    $out.items[$key] = [ordered]@{ name = $en.name; q = $(if ($ic) { $ic.q } else { 1 }); icon = $(if ($ic) { "https://wow.zamimg.com/images/wow/icons/large/$($ic.icon).jpg" } else { 'https://wow.zamimg.com/images/wow/icons/large/inv_misc_questionmark.jpg' }); enchant = $true
                                   wh = $(if ($key -like 's*') { 'spell=' + $key.Substring(1) } else { 'item=' + $key }) } }
# keep every item listed before: profiles' custom lists and collected items point at item ids
if ($prev -and $prev.items) { foreach ($p in $prev.items.PSObject.Properties) { if (-not $p.Value.enchant) { $ids[$p.Name] = 1 } } }
$used = @{}
foreach ($id in @($ids.Keys)) {
    $it = $lib.items[$id]
    if (-not $it) {
        if ($prev -and $prev.items -and $prev.items.$id) { $out.items[$id] = $prev.items.$id }
        elseif ($FlbI -and $FlbI.items.$id) { $out.items[$id] = [ordered]@{ name = $FlbI.items.$id.name; q = $FlbI.items.$id.q; notes = @(); src = $null } }
        continue
    }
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
    # PvP rank item (honor gear): only listed with the "PvP Rank Items" switch on
    if ($WhFixed.ContainsKey("$id")) { $o.whFix = $WhFixed["$id"] }
    if ($FlbI -and $FlbI.items.$id -and -not @(@($FlbI.items.$id.src) | Where-Object { $_ -and $_.t -ne 'pvp' }).Count) { $o.pvp = 1 }
    if ($s -and $s.pvpRank) { $o.pvp = 1 }   # old Premier rank-title honor gear (Resolve-ItemSource)
    # a bind-on-pickup craft (every Forever Leveling BiS source of it one): only its crafter can use it - the site's "BoP crafts"
    # source, on by default (user 2026-12-17), and its profession for the tag
    if ($FlbI -and $FlbI.items.$id) { $fs = @(@($FlbI.items.$id.src) | Where-Object { $_ })
        if ($fs.Count -and -not @($fs | Where-Object { -not $_.bop }).Count) { $o.bop = $(if ($fs[0].pf) { $fs[0].pf } else { 1 }) } }
    $out.items[$id] = $o
    foreach ($x in @($s, $sh)) { if ($x.instance) { $used[$x.instance] = $x.type }; foreach ($a in @($x.also)) { if ($a.instance) { $used[$a.instance] = 'dungeon' } } }
}
$out.instances = @($used.Keys | Sort-Object | ForEach-Object {
    [ordered]@{ name = $_; short = (Get-Short $_); type = $(if ($RaidZones -contains $_) { 'raid' } else { 'dungeon' }) } })
$out.libraryChecked = $lib.updated
# the dungeon view's boss order: data/bosses.json (other names of a boss sorted right after it)
$out.bossOrder = (Get-BossRoster).order
# the places, times of day and enemy types some gear has a bonus in / against: the site's picker (user 2026-12-17)
if ($FlbI -and $FlbI.picks) { $out.picks = $FlbI.picks }

if ($out.specs.Count -eq 0) {
    Say 'Nothing could be fetched and there is no saved copy yet. Check your internet connection.'
    if ($prevTxt) { exit 0 } else { exit 1 }
}
if ($libChanged -or $hoverNew) { Save-Json $LibFile $lib -Pretty }
foreach ($e in $out.errors) { Say "  ! $e" }
Write-Text $prevFile ('window.BIS_DATA = ' + ($out | ConvertTo-Json -Depth 14 -Compress) + ';')
Say 'Saved.'
# the in-game addon is not rebuilt here: it is released with every new Forever Leveling BiS version (addon-release.yml) or by hand,
# so small changes to the lists do not make a new addon each time
