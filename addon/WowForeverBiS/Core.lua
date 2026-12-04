local ADDON, ns = ...

-- WoW Forever BiS: the site's best-in-slot lists in game. The lists are the
-- ranking of the Forever Leveling BiS addon by Thunder (Data.lua, made by the
-- site's app\build-addon.ps1). This file: saved settings, the lists' slot
-- model (as the site builds it), collected items (scanned automatically from
-- what you wear, carry and keep in the bank) and the code for the website.

ns.TITLE = "WoW Forever BiS"
ns.VERSION = "0.2.0"
-- The exchange codes' format (both ways: "Copy for website" and the site's
-- "Copy for addon"). Bump it only for a change older readers cannot handle;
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
            for _, lists in pairs({ t.d or {}, t.p or {} }) do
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

function ns.Item(id)
    local d = D.items[id] or { "Item " .. id, 1, "", "" }
    local name, link, q, tex
    if Info then
        local n, l, qq, _, _, _, _, _, _, t = Info(id)
        name, link, q, tex = n, l, qq, t
    end
    if not name and C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
    if not tex and IconOf then tex = IconOf(id) end
    if not tex and d[3] ~= "" then tex = "Interface\\Icons\\" .. d[3] end
    return {
        id = id,
        name = name or d[1],
        q = q or d[2] or 1,
        icon = tex or "Interface\\Icons\\INV_Misc_QuestionMark",
        link = link,
        src = (ns.char and ns.char.faction == "Horde" and d.h) or d[4] or "",
        pvp = d.p == 1,
    }
end

function ns.QualityColor(q)
    local c = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
    if c then return c.r, c.g, c.b end
    return 1, 1, 1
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

-- The spec's tiers for the faction shown (or the other one if it has none).
function ns.Tiers()
    local sp = ns.Spec()
    return sp.f[ns.char.faction] or sp.f.Alliance or sp.f.Horde or {}
end

function ns.Tier()
    local tiers = ns.Tiers()
    for _, t in ipairs(tiers) do
        if t.n == ns.char.tier then return t end
    end
    return tiers[1]
end

-- ---------------------------------------------------------------- the website's settings
-- Pasted from the site ("Copy for addon"), for all characters, per spec and
-- tier as the site keeps them ("balance-druid|Pre-Raid"):
--   db.sheets[key] = { f = { source filters, pvp = "on" }, c = true (Custom list on), g = { slot = "iv" } }
--   db.custom[spec][tier][slot] = { itemId or false (an empty spot), ... }
-- db.siteAt: when they were copied on the site. They are only changed on the
-- site: the addon shows them as they came.
function ns.SheetKey(T) return ns.Spec().k .. "|" .. (T and T.n or "") end

function ns.Sheet(T) return ns.db.sheets[ns.SheetKey(T)] end

function ns.CustomList(T, slot)
    local c = ns.db.custom[ns.Spec().k]
    c = c and T and c[T.n]
    return c and c[slot]
end

-- What decides this tier's lists: { f = filters, customOn, gpick }.
function ns.View(T)
    local s = ns.Sheet(T) or {}
    return { f = s.f or {}, customOn = s.c and true or false, gpick = s.g or {} }
end

function ns.PvPOn(T) return ns.View(T or ns.Tier()).f.pvp == "on" end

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

local GUIDE_NAME = { iv = "Icy Veins", method = "Method" }

-- One slot as the site shows it (its slotModel()): the list is in Forever
-- Leveling BiS's order (with PvP Rank Items on, the tier's plan with them);
-- with the Custom list on, your own list from the site (false = an empty
-- spot); otherwise a guide's BiS you picked on the site ("Guides disagree")
-- goes first. BiS = the first items still shown, 2nd best = the next ones,
-- alternatives the rest. worse: items ranked below what you own (no
-- upgrade); better: how many shown items are ranked above your owned ones.
function ns.SlotModel(T, slot)
    local view = ns.View(T)
    local f = view.f
    local raw = T and (((f.pvp == "on") and T.pv and T.p and T.p[slot]) or (T.d and T.d[slot])) or {}
    local all = {}
    for i = 1, #raw, 2 do
        all[#all + 1] = { id = raw[i], st = raw[i + 1] >= 0 and raw[i + 1] or nil }
    end
    local gp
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
    else
        local gk = view.gpick[slot]
        local guides = T and T.g and T.g[slot]
        if gk and guides and guides[gk] then
            local pos = {}
            for i, e in ipairs(all) do pos[e.id] = i end
            local ids = {}
            for _, id in ipairs(guides[gk]) do if not Hidden(id, f) then ids[#ids + 1] = id end end
            table.sort(ids, function(a, b) return (pos[a] or 999) < (pos[b] or 999) end)
            if #ids > 0 then
                local first, rest, picked = {}, {}, {}
                for _, id in ipairs(ids) do
                    picked[id] = true
                    first[#first + 1] = pos[id] and all[pos[id]] or { id = id }
                end
                for _, e in ipairs(all) do if not picked[e.id] then rest[#rest + 1] = e end end
                for _, e in ipairs(rest) do first[#first + 1] = e end
                all = first
                -- both guides pick the same (visible) items: "Guides'"
                local function Visible(k)
                    local l = {}
                    for _, id in ipairs(guides[k] or {}) do if not Hidden(id, f) then l[#l + 1] = id end end
                    table.sort(l)
                    return table.concat(l, ",")
                end
                local both = guides.iv and guides.method and Visible("iv") == Visible("method")
                gp = { key = gk, label = both and "Guides'" or (GUIDE_NAME[gk] or gk) }
            end
        end
    end
    for i, e in ipairs(all) do e.rank = i end
    local n = ns.PER[slot] or 1
    local m = { all = all, bis = {}, obt = {}, alts = {}, worse = {}, lit = {}, n = n, gp = gp, f = f, custom = view.customOn }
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
    return m
end

-- What the website's settings do to this tier, in a few words ("" if nothing).
local CAT_NAME = { dungeon = "Dungeon / raid", upgrade = "T0.5 upgrade", quest = "Quest", vendor = "Vendor",
                   craft = "Crafted", rep = "Reputation", world = "World drop", seasonal = "Seasonal" }
local STATE = { hi = "highlighted", hide = "hidden", hideEpic = "epics hidden" }
function ns.ViewSummary(T)
    local s = ns.Sheet(T)
    if not s then return "" end
    local parts = {}
    if s.c then parts[#parts + 1] = "Custom list" end
    local keys = {}
    for k, v in pairs(s.f or {}) do if STATE[v] then keys[#keys + 1] = k end end
    table.sort(keys)
    for _, k in ipairs(keys) do
        local name = CAT_NAME[k] or (k:match("^rep:(.+)$")) or k
        parts[#parts + 1] = name .. " " .. STATE[s.f[k]]
    end
    local g = 0
    for _ in pairs(s.g or {}) do g = g + 1 end
    if g > 0 and not s.c then parts[#parts + 1] = "guide's BiS first in " .. g .. " slot" .. (g == 1 and "" or "s") end
    return table.concat(parts, ", ")
end
-- BiS collected: of the BiS row (weapons: the two-hander or main + off hand,
-- whichever is worth more points), how many you have.
function ns.Progress(T)
    local function Part(slot)
        local p = { tot = 0, n = 0, own = 0 }
        for _, e in ipairs(ns.SlotModel(T, slot).bis) do
            if e.id then
                p.tot = p.tot + (e.st or 0)
                p.n = p.n + 1
                if ns.char.owned[e.id] then p.own = p.own + 1 end
            end
        end
        return p
    end
    local n, own = 0, 0
    for _, slot in ipairs({ "head", "neck", "shoulders", "back", "chest", "wrist", "hands", "waist",
                            "legs", "feet", "ring", "trinket", "relic" }) do
        local p = Part(slot)
        n, own = n + p.n, own + p.own
    end
    local two, mh, oh = Part("twohand"), Part("mainhand"), Part("offhand")
    if two.tot >= mh.tot + oh.tot and two.n > 0 then
        n, own = n + two.n, own + two.own
    else
        n, own = n + mh.n + oh.n, own + mh.own + oh.own
    end
    return own, n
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
--     sheets = { ["spec|tier"] = { f = {filters}, c = 1, g = { slot = "iv" } } },  -- (site)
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
    if text == "" then return false, { "Paste the code from the website first (Copy for addon on the site)." } end
    local raw = Unbase64(text)
    local ok, v = false, nil
    if raw then ok, v = pcall(JSONDecode, raw) end
    if not ok or type(v) ~= "table" then
        return false, { "That is not a code from the website. On the site click Copy for addon, then paste it here with Ctrl+V." }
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
        local sheets, n, bad = {}, 0, 0
        for key, s in pairs(v.sheets) do
            local spk, tn = tostring(key):match("^(.-)|(.+)$")
            local sp = spk and ns.specByKey[spk]
            if sp and HasTier(sp, tn) and type(s) == "table" then
                local f, g = {}, {}
                if type(s.f) == "table" then
                    for k, val in pairs(s.f) do
                        if type(k) == "string" and type(val) == "string" and val ~= "show" then f[k] = val end
                    end
                end
                if type(s.g) == "table" then
                    for slot, gk in pairs(s.g) do
                        if SLOTS[slot] and type(gk) == "string" then g[slot] = gk end
                    end
                end
                local c = s.c == 1 or s.c == true
                if next(f) or next(g) or c then
                    sheets[key] = { f = f, g = next(g) and g or nil, c = c or nil }
                    n = n + 1
                end
            else
                bad = bad + 1
            end
        end
        ns.db.sheets = sheets
        lines[#lines + 1] = "Website settings for " .. n .. " spec/tier list" .. (n == 1 and "" or "s") .. " applied."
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
    if not settings then
        return false, { "This code has no settings from the website. On the site click Copy for addon (in the In-game addon box), then paste that code here." }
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
        print("|cff33ff99" .. ns.TITLE .. "|r " .. ns.VERSION .. ", lists " .. (ns.Data.date or "?") .. " (rank r" .. (ns.Data.rv or 0) .. "), code format " .. ns.FMT .. ".")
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
