# The BiS lists exactly as the "Forever Leveling BiS" addon (by Thunder, used with permission) makes them at level 60:
#   * every item gets its points the addon's way (Scoring.lua ScoreParts): its stats times the spec's weights, what its
#     effect is worth (Data/ItemEffects.lua + ModelEffects.lua), weapon DPS and speed, and its hit priced against the
#     hit cap on top of the hit the spec has from talents (Hit.lua). These are the numbers the addon's lists show.
#   * the Best in slot picks are made as ONE set (WholeSet.lua): the items' points without hit, the set bonuses
#     (Data/SetBonuses.lua) and the whole set's hit priced once against the caps - so a set piece can beat a better
#     single item, and hit past the cap is worth nothing.
#   * each weapon setup the spec can use (two-hander, one-hander + off hand / shield, dual wield) is planned on its own,
#     with its own weights where the addon has them; its total says which setup is best.
# Data: app/flb-weights.json, app/flb-items.json (import-flb.ps1). Dot-source after statweights.ps1. ASCII only.
# Differences from the addon on purpose (user's wishes): the default lists are the addon's with its PvP source on but
# Honor off (battleground reputation rewards count like any other item, PvP rank items / honor gear do not); the site's
# "PvP Rank Items" switch turns Honor on too. Random-suffix items ("of the Owl") are left out, and so are items that need a
# profession to wear or a bind-on-pickup craft (the site has no character to know your professions from).

$FlbI = $null
$flbItemsFile = Join-Path $PSScriptRoot 'flb-items.json'
if (Test-Path $flbItemsFile) { $FlbI = [IO.File]::ReadAllText($flbItemsFile) | ConvertFrom-Json }
$FlbE = $null; $flbEnchFile = Join-Path $PSScriptRoot 'flb-enchants.json'
if (Test-Path $flbEnchFile) { $FlbE = [IO.File]::ReadAllText($flbEnchFile) | ConvertFrom-Json }

$FlbClassId = @{ WARRIOR = 1; PALADIN = 2; HUNTER = 3; ROGUE = 4; PRIEST = 5; SHAMAN = 7; MAGE = 8; WARLOCK = 9; DRUID = 11 }
# the setups each spec may use, default first (Scoring.lua SPEC_SETUPS)
$FlbSpecSetups = @{
    'WARRIOR.arms' = @('twohand'); 'WARRIOR.fury' = @('dualwield', 'twohand'); 'WARRIOR.protection' = @('shield')
    'PALADIN.holy' = @('held', 'twohand'); 'PALADIN.protection' = @('shield'); 'PALADIN.retribution' = @('twohand')
    'HUNTER.beastmastery' = @('twohand', 'dualwield'); 'HUNTER.marksmanship' = @('twohand', 'dualwield'); 'HUNTER.survival' = @('twohand', 'dualwield'); 'HUNTER.survivalmelee' = @('twohand', 'dualwield'); 'HUNTER.survivalweave' = @('twohand')
    'ROGUE.assassination' = @('dualwield'); 'ROGUE.combat' = @('dualwield'); 'ROGUE.subtlety' = @('dualwield')
    'SHAMAN.elemental' = @('held', 'twohand'); 'SHAMAN.enhancement' = @('twohand', 'shield'); 'SHAMAN.restoration' = @('held', 'twohand')
}
# a build (Player.lua ns.Builds: a way of playing a spec, with weights of its own): what is not measured for it is its spec's
# (Melee Weave, the site's Survival (Weaving): until 2026-12-28 the site gave it the ranged Survival's weights)
$FlbParent = @{ 'HUNTER.survivalweave' = 'survival' }
# what a point of a setup is worth where the addon's simulations, not its points, say which setup leads (Scoring.lua SIXTY_FIRST):
# Survival (Melee) does 1004 dps dual wielding and 882 with a two-hander, while the two-hander's set has more points (3132.6 to
# 2870.4 in Phase I): 882 / 1004 x 2870.4 / 3132.6
$FlbSimUnit = @{ 'HUNTER.survivalmelee@twohand' = 0.805 }
$FlbSetupLabel = @{ twohand = 'Two-hander'; dualwield = 'Dual wield'; shield = 'One-hander + shield'; held = 'One-hander + off hand' }
$FlbOneHand = @(15, 7, 4, 13, 0); $FlbTwoHand = @(8, 5, 1, 6, 10)
$FlbRepSide = @{ 2798 = 2; 2799 = 1; 509 = 1; 510 = 2; 729 = 2; 730 = 1; 889 = 2; 890 = 1 }
$FlbFactionRaces = @{ 1 = 77; 2 = 178 }     # race masks: Human, Dwarf, Night Elf, Gnome / Orc, Undead, Tauren, Troll
$FlbArmorSlot = @{ 1 = 'head'; 2 = 'neck'; 3 = 'shoulders'; 5 = 'chest'; 20 = 'chest'; 6 = 'waist'; 7 = 'legs'; 8 = 'feet'; 9 = 'wrist'; 10 = 'hands'; 11 = 'ring'; 12 = 'trinket'; 16 = 'back'; 15 = 'relic'; 25 = 'relic'; 26 = 'relic'; 28 = 'relic' }
$FlbGroupOrder = 'head', 'neck', 'shoulders', 'back', 'chest', 'wrist', 'hands', 'waist', 'legs', 'feet', 'ring', 'trinket', 'relic'
$FlbFormSpeed = @{ 'DRUID.feral' = 1.0; 'DRUID.bear' = 2.5 }

# the whole-set search (WholeSet.lua's problem, solved exactly): per slot group one option; maximise the options'
# points without hit + the set bonuses + all the hit priced once against the caps
if (-not ('FlbSearch' -as [type])) {
if (-not ('FlbSearch' -as [type])) { Add-Type -Language CSharp -TypeDefinition @'
using System; using System.Collections.Generic;
public static class FlbSearch {
    class St { public double V; public int Prev; public int Opt; public long Key; }
    // hit steps per 1%: tenths, thirtieths where spell penetration counts as hit (WholeSet.lua TENTH)
    // (per thread: fetch.ps1 ranks several specs at the same time; set before every Run)
    [ThreadStatic] public static double Step;
    // bonuses more than one set gives (Scoring.lua SetOverlap): OvKey[i][c] = the shared bonus set i gives at c pieces (0: none),
    // OvId[i] = its set id. What the sets with counts cnt add up to more than the game gives: score, hit
    [ThreadStatic] public static int[][] OvKey; [ThreadStatic] public static int[] OvId;
    public static void Overlap(int[] cnt, double[][] sc, double[][] ht, out double score, out double hit) {
        score = 0; hit = 0; var by = new Dictionary<int, List<double[]>>();
        for (int i = 0; i < OvKey.Length; i++) for (int c = 1; c <= cnt[i] && c < OvKey[i].Length; c++) { int k = OvKey[i][c]; if (k == 0) continue;
            List<double[]> l; if (!by.TryGetValue(k, out l)) { l = new List<double[]>(); by[k] = l; }
            l.Add(new double[] { sc[i][c] - sc[i][c - 1], ht[i][c] - ht[i][c - 1], OvId[i] }); }
        foreach (var l in by.Values) { if (l.Count < 2) continue;
            l.Sort((a, b) => a[0] != b[0] ? b[0].CompareTo(a[0]) : a[1] != b[1] ? b[1].CompareTo(a[1]) : a[2].CompareTo(b[2]));
            for (int j = 1; j < l.Count; j++) { score += l[j][0]; hit += l[j][1]; } }
    }
    // optNonhit[g][o], optHit[g][o] (tenths), optSets[g][o] = tracked set indexes it adds a piece to
    // optLims[g][o] = limit categories it takes (WholeSet.lua OneOfLimit: crafted Tier 1, one in the whole set), limMost[i] how many may be in
    public static int[] Run(double[][] optNonhit, int[][] optHit, int[][][] optSets, int[] maxCount, double[][] setScore,
                            double[][] setHit, int room, double[] caps, double[] floors, double below, double over, out double total,
                            int[][][] optLims, int[] limMost) {
        int nSets = maxCount.Length; long[] radix = new long[nSets]; long place = room + 1;
        for (int i = 0; i < nSets; i++) { radix[i] = place; place *= (maxCount[i] + 1); }
        int nLims = limMost.Length; long[] lradix = new long[nLims];
        for (int i = 0; i < nLims; i++) { lradix[i] = place; place *= (limMost[i] + 1); }
        var layers = new List<List<St>>(); var cur = new List<St>(); cur.Add(new St { V = 0, Prev = -1, Opt = -1, Key = 0 });
        for (int g = 0; g < optNonhit.Length; g++) {
            var map = new Dictionary<long, int>(); var next = new List<St>();
            for (int si = 0; si < cur.Count; si++) {
                St s = cur[si]; long h = s.Key % (room + 1); bool went = false;
                for (int o = 0; o < optNonhit[g].Length; o++) {
                    long k = s.Key - h + Math.Min(room, h + optHit[g][o]);
                    foreach (int i in optSets[g][o]) { long c = (k / radix[i]) % (maxCount[i] + 1); if (c < maxCount[i]) k += radix[i]; }
                    bool full = false;
                    foreach (int i in optLims[g][o]) { long c = (k / lradix[i]) % (limMost[i] + 1); if (c >= limMost[i]) { full = true; break; } k += lradix[i]; }
                    if (full) continue;   // (one too many of a limit category: no way on)
                    went = true;
                    double v = s.V + optNonhit[g][o]; int at;
                    if (map.TryGetValue(k, out at)) { if (v > next[at].V + 1e-9) { next[at].V = v; next[at].Prev = si; next[at].Opt = o; } }
                    else { map[k] = next.Count; next.Add(new St { V = v, Prev = si, Opt = o, Key = k }); }
                }
                if (!went && optNonhit[g].Length > 0) {   // (no option left that way: the state goes on without this group)
                    int at; if (map.TryGetValue(s.Key, out at)) { if (s.V > next[at].V + 1e-9) { next[at].V = s.V; next[at].Prev = si; next[at].Opt = -1; } }
                    else { map[s.Key] = next.Count; next.Add(new St { V = s.V, Prev = si, Opt = -1, Key = s.Key }); }
                }
            }
            if (optNonhit[g].Length == 0) { foreach (St s in cur) next.Add(new St { V = s.V, Prev = cur.IndexOf(s), Opt = -1, Key = s.Key }); }
            layers.Add(next); cur = next;
        }
        int best = -1; double bestT = double.MinValue; int[] cnt = new int[nSets]; bool anyOv = false;
        if (OvKey != null && OvKey.Length == nSets) foreach (var r in OvKey) foreach (int k in r) if (k != 0) anyOv = true;
        for (int si = 0; si < cur.Count; si++) {
            St s = cur[si]; double t = s.V; double hit = (s.Key % (room + 1)) / Step;
            for (int i = 0; i < nSets; i++) { int c = (int)((s.Key / radix[i]) % (maxCount[i] + 1)); t += setScore[i][c]; hit += setHit[i][c]; }
            if (anyOv) { for (int i = 0; i < nSets; i++) cnt[i] = (int)((s.Key / radix[i]) % (maxCount[i] + 1)); double os, oh; Overlap(cnt, setScore, setHit, out os, out oh); t -= os; hit -= oh; }
            if (caps.Length > 0) t += HitWorth(hit, caps, floors, below, over);
            if (t > bestT + 1e-9) { bestT = t; best = si; }
        }
        total = bestT; int[] pick = new int[optNonhit.Length];
        for (int g = optNonhit.Length - 1; g >= 0; g--) { St s = layers[g][best]; pick[g] = s.Opt; best = s.Prev; }
        return pick;
    }
    // Hit.lua HitAmountScore: h % of hit on top of the floor, priced below the first cap and between the caps
    public static double HitWorth(double h, double[] caps, double[] floors, double below, double over) {
        if (h <= 0 || caps.Length == 0) return 0;
        double seg1 = Math.Max(0, Math.Min(h, caps[0] - floors[0])), seg2;
        if (caps.Length > 1) seg2 = Math.Max(0, Math.Min(h, caps[1] - floors[1]) - seg1); else seg2 = h - seg1;
        return seg1 * below + seg2 * over;
    }
    // Hit.lua HitScore: an item's hit (h1 of the first kind, h2 of the second) on top of the floor
    public static double HitScore(double h1, double h2, double[] caps, double[] floors, double below, double over) {
        if (h1 <= 0 || caps.Length == 0) return 0;
        double seg1 = Math.Max(0, Math.Min(h1, caps[0] - floors[0])), seg2;
        if (caps.Length > 1) seg2 = Math.Max(0, Math.Min(h2, caps[1] - floors[1]) - seg1); else seg2 = h1 - seg1;
        return seg1 * below + seg2 * over;
    }
}
'@ }
}

function ConvertTo-FlbHash($o) { $h = @{}; if ($o) { foreach ($p in $o.PSObject.Properties) { $h[$p.Name] = [double]$p.Value } }; $h }

# can the class wear it at 60 (Scoring.lua EquipProblem), and does the spec want it (SpecOff)
function Test-FlbEquip($it, [int]$cid, [string]$fk) {
    if ($null -ne $it.cmask -and -not ([long]$it.cmask -band [long][Math]::Pow(2, $cid - 1))) { return $false }
    if ($it.reqSkill -or $it.rand) { return $false }   # random suffix: left out (user's wish, they took over the lists)
    if ($it.notTank -and $fk -in 'WARRIOR.protection', 'PALADIN.protection', 'DRUID.bear') { return $false }
    if ($it.cls -eq 2) {
        if ($it.sub -eq 14) { return $true }
        if ($it.sub -eq 20) { return $false }
        if ($it.slot -eq 22 -and $cid -notin 1, 3, 4) { return $false }
        if (-not (@($FlbI.weaponProf."$cid") -contains [int]$it.sub)) { return $false }
        # a hunter's ranged slot takes no thrown weapons (WeaponTypes.lua RANGED_DEFAULT)
        if ($cid -eq 3 -and $it.slot -in 15, 25, 26 -and $it.sub -eq 16) { return $false }
        return $true
    }
    $sc = [int]$it.sub
    if ($it.slot -eq 16 -or $sc -le 0) { return $true }
    if ($sc -eq 6) { return $cid -in 1, 2, 7 }
    if ($sc -in 7, 8, 9) { return (@{ 7 = 2; 8 = 11; 9 = 7 })[$sc] -eq $cid }
    if ($sc -ge 1 -and $sc -le 4) { return $sc -le [int]$FlbI.armorProf."c$cid" }
    return $false
}
# bind-on-pickup crafts count (user 2026-12-17: a source of their own, on by default; the addon counts them for your own
# professions, as if the character had every profession: flb-check runs it so, FLB_BOP)
$FlbBop = $true
# can this faction (side 1 / 2) and class get it from a source (OpenSources + the default Sources filters)
function Test-FlbSource($it, [int]$side, [int]$cid, [bool]$noBg = $false, [bool]$pvp = $false, [bool]$raid = $false) {
    foreach ($s in @($it.src)) {
        if (-not $s -or ($s.t -eq 'pvp' -and -not $pvp) -or ($noBg -and $s.t -eq 'bgrep') -or ($s.raid -and -not $raid)) { continue }
        if ($s.side -and $s.side -ne 3 -and $s.side -ne $side) { continue }
        if ($s.rep -and $FlbRepSide[[int]$s.rep] -and $FlbRepSide[[int]$s.rep] -ne $side) { continue }
        if ($s.bop -and -not $FlbBop) { continue }   # a bind-on-pickup craft: only for its crafter (the site's BoP crafts source)
        if ($s.rc -and -not ([long]$s.rc -band [long][Math]::Pow(2, $cid - 1))) { continue }
        if ($s.rr -and -not ([long]$s.rr -band [long]$FlbFactionRaces[$side])) { continue }
        return $true
    }
    return $false
}
# a second copy can be worn beside the first (Scoring.lua TwoCopies): not unique, and not only from quests
function Test-FlbTwoCopies($it) {
    if ($it.unique) { return $false }
    foreach ($s in @($it.src)) { if ($s -and $s.t -ne 'quest') { return $true } }
    return $false
}

# one spec's scoring context for weapon setup $setup: weights, percent weights, hit kinds and floor
function Get-FlbContext([string]$cls, [string]$spec, [string]$setup) {
    $W = $Flb.specs.$cls."$spec@$setup"; $ck = "$spec@$setup"
    if (-not $W) { $W = $Flb.specs.$cls.$spec; $ck = $spec }
    if (-not $W) { return $null }
    $w = ConvertTo-FlbHash $W
    $kinds = @($Flb.hitCaps.$cls.$ck | Where-Object { $_ })
    if (-not $kinds.Count -and $ck -ne $spec) { $kinds = @($Flb.hitCaps.$cls.$spec | Where-Object { $_ }) }
    # Weights.lua SetupCaps: a dual wielder's white-hit cap counts only while dual wielding
    $dropped = $false
    if ($kinds -contains 'melee' -and (($setup -eq 'dualwield') -ne ($kinds -contains 'white'))) {
        $o = @(); foreach ($k in $kinds) { if ($k -ne 'white') { $o += $k }; if ($setup -eq 'dualwield' -and $k -eq 'melee') { $o += 'white' } }
        $dropped = $setup -ne 'dualwield'; $kinds = $o
    }
    $t = $Flb.baseHit.$cls."$spec@$setup"; if (-not $t) { $t = $Flb.baseHit.$cls.$spec }   # (a setup's own row: Fury's two-hander)
    $floors = @(foreach ($k in $kinds) { $v = $null; if ($t) { foreach ($n in @($k, 'melee', 'spell', 'ranged')) { if ($null -ne $t.$n) { $v = [double]$t.$n; break } } }; if ($null -eq $v) { 0.0 } else { $v } })
    $caps = @(foreach ($k in $kinds) { [double]$Flb.capValues.$k })
    $fk = "$cls.$spec"
    $form = $FlbFormSpeed[$fk]
    $wd = [double]$w['dps'] / $(if ($form) { $form } elseif ($w.speedRef) { $w.speedRef } else { 2.4 })
    if ($w.ContainsKey('ohDps')) { $wd += $w.ohDps / $(if ($w.ohSpeedRef) { $w.ohSpeedRef } else { 2.4 }) }
    if ($w.ContainsKey('rangedDps') -and $cls -notin 'PRIEST', 'MAGE', 'WARLOCK') { $wd += $w.rangedDps / $(if ($w.rangedSpeedRef) { $w.rangedSpeedRef } else { 2.8 }) }
    $pct = @{ critPct = [double]$w['critPct']; hitPct = [double]$w['hitPct']; wpndmg = $wd }
    # spell penetration as hit (Hit.lua HitContext pen, v1.18.2: Frost): a point is 1/points % hit, the talents' pen part of the floor
    $ph = $Flb.penHit.$cls."$spec@$setup"; if (-not $ph) { $ph = $Flb.penHit.$cls.$spec }; $pen = $null
    if ($ph -and $kinds.Count -and [double]$ph.points -gt 0) { $pen = 1.0 / [double]$ph.points; $floors = @($floors | ForEach-Object { [double]$_ + [double]$ph.talent * $pen }) }
    # crit with weapons or spells alone (Weights.lua SpellCritShare, v1.19): its share of the crit weight
    $sh = $Flb.spellCrit.$cls; $share = $(if ($sh -and $null -ne $sh."$spec@$setup") { [double]$sh."$spec@$setup" } elseif ($sh) { [double]$sh.$spec } else { 0.0 })
    $pct.physCritPct = $pct.critPct * (1 - $share); $pct.spellCritPct = $pct.critPct * $share
    # expertise against caps of its own (Hit.lua ExpContext, v1.19), where hit has caps: dodge, then parry for a tank
    $exp = $null
    if ($kinds.Count) { $ek = @($Flb.expCaps.$cls.$ck | Where-Object { $_ }); if (-not $ek.Count) { $ek = @($Flb.expCaps.$cls.$spec | Where-Object { $_ }) }
        if ($ek.Count) { $te = $Flb.talentExp.$cls."$spec@$setup"; if ($null -eq $te) { $te = $Flb.talentExp.$cls.$spec }
            $exp = @{ caps = [double[]]@($ek | ForEach-Object { [double]$Flb.capValues.$_ }); below = [double]$w['expPct']; over = [double]$w['expPctOver']; floor = [double]$te } } }
    # a setup with weights of its own (Enhancement's one-hander + shield, Fury's two-hander) has points on a scale of its own:
    # unit = what one is worth in points of the spec's default setup. Totals of two setups are only compared through it
    # (user 2026-12-28: raw totals put Enhancement on a shield and Fury on a two-hander, the other way round than the addon)
    $unit = 1.0; if ($ck -ne $spec) { $sc0 = [double]$Flb.scale.$cls.$spec; $sc1 = [double]$Flb.scale.$cls.$ck; if ($sc0 -gt 0 -and $sc1 -gt 0) { $unit = $sc1 / $sc0 } }
    if ($FlbSimUnit["$fk@$setup"]) { $unit = $FlbSimUnit["$fk@$setup"] }
    return @{ unit = $unit; exp = $exp; expPrice = 0.0; w = $w; pct = $pct; kinds = $kinds; caps = [double[]]$caps; floors = [double[]]$floors; below = [double]$w['hitPct']; pen = $pen
              over = $(if ($dropped) { 0.0 } else { [double]$w['hitPctOver'] }); cls = $cls; spec = $spec; setup = $setup }
}
function Get-FlbW($X, [string]$k) { if ($X.pct.ContainsKey($k)) { return $X.pct[$k] }; return [double]$X.w[$k] }
# what $more % more expertise is worth on top of $from % (Hit.lua ExpGain)
function Get-FlbExpWorth($e, [double]$total) {
    $past = [Math]::Max(0.0, $total - $e.caps[0]); if ($e.caps.Length -gt 1) { $past = [Math]::Min($past, [Math]::Max(0.0, $e.caps[1] - $e.caps[0])) }
    return $e.below * [Math]::Min($total, $e.caps[0]) + $e.over * $past
}
function Get-FlbExpGain($X, [double]$from, [double]$more) { if (-not $X.exp -or $more -eq 0) { return 0.0 }; return (Get-FlbExpWorth $X.exp ($from + $more)) - (Get-FlbExpWorth $X.exp $from) }
# a weapon's speed (Weights.lua SpeedScore): on the weights' curve where they have one (v1.22: points 0.4, 0.8 and 1.2 s
# faster and slower than the reference), else a straight line
function Get-FlbSpeedScore($it, $X, [string]$key) {
    if (-not $it.speed) { return 0.0 }
    $ref = $X.w["${key}Ref"]
    if (-not $ref) { $ref = $(if ($it.slot -eq 17) { 3.3 } elseif ($it.slot -in 15, 25, 26) { 2.8 } else { 2.4 }) }
    $d = [double]$it.speed - $ref; $side = "$key$(if ($d -lt 0) { 'Fast' } else { 'Slow' })"
    if ($X.w.ContainsKey("${side}A") -and $X.w["${side}A"] -ne $null) {
        $dist = [Math]::Abs($d); $x0 = 0.0; $y0 = 0.0; $slope = 0.0; $i = 0
        foreach ($p in 'A', 'B', 'C') { if (-not $X.w.ContainsKey("$side$p")) { break }
            $i++; $y = [double]$X.w["$side$p"]; $xx = $i * 0.4; $slope = ($y - $y0) / 0.4
            if ($dist -le $xx) { return $y0 + $slope * ($dist - $x0) }
            $x0 = $xx; $y0 = $y }
        return $y0 + $slope * ($dist - $x0)
    }
    return $d * 10 * [double]$X.w[$key]
}
function Get-FlbWeaponScore($it, $X, [double]$dpsW, [string]$key, $dps = $null) {
    $dg = 0.0; if ($it.cls -eq 2 -and $it.sub -eq 15) { $dk = @{ speed = 'dagger'; ohSpeed = 'ohDagger' }[$key]; if ($dk) { $dg = [double]$X.w[$dk] } }
    # Scoring.lua TypeScore (v1.18): an off-hand axe or sword (ohAxeSword: Combat's Hack and Slash); a two-handed sword (thSword),
    # axe or polearm (thAxe) over a mace or staff (Arms' Weaponmaster)
    if ($it.cls -eq 2) { $sb = [int]$it.sub
        if ($key -eq 'ohSpeed' -and $sb -in 0, 7) { $dg += [double]$X.w['ohAxeSword'] }
        if ($key -eq 'speed' -and $sb -eq 8) { $dg += [double]$X.w['thSword'] }
        if ($key -eq 'speed' -and $sb -in 1, 6) { $dg += [double]$X.w['thAxe'] } }
    if ($null -eq $dps) { $dps = $it.dps }
    return [Math]::Max(0.0, [double]$dps * $dpsW + (Get-FlbSpeedScore $it $X $key) + $dg)
}
# Scoring.lua StatScore (no race): a stats table's points; hit priced apart where it has caps
function Get-FlbStatScore($stats, $X) {
    $capped = $X.caps.Length -gt 0; $s = 0.0
    foreach ($k in @($stats.Keys)) { if ($capped -and ($k -in 'hitPct', 'rhitPct' -or ($X.exp -and $k -eq 'expPct'))) { continue }; $s += [double]$stats[$k] * (Get-FlbW $X $k) }
    return $s
}
# ---- the BiS enchant (Enchants.lua, level 60): every enchant that fits the slot and the item there, priced with the
# spec's weights; procs from EnchantEffects (wowsims). The best one, a tie going to the lower level, then the lower id.
$FlbRole = @{ 'WARRIOR.protection' = 'tank'; 'PALADIN.protection' = 'tank'; 'PALADIN.holy' = 'healer'; 'HUNTER.beastmastery' = 'ranged'; 'HUNTER.marksmanship' = 'ranged'; 'HUNTER.survival' = 'ranged'
              'PRIEST.discipline' = 'healer'; 'PRIEST.holy' = 'healer'; 'PRIEST.shadow' = 'caster'; 'SHAMAN.elemental' = 'caster'; 'SHAMAN.restoration' = 'healer'
              'MAGE.arcane' = 'caster'; 'MAGE.fire' = 'caster'; 'MAGE.frost' = 'caster'; 'WARLOCK.affliction' = 'caster'; 'WARLOCK.demonology' = 'caster'; 'WARLOCK.destruction' = 'caster'
              'DRUID.balance' = 'caster'; 'DRUID.bear' = 'tank'; 'DRUID.restoration' = 'healer' }
$FlbEnchSpecial = @('wpndmg', 'hastePct', 'atkSpeedPct', 'meleeSpeedPct', 'rcritPct', 'health')
$FlbEnchSlot = @{ shoulders = 'shoulder'; mainhand = 'weapon'; offhand = 'weapon'; twohand = 'weapon'; relic = 'ranged' }
$FlbEnchCache = @{}
function Get-FlbEnchKind([string]$gk, $it) {
    if ($gk -in 'mainhand', 'offhand', 'twohand') {
        if ([int]$it.slot -eq 17) { return 'twohand' }; if ([int]$it.slot -eq 14) { return 'shield' }; if ([int]$it.slot -eq 23) { return 'held' }
        if ([int]$it.cls -eq 2) { return 'onehand' }; return $null }
    if ($gk -eq 'relic') { if ([int]$it.cls -eq 2 -and [int]$it.sub -in 2, 3, 18) { return 'scoped' }; return $null }
    return ''
}
function Get-FlbEnchSpecial([string]$stat, [double]$v, $X, [string]$gk, [string]$kind, $it) {
    $w = $X.w; $role = $FlbRole["$($X.cls).$($X.spec)"]; if (-not $role) { $role = $FlbRole["$($X.cls).$($FlbParent["$($X.cls).$($X.spec)"])"] }; if (-not $role) { $role = 'melee' }
    switch ($stat) {
        'wpndmg' {
            $ww = $(if ($gk -eq 'relic') { [double]$w['rangedDps'] } elseif ($gk -eq 'offhand') { $(if ($w.ContainsKey('ohDps')) { [double]$w['ohDps'] } else { 0.5 * [double]$w['dps'] }) } else { [double]$w['dps'] })
            $sp = [double]$it.speed
            # in Cat and Bear Form each paw swing gets it, at the paw's own speed (v1.23.1; before that it counted nothing)
            if ($gk -in 'mainhand', 'twohand' -and $FlbFormSpeed["$($X.cls).$($X.spec)"]) { $sp = [double]$FlbFormSpeed["$($X.cls).$($X.spec)"] }
            if (-not ($sp -gt 0)) { $sp = $(if ($gk -eq 'relic') { $(if ($w.rangedSpeedRef) { $w.rangedSpeedRef } else { 2.8 }) } elseif ($gk -eq 'offhand') { $(if ($w.ohSpeedRef) { $w.ohSpeedRef } else { 2.4 }) } elseif ($w.speedRef) { $w.speedRef } elseif ($kind -eq 'twohand') { 3.3 } else { 2.4 }) }
            return $v * $ww / $sp }
        'rcritPct' { if ($role -eq 'ranged') { return $v * [double]$X.pct.critPct }; return 0.0 }
        'health' { $per = 15 * 1.1; if ($X.cls -eq 'DRUID' -and $X.spec -eq 'bear') { $per *= 1.2 }; return $v * [double]$w['sta'] / $per }
    }
    $spells = $role -in 'caster', 'healer'
    if (($stat -eq 'atkSpeedPct' -and $spells) -or ($stat -eq 'meleeSpeedPct' -and ($spells -or $role -eq 'ranged'))) { return 0.0 }
    $share = 1.0; $ap = [double]$w['atkpwr']; $rap = [double]$w['rgdatkpwr']
    if ($stat -eq 'meleeSpeedPct' -and $X.cls -eq 'HUNTER' -and $ap -gt 0) { $share = [Math]::Max(0.0, $ap - $rap) / $ap }
    # swings alone, for a spec whose casts take a big part of its haste weight (Enchants.lua SWING_SHARE: Enhancement 0.52)
    if ($stat -in 'meleeSpeedPct', 'atkSpeedPct') { $sw = $FlbE.swingShare.($X.cls); if ($sw -and $null -ne $sw.($X.spec)) { $share *= [double]$sw.($X.spec) } }
    return $v * [double]$w['hastePct'] * $share
}
function Get-FlbEnchStats($stats, $X, [string]$gk, [string]$kind, $it) {
    $s = 0.0
    foreach ($p in $stats.PSObject.Properties) { if ($p.Value -isnot [ValueType]) { continue }
        if ($FlbEnchSpecial -contains $p.Name) { $s += Get-FlbEnchSpecial $p.Name ([double]$p.Value) $X $gk $kind $it } else { $s += [double]$p.Value * (Get-FlbW $X $p.Name) } }
    return $s
}
# a measured table's row for the spec: the weapon setup's own row where it has one ("fury:twohand", addon v1.18:
# Fury with a two-hander), else the spec's (the addon's ns.SetupOf)
function Get-FlbSpecRow($byClass, $X) {
    if (-not $byClass) { return $null }
    if ($X.setup) { $own = $byClass."$($X.spec):$($X.setup)"; if ($null -ne $own) { return $own } }
    if ($null -ne $byClass.($X.spec)) { return $byClass.($X.spec) }
    $up = $FlbParent["$($X.cls).$($X.spec)"]; if (-not $up) { return $null }
    if ($X.setup) { $own = $byClass."${up}:$($X.setup)"; if ($null -ne $own) { return $own } }
    return $byClass.$up
}
function Get-FlbEnchEffect([string]$effect, $X, [string]$gk, [string]$kind, $it) {
    $t = $FlbE.effects.$effect; if (-not $t) { return $null }
    if (@($FlbE.slay) -contains [int]$effect) { return 0.0 }   # (a slaying enchant: nothing with no enemy picked)
    if ($t.all) { return Get-FlbEnchStats $t.all $X $gk $kind $it }
    $row = Get-FlbSpecRow $t.($X.cls) $X; if (-not $row) { return 0.0 }
    if ($gk -eq 'offhand' -and $row.offHand) { $row = $row.offHand }
    $v = Get-FlbEnchStats $row $X $gk $kind $it
    # held under another enchant's value (Recovery at 90% of Crusader), but only where the spec has one: a bear has no Crusader
    if ($t.cap) { $ct = $FlbE.effects."$($t.cap.effect)"; $o = $(if ($ct -and (Get-FlbSpecRow $ct.($X.cls) $X)) { Get-FlbEnchEffect "$($t.cap.effect)" $X $gk $kind $it }); if ($null -ne $o) { $v = [Math]::Min($v, $o * [double]$t.cap.share) } }
    return $v
}
function Get-FlbEnchLevel($e) { if ($e.skill) { return [Math]::Ceiling($e.skill / 5) }; if ($e.reqLevel) { return [int]$e.reqLevel }; return [Math]::Max(0, [int]$e.itemLevel - 10) }
# every enchant that fits item $it in slot group $gk, best first (a tie going to the lower level, then the lower id):
# @{ id; sc } per enchant, or $null when nothing fits
function Get-FlbEnchRanked($X, [string]$gk, $it) {
    if (-not $FlbE -or -not $it) { return $null }
    $ds = $FlbEnchSlot[$gk]; if (-not $ds) { $ds = $gk }
    $kind = Get-FlbEnchKind $gk $it; if ($null -eq $kind) { return $null }
    $ck = "$($X.cls).$($X.spec).$($X.setup)|$gk|$kind|$(if ($gk -in 'mainhand', 'offhand', 'twohand', 'relic') { $it.speed })"
    if ($FlbEnchCache.ContainsKey($ck)) { return $FlbEnchCache[$ck] }
    $all = @()
    foreach ($p in $FlbE.enchants.PSObject.Properties) { $e = $p.Value
        if ($e.slots -notcontains $ds) { continue }
        if ($e.classes -and $e.classes -notcontains $X.cls) { continue }
        if ($ds -eq 'weapon') { if ($e.hand) { if ($e.hand -ne $kind) { continue } } elseif ($kind -notin 'onehand', 'twohand') { continue } }
        if ($e.stats) {
            $sc = 0.0
            foreach ($q in $e.stats.PSObject.Properties) {
                if ($FlbEnchSpecial -contains $q.Name) { $sc += Get-FlbEnchSpecial $q.Name ([double]$q.Value) $X $gk $kind $it } else { $sc += [double]$q.Value * (Get-FlbW $X $q.Name) } }
        } else { $sc = Get-FlbEnchEffect "$($e.effect)" $X $gk $kind $it; if ($null -eq $sc) { continue } }
        if (-not ($sc -gt 0.0001)) { continue }
        $all += [pscustomobject]@{ id = $p.Name; sc = [double]$sc; lv = (Get-FlbEnchLevel $e); n = [int]$p.Name }
    }
    # scores within 1e-9 count as a tie (as before): sort by rounded score, then level, then id
    $r = @($all | Sort-Object @{ e = { [Math]::Round($_.sc, 8) }; Descending = $true }, lv, n)
    $FlbEnchCache[$ck] = $r
    return $r
}
# the best enchant's id (Enchants.lua key) for item $it in slot group $gk, or $null
function Get-FlbEnchant($X, [string]$gk, $it) {
    $r = Get-FlbEnchRanked $X $gk $it
    if ($r) { return $r[0].id }
    return $null
}
# random suffixes (Scoring.lua ItemSuffixes / BestSuffixes / BestSuffix): a suffix's stats are shares (/ 10000)
# of the item's stat budget (item level, quality, slot type); per suffix tree the 5 best plain and 5 best caster
# suffixes (by their shares' points) are tried on the item, the best with its DPS wins (a caster suffix cuts
# a weapon's DPS to cdps). Returns @{ n = name; s = stats points; dps; off } or $null.
$FlbFullSlot = @(1, 5, 7, 20); $FlbMinorSlot = @(3, 6, 8, 10, 12); $FlbTwoHandSub = @(1, 5, 6, 8, 10); $FlbRangedSub = @(2, 3, 16, 18, 19)
function Get-FlbBestSuffix($it, $X, [double]$dps, [double]$off) {
    $tree = "$($it.rand)"; $tl = $FlbI.trees.$tree; if (-not $tl) { return $null }
    $type = $(if ($it.cls -eq 2) { if ($FlbTwoHandSub -contains [int]$it.sub) { 0 } elseif ($FlbRangedSub -contains [int]$it.sub) { 4 } else { 3 } }
              elseif ($FlbFullSlot -contains [int]$it.slot) { 0 } elseif ($FlbMinorSlot -contains [int]$it.slot) { 1 } else { 2 })
    $bq = $FlbI.budget."$($it.ilvl)"; if ($bq) { $bq = $bq."$($it.q)" }; if (-not $bq) { return $null }
    $budget = [double]@($bq)[$type]; if (-not $budget) { return $null }
    if (-not $X.sfxVal) { $X.sfxVal = @{}; $X.sfxPicks = @{}; $X.sfxShares = @{}
        foreach ($p in $FlbI.suffixes.PSObject.Properties) { $h = ConvertTo-FlbHash $p.Value.s; $X.sfxShares[$p.Name] = $h; $X.sfxVal[$p.Name] = Get-FlbStatScore $h $X } }
    if (-not $X.sfxPicks.ContainsKey($tree)) {
        $sorted = @(@($tl) | Where-Object { $X.sfxVal.ContainsKey("$_") } | Sort-Object @{ e = { $X.sfxVal["$_"] }; Descending = $true })
        $picks = @(); $np = 0; $nc = 0
        foreach ($sid in $sorted) { if ($FlbI.suffixes."$sid".c) { $nc++; if ($nc -le 5) { $picks += "$sid" } } else { $np++; if ($np -le 5) { $picks += "$sid" } } }
        $X.sfxPicks[$tree] = $picks }
    $best = $null; $ranged = $it.slot -in 15, 25, 26
    foreach ($sid in $X.sfxPicks[$tree]) {
        $st = @{}; foreach ($k in $X.sfxShares[$sid].Keys) { $v = [Math]::Floor($X.sfxShares[$sid][$k] * $budget / 10000 + 0.5); if ($v -ne 0) { $st[$k] = $v } }
        $s = Get-FlbStatScore $st $X
        $cd = $(if ($FlbI.suffixes."$sid".c -and $null -ne $it.cdps) { [double]$it.cdps } else { $null })
        $d = $(if ($null -ne $cd) { Get-FlbWeaponScore $it $X $(if ($ranged) { [double]$X.w['rangedDps'] } else { [double]$X.w['dps'] }) $(if ($ranged) { 'rangedSpeed' } else { 'speed' }) $cd } else { $dps })
        if (-not $best -or $s + $d -gt $best.s + $best.dps) {
            $o = $(if ($null -ne $cd -and $off -gt 0) { Get-FlbWeaponScore $it $X $(if ($X.w.ContainsKey('ohDps')) { [double]$X.w.ohDps } else { 0.5 * [double]$X.w['dps'] }) 'ohSpeed' $cd } else { $off })
            $best = @{ n = $FlbI.suffixes."$sid".n; s = $s; dps = $d; off = $o } }
    }
    return $best
}
# Scoring.lua ScoreParts (no race): @{ stats (incl. the effect); dps (main hand / ranged); off (off-hand weapon); h1; h2 }
function Get-FlbParts($it, [string]$id, $X) {
    $capped = $X.caps.Length -gt 0; $st = 0.0
    foreach ($p in $it.stats.PSObject.Properties) {
        if ($capped -and ($p.Name -in 'hitPct', 'rhitPct' -or ($X.exp -and $p.Name -eq 'expPct'))) { continue }   # (priced against caps: below; penetration that counts as hit keeps its own weight too, its bonus damage: v1.22.1)
        $st += [double]$p.Value * (Get-FlbW $X $p.Name)
    }
    $ef = $FlbI.effects.$id; if ($ef) { $ef = Get-FlbSpecRow $ef.($X.cls) $X }
    $es = 0.0; if ($ef -and $ef.s) { foreach ($p in $ef.s.PSObject.Properties) { $es += [double]$p.Value * (Get-FlbW $X $p.Name) } }
    # a proc that only fires against one kind of enemy (TargetTimes, a row's `only`, v1.24): nothing with no enemy picked
    $tg = $FlbI.target.$id; $only = [bool]@(@($tg) | Where-Object { $_ -and $_.o }).Count
    if (-not $only) { $st += $es }
    # bonuses up only in some area or at a time of day (Scoring.lua AreaScore, import-flb.ps1 `area`): the lists are the generic
    # BiS, no place or time picked (user 2026-12-17), so none counts and the share already in the numbers comes off -
    # `e` of the effect's (when this spec has one), `a` of the item's own stats
    # The site's place / time of day / enemy picks (user 2026-12-17) add what one counts in full there: px[pick] = points
    $px = $null
    $ar = $FlbI.area.$id
    if ($ar) { foreach ($r in @($ar)) {
        # an effect that counts x times there (AreaTimes, v1.20: "doubled in Snowy areas"): only when that place is picked
        if ($r.x) { $v = $(if ($only) { 0.0 } else { ([double]$r.x - 1) * $es }); if ($v -gt 0) { if (-not $px) { $px = @{} }; $px[$r.area] = [double]$px[$r.area] + $v }; continue }
        $share = - [double]$r.a - $(if ($ef) { [double]$r.e } else { 0 })
        $v = 0.0; foreach ($p in $r.s.PSObject.Properties) { $v += [double]$p.Value * (Get-FlbW $X $p.Name) }
        if ($share -ne 0) { $st += $share * $v }
        if ($v -gt 0) { if (-not $px) { $px = @{} }; $px[$r.area] = [double]$px[$r.area] + $v } } }
    # bonuses against one kind of enemy (Scoring.lua TargetScore, TargetTimes): nothing with no enemy picked; picked, a row's
    # stats in full, a proc that hits that type x times its effect x times (also against a race's own type: orc -> humanoid)
    if ($tg) { foreach ($t in @($FlbI.picks.types)) { $v = 0.0; $times = 1.0; $met = $false
        foreach ($r in @($tg)) { if ($r.type -ne $t -and $FlbI.picks.within.$t -ne $r.type) { continue }
            if ($r.s) { foreach ($p in $r.s.PSObject.Properties) { $v += [double]$p.Value * (Get-FlbW $X $p.Name) } }
            if ($r.o) { $met = $true }
            if ($r.x) { $times = [Math]::Max($times, [double]$r.x) } }
        $v += $(if (-not $only) { $times - 1 } elseif ($met) { $times } else { 0.0 }) * $es
        if ($v -gt 0) { if (-not $px) { $px = @{} }; $px[$t] = $v } } }
    $dps = 0.0; $off = 0.0
    if ($it.dps) {
        $ranged = $it.slot -in 15, 25, 26
        $dps = Get-FlbWeaponScore $it $X $(if ($ranged) { [double]$X.w['rangedDps'] } else { [double]$X.w['dps'] }) $(if ($ranged) { 'rangedSpeed' } else { 'speed' })
        if ($it.cls -eq 2 -and -not $ranged) {
            $ohw = $(if ($X.w.ContainsKey('ohDps')) { [double]$X.w.ohDps } else { 0.5 * [double]$X.w['dps'] })
            $off = Get-FlbWeaponScore $it $X $ohw 'ohSpeed'
            if ($ef -and $ef.oh) { $eo = 0.0; foreach ($p in $ef.oh.PSObject.Properties) { $eo += [double]$p.Value * (Get-FlbW $X $p.Name) }; $off += $eo - $es }
        }
    }
    $sfx = $null
    if ($it.rand) { $b = Get-FlbBestSuffix $it $X $dps $off; if ($b) { $st += $b.s; $dps = $b.dps; $off = $b.off; $sfx = $b.n } }
    $h1 = 0.0; $h2 = 0.0
    if ($capped) {
        $hp = [double]$it.stats.hitPct + $(if ($X.pen) { [double]$it.stats.splpen * $X.pen } else { 0 }); $rh = [double]$it.stats.rhitPct
        $h1 = $hp + $(if ($X.kinds[0] -eq 'ranged') { $rh } else { 0 })
        if ($X.kinds.Count -gt 1) { $h2 = $hp + $(if ($X.kinds[1] -eq 'ranged') { $rh } else { 0 }) }
    }
    return @{ stats = $st; dps = $dps; off = $off; h1 = $h1; h2 = $h2; sfx = $sfx; px = $px; x = $(if ($X.exp) { [double]$it.stats.expPct } else { 0.0 }) }
}
# a candidate: points the addon's lists show (score), without hit (nonhit), its hit for the whole set (h)
function New-FlbCand([string]$id, $it, $parts, $X, [bool]$offHand) {
    $nonhit = $parts.stats + $(if ($offHand) { $parts.off } else { $parts.dps })
    $hs = [FlbSearch]::HitScore($parts.h1, $parts.h2, $X.caps, $X.floors, $X.below, $X.over)
    if ($parts.x) { $hs += Get-FlbExpGain $X $X.exp.floor $parts.x }
    return @{ x = $parts.x; id = $id; it = $it; nonhit = $nonhit; h = $parts.h1; score = $nonhit + $hs; set = $FlbSetOf[$id]; sfx = $parts.sfx; rand = [bool]$it.rand; px = $parts.px }
}
# (Scoring.lua ByScore: on a tie the most armor first, v1.24 - a raid healer's weights have none, so cloth and mail can score the same)
function Sort-FlbCands($list) { @($list | Sort-Object @{ e = { $_.score }; Descending = $true }, @{ e = { [double]$_.it.stats.armor }; Descending = $true }, @{ e = { [int]$_.it.ilvl }; Descending = $true }, @{ e = { [int]$_.id } }) }

# the Tier 0 sets (OffClass.lua TIER0: set id -> its class): on another class their bonuses count half (SetScore, v1.24)
$FlbTier0 = @{ 181 = 'MAGE'; 182 = 'PRIEST'; 183 = 'WARLOCK'; 184 = 'ROGUE'; 185 = 'DRUID'; 186 = 'HUNTER'; 187 = 'SHAMAN'; 188 = 'PALADIN'; 189 = 'WARRIOR' }
# a set's bonuses at $count pieces (SetScore): points, hit and expertise (those two apart where they have caps)
function Get-FlbSetVal($set, [int]$count, $X) {
    $capped = $X.caps.Length -gt 0
    $by = Get-FlbSpecRow $set.values.($X.cls) $X; $at = 0; $v = $null
    if ($by) { foreach ($p in $by.PSObject.Properties) { $k = [int]$p.Name; if ($k -le $count -and $k -gt $at) { $at = $k; $v = $p.Value } } }
    $sc = 0.0; $hit = 0.0; $exp = 0.0
    if ($v) { foreach ($p in $v.PSObject.Properties) {
        if ($capped -and $X.pen -and $p.Name -eq 'splpen') { $hit += [double]$p.Value * $X.pen }   # (and its own weight below: v1.22.1)
        if ($capped -and $p.Name -in 'hitPct', 'rhitPct') { if ($p.Name -eq 'hitPct') { $hit += [double]$p.Value }; continue }
        if ($X.exp -and $p.Name -eq 'expPct') { $exp += [double]$p.Value; continue }
        $sc += [double]$p.Value * (Get-FlbW $X $p.Name) } }
    $own = $FlbTier0[[int]$set.id]; if ($own -and $own -ne $X.cls) { $sc *= 0.5; $hit *= 0.5; $exp *= 0.5 }
    return @($sc, $hit, $exp)
}
# WholeSet.lua SearchHit: the best whole set for one weapon setup, hit priced against its caps. $groups: ordered key -> @{ n; cands } or @{ hands; main; off }
function Get-FlbPlanHit($groups, $X) {
    $capped = $X.caps.Length -gt 0; $below = $X.below
    # set values: per set the counts that pay and what they are worth (SetScore: points, and hit when capped)
    $setVal = @{}
    $valOf = { param($set, [int]$count)
        $key = "$($set.name)|$count"
        if (-not $setVal.ContainsKey($key)) { $v3 = Get-FlbSetVal $set $count $X; $setVal[$key] = @(($v3[0] + $X.expPrice * $v3[2]), $v3[1]) }
        $setVal[$key] }
    # the sets worth tracking (TrackedSets): one whose bonus can make up for what its pieces lose
    $lists = @(); foreach ($g in $groups.Values) { if ($g.cands) { $lists += , @{ n = $g.n; l = $g.cands; gk = $g } } else { $lists += , @{ n = 1; l = $g.main; gk = $g }; if ($g.off) { $lists += , @{ n = 1; l = $g.off; gk = $g } } } }
    $bySet = @{}
    foreach ($L in $lists) {
        $best = 0.0; foreach ($c in $L.l) { if ($c.nonhit -gt $best) { $best = $c.nonhit } }
        foreach ($c in $L.l) { if (-not $c.set) { continue }
            $sn = $c.set.name; if (-not $bySet[$sn]) { $bySet[$sn] = @{ set = $c.set; g = @{} } }
            $gid = [Runtime.CompilerServices.RuntimeHelpers]::GetHashCode($L.gk)
            if (-not $bySet[$sn].g[$gid]) { $bySet[$sn].g[$gid] = @{ n = $L.n; l = [Collections.ArrayList]@() } }
            [void]$bySet[$sn].g[$gid].l.Add(@{ id = $c.id; loss = [Math]::Max(0.0, $best - ($c.nonhit + $c.h * $below)) }) }
    }
    $tracked = [ordered]@{}
    foreach ($sn in ($bySet.Keys | Sort-Object)) {
        $losses = @()
        foreach ($gg in $bySet[$sn].g.Values) { $seen = @{}; $k = 0
            foreach ($lx in @($gg.l | Sort-Object { $_.loss })) { if ($k -lt $gg.n -and -not $seen[$lx.id]) { $seen[$lx.id] = 1; $k++; $losses += $lx.loss } } }
        $losses = @($losses | Sort-Object)
        $by = Get-FlbSpecRow $bySet[$sn].set.values.($X.cls) $X; if (-not $by) { continue }
        $keep = $false; $top = 0
        foreach ($cnt in @($by.PSObject.Properties | ForEach-Object { [int]$_.Name } | Sort-Object)) {
            if ($cnt -le $losses.Count) { $sv = & $valOf $bySet[$sn].set $cnt; $lost = 0.0; for ($i = 0; $i -lt $cnt; $i++) { $lost += $losses[$i] }
                if ($sv[0] + $sv[1] * $below -gt $lost) { $keep = $true }; $top = $cnt } }
        if ($keep) { $tracked[$sn] = @{ i = $tracked.Count; max = $top; set = $bySet[$sn].set } }
    }
    $tidx = { param($c) if ($c.set -and $tracked.Contains($c.set.name)) { $tracked[$c.set.name].i } else { -1 } }
    $step = $(if ($X.pen) { 30 } else { 10 }); [FlbSearch]::Step = [double]$step
    $tenths = { param($h) [int][Math]::Floor($h * $step + 0.5) }
    # Thin: the best `keep` of each hit and tracked set, one per limit category
    $thin = { param($cands, [int]$keep)
        $by = @{}
        foreach ($c in $cands) { $k = "$(& $tenths $c.h):$(& $tidx $c):$([int]$c.it.limit)"; if (-not $by[$k]) { $by[$k] = [Collections.ArrayList]@() }; [void]$by[$k].Add($c) }
        $out = @()
        foreach ($l in $by.Values) { $kept = 0; $lim = @{}
            foreach ($c in @($l | Sort-Object @{ e = { $_.nonhit }; Descending = $true }, @{ e = { [double]$_.it.stats.armor }; Descending = $true }, @{ e = { [int]$_.it.ilvl }; Descending = $true }, @{ e = { [int]$_.id } })) { if ($kept -ge $keep) { break }
                if ($c.it.limit -and $lim[[string]$c.it.limit]) { continue }; if ($c.it.limit) { $lim[[string]$c.it.limit] = 1 }; $out += $c; $kept++ } }
        @($out | Sort-Object @{ e = { $_.nonhit }; Descending = $true }, @{ e = { [double]$_.it.stats.armor }; Descending = $true }, @{ e = { [int]$_.it.ilvl }; Descending = $true }, @{ e = { [int]$_.id } }) }
    $same = { param($a, $b, [bool]$isSelf) if ($a.id -ne $b.id) { return -not ($a.it.limit -and $a.it.limit -eq $b.it.limit) }; return $isSelf -and (Test-FlbTwoCopies $a.it) }   # (rings: $isSelf = the same candidate)
    $gKeys = @($groups.Keys); $opts = @()
    # OneOfLimit: the limit categories more than one group has candidates of (crafted Tier 1, "Unique-Equipped: Artisan's Tier (1)"
    # on shoulders, hands, legs and feet): one of them in the whole set (two after a Rousing Seed Pod, ns.LimitCount: not assumed)
    $limIdx = @{}; $limWhere = @{}
    foreach ($gk in $gKeys) { $g = $groups[$gk]
        foreach ($c in @(@($g.cands) + @($g.main) + @($g.off) | Where-Object { $_ })) { $lm = [string]$c.it.limit; if (-not $lm -or $limIdx.ContainsKey($lm)) { continue }
            if (-not $limWhere.ContainsKey($lm)) { $limWhere[$lm] = $gk } elseif ($limWhere[$lm] -ne $gk) { $limIdx[$lm] = $limIdx.Count } } }
    foreach ($gk in $gKeys) {
        $g = $groups[$gk]; $o = [Collections.ArrayList]@()
        if ($g.main) {
            $mains = & $thin $g.main $(if ($g.off) { 2 } else { 1 })
            if ($g.off) { $offs = & $thin $g.off 2; foreach ($m in $mains) { foreach ($f in $offs) { if (& $same $m $f ($m.id -eq $f.id)) { [void]$o.Add(@($m, $f)) } } } }
            else { foreach ($m in $mains) { [void]$o.Add(@($m)) } }
        } elseif ($g.n -eq 2) {
            $l = & $thin $g.cands 2
            for ($i = 0; $i -lt $l.Count; $i++) { for ($j = $i; $j -lt $l.Count; $j++) { if (& $same $l[$i] $l[$j] ($i -eq $j)) { [void]$o.Add(@($l[$i], $l[$j])) } } }
            if (-not $o.Count -and $l.Count) { [void]$o.Add(@($l[0])) }
        } else { foreach ($c in (& $thin $g.cands 1)) { [void]$o.Add(@($c)) } }
        # one option per hit and set count (Dedupe)
        $best = @{}
        foreach ($picks in $o) { $nh = 0.0; $h = 0.0; $sets = @(); $seen = @{}; $lims = @()
            foreach ($c in $picks) { $nh += $c.nonhit; $h += $c.h; $ti = & $tidx $c; if ($ti -ge 0 -and -not $seen[$c.id]) { $seen[$c.id] = 1; $sets += $ti }
                $lm = [string]$c.it.limit; if ($lm -and $limIdx.ContainsKey($lm)) { $lims += $limIdx[$lm] } }
            $k = "$(& $tenths $h):$((@($sets | Sort-Object)) -join ','):L$((@($lims | Sort-Object)) -join ',')"
            if (-not $best[$k] -or $nh -gt $best[$k].nh) { $best[$k] = @{ picks = $picks; nh = $nh; h = $h; sets = [int[]]$sets; lims = [int[]]$lims } } }
        $opts += , @($best.Values | Sort-Object @{ e = { $_.nh }; Descending = $true })
    }
    # the hit room (HitRoom): how much more hit is still worth something
    $room = 0
    if ($capped) { $r = $(if ($X.caps.Length -gt 1) { $X.caps[1] - $X.floors[1] } elseif ($X.over -gt 0) { $X.caps[0] - $X.floors[0] + 30 } else { $X.caps[0] - $X.floors[0] }); $room = [int][Math]::Max(0, [Math]::Ceiling($r * $step)) }
    $nS = $tracked.Count; $maxC = [int[]]@(0) * $nS; $sScore = New-Object 'double[][]' $nS; $sHit = New-Object 'double[][]' $nS
    foreach ($t in $tracked.Values) { $maxC[$t.i] = $t.max; $sScore[$t.i] = [double[]]@(0.0) * ($t.max + 1); $sHit[$t.i] = [double[]]@(0.0) * ($t.max + 1)
        for ($c = 1; $c -le $t.max; $c++) { $v = & $valOf $t.set $c; $sScore[$t.i][$c] = $v[0]; $sHit[$t.i][$c] = $v[1] } }
    # the bonuses two of the tracked sets share (ns.SetSteps)
    $ovK = New-Object 'int[][]' $nS; $ovI = New-Object 'int[]' $nS; $kIdx = @{}
    foreach ($t in $tracked.Values) { $ovI[$t.i] = [int]$t.set.id; $row = New-Object 'int[]' ($t.max + 1); $stp = $Flb.setSteps."$($t.set.id)"
        if ($stp) { foreach ($p in $stp.PSObject.Properties) { if ([int]$p.Name -le $t.max) { if (-not $kIdx.ContainsKey($p.Value)) { $kIdx[$p.Value] = $kIdx.Count + 1 }; $row[[int]$p.Name] = $kIdx[$p.Value] } } }
        $ovK[$t.i] = $row }
    [FlbSearch]::OvKey = $ovK; [FlbSearch]::OvId = $ovI
    $oN = New-Object 'double[][]' $opts.Count; $oH = New-Object 'int[][]' $opts.Count; $oS = New-Object 'int[][][]' $opts.Count; $oL = New-Object 'int[][][]' $opts.Count
    for ($g = 0; $g -lt $opts.Count; $g++) {
        $oN[$g] = [double[]]@($opts[$g] | ForEach-Object { $_.nh }); $oH[$g] = [int[]]@($opts[$g] | ForEach-Object { & $tenths $_.h })
        $oS[$g] = New-Object 'int[][]' $opts[$g].Count; $oL[$g] = New-Object 'int[][]' $opts[$g].Count
        for ($i = 0; $i -lt $opts[$g].Count; $i++) { $oS[$g][$i] = [int[]]$opts[$g][$i].sets; $oL[$g][$i] = [int[]]@($opts[$g][$i].lims) }
    }
    $total = 0.0
    $limMost = [int[]]@(1) * $limIdx.Count
    $pick = [FlbSearch]::Run($oN, $oH, $oS, $maxC, $sScore, $sHit, $room, $X.caps, $X.floors, $X.below, $X.over, [ref]$total, $oL, $limMost)
    $out = [ordered]@{}; $gearHit = 0.0; $counts = @{}
    for ($g = 0; $g -lt $gKeys.Count; $g++) { if ($pick[$g] -lt 0) { continue }
        $ps = @($opts[$g][$pick[$g]].picks); if ($gKeys[$g] -ne 'weapons') { $ps = @($ps | Sort-Object @{ e = { $_.score }; Descending = $true }, @{ e = { [double]$_.it.stats.armor }; Descending = $true }, @{ e = { [int]$_.it.ilvl }; Descending = $true }, @{ e = { [int]$_.id } }) }; $out[$gKeys[$g]] = $ps
        foreach ($c in $ps) { $gearHit += $c.h; if ($c.set) { $counts[$c.set.name] = 1 + [int]$counts[$c.set.name] } } }
    $setHit = 0.0; foreach ($sn in $counts.Keys) { $s = @($Flb.sets | Where-Object { $_.name -eq $sn })[0]; if ($s) { $setHit += (& $valOf $s $counts[$sn])[1] } }
    return @{ picks = $out; total = $total; hit = $gearHit + $setHit; sets = $counts }
}

# a whole set as it is worth (WholeSet.lua Whole): hit and expertise each priced against its caps; @{ total; x = its gear expertise }
$FlbSetByName = @{}
function Get-FlbWhole($picks, $X) {
    if (-not $FlbSetByName.Count) { foreach ($s in $Flb.sets) { $FlbSetByName[$s.name] = $s } }
    $v = 0.0; $h = 0.0; $gx = 0.0; $n = @{}; $seen = @{}
    foreach ($ps in $picks.Values) { foreach ($c in @($ps)) { $v += $c.nonhit; $h += $c.h; $gx += $c.x
        if ($c.set -and -not $seen["$($c.id)"]) { $seen["$($c.id)"] = 1; $n[$c.set.name] = 1 + [int]$n[$c.set.name] } } }
    $by = @{}
    foreach ($sn in $n.Keys) { $set = $FlbSetByName[$sn]; $r = Get-FlbSetVal $set $n[$sn] $X; $v += $r[0]; $h += $r[1]; $gx += $r[2]
        $stp = $Flb.setSteps."$($set.id)"
        if ($stp) { foreach ($p in $stp.PSObject.Properties) { $at = [int]$p.Name; if ($at -gt $n[$sn]) { continue }
            $a = Get-FlbSetVal $set $at $X; $b = Get-FlbSetVal $set ($at - 1) $X
            if (-not $by[$p.Value]) { $by[$p.Value] = [Collections.ArrayList]@() }
            [void]$by[$p.Value].Add(@{ s = $a[0] - $b[0]; h = $a[1] - $b[1]; e = $a[2] - $b[2]; id = [int]$set.id }) } } }
    foreach ($l in $by.Values) { if ($l.Count -lt 2) { continue }
        foreach ($o in @($l | Sort-Object @{ e = { $_.s }; Descending = $true }, @{ e = { $_.h }; Descending = $true }, @{ e = { $_.e }; Descending = $true }, @{ e = { $_.id } } | Select-Object -Skip 1)) { $v -= $o.s; $h -= $o.h; $gx -= $o.e } }
    if ($X.caps.Length) { $v += [FlbSearch]::HitWorth($h, $X.caps, $X.floors, $X.below, $X.over) }
    return @{ total = $v + (Get-FlbExpGain $X $X.exp.floor $gx); x = $gx; hit = $h; sets = $n }
}
# WholeSet.lua Search (v1.19): expertise has caps as hit does. Each 1% gets one price in the search, the set found its real
# worth; where the price at the cap's two sides pulls the set over and under it, a few prices in between and the mixes of the
# two nearest sets. Without expertise in play it is the plain search.
function Get-FlbPlanCore($groups, $X) {
    $e = $X.exp; if (-not $e) { return Get-FlbPlanHit $groups $X }
    $cands = [Collections.ArrayList]@(); $any = $false; $sets = @{}
    foreach ($g in $groups.Values) { foreach ($c in @(@($g.cands) + @($g.main) + @($g.off))) { if (-not $c) { continue }
        if ($c.x) { $any = $true; [void]$cands.Add($c) }
        if ($c.set -and -not $sets[$c.set.name]) { $sets[$c.set.name] = 1; $by = Get-FlbSpecRow $c.set.values.($X.cls) $X
            if ($by) { foreach ($p in $by.PSObject.Properties) { if ($p.Value.expPct) { $any = $true } } } } } }
    if (-not $any) { return Get-FlbPlanHit $groups $X }
    $inf = [double]::PositiveInfinity
    $slopes = @(@{ w = $e.below; to = $e.caps[0] }, @{ w = $e.over; to = $(if ($e.caps.Length -gt 1) { [Math]::Max($e.caps[0], $e.caps[1]) } else { $inf }) }); if ($e.caps.Length -gt 1) { $slopes += @{ w = 0.0; to = $inf } }
    $res = @{ best = $null; bound = $inf }
    $at = { param([double]$price)
        $own = @($cands | ForEach-Object { $_.nonhit }); foreach ($c in $cands) { $c.nonhit += $price * $c.x }
        $X.expPrice = $price
        try { $a = Get-FlbPlanHit $groups $X } finally { $X.expPrice = 0.0; for ($i = 0; $i -lt $cands.Count; $i++) { $cands[$i].nonhit = $own[$i] } }
        $w = Get-FlbWhole $a.picks $X; $a.total = $w.total; $a.at = $e.floor + $w.x
        $top = 0.0; $from = $e.floor
        foreach ($s in $slopes) { if ($s.to -gt $from -and $s.w -gt $price) { $top += ($s.w - $price) * ($s.to - $from); $from = $s.to } }
        $a.bound = $w.total - (Get-FlbExpGain $X $e.floor $w.x) + $price * $w.x + $top
        if (-not $res.best -or $a.total -gt $res.best.total + 1e-9) { $res.best = $a }
        $res.bound = [Math]::Min($res.bound, $a.bound)
        $a }
    $side = { param($a, [double]$price) $left = $null; $right = $null
        foreach ($s in $slopes) { if ($null -eq $left -and $a.at -le $s.to + 1e-6) { $left = $s.w }; if ($null -eq $right -and $a.at -lt $s.to - 1e-6) { $right = $s.w } }
        if ($left -lt $price - 1e-9) { return 1 }; if ($right -gt $price + 1e-9) { return -1 }; return 0 }
    $high = $null; $low = $null; $over = $null; $under = $null
    foreach ($s in $slopes) { if ($s.to -le $e.floor) { continue }
        $a = & $at $s.w; $sd = & $side $a $s.w
        if ($sd -eq 0) { $high = $null; $low = $null; break }
        if ($sd -gt 0) { $high = $s.w; $over = $a } elseif ($null -ne $high) { $low = $s.w; $under = $a; break } }
    if ($null -ne $high -and $null -ne $low) {
        for ($t = 0; $t -lt 5; $t++) {
            if ($res.bound - $res.best.total -le 2e-4 * [Math]::Abs($res.best.total)) { break }
            $price = ($high + $low) / 2; $a = & $at $price; $sd = & $side $a $price
            if ($sd -eq 0) { break }
            if ($sd -gt 0) { $high = $price; $over = $a } else { $low = $price; $under = $a } }
        if ($res.bound - $res.best.total -gt 2e-4 * [Math]::Abs($res.best.total)) {
            # every mix of the two sets nearest the cap, over the slots they differ in (no more than 8)
            $keys = @(@($over.picks.Keys) + @($under.picks.Keys) | Select-Object -Unique)
            $differ = @($keys | Where-Object { (@($over.picks[$_] | ForEach-Object { $_.id }) -join ',') -ne (@($under.picks[$_] | ForEach-Object { $_.id }) -join ',') })
            if ($differ.Count -le 8) { for ($n = 1; $n -le [Math]::Pow(2, $differ.Count) - 2; $n++) {
                $mix = [ordered]@{}; foreach ($k in $over.picks.Keys) { $mix[$k] = $over.picks[$k] }
                for ($i = 0; $i -lt $differ.Count; $i++) { if ($n -band (1 -shl $i)) { if ($under.picks.Contains($differ[$i])) { $mix[$differ[$i]] = $under.picks[$differ[$i]] } else { $mix.Remove($differ[$i]) } } }
                $lim = @{}; $fits = $true
                foreach ($ps in $mix.Values) { foreach ($c in @($ps)) { $lm = [string]$c.it.limit; if ($lm) { if ($lim[$lm]) { $fits = $false }; $lim[$lm] = 1 } } }
                if (-not $fits) { continue }
                $w = Get-FlbWhole $mix $X
                if ($w.total -gt $res.best.total + 1e-9) { $res.best = @{ picks = $mix; total = $w.total; hit = $w.hit; sets = $w.sets } } } }
        }
    }
    return $res.best
}

# Spell Pierce (user 2026-12-16: "the most accurate for ingame performance"): below 6 points it does nothing at level 60
# (a bonus share under 1% pays nothing: forever-spell-piercing.pages.dev from combat logs; Method's Balance guide 2026-11-30;
# Wowhead's Shadow Priest / Affliction guides). Forever Leveling BiS prices every point. Here a set's pierce counts only from
# 6 points on, talents included (Arcane Subtlety: 15, so a mage's gear pierce always counts).
$FlbPenMin = 6
$FlbTalentPen = @{ MAGE = 15 }
function Get-FlbPenOf($c) { [double]$c.it.stats.splpen }
function Get-FlbPlanPen($plan, $X) { $p = [double]$FlbTalentPen[$X.cls]; foreach ($ps in $plan.picks.Values) { foreach ($c in @($ps)) { $p += Get-FlbPenOf $c } }; $p }
function Get-FlbPlan($groups, $X) {
    if ($X.pen) { return Get-FlbPlanCore $groups $X }   # (penetration is hit there: the addon's own rule)
    $a = Get-FlbPlanCore $groups $X
    $w = Get-FlbW $X 'splpen'; $pa = Get-FlbPlanPen $a $X
    if ($w -le 0 -or $pa -ge $FlbPenMin -or $pa -eq [double]$FlbTalentPen[$X.cls]) { return $a }
    # its pierce stays under the minimum: worth nothing. The best set with pierce priced at 0 may then be better.
    $aReal = $a.total - ($pa - [double]$FlbTalentPen[$X.cls]) * $w
    $strip = { param($c) $v = (Get-FlbPenOf $c) * $w; if ($v -le 0) { return $c }; $n = $c.Clone(); $n.nonhit -= $v; $n.score -= $v; $n.orig = $c; $n }
    $g2 = [ordered]@{}
    foreach ($gk in $groups.Keys) { $g = $groups[$gk]
        if ($g.cands) { $g2[$gk] = @{ n = $g.n; cands = [Collections.ArrayList]@(@($g.cands) | ForEach-Object { & $strip $_ }) } }
        else { $g2[$gk] = @{ main = [Collections.ArrayList]@(@($g.main) | ForEach-Object { & $strip $_ }); off = $(if ($g.off) { [Collections.ArrayList]@(@($g.off) | ForEach-Object { & $strip $_ }) } else { $null }) } } }
    $b = Get-FlbPlanCore $g2 $X
    foreach ($k in @($b.picks.Keys)) { $b.picks[$k] = @($b.picks[$k] | ForEach-Object { if ($_.orig) { $_.orig } else { $_ } }) }
    $pb = Get-FlbPlanPen $b $X; if ($pb -ge $FlbPenMin) { $b.total += ($pb - [double]$FlbTalentPen[$X.cls]) * $w }
    if ($b.total -ge $aReal) { return $b }
    $a.total = $aReal; return $a
}
# an item's points as the lists show them: its pierce counts only if it and the plan's pierce in the other slots reach the minimum
function Get-FlbPenAdjusted($cands, $X, [double]$otherPen) {
    $w = Get-FlbW $X 'splpen'; if ($w -le 0 -or $X.pen) { return @($cands) }
    @($cands | ForEach-Object { $o = Get-FlbPenOf $_; if ($o -gt 0 -and $o + $otherPen -lt $FlbPenMin) { $n = $_.Clone(); $n.score -= $o * $w; $n.nonhit -= $o * $w; $n } else { $_ } })
}

# per slot the ranked lists for one spec and faction, the Best in slot picks first:
# @{ slots = @{ slot = @( @{ id; name; st (points); twoHand; plan } ... ) }; hit; setups = @( @{ key; label; total; weapons } ); best }
# Battleground reputation rewards (the addon calls them PvP and leaves them out) are ranked by their points but never
# chosen by the plan (the user's wish 2026-12-04): Best in slot is the addon's own default set. -NoBg leaves them out entirely.
function Get-FlbRanking([string]$specKey, [string]$fac, [int]$keep = 10, [switch]$NoBg) {
    if (-not $Flb -or -not $FlbI -or -not $FlbSpec[$specKey]) { return $null }
    $cls, $spec = $FlbSpec[$specKey] -split '\.'; $fk = "$cls.$spec"
    $cid = $FlbClassId[$cls]; $side = $(if ($fac -eq 'Alliance') { 1 } else { 2 })
    $setups = $(if ($FlbSpecSetups[$fk]) { $FlbSpecSetups[$fk] } else { @('twohand', 'held') })
    $dagger = @{ 'ROGUE.assassination' = 'both' }[$fk]   # (Subtlety at 60: any main hand, a dagger is weighed - v1.22.1 SPEC_RANGES)
    # the items this spec and faction can have
    $usable = [Collections.ArrayList]@()
    foreach ($p in $FlbI.items.PSObject.Properties) { $it = $p.Value
        if ([int]$it.req -gt 60 -or -not (Test-FlbEquip $it $cid $fk) -or -not (Test-FlbSource $it $side $cid $NoBg.IsPresent $true $true)) { continue }
        # flags: battleground reputation reward; and where it may be picked: Pre-Raid (no honor gear, no raid loot),
        # Pre-Raid with the "PvP Rank Items" switch, Phase I (raid loot too), Phase I with the switch (everything)
        $okPre = Test-FlbSource $it $side $cid $false $false $false; $okPrePvp = Test-FlbSource $it $side $cid $false $true $false
        $okRaid = Test-FlbSource $it $side $cid $false $false $true
        [void]$usable.Add(@($p.Name, $it, (-not (Test-FlbSource $it $side $cid $true $true $true)), @{ pre = $okPre; prePvp = $okPrePvp; raid = $okRaid; pvp = -not $okRaid; raidOnly = -not $okPrePvp })) }
    $plans = @(); $lists = @{}
    foreach ($su in $setups) {
        $X = Get-FlbContext $cls $spec $su; if (-not $X) { continue }
        $groups = [ordered]@{}; foreach ($gk in $FlbGroupOrder) { $groups[$gk] = @{ n = $(if ($gk -in 'ring', 'trinket') { 2 } else { 1 }); cands = [Collections.ArrayList]@() } }
        $main = [Collections.ArrayList]@(); $off = [Collections.ArrayList]@()
        foreach ($u in $usable) { $id = $u[0]; $it = $u[1]; $bg = $u[2]; $ok = $u[3]; $is = [int]$it.slot
            $parts = $null
            if ($FlbArmorSlot.ContainsKey($is) -and -not ($it.cls -eq 2 -and $is -in 13, 17, 21, 22)) {
                $parts = Get-FlbParts $it $id $X; $c = New-FlbCand $id $it $parts $X $false; $c.bg = $bg; $c.ok = $ok; $c.pvp = $ok.pvp; $c.raid = $ok.raidOnly
                if ($c.score -gt 0 -or $is -eq 28) { [void]$groups[$FlbArmorSlot[$is]].cands.Add($c) }
            }
            # the hands (SetupFits): inventory type and the weapon types each hand takes
            $sub = [int]$it.sub; $okMain = $false; $okOff = $false
            if ($su -eq 'twohand') { $okMain = $is -eq 17 -and ($FlbTwoHand -contains $sub -or $sub -eq 14) }
            else {
                $oneT = $it.cls -eq 2 -and ($FlbOneHand -contains $sub -or $sub -eq 14)
                $okMain = $is -in 13, 21 -and $oneT -and -not ($dagger -and $sub -ne 15 -and $sub -ne 14)
                if ($su -eq 'dualwield') { $okOff = $is -in 13, 22 -and $oneT -and -not ($dagger -eq 'both' -and $sub -ne 15 -and $sub -ne 14) }
                else { $okOff = $is -eq 23 -or ($is -eq 14 -and $cid -in 1, 2, 7 -and -not ($su -eq 'shield' -and $false)) }
                if ($su -eq 'shield' -and $fk -in 'WARRIOR.protection', 'PALADIN.protection') { $okOff = $is -eq 14 }
            }
            if ($okMain -or $okOff) { if (-not $parts) { $parts = Get-FlbParts $it $id $X }
                if ($okMain) { $c = New-FlbCand $id $it $parts $X $false; $c.bg = $bg; $c.ok = $ok; $c.pvp = $ok.pvp; $c.raid = $ok.raidOnly; if ($c.score -gt 0) { [void]$main.Add($c) } }
                if ($okOff) { $c = New-FlbCand $id $it $parts $X $true; $c.bg = $bg; $c.ok = $ok; $c.pvp = $ok.pvp; $c.raid = $ok.raidOnly; if ($c.score -gt 0) { [void]$off.Add($c) } } }
        }
        foreach ($gk in @($groups.Keys)) { if (-not $groups[$gk].cands.Count) { $groups.Remove($gk) } }
        $hasOff = $su -ne 'twohand'
        if ($main.Count) { $groups['weapons'] = @{ main = $main; off = $(if ($hasOff -and $off.Count) { $off } else { $null }) } }
        # the default plan is the addon's with PvP on and Honor off: battleground reputation rewards count like any other item,
        # PvP rank items (honor gear) only in the second plan (planPvp: the "PvP Rank Items" switch, the addon with Honor on too)
        $subPlan = { param([scriptblock]$keepIt)
            $pg = [ordered]@{}
            foreach ($gk in $groups.Keys) { $g = $groups[$gk]
                if ($g.cands) { $l = [Collections.ArrayList]@(@($g.cands) | Where-Object $keepIt); if ($l.Count) { $pg[$gk] = @{ n = $g.n; cands = $l } } }
                else { $m = [Collections.ArrayList]@(@($g.main) | Where-Object $keepIt); $o = $(if ($g.off) { [Collections.ArrayList]@(@($g.off) | Where-Object $keepIt) } else { $null })
                       if ($m.Count) { $pg[$gk] = @{ main = $m; off = $(if ($o -and $o.Count) { $o } else { $null }) } } } }
            $pg }
        # Pre-Raid leaves raid loot out (the addon's raids are off by default); Phase I (user 2026-12-11) lets it in
        $plan = Get-FlbPlan (& $subPlan { $_ -and $_.ok.pre }) $X
        $planPvp = Get-FlbPlan (& $subPlan { $_ -and $_.ok.prePvp }) $X
        $planRaid = Get-FlbPlan (& $subPlan { $_ -and $_.ok.raid }) $X
        $planRaidPvp = Get-FlbPlan (& $subPlan { $_ }) $X
        $plans += @{ key = $su; X = $X; plan = $plan; planPvp = $planPvp; planRaid = $planRaid; planRaidPvp = $planRaidPvp; groups = $groups; main = $main; off = $off }
    }
    if (-not $plans.Count) { return $null }
    $mk = { param($c, [bool]$plan) $e = [ordered]@{ id = [int]$c.id; name = $c.it.name; st = [Math]::Round($c.score, 1); twoHand = ([int]$c.it.slot -eq 17); plan = $plan }; if ($c.h -gt 0) { $e.h = [Math]::Round([double]$c.h, 2) }; if ($c.set -and $c.set.name) { $e.set = "$($c.set.name)" }
        if ($c.pvp) { $e.pvp = 1 }; if ($c.raid) { $e.raid = 1 }
        if ($c.px) { $e.px = [ordered]@{}; foreach ($k in @($c.px.Keys | Sort-Object)) { $e.px[$k] = [Math]::Round($c.px[$k], 1) } }; $e }
    $r = Get-FlbOutput $plans $mk $keep 'plan'
    # with PvP rank items (the "PvP Rank Items" switch): whole lists, picks and totals of its own
    $r.pvp = Get-FlbOutput $plans $mk $keep 'planPvp'
    # Phase I: with raid loot, and its own PvP Rank Items view
    $r.raid = Get-FlbOutput $plans $mk $keep 'planRaid'
    $r.raid.pvp = Get-FlbOutput $plans $mk $keep 'planRaidPvp'
    $r.plans = $plans
    return $r
}
# the lists for one of the plans ($which: 'plan' / 'planPvp' / 'planRaid' / 'planRaidPvp'): per slot its picks first,
# then the rest by points (only items that plan may use: no honor gear without PvP, no raid loot outside Phase I)
$FlbPlanOk = @{ plan = 'pre'; planPvp = 'prePvp'; planRaid = 'raid'; planRaidPvp = '' }
function Get-FlbOutput($plans, $mk, [int]$keep, [string]$which) {
    $bestP = @($plans | Sort-Object @{ e = { $_.$which.total * $_.X.unit }; Descending = $true })[0]
    $out = [ordered]@{}; $okKey = $FlbPlanOk[$which]
    $list = { param($cands, $picks, [int]$n, $X, [double]$planPen)
        $ps = @($picks); $ids = @($ps | ForEach-Object { $_.id })
        $other = $planPen - [double](@($ps | ForEach-Object { Get-FlbPenOf $_ }) | Measure-Object -Sum).Sum
        $ps = @(foreach ($c in $ps) { Get-FlbPenAdjusted @($c) $X ($planPen - (Get-FlbPenOf $c)) })
        $cands = Get-FlbPenAdjusted $cands $X $other
        $rest = @(Sort-FlbCands $cands | Where-Object { $ids -notcontains $_.id -and (-not $okKey -or $_.ok.$okKey) })
        $seen = @{}; foreach ($c in $ps) { $seen[$c.it.name] = 1 }
        $rest = @($rest | Where-Object { if ($seen[$_.it.name]) { $false } else { $seen[$_.it.name] = 1; $true } })
        $top = @($rest | Select-Object -First (2 * $n + $keep - $ps.Count))
        # items that only a place / time / enemy pick lifts into the list (px: the site's picks): kept, marked pick-only
        $floor = $(if ($top.Count) { $top[-1].score } else { 0 })
        $lift = @($rest | Select-Object -Skip $top.Count | Where-Object { $_.px -and ($_.score + [double](@($_.px.Values) | Measure-Object -Sum).Sum) -gt $floor })
        @(@($ps | ForEach-Object { & $mk $_ $true }) + @($top | ForEach-Object { & $mk $_ $false }) + @($lift | ForEach-Object { $e = & $mk $_ $false; $e.po = 1; $e })) }
    # each entry's BiS enchant, priced with the weights of the setup the row comes from
    # ench: the best enchant; up to 5 with their points go along (only those within 75% of the best's points) (ea on a weapon row, eo per slot otherwise - same for every item there)
    $eo = [ordered]@{}
    $addE = { param($rows, $X, [string]$gk) foreach ($e in @($rows)) { if ($e) { $rk = @(Get-FlbEnchRanked $X $gk $FlbI.items."$($e.id)"); if ($rk.Count -and $rk[0]) { $e.ench = [int]$rk[0].id
        $l = @($rk | Where-Object { $_.sc -ge 0.75 * $rk[0].sc } | Select-Object -First 5 | ForEach-Object { ,@([int]$_.id, [Math]::Round($_.sc, 1)) })
        if ($gk -in 'mainhand', 'offhand', 'twohand', 'relic') { $e.ea = $l } elseif (-not $eo.Contains($gk)) { $eo[$gk] = $l } } } }; $rows }
    foreach ($gk in $FlbGroupOrder) { if ($bestP.groups.Contains($gk)) { $out[$gk] = & $addE (& $list $bestP.groups[$gk].cands $bestP.$which.picks[$gk] $bestP.groups[$gk].n $bestP.X (Get-FlbPlanPen $bestP.$which $bestP.X)) $bestP.X $gk } }
    # the weapons: a two-hand row from the two-hander's plan, main hand + off hand rows from the one-hand setup's
    $sOut = @()
    foreach ($p in $plans) {
        $wp = @($p.$which.picks['weapons'])
        if ($p.key -eq 'twohand') { $out['twohand'] = & $addE (& $list $p.main $(if ($wp.Count) { @($wp[0]) } else { @() }) 1 $p.X (Get-FlbPlanPen $p.$which $p.X)) $p.X 'twohand' }
        else {
            $out['mainhand'] = & $addE (& $list $p.main $(if ($wp.Count) { @($wp[0]) } else { @() }) 1 $p.X (Get-FlbPlanPen $p.$which $p.X)) $p.X 'mainhand'
            if ($p.off.Count) { $out['offhand'] = & $addE (& $list $p.off $(if ($wp.Count -gt 1) { @($wp[1]) } else { @() }) 1 $p.X (Get-FlbPlanPen $p.$which $p.X)) $p.X 'offhand' }
        }
        $sOut += [ordered]@{ key = $p.key; label = $FlbSetupLabel[$p.key]; total = [Math]::Round($p.$which.total * $p.X.unit, 1)
                             weapons = [Math]::Round((@($wp | ForEach-Object { $_.score }) | Measure-Object -Sum).Sum, 1) }
        if ($p.X.unit -ne 1) { $sOut[-1].u = [Math]::Round($p.X.unit, 4) }   # (its items' points x u = points of the default setup)
    }
    $X = $bestP.X
    $hit = $(if ($X.caps.Length) { [ordered]@{ total = [Math]::Round($X.floors[0] + $bestP.$which.hit, 1); talents = $X.floors[0]; cap = $X.caps[0]; w = [Math]::Round($X.below, 2); wo = [Math]::Round($X.over, 2) } } else { $null })
    return @{ slots = $out; hit = $hit; setups = $sOut; best = $bestP.key; eo = $eo }
}
