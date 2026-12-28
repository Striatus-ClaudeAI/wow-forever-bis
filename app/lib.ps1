# Shared helpers: HTTP, source parsers and the verified library.
# Dot-source this file. Keep it ASCII-only (PowerShell 5.1 reads scripts as ANSI).

$Root     = Split-Path -Parent $PSScriptRoot
$DataDir  = Join-Path $Root 'data'
$CacheDir = Join-Path $DataDir 'cache'
$LibFile  = Join-Path $DataDir 'library.json'
$OverFile = Join-Path $DataDir 'library-overrides.json'
$BossFile = Join-Path $DataDir 'bosses.json'
New-Item -ItemType Directory -Force $CacheDir | Out-Null

$UA     = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36'
$WikiUA = 'ForeverBiSViewer/1.0 (personal, low-volume)'

# ------------------------------------------------------------------ io
function Read-Text([string]$file) {
    if (-not (Test-Path $file)) { return $null }
    return [IO.File]::ReadAllText($file, [Text.Encoding]::UTF8)
}
function Write-Text([string]$file, [string]$text) {
    [IO.File]::WriteAllText($file, $text, (New-Object Text.UTF8Encoding($false)))
}
function Clean([string]$s) {
    if ($null -eq $s) { return '' }
    $t = $s -replace '<br\s*/?>', ' ' -replace '<[^>]+>', ' ' -replace '\s+', ' '
    return [Net.WebUtility]::HtmlDecode($t).Trim()
}
# PSCustomObject -> nested hashtables (so we can add keys freely)
function ConvertTo-Hash($o) {
    if ($null -eq $o) { return $null }
    if ($o -is [System.Management.Automation.PSCustomObject]) {
        $h = [ordered]@{}
        foreach ($p in $o.PSObject.Properties) { $h[$p.Name] = ConvertTo-Hash $p.Value }
        return $h
    }
    if ($o -is [array]) { return ,@($o | ForEach-Object { ConvertTo-Hash $_ }) }
    return $o
}
function Read-Json([string]$file) {
    $t = Read-Text $file
    if (-not $t) { return $null }
    return ConvertTo-Hash ($t | ConvertFrom-Json)
}
function Save-Json([string]$file, $obj, [switch]$Pretty) {
    if ($Pretty) { Write-Text $file ($obj | ConvertTo-Json -Depth 14) }
    else { Write-Text $file ($obj | ConvertTo-Json -Depth 14 -Compress) }
}

# ---------------------------------------------------------------- http
function Get-Page([string]$url, [string]$file, [string]$agent = $UA) {
    $code = & curl.exe -s -L --compressed -m 30 -A $agent -H 'Accept-Language: en-US,en;q=0.9' -o $file -w '%{http_code}' $url
    return "$code"
}
# Parallel download. $jobs: list of @{ url; file }
function Get-Pages($jobs, [string]$agent = $UA) {
    $list = @($jobs)
    for ($i = 0; $i -lt $list.Count; $i += 40) {
        $chunk = $list[$i..([Math]::Min($i + 39, $list.Count - 1))]
        $par = if ($agent -eq $WikiUA) { '2' } else { '6' }   # be gentle with the wiki
        $a = @('-s', '-L', '--compressed', '-m', '30', '-Z', '--parallel-max', $par, '-A', $agent)
        foreach ($j in $chunk) { $a += @('-o', $j.file, $j.url) }
        & curl.exe @a | Out-Null
    }
}
# Download a set of keyed URLs, return key -> text (temp files removed)
function Get-Texts([hashtable]$urls, [string]$agent = $UA) {
    # a folder of its own for every call: two runs at the same time used to overwrite each other's p1.txt, p2.txt ... and
    # items got each other's pages (2026-12-28: "Quel'Serrar" on a pair of shoulders)
    $dir = Join-Path (Join-Path $CacheDir 'tmp') "$PID-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
    New-Item -ItemType Directory -Force $dir | Out-Null
    # a Wowhead item tooltip names its item ("<!--i?11745:..."): another item's answer is no answer
    $other = { param($u, $txt) $m = [regex]::Match($u, '/tooltip/item/(\d+)$'); if (-not $m.Success) { return $false }
        $t = [regex]::Match("$txt", '<!--i\?(\d+):'); return ($t.Success -and $t.Groups[1].Value -ne $m.Groups[1].Value) }
    $jobs = @(); $n = 0; $map = @{}
    foreach ($k in $urls.Keys) { $n++; $f = Join-Path $dir "p$n.txt"; $map[$k] = $f; $jobs += @{ url = $urls[$k]; file = $f } }
    if ($jobs.Count) { Get-Pages $jobs $agent }
    # throttled / failed answers (empty, HTML error page instead of JSON): retry slowly, one at a time
    # (the wiki answers a throttled request with a JSON error, so that counts as a failure too)
    # an Icy Veins database page is ~100 KB; a throttled answer is a short error page
    $isApi = { param($u, $txt) if ($u -match 'db\.icy-veins\.com') { return ($txt.Length -gt 15000) }; if ($u -notmatch 'api\.php') { return [bool]$txt } ; return ($txt -match '^\s*\{' -and $txt -notmatch '"code"\s*:\s*"(ratelimited|maxlag|readonly|internal_api_error)') }
    for ($try = 1; $try -le 3; $try++) {
        $bad = @($map.Keys | Where-Object { $x = Read-Text $map[$_]; -not (& $isApi $urls[$_] $x) -or (& $other $urls[$_] $x) })
        if (-not $bad.Count) { break }
        Start-Sleep -Seconds (3 * $try)
        foreach ($k in $bad) { Get-Page $urls[$k] $map[$k] $agent | Out-Null; Start-Sleep -Milliseconds 300 }
    }
    $out = @{}
    foreach ($k in $map.Keys) { $x = Read-Text $map[$k]; $out[$k] = $(if (& $other $urls[$k] $x) { '' } else { $x }); if (Test-Path $map[$k]) { Remove-Item -Force $map[$k] } }
    Remove-Item -Force -Recurse $dir -ErrorAction SilentlyContinue
    return $out
}

# ---------------------------------------------------- Wowhead (Forever)
# The item set an item belongs to (from its Wowhead tooltip): id, name, piece ids, bonuses "(n) Set: text"
function Parse-WhSet([string]$json) {
    try { $j = $json | ConvertFrom-Json } catch { return $null }
    $tt = [string]$j.tooltip
    $m = [regex]::Match($tt, 'item-set=(\d+)[^"]*"[^>]*>([^<]+)</a>\s*\(\d+/(\d+)\)')
    if (-not $m.Success) { return $null }
    $rest = $tt.Substring($m.Index)
    # one entry per piece; a piece can exist in several versions (ids after "si", colon separated)
    $pieces = @([regex]::Matches($rest, '<!--si([\d:]+)--><a href="[^"]*">([^<]+)</a>') | ForEach-Object { [ordered]@{ name = (Clean $_.Groups[2].Value); ids = @($_.Groups[1].Value -split ':' | ForEach-Object { [int]$_ }) } })
    $bon = @([regex]::Matches($rest, '(?s)\((\d+)\) Set\s*:\s*(.*?)</span>') | ForEach-Object { [ordered]@{ n = [int]$_.Groups[1].Value; text = (Clean $_.Groups[2].Value) } })
    return [ordered]@{ id = [int]$m.Groups[1].Value; name = (Clean $m.Groups[2].Value); size = [int]$m.Groups[3].Value; pieces = $pieces; bonuses = $bon }
}
# Full stat vector of an item (WoW Forever: hit / crit / expertise / dodge ... are % in 0.1 steps and count
# for spells and attacks alike). Set bonuses are cut off. fx = effects the stat score cannot value (procs, Use:).
$StatsVersion = 3
function Parse-WhStats([string]$json) {
    try { $j = $json | ConvertFrom-Json } catch { return $null }
    if (-not $j.tooltip) { return $null }
    $tt = [string]$j.tooltip
    $si = $tt.IndexOf('item-set='); if ($si -gt 0) { $tt = $tt.Substring(0, $si) }
    $lines = @(($tt -replace '<!--[^>]*-->', '' -replace '<br\s*/?>', "`n" -replace '</(td|th|tr|div|table)>', "`n" -replace '</span>(?=\s*<span)', "`n" -replace '<[^>]+>', '') -split "`n" |
               ForEach-Object { [Net.WebUtility]::HtmlDecode($_).Trim() -replace '\s+', ' ' } | Where-Object { $_ })
    $s = [ordered]@{}; $fx = @()
    $add = { param($k, $v) if ($s.Contains($k)) { $s[$k] += $v } else { $s[$k] = $v } }
    foreach ($l in $lines) {
        if ($l -match '^([+-]\d+) (Strength|Agility|Stamina|Intellect|Spirit)$') { & $add $Matches[2].Substring(0, 3) ([int]$Matches[1]); continue }
        if ($l -match '^(\d+) Armor$') { & $add 'Armor' ([int]$Matches[1]); continue }
        if ($l -match '^Restores \+?(\d+) mana per 5 sec\.?$') { & $add 'MP5' ([int]$Matches[1]); continue }   # Forever's green stat line
        if ($l -match '^(\d+) Block$') { & $add 'BlockValue' ([int]$Matches[1]); continue }
        if ($l -match '^\(([\d.]+) damage per second\)$') { $s['DPS'] = [double]$Matches[1]; continue }
        if ($l -match '^Speed ([\d.]+)$') { $s['Speed'] = [double]$Matches[1]; continue }
        if ($l -notmatch '^(Equip|Use|Chance on hit): ?(.*)$') { continue }
        $kind = $Matches[1]; $e = $Matches[2].TrimEnd('.')
        if ($kind -ne 'Equip') { $fx += "${kind}: $e"; continue }
        $ok = $true
        if     ($e -match '^Increases damage and healing done by magical spells and effects by up to (\d+)(\.|$)') { & $add 'SpellDmg' ([int]$Matches[1]); & $add 'Healing' ([int]$Matches[1]) }
        elseif ($e -match '^Increases spell damage and healing by up to (\d+)') { & $add 'SpellDmg' ([int]$Matches[1]); & $add 'Healing' ([int]$Matches[1]) }
        elseif ($e -match '^Increases healing done by up to (\d+) and damage done by up to (\d+)') { & $add 'Healing' ([int]$Matches[1]); & $add 'SpellDmg' ([int]$Matches[2]) }
        elseif ($e -match '^Increases healing done by (spells and effects )?(by )?up to (\d+)$') { & $add 'Healing' ([int]$Matches[3]) }
        elseif ($e -match '^Increases damage done by (Arcane|Nature|Fire|Frost|Shadow|Holy) spells and effects by up to (\d+)$') { & $add "$($Matches[1])Dmg" ([int]$Matches[2]) }
        elseif ($e -match '^Improves your chance to get a critical strike( with spells)? by ([\d.]+)%$') { & $add 'Crit' ([double]$Matches[2]) }
        elseif ($e -match '^Improves your chance to hit( with spells)? by ([\d.]+)%$') { & $add 'Hit' ([double]$Matches[2]) }
        elseif ($e -match '^Your spells pierce (\d+) Magical Resistance') { & $add 'Pierce' ([int]$Matches[1]) }
        elseif ($e -match '^Reduces chance to be Dodged or Parried by ([\d.]+)%$') { & $add 'Expertise' ([double]$Matches[1]) }
        elseif ($e -match '^Increased Defense \+ ?(\d+)$') { & $add 'Defense' ([int]$Matches[1]) }
        elseif ($e -match '^Increases your chance to Dodge an attack by ([\d.]+)%$') { & $add 'Dodge' ([double]$Matches[1]) }
        elseif ($e -match '^Increases your chance to Parry an attack by ([\d.]+)%$') { & $add 'Parry' ([double]$Matches[1]) }
        elseif ($e -match '^Increases your chance to Block attacks with a shield by ([\d.]+)%$') { & $add 'Block' ([double]$Matches[1]) }
        elseif ($e -match '^Increases the block value of your shield by (\d+)$') { & $add 'BlockValue' ([int]$Matches[1]) }
        elseif ($e -match '^\+ ?(\d+) Attack Power(\.|$)') { & $add 'AP' ([int]$Matches[1]) }
        elseif ($e -match '^\+ ?(\d+) ranged Attack Power$') { & $add 'RAP' ([int]$Matches[1]) }
        elseif ($e -match '^Restores (\d+) mana per 5 sec') { & $add 'MP5' ([int]$Matches[1]) }
        elseif ($e -match '^Increased (Daggers|Swords|Axes|Maces|Fist Weapons|Bows|Guns|Crossbows|Two-handed \w+) \+ ?(\d+)$') { & $add 'WeaponSkill' ([int]$Matches[2]) }
        elseif ($e -match '(?i)^Increases your (attack and casting|casting|attack) speed by ([\d.]+)%$') { & $add 'Haste' ([double]$Matches[2]) }
        else { $ok = $false }
        if (-not $ok) { $fx += "Equip: $e" }
    }
    # every reputation the item asks for (shared PvP rewards list both factions' reputations)
    $reps = @([regex]::Matches($tt, 'Requires ((?:The )?[A-Z][^<]*?) - (Neutral|Friendly|Honored|Revered|Exalted)') | ForEach-Object { "$($_.Groups[1].Value) - $($_.Groups[2].Value)" } | Select-Object -Unique)
    return [ordered]@{ s = $s; fx = $fx; reps = $reps }
}
function Parse-WhItem([string]$json) {
    if (-not $json) { return $null }
    try { $j = $json | ConvertFrom-Json } catch { return $null }
    if (-not $j.name) { return $null }
    $tt = [string]$j.tooltip
    $r = [ordered]@{ name = $j.name; q = [int]$j.quality; icon = "https://wow.zamimg.com/images/wow/icons/large/$($j.icon).jpg"
                     slot = ''; armor = ''; classes = ''; random = $false; req = ''; dropBy = ''; dropChance = $null; stats = [ordered]@{}; effects = @() }
    $m = [regex]::Match($tt, '<table width="100%"><tr><td>([^<]+)</td><th>(.*?)</th>')
    if ($m.Success) { $r.slot = $m.Groups[1].Value.Trim(); $r.armor = Clean $m.Groups[2].Value }
    else { $m = [regex]::Match($tt, '<!--ue--><br>(Finger|Neck|Back|Trinket|Relic|Held In Off-hand)<'); if ($m.Success) { $r.slot = $m.Groups[1].Value } }
    if (-not $r.slot) { foreach ($s in 'Finger','Neck','Back','Trinket','Held In Off-hand','Relic','Off Hand') { if ($tt -match ">$s<|<br>$s<") { $r.slot = $s; break } } }
    if ($tt -match 'Random enchantment') { $r.random = $true }
    $r.bind = if ($tt -match 'Binds when picked up') { 'BoP' } elseif ($tt -match 'Binds when equipped') { 'BoE' } else { '' }
    $m = [regex]::Match($tt, '(?s)Classes:\s*(.*?)</div>'); if ($m.Success) { $r.classes = (Clean $m.Groups[1].Value) -replace '\s+,', ',' }
    $m = [regex]::Match($tt, 'Requires ([^<]+?) - (Friendly|Honored|Revered|Exalted)'); if ($m.Success) { $r.req = "$($m.Groups[1].Value) - $($m.Groups[2].Value)" }
    $m = [regex]::Match($tt, 'Dropped by: ([^<]+)'); if ($m.Success) { $r.dropBy = Clean $m.Groups[1].Value }
    $m = [regex]::Match($tt, 'Drop Chance: ([\d.]+)%'); if ($m.Success) { $r.dropChance = [double]$m.Groups[1].Value }

    # cut the set-bonus part so set bonuses do not count as item stats
    $body = $tt; $si = $body.IndexOf('<span class="q"><a href="/forever/item-set'); if ($si -lt 0) { $si = $body.IndexOf('item-set=') }
    if ($si -gt 0) { $body = $body.Substring(0, $si) }
    foreach ($sm in [regex]::Matches($body, '\+(\d+) (Stamina|Intellect|Spirit|Agility|Strength)')) { $r.stats[$sm.Groups[2].Value] = [int]$sm.Groups[1].Value }
    foreach ($em in [regex]::Matches($body, '(Equip|Use|Chance on hit): (.*?)</span>')) {
        $e = Clean $em.Groups[2].Value; $r.effects += "$($em.Groups[1].Value): $e"
        $x = [regex]::Match($e, '(?i)magical spells and effects by up to (\d+)');           if ($x.Success) { $r.stats['SpellPower'] = [int]$x.Groups[1].Value }
        $x = [regex]::Match($e, '(?i)healing done by spells and effects by up to (\d+)');     if ($x.Success) { $r.stats['Healing'] = [int]$x.Groups[1].Value }
        $x = [regex]::Match($e, '(?i)critical strike with spells by ([\d.]+)%');              if ($x.Success) { $r.stats['SpellCrit'] = [double]$x.Groups[1].Value }
        $x = [regex]::Match($e, '(?i)chance to hit with spells by ([\d.]+)%');                if ($x.Success) { $r.stats['SpellHit'] = [double]$x.Groups[1].Value }
        $x = [regex]::Match($e, '(?i)restores (\d+) mana per 5 sec');                     if ($x.Success) { $r.stats['MP5'] = [int]$x.Groups[1].Value }
        $x = [regex]::Match($e, '^Improves your chance to get a critical strike by ([\d.]+)%'); if ($x.Success) { $r.stats['Crit'] = [double]$x.Groups[1].Value }
        $x = [regex]::Match($e, '^Improves your chance to hit by ([\d.]+)%');             if ($x.Success) { $r.stats['Hit'] = [double]$x.Groups[1].Value }
        $x = [regex]::Match($e, '(?i)\+\s*(\d+) Attack Power');                           if ($x.Success) { $r.stats['AttackPower'] = [int]$x.Groups[1].Value }
        $x = [regex]::Match($e, '(?i)Defense \+\s*(\d+)');                                if ($x.Success) { $r.stats['Defense'] = [int]$x.Groups[1].Value }
        $x = [regex]::Match($e, '(?i)Increases your (chance to )?(dodge|parry|block)|block value');  if ($x.Success -and -not $r.stats.Contains('Defense')) { $r.stats['Defense'] = 1 }
        $x = [regex]::Match($e, '(Arcane|Nature|Fire|Frost|Shadow|Holy) spells and effects by up to (\d+)'); if ($x.Success) { $r.stats["$($x.Groups[1].Value)Power"] = [int]$x.Groups[2].Value }
        $x = [regex]::Match($e, '(?i)Your spells pierce (\d+) Magical Resistance');          if ($x.Success) { $r.stats['Pierce'] = [int]$x.Groups[1].Value }
    }
    $m = [regex]::Match($body, 'Restores \+?(\d+) mana per 5 sec'); if ($m.Success -and -not $r.stats.Contains('MP5')) { $r.stats['MP5'] = [int]$m.Groups[1].Value }
    return $r
}
function Parse-WhNpc([string]$json) {
    if (-not $json) { return $null }
    try { $j = $json | ConvertFrom-Json } catch { return $null }
    if (-not $j.name) { return $null }
    $zone = $null; if ($j.map -and $j.map.zone) { $zone = [int]$j.map.zone }
    return [ordered]@{ name = $j.name; zoneId = $zone; title = (Clean (([regex]::Match([string]$j.tooltip, '</tr>\s*<tr><td>([^<]+)</td></tr>')).Groups[1].Value)) }
}
function Parse-WhZone([string]$json) {
    if (-not $json) { return $null }
    try { $j = $json | ConvertFrom-Json } catch { return $null }
    $tt = [string]$j.tooltip
    $type = ([regex]::Match($tt, 'Type: ([^<]+)')).Groups[1].Value.Trim()
    return [ordered]@{ name = $j.name; type = $type }
}

# -------------------------------------------- Icy Veins database (Forever)
function Get-IvSection([string]$html, [string]$id) {
    $i = $html.IndexOf("id=`"$id`"")
    if ($i -lt 0) { return $null }
    $e = $html.IndexOf('</section>', $i); if ($e -lt 0) { $e = [Math]::Min($html.Length, $i + 20000) }
    return $html.Substring($i, $e - $i)
}
function Parse-IvItem([string]$html) {
    if (-not $html -or $html.Length -lt 5000) { return $null }
    $r = [ordered]@{ name = ''; drops = @(); quests = @(); soldBy = @(); crafted = $false; lootedFrom = @() }
    $r.name = Clean (([regex]::Match($html, '<title>(.*?) - Item')).Groups[1].Value)
    $s = Get-IvSection $html 'dropped-by'
    if ($s) {
        foreach ($row in [regex]::Matches($s, '(?s)<tr role="row" data-name="([^"]+)" data-sort-chance="([\d.]+)".*?/wow-forever/npcs/(\d+)')) {
            $r.drops += [ordered]@{ npc = [Net.WebUtility]::HtmlDecode($row.Groups[1].Value); npcId = [int]$row.Groups[3].Value; chance = [Math]::Round([double]$row.Groups[2].Value * 100, 2) }
        }
        $r.drops = @($r.drops | Sort-Object { - $_.chance } | Select-Object -First 6)
    }
    $s = Get-IvSection $html 'reward-from-quests'
    if ($s) { foreach ($q in [regex]::Matches($s, '/wow-forever/quests/(\d+)"><span[^>]*><span[^>]*>\s*([^<]+?)\s*</span>')) { $r.quests += [ordered]@{ id = [int]$q.Groups[1].Value; name = [Net.WebUtility]::HtmlDecode($q.Groups[2].Value) } } }
    $s = Get-IvSection $html 'sold-by'
    if ($s) { foreach ($v in [regex]::Matches($s, '(?s)data-name="([^"]+)".*?/wow-forever/npcs/(\d+)')) { $r.soldBy += [ordered]@{ npc = [Net.WebUtility]::HtmlDecode($v.Groups[1].Value); npcId = [int]$v.Groups[2].Value } } }
    if ($html.IndexOf('id="crafted-with"') -ge 0) { $r.crafted = $true }
    $s = Get-IvSection $html 'looted-from'
    if ($s) { $r.lootedFrom = @([regex]::Matches($s, 'data-name="([^"]+)"') | ForEach-Object { [Net.WebUtility]::HtmlDecode($_.Groups[1].Value) } | Select-Object -First 5) }
    # boxes this item comes out of (T0.5 sets in Forever come in "... Set" boxes)
    $r.containedIn = @()
    $s = Get-IvSection $html 'contained-in'
    if ($s) { foreach ($c in [regex]::Matches($s, '(?s)data-iv-tooltip="wowf/item/(\d+)".*?icydb-chip__name[^>]*>\s*([^<]+?)\s*</span>')) { $r.containedIn += [ordered]@{ id = [int]$c.Groups[1].Value; name = [Net.WebUtility]::HtmlDecode($c.Groups[2].Value) } } }
    return $r
}
function Parse-IvQuest([string]$html) {
    if (-not $html -or $html.Length -lt 5000) { return $null }
    $i = $html.IndexOf('At a Glance'); if ($i -lt 0) { return $null }
    $g = Clean ($html.Substring($i, [Math]::Min(4000, $html.Length - $i)) -replace '(?s)<script.*?</script>', '')
    $f = { param($k) ([regex]::Match($g, "$k`:\s*(.+?)(?=\s(Level|Requires|Type|Faction|Zone|Start|End|Shareable|Reference|Sharable):|\s*$)")).Groups[1].Value.Trim() }
    $req = @()
    $oi = $html.IndexOf('icydb-quest-objectives__list')
    if ($oi -ge 0) {
        $oe = $html.IndexOf('</ul>', $oi); $ol = $html.Substring($oi, $oe - $oi)
        foreach ($m in [regex]::Matches($ol, '(?s)/wow-forever/items/(\d+)".*?icy-tt-q(\d)[^>]*>([^<]+)</span>.*?\((\d+)\)')) {
            $req += [ordered]@{ id = [int]$m.Groups[1].Value; q = [int]$m.Groups[2].Value; name = [Net.WebUtility]::HtmlDecode($m.Groups[3].Value.Trim()); count = [int]$m.Groups[4].Value }
        }
    }
    $obj = Clean (([regex]::Match($html, '(?s)icydb-quest-objectives__text[^>]*>(.*?)</p>')).Groups[1].Value)
    return [ordered]@{ name = (Clean (([regex]::Match($html, '<title>(.*?) - Quest')).Groups[1].Value)); type = (& $f 'Type'); faction = (& $f 'Faction'); zone = (& $f 'Zone'); requires = $req; objective = $obj }
}

# ------------------------------------------------- Warcraft Wiki (Classic)
function Get-WikiUrl([string]$title) {
    $t = [uri]::EscapeDataString($title.Replace(' ', '_'))
    return "https://warcraft.wiki.gg/api.php?action=parse&page=$t&prop=wikitext&format=json&formatversion=2&redirects=1"
}
function Parse-WikiText([string]$json) {
    if (-not $json) { return $null }
    try { $j = $json | ConvertFrom-Json } catch { return $null }
    if (-not $j.parse) { return $null }
    return [string]$j.parse.wikitext
}
function Get-WikiField([string]$w, [string]$field) {
    $m = [regex]::Match($w, "(?m)^\|\s*$field\s*=\s*(.*)$")
    if (-not $m.Success) { return '' }
    return ($m.Groups[1].Value -replace '\{\{C\|([^}]+)\}\}', '$1' -replace '\[\[([^|\]]+\|)?([^\]]+)\]\]', '$2' -replace '\{\{[^}]*\}\}', '' -replace "''+", '').Trim()
}

# ------------------------------------------------------ instance knowledge
# Fixed facts (vanilla instance layout). Each wing lists the wiki sub-locations
# and category names that identify it; checked against Warcraft Wiki pages.
$InstanceInfo = [ordered]@{
    'Blackrock Spire' = @(
        @{ name = 'Lower Blackrock Spire'; short = 'LBRS'; keys = 'Lower Blackrock Spire|Hordemar City|Hall of Blackhand|Spider Cave|Skitterweb Tunnels|Tazz''Alaor|Mok''Doom' },
        @{ name = 'Upper Blackrock Spire'; short = 'UBRS'; keys = 'Upper Blackrock Spire|Hall of Binding|The Rookery|Hall of Blackhand|Blackrock Stadium|Dragonspire Hall|Furnace|Hall of Ancient Paths' })
    'Dire Maul' = @(
        @{ name = 'Dire Maul East';  short = 'DM East';  keys = 'Dire Maul East|Warpwood Quarter|Shrine of Eldretharr|Dire Maul \(East\)|Dire Maul/East' },
        @{ name = 'Dire Maul West';  short = 'DM West';  keys = 'Dire Maul West|Capital Gardens|Court of the Highborne|Prison of Immol''thar|Athenaeum|Dire Maul \(West\)|Dire Maul/West' },
        @{ name = 'Dire Maul North'; short = 'DM North'; keys = 'Dire Maul North|Gordok Commons|Halls of Destruction|Dire Maul \(North\)|Dire Maul/North' })
    'Stratholme' = @(
        @{ name = 'Stratholme - Living'; short = 'Strat Live'; keys = 'Stratholme - Living|Stratholme Live|Scarlet Bastion|King''s Square|Market Row|Crusaders'' Square|Festival Lane|Elders'' Square|Hall of the Crimson Legion|Main Gate|Crimson Throne' },
        @{ name = 'Stratholme - Undead'; short = 'Strat UD';   keys = 'Stratholme - Undead|Stratholme Undead|Service Entrance|Slaughter Square|The Gauntlet|Ziggurat|Slaughterhouse' })
    'Scarlet Monastery' = @(
        @{ name = 'Scarlet Monastery - Graveyard'; short = 'SM GY';   keys = 'Graveyard' },
        @{ name = 'Scarlet Monastery - Library';   short = 'SM Lib';  keys = 'Library' },
        @{ name = 'Scarlet Monastery - Armory';    short = 'SM Arm';  keys = 'Armory' },
        @{ name = 'Scarlet Monastery - Cathedral'; short = 'SM Cath'; keys = 'Cathedral' })
}
$ShortNames = @{ 'Blackrock Depths' = 'BRD'; 'Scholomance' = 'Scholo'; 'Molten Core' = 'MC'; "Onyxia's Lair" = 'Ony'; "Zul'Gurub" = 'ZG'
                 'Blackwing Lair' = 'BWL'; 'Ruins of Ahn''Qiraj' = 'AQ20'; 'Temple of Ahn''Qiraj' = 'AQ40'; 'Naxxramas' = 'Naxx'; 'Maraudon' = 'Mara'
                 "Zul'Farrak" = 'ZF'; 'Sunken Temple' = 'ST'; "The Temple of Atal'Hakkar" = 'ST'; 'Uldaman' = 'Ulda'; 'The Barrow Deeps' = 'Barrow'; 'Hyjal Summit' = 'Hyjal' }
$RaidZones = @('Molten Core', "Onyxia's Lair", "Zul'Gurub", 'Blackwing Lair', "Ruins of Ahn'Qiraj", "Temple of Ahn'Qiraj", 'Naxxramas', 'The Barrow Deeps', 'Hyjal Summit')

function Get-Short([string]$name) {
    foreach ($z in $InstanceInfo.Keys) { foreach ($w in $InstanceInfo[$z]) { if ($w.name -eq $name) { return $w.short } } }
    if ($ShortNames.ContainsKey($name)) { return $ShortNames[$name] }
    $s = ($name -split '\s+' | Where-Object { $_ -match '^[A-Z]' } | ForEach-Object { $_.Substring(0, 1) }) -join ''
    if ($s.Length -ge 2) { return $s } else { return $name }
}
# Forever Leveling BiS's dungeon / raid names as the site names them ("Blackrock Spire: Upper" -> "Upper Blackrock Spire",
# "Scarlet Monastery: Library" -> "Scarlet Monastery - Library"; one dungeon has two names)
# The boss roster (data/bosses.json, kept by hand): which dungeon / raid each named boss is in, in encounter order.
# User 2026-12-17: "if a source says Valdrus Blackthorne, then it knows that this is in Hyjal". It wins over the
# Wowhead / wiki / Forever Leveling BiS lookups, which can come back empty for a new boss. A broken file stops the build.
function Get-BossRoster {
    if ($script:BossRoster) { return $script:BossRoster }
    $j = [IO.File]::ReadAllText($BossFile, [Text.Encoding]::UTF8) | ConvertFrom-Json
    $place = @{}; $order = [ordered]@{}
    foreach ($p in $j.instances.PSObject.Properties) {
        $names = @($p.Value.bosses)
        foreach ($b in $names) { if ($place.ContainsKey($b.ToLower())) { throw "bosses.json: $b is listed twice" }; $place[$b.ToLower()] = @{ inst = $p.Name; type = $p.Value.type } }
        $order[$p.Name] = $names
    }
    foreach ($a in $j.aliases.PSObject.Properties) {
        $t = $place[$a.Value.ToLower()]; if (-not $t) { throw "bosses.json: alias $($a.Name) points at $($a.Value), which is not listed" }
        $place[$a.Name.ToLower()] = $t
        # the dungeon view sorts the other name right after the listed one
        $l = [Collections.Generic.List[string]]@($order[$t.inst]); $l.Insert($l.IndexOf($a.Value) + 1, $a.Name); $order[$t.inst] = @($l)
    }
    $script:BossRoster = @{ place = $place; order = $order }
    return $script:BossRoster
}

$InstanceAlias = @{ 'Sunken Temple' = "The Temple of Atal'Hakkar"; 'Stratholme - Live' = 'Stratholme - Living' }
function ConvertTo-SiteInstance([string]$zn) {
    if (-not $zn) { return '' }
    if ($zn -match '^(.+): (Upper|Lower)$') { $zn = "$($Matches[2]) $($Matches[1])" }
    elseif ($zn -match '^(.+): (.+)$') { $zn = "$($Matches[1]) - $($Matches[2])" }
    if ($InstanceAlias.ContainsKey($zn)) { $zn = $InstanceAlias[$zn] }
    return $zn
}
# Where Forever Leveling BiS puts each boss it names (from its items' drop sources, which take the dungeon / raid from its
# instance table): by NPC id and by name -> @{ inst = the site's name; type = 'raid' / 'dungeon' }
function Get-FlbBossPlaces {
    if ($script:FlbBossPlaces) { return $script:FlbBossPlaces }
    $byId = @{}; $byName = @{}
    if ($FlbI) { foreach ($p in $FlbI.items.PSObject.Properties) { foreach ($f in @($p.Value.src)) {
        if (-not $f -or $f.t -ne 'drop' -or -not $f.zn -or -not $f.nm -or $f.nm -in 'Trash', 'Unknown boss') { continue }
        $pl = @{ inst = (ConvertTo-SiteInstance $f.zn); type = $(if ($f.raid) { 'raid' } else { 'dungeon' }) }
        if ($f.npc -and -not $byId.ContainsKey("$($f.npc)")) { $byId["$($f.npc)"] = $pl }
        if (-not $byName.ContainsKey("$($f.nm)")) { $byName["$($f.nm)"] = $pl } } } }
    $script:FlbBossPlaces = @{ id = $byId; name = $byName }
    return $script:FlbBossPlaces
}
# Which wing of a multi-wing zone does a piece of text point at?
function Find-Wing([string]$zone, [string]$text) {
    if (-not $InstanceInfo.Contains($zone) -or -not $text) { return $null }
    $hits = @($InstanceInfo[$zone] | Where-Object { $text -match $_.keys } | ForEach-Object { $_.name })
    if ($hits.Count -eq 1) { return $hits[0] }
    # "Hall of Blackhand" is ambiguous between LBRS and UBRS - prefer explicit wing names
    $explicit = @($InstanceInfo[$zone] | Where-Object { $text -match [regex]::Escape($_.name) } | ForEach-Object { $_.name })
    if ($explicit.Count -eq 1) { return $explicit[0] }
    return $null
}
# Guide abbreviations -> wing/instance name
function Resolve-GuidePlace([string]$p) {
    if (-not $p) { return '' }
    $t = $p.Trim().TrimEnd('.')
    $abbr = @{ 'UBRS' = 'Upper Blackrock Spire'; 'LBRS' = 'Lower Blackrock Spire'; 'BRD' = 'Blackrock Depths'; 'DM East' = 'Dire Maul East'; 'DM West' = 'Dire Maul West'; 'DM North' = 'Dire Maul North'
               'Strat Live' = 'Stratholme - Living'; 'Strat UD' = 'Stratholme - Undead'; 'Scholo' = 'Scholomance' }
    if ($abbr.ContainsKey($t)) { return $abbr[$t] }
    $m = [regex]::Match($t, '^St\w*holme \((Living|Undead)\)$'); if ($m.Success) { return "Stratholme - $($m.Groups[1].Value)" }
    $m = [regex]::Match($t, '^Dire Maul \((East|West|North)\)$'); if ($m.Success) { return "Dire Maul $($m.Groups[1].Value)" }
    return $t
}

# --------------------------------------------------- suitability per spec
# What each class can wear / wield (Classic rules).
$ClassGear = @{
    Druid   = @{ armor = 'Cloth|Leather';              weapons = 'Mace1|Mace2|Staff|Dagger|Fist Weapon|Polearm';                    shield = $false; relic = 'Idol';   ranged = '' }
    Hunter  = @{ armor = 'Cloth|Leather|Mail';         weapons = 'Axe1|Axe2|Sword1|Sword2|Dagger|Fist Weapon|Polearm|Staff';        shield = $false; relic = '';       ranged = 'Bow|Crossbow|Gun|Thrown' }
    Mage    = @{ armor = 'Cloth';                      weapons = 'Sword1|Dagger|Staff';                                             shield = $false; relic = '';       ranged = 'Wand' }
    Paladin = @{ armor = 'Cloth|Leather|Mail|Plate';   weapons = 'Axe1|Axe2|Mace1|Mace2|Sword1|Sword2|Polearm';                     shield = $true;  relic = 'Libram'; ranged = '' }
    Priest  = @{ armor = 'Cloth';                      weapons = 'Mace1|Dagger|Staff';                                              shield = $false; relic = '';       ranged = 'Wand' }
    Rogue   = @{ armor = 'Cloth|Leather';              weapons = 'Dagger|Fist Weapon|Mace1|Sword1|Axe1';   shield = $false; relic = '';       ranged = 'Bow|Crossbow|Gun|Thrown' }   # Axe1: Forever guides give rogues one-hand axes
    Shaman  = @{ armor = 'Cloth|Leather|Mail';         weapons = 'Axe1|Axe2|Mace1|Mace2|Staff|Dagger|Fist Weapon';                  shield = $true;  relic = 'Totem';  ranged = '' }
    Warlock = @{ armor = 'Cloth';                      weapons = 'Sword1|Dagger|Staff';                                             shield = $false; relic = '';       ranged = 'Wand' }
    Warrior = @{ armor = 'Cloth|Leather|Mail|Plate';   weapons = 'Axe1|Axe2|Mace1|Mace2|Sword1|Sword2|Dagger|Fist Weapon|Polearm|Staff'; shield = $true; relic = ''; ranged = 'Bow|Crossbow|Gun|Thrown' }
}
# Spells of each druid role, to tell Balance / Feral / Restoration idols apart
$IdolWords = @{ caster = 'Moonfire|Wrath|Starfire|Insect Swarm|Hurricane|Moonkin|Entangling|Faerie Fire'
                melee  = 'Shred|Rake|Rip|Ferocious|Claw|Cat Form|Savage|Tiger'
                tank   = 'Maul|Swipe|Bear Form|Demoralizing|Lacerate|Mangle|Frenzied'
                healer = 'Rejuvenation|Healing Touch|Regrowth|Tranquility|Lifebloom|restore \d+ Mana' }   # mana idols (Talons of Wrath) suit healers

# $sp = @{ cls; role = caster|healer|melee|ranged|tank; spell = $true for hybrids that also use spell power (Shockadin,
# Protection Paladin); schools = spell schools this spec casts (school-only items for other schools are rejected) }
# Returns @{ ok = $true/$false/$null; why = '...' }
function Test-Fit($it, $sp, [string]$variant) {
    $cls = $sp.cls; $cg = $ClassGear[$cls]
    if ($it.classes -and $it.classes -notmatch $cls) { return @{ ok = $false; why = "Class item for $($it.classes)" } }
    $slot = "$($it.slot)"; $type = "$($it.armor)"
    if ($type -match '^(Cloth|Leather|Mail|Plate)$' -and $type -notmatch "^($($cg.armor))$") { return @{ ok = $false; why = "$type armour - a $($cls.ToLower()) cannot wear it" } }
    $isWeapon = $slot -match '^(One-Hand|Two-Hand|Main Hand|Off Hand)$' -and $type -and $type -ne 'Shield'
    if ($isWeapon) {
        $wk = if ($type -match '^(Axe|Mace|Sword)$') { $type + $(if ($slot -eq 'Two-Hand') { '2' } else { '1' }) } else { $type }
        if ($wk -notmatch "^($($cg.weapons))$") { return @{ ok = $false; why = "$(if ($slot -eq 'Two-Hand') { 'Two-handed ' })$type - a $($cls.ToLower()) cannot use it" } }
    }
    if ($type -eq 'Shield' -and -not $cg.shield) { return @{ ok = $false; why = "Shield - a $($cls.ToLower()) cannot use one" } }
    if ($slot -match '^(Ranged|Thrown)$' -or $type -match '^(Bow|Crossbow|Gun|Wand|Thrown)$') {
        if (-not $cg.ranged -or $type -notmatch "^($($cg.ranged))$") { return @{ ok = $false; why = "$type - a $($cls.ToLower()) cannot use it" } }
        return @{ ok = $true; why = "$type" }
    }
    if ($slot -eq 'Relic' -or $type -match '^(Idol|Libram|Totem)$') {
        if ($type -ne $cg.relic) { return @{ ok = $false; why = "$type - only for $(@{ Idol = 'druids'; Libram = 'paladins'; Totem = 'shamans' }[$type])" } }
        if ($cls -eq 'Druid') {
            $fx = ($it.effects -join ' ')
            if ($fx -match $IdolWords[$sp.role]) { return @{ ok = $true; why = "$($sp.title) idol" } }
            foreach ($r in $IdolWords.Keys) { if ($r -ne $sp.role -and $fx -match $IdolWords[$r] -and -not ($r -in 'melee', 'tank' -and $sp.role -in 'melee', 'tank')) { return @{ ok = $false; why = "Idol for another druid spec ($r)" } } }
            return @{ ok = $null; why = 'Idol effect not recognised' }
        }
        return @{ ok = $true; why = $type }
    }

    $s = $it.stats; if (-not $s) { $s = @{} }
    $fx = ($it.effects -join ' ')
    $spell  = @(@('SpellPower','Intellect','MP5','Healing','SpellCrit','SpellHit') | Where-Object { $s.Contains($_) })
    $heal   = @(@('Healing','SpellPower','Intellect','MP5','Spirit','SpellCrit') | Where-Object { $s.Contains($_) })
    $shared = @(@('Hit','Crit') | Where-Object { $s.Contains($_) })     # WoW Forever: plain hit/crit also counts for spells
    $phys   = @(@('Agility','Strength','AttackPower') | Where-Object { $s.Contains($_) })
    $tankS  = @(@('Defense','Stamina','Agility','Strength') | Where-Object { $s.Contains($_) })
    $schoolStat = @($s.Keys | Where-Object { $_ -match '^(Frost|Fire|Shadow|Holy|Arcane|Nature)Power$' } | ForEach-Object { $_ -replace 'Power$', '' })
    $schoolFx = @([regex]::Matches($fx, '(?i)\b(Frost|Fire|Shadow|Holy|Arcane|Nature)\b(?:\s+and\s+(\w+))?\s+spell') | ForEach-Object { $_.Groups[1].Value; if ($_.Groups[2].Success) { $_.Groups[2].Value } })
    $schools = @(@($schoolStat) + @($schoolFx) | Where-Object { $_ } | ForEach-Object { (Get-Culture).TextInfo.ToTitleCase("$_".ToLower()) } | Sort-Object -Unique)
    if ($schools.Count) {
        $mine = @($schools | Where-Object { $sp.schools -contains $_ })
        if (-not $mine.Count -and -not $s.Contains('SpellPower') -and -not $s.Contains('Healing')) {
            $what = if ($sp.schools.Count) { "$($sp.title) uses " + ($sp.schools -join '/') } else { "$($sp.title) casts several schools" }
            return @{ ok = $false; why = "Only boosts $($schools -join '/') spells - $what" }
        }
        if ($sp.role -eq 'caster' -and -not $mine.Count) { return @{ ok = $false; why = "Its spell damage is $($schools -join '/') only - $($sp.title) casts several schools" } }
    }
    if ($it.random -and $variant) { return @{ ok = $true; why = "Random-suffix item: take the '$variant' version" } }
    $weaponNote = if ($isWeapon) { 'Weapon' } else { '' }
    switch ($sp.role) {
        'caster' {
            if ($spell.Count -or $schools.Count) { if ($phys.Count) { return @{ ok = $true; why = 'Caster stats plus ' + ($phys -join '/') } }; return @{ ok = $true; why = 'Caster stats' } }
            if ($shared.Count) { return @{ ok = $true; why = 'Hit/crit (counts for spells in Forever)' + $(if ($phys.Count) { '; its ' + ($phys -join ', ') + ' is wasted' }) } }
            if ($phys.Count) { return @{ ok = $false; why = 'Only physical stats (' + ($phys -join ', ') + ')' } }
            if ($fx -match '(?i)spell|mana') { return @{ ok = $true; why = 'Caster effect' } }
        }
        'healer' {
            if ($heal.Count) { return @{ ok = $true; why = 'Healer stats' } }
            if ($s.Contains('Crit')) { return @{ ok = $true; why = 'Crit (counts for spells in Forever)' } }
            if ($phys.Count -or $s.Contains('Hit')) { return @{ ok = $false; why = 'No healing stats - has ' + (@($phys) + @($shared) -join ', ') } }
            if ($fx -match '(?i)heal|mana|spell') { return @{ ok = $true; why = 'Healer effect' } }
        }
        default {
            # melee / ranged / tank (hybrids like Shockadin and Protection Paladin also use spell power)
            if ($phys.Count -or $shared.Count) { return @{ ok = $true; why = $(if ($sp.role -eq 'tank') { 'Tank / physical stats' } else { 'Physical stats' }) } }
            if ($sp.role -eq 'tank' -and $tankS.Count) { return @{ ok = $true; why = 'Tank stats (' + ($tankS -join ', ') + ')' } }
            if ($sp.spell -and ($spell.Count -or $schools.Count)) { return @{ ok = $true; why = 'Spell power (used by this spec)' } }
            if ($spell.Count -and -not $s.Contains('Stamina')) { return @{ ok = $false; why = 'Caster item: ' + ($spell -join ', ') + ' and no physical stats' } }
            if ($weaponNote) { return @{ ok = $true; why = 'Weapon' } }
            if ($fx -match '(?i)attack|strike|melee|ranged|armor|block|dodge|parry|threat') { return @{ ok = $true; why = 'Physical effect' } }
        }
    }
    if ($weaponNote) { return @{ ok = $true; why = 'Weapon' } }
    return @{ ok = $null; why = 'No clear stats for this spec' }
}
# ------------------------------------------------------------- library
function New-Library { return [ordered]@{ version = 1; updated = ''; zones = [ordered]@{}; npcs = [ordered]@{}; quests = [ordered]@{}; items = [ordered]@{} } }
function Get-Library {
    $l = Read-Json $LibFile
    if (-not $l) { $l = New-Library }
    foreach ($k in 'zones','npcs','quests','items','sets') { if (-not $l.Contains($k) -or $null -eq $l[$k]) { $l[$k] = [ordered]@{} } }
    return $l
}

# ======================================================================
# Update-Library: look up and cross-check every requested item.
# $requests: list of @{ id; name; boss; place; text; variant }  (guide hints)
# Existing verified entries are kept unless -Force.
# ======================================================================
function Update-Library($lib, $requests, [switch]$Force, [int]$Depth = 0, [scriptblock]$Log = { param($m) Write-Host $m }) {
    $today = (Get-Date).ToString('yyyy-MM-dd')
    $req = @($requests | Where-Object { $Force -or -not $lib.items.Contains("$($_.id)") })
    if (-not $req.Count) { return 0 }
    & $Log "  verifying $($req.Count) item(s) against Wowhead, Icy Veins and Warcraft Wiki..."

    # ---- 1. item pages
    $u = @{}
    foreach ($r in $req) { $u["wh$($r.id)"] = "https://nether.wowhead.com/forever/tooltip/item/$($r.id)"; $u["iv$($r.id)"] = "https://db.icy-veins.com/wow-forever/items/$($r.id)" }
    $pages = Get-Texts $u
    $items = @{}
    foreach ($r in $req) { $items["$($r.id)"] = @{ wh = (Parse-WhItem $pages["wh$($r.id)"]); iv = (Parse-IvItem $pages["iv$($r.id)"]); hint = $r } }

    # ---- 2. which npcs and quests do we need?
    $npcIds = @{}; $questIds = @{}
    foreach ($k in $items.Keys) {
        $it = $items[$k]
        if ($it.iv) {
            foreach ($d in @($it.iv.drops)) { if ($d.chance -ge 1 -or ($it.hint.boss -and $d.npc -eq $it.hint.boss) -or ($it.wh -and $d.npc -eq $it.wh.dropBy)) { $npcIds["$($d.npcId)"] = $d.npc } }
            foreach ($v in @($it.iv.soldBy)) { $npcIds["$($v.npcId)"] = $v.npc }
            foreach ($q in @($it.iv.quests)) { $questIds["$($q.id)"] = $q.name }
        }
    }
    # drops only Wowhead knows about: find the npc id through the wiki
    $whOnly = @{}
    foreach ($k in $items.Keys) { $it = $items[$k]; if ($it.wh -and $it.wh.dropBy -and -not ($it.iv -and ($it.iv.drops | Where-Object { $_.npc -eq $it.wh.dropBy }))) { $whOnly[$it.wh.dropBy] = (Get-WikiUrl $it.wh.dropBy) } }
    $NpcIdByName = @{}
    if ($whOnly.Count) {
        $wp = Get-Texts $whOnly $WikiUA
        foreach ($nm in $whOnly.Keys) { $w = Parse-WikiText $wp[$nm]; $m = [regex]::Match("$w", 'Elinks-NPC\|(\d+)'); if ($m.Success) { $NpcIdByName[$nm] = [int]$m.Groups[1].Value; $npcIds["$($m.Groups[1].Value)"] = $nm } }
    }
    $u = @{}
    foreach ($n in $npcIds.Keys) { if ($Force -or -not $lib.npcs.Contains($n)) { $u["wh$n"] = "https://nether.wowhead.com/forever/tooltip/npc/$n"; $u["wk$n"] = (Get-WikiUrl $npcIds[$n]) } }
    foreach ($q in $questIds.Keys) { if ($Force -or -not $lib.quests.Contains($q)) { $u["iq$q"] = "https://db.icy-veins.com/wow-forever/quests/$q"; $u["wq$q"] = (Get-WikiUrl $questIds[$q]) } }
    $whU = @{}; $wkU = @{}
    foreach ($k in $u.Keys) { if ($k -like 'wk*' -or $k -like 'wq*') { $wkU[$k] = $u[$k] } else { $whU[$k] = $u[$k] } }
    $p2 = Get-Texts $whU
    $p3 = Get-Texts $wkU $WikiUA
    foreach ($k in $p3.Keys) { $p2[$k] = $p3[$k] }

    # ---- 3. zones
    $zoneIds = @{}
    foreach ($n in $npcIds.Keys) { $w = Parse-WhNpc $p2["wh$n"]; if ($w -and $w.zoneId -and -not $lib.zones.Contains("$($w.zoneId)")) { $zoneIds["$($w.zoneId)"] = 1 } }
    $u = @{}; foreach ($z in $zoneIds.Keys) { $u[$z] = "https://nether.wowhead.com/forever/tooltip/zone/$z" }
    $zp = Get-Texts $u
    foreach ($z in $zoneIds.Keys) { $zz = Parse-WhZone $zp[$z]; if ($zz) { $lib.zones[$z] = $zz } }

    # guide hints per boss name (to compare against)
    $guideBoss = @{}
    foreach ($r in $req) { if ($r.boss -and $r.place) { $guideBoss[$r.boss] = (Resolve-GuidePlace $r.place) } }

    # ---- 4. npcs
    foreach ($n in $npcIds.Keys) {
        if (-not $Force -and $lib.npcs.Contains($n)) { continue }
        $w = Parse-WhNpc $p2["wh$n"]
        $wk = Parse-WikiText $p2["wk$n"]
        $name = if ($w) { $w.name } else { $npcIds[$n] }
        $e = [ordered]@{ name = $name; zoneId = $null; zone = ''; instance = ''; type = 'zone'; status = 'unverified'; evidence = [ordered]@{}; notes = @(); checked = $today }
        if ($w -and $w.zoneId) {
            $e.zoneId = $w.zoneId
            $z = $lib.zones["$($w.zoneId)"]
            if ($z) { $e.zone = $z.name; $e.evidence.wowhead = "$($z.name) ($($z.type))"
                      $e.type = if ($z.type -match 'Raid' -or $RaidZones -contains $z.name) { 'raid' } elseif ($z.type -match 'Dungeon|Instance' -or $InstanceInfo.Contains($z.name)) { 'dungeon' } else { 'zone' } }
        }
        $wikiText = ''
        if ($wk) {
            $loc = Get-WikiField $wk 'location'; $ins = Get-WikiField $wk 'instance'
            $cats = (([regex]::Matches($wk, '\[\[Category:([^\]]+)\]\]') | ForEach-Object { $_.Groups[1].Value }) -join '; ')
            $wikiText = "$loc | $ins | $cats"
            $e.evidence.wiki = ("$ins / $loc").Trim(' /')
            # seasonal / world-event NPCs (Darkmoon Faire, Scourge Invasion, ...)
            $ev = [regex]::Match($wk, '\{\{WorldEvent/([^}|]+)')
            if ($ev.Success) { $e.event = $ev.Groups[1].Value.Trim() }
            elseif ("$loc $cats" -match 'Darkmoon Faire') { $e.event = 'Darkmoon Faire' }
        } else { $e.evidence.wiki = '(no wiki page)' }
        $g = $guideBoss[$name]; if ($g) { $e.evidence.guide = $g }

        if ($e.zone -and $InstanceInfo.Contains($e.zone)) {
            $ww = Find-Wing $e.zone $wikiText                       # wiki NPC page
            $rw = Find-RosterWing $e.zone $name                     # wiki instance page roster
            $gw = if ($g) { Find-Wing $e.zone $g } else { $null }   # guide text
            if ($rw) { $e.evidence.roster = $rw }
            $wiki = $ww; if (-not $wiki) { $wiki = $rw }
            if ($ww -and $rw -and $ww -ne $rw) { $e.instance = $ww; $e.status = 'conflict'; $e.notes += "Wiki NPC page says $ww, wiki instance page lists it under $rw" }
            elseif ($wiki -and $gw -and $wiki -ne $gw) { $e.instance = $wiki; $e.status = 'corrected'; $e.notes += "Guide says $gw, Warcraft Wiki says $wiki (zone $($e.zone) confirmed by Wowhead)" }
            elseif ($wiki) { $e.instance = $wiki; $e.status = 'verified' }
            elseif ($gw)   { $e.instance = $gw; $e.status = 'partial'; $e.notes += "Wing only from the guide; Wowhead confirms $($e.zone)" }
            else           { $e.instance = $e.zone; $e.status = 'partial'; $e.notes += "Wing unknown inside $($e.zone)" }
        } elseif ($e.zone) {
            $e.instance = $e.zone
            $zn = [regex]::Escape($e.zone)
            $wikiLoc = if ($wk) { ((Get-WikiField $wk 'location') + ' ' + (Get-WikiField $wk 'instance')).Trim() } else { '' }
            if ($wikiText -match $zn) { $e.status = 'verified' }
            elseif (-not $wk -or -not $wikiLoc) {
                if ($g -and $g -eq $e.zone) { $e.status = 'verified'; $e.notes += 'Forever-only NPC: Wowhead + guide agree' }
                elseif ($e.type -eq 'zone') { $e.status = 'verified'; $e.notes += 'Open-world NPC: location from Wowhead (Forever)' }
                else { $e.status = 'partial'; $e.notes += 'Only Wowhead knows this NPC' }
            }
            elseif ($e.type -eq 'zone') { $e.status = 'verified'; $e.notes += "Open-world NPC; wiki says $wikiLoc" }
            else { $e.status = 'conflict'; $e.notes += "Wowhead (Forever) says $($e.zone); Warcraft Wiki says $($e.evidence.wiki)" }
            if ($g -and $g -ne $e.zone -and $e.type -ne 'zone') { $e.notes += "Guide says $g" ; if ($e.status -eq 'verified') { $e.status = 'corrected' } }
        } else {
            $wi = if ($wikiText) { Get-WikiField $wk 'instance' } else { '' }
            if ($wi) { $e.instance = ($wi -replace '\s*\(Classic\)', ''); $e.type = 'dungeon'; $e.status = 'partial'; $e.notes += 'Location only from Warcraft Wiki' }
            elseif ($g) { $e.instance = $g; $e.type = 'dungeon'; $e.status = 'partial'; $e.notes += 'Location only from the guide' }
        }
        if ($e.type -ne 'zone' -and $e.instance) { $e.short = Get-Short $e.instance }
        $lib.npcs[$n] = $e
    }

    # ---- 5. quests
    foreach ($q in $questIds.Keys) {
        if (-not $Force -and $lib.quests.Contains($q)) { continue }
        $iq = Parse-IvQuest $p2["iq$q"]
        $wk = Parse-WikiText $p2["wq$q"]
        $e = [ordered]@{ name = $questIds[$q]; faction = ''; zone = ''; qtype = ''; instance = ''; status = 'unverified'; evidence = [ordered]@{}; notes = @(); checked = $today }
        if ($iq) { $e.faction = $iq.faction; $e.zone = $iq.zone; $e.qtype = $iq.type; $e.evidence.icyveins = "$($iq.type) / $($iq.faction) / $($iq.zone)"
                   $e.requires = @($iq.requires); $e.objective = $iq.objective }
        if ($wk) {
            $wf = Get-WikiField $wk 'faction'; $wc = Get-WikiField $wk 'category'
            $e.evidence.wiki = "$wf / $wc"
            if ($iq) {
                $e.status = 'verified'
                if ($wf -and $iq.faction -and $iq.faction -ne 'Both' -and $wf -ne $iq.faction) { $e.status = 'conflict'; $e.notes += "Faction: Icy Veins (Forever) $($iq.faction), wiki $wf" }
            }
        } elseif ($iq) { $e.status = 'partial'; $e.notes += 'Only Icy Veins (Forever) data' }
        # wiki page must be about this quest (same zone / dungeon), otherwise ignore it
        $wikiOk = [bool]$wk
        if ($wk -and $e.zone -and ($wk -notmatch [regex]::Escape($e.zone))) { $wikiOk = $false; $e.evidence.wiki = '(wiki page is about something else - ignored)'; if ($e.status -eq 'verified') { $e.status = 'partial' } }
        # faction: Icy Veins' field says "Both" for quests that are one-faction in game, so
        # a city suffix in the name or the wiki wins over it (Method's guide agrees with those).
        $nameFac = if ($e.name -match '\((Ironforge|Stormwind|Darnassus|Exodar)\)') { 'Alliance' } elseif ($e.name -match '\((Orgrimmar|Undercity|Thunder Bluff|Silvermoon)\)') { 'Horde' } else { '' }
        $wikiFac = if ($wikiOk) { ([regex]::Match((Get-WikiField $wk 'faction'), 'Alliance|Horde')).Value } else { '' }
        $e.factionIv = $e.faction
        if ($nameFac) { $e.faction = $nameFac; if ($e.factionIv -ne $nameFac) { $e.notes += "Faction from the quest name ($nameFac); Icy Veins says $($e.factionIv)" } }
        elseif ($wikiFac -and $e.factionIv -ne $wikiFac) { $e.faction = $wikiFac; $e.notes += "Faction from Warcraft Wiki ($wikiFac); Icy Veins says $($e.factionIv)" }
        if ($e.zone -and (Test-InstanceZone $lib $e.zone)) {
            $e.instance = $e.zone
            if ($InstanceInfo.Contains($e.zone)) {
                $wing = $null
                foreach ($nm in [regex]::Matches("$($e.objective)", "(?:slay|kill|defeat|destroy|slain)\s+((?:[A-Z][\w']+\s?)+(?:the\s+[A-Z][\w']+)?)")) {
                    $w2 = Find-RosterWing $e.zone $nm.Groups[1].Value.Trim(); if ($w2) { $wing = $w2; $e.notes += "Wing from objective: $($nm.Groups[1].Value.Trim()) is in $w2 (wiki roster)"; break }
                }
                if (-not $wing -and $wk -and $wk -match [regex]::Escape($e.zone)) { $wing = Find-Wing $e.zone $wk }
                if ($wing) { $e.instance = $wing }
            }
        }
        $lib.quests[$q] = $e
    }

    # ---- 6. items
    foreach ($r in $req) {
        $k = "$($r.id)"; $it = $items[$k]; $wh = $it.wh; $iv = $it.iv
        $e = [ordered]@{ name = $r.name; q = 1; icon = ''; slot = ''; armor = ''; classes = ''; random = $false; req = ''; stats = [ordered]@{}; effects = @()
                         sources = @(); checks = @(); status = 'verified'; checked = $today }
        if ($wh) {
            foreach ($f in 'name','q','icon','slot','armor','classes','random','bind','req','stats','effects') { $e[$f] = $wh[$f] }
        } else { $e.checks += @{ s = 'warn'; t = 'Wowhead has no Forever data for this item' }; $e.status = 'partial' }
        # name agreement
        $rn = if ($r.variant) { $r.name -replace ("\s+" + [regex]::Escape($r.variant) + "$"), "" } else { $r.name }   # "Mighty Armsplints of Magic" = random-suffix version
        $names = @($rn, $(if ($wh) { $wh.name }), $(if ($iv) { $iv.name })) | Where-Object { $_ } | Sort-Object -Unique
        if ($names.Count -gt 1) { $e.checks += @{ s = 'warn'; t = 'Names differ: ' + ($names -join ' / ') } }

        # whether a spec can use it is decided per spec in fetch.ps1 (Test-Fit); the library keeps facts only
        if ($r.component) { $e.component = $true }

        # drops: Wowhead and Icy Veins must name the same top npc
        if ($iv -and $iv.drops.Count) {
            foreach ($d in $iv.drops) {
                $by = @('icyveins')
                if ($wh -and $wh.dropBy -eq $d.npc) { $by += 'wowhead' }
                if ($r.boss -and $r.boss -eq $d.npc) { $by += 'guide' }
                $e.sources += [ordered]@{ type = 'drop'; npcId = $d.npcId; npc = $d.npc; chance = $d.chance; whChance = $(if ($wh -and $wh.dropBy -eq $d.npc) { $wh.dropChance } else { $null }); by = $by }
            }
            if ($wh -and $wh.dropBy -and -not ($iv.drops | Where-Object { $_.npc -eq $wh.dropBy })) { $e.checks += @{ s = 'warn'; t = "Wowhead says dropped by $($wh.dropBy), Icy Veins lists " + (($iv.drops | ForEach-Object { $_.npc }) -join ', ') } }
            if ($r.boss -and -not ($iv.drops | Where-Object { $_.npc -eq $r.boss })) { $e.checks += @{ s = 'warn'; t = "Guide says $($r.boss), but the databases do not list that NPC as a source" } }
        } elseif ($wh -and $wh.dropBy) {
            $by = @('wowhead'); if ($r.boss -eq $wh.dropBy) { $by += 'guide' }
            $e.sources += [ordered]@{ type = 'drop'; npcId = $NpcIdByName[$wh.dropBy]; npc = $wh.dropBy; chance = $wh.dropChance; by = $by }
            $e.checks += @{ s = 'warn'; t = "Only Wowhead lists a drop source ($($wh.dropBy)); Icy Veins has no drop data" }
        }
        if ($iv) {
            foreach ($q in $iv.quests) { $e.sources += [ordered]@{ type = 'quest'; questId = $q.id; quest = $q.name; by = @('icyveins') } }
            foreach ($v in $iv.soldBy) { $e.sources += [ordered]@{ type = 'vendor'; npcId = $v.npcId; npc = $v.npc; by = @('icyveins') } }
            if ($iv.crafted) {
                $prof = ([regex]::Match("$($r.text)", '(?i)tailoring|leatherworking|blacksmithing|engineering|alchemy|enchanting')).Value
                $e.sources += [ordered]@{ type = 'craft'; profession = $(if ($prof) { (Get-Culture).TextInfo.ToTitleCase($prof.ToLower()) } else { '' }); by = @('icyveins') + $(if ($prof) { @('guide') } else { @() }) }
            }
            if ($iv.lootedFrom.Count) { $e.lootedFrom = $iv.lootedFrom }
            foreach ($c in @($iv.containedIn)) { if ($c) { $e.sources += [ordered]@{ type = 'container'; itemId = $c.id; name = $c.name; by = @('icyveins') } } }
        } else { $e.checks += @{ s = 'warn'; t = 'Icy Veins database has no page for this item' }; $e.status = 'partial' }
        if ($e.req) {
            $rep = $e.req -split ' - '
            $e.sources += [ordered]@{ type = 'rep'; faction = $rep[0]; standing = $rep[1]; by = @('wowhead') }
        }
        if (-not $e.sources.Count) {
            if ("$($r.text)" -match '(?i)world drop|auction') { $e.sources += [ordered]@{ type = 'world'; by = @('guide') } }
            else { $e.checks += @{ s = 'warn'; t = "No source found in the databases (guide says: $($r.text))" }; $e.status = 'partial' }
        }
        # does the guide's stated source match the databases?
        $types = @($e.sources | ForEach-Object { $_.type })
        $gt = "$($r.text)"
        if ($gt) {
            $claim = if ($gt -match '(?i)tailoring|leatherworking|blacksmithing|engineering|alchemy|enchanting') { 'craft' }
                     elseif ($gt -match '(?i)quest') { 'quest' } elseif ($gt -match '(?i)sold by|ticket|vendor') { 'vendor' }
                     elseif ($gt -match '(?i)exalted|revered|honored') { 'rep' } elseif ($r.boss) { 'drop' } else { '' }
            if ($claim -eq 'drop' -and $types -notcontains 'drop') { $e.checks += @{ s = 'fix'; t = "Guide says '$gt', but the databases list it as: " + (($types | Sort-Object -Unique) -join ', ') } }
            elseif ($claim -and $claim -ne 'drop' -and $types.Count -and $types -notcontains $claim -and -not ($claim -eq 'rep' -and $types -contains 'vendor') -and -not ($claim -eq 'quest' -and $types -contains 'vendor') -and -not ($claim -eq 'quest' -and $types -contains 'container')) {
                $e.checks += @{ s = 'fix'; t = "Guide says '$gt', but the databases list it as: " + (($types | Sort-Object -Unique) -join ', ') } }
        }
        if ($e.checks | Where-Object { $_.s -eq 'reject' }) { $e.status = 'rejected' }
        elseif ($e.checks | Where-Object { $_.s -eq 'fix' }) { $e.status = 'corrected' }
        elseif ($e.checks | Where-Object { $_.s -eq 'warn' }) { if ($e.status -eq 'verified') { $e.status = 'warning' } }
        $lib.items[$k] = $e
    }
    # follow the chain: boxes an item comes out of (T0.5 set boxes) and items their
    # quests require (the T0 pieces, amulet pieces, ...), so we know where those drop.
    #   depth 0 guide item -> depth 1 box / quest component -> depth 2 the box quest's components
    if ($Depth -lt 2) {
        $next = [ordered]@{}
        foreach ($r in $req) { foreach ($s in @($lib.items["$($r.id)"].sources)) { if ($s -and $s.type -eq 'container' -and $s.name -match '\bSet$') {   # T0.5 set boxes only, not lockboxes / satchels
            $next["$($s.itemId)"] = @{ id = $s.itemId; name = $s.name; boss = ''; place = ''; text = ''; variant = ''; component = $true; box = $true } } } }
        # quests of a box (T0.5 set) -> every part; quests of guide items (depth 0) -> gear-quality parts only
        $boxQ = @{}; foreach ($r in $req) { if ($r.box) { foreach ($s in @($lib.items["$($r.id)"].sources)) { if ($s -and $s.type -eq 'quest') { $boxQ["$($s.questId)"] = 1 } } } }
        foreach ($q in $questIds.Keys) { $qq = $lib.quests[$q]; if ($qq -and ($Depth -eq 0 -or $boxQ.ContainsKey($q))) { foreach ($x in @($qq.requires)) {
            if ($x -and ($x.q -ge 2 -or $boxQ.ContainsKey($q))) { $next["$($x.id)"] = @{ id = $x.id; name = $x.name; boss = ''; place = ''; text = ''; variant = ''; component = $true } }
        } } }
        $comp = @($next.Values | Where-Object { -not $lib.items.Contains("$($_.id)") })
        if ($comp.Count) { & $Log "  following $($comp.Count) box / quest component(s)..."; Update-Library $lib $comp -Depth ($Depth + 1) -Log $Log | Out-Null }
    }
    $lib.updated = $today
    return $req.Count
}

# Apply hand-checked corrections from data\library-overrides.json
function Apply-Overrides($lib) {
    $o = Read-Json $OverFile
    if (-not $o) { return }
    foreach ($sec in 'npcs','quests','items') {
        if (-not $o.Contains($sec)) { continue }
        foreach ($k in $o[$sec].Keys) {
            if ($k -like '_*') { continue }
            if (-not $lib[$sec].Contains($k)) { continue }
            foreach ($f in $o[$sec][$k].Keys) { $lib[$sec][$k][$f] = $o[$sec][$k][$f] }
            if ($lib[$sec][$k].Contains('status') -and -not $o[$sec][$k].Contains('status')) { $lib[$sec][$k].status = 'manual' }
        }
    }
}

# ======================================================================
# Icy Veins guide parser
# ======================================================================
function Get-SlotKey([string]$label) {
    switch -Regex ($label.ToLower().Trim()) {
        '^(helm|head)'         { return 'head' }
        '^neck'                { return 'neck' }
        '^shoulder'            { return 'shoulders' }
        '^(cloak|back)'        { return 'back' }
        '^chest'               { return 'chest' }
        '^(bracer|wrist)'      { return 'wrist' }
        '^hand'                { return 'hands' }
        '^(waist|belt)'        { return 'waist' }
        '^leg'                 { return 'legs' }
        '^(feet|boot)'         { return 'feet' }
        '^(glove|gauntlet)'    { return 'hands' }
        '^ring'                { return 'ring' }
        '^trinket'             { return 'trinket' }
        '^(two.?hand|2h|staff|staves)' { return 'twohand' }
        '^(slow |dagger |one.?handed )?main.?hand' { return 'mainhand' }
        '^(melee weapon|weapon|one.?hand)' { return 'mainhand' }
        '^(off.?hand|shield)'  { return 'offhand' }
        '^(ranged|relic|idol|wand|libram|totem)' { return 'relic' }
        '\bweapons?\b'         { return 'mainhand' }   # 'Unsealed Wrath Weapons': the real slot comes from the item
        default                { return $null }
    }
}
$LinkRx = 'class="wow-tooltip spell_icon_span q(\d)" data-iv-tooltip="wowf/(\w+)/(\d+)"[^>]*>\s*<img class="spell_icon" src="([^"]+)"[^>]*>\s*<span>(.*?)</span>\s*</a>'
function New-Link($m) { return [ordered]@{ id = [int]$m.Groups[3].Value; kind = $m.Groups[2].Value; q = [int]$m.Groups[1].Value; icon = $m.Groups[4].Value; name = (Clean $m.Groups[5].Value) } }

# $Set: which gear set on pages with several (Feral cat / bear ...); $Skip: option headings of the other sets
function Parse-IcyVeins([string]$html, [int]$Set = 0, [string]$Skip = '') {
    $res = [ordered]@{ tabs = @(); alts = [ordered]@{}; updated = ''; changelog = @() }
    $m = [regex]::Match($html, 'guide-header__updated-date[^>]*>(.*?)<'); if ($m.Success) { $res.updated = Clean $m.Groups[1].Value }
    $ci = $html.IndexOf('id="changelog"')
    if ($ci -ge 0) {
        $seg = $html.Substring($ci, [Math]::Min(6000, $html.Length - $ci))
        $end = $seg.IndexOf('Show more'); if ($end -gt 0) { $seg = $seg.Substring(0, $end) }
        $txt = Clean ($seg -replace '^id="changelog"[^>]*>', '')
        $res.changelog = @([regex]::Matches($txt, '(\d{1,2} \w{3}\.? \d{4}):\s*(.+?)(?=\s\d{1,2} \w{3}\.? \d{4}:|$)') | Select-Object -First 5 |
            ForEach-Object { [ordered]@{ date = $_.Groups[1].Value; text = $_.Groups[2].Value.Trim() } })
    }
    $altHead  = [regex]::Match($html, '<h2[^>]*>\s*(<[^>]+>\s*)*(Other|Gear) Options by Slot')
    $altStart = if ($altHead.Success) { $altHead.Index } else { $html.Length }
    $tabs = @([regex]::Matches($html, '<span id="(bis_\d+_\d+)_button">(.*?)</span>') | Where-Object { $_.Groups[1].Value -match "^bis_$($Set)_" })
    for ($t = 0; $t -lt $tabs.Count; $t++) {
        $tid = $tabs[$t].Groups[1].Value; $from = $html.IndexOf("id=`"$tid`""); if ($from -lt 0) { continue }
        # ends where the next tab of any set begins (sets follow each other on the page)
        $nx = [regex]::Match($html.Substring($from + 10), 'id="bis_\d+_\d+"')
        $to = if ($nx.Success) { [Math]::Min($from + 10 + $nx.Index, $altStart) } else { $altStart }
        if ($to -le $from) { $to = $altStart }
        $seg = $html.Substring($from, $to - $from)
        $items = @()
        foreach ($block in ($seg -split '<div class="bis_item[ "]' | Select-Object -Skip 1)) {
            $lm = [regex]::Match($block, $LinkRx); if (-not $lm.Success) { continue }
            $slot = Get-SlotKey (Clean ([regex]::Match($block, 'bis_item_slot">(.*?)<').Groups[1].Value)); if (-not $slot) { continue }
            $e = [ordered]@{ slot = $slot; item = (New-Link $lm); drop = ''; enchant = $null }
            $di = $block.IndexOf('bis_item_drop">')
            if ($di -ge 0) {
                $rest = $block.Substring($di + 15)
                $cut = @($rest.IndexOf('<span class="bis_item_enchant"'), $rest.IndexOf('</div>')) | Where-Object { $_ -ge 0 } | Sort-Object | Select-Object -First 1
                if ($null -ne $cut) { $rest = $rest.Substring(0, $cut) }
                $e.drop = Clean $rest
            }
            $ei = $block.IndexOf('bis_item_enchant'); if ($ei -ge 0) { $em = [regex]::Match($block.Substring($ei), $LinkRx); if ($em.Success) { $e.enchant = New-Link $em } }
            $items += $e
        }
        $res.tabs += [ordered]@{ id = $tid; name = (Clean $tabs[$t].Groups[2].Value); desc = (Clean ([regex]::Match($seg, "(?s)class='bis_description'>(.*?)</div>").Groups[1].Value)); items = $items }
    }
    if ($altHead.Success) {
        $endM = [regex]::Match($html.Substring($altStart), '<h2[^>]*>\s*(<[^>]+>\s*)*Best Enchants')
        $sec = $html.Substring($altStart, $(if ($endM.Success) { $endM.Index } else { [Math]::Min(80000, $html.Length - $altStart) }))
        $heads = @([regex]::Matches($sec, '<h3 id="([^"]+)">(.*?)</h3>'))
        for ($h = 0; $h -lt $heads.Count; $h++) {
            $hname = Clean $heads[$h].Groups[2].Value
            if ($Skip) {
                $mk = @([regex]::Matches($sec.Substring(0, $heads[$h].Index), 'rotation_(?:line|switch)_(\w+?)_on')) | Select-Object -Last 1
                if ($hname -match $Skip -or ($mk -and $mk.Groups[1].Value -match $Skip)) { continue }
            }
            $slot = Get-SlotKey $hname; if (-not $slot) { continue }
            $s1 = if ($h + 1 -lt $heads.Count) { $heads[$h + 1].Index } else { $sec.Length }
            $part = $sec.Substring($heads[$h].Index, $s1 - $heads[$h].Index)
            $list = @()
            # two layouts: "<li>link - source</li>" or table rows "<td>link</td><td>category</td><td>stats</td><td>source</td>"
            $rows = @([regex]::Matches($part, '(?s)<li>(.*?)</li>') | ForEach-Object { $_.Groups[1].Value })
            foreach ($tr in [regex]::Matches($part, '(?s)<tr>(.*?)</tr>')) {
                $tds = @([regex]::Matches($tr.Groups[1].Value, '(?s)<td[^>]*>(.*?)</td>') | ForEach-Object { $_.Groups[1].Value })
                if ($tds.Count -ge 2) { $rows += ($tds[0] + ' - ' + $tds[-1]) }
            }
            foreach ($row in $rows) {
                $lm = [regex]::Match($row, $LinkRx); if (-not $lm.Success) { continue }
                $after = Clean ($row.Substring($lm.Index + $lm.Length))
                $variant = ''
                $vm = [regex]::Match($after, '^\(([^)]*)\)')
                if ($vm.Success) {
                    $vx = [regex]::Match($vm.Groups[1].Value, "(?i)\bof ([A-Za-z' ]+?)(`"|\s+version|$)")
                    if ($vx.Success) { $variant = 'of ' + (Get-Culture).TextInfo.ToTitleCase($vx.Groups[1].Value.ToLower()) }
                    $after = $after.Substring($vm.Length).Trim()
                }
                $note = $after.TrimStart('-', ' ').Trim()
                $a = [ordered]@{ item = (New-Link $lm); variant = $variant; note = $note; boss = ''; place = ''; twoHand = ($slot -eq 'twohand') }
                $dm = [regex]::Match($note, '(?i)Dropped by (.+?) in (.+?)\.?\s*$')
                if (-not $dm.Success -and $note -notmatch '(?i)quest|craft|tailor|leather|smith|engineer|alchem|enchant|sold|vendor|exalted|revered|honored|friendly|world|zone drop|auction|set \d|ticket|faire') {
                    $dm = [regex]::Match($note, '^(.+?) in (.+?)\.?\s*$') }   # table layout: "General Drakkisath in UBRS."
                if ($dm.Success) { $a.boss = $dm.Groups[1].Value.Trim(); $a.place = $dm.Groups[2].Value.Trim() }
                $list += $a
            }
            if ($slot -eq 'twohand') { $slot = 'mainhand' }
            if ($res.alts.Contains($slot)) { $res.alts[$slot] = @($res.alts[$slot]) + $list } else { $res.alts[$slot] = $list }
        }
    }
    return $res
}

# Guide -> verification requests (one per unique item, with the guide's claims)
function Get-GuideRequests($g) {
    $req = [ordered]@{}
    foreach ($T in $g.tabs) { foreach ($e in $T.items) {
        $k = "$($e.item.id)"
        if (-not $req.Contains($k)) { $req[$k] = @{ id = $e.item.id; name = $e.item.name; boss = ''; place = ''; text = $e.drop; variant = '' } }
        elseif (-not $req[$k].text) { $req[$k].text = $e.drop }
    } }
    foreach ($s in $g.alts.Keys) { foreach ($a in $g.alts[$s]) {
        $k = "$($a.item.id)"
        if (-not $req.Contains($k)) { $req[$k] = @{ id = $a.item.id; name = $a.item.name; boss = ''; place = ''; text = ''; variant = '' } }
        if ($a.boss) { $req[$k].boss = $a.boss; $req[$k].place = $a.place }
        if (-not $req[$k].text) { $req[$k].text = $a.note }
        if ($a.variant) { $req[$k].variant = $a.variant }
    } }
    # BiS-grid text that is just a boss name counts as a boss claim
    foreach ($k in $req.Keys) { if (-not $req[$k].boss -and $req[$k].text -and $req[$k].text -notmatch '(?i)quest|tailor|leather|enchant|sold|ticket|exalted|world|auction|smith|engineer|alchem|\?|!') { $req[$k].boss = $req[$k].text } }
    return @($req.Values)
}

# ======================================================================
# Wiki instance pages list bosses per wing: an independent wing source.
# ======================================================================
$RosterPages = @{
    'Blackrock Spire' = @( @{ wing = 'Lower Blackrock Spire'; page = 'Lower Blackrock Spire'; sections = @('Encounters') },
                           @{ wing = 'Upper Blackrock Spire'; page = 'Upper Blackrock Spire (Classic)'; sections = @('Encounters') } )
    'Stratholme'      = @( @{ wing = 'Stratholme - Living'; page = 'Stratholme (Classic)'; sections = @('Scarlet side', 'Main Gate side') },
                           @{ wing = 'Stratholme - Undead'; page = 'Stratholme (Classic)'; sections = @('Undead side', 'Service Entrance side') } )
    'Dire Maul'       = @( @{ wing = 'Dire Maul East';  page = 'Dire Maul'; sections = @('[[Warpwood Quarter]]') },
                           @{ wing = 'Dire Maul West';  page = 'Dire Maul'; sections = @('[[Capital Gardens]]') },
                           @{ wing = 'Dire Maul North'; page = 'Dire Maul'; sections = @('[[Gordok Commons]]') } )
}
$script:Rosters = $null
function Get-WikiSection([string]$w, [string]$title) {
    $hs = @([regex]::Matches($w, '(?m)^(={2,6})\s*(.*?)\s*\1\s*$'))
    for ($i = 0; $i -lt $hs.Count; $i++) {
        if ($hs[$i].Groups[2].Value -ne $title) { continue }
        $lvl = $hs[$i].Groups[1].Value.Length; $start = $hs[$i].Index + $hs[$i].Length; $end = $w.Length
        for ($j = $i + 1; $j -lt $hs.Count; $j++) { if ($hs[$j].Groups[1].Value.Length -le $lvl) { $end = $hs[$j].Index; break } }
        return $w.Substring($start, $end - $start)
    }
    return ''
}
function Find-RosterWing([string]$zone, [string]$npc) {
    if (-not $RosterPages.ContainsKey($zone)) { return $null }
    if ($null -eq $script:Rosters) {
        $script:Rosters = @{}
        $pages = @{}; foreach ($z in $RosterPages.Keys) { foreach ($r in $RosterPages[$z]) { $pages[$r.page] = (Get-WikiUrl $r.page) } }
        $txt = Get-Texts $pages $WikiUA
        foreach ($z in $RosterPages.Keys) { foreach ($r in $RosterPages[$z]) {
            $w = Parse-WikiText $txt[$r.page]
            $seg = ''; if ($w) { foreach ($s in $r.sections) { $seg += (Get-WikiSection $w $s) + "`n" } }
            $script:Rosters["$z|$($r.wing)"] = $seg
        } }
    }
    $hits = @($RosterPages[$zone] | Where-Object { $script:Rosters["$zone|$($_.wing)"] -match [regex]::Escape($npc) } | ForEach-Object { $_.wing })
    if ($hits.Count -eq 1) { return $hits[0] }
    return $null
}

# ======================================================================
# Display source for an item, derived from verified library facts.
# ======================================================================
$HordeReps    = 'The Defilers|Frostwolf Clan|Warsong Outriders|Orgrimmar|Thunder Bluff|Undercity|Darkspear Trolls'
$AllianceReps = 'League of Arathor|Stormpike Guard|Silverwing Sentinels|Stormwind|Ironforge|Darnassus|Gnomeregan Exiles'
# The user only plays Alliance. Items that need the other faction are left out.
$PlayerFaction = 'Alliance'
# which faction an item's reputation requirements lock it to ('' = none or both, e.g. AV rewards ask for Stormpike Guard OR Frostwolf Clan)
function Get-RepSide($reps) {
    $h = @($reps | Where-Object { "$_" -match $HordeReps }).Count; $a = @($reps | Where-Object { "$_" -match $AllianceReps }).Count
    if ($h -and -not $a) { return 'Horde' }; if ($a -and -not $h) { return 'Alliance' }; return ''
}
# stat vector -> comparable text (faction twins have identical stats)
function Get-SvKey($sv) { if (-not $sv) { return '' }; return (@($sv.Keys | Sort-Object | ForEach-Object { "$_=$($sv[$_])" }) -join ';') }
$OtherFaction  = 'Horde'

# Drops that only Wowhead's item tooltip names ("Dropped by: Elder Minderel") come without an NPC id, and the new
# WoW Forever bosses are not on Warcraft Wiki. Find them through Wowhead Forever itself (user 2026-12-12: "wowhead
# forever clearly notes where items are dropped"): its search gives the NPC id, the NPC tooltip the zone, the zone
# tooltip whether it is a raid or dungeon. They are saved in the library like any NPC. Returns how many were added.
# where Wowhead's search or NPC tooltip falls short (checked on wowhead.com/forever 2026-12-12): the search misses
# Kathris and Tracker Stillwind (their tooltips have the zone once the id is known); Gharalis and Nythus have no map
# but are criteria of Wowhead's "Defeat the following encounters in Hyjal Summit"; Blackmaw Behemoth is the boss of
# Wowhead's "New Dungeon in WoW: Forever" Blackmaw Hold
$WhNpcHints = @{
    'Kathris' = @{ id = 250077 }; 'Tracker Stillwind' = @{ id = 250074 }
    'Gharalis the Abyssal' = @{ id = 250075; zone = 'Hyjal Summit'; type = 'raid' }; 'Nythus the Dreambound' = @{ id = 250078; zone = 'Hyjal Summit'; type = 'raid' }
    'Blackmaw Behemoth' = @{ id = 247207; zone = 'Blackmaw Hold'; type = 'dungeon' }
}
# Items the databases give no source for, but Forever Leveling BiS names the boss that drops them (v1.16.2 added
# Grovekeeper etc. pieces dropped straight from Hyjal Summit bosses): use that boss (its NPC id is checked on Wowhead)
# Items whose stats changed in the game (Forever Leveling BiS has the new ones, e.g. the buffed Hyjal raid gear, v1.18):
# the stats text on the site comes from the Wowhead tooltip read when the item was added, so read it again where the
# primary stats differ from Forever Leveling BiS's. Once per item and addon version (flbCk), as a tooltip that still
# differs would be read every run. Clears svVer so Update-Tooltips reads the item's stat values again too.
function Update-StaleStats($lib, $flb, [scriptblock]$Log = { param($m) Write-Host $m }) {
    if (-not $flb -or -not $flb.items) { return 0 }
    $ver = [regex]::Match("$($flb.source)", 'v[\d.]+').Value
    $map = [ordered]@{ int = 'Intellect'; sta = 'Stamina'; spi = 'Spirit'; agi = 'Agility'; str = 'Strength'; splpwr = 'SpellPower'; splpen = 'Pierce' }   # (Decayer's Drape had lost its spell power)
    $stale = @()
    foreach ($k in @($lib.items.Keys)) {
        $it = $lib.items[$k]; $f = $flb.items.$k
        $tag = $(if ($f -and $f.whCk) { "$ver+wh$($f.whCk)" } else { $ver })   # (an item on Wowhead's stats: wowhead-guard.ps1)
        if (-not $f -or -not $f.stats -or $f.rand -or $it.random -or -not $it.stats -or ("$($it.flbCk)" -eq $tag -and -not ($f.stats.splpen -and -not $it.stats.Pierce))) { continue }
        foreach ($fk in $map.Keys) { if ([int]$f.stats.$fk -ne [int]$it.stats[$map[$fk]]) { $stale += $k; break } }
    }
    if (-not $stale.Count) { return 0 }
    & $Log "  stats changed in the game for $($stale.Count) item(s) - reading their Wowhead tooltips again..."
    $u = @{}; foreach ($k in $stale) { $u[$k] = "https://nether.wowhead.com/forever/tooltip/item/$k" }
    $pages = Get-Texts $u; $n = 0
    foreach ($k in $stale) {
        $w = Parse-WhItem $pages[$k]; if (-not $w -or $w.name -ne $lib.items[$k].name) { continue }   # failed: next run
        $f = $flb.items.$k; $lib.items[$k].stats = $w.stats; $lib.items[$k].effects = @($w.effects); $lib.items[$k].flbCk = $(if ($f.whCk) { "$ver+wh$($f.whCk)" } else { $ver })
        if ($lib.items[$k].Contains('svVer')) { $lib.items[$k].Remove('svVer') }
        $n++
    }
    return $n
}
# reputation names Forever Leveling BiS gives only by id (Wowhead's faction pages are not readable; add new ones here)
$FlbRepNames = @{ 2819 = 'The Watchers' }
$FlbStanding = @{ 4 = 'Neutral'; 5 = 'Friendly'; 6 = 'Honored'; 7 = 'Revered'; 8 = 'Exalted' }
# Items the databases know no source for get Forever Leveling BiS's (user 2026-12-16: "i generally don't want any item
# with a "other" as this would mean, the site doesn't show where to farm it"): its boss (with NPC id), else the
# dungeon / raid it drops in (a chest, "Trash", or a boss it doesn't name yet), its quests, its reputation, or a world drop.
function Add-FlbDropSources($lib) {
    if (-not $FlbI) { return 0 }
    $n = 0
    $sideName = @{ 1 = 'Alliance'; 2 = 'Horde' }
    foreach ($k in @($lib.items.Keys)) {
        $it = $lib.items[$k]; $had = @($it.sources | Where-Object { $_ })
        # sources taken from Forever Leveling BiS before are taken again each run: it names more bosses as it learns them
        # (King's Covenant: "a boss (not named yet)", now Valdrus Blackthorne). Others' sources stay.
        if ($had.Count -and @($had | Where-Object { (@($_.by) -join ',') -ne 'flb' }).Count) { continue }
        $fs = @(@($FlbI.items.$k.src) | Where-Object { $_ }); if (-not $fs.Count) { continue }
        $out = @(); $what = @()
        foreach ($f in $fs) {
            # its dungeon / raid (every zn of its drops is one: its instance table), as the site names it
            $zn = $(if ($f.zn) { ConvertTo-SiteInstance $f.zn } elseif ($f.z -and $lib.zones.Contains("$($f.z)")) { $lib.zones["$($f.z)"].name } else { '' })
            $zt = $(if ($f.raid) { 'raid' } elseif ($f.zn) { 'dungeon' } elseif ($f.z -and $lib.zones.Contains("$($f.z)")) { "$($lib.zones["$($f.z)"].type)".ToLower() } else { '' })
            if ($f.t -eq 'drop' -and $f.npc -and $f.nm -and $f.nm -ne 'Trash') {
                $out += [ordered]@{ type = 'drop'; npcId = [int]$f.npc; npc = $f.nm; chance = $null; by = @('flb') }; $what += "dropped by $($f.nm)"
            } elseif ($f.t -eq 'drop' -and $zn -and $zt -in 'dungeon', 'raid') {
                $boss = $(if (-not $f.nm -or $f.nm -eq 'Trash') { 'Trash mobs' } elseif ($f.nm -eq 'Unknown boss') { 'a boss (not named yet)' } else { $f.nm })
                $out += [ordered]@{ type = 'drop'; npc = $boss; zoneInst = $zn; zoneType = $zt; chance = $null; by = @('flb') }; $what += "$boss in $zn"
            } elseif ($f.t -eq 'quest' -and $f.q) {
                if (-not $lib.quests.Contains("$($f.q)")) {
                    $rz = $(if ($f.rz -and $lib.zones.Contains("$($f.rz)")) { $lib.zones["$($f.rz)"].name } else { '' })
                    $lib.quests["$($f.q)"] = [ordered]@{ name = $f.qn; faction = $(if ($sideName[[int]$f.side]) { $sideName[[int]$f.side] } else { 'Both' })
                        zone = $(if ($f.z -and $lib.zones.Contains("$($f.z)")) { $lib.zones["$($f.z)"].name } else { '' }); qtype = ''; instance = $rz; status = 'partial'; by = @('flb') }
                }
                $out += [ordered]@{ type = 'quest'; questId = [int]$f.q; quest = $f.qn; by = @('flb') }; $what += "quest $($f.qn)"
            } elseif ($f.t -eq 'vendor' -and $f.rep) {
                $rn = $FlbRepNames[[int]$f.rep]; if (-not $rn) { continue }
                $st = $(if ($FlbStanding[[int]$f.rs]) { $FlbStanding[[int]$f.rs] } else { 'Friendly' })
                $out += [ordered]@{ type = 'rep'; faction = $rn; standing = $st; by = @('flb') }; $what += "$rn ($st)"
            } elseif ($f.t -in 'boe', 'drop') {
                $out += [ordered]@{ type = 'world'; by = @('flb') }; $what += 'world drop'
            }
        }
        if (-not $out.Count) { continue }
        if ($had.Count -and (ConvertTo-Json @($had) -Compress -Depth 6) -eq (ConvertTo-Json @($out) -Compress -Depth 6)) { continue }   # (unchanged)
        $it.sources = $out
        $it.checks = @(@($it.checks) | Where-Object { $_ -and $_.t -notmatch '^No source found|^Source from Forever Leveling BiS' }) + @(@{ s = 'info'; t = "Source from Forever Leveling BiS: $(($what | Select-Object -Unique) -join ', ')" })
        $n++
    }
    # a quest reward that needs a raid drop (Head of Onyxia): the quest's farm place is that raid
    foreach ($p in $FlbI.items.PSObject.Properties) { foreach ($f in @($p.Value.src)) {
        if (-not ($f -and $f.q -and $f.rz) -or -not $lib.quests.Contains("$($f.q)") -or $lib.quests["$($f.q)"].instance) { continue }
        if (-not $lib.zones.Contains("$($f.rz)")) { try { $z = Parse-WhZone (Invoke-WebRequest -UseBasicParsing -TimeoutSec 20 "https://nether.wowhead.com/forever/tooltip/zone/$($f.rz)").Content; if ($z) { $lib.zones["$($f.rz)"] = $z } } catch {} }
        if ($lib.zones.Contains("$($f.rz)")) { $lib.quests["$($f.q)"].instance = $lib.zones["$($f.rz)"].name; $n++ }
    } }
    return $n
}
function Update-IdlessDropNpcs($lib, [scriptblock]$Log = {}) {
    $known = @{}; foreach ($k in @($lib.npcs.Keys)) { $known["$($lib.npcs[$k].name)"] = 1 }
    $names = @{}; foreach ($k in @($lib.items.Keys)) { foreach ($s in @($lib.items[$k].sources)) { if ($s -and $s.type -eq 'drop' -and -not $s.npcId -and $s.npc -and -not $known.ContainsKey("$($s.npc)")) { $names["$($s.npc)"] = 0 } } }
    # a boss Forever Leveling BiS names with its NPC id that the library does not know yet: look that id up
    foreach ($k in @($lib.items.Keys)) { foreach ($s in @($lib.items[$k].sources)) { if ($s -and $s.type -eq 'drop' -and $s.npcId -and $s.npc -and @($s.by) -contains 'flb' -and -not $lib.npcs.Contains("$($s.npcId)")) { $names["$($s.npc)"] = [int]$s.npcId } } }
    $added = 0
    foreach ($nm in @($names.Keys)) {
        $flbId = $names[$nm]; $sr = $null
        if (-not $flbId) { try { $sr = (Invoke-WebRequest -UseBasicParsing -TimeoutSec 20 "https://www.wowhead.com/forever/search/suggestions-template?q=$([uri]::EscapeDataString($nm))").Content | ConvertFrom-Json } catch { $sr = $null; if (-not $WhNpcHints[$nm]) { & $Log "    Wowhead search failed for $nm"; continue } } }
        $best = $null; $hint = $WhNpcHints[$nm]
        $cands = @($sr.results | Where-Object { $_ -and $_.type -eq 1 -and $_.name -eq $nm })
        if ($flbId) { $cands = @([pscustomobject]@{ id = $flbId; name = $nm }) }
        elseif ($hint -and -not @($cands | Where-Object { $_.id -eq $hint.id }).Count) { $cands += [pscustomobject]@{ id = $hint.id; name = $nm } }
        foreach ($c in $cands) {
            try { $w = Parse-WhNpc (Invoke-WebRequest -UseBasicParsing -TimeoutSec 20 "https://nether.wowhead.com/forever/tooltip/npc/$($c.id)").Content } catch { continue }
            if (-not $w -or -not $w.zoneId) { continue }
            if (-not $lib.zones.Contains("$($w.zoneId)")) { try { $z = Parse-WhZone (Invoke-WebRequest -UseBasicParsing -TimeoutSec 20 "https://nether.wowhead.com/forever/tooltip/zone/$($w.zoneId)").Content; if ($z) { $lib.zones["$($w.zoneId)"] = $z } } catch {} }
            $z = $lib.zones["$($w.zoneId)"]; if (-not $z) { continue }
            $t = if ($z.type -match 'Raid' -or $RaidZones -contains $z.name) { 'raid' } elseif ($z.type -match 'Dungeon|Instance' -or $InstanceInfo.Contains($z.name)) { 'dungeon' } else { 'zone' }
            $cand = @{ id = "$($c.id)"; zoneId = $w.zoneId; zone = $z.name; type = $t }
            # several NPCs of that name: the one inside a raid / dungeon wins
            if (-not $best -or ($best.type -eq 'zone' -and $t -ne 'zone')) { $best = $cand }
        }
        if (-not $best -and $hint -and $hint.zone) { $best = @{ id = "$($hint.id)"; zoneId = $null; zone = $hint.zone; type = $hint.type } }
        if (-not $best) { & $Log "    no Wowhead location for $nm"; continue }
        $e = [ordered]@{ name = $nm; zoneId = $best.zoneId; zone = $best.zone; instance = $best.zone; type = $best.type; status = 'verified'
                         evidence = [ordered]@{ wowhead = "$($best.zone) (search + NPC tooltip)" }; notes = @('Forever-only NPC: id and location from Wowhead (Forever)'); checked = (Get-Date).ToString('yyyy-MM-dd'); byName = 1 }
        if ($best.type -ne 'zone') { $e.short = Get-Short $best.zone }
        $lib.npcs[$best.id] = $e; $added++; & $Log "    $nm -> $($best.zone) ($($best.type)), Wowhead NPC $($best.id)"
    }
    $script:NpcByNameIdx = $null
    return $added
}
# Bosses whose place was unknown when they were first looked up (Valdrus Blackthorne, 2026-12-11: Wowhead had no map
# for him yet, so his loot showed as a rare / outdoor drop). Wowhead adds the zone later, so ask its NPC tooltip again
# on every run until it answers. Hand-checked (manual) records are left alone. Returns how many got a place.
function Update-PlacelessNpcs($lib, [scriptblock]$Log = { param($m) }) {
    $ids = @{}
    foreach ($k in @($lib.items.Keys)) { foreach ($s in @($lib.items[$k].sources)) { if ($s -and $s.type -eq 'drop' -and $s.npcId) { $ids["$($s.npcId)"] = 1 } } }
    $found = 0
    foreach ($n in @($ids.Keys)) {
        $r = $lib.npcs[$n]
        if (-not $r -or $r.zone -or $r.zoneId -or $r.status -eq 'manual') { continue }
        try { $w = Parse-WhNpc (Invoke-WebRequest -UseBasicParsing -TimeoutSec 20 "https://nether.wowhead.com/forever/tooltip/npc/$n").Content } catch { continue }
        if (-not $w -or -not $w.zoneId) { continue }
        if (-not $lib.zones.Contains("$($w.zoneId)")) { try { $z = Parse-WhZone (Invoke-WebRequest -UseBasicParsing -TimeoutSec 20 "https://nether.wowhead.com/forever/tooltip/zone/$($w.zoneId)").Content; if ($z) { $lib.zones["$($w.zoneId)"] = $z } } catch { } }
        $z = $lib.zones["$($w.zoneId)"]; if (-not $z) { continue }
        $t = if ($z.type -match 'Raid' -or $RaidZones -contains $z.name) { 'raid' } elseif ($z.type -match 'Dungeon|Instance' -or $InstanceInfo.Contains($z.name)) { 'dungeon' } else { 'zone' }
        $inst = ''
        if ($t -ne 'zone') { $inst = $z.name; if ($InstanceInfo.Contains($z.name)) { $rw = Find-RosterWing $z.name $r.name; if ($rw) { $inst = $rw } } }
        $r.zoneId = $w.zoneId; $r.zone = $z.name; $r.instance = $inst; $r.type = $t; $r.status = 'partial'
        if ($inst) { $r.short = Get-Short $inst }
        if (-not $r.evidence) { $r.evidence = [ordered]@{} }
        $r.evidence.wowhead = "$($z.name) ($($z.type))"
        $r.notes = @(@($r.notes) + "$((Get-Date).ToString('yyyy-MM-dd')): Wowhead's NPC tooltip now gives the zone (it had none at the first check)")
        $r.checked = (Get-Date).ToString('yyyy-MM-dd')
        $found++; & $Log "    $($r.name) -> $($z.name) ($t), from Wowhead's NPC tooltip"
    }
    if ($found) { $script:NpcByNameIdx = $null }
    return $found
}
# Tier 1 tokens (Wowhead WoW Forever, checked 2026-12-12): a boss drops a Corrupted token per slot and class group,
# which a Mount Hyjal quest turns into the Tier 1 piece. Gloves and leggings tokens: no drop recorded yet.
$Tier1Groups = [ordered]@{ Warden = @('Hunter', 'Mage', 'Druid'); Sentinel = @('Paladin', 'Rogue', 'Priest'); Harbinger = @('Warrior', 'Shaman', 'Warlock') }
$Tier1Tokens = @{
    Head     = @{ name = 'Helm';       ids = @{ Warden = 279031; Sentinel = 279032; Harbinger = 279033 }; drops = @(@{ boss = 'Onyxia'; inst = "Onyxia's Lair" }) }
    Shoulder = @{ name = 'Pauldrons';  ids = @{ Warden = 279028; Sentinel = 279029; Harbinger = 279030 }; drops = @(@{ boss = 'Kathris'; inst = 'Hyjal Summit' }) }
    Chest    = @{ name = 'Chestguard'; ids = @{ Warden = 279024; Sentinel = 279025; Harbinger = 279026 }; drops = @(@{ boss = 'Valdrus Blackthorne'; inst = 'Hyjal Summit' }, @{ boss = 'The Wild King'; inst = 'Hyjal Summit' }) }
    Hands    = @{ name = 'Gloves';     ids = @{ Warden = 279034; Sentinel = 279035; Harbinger = 279036 }; drops = @() }
    Legs     = @{ name = 'Leggings';   ids = @{ Warden = 279037; Sentinel = 279038; Harbinger = 279039 }; drops = @() }
    Feet     = @{ name = 'Boots';      ids = @{ Warden = 279040; Sentinel = 279041; Harbinger = 279042 }; drops = @(@{ boss = 'Tracker Stillwind'; inst = 'Hyjal Summit' }) }
}
# PvP rank titles of the old Premier honor gear names (checked on wowhead.com/forever 2026-12-16: no vendor listed)
$PvpRanks = [ordered]@{ 'Knight-Lieutenant' = 'Alliance'; 'Knight-Captain' = 'Alliance'; 'Knight-Champion' = 'Alliance'; 'Lieutenant Commander' = 'Alliance'
    'Commander' = 'Alliance'; 'Field Marshal' = 'Alliance'; 'Grand Marshal' = 'Alliance'; 'Marshal' = 'Alliance'
    'Blood Guard' = 'Horde'; 'Legionnaire' = 'Horde'; 'Centurion' = 'Horde'; 'Champion' = 'Horde'; 'Lieutenant General' = 'Horde'
    'General' = 'Horde'; 'Warlord' = 'Horde'; 'High Warlord' = 'Horde' }
# items WoW Forever replaced by a piece of the same set: take that piece's source
# 226847 Darkmantle Shoulders: no source on Wowhead (Forever); the T0.5 rogue shoulders are 226826 Darkmantle Spaulders
$SourceAlias = @{ '226847' = '226826' }
# sources the databases do not have (checked on wowhead.com/forever 2026-12-16)
$ManualSources = @{
    '227808' = [ordered]@{ type = 'vendor'; label = 'Sold by Meilosh (Felwood, Timbermaw Hold) - needs Tailoring 290' }
}
# where a container comes from
$ContainerWhere = @{ '277534' = 'Gurubashi Arena chest, Stranglethorn Vale' }
# the NPC of that name (the one inside a dungeon / raid when several share it)
function Get-NpcByName($lib, [string]$nm) {
    if (-not $nm) { return $null }
    if (-not $script:NpcByNameIdx) { $script:NpcByNameIdx = @{}; foreach ($k in @($lib.npcs.Keys)) { $x = $lib.npcs[$k]; $nn = "$($x.name)"
        if (-not $script:NpcByNameIdx.ContainsKey($nn) -or ($script:NpcByNameIdx[$nn].type -eq 'zone' -and $x.type -ne 'zone')) { $script:NpcByNameIdx[$nn] = $x } } }
    return $script:NpcByNameIdx[$nm]
}
function Resolve-ItemSource($lib, [string]$id, [string]$guideText) {
    $it = $lib.items[$id]
    if (-not $it) { return $null }
    $src = [ordered]@{ type = 'other'; label = $guideText; instance = ''; short = ''; boss = ''; chance = $null; faction = ''; also = @(); status = $it.status }
    $drops = @($it.sources | Where-Object { $_.type -eq 'drop' } | ForEach-Object {
        $n = if ($_.npcId) { $lib.npcs["$($_.npcId)"] } else { $null }
        # a boss drop listed without its NPC id: the NPC of that name (found on Wowhead by Update-IdlessDropNpcs)
        if (-not $n -and $_.npc) {
            if (-not $script:NpcByNameIdx) { $script:NpcByNameIdx = @{}; foreach ($k in @($lib.npcs.Keys)) { $x = $lib.npcs[$k]; $nn = "$($x.name)"
                if (-not $script:NpcByNameIdx.ContainsKey($nn) -or ($script:NpcByNameIdx[$nn].type -eq 'zone' -and $x.type -ne 'zone')) { $script:NpcByNameIdx[$nn] = $x } } }
            $n = $script:NpcByNameIdx["$($_.npc)"] }
        # a boss on the roster is where the roster says (hand-checked library records stay as they are)
        $rp = $(if ($_.npc) { (Get-BossRoster).place["$($_.npc)".ToLower()] } else { $null })
        if ($rp -and -not ($n -and $n.status -eq 'manual')) { $n = [ordered]@{ name = $_.npc; zone = $rp.inst; instance = $rp.inst; type = $rp.type; short = (Get-Short $rp.inst); status = 'verified' } }
        # a drop Forever Leveling BiS knows only by its dungeon / raid (a chest, trash, an unnamed boss)
        if (-not $n -and $_.zoneInst) { $n = [ordered]@{ instance = $_.zoneInst; type = $_.zoneType; short = (Get-Short $_.zoneInst); status = 'partial' } }
        # the site's own record puts this boss in no dungeon / raid (none on Wowhead, or without a zone there - The Wild King,
        # Valdrus Blackthorne): where Forever Leveling BiS puts it. A boss Wowhead places outdoors is left as it is
        # (the lists check compares the two: check-data.ps1).
        if (-not ($n -and $n.type -in 'dungeon', 'raid') -and -not ($n -and $n.status -eq 'verified' -and $n.zone)) {
            $fp = Get-FlbBossPlaces
            $pl = $(if ($_.npcId -and $fp.id.ContainsKey("$($_.npcId)")) { $fp.id["$($_.npcId)"] } elseif ($_.npc) { $fp.name["$($_.npc)"] } else { $null })
            if ($pl) { $n = [ordered]@{ instance = $pl.inst; type = $pl.type; short = (Get-Short $pl.inst); status = 'partial' } }
        }
        [ordered]@{ npc = $_.npc; chance = $_.chance; wh = (@($_.by) -contains 'wowhead'); inst = $(if ($n) { $n.instance } else { '' }); itype = $(if ($n) { $n.type } else { '' }); short = $(if ($n) { $n.short } else { '' }); nstatus = $(if ($n) { $n.status } else { 'unverified' }) }
    } | Sort-Object { - [int]$_.wh }, { - [double]$_.chance })   # the boss Wowhead's item tooltip names ("Dropped by:") first (user 2026-12-17)
    $inst = @($drops | Where-Object { $_.itype -in 'dungeon', 'raid' -and ($_.chance -ge 1 -or $null -eq $_.chance) })   # no rate known = e.g. a tribute chest
    # a soulbound item can only come from its boss, however rare (Blade of Eternal Darkness: Princess Theradras 0.2%)
    if (-not $inst.Count -and $it.bind -eq 'BoP') { $inst = @($drops | Where-Object { $_.itype -in 'dungeon', 'raid' }) }
    # world drop = tradeable (BoE) item that many mobs drop, or only at tiny rates
    # (a BoE boss drop at a decent rate, like Wildheart Belt from Quartermaster Zigris, still counts as a dungeon drop)
    # the boss Wowhead's tooltip names is where it drops, never "World drop" (user 2026-12-17: that line has been right every time)
    # (except a tradeable item the named mob drops under 1% of the time: a real world drop, many mobs drop it)
    $hover = ($drops.Count -gt 0) -and $drops[0].wh -and -not ($it.bind -ne 'BoP' -and $null -ne $drops[0].chance -and $drops[0].chance -lt 1)
    if ($hover) { $inst = @($drops[0] | Where-Object { $_.itype -in 'dungeon', 'raid' }) }   # (its boss, however rare; outdoors: below)
    $isWorld = ($drops.Count -gt 0) -and -not $hover -and ($it.bind -ne 'BoP') -and (($null -ne $drops[0].chance -and $drops[0].chance -lt 5) -or ($drops.Count -ge 3 -and -not @($drops | Where-Object { $_.itype -in 'dungeon', 'raid' -and $_.chance -ge 5 }).Count))
    $allQ   = @($it.sources | Where-Object { $_.type -eq 'quest' } | ForEach-Object { $q = $lib.quests["$($_.questId)"]; if ($q) { $q } else { [ordered]@{ name = $_.quest; faction = ''; instance = '' } } })
    # the player is Alliance: other-faction quests do not count as a source
    $quests = @($allQ | Where-Object { $_.faction -ne $OtherFaction })
    $vendor = @($it.sources | Where-Object { $_.type -eq 'vendor' })
    $craft  = @($it.sources | Where-Object { $_.type -eq 'craft' })
    $rep    = @($it.sources | Where-Object { $_.type -eq 'rep' })
    $repAll = @(if (@($it.reps).Count) { $it.reps } else { $rep | ForEach-Object { "$($_.faction) - $($_.standing)" } })
    $repSide = Get-RepSide $repAll
    $cont   = @($it.sources | Where-Object { $_.type -eq 'container' -and $_.name -match '\bSet$' })   # T0.5 set boxes (not lockboxes)

    # T0.5: the piece comes from a set box (or directly) as the reward of a city quest that
    # wants the matching T0 piece. Show where that T0 piece drops.
    $chainQ = @()
    if ($cont.Count) {
        $box = $lib.items["$($cont[0].itemId)"]
        $chainQ = @(if ($box) { $box.sources | Where-Object { $_.type -eq 'quest' } | ForEach-Object { $lib.quests["$($_.questId)"] } | Where-Object { $_ -and $_.faction -ne $OtherFaction } })
    }
    if (-not $chainQ.Count -and -not $inst.Count) {
        $chainQ = @($quests | Where-Object { $qq = $_; @($qq.requires | Where-Object { $_ -and $_.q -ge 2 -and $lib.items.Contains("$($_.id)") -and $lib.items["$($_.id)"].slot -eq $it.slot }).Count })
    }
    if ($chainQ.Count -and -not $inst.Count) {
        $src.type = 'upgrade'; $src.box = $(if ($cont.Count) { $cont[0].name } else { '' }); $src.label = 'T0.5 upgrade'
        if ($chainQ.Count) {
            $q = $chainQ[0]; $src.quest = ($q.name -replace '\s*\((Ironforge|Stormwind|Darnassus|Orgrimmar|Undercity|Thunder Bluff)[^)]*\)', ''); $src.questZone = $q.zone
            $reqs = @($q.requires | Where-Object { $_ })
            $src.needs = @($reqs | ForEach-Object { if ($_.count -gt 1) { "$($_.count)x $($_.name)" } else { $_.name } })
            $match = $null; foreach ($x in $reqs) { $xi = $lib.items["$($x.id)"]; if ($xi -and $xi.slot -and $xi.slot -eq $it.slot) { $match = $x; break } }
            if (-not $match) { $match = @($reqs | Where-Object { $_.q -ge 3 }) | Select-Object -First 1 }
            foreach ($x in $reqs) {
                $cs = Resolve-ItemSource $lib "$($x.id)" ''
                if (-not $cs) { continue }
                if ($match -and $x.id -eq $match.id) {
                    $src.instance = $cs.instance; $src.short = $cs.short; $src.boss = $cs.boss; $src.chance = $cs.chance; $src.via = $x.name; $src.viaId = $x.id
                    $src.label = "$($x.name) -> hand in: $($src.quest) ($($q.zone))"; if ($cs.status -notin 'verified', 'manual', 'corrected') { $src.status = 'partial' }
                } else {
                    $src.also += [ordered]@{ instance = $cs.instance; short = $cs.short; boss = $(if ($cs.boss) { $cs.boss } else { $cs.label }); chance = $cs.chance; kind = 'component'; via = $(if ($x.count -gt 1) { "$($x.count)x $($x.name)" } else { $x.name }); viaId = $x.id; gear = [bool]($lib.items.Contains("$($x.id)") -and $lib.items["$($x.id)"].slot) }
                }
            }
        } else { $src.status = 'partial' }
    } elseif ($inst.Count -and -not $isWorld) {
        $d = $inst[0]
        $src.type = $d.itype; $src.instance = $d.inst; $src.short = $d.short; $src.boss = $d.npc; $src.chance = $d.chance
        $src.label = "$($d.npc)"; if ($d.nstatus -ne 'verified' -and $d.nstatus -ne 'manual' -and $d.nstatus -ne 'corrected') { $src.status = 'partial' }
    } elseif ($quests.Count) {
        $q = @($quests | Where-Object { $_.instance }) + @($quests | Where-Object { -not $_.instance }) | Select-Object -First 1
        $src.type = 'quest'; $src.label = $q.name; $src.instance = $q.instance; $src.short = $(if ($q.instance) { Get-Short $q.instance } else { '' })
        $facs = @($quests | ForEach-Object { $_.faction } | Where-Object { $_ } | Sort-Object -Unique)
        $src.faction = if ($facs -contains 'Both' -or ($facs -contains 'Horde' -and $facs -contains 'Alliance')) { '' } elseif ($facs.Count -eq 1) { $facs[0] } else { '' }
    } elseif ("$guideText" -match '(?i)questline') {
        $src.type = 'quest'; $src.label = $guideText
        if ($vendor.Count) { $src.label += ' - ' + (($vendor | ForEach-Object { $n = $lib.npcs["$($_.npcId)"]; "$($_.npc)" + $(if ($n -and $n.zone) { " ($($n.zone))" } else { '' }) }) -join ' / ') }
    } elseif ($craft.Count) {
        $src.type = 'craft'; $src.label = $(if ($craft[0].profession) { $craft[0].profession } else { 'Crafted' })
    } elseif ($rep.Count) {
        # label: the reputation of the faction being viewed when the item takes either
        $own = @($repAll | Where-Object { "$_" -notmatch $(if ($OtherFaction -eq 'Horde') { $HordeReps } else { $AllianceReps }) })
        $src.type = 'rep'; $src.label = $(if ($own.Count) { $own[0] } else { $repAll[0] }) -replace '^The ', ''
        $src.faction = $repSide
    } elseif ($vendor.Count) {
        $v = $vendor[0]; $n = $lib.npcs["$($v.npcId)"]
        $src.type = 'vendor'; $src.label = "Sold by $($v.npc)" + $(if ($n -and $n.zone) { " ($($n.zone))" } else { '' })
    } elseif ($drops.Count -and -not $isWorld -and ($drops[0].chance -ge 10 -or $hover)) {
        $d = $drops[0]; $src.type = 'rare'; $src.boss = $d.npc; $src.chance = $d.chance
        $n = $null; foreach ($s in $it.sources) { if ($s.npc -eq $d.npc -and $s.npcId) { $n = $lib.npcs["$($s.npcId)"] } }
        if (-not $n) { $n = Get-NpcByName $lib $d.npc }   # named without its NPC id (Wowhead's hover: Avalanchion)
        $src.label = "$($d.npc)" + $(if ($n -and $n.zone) { " ($($n.zone))" } else { '' })
    } elseif ($drops.Count -and $it.bind -eq 'BoP') {
        # soulbound: it can't be bought, so never "BoE / Auction House" - the one it drops from, however rare
        $d = $drops[0]; $src.type = 'rare'; $src.boss = $d.npc; $src.chance = $d.chance; $src.status = 'partial'
        $n = $null; foreach ($s in $it.sources) { if ($s.npc -eq $d.npc -and $s.npcId) { $n = $lib.npcs["$($s.npcId)"] } }
        if (-not $n) { $n = Get-NpcByName $lib $d.npc }   # named without its NPC id (Wowhead's hover: Avalanchion)
        $src.label = "$($d.npc)" + $(if ($n -and $n.zone) { " ($($n.zone))" } else { '' })
    } elseif ($drops.Count -or ($it.sources | Where-Object { $_.type -eq 'world' })) {
        $src.type = 'world'; $src.label = $(if ($it.bind -eq 'BoP') { 'World drop (bind on pickup)' } else { 'World drop (BoE / Auction House)' })
    } elseif ("$guideText" -match '(?i)world drop|zone drop') {
        $src.type = 'world'; $src.label = 'World drop' + $(if ("$guideText" -match '(?i)zone drop in (.+)$') { " ($($Matches[1]))" } else { ' (BoE / Auction House)' })
    } elseif ($allQ.Count) {
        $src.type = 'quest'; $src.label = $allQ[0].name; $src.faction = $OtherFaction   # only an other-faction quest
    }
    # Tier 1 (user 2026-12-12): set pieces Forever Leveling BiS lists as crafted from raid materials (Hyjal Summit /
    # Barrow Deeps essences + a recipe seal) are WoW Forever's Tier 1 sets, a source of their own next to T0.5
    if ($FlbI -and $FlbSetOf -and $FlbSetOf.ContainsKey($id) -and @(@($FlbI.items.$id.src) | Where-Object { $_ -and $_.t -eq 'crafted' -and $_.raid }).Count) {
        $src.type = 'tier1'; $src.label = "Tier 1 $([char]0x00B7) $($FlbSetOf[$id].name)"; $src.instance = ''; $src.short = ''; $src.boss = ''; $src.chance = $null
        # where it comes from = where its token drops (user 2026-12-12): the slot's Corrupted token of the class group
        $tk = $Tier1Tokens[[string]$it.slot]; $grp = $null
        foreach ($g in $Tier1Groups.Keys) { if ("$($it.classes)" -match "\b($($Tier1Groups[$g] -join '|'))\b") { $grp = $g; break } }
        if ($tk -and $grp) {
            $src.via = "Corrupted $($tk.name) of the $grp"; $src.viaId = $tk.ids[$grp]; $src.token = $src.via
            if ($tk.drops.Count) {
                $d0 = $tk.drops[0]; $src.instance = $d0.inst; $src.short = Get-Short $d0.inst; $src.boss = $d0.boss
                $src.label = "$($src.via) -> $($d0.boss)"
                foreach ($dx in @($tk.drops | Select-Object -Skip 1)) { $src.also += [ordered]@{ instance = $dx.inst; short = $(if ($dx.inst) { Get-Short $dx.inst } else { '' }); boss = $dx.boss; chance = $null; kind = 'drop'; via = $src.via; viaId = $src.viaId } }
            } else { $src.label = "$($src.via) (drop not known yet)" }
        }
    }
    # still no source (user 2026-12-16: no item may show "Other"): what the item itself and the guide say
    if ($src.type -eq 'other') {
        $nm = "$($it.name)"
        if ($SourceAlias.ContainsKey($id)) {
            # an older id of a piece WoW Forever replaced (same name / set): where the current piece comes from
            $al = Resolve-ItemSource $lib $SourceAlias[$id] $guideText
            if ($al -and $al.type -ne 'other') { $al.status = 'partial'; return $al }
        }
        if ($ManualSources.ContainsKey($id)) {
            $m = $ManualSources[$id]; foreach ($k in $m.Keys) { $src[$k] = $m[$k] }; $src.status = 'manual'
        } elseif ($nm -match "^Premier ($($PvpRanks.Keys -join '|'))'s (.+)$") {
            # PvP rank (honor) gear under an older name with the rank title: the vendor of the current piece if known
            $rk = $Matches[1]; $rest = $Matches[2]; $side = $PvpRanks[$rk]
            $cur = $null; foreach ($k in @($lib.items.Keys)) { if ("$($lib.items[$k].name)" -eq "Premier $rest") { $cur = $k; break } }
            $cs = if ($cur) { Resolve-ItemSource $lib $cur '' } else { $null }
            if ($cs -and $cs.type -eq 'vendor') { $src.type = 'vendor'; $src.label = $cs.label + " - PvP rank $rk" }
            else { $src.type = 'vendor'; $src.label = "Honor vendor - PvP rank $rk" }
            $src.pvpRank = $rk; $src.faction = $side
        } elseif ("$guideText" -match "(?i)\b(Friendly|Honored|Revered|Exalted) with (?:the )?([a-z'][a-z']*(?: [a-z'][a-z']*)*?)(?=\s*(?:\.|\(|$| the ))") {
            $src.type = 'rep'; $src.label = "$((Get-Culture).TextInfo.ToTitleCase($Matches[2])) - $((Get-Culture).TextInfo.ToTitleCase($Matches[1].ToLower()))"
        } elseif ("$guideText" -match "(?i)/\s*(?:the )?([a-z'][a-z' ]*?)\s*\((Friendly|Honored|Revered|Exalted)\)") {
            $src.type = 'rep'; $src.label = "$((Get-Culture).TextInfo.ToTitleCase($Matches[1].Trim())) - $((Get-Culture).TextInfo.ToTitleCase($Matches[2].ToLower()))"
        } elseif ($cont.Count -or @($it.sources | Where-Object { $_.type -eq 'container' }).Count) {
            $c0 = @($it.sources | Where-Object { $_.type -eq 'container' })[0]
            $src.type = 'world'; $src.label = "From $($c0.name)" + $(if ($ContainerWhere.ContainsKey("$($c0.itemId)")) { " ($($ContainerWhere["$($c0.itemId)"]))" } else { '' })
        }
    }
    if ($src.type -eq 'rep' -and $repSide -eq $OtherFaction) { $src.faction = $OtherFaction }
    # seasonal: every NPC source is a world-event NPC (or the guide says Darkmoon)
    $npcSrc = @($it.sources | Where-Object { $_.npcId -and ($_.type -eq 'vendor' -or ($_.type -eq 'drop' -and $_.chance -ge 1)) } | ForEach-Object { $lib.npcs["$($_.npcId)"] })
    $evs = @($npcSrc | Where-Object { $_ -and $_.event } | ForEach-Object { $_.event })
    if ($npcSrc.Count -and $evs.Count -eq $npcSrc.Count) { $src.seasonal = $evs[0] }
    elseif ("$guideText" -match '(?i)darkmoon') { $src.seasonal = 'Darkmoon Faire' }
    # other dungeons where it also drops (>= 1%) or where its quest is done
    foreach ($d in $inst) { if ($d.inst -ne $src.instance -or $d.npc -ne $src.boss) { $src.also += [ordered]@{ instance = $d.inst; short = $d.short; boss = $d.npc; chance = $d.chance; kind = 'drop' } } }
    foreach ($q in $quests) { if ($q.instance -and -not ($src.type -eq 'quest' -and $q.name -eq $src.label)) { $src.also += [ordered]@{ instance = $q.instance; short = (Get-Short $q.instance); boss = "Quest: $($q.name)"; chance = $null; kind = 'quest' } } }
    # quest components (e.g. T0 piece for a T0.5 upgrade): where do they drop?
    $need = @()
    foreach ($q in $quests) { foreach ($x in @($q.requires)) { if ($x -and $x.q -ge 2 -and $lib.items.Contains("$($x.id)")) {
        $need += $x.name
        $cs = Resolve-ItemSource $lib "$($x.id)" ''
        if ($cs -and $cs.instance) { $src.also += [ordered]@{ instance = $cs.instance; short = $cs.short; boss = $cs.boss; chance = $cs.chance; kind = 'component'; via = $x.name; viaId = $x.id } }
        elseif ($cs) { $src.also += [ordered]@{ instance = ''; short = ''; boss = $cs.label; chance = $cs.chance; kind = 'component'; via = $x.name; viaId = $x.id } }
    } } }
    if ($need.Count) { $src.needs = @($need | Sort-Object -Unique) }
    # one dungeon under one name: the game's zone "The Temple of Atal'Hakkar" (the quests said "Sunken Temple")
    foreach ($w in @(@($src) + @($src.also))) { if ($w -and $w.instance -and $InstanceAlias.ContainsKey($w.instance)) { $w.instance = $InstanceAlias[$w.instance]; $w.short = Get-Short $w.instance } }
    $seen = @{}; $src.also = @($src.also | Where-Object { $k = "$($_.instance)|$($_.boss)|$($_.via)"; if ($seen.ContainsKey($k)) { $false } else { $seen[$k] = 1; $true } })
    return $src
}

# Is this zone name a dungeon or raid (not a city or open zone)?
function Test-InstanceZone($lib, [string]$zone) {
    if (-not $zone) { return $false }
    if ($InstanceInfo.Contains($zone) -or $ShortNames.ContainsKey($zone) -or $RaidZones -contains $zone) { return $true }
    foreach ($z in $lib.zones.Values) { if ($z.name -eq $zone) { return ($z.type -match 'Dungeon|Raid|Instance') } }
    foreach ($w in $InstanceInfo.Values) { foreach ($x in $w) { if ($x.name -eq $zone) { return $true } } }
    return $false
}
# ======================================================================
# Method.gg guide parser (second ranked source).
# Pane 1 = their BiS table (row order, several items in a row = near-equal options),
# pane 2 = "Alternatives", best first per slot heading.
# Returns @{ main = @(entries); alts = @(entries); quests = @{ questId = faction }; updated }
# entry = @{ slot; id; name; faction; text; rank; twoHand; boss; place; variant }
# ======================================================================
function Parse-Method([string]$html) {
    $res = [ordered]@{ main = @(); alts = @(); quests = @{}; updated = '' }
    if (-not $html) { return $res }
    $m = [regex]::Match($html, '(?s)Last Updated:\s*(?:<[^>]+>\s*)*([^<]{3,40})'); if ($m.Success) { $res.updated = (Clean $m.Groups[1].Value) }
    # pre-raid section only (later sections are raid lists / tier sets)
    $a = $html.IndexOf('id="preraid-bis"')
    $secEnd = $html.Length
    if ($a -ge 0) { $b = $html.IndexOf('class="guide-section-title"', $a + 20); if ($b -gt 0) { $secEnd = $b } }
    else { $b = $html.IndexOf('Newsletter'); if ($b -gt 0) { $secEnd = $b } }
    $panes = @([regex]::Matches($html, 'role="tabpanel"[^>]*id="([^"]+)"') | Where-Object { $a -lt 0 -or ($_.Index -gt $a -and $_.Index -lt $secEnd) })
    $ranges = @()
    if ($panes.Count) {
        for ($p = 0; $p -lt [Math]::Min(2, $panes.Count); $p++) {
            $to = if ($p + 1 -lt $panes.Count) { $panes[$p + 1].Index } else { $secEnd }
            $ranges += ,@($panes[$p].Index, $to)
        }
    } elseif ($a -ge 0) {
        # no tabs: one table (or several sets: the first is the main list, later ones count as alternatives)
        $tbl = @([regex]::Matches($html.Substring($a, $secEnd - $a), '<table'))
        for ($p = 0; $p -lt $tbl.Count; $p++) { $to = if ($p + 1 -lt $tbl.Count) { $a + $tbl[$p + 1].Index } else { $secEnd }; $ranges += ,@(($a + $tbl[$p].Index), $to) }
    }
    if (-not $ranges.Count) { return $res }
    for ($p = 0; $p -lt $ranges.Count; $p++) {
        $from = $ranges[$p][0]; $to = $ranges[$p][1]
        $seg = $html.Substring($from, $to - $from)
        $head = ''; $count = @{}
        foreach ($tok in [regex]::Matches($seg, '(?s)<h4[^>]*>(.*?)</h4>|<tr>\s*<td>(.*?)</td>\s*<td>(.*?)</td>\s*<td>(.*?)</td>\s*</tr>')) {
            if ($tok.Groups[1].Success) { $head = Clean $tok.Groups[1].Value; continue }
            $label = Clean $tok.Groups[2].Value
            if ($label -eq 'Slot') { continue }
            $slot = Get-SlotKey $label; if (-not $slot) { $slot = Get-SlotKey $head }; if (-not $slot) { continue }
            $cell = $tok.Groups[3].Value; $srcCell = $tok.Groups[4].Value
            $text = Clean $srcCell
            # quest faction hints: "<a quest=..>Name</a> (Horde)"
            $ql = @([regex]::Matches($srcCell, 'quest=(\d+)[^"]*"[^>]*>[^<]*</a>\s*\((Alliance|Horde)\)'))
            foreach ($q in $ql) { $res.quests["$($q.Groups[1].Value)"] = $q.Groups[2].Value }
            $links = @([regex]::Matches($cell, 'wowhead\.com/forever/item=(\d+)[^"]*"[^>]*>([^<]+)</a>'))
            $isMain = ($p -eq 0)
            for ($i = 0; $i -lt $links.Count; $i++) {
                $l = $links[$i]
                $after = if ($i + 1 -lt $links.Count) { $cell.Substring($l.Index + $l.Length, $links[$i + 1].Index - $l.Index - $l.Length) } else { $cell.Substring($l.Index + $l.Length) }
                $fac = ([regex]::Match($after, '\((Alliance|Horde)\)')).Groups[1].Value
                $name = [Net.WebUtility]::HtmlDecode($l.Groups[2].Value).Trim()
                # random-suffix items: "<a>Mighty Armsplints</a> of Magic"
                $variant = ''; $vm = [regex]::Match((Clean $after), "^(of [A-Za-z' ]+?)\s*(\(|$)")
                if ($vm.Success) { $variant = 'of ' + (Get-Culture).TextInfo.ToTitleCase($vm.Groups[1].Value.Substring(3).ToLower()); $name = "$name $variant" }
                # source text belonging to this item: split multi-item rows by the same order when possible
                $parts = @(($srcCell -split '<br\s*/?>') | ForEach-Object { Clean $_ } | Where-Object { $_ })
                $t = if ($parts.Count -eq $links.Count) { $parts[$i] } else { $text }
                $boss = ''; $place = ''
                $bm = [regex]::Match($t, '^(.+?) in ((?:Upper |Lower )?[A-Z][\w'' ]+?(?: \((?:Living|Undead|East|West|North)\))?)(?:\s*\(.*\))?$')
                if ($bm.Success -and $t -notmatch '(?i)^(vendor|world|quest|t0\.5|zone drop|completing)|tickets|leatherworking|tailoring') { $boss = $bm.Groups[1].Value.Trim(); $place = Resolve-GuidePlace $bm.Groups[2].Value.Trim() }
                $rank = if ($isMain) { $i } else { if (-not $count.ContainsKey($slot)) { $count[$slot] = 0 }; $count[$slot]++; $count[$slot] }
                $en = [ordered]@{ slot = $(if ($slot -eq 'twohand') { 'mainhand' } else { $slot }); id = [int]$l.Groups[1].Value; name = $name; faction = $fac; text = $t; rank = $rank
                                  twoHand = ($slot -eq 'twohand'); boss = $boss; place = $place; variant = $variant }
                if ($isMain) { $res.main += $en } else { $res.alts += $en }
            }
        }
    }
    # an item repeated in "Alternatives" (cross-reference notes) keeps its first rank
    $seen = @{}; $res.alts = @($res.alts | Where-Object { $k = "$($_.slot)|$($_.id)"; if ($seen.ContainsKey($k)) { $false } else { $seen[$k] = 1; $true } })
    return $res
}

# Method entries -> verification requests (only items the Icy Veins guide does not have)
function Get-MethodRequests($m, $have) {
    $out = [ordered]@{}
    foreach ($e in @($m.main) + @($m.alts)) {
        if (-not $e) { continue }
        $k = "$($e.id)"; if ($have.ContainsKey($k) -or $out.Contains($k)) { continue }
        $out[$k] = @{ id = $e.id; name = $e.name; boss = $e.boss; place = $e.place; text = $e.text; variant = $e.variant }
    }
    return @($out.Values)
}

# Method marks one-faction quests "(Horde)" / "(Alliance)": a further faction check on the library.
function Apply-MethodHints($lib, $m) {
    foreach ($q in $m.quests.Keys) {
        $e = $lib.quests[$q]; if (-not $e) { continue }
        $f = $m.quests[$q]
        if (-not $e.evidence) { $e.evidence = [ordered]@{} }
        $e.evidence.method = $f
        if ($e.faction -ne $f) {
            $e.notes = @($e.notes) + "Faction from Method's guide ($f); was '$($e.faction)'"
            $e.faction = $f
        }
    }
}
