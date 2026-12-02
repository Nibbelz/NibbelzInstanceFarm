-- Instances.lua: the dungeons and raids you were in, and the instance limit
-- (5 dungeons per hour, account-wide; raids do not count).
--
-- Entering: on loading into a dungeon or raid an entry is made (name, character,
-- time, money and XP at the start). Leaving: on loading out or logging out, the end
-- time and the gold and XP gained are saved.
-- Same instance: the GUID of every enemy carries the instance's own number. When
-- you come back into an instance you were just in (after dying, a disconnect, a
-- quick hop out), the new entry is merged into the old one instead of counting twice.
-- Approach inspired by NovaInstanceTracker; this is an own implementation.
local _, ns = ...
local St, L = ns.St, ns.L

local format, floor, max, min = string.format, math.floor, math.max, math.min
local tinsert, tremove = table.insert, table.remove

local IT = {}
ns.Instances = IT

local HOUR_LIMIT = 5      -- dungeons per hour (WoW Forever, like Classic)
local KEEP = 100          -- entries kept: nothing is removed until there are more than 100,
                          -- then only the oldest one goes (no time limit, no reset clears it)
local Plain = function(v, kind) return ns.Plain(v, kind) end

local function List()
    ns.db.instances = ns.db.instances or {}
    return ns.db.instances
end

local current             -- the entry of the instance you are in, or nil
local bar                 -- the small limit bar (see "The bar" below)
local guidEvents, WatchGUIDs   -- enemy events while the instance number is unknown (see Events)

-------------------------------------------------------------------------------
--  Counting
-------------------------------------------------------------------------------
-- Dungeons count for the limit, raids do not.
local function Counts(e) return e.kind ~= "raid" end

-- The time an entry counts from: when you left it (or entered, while still inside).
local function CountTime(e) return (e.left and e.left > 0) and e.left or e.t end

-- The counts are kept until the list changes (IT.changes goes up) or an entry
-- leaves the hour / the day window (cache.until): the bar, the window and the
-- minimap tooltip ask every second, the list is walked only when needed.
IT.changes = 0
local cache = { changes = -1, untilT = 0 }
local function Changed()
    IT.changes = IT.changes + 1
    ns.Notify()
end

-- Dungeons in the last hour and the last 24 hours; seconds until the next one is
-- free (0 = now).
function IT:Lockout()
    local now = time()
    if cache.changes ~= IT.changes or now >= cache.untilT then
        local hour, day, oldest, nextChange = 0, 0, nil, now + 86400
        for _, e in ipairs(List()) do
            if Counts(e) then
                local t = CountTime(e)
                if now - t < 86400 then
                    day = day + 1
                    nextChange = min(nextChange, t + 86400)
                    if now - t < 3600 then
                        hour = hour + 1
                        oldest = oldest and min(oldest, t) or t   -- the one that frees up first
                        nextChange = min(nextChange, t + 3600)
                    end
                elseif e.t < now - 86400 then
                    break   -- newest first: everything after this is older still
                end
            end
        end
        cache.hour, cache.day, cache.oldest = hour, day, oldest
        cache.changes, cache.untilT = IT.changes, nextChange
    end
    local wait = 0
    if cache.hour >= HOUR_LIMIT and cache.oldest then wait = max(0, cache.oldest + 3600 - now) end
    return cache.hour, cache.day, wait
end

local function Clock(secs)
    secs = floor(max(0, secs or 0))
    if secs >= 3600 then return format("%d:%02d:%02d", floor(secs / 3600), floor(secs % 3600 / 60), secs % 60) end
    return format("%d:%02d", floor(secs / 60), secs % 60)
end
IT.Clock = Clock

-- "3/5 this hour" (red when full), with the wait when the limit is reached.
function IT:LockoutText()
    local hour, _, wait = self:Lockout()
    local color = hour >= HOUR_LIMIT and "|cffff5544" or (hour >= HOUR_LIMIT - 1 and "|cffffbb33" or "|cff66dd66")
    local text = format("%s%d/%d|r %s", color, hour, HOUR_LIMIT, L["this hour"])
    if wait > 0 then text = text .. "  ·  " .. format(L["next free in %s"], Clock(wait)) end
    return text
end

-------------------------------------------------------------------------------
--  Entering and leaving
-------------------------------------------------------------------------------
local function XPNow()
    return UnitLevel("player") or 0, UnitXP("player") or 0, UnitXPMax("player") or 0
end

-- Close the entry of the instance you were in: end time, gold and XP gained.
local function Close(e)
    if not e or (e.left and e.left > 0) then return end
    e.left = time()
    e.money = GetMoney() - (e.money0 or GetMoney())
    local lvl, xp = XPNow()
    if e.lvl0 and lvl == e.lvl0 then
        e.xp = max(0, xp - (e.xp0 or xp))
    elseif e.lvl0 and lvl > e.lvl0 then
        e.xp = (e.xpMax0 or 0) - (e.xp0 or 0) + xp   -- a level up inside: rest of the old level + the new XP
        e.levels = lvl - e.lvl0
    end
    Changed()
end

local function Announce(e, again)
    if ns.db.opts.instMsg == false then return end
    local what = again and L["Back in %s"] or L["Entered %s"]
    ns.Print(format(what, "|cffffffff" .. e.name .. "|r") .. "  ·  " .. IT:LockoutText())
end

-- A new entry at the top of the list (money, level and XP now).
local function NewEntry(name, id, diff, diffName, kind)
    local list = List()
    local lvl, xp, xpMax = XPNow()
    local _, class = UnitClass("player")
    local e = {
        name = name, id = id, diff = diff, diffName = diffName,
        kind = kind, char = ns.MyName(), class = Plain(class, "string"),
        t = time(), money0 = GetMoney(), lvl0 = lvl, xp0 = xp, xpMax0 = xpMax,
    }
    tinsert(list, 1, e)
    while #list > KEEP do tremove(list) end
    return e
end

local function Enter(isReload, isLogin)
    local inInstance, kind = IsInInstance()
    if not (inInstance and (kind == "party" or kind == "raid")) then return end
    local name, _, diff, diffName, _, _, _, id = GetInstanceInfo()
    id = Plain(id, "number")
    name = Plain(name, "string") or "?"
    local list = List()
    local last = list[1]
    local me = ns.MyName()
    local lastOpen = last and not (last.left and last.left > 0)
    -- A /reload inside: the open entry of this instance goes on.
    if not isLogin and lastOpen and last.id == id then
        current = last
        return
    end
    -- Logged in inside (also after a disconnect): the group may have reset the
    -- instance while you were offline, and the game tells you nothing. Like Nova
    -- Instance Tracker, this counts as a new instance; the first enemy or spell
    -- cast shows the instance's number, and when it is the one of the entry
    -- before, the two are merged again ("Same instance as before", CheckGUID).
    if isLogin then
        if lastOpen then
            -- Never closed (a disconnect or a crash): close it now.
            if last.char == me then Close(last) else last.left = time() end
        end
        current = NewEntry(name, id, Plain(diff, "number"), Plain(diffName, "string"), kind)
        if ns.db.opts.instMsg ~= false then
            ns.Print(format(L["Logged in inside %s"], "|cffffffff" .. name .. "|r") .. "  ·  " .. IT:LockoutText())
        end
        Changed()
        return
    end
    -- From one instance straight into another: close the old one first.
    if current and current.id ~= id then Close(current) end
    -- Back within a few minutes after leaving the same instance with this character
    -- (died and ran back, hopped out): probably the same entry. But it may have been
    -- reset meanwhile: the first enemy or cast decides (CheckGUID), so this needs the
    -- old instance's number. Without it, it is a new entry (and merged back if the
    -- number turns out the same).
    if last and last.id == id and last.char == me and last.uid and last.left and time() - last.left < 300 and not last.reset then
        last.prevLeft = last.left
        last.checkUid = last.uid
        last.uid = nil
        last.left = nil
        current = last
        Announce(last, true)
        Changed()
        return
    end
    current = NewEntry(name, id, Plain(diff, "number"), Plain(diffName, "string"), kind)
    if not isReload then Announce(current) end
    Changed()
end

local function Leave()
    if current then
        -- Left again before an enemy told us which instance it was: keep it as the same.
        if current.checkUid then
            current.uid, current.checkUid, current.prevLeft = current.checkUid, nil, nil
        end
        Close(current)
    end
    current = nil
end

-------------------------------------------------------------------------------
--  Same instance: the instance's own number in the enemies' GUIDs
--  ("Creature-0-<server>-<map>-<instance>-<npc>-<spawn>") and in spell casts
--  ("Cast-<type>-<server>-<map>-<instance>-<spell>-<cast>"), also your own: any
--  spell you or the group cast inside tells it, no enemy needed.
-------------------------------------------------------------------------------
local function CheckGUID(guid)
    local e = current
    if not e or e.uid then return end
    guid = Plain(guid, "string")
    if not guid then return end
    local kind, _, _, _, uid = strsplit("-", guid)
    if kind ~= "Creature" and kind ~= "Cast" then return end
    uid = tonumber(uid)
    if not uid or uid <= 0 then return end
    -- Came back after a short time: is it really the instance we were in?
    if e.checkUid then
        if uid == e.checkUid then
            e.uid, e.checkUid, e.prevLeft = uid, nil, nil   -- yes: the same, counted once
            return
        end
        -- No: it was reset meanwhile. The old entry ends where it ended, this is a new one.
        e.left, e.uid = e.prevLeft or time(), e.checkUid
        e.checkUid, e.prevLeft = nil, nil
        local n = NewEntry(e.name, e.id, e.diff, e.diffName, e.kind)
        n.uid = uid
        current = n
        if ns.db.opts.instMsg ~= false then
            ns.Print(format(L["%s was reset: a new instance"], "|cffffffff" .. n.name .. "|r") .. "  ·  " .. IT:LockoutText())
        end
        Changed()
        return
    end
    local list = List()
    local prev = list[2]
    if list[1] == e and prev and prev.id == e.id and prev.uid == uid and not prev.reset then
        -- The same instance as the entry before: merge, count once.
        prev.left = nil
        prev.money0 = prev.money0 or e.money0
        tremove(list, 1)
        current = prev
        ns.Print(format(L["Same instance as before: %s counted once"], prev.name) .. "  ·  " .. IT:LockoutText())
        Changed()
        return
    end
    e.uid = uid
end

-- A unit's GUID: enemies and NPCs only. Pets and companions belong to players and
-- may carry the number of the place they were summoned in.
local function CheckUnit(unit)
    if not current or current.uid then return end
    local ok, pc = pcall(UnitPlayerControlled, unit)
    if ok and pc == true then return end
    local ok2, guid = pcall(UnitGUID, unit)
    if ok2 then CheckGUID(guid) end
end

-- "X has been reset." (the game's own line): the instances before count as reset,
-- so going in again is a new instance even with the same number.
local resetPattern
local function OnSystem(text)
    text = Plain(text, "string")
    if not text then return end
    if not resetPattern then
        local f = INSTANCE_RESET_SUCCESS or "%s has been reset."
        resetPattern = "^" .. f:gsub("[%(%)%.%+%-%*%?%[%]%^%$]", "%%%0"):gsub("%%s", "(.+)") .. "$"
    end
    local name = text:match(resetPattern)
    if not name then return end
    for _, e in ipairs(List()) do
        if e.name == name and e.left and e.left > 0 then e.reset = true end
    end
end

-------------------------------------------------------------------------------
--  Window
-------------------------------------------------------------------------------
local W, H = 460, 440
local frame, list, head, sub, allBox

local function Rows()
    local rows = {}
    local me = ns.MyName()
    local all = ns.db.opts.instAll ~= false
    for i, e in ipairs(List()) do
        if all or e.char == me then rows[#rows + 1] = { e = e, index = i } end
    end
    if #rows == 0 then rows[1] = { empty = true } end
    return rows
end

local function Duration(e)
    local stop = (e.left and e.left > 0) and e.left or time()
    return stop - e.t
end

local function Make(l)
    local row = CreateFrame("Button", nil, l)
    St.RowBackground(row)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row.title = St.Text(row, 11)
    row.title:SetPoint("TOPLEFT", 8, -4)
    row.title:SetPoint("RIGHT", row, "RIGHT", -110, 0)
    row.sub = St.Text(row, 10)
    row.sub:SetPoint("TOPLEFT", row.title, "BOTTOMLEFT", 0, -3)
    row.sub:SetPoint("RIGHT", row, "RIGHT", -8, 0)
    row.sub:SetTextColor(1, 1, 1, 0.55)
    row.value = St.Text(row, 11, "RIGHT")
    row.value:SetPoint("TOPRIGHT", -8, -4)
    row.empty = St.Text(row, 11, "CENTER")
    row.empty:SetPoint("CENTER")
    row.empty:SetTextColor(1, 1, 1, 0.45)
    row.sep = St.Fill(row, { 1, 1, 1, 0.07 }, "BORDER")
    row.sep:SetPoint("BOTTOMLEFT", 6, 1); row.sep:SetPoint("BOTTOMRIGHT", -6, 1); row.sep:SetHeight(1)
    row:SetScript("OnClick", function(self, button)
        local item = self.item
        if not (item and item.e) or button ~= "RightButton" then return end
        St.ContextMenu({
            { L["Delete this entry"], function()
                local listData = List()
                for i, e in ipairs(listData) do
                    if e == item.e then tremove(listData, i) break end
                end
                if current == item.e then current = nil end
                IT:Refresh(true)
                Changed()
            end, true },
            { CANCEL or "Cancel", function() end },
        })
    end)
    row:SetScript("OnEnter", function(self)
        self:PaintState(false)
        local e = self.item and self.item.e
        if not e then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(e.name .. (e.diffName and e.diffName ~= "" and ("  |cff9a9a9a" .. e.diffName .. "|r") or ""))
        GameTooltip:AddDoubleLine(L["Character"], ns.ClassName(e.char, e.class), 1, 1, 1)
        GameTooltip:AddDoubleLine(L["Entered"], ns.DayLabel(e.t) .. " " .. ns.Clock(e.t), 1, 1, 1, 1, 1, 1)
        if e.left and e.left > 0 then
            GameTooltip:AddDoubleLine(L["Left"], ns.Clock(e.left), 1, 1, 1, 1, 1, 1)
        else
            GameTooltip:AddLine(L["You are still inside"], 0.4, 0.9, 0.4)
        end
        GameTooltip:AddDoubleLine(L["Time"], Clock(Duration(e)), 1, 1, 1, 1, 1, 1)
        if e.money then GameTooltip:AddDoubleLine(L["Money looted"], ns.Money(max(0, e.money)), 1, 1, 1, 1, 1, 1) end
        if e.xp and e.xp > 0 then GameTooltip:AddDoubleLine(L["XP gained"], tostring(e.xp), 1, 1, 1, 1, 1, 1) end
        if e.levels then GameTooltip:AddDoubleLine(L["Levels gained"], tostring(e.levels), 1, 1, 1, 1, 1, 1) end
        if e.kind == "raid" then GameTooltip:AddLine(L["Raids do not count for the instance limit."], 0.6, 0.6, 0.6, true) end
        if e.reset then GameTooltip:AddLine(L["Reset afterwards"], 0.6, 0.6, 0.6) end
        GameTooltip:AddLine(L["Right-click: delete this entry"], 0.6, 0.6, 0.6)
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function(self)
        self:PaintState(false)
        GameTooltip:Hide()
    end)
    return row
end

local function Fill(row, item)
    row:PaintState(false)
    row.empty:SetShown(item.empty or false)
    row.title:SetShown(not item.empty)
    row.sub:SetShown(not item.empty)
    row.value:SetShown(not item.empty)
    row.sep:SetShown(not item.empty)
    if item.empty then
        row.empty:SetText(L["No instances yet"])
        return
    end
    local e = item.e
    local open = not (e.left and e.left > 0)
    local counts = Counts(e) and (time() - CountTime(e) < 3600)
    -- Dungeons that still count for this hour's limit are marked.
    local mark = counts and "|cffffbb33*|r " or ""
    row.title:SetText(mark .. e.name .. (e.kind == "raid" and ("  |cff9a9a9a(" .. L["raid"] .. ")|r") or ""))
    row.title:SetTextColor(1, 1, 1, 0.95)
    local parts = { ns.DayLabel(e.t) .. " " .. ns.Clock(e.t), Clock(Duration(e)) }
    if ns.db.opts.instAll ~= false then parts[#parts + 1] = ns.ClassName(e.char, e.class) end
    row.sub:SetText(table.concat(parts, "  ·  "))
    if open then
        row.value:SetText("|cff66dd66" .. L["inside"] .. "|r")
    else
        row.value:SetText(e.money and e.money > 0 and ns.Money(e.money) or "")
    end
end

function IT:Refresh(keepOffset)
    if not (frame and frame:IsShown()) then return end
    local hour, day = self:Lockout()
    head:SetText(self:LockoutText())
    -- The limit is per account: every character of it counts, whatever the list shows.
    sub:SetText(L["Account-wide"] .. "  ·  " .. format(L["%d dungeons in the last 24 hours"], day)
        .. "   |cffffbb33*|r " .. L["counts this hour"])
    allBox:SetChecked(ns.db.opts.instAll ~= false)
    list:SetData(Rows(), keepOffset)
end

local function Init()
    frame = St.Window("NibbelzInstanceFarmInstancesFrame", W, H, L["Instances"], "instances")
    frame:Place({ "CENTER", UIParent, "CENTER", -280, 40 })
    St.Resizable(frame, 360, 300, 900, 1000, function() IT:Refresh(true) end)
    frame:SetScale(ns.db.opts.scale or 1)
    frame:SetFrameStrata("HIGH")
    frame:Hide()
    tinsert(UISpecialFrames, "NibbelzInstanceFarmInstancesFrame")

    local logo = frame.bar:CreateTexture(nil, "OVERLAY")
    logo:SetSize(16, 16)
    logo:SetPoint("LEFT", 10, 0)
    logo:SetTexture("Interface\\Icons\\Spell_Arcane_PortalOrgrimmar")
    logo:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    frame.title:ClearAllPoints()
    frame.title:SetPoint("LEFT", logo, "RIGHT", 6, 0)
    local clear = St.Button(frame.bar, L["Delete all"], 90, 18, function()
        St.Confirm(L["Delete the whole instance list? This cannot be undone."], function() IT:ClearAll() end)
    end)
    clear.danger = true
    if clear.Paint then clear:Paint() end
    clear:SetPoint("RIGHT", frame.close, "LEFT", -8, 0)

    head = St.Text(frame, 14)
    head:SetPoint("TOPLEFT", 12, -38)
    head:SetPoint("RIGHT", frame, "RIGHT", -12, 0)
    sub = St.Text(frame, 10)
    sub:SetPoint("TOPLEFT", 12, -60)
    sub:SetPoint("RIGHT", frame, "RIGHT", -12, 0)
    sub:SetTextColor(1, 1, 1, St.DIM + 0.15)

    allBox = St.Checkbox(frame, L["All characters"], function(on)
        ns.db.opts.instAll = on
        IT:Refresh()
    end)
    allBox:SetPoint("TOPLEFT", 8, -76)
    allBox:SetWidth(200)

    local inset = CreateFrame("Frame", nil, frame)
    inset:SetPoint("TOPLEFT", 8, -102)
    inset:SetPoint("BOTTOMRIGHT", -8, 8)
    local bg = St.Fill(inset, St.INSET)
    bg:SetAllPoints()
    St.Border(inset, 0.06)
    list = St.List(inset, 36, Make, Fill)
    list:SetPoint("TOPLEFT", 4, -4)
    list:SetPoint("BOTTOMRIGHT", -4, 14)

    -- The wait until the next instance counts down.
    -- Once a second, only while the window is open: the countdown at the top, and the
    -- visible rows only when something in them moves (the time inside the current
    -- instance, an entry leaving the hour). The list is rebuilt only on a change.
    local ticker, lastHour
    local function Tick()
        local hour = IT:Lockout()
        head:SetText(IT:LockoutText())
        if current or hour ~= lastHour then list:Refresh() end
        lastHour = hour
    end
    -- HookScript: St.Resizable above already hooks OnShow (keeps the size grip on top).
    frame:HookScript("OnShow", function()
        IT:Refresh()
        lastHour = IT:Lockout()
        if not ticker then ticker = C_Timer.NewTicker(1, Tick) end
    end)
    frame:HookScript("OnHide", function()
        if ticker then ticker:Cancel(); ticker = nil end
    end)
    ns.Listen(function()
        if frame:IsShown() then ns.Debounce("instances", 0.3, function() IT:Refresh(true) end) end
    end)
end

function IT:Toggle()
    if not ns.db then return end
    if not IT:Enabled() then
        ns.Print(L["The instance tracker is switched off (/nif)."])
        return
    end
    if not frame then Init() end
    frame:SetShown(not frame:IsShown())
    if frame:IsShown() then frame:Raise() end
end

function IT:ApplyScale()
    if frame then frame:SetScale(ns.db.opts.scale or 1) end
    if bar then bar:SetScale(ns.db.opts.scale or 1) end
end

function IT:ClearAll()
    wipe(List())
    current = nil
    self:Refresh()
    Changed()
end

-------------------------------------------------------------------------------
--  The bar: a small window with just the limit. "2/5 Instances" and five
--  segments; when full "5/5 · next free in 12:34". Drag to move, click to open
--  the instance list, right-click to hide (/inst bar or the options bring it back).
-------------------------------------------------------------------------------
local SEG_W, SEG_H, GAP = 22, 6, 3

local function PaintBar()
    if not bar then return end
    local hour, _, wait = IT:Lockout()
    -- Nothing changed since the last paint (same count, no countdown running): done.
    if bar.lastHour == hour and wait == 0 and bar.lastWait == 0 then return end
    bar.lastHour, bar.lastWait = hour, wait
    local full = hour >= HOUR_LIMIT
    local r, g, b = St.Accent()
    if full then r, g, b = 1, 0.33, 0.27 elseif hour == HOUR_LIMIT - 1 then r, g, b = 1, 0.73, 0.2 end
    for i, seg in ipairs(bar.segs) do
        if i <= hour then seg:SetColorTexture(r, g, b, 0.95) else seg:SetColorTexture(1, 1, 1, 0.12) end
    end
    local text = format("%d/%d %s", min(hour, HOUR_LIMIT), HOUR_LIMIT, L["Instances"])
    if wait > 0 then text = text .. "  |cffff7766" .. format(L["next free in %s"], Clock(wait)) .. "|r" end
    bar.text:SetText(text)
    bar:SetWidth(max(HOUR_LIMIT * (SEG_W + GAP) - GAP + 16, bar.text:GetStringWidth() + 16))
end

local function BuildBar()
    bar = CreateFrame("Button", "NibbelzInstanceFarmBar", UIParent)
    bar:SetSize(150, 36)
    bar:SetFrameStrata("MEDIUM")
    bar:SetClampedToScreen(true)
    bar:SetMovable(true)
    bar:EnableMouse(true)
    bar:RegisterForDrag("LeftButton")
    bar:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    local bg = St.Fill(bar, { 0, 0, 0, 0.55 })
    bg:SetAllPoints()
    St.Border(bar, 0.12)
    bar.text = St.Text(bar, 11, "CENTER")
    bar.text:SetPoint("TOP", 0, -5)
    bar.segs = {}
    for i = 1, HOUR_LIMIT do
        local seg = bar:CreateTexture(nil, "ARTWORK")
        seg:SetSize(SEG_W, SEG_H)
        seg:SetPoint("BOTTOMLEFT", bar, "BOTTOM", -(HOUR_LIMIT * (SEG_W + GAP) - GAP) / 2 + (i - 1) * (SEG_W + GAP), 6)
        bar.segs[i] = seg
    end
    local p = ns.db.pos.instBar
    if type(p) == "table" and p[1] then
        bar:SetPoint(p[1], UIParent, p[2], p[3], p[4])
    else
        bar:SetPoint("TOP", UIParent, "TOP", 0, -120)
    end
    bar:SetScale(ns.db.opts.scale or 1)
    bar:SetScript("OnDragStart", function(self) self:StartMoving() end)
    bar:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, relPoint, x, y = self:GetPoint()
        ns.db.pos.instBar = { point, relPoint, x, y }
    end)
    bar:SetScript("OnClick", function(_, button)
        if button == "RightButton" then
            IT:SetBarShown(false)
        else
            IT:Toggle()
        end
    end)
    bar:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine(L["Instances"])
        GameTooltip:AddLine(IT:LockoutText(), 1, 1, 1)
        GameTooltip:AddLine(L["Click: instance list. Drag: move. Right-click: hide."], 0.6, 0.6, 0.6, true)
        GameTooltip:Show()
    end)
    bar:SetScript("OnLeave", function() GameTooltip:Hide() end)
    -- Once a second while shown: the count and the countdown.
    local acc = 0
    bar:SetScript("OnUpdate", function(_, elapsed)
        acc = acc + elapsed
        if acc >= 1 then acc = 0; PaintBar() end
    end)
end

-- Show or hide the bar (opts.instBar, off by default).
function IT:SetBarShown(on)
    ns.db.opts.instBar = on or nil
    if on and IT:Enabled() then
        if not bar then BuildBar() end
        bar:Show()
        PaintBar()
    elseif bar then
        bar:Hide()
    end
    if ns.Options and ns.Options.Sync then ns.Options:Sync() end
end

function IT:BarShown() return ns.db and ns.db.opts.instBar == true end

-------------------------------------------------------------------------------
--  Events
-------------------------------------------------------------------------------
-- The enemy events (target, mouseover, nameplates) are only listened to while the
-- current instance's number is still unknown: usually the first enemy in sight.
guidEvents = CreateFrame("Frame")
guidEvents:SetScript("OnEvent", function(self, event, unit, castGUID)
    if not (current and not current.uid) then
        WatchGUIDs(false)
        return
    end
    if event == "UNIT_SPELLCAST_SUCCEEDED" or event == "UNIT_SPELLCAST_START" then CheckGUID(castGUID)
    elseif event == "PLAYER_TARGET_CHANGED" then CheckUnit("target")
    elseif event == "UPDATE_MOUSEOVER_UNIT" then CheckUnit("mouseover")
    elseif type(unit) == "string" then CheckUnit(unit) end
    if not (current and not current.uid) then WatchGUIDs(false) end
end)
WatchGUIDs = function(on)
    if on and not guidEvents.on then
        for _, e in ipairs({ "PLAYER_TARGET_CHANGED", "UPDATE_MOUSEOVER_UNIT", "NAME_PLATE_UNIT_ADDED",
                "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_SUCCEEDED" }) do
            pcall(guidEvents.RegisterEvent, guidEvents, e)
        end
        guidEvents.on = true
    elseif not on and guidEvents.on then
        guidEvents:UnregisterAllEvents()
        guidEvents.on = false
    end
end

-- opts.instOn (on unless false): switched off, the tracker does nothing at all: no
-- events, no entries, no bar, no window, no tooltip line, no chat lines. The list
-- already saved stays.
function IT:Enabled() return not (ns.db and ns.db.opts.instOn == false) end

local events = CreateFrame("Frame")
local TRACK_EVENTS = { "PLAYER_ENTERING_WORLD", "PLAYER_LOGOUT", "CHAT_MSG_SYSTEM" }

function IT:SetEnabled(on)
    ns.db.opts.instOn = on and true or false
    for _, e in ipairs(TRACK_EVENTS) do
        if on then pcall(events.RegisterEvent, events, e) else events:UnregisterEvent(e) end
    end
    if on then
        -- Switched on inside an instance: start counting it now.
        local inInstance, kind = IsInInstance()
        if inInstance and (kind == "party" or kind == "raid") then
            Enter(true)
            WatchGUIDs(current ~= nil and not current.uid)
        end
        if IT:BarShown() then IT:SetBarShown(true) end
    else
        Leave()
        WatchGUIDs(false)
        if frame then frame:Hide() end
        if bar then bar:Hide() end
    end
end

-- At login: listen only when switched on.
local boot = CreateFrame("Frame")
boot:RegisterEvent("PLAYER_LOGIN")
boot:SetScript("OnEvent", function()
    if not ns.db then return end
    for _, e in ipairs(TRACK_EVENTS) do
        if IT:Enabled() then pcall(events.RegisterEvent, events, e) end
    end
end)
events:SetScript("OnEvent", function(_, event, a1, a2)
    if not ns.db then return end
    if event == "PLAYER_ENTERING_WORLD" then
        local isLogin, isReload = a1, a2
        C_Timer.After(0.5, function()
            local inInstance, kind = IsInInstance()
            if inInstance and (kind == "party" or kind == "raid") then
                Enter(isReload, isLogin and not isReload)
            else
                Leave()
            end
            WatchGUIDs(current ~= nil and not current.uid)
            IT:Refresh(true)
            -- The bar, if switched on: shown after login, repainted on every zone change.
            if IT:BarShown() then IT:SetBarShown(true) end
        end)
    elseif event == "PLAYER_LOGOUT" then
        Leave()
    elseif event == "CHAT_MSG_SYSTEM" then
        OnSystem(a1)
    end
end)
