# Wowhead stat guard (user 2026-12-16: "How can we guard against Forever Leveling BiS not being updated? WoWhead is the
# most likely to be updated according to item stats"). Forever Leveling BiS can lag behind item changes in the game
# (v1.17.0 still had the pre-buff Hyjal raid stats). So:
#   * every item the ranking can use is read from its Wowhead Forever tooltip in rotation: raid items every run, the
#     others once a week (a few hundred a run); the stats are kept in data/wowhead-stats.json,
#   * the first read of an item is its baseline. When Wowhead's stats CHANGE later and Forever Leveling BiS still has
#     the stats it had then (a fingerprint, fh), the ranking uses Wowhead's (only the stats both read the same way -
#     $WhStatMap; Forever Leveling BiS's effects, resistances etc. stay) and the item says so. A plain difference is
#     not enough: the tooltip reader misses some lines, and Wowhead can be the one behind (T1 / Justice on 12-16),
#   * once Forever Leveling BiS changes that item (has the new stats, or others), its own stats count again.
# Dot-source after lib.ps1 and flb-rank.ps1 (needs Get-Texts, Parse-WhStats and $FlbI). ASCII only.

$WhStatsFile = Join-Path (Split-Path $PSScriptRoot -Parent) 'data\wowhead-stats.json'
# Wowhead tooltip stat (Parse-WhStats) -> Forever Leveling BiS stat. SpellDmg / Healing are done apart (splpwr is both).
# Left out: shield block value and armor with bonus armor (Forever Leveling BiS counts them its own way), defense.
$WhStatMap = [ordered]@{ Str = 'str'; Agi = 'agi'; Sta = 'sta'; Int = 'int'; Spi = 'spi'; Armor = 'armor'; Crit = 'critPct'; Hit = 'hitPct'
    AP = 'atkpwr'; RAP = 'rgdatkpwr'; Pierce = 'splpen'; MP5 = 'manargn'; Dodge = 'dodgePct'; Parry = 'parryPct'; Block = 'blockPct'
    Expertise = 'expPct'; Haste = 'hastePct'; ShadowDmg = 'shasplpwr'; FireDmg = 'firsplpwr'; FrostDmg = 'frosplpwr'; HolyDmg = 'holsplpwr'
    ArcaneDmg = 'arcsplpwr'; NatureDmg = 'natsplpwr' }
$WhFlbKeys = @(@($WhStatMap.Values) + 'splpwr', 'spldmg', 'splheal')
$WhPctKeys = @('critPct', 'hitPct', 'dodgePct', 'parryPct', 'blockPct', 'expPct', 'hastePct')

# a tooltip's stats as Forever Leveling BiS stats, or $null when it can't be read
function Convert-WhStats([string]$json) {
    $sv = Parse-WhStats $json; if (-not $sv) { return $null }
    $o = [ordered]@{}
    foreach ($k in $sv.s.Keys) { if ($WhStatMap.Contains($k)) { $o[$WhStatMap[$k]] = [double]$sv.s[$k] } }
    $d = [double]$sv.s['SpellDmg']; $h = [double]$sv.s['Healing']
    if ($d -and $d -eq $h) { $o.splpwr = $d } else { if ($d) { $o.spldmg = $d }; if ($h) { $o.splheal = $h } }
    return $o
}

# the stats that differ: Forever Leveling BiS stat -> @(theirs, Wowhead's); empty when they agree
function Get-WhDiff($flbStats, $wh) {
    $out = [ordered]@{}
    $hasBonus = $flbStats -and $flbStats.armorbonus
    foreach ($k in $WhFlbKeys) {
        if ($k -eq 'armor' -and $hasBonus) { continue }
        $a = [double]$(if ($flbStats) { $flbStats.$k }); $b = [double]$wh[$k]
        $tol = $(if ($WhPctKeys -contains $k) { 0.15 } else { 0.5 })   # Wowhead rounds percentages to 1 decimal
        if ([Math]::Abs($a - $b) -gt $tol) { $out[$k] = @($a, $b) }
    }
    return $out
}

# Forever Leveling BiS's stats for the guard's stats, as one string (to see whether it changed the item)
function Get-FlbStatPrint($it) {
    $p = @(foreach ($k in ($WhFlbKeys | Sort-Object)) { $v = [double]$(if ($it -and $it.stats) { $it.stats.$k }); if ($v) { "$k=$v" } })
    return ($p -join ';')
}

# the boss the tooltips read this run name ("Dropped by: X", "Drop Chance: n%"): item id -> @(boss, chance)
$WhDrops = @{}
function Add-WhDrop([string]$id, [string]$json) {
    $tt = "$(($json | ConvertFrom-Json).tooltip)"; $m = [regex]::Match($tt, 'Dropped by: ([^<]+)'); if (-not $m.Success) { return }
    $c = [regex]::Match($tt, 'Drop Chance: ([\d.]+)%')
    $WhDrops[$id] = @([Net.WebUtility]::HtmlDecode($m.Groups[1].Value).Trim(), $(if ($c.Success) { [double]$c.Groups[1].Value } else { $null }))
}
# a drop the library has from another source, looked up before Wowhead's hover named a boss, gets Wowhead as a source too once the
# hover names the same boss: the hover decides (user 2026-12-17), and without it check-data.ps1 holds an update when Forever
# Leveling BiS says another boss (Astraea's Promise, 2027-01-02). Returns how many
function Update-HoverDrops($lib) {
    $n = 0
    foreach ($k in $WhDrops.Keys) {
        if (-not $lib.items.Contains($k)) { continue }
        foreach ($d in @($lib.items[$k].sources | Where-Object { $_ -and $_.type -eq 'drop' -and $_.npc -eq $WhDrops[$k][0] -and @($_.by) -notcontains 'wowhead' })) {
            $d['by'] = @(@($d.by) + 'wowhead'); $d['whChance'] = $WhDrops[$k][1]; $n++ }
    }
    return $n
}

# reads the tooltips due this run into data/wowhead-stats.json; returns how many were read
function Update-WhStats([int]$Budget = 600, [scriptblock]$Log = { param($m) Write-Host $m }) {
    if (-not $FlbI) { return 0 }
    $store = [ordered]@{}
    if (Test-Path $WhStatsFile) { $j = [IO.File]::ReadAllText($WhStatsFile) | ConvertFrom-Json; foreach ($p in $j.PSObject.Properties) { $store[$p.Name] = $p.Value } }
    $today = Get-Date; $raid = @(); $rest = @()
    foreach ($p in $FlbI.items.PSObject.Properties) {
        $it = $p.Value; if ($it.rand) { continue }
        $e = $store[$p.Name]; $age = $(if ($e -and $e.ck) { ($today - [datetime]$e.ck).TotalDays } else { 999 })
        $isRaid = @(@($it.src) | Where-Object { $_ -and $_.raid }).Count -gt 0
        if ($isRaid -and $age -ge 0.5) { $raid += , @($p.Name, $age) } elseif ($age -ge 7) { $rest += , @($p.Name, $age) }
    }
    $due = @($raid | ForEach-Object { $_[0] }) + @($rest | Sort-Object { - $_[1] } | Select-Object -First ([Math]::Max(0, $Budget - $raid.Count)) | ForEach-Object { $_[0] })
    if (-not $due.Count) { return 0 }
    & $Log "  Wowhead stat check: reading $($due.Count) tooltip(s) ($($raid.Count) raid)..."
    $u = @{}; foreach ($k in $due) { $u[$k] = "https://nether.wowhead.com/forever/tooltip/item/$k" }
    $pages = Get-Texts $u; $n = 0; $stamp = $today.ToString('yyyy-MM-dd HH:mm')
    foreach ($k in $due) {
        $pg = $pages[$k]; if (-not $pg) { continue }
        try { $nm = ($pg | ConvertFrom-Json).name } catch { continue }
        if ($nm -ne $FlbI.items.$k.name) { continue }                     # not the item (or renamed): leave it to Forever Leveling BiS
        Add-WhDrop $k $pg
        $s = Convert-WhStats $pg; if ($null -eq $s) { continue }
        $old = $store[$k]; $e = [ordered]@{ ck = $stamp; s = $s; since = 'base'; fh = $null }
        if ($old) {
            $was = @{}; foreach ($q in $old.s.PSObject.Properties) { $was[$q.Name] = [double]$q.Value }
            $now = @{}; foreach ($q in $s.Keys) { $now[$q] = [double]$s[$q] }
            $same = $was.Count -eq $now.Count -and -not @($now.Keys | Where-Object { $was[$_] -ne $now[$_] }).Count
            if ($same) { if ($old.since) { $e.since = $old.since }; $e.fh = $old.fh }
            else { $e.since = $stamp; $e.fh = Get-FlbStatPrint $FlbI.items.$k; & $Log "    Wowhead changed $($FlbI.items.$k.name) ($k)" }
        }
        $store[$k] = $e; $n++
    }
    $sorted = [ordered]@{}; foreach ($k in @($store.Keys | Sort-Object { [int]$_ })) { $sorted[$k] = $store[$k] }
    [IO.File]::WriteAllText($WhStatsFile, ($sorted | ConvertTo-Json -Depth 5 -Compress), (New-Object Text.UTF8Encoding $false))
    return $n
}

# puts Wowhead's stats into $FlbI where they differ; $WhFixed: item id -> what changed ("Int 14 -> 11, ...")
$WhFixed = @{}
$WhLabel = @{ str = 'Str'; agi = 'Agi'; sta = 'Sta'; int = 'Int'; spi = 'Spi'; armor = 'Armor'; critPct = 'Crit %'; hitPct = 'Hit %'; atkpwr = 'AP'
    rgdatkpwr = 'Ranged AP'; splpen = 'Spell pen.'; manargn = 'mp5'; dodgePct = 'Dodge %'; parryPct = 'Parry %'; blockPct = 'Block %'; expPct = 'Expertise %'
    hastePct = 'Haste %'; shasplpwr = 'Shadow SP'; firsplpwr = 'Fire SP'; frosplpwr = 'Frost SP'; holsplpwr = 'Holy SP'; arcsplpwr = 'Arcane SP'
    natsplpwr = 'Nature SP'; splpwr = 'SP'; spldmg = 'Spell dmg'; splheal = 'Healing' }
function Apply-WhOverrides([scriptblock]$Log = { param($m) Write-Host $m }) {
    if (-not $FlbI -or -not (Test-Path $WhStatsFile)) { return 0 }
    $store = [IO.File]::ReadAllText($WhStatsFile) | ConvertFrom-Json
    foreach ($p in $store.PSObject.Properties) {
        $it = $FlbI.items.($p.Name); if (-not $it -or $it.rand -or -not $p.Value.fh) { continue }
        if ((Get-FlbStatPrint $it) -ne $p.Value.fh) { continue }   # Forever Leveling BiS changed the item since: its stats count
        $wh = @{}; foreach ($q in $p.Value.s.PSObject.Properties) { $wh[$q.Name] = [double]$q.Value }
        $diff = Get-WhDiff $it.stats $wh; if (-not $diff.Count) { continue }
        if (-not $it.stats) { $it | Add-Member -NotePropertyName stats -NotePropertyValue ([pscustomobject]@{}) }
        foreach ($k in $diff.Keys) {
            $v = $diff[$k][1]
            if ($it.stats.PSObject.Properties[$k]) { if ($v) { $it.stats.$k = $v } else { $it.stats.PSObject.Properties.Remove($k) } }
            elseif ($v) { $it.stats | Add-Member -NotePropertyName $k -NotePropertyValue $v }
        }
        $it | Add-Member -NotePropertyName whCk -NotePropertyValue "$($p.Value.since)" -Force
        $WhFixed[$p.Name] = (@($diff.Keys | ForEach-Object { "$($WhLabel[$_]) $($diff[$_][0]) -> $($diff[$_][1])" }) -join ', ')
    }
    if ($WhFixed.Count) { & $Log "  Wowhead stat check: $($WhFixed.Count) item(s) use Wowhead's stats (Forever Leveling BiS has older ones)" }
    return $WhFixed.Count
}
