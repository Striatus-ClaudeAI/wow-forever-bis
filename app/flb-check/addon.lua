-- Runs the in-game addon's own files outside the game (lua5.1 addon.lua <addon folder> <output file>), for app\addon-check.ps1:
-- every file has to load, every spec, faction, phase, hit target and hidden item has to give a set, and the lists, points,
-- weapon setups and item names it shows are written out to be compared with the site's (data\data.js).
local dir, out = arg[1], arg[2]
local dummy; dummy = setmetatable({}, { __index = function() return dummy end, __call = function() return dummy end })
setmetatable(_G, { __index = function(_, k) if k:match("^[A-Z]") then return dummy end end }) -- (the game's own functions)
C_Timer = { After = function() end }
tinsert, wipe = table.insert, function(t) for k in pairs(t) do t[k] = nil end return t end
local ns = {}
for _, f in ipairs({ "Version.lua", "Data.lua", "Core.lua" }) do assert(loadfile(dir .. "/" .. f))("WowForeverBiS", ns) end
assert(loadfile(dir .. "/UI.lua")) -- (the window: only that it is valid Lua)
local D = ns.Data
ns.db = { sheets = {}, custom = {}, hitT = {} }
ns.char = { owned = {}, faction = "Alliance" }
ns.specByKey = {}
for _, s in ipairs(D.specs) do ns.specByKey[s.k] = s end
local fh, runs, names = assert(io.open(out, "wb")), 0, {}
local function Line(...) fh:write(table.concat({ ... }, "|"), "\n") end
Line("version", ns.SHOWN_VERSION)
for _, sp in ipairs(D.specs) do for _, fac in ipairs({ "Alliance", "Horde" }) do if sp.f[fac] then
    ns.char.spec, ns.char.faction = sp.k, fac
    for _, T in ipairs(sp.f[fac]) do if not T.none then
        local key = ns.SheetKey(T)
        for _, pvp in ipairs({ "off", "on" }) do
            ns.db.hitT[sp.k], ns.db.sheets[key] = nil, { f = pvp == "on" and { pvp = "on" } or {} }
            for _, slot in ipairs(ns.SLOTS) do
                local l, a = ns.PickedList(T, slot), {}
                for i = 1, #l, 2 do a[#a + 1] = l[i] .. ":" .. string.format("%.1f", l[i + 1]) names[l[i]] = true end
                if #a > 0 then Line("list", sp.k, fac, T.n, pvp, slot, table.concat(a, ",")) end
            end
            for _, s in ipairs(ns.Setups(T) or {}) do Line("setup", sp.k, fac, T.n, pvp, s.k, string.format("%.1f:%.4f", s.t, s.u or 1)) end
            -- the best set as shown, then without its item with the most hit, at a few hit targets
            local best, most = nil, 0
            for _, slot in ipairs(ns.SLOTS) do for _, e in ipairs(ns.SlotModel(T, slot).bis) do
                local h = (T.hh or {})[e.id] or 0
                if h > most then best, most = e.id, h end
            end end
            for _, hide in ipairs({ false, best }) do for _, target in ipairs({ 0, 4, 8 }) do
                ns.db.hitT[sp.k] = target > 0 and target or nil
                ns.db.sheets[key] = { f = { pvp = pvp == "on" and "on" or nil, [hide and ("item:" .. hide) or "none"] = "hide" } }
                local n = 0
                for _, slot in ipairs(ns.SLOTS) do for _, e in ipairs(ns.SlotModel(T, slot).bis) do
                    n = n + 1
                    if hide and e.id == hide then error(key .. ": hidden item " .. hide .. " is still best in slot at hit target " .. target) end
                end end
                if n < 12 or not (ns.Progress(T).tot > 0) then error(key .. ": only " .. n .. " items in the set at hit target " .. target) end
                ns.Hit(T) ns.OffSetup(T, "twohand")
                runs = runs + 1
            end end
        end
        ns.db.hitT[sp.k], ns.db.sheets[key] = nil, nil
    end end
end end end
for id in pairs(names) do Line("item", id, (D.items[id] or {})[1] or "") end
fh:close()
print(runs .. " sets")
