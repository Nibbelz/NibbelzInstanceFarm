-- Farm.lua: gold per hour. A farm session counts what you loot yourself (items
-- and coins), what you spend at merchants (repairs, purchases), the XP and kills,
-- and the time, and works out what it is worth per hour: vendor value, auction
-- house value, disenchant value, the most valuable item. A gold goal shows the
-- progress and the time left. Finished sessions go to a history (right-click one
-- to post or delete it); the "Zones" tab sums the history up per zone.
-- What the window shows is set in the options (opts.farmShow*), the basis of the
-- per-hour figure too (opts.farmValue).
local _, ns = ...
local St, L = ns.St, ns.L

local format, floor, max, min = string.format, math.floor, math.max, math.min
local sort, tinsert = table.sort, table.insert

local FM = {}
ns.Farm = FM

local KEEP = 50   -- sessions kept in the history

local GetItemInfo = (C_Item and C_Item.GetItemInfo) or _G.GetItemInfo
local GetItemInfoInstant = (C_Item and C_Item.GetItemInfoInstant) or _G.GetItemInfoInstant
local GetItemCount = (C_Item and C_Item.GetItemCount) or _G.GetItemCount
local IsEquippedItem = (C_Item and C_Item.IsEquippedItem) or _G.IsEquippedItem

-------------------------------------------------------------------------------
--  Prices
-------------------------------------------------------------------------------
local function Num(ok, v)
    if ok and type(v) == "number" and v > 0 then return floor(v) end
end

-- Disenchant value: TSM's "destroy" price, else the Auctionator price API (also
-- answered by NaowhForever when Auctionator is not installed). nil = none.
-- It is the AH value of the materials, so the 5% auction house cut comes off too.
local function DisenchantRaw(itemID, link)
    if not itemID then return nil end
    if _G.TSM_API and type(TSM_API.GetCustomPriceValue) == "function" then
        local v = Num(pcall(TSM_API.GetCustomPriceValue, "destroy", "i:" .. itemID))
        if v then return v end
    end
    local api = _G.Auctionator and Auctionator.API and Auctionator.API.v1
    if api then
        if type(api.GetDisenchantPriceByItemID) == "function" then
            local v = Num(pcall(api.GetDisenchantPriceByItemID, "NibbelzInstanceFarm", itemID))
            if v then return v end
        end
        if link and type(api.GetDisenchantPriceByItemLink) == "function" then
            local v = Num(pcall(api.GetDisenchantPriceByItemLink, "NibbelzInstanceFarm", link))
            if v then return v end
        end
    end
    return nil
end
function ns.DisenchantValue(itemID, link)
    local v = DisenchantRaw(itemID, link)
    if not v then return nil end
    v = floor(v * (1 - (ns.AH_CUT or 0.05)))
    return v > 0 and v or nil
end

local function Opts() return ns.db.opts end
local function Data()
    local db = ns.db
    db.farm = db.farm or { history = {} }
    db.farm.history = db.farm.history or {}
    return db.farm
end
local function Session() return ns.db and Data().session end

-- Items the player chose not to count (right-click an item in the list).
function FM.Ignored(id)
    local ig = ns.db and Opts().farmIgnore
    return ig and id and ig[id] or false
end

-- The value one item counts with for "per hour": vendor, AH, disenchant or the
-- best of them. Grey items count with their vendor value only (they sell to the
-- vendor, not on the AH), unless switched off (opts.farmGreyVendor).
-- What counts (opts.farmValue): every combination of vendor, AH and disenchant.
-- With more than one, each item counts with the highest of them, so the session's
-- item value is a mix (the window shows how much comes from each).
FM.BASES = {
    { key = "best",   label = "Best value (all three)", use = { vendor = true, ah = true, de = true } },
    { key = "vah",    label = "Vendor + AH",         use = { vendor = true, ah = true } },
    { key = "vde",    label = "Vendor + Disenchant", use = { vendor = true, de = true } },
    { key = "ahde",   label = "AH + Disenchant",     use = { ah = true, de = true } },
    { key = "vendor", label = "Vendor value",        use = { vendor = true } },
    { key = "ah",     label = "AH value",            use = { ah = true } },
    { key = "de",     label = "Disenchant value",    use = { de = true } },
}
local BASE_BY_KEY = {}
for _, b in ipairs(FM.BASES) do BASE_BY_KEY[b.key] = b end
function FM.Base(key) return BASE_BY_KEY[key or Opts().farmValue or "best"] or BASE_BY_KEY.best end

-- ItemSource: where the counted value comes from ("vendor", "ah" or "de") and the
-- value; nil when the item has no price in any of the chosen ones. On a tie the
-- AH wins, then disenchant, then the vendor.
local PICK = { "ah", "de", "vendor" }
local function ItemSource(it, basis)
    -- Dust / essences / shards from disenchanting replace the item they came from:
    -- they count with their AH value (they have no vendor price), whatever counts.
    if (it.matN or 0) > 0 and (it.ah or 0) > 0 then return "ah", it.ah end
    if it.q == 0 and Opts().farmGreyVendor ~= false then
        if (it.sell or 0) > 0 then return "vendor", it.sell end
        return nil, 0
    end
    local use = FM.Base(basis).use
    local src, val = nil, 0
    for _, k in ipairs(PICK) do
        if use[k] then
            local v = (k == "vendor" and it.sell or it[k]) or 0
            if v > val then src, val = k, v end
        end
    end
    return src, val
end
local function ItemValue(it, basis)
    local _, v = ItemSource(it, basis)
    return v
end
ns.ItemValue = ItemValue

-- A session's item value with a given choice (for the comparison in the tooltip).
function FM.ItemsValue(s, basis)
    local sum = 0
    for id, it in pairs(s.items or {}) do
        if not FM.Ignored(id) then sum = sum + ItemValue(it, basis) * it.n end
    end
    return sum
end

-- Prices are read when an item is looted. An AH or disenchant price the price addon
-- did not have yet (not loaded, no scan), or a vendor price of an item the game
-- had not loaded, would stay 0: ask again, at most every 2 minutes.
-- Not saved: after a login or /reload the prices are asked again right away.
local pricesAt = {}
local function RefreshPrices(s)
    if time() - (pricesAt[s] or 0) < 120 then return false end
    pricesAt[s] = time()
    s.pricesAt = nil
    local changed = false
    for id, it in pairs(s.items or {}) do
        local ah = ns.AHLookup(id, it.link)
        local de = ns.DisenchantValue(id, it.link)
        if ah and ah ~= it.ah then it.ah, changed = ah, true end
        if de and de ~= it.de then it.de, changed = de, true end
        if (it.sell or 0) == 0 or not it.q then
            local name, _, q, _, _, _, _, _, _, icon, sell = GetItemInfo(it.link or id)
            if sell and sell ~= it.sell then it.sell, changed = sell, true end
            if q and not it.q then it.q, it.name, it.icon, changed = q, name, icon, true end
        end
    end
    if changed then FM.changes = FM.changes + 1 end
    return changed
end
FM.RefreshPrices = RefreshPrices

-- Change what counts (window and options).
function FM:SetBase(key)
    Opts().farmValue = key
    FM.changes = FM.changes + 1
    self:Refresh(true)
    if ns.Options and ns.Options.Sync then ns.Options:Sync() end
end

-- An item's info and prices, once the game has it: fn(id, { link, name, q, icon,
-- sell, ah, de }). Also used by the instance tracker.
function FM.ItemInfo(link, fn)
    local id = GetItemInfoInstant(link)
    if not id then return end
    local function Apply()
        local name, _, q, _, _, _, _, _, _, icon, sell = GetItemInfo(link)
        fn(id, { link = link, name = name, q = q, icon = icon, sell = sell or 0,
            ah = ns.AHLookup(id, link) or 0, de = ns.DisenchantValue(id, link) or 0 })
    end
    if GetItemInfo(link) or not (Item and Item.CreateFromItemLink) then
        Apply()
    else
        local ok, item = pcall(Item.CreateFromItemLink, Item, link)
        if ok and item and not item:IsItemEmpty() then item:ContinueOnItemLoad(Apply) else Apply() end
    end
end

-- Seconds farmed (running time only).
local function Elapsed(s)
    local t = s.elapsed or 0
    if s.since then t = t + (time() - s.since) end
    return max(0, t)
end

local function CostsOn() return Opts().farmCosts ~= false end

-- All sums of a session. The sums over the items are kept until something is
-- looted (FM.changes goes up), the session or a setting changes: the window
-- ticks every second and the tooltip asks on every hover, but the items are only
-- walked again when needed. Time and per hour are worked out each call.
FM.changes = 0
local function Changed() FM.changes = FM.changes + 1 end
local sums = { changes = -1 }
local function Totals(s)
    local o = Opts()
    local basis = o.farmValue or "best"
    local key = basis .. tostring(o.farmGreyVendor ~= false) .. tostring(CostsOn())
    if sums.s ~= s or sums.changes ~= FM.changes or sums.key ~= key then
        -- vendor / ah / de: everything sold to the vendor, on the AH, disenchanted.
        -- part / partN: where the counted item value comes from (adds up to value).
        -- noAH / noDE: items without an AH / disenchant price.
        local t = { money = s.money or 0, vendor = 0, ah = 0, de = 0, value = 0, count = 0,
            part = { vendor = 0, ah = 0, de = 0 }, partN = { vendor = 0, ah = 0, de = 0 }, noAH = 0, noDE = 0, noValue = 0,
            costs = CostsOn() and (s.costs or 0) or 0, xp = s.xp or 0, kills = s.kills or 0 }
        local best, bestV
        for id, it in pairs(s.items or {}) do
            if not FM.Ignored(id) then
                t.vendor = t.vendor + (it.sell or 0) * it.n
                t.ah = t.ah + (it.ah or 0) * it.n
                t.de = t.de + (it.de or 0) * it.n
                local src, v = ItemSource(it, basis)
                t.value = t.value + v * it.n
                if src then
                    t.part[src] = t.part[src] + v * it.n
                    t.partN[src] = t.partN[src] + it.n
                else
                    t.noValue = t.noValue + it.n   -- no price in what counts
                end
                if (it.ah or 0) == 0 then t.noAH = t.noAH + it.n end
                if (it.de or 0) == 0 then t.noDE = t.noDE + it.n end
                t.count = t.count + it.n
                -- Most valuable: with the value that counts (one item), not the best of
                -- all three: with "Vendor value" an AH price would show a value that
                -- is in no sum.
                if v > 0 and (not bestV or v > bestV) then best, bestV = it, v end
            end
        end
        t.best, t.bestV = best, bestV
        t.total = t.money + t.value - t.costs
        sums = { s = s, changes = FM.changes, key = key, t = t }
    end
    local t = sums.t
    t.secs = Elapsed(s)
    t.perHour = t.secs >= 60 and floor(t.total * 3600 / t.secs) or nil
    t.xpHour = t.secs >= 60 and floor(t.xp * 3600 / t.secs) or nil
    return t
end

local function Clock(secs)
    secs = floor(secs or 0)
    return format("%d:%02d:%02d", floor(secs / 3600), floor(secs % 3600 / 60), secs % 60)
end

-- Money that may be below zero (costs higher than the loot).
local function Signed(copper)
    if copper and copper < 0 then return "|cffff6655-|r" .. ns.Money(-copper) end
    return ns.Money(copper)
end

local function Big(n)
    n = floor(n or 0)
    return BreakUpLargeNumbers and BreakUpLargeNumbers(n) or tostring(n)
end

-------------------------------------------------------------------------------
--  Session control
-------------------------------------------------------------------------------
function FM:Start()
    local d = Data()
    local s = d.session
    if not s then
        s = { t = time(), elapsed = 0, money = 0, items = {}, zone = GetRealZoneText and GetRealZoneText() or "?" }
        d.session = s
    end
    if not s.since then s.since = time() end
    self:Refresh()
end

function FM:Pause()
    local s = Session()
    if not (s and s.since) then return end
    s.elapsed = Elapsed(s)
    s.since = nil
    self:Refresh()
end

function FM:IsRunning()
    local s = Session()
    return s and s.since ~= nil or false
end

-- Stop: the session goes to the history (if anything was farmed).
function FM:Stop()
    local d = Data()
    local s = d.session
    if not s then return end
    s.elapsed = Elapsed(s)
    s.since = nil
    local t = Totals(s)
    if t.count > 0 or t.money > 0 or t.xp > 0 then
        tinsert(d.history, 1, {
            t = s.t, secs = t.secs, zone = s.zone, money = t.money, vendor = t.vendor, ah = t.ah, de = t.de,
            count = t.count, best = t.best and { link = t.best.link, icon = t.best.icon, q = t.best.q, v = t.bestV } or nil,
            basis = Opts().farmValue or "best", value = t.value,
            costs = t.costs > 0 and t.costs or nil, xp = t.xp > 0 and t.xp or nil, kills = t.kills > 0 and t.kills or nil,
        })
        while #d.history > KEEP do table.remove(d.history) end
    end
    d.session = nil
    self:Refresh()
end

-- Reset: throw the running session away.
function FM:Reset()
    Data().session = nil
    self:Refresh()
end

-- Instance farming (opts.farmInstance, off by default): entering a new instance
-- asks whether to start a session; an instance reset saves and ends it.
local function InstanceOn() return FM:Enabled() and Opts().farmInstance == true end

function FM:AskInstance(name)
    if not InstanceOn() or self:IsRunning() then return end
    St.Confirm(format(L["Start gold per hour for %s?"], "|cffffffff" .. (name or "?") .. "|r"), function()
        local s = Session()
        if not s then
            self:Start()
            s = Session()
            if s and name then s.zone = name end
        else
            self:Start()
        end
        ns.Print(format(L["Gold per hour started: %s"], name or "?"))
    end, true)
end

function FM:InstanceReset(name)
    if not InstanceOn() or not Session() then return end
    self:Stop()
    ns.Print(format(L["%s was reset: gold per hour saved and ended."], name or "?"))
end

-------------------------------------------------------------------------------
--  Gold goal (opts.farmGoal, in gold; 0 / nil = none)
-------------------------------------------------------------------------------
local function Goal() return (Opts().farmGoal or 0) * 10000 end

-- "45%  ·  1:12:00 left" (or "reached").
local function GoalText(t)
    local goal = Goal()
    if goal <= 0 then return nil end
    local pct = max(0, min(100, floor(t.total * 100 / goal)))
    if t.total >= goal then return "|cff66dd66" .. L["reached"] .. "|r" end
    local text = pct .. "%"
    if t.perHour and t.perHour > 0 then
        text = text .. "  ·  " .. format(L["%s left"], Clock((goal - t.total) * 3600 / t.perHour))
    end
    return text
end

-- Once per session: a message and a sound when the goal is reached.
local function CheckGoal(s)
    local goal = Goal()
    if goal <= 0 or s.goalDone then return end
    if Totals(s).total >= goal then
        s.goalDone = true
        local text = format(L["Gold goal reached: %s"], ns.Money(goal))
        ns.Print(text)
        if RaidNotice_AddMessage and RaidWarningFrame then
            pcall(RaidNotice_AddMessage, RaidWarningFrame, text, ChatTypeInfo and ChatTypeInfo.RAID_WARNING or { r = 1, g = 0.8, b = 0 })
        end
        if PlaySound and SOUNDKIT then pcall(PlaySound, SOUNDKIT.UI_QUEST_ROLLING_FORWARD_01 or SOUNDKIT.READY_CHECK or 8960) end
    end
end

-------------------------------------------------------------------------------
--  What you loot, spend and gain
-------------------------------------------------------------------------------
-- Disenchanting: the loot of the seconds after a Disenchant cast (deUntil) is what
-- the item turned into. It counts only when the item came from the session
-- (deOkAt: when one was taken out, see TakeDisenchanted); an item that was in your
-- bags before adds nothing. Loot that comes before the item is found waits in
-- dePending until then, or is dropped.
local deUntil, deOkAt = 0, -100
local dePending = {}

local BagCount   -- id -> how many you carry (bags, bank, worn, key ring); set in the bag check below

-- mat: dust / essences / shards of a disenchanted item of the session; they come
-- in also while the session is paused, since they replace that item.
local function AddItem(link, count, mat)
    local s = Session()
    if not (s and (s.since or mat)) then return end
    FM.ItemInfo(link, function(id, info)
        local it = s.items[id]
        if not it then
            info.n = 0
            it = info
            s.items[id] = it
        end
        it.n = it.n + count
        if mat then it.matN = (it.matN or 0) + count end
        -- The bag check counts from here: an item deleted (or used) before the
        -- next bag update still goes out of the session. Without this a new item
        -- had no count yet and its first bag check only noted the empty bags.
        if BagCount then
            local ok, have = pcall(BagCount, id)
            if ok and have then it.seen = have end
        end
        Changed()
        CheckGoal(s)
        FM:Refresh(true)
    end)
end

local function AddMoney(copper)
    local s = Session()
    if not (s and s.since and copper and copper > 0) then return end
    s.money = (s.money or 0) + copper
    Changed()
    CheckGoal(s)
    FM:Refresh(true)
end

local function AutoStart()
    if not Session() and Opts().farmAutoStart then FM:Start() end
end

-- Loot and coins: while a session runs, or when auto start may start one.
local function WantLoot()
    return FM:Enabled() and (FM:IsRunning() or (Opts().farmAutoStart and not Session())
        or (Session() and GetTime() < deUntil) or false)
end
ns.OnOwnLoot(WantLoot, function(link, count)
    if Session() and GetTime() < deUntil then
        if GetTime() - deOkAt < 10 then
            AddItem(link, count, true)          -- materials of an item of the session
        else
            dePending[#dePending + 1] = { link = link, count = count, at = GetTime() }
        end
        return
    end
    AutoStart()
    AddItem(link, count)
end)
-- The disenchanted item was found in the session: its materials count.
function FM.FlushDisenchantLoot()
    deOkAt = GetTime()
    for _, p in ipairs(dePending) do
        if GetTime() - p.at < 10 then AddItem(p.link, p.count, true) end
    end
    wipe(dePending)
end
function FM.StartDisenchantLoot()
    deUntil = GetTime() + 5
    wipe(dePending)
end
-- A new Disenchant cast: nothing of it is known yet.
function FM.ResetDisenchantLoot()
    deOkAt = -100
    wipe(dePending)
end
ns.OnCoins(WantLoot, function(copper)
    AutoStart()
    AddMoney(copper)
end)
-- Repairs and purchases at a merchant while the session runs.
ns.OnSpend(function() return FM:Enabled() and FM:IsRunning() end, function(copper)
    local s = Session()
    s.costs = (s.costs or 0) + copper
    Changed()
    FM:Refresh(true)
end)

-- XP: the rise of your XP (a level up counts the rest of the old level too).
local xpLvl, xpNow, xpMax
local function ReadXP()
    xpLvl, xpNow, xpMax = UnitLevel("player") or 0, UnitXP("player") or 0, UnitXPMax("player") or 0
end
local function OnXP()
    local lvl, xp = UnitLevel("player") or 0, UnitXP("player") or 0
    local gained = 0
    if xpLvl then
        if lvl == xpLvl then gained = xp - xpNow
        elseif lvl > xpLvl then gained = (xpMax - xpNow) + xp end
    end
    ReadXP()
    local s = Session()
    if gained > 0 and s and s.since then
        s.xp = (s.xp or 0) + gained
        Changed()
    end
end

-- Kills: the "X dies, you gain N experience." line (only kills that give XP).
local killPattern
local function IsKill(text)
    text = ns.Plain(text, "string")
    if not text then return true end   -- unreadable in a fight: most likely a kill
    if not killPattern then
        local f = _G.COMBATLOG_XPGAIN_FIRSTPERSON or "%s dies, you gain %d experience."
        local head = f:match("^(.-)%%d") or f
        killPattern = "^" .. head:gsub("[%(%)%.%+%-%*%?%[%]%^%$]", "%%%0"):gsub("%%%d*%$?s", ".+")
    end
    return text:match(killPattern) ~= nil
end

-------------------------------------------------------------------------------
--  Posting a session to the chat
-------------------------------------------------------------------------------
local function ShareText(zone, secs, total, count, xp)
    local ph = (secs or 0) >= 60 and floor(total * 3600 / secs) or nil
    local text = format(L["Farm: %s in %s, %s"], Clock(secs), zone or "?", ns.MoneyPlain(total))
    if ph then text = text .. format(L[" (%s per hour)"], ns.MoneyPlain(ph)) end
    if count and count > 0 then text = text .. format(L[", %d items"], count) end
    if xp and xp > 0 then text = text .. format(L[", %s XP"], Big(xp)) end
    return text
end

local function Post(text, chat)
    if chat == "GROUP" then chat = IsInRaid() and "RAID" or "PARTY" end
    pcall(SendChatMessage, text, chat)
end

-- The chat menu entries for a text: group (when in one) and guild (when in one).
local function ShareMenu(text)
    local items = {}
    if IsInGroup() then items[#items + 1] = { L["Post to group chat"], function() Post(text, "GROUP") end } end
    if IsInGuild() then items[#items + 1] = { L["Post to guild chat"], function() Post(text, "GUILD") end } end
    return items
end

local function SessionShareText()
    local s = Session()
    if not s then return nil end
    local t = Totals(s)
    return ShareText(s.zone, t.secs, t.total, t.count, t.xp)
end

local function RecordShareText(h)
    return ShareText(h.zone, h.secs, (h.money or 0) + (h.value or 0) - (h.costs or 0), h.count, h.xp)
end

-- /gph share [group|guild]: the running session, else the last one saved.
function FM:Share(where)
    local text = SessionShareText() or (Data().history[1] and RecordShareText(Data().history[1]))
    if not text then
        ns.Print(L["No farm sessions yet"])
        return
    end
    where = (where or ""):lower()
    if where == "guild" then
        if IsInGuild() then Post(text, "GUILD") else ns.Print(L["You are not in a guild."]) end
    elseif IsInGroup() then
        Post(text, "GROUP")
    else
        ns.Print(text)
    end
end

-------------------------------------------------------------------------------
--  For the minimap tooltip
-------------------------------------------------------------------------------
function FM:TooltipLines()
    if not FM:Enabled() then return {} end
    local s = ns.db and Session()
    if not s then return {} end
    local t = Totals(s)
    local lines = {}
    local state = s.since and "" or ("  |cff9a9a9a(" .. L["paused"] .. ")|r")
    lines[#lines + 1] = { L["Gold per hour"] .. state, t.perHour and (Signed(t.perHour) .. " / h") or "-" }
    lines[#lines + 1] = { format("%s  |cff9a9a9a%s|r", Clock(t.secs), s.zone or ""), Signed(t.total) }
    local goal = GoalText(t)
    if goal then lines[#lines + 1] = { format(L["Goal %s"], ns.Money(Goal())), goal } end
    return lines
end

-------------------------------------------------------------------------------
--  Zones: the history summed up per zone, best gold per hour first.
-------------------------------------------------------------------------------
local function ZoneRows()
    local by, rows = {}, {}
    for _, h in ipairs(Data().history) do
        local z = h.zone or "?"
        local r = by[z]
        if not r then
            r = { kind = "zone", zone = z, n = 0, secs = 0, total = 0 }
            by[z] = r
            rows[#rows + 1] = r
        end
        local total = (h.money or 0) + (h.value or 0) - (h.costs or 0)
        r.n = r.n + 1
        r.secs = r.secs + (h.secs or 0)
        r.total = r.total + total
        local ph = (h.secs or 0) >= 60 and floor(total * 3600 / h.secs) or nil
        if ph and (not r.bestPH or ph > r.bestPH) then r.bestPH = ph end
    end
    for _, r in ipairs(rows) do r.ph = r.secs >= 60 and floor(r.total * 3600 / r.secs) or nil end
    sort(rows, function(a, b)
        if (a.ph or -1e12) ~= (b.ph or -1e12) then return (a.ph or -1e12) > (b.ph or -1e12) end
        return a.zone < b.zone
    end)
    if #rows == 0 then rows[1] = { kind = "empty", text = L["No farm sessions yet"] } end
    return rows
end

-------------------------------------------------------------------------------
--  Window
-------------------------------------------------------------------------------
local W = 300   -- narrow: it can stay open next to the game
local frame, rate, sub, stats, list, listBox, tabItems, tabHist, tabZones, startBtn, stopBtn, resetBtn, detailBtn
local view = "items"   -- items | history | zones


local function Show(key) return Opts()["farmShow" .. key] ~= false end

-- The three sources of an item's value, in this order everywhere.
local SOURCES = {
    { key = "vendor", show = "Vendor", label = "Vendor", short = "V" },
    { key = "ah", show = "AH", label = "AH", short = "AH" },
    { key = "de", show = "DE", label = "Disenchant", short = "DE" },
}

-- The stats, as a sum that adds up: coins + items (split by where their value
-- comes from) - costs = total. Below: the most valuable item, XP and kills.
-- A row: { left, right, dim = indented sub row, sep = a line above it }.
local DASH = "|cff777777-|r"
local function StatRows(t)
    local rows = {}
    local function Add(key, label, value)
        if Show(key) then rows[#rows + 1] = { label, value } end
    end
    local goal = GoalText(t)
    if goal then rows[#rows + 1] = { format(L["Goal %s"], ns.Money(Goal())), goal } end
    Add("Money", L["Coins"], t.money > 0 and ns.Money(t.money) or DASH)
    -- Items: the counted value, and where it comes from (only the sources that
    -- give something; switched off in the options = not listed).
    local label = Show("Count") and format(L["Items (%d)"], t.count) or L["Items"]
    rows[#rows + 1] = { label, t.value > 0 and ns.Money(t.value) or DASH }
    -- Always all parts that give something: together they make the item value.
    for _, src in ipairs(SOURCES) do
        if t.partN[src.key] > 0 then
            rows[#rows + 1] = { format("   %s  |cff777777(%d)|r", L[src.label], t.partN[src.key]),
                ns.Money(t.part[src.key]), dim = true }
        end
    end
    -- Items without a price in what counts (e.g. no AH price with "AH value").
    if t.noValue > 0 then
        rows[#rows + 1] = { format("   %s  |cff777777(%d)|r", L["No price"], t.noValue), DASH, dim = true }
    end
    if CostsOn() and t.costs > 0 then Add("Costs", L["Repairs and purchases"], "|cffff6655-|r" .. ns.Money(t.costs)) end
    rows[#rows + 1] = { L["Total"], Signed(t.total), sep = true, strong = true }
    if Show("Best") then
        -- Icon and name on the left (cut off when long), the value on the right.
        local b = t.best
        rows[#rows + 1] = { b and format("|T%s:12:12:0:0:64:64:5:59:5:59|t %s", b.icon or 134400, b.link or b.name or "?")
            or L["Most valuable"], b and ns.Money(t.bestV) or "|cff777777-|r" }
    end
    if t.xp > 0 then
        Add("XP", L["XP gained"], Big(t.xp) .. (t.xpHour and ("  |cff9a9a9a" .. Big(t.xpHour) .. " / h|r") or ""))
    end
    if t.kills > 0 then Add("XP", L["Kills"], tostring(t.kills)) end
    return rows
end

local function ItemRows(s)
    local rows = {}
    for id, it in pairs(s and s.items or {}) do rows[#rows + 1] = { kind = "item", it = it, id = id } end
    sort(rows, function(a, b)
        local ia, ib = FM.Ignored(a.id), FM.Ignored(b.id)
        if ia ~= ib then return ib end   -- ignored ones at the end
        local va, vb = ItemValue(a.it) * a.it.n, ItemValue(b.it) * b.it.n
        if va ~= vb then return va > vb end
        return (a.it.name or "") < (b.it.name or "")
    end)
    if #rows == 0 then rows[1] = { kind = "empty", text = s and L["Nothing looted yet"] or L["Press Start to begin a farm session."] } end
    return rows
end

local function HistRows()
    local rows = {}
    -- The session goes in "rec": "h" is the row height for St.List.
    for i, h in ipairs(Data().history) do rows[#rows + 1] = { kind = "hist", rec = h, index = i } end
    if #rows == 0 then rows[1] = { kind = "empty", text = L["No farm sessions yet"] } end
    return rows
end

local function SetIgnored(id, on)
    local o = Opts()
    o.farmIgnore = o.farmIgnore or {}
    o.farmIgnore[id] = on or nil
    Changed()
    FM:Refresh(true)
end

local function Make(l)
    local row = CreateFrame("Button", nil, l)
    St.RowBackground(row)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row.icon = St.Icon(row, 22)
    row.icon:SetPoint("LEFT", 6, 0)
    row.title = St.Text(row, 11)
    row.title:SetPoint("LEFT", row.icon, "RIGHT", 8, 0)
    row.title:SetPoint("RIGHT", row, "RIGHT", -130, 0)
    row.value = St.Text(row, 11, "RIGHT")
    row.value:SetPoint("RIGHT", -8, 0)
    -- Items: a second line with vendor · AH · disenchant value (the counted one lit).
    row.detail = St.Text(row, 9)
    row.detail:SetPoint("BOTTOMLEFT", row.icon, "BOTTOMRIGHT", 8, -1)
    row.detail:SetPoint("RIGHT", row, "RIGHT", -8, 0)
    row.detail:SetWordWrap(false)
    row.empty = St.Text(row, 11, "CENTER")
    row.empty:SetPoint("CENTER")
    row.empty:SetTextColor(1, 1, 1, 0.45)
    row:SetScript("OnClick", function(self, button)
        local item = self.item
        if not item then return end
        if item.kind == "item" and IsModifiedClick("CHATLINK") then
            HandleModifiedItemClick(item.it.link)
        elseif item.kind == "item" and button == "RightButton" then
            local ignored = FM.Ignored(item.id)
            St.ContextMenu({
                ignored and { L["Count this item again"], function() SetIgnored(item.id, false) end }
                    or { L["Don't count this item"], function() SetIgnored(item.id, true) end },
                { CANCEL or "Cancel", function() end },
            })
        elseif item.kind == "hist" and button == "RightButton" then
            local menu = ShareMenu(RecordShareText(item.rec))
            menu[#menu + 1] = { L["Delete this session"], function()
                table.remove(Data().history, item.index)
                FM:Refresh()
            end, true }
            menu[#menu + 1] = { CANCEL or "Cancel", function() end }
            St.ContextMenu(menu)
        end
    end)
    row:SetScript("OnEnter", function(self)
        self:PaintState(false)
        local item = self.item
        if not item then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if item.kind == "item" then
            if not pcall(GameTooltip.SetHyperlink, GameTooltip, item.it.link) then GameTooltip:AddLine(item.it.name or "?") end
            -- Each value for one item; the counted one gold, with the stack's value.
            local it = item.it
            local used, v = ItemSource(it)
            if FM.Ignored(item.id) then used = nil end
            GameTooltip:AddLine(" ")
            local values = { vendor = it.sell or 0, ah = it.ah or 0, de = it.de or 0 }
            local labels = { vendor = "Vendor value", ah = "AH value", de = "Disenchant value" }
            for _, src in ipairs(SOURCES) do
                local val = values[src.key]
                local right = val > 0 and ns.Money(val) or L["no price"]
                if src.key == used and val > 0 then
                    GameTooltip:AddDoubleLine("> " .. L[labels[src.key]], right, 1, 0.82, 0, 1, 0.82, 0)
                else
                    GameTooltip:AddDoubleLine("   " .. L[labels[src.key]], right, 0.7, 0.7, 0.7, 0.7, 0.7, 0.7)
                end
            end
            if used and it.n > 1 then
                GameTooltip:AddDoubleLine(format(L["Counted (x%d)"], it.n), ns.Money(v * it.n), 1, 1, 1, 1, 1, 1)
            end
            if it.q == 0 and Opts().farmGreyVendor ~= false then
                GameTooltip:AddLine(L["Grey item: counts with its vendor value."], 0.6, 0.6, 0.6, true)
            end
            if (it.matN or 0) > 0 then
                GameTooltip:AddLine(L["From disenchanting: replaces the item, counts with its AH value."], 0.6, 0.6, 0.6, true)
            end
            if (it.ah or 0) > 0 or (it.de or 0) > 0 then
                GameTooltip:AddLine(L["AH and disenchant value: after the 5% auction house cut."], 0.6, 0.6, 0.6, true)
            end
            if FM.Ignored(item.id) then GameTooltip:AddLine(L["Not counted"], 1, 0.5, 0.4) end
            GameTooltip:AddLine(L["Right-click: count it or not"], 0.6, 0.6, 0.6)
        elseif item.kind == "hist" then
            local h = item.rec
            GameTooltip:AddLine(h.zone or "?")
            GameTooltip:AddDoubleLine(L["Time"], Clock(h.secs), 1, 1, 1, 1, 1, 1)
            -- Coins + items (counted value) - costs = total; the three values below.
            GameTooltip:AddDoubleLine(L["Coins"], ns.Money(h.money), 1, 1, 1, 1, 1, 1)
            if h.value then
                GameTooltip:AddDoubleLine(format(L["Items (%d)"], h.count or 0), ns.Money(h.value), 1, 1, 1, 1, 1, 1)
            end
            if (h.costs or 0) > 0 then GameTooltip:AddDoubleLine(L["Repairs and purchases"], "-" .. ns.Money(h.costs), 1, 1, 1, 1, 0.4, 0.35) end
            GameTooltip:AddDoubleLine(L["Total"], Signed((h.money or 0) + (h.value or 0) - (h.costs or 0)), 1, 0.82, 0, 1, 0.82, 0)
            GameTooltip:AddDoubleLine("   " .. L["All to the vendor"], ns.Money(h.vendor or 0), 0.7, 0.7, 0.7, 0.7, 0.7, 0.7)
            if (h.ah or 0) > 0 then GameTooltip:AddDoubleLine("   " .. L["All on the AH"], ns.Money(h.ah), 0.7, 0.7, 0.7, 0.7, 0.7, 0.7) end
            if (h.de or 0) > 0 then GameTooltip:AddDoubleLine("   " .. L["All disenchanted"], ns.Money(h.de), 0.7, 0.7, 0.7, 0.7, 0.7, 0.7) end
            if not h.value then GameTooltip:AddDoubleLine(L["Items looted"], h.count or 0, 1, 1, 1, 1, 1, 1) end
            if h.best then GameTooltip:AddDoubleLine(L["Most valuable"], (h.best.link or "?") .. " " .. ns.Money(h.best.v), 1, 1, 1, 1, 1, 1) end
            if (h.xp or 0) > 0 then GameTooltip:AddDoubleLine(L["XP gained"], Big(h.xp), 1, 1, 1, 1, 1, 1) end
            if (h.kills or 0) > 0 then GameTooltip:AddDoubleLine(L["Kills"], h.kills, 1, 1, 1, 1, 1, 1) end
            GameTooltip:AddLine(L["Right-click: post or delete"], 0.6, 0.6, 0.6)
        elseif item.kind == "zone" then
            GameTooltip:AddLine(item.zone)
            GameTooltip:AddDoubleLine(L["Sessions"], item.n, 1, 1, 1, 1, 1, 1)
            GameTooltip:AddDoubleLine(L["Time"], Clock(item.secs), 1, 1, 1, 1, 1, 1)
            GameTooltip:AddDoubleLine(L["Total"], Signed(item.total), 1, 1, 1, 1, 1, 1)
            if item.ph then GameTooltip:AddDoubleLine(L["Gold per hour"], Signed(item.ph), 1, 1, 1, 1, 1, 1) end
            if item.bestPH then GameTooltip:AddDoubleLine(L["Best session"], Signed(item.bestPH) .. " / h", 1, 1, 1, 1, 1, 1) end
        end
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function(self)
        self:PaintState(false)
        GameTooltip:Hide()
    end)
    return row
end

-- Short money for the item lines: "12g", "1.5g", "34s", "7c".
local function Short(copper)
    copper = floor(copper or 0)
    if copper >= 100000 then return floor(copper / 10000) .. "g" end
    if copper >= 10000 then return format("%.1fg", copper / 10000):gsub("%.0g", "g") end
    if copper >= 100 then return floor(copper / 100) .. "s" end
    return copper .. "c"
end

-- "V 1.5g · AH 3g · DE -" for a stack: the counted source white, the rest grey.
local function DetailText(it, ignored)
    local used = not ignored and ItemSource(it)
    local parts = {}
    for _, src in ipairs(SOURCES) do
        local v = (src.key == "vendor" and it.sell or it[src.key]) or 0
        local text = L[src.short] .. " " .. (v > 0 and Short(v * it.n) or "-")
        parts[#parts + 1] = (src.key == used and v > 0) and ("|cffffffff" .. text .. "|r") or ("|cff8a8a8a" .. text .. "|r")
    end
    return table.concat(parts, "  ·  ")
end

local function Fill(row, item)
    row:PaintState(false)
    local empty = item.kind == "empty"
    local isItem = item.kind == "item"
    row.empty:SetShown(empty)
    row.icon:SetShown(not empty)
    row.title:SetShown(not empty)
    row.value:SetShown(not empty)
    row.detail:SetShown(isItem)
    -- Items: name and value on the upper line, the three values below.
    row.title:ClearAllPoints()
    row.title:SetPoint("LEFT", row.icon, "RIGHT", 8, isItem and 6 or 0)
    row.title:SetPoint("RIGHT", row, "RIGHT", -130, isItem and 6 or 0)
    row.value:ClearAllPoints()
    row.value:SetPoint("RIGHT", -8, isItem and 6 or 0)
    if empty then
        row.empty:SetText(item.text)
        return
    end
    if isItem then
        local it = item.it
        local ignored = FM.Ignored(item.id)
        row.icon:SetItem(it.icon, it.q)
        row.title:SetText((it.name or "?") .. (it.n > 1 and ("  |cff9a9a9ax" .. it.n .. "|r") or ""))
        local r, g, b = ns.QualityColor(it.q)
        row.title:SetTextColor(r, g, b, ignored and 0.4 or 1)
        row.value:SetText(ignored and ("|cff777777" .. L["not counted"] .. "|r") or ns.Money(ItemValue(it) * it.n))
        row.detail:SetText(DetailText(it, ignored))
        row.detail:SetAlpha(ignored and 0.5 or 1)
    elseif item.kind == "zone" then
        row.icon:SetItem("Interface\\Icons\\INV_Misc_Map_01")
        row.title:SetText(format("%s  |cff9a9a9a%d × · %s|r", item.zone, item.n, Clock(item.secs)))
        row.title:SetTextColor(1, 1, 1, 0.9)
        row.value:SetText(item.ph and (Signed(item.ph) .. " / h") or Signed(item.total))
    else
        local h = item.rec
        row.icon:SetItem(h.best and h.best.icon or 133784, h.best and h.best.q)
        row.title:SetText(format("%s  |cff9a9a9a%s %s · %s|r", h.zone or "?", ns.DayLabel(h.t), ns.Clock(h.t), Clock(h.secs)))
        row.title:SetTextColor(1, 1, 1, 0.9)
        local total = (h.money or 0) + (h.value or 0) - (h.costs or 0)
        local ph = (h.secs or 0) >= 60 and floor(total * 3600 / h.secs) or nil
        row.value:SetText(ph and (Signed(ph) .. " / h") or Signed(total))
    end
end

-- Compact by default (to keep open while farming): the per-hour figure, the session
-- line, the buttons and the chosen stats. "+" folds out the items / history list.
local LIST_H = 240   -- height of the folded-out list
local ROW_H = 16     -- one stats line
local MAX_ROWS = 11
local PICK_H = 24    -- the "what counts" dropdown at the top of the stats

local function Layout(nRows)
    local statsH = PICK_H + nRows * ROW_H + 4
    stats:SetHeight(statsH)
    for i, line in ipairs(stats.lines) do
        line.left:SetShown(i <= nRows)
        line.right:SetShown(i <= nRows)
        if i > nRows then line.sep:Hide() end
    end
    local open = Opts().farmDetails
    tabItems:SetShown(open or false)
    tabHist:SetShown(open or false)
    tabZones:SetShown(open or false)
    listBox:SetShown(open or false)
    detailBtn.text:SetText(open and "-" or "+")
    if frame.sizing then return end   -- the player is dragging the size right now
    local h = 94 + statsH + 8
    if open then
        -- The list takes the height the window was dragged to (else the default).
        local user = frame.UserHeight and frame:UserHeight()
        local listH = user and (user - h - 34) or LIST_H
        if listH < 100 then listH = LIST_H end
        listBox:SetHeight(listH)
        h = h + 26 + listH + 8
    end
    frame:SetHeight(h)
end

-- The thin goal bar along the top of the stats.
local function PaintGoal(t)
    local goal = Goal()
    if not (t and goal > 0) then
        stats.goal:Hide()
        return
    end
    local pct = max(0, min(1, t.total / goal))
    local w = max(1, (stats:GetWidth() - 2) * pct)
    if t.total >= goal then stats.goal:SetColorTexture(0.4, 0.87, 0.4, 0.9)
    else stats.goal:SetColorTexture(St.Accent()) end
    stats.goal:SetWidth(w)
    stats.goal:SetShown(pct > 0)
end

function FM:Refresh(keepOffset)
    if not (frame and frame:IsShown()) then return end
    local s = Session()
    if s then RefreshPrices(s) end
    local t = s and Totals(s)
    -- Gold per hour, big, and the session line.
    FM.PaintHead(s, t)
    -- Basis of the per-hour figure.
    local basis = format(L["per hour counts coins + %s"], L[FM.Base().label])
    if CostsOn() then basis = basis .. " - " .. L["costs"] end
    stats.basis:SetText(basis)
    -- Stats rows.
    local rows = t and StatRows(t) or {}
    for i, line in ipairs(stats.lines) do
        local r = rows[i]
        line.left:SetText(r and r[1] or "")
        line.right:SetText(r and r[2] or "")
        -- Sub rows dimmer, the total white with a line above it.
        line.left:SetTextColor(1, 1, 1, (r and r.strong) and 1 or ((r and r.dim) and 0.5 or 0.75))
        line.right:SetAlpha((r and r.dim) and 0.75 or 1)
        line.sep:SetShown((r and r.sep and i > 1) or false)
    end
    Layout(min(#rows, MAX_ROWS))
    PaintGoal(t)
    FM.SyncDisenchant()   -- the session changed: the next item to disenchant may too
    -- Buttons.
    local running = s and s.since
    startBtn.text:SetText(running and L["Pause"] or (s and L["Resume"] or L["Start"]))
    stopBtn:SetEnabled(s ~= nil)
    resetBtn:SetEnabled(s ~= nil)
    if Opts().farmDetails then
        tabItems:SetActive(view == "items")
        tabHist:SetActive(view == "history")
        tabZones:SetActive(view == "zones")
        local data = view == "items" and ItemRows(s) or (view == "zones" and ZoneRows() or HistRows())
        list:SetData(data, keepOffset)
    end
end

-- opts.farmKeepOpen (on unless false): the window stays open (Esc, combat, loading
-- screens and the map do not close it) and opens again after a reload or login.
-- Off: Esc closes it like before (UISpecialFrames).
local function KeepOpen() return Opts().farmKeepOpen ~= false end

local function Init()
    frame = St.Window("NibbelzInstanceFarmGoldFrame", W, 200, L["Gold per hour"], "farm")
    frame:Place({ "CENTER", UIParent, "CENTER", 320, 40 })
    frame:SetScale(ns.db.opts.scale or 1)
    frame:SetFrameStrata("HIGH")
    -- Drag the corner: the width always, the height while the list is folded out
    -- (folded in, the window is as tall as its stats). Double-click: default size.
    St.Resizable(frame, 260, 150, 800, 1100, function() FM:Refresh(true) end)
    frame:Hide()
    FM:ApplyKeepOpen()
    -- The X closes it for good (until opened again); anything else that hides it
    -- (combat, a loading screen, the map, other addons) is undone, see below.
    frame.close:SetScript("OnClick", function() FM:Close() end)

    local logo = frame.bar:CreateTexture(nil, "OVERLAY")
    logo:SetSize(16, 16)
    logo:SetPoint("LEFT", 10, 0)
    logo:SetTexture("Interface\\Icons\\INV_Misc_Bag_10_Blue")
    logo:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    frame.title:ClearAllPoints()
    frame.title:SetPoint("LEFT", logo, "RIGHT", 6, 0)
    frame.title:SetPoint("RIGHT", frame.close, "LEFT", -48, 0)
    -- Left of the X: reset the instances, then disenchant (see "Disenchant list" below).
    frame.instReset = ns.Instances:ResetButton(frame.bar, 16)
    frame.instReset:SetPoint("RIGHT", frame.close, "LEFT", -4, 0)
    FM.BuildDisenchantButton(frame)

    rate = St.Text(frame, 18)
    rate:SetPoint("TOPLEFT", 12, -36)
    sub = St.Text(frame, 10)
    sub:SetPoint("TOPLEFT", 12, -58)
    sub:SetPoint("RIGHT", frame, "RIGHT", -12, 0)
    sub:SetTextColor(1, 1, 1, St.DIM + 0.2)

    -- Buttons: start / pause, stop (save), reset, and "+" for the list.
    startBtn = St.Button(frame, L["Start"], 64, 20, function()
        if FM:IsRunning() then FM:Pause() else FM:Start() end
    end)
    startBtn:SetPoint("TOPLEFT", 10, -72)
    stopBtn = St.Button(frame, L["Stop & save"], 100, 20, function() FM:Stop() end)
    stopBtn:SetPoint("LEFT", startBtn, "RIGHT", 4, 0)
    resetBtn = St.Button(frame, L["Reset"], 74, 20, function()
        St.Confirm(L["Throw the running farm session away?"], function() FM:Reset() end)
    end)
    resetBtn:SetPoint("LEFT", stopBtn, "RIGHT", 4, 0)
    resetBtn.danger = true
    if resetBtn.Paint then resetBtn:Paint() end
    -- Not to be mixed up with the instance reset (the round icon in the title bar).
    resetBtn:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine(L["Reset gold per hour"], 1, 1, 1)
        GameTooltip:AddLine(L["Throws the running farm session away, without saving it. The instances are not reset (that is the round icon in the title bar)."], 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end)
    resetBtn:HookScript("OnLeave", function() GameTooltip:Hide() end)
    detailBtn = St.Button(frame, "+", 24, 20, function()
        Opts().farmDetails = not Opts().farmDetails or nil
        FM:Refresh()
    end)
    detailBtn:SetPoint("TOPRIGHT", -10, -72)
    detailBtn:SetScript("OnEnter", function(self)
        if self.Paint then self:Paint() end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(L["Items, history and zones"], 1, 1, 1)
        GameTooltip:Show()
    end)
    detailBtn:SetScript("OnLeave", function(self)
        if self.Paint then self:Paint() end
        GameTooltip:Hide()
    end)

    -- Stats: only the rows switched on in the options; the window fits them.
    -- Right-click: post the session to the group or guild chat.
    stats = CreateFrame("Frame", nil, frame)
    stats:SetPoint("TOPLEFT", 8, -98)
    stats:SetPoint("TOPRIGHT", -8, -98)
    local sbg = St.Fill(stats, St.INSET)
    sbg:SetAllPoints()
    St.Border(stats, 0.06)
    stats.goal = stats:CreateTexture(nil, "ARTWORK")
    stats.goal:SetPoint("TOPLEFT", 1, -1)
    stats.goal:SetHeight(2)
    stats.goal:Hide()
    -- What counts: a dropdown box (dark field, edge, arrow) with the current choice.
    -- Click: choose (all combinations of vendor, AH, disenchant).
    local pick = CreateFrame("Button", nil, stats)
    pick:SetPoint("TOPLEFT", 5, -4)
    pick:SetPoint("TOPRIGHT", -5, -4)
    pick:SetHeight(PICK_H - 6)
    local pbg = St.Fill(pick, { 0, 0, 0, 0.35 })
    pbg:SetAllPoints()
    St.Border(pick, 0.18)
    pick.arrow = pick:CreateTexture(nil, "ARTWORK")
    pick.arrow:SetSize(14, 14)
    pick.arrow:SetPoint("RIGHT", -3, -2)
    pick.arrow:SetTexture("Interface\\Buttons\\Arrow-Down-Up")
    stats.basis = St.Text(pick, 9)
    stats.basis:SetPoint("LEFT", 6, 0)
    stats.basis:SetPoint("RIGHT", pick.arrow, "LEFT", -4, 0)
    stats.basis:SetWordWrap(false)
    stats.basis:SetTextColor(1, 1, 1, 0.8)
    local function PaintPick(hover)
        stats.basis:SetTextColor(1, 1, 1, hover and 1 or 0.8)
        if hover then
            local r, g, b = St.Accent()
            pick:SetBorderColor(r, g, b, 0.9)
        else
            pick:SetBorderColor(St.Line(0.18))
        end
        pick.arrow:SetVertexColor(1, 1, 1, hover and 1 or 0.75)
    end
    PaintPick(false)
    pick:SetScript("OnClick", function()
        local cur, menu = FM.Base().key, {}
        for _, b in ipairs(FM.BASES) do
            local key = b.key
            menu[#menu + 1] = { (key == cur and "> " or "   ") .. L[b.label], function() FM:SetBase(key) end, nil, key == cur }
        end
        menu[#menu + 1] = { CANCEL or "Cancel", function() end }
        St.ContextMenu(menu, pick)   -- drops down from the box (stays on the screen)
    end)
    pick:SetScript("OnEnter", function(self)
        PaintPick(true)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(L["Click: choose what counts"], 1, 1, 1)
        GameTooltip:AddLine(L["Vendor, AH, disenchant or a mix: with more than one, each item counts with the highest of them."], 0.7, 0.7, 0.7, true)
        GameTooltip:Show()
    end)
    pick:SetScript("OnLeave", function()
        PaintPick(false)
        GameTooltip:Hide()
    end)
    stats.lines = {}
    for i = 1, MAX_ROWS do
        local right = St.Text(stats, 10, "RIGHT")
        right:SetPoint("TOPRIGHT", -6, -PICK_H - (i - 1) * ROW_H)
        local left = St.Text(stats, 10)
        left:SetPoint("TOPLEFT", 6, -PICK_H - (i - 1) * ROW_H)
        left:SetPoint("RIGHT", right, "LEFT", -6, 0)
        left:SetTextColor(1, 1, 1, 0.75)
        -- A thin line above the total.
        local sep = stats:CreateTexture(nil, "ARTWORK")
        sep:SetColorTexture(1, 1, 1, 0.15)
        sep:SetHeight(1)
        sep:SetPoint("TOPLEFT", 6, -PICK_H - (i - 1) * ROW_H + 2)
        sep:SetPoint("TOPRIGHT", -6, -PICK_H - (i - 1) * ROW_H + 2)
        sep:Hide()
        stats.lines[i] = { left = left, right = right, sep = sep }
    end
    stats:EnableMouse(true)
    stats:SetScript("OnMouseUp", function(_, button)
        if button ~= "RightButton" then return end
        local text = SessionShareText()
        if not text then return end
        local menu = ShareMenu(text)
        if #menu == 0 then
            ns.Print(L["You are not in a group or guild."])
            return
        end
        menu[#menu + 1] = { CANCEL or "Cancel", function() end }
        St.ContextMenu(menu)
    end)
    stats:SetScript("OnEnter", function(self)
        local s = Session()
        if not s then return end
        local t = Totals(s)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        -- The items' value if all of them went one way (grey ones too), and how many
        -- have no price there (an AH or disenchant value may then be too low).
        -- The items' value with every choice of what counts (the current one gold),
        -- and how many items have no AH or disenchant price.
        GameTooltip:AddLine(format(L["Items (%d): value with each choice"], t.count))
        local cur = FM.Base().key
        for _, b in ipairs(FM.BASES) do
            local v = FM.ItemsValue(s, b.key)
            local label, right = L[b.label], v > 0 and ns.Money(v) or "-"
            if b.key == cur then
                GameTooltip:AddDoubleLine("> " .. label, right, 1, 0.82, 0, 1, 0.82, 0)
            else
                GameTooltip:AddDoubleLine("   " .. label, right, 0.75, 0.75, 0.75, 1, 1, 1)
            end
        end
        if t.noAH > 0 or t.noDE > 0 then
            GameTooltip:AddLine(format(L["Without AH price: %d  ·  without disenchant price: %d"], t.noAH, t.noDE), 0.6, 0.6, 0.6, true)
        end
        GameTooltip:AddLine(L["With more than one: each item counts with the highest of them."], 0.6, 0.6, 0.6, true)
        if (s.disenchanted or 0) > 0 then
            GameTooltip:AddLine(format(L["%d disenchanted: taken out, their materials count."], s.disenchanted), 0.6, 0.6, 0.6, true)
        end
        if (s.gone or 0) > 0 then
            GameTooltip:AddLine(format(L["%d gone from your bags (used, destroyed): taken out."], s.gone), 0.6, 0.6, 0.6, true)
        end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(L["Click the line at the top to change what counts."], 0.8, 0.8, 0.8)
        GameTooltip:AddLine(L["Right-click: post to the group or guild chat"], 0.8, 0.8, 0.8)
        GameTooltip:Show()
    end)
    stats:SetScript("OnLeave", function() GameTooltip:Hide() end)

    -- Items / history / zones (folded out with "+").
    tabItems = St.Button(frame, L["Items"], 80, 20, function() view = "items"; FM:Refresh() end)
    tabItems:SetPoint("TOPLEFT", stats, "BOTTOMLEFT", 0, -6)
    tabHist = St.Button(frame, L["History"], 80, 20, function() view = "history"; FM:Refresh() end)
    tabHist:SetPoint("LEFT", tabItems, "RIGHT", 4, 0)
    tabZones = St.Button(frame, L["Zones"], 80, 20, function() view = "zones"; FM:Refresh() end)
    tabZones:SetPoint("LEFT", tabHist, "RIGHT", 4, 0)

    listBox = CreateFrame("Frame", nil, frame)
    listBox:SetPoint("TOPLEFT", tabItems, "BOTTOMLEFT", 0, -4)
    listBox:SetPoint("TOPRIGHT", stats, "BOTTOMRIGHT", 0, -30)
    listBox:SetHeight(LIST_H)
    local ibg = St.Fill(listBox, St.INSET)
    ibg:SetAllPoints()
    St.Border(listBox, 0.06)
    list = St.List(listBox, 28, Make, Fill)
    list:SetPoint("TOPLEFT", 4, -4)
    list:SetPoint("BOTTOMRIGHT", -4, 4)

    -- The clock and the per-hour figure move once a second, only while the window
    -- is open and a session runs; only those lines are repainted then.
    local ticker
    frame:HookScript("OnShow", function()
        FM:Refresh()
        if not ticker then ticker = C_Timer.NewTicker(1, function() if FM:IsRunning() then FM:Tick() end end) end
    end)
    frame:HookScript("OnHide", function()
        if ticker then ticker:Cancel(); ticker = nil end
        -- Hidden by something else while it should stay open: show it again.
        if KeepOpen() and ns.Char().farmOpen and FM:Enabled() then
            C_Timer.After(0, function()
                if frame and not frame:IsShown() and ns.Char().farmOpen and FM:Enabled() then frame:Show() end
            end)
        end
    end)
end

-- Once a second: the big per-hour figure and the session line (time, total).
local function PaintHead(s, t)
    if t and t.perHour then
        rate:SetText(Signed(t.perHour) .. "  |cff9a9a9a/ h|r")
    else
        rate:SetText("|cff777777-  / h|r")
    end
    if s then
        sub:SetText(format("%s  ·  %s  ·  %s%s", Clock(t.secs), s.zone or "?", Signed(t.total),
            s.since and "" or ("  |cffff8040(" .. L["paused"] .. ")|r")))
    else
        sub:SetText(L["No farm session running"])
    end
end
FM.PaintHead = PaintHead

function FM:Tick()
    if not (frame and frame:IsShown()) then return end
    local s = Session()
    local t = s and Totals(s)
    PaintHead(s, t)
    -- The goal's time left moves with the per-hour figure.
    if t and Goal() > 0 then
        local line = stats.lines[1]
        local goal = GoalText(t)
        if goal then line.right:SetText(goal) end
    end
end

function FM:Toggle()
    if not ns.db then return end
    if not FM:Enabled() then
        ns.Print(L["Gold per hour is switched off (/nif)."])
        return
    end
    if not frame then Init() end
    if frame:IsShown() then self:Close() else self:Open() end
end

function FM:Open()
    if not (ns.db and FM:Enabled()) then return end
    if not frame then Init() end
    ns.Char().farmOpen = true
    frame:Show()
    frame:Raise()
end

-- Closed on purpose (X, /gph, the minimap button): stays closed.
function FM:Close()
    if ns.db then ns.Char().farmOpen = nil end
    if frame then frame:Hide() end
end

function FM:ApplyKeepOpen()
    local name = "NibbelzInstanceFarmGoldFrame"
    for i = #UISpecialFrames, 1, -1 do
        if UISpecialFrames[i] == name then tremove(UISpecialFrames, i) end
    end
    if not KeepOpen() then tinsert(UISpecialFrames, name) end
end

-- /gph goal 100: the gold goal (0 = none).
function FM:SetGoal(gold)
    gold = floor(tonumber(gold) or 0)
    Opts().farmGoal = gold > 0 and gold or nil
    local s = Session()
    if s then s.goalDone = nil; CheckGoal(s) end
    if gold > 0 then ns.Print(format(L["Gold goal: %s"], ns.Money(gold * 10000)))
    else ns.Print(L["Gold goal switched off."]) end
    self:Refresh(true)
    if ns.Options and ns.Options.Sync then ns.Options:Sync() end
end

function FM:ApplyScale()
    if frame then frame:SetScale(ns.db.opts.scale or 1) end
end

function FM:ClearHistory()
    wipe(Data().history)
    self:Refresh()
end

-- A setting that changes the sums (grey items, costs): work them out again.
function FM:SettingsChanged()
    Changed()
    self:Refresh(true)
end

-------------------------------------------------------------------------------
--  Events
-------------------------------------------------------------------------------
-- opts.farmOn (on unless false): switched off, gold per hour does nothing at all:
-- no events, no session, no window, no tooltip lines.
function FM:Enabled() return not (ns.db and ns.db.opts.farmOn == false) end

local events = CreateFrame("Frame")
local FARM_EVENTS = { "PLAYER_XP_UPDATE", "CHAT_MSG_COMBAT_XP_GAIN", "UNIT_SPELLCAST_SENT", "UNIT_SPELLCAST_SUCCEEDED",
    "BAG_UPDATE_DELAYED", "MERCHANT_SHOW", "MERCHANT_CLOSED", "MAIL_SHOW", "MAIL_CLOSED",
    "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED", "TRADE_SHOW", "TRADE_CLOSED",
    "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "SKILL_LINES_CHANGED", "SPELLS_CHANGED" }
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("PLAYER_LOGOUT")

-------------------------------------------------------------------------------
--  Disenchanting: the item goes out of the session, its dust / essences / shards
--  come in as loot ("You receive loot") and count instead. Without this the
--  item and what it turned into would both count.
--  Which item: the bag slot clicked while the spell waits for a target (the hooks
--  below), else the item name the game gives with the cast (UNIT_SPELLCAST_SENT).
-------------------------------------------------------------------------------
local DISENCHANT = 13262
local deClicked          -- link of the bag item clicked while a spell waits for its target
local deCasts = {}       -- castGUID -> { link, name }
local deSent = 0         -- GetTime() of the last Disenchant cast started

-- Only weapons and armour of green quality or better can be disenchanted.
local function Disenchantable(id, it, maxQ)
    local q = it and it.q
    if not q and GetItemInfo then q = select(3, GetItemInfo(id)) end
    if not q or q < 2 or q > (maxQ or 4) then return false end
    local classID = GetItemInfoInstant and select(6, GetItemInfoInstant(id))
    return classID == 2 or classID == 4   -- Enum.ItemClass.Weapon / Armor
end

local GetBagLink = (C_Container and C_Container.GetContainerItemLink) or _G.GetContainerItemLink
local function OnBagClick(bag, slot)
    if SpellIsTargeting and SpellIsTargeting() and GetBagLink then
        local ok, link = pcall(GetBagLink, bag, slot)
        if ok and type(link) == "string" then deClicked = link end
    end
end
for _, api in ipairs({ { C_Container, "UseContainerItem" }, { C_Container, "PickupContainerItem" },
                       { _G, "UseContainerItem" }, { _G, "PickupContainerItem" } }) do
    if api[1] and type(api[1][api[2]]) == "function" then
        if api[1] == _G then hooksecurefunc(api[2], OnBagClick) else hooksecurefunc(api[1], api[2], OnBagClick) end
    end
end

-- Take one of the disenchanted item out of the running session (if it is in it).
-- deTaken: the item of the current cast is out already (by the cast's info or by
-- the bag check, whichever comes first; the other one then leaves it).
local deTaken, deDone = false, 0
local function TakeDisenchanted(s, id, it)
    deTaken = true
    -- The loot of the next seconds is what the item turned into: it counts now
    -- (also while paused), and what came already is taken in.
    if GetTime() >= deUntil then FM.StartDisenchantLoot() end
    FM.FlushDisenchantLoot()
    it.n = it.n - 1
    if it.matN then it.matN = math.min(it.matN, it.n) end
    if it.n <= 0 then s.items[id] = nil end
    s.disenchanted = (s.disenchanted or 0) + 1
    Changed()
    FM:Refresh(true)
    ns.Print(format(L["Disenchanted %s: taken out of the session, the materials count instead."], it.link or it.name or "?"))
end

local function RemoveDisenchanted(c)
    local s = Session()
    if not s then return end
    deDone = GetTime()
    if GetTime() >= deUntil then FM.StartDisenchantLoot() end   -- loot waits until the item is found
    local taken = deTaken
    deTaken = false     -- from now on the bag check may take it (not found below)
    if taken or not c then return end
    local id = c.link and GetItemInfoInstant(c.link)
    if not (id and s.items[id]) and c.name and c.name ~= "" then
        for itemID, it in pairs(s.items) do
            if it.name == c.name then id = itemID break end
        end
    end
    local it = id and s.items[id]
    if not (it and it.n > 0) then return end
    -- Not found here (bag addons, no item name with the cast): the bag check finds
    -- the item that is missing from the bags right after the cast.
    TakeDisenchanted(s, id, it)
end

-------------------------------------------------------------------------------
--  Items that leave your bags: a key used on a door, a quest item taken away, a
--  potion drunk, an item destroyed. Their value goes out of the session.
--  Not when they go to a merchant, the mailbox, the AH or a trade: that is the
--  value being turned into money (it stays counted). The bank counts as bags.
--  Only the looted ones: you had 5 before and looted 2, the 2 go out only when
--  fewer than 2 are left. it.seen = the count last seen, it.out = handed over.
-------------------------------------------------------------------------------
local HANDOVER = { MERCHANT_SHOW = "merchant", MERCHANT_CLOSED = "merchant", MAIL_SHOW = "mail",
    MAIL_CLOSED = "mail", AUCTION_HOUSE_SHOW = "ah", AUCTION_HOUSE_CLOSED = "ah",
    TRADE_SHOW = "trade", TRADE_CLOSED = "trade" }
local handOpen, handUntil = {}, 0
local function HandingOver()
    return next(handOpen) ~= nil or GetTime() < handUntil
end

local KEYRING = _G.KEYRING_CONTAINER or -2
local NumSlots = (C_Container and C_Container.GetContainerNumSlots) or _G.GetContainerNumSlots
local SlotID = (C_Container and C_Container.GetContainerItemID) or _G.GetContainerItemID
local function SlotCount(bag, slot)
    if C_Container and C_Container.GetContainerItemInfo then
        local info = C_Container.GetContainerItemInfo(bag, slot)
        return info and info.stackCount or 0
    end
    local _, n = GetContainerItemInfo(bag, slot)
    return n or 0
end
-- Keys on the key ring (Classic), in case the item count leaves them out.
local function KeyRing()
    local keys = {}
    if not (NumSlots and SlotID) then return keys end
    local ok, n = pcall(NumSlots, KEYRING)
    for slot = 1, (ok and n or 0) do
        local id = SlotID(KEYRING, slot)
        if id then keys[id] = (keys[id] or 0) + SlotCount(KEYRING, slot) end
    end
    return keys
end

-- How many of an item you carry: bags and bank, worn, key ring.
-- keys: the key ring's counts (KeyRing()), read once per bag check.
BagCount = function(id, keys)
    if not GetItemCount then return nil end
    local have = GetItemCount(id, true) or 0
    if IsEquippedItem and IsEquippedItem(id) then have = have + 1 end
    if not keys then
        local ok, k = pcall(KeyRing)
        keys = ok and k or {}
    end
    return math.max(have, keys[id] or 0)
end

-- An item deleted (dragged out and destroyed) is gone, also while a merchant,
-- the mailbox, the AH or a trade is open (there it would count as handed over).
local deletedAt = 0
if type(DeleteCursorItem) == "function" then
    hooksecurefunc("DeleteCursorItem", function() deletedAt = GetTime() end)
end

local function CheckBags()
    local s = Session()
    if not (s and s.items and GetItemCount) then return end
    -- An item on the cursor is not gone yet.
    if CursorHasItem and CursorHasItem() then return end
    -- Right after a Disenchant cast, the weapon or armour missing from the bags is
    -- the disenchanted one (when the cast's info did not tell which).
    local disenchanting = GetTime() - deSent < 8 or GetTime() - deDone < 4
    local handing = HandingOver() and GetTime() - deletedAt > 2
    local keys, gone
    do
        local ok, k = pcall(KeyRing)
        keys = ok and k or {}
    end
    for id, it in pairs(s.items) do
        local have = BagCount(id, keys)
        local keep = math.max(0, it.n - (it.out or 0))
        if it.seen and have < it.seen and have < keep then
            -- Only an item that can be disenchanted: a potion drunk meanwhile is "gone".
            if disenchanting and not deTaken and Disenchantable(id, it) then
                TakeDisenchanted(s, id, it)
                keep = math.max(0, it.n - (it.out or 0))
            end
            if have >= keep or not s.items[id] then
                -- taken as disenchanted
            elseif handing then
                it.out = it.n - have
            else
                local n = keep - have
                it.n = it.n - n
                if it.matN then it.matN = math.min(it.matN, it.n) end
                gone = gone or {}
                gone[#gone + 1] = { it = it, n = n }
                s.gone = (s.gone or 0) + n
                if it.n <= 0 then s.items[id] = nil end
            end
        end
        it.seen = have
    end
    if gone then
        Changed()
        FM:Refresh(true)
        for _, g in ipairs(gone) do
            local name = (g.it.link or g.it.name or "?") .. (g.n > 1 and ("x" .. g.n) or "")
            ns.Print(format(L["%s is no longer in your bags: taken out of the session."], name))
        end
    end
end

-------------------------------------------------------------------------------
--  Disenchant list (icon in the title bar, only for enchanters): a window with
--  every green or blue weapon / armour of the running session in your bags.
--  Each row: "Disenchant" casts on that bag slot, "Skip" takes it out of the list
--  (until the next login). Epic items are never listed.
--  Casting on an item needs secure buttons, which cannot be changed, shown or
--  hidden in a fight: the window is built and filled out of a fight only, closes
--  when one starts and opens again after it. A row only acts while the spell
--  waits for its target, so a failed cast never uses or equips the item.
-------------------------------------------------------------------------------
local deSkip = {}           -- links (or item IDs) skipped, until the next login
local deIcon, deWin         -- the icon in the farm window's title bar, the list window
local deRows, deList = {}, {}   -- the rows; { bag, slot, id, it, link, locked } of the items
local deReopen              -- the list was open when a fight started
local NUM_BAGS = _G.NUM_BAG_SLOTS or 4
-- Rows shown by default (the window fits them); dragged taller, up to DE_MAX.
local DE_ROWS, DE_MAX, DE_ROW_H, DE_W = 10, 26, 24, 330

-- Enchanting as a profession (skill line 333). The Disenchant spell alone is not
-- enough: some clients report it as known for every character.
local ENCHANTING_LINE, ENCHANTING_SPELL = 333, 7411
local ENCHANTING_RANKS = { 7411, 7412, 7413, 13920, 28029, 51313 }   -- Apprentice .. Grand Master
local function HasEnchanting()
    local known = IsPlayerSpell or IsSpellKnown
    if known then
        for _, id in ipairs(ENCHANTING_RANKS) do
            if known(id) then return true end
        end
    end
    if GetProfessions and GetProfessionInfo then
        -- prof1, prof2, archaeology, fishing, cooking: any of them may be nil
        -- (ipairs would stop at the first gap).
        local profs = { GetProfessions() }
        for i = 1, 6 do
            local idx = profs[i]
            if idx and select(7, GetProfessionInfo(idx)) == ENCHANTING_LINE then return true end
        end
    end
    if GetNumSkillLines and GetSkillLineInfo then
        local name = (C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(ENCHANTING_SPELL))
            or (GetSpellInfo and GetSpellInfo(ENCHANTING_SPELL))
        for i = 1, GetNumSkillLines() do
            local skill, header = GetSkillLineInfo(i)
            if not header and skill and (skill == name or skill == "Enchanting" or skill == "Verzauberkunst") then
                return true
            end
        end
    end
    return false
end

local function KnowsDisenchant()
    if not HasEnchanting() then return false end
    if IsPlayerSpell then return IsPlayerSpell(DISENCHANT) end
    return IsSpellKnown and IsSpellKnown(DISENCHANT) or false
end

local function SkipKey(e) return e.link or e.id end

-- Demo (/gph demo): the list with a few dungeon items that are not in your bags,
-- for any character. Disenchant and Skip only take them out of the list; nothing
-- is cast. Closing the window ends the demo.
local DEMO_ITEMS = {
    { 5191, "Cruel Barb", 3 }, { 6220, "Meteor Shard", 3 }, { 6318, "Odo's Ley Staff", 3 },
    { 5193, "Cape of the Brotherhood", 3 }, { 6320, "Commander's Crest", 3 },
    { 5195, "Gold-flecked Gloves", 2 }, { 1121, "Feet of the Lynx", 2 }, { 5444, "Miner's Cape", 2 },
}
local deDemo                -- the demo's items still in the list, or nil

local function DemoLink(d)
    local link = GetItemInfo and select(2, GetItemInfo(d[1]))
    if link then return link end
    local c = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[d[3]]
    return (c and c.hex or "|cffffffff") .. "[" .. d[2] .. "]|r"
end

local function DemoRemove(d)
    for i = #(deDemo or {}), 1, -1 do
        if deDemo[i] == d then table.remove(deDemo, i) end
    end
end

-- The session's disenchantable items in the bags (no more of an item than the
-- session has: older ones of it stay out). Returns how many are skipped.
local function ScanDisenchant()
    wipe(deList)
    if deDemo then
        for _, d in ipairs(deDemo) do
            deList[#deList + 1] = { demo = d, id = d[1], it = { name = d[2] }, link = DemoLink(d) }
        end
        return 0
    end
    local skipped, seen = 0, {}
    local s = Session()
    if not (s and s.items and NumSlots and SlotID) then return skipped end
    for bag = 0, NUM_BAGS do
        local ok, n = pcall(NumSlots, bag)
        for slot = 1, (ok and n or 0) do
            local id = SlotID(bag, slot)
            local it = id and s.items[id]
            if it and it.n > (seen[id] or 0) and not FM.Ignored(id) and Disenchantable(id, it, 3) then
                seen[id] = (seen[id] or 0) + 1
                local link
                if GetBagLink then
                    local okL, l = pcall(GetBagLink, bag, slot)
                    if okL and type(l) == "string" then link = l end
                end
                local info = C_Container and C_Container.GetContainerItemInfo and C_Container.GetContainerItemInfo(bag, slot)
                local e = { bag = bag, slot = slot, id = id, it = it, link = link or it.link,
                            locked = info and info.isLocked }
                if deSkip[SkipKey(e)] then
                    skipped = skipped + 1
                else
                    deList[#deList + 1] = e
                end
            end
        end
    end
    return skipped
end

-- Rows, footer and height of the list window (out of a fight only).
local function FillDisenchant()
    if not (deWin and deWin:IsShown()) or InCombatLockdown() then return end
    local skipped = ScanDisenchant()
    -- Size set by hand (or being dragged): as many rows as fit. Else 10 and the
    -- window fits its rows.
    local manual = deWin.sizing or (deWin.UserHeight and deWin:UserHeight())
    local fit = DE_ROWS
    if manual then fit = math.max(1, math.floor((deWin:GetHeight() - 34 - 22) / DE_ROW_H)) end
    local shown = math.min(#deList, fit, DE_MAX)
    for i = 1, DE_MAX do
        local row = deRows[i]
        local e = i <= shown and deList[i] or nil
        row.e = e
        if e then
            row.icon:SetTexture(GetItemInfoInstant and select(5, GetItemInfoInstant(e.id)) or 134400)
            row.name:SetText(e.link or e.it.name or "?")
            row:SetAlpha(e.locked and 0.45 or 1)
            row.de:SetAttribute("target-bag", e.bag)
            row.de:SetAttribute("target-slot", e.slot)
            row.de:SetAttribute("type1", (not e.demo) and "spell" or nil)   -- the demo casts nothing
            row:Show()
        else
            row:Hide()
        end
    end
    deWin.empty:SetShown(#deList == 0)
    local foot = {}
    if deDemo then foot[#foot + 1] = L["Demo: nothing is really disenchanted."] end
    if #deList > shown then foot[#foot + 1] = format(L["%d more in your bags"], #deList - shown) end
    if skipped > 0 then foot[#foot + 1] = format(L["%d skipped (until the next login)"], skipped) end
    deWin.foot:SetText(table.concat(foot, "   "))
    if not manual then
        local body = shown > 0 and shown * DE_ROW_H or 40
        deWin:SetHeight(34 + body + 22)   -- 22: footer and the size grip
    end
end

local function DisenchantTooltip(owner)
    GameTooltip:SetOwner(owner, "ANCHOR_BOTTOM")
    GameTooltip:AddLine(L["Disenchant"], 1, 1, 1)
    if InCombatLockdown() then
        GameTooltip:AddLine(L["Not in a fight."], 1, 0.4, 0.35)
    elseif #deList > 0 then
        GameTooltip:AddLine(format(L["%d to disenchant"], #deList))
        GameTooltip:AddLine(L["Click: the session's items to disenchant"], 0.8, 0.8, 0.8)
    else
        GameTooltip:AddLine(L["Nothing of this session to disenchant (green and blue weapons and armour)."], 0.7, 0.7, 0.7, true)
    end
    GameTooltip:Show()
end

-- The icon's look (anything to do?) and, if open, the list.
function FM.SyncDisenchant()
    if not deIcon then return end
    local known = KnowsDisenchant()
    deIcon:SetShown(known)
    if not known then
        -- No enchanter (or Enchanting unlearned): the list goes too (not the demo).
        if deDemo then FillDisenchant() return end
        if deWin and deWin:IsShown() and not InCombatLockdown() then deWin:Hide() end
        deReopen = nil
        return
    end
    if deWin and deWin:IsShown() and not InCombatLockdown() then FillDisenchant() else ScanDisenchant() end
    local any = #deList > 0
    deIcon.tex:SetDesaturated(not any)
    deIcon.tex:SetAlpha(any and 1 or 0.4)
    if GameTooltip:IsOwned(deIcon) then DisenchantTooltip(deIcon) end
end

function FM.ToggleDisenchant()
    if not (KnowsDisenchant() or deDemo) then return end
    if InCombatLockdown() then
        ns.Print(L["Disenchant"] .. ": " .. L["Not in a fight."])
        return
    end
    if not deWin then FM.BuildDisenchantWindow() end
    deWin:SetShown(not deWin:IsShown())   -- OnShow fills it
end

function FM.BuildDisenchantButton(win)
    deIcon = CreateFrame("Button", nil, win.bar)
    deIcon:SetSize(18, 18)
    deIcon:SetPoint("RIGHT", win.instReset or win.close, "LEFT", -4, 0)
    deIcon.tex = deIcon:CreateTexture(nil, "ARTWORK")
    deIcon.tex:SetAllPoints()
    deIcon.tex:SetTexture("Interface\\Icons\\INV_Enchant_Disenchant")
    deIcon.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    local hl = deIcon:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 1, 1, 0.2)
    deIcon:SetScript("OnClick", FM.ToggleDisenchant)
    deIcon:SetScript("OnEnter", DisenchantTooltip)
    deIcon:SetScript("OnLeave", function() GameTooltip:Hide() end)
    FM.SyncDisenchant()
end

-- The list window: built out of a fight only (its secure buttons are locked in one).
function FM.BuildDisenchantWindow()
    local spell = (C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(DISENCHANT))
        or (GetSpellInfo and GetSpellInfo(DISENCHANT)) or DISENCHANT
    deWin = St.Window("NibbelzInstanceFarmDisenchantFrame", DE_W, 120, L["Disenchant"], "disenchant")
    deWin:Place({ "CENTER", UIParent, "CENTER", 0, 120 })
    deWin:SetScale(ns.db.opts.scale or 1)
    deWin:SetFrameStrata("HIGH")
    deWin:Hide()
    -- Drag the corner: width and height (more or fewer rows). Double-click: default
    -- size, the window fits its rows again.
    St.Resizable(deWin, 280, 100, 700, 34 + DE_MAX * DE_ROW_H + 22, function() FillDisenchant() end)
    deWin:HookScript("OnSizeChanged", function()
        if deWin.sizing then FillDisenchant() end   -- rows come and go while dragging
    end)

    deWin.empty = St.Text(deWin, 10)
    deWin.empty:SetPoint("TOPLEFT", 12, -40)
    deWin.empty:SetPoint("RIGHT", deWin, "RIGHT", -12, 0)
    deWin.empty:SetTextColor(1, 1, 1, 0.6)
    deWin.empty:SetText(L["Nothing of this session to disenchant (green and blue weapons and armour)."])
    deWin.foot = St.Text(deWin, 9)
    deWin.foot:SetPoint("BOTTOMLEFT", 12, 8)
    deWin.foot:SetPoint("RIGHT", deWin, "RIGHT", -24, 0)   -- clear of the size grip
    deWin.foot:SetTextColor(1, 1, 1, 0.5)

    for i = 1, DE_MAX do
        local row = CreateFrame("Frame", nil, deWin)
        local y = -34 - (i - 1) * DE_ROW_H
        row:SetPoint("TOPLEFT", 8, y)
        row:SetPoint("TOPRIGHT", -8, y)
        row:SetHeight(DE_ROW_H - 2)
        local bg = St.Fill(row, St.INSET)
        bg:SetAllPoints()
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(18, 18)
        row.icon:SetPoint("LEFT", 2, 0)
        row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

        row.skip = St.Button(row, L["Skip"], 76, 18, function()
            if not row.e or InCombatLockdown() then return end
            if row.e.demo then
                DemoRemove(row.e.demo)
                FillDisenchant()
                return
            end
            deSkip[SkipKey(row.e)] = true
            FM.SyncDisenchant()
        end)
        row.skip:SetPoint("RIGHT", -2, 0)
        -- Disenchant: a secure button, left-click casts on this row's bag slot.
        row.de = St.Button(row, L["Disenchant"], 76, 18, nil, "SecureActionButtonTemplate")
        row.de:SetPoint("RIGHT", row.skip, "LEFT", -4, 0)
        row.de:RegisterForClicks("AnyUp", "AnyDown")
        row.de:SetAttribute("type1", "spell")
        row.de:SetAttribute("spell", spell)
        -- Demo: no spell on the button (see FillDisenchant), the item only leaves the list.
        row.de:HookScript("OnClick", function(_, _, down)
            local e = row.e
            if down or not (e and e.demo and deDemo) or InCombatLockdown() then return end
            ns.Print(format(L["Demo: %s would be disenchanted now."], e.link or e.it.name))
            DemoRemove(e.demo)
            FillDisenchant()
        end)

        row.name = St.Text(row, 11)
        row.name:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
        row.name:SetPoint("RIGHT", row.de, "LEFT", -6, 0)
        row.name:SetWordWrap(false)

        -- Hover the row: the item's tooltip.
        row:EnableMouse(true)
        row:SetScript("OnEnter", function(self)
            if not self.e then return end
            GameTooltip:SetOwner(self, "ANCHOR_LEFT")
            if self.e.demo then
                GameTooltip:SetHyperlink("item:" .. self.e.id)
            else
                GameTooltip:SetBagItem(self.e.bag, self.e.slot)
            end
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
        row:Hide()
        deRows[i] = row
    end
    deWin:HookScript("OnShow", FillDisenchant)
    -- Closed (not by a fight): the demo ends, the real list is back next time.
    deWin:HookScript("OnHide", function()
        if deDemo and not deReopen then
            deDemo = nil
            FM.SyncDisenchant()
        end
    end)
end

-- /gph demo: the list with sample items, for any character (see DEMO_ITEMS).
function FM.DisenchantDemo()
    if InCombatLockdown() then
        ns.Print(L["Disenchant"] .. ": " .. L["Not in a fight."])
        return
    end
    deDemo = {}
    for _, d in ipairs(DEMO_ITEMS) do
        deDemo[#deDemo + 1] = d
        if C_Item and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(d[1]) end
    end
    if not deWin then FM.BuildDisenchantWindow() end
    if deWin:IsShown() then FillDisenchant() else deWin:Show() end
    -- Item names and colours not cached yet: they come a moment later.
    C_Timer.After(1, FillDisenchant)
end

function FM:SetEnabled(on)
    ns.db.opts.farmOn = on and true or false
    for _, e in ipairs(FARM_EVENTS) do
        if not on then
            events:UnregisterEvent(e)
        elseif e:find("^UNIT_") and events.RegisterUnitEvent then
            events:RegisterUnitEvent(e, "player")   -- only your own casts
        else
            pcall(events.RegisterEvent, events, e)
        end
    end
    if not on then
        FM:Pause()                       -- a running session stops counting
        if frame then frame:Hide() end
        if deWin and not InCombatLockdown() then deWin:Hide() end
        deReopen = nil
    end
end
events:SetScript("OnEvent", function(_, event, text, a2, a3, a4)
    if not ns.db then return end
    if event == "UNIT_SPELLCAST_SENT" then
        -- unit, target (the item's name for Disenchant), castGUID, spellID
        local guid = ns.Plain(a3, "string")
        if ns.Plain(text, "string") == "player" and ns.Plain(a4, "number") == DISENCHANT and guid then
            deCasts[guid] = { link = deClicked, name = ns.Plain(a2, "string") }
            deSent = GetTime()
            deTaken = false
            FM.ResetDisenchantLoot()
        end
        deClicked = nil
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        -- unit, castGUID, spellID
        if ns.Plain(text, "string") == "player" and ns.Plain(a3, "number") == DISENCHANT then
            local guid = ns.Plain(a2, "string")
            local c = guid and deCasts[guid]
            wipe(deCasts)
            RemoveDisenchanted(c)
        end
    elseif event == "BAG_UPDATE_DELAYED" then
        CheckBags()
        FM.SyncDisenchant()
    elseif event == "PLAYER_REGEN_DISABLED" then
        -- A fight starts: the disenchant list closes (its secure buttons are locked
        -- in a fight) and opens again afterwards.
        if deWin and deWin:IsShown() then
            deReopen = true
            deWin:Hide()
        end
    elseif event == "SKILL_LINES_CHANGED" or event == "SPELLS_CHANGED" then
        FM.SyncDisenchant()   -- Enchanting learned or unlearned
    elseif event == "PLAYER_REGEN_ENABLED" then
        if deReopen and deWin then deWin:Show() end
        deReopen = nil
        FM.SyncDisenchant()
    elseif HANDOVER[event] then
        -- Merchant, mailbox, AH, trade: open, and 3 seconds after closing.
        if event:find("_SHOW$") then
            handOpen[HANDOVER[event]] = true
        else
            handOpen[HANDOVER[event]] = nil
            handUntil = GetTime() + 3
        end
    elseif event == "PLAYER_XP_UPDATE" then
        OnXP()
    elseif event == "CHAT_MSG_COMBAT_XP_GAIN" then
        local s = Session()
        if s and s.since and IsKill(text) then
            s.kills = (s.kills or 0) + 1
            Changed()
        end
    elseif event == "PLAYER_LOGIN" then
        ReadXP()
        -- Switched on: listen to XP. Switched off: nothing more happens.
        FM:SetEnabled(FM:Enabled())
        if not FM:Enabled() then return end
        -- A session that was running at logout goes on now (the time offline does not count).
        local s = Session()
        if s and s.wasRunning then
            s.since = time()
            s.wasRunning = nil
        end
        -- The bag check starts again from what this character has now: another
        -- character (the session is account-wide) does not carry the session's
        -- items, and right at login the bags may still read empty. Without this,
        -- both would take every item out of the session as "gone".
        if s and s.items then
            for _, it in pairs(s.items) do it.seen = nil end
        end
        -- Open at logout / reload: open again.
        if KeepOpen() and ns.Char().farmOpen then FM:Open() end
    elseif event == "PLAYER_LOGOUT" then
        local s = Session()
        if s and s.since then
            s.elapsed = Elapsed(s)
            s.since = nil
            s.wasRunning = true
        end
    end
end)
