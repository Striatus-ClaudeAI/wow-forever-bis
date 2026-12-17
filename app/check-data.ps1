# Checks a freshly built data\data.js before it is published, against the one published now (git HEAD):
#   1. sanity (an error stops the publish): every spec, faction and tier still there, no slot that had items now
#      empty, every listed item known with a real source (no "Other"), every BiS pick also in its slot's list
#   2. a change report: per spec, tier and slot, which BiS items came in and which went out
# Exit code: 0 = fine, 1 = an error (do not publish), 3 = fine but more BiS changes than -MaxChanges (worth a look),
# 5 = the only problem: a guide or Wowhead could not be read this time (try again later).
# Used by addon-update.ps1 (the hourly Forever Leveling BiS import) and the daily GitHub job (.github/workflows/update.yml).
#   powershell -File app\check-data.ps1 [-Old <file>] [-New data\data.js] [-Report <file>] [-MaxChanges 30]
param([string]$Old = '', [string]$New = '', [string]$Report = '', [int]$MaxChanges = 30)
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

$out.Insert(0, "Lists check  $(Get-Date -Format 'yyyy-MM-dd HH:mm')")
if ($errs.Count) { $out.Add(''); $out.Add("PROBLEMS ($($errs.Count)) - not safe to publish:"); $errs | Select-Object -First 60 | ForEach-Object { $out.Add("  $_") }; if ($errs.Count -gt 60) { $out.Add("  ... and $($errs.Count - 60) more") } }
else { $out.Add('No problems: every spec, faction, tier and slot is there, every item has a source.') }
$out.Add(''); $out.Add("BiS changes: $changes$(if ($changes -gt $MaxChanges) { " (more than $MaxChanges - worth a look before publishing)" })")
$changeLines | ForEach-Object { $out.Add($_) }
if ($Report) { [IO.File]::WriteAllLines($Report, $out, (New-Object Text.UTF8Encoding($false))) }
$out
exit $(if ($errs.Count -and $errs.Count -eq $fetchErrs) { 5 } elseif ($errs.Count) { 1 } elseif ($changes -gt $MaxChanges) { 3 } else { 0 })
