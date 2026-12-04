local ADDON, ns = ...

-- The window (/wfbis, the minimap button): class, spec, tier and faction on
-- top; per slot the BiS item, 2nd best and up to 4 alternatives with their
-- Forever Leveling BiS points, as the site shows them. Hover: the item's
-- tooltip. Right-click: mark / unmark collected. Shift-click: link in chat.
-- It redraws by itself when an item is collected (Core.lua's scan) and when
-- the game loads an item's name and icon. With settings pasted from the
-- website ("Paste from website"), it shows the site's view: its source
-- filters, Custom list and guide picks (the "Website view" box turns them off).

local UI = {}
ns.UI = UI

local BT = BackdropTemplateMixin and "BackdropTemplate" or nil
local W, H = 800, 640
local ROW_H, ICON = 40, 32
local COL_LABEL, COL_BIS, COL_OBT, COL_ALT = 10, 104, 352, 600
local CELL_W, ALT_STEP = 240, 40
local CHECK = "Interface\\Buttons\\UI-CheckBox-Check"

local frame, scroll, content, menu, catcher, exportFrame, pasteFrame, minimapButton
local rows, tileLabels = {}, {}
local LABEL = { head = "Head", neck = "Neck", shoulders = "Shoulders", back = "Back", chest = "Chest",
                wrist = "Wrist", hands = "Hands", waist = "Waist", legs = "Legs", feet = "Feet",
                ring = "Rings", trinket = "Trinkets", twohand = "Two-Hand", mainhand = "Main Hand",
                offhand = "Off Hand", relic = "Relic" }
local ORDER = { "head", "neck", "shoulders", "back", "chest", "wrist", "hands", "waist", "legs", "feet",
                "ring", "trinket", "twohand", "weapons", "relic" }

local function SetBackdrop(f, alpha)
    if not f.SetBackdrop then return end
    f:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
                    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16, edgeSize = 16,
                    insets = { left = 4, right = 4, top = 4, bottom = 4 } })
    f:SetBackdropColor(0.05, 0.05, 0.08, alpha or 0.95)
    f:SetBackdropBorderColor(0.6, 0.6, 0.6, 1)
end

local function Text(parent, font, justify)
    local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
    fs:SetJustifyH(justify or "LEFT")
    return fs
end

local function Button(parent, text, w)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(w or 80, 22)
    b:SetText(text)
    return b
end

-- ---------------------------------------------------------------- small menus
local function HideMenu()
    if menu then menu:Hide() end
    if catcher then catcher:Hide() end
end

-- entries: { { text =, checked =, func = } }
local function ShowMenu(anchor, entries)
    if not menu then
        catcher = CreateFrame("Button", nil, UIParent)
        catcher:SetAllPoints(UIParent)
        catcher:SetFrameStrata("FULLSCREEN")
        catcher:RegisterForClicks("AnyUp")
        catcher:SetScript("OnClick", HideMenu)
        menu = CreateFrame("Frame", nil, UIParent, BT)
        menu:SetFrameStrata("FULLSCREEN_DIALOG")
        SetBackdrop(menu, 1)
        menu.buttons = {}
    end
    local width = 120
    for i, e in ipairs(entries) do
        local b = menu.buttons[i]
        if not b then
            b = CreateFrame("Button", nil, menu)
            b:SetHeight(18)
            b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
            b.check = b:CreateTexture(nil, "ARTWORK")
            b.check:SetSize(14, 14)
            b.check:SetPoint("LEFT", 4, 0)
            b.check:SetTexture(CHECK)
            b.text = Text(b, "GameFontHighlightSmall")
            b.text:SetPoint("LEFT", 20, 0)
            menu.buttons[i] = b
        end
        b:SetPoint("TOPLEFT", 6, -6 - (i - 1) * 18)
        b.text:SetText(e.text)
        b.check:SetShown(e.checked and true or false)
        b:SetScript("OnClick", function() HideMenu() e.func() end)
        b:Show()
        width = math.max(width, b.text:GetStringWidth() + 34)
    end
    for i = #entries + 1, #menu.buttons do menu.buttons[i]:Hide() end
    for i = 1, #entries do menu.buttons[i]:SetWidth(width) end
    menu:SetSize(width + 12, #entries * 18 + 12)
    menu:ClearAllPoints()
    menu:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -2)
    catcher:Show()
    menu:Show()
end

-- ---------------------------------------------------------------- item buttons
local function ItemTooltip(self)
    if not self.id then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetHyperlink("item:" .. self.id)
    local it = ns.Item(self.id)
    GameTooltip:AddLine(" ")
    if self.role then GameTooltip:AddLine(ns.TITLE .. ": " .. self.role, 0.2, 1, 0.6) end
    if self.st then GameTooltip:AddLine("Forever Leveling BiS points: " .. self.st, 1, 0.82, 0) end
    if it.src ~= "" then GameTooltip:AddLine("Source: " .. it.src, 0.8, 0.8, 0.8, true) end
    if it.pvp then GameTooltip:AddLine("PvP rank item (honor gear)", 1, 0.3, 0.3) end
    if ns.IsOwned(self.id) then
        GameTooltip:AddLine("Collected - right-click to unmark", 0.3, 1, 0.3)
    else
        GameTooltip:AddLine("Right-click: mark as collected", 0.6, 0.6, 0.6)
    end
    GameTooltip:Show()
end

local function ItemClick(self, button)
    if not self.id then return end
    if button == "RightButton" then
        ns.SetOwned(self.id, not ns.IsOwned(self.id))
        if GameTooltip:IsOwned(self) then ItemTooltip(self) end
        return
    end
    local it = ns.Item(self.id)
    local link = it.link
    if IsModifiedClick and IsModifiedClick("CHATLINK") and link and ChatEdit_InsertLink then
        ChatEdit_InsertLink(link)
    elseif IsModifiedClick and IsModifiedClick("DRESSUP") and link and DressUpItemLink then
        DressUpItemLink(link)
    end
end

local function ItemButton(parent, size)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(size, size)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetAllPoints()
    b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    b.check = b:CreateTexture(nil, "OVERLAY")
    b.check:SetSize(size * 0.7, size * 0.7)
    b.check:SetPoint("BOTTOMRIGHT", 4, -4)
    b.check:SetTexture(CHECK)
    b.glow = b:CreateTexture(nil, "OVERLAY")
    b.glow:SetPoint("CENTER")
    b.glow:SetSize(size * 1.75, size * 1.75)
    b.glow:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
    b.glow:SetBlendMode("ADD")
    b.glow:SetVertexColor(1, 0.85, 0.2)
    b.glow:Hide()
    b:SetScript("OnEnter", ItemTooltip)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    b:SetScript("OnClick", ItemClick)
    return b
end

-- One item: a button for the icon (and for the name, in a cell), filled by Fill.
local function Fill(b, e, role, worse, lit)
    if not e or not e.id then b:Hide() return end
    b.glow:SetShown(lit and true or false)
    local it = ns.Item(e.id)
    b.id, b.st, b.role = e.id, e.st, role
    b.icon:SetTexture(it.icon)
    local own = ns.IsOwned(e.id)
    b.check:SetShown(own)
    b:SetAlpha(worse and not own and 0.4 or 1)
    if b.name then
        b.name:SetText(it.name)
        b.name:SetTextColor(ns.QualityColor(it.q))
        b.src:SetText(it.src)
        b.pts:SetText(e.st and tostring(e.st) or "")
    elseif b.pts then
        b.pts:SetText(e.st and tostring(e.st) or "")
    end
    b:Show()
end

local function Cell(parent)
    local c = ItemButton(parent, ICON)
    c:SetHitRectInsets(0, -(CELL_W - ICON), 0, 0) -- (the name and source answer the mouse too)
    c.name = Text(c, "GameFontNormalSmall")
    c.name:SetPoint("TOPLEFT", c, "TOPRIGHT", 6, -2)
    c.name:SetWidth(CELL_W - ICON - 40)
    c.name:SetHeight(14)
    c.name:SetWordWrap(false)
    c.pts = Text(c, "GameFontNormalSmall", "RIGHT")
    c.pts:SetPoint("TOPRIGHT", c, "TOPLEFT", CELL_W - 2, -2)
    c.pts:SetTextColor(1, 0.82, 0)
    c.src = Text(c, "GameFontDisableSmall")
    c.src:SetPoint("BOTTOMLEFT", c, "BOTTOMRIGHT", 6, 2)
    c.src:SetWidth(CELL_W - ICON - 8)
    c.src:SetHeight(12)
    c.src:SetWordWrap(false)
    c.empty = Text(parent, "GameFontDisableSmall")
    c.empty:SetText("-")
    return c
end

local function Alt(parent)
    local a = ItemButton(parent, 28)
    a.pts = Text(a, "NumberFontNormalSmall", "CENTER")
    a.pts:SetPoint("BOTTOM", a, "BOTTOM", 0, -11)
    a.pts:SetTextColor(1, 0.82, 0)
    return a
end

local function Row(i)
    if rows[i] then return rows[i] end
    local r = CreateFrame("Frame", nil, content)
    r:SetSize(W - 50, ROW_H)
    r.bg = r:CreateTexture(nil, "BACKGROUND")
    r.bg:SetAllPoints()
    r.label = Text(r, "GameFontNormal")
    r.label:SetPoint("TOPLEFT", COL_LABEL - 4, -4)
    r.label:SetWidth(COL_BIS - COL_LABEL - 4)
    r.flag = Text(r, "GameFontHighlightSmall")
    r.flag:SetPoint("TOPLEFT", r.label, "BOTTOMLEFT", 0, -2)
    r.bis = Cell(r)
    r.bis:SetPoint("LEFT", COL_BIS, 0)
    r.bis.empty:SetPoint("LEFT", r, "LEFT", COL_BIS + 12, 0)
    r.obt = Cell(r)
    r.obt:SetPoint("LEFT", COL_OBT, 0)
    r.obt.empty:SetPoint("LEFT", r, "LEFT", COL_OBT + 12, 0)
    r.alts = {}
    for k = 1, ns.MAX_ALTS do
        local a = Alt(r)
        a:SetPoint("TOPLEFT", COL_ALT + (k - 1) * ALT_STEP, -3)
        r.alts[k] = a
    end
    r.noAlts = Text(r, "GameFontDisableSmall")
    r.noAlts:SetPoint("LEFT", COL_ALT + 4, 0)
    r.noAlts:SetText("none")
    rows[i] = r
    return r
end

local function FillCell(c, e, role, m)
    if e and e.id then
        c.empty:Hide()
        Fill(c, e, role, m.worse[e.id], m.lit[e.id])
    else
        c:Hide()
        c.empty:SetText(e and e.plus and "empty spot" or "-")
        c.empty:Show()
    end
end

-- ---------------------------------------------------------------- the lists
-- A tile = one or two rows (rings / trinkets: two; main hand + off hand: one
-- row each, 4 alternatives in all, 2 per hand unless one has fewer).
local function Flag(m)
    local s = ""
    if m.ownCount > 0 then
        if m.better == 0 and m.ownCount >= m.n then s = "|cff4cff4cdone|r"
        else s = "|cffaaaaaa" .. (m.better or 0) .. " better|r" end
    end
    if m.gp then s = (s ~= "" and s .. " " or "") .. "|cffffd100" .. m.gp.label .. " BiS|r" end
    return s
end

local function Layout()
    local T = ns.Tier()
    local sp = ns.Spec()
    local used, y, band = 0, 0, false
    local function NewRow(label, flag)
        used = used + 1
        local r = Row(used)
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
        r.label:SetText(label or "")
        r.flag:SetText(flag or "")
        r.bg:SetColorTexture(1, 1, 1, band and 0.04 or 0)
        y = y + ROW_H
        r:Show()
        return r
    end
    local function AltsInto(r, list, max, m)
        local k = 0
        for i = 1, math.min(#list, max) do
            local e = list[i]
            if e.id then -- (an empty spot of a Custom list is not shown among the alternatives)
                k = k + 1
                Fill(r.alts[k], e, "Alternative " .. k, m.worse[e.id], m.lit[e.id])
            end
        end
        for j = k + 1, ns.MAX_ALTS do r.alts[j]:Hide() end
        r.noAlts:SetShown(k == 0)
    end
    for _, slot in ipairs(ORDER) do
        if slot == "weapons" then
            local mh, oh = ns.SlotModel(T, "mainhand"), ns.SlotModel(T, "offhand")
            if #mh.all > 0 or #oh.all > 0 or mh.custom then
                band = not band
                -- 4 alternatives in all, 2 per hand unless one has fewer (Custom list: 4 each, like the site)
                local function Real(l) local c = 0 for _, e in ipairs(l) do if e.id then c = c + 1 end end return c end
                local half = ns.MAX_ALTS / 2
                local km = math.max(half, ns.MAX_ALTS - math.min(Real(oh.alts), half))
                local ko = ns.MAX_ALTS - math.min(Real(mh.alts), km)
                if mh.custom then km, ko = ns.MAX_ALTS, ns.MAX_ALTS end
                local r1 = NewRow("Main Hand", Flag(mh))
                FillCell(r1.bis, mh.bis[1], "BiS (main hand)", mh)
                FillCell(r1.obt, mh.obt[1], "2nd best (main hand)", mh)
                AltsInto(r1, mh.alts, km, mh)
                local r2 = NewRow("Off Hand", Flag(oh))
                FillCell(r2.bis, oh.bis[1], "BiS (off hand)", oh)
                FillCell(r2.obt, oh.obt[1], "2nd best (off hand)", oh)
                AltsInto(r2, oh.alts, ko, oh)
            end
        else
            local m = ns.SlotModel(T, slot)
            if #m.all > 0 or m.custom or (slot ~= "twohand" and slot ~= "relic") then
                band = not band
                local label = LABEL[slot]
                if slot == "relic" then label = sp.r or "Relic" end
                local nRows = math.max(#m.bis, #m.obt, 1)
                for i = 1, nRows do
                    local r = NewRow(i == 1 and label or "", i == 1 and Flag(m) or "")
                    FillCell(r.bis, m.bis[i], "BiS", m)
                    FillCell(r.obt, m.obt[i], "2nd best", m)
                    if i == 1 then AltsInto(r, m.alts, ns.MAX_ALTS, m)
                    else for _, a in ipairs(r.alts) do a:Hide() end r.noAlts:Hide() end
                end
            end
        end
    end
    for i = used + 1, #rows do rows[i]:Hide() end
    content:SetHeight(math.max(y, 1))
end

-- ---------------------------------------------------------------- top bar
local function SetSpec(key)
    ns.char.spec = key
    local tiers = ns.Tiers()
    local keep = false
    for _, t in ipairs(tiers) do if t.n == ns.char.tier then keep = true end end
    if not keep then ns.char.tier = tiers[1] and tiers[1].n end
    UI.Refresh()
end

local function ClassMenu(anchor)
    local entries = {}
    local cur = ns.Spec().c
    for _, cls in ipairs(ns.classes) do
        entries[#entries + 1] = { text = cls, checked = cls == cur, func = function()
            local remembered = ns.char.specOf and ns.char.specOf[cls]
            SetSpec(remembered and ns.specByKey[remembered] and remembered or ns.specsOf[cls][1].k)
        end }
    end
    ShowMenu(anchor, entries)
end

local function SpecMenu(anchor)
    local entries = {}
    local sp = ns.Spec()
    for _, s in ipairs(ns.specsOf[sp.c]) do
        entries[#entries + 1] = { text = s.n, checked = s.k == sp.k, func = function()
            ns.char.specOf = ns.char.specOf or {}
            ns.char.specOf[s.c] = s.k
            SetSpec(s.k)
        end }
    end
    ShowMenu(anchor, entries)
end

local tierButtons, facButtons = {}, {}

local function RefreshTop()
    local sp, T = ns.Spec(), ns.Tier()
    frame.classBtn:SetText(sp.c)
    frame.specBtn:SetText(sp.n)
    -- tiers: one button each
    local tiers = ns.Tiers()
    local x = 0
    for i, t in ipairs(tiers) do
        local b = tierButtons[i]
        if not b then
            b = Button(frame, "", 70)
            tierButtons[i] = b
        end
        b:SetText(t.n)
        b:SetWidth(math.max(60, b:GetFontString():GetStringWidth() + 20))
        b:ClearAllPoints()
        b:SetPoint("LEFT", frame.tierLabel, "RIGHT", 6 + x, 0)
        x = x + b:GetWidth() + 2
        b:SetScript("OnClick", function() ns.char.tier = t.n UI.Refresh() end)
        if T == t then b:LockHighlight() else b:UnlockHighlight() end
        b:Show()
    end
    for i = #tiers + 1, #tierButtons do tierButtons[i]:Hide() end
    for name, b in pairs(facButtons) do
        if ns.char.faction == name then b:LockHighlight() else b:UnlockHighlight() end
        b:SetEnabled(sp.f[name] ~= nil)
    end
    frame.pvp:SetChecked(ns.PvPOn(T))
    local own, n = ns.Progress(T)
    frame.progress:SetText("BiS collected: " .. own .. " / " .. n .. "   (" .. (ns.playerClass or "?") .. ", this character)")
    frame.age:SetText("v" .. ns.VERSION .. "  -  lists " .. ns.DataAge() .. ", r" .. (ns.Data.rv or 0) .. "  -  code format " .. ns.FMT)
    -- the website's view of this list
    local summary = ns.ViewSummary(T)
    frame.site:SetChecked(not ns.db.siteOff)
    if summary == "" then
        frame.siteText:SetText("|cff999999No website settings for this list. On the site: Copy for addon, then Paste from website here.|r")
    elseif ns.db.siteOff then
        frame.siteText:SetText("|cff999999Off (plain lists). From the site: " .. summary .. "|r")
    else
        frame.siteText:SetText(summary)
    end
end

-- ---------------------------------------------------------------- the window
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
    local pt = ns.db.point
    if pt then frame:SetPoint(pt[1], UIParent, pt[2], pt[3], pt[4]) else frame:SetPoint("CENTER") end
    SetBackdrop(frame)
    frame:Hide()
    frame:SetScript("OnHide", HideMenu)
    table.insert(UISpecialFrames, "WowForeverBiSFrame") -- (Escape closes it)

    local title = Text(frame, "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 14, -12)
    title:SetText(ns.TITLE)
    frame.age = Text(frame, "GameFontDisableSmall")
    frame.age:SetPoint("LEFT", title, "RIGHT", 12, -1)
    local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -2, -2)

    -- row 1: class, spec, tier
    local y1 = -40
    local cl = Text(frame, "GameFontNormalSmall")
    cl:SetPoint("TOPLEFT", 14, y1 - 5)
    cl:SetText("Class")
    frame.classBtn = Button(frame, "", 90)
    frame.classBtn:SetPoint("LEFT", cl, "RIGHT", 6, 0)
    frame.classBtn:SetScript("OnClick", function(self) ClassMenu(self) end)
    local sl = Text(frame, "GameFontNormalSmall")
    sl:SetPoint("LEFT", frame.classBtn, "RIGHT", 12, 0)
    sl:SetText("Spec")
    frame.specBtn = Button(frame, "", 190)
    frame.specBtn:SetPoint("LEFT", sl, "RIGHT", 6, 0)
    frame.specBtn:SetScript("OnClick", function(self) SpecMenu(self) end)
    frame.tierLabel = Text(frame, "GameFontNormalSmall")
    frame.tierLabel:SetPoint("LEFT", frame.specBtn, "RIGHT", 12, 0)
    frame.tierLabel:SetText("Tier")

    -- row 2: faction, PvP Rank Items, code for the website
    local y2 = -68
    local fl = Text(frame, "GameFontNormalSmall")
    fl:SetPoint("TOPLEFT", 14, y2 - 5)
    fl:SetText("Faction")
    local prev = fl
    for _, name in ipairs({ "Alliance", "Horde" }) do
        local b = Button(frame, name, 74)
        b:SetPoint("LEFT", prev, "RIGHT", prev == fl and 6 or 2, 0)
        b:SetScript("OnClick", function() ns.char.faction = name UI.Refresh() end)
        facButtons[name] = b
        prev = b
    end
    frame.pvp = CreateFrame("CheckButton", nil, frame, "UICheckButtonTemplate")
    frame.pvp:SetSize(24, 24)
    frame.pvp:SetPoint("LEFT", prev, "RIGHT", 14, 0)
    frame.pvp:SetScript("OnClick", function(self)
        ns.SetPvP(ns.Tier(), self:GetChecked() and true or false)
    end)
    frame.pvp:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("PvP Rank Items")
        GameTooltip:AddLine("Include PvP rank items (honor gear). Off by default. On: Best in slot is Forever Leveling BiS's set with them. Battleground reputation rewards are in the lists either way.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    frame.pvp:SetScript("OnLeave", function() GameTooltip:Hide() end)
    local pl = Text(frame, "GameFontHighlightSmall")
    pl:SetPoint("LEFT", frame.pvp, "RIGHT", 2, 0)
    pl:SetText("PvP Rank Items")
    local paste = Button(frame, "Paste from website", 140)
    paste:SetPoint("TOPRIGHT", -16, y2)
    paste:SetScript("OnClick", function() UI.ShowPaste() end)
    paste:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine("Paste from website")
        GameTooltip:AddLine("On the site click Copy for addon, then paste the code here: your collected items are added, and this window shows the site's view (source filters, Custom list, guide picks, PvP Rank Items).", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    paste:SetScript("OnLeave", function() GameTooltip:Hide() end)
    local exp = Button(frame, "Copy for website", 130)
    exp:SetPoint("RIGHT", paste, "LEFT", -4, 0)
    exp:SetScript("OnClick", function() UI.ShowExport() end)
    exp:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine("Copy for website")
        GameTooltip:AddLine("A code with this character's collected items. On the site: In-game addon box > Paste code from addon. It adds them; nothing on the site is removed.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    exp:SetScript("OnLeave", function() GameTooltip:Hide() end)

    -- row 3: the website's view
    local y4 = -96
    frame.site = CreateFrame("CheckButton", nil, frame, "UICheckButtonTemplate")
    frame.site:SetSize(24, 24)
    frame.site:SetPoint("TOPLEFT", 10, y4)
    frame.site:SetScript("OnClick", function(self)
        ns.db.siteOff = not self:GetChecked() or nil
        UI.Refresh()
    end)
    frame.site:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Website view")
        GameTooltip:AddLine("On: the lists as the site shows them with your settings (pasted with Paste from website). Off: the plain lists.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    frame.site:SetScript("OnLeave", function() GameTooltip:Hide() end)
    local wl = Text(frame, "GameFontNormalSmall")
    wl:SetPoint("LEFT", frame.site, "RIGHT", 2, 0)
    wl:SetText("Website view:")
    frame.siteText = Text(frame, "GameFontHighlightSmall")
    frame.siteText:SetPoint("LEFT", wl, "RIGHT", 6, 0)
    frame.siteText:SetWidth(W - 160)
    frame.siteText:SetHeight(14)
    frame.siteText:SetWordWrap(false)

    -- column heads
    local y3 = -124
    for _, h in ipairs({ { "BiS", COL_BIS }, { "2nd best", COL_OBT }, { "Alternatives", COL_ALT } }) do
        local fs = Text(frame, "GameFontNormalSmall")
        fs:SetPoint("TOPLEFT", 12 + h[2], y3)
        fs:SetText(h[1])
    end

    scroll = CreateFrame("ScrollFrame", "WowForeverBiSScroll", frame, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 12, y3 - 16)
    scroll:SetPoint("BOTTOMRIGHT", -32, 34)
    content = CreateFrame("Frame", nil, scroll)
    content:SetSize(W - 50, 1)
    scroll:SetScrollChild(content)

    frame.progress = Text(frame, "GameFontNormalSmall")
    frame.progress:SetPoint("BOTTOMLEFT", 14, 14)
    local foot = Text(frame, "GameFontDisableSmall", "RIGHT")
    foot:SetPoint("BOTTOMRIGHT", -16, 14)
    foot:SetText("Right-click an item: collected on / off.  Lists: Forever Leveling BiS by Thunder.")
end

function UI.Refresh()
    if not (frame and frame:IsShown()) then return end
    RefreshTop()
    Layout()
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
function UI.ShowExport()
    if not exportFrame then
        local f = CreateFrame("Frame", "WowForeverBiSExport", UIParent, BT)
        f:SetSize(460, 130)
        f:SetPoint("CENTER", 0, 120)
        f:SetFrameStrata("DIALOG")
        f:SetToplevel(true)
        f:EnableMouse(true)
        SetBackdrop(f, 1)
        table.insert(UISpecialFrames, "WowForeverBiSExport")
        local t = Text(f, "GameFontNormal")
        t:SetPoint("TOPLEFT", 14, -12)
        t:SetText("Copy for website")
        local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
        close:SetPoint("TOPRIGHT", -2, -2)
        f.info = Text(f, "GameFontHighlightSmall")
        f.info:SetPoint("TOPLEFT", 14, -34)
        f.info:SetWidth(430)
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
        local how = Text(f, "GameFontDisableSmall")
        how:SetPoint("TOPLEFT", 14, -92)
        how:SetWidth(430)
        how:SetText("Press Ctrl+C, then on the site: In-game addon box > Paste code from addon (needs your profile code). It adds these items; it never removes any.")
        exportFrame = f
    end
    local code, n = ns.ExportCode()
    exportFrame.code = code
    exportFrame.info:SetText(n .. " collected " .. (ns.playerClass or "") .. " item(s) of this character (code format " .. ns.FMT .. "):")
    exportFrame.eb:SetText(code)
    exportFrame:Show()
    exportFrame.eb:SetFocus()
    exportFrame.eb:HighlightText()
end

-- ---------------------------------------------------------------- the code from the website
function UI.ShowPaste()
    if not pasteFrame then
        local f = CreateFrame("Frame", "WowForeverBiSPaste", UIParent, BT)
        f:SetSize(460, 200)
        f:SetPoint("CENTER", 0, 120)
        f:SetFrameStrata("DIALOG")
        f:SetToplevel(true)
        f:EnableMouse(true)
        SetBackdrop(f, 1)
        table.insert(UISpecialFrames, "WowForeverBiSPaste")
        local t = Text(f, "GameFontNormal")
        t:SetPoint("TOPLEFT", 14, -12)
        t:SetText("Paste from website")
        local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
        close:SetPoint("TOPRIGHT", -2, -2)
        local info = Text(f, "GameFontHighlightSmall")
        info:SetPoint("TOPLEFT", 14, -34)
        info:SetWidth(430)
        info:SetText("On the site click Copy for addon, then paste here (Ctrl+V). It applies by itself.")
        local eb = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
        eb:SetSize(420, 22)
        eb:SetPoint("TOPLEFT", 20, -56)
        eb:SetAutoFocus(false)
        eb:SetMaxLetters(0)
        eb:SetScript("OnEscapePressed", function() f:Hide() end)
        f.eb = eb
        f.result = Text(f, "GameFontHighlightSmall")
        f.result:SetPoint("TOPLEFT", 14, -88)
        f.result:SetWidth(430)
        f.result:SetSpacing(2)
        local function Apply()
            local text = eb:GetText()
            if text == "" or text == f.applied then return end
            f.applied = text
            local ok, lines = ns.ApplyCode(text)
            f.result:SetText((ok and "|cff4cff4c" or "|cffff5555") .. table.concat(lines, "\n") .. "|r")
            print("|cff33ff99" .. ns.TITLE .. "|r: " .. table.concat(lines, " "))
            if ok then eb:SetText("") f.applied = nil end
        end
        -- a paste arrives as one change: apply it right away (Enter and the button apply too)
        eb:SetScript("OnTextChanged", function(self, user)
            if user and #self:GetText() > 20 then Apply() end
        end)
        eb:SetScript("OnEnterPressed", Apply)
        local go = Button(f, "Apply", 80)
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
