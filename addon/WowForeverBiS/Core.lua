local ADDON, ns = ...

-- WoW Forever BiS: the site's best-in-slot lists in game. The lists are the
-- ranking of the Forever Leveling BiS addon by Thunder (Data.lua, made by the
-- site's app\build-addon.ps1). This file: saved settings, the lists' slot
-- model (as the site builds it), collected items (scanned automatically from
-- what you wear, carry and keep in the bank) and the code for the website.

ns.TITLE = "WoW Forever BiS"
ns.VERSION = "0.3.0"
-- The exchange codes' format (both ways: "Copy for website" and the site's
-- "Copy to addon"). Bump it only for a change older readers cannot handle;
-- new fields need no bump (readers ignore what they do not know).
ns.FMT = 1
ns.PER = { ring = 2, trinket = 2 } -- two BiS / 2nd best for rings and trinkets
ns.MAX_ALTS = 4

local D = ns.Data

-- ---------------------------------------------------------------- classes
-- The site's class names ("Druid") and the game's tokens ("DRUID").
ns.classes = {}      -- in the data's order: { "Druid", "Hunter", ... }
ns.specsOf = {}      -- class -> { spec, ... }
ns.specByKey = {}    -- "balance-druid" -> spec
ns.classIds = {}     -- class -> { [itemId] = true } every item in any of its lists
for _, sp in ipairs(D.specs) do
    if not ns.specsOf[sp.c] then
        ns.specsOf[sp.c] = {}
        ns.classes[#ns.classes + 1] = sp.c
        ns.classIds[sp.c] = {}
    end
    table.insert(ns.specsOf[sp.c], sp)
    ns.specByKey[sp.k] = sp
    local ids = ns.classIds[sp.c]
    for _, tiers in pairs(sp.f) do
        for _, t in ipairs(tiers) do
            for _, lists in pairs({ t.d or {}, t.p or {}, t.po or {}, t.ppo or {} }) do
                for _, l in pairs(lists) do
                    for i = 1, #l, 2 do ids[l[i]] = true end
                end
            end
        end
    end
end

local function SiteClass(token)
    if not token then return nil end
    return token:sub(1, 1) .. token:sub(2):lower()
end

-- ---------------------------------------------------------------- items
-- Name, quality and icon: the game's (in the client's language) once it has
-- the item, else the data's.
local Info = (C_Item and C_Item.GetItemInfo) or GetItemInfo
local IconOf = (C_Item and C_Item.GetItemIconByID) or GetItemIcon

-- an enchanter's enchant is a spell: its key is "s<spellId>" (applied enchants are item ids)
function ns.SpellOf(id)
    return type(id) == "string" and tonumber(id:match("^s(%d+)$")) or nil
end

function ns.Item(id)
    local sp = ns.SpellOf(id)
    if sp then
        local d = D.items[id] or { "Enchant " .. sp, 1, "", "" }
        local name, _, tex = nil, nil, nil
        if GetSpellInfo then local ok, n, r, t = pcall(GetSpellInfo, sp) if ok then name, tex = n, t end
        elseif C_Spell and C_Spell.GetSpellInfo then
            local ok, i = pcall(C_Spell.GetSpellInfo, sp)
            if ok and i then name, tex = i.name, i.iconID end
        end
        if not tex and d[3] ~= "" then tex = tonumber(d[3]) or ("Interface\\Icons\\" .. d[3]) end
        return { id = id, spell = sp, name = name or d[1], q = d[2] or 1,
                 icon = tex or "Interface\\Icons\\INV_Misc_QuestionMark", src = "", pvp = false }
    end
    local d = D.items[id] or { "Item " .. id, 1, "", "" }
    local name, link, q, tex
    if Info then
        local n, l, qq, _, _, _, _, _, _, t = Info(id)
        name, link, q, tex = n, l, qq, t
    end
    if not name and C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
    if not tex and IconOf then tex = IconOf(id) end
    if not tex and d[3] ~= "" then tex = tonumber(d[3]) or ("Interface\\Icons\\" .. d[3]) end
    return {
        id = id,
        name = name or d[1],
        q = q or d[2] or 1,
        icon = tex or "Interface\\Icons\\INV_Misc_QuestionMark",
        link = link,
        src = (ns.char and ns.char.faction == "Horde" and d.h) or d[4] or "",
        pvp = d.p == 1,
        wf = d.wf,   -- Wowhead changed its stats after Forever Leveling BiS's data (the ranking uses Wowhead's)
    }
end

function ns.QualityColor(q)
    local c = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
    if c then return c.r, c.g, c.b end
    return 1, 1, 1
end

-- ---------------------------------------------------------------- where items come from
-- Instances (the site's INST): name -> { name, short, type, order }.
ns.inst = {}
for i, x in ipairs(D.inst or {}) do ns.inst[x[1]] = { name = x[1], short = x[2], type = x[3], order = i } end
local function Short(n)
    local x = ns.inst[n]
    return (x and x.short and x.short ~= "") and x.short or n
end
ns.Short = Short

-- The site's TYPE names and PROF short names.
ns.TYPE = { dungeon = "Dungeon drop", raid = "Raid drop", upgrade = "T0.5 upgrade", tier1 = "Tier 1 set", world = "World drop", quest = "Quest",
            craft = "Crafted", rep = "Reputation", vendor = "Vendor", rare = "Rare / outdoor boss", other = "Other" }
local PROF = { Tailoring = "Tailor", Leatherworking = "LW", Blacksmithing = "BS", Engineering = "Eng", Alchemy = "Alch",
               Enchanting = "Ench" }
local TAG = { upgrade = "T0.5", tier1 = "T1", quest = "Quest", rep = "Rep", vendor = "Vendor", world = "World", rare = "Rare" }

-- An item's source for the faction shown: { t = type, i = instance, b = boss, x = chance, l = label, ... } (Data.lua).
function ns.Src(id)
    local d = D.items[id]
    if not d then return nil end
    if ns.char and ns.char.faction == "Horde" and d.oh then return d.oh end
    return d.o
end
local function Label(s) return s and (s.l or s.b) end

-- The short tag under an alternative's icon (the site's tagText()).
function ns.Tag(id)
    local s = ns.Src(id)
    if not s then return "" end
    if s.i then return Short(s.i) end
    if s.t == "craft" then return PROF[Label(s) or ""] or "Craft" end
    return TAG[s.t] or ""
end

-- The source's colour key (the site's --s-<type>).
function ns.SrcKey(id)
    local s = ns.Src(id)
    return (s and s.t) or "other"
end

-- " 17.6%" (the site's pct()).
function ns.Pct(c)
    if not c or c == 0 then return "" end
    return " " .. string.format(c < 10 and "%.1f" or "%.0f", c) .. "%"
end
local Pct = ns.Pct

-- The reputation an item needs and at which standing, for the faction shown.
function ns.RepNeed(id)
    local d = D.items[id]
    if not d then return nil end
    if ns.char and ns.char.faction == "Horde" and d.rh then return D.reps[d.rh], d.rsh or d.rs end
    return d.r and D.reps[d.r], d.rs
end

-- Where it comes from, in lines for the hover (the site's hover panel): { { text, colour key }, ... }.
function ns.SourceLines(id)
    local s = ns.Src(id) or {}
    local L = {}
    local t = ns.TYPE[s.t or ""] or ""
    if s.t == "upgrade" then
        if s.v then
            t = t .. ": bring " .. s.v .. (s.i and (" (" .. s.i .. " - " .. (s.b or "") .. Pct(s.x) .. ")") or " (world drop)")
        end
        if s.q then t = t .. " to " .. s.q .. (s.qz and (" in " .. s.qz) or "") end
        if s.bx then t = t .. ", then " .. s.bx end
    elseif s.i and s.b then t = t .. ": " .. s.i .. " - " .. s.b .. Pct(s.x)
    elseif s.i then t = t .. ": " .. s.i .. " - " .. (Label(s) or "")
    elseif Label(s) then t = t .. ": " .. Label(s) .. Pct(s.x) end
    if t ~= "" then L[#L + 1] = { t, s.t or "other" } end
    if s.t == "upgrade" and s.nd and #s.nd > 1 then L[#L + 1] = { "The quest wants: " .. table.concat(s.nd, ", ") } end
    for _, a in ipairs(s.al or {}) do
        local pre = a.k == "component" and ((a.g and "The quest also wants " or "Needs ") .. (a.v or "") .. ": ")
            or (a.k == "quest" and "" or "Also: ")
        L[#L + 1] = { "  + " .. pre .. (a.i and (a.i .. " - ") or "") .. (a.b or "") .. Pct(a.x) }
    end
    local rep, standing = ns.RepNeed(id)
    if rep then L[#L + 1] = { "Needs " .. rep .. (standing and (" at " .. standing) or ""), "rep" } end
    if s.sea then L[#L + 1] = { "Seasonal: " .. s.sea .. " only - kept out of BiS / 2nd best", "seasonal" } end
    return L
end

-- ---------------------------------------------------------------- saved settings
-- WowForeverBiSDB (account): minimap button, window position, the website's
-- settings (sheets, custom, siteAt: see "the website's settings" below).
-- WowForeverBiSChar (this character): collected items (owned, bank, seen: see
-- "collected items" below) and what the window shows (spec, tier, faction).
local function InitDB()
    WowForeverBiSDB = WowForeverBiSDB or {}
    WowForeverBiSChar = WowForeverBiSChar or {}
    ns.db, ns.char = WowForeverBiSDB, WowForeverBiSChar
    ns.char.owned = ns.char.owned or {}
    ns.char.seen = ns.char.seen or {}
    ns.char.dismissed = nil -- (0.1: unmarked by hand; collected items now follow what you own)
    ns.db.sheets = ns.db.sheets or {}
    ns.db.custom = ns.db.custom or {}
    local _, token = UnitClass("player")
    ns.playerClass = SiteClass(token)
    local fac = UnitFactionGroup and UnitFactionGroup("player")
    ns.playerFaction = (fac == "Horde") and "Horde" or "Alliance"
    if not ns.char.faction then ns.char.faction = ns.playerFaction end
    if not (ns.char.spec and ns.specByKey[ns.char.spec]) then
        local own = ns.specsOf[ns.playerClass]
        ns.char.spec = (own and own[1] or D.specs[1]).k
    end
end

-- ---------------------------------------------------------------- the lists
function ns.Spec() return ns.specByKey[ns.char.spec] or D.specs[1] end

-- The spec's tiers for the faction shown (or the other one if it has none),
-- with the ones the guides have not published yet (none = true: no lists).
function ns.Tiers()
    local sp = ns.Spec()
    return sp.f[ns.char.faction] or sp.f.Alliance or sp.f.Horde or {}
end

-- The tier shown: the one picked if it has lists, else the first with lists.
function ns.Tier()
    local tiers = ns.Tiers()
    for _, t in ipairs(tiers) do
        if t.n == ns.char.tier and not t.none then return t end
    end
    for _, t in ipairs(tiers) do
        if not t.none then return t end
    end
    return tiers[1]
end

-- ---------------------------------------------------------------- the website's settings
-- Pasted from the site ("Copy to addon"), for all characters, per spec and
-- tier as the site keeps them ("balance-druid|Pre-Raid"):
--   db.sheets[key] = { f = { source filters, pvp = "on" }, c = true (Custom list on),
--                      ps = { { n = name, f = filters, h = highlighted dungeon }, ... } (saved filters) }
--   db.custom[spec][tier][slot] = { itemId or false (an empty spot), ... }
-- db.siteAt: when they were copied on the site. They are made on the site; in game
-- only f and c change, by switching between the saved filters (see "saved filters").
function ns.SheetKey(T) return ns.Spec().k .. "|" .. (T and T.n or "") end

function ns.Sheet(T) return ns.db.sheets[ns.SheetKey(T)] end

function ns.CustomList(T, slot)
    local c = ns.db.custom[ns.Spec().k]
    c = c and T and c[T.n]
    return c and c[slot]
end

-- What decides this tier's lists: { f = filters, customOn }.
function ns.View(T)
    local s = ns.Sheet(T) or {}
    return { f = s.f or {}, customOn = s.c and true or false }
end

function ns.PvPOn(T) return ns.View(T or ns.Tier()).f.pvp == "on" end

-- ---------------------------------------------------------------- saved filters
-- The website's saved filters for this tier (db.sheets[key].ps = { { n = name, f = filters,
-- h = highlighted dungeon }, ... }), as Copy to addon sent them. They are made on the site;
-- in game you only switch between them (like the site's Saved filters panel): Guide BIS
-- (no filters), the Custom list (when the site has one for this tier) or a saved filter.
function ns.Presets(T) local s = ns.Sheet(T) return (s and s.ps) or {} end

function ns.HasCustom(T)
    local c = ns.db.custom[ns.Spec().k]
    c = c and T and c[T.n]
    return c ~= nil and next(c) ~= nil
end

-- the site's normF(): filters compared by their keys and values ("show" = no filter)
local function NormF(f)
    local keys = {}
    for k, v in pairs(f or {}) do if v ~= "show" then keys[#keys + 1] = k end end
    table.sort(keys)
    local out = {}
    for _, k in ipairs(keys) do out[#out + 1] = k .. "=" .. tostring(f[k]) end
    return table.concat(out, ";")
end

-- Which entry is on: "custom", -1 (Guide BIS), a saved filter's index, or nil (none matches:
-- the filters the site had when copied). `focus` is the dungeon highlighted in the window.
function ns.PresetOn(T, focus)
    local v = ns.View(T)
    if v.customOn then return "custom" end
    local cur = NormF(v.f)
    for i, p in ipairs(ns.Presets(T)) do
        if NormF(p.f) == cur and (p.h or nil) == (focus or nil) then return i end
    end
    if cur == "" and not focus then return -1 end
    return nil
end

-- Switch to an entry ("custom", -1 or a saved filter's index): the tier's filters become its
-- filters (the site's applyPreset()). Returns the dungeon to highlight (nil: none).
function ns.ApplyPreset(T, which)
    local key = ns.SheetKey(T)
    local s = ns.db.sheets[key]
    if not s then s = {} ns.db.sheets[key] = s end
    if which == "custom" then
        s.c = true
        return nil
    end
    s.c = nil
    local p = type(which) == "number" and which > 0 and s.ps and s.ps[which] or nil
    local f = {}
    for k, v in pairs((p and p.f) or {}) do f[k] = v end
    s.f = f
    return p and p.h or nil
end

-- An item's source filter (the site's cat()), seasonal flag and reputation, for the faction shown.
local function Horde() return ns.char and ns.char.faction == "Horde" end
local function CatOf(d)
    if not d then return "world" end
    local c = d.c
    if Horde() and d.ch ~= nil then c = d.ch end
    if type(c) == "number" then return D.cats[c] or "world" end
    return c or "world"
end
local function SeasonalOf(d)
    if not d then return false end
    if Horde() and d.sh ~= nil then return d.sh == 1 end
    return d.s == 1
end
local function RepOf(d)
    if not d then return nil end
    local r = (Horde() and d.rh) or d.r
    return r and D.reps[r]
end
ns.CatOf, ns.RepOf = CatOf, RepOf

-- Hidden by the filters `f`, as the site's hiddenWith(): a source hidden
-- (Crafted can hide only epics), seasonal items hidden, a reputation hidden,
-- and PvP rank items (honor gear) unless "PvP Rank Items" is on. Battleground
-- reputation rewards are in the lists either way, like on the site.
local function Hidden(id, f)
    local d = D.items[id]
    local v = f[CatOf(d)]
    if v == "hide" then return true end
    if v == "hideEpic" and ((d and d[2]) or 1) >= 4 then return true end
    if SeasonalOf(d) and f.seasonal == "hide" then return true end
    if d and d.p == 1 and f.pvp ~= "on" then return true end
    local rep = RepOf(d)
    if rep and f["rep:" .. rep] == "hide" then return true end
    if f["item:" .. id] == "hide" then return true end -- a single item hidden on the website
    return false
end
ns.Hidden = Hidden

-- Highlighted by the filters (the site's lit()).
function ns.Lit(id, f)
    local d = D.items[id]
    if f[CatOf(d)] == "hi" then return true end
    if SeasonalOf(d) and f.seasonal == "hi" then return true end
    local rep = RepOf(d)
    return rep ~= nil and f["rep:" .. rep] == "hi"
end


-- A slot's list as the tier shows it: { itemId, points, ... } (points -1 = none); with
-- PvP Rank Items on, the tier's plan with them (the site's tier()); with a Hit target set, the
-- lists picked again for it (ns.HitView).
function ns.RawList(T, slot)
    if not T then return {} end
    local v = ns.HitView(T)
    if v and v.lists[slot] then return v.lists[slot] end
    return ns.PickedList(T, slot)
end
-- the same before the Hit target
function ns.PickedList(T, slot)
    local pvp = ns.PvPOn(T) and T.pv
    local base = (pvp and T.p and T.p[slot]) or (T.d and T.d[slot]) or {}
    return ns.PickRank(T, slot, base, pvp and T.ppo or T.po)
end

-- ---------------------------------------------------------------- Ranked for (the site's picks)
-- The lists are the Best in slot for anywhere. A place, time of day or enemy picked in the window
-- (saved for all characters: db.picks = { place =, time =, enemy = }) adds what an item is worth
-- there (the spec's px: points from Forever Leveling BiS's rules) and moves it up; items only a
-- pick brings in (the tier's po / ppo) show only with it. The site's pickRank().
ns.PICKN = { forest = "Forest and Grassland", snowy = "Snowy", mountainous = "Mountainous", haunted = "Haunted", wasteland = "Wasteland",
             swamp = "Swamp", desert = "Desert", volcanic = "Volcanic", cavernous = "Cavernous or Underground", cities = "Strongholds and Cities",
             water = "Water", day = "Day", night = "Night", beast = "Beasts", dragonkin = "Dragonkin", demon = "Demons", elemental = "Elementals",
             giant = "Giants", undead = "Undead", humanoid = "Humanoids", orc = "Orcs (Humanoid)", mechanical = "Mechanicals" }
ns.PICK_KINDS = { "place", "time", "enemy" }
function ns.Picks() return (ns.db and ns.db.picks) or {} end
local function PickKeys()
    local p, out = ns.Picks(), {}
    for _, k in ipairs(ns.PICK_KINDS) do if p[k] then out[#out + 1] = p[k] end end
    return out
end
-- an item's bonus with the current picks (0: none), and the picks that give it
function ns.PickBonus(id)
    local px = (ns.Spec().px or {})[id]
    if not px then return 0, "" end
    local b, names = 0, {}
    for _, k in ipairs(PickKeys()) do
        if px[k] then b = b + px[k] names[#names + 1] = ns.PICKN[k] or k end
    end
    return math.floor(b * 10 + 0.5) / 10, table.concat(names, ", ")
end
local pickCache = setmetatable({}, { __mode = "k" })
function ns.PickRank(T, slot, base, poLists)
    local keys = PickKeys()
    if #keys == 0 then return base end
    local sig = slot .. "|" .. tostring(base) .. "|" .. table.concat(keys, "|")
    local c = pickCache[T]
    if not c then c = {} pickCache[T] = c end
    if c[sig] then return c[sig] end
    local up, rest = {}, {}
    local function Add(id, st, po)
        local b = ns.PickBonus(id)
        if b > 0 then up[#up + 1] = { id = id, st = math.floor((math.max(st, 0) + b) * 10 + 0.5) / 10 }
        elseif not po then rest[#rest + 1] = { id = id, st = st } end
    end
    for i = 1, #base, 2 do Add(base[i], base[i + 1], false) end
    local po = poLists and poLists[slot]
    if po then for i = 1, #po, 2 do Add(po[i], po[i + 1], true) end end
    local out = base
    if #up > 0 then
        ns.StableSort(up, function(a, b) return a.st > b.st end)
        -- each lifted item goes in front of the first item with fewer points (the rest keep their order)
        for _, u in ipairs(up) do
            local at = #rest + 1
            for i, e in ipairs(rest) do if e.st >= 0 and e.st < u.st then at = i break end end
            table.insert(rest, at, u)
        end
        out = {}
        for _, e in ipairs(rest) do out[#out + 1] = e.id out[#out + 1] = e.st end
    end
    c[sig] = out
    return out
end

-- Every slot's list as the tier shows it (slot -> raw list).
function ns.Lists(T)
    local out = {}
    for slot in pairs((T and T.d) or {}) do out[slot] = ns.RawList(T, slot) end
    if T and T.pv and T.p and ns.PvPOn(T) then
        for slot in pairs(T.p) do out[slot] = ns.RawList(T, slot) end
    end
    return out
end

-- Weapon setups' whole-set totals and the hit, as the tier shows them (before the Hit target: Base...).
local function BaseSetups(T)
    if ns.PvPOn(T) and T.pv then return T.psu end
    return T.su
end
local function BaseHit(T)
    if ns.PvPOn(T) and T.pv then return T.phit end
    return T.hit
end
function ns.Setups(T)
    if not T then return nil end
    local v = ns.HitView(T)
    if v then return v.su end
    return BaseSetups(T)
end
function ns.Hit(T)
    if not T then return nil end
    local v = ns.HitView(T)
    if v then return v.hit end
    return ns.OwnHit(T)
end

-- ---------------------------------------------------------------- Hit target (the site's rePick())
-- Off (no target) = Forever Leveling BiS's own set. With a target (db.hitT[spec], all characters)
-- the set is picked again: it reaches the target if the gear allows it (a shortfall costs far more
-- than any other stat gains) and hit above the target counts nothing. Items count with their points
-- minus their own hit value, plus the hit of the whole set (set bonuses with hit included); weapons
-- are one choice (a two-hander, or main hand + off hand); pieces of a set the original BiS wears 2+
-- of stay. Same steps in the same order as the site, so ties fall the same way.
function ns.HitTarget() return ns.db and ns.db.hitT and ns.db.hitT[ns.Spec().k] or nil end
function ns.SetHitTarget(v)
    ns.db.hitT = ns.db.hitT or {}
    ns.db.hitT[ns.Spec().k] = v
end

local WEAPON = { twohand = true, mainhand = true, offhand = true }
-- A weapon setup with stat weights of its own (Enhancement's one-hander + shield, Fury's two-hander) has points on its own
-- scale: what one is worth on the leading scale (su[].u, 1 for every other spec; the site's setupUnit(), user 2026-12-28)
local function SetupUnit(S, two)
    for _, s in ipairs(S or {}) do if (s.k == "twohand") == two then return s.u or 1 end end
    return 1
end
-- may(id): can it be picked (all when nil: what your filters hide can not, user 2026-12-29); xh: hit the set gets that no
-- item shows, measured on the set with nothing hidden. Without a target only the hit of the set as listed: { hs, xh }
local function RePick(T, target, may, xh)
    local H, hhT, sets = BaseHit(T), T.hh or {}, D.sets or {}
    local w, wo, floor = H.w, H.wo or 0, H.tl or 0
    local capG = math.max(0, H.c - floor)
    local need, P = math.max(0, (target or 0) - floor), 10 * w
    local function Val(h) return w * math.min(h, need) - P * math.max(0, need - h) end -- what the whole set's hit is worth now
    -- the lists as entries: n = points without the item's hit, h = its hit, ok = it has points
    local full, list = {}, {}
    for _, slot in ipairs(ns.SLOTS) do
        local raw, a, l = ns.PickedList(T, slot), {}, {}
        for i = 1, #raw, 2 do
            local id, st = raw[i], raw[i + 1]
            local e = { id = id, st = st, ok = st > 0, h = hhT[id] or 0, set = sets[id] }
            local s1 = math.min(e.h, capG)
            e.n = st - (s1 * w + math.max(0, e.h - s1) * wo)
            a[#a + 1] = e
            if e.ok and (not may or may(id)) then l[#l + 1] = e end
        end
        full[slot], list[slot] = a, l
    end
    -- the original picks; pieces of a set it wears 2+ of are kept
    local rest, pick, setN = {}, {}, {}
    for _, slot in ipairs(ns.SLOTS) do
        if not WEAPON[slot] and #list[slot] > 0 then
            rest[#rest + 1] = slot
            local p = {}
            for i = 1, math.min(ns.PER[slot] or 1, #list[slot]) do
                local e = list[slot][i]
                p[i] = e
                if e.set then setN[e.set] = (setN[e.set] or 0) + 1 end
            end
            pick[slot] = p
        end
    end
    local function Locked(e) return e.set and (setN[e.set] or 0) >= 2 end
    -- weapons: every two-hander, every main hand + off hand
    local two, mh, oh = list.twohand, list.mainhand, list.offhand
    local wopts, twos, pairsW = {}, {}, {}
    local uT, uP = SetupUnit(BaseSetups(T), true), SetupUnit(BaseSetups(T), false)
    for i = 1, math.min(40, #two) do
        local e = two[i]
        local o = { two = e, ids = { e.id }, n = uT * e.n, h = e.h }
        wopts[#wopts + 1] = o twos[#twos + 1] = o
    end
    local wp
    local best = nil
    local S0 = BaseSetups(T) or {}
    for _, s in ipairs(S0) do if not best or s.t > best.t then best = s end end
    local bestKey = best and best.k or (#two > 0 and "twohand" or "")
    local firstPair
    for i = 1, math.min(25, #mh) do
        local m = mh[i]
        if #oh > 0 then
            for j = 1, math.min(25, #oh) do
                local o = oh[j]
                if o.id ~= m.id then
                    local x = { m = m, o = o, ids = { m.id, o.id }, n = uP * (m.n + o.n), h = m.h + o.h }
                    wopts[#wopts + 1] = x pairsW[#pairsW + 1] = x
                    if i == 1 and not firstPair then firstPair = x end
                end
            end
        else
            local x = { m = m, ids = { m.id }, n = uP * m.n, h = m.h }
            wopts[#wopts + 1] = x pairsW[#pairsW + 1] = x
            if i == 1 then firstPair = x end
        end
    end
    if #wopts > 0 then
        if bestKey == "twohand" and #two > 0 then wp = twos[1]
        elseif #mh > 0 then wp = firstPair or { m = mh[1], ids = { mh[1].id }, n = uP * mh[1].n, h = mh[1].h }
        else wp = twos[1] end
    end
    -- hit from set bonuses: the highest step the worn pieces of each set reach
    local HS, sid, cnt = ns.Spec().hs or {}, {}, {}
    for i, st in ipairs(HS) do
        cnt[i] = 0
        for _, id in ipairs(st.items) do sid[id] = sid[id] or {} table.insert(sid[id], i) end
    end
    local function Bon(i, n)
        local b = 0
        for k, v in pairs(HS[i].at) do if n >= tonumber(k) and v > b then b = v end end
        return b
    end
    local function Apply(ids, d)
        for _, id in ipairs(ids) do for _, i in ipairs(sid[id] or {}) do cnt[i] = cnt[i] + d end end
    end
    local function DSet(out, inn)
        local aff
        for _, id in ipairs(out) do for _, i in ipairs(sid[id] or {}) do aff = aff or {} aff[i] = (aff[i] or 0) - 1 end end
        for _, id in ipairs(inn) do for _, i in ipairs(sid[id] or {}) do aff = aff or {} aff[i] = (aff[i] or 0) + 1 end end
        if not aff then return 0 end
        local d = 0
        for i, k in pairs(aff) do d = d + Bon(i, cnt[i] + k) - Bon(i, cnt[i]) end
        return d
    end
    local N, Hs = 0, 0
    for _, slot in ipairs(rest) do
        local n, h = 0, 0
        for _, e in ipairs(pick[slot]) do n = n + e.n h = h + e.h Apply({ e.id }, 1) end
        N, Hs = N + n, Hs + h
    end
    if wp then N, Hs = N + wp.n, Hs + wp.h Apply(wp.ids, 1) end
    local b0 = 0
    for i in ipairs(HS) do b0 = b0 + Bon(i, cnt[i]) end
    Hs = Hs + b0
    -- hit the original set gets that the items' own numbers do not show (spell penetration ...): kept
    if not xh then xh = math.max(0, (H.t or 0) - floor - Hs) end
    Hs = Hs + xh
    if not target then return { hs = floor + Hs, xh = xh } end
    -- one swap at a time, always the one that gains the most, until none gains
    for _ = 1, 60 do
        local b, gain, cur = nil, 1e-6, N + Val(Hs)
        for _, slot in ipairs(rest) do
            local p = pick[slot]
            for i, e in ipairs(p) do
                if not Locked(e) then
                    for _, c in ipairs(list[slot]) do
                        local worn = false
                        for _, x in ipairs(p) do if x.id == c.id then worn = true end end
                        if not worn then
                            local g = (N - e.n + c.n) + Val(Hs - e.h + c.h + DSet({ e.id }, { c.id })) - cur
                            if g > gain then gain = g b = { s = slot, i = i, c = c } end
                        end
                    end
                end
            end
        end
        if wp then
            for _, o in ipairs(wopts) do
                local g = (N - wp.n + o.n) + Val(Hs - wp.h + o.h + DSet(wp.ids, o.ids)) - cur
                if g > gain then gain = g b = { w = o } end
            end
        end
        if not b then break end
        if b.w then
            N, Hs = N + (b.w.n - wp.n), Hs + (b.w.h - wp.h + DSet(wp.ids, b.w.ids))
            Apply(wp.ids, -1) Apply(b.w.ids, 1)
            wp = b.w
        else
            local e = pick[b.s][b.i]
            N, Hs = N + (b.c.n - e.n), Hs + (b.c.h - e.h + DSet({ e.id }, { b.c.id }))
            Apply({ e.id }, -1) Apply({ b.c.id }, 1)
            pick[b.s][b.i] = b.c
        end
    end
    -- each list: its picks first, then the rest by what they would add to the new set in that place
    local lists = {}
    local function Order(slot, first, last)
        local ids, out, r = {}, {}, {}
        for _, e in ipairs(first) do ids[e.id] = true out[#out + 1] = e.id out[#out + 1] = e.st end
        for _, e in ipairs(full[slot]) do
            if not ids[e.id] then
                r[#r + 1] = { e = e, v = e.ok and (e.n - last.n + Val(Hs - last.h + e.h)) or -1e9 }
            end
        end
        ns.StableSort(r, function(a, c) return a.v > c.v end)
        for _, x in ipairs(r) do out[#out + 1] = x.e.id out[#out + 1] = x.e.st end
        lists[slot] = out
    end
    for _, slot in ipairs(rest) do Order(slot, pick[slot], pick[slot][#pick[slot]]) end
    -- weapons: only the setup that now wins is picked again; the setups' totals say which one that is
    local base, baseH = N - (wp and wp.n or 0), Hs - (wp and wp.h or 0)
    local function Tot(o) return base + o.n + Val(baseH + o.h) end
    local function Best(l) local x for _, o in ipairs(l) do if not x or Tot(o) > Tot(x) then x = o end end return x end
    local b2, bp = Best(twos), Best(pairsW)
    if wp and wp.two and b2 then Order("twohand", { b2.two }, b2.two) end
    if wp and not wp.two and bp then
        Order("mainhand", { bp.m }, bp.m)
        if bp.o then Order("offhand", { bp.o }, bp.o) end
    end
    local su = S0
    if #S0 > 1 then
        su = {}
        for _, s in ipairs(S0) do
            local o = s.k == "twohand" and b2 or (s.k ~= "twohand" and bp) or nil
            -- (a setup with nothing left to wear is no setup)
            if o then su[#su + 1] = { k = s.k, l = s.l, w = s.w, u = s.u, t = math.floor(10 * Tot(o) + 0.5) / 10 } end
        end
    end
    local hit = {}
    for k, v in pairs(H) do hit[k] = v end
    hit.t, hit.target = math.floor((floor + Hs) * 10 + 0.5) / 10, target
    return { lists = lists, su = su, hit = hit, xh = xh }
end

-- What the filters hide in this tier's lists: a may(id) for RePick(), or nil when nothing is hidden.
local function MayFor(T)
    local f = ns.View(T).f
    for _, slot in ipairs(ns.SLOTS) do
        local l = ns.PickedList(T, slot)
        for i = 1, #l, 2 do
            if ns.Hidden(l[i], f) then return function(id) return not ns.Hidden(id, f) end end
        end
    end
end
-- The filters (and picks) as one string, to know when a set has to be picked again. (The same table gives its keys in the
-- same order; another order only means picking once more.)
local function ViewSig(T, target)
    local p, pvp, out = ns.Picks(), ns.PvPOn(T) and T.pv, {}
    for k, v in pairs(ns.View(T).f) do out[#out + 1] = tostring(k) .. "=" .. tostring(v) end
    return table.concat({ tostring(target), pvp and 1 or 0, p.place or "", p.time or "", p.enemy or "", ns.char.faction or "", table.concat(out, ",") }, "|")
end
-- No target: the lists stay as they are, but the hit shown is that of the items the filters leave.
local ownCache = setmetatable({}, { __mode = "k" })
function ns.OwnHit(T)
    local h = BaseHit(T)
    if not h or not h.w or h.w <= 0 or T.none then return h end
    local sig, c = ViewSig(T), ownCache[T]
    if c and c.sig == sig then return c.hit end
    local may, hit = MayFor(T), h
    if may then
        local a = RePick(T, nil)
        local b = RePick(T, nil, may, a.xh)
        if b.hs ~= a.hs then
            hit = {}
            for k, v in pairs(h) do hit[k] = v end
            hit.t = math.floor(((h.t or 0) - a.hs + b.hs) * 10 + 0.5) / 10
        end
    end
    ownCache[T] = { sig = sig, hit = hit }
    return hit
end

-- The tier picked again for the Hit target ({ lists, su, hit }), or nil: no target, or no hit here.
local hitCache = setmetatable({}, { __mode = "k" })
function ns.HitView(T)
    local target = ns.HitTarget()
    if not T or not target or T.none then return nil end
    local h = BaseHit(T)
    if not h or not h.w or h.w <= 0 then return nil end
    local sig, c = ViewSig(T, target), hitCache[T]
    if c and c.sig == sig then return c.v end
    local v, may = RePick(T, target), MayFor(T)
    if may then
        local a = v
        v = RePick(T, target, may, a.xh)
        -- a hidden item that would be picked goes first in its list, so the row still says "BiS hidden"
        for _, slot in ipairs(ns.SLOTS) do
            local l = v.lists[slot] or ns.PickedList(T, slot)
            local old, front, ids = a.lists[slot] or ns.PickedList(T, slot), {}, {}
            for i = 1, math.min(#old, 2 * (ns.PER[slot] or 1)), 2 do
                if not may(old[i]) then ids[old[i]] = true front[#front + 1] = old[i] front[#front + 1] = old[i + 1] end
            end
            if #front > 0 then
                for i = 1, #l, 2 do if not ids[l[i]] then front[#front + 1] = l[i] front[#front + 1] = l[i + 1] end end
                v.lists[slot] = front
            end
        end
    end
    hitCache[T] = { sig = sig, v = v }
    return v
end

-- (The Icy Veins / Method picks, "Guides disagree" and Replace BiS are gone: user 2026-12-18,
-- only Forever Leveling BiS counts, as on the website.)

-- One slot as the site shows it (its slotModel()): the list is in Forever
-- Leveling BiS's order (with PvP Rank Items on, the tier's plan with them);
-- with the Custom list on, your own list from the site (false = an empty
-- spot). BiS = the first items still shown, 2nd best = the next ones,
-- alternatives the rest. worse: items ranked below what you own (no
-- upgrade); better: how many shown items are ranked above your owned ones.

-- The weapon setup that loses (Forever Leveling BiS's whole-set totals, e.g. the two-hander for
-- Balance Druids): the lists show it as usual, but in the Dungeons / Raids overview its BiS and
-- 2nd best are only alternatives (the site's offSetup(), user 2026-12-12). Not for a Custom list,
-- and only when the tier has 2+ setups. Returns the best setup, or nil.
function ns.OffSetup(T, slot)
    if slot ~= "twohand" and slot ~= "mainhand" and slot ~= "offhand" then return nil end
    if ns.View(T).customOn then return nil end
    local S = ns.Setups(T)
    if not S or #S < 2 then return nil end
    local best = S[1]
    for _, s in ipairs(S) do if s.t > best.t then best = s end end
    if (slot == "twohand") == (best.k ~= "twohand") then return best end
    return nil
end

local function StableSortLocal(t, before)
    for i = 2, #t do
        local v, j = t[i], i - 1
        while j >= 1 and before(v, t[j]) do t[j + 1] = t[j] j = j - 1 end
        t[j + 1] = v
    end
    return t
end

-- The items this character has that another tier lists for this slot but this one does not
-- (the site's ownedElsewhere()), best first: { { id, st, from = tier name }, ... }.
-- PvP Rank Items as the shown tier has them; points from that other tier.
function ns.OwnedElsewhere(T, slot, all)
    local owned = ns.char.owned
    if not T or not next(owned) then return {} end
    local here, best, order = {}, {}, {}
    for _, e in ipairs(all) do if e.id then here[e.id] = true end end
    local pvp = ns.PvPOn(T)
    for _, t in ipairs(ns.Tiers()) do
        if t.n ~= T.n and not t.none then
            local l = (pvp and t.pv and t.p and t.p[slot]) or (t.d and t.d[slot]) or {}
            for i = 1, #l, 2 do
                local id, st = l[i], l[i + 1]
                if owned[id] and not here[id] and st and st >= 0 then
                    local b = best[id]
                    if not b then
                        b = { id = id, st = st, from = t.n }
                        best[id] = b order[#order + 1] = b
                    elseif st > b.st then
                        b.st, b.from = st, t.n
                    end
                end
            end
        end
    end
    return StableSortLocal(order, function(a, b) return a.st > b.st end)
end

function ns.SlotModel(T, slot)
    local view = ns.View(T)
    local f = view.f
    local raw = ns.RawList(T, slot)
    local all = {}
    for i = 1, #raw, 2 do
        all[#all + 1] = { id = raw[i], st = raw[i + 1] >= 0 and raw[i + 1] or nil }
    end
    if view.customOn then
        local c = ns.CustomList(T, slot)
        if c then
            local byId = {}
            for _, e in ipairs(all) do byId[e.id] = e end
            local list = {}
            for i = 1, #c do
                local id = c[i]
                if id then
                    local e = byId[id]
                    list[#list + 1] = { id = id, st = e and e.st, custom = not e }
                else
                    list[#list + 1] = { plus = true }
                end
            end
            all = list
        end
    end
    for i, e in ipairs(all) do e.rank = i end
    local n = ns.PER[slot] or 1
    local m = { all = all, bis = {}, obt = {}, alts = {}, worse = {}, lit = {}, n = n, f = f, custom = view.customOn }
    local k = 0
    for _, e in ipairs(all) do
        if e.plus or not Hidden(e.id, f) then
            k = k + 1
            if k <= n then m.bis[#m.bis + 1] = e
            elseif k <= 2 * n then m.obt[#m.obt + 1] = e
            else m.alts[#m.alts + 1] = e end
            if e.id and ns.Lit(e.id, f) then m.lit[e.id] = true end
        end
    end
    local owned, ownedE = ns.char.owned, {}
    for _, e in ipairs(all) do if e.id and owned[e.id] then ownedE[#ownedE + 1] = e end end
    m.ownCount = #ownedE
    if #ownedE >= n then
        local cut = ownedE[n].rank
        for _, e in ipairs(all) do
            if e.id and e.rank > cut and not owned[e.id] then m.worse[e.id] = true end
        end
    end
    if #ownedE > 0 then
        local cut = ownedE[math.min(n, #ownedE)].rank
        local better = 0
        for _, e in ipairs(all) do
            if e.id and e.rank < cut and not owned[e.id] and not Hidden(e.id, f) then better = better + 1 end
        end
        m.better = better
    end
    -- items you have from another tier's list (user 2026-12-16: Phase I gear while looking at
    -- Pre-Raid): by their Forever Leveling BiS points they can beat this list. What they beat fades
    -- as no upgrade (greyed out, not collected; user 2026-12-16); m.cover[id] = the item you have
    -- that beats a BiS, for its tooltip.
    local ext = ns.OwnedElsewhere(T, slot, all)
    m.ext, m.cover = ext, {}
    if #ext > 0 then
        local function Sc(e) return e and e.id and not e.plus and e.st or nil end
        -- the BiS spots you have no item for, strongest first: each takes the best item you have elsewhere that beats it
        local open = {}
        for _, e in ipairs(m.bis) do if Sc(e) and not owned[e.id] then open[#open + 1] = e end end
        StableSortLocal(open, function(a, b) return a.st > b.st end)
        local j = 1
        for _, e in ipairs(open) do
            if ext[j] and ext[j].st >= e.st then m.cover[e.id] = ext[j] m.worse[e.id] = true j = j + 1 end
        end
        -- with as many items as the slot holds, everything scoring no more than your worst of them is no upgrade
        local ownSc = {}
        for _, e in ipairs(ownedE) do if Sc(e) then ownSc[#ownSc + 1] = e.st end end
        for _, x in ipairs(ext) do ownSc[#ownSc + 1] = x.st end
        table.sort(ownSc, function(a, b) return a > b end)
        local cutS = ownSc[math.min(n, #ownSc)]
        local better = 0
        for _, e in ipairs(all) do
            local s = Sc(e)
            if s and not owned[e.id] and not m.cover[e.id] then
                if #ownSc >= n and s <= cutS then m.worse[e.id] = true end
                if s > cutS and not Hidden(e.id, f) then better = better + 1 end
            end
        end
        m.better = better
    end
    m.ownCount = #ownedE + #ext
    -- rows: BiS and 2nd best side by side (two for rings and trinkets)
    m.rows = {}
    for i = 1, math.max(#m.bis, #m.obt, 1) do m.rows[i] = { bis = m.bis[i], obt = m.obt[i] } end
    -- what would be BiS without the filters ("BiS hidden")
    m.trueTop = {}
    local c = 0
    for _, e in ipairs(all) do
        if e.id then
            c = c + 1
            if c > n then break end
            if Hidden(e.id, f) then m.trueTop[#m.trueTop + 1] = e end
        end
    end
    return m
end

-- The weapon setup flag of the Two-Hand row and the Main Hand + Off Hand row (the site's
-- setupFlag()): which setup gives the higher whole-set total. nil, or { text, best, tip }.
function ns.SetupFlag(T, which)
    local S = ns.Setups(T)
    if ns.View(T).customOn or not S or #S < 2 then return nil end
    local me
    for _, s in ipairs(S) do
        if (which == "twohand") == (s.k == "twohand") then me = me or s end
    end
    if not me then return nil end
    local best = S[1]
    for _, s in ipairs(S) do if s.t > best.t then best = s end end
    local parts = {}
    for _, s in ipairs(S) do parts[#parts + 1] = s.l .. " " .. tostring(s.t) end
    local tip = "Forever Leveling BiS points of the best whole set with each weapon setup: " .. table.concat(parts, " \194\183 ")
        .. ". These weapons alone: " .. tostring(me.w) .. " points."
    for _, s in ipairs(S) do
        if s.u then tip = tip .. " The two totals are put on one scale here (what a point of each setup is worth in Forever Leveling BiS's simulations); the items keep their own points." break end
    end
    if me == best then return { text = "best " .. tostring(me.t), best = true, tip = tip } end
    return { text = tostring(me.t) .. " (" .. string.format("%.1f", me.t - best.t) .. ")", best = false, tip = tip }
end

-- A filter set at a glance (the site's filtBadges(), user 2026-12-13: no list of what is hidden,
-- just counts): "3 sources hidden", "2 items hidden", "1 highlighted", "PvP", the highlighted
-- dungeon. Returns { text, ... } (empty when nothing is set: the site says "Full list").
function ns.FilterBadges(f, focus)
    local src, items, hi = 0, 0, 0
    for k, v in pairs(f or {}) do
        local isItem = tostring(k):match("^item:") ~= nil
        if isItem and v == "hide" then items = items + 1
        elseif not isItem and (v == "hide" or v == "hideEpic") then src = src + 1 end
        if v == "hi" then hi = hi + 1 end
    end
    local b = {}
    if src > 0 then b[#b + 1] = src .. " source" .. (src > 1 and "s" or "") .. " hidden" end
    if items > 0 then b[#b + 1] = items .. " item" .. (items > 1 and "s" or "") .. " hidden" end
    if hi > 0 then b[#b + 1] = hi .. " highlighted" end
    if f and f.pvp == "on" then b[#b + 1] = "PvP" end
    if focus then
        local t = focus:match("^type:(.+)$")
        local short
        for _, i in ipairs(D.inst or {}) do if i[1] == focus and i[2] ~= "" then short = i[2] end end
        b[#b + 1] = t and (ns.TYPE[t] or t) or short or focus
    end
    return b
end

-- What the website's settings do to this tier, in a few words ("" if nothing).
function ns.ViewSummary(T)
    local s = ns.Sheet(T)
    if not s then return "" end
    local parts = {}
    if s.c then parts[#parts + 1] = "Custom list" end
    for _, x in ipairs(ns.FilterBadges(s.f)) do parts[#parts + 1] = x end
    return table.concat(parts, ", ")
end
-- The site's slots, in its order.
ns.SLOTS = { "head", "neck", "shoulders", "back", "chest", "wrist", "twohand", "mainhand", "offhand", "hands", "waist",
             "legs", "feet", "ring", "trinket", "relic" }

-- BiS progress (the site's bisProgress()): points of the BiS items collected / points of the
-- whole BiS row, as the filters (and Custom list / guide picks) show it. Weapons: the
-- two-hander or main + off hand, whichever adds up to more. { tot, got, n, own }
function ns.Progress(T, models)
    local function Part(slot)
        local p = { tot = 0, got = 0, n = 0, own = 0 }
        local m = (models and models[slot]) or ns.SlotModel(T, slot)
        for _, e in ipairs(m.bis) do
            if e.id then
                local pts = e.st or 0
                p.tot, p.n = p.tot + pts, p.n + 1
                if ns.char.owned[e.id] then p.got, p.own = p.got + pts, p.own + 1 end
            end
        end
        return p
    end
    local function Add(a, b) return { tot = a.tot + b.tot, got = a.got + b.got, n = a.n + b.n, own = a.own + b.own } end
    local function By(a, u) return { tot = a.tot * u, got = a.got * u, n = a.n, own = a.own } end -- (setups on one scale)
    local S = ns.Setups(T)
    local two, pair = By(Part("twohand"), SetupUnit(S, true)), By(Add(Part("mainhand"), Part("offhand")), SetupUnit(S, false))
    local s = (two.tot >= pair.tot) and two or pair
    for _, slot in ipairs(ns.SLOTS) do
        if slot ~= "twohand" and slot ~= "mainhand" and slot ~= "offhand" then s = Add(s, Part(slot)) end
    end
    return s
end

-- A stable sort (the site's sorts keep the order of equal items).
local function StableSort(t, before)
    for i = 2, #t do
        local v, j = t[i], i - 1
        while j >= 1 and before(v, t[j]) do t[j + 1] = t[j] j = j - 1 end
        t[j + 1] = v
    end
    return t
end
ns.StableSort = StableSort

-- What is worth farming (the site's collect()): BiS, 2nd best and the 2 best alternatives
-- of every slot, without items ranked below what you own. { { id, slot, role, w }, ... }
local FARM_ALTS = 2
local function Collect(V)
    local out = {}
    for _, slot in ipairs(ns.SLOTS) do
        local m = V.m[slot]
        if ns.OffSetup(V.T, slot) then
            -- the weapon setup that loses: its BiS and 2nd best are only alternatives here, nothing more
            local k = 0
            for _, r in ipairs(m.rows) do
                for _, e in ipairs({ r.bis, r.obt }) do
                    if e and e.id and k < FARM_ALTS then k = k + 1 out[#out + 1] = { id = e.id, slot = slot, role = "Alt " .. k, w = 1 } end
                end
            end
        else
        for _, r in ipairs(m.rows) do
            if r.bis and r.bis.id then out[#out + 1] = { id = r.bis.id, slot = slot, role = "BiS", w = 3 } end
            if r.obt and r.obt.id then out[#out + 1] = { id = r.obt.id, slot = slot, role = "2nd best", w = 2 } end
        end
        local k = 0
        for _, a in ipairs(m.alts) do
            if a.id and k < FARM_ALTS then
                k = k + 1
                out[#out + 1] = { id = a.id, slot = slot, role = "Alt " .. k, w = 1 }
            end
        end
        end
    end
    local keep = {}
    for _, x in ipairs(out) do if not V.worse[x.id] then keep[#keep + 1] = x end end
    return keep
end

-- Everything the window draws for a tier, worked out once per redraw: the slot models,
-- items ranked below what you own (worse), the farm list and the BiS progress.
function ns.BuildView(T)
    local V = { T = T, m = {}, worse = {}, farm = {}, cover = {} }
    for _, slot in ipairs(ns.SLOTS) do
        local m = ns.SlotModel(T, slot)
        V.m[slot] = m
        for id in pairs(m.worse) do V.worse[id] = true end
        for id, x in pairs(m.cover) do V.cover[id] = x end
    end
    ns.cover = V.cover
    V.collect = Collect(V)
    for _, x in ipairs(V.collect) do V.farm[x.id] = true end
    V.prog = ns.Progress(T, V.m)
    return V
end

-- A T0.5 quest that also wants another set piece does not make that piece's dungeon a place
-- to farm this item (the site's farmSkip()).
local function FarmSkip(a) return a.k == "component" and a.g end

-- Is this item in the highlighted dungeon (or source type, "type:craft")? Only upgrades:
-- never an item you own or one ranked below what you own (the site's hits()).
function ns.Hits(V, id, focus)
    if not focus or not id or ns.char.owned[id] or V.worse[id] or not V.farm[id] then return false end
    local s = ns.Src(id)
    if not s then return false end
    if focus:sub(1, 5) == "type:" then return not s.i and s.t == focus:sub(6) end
    if s.i == focus then return true end
    for _, a in ipairs(s.al or {}) do
        if a.i == focus and not FarmSkip(a) then return true end
    end
    return false
end

-- The "Highlight a dungeon" list: dungeons (and raids) with items still to get, most first.
-- { { name, n, type }, ... }
function ns.DungeonCounts(V)
    local cnt = {}
    for _, x in ipairs(V.collect) do
        local s = not ns.char.owned[x.id] and ns.Src(x.id)
        if s then
            local set = {}
            if s.i then set[s.i] = true end
            for _, a in ipairs(s.al or {}) do if a.i and not FarmSkip(a) then set[a.i] = true end end
            for i in pairs(set) do cnt[i] = (cnt[i] or 0) + 1 end
        end
    end
    local out = {}
    for _, kind in ipairs({ "dungeon", "raid" }) do
        local list = {}
        for i, x in ipairs(D.inst or {}) do
            if x[3] == kind and cnt[x[1]] then list[#list + 1] = { name = x[1], n = cnt[x[1]], type = kind, order = i } end
        end
        table.sort(list, function(a, b) if a.n ~= b.n then return a.n > b.n end return a.order < b.order end)
        for _, e in ipairs(list) do out[#out + 1] = e end
    end
    return out
end

-- The "Dungeons" panel without a highlight (the site's farmHTML() overview): each dungeon
-- and each other source with what it gives, most worth first; places with only
-- alternatives apart. { main, mainAlt, other, otherAlt } of rows { key, name, nb, no, na, icons, type }
function ns.FarmOverview(V)
    local owned = ns.char.owned
    local by, byOrder, byType, typeOrder = {}, {}, {}, {}
    local function Put(map, order, k, x)
        local g = map[k]
        if not g then g = { key = k, list = {}, seen = {} } map[k] = g order[#order + 1] = g end
        local key = x.id .. "|" .. x.slot
        if not g.seen[key] then g.seen[key] = true g.list[#g.list + 1] = x end
    end
    for _, x in ipairs(V.collect) do
        local s = ns.Src(x.id)
        if s then
            if s.i then Put(by, byOrder, s.i, x) else Put(byType, typeOrder, "type:" .. (s.t or "other"), x) end
            for _, a in ipairs(s.al or {}) do if a.i and not FarmSkip(a) then Put(by, byOrder, a.i, x) end end
        end
    end
    -- the overview is what is still to farm: collected items leave it, and a place with nothing left leaves it too
    local function Need(xs) local out = {} for _, x in ipairs(xs) do if not owned[x.id] then out[#out + 1] = x end end return out end
    local function Score(xs) local n = 0 for _, x in ipairs(xs) do n = n + x.w end return n end
    local function IsMain(xs) for _, x in ipairs(xs) do if x.role == "BiS" or x.role == "2nd best" then return true end end return false end
    local function Rows(order, want)
        local rows = {}
        for _, g in ipairs(order) do
            local left = Need(g.list)
            if #left > 0 and IsMain(left) == want then
                local nb, no, na = 0, 0, 0
                for _, x in ipairs(left) do
                    if x.role == "BiS" then nb = nb + 1 elseif x.role == "2nd best" then no = no + 1 else na = na + 1 end
                end
                local icons = {}
                for i, x in ipairs(left) do icons[i] = x end
                StableSort(icons, function(a, b) return a.w > b.w end)
                local isType = g.key:sub(1, 5) == "type:"
                rows[#rows + 1] = { key = g.key, name = isType and (ns.TYPE[g.key:sub(6)] or g.key:sub(6)) or g.key,
                                    type = isType and g.key:sub(6) or nil, nb = nb, no = no, na = na, icons = icons,
                                    score = Score(left) }
            end
        end
        return StableSort(rows, function(a, b) return a.score > b.score end)
    end
    return { main = Rows(byOrder, true), mainAlt = Rows(byOrder, false),
             other = Rows(typeOrder, true), otherAlt = Rows(typeOrder, false) }
end

-- The "Dungeons" panel with a dungeon (or source) highlighted (the site's farmHTML() with
-- a focus): its bosses with their items. { title, need = { bis, obt, alt }, groups = { { name, rows } } }
-- rows: { x, chance, note }
function ns.FarmFocus(V, focus)
    local isType = focus:sub(1, 5) == "type:"
    local groups, order = {}, {}
    local function Add(k, row)
        local g = groups[k]
        if not g then g = { name = k, rows = {} } groups[k] = g order[#order + 1] = g end
        g.rows[#g.rows + 1] = row
    end
    for _, x in ipairs(V.collect) do
        local s = ns.Src(x.id)
        if s then
            if isType then
                if ns.Hits(V, x.id, focus) then Add(Label(s) or ns.TYPE[s.t] or "", { x = x, chance = s.x }) end
            else
                if s.i == focus then
                    local note = ""
                    if s.t == "quest" then note = "Quest: " .. (Label(s) or "")
                    elseif s.t == "upgrade" then note = "Drops " .. (s.v or "") .. " (T0.5 upgrade)" end
                    Add(s.b or (s.t == "quest" and "Quests" or "Other"), { x = x, chance = s.x, note = note })
                end
                for _, a in ipairs(s.al or {}) do
                    if a.i == focus and not FarmSkip(a) then
                        local note
                        if a.k == "component" then
                            note = "Drops " .. (a.v or "") .. (s.t == "upgrade" and " (also needed for the T0.5 quest)" or " (needed for the quest)")
                        elseif a.k == "quest" then note = a.b or ""
                        else note = "Also drops here" end
                        Add(a.k == "quest" and "Quests" or (a.b or "Other"), { x = x, chance = a.x, note = note })
                    end
                end
            end
        end
    end
    for _, g in ipairs(order) do StableSort(g.rows, function(a, b) return a.x.w > b.x.w end) end
    local need = { bis = 0, obt = 0, alt = 0 }
    for _, x in ipairs(V.collect) do
        if ns.Hits(V, x.id, focus) and not ns.char.owned[x.id] then
            if x.role == "BiS" then need.bis = need.bis + 1
            elseif x.role == "2nd best" then need.obt = need.obt + 1
            else need.alt = need.alt + 1 end
        end
    end
    return { title = isType and (ns.TYPE[focus:sub(6)] or focus) or focus, need = need, groups = order }
end

-- The source chips (the site's renderFilters()), with their state from the website's
-- filters: { { key, name, n, state = "hi" | "hide" | "hideEpic" | nil, kind = "cat" | "pvp" | "rep", standings } }
local CATS = { { "dungeon", "Dungeon / raid" }, { "upgrade", "T0.5 upgrade" }, { "tier1", "Tier 1" }, { "quest", "Quest" }, { "vendor", "Vendor" },
               { "craft", "Crafted" }, { "rep", "Reputation" }, { "world", "World drop" }, { "seasonal", "Seasonal" } }
function ns.Chips(T)
    local f = ns.View(T).f
    local cnt, reps, repList = {}, {}, {}
    for _, l in pairs(ns.Lists(T)) do
        for i = 1, #l, 2 do
            local d = D.items[l[i]]
            local c = CatOf(d)
            cnt[c] = (cnt[c] or 0) + 1
            if SeasonalOf(d) then cnt.seasonal = (cnt.seasonal or 0) + 1 end
            local r = RepOf(d)
            if r then
                if not reps[r] then reps[r] = {} repList[#repList + 1] = r end
                local _, standing = ns.RepNeed(l[i])
                if standing and standing ~= "" then reps[r][standing] = true end
            end
        end
    end
    local out = {}
    for _, c in ipairs(CATS) do
        if cnt[c[1]] then out[#out + 1] = { key = c[1], name = c[2], n = cnt[c[1]], state = f[c[1]], kind = "cat" } end
    end
    -- the PvP Rank Items switch, where the tier has PvP rank items
    local hasPvP = T and T.pv
    if not hasPvP then
        for _, l in pairs((T and T.d) or {}) do
            for i = 1, #l, 2 do local d = D.items[l[i]] if d and d.p == 1 then hasPvP = true end end
        end
    end
    if hasPvP then out[#out + 1] = { key = "pvp", name = "PvP Rank Items", state = f.pvp == "on" and "on" or nil, kind = "pvp" } end
    table.sort(repList)
    for _, r in ipairs(repList) do
        local st = {}
        for s in pairs(reps[r]) do st[#st + 1] = s end
        table.sort(st)
        out[#out + 1] = { key = "rep:" .. r, name = (r:gsub("^The ", "")), rep = r, state = f["rep:" .. r], kind = "rep",
                          standings = table.concat(st, " / ") }
    end
    -- single items hidden on the website: one "Hidden (n)" menu (the site's dropdown), a click brings one back
    local hid = {}
    for k, v in pairs(f) do
        local iid = tonumber(tostring(k):match("^item:(%d+)$") or "")
        if iid and v == "hide" then hid[#hid + 1] = { key = k, name = ns.Item(iid).name, id = iid } end
    end
    table.sort(hid, function(a, b) return a.name < b.name end)
    if #hid > 0 then out[#out + 1] = { key = "hidden", kind = "hid", name = "Hidden (" .. #hid .. ")", items = hid } end
    return out
end

-- Brings back a single item hidden on the website (key "item:<id>", or "*" for all of them).
function ns.Unhide(T, key)
    local s = ns.Sheet(T)
    if not (s and s.f) then return end
    for k in pairs(s.f) do
        if (key == "*" and tostring(k):match("^item:%d+$")) or k == key then s.f[k] = nil end
    end
end

-- Star marks in the class / spec menus (the site's profileMarks()): specs whose lists the
-- website changed (filters, guide picks, Custom list), and specs where an item this
-- character has is on screen (BiS, 2nd best or the 4 alternatives shown).
function ns.Marks()
    local specs, classes = {}, {}
    local mark = { hi = true, hide = true, hideEpic = true, on = true }
    for key, s in pairs(ns.db.sheets or {}) do
        local spk = tostring(key):match("^(.-)|")
        local changed = s.c
        for _, v in pairs(s.f or {}) do if mark[v] then changed = true end end
        if spk and changed then specs[spk] = true end
    end
    for spk, tiers in pairs(ns.db.custom or {}) do
        for _, slots in pairs(tiers) do
            for _, l in pairs(slots) do
                for _, id in ipairs(l) do if id then specs[spk] = true end end
            end
        end
    end
    for spk in pairs(specs) do local sp = ns.specByKey[spk] if sp then classes[sp.c] = true end end
    local cls, owned = ns.playerClass, ns.char.owned
    if cls and next(owned) then
        classes[cls] = true
        local fac = ns.playerFaction or "Alliance"
        for _, sp in ipairs(ns.specsOf[cls] or {}) do
            if not specs[sp.k] then
                for _, t in ipairs(sp.f[fac] or {}) do
                    if not t.none then
                        local f = (ns.db.sheets[sp.k .. "|" .. t.n] or {}).f or {}
                        local pvp = f.pvp == "on" and t.pv and t.p
                        local slots = {}
                        for slot in pairs(t.d or {}) do slots[slot] = true end
                        if pvp then for slot in pairs(t.p) do slots[slot] = true end end
                        for slot in pairs(slots) do
                            local list = (pvp and t.p[slot]) or (t.d and t.d[slot]) or {}
                            local k, max = 0, 2 * (ns.PER[slot] or 1) + ns.MAX_ALTS
                            for i = 1, #list, 2 do
                                if not Hidden(list[i], f) then
                                    k = k + 1
                                    if k > max then break end
                                    if owned[list[i]] then specs[sp.k] = true end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    return { specs = specs, classes = classes }
end

-- How old the lists are: "2026-12-04 (3 days old)".
function ns.DataAge()
    local y, mo, d = (D.date or ""):match("^(%d+)-(%d+)-(%d+)")
    if not y then return D.date or "?" end
    local text = y .. "-" .. mo .. "-" .. d
    if time then
        local ok, t = pcall(time, { year = tonumber(y), month = tonumber(mo), day = tonumber(d), hour = 12 })
        if ok and t then
            local days = math.floor((time() - t) / 86400 + 0.5)
            if days <= 0 then text = text .. " (today)"
            elseif days == 1 then text = text .. " (1 day old)"
            else text = text .. " (" .. days .. " days old)" end
        end
    end
    return text
end

-- ---------------------------------------------------------------- collected items
-- Collected = this character owns it now: worn, in the bags, or in the bank
-- (as it was at the last visit: the bank can only be read while it is open).
-- Only items of this class's lists count. Per character:
--   char.owned = { [itemId] = true } owned now
--   char.bank  = { [itemId] = true } in the bank at the last visit (nil: never seen)
--   char.seen  = { [itemId] = true } ever owned: "Copy for website" reports the
--                ones owned before but gone now, so the site unmarks them too.
-- Collected items are not marked or unmarked by hand here, and never come from
-- the site: the game decides.
function ns.IsOwned(id) return ns.char and ns.char.owned[id] == true end
-- The wish list from the website (db.wish[specKey] = { itemIds }, by Paste from website): the items
-- to go for, made on the site (the star on an item).
function ns.Wish(spk) return ((ns.db and ns.db.wish) or {})[spk or ns.Spec().k] or {} end
function ns.IsWished(id)
    for _, w in ipairs(ns.Wish()) do if w == id then return true end end
    return false
end
-- The wish list by where it drops (the site's wishPanelHTML()): groups { name, left, rows = { { id, slot, tier, st, sub, x } } },
-- the place with the most still to get first; slot and points from this spec's lists (the tier shown first).
function ns.WishGroups(T)
    local ids = ns.Wish()
    if #ids == 0 then return {}, 0, 0 end
    local where = {}
    for _, t in ipairs(ns.Tiers()) do
        for slot, l in pairs(t.d or {}) do
            for i = 1, #l, 2 do
                local w = where[l[i]]
                if not w or (t == T and w.tier ~= T.n) then where[l[i]] = { slot = slot, tier = t.n, st = l[i + 1] >= 0 and l[i + 1] or nil } end
            end
        end
    end
    local groups, byName, togo = {}, {}, 0
    for _, id in ipairs(ids) do
        local s = ns.Src(id) or {}
        local g = s.i or ns.TYPE[s.t or ""] or "Unknown source"
        local grp = byName[g]
        if not grp then grp = { name = g, rows = {}, left = 0 } byName[g] = grp groups[#groups + 1] = grp end
        local w = where[id] or {}
        local owned = ns.IsOwned(id)
        if not owned then grp.left = grp.left + 1 togo = togo + 1 end
        grp.rows[#grp.rows + 1] = { id = id, slot = w.slot, tier = w.tier ~= (T and T.n) and w.tier or nil, st = w.st,
                                    boss = s.i and s.b or nil, x = s.x, owned = owned }
    end
    ns.StableSort(groups, function(a, b) if a.left ~= b.left then return a.left > b.left end return #a.rows > #b.rows end)
    return groups, togo, #ids - togo
end
-- A BiS that something better this character has from another tier's list replaces (ns.cover,
-- set by the shown view; see ns.OwnedElsewhere): it fades as no upgrade, and its tooltip says why.
ns.cover = {}
function ns.CoveredBy(id) return id and ns.cover[id] end

function ns.Changed()
    if ns.UI and ns.UI.Refresh then ns.UI.Refresh() end
end

local GetNumSlots = (C_Container and C_Container.GetContainerNumSlots) or GetContainerNumSlots
local GetItemID = (C_Container and C_Container.GetContainerItemID) or GetContainerItemID
local GetLink = (C_Container and C_Container.GetContainerItemLink) or GetContainerItemLink

local function LinkID(link) return link and tonumber(link:match("item:(%d+)")) end
local function SlotID(bag, slot)
    local id = GetItemID and GetItemID(bag, slot)
    if not id and GetLink then id = LinkID(GetLink(bag, slot)) end
    return id
end
local function WornID(slot)
    local id = GetInventoryItemID and GetInventoryItemID("player", slot)
    if not id then id = LinkID(GetInventoryItemLink("player", slot)) end
    return id
end

local function CarriedBags()
    local bags = {}
    for bag = 0, NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4 do bags[#bags + 1] = bag end
    return bags
end

-- The bank and its bags (or bank tabs); only readable while the bank is open.
local BANK = (Enum and Enum.BagIndex and Enum.BagIndex.Bank) or BANK_CONTAINER or -1
local function BankBags()
    local B, bags, seen = (Enum and Enum.BagIndex) or {}, {}, {}
    local function Add(bag)
        if bag and not seen[bag] then seen[bag] = true bags[#bags + 1] = bag end
    end
    Add(BANK)
    for name, bag in pairs(B) do
        if type(name) == "string" and name:match("^CharacterBankTab_%d+$") then Add(bag) end
    end
    if NUM_BANKBAGSLOTS then
        local first = (NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4) + 1
        for bag = first, first + NUM_BANKBAGSLOTS - 1 do Add(bag) end
    end
    return bags
end

local bankOpen = false
local loggedIn = false

local function Say(verb, list)
    if #list == 0 then return end
    if #list > 3 then
        print("|cff33ff99" .. ns.TITLE .. "|r: " .. #list .. " BiS list items " .. verb .. ".")
        return
    end
    for _, id in ipairs(list) do
        local it = ns.Item(id)
        print("|cff33ff99" .. ns.TITLE .. "|r: " .. verb .. ": " .. (it.link or it.name))
    end
end

-- Reads what this character owns now (worn, bags, and the bank while it is
-- open, else as it was at the last visit) and updates the collected items.
function ns.Scan()
    if not (ns.char and ns.playerClass) then return end
    local ids = ns.classIds[ns.playerClass]
    if not (ids and GetNumSlots) then return end
    -- right after login the bags may not be there yet: then nothing is changed
    if (GetNumSlots(0) or 0) == 0 then return end
    local now = {}
    for slot = 1, 19 do
        local id = WornID(slot)
        if id and ids[id] then now[id] = true end
    end
    for _, bag in ipairs(CarriedBags()) do
        for slot = 1, GetNumSlots(bag) or 0 do
            local id = SlotID(bag, slot)
            if id and ids[id] then now[id] = true end
        end
    end
    if bankOpen and (GetNumSlots(BANK) or 0) > 0 then
        local bank = {}
        for _, bag in ipairs(BankBags()) do
            for slot = 1, GetNumSlots(bag) or 0 do
                local id = SlotID(bag, slot)
                if id and ids[id] then bank[id] = true end
            end
        end
        ns.char.bank = bank
    end
    for id in pairs(ns.char.bank or {}) do now[id] = true end
    local added, gone = {}, {}
    for id in pairs(now) do
        if not ns.char.owned[id] then added[#added + 1] = id end
        ns.char.seen[id] = true
    end
    for id in pairs(ns.char.owned) do
        if not now[id] then gone[#gone + 1] = id end
    end
    ns.char.owned = now
    if #added == 0 and #gone == 0 then return end
    if not ns.firstScanDone and #added > 3 then
        print("|cff33ff99" .. ns.TITLE .. "|r: you have " .. #added .. " items of your BiS lists.")
    else
        Say("collected", added)
    end
    Say("no longer collected", gone)
    ns.Changed()
end

-- Bag and equipment events come in bursts: one scan a moment after the last.
local pending = false
local function QueueScan(delay)
    if pending then return end
    pending = true
    local function Run()
        pending = false
        ns.Scan()
        ns.firstScanDone = true
    end
    if C_Timer and C_Timer.After then C_Timer.After(delay or 0.3, Run) else Run() end
end
ns.QueueScan = QueueScan

-- ---------------------------------------------------------------- codes (to and from the website)
-- One format both ways: base64 of compact JSON (the site's backup-code format,
-- so its "Restore from code" box takes the addon's code):
--   { fmt = 1, from = "addon" | "site", data = lists date, rv = rank version,
--     ownedBy = { Druid = { "itemId", ... } },             -- (addon) owned now: added on the site
--     gone = { Druid = { "itemId", ... } },                -- (addon) owned before, not now: unmarked there
--     at, spec, tier,                                      -- (site) when copied, what it showed
--     sheets = { ["spec|tier"] = { f = {filters}, c = 1,      -- (site)
--                                  ps = { { n = name, f = {filters}, h = dungeon } } } },  -- (site: saved filters)
--     custom = { spec = { tier = { slot = { itemId or null, ... } } } } }        -- (site)
-- Readers ignore fields they do not know and skip specs, tiers and slots they
-- do not have; only a newer `fmt` than they read is refused.
local B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local function Base64(s)
    local out = {}
    for i = 1, #s, 3 do
        local a, b, c = s:byte(i, i + 2)
        local n = a * 65536 + (b or 0) * 256 + (c or 0)
        local c1 = math.floor(n / 262144) % 64
        local c2 = math.floor(n / 4096) % 64
        local c3 = math.floor(n / 64) % 64
        local c4 = n % 64
        out[#out + 1] = B64:sub(c1 + 1, c1 + 1) .. B64:sub(c2 + 1, c2 + 1)
            .. (b and B64:sub(c3 + 1, c3 + 1) or "=") .. (c and B64:sub(c4 + 1, c4 + 1) or "=")
    end
    return table.concat(out)
end
ns.Base64 = Base64

local B64V = {}
for i = 1, 64 do B64V[B64:sub(i, i)] = i - 1 end
B64V["-"], B64V["_"] = 62, 63 -- (URL-safe base64 too)

-- nil if `s` is not base64.
local function Unbase64(s)
    s = s:gsub("%s", ""):gsub("=+$", "")
    if s == "" or s:find("[^%w%+/%-_]") or #s % 4 == 1 then return nil end
    local out, n, bits = {}, 0, 0
    for i = 1, #s do
        n = n * 64 + B64V[s:sub(i, i)]
        bits = bits + 6
        if bits >= 8 then
            bits = bits - 8
            local p = 2 ^ bits
            out[#out + 1] = string.char(math.floor(n / p) % 256)
            n = n % p
        end
    end
    return table.concat(out)
end
ns.Unbase64 = Unbase64

-- A small JSON reader: objects, arrays, strings, numbers, true, false; null
-- reads as ns.NULL. Errors (with error()) on anything else.
ns.NULL = setmetatable({}, { __tostring = function() return "null" end })
local function JSONDecode(s)
    local i = 1
    local function Skip() i = s:find("[^ \t\r\n]", i) or #s + 1 end
    local Value
    local function Str()
        local out = {}
        i = i + 1
        while true do
            local c = s:sub(i, i)
            if c == "" then error("unfinished string") end
            if c == '"' then i = i + 1 break end
            if c == "\\" then
                local e = s:sub(i + 1, i + 1)
                local map = { b = "\b", f = "\f", n = "\n", r = "\r", t = "\t", ['"'] = '"', ["\\"] = "\\", ["/"] = "/" }
                if map[e] then out[#out + 1] = map[e] i = i + 2
                elseif e == "u" then
                    local cp = tonumber(s:sub(i + 2, i + 5), 16)
                    if not cp then error("bad \\u escape") end
                    i = i + 6
                    if cp >= 0xD800 and cp <= 0xDBFF and s:sub(i, i + 1) == "\\u" then
                        local lo = tonumber(s:sub(i + 2, i + 5), 16)
                        if lo and lo >= 0xDC00 and lo <= 0xDFFF then
                            cp = 0x10000 + (cp - 0xD800) * 1024 + (lo - 0xDC00)
                            i = i + 6
                        end
                    end
                    if cp < 0x80 then out[#out + 1] = string.char(cp)
                    elseif cp < 0x800 then out[#out + 1] = string.char(0xC0 + math.floor(cp / 64), 0x80 + cp % 64)
                    elseif cp < 0x10000 then
                        out[#out + 1] = string.char(0xE0 + math.floor(cp / 4096), 0x80 + math.floor(cp / 64) % 64, 0x80 + cp % 64)
                    else
                        out[#out + 1] = string.char(0xF0 + math.floor(cp / 262144), 0x80 + math.floor(cp / 4096) % 64,
                            0x80 + math.floor(cp / 64) % 64, 0x80 + cp % 64)
                    end
                else error("bad escape") end
            else
                local j = s:find('["\\]', i) or #s + 1
                out[#out + 1] = s:sub(i, j - 1)
                i = j
            end
        end
        return table.concat(out)
    end
    function Value()
        Skip()
        local c = s:sub(i, i)
        if c == "{" then
            local o = {}
            i = i + 1
            Skip()
            if s:sub(i, i) == "}" then i = i + 1 return o end
            while true do
                Skip()
                if s:sub(i, i) ~= '"' then error("key expected") end
                local k = Str()
                Skip()
                if s:sub(i, i) ~= ":" then error(": expected") end
                i = i + 1
                o[k] = Value()
                Skip()
                local d = s:sub(i, i)
                i = i + 1
                if d == "}" then return o end
                if d ~= "," then error(", expected") end
            end
        elseif c == "[" then
            local a, n = {}, 0
            i = i + 1
            Skip()
            if s:sub(i, i) == "]" then i = i + 1 return a end
            while true do
                n = n + 1
                a[n] = Value()
                Skip()
                local d = s:sub(i, i)
                i = i + 1
                if d == "]" then return a end
                if d ~= "," then error(", expected") end
            end
        elseif c == '"' then return Str()
        elseif s:sub(i, i + 3) == "true" then i = i + 4 return true
        elseif s:sub(i, i + 4) == "false" then i = i + 5 return false
        elseif s:sub(i, i + 3) == "null" then i = i + 4 return ns.NULL
        else
            local num = s:match("^-?%d+%.?%d*[eE]?[-+]?%d*", i)
            if not num or num == "" then error("unexpected " .. (c == "" and "end" or c)) end
            i = i + #num
            return tonumber(num)
        end
    end
    local v = Value()
    Skip()
    if i <= #s then error("text after the end") end
    return v
end
ns.JSONDecode = JSONDecode

local function JSONString(s)
    return '"' .. tostring(s):gsub('[%c"\\]', function(c)
        if c == '"' then return '\\"' elseif c == "\\" then return "\\\\" end
        return string.format("\\u%04x", c:byte())
    end) .. '"'
end

-- "Copy for website": what this character owns now of its class's lists
-- (ownedBy: the site marks them) and what it owned before but not now (gone:
-- the site unmarks them). Items it never had are not in the code, so the site
-- leaves them as they are. Second and third results: how many of each.
function ns.ExportCode()
    local cls = ns.playerClass or "Unknown"
    local known = ns.classIds[cls] or {}
    local have, gone = {}, {}
    for id in pairs(ns.char.owned) do if known[id] then have[#have + 1] = id end end
    for id in pairs(ns.char.seen or {}) do
        if known[id] and not ns.char.owned[id] then gone[#gone + 1] = id end
    end
    table.sort(have)
    table.sort(gone)
    local function List(ids)
        local q = {}
        for i, id in ipairs(ids) do q[i] = '"' .. id .. '"' end
        return '{' .. JSONString(cls) .. ':[' .. table.concat(q, ",") .. ']}'
    end
    local json = '{"fmt":' .. ns.FMT .. ',"from":"addon","v":' .. JSONString(ns.VERSION) .. ',"data":' .. JSONString(D.date or "")
        .. ',"rv":' .. (D.rv or 0) .. ',"ownedBy":' .. List(have) .. ',"gone":' .. List(gone) .. '}'
    return Base64(json), #have, #gone
end

-- The lists' versions compared: nil when the same, else a notice.
function ns.DataNotice(codeDate, codeRv, whose)
    if type(codeDate) ~= "string" or codeDate == "" then return nil end
    local mine = D.date or ""
    if codeDate == mine and (tonumber(codeRv) or D.rv) == D.rv then return nil end
    if codeDate > mine or (codeDate == mine and (tonumber(codeRv) or 0) > (D.rv or 0)) then
        return "Your addon's lists are from " .. mine:sub(1, 10) .. ", the " .. whose .. "'s from " .. codeDate:sub(1, 10)
            .. ": lists may differ. Download the new addon from the site for the newest lists."
    end
    return "This code was made from older lists (" .. codeDate:sub(1, 10) .. ") than the addon's (" .. mine:sub(1, 10)
        .. "): lists may differ until you copy a new code on the site."
end

local SLOTS = { head = 1, neck = 1, shoulders = 1, back = 1, chest = 1, wrist = 1, hands = 1, waist = 1, legs = 1,
                feet = 1, ring = 1, trinket = 1, twohand = 1, mainhand = 1, offhand = 1, relic = 1 }
local function HasTier(sp, name)
    for _, tiers in pairs(sp.f) do
        for _, t in ipairs(tiers) do if t.n == name then return true end end
    end
    return false
end

-- "Paste from website": applies a site code: its view settings replace the
-- addon's (collected items are not taken from it: the game decides those).
-- Returns ok (false: nothing applied) and the lines to show: what was applied,
-- what was skipped, and a notice when the code's lists are newer or older.
function ns.ApplyCode(text)
    text = (text or ""):gsub("%s", "")
    if text == "" then return false, { "Paste the code from the website first (Copy to addon on the site)." } end
    local raw = Unbase64(text)
    local ok, v = false, nil
    if raw then ok, v = pcall(JSONDecode, raw) end
    if not ok or type(v) ~= "table" then
        return false, { "That is not a code from the website. On the site click Copy to addon, then paste it here with Ctrl+V." }
    end
    local fmt = tonumber(v.fmt) or 0
    if fmt > ns.FMT then
        return false, { "This code was made by site format " .. fmt .. "; this addon reads up to format " .. ns.FMT
            .. ". Download the latest addon from the site." }
    end
    if v.from == "addon" then
        return false, { "This is a code from the addon (Copy for website). Paste it on the website, not here." }
    end
    local lines, skipped = {}, {}

    -- the settings: replace the addon's (only when the code has them)
    local settings = false
    if type(v.sheets) == "table" then
        settings = true
        local sheets, n, bad, np = {}, 0, 0, 0
        for key, s in pairs(v.sheets) do
            local spk, tn = tostring(key):match("^(.-)|(.+)$")
            local sp = spk and ns.specByKey[spk]
            if sp and HasTier(sp, tn) and type(s) == "table" then
                local f = {}
                if type(s.f) == "table" then
                    for k, val in pairs(s.f) do
                        if type(k) == "string" and type(val) == "string" and val ~= "show" then f[k] = val end
                    end
                end
                local c = s.c == 1 or s.c == true
                -- the saved filters (made on the site, switched between in game)
                local ps = {}
                if type(s.ps) == "table" then
                    for _, p in ipairs(s.ps) do
                        if type(p) == "table" and type(p.n) == "string" and p.n ~= "" then
                            local pf = {}
                            if type(p.f) == "table" then
                                for k, val in pairs(p.f) do
                                    if type(k) == "string" and type(val) == "string" and val ~= "show" then pf[k] = val end
                                end
                            end
                            ps[#ps + 1] = { n = p.n, f = pf, h = type(p.h) == "string" and p.h ~= "" and p.h or nil }
                        end
                    end
                end
                if next(f) or c or #ps > 0 then
                    sheets[key] = { f = f, c = c or nil, ps = #ps > 0 and ps or nil }
                    n, np = n + 1, np + #ps
                end
            else
                bad = bad + 1
            end
        end
        ns.db.sheets = sheets
        lines[#lines + 1] = "Website settings for " .. n .. " spec/tier list" .. (n == 1 and "" or "s") .. " applied" .. (np > 0 and (", with " .. np .. " saved filter" .. (np == 1 and "" or "s")) or "") .. "."
        if bad > 0 then skipped[#skipped + 1] = bad .. " spec/tier list(s) this addon does not have" end
    end
    if type(v.custom) == "table" then
        settings = true
        local custom, n, bad = {}, 0, 0
        for spk, tiers in pairs(v.custom) do
            local sp = ns.specByKey[spk]
            if sp and type(tiers) == "table" then
                for tn, slots in pairs(tiers) do
                    if HasTier(sp, tn) and type(slots) == "table" then
                        for slot, l in pairs(slots) do
                            if SLOTS[slot] and type(l) == "table" then
                                local out = {}
                                for i = 1, #l do
                                    local id = tonumber(l[i])
                                    out[i] = (id and id > 0) and id or false
                                end
                                custom[spk] = custom[spk] or {}
                                custom[spk][tn] = custom[spk][tn] or {}
                                custom[spk][tn][slot] = out
                            else
                                bad = bad + 1
                            end
                        end
                        n = n + 1
                    else
                        bad = bad + 1
                    end
                end
            else
                bad = bad + 1
            end
        end
        ns.db.custom = custom
        if n > 0 then lines[#lines + 1] = "Custom lists for " .. n .. " spec/tier list" .. (n == 1 and "" or "s") .. " applied." end
        if bad > 0 then skipped[#skipped + 1] = bad .. " Custom list part(s) this addon does not have" end
    end
    -- the wish list (per spec, the site's wish[specKey] = { ids }): replaces the addon's when the code has it
    if type(v.wish) == "table" then
        settings = true
        local wish, n = {}, 0
        for spk, l in pairs(v.wish) do
            if ns.specByKey[spk] and type(l) == "table" then
                local out = {}
                for i = 1, #l do local id = tonumber(l[i]) if id and id > 0 then out[#out + 1] = id end end
                if #out > 0 then wish[spk] = out n = n + #out end
            end
        end
        ns.db.wish = wish
        lines[#lines + 1] = "Wish list: " .. n .. " item" .. (n == 1 and "" or "s") .. "."
    end
    if not settings then
        return false, { "This code has no settings from the website. On the site click Copy to addon (in the In-game addon box), then paste that code here." }
    end
    do
        local at = type(v.at) == "string" and v.at ~= "" and v.at or (date and date("%Y-%m-%d %H:%M")) or ""
        ns.db.siteAt = at
        -- show what the site showed, when it is this character's class
        local sp = ns.specByKey[v.spec]
        if sp and sp.c == ns.playerClass then
            ns.char.spec = sp.k
            if type(v.tier) == "string" and HasTier(sp, v.tier) then ns.char.tier = v.tier end
        end
    end
    if #skipped > 0 then lines[#lines + 1] = "Skipped: " .. table.concat(skipped, "; ") .. "." end
    local notice = ns.DataNotice(v.data, v.rv, "site")
    if notice then lines[#lines + 1] = notice end
    ns.Changed()
    return true, lines
end

-- ---------------------------------------------------------------- events
local events = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "BAG_UPDATE_DELAYED", "BAG_UPDATE",
                     "PLAYER_EQUIPMENT_CHANGED", "UNIT_INVENTORY_CHANGED", "BANKFRAME_OPENED",
                     "BANKFRAME_CLOSED", "PLAYERBANKSLOTS_CHANGED", "PLAYERBANKBAGSLOTS_CHANGED",
                     "PLAYER_INTERACTION_MANAGER_FRAME_SHOW", "PLAYER_INTERACTION_MANAGER_FRAME_HIDE",
                     "GET_ITEM_INFO_RECEIVED" }) do
    pcall(events.RegisterEvent, events, e) -- (some events are not in every client)
end
local BANKER = Enum and Enum.PlayerInteractionType and Enum.PlayerInteractionType.Banker
events:SetScript("OnEvent", function(_, event, arg1)
    if event == "PLAYER_LOGIN" then
        InitDB()
        loggedIn = true
        if ns.UI and ns.UI.Init then ns.UI.Init() end
        QueueScan(2) -- (bags and gear are there a moment after login)
        return
    end
    if not loggedIn then return end
    if event == "GET_ITEM_INFO_RECEIVED" then
        if ns.UI and ns.UI.ItemInfoReceived then ns.UI.ItemInfoReceived() end
        return
    end
    if event == "UNIT_INVENTORY_CHANGED" and arg1 ~= "player" then return end
    if event:find("^PLAYER_INTERACTION_MANAGER") then
        if not (BANKER and arg1 == BANKER) then return end
        event = event:find("SHOW$") and "BANKFRAME_OPENED" or "BANKFRAME_CLOSED"
    end
    if event == "BANKFRAME_OPENED" then
        bankOpen = true
        QueueScan(0.2)
        if C_Timer and C_Timer.After then C_Timer.After(1.5, function() if bankOpen then QueueScan(0) end end) end
        return
    elseif event == "BANKFRAME_CLOSED" then
        bankOpen = false
        return
    end
    QueueScan()
end)

-- ---------------------------------------------------------------- slash commands
SLASH_WOWFOREVERBIS1 = "/wfbis"
SLASH_WOWFOREVERBIS2 = "/bislist"
SlashCmdList.WOWFOREVERBIS = function(msg)
    msg = (msg or ""):lower():match("^%s*(.-)%s*$")
    if msg == "minimap" then
        ns.db.minimapHide = not ns.db.minimapHide or nil
        ns.UI.RefreshMinimap()
        print("|cff33ff99" .. ns.TITLE .. "|r: minimap button " .. (ns.db.minimapHide and "hidden (/wfbis minimap shows it)." or "shown."))
    elseif msg == "export" or msg == "code" then
        ns.UI.ShowExport()
    elseif msg == "paste" or msg == "import" then
        ns.UI.ShowPaste()
    elseif msg == "version" then
        print("|cff33ff99" .. ns.TITLE .. "|r Version: " .. (ns.SHOWN_VERSION or ns.VERSION) .. " (code " .. ns.VERSION .. "), lists " .. (ns.Data.date or "?") .. " (rank r" .. (ns.Data.rv or 0) .. "), code format " .. ns.FMT .. ".")
    elseif msg == "scan" then
        ns.Scan()
        print("|cff33ff99" .. ns.TITLE .. "|r: bags and gear checked (open the bank to include it).")
    elseif msg == "help" or msg == "?" then
        print("|cff33ff99" .. ns.TITLE .. "|r: /wfbis opens the window. /wfbis export: the code for the website. /wfbis paste: the code from the website. /wfbis scan: check bags and gear now. /wfbis minimap: show or hide the minimap button.")
    else
        ns.UI.Toggle()
    end
end

function WowForeverBiS_OnAddonCompartmentClick()
    if ns.UI then ns.UI.Toggle() end
end
