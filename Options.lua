-- Options.lua: the options window (/nif). Gold per hour and the instance tracker
-- on / off and what they show, the window style and size. Also listed under the
-- game's Options > AddOns. Categories fold (opts.optFolded); the content scrolls.
local ADDON_NAME, ns = ...
local St, L = ns.St, ns.L

local max, min = math.max, math.min

local Options = {}
ns.Options = Options

local W = 560           -- wide enough for two columns of switches
local PAD = 16
local COL_W = (W - PAD * 2 - 8) / 2
local BAR = 30          -- title bar
local BOTTOM = 18       -- room for the resize grip
local DEFAULT_H = 600

local frame
local controls = { flags = {} }

local function Apply()
    local o = ns.db.opts
    controls.scale:SetValue(math.floor((o.scale or 1) * 100 + 0.5))
    controls.style:Update()
    controls.corners:Update()
    controls.header:Update()
    controls.ahSource:Update()
    controls.farmValue:Update()
    controls.farmAuto:SetChecked(o.farmAutoStart == true)
    controls.farmInstance:SetChecked(o.farmInstance == true)
    controls.farmGoal:SetValue(math.min(o.farmGoal or 0, 1000))
    controls.instBar:SetChecked(o.instBar == true)
    controls.instDaily:SetChecked(o.instDaily == true)
    controls.titleSurname:SetChecked(o.titleSurname == true)
    controls.minimap:SetChecked(not o.minimapHide)
    controls.whatsNew:SetChecked(not o.whatsNewOff)
    for _, f in ipairs(controls.flags) do f.box:SetChecked(o[f.key] ~= false) end
end

local function Build()
    frame = St.Window("NibbelzInstanceFarmOptionsFrame", W, DEFAULT_H, L["Options"], "options")
    frame:Place({ "CENTER", UIParent, "CENTER", 0, 60 })
    frame:SetFrameStrata("DIALOG")
    frame:Hide()
    tinsert(UISpecialFrames, "NibbelzInstanceFarmOptionsFrame")

    local logo = frame.bar:CreateTexture(nil, "OVERLAY")
    logo:SetSize(16, 16)
    logo:SetPoint("LEFT", 10, 0)
    logo:SetTexture("Interface\\Icons\\INV_Misc_Bag_10_Blue")
    logo:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    frame.title:ClearAllPoints()
    frame.title:SetPoint("LEFT", logo, "RIGHT", 6, 0)
    frame.title:SetText(St.BrandTitle(L["Options"]))
    local getMeta = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
    local version = getMeta and getMeta(ADDON_NAME, "Version")
    if version then
        local v = St.Text(frame.bar, 10, "RIGHT")
        v:SetPoint("RIGHT", -34, 0)
        v:SetText("v" .. version)
        v:SetTextColor(St.OnBar(0.45))
        if St.filled then v:SetShadowOffset(0, 0) end
    end

    -- Everything below the title bar scrolls; a thin bar on the right shows where.
    local scroll = CreateFrame("ScrollFrame", nil, frame)
    scroll:SetPoint("TOPLEFT", 0, -BAR)
    scroll:SetPoint("BOTTOMRIGHT", 0, BOTTOM)
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(W, 10)
    scroll:SetScrollChild(content)
    local track = St.Fill(frame, { 1, 1, 1, 0.04 }, "ARTWORK")
    track:SetPoint("TOPRIGHT", -4, -BAR - 4)
    track:SetPoint("BOTTOMRIGHT", -4, BOTTOM + 4)
    track:SetWidth(3)
    local thumb = frame:CreateTexture(nil, "OVERLAY")
    thumb:SetWidth(3)
    local function UpdateThumb()
        local range = scroll:GetVerticalScrollRange()
        if range <= 0.5 then
            track:Hide(); thumb:Hide()
            return
        end
        local h, view = track:GetHeight(), scroll:GetHeight()
        local th = max(20, h * view / (view + range))
        local r, g, b = St.Accent()
        thumb:SetColorTexture(r, g, b, 0.7)
        thumb:SetHeight(th)
        thumb:ClearAllPoints()
        thumb:SetPoint("TOPRIGHT", track, "TOPRIGHT", 0, -(h - th) * scroll:GetVerticalScroll() / range)
        track:Show(); thumb:Show()
    end
    local function ScrollTo(v)
        scroll:SetVerticalScroll(max(0, min(scroll:GetVerticalScrollRange(), v)))
        UpdateThumb()
    end
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(self, delta) ScrollTo(self:GetVerticalScroll() - delta * 40) end)
    scroll:SetScript("OnScrollRangeChanged", function(self) ScrollTo(self:GetVerticalScroll()) end)

    local sections, rows = {}, {}
    local body, y
    local Layout

    local function Section(key, text)
        local header = CreateFrame("Button", nil, content)
        header:SetHeight(20)
        local arrow = St.Text(header, 11)
        arrow:SetPoint("LEFT", PAD - 2, 0)
        arrow:SetWidth(12)
        local fs = St.Section(header, text)
        fs:SetPoint("LEFT", arrow, "RIGHT", 2, 0)
        local line = St.Fill(header, { 1, 1, 1, 0.06 }, "BORDER")
        line:SetPoint("LEFT", fs, "RIGHT", 8, 0)
        line:SetPoint("RIGHT", header, "RIGHT", -PAD, 0)
        line:SetHeight(1)
        header:SetScript("OnClick", function()
            local folded = ns.db.opts.optFolded
            folded[key] = not folded[key] or nil
            Layout()
        end)
        header:SetScript("OnEnter", function() fs:SetTextColor(St.Accent()) end)
        header:SetScript("OnLeave", function() fs:SetTextColor(St.SectionColor()) end)
        body = CreateFrame("Frame", nil, content)
        y = 2
        sections[#sections + 1] = { key = key, header = header, arrow = arrow, body = body }
    end
    -- Check boxes go two per row: the first waits for its partner (Check), any
    -- other widget first places a waiting one alone (Flush).
    local waiting
    local Row
    local function Flush()
        if waiting then
            local w = waiting
            waiting = nil
            Row({ w }, 2)
        end
    end
    local function Check(cb)
        if waiting then
            local w = waiting
            waiting = nil
            Row({ w, cb })
        else
            waiting = cb
        end
    end
    local function EndSection()
        Flush()
        sections[#sections].h = y + 6
    end
    local function Full(widget, h)
        Flush()
        widget:SetPoint("TOPLEFT", PAD, -y)
        widget:SetPoint("TOPRIGHT", -PAD, -y)
        y = y + h
    end
    Row = function(widgets, slots)
        if waiting then Flush() end
        for i, w in ipairs(widgets) do
            if i == 1 then
                w:SetPoint("TOPLEFT", PAD, -y)
            else
                w:SetPoint("LEFT", widgets[i - 1], "RIGHT", 8, 0)
            end
        end
        rows[#rows + 1] = { widgets = widgets, slots = slots or #widgets }
        y = y + 28
    end
    local function Note(text, h)
        Flush()
        local fs = St.Text(body, 10)
        fs:SetPoint("TOPLEFT", PAD, -y)
        fs:SetPoint("RIGHT", body, "RIGHT", -PAD, 0)
        fs:SetWordWrap(true)
        fs:SetText(text)
        fs:SetTextColor(1, 1, 1, 0.5)
        y = y + h
    end
    local function Btn(label, onClick) return St.Button(body, label, COL_W, 22, onClick) end
    -- On / off switches stored as opts[key] (on unless false).
    local function Flag(label, key, onChange)
        local cb = St.Checkbox(body, label, function(on)
            ns.db.opts[key] = on
            if onChange then onChange(on) end
        end)
        Check(cb)
        controls.flags[#controls.flags + 1] = { box = cb, key = key }
        return cb
    end

    -- General: style, AH prices, window size, surname in titles.
    Section("general", L["GENERAL"])
    local function StyleLabel(key)
        local t = St.THEME_BY_KEY[key] or St.THEME_BY_KEY.nibbelz
        return L[t.label]
    end
    local function Reload()
        St.ReloadPrompt(L["The new window style is used after a UI reload. Reload now?"])
    end
    -- The six new colour sets first, then the Nibbelz style and Classic, then the older ones.
    controls.style = St.Dropdown(body, COL_W, 22, function()
        return L["Style: "] .. StyleLabel(ns.db.opts.theme)
    end, function()
        local items = {}
        for _, t in ipairs(St.THEMES) do
            local key = t.key
            local text = L[t.label]
            if t.old then text = "|cff9a9a9a" .. text .. "|r" end
            items[#items + 1] = { text, function()
                if ns.db.opts.theme == key then return end
                ns.db.opts.theme = key
                controls.style:Update()
                controls.corners:Update()
                controls.header:Update()
                Reload()
            end, nil, key == ns.db.opts.theme }
        end
        return items
    end)
    -- Corners and title bar of the six new styles (greyed for the others).
    local function IsNew()
        local t = St.THEME_BY_KEY[ns.db.opts.theme]
        return t and t.new
    end
    local function Choice(list, key)
        for _, c in ipairs(list) do
            if c.key == key then return c end
        end
        return list[1]
    end
    local function OptionMenu(prefix, list, optKey)
        local dd
        dd = St.Dropdown(body, COL_W, 22, function()
            local text = L[prefix] .. L[Choice(list, ns.db.opts[optKey]).label]
            if not IsNew() then text = "|cff777777" .. text .. "|r" end
            return text
        end, function()
            local items = {}
            for _, c in ipairs(list) do
                local key = c.key
                items[#items + 1] = { L[c.label], function()
                    if Choice(list, ns.db.opts[optKey]).key == key then return end
                    ns.db.opts[optKey] = key
                    dd:Update()
                    if IsNew() then Reload() end
                end, nil, key == Choice(list, ns.db.opts[optKey]).key }
            end
            if not IsNew() then
                items[#items + 1] = { "|cff777777" .. L["Only for the six new styles"] .. "|r", function() end }
            end
            return items
        end)
        return dd
    end
    controls.corners = OptionMenu("Corners: ", St.CORNERS, "corners")
    controls.header = OptionMenu("Title bar: ", St.HEADERS, "header")
    local function SourceLabel(key)
        for _, src in ipairs(ns.AH_SOURCES) do
            if src.key == key then return src.label end
        end
        return L["Automatic"]
    end
    controls.ahSource = St.Dropdown(body, COL_W, 22, function()
        return L["AH prices: "] .. SourceLabel(ns.db.opts.ahSource or "auto")
    end, function()
        local cur = ns.db.opts.ahSource or "auto"
        local function Pick(key)
            return function()
                ns.db.opts.ahSource = key
                controls.ahSource:Update()
            end
        end
        local items = { { L["Automatic"], Pick("auto"), nil, cur == "auto" } }
        for _, src in ipairs(ns.AH_SOURCES) do
            local text = src.label
            if not src.available() then text = "|cff777777" .. text .. " (" .. L["not installed"] .. ")|r" end
            items[#items + 1] = { text, Pick(src.key), nil, cur == src.key }
        end
        return items
    end)
    Row({ controls.style, controls.ahSource })
    Row({ controls.corners, controls.header })
    controls.scale = St.Slider(body, L["Window size"], 60, 150, 5,
        function(v) return v .. "%" end,
        function(v)
            ns.db.opts.scale = v / 100
            ns.Farm:ApplyScale()
            ns.Instances:ApplyScale()
        end)
    Full(controls.scale, 44)
    controls.titleSurname = St.Checkbox(body, L["Show the surname in window titles"], function(on)
        ns.db.opts.titleSurname = on or nil
        St.RefreshTitles()
    end)
    Check(controls.titleSurname)
    controls.minimap = St.Checkbox(body, L["Show minimap button"], function(on)
        ns.Minimap:SetShown(on)
    end)
    Check(controls.minimap)
    controls.whatsNew = St.Checkbox(body, L["Show what's new after an update"], function(on)
        ns.db.opts.whatsNewOff = (not on) or nil
    end)
    Check(controls.whatsNew)
    Row({ Btn(L["What's new"], function() ns.WhatsNew:Show(true) end),
          Btn(L["Choose your style"], function() ns.StyleChoice:Show() end) })
    EndSection()

    -- Gold per hour: what the window shows, what "per hour" counts, auto start.
    local function RefreshFarm() ns.Farm:Refresh(true) end
    Section("farm", L["GOLD PER HOUR"])
    local BASIS = { { "best", "Best value" }, { "vendor", "Vendor value" }, { "ah", "AH value" }, { "de", "Disenchant value" } }
    controls.farmValue = St.Dropdown(body, COL_W * 2 + 8, 22, function()
        local cur = ns.db.opts.farmValue or "best"
        for _, b in ipairs(BASIS) do
            if b[1] == cur then return L["Per hour counts: "] .. L[b[2]] end
        end
        return L["Per hour counts: "] .. L["Best value"]
    end, function()
        local items = {}
        for _, b in ipairs(BASIS) do
            local key = b[1]
            items[#items + 1] = { L[b[2]], function()
                ns.db.opts.farmValue = key
                controls.farmValue:Update()
                RefreshFarm()
            end, nil, (ns.db.opts.farmValue or "best") == key }
        end
        return items
    end)
    Full(controls.farmValue, 28)
    Flag(L["Gold per hour on"], "farmOn", function(on) ns.Farm:SetEnabled(on) end)
    controls.farmAuto = St.Checkbox(body, L["Start by itself when you loot"], function(on)
        ns.db.opts.farmAutoStart = on
    end)
    Check(controls.farmAuto)
    -- Off by default: ask on entering an instance, save and end on a reset.
    controls.farmInstance = St.Checkbox(body, L["Instances: ask to start, save on reset"], function(on)
        ns.db.opts.farmInstance = on or nil
    end)
    Check(controls.farmInstance)
    -- On by default: Esc, combat, loading screens and the map no longer close the window.
    Flag(L["Keep the window open"], "farmKeepOpen", function() ns.Farm:ApplyKeepOpen() end)
    Flag(L["Show money looted"], "farmShowMoney", RefreshFarm)
    Flag(L["Show vendor value"], "farmShowVendor", RefreshFarm)
    Flag(L["Show AH value"], "farmShowAH", RefreshFarm)
    Flag(L["Show disenchant value"], "farmShowDE", RefreshFarm)
    Flag(L["Show the most valuable item"], "farmShowBest", RefreshFarm)
    Flag(L["Show the number of items looted"], "farmShowCount", RefreshFarm)
    Flag(L["Show XP and kills"], "farmShowXP", RefreshFarm)
    local function Recount() ns.Farm:SettingsChanged() end
    Flag(L["Subtract repairs and purchases"], "farmCosts", Recount)
    Flag(L["Grey items: vendor value only"], "farmGreyVendor", Recount)
    controls.farmGoal = St.Slider(body, L["Gold goal per session"], 0, 1000, 10,
        function(v) return v > 0 and (v .. "g") or L["off"] end,
        function(v)
            ns.db.opts.farmGoal = v > 0 and v or nil
            local s = ns.db.farm and ns.db.farm.session
            if s then s.goalDone = nil end
            RefreshFarm()
        end)
    Full(controls.farmGoal, 44)
    Note(L["Higher goals: /gph goal 2500"], 20)
    local clearFarm = Btn(L["Delete farm history"], function()
        St.Confirm(L["Delete all farm sessions? This cannot be undone."], function() ns.Farm:ClearHistory() end)
    end)
    clearFarm.danger = true
    if clearFarm.Paint then clearFarm:Paint() end
    Row({ Btn(L["Gold per hour"], function() ns.Farm:Toggle() end),
          Btn(L["Count all items again"], function()
              ns.db.opts.farmIgnore = nil
              Recount()
          end),
          clearFarm })
    EndSection()

    -- Instances: the tracker on / off, a chat line on entering, the small limit bar.
    Section("instances", L["INSTANCES"])
    Flag(L["Instance tracker on"], "instOn", function(on) ns.Instances:SetEnabled(on) end)
    Flag(L["Chat line when you enter"], "instMsg")
    Flag(L["Warning: limit full / free again"], "instAlerts")
    -- Off unless switched on: WoW Forever has no day limit.
    controls.instDaily = St.Checkbox(body, L["Day limit (30 in 24 hours)"], function(on)
        ns.db.opts.instDaily = on or nil
        ns.Instances:Refresh(true)
        ns.Instances.WatchFree()
        ns.Notify()
    end)
    Check(controls.instDaily)
    Flag(L["Tell the group about a reset"], "instResetMsg")
    controls.instBar = St.Checkbox(body, L["Show the instance limit bar"], function(on)
        ns.Instances:SetBarShown(on)
    end)
    Check(controls.instBar)
    Note(L["5 dungeons per hour, account-wide: every character of the account counts. Raids do not count. WoW Forever has no day limit."], 30)
    Row({ Btn(L["Instances"], function() ns.Instances:Toggle() end), Btn(L["Reset instances"], function() ns.Instances:Reset() end) })
    EndSection()

    local hint = St.Text(content, 10)
    hint:SetWordWrap(true)
    hint:SetText("/nif   ·   /nif news   ·   /nif style   ·   /nif minimap   ·   /gph   ·   /gph goal 100   ·   /gph share   ·   /inst   ·   /inst bar   ·   /inst reset")
    hint:SetTextColor(1, 1, 1, 0.35)

    Layout = function()
        local width = frame:GetWidth()
        content:SetWidth(width)
        local folded = ns.db.opts.optFolded
        local cy = 10
        for _, s in ipairs(sections) do
            s.header:ClearAllPoints()
            s.header:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -cy)
            s.header:SetPoint("RIGHT", content, "RIGHT", 0, 0)
            cy = cy + 20
            local open = not folded[s.key]
            s.arrow:SetText(open and "-" or "+")
            s.arrow:SetTextColor(1, 1, 1, 0.5)
            s.body:ClearAllPoints()
            if open then
                s.body:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -cy)
                s.body:SetPoint("RIGHT", content, "RIGHT", 0, 0)
                s.body:SetHeight(s.h)
                s.body:Show()
                cy = cy + s.h
            else
                s.body:Hide()
                cy = cy + 6
            end
        end
        hint:ClearAllPoints()
        hint:SetPoint("TOPLEFT", content, "TOPLEFT", PAD, -(cy + 4))
        hint:SetPoint("RIGHT", content, "RIGHT", -PAD, 0)
        content:SetHeight(cy + 46)
        local inner = width - PAD * 2
        for _, r in ipairs(rows) do
            local w = (inner - 8 * (r.slots - 1)) / r.slots
            for _, b in ipairs(r.widgets) do b:SetWidth(w) end
        end
        ScrollTo(scroll:GetVerticalScroll())
    end

    frame.defaultH = DEFAULT_H
    frame:SetHeight(DEFAULT_H)
    -- OnShow first: St.Resizable and the layout hook into it afterwards.
    frame:SetScript("OnShow", Apply)
    St.Resizable(frame, W, 220, 760, 1200, Layout)
    frame:HookScript("OnSizeChanged", Layout)
    frame:HookScript("OnShow", function() C_Timer.After(0, Layout) end)
    Layout()
end

-- An entry under Options > AddOns that opens the window.
local function RegisterBlizzard()
    if not (Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory) then return end
    local panel = CreateFrame("Frame")
    panel.name = "Nibbelz Instance Farm"
    local title = St.Text(panel, 16)
    title:SetPoint("TOPLEFT", 16, -16)
    title:SetText("|cff0cd29fNibbelz|r Instance Farm")
    local note = St.Text(panel, 11)
    note:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -8)
    note:SetText(L["Settings are in their own window."])
    note:SetTextColor(1, 1, 1, 0.7)
    local open = St.Button(panel, L["Open options"], 180, 24, function()
        if SettingsPanel and SettingsPanel:IsShown() then pcall(HideUIPanel, SettingsPanel) end
        Options:Open()
    end)
    open:SetPoint("TOPLEFT", note, "BOTTOMLEFT", 0, -14)
    local category = Settings.RegisterCanvasLayoutCategory(panel, "Nibbelz Instance Farm")
    Settings.RegisterAddOnCategory(category)
end

function Options:Init()
    Build()
    pcall(RegisterBlizzard)
end

function Options:Open()
    if not frame then return end
    frame:Show()
    frame:Raise()
end

function Options:Toggle()
    if not frame then return end
    if frame:IsShown() then frame:Hide() else self:Open() end
end

-- Keep the window in step when a command changes a setting (/inst bar).
function Options:Sync()
    if frame and frame:IsShown() then Apply() end
end
