local ADDON, ns = ...

-- WoW Forever BiS: the site's best-in-slot lists in game. The lists are the
-- ranking of the Forever Leveling BiS addon by Thunder (Data.lua, made by the
-- site's app\build-addon.ps1). This file: saved settings, the lists' slot
-- model (as the site builds it), collected items (scanned automatically from
-- what you wear, carry and keep in the bank) and the code for the website.

ns.TITLE = "WoW Forever BiS"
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
-- WowForeverBiSDB (account): minimap button, window position.
-- WowForeverBiSChar (this character): owned = { [itemId] = true } collected,
-- dismissed = { [itemId] = true } unmarked by hand (the scan leaves them),
-- and what the window shows (spec, tier, faction, pvp).
local function InitDB()
    WowForeverBiSDB = WowForeverBiSDB or {}
    WowForeverBiSChar = WowForeverBiSChar or {}
    ns.db, ns.char = WowForeverBiSDB, WowForeverBiSChar
    ns.char.owned = ns.char.owned or {}
    ns.char.dismissed = ns.char.dismissed or {}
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

function ns.PvPOn() return ns.char.pvp == true end

-- PvP rank items (honor gear): only with the "PvP Rank Items" switch on.
-- Battleground reputation rewards are in the lists either way, like on the site.
local function Hidden(id)
    local d = D.items[id]
    return d and d.p == 1 and not ns.PvPOn()
end
ns.Hidden = Hidden

-- One slot as the site shows it: the list is in Forever Leveling BiS's order;
-- BiS = the first items still shown, 2nd best = the next ones, alternatives
-- the rest. With PvP Rank Items on, the tier's plan with them (if it has one).
-- worse: items ranked below what you own (no upgrade); better: how many shown
-- items are ranked above your owned ones.
function ns.SlotModel(T, slot)
    local raw = T and ((ns.PvPOn() and T.pv and T.p and T.p[slot]) or (T.d and T.d[slot])) or {}
    local all, shown = {}, {}
    for i = 1, #raw, 2 do
        local e = { id = raw[i], st = raw[i + 1] >= 0 and raw[i + 1] or nil, rank = #all + 1 }
        all[#all + 1] = e
        if not Hidden(e.id) then shown[#shown + 1] = e end
    end
    local n = ns.PER[slot] or 1
    local m = { all = all, bis = {}, obt = {}, alts = {}, worse = {}, n = n }
    for i, e in ipairs(shown) do
        if i <= n then m.bis[#m.bis + 1] = e
        elseif i <= 2 * n then m.obt[#m.obt + 1] = e
        else m.alts[#m.alts + 1] = e end
    end
    local owned, ownedE = ns.char.owned, {}
    for _, e in ipairs(all) do if owned[e.id] then ownedE[#ownedE + 1] = e end end
    m.ownCount = #ownedE
    if #ownedE >= n then
        local cut = ownedE[n].rank
        for _, e in ipairs(all) do
            if e.rank > cut and not owned[e.id] then m.worse[e.id] = true end
        end
    end
    if #ownedE > 0 then
        local cut = ownedE[math.min(n, #ownedE)].rank
        local better = 0
        for _, e in ipairs(all) do
            if e.rank < cut and not owned[e.id] and not Hidden(e.id) then better = better + 1 end
        end
        m.better = better
    end
    return m
end

-- BiS collected: of the BiS row (weapons: the two-hander or main + off hand,
-- whichever is worth more points), how many you have.
function ns.Progress(T)
    local function Part(slot)
        local p = { tot = 0, n = 0, own = 0 }
        for _, e in ipairs(ns.SlotModel(T, slot).bis) do
            p.tot = p.tot + (e.st or 0)
            p.n = p.n + 1
            if ns.char.owned[e.id] then p.own = p.own + 1 end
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
function ns.IsOwned(id) return ns.char and ns.char.owned[id] == true end

-- By hand (right-click): marking takes it off the dismissed list, unmarking
-- puts it there, so the automatic scan leaves it unmarked.
function ns.SetOwned(id, on)
    if on then
        ns.char.owned[id] = true
        ns.char.dismissed[id] = nil
    else
        ns.char.owned[id] = nil
        ns.char.dismissed[id] = true
    end
    ns.Changed()
end

function ns.Changed()
    if ns.UI and ns.UI.Refresh then ns.UI.Refresh() end
end

local GetNumSlots = (C_Container and C_Container.GetContainerNumSlots) or GetContainerNumSlots
local GetLink = (C_Container and C_Container.GetContainerItemLink) or GetContainerItemLink

local function LinkID(link) return link and tonumber(link:match("item:(%d+)")) end

local function CarriedBags()
    local bags = {}
    for bag = 0, NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4 do bags[#bags + 1] = bag end
    return bags
end

-- The bank and its bags (or bank tabs); only readable while the bank is open.
local function BankBags()
    local B, bags, seen = (Enum and Enum.BagIndex) or {}, {}, {}
    local function Add(bag)
        if bag and not seen[bag] then seen[bag] = true bags[#bags + 1] = bag end
    end
    Add(B.Bank or BANK_CONTAINER or -1)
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

-- Marks every item of this class's lists that you wear, carry (and keep in the
-- bank while it is open) as collected. Never unmarks: what you sold or put in
-- the bank stays collected until you unmark it by hand.
function ns.Scan()
    if not (ns.char and ns.playerClass) then return end
    local ids = ns.classIds[ns.playerClass]
    if not ids then return end
    local owned, dismissed, new = ns.char.owned, ns.char.dismissed, {}
    local function Add(link)
        local id = LinkID(link)
        if id and ids[id] and not owned[id] and not dismissed[id] then
            owned[id] = true
            new[#new + 1] = link
        end
    end
    for slot = 0, 19 do Add(GetInventoryItemLink("player", slot)) end
    if GetNumSlots and GetLink then
        local bags = CarriedBags()
        if bankOpen then for _, b in ipairs(BankBags()) do bags[#bags + 1] = b end end
        for _, bag in ipairs(bags) do
            for slot = 1, GetNumSlots(bag) or 0 do Add(GetLink(bag, slot)) end
        end
    end
    if #new == 0 then return end
    if not ns.firstScanDone or #new > 3 then
        print("|cff33ff99" .. ns.TITLE .. "|r: " .. #new .. " item(s) of your BiS lists marked as collected.")
    else
        for _, link in ipairs(new) do
            print("|cff33ff99" .. ns.TITLE .. "|r: collected " .. link)
        end
    end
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

-- ---------------------------------------------------------------- the code for the website
-- base64 of JSON { from = "addon", ownedBy = { Druid = { "itemId", ... } } }: the
-- site's backup-code format, so "Restore from code" on the site takes it (an
-- addon code adds to what is collected there, it never removes anything).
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

function ns.ExportCode()
    local cls = ns.playerClass or "Unknown"
    local ids = {}
    for id in pairs(ns.char.owned) do
        if ns.classIds[cls] and ns.classIds[cls][id] then ids[#ids + 1] = id end
    end
    table.sort(ids)
    local quoted = {}
    for i, id in ipairs(ids) do quoted[i] = '"' .. id .. '"' end
    local json = '{"from":"addon","ownedBy":{"' .. cls .. '":[' .. table.concat(quoted, ",") .. ']}}'
    return Base64(json), #ids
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
    elseif msg == "scan" then
        ns.Scan()
        print("|cff33ff99" .. ns.TITLE .. "|r: bags and gear checked (open the bank to include it).")
    elseif msg == "help" or msg == "?" then
        print("|cff33ff99" .. ns.TITLE .. "|r: /wfbis opens the window. /wfbis export: the code for the website. /wfbis scan: check bags and gear now. /wfbis minimap: show or hide the minimap button.")
    else
        ns.UI.Toggle()
    end
end

function WowForeverBiS_OnAddonCompartmentClick()
    if ns.UI then ns.UI.Toggle() end
end
