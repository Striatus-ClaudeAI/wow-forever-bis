# Checks a freshly built data\data.js before it is published, against the one published now (git HEAD):
#   1. sanity (an error stops the publish): every spec, faction and tier still there, no slot that had items now
#      empty, every listed item known with a real source (no "Other"), every BiS pick also in its slot's list
#   2. sources (an error stops the publish too): every listed item shows the boss Wowhead's hover names ("Dropped by:"),
#      and its drop source agrees with Forever Leveling BiS's
#      (app/flb-items.json) - the same dungeon / raid, the same boss where it names one, never a soulbound item shown
#      as "BoE / Auction House", never "boss not named yet" where it names the boss. Reviewed exceptions, where the
#      addon is the one that is wrong: app/source-exceptions.json
#      A boss on the boss roster (data/bosses.json) must be shown in the roster's dungeon / raid, and a drop whose place
#      nobody knows (most likely a new boss) stops the publish until the boss is added to the roster.
#   3. a change report: per spec, tier and slot, which BiS items came in and which went out
# Exit code: 0 = fine, 1 = an error (do not publish), 3 = fine but more BiS changes than -MaxChanges (worth a look),
# 5 = the only problem: a guide or Wowhead could not be read this time (try again later).
# Used by addon-update.ps1 (the hourly Forever Leveling BiS import) and the daily GitHub job (.github/workflows/update.yml).
#   powershell -File app\check-data.ps1 [-Old <file>] [-New data\data.js] [-Report <file>] [-MaxChanges 30]
param([string]$Old = '', [string]$New = '', [string]$Report = '', [int]$MaxChanges = 30, [string]$Flb = '')
$ErrorActionPreference = 'Stop'
$repo = Split-Path $PSScriptRoot -Parent
if (-not $New) { $New = Join-Path $repo 'data\data.js' }
function Read-Data([string]$txt) { ($txt -replace '^\s*window\.BIS_DATA\s*=\s*', '' -replace ';\s*$', '') | ConvertFrom-Json }

$errs = New-Object System.Collections.Generic.List[string]; $fetchErrs = 0
$out = New-Object System.Collections.Generic.List[string]
$n = $null
try { $n = Read-Data ([IO.File]::ReadAllText($New, [Text.Encoding]::UTF8)) } catch { $errs.Add("data.js does not read: $($_.Exception.Message)") }
$o = $null
try {
    $oldTxt = $(if ($Old) { [IO.File]::ReadAllText($Old, [Text.Encoding]::UTF8) } else { Push-Location $repo; try { (git show HEAD:data/data.js 2>$null) -join "`n" } finally { Pop-Location } })
    if ($oldTxt) { $o = Read-Data $oldTxt }
} catch { $errs.Add("the published lists do not read, so nothing could be compared: $($_.Exception.Message)") }
if (-not $o) { $errs.Add("no published lists to compare with$(if ($Old) { " ($Old)" } else { ' (git HEAD:data/data.js)' })") }

$itemName = { param($d, $id) $it = $d.items."$id"; if ($it -and $it.name) { $it.name } else { "#$id" } }
$changes = 0; $changeLines = New-Object System.Collections.Generic.List[string]
if ($n) {
    @($n.errors | Where-Object { $_ }) | ForEach-Object { $errs.Add("fetch problem: $_"); $fetchErrs++ }
    $specs = @($n.specs.PSObject.Properties.Name)
    if (-not $specs.Count) { $errs.Add('no specs at all') }
    if ($o) { foreach ($k in @($o.specs.PSObject.Properties.Name)) { if ($k -notin $specs) { $errs.Add("spec $k is gone") } } }
    $checked = @{}
    foreach ($k in $specs) {
        $sp = $n.specs.$k; $osp = $(if ($o) { $o.specs.$k } else { $null })
        foreach ($fac in 'Alliance', 'Horde') {
            $f = $sp.fac.$fac; if (-not $f) { $errs.Add("$k ${fac}: no lists"); continue }
            $of = $(if ($osp) { $osp.fac.$fac } else { $null })
            if ($of) { foreach ($t in @($of.tiers)) { if ($t.name -notin @($f.tiers | ForEach-Object { $_.name })) { $errs.Add("$k ${fac}: tier $($t.name) is gone") } } }
            foreach ($t in @($f.tiers)) {
                $ot = $(if ($of) { @($of.tiers | Where-Object { $_.name -eq $t.name })[0] } else { $null })
                $where = "$k $fac $($t.name)"
                # every listed item is known and says where it comes from
                foreach ($slot in @($t.ranked.PSObject.Properties.Name)) {
                    foreach ($e in @($t.ranked.$slot)) { if (-not $e) { continue }
                        $id = "$($e.id)"; if ($checked[$id]) { continue }; $checked[$id] = 1
                        $it = $n.items.$id
                        if (-not $it) { $errs.Add("$where ${slot}: item $id is not in the item list") }
                        elseif (-not $it.name) { $errs.Add("item $id has no name") }
                        elseif (-not $it.src -or -not $it.src.type -or $it.src.type -eq 'other') { $errs.Add("$($it.name) ($id) has no source (would show as Other)") } }
                    if ($ot -and @($ot.ranked.$slot).Count -and -not @($t.ranked.$slot).Count) { $errs.Add("${where}: $slot had items and is empty now") }
                }
                # every BiS pick is in its slot's list
                foreach ($b in @($t.bis)) { if (-not $b) { continue }
                    if ("$($b.id)" -notin @(@($t.ranked.($b.slot)) | ForEach-Object { "$($_.id)" })) { $errs.Add("${where}: BiS $(& $itemName $n $b.id) is not in the $($b.slot) list") } }
                if ($ot) { foreach ($b in @($ot.bis)) { if ($b -and -not @($t.bis | Where-Object { $_ -and $_.slot -eq $b.slot }).Count) { $errs.Add("${where}: no BiS for $($b.slot) any more") } } }
                # the change report (Alliance only for specs whose Horde lists are the same: counted once)
                if (-not $ot) { continue }
                $slots = @(@($t.bis | ForEach-Object { $_.slot }) + @($ot.bis | ForEach-Object { $_.slot }) | Where-Object { $_ } | Sort-Object -Unique)
                foreach ($slot in $slots) {
                    $nb = @($t.bis | Where-Object { $_ -and $_.slot -eq $slot } | ForEach-Object { "$($_.id)" } | Sort-Object)
                    $ob = @($ot.bis | Where-Object { $_ -and $_.slot -eq $slot } | ForEach-Object { "$($_.id)" } | Sort-Object)
                    if (($nb -join ',') -eq ($ob -join ',')) { continue }
                    $in = @($nb | Where-Object { $_ -notin $ob } | ForEach-Object { & $itemName $n $_ })
                    $gone = @($ob | Where-Object { $_ -notin $nb } | ForEach-Object { & $itemName $o $_ })
                    $line = "  {0,-28} {1,-9} {2,-10} {3}" -f $k, $t.name, $slot, ((@($in | ForEach-Object { "+ $_" }) + @($gone | ForEach-Object { "- $_" })) -join '   ')
                    $key = "$k|$($t.name)|$slot|$($in -join ',')|$($gone -join ',')"
                    if (-not $checked["chg:$key"]) { $checked["chg:$key"] = 1; $changes++; $changeLines.Add($line + $(if ($fac -eq 'Horde') { '  (Horde)' })) }
                }
            }
        }
    }
}

# 2. sources against Forever Leveling BiS's, for every listed item
if (-not $Flb) { $Flb = Join-Path $PSScriptRoot 'flb-items.json' }
$fi = $null; try { $fi = [IO.File]::ReadAllText($Flb, [Text.Encoding]::UTF8) | ConvertFrom-Json } catch { $errs.Add("Forever Leveling BiS's items do not read ($Flb): $($_.Exception.Message)") }
$exFile = Join-Path $PSScriptRoot 'source-exceptions.json'
$ex = $(if (Test-Path $exFile) { [IO.File]::ReadAllText($exFile, [Text.Encoding]::UTF8) | ConvertFrom-Json } else { $null })
# the boss Wowhead's item tooltip names ("Dropped by:", the hover box on the page): kept in the library as the drop
# source tagged 'wowhead'. It has been right every time (user 2026-12-17), so the site must show that boss.
$libFile = Join-Path (Split-Path $PSScriptRoot) 'data\library.json'
$lib = $null; try { $lib = [IO.File]::ReadAllText($libFile, [Text.Encoding]::UTF8) | ConvertFrom-Json } catch { $errs.Add("the library does not read ($libFile): $($_.Exception.Message)") }
# a class's lists must not hold another class's gear: the set bonuses its hit bar counts are only its own
if ($n -and $lib) {
    foreach ($k in @($n.specs.PSObject.Properties.Name)) { $cls = "$($n.specs.$k.cls)"
        foreach ($hs in @($n.specs.$k.hitSets)) { foreach ($i in @($hs.items)) { $c = "$($lib.items."$i".classes)"
            if ($c -and $c -notmatch "\b$cls\b") { $errs.Add("set bonus: $k counts $(& $itemName $n $i) ($i), an item for $c only"); break } } } }
}
# the boss roster (data/bosses.json): which dungeon / raid each named boss is in. The build trusts it, so it must read.
$rosterFile = Join-Path (Split-Path $PSScriptRoot) 'data\bosses.json'
$roster = @{}
try { $rj = [IO.File]::ReadAllText($rosterFile, [Text.Encoding]::UTF8) | ConvertFrom-Json
      foreach ($p in $rj.instances.PSObject.Properties) { foreach ($b in @($p.Value.bosses)) { if ($roster.ContainsKey($b.ToLower())) { $errs.Add("boss roster: $b is listed twice") }; $roster[$b.ToLower()] = $p.Name } }
      foreach ($a in $rj.aliases.PSObject.Properties) { if ($roster.ContainsKey($a.Value.ToLower())) { $roster[$a.Name.ToLower()] = $roster[$a.Value.ToLower()] } else { $errs.Add("boss roster: alias $($a.Name) points at $($a.Value), which is not listed") } } }
catch { $errs.Add("the boss roster does not read ($rosterFile): $($_.Exception.Message)") }
$srcProblems = 0
if ($n -and $fi -and $lib) {
    # its dungeon / raid names as the site's (lib.ps1 ConvertTo-SiteInstance), compared without spaces and punctuation;
    # a site name that is the whole of a multi-wing place (Dire Maul, Stratholme) matches any of its wings
    $place = { param([string]$z) if ($z -match '^(.+): (Upper|Lower)$') { $z = "$($Matches[2]) $($Matches[1])" } elseif ($z -match '^(.+): (.+)$') { $z = "$($Matches[1]) $($Matches[2])" }
        if ($z -eq "The Temple of Atal'Hakkar") { $z = 'Sunken Temple' }; if ($z -eq 'Stratholme Live') { $z = 'Stratholme Living' }; ($z.ToLower() -replace '[^a-z]', '') }
    $samePlace = { param($a, $b) $a -and $b -and ($a -eq $b -or $a.Contains($b) -or $b.Contains($a)) }
    # one boss under two names: it changes form in the fight (Dathrohan), or gives the chest the addon names (Mizzle the
    # Crafty: the Gordok Tribute; Jarien and Sothos: their Heirlooms), or Wowhead names it otherwise (NPC 8440). A shorter name the other starts with is the same boss (Kathris / Kathris the Haunted).
    $bossAlias = @{ 'Grand Crusader Dathrohan' = 'Balnazzar'; 'Mizzle the Crafty' = 'Gordok Tribute'; 'Jarien and Sothos' = "Sothos and Jarien's Heirlooms"; 'Shade of Hakkar' = 'Avatar of Hakkar' }
    $boss = { param([string]$b) $(if ($bossAlias.ContainsKey($b)) { $bossAlias[$b] } else { $b }).ToLower() -replace '[^a-z ]', '' }
    $sameBoss = { param($a, $b) $a -and $b -and ($a -eq $b -or $a.StartsWith("$b ") -or $b.StartsWith("$a ")) }
    # an id shown with the name of another item (the game gave the id to something else, the library kept the old name)
    $plain = { param($t) "$t".ToLower() -replace '[^a-z0-9]', '' }; $flbNames = @{}
    foreach ($p in $fi.items.PSObject.Properties) { $flbNames[(& $plain $p.Value.name)] = $p.Name }
    foreach ($id in @($checked.Keys | Where-Object { $_ -notlike 'chg:*' })) {
        $f1 = $fi.items.$id; $n1 = & $plain $n.items.$id.name
        if ($f1 -and $n1 -and $n1 -ne (& $plain $f1.name) -and $flbNames.ContainsKey($n1)) { $errs.Add("name: $($n.items.$id.name) ($id) is $($f1.name) in Forever Leveling BiS") } }
    foreach ($id in @($checked.Keys | Where-Object { $_ -notlike 'chg:*' })) {
        $it = $n.items.$id; $s = $it.src; if (-not $it -or -not $s -or $s.type -in 'tier1', 'upgrade') { continue }
        $x = $(if ($ex) { $ex.$id } else { $null })
        if ($x -and "$($x.instance)" -eq "$($s.instance)" -and "$($x.boss)" -eq "$($s.boss)") { continue }   # reviewed: the site is right there
        $drops = @(@($fi.items.$id.src) | Where-Object { $_ -and $_.t -eq 'drop' })
        $fPlaces = @($drops | Where-Object { $_.zn } | ForEach-Object { & $place $_.zn } | Sort-Object -Unique)
        $fBosses = @($drops | Where-Object { $_.nm -and $_.nm -notin 'Trash', 'Unknown boss' } | ForEach-Object { & $boss $_.nm } | Sort-Object -Unique)
        $fSays = (@($drops | Where-Object { $_.zn } | ForEach-Object { "$(if ($_.nm) { $_.nm } else { '?' }) in $($_.zn)" } | Sort-Object -Unique) -join ', ')
        $sSays = "$($s.label)$(if ($s.instance -and "$($s.label)" -notmatch [regex]::Escape($s.instance)) { " ($($s.instance))" })"
        $name = "$($it.name) ($id)"; $why = $null
        $hv = @(@($lib.items.$id.sources) | Where-Object { $_ -and $_.type -eq 'drop' -and @($_.by) -contains 'wowhead' -and $_.npc }) | Select-Object -First 1
        $sBosses = @(@($s.boss) + @(@($s.also) | ForEach-Object { $_.boss }) | Where-Object { $_ } | ForEach-Object { & $boss $_ })
        $hoverShown = $hv -and @($sBosses | Where-Object { & $sameBoss $_ (& $boss $hv.npc) }).Count
        # a tradeable item the named mob drops under 1% of the time is a real world drop (lib.ps1 does the same)
        $hoverWorld = $hv -and $it.bind -ne 'BoP' -and $null -ne $hv.chance -and [double]$hv.chance -lt 1
        if ($it.bind -eq 'BoP' -and "$($s.label)" -match 'Auction House') { $why = "soulbound, but shown as $($s.label)" }
        elseif ($hv -and -not $hoverShown -and $s.type -in 'dungeon', 'raid', 'rare', 'world' -and -not ($s.type -eq 'world' -and $hoverWorld)) { $why = "shown as $sSays; Wowhead's hover says Dropped by: $($hv.npc)" }
        # a boss on the roster shown anywhere else
        elseif (($w = @(@($s) + @($s.also) | Where-Object { $_ -and $_.boss -and $_.instance -and $roster.ContainsKey("$($_.boss)".ToLower()) -and $roster["$($_.boss)".ToLower()] -ne $_.instance }) | Select-Object -First 1)) {
            $why = "shown in $($w.instance), but the boss roster (data/bosses.json) puts $($w.boss) in $($roster["$($w.boss)".ToLower()])" }
        # a drop whose place nobody knows - most likely a new boss (Valdrus Blackthorne, 2026-12-11)
        elseif (($s.type -eq 'rare' -and "$($s.label)" -notmatch '\(') -or ($s.type -eq 'world' -and $it.bind -eq 'BoP')) {
            $why = "drops from $(if ($s.boss) { $s.boss } else { 'a mob' }), but where that is is unknown: if it is a dungeon / raid boss, add it to data/bosses.json" }
        elseif ("$($s.label) $($s.boss)" -match 'not named yet' -and $fBosses.Count) { $why = "shows 'boss not named yet'; Forever Leveling BiS: $fSays" }
        elseif ($fPlaces.Count -and ($s.type -eq 'rare' -or ($s.type -eq 'world' -and $it.bind -eq 'BoP'))) { $why = "shown as $sSays; Forever Leveling BiS: $fSays" }
        elseif ($fPlaces.Count -and $s.type -in 'dungeon', 'raid') {
            $sPlaces = @(@($s.instance) + @(@($s.also) | ForEach-Object { $_.instance }) | Where-Object { $_ } | ForEach-Object { & $place $_ })
            if (-not @($sPlaces | Where-Object { $sp = $_; @($fPlaces | Where-Object { & $samePlace $sp $_ }).Count }).Count) { $why = "shown in $sSays; Forever Leveling BiS: $fSays" }
            elseif ($fBosses.Count -and -not $hoverShown -and -not @($sBosses | Where-Object { $sb = $_; @($fBosses | Where-Object { & $sameBoss $sb $_ }).Count }).Count) { $why = "shown as dropped by $($s.boss); Forever Leveling BiS: $fSays" }
        }
        if ($why) { $errs.Add("source: $name $why"); $srcProblems++ }
    }
}

$out.Insert(0, "Lists check  $(Get-Date -Format 'yyyy-MM-dd HH:mm')")
if ($errs.Count) { $out.Add(''); $out.Add("PROBLEMS ($($errs.Count)) - not safe to publish:"); $errs | Select-Object -First 60 | ForEach-Object { $out.Add("  $_") }; if ($errs.Count -gt 60) { $out.Add("  ... and $($errs.Count - 60) more") } }
else { $out.Add('No problems: every spec, faction, tier and slot is there, every item has a source, and the sources agree with Wowhead''s hover boss and Forever Leveling BiS.') }
$out.Add(''); $out.Add("BiS changes: $changes$(if ($changes -gt $MaxChanges) { " (more than $MaxChanges - worth a look before publishing)" })")
$changeLines | ForEach-Object { $out.Add($_) }
if ($Report) { [IO.File]::WriteAllLines($Report, $out, (New-Object Text.UTF8Encoding($false))) }
$out
exit $(if ($errs.Count -and $errs.Count -eq $fetchErrs) { 5 } elseif ($errs.Count) { 1 } elseif ($changes -gt $MaxChanges) { 3 } else { 0 })
