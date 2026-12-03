# Rebuilds data\library.json from scratch for every item in the cached guides and
# writes data\verification-report.txt. Run:  powershell -ExecutionPolicy Bypass -File app\verify.ps1
param([switch]$KeepExisting)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'lib.ps1')

$lib = if ($KeepExisting) { Get-Library } else { New-Library }
$req = @(); $have = @{}
# every cached Icy Veins gear page (all gear sets on pages with several) and every Method page
foreach ($f in Get-ChildItem $CacheDir -Filter 'iv-*.html') {
    $html = Read-Text $f.FullName
    for ($set = 0; $set -lt 4; $set++) {
        $g = Parse-IcyVeins $html $set
        if (-not @($g.tabs).Count -and $set -gt 0) { break }
        foreach ($r in (Get-GuideRequests $g)) { if (-not $have.ContainsKey("$($r.id)")) { $have["$($r.id)"] = 1; $req += $r } }
    }
}
$methods = @()
foreach ($f in Get-ChildItem $CacheDir -Filter 'method-*.html') {
    $mg = Parse-Method (Read-Text $f.FullName); $methods += $mg
    foreach ($r in (Get-MethodRequests $mg $have)) { $req += $r; $have["$($r.id)"] = 1 }
}Update-Library $lib $req -Force:(-not $KeepExisting) | Out-Null
Apply-Overrides $lib
foreach ($mg in $methods) { Apply-MethodHints $lib $mg }
Save-Json $LibFile $lib -Pretty

# ---- human-readable report
$o = New-Object System.Collections.Generic.List[string]
$o.Add("Verification report  $(Get-Date -Format 'yyyy-MM-dd HH:mm')")
$o.Add('Sources: Wowhead (Forever) tooltips, Icy Veins Forever database, Warcraft Wiki (Classic), the guide text')
$o.Add('')
$o.Add('== NPCs / bosses')
foreach ($k in $lib.npcs.Keys) { $n = $lib.npcs[$k]
    $o.Add(('{0,-10} {1,-30} {2,-28} {3}' -f $n.status, $n.name, $n.instance, (($n.evidence.Keys | ForEach-Object { "$_=$($n.evidence[$_])" }) -join ' | ')))
    foreach ($x in @($n.notes)) { if ($x) { $o.Add("           ! $x") } } }
$o.Add(''); $o.Add('== Quests')
foreach ($k in $lib.quests.Keys) { $q = $lib.quests[$k]
    $o.Add(('{0,-10} {1,-30} {2,-10} {3,-24} {4}' -f $q.status, $q.name, $q.faction, $q.instance, (($q.evidence.Keys | ForEach-Object { "$_=$($q.evidence[$_])" }) -join ' | ')))
    foreach ($x in @($q.notes)) { if ($x) { $o.Add("           ! $x") } } }
$o.Add(''); $o.Add('== Items')
foreach ($k in $lib.items.Keys) { $i = $lib.items[$k]
    $src = (@($i.sources) | Select-Object -First 3 | ForEach-Object { $x = $_; switch ($x.type) { 'drop' { "drop:$($x.npc) $($x.chance)% [$(@($x.by) -join '+')]" } 'quest' { "quest:$($x.quest)" } 'vendor' { "vendor:$($x.npc)" } 'craft' { "craft:$($x.profession)" } 'rep' { "rep:$($x.faction) $($x.standing)" } default { $x.type } } }) -join '; '
    $rs = Resolve-ItemSource $lib $k ''
    $src = "=> $($rs.type) $($rs.instance) $($rs.label) $(if($rs.chance){"$($rs.chance)%"}) $(if($rs.faction){"[$($rs.faction)]"}) $(if($rs.seasonal){"{SEASONAL: $($rs.seasonal)}"}) $(if($rs.needs){"needs: $(@($rs.needs) -join ", ")"}) || $src"
    $o.Add(('{0,-9} {1,-7} {2,-34} {3}' -f $i.status, $k, $i.name, $src))
    foreach ($c in @($i.checks)) { if ($c) { $o.Add("           ! [$($c.s)] $($c.t)") } } }
Write-Text (Join-Path $DataDir 'verification-report.txt') ($o -join "`r`n")
Write-Host "Library: $($lib.items.Count) items, $($lib.npcs.Count) npcs, $($lib.quests.Count) quests. Report: data\verification-report.txt"

