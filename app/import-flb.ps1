# Reads the installed "Forever Leveling BiS" addon (by Thunder, used with the author's permission) and saves its
# level 60 stat weights and set bonus values to app/flb-weights.json, which fetch.ps1 uses to order the lists.
# Run it by hand after updating the addon:  powershell -ExecutionPolicy Bypass -File app\import-flb.ps1
param([string]$AddOn = 'E:\World of Warcraft\_forever_\Interface\AddOns\ForeverLevelingBiS')
$ErrorActionPreference = 'Stop'
$out = Join-Path $PSScriptRoot 'flb-weights.json'
$toc = Get-Content (Join-Path $AddOn 'ForeverLevelingBiS.toc')
$version = (($toc | Where-Object { $_ -match '^## Version:' }) -replace '^## Version:\s*', '').Trim()

function Read-Pairs([string]$s) {
    $h = [ordered]@{}
    foreach ($m in [regex]::Matches($s, '(\w+)\s*=\s*(-?[\d.]+)')) { $h[$m.Groups[1].Value] = [double]$m.Groups[2].Value }
    return $h
}

# 1. the model's level 60 row per spec (default weapon setup)
$specs = [ordered]@{}; $caps = [ordered]@{}; $cls = ''; $spec = ''; $inSetups = $false
foreach ($line in [IO.File]::ReadAllLines((Join-Path $AddOn 'Data\ModelWeights.lua'))) {
    if ($line -match '^    ([A-Z]+) = \{') { $cls = $Matches[1]; $specs[$cls] = [ordered]@{}; $caps[$cls] = [ordered]@{}; continue }
    if ($line -match '^        (\w+) = \{ source') { $spec = $Matches[1]; $inSetups = $false; continue }
    if ($line -match 'setups = \{') { $inSetups = $true; continue }
    if ($inSetups -or -not $spec -or $line -notmatch 'upTo = 60\b') { continue }
    if ($specs[$cls].Contains($spec)) { continue }
    $w = Read-Pairs ([regex]::Match($line, 'stats = \{([^}]*)\}').Groups[1].Value)
    $ref = Read-Pairs ([regex]::Match($line, 'speedRef = \{([^}]*)\}').Groups[1].Value)
    foreach ($k in @($ref.Keys)) { $w[$k + 'Ref'] = $ref[$k] }
    $specs[$cls][$spec] = $w
    $hc = [regex]::Match($line, 'hitCaps = \{([^}]*)\}'); if ($hc.Success) { $caps[$cls][$spec] = @([regex]::Matches($hc.Groups[1].Value, '"(\w+)"') | ForEach-Object { $_.Groups[1].Value }) }
}

# 2. +1% crit / hit when the model row has none (the addon's level 60 defaults)
$wt = [IO.File]::ReadAllText((Join-Path $AddOn 'Weights.lua'))
foreach ($key in 'critPct', 'hitPct') {
    $tbl = [regex]::Match($wt, '(?s)local ' + $(if ($key -eq 'critPct') { 'CRIT_PCT' } else { 'HIT_PCT' }) + ' = \{(.*?)\n\}').Groups[1].Value
    foreach ($m in [regex]::Matches($tbl, '([A-Z]+)\s*=\s*\{([^}]*)\}')) {
        $c = $m.Groups[1].Value; $d = Read-Pairs $m.Groups[2].Value
        foreach ($s in $d.Keys) { if ($specs[$c] -and $specs[$c][$s] -and -not $specs[$c][$s].Contains($key)) { $specs[$c][$s][$key] = $d[$s] } }
    }
}

# 2b. hit caps (total hit per kind) and a level 60 build's hit from talents before gear (Hit.lua)
$hit = [IO.File]::ReadAllText((Join-Path $AddOn 'Hit.lua'))
$capVal = Read-Pairs ([regex]::Match($hit, 'ns\.HIT_CAPS = \{([^}]*)\}').Groups[1].Value)
$baseHit = [ordered]@{}
$tb = [regex]::Match($hit, '(?s)local TEMPLATE_HIT = \{(.*?)\n\}').Groups[1].Value
foreach ($m in [regex]::Matches($tb, '(?s)([A-Z]+) = \{(.*?)\},\s*(?=[A-Z]+ = |--|$)')) {
    $baseHit[$m.Groups[1].Value] = [ordered]@{}
    foreach ($sm in [regex]::Matches($m.Groups[2].Value, '(\w+) = \{([^}]*)\}')) { $baseHit[$m.Groups[1].Value][$sm.Groups[1].Value] = Read-Pairs $sm.Groups[2].Value }
}

# 3. set bonuses: per set its items and, per class / spec, the stats each piece count gives
$sets = @()
$sb = [IO.File]::ReadAllText((Join-Path $AddOn 'Data\SetBonuses.lua'))
foreach ($m in [regex]::Matches($sb, '(?s)\["([^"]+)"\] = \{ id = (\d+), size = (\d+), items = \{([^}]*)\}, values = \{(.*?)\n    \} \}')) {
    $vals = [ordered]@{}
    foreach ($cm in [regex]::Matches($m.Groups[5].Value, '(?m)^\s+([A-Z]+) = \{(.*)\},?\s*$')) {
        $c = $cm.Groups[1].Value; $vals[$c] = [ordered]@{}
        foreach ($sm in [regex]::Matches($cm.Groups[2].Value, '(\w+) = \{((?:\s*\[\d+\] = \{[^}]*\},?)+)\s*\}')) {
            $tiers = [ordered]@{}
            foreach ($tm in [regex]::Matches($sm.Groups[2].Value, '\[(\d+)\] = \{([^}]*)\}')) { $tiers[$tm.Groups[1].Value] = Read-Pairs $tm.Groups[2].Value }
            $vals[$c][$sm.Groups[1].Value] = $tiers
        }
    }
    $sets += [ordered]@{ name = $m.Groups[1].Value; items = @([regex]::Matches($m.Groups[4].Value, '\d+') | ForEach-Object { [int]$_.Value }); values = $vals }
}

$n = 0; foreach ($c in $specs.Keys) { $n += $specs[$c].Count }
if ($n -lt 27 -or $sets.Count -lt 20) { throw "Read only $n specs and $($sets.Count) sets - the addon's files changed; not saving." }
$doc = [ordered]@{ source = "Forever Leveling BiS $version by Thunder (curseforge.com/wow/addons/forever-leveling-bis), used with permission"
                   imported = (Get-Date).ToString('yyyy-MM-dd'); specs = $specs; hitCaps = $caps; capValues = $capVal; baseHit = $baseHit; sets = $sets }
[IO.File]::WriteAllText($out, ($doc | ConvertTo-Json -Depth 8 -Compress), (New-Object Text.UTF8Encoding $false))
Write-Host "Saved $n specs and $($sets.Count) sets from Forever Leveling BiS $version to $out"
