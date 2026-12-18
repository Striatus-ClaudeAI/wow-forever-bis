local ADDON, ns = ...

-- The window (/wfbis, the minimap button), laid out like the website
-- (app/index.html), on its dark background:
--   top bar      title, class / spec menus (stars: lists the website changed or
--                with an item this character has), tiers, faction, Detailed /
--                Simplified view switch
--   filters row  the website's saved filters as buttons (Guide BiS, Custom list, the
--                ones saved there; the one in use lit) and "Ranked for": place, time
--                of day, enemy (items with bonuses there move up)
--   lists        Detailed view: two columns, one row per item: enchant, BiS, 2nd best
--                with points and source, +N pops the alternatives out. Simplified view:
--                BiS in two columns on the left, 2nd best + alternatives on the right,
--                no points or extras. Checks on items this character has, stars on the
--                wish list; highlighted sources pulse; "Guides disagree", "BiS hidden",
--                "done" flags
--   middle       BiS points, how the lists are ranked, the website's settings,
--                Copy for website / Paste from website, the hit bar, the wish list;
--                hovering an item docks its game tooltip here
--   Dungeons     per dungeon (and other sources) what it gives; clicking one
--                highlights its items and lists them by boss
-- Shift-click an item: link in chat. Ctrl-click: try it on. It redraws by itself
-- when an item is collected and when the game loads an item's name and icon.

local UI = {}
ns.UI = UI

local BT = BackdropTemplateMixin and "BackdropTemplate" or nil
local WHITE = "Interface\\Buttons\\WHITE8x8"
local FONT = "Fonts\\ARIALN.TTF"
local CHECK = "Interface\\RaidFrame\\ReadyCheck-Ready"
local STAR = "|TInterface\\TargetingFrame\\UI-RaidTargetingIcon_1:11:11:0:0|t"
local ARROW = "Interface\\ChatFrame\\ChatFrameExpandArrow"

-- ---------------------------------------------------------------- the site's colours
local function Hex(h) return tonumber(h:sub(1, 2), 16) / 255, tonumber(h:sub(3, 4), 16) / 255, tonumber(h:sub(5, 6), 16) / 255 end
local C = { bg = "0e1014", panel = "161920", panel2 = "1d212b", line = "272c38", text = "d9dde6", dim = "8a92a3", faint = "5b6273",
            accent = "ffd36b", ok = "6fdc8c", warn = "f2b84b", fix = "6cb6ff", bad = "ff7b7b", hl = "5ce1e6",
            okdark = "2f5d3c", okpale = "d6ffe0", q4 = "b55cf6", q2 = "1eff00" }
local QB = { [0] = "ffffff", "ffffff", "1eff00", "3d8bff", "b55cf6", "ff8000" } -- icon borders
local QN = { [0] = "d9dde6", "d9dde6", "1eff00", "3d8bff", "b55cf6", "ff8000" } -- item names
local SRC = { dungeon = "4fc3c9", raid = "ff8a3d", upgrade = "ff9ecf", tier1 = "e36bff", world = "9aa3b5", quest = "f2d04b", craft = "6ad36a",
              rep = "c37bff", vendor = "e0a84e", rare = "ff6f91", other = "7c8496", seasonal = "ff6b4a" }
local FAC = { Alliance = { "3f7fe0", "9cc0ff" }, Horde = { "d0453a", "ff9a8a" } }
local function Cc(h, s) return "|cff" .. h .. s .. "|r" end

-- ---------------------------------------------------------------- sizes
-- 1340 x 740: fits the game's 1366 x 768 UI at 1920 x 1080 and default UI scale
-- (smaller screens: the window scales itself down; - / + in the top bar).
local W, H = 1340, 740
local PAD = 10
local SCROLLBAR = 22
local CW = W - 2 * PAD - SCROLLBAR                      -- the scrolling part's width
local CENTER_W, GAP = 220, 8
local ICW = math.floor((CW - CENTER_W - 2 * GAP) / 2)   -- one column of slots
-- One row per item, like the site's Detailed view (rings, trinkets, main / off hand each
-- get their own row): label | enchant | BiS | 2nd best | +N (the alternatives pop out).
local TP = 4                                            -- tile padding
local LABEL_W = 58
local ENCH_W, ENCH_ICON = 28, 24                        -- the Ench. column: the BiS enchant for each row
local BIG, SMALL = 32, 30
local ALT_GAP = 4
local MORE_W, MORE_H = 34, 20                           -- the +N button
local POP_MAX = 10                                      -- alternatives in the pop-out
local CG = 6                                            -- gap between a tile's columns
local CELL_W = math.floor((ICW - 2 - 2 * TP - LABEL_W - ENCH_W - MORE_W - 4 * CG) / 2)
local CELL_H, TILE_GAP = 34, 4
local LBL_X = 1 + TP + 2
local ENCH_X = 1 + TP + LABEL_W + CG
local BIS_X = ENCH_X + ENCH_W + CG
local OBT_X = BIS_X + CELL_W + CG
local MORE_X = OBT_X + CELL_W + CG
local TEXT_W = CELL_W - BIG - 8
-- Simplified view (the site's): four columns of rows - BiS (enchant + item) in two on the left,
-- 2nd best (+ the alternatives' +N) in two on the right; no points or other extras.
local SCOL_W = math.floor((ICW - CG) / 2)
local SLABEL_W = 50
local S_ENCH_X = 1 + TP + SLABEL_W + CG
local S_BIS_X = S_ENCH_X + ENCH_W + CG
local S_BIS_W = SCOL_W - 1 - TP - S_BIS_X
local S_OBT_X = 1 + TP + SLABEL_W + CG
local S_OBT_W = SCOL_W - 2 - 2 * TP - SLABEL_W - MORE_W - 2 * CG
local S_MORE_X = S_OBT_X + S_OBT_W + CG

local LABEL = { head = "Head", neck = "Neck", shoulders = "Shoulders", back = "Back", chest = "Chest", wrist = "Wrist",
                hands = "Hands", waist = "Waist", legs = "Legs", feet = "Feet", ring = "Ring", trinket = "Trinket",
                twohand = "Two-Hand", mainhand = "Main Hand", offhand = "Off Hand", relic = "Relic" }
local LEFT = { "head", "neck", "shoulders", "back", "chest", "wrist", "twohand", "mainhand", "offhand" }
local RIGHT = { "hands", "waist", "legs", "feet", "ring", "trinket", "relic" }

local frame, scroll, content, center, farm, menu, catcher, exportFrame, pasteFrame, minimapButton
local top = {}

-- ---------------------------------------------------------------- small helpers
local function Text(parent, size, color, justify, layer)
    local fs = parent:CreateFontString(nil, layer or "OVERLAY")
    fs:SetFont(FONT, size or 12, "")
    fs:SetJustifyH(justify or "LEFT")
    fs:SetWordWrap(false)
    if color then fs:SetTextColor(Hex(color)) end
    return fs
end

local PLAIN = { bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 }
local function Paint(f, bg, border, alpha)
    if not f.SetBackdrop then return end
    f:SetBackdrop(PLAIN)
    if bg then local r, g, b = Hex(bg) f:SetBackdropColor(r, g, b, alpha or 1) else f:SetBackdropColor(0, 0, 0, 0) end
    if border then local r, g, b = Hex(border) f:SetBackdropBorderColor(r, g, b, 1) else f:SetBackdropBorderColor(0, 0, 0, 0) end
end
local function Border(f, hex) if f.SetBackdropBorderColor then local r, g, b = Hex(hex) f:SetBackdropBorderColor(r, g, b, 1) end end

local function Rect(parent, layer, hex, a, sub)
    local t = parent:CreateTexture(nil, layer or "ARTWORK", nil, sub or 0)
    local r, g, b = Hex(hex)
    t:SetColorTexture(r, g, b, a or 1)
    return t
end

-- tooltips: lines are text or { text, colour }
local function Tip(owner, title, lines, anchor)
    GameTooltip:SetOwner(owner, anchor or "ANCHOR_BOTTOM")
    GameTooltip:AddLine(title, 1, 1, 1)
    for _, l in ipairs(lines or {}) do
        if type(l) == "table" then
            local r, g, b = Hex(l[2] or C.dim)
            GameTooltip:AddLine(l[1], r, g, b, true)
        else
            GameTooltip:AddLine(l, 0.8, 0.8, 0.8, true)
        end
    end
    GameTooltip:Show()
end
local function HideTip() GameTooltip:Hide() end

-- a flat button like the site's (border lights up on hover); tip: function(self) -> title, lines
local function Flat(parent, label, w, h, color, tip)
    local b = CreateFrame("Button", nil, parent, BT)
    b:SetSize(w or 80, h or 22)
    Paint(b, C.panel2, C.line)
    b.text = Text(b, 12, color or C.accent, "CENTER")
    b.text:SetPoint("CENTER")
    b.text:SetText(label)
    b:SetScript("OnEnter", function(self)
        Border(self, C.accent)
        if tip then local t, l = tip(self) if t then Tip(self, t, l) end end
    end)
    b:SetScript("OnLeave", function(self) Border(self, self.border or C.line) HideTip() end)
    return b
end

-- pools of widgets that are redrawn often
local function Pool(make) return { list = {}, n = 0, make = make } end
local function Take(p)
    p.n = p.n + 1
    local w = p.list[p.n]
    if not w then w = p.make() p.list[p.n] = w end
    w:Show()
    return w
end
local function Release(p)
    for i = 1, #p.list do p.list[i]:Hide() end
    p.n = 0
end

-- ---------------------------------------------------------------- menus (class, spec, dungeon)
local function HideMenu()
    if menu then menu:Hide() end
    if catcher then catcher:Hide() end
end

-- entries: { { text =, checked =, func = } or { header = "Dungeons" } }
local function ShowMenu(anchor, entries)
    if not menu then
        catcher = CreateFrame("Button", nil, UIParent)
        catcher:SetAllPoints(UIParent)
        catcher:SetFrameStrata("FULLSCREEN")
        catcher:RegisterForClicks("AnyUp")
        catcher:SetScript("OnClick", HideMenu)
        menu = CreateFrame("Frame", nil, UIParent, BT)
        menu:SetFrameStrata("FULLSCREEN_DIALOG")
        Paint(menu, C.panel2, C.line)
        menu.buttons = {}
    end
    menu:SetScale(frame and frame:GetScale() or 1)
    local width = math.max(120, anchor:GetWidth() or 120)
    for i, e in ipairs(entries) do
        local b = menu.buttons[i]
        if not b then
            b = CreateFrame("Button", nil, menu)
            b:SetHeight(20)
            b.hi = Rect(b, "HIGHLIGHT", C.line, 1)
            b.hi:SetAllPoints()
            b.text = Text(b, 12, C.text)
            b.text:SetPoint("LEFT", 10, 0)
            b.icon = b:CreateTexture(nil, "ARTWORK")
            b.icon:SetSize(16, 16)
            b.icon:SetPoint("LEFT", 8, 0)
            b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
            menu.buttons[i] = b
        end
        -- an item entry: its icon before the name, its tooltip on hover
        b.icon:SetShown(e.icon ~= nil)
        if e.icon then b.icon:SetTexture(e.icon) end
        b.text:ClearAllPoints()
        b.text:SetPoint("LEFT", e.icon and 30 or 10, 0)
        if e.id then
            b:SetScript("OnEnter", function(self)
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                GameTooltip:SetHyperlink("item:" .. e.id)
                if e.tipLine then GameTooltip:AddLine(e.tipLine, 0.55, 0.57, 0.64) end
                GameTooltip:Show()
            end)
            b:SetScript("OnLeave", HideTip)
        else
            b:SetScript("OnEnter", nil)
            b:SetScript("OnLeave", nil)
        end
        b:SetPoint("TOPLEFT", 1, -4 - (i - 1) * 20)
        if e.header then
            b.text:SetFont(FONT, 10, "")
            b.text:SetText(e.header:upper())
            b.text:SetTextColor(Hex(C.faint))
            b:SetScript("OnClick", nil)
            b:EnableMouse(false)
        else
            b.text:SetFont(FONT, 12, "")
            b.text:SetText(e.text)
            b.text:SetTextColor(Hex(e.checked and C.accent or C.text))
            b:SetScript("OnClick", function() HideMenu() e.func() end)
            b:EnableMouse(true)
        end
        b:Show()
        width = math.max(width, (b.text:GetStringWidth() or 80) + 28 + (e.icon and 20 or 0))
    end
    for i = #entries + 1, #menu.buttons do menu.buttons[i]:Hide() end
    for i = 1, #entries do menu.buttons[i]:SetWidth(width - 2) end
    menu:SetSize(width, #entries * 20 + 8)
    menu:ClearAllPoints()
    menu:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -2)
    catcher:Show()
    menu:Show()
end

-- ---------------------------------------------------------------- items
-- the grid's state for the item hover: which slot model an icon belongs to, and its role
local function SlotLabel(slot)
    if slot == "relic" then return ns.Spec().r or "Relic" end
    return (LABEL[slot] or slot or ""):gsub("\n", " ")
end

-- the game tooltip, docked over the middle panel while it is in view (like the site on a wide
-- screen; on the side away from the mouse), else next to the item; then where it comes from
local function ItemTip(self)
    if not self.id then return end
    local docked = false
    if self.dock and center and scroll and center:IsVisible() then
        local ct, st = center:GetTop(), scroll:GetTop()
        if ct and st and ct <= st + 2 and ct - 120 >= (scroll:GetBottom() or 0) then docked = true end
    end
    if docked then
        GameTooltip:SetOwner(center, "ANCHOR_NONE")
        GameTooltip:ClearAllPoints()
        if self.side == "R" then GameTooltip:SetPoint("TOPRIGHT", center, "TOPRIGHT", 0, 0)
        else GameTooltip:SetPoint("TOPLEFT", center, "TOPLEFT", 0, 0) end
    else
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    end
    GameTooltip:SetHyperlink("item:" .. self.id)
    local V = UI.V
    local it = ns.Item(self.id)
    GameTooltip:AddLine(" ")
    if self.role then
        local rc = self.role == "BiS" and C.accent or (self.role == "2nd best" and C.ok or C.dim)
        local r, g, b = Hex(rc)
        GameTooltip:AddDoubleLine(self.role, SlotLabel(self.slot), r, g, b, 0.55, 0.57, 0.64)
    end
    local cov = ns.CoveredBy(self.id)
    if ns.IsOwned(self.id) then GameTooltip:AddLine("Collected: this character has it", Hex(C.ok))
    elseif cov then GameTooltip:AddLine("No upgrade: this character has " .. ns.Item(cov.id).name .. " (" .. cov.from .. "), which is better", Hex(C.dim))
    elseif V and V.worse[self.id] then GameTooltip:AddLine("No upgrade over what this character has", Hex(C.dim)) end
    if self.st then GameTooltip:AddLine("Forever Leveling BiS: " .. tostring(self.st) .. " points", Hex(C.accent)) end
    local pb, pn = ns.PickBonus(self.id)
    if pb > 0 then GameTooltip:AddLine("Ranked for " .. pn .. ": +" .. tostring(pb) .. " points there", Hex(C.hl)) end
    if ns.IsWished(self.id) then GameTooltip:AddLine(STAR .. " On your wish list", Hex(C.accent)) end
    if it.wf then GameTooltip:AddLine("Stats from Wowhead (newer than Forever Leveling BiS): " .. it.wf, Hex(C.accent)) end
    local m = V and self.slot and V.m[self.slot]
    if m and not m.custom then
        local picks = ns.GuidePicks(V.T, self.slot)
        if m.split then
            GameTooltip:AddLine("Guides disagree on this slot", Hex(C.accent))
            for _, g in ipairs(picks) do
                local names = {}
                for _, id in ipairs(g.ids) do
                    local x = ns.Item(id)
                    names[#names + 1] = Cc(QN[x.q] or QN[1], x.name) .. (id == self.id and " (this one)" or "")
                end
                GameTooltip:AddLine(g.label .. " BiS: " .. (#names > 0 and table.concat(names, ", ") or "none usable"), 0.85, 0.85, 0.85, true)
            end
            GameTooltip:AddLine("The list follows Forever Leveling BiS; the guides' picks are only shown here.", 0.55, 0.57, 0.64, true)
        elseif self.role == "BiS" then
            local with = {}
            for _, g in ipairs(picks) do if #g.ids > 0 then with[#with + 1] = g.label end end
            if #with > 0 then
                GameTooltip:AddLine(table.concat(with, " and ") .. (#with > 1 and " agree" or " agrees") .. " with this BiS.", 0.55, 0.57, 0.64, true)
            end
        end
    end
    if self.custom then GameTooltip:AddLine("Added to your Custom list on the website.", 0.55, 0.57, 0.64) end
    if self.slot == "twohand" then GameTooltip:AddLine("Two-hander: replaces main hand + off hand", Hex(C.accent)) end
    if self.enchId then
        local en = ns.Item(self.enchId)
        local ic = en.icon and ("|T" .. en.icon .. ":14:14:0:0:64:64:5:59:5:59|t ") or ""
        GameTooltip:AddLine("BiS enchant: " .. ic .. en.name, Hex(C.q2))
    end
    for _, l in ipairs(ns.SourceLines(self.id)) do
        local r, g, b = Hex(l[2] and SRC[l[2]] or C.dim)
        if not l[2] then r, g, b = 0.8, 0.8, 0.8 end
        GameTooltip:AddLine(l[1], r, g, b, true)
    end
    if it.pvp then GameTooltip:AddLine("PvP rank item (honor gear)", Hex(C.bad)) end
    GameTooltip:Show()
end

local function ItemClick(self)
    if not self.id then return end
    local link = ns.Item(self.id).link
    if not link then return end
    if IsModifiedClick and IsModifiedClick("CHATLINK") and ChatEdit_InsertLink then
        ChatEdit_InsertLink(link)
    elseif IsModifiedClick and IsModifiedClick("DRESSUP") and DressUpItemLink then
        DressUpItemLink(link)
    end
end

-- An item icon with the site's looks: quality border, points strip (alternatives), check
-- (collected), cyan pulse (highlighted source), accent glow (highlighted dungeon), faded
-- (ranked below what you have), 2H / seasonal / enchant badges, source tag below (alternatives).
local function NewIcon(parent, size, small)
    local b = CreateFrame("Button", nil, parent, BT)
    b:SetSize(size, size)
    b:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })   -- a thin quality border, like the site
    b:SetBackdropColor(0, 0, 0, 1)
    b:RegisterForClicks("LeftButtonUp")
    local inset = 1
    b.tex = b:CreateTexture(nil, "ARTWORK")
    b.tex:SetPoint("TOPLEFT", inset, -inset)
    b.tex:SetPoint("BOTTOMRIGHT", -inset, inset)
    b.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    -- the ring around the icon: green (collected), cyan pulsing (highlighted), accent (dungeon)
    b.ring = b:CreateTexture(nil, "BACKGROUND", nil, -8)
    b.ring:SetPoint("TOPLEFT", -3, 3)
    b.ring:SetPoint("BOTTOMRIGHT", 3, -3)
    b.ring:SetColorTexture(1, 1, 1, 1)
    b.ring:Hide()
    b.pulse = b.ring:CreateAnimationGroup()
    b.pulse:SetLooping("BOUNCE")
    local a = b.pulse:CreateAnimation("Alpha")
    a:SetFromAlpha(1)
    a:SetToAlpha(0.3)
    a:SetDuration(0.9)
    -- a short flash (an item picked in the Dungeons panel)
    b.flash = b:CreateTexture(nil, "BACKGROUND", nil, -7)
    b.flash:SetPoint("TOPLEFT", -4, 4)
    b.flash:SetPoint("BOTTOMRIGHT", 4, -4)
    b.flash:SetColorTexture(Hex(C.accent))
    b.flash:SetAlpha(0)
    b.flashAnim = b.flash:CreateAnimationGroup()
    for i = 1, 4 do
        local f = b.flashAnim:CreateAnimation("Alpha")
        f:SetOrder(i)
        f:SetFromAlpha(i % 2 == 1 and 0 or 1)
        f:SetToAlpha(i % 2 == 1 and 1 or 0)
        f:SetDuration(0.25)
    end
    b.check = b:CreateTexture(nil, "OVERLAY", nil, 3)
    b.check:SetTexture(CHECK)
    if small then
        b.check:SetSize(14, 14)
        b.check:SetPoint("CENTER", 0, 4)
        -- the points strip on the icon's bottom edge
        b.strip = Rect(b, "OVERLAY", "000000", 0.72, 1)
        b.strip:SetPoint("BOTTOMLEFT", 1, 1)
        b.strip:SetPoint("BOTTOMRIGHT", -1, 1)
        b.strip:SetHeight(10)
        b.pts = Text(b, 9, C.accent, "CENTER")
        b.pts:SetPoint("BOTTOMLEFT", 1, 1)
        b.pts:SetPoint("BOTTOMRIGHT", -1, 1)
        b.pts:SetHeight(10)
        -- the source tag under the icon, underlined in the source's colour
        b.tag = Text(b, 9, C.dim, "CENTER")
        b.tag:SetPoint("TOP", b, "BOTTOM", 0, -1)
        b.tag:SetWidth(size + 4)
        b.tagLine = Rect(b, "OVERLAY", C.line, 1)
        b.tagLine:SetHeight(2)
        b.tagLine:SetPoint("TOP", b.tag, "BOTTOM", 0, 0)
    else
        b.check:SetSize(20, 20)
        b.check:SetPoint("CENTER")
        -- the enchant to put on it (a small icon in the corner)
    end
    -- "2H" (two-handers) and "S" (seasonal) badges
    b.v2h = Rect(b, "OVERLAY", C.panel2, 1, 4)
    b.v2h:SetSize(14, 10)
    b.v2h:SetPoint("TOPLEFT", -3, 3)
    b.v2hText = Text(b, 8, C.accent, "CENTER")
    b.v2hText:SetPoint("CENTER", b.v2h, "CENTER", 0, 0)
    b.v2hText:SetText("2H")
    b.sea = Rect(b, "OVERLAY", SRC.seasonal, 1, 4)
    b.sea:SetSize(9, 10)
    b.sea:SetPoint("BOTTOMLEFT", -3, small and 9 or -3)
    b.seaText = Text(b, 8, "000000", "CENTER")
    b.seaText:SetPoint("CENTER", b.sea, "CENTER", 0, 0)
    b.seaText:SetText("S")
    -- on the wish list (the site's gold star, top right)
    b.wish = b:CreateTexture(nil, "OVERLAY", nil, 5)
    b.wish:SetTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcon_1")
    b.wish:SetSize(small and 11 or 13, small and 11 or 13)
    b.wish:SetPoint("TOPRIGHT", 4, 4)
    b.wish:Hide()
    b:SetScript("OnEnter", ItemTip)
    b:SetScript("OnLeave", HideTip)
    b:SetScript("OnClick", ItemClick)
    return b
end

-- Fills an icon. o: { role, slot, side, dock, worse, lit, hit, focus, custom }
local function FillIcon(b, e, o)
    local it = ns.Item(e.id)
    b.id, b.st, b.role, b.slot, b.side, b.dock, b.custom = e.id, (not e.custom) and e.st or nil, o.role, o.slot, o.side, o.dock, e.custom
    b.tex:SetTexture(it.icon)
    b:SetBackdropBorderColor(Hex(QB[it.q] or QB[1]))
    local owned = ns.IsOwned(e.id)
    local dimmed = (o.focus and not o.hit) and 0.2 or ((not owned and o.worse) and 0.28 or 1)
    b.tex:SetDesaturated(dimmed < 1)
    b.tex:SetVertexColor(owned and 0.55 or 1, owned and 0.55 or 1, owned and 0.55 or 1)
    b.tex:SetAlpha(dimmed)
    b.check:SetShown(owned)
    b.pulse:Stop()
    b.ring:SetAlpha(1)
    if o.focus and o.hit then
        b.ring:SetVertexColor(Hex(C.accent)) b.ring:Show()
    elseif o.lit then
        b.ring:SetVertexColor(Hex(C.hl)) b.ring:Show() b.pulse:Play()
    elseif owned then
        b.ring:SetVertexColor(Hex(C.ok)) b.ring:Show()
    else
        b.ring:Hide()
    end
    local seasonal = (ns.Src(e.id) or {}).sea ~= nil and not o.simple
    b.sea:SetShown(seasonal)
    b.seaText:SetShown(seasonal)
    b.wish:SetShown(ns.IsWished(e.id))
    local two = o.slot == "twohand" and not o.simple
    b.v2h:SetShown(two)
    b.v2hText:SetShown(two)
    if b.strip then
        local pts = b.st and tostring(b.st) or nil
        b.strip:SetShown(pts ~= nil)
        b.pts:SetText(pts or "")
        b.tag:SetText(ns.Tag(e.id))
        b.tag:SetAlpha(dimmed < 1 and 0.35 or 1)
        local tw = math.min((b.tag:GetStringWidth() or 0) + 2, SMALL + 4)
        b.tagLine:SetWidth(math.max(tw, 1))
        b.tagLine:SetColorTexture(Hex(SRC[ns.SrcKey(e.id)] or SRC.other))
        b.tagLine:SetShown(b.tag:GetText() ~= "")
    end
    b.enchId = o.ench
    b:Show()
end

-- ---------------------------------------------------------------- the lists' tiles
local function NewCell(parent, w)
    w = w or CELL_W
    local c = CreateFrame("Frame", nil, parent)
    c:SetSize(w, CELL_H)
    c.icon = NewIcon(c, BIG, false)
    c.icon:SetPoint("LEFT", 0, 0)
    -- the name and source answer the mouse too
    c.hit = CreateFrame("Button", nil, c)
    c.hit:SetPoint("TOPLEFT", c.icon, "TOPRIGHT", 0, 0)
    c.hit:SetPoint("BOTTOMRIGHT", c, "BOTTOMRIGHT", 0, 0)
    c.hit:RegisterForClicks("LeftButtonUp")
    c.hit:SetScript("OnEnter", function() local f = c.icon:GetScript("OnEnter") if f then f(c.icon) end end)
    c.hit:SetScript("OnLeave", HideTip)
    c.hit:SetScript("OnClick", function() ItemClick(c.icon) end)
    -- one line each, like the site: the name, then points and where it comes from
    c.name = Text(c, 12, C.text)
    c.name:SetWidth(w - BIG - 8)
    c.name:SetPoint("TOPLEFT", c.icon, "TOPRIGHT", 7, -3)
    c.src = Text(c, 10, C.dim)
    c.src:SetWidth(w - BIG - 8)
    c.src:SetPoint("TOPLEFT", c.name, "BOTTOMLEFT", 0, -3)
    c.empty = Text(c, 11, C.faint)
    c.empty:SetPoint("LEFT", 4, 0)
    return c
end

-- e: nil (nothing: "-"), { plus = true } (an empty spot of a Custom list) or an item
local function FillCell(c, e, o)
    if not e or not e.id then
        c.icon:Hide() c.name:Hide() c.src:Hide() c.hit:Hide()
        c.empty:SetText(e and e.plus and "empty spot" or "-")
        c.empty:Show()
        return
    end
    c.empty:Hide()
    FillIcon(c.icon, e, o)
    local it = ns.Item(e.id)
    local owned = ns.IsOwned(e.id)
    c.name:SetText(it.name)
    c.name:SetTextColor(Hex(QN[it.q] or QN[1]))
    local pts = (e.st and not e.custom and not o.simple) and Cc(C.accent, tostring(e.st)) .. "  " or ""
    local dot = Cc(SRC[ns.SrcKey(e.id)] or SRC.other, "\226\128\162") .. " "
    c.src:SetText(pts .. dot .. (it.src or ""))
    c.name:Show() c.src:Show() c.hit:Show()
    -- faded: ranked below what you have; with a dungeon highlighted: not from there
    local metaAlpha = 1
    if o.focus and not o.hit then metaAlpha = 0.3 elseif o.worse and not owned then metaAlpha = 0.35 end
    c.name:SetAlpha(metaAlpha)
    c.src:SetAlpha(metaAlpha)
end

-- the Ench. column's icon: the BiS enchant for the row's item; hover shows the enchant's item tooltip
local function NewEnch(parent)
    local b = CreateFrame("Button", nil, parent, BT)
    b:SetSize(ENCH_ICON, ENCH_ICON)
    b:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
    b:SetBackdropColor(0, 0, 0, 1)
    b:SetBackdropBorderColor(Hex(C.q2))
    b.tex = b:CreateTexture(nil, "ARTWORK")
    b.tex:SetPoint("TOPLEFT", 1, -1)
    b.tex:SetPoint("BOTTOMRIGHT", -1, 1)
    b.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    b:SetScript("OnEnter", function(self)
        if not self.id then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        local sp = ns.SpellOf(self.id)
        local ok = pcall(GameTooltip.SetHyperlink, GameTooltip, (sp and "spell:" .. sp or "item:" .. self.id))
        if not ok or GameTooltip:NumLines() == 0 then
            local en = ns.Item(self.id)
            GameTooltip:AddLine(en.name, Hex(C.q2))
            if sp then GameTooltip:AddLine("Enchanting (spell " .. sp .. ")", 0.8, 0.8, 0.8) end
        end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("BiS enchant for " .. (self.forName or "this item"), Hex(C.q2))
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", HideTip)
    b:SetScript("OnClick", function(self)
        if self.id and IsModifiedClick and IsModifiedClick("CHATLINK") then
            local sp = ns.SpellOf(self.id)
            local link
            if sp then link = GetSpellLink and GetSpellLink(sp) else link = select(2, GetItemInfo(self.id)) end
            if link and ChatEdit_InsertLink then ChatEdit_InsertLink(link) end
        end
    end)
    return b
end

-- ---------------------------------------------------------------- the alternatives pop-out
-- Like the site: a +N button on the slot's row; a click pops its alternatives out in a box
-- under the row (one slot at a time). A click elsewhere, Escape or scrolling closes it.
local pop, popCatcher
local function HidePop()
    if pop and pop:IsShown() then
        pop:Hide()
        if pop.owner then Border(pop.owner, pop.owner.border or C.line) pop.owner.text:SetText(pop.owner.label) end
        pop.owner = nil
    end
    if popCatcher then popCatcher:Hide() end
end
UI.HidePop = HidePop

local function ShowPop(btn)
    if pop and pop:IsShown() and pop.owner == btn then HidePop() return end
    HidePop()
    if not pop then
        popCatcher = CreateFrame("Button", nil, UIParent)
        popCatcher:SetAllPoints(UIParent)
        popCatcher:SetFrameStrata("FULLSCREEN")
        popCatcher:RegisterForClicks("AnyUp")
        popCatcher:SetScript("OnClick", HidePop)
        pop = CreateFrame("Frame", "WowForeverBiSAlts", UIParent, BT)
        pop:SetFrameStrata("FULLSCREEN_DIALOG")
        pop:EnableMouse(true)
        Paint(pop, C.panel, C.line)
        pop.head = Text(pop, 10, C.faint)
        pop.head:SetPoint("TOPLEFT", 8, -6)
        pop.icons = {}
        for k = 1, POP_MAX do pop.icons[k] = NewIcon(pop, SMALL, true) end
        pop:SetScript("OnHide", function() if popCatcher then popCatcher:Hide() end end)
        tinsert(UISpecialFrames, "WowForeverBiSAlts")
    end
    pop:SetScale(frame:GetScale() or 1)
    local list = btn.alts
    pop.head:SetText("ALTERNATIVES \194\183 " .. SlotLabel(btn.slot):upper())
    for k = 1, POP_MAX do
        local b, a = pop.icons[k], list[k]
        if a then
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", pop, "TOPLEFT", 8 + (k - 1) * (SMALL + ALT_GAP + 4), -22)
            FillIcon(b, a.e, a.o)
            b.dock = false
        else
            b:Hide()
        end
    end
    local n = math.min(#list, POP_MAX)
    pop:SetSize(math.max(160, 16 + n * (SMALL + ALT_GAP + 4) - ALT_GAP - 4), 22 + SMALL + 16)
    pop:ClearAllPoints()
    pop:SetPoint("TOPRIGHT", btn, "BOTTOMRIGHT", 0, -3)
    pop.owner = btn
    Border(btn, C.accent)
    btn.text:SetText("\226\136\146")
    popCatcher:Show()
    pop:Show()
end

local function NewMore(parent)
    local b = CreateFrame("Button", nil, parent, BT)
    b:SetSize(MORE_W, MORE_H)
    Paint(b, C.panel2, C.line)
    b.text = Text(b, 11, C.dim, "CENTER")
    b.text:SetPoint("CENTER", 0, 0)
    b.flash = b:CreateTexture(nil, "BACKGROUND", nil, -7)
    b.flash:SetPoint("TOPLEFT", -3, 3)
    b.flash:SetPoint("BOTTOMRIGHT", 3, -3)
    b.flash:SetColorTexture(Hex(C.accent))
    b.flash:SetAlpha(0)
    b.flashAnim = b.flash:CreateAnimationGroup()
    for i = 1, 4 do
        local f = b.flashAnim:CreateAnimation("Alpha")
        f:SetOrder(i)
        f:SetFromAlpha(i % 2 == 1 and 0 or 1)
        f:SetToAlpha(i % 2 == 1 and 1 or 0)
        f:SetDuration(0.25)
    end
    b:SetScript("OnEnter", function(self)
        Border(self, C.accent)
        Tip(self, "Alternatives", { self.tipLine or "" }, "ANCHOR_RIGHT")
    end)
    b:SetScript("OnLeave", function(self)
        if not (pop and pop.owner == self) then Border(self, self.border or C.line) end
        HideTip()
    end)
    b:SetScript("OnClick", ShowPop)
    return b
end

-- mode: nil (Detailed view: the whole row), "bis" / "obt" (Simplified view's halves)
local function NewTile(mode)
    local t = CreateFrame("Frame", nil, content, BT)
    Paint(t, C.panel, C.line)
    t.mode = mode
    local lw = mode and SLABEL_W or LABEL_W
    t:SetWidth(mode and SCOL_W or ICW)
    t:SetHeight(CELL_H + 2 * TP + 2)
    -- the slot's name and flags ("Guides disagree", "BiS hidden", "done", the weapon setup's total)
    t.lbl = CreateFrame("Frame", nil, t)
    t.lbl:SetPoint("TOPLEFT", LBL_X, -(TP + 1))
    t.lbl:SetPoint("BOTTOMLEFT", LBL_X, TP + 1)
    t.lbl:SetWidth(lw - 2)
    t.lbl:EnableMouse(true)
    t.lbl:SetScript("OnEnter", function(self)
        if self.tipTitle then Tip(self, self.tipTitle, self.tipLines, "ANCHOR_RIGHT") end
    end)
    t.lbl:SetScript("OnLeave", HideTip)
    t.label = Text(t.lbl, 10, C.dim)
    t.label:SetPoint("LEFT", 0, 0)
    t.label:SetWidth(lw - 2)
    t.label:SetWordWrap(true)
    t.label:SetSpacing(1)
    t.more = NewMore(t)
    if mode == "bis" then
        t.bis, t.ench = NewCell(t, S_BIS_W), NewEnch(t)
        t.bis:SetPoint("LEFT", t, "LEFT", S_BIS_X, 0)
        t.enchX = S_ENCH_X
    elseif mode == "obt" then
        t.obt = NewCell(t, S_OBT_W)
        t.obt:SetPoint("LEFT", t, "LEFT", S_OBT_X, 0)
        t.more:SetPoint("LEFT", t, "LEFT", S_MORE_X, 0)
    else
        t.bis, t.obt, t.ench = NewCell(t), NewCell(t), NewEnch(t)
        t.bis:SetPoint("LEFT", t, "LEFT", BIS_X, 0)
        t.obt:SetPoint("LEFT", t, "LEFT", OBT_X, 0)
        t.more:SetPoint("LEFT", t, "LEFT", MORE_X, 0)
        t.enchX = ENCH_X
    end
    return t
end

-- the flags under the slot's name; returns the label text and the tooltip lines
local function Flags(V, m, setup)
    local parts, tips = {}, {}
    if setup then
        parts[#parts + 1] = setup.best and Cc(C.ok, STAR .. setup.text) or Cc(C.faint, setup.text)
        tips[#tips + 1] = { setup.tip, C.dim }
    end
    local g = ns.GuideFlag(V.T, m.slot, m)
    if g then
        parts[#parts + 1] = Cc(C.accent, g.text)
        for _, l in ipairs(g.lines) do tips[#tips + 1] = { l, C.accent } end
        tips[#tips + 1] = { "Changed on the website (click the flag there).", C.faint }
    end
    if #m.trueTop > 0 then
        parts[#parts + 1] = Cc(C.bad, "BiS hidden")
        local names = {}
        for _, e in ipairs(m.trueTop) do names[#names + 1] = ns.Item(e.id).name end
        tips[#tips + 1] = { "Hidden by the filters: " .. table.concat(names, ", "), C.bad }
    end
    if m.ownCount > 0 and m.better == 0 and m.ownCount >= m.n then
        parts[#parts + 1] = Cc(C.ok, "|T" .. CHECK .. ":10:10:0:0|t done")
        tips[#tips + 1] = { "This character has the best item(s) for this slot.", C.ok }
    end
    return parts, tips
end

-- Draws one row: a slot's row r (rings and trinkets have two). The first row of a slot carries
-- its flags and the +N alternatives. Returns its height.
local function FillTile(t, V, slot, r, side, y, x)
    local T, focus = V.T, UI.focus
    local m = V.m[slot]
    m.slot = slot
    local row = m.rows[r] or {}
    local label = SlotLabel(slot)
    if (ns.PER[slot] or 1) > 1 then label = label .. " " .. r end
    local h = CELL_H + 2 * TP + 2
    t:ClearAllPoints()
    t:SetPoint("TOPLEFT", content, "TOPLEFT", x, -y)
    -- which items show, and does the highlighted dungeon have one of them?
    local hasHit = false
    local simple = t.mode ~= nil
    local function O(e, role)
        local hit = focus and e and e.id and ns.Hits(V, e.id, focus) or false
        if hit then hasHit = true end
        return { role = role, slot = slot, side = side, dock = true, simple = simple, worse = e and e.id and m.worse[e.id],
                 lit = e and e.id and m.lit[e.id], hit = hit, focus = focus ~= nil,
                 ench = e and e.id and T.en and T.en[e.id] }
    end
    UI.byId = UI.byId or {}
    local function Track(b, id) if id then UI.byId[id] = UI.byId[id] or {} table.insert(UI.byId[id], b) end end
    if t.bis then
        FillCell(t.bis, row.bis, O(row.bis, "BiS"))
        if row.bis and row.bis.id then Track(t.bis.icon, row.bis.id) end
    end
    if t.obt then
        FillCell(t.obt, row.obt, O(row.obt, "2nd best"))
        if row.obt and row.obt.id then Track(t.obt.icon, row.obt.id) end
    end
    -- the row's enchant: the one for its BiS (or, with no BiS, its 2nd best)
    local src = (row.bis and row.bis.id) and row.bis or row.obt
    local eid = src and src.id and T.en and T.en[src.id]
    local eb = t.ench
    if eb then
        eb.id, eb.forName = eid, eid and ns.Item(src.id).name
        if eid then
            eb.tex:SetTexture(ns.Item(eid).icon)
            eb:ClearAllPoints()
            eb:SetPoint("LEFT", t, "LEFT", t.enchX + math.floor((ENCH_W - ENCH_ICON) / 2), 0)
            eb:Show()
        else
            eb:Hide()
        end
    end
    -- +N: the slot's alternatives (on its first row), lit like the site when one of them is
    -- from the highlighted dungeon (accent) or a highlighted source (cyan)
    local mb = t.more
    local alts, anyHit, anyLit = {}, false, false
    if r == 1 and t.mode ~= "bis" then
        for _, e in ipairs(m.alts) do
            if e.id and #alts < POP_MAX then -- (an empty spot of a Custom list is not an alternative)
                local o = O(e, "Alt " .. (#alts + 1))
                if o.hit then anyHit = true end
                if o.lit then anyLit = true end
                alts[#alts + 1] = { e = e, o = o }
                Track(mb, e.id)
            end
        end
    end
    mb.alts, mb.slot = alts, slot
    if #alts > 0 then
        mb.label = "+" .. #alts
        mb.text:SetText(mb.label)
        mb.border = anyHit and C.accent or (anyLit and C.hl or nil)
        mb.text:SetTextColor(Hex(mb.border or C.dim))
        Border(mb, mb.border or C.line)
        mb.tipLine = "The next " .. #alts .. " after the 2nd best, in the order Forever Leveling BiS ranks them. Click to show them."
        mb:Show()
    else
        mb:Hide()
    end
    -- the label and flags (on the slot's first row)
    local setup = (r == 1) and ((slot == "twohand" and ns.SetupFlag(T, "twohand")) or (slot == "mainhand" and ns.SetupFlag(T, "weapons"))) or nil
    local parts, tips = {}, {}
    if r == 1 and not simple then parts, tips = Flags(V, m, setup) end
    local text = label
    if #parts > 0 then text = text .. "\n" .. table.concat(parts, "\n") end
    t.label:SetText(text)
    t.lbl.tipTitle = #tips > 0 and SlotLabel(slot) or nil
    t.lbl.tipLines = tips
    -- a dungeon highlighted: its rows stand out, the others step back
    if focus then
        Border(t, (hasHit or anyHit) and C.accent or C.line)
        t:SetAlpha((hasHit or anyHit) and 1 or 0.5)
    else
        Border(t, C.line)
        t:SetAlpha(1)
    end
    t:SetHeight(h)
    t:Show()
    return h
end

-- ---------------------------------------------------------------- the middle panel
local function CreateCenter()
    center = CreateFrame("Frame", nil, content, BT)
    Paint(center, C.panel, C.line)
    center:SetWidth(CENTER_W)
    center.info = CreateFrame("Frame", nil, center, BT)
    Paint(center.info, C.panel2)
    center.info:SetPoint("TOPLEFT", 8, -8)
    center.info:SetPoint("TOPRIGHT", -8, -8)
    center.lines = {}
    center.web = CreateFrame("Frame", nil, center)
    center.web:SetPoint("TOPLEFT", center.info, "BOTTOMLEFT", 0, -10)
    center.web:SetPoint("TOPRIGHT", center.info, "BOTTOMRIGHT", 0, -10)
    local w = center.web
    w.head = Text(w, 10, C.faint)
    w.head:SetPoint("TOPLEFT", 0, 0)
    w.head:SetText("FROM THE WEBSITE")
    w.when = Text(w, 11, C.text)
    w.when:SetPoint("TOPLEFT", w.head, "BOTTOMLEFT", 0, -5)
    w.when:SetWidth(CENTER_W - 16)
    w.when:SetWordWrap(true)
    w.summary = Text(w, 11, C.dim)
    w.summary:SetPoint("TOPLEFT", w.when, "BOTTOMLEFT", 0, -3)
    w.summary:SetWidth(CENTER_W - 16)
    w.summary:SetWordWrap(true)
    w.how = Text(w, 10, C.faint)
    w.how:SetPoint("TOPLEFT", w.summary, "BOTTOMLEFT", 0, -4)
    w.how:SetWidth(CENTER_W - 16)
    w.how:SetWordWrap(true)
    w.how:SetText("Filters, Custom lists, guide picks and PvP Rank Items are made on the site; Paste from website brings them here. Switch between your saved filters in the row under the title.")
    w.copy = Flat(w, "Copy for website", CENTER_W - 16, 22, C.accent, function()
        return "Copy for website", { "A code with this character's items: the ones it has now are marked on the site, the ones it no longer has are unmarked. Items it never had are left as they are. On the site: paste it into Insert from addon, then OK." }
    end)
    w.copy:SetPoint("TOPLEFT", w.how, "BOTTOMLEFT", 0, -8)
    w.copy:SetScript("OnClick", function() UI.ShowExport() end)
    w.paste = Flat(w, "Paste from website", CENTER_W - 16, 22, C.accent, function()
        return "Paste from website", { "On the site click Copy to addon, then paste the code here: this window then shows the site's view (source filters, Custom list, guide picks, PvP Rank Items, saved filters)." }
    end)
    w.paste:SetPoint("TOPLEFT", w.copy, "BOTTOMLEFT", 0, -5)
    w.paste:SetScript("OnClick", function() UI.ShowPaste() end)
    w.ver = Text(w, 10, C.faint)
    w.ver:SetPoint("TOPLEFT", w.paste, "BOTTOMLEFT", 0, -8)
    w.ver:SetWidth(CENTER_W - 16)
    w.ver:SetWordWrap(true)
    w.credit = Text(w, 10, C.faint)
    w.credit:SetPoint("TOPLEFT", w.ver, "BOTTOMLEFT", 0, -3)
    w.credit:SetWidth(CENTER_W - 16)
    w.credit:SetWordWrap(true)
    w.credit:SetText("Lists: the Forever Leveling BiS addon by Thunder.")
    -- the hit bar (like the site's): the whole bar is the hit cap; inside it the BiS row's hit
    -- (darker grey) and the collected items' hit (lighter grey) on top
    local hb = CreateFrame("Frame", nil, center)
    hb:SetSize(CENTER_W - 16, 16)
    hb:SetPoint("TOPLEFT", center.web, "BOTTOMLEFT", 0, -10)
    hb:EnableMouse(true)
    hb.label = Text(hb, 12, C.dim)
    hb.label:SetPoint("LEFT", 0, 0)
    hb.label:SetText("Hit")
    hb.num = Text(hb, 11, C.text)
    hb.num:SetPoint("RIGHT", 0, 0)
    hb.track = CreateFrame("Frame", nil, hb, BT)
    Paint(hb.track, "2a2e38", "4a5060")
    hb.track:SetHeight(9)
    hb.track:SetPoint("LEFT", hb.label, "RIGHT", 8, 0)
    hb.track:SetPoint("RIGHT", hb.num, "LEFT", -8, 0)
    hb.bis = Rect(hb.track, "ARTWORK", "6d7383", 1)
    hb.bis:SetPoint("TOPLEFT", 1, -1)
    hb.bis:SetPoint("BOTTOMLEFT", 1, 1)
    hb.got = Rect(hb.track, "OVERLAY", "c4c8d2", 1)
    hb.got:SetPoint("TOPLEFT", 1, -1)
    hb.got:SetPoint("BOTTOMLEFT", 1, 1)
    hb:SetScript("OnEnter", function(self) if self.tip then Tip(self, "Hit", self.tip) end end)
    hb:SetScript("OnLeave", HideTip)
    center.hb = hb
end

-- returns the hit bar's height (0 when the tier has no hit cap)
local function FillHitBar(V)
    local hb, x = center.hb, ns.HitBar(V)
    if not x then hb:Hide() return 0 end
    local function F(v) return (math.floor(v * 10 + 0.5) / 10) .. "%" end
    hb.num:SetText(Cc("c4c8d2", F(x.got)) .. Cc(C.dim, " / ") .. Cc("6d7383", F(x.bis)) .. Cc(C.dim, " / ") .. Cc("ffffff", F(x.cap)))
    local tw = (CENTER_W - 16) - ((hb.label:GetStringWidth() or 20) + 8) - ((hb.num:GetStringWidth() or 90) + 8) - 2
    local function W(v) return math.max(0.01, tw * math.min(1, v / x.cap)) end
    hb.bis:SetWidth(W(x.bis)) hb.bis:SetShown(x.bis > 0)
    hb.got:SetWidth(W(x.got)) hb.got:SetShown(x.got > 0)
    hb.tip = { string.format("Hit cap %s (whole bar). Your BiS list as filtered gives %.1f%%, your collected items %.1f%% (both with %s from talents and any hit from set bonuses).",
        F(x.cap), x.bis, x.got, F(x.tl)) }
    hb:Show()
    return 16 + 10
end

-- ---------------------------------------------------------------- the wish list (middle panel)
-- The website's wish list (the star on an item there; Paste from website brings it): folded by
-- default, a click on its head opens it (remembered: db.wishOpen). Open: by where it drops, the
-- place with the most still to get first; each item with its slot, points, boss and drop chance.
local wishRows, wishHeads
local WISH_ROW = 30
local function NewWishRow()
    local r = CreateFrame("Button", nil, center.wish)
    r:SetSize(CENTER_W - 16, WISH_ROW)
    r:RegisterForClicks("LeftButtonUp")
    r.hi = Rect(r, "HIGHLIGHT", C.panel2, 1)
    r.hi:SetAllPoints()
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(22, 22)
    r.icon:SetPoint("LEFT", 2, 0)
    r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    r.name = Text(r, 11)
    r.name:SetPoint("TOPLEFT", r.icon, "TOPRIGHT", 6, -1)
    r.name:SetPoint("RIGHT", -34, 0)
    r.strike = Rect(r, "OVERLAY", C.dim, 0.9)
    r.strike:SetHeight(1)
    r.strike:SetPoint("LEFT", r.name, "LEFT", 0, 0)
    r.sub = Text(r, 10, C.dim)
    r.sub:SetPoint("TOPLEFT", r.name, "BOTTOMLEFT", 0, -2)
    r.sub:SetPoint("RIGHT", -34, 0)
    r.chance = Text(r, 10, C.dim, "RIGHT")
    r.chance:SetPoint("RIGHT", -2, 0)
    r:SetScript("OnEnter", function(self) ItemTip(self) end)
    r:SetScript("OnLeave", HideTip)
    -- a click shows the item in the lists (Shift / Ctrl: link / try on)
    r:SetScript("OnClick", function(self)
        if IsModifiedClick and (IsModifiedClick("CHATLINK") or IsModifiedClick("DRESSUP")) then ItemClick(self) return end
        if scroll then scroll:SetVerticalScroll(0) end
        for _, b in ipairs((UI.byId or {})[self.id] or {}) do
            if b:IsVisible() then b.flashAnim:Stop() b.flashAnim:Play() end
        end
    end)
    return r
end
local function NewWishHead()
    local fs = Text(center.wish, 11, C.text)
    fs:SetWidth(CENTER_W - 16)
    return fs
end

local function CreateWish()
    local w = CreateFrame("Frame", nil, center)
    w:SetWidth(CENTER_W - 16)
    center.wish = w
    local head = CreateFrame("Button", nil, w)
    head:SetSize(CENTER_W - 16, 20)
    head:SetPoint("TOPLEFT", 0, 0)
    head.text = Text(head, 12, C.text)
    head.text:SetPoint("LEFT", 0, 0)
    head.count = Text(head, 10, C.dim, "RIGHT")
    head.count:SetPoint("RIGHT", 0, 0)
    head:SetScript("OnClick", function() ns.db.wishOpen = not ns.db.wishOpen or nil UI.Refresh() end)
    head:SetScript("OnEnter", function(self)
        Tip(self, "Wish list", { "The items you want to go for, by where they drop. Star an item on the website; Copy to addon and Paste from website bring the list here.",
                                 { "Click: open or fold it.", C.faint } })
    end)
    head:SetScript("OnLeave", HideTip)
    w.head = head
    w.none = Text(w, 10, C.faint)
    w.none:SetWidth(CENTER_W - 16)
    w.none:SetWordWrap(true)
    wishRows, wishHeads = Pool(NewWishRow), Pool(NewWishHead)
end

-- returns the section's height
local function FillWish(V)
    Release(wishRows) Release(wishHeads)
    local w = center.wish
    local groups, togo, got = ns.WishGroups(V.T)
    local open = ns.db.wishOpen == true
    w.head.text:SetText(Cc(C.faint, open and "- " or "+ ") .. STAR .. " Wish list")
    w.head.count:SetText((togo + got > 0) and (togo .. " to go" .. (got > 0 and (" \194\183 " .. got .. " collected") or "")) or "")
    local y = 22
    if not open then w.none:Hide() w:SetHeight(y) return y end
    if #groups == 0 then
        w.none:SetText("Nothing on the wish list yet. On the website, hover an item and click the star in its top-right corner; then Copy to addon and Paste from website.")
        w.none:ClearAllPoints()
        w.none:SetPoint("TOPLEFT", 0, -y)
        w.none:Show()
        y = y + (w.none:GetStringHeight() or 40) + 4
        w:SetHeight(y)
        return y
    end
    w.none:Hide()
    for _, g in ipairs(groups) do
        local fs = Take(wishHeads)
        fs:ClearAllPoints()
        fs:SetPoint("TOPLEFT", w, "TOPLEFT", 0, -(y + 4))
        fs:SetText(g.name .. "  " .. Cc(C.dim, g.left .. " to go"))
        y = y + 20
        for _, x in ipairs(g.rows) do
            local r = Take(wishRows)
            local it = ns.Item(x.id)
            r.id, r.slot, r.role, r.dock, r.st = x.id, x.slot, nil, false, x.st
            r.icon:SetTexture(it.icon)
            r.name:SetText(it.name .. (x.st and ("  " .. Cc(C.accent, tostring(x.st))) or ""))
            r.name:SetTextColor(Hex(QN[it.q] or QN[1]))
            local sub = {}
            if x.slot then sub[#sub + 1] = SlotLabel(x.slot) end
            if x.tier then sub[#sub + 1] = x.tier end
            if x.boss then sub[#sub + 1] = x.boss elseif not (ns.Src(x.id) or {}).i then sub[#sub + 1] = it.src or "" end
            r.sub:SetText(table.concat(sub, " \194\183 "))
            r.chance:SetText(x.x and string.format("%.1f%%", x.x) or "")
            r:SetAlpha(x.owned and 0.45 or 1)
            r.strike:SetWidth(math.max(1, math.min(r.name:GetStringWidth() or 0, CENTER_W - 60)))
            r.strike:SetShown(x.owned)
            r:ClearAllPoints()
            r:SetPoint("TOPLEFT", w, "TOPLEFT", 0, -y)
            y = y + WISH_ROW
        end
        y = y + 4
    end
    w:SetHeight(y)
    return y
end

local function InfoLine(i)
    local l = center.lines[i]
    if not l then
        l = Text(center.info, 11, C.faint)
        l:SetWidth(CENTER_W - 16 - 14)
        l:SetWordWrap(true)
        center.lines[i] = l
    end
    return l
end

-- returns the panel's height
local function FillCenter(V)
    local T, view = V.T, ns.View(V.T)
    local L = {}
    if view.customOn then L[#L + 1] = Cc(C.accent, "Custom BiS list") .. Cc(C.dim, " - from the website") end
    L[#L + 1] = Cc(C.faint, "- ") .. Cc(C.text, "Hover") .. Cc(C.faint, " an item: its tooltip appears here")
    L[#L + 1] = Cc(C.faint, "- ") .. Cc(C.text, "Shift-click") .. Cc(C.faint, ": link it in chat; ") .. Cc(C.text, "Ctrl-click") .. Cc(C.faint, ": try it on")
    L[#L + 1] = Cc(C.faint, "- ") .. Cc(C.text, "Checks") .. Cc(C.faint, ": items this character has (worn, bags, bank)")
    L[#L + 1] = Cc(C.faint, "- ") .. STAR .. Cc(C.faint, ": on your wish list (starred on the website)")
    if V.prog.tot > 0 then
        L[#L + 1] = Cc(C.dim, "BiS points: ") .. Cc(C.text, string.format("%.1f", V.prog.tot))
            .. Cc(C.dim, " \194\183 collected ") .. Cc(C.text, string.format("%.1f", V.prog.got))
    end
    if not view.customOn then
        local hit = ns.Hit(T)
        local s = Cc(C.faint, "Ranked by Forever Leveling BiS")
        if hit then
            s = s .. Cc(C.faint, " \194\183 Hit ") .. Cc(C.text, tostring(hit.t) .. "%") .. Cc(C.faint, " of " .. tostring(hit.c) .. "%"
                .. (hit.t >= hit.c and " (capped)" or ""))
        end
        L[#L + 1] = s
    end
    local y = 7
    for i, s in ipairs(L) do
        local l = InfoLine(i)
        l:ClearAllPoints()
        l:SetPoint("TOPLEFT", center.info, "TOPLEFT", 9, -y)
        l:SetText(s)
        l:Show()
        y = y + (l:GetStringHeight() or 13) + 3
    end
    for i = #L + 1, #center.lines do center.lines[i]:Hide() end
    center.info:SetHeight(y + 5)
    local w = center.web
    if ns.db.siteAt then
        w.when:SetText(Cc(C.dim, "Settings of ") .. ns.db.siteAt)
        local sum = ns.ViewSummary(T)
        w.summary:SetText(sum ~= "" and (sum:gsub(", ", " \194\183 ")) or "Full list (no filters).")
    else
        w.when:SetText(Cc(C.dim, "No settings yet."))
        w.summary:SetText("On the site click Copy to addon, then Paste from website here.")
    end
    w.ver:SetText("Version: " .. (ns.SHOWN_VERSION or ns.VERSION))
    local wh = 10 + 5 + (w.when:GetStringHeight() or 13) + 3 + (w.summary:GetStringHeight() or 13) + 4
        + (w.how:GetStringHeight() or 26) + 8 + 22 + 5 + 22 + 8 + (w.ver:GetStringHeight() or 13) + 3 + (w.credit:GetStringHeight() or 13)
    w:SetHeight(wh)
    local hy = 8 + y + 5 + 10 + wh
    hy = hy + FillHitBar(V)
    center.wish:ClearAllPoints()
    center.wish:SetPoint("TOPLEFT", center, "TOPLEFT", 8, -hy)
    local h = hy + FillWish(V) + 10
    center:SetHeight(h)
    return h
end

-- ---------------------------------------------------------------- the Dungeons panel
local FARM_ROW_MIN, FARM_GAP, OTHER_W, MINI = 250, 6, 300, 19
local farmRows, minis, bosses, loots

local function SetFocus(f)
    UI.focus = f
    UI.Refresh()
end

local function NewMini()
    local b = CreateFrame("Button", nil, farm, BT)
    b:SetSize(MINI, MINI)
    b:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
    b:SetBackdropColor(0, 0, 0, 1)
    b:RegisterForClicks("LeftButtonUp")
    b.tex = b:CreateTexture(nil, "ARTWORK")
    b.tex:SetPoint("TOPLEFT", 1, -1)
    b.tex:SetPoint("BOTTOMRIGHT", -1, 1)
    b.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    b:SetScript("OnEnter", ItemTip)
    b:SetScript("OnLeave", HideTip)
    b:SetScript("OnClick", function(self)
        if IsModifiedClick and (IsModifiedClick("CHATLINK") or IsModifiedClick("DRESSUP")) then ItemClick(self)
        elseif self.key then SetFocus(self.key) end
    end)
    return b
end

local function NewFarmRow()
    local r = CreateFrame("Button", nil, farm, BT)
    Paint(r, C.panel2, C.line)
    r:RegisterForClicks("LeftButtonUp")
    r.name = Text(r, 12, C.text)
    r.name:SetPoint("TOPLEFT", 8, -6)
    r.counts = Text(r, 11, C.dim, "RIGHT")
    r.counts:SetPoint("TOPRIGHT", -8, -6)
    r:SetScript("OnEnter", function(self) Border(self, C.faint) end)
    r:SetScript("OnLeave", function(self) Border(self, C.line) end)
    r:SetScript("OnClick", function(self) if self.key then SetFocus(self.key) end end)
    return r
end

local function NewBoss()
    local b = CreateFrame("Frame", nil, farm)
    b.head = Text(b, 12, C.text)
    b.head:SetPoint("TOPLEFT", 0, 0)
    b.line = Rect(b, "ARTWORK", C.line, 1)
    b.line:SetHeight(1)
    b.line:SetPoint("TOPLEFT", 0, -17)
    b.line:SetPoint("TOPRIGHT", 0, -17)
    return b
end

local function NewLoot()
    local r = CreateFrame("Button", nil, farm)
    r:SetHeight(30)
    r:RegisterForClicks("LeftButtonUp")
    r.hi = Rect(r, "HIGHLIGHT", C.panel2, 1)
    r.hi:SetAllPoints()
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(24, 24)
    r.icon:SetPoint("LEFT", 2, 0)
    r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    r.name = Text(r, 12)
    r.name:SetPoint("TOPLEFT", r.icon, "TOPRIGHT", 7, 1)
    r.name:SetPoint("RIGHT", -48, 0)
    r.strike = Rect(r, "OVERLAY", C.dim, 0.9)
    r.strike:SetHeight(1)
    r.strike:SetPoint("LEFT", r.name, "LEFT", 0, 0)
    r.tagBg = Rect(r, "ARTWORK", C.accent, 1)
    r.tagBg:SetHeight(11)
    r.tagBg:SetPoint("BOTTOMLEFT", r.icon, "BOTTOMRIGHT", 7, 0)
    r.tag = Text(r, 9, "000000", "CENTER")
    r.tag:SetPoint("CENTER", r.tagBg, "CENTER", 0, 0)
    r.sub = Text(r, 10, C.dim)
    r.sub:SetPoint("LEFT", r.tagBg, "RIGHT", 4, 0)
    r.sub:SetPoint("RIGHT", -48, 0)
    r.chance = Text(r, 11, C.dim, "RIGHT")
    r.chance:SetPoint("RIGHT", -4, 0)
    r:SetScript("OnEnter", function(self) ItemTip(self) end)
    r:SetScript("OnLeave", HideTip)
    -- a click shows the item in the lists above (Shift / Ctrl: link / try on)
    r:SetScript("OnClick", function(self)
        if IsModifiedClick and (IsModifiedClick("CHATLINK") or IsModifiedClick("DRESSUP")) then ItemClick(self) return end
        if scroll then scroll:SetVerticalScroll(0) end
        for _, b in ipairs((UI.byId or {})[self.id] or {}) do
            if b:IsVisible() then b.flashAnim:Stop() b.flashAnim:Play() end
        end
    end)
    return r
end

local function RoleTag(r, role)
    local bg, fg, txt = C.panel, C.dim, role
    if role == "BiS" then bg, fg = C.accent, "000000"
    elseif role == "2nd best" then bg, fg = C.okdark, C.okpale end
    r.tagBg:SetColorTexture(Hex(bg))
    r.tag:SetTextColor(Hex(fg))
    r.tag:SetText(txt)
    r.tagBg:SetWidth((r.tag:GetStringWidth() or 20) + 8)
end

-- one row of the overview: a dungeon or another source, with its counts and items; returns its height
local function FillFarmRow(r, row, w)
    r.key = row.key
    local name = row.name
    if row.type then name = Cc(SRC[row.type] or SRC.other, "\226\128\162") .. " " .. name end
    r.name:SetText(name)
    local parts = {}
    if row.nb > 0 then parts[#parts + 1] = Cc(C.accent, row.nb .. " BiS") end
    if row.no > 0 then parts[#parts + 1] = row.no .. " 2nd" end
    if row.na > 0 then parts[#parts + 1] = row.na .. " alt" end
    r.counts:SetText(table.concat(parts, " "))
    r.name:SetWidth(w - 16 - (r.counts:GetStringWidth() or 40) - 6)
    r:SetWidth(w)
    local perLine = math.max(1, math.floor((w - 16 + 3) / (MINI + 3)))
    for i, x in ipairs(row.icons) do
        local b = Take(minis)
        local it = ns.Item(x.id)
        b.id, b.role, b.slot, b.key, b.dock = x.id, x.role, x.slot, row.key, false
        b.st = nil
        b.tex:SetTexture(it.icon)
        b:SetBackdropBorderColor(Hex(x.role == "BiS" and C.accent or (x.role == "2nd best" and C.ok or C.line)))
        b.tex:SetAlpha(ns.IsOwned(x.id) and 0.45 or 1)
        local li, col = math.floor((i - 1) / perLine), (i - 1) % perLine
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", r, "TOPLEFT", 8 + col * (MINI + 3), -24 - li * (MINI + 3))
        b:SetFrameLevel(r:GetFrameLevel() + 2)
    end
    local nl = math.max(1, math.ceil(#row.icons / perLine))
    return 24 + nl * (MINI + 3) + 5
end

-- rows in a grid of `cols` columns from (x, y), width w; returns the height used
local function FarmGrid(rows, x, y, w, minW)
    if #rows == 0 then return 0 end
    local cols = math.max(1, math.floor((w + FARM_GAP) / (minW + FARM_GAP)))
    local cw = (w - (cols - 1) * FARM_GAP) / cols
    local used, i = 0, 1
    while i <= #rows do
        local lineH, made = 0, {}
        for c = 1, cols do
            local row = rows[i]
            if not row then break end
            local r = Take(farmRows)
            r:SetFrameLevel(farm:GetFrameLevel() + 3) -- above the Other sources box
            local h = FillFarmRow(r, row, cw)
            r:ClearAllPoints()
            r:SetPoint("TOPLEFT", farm, "TOPLEFT", x + (c - 1) * (cw + FARM_GAP), -(y + used))
            made[#made + 1] = r
            lineH = math.max(lineH, h)
            i = i + 1
        end
        for _, r in ipairs(made) do r:SetHeight(lineH) end
        used = used + lineH + FARM_GAP
    end
    return used - FARM_GAP
end

local function CreateFarm()
    farm = CreateFrame("Frame", nil, content, BT)
    Paint(farm, C.panel, C.line)
    farm:SetWidth(CW)
    farmRows, minis, bosses, loots = Pool(NewFarmRow), Pool(NewMini), Pool(NewBoss), Pool(NewLoot)
    farm.mainHead = Text(farm, 10, C.faint)
    farm.mainHead:SetText("DUNGEONS")
    farm.other = CreateFrame("Frame", nil, farm, BT)
    Paint(farm.other, C.panel2, C.line)
    farm.otherHead = Text(farm.other, 10, C.faint)
    farm.otherHead:SetPoint("TOPLEFT", 9, -8)
    farm.otherHead:SetText("OTHER SOURCES")
    farm.none = Text(farm, 11, C.faint)
    farm.altToggle = CreateFrame("Button", nil, farm)
    farm.altToggle:SetSize(200, 18)
    farm.altToggle.text = Text(farm.altToggle, 11, C.dim)
    farm.altToggle.text:SetPoint("LEFT", 0, 0)
    farm.altToggle:SetScript("OnClick", function() UI.altOpen = not UI.altOpen UI.Refresh() end)
    farm.otherToggle = CreateFrame("Button", nil, farm.other)
    farm.otherToggle:SetSize(200, 18)
    farm.otherToggle.text = Text(farm.otherToggle, 11, C.dim)
    farm.otherToggle.text:SetPoint("LEFT", 0, 0)
    farm.otherToggle:SetScript("OnClick", function() UI.otherOpen = not UI.otherOpen UI.Refresh() end)
    -- with a dungeon highlighted: its name, Clear, what is still needed, its bosses
    farm.title = Text(farm, 11, C.faint)
    farm.clear = Flat(farm, "Clear  x", 70, 20, "000000")
    Paint(farm.clear, C.accent, C.accent)
    farm.clear.border = C.accent
    farm.clear:SetScript("OnClick", function() SetFocus(nil) end)
    farm.need = Text(farm, 11, C.faint)
end

-- returns the panel's height
local function FillFarm(V)
    Release(farmRows) Release(minis) Release(bosses) Release(loots)
    local inner = CW - 24
    local f = UI.focus
    local hide = function(...) for _, x in ipairs({ ... }) do x:Hide() end end
    if not f then
        hide(farm.title, farm.clear, farm.need)
        local ov = ns.FarmOverview(V)
        local mainW = inner - OTHER_W - 14
        farm.mainHead:ClearAllPoints()
        farm.mainHead:SetPoint("TOPLEFT", 12, -10)
        farm.mainHead:Show()
        local y = 28
        local h = FarmGrid(ov.main, 12, y, mainW, FARM_ROW_MIN)
        if h == 0 then
            farm.none:ClearAllPoints()
            farm.none:SetPoint("TOPLEFT", 12, -y)
            farm.none:SetText("No dungeon has BiS or 2nd best items here.")
            farm.none:Show()
            h = 14
        else
            farm.none:Hide()
        end
        y = y + h + 8
        if #ov.mainAlt > 0 then
            farm.altToggle.text:SetText((UI.altOpen and "- " or "+ ") .. "Only alternatives (" .. #ov.mainAlt .. ")")
            farm.altToggle:ClearAllPoints()
            farm.altToggle:SetPoint("TOPLEFT", farm, "TOPLEFT", 12, -y)
            farm.altToggle:Show()
            y = y + 22
            if UI.altOpen then y = y + FarmGrid(ov.mainAlt, 12, y, mainW, FARM_ROW_MIN) + 8 end
        else
            farm.altToggle:Hide()
        end
        -- other sources, set apart on the right
        local o = farm.other
        o:ClearAllPoints()
        o:SetPoint("TOPLEFT", farm, "TOPLEFT", 12 + mainW + 14, -10)
        o:SetWidth(OTHER_W)
        o:Show()
        local oy = 28
        local oh = FarmGrid(ov.other, 12 + mainW + 14 + 9, 10 + oy, OTHER_W - 18, OTHER_W - 18)
        oy = oy + oh + 8
        if #ov.otherAlt > 0 then
            farm.otherToggle.text:SetText((UI.otherOpen and "- " or "+ ") .. "Only alternatives (" .. #ov.otherAlt .. ")")
            farm.otherToggle:ClearAllPoints()
            farm.otherToggle:SetPoint("TOPLEFT", o, "TOPLEFT", 9, -oy)
            farm.otherToggle:Show()
            oy = oy + 22
            if UI.otherOpen then oy = oy + FarmGrid(ov.otherAlt, 12 + mainW + 14 + 9, 10 + oy, OTHER_W - 18, OTHER_W - 18) + 8 end
        else
            farm.otherToggle:Hide()
        end
        o:SetHeight(oy + 2)
        local total = math.max(y, 10 + oy + 2) + 10
        farm:SetHeight(total)
        return total
    end
    -- a dungeon (or source) highlighted
    hide(farm.mainHead, farm.other, farm.none, farm.altToggle)
    local fo = ns.FarmFocus(V, f)
    farm.title:ClearAllPoints()
    farm.title:SetPoint("TOPLEFT", 12, -14)
    farm.title:SetText(fo.title:upper())
    farm.title:Show()
    farm.clear:ClearAllPoints()
    farm.clear:SetPoint("LEFT", farm.title, "RIGHT", 10, 0)
    farm.clear:Show()
    farm.need:ClearAllPoints()
    farm.need:SetPoint("TOPLEFT", 12, -34)
    farm.need:SetText("Still needed here: " .. fo.need.bis .. " BiS \194\183 " .. fo.need.obt .. " 2nd best \194\183 " .. fo.need.alt .. " alternatives")
    farm.need:Show()
    local cols = math.max(1, math.floor((inner + 14) / (290 + 14)))
    local bw = (inner - (cols - 1) * 14) / cols
    local y, i = 54, 1
    while i <= #fo.groups do
        local lineH = 0
        for c = 1, cols do
            local g = fo.groups[i]
            if not g then break end
            local b = Take(bosses)
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", farm, "TOPLEFT", 12 + (c - 1) * (bw + 14), -y)
            b:SetWidth(bw)
            b.head:SetText(g.name)
            local ry = 21
            for _, row in ipairs(g.rows) do
                local r = Take(loots)
                local x, it = row.x, ns.Item(row.x.id)
                r.id, r.role, r.slot, r.dock, r.st = x.id, x.role, x.slot, false, nil
                r:ClearAllPoints()
                r:SetPoint("TOPLEFT", b, "TOPLEFT", 0, -ry)
                r:SetWidth(bw)
                r.icon:SetTexture(it.icon)
                r.name:SetText(it.name)
                r.name:SetTextColor(Hex(QN[it.q] or QN[1]))
                RoleTag(r, x.role)
                local sub = SlotLabel(x.slot) .. ((row.note and row.note ~= "") and (" \194\183 " .. row.note) or "")
                r.sub:SetText(sub)
                r.chance:SetText(row.chance and string.format("%.1f%%", row.chance) or "")
                local owned = ns.IsOwned(x.id)
                r:SetAlpha(owned and 0.45 or 1)
                r.strike:SetWidth(math.min(r.name:GetStringWidth() or 0, bw - 90))
                r.strike:SetShown(owned)
                r:SetFrameLevel(farm:GetFrameLevel() + 3)
                ry = ry + 31
            end
            b:SetHeight(ry)
            lineH = math.max(lineH, ry)
            i = i + 1
        end
        y = y + lineH + 8
    end
    local total = y + 4
    farm:SetHeight(total)
    return total
end

-- ---------------------------------------------------------------- the top bar
local function SetSpec(key)
    ns.char.spec = key
    local keep = false
    for _, t in ipairs(ns.Tiers()) do if t.n == ns.char.tier and not t.none then keep = true end end
    if not keep then ns.char.tier = nil end
    UI.focus = nil
    UI.Refresh()
end

local function ClassMenu(anchor)
    local entries, cur, marks = {}, ns.Spec().c, ns.Marks()
    for _, cls in ipairs(ns.classes) do
        entries[#entries + 1] = { text = cls .. (marks.classes[cls] and (" " .. STAR) or ""), checked = cls == cur, func = function()
            local remembered = ns.char.specOf and ns.char.specOf[cls]
            SetSpec(remembered and ns.specByKey[remembered] and remembered or ns.specsOf[cls][1].k)
        end }
    end
    ShowMenu(anchor, entries)
end

local function SpecMenu(anchor)
    local entries, sp, marks = {}, ns.Spec(), ns.Marks()
    for _, s in ipairs(ns.specsOf[sp.c]) do
        entries[#entries + 1] = { text = s.n .. (marks.specs[s.k] and (" " .. STAR) or ""), checked = s.k == sp.k, func = function()
            ns.char.specOf = ns.char.specOf or {}
            ns.char.specOf[s.c] = s.k
            SetSpec(s.k)
        end }
    end
    ShowMenu(anchor, entries)
end

local function Dropdown(parent, w, onClick)
    local b = CreateFrame("Button", nil, parent, BT)
    b:SetSize(w, 24)
    Paint(b, C.panel2, C.line)
    b.text = Text(b, 12, C.text)
    b.text:SetPoint("LEFT", 8, 0)
    b.text:SetPoint("RIGHT", -20, 0)
    b.arrow = b:CreateTexture(nil, "OVERLAY")
    b.arrow:SetTexture(ARROW)
    b.arrow:SetSize(10, 10)
    b.arrow:SetPoint("RIGHT", -7, 0)
    if b.arrow.SetRotation then b.arrow:SetRotation(-math.pi / 2) end
    b.arrow:SetVertexColor(Hex(C.dim))
    b:SetScript("OnClick", onClick)
    b:SetScript("OnEnter", function(self) Border(self, C.accent) if self.tip then Tip(self, self.tip[1], self.tip[2]) end end)
    b:SetScript("OnLeave", function(self) Border(self, C.line) HideTip() end)
    return b
end

-- a segmented control (tiers, faction): items { text, on, disabled, onClick, tip, line, textOn }
local function Segment(parent)
    local s = CreateFrame("Frame", nil, parent, BT)
    Paint(s, nil, C.line)
    s:SetHeight(24)
    s.buttons = {}
    return s
end
local function SegFill(s, items)
    local x = 1
    for i, it in ipairs(items) do
        local b = s.buttons[i]
        if not b then
            b = CreateFrame("Button", nil, s)
            b.bg = Rect(b, "BACKGROUND", C.panel2, 1)
            b.bg:SetAllPoints()
            b.line = Rect(b, "ARTWORK", C.accent, 1)
            b.line:SetHeight(2)
            b.line:SetPoint("BOTTOMLEFT")
            b.line:SetPoint("BOTTOMRIGHT")
            b.text = Text(b, 12, C.dim, "CENTER")
            b.text:SetPoint("CENTER", 0, 1)
            b:SetScript("OnLeave", HideTip)
            s.buttons[i] = b
        end
        b.text:SetText(it.text)
        local w = math.floor((b.text:GetStringWidth() or 40) + 22)
        b:SetSize(w, 22)
        b:ClearAllPoints()
        b:SetPoint("LEFT", s, "LEFT", x, 0)
        x = x + w
        b.bg:SetShown(it.on)
        b.line:SetShown(it.on)
        b.line:SetColorTexture(Hex(it.line or C.accent))
        b.text:SetTextColor(Hex(it.on and (it.textOn or C.text) or C.dim))
        b:SetAlpha(it.disabled and 0.35 or 1)
        b:SetScript("OnClick", (not it.disabled) and it.onClick or nil)
        b:SetScript("OnEnter", it.tip and function(self) Tip(self, it.tip[1], it.tip[2]) end or nil)
        b:Show()
    end
    for i = #items + 1, #s.buttons do s.buttons[i]:Hide() end
    s:SetWidth(x + 1)
end

local function CreateTop()
    local bar = CreateFrame("Frame", nil, frame, BT)
    Paint(bar, C.panel)
    bar:SetPoint("TOPLEFT", 1, -1)
    bar:SetPoint("TOPRIGHT", -1, -1)
    bar:SetHeight(40)
    local ln = Rect(bar, "ARTWORK", C.line, 1)
    ln:SetHeight(1)
    ln:SetPoint("BOTTOMLEFT")
    ln:SetPoint("BOTTOMRIGHT")
    top.bar = bar
    top.title = Text(bar, 16, C.text)
    top.title:SetPoint("LEFT", PAD + 2, 0)
    top.title:SetText(ns.TITLE)
    top.spec = Text(bar, 13, C.accent)
    top.spec:SetPoint("LEFT", top.title, "RIGHT", 7, -1)
    top.spec:SetWidth(130)
    top.class = Dropdown(bar, 90, function(self) ClassMenu(self) end)
    top.class:SetPoint("LEFT", top.spec, "RIGHT", 8, 1)
    top.class.tip = { "Class", { "A star: the website changed its lists, or this character has items in them." } }
    top.specDD = Dropdown(bar, 164, function(self) SpecMenu(self) end)
    top.specDD:SetPoint("LEFT", top.class, "RIGHT", 8, 0)
    top.specDD.tip = { "Specialization", { "A star: the website changed its lists, or this character has an item shown in them." } }
    top.tiers = Segment(bar)
    top.tiers:SetPoint("LEFT", top.specDD, "RIGHT", 10, 0)
    top.fac = Segment(bar)
    top.fac:SetPoint("LEFT", top.tiers, "RIGHT", 10, 0)
    -- Detailed / Simplified view (the site's switch; saved for all characters: db.view = "simple")
    local sw = CreateFrame("Button", nil, bar)
    sw:SetSize(190, 24)
    sw:SetPoint("LEFT", top.fac, "RIGHT", 14, 0)
    sw.left = Text(sw, 12, C.text, "RIGHT")
    sw.left:SetPoint("LEFT", 0, 0)
    sw.left:SetText("Detailed view")
    sw.track = CreateFrame("Frame", nil, sw, BT)
    Paint(sw.track, C.panel2, C.line)
    sw.track:SetSize(30, 16)
    sw.track:SetPoint("LEFT", sw.left, "RIGHT", 8, 0)
    sw.knob = Rect(sw.track, "OVERLAY", C.text, 1)
    sw.knob:SetSize(12, 12)
    sw.right = Text(sw, 12, C.dim)
    sw.right:SetPoint("LEFT", sw.track, "RIGHT", 8, 0)
    sw.right:SetText("Simplified view")
    sw:SetScript("OnClick", function()
        if ns.db.view == "simple" then ns.db.view = nil else ns.db.view = "simple" end
        UI.Refresh()
    end)
    sw:SetScript("OnEnter", function(self)
        Border(self.track, C.accent)
        Tip(self, "View", { "Detailed view: each slot in one row, with points and every detail.",
            "Simplified view: every BiS on the left, 2nd best and alternatives on the right; no points or other extras." })
    end)
    sw:SetScript("OnLeave", function(self) Border(self.track, C.line) HideTip() end)
    top.view = sw
    -- window size and close
    local close = Flat(bar, "x", 22, 22, C.dim, function() return "Close", { "Escape closes it too." } end)
    close:SetPoint("RIGHT", -PAD, 0)
    close:SetScript("OnClick", function() frame:Hide() end)
    local function Resize(d)
        local s = math.max(0.5, math.min(1.5, (frame:GetScale() or 1) + d))
        ns.db.scale = s
        frame:SetScale(s)
    end
    local bigger = Flat(bar, "+", 20, 22, C.dim, function() return "Larger window" end)
    bigger:SetPoint("RIGHT", close, "LEFT", -6, 0)
    bigger:SetScript("OnClick", function() Resize(0.05) end)
    local smaller = Flat(bar, "-", 20, 22, C.dim, function() return "Smaller window" end)
    smaller:SetPoint("RIGHT", bigger, "LEFT", -2, 0)
    smaller:SetScript("OnClick", function() Resize(-0.05) end)
end

local function RefreshTop(V)
    local sp, T = ns.Spec(), V.T
    local marks = ns.Marks()
    top.spec:SetText(sp.t or (sp.n .. " " .. sp.c))
    top.class.text:SetText(sp.c .. (marks.classes[sp.c] and (" " .. STAR) or ""))
    top.specDD.text:SetText(sp.n .. (marks.specs[sp.k] and (" " .. STAR) or ""))
    local items = {}
    for _, t in ipairs(ns.Tiers()) do
        items[#items + 1] = { text = t.n, on = (t == T), disabled = t.none,
                              tip = t.none and { t.n, { "Not published by the guides yet." } } or nil,
                              onClick = function() ns.char.tier = t.n UI.focus = nil UI.Refresh() end }
    end
    SegFill(top.tiers, items)
    local fac = {}
    for _, name in ipairs({ "Alliance", "Horde" }) do
        fac[#fac + 1] = { text = name, on = ns.char.faction == name, disabled = sp.f[name] == nil,
                          line = FAC[name][1], textOn = FAC[name][2],
                          tip = { name, { "Items only the other faction can get are left out." } },
                          onClick = function() ns.char.faction = name UI.focus = nil UI.Refresh() end }
    end
    SegFill(top.fac, fac)
    local simple = ns.db.view == "simple"
    local sw = top.view
    sw.knob:ClearAllPoints()
    sw.knob:SetPoint("LEFT", sw.track, "LEFT", simple and 16 or 2, 0)
    sw.track:SetBackdropColor(Hex(simple and C.okdark or C.panel2))
    sw.left:SetTextColor(Hex(simple and C.dim or C.text))
    sw.right:SetTextColor(Hex(simple and C.text or C.dim))
end

-- ---------------------------------------------------------------- the filters row
-- The website's saved filters as buttons (the site's Saved filters panel: Guide BiS, Custom list,
-- the ones saved there), the one in use lit; on the right "Ranked for": place, time of day, enemy.
-- (User 2026-12-18: the filters made on the website, visible; the source chips are gone.)
local fbuttons
local function NewFilterButton()
    local b = CreateFrame("Button", nil, top.chips, BT)
    Paint(b, C.panel2, C.line)
    b:SetHeight(22)
    b.text = Text(b, 12, C.dim)
    b.text:SetPoint("LEFT", 9, 0)
    b.sub = Text(b, 10, C.faint)
    b.sub:SetPoint("LEFT", b.text, "RIGHT", 6, 0)
    b:SetScript("OnEnter", function(self)
        Border(self, C.accent)
        if self.tip then Tip(self, self.tip[1], self.tip[2]) end
    end)
    b:SetScript("OnLeave", function(self) Border(self, self.on and C.accent or C.line) HideTip() end)
    b:SetScript("OnClick", function(self)
        local T2 = UI.V and UI.V.T
        if T2 and self.which ~= false then UI.focus = ns.ApplyPreset(T2, self.which) ns.Changed() end
    end)
    return b
end

local PICK_UI = { { k = "place", list = "places", none = "Anywhere", w = 168, tip = "Some gear is better in one kind of area (e.g. forests)." },
                  { k = "time", list = "times", none = "Any time", w = 96, tip = "Some gear is better by day or by night." },
                  { k = "enemy", list = "types", none = "Any enemy", w = 130, tip = "Some gear is better against one kind of enemy (e.g. undead)." } }

-- returns the row's height
local function RefreshChips(V)
    Release(fbuttons)
    local row = top.chips
    local T = V.T
    -- Ranked for: the pickers sit at the right end
    local picks = ns.Picks()
    local px = W - 2 * PAD
    if not row.pick then
        row.pick = {}
        for i = #PICK_UI, 1, -1 do
            local P = PICK_UI[i]
            local dd = Dropdown(row, P.w, function(self)
                local entries = { { text = P.none, checked = ns.Picks()[P.k] == nil, func = function()
                    ns.db.picks = ns.db.picks or {} ns.db.picks[P.k] = nil UI.Refresh() end } }
                for _, key in ipairs(((ns.Data or {}).picks or {})[P.list] or {}) do
                    entries[#entries + 1] = { text = ns.PICKN[key] or key, checked = ns.Picks()[P.k] == key, func = function()
                        ns.db.picks = ns.db.picks or {} ns.db.picks[P.k] = key UI.Refresh() end }
                end
                ShowMenu(self, entries)
            end)
            dd:SetHeight(22)
            dd.tip = { "Ranked for", { P.tip, "The lists are the Best in slot for anywhere. A pick adds what an item is worth there (Forever Leveling BiS's Biome and Enemy picks) and moves it up.",
                                       { "Saved for all characters.", C.faint } } }
            row.pick[i] = dd
        end
        row.pickLabel = Text(row, 10, C.faint)
        row.pickLabel:SetText("RANKED FOR")
    end
    local hasPicks = (ns.Data or {}).picks ~= nil
    local x = W - PAD
    for i = #PICK_UI, 1, -1 do
        local P, dd = PICK_UI[i], row.pick[i]
        x = x - P.w
        dd:ClearAllPoints()
        dd:SetPoint("TOPLEFT", row, "TOPLEFT", x, -5)
        local v = picks[P.k]
        dd.text:SetText(v and (ns.PICKN[v] or v) or P.none)
        dd.text:SetTextColor(Hex(v and C.accent or C.dim))
        dd:SetShown(hasPicks)
        x = x - 6
    end
    row.pickLabel:ClearAllPoints()
    row.pickLabel:SetPoint("RIGHT", row, "TOPLEFT", x - 4, -16)
    row.pickLabel:SetShown(hasPicks)
    local maxX = hasPicks and (x - 90) or (W - PAD)
    -- the saved filters
    if not row.head then
        row.head = Text(row, 10, C.faint)
        row.head:SetText("SAVED FILTERS")
        row.hint = Text(row, 11, C.faint)
        row.hint:SetText("Save filters on the website, then Copy to addon and Paste from website here.")
    end
    row.head:ClearAllPoints()
    row.head:SetPoint("LEFT", row, "TOPLEFT", PAD + 2, -16)
    local on = ns.PresetOn(T, UI.focus)
    local list = { { which = -1, name = "Guide BiS", sub = "Full list", tip = { "Guide BiS", { "Every source shown: Forever Leveling BiS's ranking as it is." } } } }
    if ns.HasCustom(T) then
        list[#list + 1] = { which = "custom", name = "Custom list", tip = { "Custom list", { "Your own BiS list, made on the website." } } }
    end
    for i, p in ipairs(ns.Presets(T)) do
        local b = ns.FilterBadges(p.f, p.h)
        list[#list + 1] = { which = i, name = p.n, sub = #b > 0 and table.concat(b, " \194\183 ") or "Full list",
                            tip = { p.n, { "Saved on the website: " .. (#b > 0 and table.concat(b, ", ") or "every source shown") .. ".",
                                           { "Make or change them on the website, then Copy to addon and Paste from website here.", C.faint } } } }
    end
    if on == nil then
        -- the filters as the website had them, when they are none of the saved ones
        local b = ns.FilterBadges(ns.View(T).f, UI.focus)
        table.insert(list, 2, { which = false, name = "Website's filters", sub = #b > 0 and table.concat(b, " \194\183 ") or nil,
                                tip = { "Website's filters", { "The filters this tier had on the website when you copied them: " .. (#b > 0 and table.concat(b, ", ") or "none") .. ".",
                                                               { "Pick a saved filter to switch; Paste from website again brings these back.", C.faint } } } })
        on = false
    end
    local bx, by = PAD + 2 + (row.head:GetStringWidth() or 80) + 12, 5
    for _, f in ipairs(list) do
        local b = Take(fbuttons)
        b.which, b.tip, b.on = f.which, f.tip, (on == f.which)
        b.text:SetText(f.name)
        b.text:SetTextColor(Hex(b.on and C.text or C.dim))
        b.sub:SetText(f.sub or "")
        local w = 18 + (b.text:GetStringWidth() or 60) + (f.sub and (6 + math.min(160, b.sub:GetStringWidth() or 40)) or 0)
        b.sub:SetWidth(math.min(160, (b.sub:GetStringWidth() or 40) + 2))
        b:SetWidth(w)
        if bx + w > maxX and bx > PAD + 100 then bx, by = PAD + 2 + (row.head:GetStringWidth() or 80) + 12, by + 26 end
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", row, "TOPLEFT", bx, -by)
        Border(b, b.on and C.accent or C.line)
        b:SetBackdropColor(Hex(b.on and C.panel2 or C.panel))
        bx = bx + w + 6
    end
    row.hint:ClearAllPoints()
    row.hint:SetPoint("LEFT", row, "TOPLEFT", bx + 4, -(by + 11))
    row.hint:SetShown(#ns.Presets(T) == 0)
    local h = by + 22 + 6
    row:SetHeight(h)
    return h
end

-- ---------------------------------------------------------------- the window
local leftTiles, rightTiles, bisTiles, obtTiles

local function Create()
    frame = CreateFrame("Frame", "WowForeverBiSFrame", UIParent, BT)
    frame:SetSize(W, H)
    frame:SetFrameStrata("HIGH")
    frame:SetToplevel(true)
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local p, _, rp, x, y = self:GetPoint()
        ns.db.point = { p, rp, x, y }
    end)
    -- the size: as last set, else as large as fits the screen (up to 100%)
    local scale = ns.db.scale
    if not scale then
        local sw, sh = UIParent:GetWidth() or W, UIParent:GetHeight() or H
        scale = math.min(1, (sw - 16) / W, (sh - 16) / H)
    end
    frame:SetScale(math.max(0.5, math.min(1.5, scale)))
    local pt = ns.db.point
    if pt then frame:SetPoint(pt[1], UIParent, pt[2], pt[3], pt[4]) else frame:SetPoint("CENTER") end
    -- the site's page background
    frame:SetBackdrop(PLAIN)
    frame:SetBackdropColor(Hex(C.bg))
    frame:SetBackdropBorderColor(Hex(C.line))
    frame:Hide()
    frame:SetScript("OnHide", function() HideMenu() HidePop() end)
    table.insert(UISpecialFrames, "WowForeverBiSFrame") -- (Escape closes it)

    CreateTop()
    -- the filters row
    top.chips = CreateFrame("Frame", nil, frame, BT)
    Paint(top.chips, C.panel)
    top.chips:SetPoint("TOPLEFT", top.bar, "BOTTOMLEFT", 0, 0)
    top.chips:SetPoint("TOPRIGHT", top.bar, "BOTTOMRIGHT", 0, 0)
    top.chips:SetHeight(30)
    local ln = Rect(top.chips, "ARTWORK", C.line, 1)
    ln:SetHeight(1)
    ln:SetPoint("BOTTOMLEFT")
    ln:SetPoint("BOTTOMRIGHT")
    fbuttons = Pool(NewFilterButton)

    -- the lists, the middle panel and the Dungeons panel scroll together
    scroll = CreateFrame("ScrollFrame", "WowForeverBiSScroll", frame, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", top.chips, "BOTTOMLEFT", PAD, -8)
    scroll:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -(PAD + SCROLLBAR), PAD)
    scroll:HookScript("OnVerticalScroll", HidePop)
    content = CreateFrame("Frame", nil, scroll)
    content:SetSize(CW, 1)
    scroll:SetScrollChild(content)
    -- the column heads: Detailed view (both sides: Ench. BiS 2nd best Alt.) and Simplified view
    -- (left: Ench. BiS twice; right: 2nd best Alt. twice)
    content.heads, content.sheads = {}, {}
    local function Head(list, x, h)
        local fs = Text(content, 10, h[3])
        fs:SetPoint("TOPLEFT", content, "TOPLEFT", x + h[2], -1)
        fs:SetText(h[1])
        list[#list + 1] = fs
    end
    local RX = ICW + GAP + CENTER_W + GAP
    for _, x in ipairs({ 0, RX }) do
        for _, h in ipairs({ { "ENCH.", ENCH_X - 2, C.q2 }, { "BIS", BIS_X, C.accent }, { "2ND BEST", OBT_X, C.ok }, { "ALT.", MORE_X + 6, C.faint } }) do
            Head(content.heads, x, h)
        end
    end
    for _, x in ipairs({ 0, SCOL_W + CG }) do
        Head(content.sheads, x, { "ENCH.", S_ENCH_X - 2, C.q2 })
        Head(content.sheads, x, { "BIS", S_BIS_X, C.accent })
        Head(content.sheads, RX + x, { "2ND BEST", S_OBT_X, C.ok })
        Head(content.sheads, RX + x, { "ALT.", S_MORE_X + 6, C.faint })
    end
    leftTiles, rightTiles = Pool(NewTile), Pool(NewTile)
    bisTiles = Pool(function() return NewTile("bis") end)
    obtTiles = Pool(function() return NewTile("obt") end)
    CreateCenter()
    CreateWish()
    CreateFarm()
end

-- Sources row height decides where the lists start.
local function Layout(V)
    UI.byId = {}
    Release(leftTiles) Release(rightTiles) Release(bisTiles) Release(obtTiles)
    local T = V.T
    local view = ns.View(T)
    local function Has(slot) return view.customOn or #V.m[slot].all > 0 end
    -- the rows of each column: weapons only where the spec has items for them (Custom lists keep
    -- every slot); rings and trinkets one row each
    local colL, colR = {}, {}
    for _, slot in ipairs(LEFT) do
        if (slot ~= "twohand" and slot ~= "mainhand" and slot ~= "offhand") or Has(slot) then colL[#colL + 1] = { slot, 1 } end
    end
    for _, slot in ipairs(RIGHT) do
        for r = 1, (ns.PER[slot] or 1) do colR[#colR + 1] = { slot, r } end
    end
    local simple = ns.db.view == "simple"
    for _, fs in ipairs(content.heads) do fs:SetShown(not simple) end
    for _, fs in ipairs(content.sheads) do fs:SetShown(simple) end
    local RX = ICW + GAP + CENTER_W + GAP
    local leftH, rightH = 16, 16
    if simple then
        -- BiS: head..off hand | hands..relic on the left; 2nd best the same on the right; rows line up across
        for ci, col in ipairs({ colL, colR }) do
            local y = 16
            for _, sr in ipairs(col) do
                local h = FillTile(Take(bisTiles), V, sr[1], sr[2], "L", y, (ci - 1) * (SCOL_W + CG))
                FillTile(Take(obtTiles), V, sr[1], sr[2], "R", y, RX + (ci - 1) * (SCOL_W + CG))
                y = y + h + TILE_GAP
            end
            leftH = math.max(leftH, y)
        end
        rightH = leftH
    else
        local y = 16
        for _, sr in ipairs(colL) do y = y + FillTile(Take(leftTiles), V, sr[1], sr[2], "L", y, 0) + TILE_GAP end
        leftH = y
        y = 16
        for _, sr in ipairs(colR) do y = y + FillTile(Take(rightTiles), V, sr[1], sr[2], "R", y, RX) + TILE_GAP end
        rightH = y
    end
    center:ClearAllPoints()
    center:SetPoint("TOPLEFT", content, "TOPLEFT", ICW + GAP, -16)
    local centerH = 16 + FillCenter(V)
    local fy = math.max(leftH, rightH, centerH) + 6
    farm:ClearAllPoints()
    farm:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -fy)
    local fh = FillFarm(V)
    content:SetHeight(fy + fh + 4)
end

function UI.Refresh()
    if not (frame and frame:IsShown()) then return end
    HideMenu()
    HidePop()
    local V = ns.BuildView(ns.Tier())
    UI.V = V
    RefreshTop(V)
    RefreshChips(V)
    Layout(V)
end

function UI.Toggle()
    if not frame then Create() end
    if frame:IsShown() then frame:Hide() else frame:Show() UI.Refresh() end
end

-- Names and icons the game had not loaded yet: redraw once they come in.
local infoPending = false
function UI.ItemInfoReceived()
    if infoPending or not (frame and frame:IsShown()) then return end
    infoPending = true
    local function Run() infoPending = false UI.Refresh() end
    if C_Timer and C_Timer.After then C_Timer.After(0.2, Run) else Run() end
end

-- ---------------------------------------------------------------- the code for the website
local function Dialog(name, w, h, title)
    local f = CreateFrame("Frame", name, UIParent, BT)
    f:SetSize(w, h)
    f:SetPoint("CENTER", 0, 120)
    f:SetFrameStrata("DIALOG")
    f:SetToplevel(true)
    f:EnableMouse(true)
    f:SetBackdrop(PLAIN)
    f:SetBackdropColor(0, 0, 0, 1)
    f:SetBackdropBorderColor(Hex(C.line))
    table.insert(UISpecialFrames, name)
    local t = Text(f, 14, C.text)
    t:SetPoint("TOPLEFT", 14, -12)
    t:SetText(title)
    local close = Flat(f, "x", 22, 22, C.dim)
    close:SetPoint("TOPRIGHT", -8, -8)
    close:SetScript("OnClick", function() f:Hide() end)
    return f
end

function UI.ShowExport()
    if not exportFrame then
        local f = Dialog("WowForeverBiSExport", 460, 136, "Copy for website")
        f.info = Text(f, 12, C.text)
        f.info:SetPoint("TOPLEFT", 14, -38)
        f.info:SetWidth(430)
        f.info:SetWordWrap(true)
        local eb = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
        eb:SetSize(420, 22)
        eb:SetPoint("TOPLEFT", 20, -60)
        eb:SetAutoFocus(false)
        eb:SetMaxLetters(0)
        eb:SetScript("OnEscapePressed", function() f:Hide() end)
        eb:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
        eb:SetScript("OnTextChanged", function(self, user)
            if user and self:GetText() ~= f.code then self:SetText(f.code) self:HighlightText() end
        end)
        eb:SetScript("OnMouseUp", function(self) self:HighlightText() end)
        f.eb = eb
        local how = Text(f, 11, C.dim)
        how:SetPoint("TOPLEFT", 14, -92)
        how:SetWidth(430)
        how:SetWordWrap(true)
        how:SetText("Press Ctrl+C, then on the site paste it into Insert from addon and click OK (needs your profile code). Items you have are marked there, items you no longer have are unmarked.")
        exportFrame = f
    end
    local code, n, gone = ns.ExportCode()
    exportFrame.code = code
    exportFrame.info:SetText(n .. " " .. (ns.playerClass or "") .. " item(s) this character has" .. (gone > 0 and (", " .. gone .. " it no longer has") or "") .. " (code format " .. ns.FMT .. "):")
    exportFrame.eb:SetText(code)
    exportFrame:Show()
    exportFrame.eb:SetFocus()
    exportFrame.eb:HighlightText()
end

-- ---------------------------------------------------------------- the code from the website
function UI.ShowPaste()
    if not pasteFrame then
        local f = Dialog("WowForeverBiSPaste", 460, 200, "Paste from website")
        local info = Text(f, 12, C.text)
        info:SetPoint("TOPLEFT", 14, -38)
        info:SetWidth(430)
        info:SetWordWrap(true)
        info:SetText("On the site click Copy to addon, then paste here (Ctrl+V). It applies by itself: your filters, Custom lists, guide picks and PvP Rank Items as the site has them.")
        local eb = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
        eb:SetSize(420, 22)
        eb:SetPoint("TOPLEFT", 20, -70)
        eb:SetAutoFocus(false)
        eb:SetMaxLetters(0)
        eb:SetScript("OnEscapePressed", function() f:Hide() end)
        f.eb = eb
        f.result = Text(f, 12, C.text)
        f.result:SetPoint("TOPLEFT", 14, -100)
        f.result:SetWidth(430)
        f.result:SetWordWrap(true)
        f.result:SetSpacing(2)
        local function Apply()
            local text = eb:GetText()
            if text == "" or text == f.applied then return end
            f.applied = text
            local ok, lines = ns.ApplyCode(text)
            f.result:SetText(Cc(ok and C.ok or C.bad, table.concat(lines, "\n")))
            print("|cff33ff99" .. ns.TITLE .. "|r: " .. table.concat(lines, " "))
            if ok then eb:SetText("") f.applied = nil end
        end
        -- a paste arrives as one change: apply it right away (Enter and the button apply too)
        eb:SetScript("OnTextChanged", function(self, user)
            if user and #self:GetText() > 20 then Apply() end
        end)
        eb:SetScript("OnEnterPressed", Apply)
        local go = Flat(f, "Apply", 80, 22)
        go:SetPoint("BOTTOMRIGHT", -14, 12)
        go:SetScript("OnClick", Apply)
        pasteFrame = f
    end
    pasteFrame.result:SetText("")
    pasteFrame.eb:SetText("")
    pasteFrame.applied = nil
    pasteFrame:Show()
    pasteFrame.eb:SetFocus()
end

-- ---------------------------------------------------------------- minimap button
local function MinimapAngle(angle)
    local rad = math.rad(angle)
    local x, y = math.cos(rad), math.sin(rad)
    if GetMinimapShape and GetMinimapShape() == "SQUARE" then
        local m = math.max(math.abs(x), math.abs(y))
        x, y = x / m, y / m
    end
    minimapButton:ClearAllPoints()
    minimapButton:SetPoint("CENTER", Minimap, "CENTER", x * (Minimap:GetWidth() / 2 + 5), y * (Minimap:GetHeight() / 2 + 5))
end

local function CreateMinimap()
    if not Minimap then return end
    local b = CreateFrame("Button", "WowForeverBiSMinimapButton", Minimap)
    minimapButton = b
    b:SetSize(31, 31)
    b:SetFrameStrata("MEDIUM")
    b:SetFrameLevel(8)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:RegisterForDrag("LeftButton")
    b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    local bg = b:CreateTexture(nil, "BACKGROUND")
    bg:SetSize(24, 24)
    bg:SetPoint("CENTER")
    bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    local icon = b:CreateTexture(nil, "ARTWORK")
    icon:SetSize(20, 20)
    icon:SetPoint("CENTER")
    icon:SetTexture("Interface\\Icons\\INV_Misc_Book_09")
    icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    local border = b:CreateTexture(nil, "OVERLAY")
    border:SetSize(53, 53)
    border:SetPoint("TOPLEFT")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    b:SetScript("OnClick", function(_, button)
        if button == "RightButton" then UI.ShowExport() else UI.Toggle() end
    end)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine(ns.TITLE)
        GameTooltip:AddLine("Click: open or close", 1, 1, 1)
        GameTooltip:AddLine("Right-click: copy for website", 1, 1, 1)
        GameTooltip:AddLine("Drag to move", 0.6, 0.6, 0.6)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    b:SetScript("OnDragStart", function(self)
        GameTooltip:Hide()
        self:LockHighlight()
        self:SetScript("OnUpdate", function()
            local mx, my = Minimap:GetCenter()
            local cx, cy = GetCursorPosition()
            local s = Minimap:GetEffectiveScale()
            ns.db.minimapAngle = math.deg(math.atan2(cy / s - my, cx / s - mx)) % 360
            MinimapAngle(ns.db.minimapAngle)
        end)
    end)
    b:SetScript("OnDragStop", function(self)
        self:SetScript("OnUpdate", nil)
        self:UnlockHighlight()
    end)
    MinimapAngle(ns.db.minimapAngle or 200)
end

function UI.RefreshMinimap()
    if not minimapButton then return end
    if ns.db.minimapHide then minimapButton:Hide() else minimapButton:Show() end
end

function UI.Init()
    CreateMinimap()
    UI.RefreshMinimap()
end
