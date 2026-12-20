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
local DAY_LIMIT = 30      -- dungeons per 24 hours: not on WoW Forever (Nova Instance Tracker counts
                          -- none there either), so only when switched on (opts.instDaily)
IT.HOUR_LIMIT, IT.DAY_LIMIT = HOUR_LIMIT, DAY_LIMIT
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
-- e.same: the same instance (same number) as an earlier entry, which counts already.
local function Counts(e) return e.kind ~= "raid" and not e.same end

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
    if IT.WatchFree then IT.WatchFree() end
end

local function DailyOn() return ns.db.opts.instDaily == true end

-- Dungeons in the last hour and the last 24 hours; seconds until the next one is
-- free (0 = now): the hour limit, and the day limit when switched on.
-- cache.slots: the times the dungeons of this hour count from, oldest first (the
-- first one frees up first).
function IT:Lockout()
    local now = time()
    if cache.changes ~= IT.changes or now >= cache.untilT then
        local hour, day, nextChange = 0, 0, now + 86400
        local slots, dayTimes = {}, {}
        for _, e in ipairs(List()) do
            if Counts(e) then
                local t = CountTime(e)
                if now - t < 86400 then
                    day = day + 1
                    dayTimes[#dayTimes + 1] = t
                    nextChange = min(nextChange, t + 86400)
                    if now - t < 3600 then
                        hour = hour + 1
                        slots[#slots + 1] = t
                        nextChange = min(nextChange, t + 3600)
                    end
                elseif e.t < now - 86400 then
                    break   -- newest first: everything after this is older still
                end
            end
        end
        table.sort(slots)
        table.sort(dayTimes)
        cache.hour, cache.day, cache.slots = hour, day, slots
        -- Day limit full: the one that frees up a place is the (day - limit + 1)th oldest.
        cache.dayFree = day >= DAY_LIMIT and dayTimes[day - DAY_LIMIT + 1] or nil
        cache.changes, cache.untilT = IT.changes, nextChange
    end
    local wait = 0
    if cache.hour >= HOUR_LIMIT and cache.slots[cache.hour - HOUR_LIMIT + 1] then
        wait = max(0, cache.slots[cache.hour - HOUR_LIMIT + 1] + 3600 - now)
    end
    if DailyOn() and cache.dayFree then wait = max(wait, cache.dayFree + 86400 - now) end
    return cache.hour, cache.day, wait
end

-- The dungeons that take a place this hour, the one that frees up first first:
-- { e = entry, free = time it frees up, inside = still inside (counts from leaving) }.
function IT:Active()
    local now, out = time(), {}
    for _, e in ipairs(List()) do
        if Counts(e) then
            local t = CountTime(e)
            if now - t < 3600 then
                out[#out + 1] = { e = e, free = t + 3600, inside = not (e.left and e.left > 0) }
            elseif e.t < now - 86400 then
                break
            end
        end
    end
    table.sort(out, function(a, b) return a.free < b.free end)
    return out
end

-- Tooltip lines: each active dungeon and when it frees up.
function IT:AddActiveLines(tip)
    local active, now = self:Active(), time()
    if #active == 0 then
        tip:AddLine(L["No dungeon counts right now."], 0.6, 0.6, 0.6)
        return
    end
    for _, a in ipairs(active) do
        local left = a.e.name .. "  |cff9a9a9a" .. Ambiguate(a.e.char or "?", "short") .. "|r"
        local right = a.inside and ("|cff66dd66" .. L["inside"] .. "|r")
            or format(L["free in %s (%s)"], IT.Clock(a.free - now), ns.Clock(a.free))   -- IT.Clock: defined below
        tip:AddDoubleLine(left, right, 1, 1, 1, 1, 1, 1)
    end
end

local function Clock(secs)
    secs = floor(max(0, secs or 0))
    if secs >= 3600 then return format("%d:%02d:%02d", floor(secs / 3600), floor(secs % 3600 / 60), secs % 60) end
    return format("%d:%02d", floor(secs / 60), secs % 60)
end
IT.Clock = Clock

-- "3/5 this hour" (red when full), with the wait when the limit is reached.
function IT:LockoutText()
    local hour, day, wait = self:Lockout()
    local color = hour >= HOUR_LIMIT and "|cffff5544" or (hour >= HOUR_LIMIT - 1 and "|cffffbb33" or "|cff66dd66")
    local text = format("%s%d/%d|r %s", color, hour, HOUR_LIMIT, L["this hour"])
    local dayText = self:DayText()
    if dayText then text = text .. "  ·  " .. dayText end
    if wait > 0 then text = text .. "  ·  " .. format(L["next free in %s"], Clock(wait)) end
    return text
end

-- "27/30 today" once the day limit comes near (from 25), else nil.
function IT:DayText()
    if not DailyOn() then return nil end
    local _, day = self:Lockout()
    if day < DAY_LIMIT - 5 then return nil end
    local color = day >= DAY_LIMIT and "|cffff5544" or "|cffffbb33"
    return format("%s%d/%d|r %s", color, day, DAY_LIMIT, L["in 24 hours"])
end

-------------------------------------------------------------------------------
--  Warnings: the limit is reached, a place is free again (opts.instAlerts)
-------------------------------------------------------------------------------
local function Alert(text)
    if ns.db.opts.instMsg ~= false then ns.Print(text) end
    if ns.db.opts.instAlerts == false then return end
    if RaidNotice_AddMessage and RaidWarningFrame then
        pcall(RaidNotice_AddMessage, RaidWarningFrame, text, ChatTypeInfo and ChatTypeInfo.RAID_WARNING or { r = 1, g = 0.8, b = 0 })
    end
    if PlaySound and SOUNDKIT then pcall(PlaySound, SOUNDKIT.RAID_WARNING or 8959) end
end

-- While the limit is full: a timer for the moment a place frees up.
local freeTimer
local function WatchFree()
    if freeTimer then freeTimer:Cancel(); freeTimer = nil end
    if not ns.db then return end
    local _, _, wait = IT:Lockout()
    if wait <= 0 then return end
    freeTimer = C_Timer.NewTimer(wait + 1, function()
        freeTimer = nil
        if not IT:Enabled() then return end
        local _, _, w = IT:Lockout()
        if w > 0 then WatchFree() return end   -- still full (e.g. the day limit)
        Alert(L["An instance is free again."] .. "  ·  " .. IT:LockoutText())
    end)
end
IT.WatchFree = WatchFree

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

-- A new dungeon that filled the limit: say so on screen, with the time the next is free.
local function LimitWarning(e)
    if Counts(e) then
        local hour, _, wait = IT:Lockout()
        if hour >= HOUR_LIMIT and ns.db.opts.instAlerts ~= false and RaidNotice_AddMessage and RaidWarningFrame then
            local text = format(L["Instance limit reached: %d/%d"], hour, HOUR_LIMIT)
            if wait > 0 then text = text .. "  ·  " .. format(L["next free in %s"], Clock(wait)) end
            pcall(RaidNotice_AddMessage, RaidWarningFrame, text, ChatTypeInfo and ChatTypeInfo.RAID_WARNING or { r = 1, g = 0.8, b = 0 })
        end
    end
end

local function Announce(e, again)
    cache.changes = -1   -- the new entry is not in the counts yet
    if ns.db.opts.instMsg ~= false then
        local what = again and L["Back in %s"] or L["Entered %s"]
        ns.Print(format(what, "|cffffffff" .. e.name .. "|r") .. "  ·  " .. IT:LockoutText())
    end
    if not again then LimitWarning(e) end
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
    -- A /reload also fires the logout event, which closed the entry a moment ago:
    -- open it again (same instance, same character, closed seconds ago).
    if isReload and last and last.id == id and last.char == me and last.left and time() - last.left < 120 and not last.reset then
        last.left = nil
        current = last
        Changed()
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
            cache.changes = -1
            ns.Print(format(L["Logged in inside %s"], "|cffffffff" .. name .. "|r") .. "  ·  " .. IT:LockoutText())
        end
        Changed()
        return
    end
    -- From one instance straight into another: close the old one first.
    if current and current.id ~= id then Close(current) end
    -- Back into the same instance with this character, after dying (released, ran
    -- back as a ghost: up to an hour) or a quick hop out (5 minutes): probably the
    -- same entry. But the group may have reset it meanwhile: when its number is
    -- known, the first enemy inside decides (CheckGUID). After a death with the
    -- number unknown it stays the same entry (a reset shows "X has been reset."
    -- to the leader, which marks the entry); after a hop out it is a new entry,
    -- merged back if the number turns out the same.
    local away = last and last.left and time() - last.left
    local ghostBack = away and last.ghostOut and away < 3600
    local hopBack = away and last.uid and away < 300
    if last and last.id == id and last.char == me and not last.reset and (ghostBack or hopBack) then
        last.prevLeft = last.left
        if last.uid then
            last.checkUid = last.uid
            last.uid = nil
        end
        last.left = nil
        last.ghostOut = nil
        current = last
        Announce(last, true)
        Changed()
        return
    end
    current = NewEntry(name, id, Plain(diff, "number"), Plain(diffName, "string"), kind)
    if not isReload then
        Announce(current)
        ns.Farm:AskInstance(name)   -- opts.farmInstance: "Start gold per hour?"
    end
    Changed()
end

local function Leave()
    if current then
        -- Released after dying: the way back as a ghost is not a new instance.
        local ok, dead = pcall(UnitIsDeadOrGhost, "player")
        if ok and dead == true then current.ghostOut = true end
        -- Left again before an enemy told us which instance it was: keep it as the same.
        if current.checkUid then
            current.uid, current.checkUid, current.prevLeft = current.checkUid, nil, nil
        end
        Close(current)
    end
    current = nil
end

-------------------------------------------------------------------------------
--  Loot inside: the coins you loot (also your share of the group's) and the items
--  you loot with their value (like gold per hour: opts.farmValue, grey items at
--  vendor value, items you chose not to count left out). Not the change of your
--  money: repairs, purchases or the mail would hide what you looted.
-------------------------------------------------------------------------------
local LOOT_KEYS = { "coins", "items", "vendor", "value" }
local function Inside() return current ~= nil and IT:Enabled() end
ns.OnCoins(Inside, function(copper)
    current.coins = (current.coins or 0) + copper
    ns.Notify()
end)
ns.OnOwnLoot(Inside, function(link, count)
    local e = current
    ns.Farm.ItemInfo(link, function(id, info)
        if ns.Farm.Ignored(id) then return end
        e.items = (e.items or 0) + count
        e.vendor = (e.vendor or 0) + (info.sell or 0) * count
        e.value = (e.value or 0) + ns.ItemValue(info) * count
        ns.Notify()
    end)
end)

-- What an entry brought in: looted coins + item value. Entries from before 1.1.0
-- only know the change of your money.
local function Loot(e)
    if e.coins or e.value then return (e.coins or 0) + (e.value or 0) end
    return e.money and max(0, e.money) or 0
end
IT.Loot = Loot

-------------------------------------------------------------------------------
--  Same instance: the instance's own number in the enemies' GUIDs
--  ("Creature-0-<server>-<map>-<instance>-<npc>-<spawn>") and in spell casts
--  ("Cast-<type>-<server>-<map>-<instance>-<spell>-<cast>"), like Nova Instance
--  Tracker reads it. Only a GUID of this instance's map counts: right after leaving
--  (or before the entry is made) the creatures of the world outside are still
--  around and carry the world's number, which would otherwise end up in the entry
--  and never match again. Only an enemy can say "a different instance" (a reset);
--  a spell cast may set the number and confirm "the same".
-------------------------------------------------------------------------------
-- An earlier entry (last 24 hours, any character) of the same instance with this
-- number: it was not reset. The number decides, not a reset seen in the chat:
-- after a real reset the game gives the instance a new number.
local function SameBefore(e, uid)
    local now = time()
    for _, p in ipairs(List()) do
        if p ~= e then
            if p.t < now - 86400 then break end
            if p.id == e.id and p.uid == uid and not p.same then return p end
        end
    end
    return nil
end

-- Is there an earlier entry of this instance with a known number to compare with?
local function KnownBefore(e)
    local now = time()
    for _, p in ipairs(List()) do
        if p ~= e then
            if p.t < now - 86400 then break end
            if p.id == e.id and p.uid then return true end
        end
    end
    return false
end

local function CheckGUID(guid)
    local e = current
    if not e or e.uid then return end
    guid = Plain(guid, "string")
    if not guid then return end
    local kind, _, _, map, uid = strsplit("-", guid)
    if kind ~= "Creature" and kind ~= "Cast" then return end
    uid = tonumber(uid)
    if not uid or uid <= 0 then return end
    -- Only from this instance: its map, and you are inside it now.
    if e.id and tonumber(map) ~= e.id then return end
    if not IsInInstance() then return end
    local fromCast = kind == "Cast"
    -- Came back (died, hopped out): is it really the instance we were in?
    if e.checkUid then
        if uid == e.checkUid then
            e.uid, e.checkUid, e.prevLeft = uid, nil, nil   -- yes: the same, counted once
            return
        end
        if fromCast then return end   -- not sure: wait for an enemy
        -- No: it was reset meanwhile. The old entry ends where it ended, this is a new one.
        e.left, e.uid = e.prevLeft or time(), e.checkUid
        e.checkUid, e.prevLeft = nil, nil
        local n = NewEntry(e.name, e.id, e.diff, e.diffName, e.kind)
        n.uid = uid
        current = n
        cache.changes = -1   -- the new entry counts now (also in the line below)
        if ns.db.opts.instMsg ~= false then
            ns.Print(format(L["%s was reset: a new instance"], "|cffffffff" .. n.name .. "|r") .. "  ·  " .. IT:LockoutText())
        end
        -- Like entering a new instance: the limit warning, and with instance farming
        -- the old session is saved and a new one offered.
        LimitWarning(n)
        ns.Farm:InstanceReset(n.name)
        ns.Farm:AskInstance(n.name)
        Changed()
        return
    end
    local list = List()
    local prev = SameBefore(e, uid)
    if prev then prev.reset = nil end   -- same number: it was not reset after all
    if prev and list[1] == e and list[2] == prev and prev.char == e.char then
        -- The same instance as the entry right before: merge, count once.
        prev.left = nil
        prev.money0 = prev.money0 or e.money0
        for _, k in ipairs(LOOT_KEYS) do
            if e[k] then prev[k] = (prev[k] or 0) + e[k] end
        end
        tremove(list, 1)
        current = prev
        ns.Print(format(L["Same instance as before: %s counted once"], prev.name) .. "  ·  " .. IT:LockoutText())
        Changed()
        return
    end
    if prev then
        -- The same instance as an earlier entry, with others in between (another
        -- dungeon, another character): it stays its own entry but does not count
        -- again for the limit.
        e.uid, e.same = uid, true
        cache.changes = -1
        ns.Print(format(L["Same instance as before: %s counted once"], e.name) .. "  ·  " .. IT:LockoutText())
        Changed()
        return
    end
    if fromCast then return end   -- the number of a new entry comes from an enemy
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

-- The game's lines about resets ("X has been reset." marks the entries of that
-- instance as reset; "Cannot reset X. There are players still inside" does not)
-- and about the limit. A reset mark is only a hint: the instance's number seen
-- inside decides (SameBefore).
local PREFIX = "NibbelzIF"
if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then pcall(C_ChatInfo.RegisterAddonMessagePrefix, PREFIX) end

local function Pattern(f)
    if type(f) ~= "string" then return nil end
    return "^" .. f:gsub("[%(%)%.%+%-%*%?%[%]%^%$]", "%%%0"):gsub("%%s", "(.+)") .. "$"
end
local resetPatterns

local function MarkReset(name)
    local any = false
    for _, e in ipairs(List()) do
        if e.name == name and e.left and e.left > 0 and not e.reset then
            e.reset = true
            any = true
        end
    end
    return any
end

-- One message after a reset, once the game's lines are in (1.5 s):
--   your chat: only after a click on a reset button / /inst reset (IT:Reset);
--   the group: as its leader, when switched on (opts.instResetMsg).
-- Which instances were reset or could not be (players still inside); never the
-- instance count of the hour.
local resetOK, resetFail, resetClicked = {}, {}, false
local function ResetText()
    local parts = {}
    if #resetOK > 0 then
        parts[#parts + 1] = format(L["Instances reset: %s"], table.concat(resetOK, ", "))
    elseif #resetFail == 0 then
        parts[#parts + 1] = L["All instances have been reset."]
    end
    if #resetFail > 0 then
        parts[#parts + 1] = format(L["Not reset, players still inside: %s"], table.concat(resetFail, ", "))
    end
    return table.concat(parts, "  ·  ")
end
local function ReportReset()
    local text = ResetText()
    if resetClicked then ns.Print(text) end
    if IsInGroup() and UnitIsGroupLeader("player") and ns.db.opts.instResetMsg ~= false
        and (resetClicked or #resetOK > 0) then
        -- The chat takes no colour codes or "·": plain text for the group.
        pcall(SendChatMessage, (text:gsub("  ·  ", ". ")), IsInRaid() and "RAID" or "PARTY")
    end
    wipe(resetOK); wipe(resetFail)
    resetClicked = false
end

-- Reset by this character as the group leader: tell the group's addons (they may
-- not see the game's line).
local function TellGroup(name)
    if not (IsInGroup() and UnitIsGroupLeader("player")) then return end
    local chat = IsInRaid() and "RAID" or "PARTY"
    if C_ChatInfo and C_ChatInfo.SendAddonMessage then pcall(C_ChatInfo.SendAddonMessage, PREFIX, "R:" .. name, chat) end
end

local function OnSystem(text)
    text = Plain(text, "string")
    if not text then return end
    if not resetPatterns then
        resetPatterns = { ok = Pattern(INSTANCE_RESET_SUCCESS or "%s has been reset."),
                          fail = INSTANCE_RESET_FAILED and Pattern(INSTANCE_RESET_FAILED) }
    end
    local name = text:match(resetPatterns.ok)
    if name then
        MarkReset(name)
        TellGroup(name)
        ns.Farm:InstanceReset(name)   -- opts.farmInstance: save and end the session
        tinsert(resetOK, name)
        ns.Debounce("instReset", 1.5, ReportReset)
        return
    end
    name = resetPatterns.fail and text:match(resetPatterns.fail)
    if name then
        -- Players still inside: this one was not reset.
        tinsert(resetFail, name)
        ns.Debounce("instReset", 1.5, ReportReset)
        return
    end
    -- The game refused to let you in: show what the tracker counts.
    if TRANSFER_ABORT_TOO_MANY_INSTANCES and text:find(TRANSFER_ABORT_TOO_MANY_INSTANCES, 1, true) then
        ns.Print(L["Too many instances."] .. "  ·  " .. IT:LockoutText())
    end
end

-- A reset by the group leader, told by the leader's Nibbelz Instance Farm (addon message).
local function ResetByLeader(name, who)
    if MarkReset(name) and ns.db.opts.instMsg ~= false then
        ns.Print(format(L["%s was reset by the group leader (%s)."], "|cffffffff" .. name .. "|r", who or "?"))
    end
    ns.Farm:InstanceReset(name)
end

local function OnAddonMessage(prefix, text, sender)
    if Plain(prefix, "string") ~= PREFIX then return end
    text, sender = Plain(text, "string"), Plain(sender, "string")
    if not (text and sender) then return end
    local who = Ambiguate(sender, "short")
    if who == UnitName("player") then return end
    local name = text:match("^R:(.+)$")
    if name then ResetByLeader(name, who) end
end

-- Reset the instances (the reset buttons, /inst reset). Only outside, and in a
-- group only as its leader: the game does the reset; a moment later one line says
-- what was reset, in your chat and (as leader) in the group (see ReportReset).
function IT:Reset()
    if IsInInstance() then
        ns.Print(L["Leave the instance first."])
        return
    end
    if IsInGroup() and not UnitIsGroupLeader("player") then
        ns.Print(L["Only the group leader can reset the instances."])
        return
    end
    resetClicked = true
    ResetInstances()
    ns.Debounce("instReset", 1.5, ReportReset)
end

-- Tooltip of the small reset buttons (limit bar, gold per hour window).
function IT:ResetTooltip(owner)
    GameTooltip:SetOwner(owner, "ANCHOR_BOTTOM")
    GameTooltip:AddLine(L["Reset all instances"], 1, 1, 1)
    GameTooltip:AddLine(IT:LockoutText(), 1, 1, 1)
    GameTooltip:AddLine(L["Resets the dungeons, like the reset in the game's menu. Gold per hour is not touched."], 0.8, 0.8, 0.8, true)
    GameTooltip:AddLine(L["Outside only; in a group only as its leader. The group is told in the chat."], 0.7, 0.7, 0.7, true)
    GameTooltip:Show()
end

-- A small reset button (refresh icon). Dimmed inside an instance or in a group
-- you do not lead (a click then only says why not).
function IT:ResetButton(parent, size)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(size, size)
    b.tex = b:CreateTexture(nil, "ARTWORK")
    b.tex:SetAllPoints()
    b.tex:SetTexture("Interface\\Buttons\\UI-RefreshButton")
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetTexture("Interface\\Buttons\\UI-RefreshButton")
    hl:SetBlendMode("ADD")
    b:SetScript("OnClick", function() IT:Reset() end)
    b:SetScript("OnEnter", function(self) IT:ResetTooltip(self) end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    local acc = 1
    b:SetScript("OnUpdate", function(self, elapsed)
        acc = acc + elapsed
        if acc < 1 then return end
        acc = 0
        local can = not IsInInstance() and not (IsInGroup() and not UnitIsGroupLeader("player"))
        self.tex:SetDesaturated(not can)
        self:SetAlpha(can and 1 or 0.45)
    end)
    return b
end

-------------------------------------------------------------------------------
--  Window
-------------------------------------------------------------------------------
local W, H = 460, 478
local frame, list, head, sub, allBox, slotBar

-- The five places of the hour: each taken one shows its dungeon and counts down
-- to when it is free again (the first box frees up first).
local function PaintSlots()
    if not slotBar then return end
    local active, now = IT:Active(), time()
    local r, g, b = St.Accent()
    local n = #active
    if n >= HOUR_LIMIT then r, g, b = 1, 0.33, 0.27 elseif n == HOUR_LIMIT - 1 then r, g, b = 1, 0.73, 0.2 end
    for i, box in ipairs(slotBar.boxes) do
        local a = active[max(0, n - HOUR_LIMIT) + i]
        if a then
            box.fill:SetColorTexture(r, g, b, 0.35)
            box.name:SetText(a.e.name)
            -- The one you are in counts only from when you leave it.
            box.text:SetText(a.inside and ("|cff66dd66" .. L["inside"] .. "|r") or Clock(a.free - now))
            box.text:SetTextColor(1, 1, 1, 0.95)
        else
            box.fill:SetColorTexture(1, 1, 1, 0.05)
            box.name:SetText("")
            box.text:SetText(L["free"])
            box.text:SetTextColor(1, 1, 1, 0.4)
        end
    end
end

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
    row.sub:SetPoint("RIGHT", row, "RIGHT", -104, 0)
    row.sub:SetTextColor(1, 1, 1, 0.55)
    row.value = St.Text(row, 11, "RIGHT")
    row.value:SetPoint("TOPRIGHT", -8, -4)
    -- Still takes a place this hour: when it frees up.
    row.timer = St.Text(row, 10, "RIGHT")
    row.timer:SetPoint("TOPRIGHT", row.value, "BOTTOMRIGHT", 0, -3)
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
        if e.coins or e.value then
            GameTooltip:AddDoubleLine(L["Money looted"], ns.Money(e.coins or 0), 1, 1, 1, 1, 1, 1)
            if (e.items or 0) > 0 then
                GameTooltip:AddDoubleLine(format(L["Items looted (%d)"], e.items), ns.Money(e.value or 0), 1, 1, 1, 1, 1, 1)
                if (e.vendor or 0) ~= (e.value or 0) then
                    GameTooltip:AddDoubleLine("   " .. L["Vendor value"], ns.Money(e.vendor or 0), 0.7, 0.7, 0.7, 0.7, 0.7, 0.7)
                end
            end
            GameTooltip:AddDoubleLine(L["Total"], ns.Money(Loot(e)), 1, 1, 1, 1, 1, 1)
        elseif e.money then
            GameTooltip:AddDoubleLine(L["Money change"], ns.Money(max(0, e.money)), 1, 1, 1, 1, 1, 1)
        end
        local secs = Duration(e)
        if secs >= 60 and Loot(e) > 0 then
            GameTooltip:AddDoubleLine(L["Gold per hour"], ns.Money(floor(Loot(e) * 3600 / secs)), 1, 1, 1, 1, 1, 1)
        end
        if e.xp and e.xp > 0 then GameTooltip:AddDoubleLine(L["XP gained"], tostring(e.xp), 1, 1, 1, 1, 1, 1) end
        if e.levels then GameTooltip:AddDoubleLine(L["Levels gained"], tostring(e.levels), 1, 1, 1, 1, 1, 1) end
        if e.kind == "raid" then GameTooltip:AddLine(L["Raids do not count for the instance limit."], 0.6, 0.6, 0.6, true) end
        if e.uid or e.checkUid then GameTooltip:AddDoubleLine(L["Instance number"], tostring(e.uid or e.checkUid), 0.6, 0.6, 0.6, 0.6, 0.6, 0.6) end
        if e.same then GameTooltip:AddLine(L["The same instance as an earlier entry (not reset): counted once."], 0.6, 0.6, 0.6, true) end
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
    row.timer:SetShown(not item.empty)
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
    local loot = Loot(e)
    if open then
        row.value:SetText((loot > 0 and (ns.Money(loot) .. "  ") or "") .. "|cff66dd66" .. L["inside"] .. "|r")
    else
        row.value:SetText(loot > 0 and ns.Money(loot) or "")
    end
    if counts and not open then
        row.timer:SetText("|cffffbb33" .. format(L["free in %s"], Clock(CountTime(e) + 3600 - time())) .. "|r")
    elseif counts then
        row.timer:SetText("|cff9a9a9a" .. L["counts from leaving"] .. "|r")
    else
        row.timer:SetText("")
    end
end

function IT:Refresh(keepOffset)
    if not (frame and frame:IsShown()) then return end
    local hour, day = self:Lockout()
    head:SetText(self:LockoutText())
    PaintSlots()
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
    local reset = St.Button(frame.bar, L["Reset"], 80, 18, function() IT:Reset() end)
    reset:SetPoint("RIGHT", clear, "LEFT", -6, 0)
    reset:HookScript("OnEnter", function(self) IT:ResetTooltip(self) end)
    reset:HookScript("OnLeave", function() GameTooltip:Hide() end)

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
    -- The five places of this hour.
    slotBar = CreateFrame("Frame", nil, frame)
    slotBar:SetPoint("TOPLEFT", 12, -78)
    slotBar:SetPoint("TOPRIGHT", -12, -78)
    slotBar:SetHeight(32)
    slotBar.boxes = {}
    for i = 1, HOUR_LIMIT do
        local box = CreateFrame("Frame", nil, slotBar)
        box:SetHeight(32)
        box.fill = St.Fill(box, { 1, 1, 1, 0.05 })
        box.fill:SetAllPoints()
        St.Border(box, 0.08)
        -- The dungeon (cut to the box) and below it the countdown.
        box.name = St.Text(box, 9, "CENTER")
        box.name:SetPoint("TOPLEFT", 3, -4)
        box.name:SetPoint("TOPRIGHT", -3, -4)
        box.name:SetWordWrap(false)
        box.name:SetTextColor(1, 1, 1, 0.75)
        box.text = St.Text(box, 10, "CENTER")
        box.text:SetPoint("BOTTOM", 0, 4)
        slotBar.boxes[i] = box
    end
    slotBar:SetScript("OnSizeChanged", function(self, w)
        local bw = (w - (HOUR_LIMIT - 1) * 4) / HOUR_LIMIT
        for i, box in ipairs(self.boxes) do
            box:SetWidth(bw)
            box:ClearAllPoints()
            box:SetPoint("TOPLEFT", (i - 1) * (bw + 4), 0)
        end
    end)
    slotBar:EnableMouse(true)
    slotBar:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine(L["The 5 places of this hour"])
        IT:AddActiveLines(GameTooltip)
        GameTooltip:AddLine(L["A dungeon counts from the moment you leave it."], 0.6, 0.6, 0.6, true)
        GameTooltip:Show()
    end)
    slotBar:SetScript("OnLeave", function() GameTooltip:Hide() end)

    allBox:SetPoint("TOPLEFT", 8, -114)
    allBox:SetWidth(200)

    local inset = CreateFrame("Frame", nil, frame)
    inset:SetPoint("TOPLEFT", 8, -140)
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
        PaintSlots()
        -- hour > 0: the rows' "free in" timers count down.
        if current or hour > 0 or hour ~= lastHour then list:Refresh() end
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
    local hour, day, wait = IT:Lockout()
    -- Nothing changed since the last paint (same count, no countdown running): done.
    if bar.lastHour == hour and bar.lastDay == day and wait == 0 and bar.lastWait == 0 then return end
    bar.lastHour, bar.lastDay, bar.lastWait = hour, day, wait
    local full = hour >= HOUR_LIMIT
    local r, g, b = St.Accent()
    if full then r, g, b = 1, 0.33, 0.27 elseif hour == HOUR_LIMIT - 1 then r, g, b = 1, 0.73, 0.2 end
    for i, seg in ipairs(bar.segs) do
        if i <= hour then seg:SetColorTexture(r, g, b, 0.95) else seg:SetColorTexture(1, 1, 1, 0.12) end
    end
    local text = format("%d/%d %s", min(hour, HOUR_LIMIT), HOUR_LIMIT, L["Instances"])
    local dayText = IT:DayText()
    if dayText then text = text .. "  " .. dayText end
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
        IT:AddActiveLines(GameTooltip)
        GameTooltip:AddLine(L["Click: instance list. Drag: move. Right-click: hide."], 0.6, 0.6, 0.6, true)
        GameTooltip:Show()
    end)
    bar:SetScript("OnLeave", function() GameTooltip:Hide() end)
    -- Reset: a small block on the right of the bar.
    local rb = CreateFrame("Frame", nil, bar)
    rb:SetSize(26, 36)
    rb:SetPoint("LEFT", bar, "RIGHT", 2, 0)
    local rbg = St.Fill(rb, { 0, 0, 0, 0.55 })
    rbg:SetAllPoints()
    St.Border(rb, 0.12)
    bar.reset = IT:ResetButton(rb, 18)
    bar.reset:SetPoint("CENTER")
    -- Once a second while shown: the count and the countdown.
    local acc = 0
    bar:SetScript("OnUpdate", function(_, elapsed)
        acc = acc + elapsed
        if acc >= 1 then acc = 0; PaintBar() end
    end)
end

-- Show or hide the bar (per character: ns.Char().instBar, off by default).
function IT:SetBarShown(on)
    ns.Char().instBar = on or nil
    if on and IT:Enabled() then
        if not bar then BuildBar() end
        bar:Show()
        PaintBar()
    elseif bar then
        bar:Hide()
    end
    if ns.Options and ns.Options.Sync then ns.Options:Sync() end
end

function IT:BarShown() return ns.db ~= nil and ns.Char().instBar == true end

-------------------------------------------------------------------------------
--  Events
-------------------------------------------------------------------------------
-- The enemy events (target, mouseover, nameplates) are only listened to while the current instance's number is still unknown:
-- usually the first enemy in sight. Off during loading screens.
guidEvents = CreateFrame("Frame")
guidEvents:SetScript("OnEvent", function(self, event, unit, castGUID)
    if not (current and not current.uid) then
        WatchGUIDs(false)
        return
    end
    -- No combat log: registering it is a protected action on this client
    -- (ADDON_ACTION_FORBIDDEN), Nova Instance Tracker leaves it out there too.
    if event == "UNIT_SPELLCAST_SUCCEEDED" or event == "UNIT_SPELLCAST_START" then CheckGUID(castGUID)
    elseif event == "PLAYER_TARGET_CHANGED" then CheckUnit("target")
    elseif event == "UPDATE_MOUSEOVER_UNIT" then CheckUnit("mouseover")
    elseif type(unit) == "string" then CheckUnit(unit) end
    if not (current and not current.uid) then WatchGUIDs(false) end
end)
-- Spell casts (they fire often, for every unit around) are only listened to when
-- a cast can confirm something: coming back after dying or hopping out, or an
-- entry right after one of the same instance with a known number.
local function NeedCasts()
    local e = current
    if not e or e.uid then return false end
    if e.checkUid then return true end
    return KnownBefore(e)
end
WatchGUIDs = function(on)
    if on and not guidEvents.on then
        for _, e in ipairs({ "PLAYER_TARGET_CHANGED", "UPDATE_MOUSEOVER_UNIT", "NAME_PLATE_UNIT_ADDED" }) do
            pcall(guidEvents.RegisterEvent, guidEvents, e)
        end
        if NeedCasts() then
            pcall(guidEvents.RegisterEvent, guidEvents, "UNIT_SPELLCAST_START")
            pcall(guidEvents.RegisterEvent, guidEvents, "UNIT_SPELLCAST_SUCCEEDED")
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
local TRACK_EVENTS = { "PLAYER_ENTERING_WORLD", "PLAYER_LEAVING_WORLD", "PLAYER_LOGOUT", "CHAT_MSG_SYSTEM", "CHAT_MSG_ADDON" }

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
events:SetScript("OnEvent", function(_, event, a1, a2, _, a4)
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
            WatchFree()   -- full: a message when a place is free again
            -- The bar, if switched on: shown after login, repainted on every zone change.
            if IT:BarShown() then IT:SetBarShown(true) end
        end)
    elseif event == "PLAYER_LEAVING_WORLD" then
        -- Loading screen: no numbers until the new place is known (like Nova).
        WatchGUIDs(false)
    elseif event == "PLAYER_LOGOUT" then
        Leave()
    elseif event == "CHAT_MSG_SYSTEM" then
        OnSystem(a1)
    elseif event == "CHAT_MSG_ADDON" then
        OnAddonMessage(a1, a2, a4)
    end
end)
