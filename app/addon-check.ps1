# Checks a built in-game addon before it is released: its own files are run outside the game (flb-check\addon.lua: every
# spec, faction, phase, a few hit targets, a hidden item) and every list, its points, the weapon setups' totals and the
# item names have to be the ones the site shows (data\data.js); the zip has to hold exactly the addon's files and the
# version has to be the same everywhere. Exit code 0: fine, 1: something differs (listed). Keep this file ASCII-only.
param([string]$Repo = (Split-Path $PSScriptRoot -Parent))
$ErrorActionPreference = 'Stop'; $inv = [Globalization.CultureInfo]::InvariantCulture; $enc = New-Object Text.UTF8Encoding($false)
$dir = Join-Path $Repo 'addon\WowForeverBiS'; $bad = New-Object System.Collections.ArrayList
$tmp = Join-Path ([IO.Path]::GetTempPath()) "addon-check-$PID.txt"
$lua = Join-Path (Split-Path $PSScriptRoot -Parent) 'tools\lua51\lua5.1.exe'
$ErrorActionPreference = 'Continue'; $said = & $lua (Join-Path $PSScriptRoot 'flb-check\addon.lua') $dir $tmp 2>&1; $code = $LASTEXITCODE; $ErrorActionPreference = 'Stop'
if ($code) { Write-Host "ADDON CHECK FAILED: the addon's own code stopped: $said"; exit 1 }
$got = @{}; foreach ($l in [IO.File]::ReadAllLines($tmp, $enc)) { $i = $l.LastIndexOf('|'); $got[$l.Substring(0, $i)] = $l.Substring($i + 1) }
Remove-Item $tmp -Confirm:$false

# what the site shows
$D = ([IO.File]::ReadAllText((Join-Path $Repo 'data\data.js'), [Text.Encoding]::UTF8) -replace '^\s*window\.BIS_DATA\s*=\s*', '' -replace ';\s*$', '') | ConvertFrom-Json
$want = @{}; $lists = 0
foreach ($sp in $D.specs.PSObject.Properties) { foreach ($fac in $sp.Value.fac.PSObject.Properties) { foreach ($t in @($fac.Value.tiers)) {
    if (-not @($t.bis).Count -or -not $t.ranked) { continue }
    foreach ($pvp in 'off', 'on') {
        $k = "$($sp.Name)|$($fac.Name)|$($t.name)|$pvp"; $p = $(if ($pvp -eq 'on') { $t.pvp })
        foreach ($s in $t.ranked.PSObject.Properties) {
            $l = $(if ($p -and $p.slots -and $p.slots.($s.Name)) { $p.slots.($s.Name) } else { $s.Value })
            $a = foreach ($e in @($l)) { if (-not $e -or $e.po -or ($null -ne $e.st -and [double]$e.st -le 0)) { continue }
                "$($e.id):" + $(if ($null -eq $e.st) { '-1.0' } else { ([double]$e.st).ToString('0.0', $inv) }) }
            if ($a) { $want["list|$k|$($s.Name)"] = @($a) -join ','; $lists++ }
        }
        foreach ($x in @($(if ($p -and $p.setups) { $p.setups } else { $t.setups }))) { if ($x) {
            $want["setup|$k|$($x.key)"] = ([double]$x.total).ToString('0.0', $inv) + ':' + $(if ($x.u) { [double]$x.u } else { 1.0 }).ToString('0.0000', $inv) } }
    }
} } }
foreach ($k in $want.Keys) { if ($got[$k] -cne $want[$k]) { [void]$bad.Add("$k differs from the site") } }
foreach ($k in $got.Keys) {
    if ($k -like 'item|*') { $n = "$($D.items.($k.Substring(5)).name)"; if (-not $n -or $got[$k] -cne $n) { [void]$bad.Add("$k is '$($got[$k])', on the site '$n'") } }
    elseif ($k -ne 'version' -and -not $want.ContainsKey($k)) { [void]$bad.Add("$k is not on the site") }
}

# the version and the zip
$ver = "$(([IO.File]::ReadAllText((Join-Path $Repo 'addon\version.json')) | ConvertFrom-Json).version)"
$toc = [regex]::Match([IO.File]::ReadAllText((Join-Path $dir 'WowForeverBiS.toc')), '(?m)^## Version:\s*(\S+)').Groups[1].Value
$js = [IO.File]::ReadAllText((Join-Path $Repo 'data\addon-version.js'))
if ($got['version'] -ne $ver -or $toc -ne $ver -or $js -notlike "*`"$ver`"*" -or $js -notlike "*`"WowForeverBiS-$ver.zip`"*") { [void]$bad.Add("the version is not $ver everywhere") }
Add-Type -AssemblyName System.IO.Compression.FileSystem
$zipFile = Join-Path $Repo "addon\WowForeverBiS-$ver.zip"
if (-not (Test-Path $zipFile)) { [void]$bad.Add("no zip for $ver") } else {
    $zip = [IO.Compression.ZipFile]::OpenRead($zipFile)
    try {
        $files = @(Get-ChildItem $dir -Recurse -File); if ($zip.Entries.Count -ne $files.Count) { [void]$bad.Add("the zip holds $($zip.Entries.Count) files, the addon has $($files.Count)") }
        foreach ($f in $files) { $en = $zip.GetEntry('WowForeverBiS' + ($f.FullName.Substring((Resolve-Path $dir).Path.Length) -replace '\\', '/'))
            if (-not $en) { [void]$bad.Add("$($f.Name) is not in the zip"); continue }
            $ms = New-Object IO.MemoryStream; $r = $en.Open(); try { $r.CopyTo($ms) } finally { $r.Dispose() }
            if ([Convert]::ToBase64String($ms.ToArray()) -ne [Convert]::ToBase64String([IO.File]::ReadAllBytes($f.FullName))) { [void]$bad.Add("$($f.Name) in the zip is another one") } }
    } finally { $zip.Dispose() }
}
if (@($D.specs.PSObject.Properties).Count -lt 25 -or $lists -lt 3000) { [void]$bad.Add("only $lists lists on the site") }
if ($bad.Count) { Write-Host "ADDON CHECK FAILED ($($bad.Count)):"; $bad | Sort-Object | Select-Object -First 25 | ForEach-Object { Write-Host "  $_" }; exit 1 }
Write-Host "Addon $ver is fine: $said built, $lists lists the same as the site's."; exit 0
