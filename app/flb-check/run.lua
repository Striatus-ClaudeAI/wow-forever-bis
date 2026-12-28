-- Runs Forever Leveling BiS's own ranking outside the game (flb-check/check.ps1): arg[1] = addon folder, arg[2] = CLASS, arg[3] = spec, arg[4] = raceId, arg[5] = weapon setup or empty. Env FLB_NORAND: leave random-suffix items out; FLB_PVP=bg|all: PvP on with battleground rewards only / everything; FLB_DEBUG: print the hit context; FLB_ITEM: print one item's score.
dofile((debug.getinfo(1, "S").source:sub(2):gsub("run%.lua$", "bit.lua")))
local A, CLS, SPEC, RACE, SETUP = arg[1], arg[2], arg[3], tonumber(arg[4]), arg[5]
local Dummy
Dummy = setmetatable({}, { __call = function() return nil end, __index = function() return Dummy end, __newindex = function() end })
local handlers = {}
local frame = setmetatable({}, { __index = function() return function() end end })
local function NewFrame() local f = {}; return setmetatable(f, { __index = function(_, k) if k == "SetScript" then return function(self, what, fn) if what == "OnEvent" then handlers[#handlers + 1] = { self, fn } end end end; return function() end end }) end
local G = setmetatable(_G, { __index = function(_, k) return Dummy end })
local CLASSES = { WARRIOR = 1, PALADIN = 2, HUNTER = 3, ROGUE = 4, PRIEST = 5, SHAMAN = 7, MAGE = 8, WARLOCK = 9, DRUID = 11 }
local RACES = { [1] = { "Human", "Alliance" }, [2] = { "Orc", "Horde" }, [3] = { "Dwarf", "Alliance" }, [4] = { "NightElf", "Alliance" }, [5] = { "Scourge", "Horde" }, [6] = { "Tauren", "Horde" }, [7] = { "Gnome", "Alliance" }, [8] = { "Troll", "Horde" } }
function CreateFrame() return NewFrame() end
function GetLocale() return "enUS" end
function UnitClass() return CLS, CLS, CLASSES[CLS] end
function UnitRace() return RACES[RACE][1], RACES[RACE][1], RACE end
function UnitLevel() return 59 end
function UnitFactionGroup() return RACES[RACE][2] end
function UnitName() return "Test" end
function GetRealmName() return "Test" end
function GetTime() return 0 end
function time() return 0 end
function GetServerTime() return 0 end
function GetNumSkillLines() return 0 end
function GetInventoryItemLink() return nil end
function GetItemInfo() return nil end
function IsQuestFlaggedCompleted() return false end
C_QuestLog = setmetatable({ IsQuestFlaggedCompleted = function() return false end }, { __index = function() return Dummy end })
C_Timer = { After = function() end, NewTimer = function() return frame end, NewTicker = function() return frame end }
hooksecurefunc = function() end
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
tinsert, tremove, strsplit = table.insert, table.remove, function(d, s) local o = {} for x in (s .. d):gmatch("(.-)" .. d:gsub("%p", "%%%0")) do o[#o + 1] = x end return unpack(o) end
strtrim = function(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
format, strfind, strsub, strlower, strupper, strlen, gsub, strmatch, gmatch = string.format, string.find, string.sub, string.lower, string.upper, string.len, string.gsub, string.match, string.gmatch
floor, ceil, max, min, abs = math.floor, math.ceil, math.max, math.min, math.abs
-- the addon's code runs here outside the game, also on GitHub from a downloaded release: it gets what the game gives it, no
-- files, programs or modules (the runner keeps its own)
local os, io, loadfile, debug = { getenv = os.getenv, exit = os.exit }, { stderr = io.stderr, open = io.open }, loadfile, nil
for _, k in ipairs({ "os", "io", "package", "require", "module", "dofile", "loadfile", "debug" }) do rawset(_G, k, nil) end
ns = {}
local files = { "Core.lua", "Locale.lua", "Player.lua", "Data/Tables.lua", "Data/Items.lua", "Data/Quests.lua", "Data/Zones.lua", "Data/Sets.lua",
  "Data/Overrides.lua", "Data/ItemEffects.lua", "Data/ModelEffects.lua", "Data/SetBonuses.lua", "Data/ModelWeights.lua", "Weights.lua",
  "WeightProfiles.lua", "Racials.lua", "Hit.lua", "Blacklist.lua", "Scoring.lua", "WholeSet.lua", "MinStats.lua", "WeaponTypes.lua" }
-- FLB_FILES (check.ps1, from app/flb-files.json "check"): every file of the addon that can change a score, in its .toc order;
-- the list above is only the fallback (it left out the Effects files added in v1.17 / v1.18)
if os.getenv("FLB_FILES") then files = {}; for f in os.getenv("FLB_FILES"):gmatch("[^;]+") do files[#files + 1] = f end end
for _, f in ipairs(files) do
  local h = io.open(A .. "\\" .. f, "rb"); if h and h:read(1) == "\27" then error("compiled code in " .. f) end; if h then h:close() end
  local fn, err = loadfile(A .. "\\" .. f); if not fn then error(err) end
  local ok, e = pcall(fn, "ForeverLevelingBiS", ns); if not ok then io.stderr:write("load " .. f .. ": " .. tostring(e) .. "\n") end
end
for _, h in ipairs(handlers) do local ok, e = pcall(h[2], h[1], "ADDON_LOADED", "ForeverLevelingBiS"); if not ok then io.stderr:write("ADDON_LOADED: " .. tostring(e) .. string.char(10)) end end
ns.db.chars = ns.db.chars or {}
-- the role an enchant is priced for: BisStats.lua's Role, all of that window file the rankings use (its look is the stub)
do
  local own = setmetatable({}, { __index = function(_, k) local v = ns[k]; if v == nil then return Dummy end; return v end })
  local fn = loadfile(A .. "\\BisStats.lua"); local ok, e = pcall(fn or error, "ForeverLevelingBiS", own)
  local role = rawget(own, "BisStats"); if type(role) == "table" and rawget(role, "Role") then ns.BisStats = { Role = role.Role } else io.stderr:write("load BisStats.lua: " .. tostring(e) .. "\n") end
end
-- Biome.lua / Target.lua (v1.18: a place / time of day / enemy pick): nothing picked, as on the site (the generic BiS)
ns.Biome = ns.Biome or function() return nil, nil end
ns.Target = ns.Target or function() return nil end
ns.Locks = ns.Locks or { Active = function() return nil end }   -- Locks.lua (v1.18: items locked at 60): none
-- FLB_PVP: the addon's PvP source on - "bg": battleground reputation rewards only (the site's default), "all": with Honor gear too
-- (the site's "PvP Rank Items" switch). ns.db is the stub, which ignores writes: these sit on top of it.
local pvpMode = os.getenv("FLB_PVP")
if pvpMode then ns.db = setmetatable({ pvp = true, pvpHonor = (pvpMode == "all") }, { __index = ns.db }) end  -- (ns.db is the stub: these sit on top of it)
-- Quest's "Current zone" switch (v1.18, off by default): the stub would answer on, leaving out every quest outside the zone
ns.db = setmetatable({ questZone = false, enchantAny = false }, { __index = ns.db })
-- FLB_RAID: the addon's Raid source on (off by default): the site's Phase I lists
if os.getenv("FLB_RAID") then ns.db = setmetatable({ raid = true, raidOff = false }, { __index = ns.db }) end   -- (raidOff: the stub would answer every raid off)
if os.getenv("FLB_NORAND") then for id, it in pairs(ns.Items) do if it.rand then ns.Items[id] = nil end end end
ns.charDB = { spec = SPEC, sim = { level = 60 } }
-- FLB_PLACE / FLB_TIME / FLB_TARGET: the Biome and Enemy picks (the site's picker; none = the generic lists)
if os.getenv("FLB_PLACE") or os.getenv("FLB_TIME") then ns.charDB.biome = { place = os.getenv("FLB_PLACE"), time = os.getenv("FLB_TIME") } end
if os.getenv("FLB_TARGET") then ns.charDB.target = os.getenv("FLB_TARGET") end
-- FLB_BOP: bind-on-pickup crafts count, as for a character with every profession (the site's "BoP crafts" source, on by default)
if os.getenv("FLB_BOP") then ns.HasProfession = function() return true end end
local p = ns.GetProfile()
if SETUP and SETUP ~= "" then p.setup = SETUP end
local ok, result = pcall(ns.Rank, p, {})
if not ok then io.stderr:write("rank: " .. tostring(result) .. "\n"); os.exit(1) end
if not result then print("NO RESULT"); os.exit(1) end
print("setup", ns.GetWeaponSetupPref(p), "total", string.format("%.1f", result.planTotal or -1), "planned", tostring(result.planned))
for _, g in ipairs(ns.SlotGroups) do
  local keys = g.weapon and { "mainhand", "offhand" } or { g.key }
  for _, k in ipairs(keys) do
    local b = result[k]
    if b then
      local sp = b.setPick or {}
      for place = 1, 2 do local e = sp[place]; if e then print("pick", k, place, e.id, string.format("%.1f", e.score or 0)) end end
      for i = 1, 5 do local e = b.all and b.all[i]; if e then print("top", k, i, e.id, string.format("%.1f", e.score or 0)) end end
      -- the enchants for each pick, best first (Enchants.lua), for the site's enchant lists
      for place = 1, 2 do local e = sp[place]; local item = e and ns.Items[e.id]
        if item and ns.EnchantsFor then
          local list, t = ns.EnchantsFor(k, p, item), {}
          for i = 1, math.min(8, #(list and list.ranked or {})) do t[#t + 1] = string.format("%d:%.2f", list.ranked[i].e.id, list.ranked[i].score) end
          print("ench", k, e.id, table.concat(t, ","))
        end
      end
    end
  end
end
if os.getenv("FLB_DEBUG") and result.hit then local c = result.hit
  local t = {}; for i, k in ipairs(c.kinds) do t[#t + 1] = k .. " cap " .. tostring(c.caps[i]) .. " floor " .. tostring(c.floor[k]) .. " base " .. tostring((c.base or {})[k]) end
  print("ctx", table.concat(t, "; "), "below", c.below, "over", c.over)
end
if os.getenv("FLB_ITEM") then
  local id = tonumber(os.getenv("FLB_ITEM")); local setup = ns.GetWeaponSetupPref(p)
  local w = ns.GetWeights(p.classFile, p.spec, p.level, setup, p.weights); local pct = ns.PctWeights(p, setup)
  local it = ns.Items[id]
  print("item", id, "score", ns.ScoreItem(it, w, nil, pct), "dpsW", w.dps, w.rangedDps, "spd", w.speed, w.rangedSpeed, w.rangedSpeedRef, "crit", pct.critPct, "wpndmg", pct.wpndmg)
  local ws = {}; for k, v in pairs(w) do ws[#ws + 1] = k .. "=" .. tostring(v) end; table.sort(ws); print("weights", table.concat(ws, " "))
  if it.effects and it.effects[p.classFile] then local e = it.effects[p.classFile][p.spec]; if e then local t = {}; for k, v in pairs(e) do t[#t + 1] = k .. "=" .. tostring(v) end; print("effect", table.concat(t, " ")) end end
end
