# Builds the in-game addon from data\data.js:
#  1. writes addon\WowForeverBiS\Data.lua (the lists the site shows: per spec, faction and tier the
#     Forever Leveling BiS ranking with points, the "PvP Rank Items" view, item names / quality / icons /
#     where they come from, and the data date),
#  2. zips the addon folder into addon\WowForeverBiS-<version>.zip, e.g. WowForeverBiS-1.23.1.0.zip (the site's
#     "Download addon" button; data\addon-version.js names it) and removes the zips of older versions.
# GitHub runs it after every new Forever Leveling BiS version (.github/workflows/addon-release.yml); for our own changes
# run it by hand (small changes to the lists do not need a new addon each time). The version is Forever Leveling BiS's own + a number for our changes (see below).
# The zip is byte-for-byte the same when the data is the same (fixed file times, fixed order).
# Keep this file ASCII-only (PowerShell 5.1).
param([string]$Repo = (Split-Path $PSScriptRoot -Parent), [switch]$Quiet)
$ErrorActionPreference = 'Stop'
$inv = [Globalization.CultureInfo]::InvariantCulture
$AddonName = 'WowForeverBiS'
$AddonDir = Join-Path $Repo "addon\$AddonName"
$DataFile = Join-Path $Repo 'data\data.js'
function Say([string]$m) { if (-not $Quiet) { Write-Host $m } }

$D = ([IO.File]::ReadAllText($DataFile, [Text.Encoding]::UTF8) -replace '^\s*window\.BIS_DATA\s*=\s*', '' -replace ';\s*$', '') | ConvertFrom-Json

# ---- Lua helpers
# an enchant: an item id (applied item) or "s<spellId>" (an enchanter's enchant, a quoted Lua key)
function EnchVal([string]$v) { if ($v -match '^\d+$') { $v } else { Q $v } }

function Q([string]$s) {
    if ($null -eq $s) { return '""' }
    return '"' + ($s -replace '\\', '\\' -replace '"', '\"' -replace "`r", '' -replace "`n", '\n') + '"'
}
function Num($x) { return ([double]$x).ToString('0.##', $inv) }

# ---- the source line, as the site's srcLine() writes it
$Dot = ' ' + [string][char]0x00B7 + ' '   # the site's middle dot (the file itself stays ASCII)
$Short = @{}
$InstParts = New-Object System.Collections.ArrayList
foreach ($i in @($D.instances)) {
    if (-not $i.name) { continue }
    $Short[$i.name] = $i.short
    [void]$InstParts.Add('{' + (Q $i.name) + ',' + (Q $i.short) + ',' + (Q $i.type) + '}')
}
$TypeLabel = @{ dungeon = 'Dungeon drop'; raid = 'Raid drop'; upgrade = 'T0.5 upgrade'; tier1 = 'Tier 1 set'; world = 'World drop'; quest = 'Quest';
                craft = 'Crafted'; rep = 'Reputation'; vendor = 'Vendor'; rare = 'Rare / outdoor boss'; other = 'Other' }
function ShortName([string]$n) { if ($Short.ContainsKey($n) -and $Short[$n]) { return $Short[$n] } return $n }
function Pct($c) {
    if (-not $c) { return '' }
    $c = [double]$c
    if ($c -lt 10) { return ' ' + $c.ToString('0.0', $inv) + '%' }
    return ' ' + $c.ToString('0', $inv) + '%'
}
function SrcLine($s) {
    if (-not $s) { return '' }
    if ($s.type -eq 'upgrade') {
        # where the needed T0 piece comes from (the source's colour dot and the hover say it is a T0.5 upgrade)
        if ($s.instance -and $s.boss) { return (ShortName $s.instance) + $Dot + $s.boss + (Pct $s.chance) }
        if ($s.instance) { return (ShortName $s.instance) }
        if ($s.via) { return 'World drop' }
        if ($s.questZone) { return [string]$s.questZone }
        return [string]$s.label
    }
    if ($s.instance -and $s.boss) { return (ShortName $s.instance) + $Dot + $s.boss + (Pct $s.chance) }
    if ($s.instance) { return (ShortName $s.instance) + $Dot + $s.label }
    $l = $s.label
    if (-not $l) { $l = $TypeLabel[[string]$s.type] }
    return [string]$l + (Pct $s.chance)
}

# ---- the site's source filters: an item's category (cat()), per faction
$Cats = @('dungeon', 'upgrade', 'quest', 'vendor', 'craft', 'rep', 'world', 'tier1')   # (tier1 last: the indices of the others stay as they were)
function CatOf($s) {
    if (-not $s) { return 'world' }
    if ($s.type -eq 'raid' -or $s.type -eq 'dungeon') { return 'dungeon' }
    if ($s.type -eq 'rare' -or $s.type -eq 'other') { return 'world' }
    return [string]$s.type
}
function CatField([string]$name, $s) {
    $c = CatOf $s
    if ($c -eq 'world') { return '' }
    $i = [array]::IndexOf($Cats, $c)
    if ($i -ge 0) { return ",$name=" + ($i + 1) }
    return ",$name=" + (Q $c)
}
$RepIdx = @{}; $RepList = New-Object System.Collections.ArrayList
function RepIndex([string]$r) {
    if (-not $RepIdx.ContainsKey($r)) { [void]$RepList.Add($r); $RepIdx[$r] = $RepList.Count }
    return $RepIdx[$r]
}

# ---- where an item comes from, for the window's dungeon panel, alternatives' tags and hover:
#   { t = type, i = instance, b = boss, x = drop chance, l = label (left out when it is the boss), v = the T0 piece
#     to bring, q / qz / bx = T0.5 quest / its zone / box, nd = the pieces the quest wants, sea = seasonal event,
#     al = { { k = kind, g = 1 (another set piece), v, i, b, x } } other places }
function SrcStruct($s) {
    if (-not $s) { return '' }
    $p = New-Object System.Collections.ArrayList
    [void]$p.Add('t=' + (Q $s.type))
    if ($s.instance) { [void]$p.Add('i=' + (Q $s.instance)) }
    if ($s.boss) { [void]$p.Add('b=' + (Q $s.boss)) }
    if ($s.chance) { [void]$p.Add('x=' + (Num $s.chance)) }
    if ($s.label -and $s.label -ne $s.boss) { [void]$p.Add('l=' + (Q $s.label)) }
    if ($s.via) { [void]$p.Add('v=' + (Q $s.via)) }
    if ($s.quest) { [void]$p.Add('q=' + (Q $s.quest)) }
    if ($s.questZone) { [void]$p.Add('qz=' + (Q $s.questZone)) }
    if ($s.box) { [void]$p.Add('bx=' + (Q $s.box)) }
    $needs = @(@($s.needs) | Where-Object { $_ })
    if ($needs.Count -gt 1) { [void]$p.Add('nd={' + (($needs | ForEach-Object { Q $_ }) -join ',') + '}') }
    if ($s.seasonal) { [void]$p.Add('sea=' + (Q $s.seasonal)) }
    $al = New-Object System.Collections.ArrayList
    foreach ($a in @($s.also)) {
        if (-not $a) { continue }
        $ap = New-Object System.Collections.ArrayList
        if ($a.kind) { [void]$ap.Add('k=' + (Q $a.kind)) }
        if ($a.gear) { [void]$ap.Add('g=1') }
        if ($a.via) { [void]$ap.Add('v=' + (Q $a.via)) }
        if ($a.instance) { [void]$ap.Add('i=' + (Q $a.instance)) }
        if ($a.boss) { [void]$ap.Add('b=' + (Q $a.boss)) }
        if ($a.chance) { [void]$ap.Add('x=' + (Num $a.chance)) }
        [void]$al.Add('{' + ($ap -join ',') + '}')
    }
    if ($al.Count) { [void]$p.Add('al={' + ($al -join ',') + '}') }
    return '{' + ($p -join ',') + '}'
}
# ---- the whole-set totals per weapon setup ("Two-hander 552.6", "One-hander + off hand 567.9") and the hit
function SetupsOf($S) {
    $parts = foreach ($x in @($S)) { if ($x) { '{k=' + (Q $x.key) + ',l=' + (Q $x.label) + ',t=' + (Num $x.total) + ',w=' + (Num $x.weapons) + $(if ($x.u) { ',u=' + ([double]$x.u).ToString('0.######', $inv) }) + '}' } }
    return '{' + ($parts -join ',') + '}'
}
function HitOf($h) { $s = '{t=' + (Num $h.total) + ',c=' + (Num $h.cap); if ($null -ne $h.talents) { $s += ',tl=' + (Num $h.talents) }
    if ($null -ne $h.w) { $s += ',w=' + (Num $h.w) }; if ($h.wo) { $s += ',wo=' + (Num $h.wo) }; return $s + '}' }
# ---- each item's hit as Forever Leveling BiS counts it (entry.h), for the Hit target: { [itemId] = hit }
function HitMap($t) {
    $hm = [ordered]@{}
    $all = @(); if ($t.ranked) { foreach ($s in $t.ranked.PSObject.Properties) { $all += @($s.Value) } }
    if ($t.pvp -and $t.pvp.slots) { foreach ($s in $t.pvp.slots.PSObject.Properties) { $all += @($s.Value) } }
    foreach ($e in $all) { if ($e -and $e.h -and -not $hm.Contains("$($e.id)")) { $hm["$($e.id)"] = Num $e.h } }
    if (-not $hm.Count) { return '' }
    return ',hh={' + (($hm.Keys | ForEach-Object { '[' + $_ + ']=' + $hm[$_] }) -join ',') + '}'
}
# ---- a spec's set bonuses with hit: { { items = { ids }, at = { [pieces] = hit, ... } } } (each step includes the lower ones)
function HitSets($hs) {
    $parts = foreach ($x in @($hs)) { if ($x -and $x.items) {
        $at = foreach ($p in $x.at.PSObject.Properties) { '[' + $p.Name + ']=' + (Num $p.Value) }
        '{items={' + ((@($x.items) | ForEach-Object { [int]$_ }) -join ',') + '},at={' + ($at -join ',') + '}}' } }
    if (-not $parts) { return '' }
    return ',hs={' + ($parts -join ',') + '}'
}

# ---- a slot's list as the site uses it: in order, without items that score 0 points ("scored")
# (po entries: only a place / time / enemy pick brings them in - the site's pickView; PoOf lists them apart)
function ListOf($l) {
    $out = New-Object System.Collections.ArrayList
    foreach ($e in @($l)) {
        if (-not $e) { continue }
        if ($null -ne $e.st -and [double]$e.st -le 0) { continue }
        if ($e.po) { continue }
        [void]$out.Add($e)
    }
    return ,$out
}
function PoOf($l) {
    $out = New-Object System.Collections.ArrayList
    foreach ($e in @($l)) { if ($e -and $e.po -and -not ($null -ne $e.st -and [double]$e.st -lt 0)) { [void]$out.Add($e) } }
    return ,$out
}
# a place / time / enemy pick's bonus per item (entry.px; the same in every list of a spec): { [itemId] = { forest = 16 } }
function PxOf($px) {
    $parts = foreach ($id in $px.Keys) { '[' + $id + ']={' + (($px[$id].PSObject.Properties | ForEach-Object { $_.Name + '=' + (Num $_.Value) }) -join ',') + '}' }
    if (-not $parts) { return '' }
    return ',px={' + ($parts -join ',') + '}'
}
$used = @{}
function LuaList($list) {
    $parts = foreach ($e in $list) {
        $used["$($e.id)"] = 1
        $st = if ($null -eq $e.st) { '-1' } else { Num $e.st }
        "$($e.id),$st"
    }
    return '{' + ($parts -join ',') + '}'
}

$sb = New-Object Text.StringBuilder
[void]$sb.Append("-- Generated by app\build-addon.ps1 from data\data.js. Do not edit: run the script again.`n")
[void]$sb.Append("-- Lists: the Forever Leveling BiS addon's ranking (by Thunder), as the WoW Forever BiS site shows them.`n")
[void]$sb.Append("-- S: specs; per faction its tiers: d = slot lists { itemId, points, itemId, points, ... } (points -1 = none),`n")
[void]$sb.Append("-- p = the lists with PvP rank items on (only slots that differ; pv = the tier has such a plan).`n")
[void]$sb.Append("-- su / psu = whole-set totals per weapon setup,`n")
[void]$sb.Append("-- hit / phit = hit, cap, talent hit (tl) and the points 1% hit is worth below / above the cap (w / wo; p...: with PvP rank items on), hh = each item's hit, en = enchant per item (item id, or s<spellId> for an enchanter's enchant),`n")
[void]$sb.Append("-- po / ppo = per slot the items only a place / time / enemy pick brings in (pvp: with PvP rank items on).`n")
[void]$sb.Append("-- none = no lists published yet. Specs: hs = set bonuses with hit { items, at = { [pieces] = hit } }, px = a pick's points per item.`n")
[void]$sb.Append("-- sets = the set each set piece belongs to, as a number (for the Hit target: pieces of a worn set stay).`n")
[void]$sb.Append("-- I: items { name, quality, icon, source line (Alliance), h = Horde source line if different, p = 1 PvP rank item, wf = stats Wowhead changed after Forever Leveling BiS's data,`n")
[void]$sb.Append("--   c / ch = source filter (index in CATS, Alliance / Horde; none = world drop), s / sh = seasonal,`n")
[void]$sb.Append("--   r / rh = reputation needed (index in R), rs / rsh = standing, o / oh = where it comes from (see SrcStruct) }.`n")
[void]$sb.Append("-- N: instances { name, short name, type }.`n")
[void]$sb.Append("local _, ns = ...`n")
[void]$sb.Append("local S, I, R = {}, {}, {}`n")
$rv = if ($null -ne $D.rankVersion) { [int]$D.rankVersion } else { 0 }
[void]$sb.Append("ns.Data = { date = " + (Q $D.fetchedAt) + ", rv = $rv, specs = S, items = I, reps = R,`n")
[void]$sb.Append("  cats = { " + (($Cats | ForEach-Object { Q $_ }) -join ', ') + " },`n")
$pk = ''
if ($D.picks) {
    $pl = foreach ($k in @('places', 'times', 'types')) { $k + '={' + ((@($D.picks.$k) | Where-Object { $_ } | ForEach-Object { Q $_ }) -join ',') + '}' }
    $pk = "  picks = { " + ($pl -join ', ') + " },`n"
}
# ---- the item set of each set piece (entry.set; the same everywhere for an item): sets = { [itemId] = n }
$setIdx = @{}; $setOf = [ordered]@{}
foreach ($sp in $D.specs.PSObject.Properties) { foreach ($f in $sp.Value.fac.PSObject.Properties) { foreach ($t in @($f.Value.tiers)) {
    if (-not $t) { continue }
    foreach ($r in @($t.ranked, $(if ($t.pvp) { $t.pvp.slots }))) { if (-not $r) { continue }
        foreach ($s in $r.PSObject.Properties) { foreach ($e in @($s.Value)) { if ($e -and $e.set -and -not $setOf.Contains("$($e.id)")) {
            if (-not $setIdx.ContainsKey("$($e.set)")) { $setIdx["$($e.set)"] = $setIdx.Count + 1 }
            $setOf["$($e.id)"] = $setIdx["$($e.set)"] } } } } } } }
if ($setOf.Count) { $pk += '  sets = { ' + (($setOf.Keys | ForEach-Object { '[' + $_ + ']=' + $setOf[$_] }) -join ',') + " },`n" }
[void]$sb.Append($pk + "  inst = {`n  " + ($InstParts -join ",`n  ") + " } }`n")

$specCount = 0
foreach ($sp in $D.specs.PSObject.Properties) {
    $v = $sp.Value
    $facParts = New-Object System.Collections.ArrayList
    $px = [ordered]@{}
    foreach ($f in $v.fac.PSObject.Properties) {
        $tierParts = New-Object System.Collections.ArrayList
        foreach ($t in @($f.Value.tiers)) {
            if (-not $t) { continue }
            # a tier without a BiS row: the site shows its button greyed out
            if (-not @($t.bis).Count) { [void]$tierParts.Add('{n=' + (Q $t.name) + ',none=true}'); continue }
            $dParts = New-Object System.Collections.ArrayList
            $lists = @{}
            $ench = [ordered]@{}
            $poParts = New-Object System.Collections.ArrayList
            foreach ($s in $t.ranked.PSObject.Properties) {
                foreach ($e in @($s.Value)) { if ($e -and $e.px -and -not $px.Contains("$($e.id)")) { $px["$($e.id)"] = $e.px } }
                $po = PoOf $s.Value
                if ($po.Count) { [void]$poParts.Add($s.Name + '=' + (LuaList $po)) }
                $l = ListOf $s.Value
                $lists[$s.Name] = $l
                if ($l.Count) { [void]$dParts.Add($s.Name + '=' + (LuaList $l)) }
                foreach ($e in $l) { if ($e.ench -and -not $ench.Contains("$($e.id)")) { $ench["$($e.id)"] = "$($e.ench)" } }
            }
            if ($t.pvp -and $t.pvp.slots) {
                foreach ($s in $t.pvp.slots.PSObject.Properties) {
                    foreach ($e in (ListOf $s.Value)) { if ($e.ench -and -not $ench.Contains("$($e.id)")) { $ench["$($e.id)"] = "$($e.ench)" } }
                }
            }
            $tier = '{n=' + (Q $t.name) + ',d={' + ($dParts -join ',') + '}'
            if ($poParts.Count) { $tier += ',po={' + ($poParts -join ',') + '}' }
            if (@($t.setups).Count) { $tier += ',su=' + (SetupsOf $t.setups) }
            if ($t.hit) { $tier += ',hit=' + (HitOf $t.hit) }
            if ($t.pvp -and @($t.pvp.setups).Count) { $tier += ',psu=' + (SetupsOf $t.pvp.setups) }
            if ($t.pvp -and $t.pvp.hit) { $tier += ',phit=' + (HitOf $t.pvp.hit) }
            $tier += HitMap $t
            if ($ench.Count) {
                $tier += ',en={' + (($ench.Keys | ForEach-Object { $used[$ench[$_]] = 1; '[' + $_ + ']=' + (EnchVal $ench[$_]) }) -join ',') + '}'
            }
            if ($t.pvp -and $t.pvp.slots) {
                $pParts = New-Object System.Collections.ArrayList
                $ppoParts = New-Object System.Collections.ArrayList
                $seen = @{}
                foreach ($s in $t.pvp.slots.PSObject.Properties) {
                    $seen[$s.Name] = 1
                    foreach ($e in @($s.Value)) { if ($e -and $e.px -and -not $px.Contains("$($e.id)")) { $px["$($e.id)"] = $e.px } }
                    $po = PoOf $s.Value
                    if ($po.Count) { [void]$ppoParts.Add($s.Name + '=' + (LuaList $po)) }
                    $l = ListOf $s.Value
                    $a = ($l | ForEach-Object { "$($_.id):$($_.st)" }) -join ','
                    $b = ''
                    if ($lists.ContainsKey($s.Name)) { $b = ($lists[$s.Name] | ForEach-Object { "$($_.id):$($_.st)" }) -join ',' }
                    if ($a -ne $b) { [void]$pParts.Add($s.Name + '=' + (LuaList $l)) }
                }
                foreach ($k in $lists.Keys) { if (-not $seen.ContainsKey($k) -and $lists[$k].Count) { [void]$pParts.Add($k + '={}') } }
                $tier += ',pv=true,p={' + ($pParts -join ',') + '}'
                if ($ppoParts.Count) { $tier += ',ppo={' + ($ppoParts -join ',') + '}' }
            }
            [void]$tierParts.Add($tier + '}')
        }
        if ($tierParts.Count) { [void]$facParts.Add($f.Name + '={' + ($tierParts -join ",`n  ") + '}') }
    }
    $relic = if ($v.relic) { Q $v.relic } else { 'nil' }
    [void]$sb.Append('S[#S+1]={k=' + (Q $sp.Name) + ',c=' + (Q $v.cls) + ',n=' + (Q $v.spec) + ',t=' + (Q $v.title) + ',r=' + $relic + (HitSets $v.hitSets) + (PxOf $px) + ",f={`n  " + ($facParts -join ",`n  ") + "}}`n")
    $specCount++
}

$itemCount = 0
foreach ($id in ($used.Keys | Sort-Object { if ("$_" -match '^\d+$') { [int64]$_ } else { [int64]::MaxValue } }, { "$_" })) {
    $it = $D.items.$id
    $key = EnchVal $id
    if (-not $it) { [void]$sb.Append("I[$key]={" + (Q "Item $id") + ",1,`"`",`"`"}`n"); continue }
    $icon = ''
    if ($it.icon) { $icon = ([string]$it.icon -replace '^.*/', '' -replace '\.(jpg|png|webp)$', '') }
    $q = if ($null -ne $it.q -and [int]$it.q -ge 0) { [int]$it.q } else { 1 }
    $srcA = SrcLine $it.src
    $line = "I[$key]={" + (Q $it.name) + ",$q," + (Q $icon) + ',' + (Q $srcA)
    if ($it.srcH) { $srcH = SrcLine $it.srcH; if ($srcH -ne $srcA) { $line += ',h=' + (Q $srcH) } }
    if ($it.pvp) { $line += ',p=1' }
    $srcHo = if ($it.srcH) { $it.srcH } else { $it.src }
    $line += CatField 'c' $it.src
    if ((CatOf $srcHo) -ne (CatOf $it.src)) { $ch = CatField 'ch' $srcHo; if (-not $ch) { $ch = ',ch=0' }; $line += $ch }
    $sA = [bool]($it.src -and $it.src.seasonal); $sH = [bool]($srcHo -and $srcHo.seasonal)
    if ($sA) { $line += ',s=1' }
    if ($sH -ne $sA) { $line += $(if ($sH) { ',sh=1' } else { ',sh=0' }) }
    if ($it.rep) { $line += ',r=' + (RepIndex $it.rep) }
    if ($it.repH -and $it.repH -ne $it.rep) { $line += ',rh=' + (RepIndex $it.repH) }
    if ($it.repStanding) { $line += ',rs=' + (Q $it.repStanding) }
    if ($it.repStandingH -and $it.repStandingH -ne $it.repStanding) { $line += ',rsh=' + (Q $it.repStandingH) }
    if ($it.whFix) { $line += ',wf=' + (Q $it.whFix) }
    $oA = SrcStruct $it.src
    if ($oA) { $line += ',o=' + $oA }
    if ($it.srcH) { $oH = SrcStruct $it.srcH; if ($oH -and $oH -ne $oA) { $line += ',oh=' + $oH } }
    [void]$sb.Append($line + "}`n")
    $itemCount++
}

for ($i = 0; $i -lt $RepList.Count; $i++) { [void]$sb.Append('R[' + ($i + 1) + ']=' + (Q $RepList[$i]) + "`n") }

$enc = New-Object Text.UTF8Encoding($false)
[IO.File]::WriteAllText((Join-Path $AddonDir 'Data.lua'), $sb.ToString(), $enc)
Say ("Addon data: $specCount specs, $itemCount items, data from " + $D.fetchedAt + '.')

# ---- the version shown on the site and in the addon ("Version: 1.23.1.0"): the Forever Leveling BiS version the lists
# come from (app\flb-items.json) + our own number (user 2026-12-31: "sync the addon name to the version name, and then
# just add a .0,.1,.2 if there are other changes"): .0 for a new Forever Leveling BiS version, one more every time
# anything else in the addon changes (its code or its lists). addon\version.json keeps both and a hash of the addon's
# files; Version.lua, the .toc's version line and data\addon-version.js carry the version. (Before: 1.02 ... 1.18.)
$tocFile = Join-Path $AddonDir "$AddonName.toc"
$verFile = Join-Path $Repo 'addon\version.json'
$toc = [IO.File]::ReadAllText($tocFile).Replace("`r`n", "`n")
if ($toc -notmatch '(?m)^Version\.lua\s*$') { $toc = [regex]::Replace($toc, '(?m)^Data\.lua\s*$', "Version.lua`nData.lua") }
$sha = [Security.Cryptography.SHA256]::Create()
$hashParts = foreach ($f in @(Get-ChildItem -Path $AddonDir -Recurse -File | Sort-Object { $_.FullName.ToLowerInvariant() })) {
    if ($f.Name -eq 'Version.lua') { continue }
    $bytes = if ($f.FullName -eq $tocFile) { [Text.Encoding]::UTF8.GetBytes(($toc -replace '(?m)^## Version:.*$', '')) } else { [IO.File]::ReadAllBytes($f.FullName) }
    $f.Name + ':' + [BitConverter]::ToString($sha.ComputeHash($bytes))
}
$hash = [BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes(($hashParts -join '|')))).Replace('-', '')
$rd = New-Object IO.StreamReader((Join-Path $Repo 'app\flb-items.json')); $buf = New-Object char[] 300; $len = $rd.Read($buf, 0, 300); $rd.Dispose()
if ((New-Object string($buf, 0, $len)) -notmatch 'Forever Leveling BiS v(\d+)\.(\d+)(?:\.(\d+))? ') { throw 'app\flb-items.json does not name its Forever Leveling BiS version' }
$flb = '{0}.{1}.{2}' -f [int]$Matches[1], [int]$Matches[2], [int]$Matches[3]
$own = 0
if (Test-Path $verFile) { $j = [IO.File]::ReadAllText($verFile) | ConvertFrom-Json
    if ([string]$j.flb -eq $flb) { $own = [int]$j.own; if ([string]$j.hash -ne $hash) { $own++ } } }
$shown = "$flb.$own"
[IO.File]::WriteAllText($verFile, ('{ "flb": "' + $flb + '", "own": ' + $own + ', "version": "' + $shown + '", "hash": "' + $hash + '" }' + "`n"), $enc)
[IO.File]::WriteAllText((Join-Path $AddonDir 'Version.lua'), ("-- Generated by app\build-addon.ps1: the version the site shows too. Do not edit.`nlocal _, ns = ...`nns.SHOWN_VERSION = " + (Q $shown) + "`n"), $enc)
$toc = [regex]::Replace($toc, '(?m)^## Version:.*$', "## Version: $shown")
[IO.File]::WriteAllText($tocFile, $toc, $enc)
# the zip carries the version in its name (the folder inside stays WowForeverBiS, as the game needs)
$ZipName = "$AddonName-$shown.zip"
$ZipFile = Join-Path $Repo "addon\$ZipName"
[IO.File]::WriteAllText((Join-Path $Repo 'data\addon-version.js'), ("window.BIS_ADDON_VERSION = " + (Q $shown) + ";`nwindow.BIS_ADDON_ZIP = " + (Q $ZipName) + ";`n"), $enc)
Say "Addon version: $shown"

# ---- the zip: folder name = addon name, files in a fixed order with a fixed time
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
$stamp = New-Object DateTimeOffset((New-Object DateTime(2026, 1, 1, 0, 0, 0)), [TimeSpan]::Zero)
try { $stamp = New-Object DateTimeOffset(([datetime]::ParseExact(([string]$D.fetchedAt).Substring(0, 10), 'yyyy-MM-dd', $inv)), [TimeSpan]::Zero) } catch { }
$root = (Resolve-Path $AddonDir).Path.TrimEnd('\')
$files = @(Get-ChildItem -Path $root -Recurse -File | Sort-Object { $_.FullName.Substring($root.Length).ToLowerInvariant() })
# older versions' zips (and the old unversioned WowForeverBiS.zip) go: only the current one is offered
Get-ChildItem -Path (Join-Path $Repo 'addon') -File -Filter "$AddonName*.zip" | Where-Object { $_.Name -ne $ZipName } | ForEach-Object { Remove-Item -LiteralPath $_.FullName -Force; Say ('Removed old zip: ' + $_.Name) }
# the zip already holds exactly these files? Then it stays as it is (another machine's compressor could
# write different bytes for the same files, and the daily workflow would commit a new zip every day)
if (Test-Path $ZipFile) {
    $same = $true
    $old = [IO.Compression.ZipFile]::OpenRead($ZipFile)
    try {
        if ($old.Entries.Count -ne $files.Count) { $same = $false }
        foreach ($file in $files) {
            if (-not $same) { break }
            $rel = $AddonName + ($file.FullName.Substring($root.Length) -replace '\\', '/')
            $entry = $old.GetEntry($rel)
            if (-not $entry) { $same = $false; break }
            $ms = New-Object IO.MemoryStream
            $r = $entry.Open(); try { $r.CopyTo($ms) } finally { $r.Dispose() }
            [byte[]]$a = $ms.ToArray(); [byte[]]$b = [IO.File]::ReadAllBytes($file.FullName)
            if (-not [Linq.Enumerable]::SequenceEqual($a, $b)) { $same = $false; break }
        }
    } finally { $old.Dispose() }
    if ($same) { Say 'Addon zip unchanged.'; return }
}
$tmp = $ZipFile + '.part'
if (Test-Path $tmp) { Remove-Item $tmp -Force }
$fs = [IO.File]::Open($tmp, [IO.FileMode]::CreateNew)
try {
    $zip = New-Object IO.Compression.ZipArchive($fs, [IO.Compression.ZipArchiveMode]::Create)
    try {
        foreach ($file in $files) {
            $rel = $AddonName + ($file.FullName.Substring($root.Length) -replace '\\', '/')
            $entry = $zip.CreateEntry($rel, [IO.Compression.CompressionLevel]::Optimal)
            $entry.LastWriteTime = $stamp
            $w = $entry.Open()
            try { $bytes = [IO.File]::ReadAllBytes($file.FullName); $w.Write($bytes, 0, $bytes.Length) } finally { $w.Dispose() }
        }
    } finally { $zip.Dispose() }
} finally { $fs.Dispose() }
Move-Item -Path $tmp -Destination $ZipFile -Force
Say ('Addon zip: ' + $ZipFile)
