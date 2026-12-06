-- Core.lua: saved data, the helpers the windows share, slash commands and the
-- addon compartment entry. Gold per hour (Farm.lua) and the instance tracker
-- (Instances.lua) used to be part of Nibbelz Loot; on the first start their data
-- and settings are taken over from it (see Migrate).
local ADDON, ns = ...
_G.NibbelzInstanceFarm = ns   -- Nibbelz Loot's minimap button asks ns.Farm / ns.Instances
local L = ns.L

local format, floor = string.format, math.floor
local time, date = time, date

-------------------------------------------------------------------------------
--  Helpers
-------------------------------------------------------------------------------
local isSecret = issecretvalue or function() return false end

-- A value we may read: not a secret (12.x restricted value) and of the wanted type.
local function Plain(v, kind)
    if v == nil or isSecret(v) then return nil end
    if kind and type(v) ~= kind then return nil end
    return v
end
ns.Plain = Plain

-- WoW Forever characters have a surname: "Name Surname".
local IS_FOREVER = (function()
    local v = select(4, GetBuildInfo())
    return type(v) == "number" and v >= 16000 and v < 20000
end)()
local SEP = (Constants and Constants.CharacterNameSeparatorConsts
    and Constants.CharacterNameSeparatorConsts.CHARACTERNAME_SURNAME_SEPARATOR) or " "

local myName
function ns.MyName()
    if myName then return myName end
    local first, second = (UnitNameUnmodified or UnitName)("player")
    first, second = Plain(first, "string"), Plain(second, "string")
    if not first or first == "" or first == UNKNOWNOBJECT then return UnitName("player") end
    myName = (IS_FOREVER and second and second ~= "") and (first .. SEP .. second) or first
    return myName
end

function ns.Print(msg)
    print("|cff0cd29fNibbelz|r Instance Farm " .. tostring(msg))
end

function ns.ClassName(name, class)
    local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    local r, g, b = 0.85, 0.85, 0.85
    if c then r, g, b = c.r, c.g, c.b end
    return format("|cff%02x%02x%02x", floor(r * 255 + 0.5), floor(g * 255 + 0.5), floor(b * 255 + 0.5)) .. (name or "?") .. "|r"
end

function ns.QualityColor(q)
    local c = q and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
    if c then return c.r, c.g, c.b end
    return 1, 1, 1
end

-- 12g 34s 5c with the game's coin icons.
local GOLD = "|TInterface\\MoneyFrame\\UI-GoldIcon:0:0:2:0|t"
local SILVER = "|TInterface\\MoneyFrame\\UI-SilverIcon:0:0:2:0|t"
local COPPER = "|TInterface\\MoneyFrame\\UI-CopperIcon:0:0:2:0|t"
function ns.Money(copper)
    copper = floor(copper or 0)
    if copper <= 0 then return "0" .. COPPER end
    local g, s, c = floor(copper / 10000), floor(copper / 100) % 100, copper % 100
    local parts = {}
    if g > 0 then parts[#parts + 1] = (BreakUpLargeNumbers and BreakUpLargeNumbers(g) or g) .. GOLD end
    if s > 0 then parts[#parts + 1] = s .. SILVER end
    if c > 0 and g < 100 then parts[#parts + 1] = c .. COPPER end
    return table.concat(parts, " ")
end

local WEEKDAYS_DE = { "So", "Mo", "Di", "Mi", "Do", "Fr", "Sa" }
local WEEKDAYS_EN = { "Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat" }

-- "2026-11-30" for a time, remembered per time stamp (date() is not cheap).
local dayKeys, dayKeyCount = {}, 0
local function DayKey(t)
    local k = dayKeys[t]
    if k then return k end
    if dayKeyCount > 4000 then wipe(dayKeys); dayKeyCount = 0 end
    k = date("%Y-%m-%d", t)
    dayKeys[t] = k
    dayKeyCount = dayKeyCount + 1
    return k
end

function ns.DayLabel(t)
    local key = DayKey(t)
    local now = time()
    if key == DayKey(now) then return L["Today"] end
    if key == DayKey(now - 86400) then return L["Yesterday"] end
    local wd = tonumber(date("%w", t)) + 1
    if ns.IS_DE then return WEEKDAYS_DE[wd] .. " " .. date("%d.%m.", t) end
    return WEEKDAYS_EN[wd] .. " " .. date("%m/%d", t)
end

function ns.Clock(t)
    return date("%H:%M", t)
end

-------------------------------------------------------------------------------
--  Change notification (the windows listen)
-------------------------------------------------------------------------------
local listeners = {}
function ns.Listen(fn) listeners[#listeners + 1] = fn end

-- Runs fn once, delay seconds after the first of a burst of calls.
local debounced = {}
function ns.Debounce(key, delay, fn)
    if debounced[key] then return end
    debounced[key] = true
    C_Timer.After(delay, function()
        debounced[key] = nil
        fn()
    end)
end

local notifyQueued = false
function ns.Notify()
    if notifyQueued then return end
    notifyQueued = true
    C_Timer.After(0, function()
        notifyQueued = false
        for i = 1, #listeners do listeners[i]() end
    end)
end

-------------------------------------------------------------------------------
--  Coins and prices
-------------------------------------------------------------------------------
-- "%d Gold" -> "(%d+) Gold", from the game's own (localized) strings.
local coinPatterns
local function CoinPatterns()
    if coinPatterns then return coinPatterns end
    coinPatterns = {}
    for i, g in ipairs({ _G.GOLD_AMOUNT or "%d Gold", _G.SILVER_AMOUNT or "%d Silver", _G.COPPER_AMOUNT or "%d Copper" }) do
        local p = g:gsub("[%(%)%.%+%-%*%?%[%]%^%$]", "%%%0"):gsub("%%d", "(%%d+)")
        coinPatterns[i] = { p, i == 1 and 10000 or (i == 2 and 100 or 1) }
    end
    return coinPatterns
end

function ns.ParseCoins(msg)
    local total, found = 0, false
    for _, cp in ipairs(CoinPatterns()) do
        local n = msg:match(cp[1])
        if n then
            total = total + tonumber(n) * cp[2]
            found = true
        end
    end
    return found and total or nil
end

-- 12g 34s 5c as plain text (chat messages cannot carry the coin icons).
function ns.MoneyPlain(copper)
    copper = floor(copper or 0)
    local g, s, c = floor(copper / 10000), floor(copper / 100) % 100, copper % 100
    if g > 0 then return format("%dg %ds", g, s) end
    if s > 0 then return format("%ds %dc", s, c) end
    return c .. "c"
end

-------------------------------------------------------------------------------
--  What you loot and spend, shared by gold per hour and the instance tracker.
--  ns.OnOwnLoot(want, fn(link, count)), ns.OnCoins(want, fn(copper)),
--  ns.OnSpend(want, fn(copper)): want() says whether the listener wants it now;
--  when nobody wants anything, the chat lines are not read at all.
--  Spend: money that goes away while a merchant is open (repairs, purchases).
-------------------------------------------------------------------------------
local lootFns, coinFns, spendFns = {}, {}, {}
function ns.OnOwnLoot(want, fn) lootFns[#lootFns + 1] = { want, fn } end
function ns.OnCoins(want, fn) coinFns[#coinFns + 1] = { want, fn } end
function ns.OnSpend(want, fn) spendFns[#spendFns + 1] = { want, fn } end

local function Wanted(fns)
    for i = 1, #fns do
        if fns[i][1]() then return true end
    end
    return false
end
local function Dispatch(fns, a, b)
    for i = 1, #fns do
        if fns[i][1]() then fns[i][2](a, b) end
    end
end

local lootPatterns = {}
local function AddLootPattern(global, hasCount)
    local text = _G[global]
    if type(text) ~= "string" then return end
    local p = text:gsub("[%(%)%.%+%-%*%?%[%]%^%$]", "%%%0"):gsub("%%%d*%%?%$?s", "(.+)"):gsub("%%%d*%%?%$?d", "(%%d+)")
    lootPatterns[#lootPatterns + 1] = { "^" .. p .. "$", hasCount }
end
AddLootPattern("LOOT_ITEM_SELF_MULTIPLE", true)
AddLootPattern("LOOT_ITEM_SELF", false)

-- Your own loot line ("You receive loot: [item]x2."): link and count, else nil.
local function OwnLoot(text)
    text = Plain(text, "string")
    if not text then return nil end
    for _, p in ipairs(lootPatterns) do
        local link, count = text:match(p[1])
        if link and link:find("|Hitem:", 1, true) then return link, p[2] and tonumber(count) or 1 end
    end
end

-- Coins: the money line, or (when it cannot be read in a fight) the next rise of your money.
local lastMoney, pendingUntil, merchantOpen = nil, 0, false
local lootEvents = CreateFrame("Frame")
for _, e in ipairs({ "CHAT_MSG_LOOT", "CHAT_MSG_MONEY", "PLAYER_MONEY", "MERCHANT_SHOW", "MERCHANT_CLOSED", "PLAYER_LOGIN" }) do
    lootEvents:RegisterEvent(e)
end
lootEvents:SetScript("OnEvent", function(_, event, text)
    if not ns.db then return end
    if event == "CHAT_MSG_LOOT" then
        if not Wanted(lootFns) then return end
        local link, count = OwnLoot(text)
        if link then Dispatch(lootFns, link, count) end
    elseif event == "CHAT_MSG_MONEY" then
        if not Wanted(coinFns) then return end
        local copper = Plain(text, "string") and ns.ParseCoins(text)
        if copper and copper > 0 then Dispatch(coinFns, copper) else pendingUntil = GetTime() + 2 end
    elseif event == "PLAYER_MONEY" then
        local now = GetMoney()
        local delta = lastMoney and (now - lastMoney) or 0
        lastMoney = now
        -- Not at a merchant: money from selling is no loot.
        if delta > 0 and GetTime() < pendingUntil and not merchantOpen then
            pendingUntil = 0
            Dispatch(coinFns, delta)
        elseif delta < 0 and merchantOpen then
            Dispatch(spendFns, -delta)
        end
    elseif event == "MERCHANT_SHOW" then
        merchantOpen = true
    elseif event == "MERCHANT_CLOSED" then
        merchantOpen = false
    elseif event == "PLAYER_LOGIN" then
        lastMoney = GetMoney()
    end
end)

-- Auction house prices. Each source: available() and price(itemID, link) -> copper or nil.
-- "auto" asks them in this order and takes the first price found.
local function Num(ok, v)
    if ok and type(v) == "number" and v > 0 then return floor(v) end
end
local function ItemLink(itemID, link)
    return link or select(2, GetItemInfo(itemID))
end
ns.AH_SOURCES = {
    {   -- TradeSkillMaster: AuctionDB market value, else min buyout
        key = "tsm", label = "TradeSkillMaster",
        available = function() return _G.TSM_API and type(TSM_API.GetCustomPriceValue) == "function" end,
        price = function(id)
            local item = "i:" .. id
            return Num(pcall(TSM_API.GetCustomPriceValue, "dbmarket", item))
                or Num(pcall(TSM_API.GetCustomPriceValue, "dbminbuyout", item))
        end,
    },
    {   -- Auctionator: last scanned price
        key = "auctionator", label = "Auctionator",
        available = function()
            local api = _G.Auctionator and Auctionator.API and Auctionator.API.v1
            return api and type(api.GetAuctionPriceByItemID) == "function"
        end,
        price = function(id, link)
            local api = Auctionator.API.v1
            local p = Num(pcall(api.GetAuctionPriceByItemID, "NibbelzInstanceFarm", id))
            if not p and type(api.GetAuctionPriceByItemLink) == "function" then
                link = ItemLink(id, link)
                if link then p = Num(pcall(api.GetAuctionPriceByItemLink, "NibbelzInstanceFarm", link)) end
            end
            return p
        end,
    },
    {   -- Auctioneer: market value
        key = "auctioneer", label = "Auctioneer",
        available = function()
            return _G.AucAdvanced and AucAdvanced.API and type(AucAdvanced.API.GetMarketValue) == "function"
        end,
        price = function(id, link)
            link = ItemLink(id, link)
            if not link then return nil end
            return Num(pcall(AucAdvanced.API.GetMarketValue, link))
        end,
    },
    {   -- NaowhForever: its own scans or the prices shipped in NaowhForever_AuctionData
        key = "naowh", label = "NaowhForever",
        available = function()
            return _G.NaowhForever and type(NaowhForever.AuctionPrice) == "function"
        end,
        price = function(id) return Num(pcall(NaowhForever.AuctionPrice, id)) end,
    },
}

-- The auction house keeps 5% of every sale: an AH price is worth 95% of it.
ns.AH_CUT = 0.05

function ns.AHLookup(itemID, link)
    if not itemID then return nil end
    local want = ns.db and ns.db.opts.ahSource or "auto"
    for _, src in ipairs(ns.AH_SOURCES) do
        if (want == "auto" or want == src.key) and src.available() then
            local p = src.price(itemID, link)
            if p then
                p = math.floor(p * (1 - ns.AH_CUT))
                if p > 0 then return p end
            end
        end
    end
    return nil
end

-------------------------------------------------------------------------------
--  Saved data
-------------------------------------------------------------------------------
local DEFAULTS = {
    scale = 1,
    theme = "nibbelz",    -- window style (Style.lua), applied at load
    corners = "round",    -- new styles: round / soft / square corners
    header = "line",      -- new styles: title bar with a line or filled
    farmValue = "best",   -- what "per hour" counts: best / vendor / ah / de
    minimapAngle = 225,   -- where the minimap button sits (degrees)
    minimapHide = false,
}

-- Settings that belonged to these two features in Nibbelz Loot: moved over.
local MOVE_OPTS = { "farmOn", "farmValue", "farmShowMoney", "farmShowVendor", "farmShowAH", "farmShowDE",
    "farmShowBest", "farmShowCount", "farmAutoStart", "farmDetails", "instOn", "instMsg", "instBar", "instAll" }
-- Shared with Nibbelz Loot: copied, it keeps its own.
local COPY_OPTS = { "theme", "scale", "titleSurname", "ahSource" }
local MOVE_POS = { "farm", "farmSize", "instances", "instancesSize", "instBar" }

-- Once: take gold per hour and the instance list over from Nibbelz Loot (it loads
-- first, see OptionalDeps in the .toc) and remove them there.
local function Migrate(db)
    if db.migrated then return end
    local old = _G.NibbelzLootDB
    if type(old) ~= "table" then return end   -- Nibbelz Loot not loaded: try again next time
    db.migrated = true
    local found = false
    -- Only into what is still empty here: nothing of this addon is overwritten.
    if type(old.farm) == "table" and db.farm == nil then
        db.farm, old.farm, found = old.farm, nil, true
    end
    if type(old.instances) == "table" and db.instances == nil then
        db.instances, old.instances, found = old.instances, nil, true
    end
    local oo, op = old.opts or {}, old.pos or {}
    for _, k in ipairs(MOVE_OPTS) do
        if oo[k] ~= nil then
            if db.opts[k] == nil then db.opts[k] = oo[k] end
            oo[k] = nil
        end
    end
    for _, k in ipairs(COPY_OPTS) do
        if oo[k] ~= nil and db.opts[k] == nil then db.opts[k] = oo[k] end
    end
    for _, k in ipairs(MOVE_POS) do
        if op[k] ~= nil then
            if db.pos[k] == nil then db.pos[k] = op[k] end
            op[k] = nil
        end
    end
    if found then db.migratedNote = true end
end

local function InitDB()
    local fresh = NibbelzInstanceFarmDB == nil
    NibbelzInstanceFarmDB = NibbelzInstanceFarmDB or {}
    local db = NibbelzInstanceFarmDB
    db.opts = db.opts or {}
    db.pos = db.pos or {}
    Migrate(db)
    -- First start after installing: let the player pick a style (StyleChoice.lua),
    -- unless the style came over from Nibbelz Loot (picked there already).
    if fresh and db.opts.theme == nil then db.opts.chooseStyle = true end
    -- Farm sessions or instances saved (or taken over): the "what's new" window may show.
    ns.hadData = db.farm ~= nil or db.instances ~= nil
    for k, v in pairs(DEFAULTS) do
        if db.opts[k] == nil then db.opts[k] = v end
    end
    db.opts.optFolded = db.opts.optFolded or {}
    ns.db = db
end

-------------------------------------------------------------------------------
--  Tooltip (addon compartment)
-------------------------------------------------------------------------------
function ns.FillTooltip(tip)
    tip:AddLine("|cff0cd29fNibbelz|r Instance Farm")
    if not ns.db then return end
    local lines = ns.Farm:Enabled() and ns.Farm:TooltipLines() or {}
    if #lines > 0 then
        tip:AddLine(" ")
        for _, l in ipairs(lines) do tip:AddDoubleLine(l[1], l[2], 1, 1, 1, 1, 1, 1) end
    end
    if ns.Instances:Enabled() then
        tip:AddLine(" ")
        tip:AddDoubleLine(L["Instances"], ns.Instances:LockoutText(), 1, 1, 1, 1, 1, 1)
        if #ns.Instances:Active() > 0 then ns.Instances:AddActiveLines(tip) end
    end
    tip:AddLine(" ")
    tip:AddDoubleLine(L["Left-click: options"], L["Right-click: gold per hour"], 0.8, 0.8, 0.8, 0.8, 0.8, 0.8)
    tip:AddDoubleLine(L["Shift + left-click: instances"], L["Shift + right-click: limit bar"], 0.8, 0.8, 0.8, 0.8, 0.8, 0.8)
end

function NibbelzInstanceFarm_OnAddonCompartmentClick(_, button)
    if not ns.db then return end
    if button == "RightButton" and IsShiftKeyDown() then
        ns.Instances:SetBarShown(not ns.Instances:BarShown())
    elseif button == "RightButton" then
        ns.Farm:Toggle()
    elseif IsShiftKeyDown() then
        ns.Instances:Toggle()
    else
        ns.Options:Toggle()
    end
end

function NibbelzInstanceFarm_OnAddonCompartmentEnter(_, frame)
    GameTooltip:SetOwner(frame or UIParent, "ANCHOR_LEFT")
    ns.FillTooltip(GameTooltip)
    GameTooltip:Show()
end

function NibbelzInstanceFarm_OnAddonCompartmentLeave()
    GameTooltip:Hide()
end

-------------------------------------------------------------------------------
--  Slash commands
-------------------------------------------------------------------------------
SLASH_NIBBELZINSTANCEFARM1 = "/nif"
SLASH_NIBBELZINSTANCEFARM2 = "/instancefarm"
SlashCmdList.NIBBELZINSTANCEFARM = function(msg)
    local cmd = (msg or ""):lower():match("^%s*(%S*)")
    if cmd == "minimap" then
        ns.Minimap:Toggle()        -- /nif minimap: the minimap button on / off
    elseif cmd == "news" or cmd == "whatsnew" then
        ns.WhatsNew:Show(true)     -- /nif news: the "what's new" window
    elseif cmd == "style" then
        ns.StyleChoice:Show()      -- /nif style: the style choice from the first start
    else
        ns.Options:Toggle()
    end
end

SLASH_NIBBELZINSTANCEFARMGPH1 = "/goldhour"
SLASH_NIBBELZINSTANCEFARMGPH2 = "/gph"
SlashCmdList.NIBBELZINSTANCEFARMGPH = function(msg)
    local cmd, arg = (msg or ""):lower():match("^%s*(%S*)%s*(.-)%s*$")
    if cmd == "goal" then
        ns.Farm:SetGoal(arg)        -- /gph goal 100: gold goal (0 = off)
    elseif cmd == "share" then
        ns.Farm:Share(arg)          -- /gph share [guild]: post the session
    else
        ns.Farm:Toggle()
    end
end

SLASH_NIBBELZINSTANCEFARMINST1 = "/instances"
SLASH_NIBBELZINSTANCEFARMINST2 = "/inst"
SlashCmdList.NIBBELZINSTANCEFARMINST = function(msg)
    local cmd = (msg or ""):lower():match("^%s*(%S*)")
    if cmd == "bar" then
        ns.Instances:SetBarShown(not ns.Instances:BarShown())   -- /inst bar: the small limit bar on / off
    elseif cmd == "reset" then
        ns.Instances:Reset()                                    -- /inst reset: reset the instances
    else
        ns.Instances:Toggle()
    end
end

-------------------------------------------------------------------------------
--  Events
-------------------------------------------------------------------------------
local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")
events:SetScript("OnEvent", function(self, event, name)
    if event == "ADDON_LOADED" then
        if name ~= ADDON then return end
        InitDB()
        ns.St.ApplyTheme(ns.db.opts.theme, ns.db.opts.corners, ns.db.opts.header)   -- before any window is built
        if ns.Options then ns.Options:Init() end
    elseif event == "PLAYER_LOGIN" then
        self:UnregisterEvent("PLAYER_LOGIN")
        if ns.db and ns.Minimap then ns.Minimap:Init() end
        if ns.db and ns.db.migratedNote then
            ns.db.migratedNote = nil
            C_Timer.After(4, function()
                ns.Print(L["Gold per hour and the instance list were taken over from Nibbelz Loot."])
            end)
        end
    end
end)
