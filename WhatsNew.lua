-- WhatsNew.lua: after an update, a small window at login with the latest changes,
-- short: what is new or changed and how to use it. Shown once per new version
-- (ns.db.seenVersion); /nif news opens it again any time. It can be switched off
-- in the window itself or in Options > General (opts.whatsNewOff).
-- A fresh install shows nothing; coming over from Nibbelz Loot (data taken over)
-- shows the notes of the first version once.
local ADDON_NAME, ns = ...
local St, L = ns.St, ns.L

local format, max, min = string.format, math.max, math.min

local WN = {}
ns.WhatsNew = WN

local SHOW_MAX = 4   -- versions shown at most (the newest first)

-- Newest first. Keep each line short: what changed, and where / how to use it.
local NOTES = {
    { "1.5.3",
        en = {
            "Fixed: the same instance was counted twice. Going back within an hour without a reset now goes on with the old entry (as a group member only after dying, logging in inside, or in a raid).",
        },
        de = {
            "Behoben: Dieselbe Instanz wurde doppelt gezählt. Gehst du innerhalb einer Stunde ohne Reset zurück, läuft der alte Eintrag weiter (als Gruppenmitglied nur nach einem Tod, nach dem Einloggen in der Instanz oder im Raid).",
        } },
    { "1.5.2",
        en = {
            "Fixed: button labels and the dropdown text of the gold per hour window could be empty after logging in.",
        },
        de = {
            "Behoben: Beschriftungen der Buttons und der Text im Auswahlfeld des Gold-pro-Stunde-Fensters konnten nach dem Einloggen leer sein.",
        } },
    { "1.5.1",
        en = {
            "Raids now count for the 5 per hour instance limit, like dungeons. Going back into the same raid counts once.",
        },
        de = {
            "Raids zählen jetzt wie Dungeons für das Limit von 5 Instanzen pro Stunde. Zurück in denselben Raid zählt nur einmal.",
        } },
    { "1.5.0",
        en = {
            "Going back into an instance that was not reset counts once, also with other dungeons or characters in between: the instance's number from the first enemy decides.",
            "Fixed: right after leaving, creatures outside could give an entry a wrong instance number. The number now shows in the instance list tooltip.",
            "Each character remembers on its own whether the gold per hour window and the limit bar are open.",
            "Tooltips tell the two resets apart: the red Reset of gold per hour throws the session away, the round icon resets the instances.",
        },
        de = {
            "Gehst du zurück in eine Instanz, die nicht zurückgesetzt wurde, zählt sie nur einmal, auch mit anderen Dungeons oder Charakteren dazwischen: Die Nummer der Instanz vom ersten Gegner entscheidet.",
            "Behoben: Direkt nach dem Verlassen konnten Gegner draußen einem Eintrag eine falsche Instanznummer geben. Die Nummer steht jetzt im Tooltip der Instanzliste.",
            "Jeder Charakter merkt sich selbst, ob das Gold-pro-Stunde-Fenster und die Limit-Leiste offen sind.",
            "Tooltips unterscheiden die beiden Resets: Das rote Zurücksetzen von Gold pro Stunde wirft die Session weg, das runde Symbol setzt die Instanzen zurück.",
        } },
    { "1.4.9",
        en = {
            "Reset button: a small reset icon on the limit bar and in the title bar of the gold per hour window resets all instances.",
            "What counts (vendor, AH, disenchant) is now a visible dropdown above the stats of the gold per hour window.",
            "Dropdowns and right-click menus always stay on the screen, also with the window at the edge.",
            "After a reset a line in your chat (and in the group as its leader) says what was reset.",
        },
        de = {
            "Reset-Knopf: Ein kleines Reset-Symbol an der Limit-Leiste und in der Titelleiste des Gold-pro-Stunde-Fensters setzt alle Instanzen zurück.",
            "Was zählt (Händler, AH, Entzaubern) ist jetzt ein sichtbares Dropdown über den Werten im Gold-pro-Stunde-Fenster.",
            "Dropdowns und Rechtsklick-Menüs bleiben immer im Bild, auch wenn das Fenster am Rand steht.",
            "Nach einem Reset sagt eine Zeile im Chat (und als Gruppenleiter in der Gruppe), was zurückgesetzt wurde.",
        } },
    { "1.4.8",
        en = {
            "Items you delete during a session come off the gold and the gold per hour, also right after looting them.",
        },
        de = {
            "Items, die du während einer Session löschst, werden vom Gold und vom Gold pro Stunde abgezogen, auch direkt nach dem Looten.",
        } },
    { "1.4.7",
        en = {
            "Disenchant list (enchanters): the icon in the title bar of the gold per hour window opens a list of the session's green and blue weapons and armour in your bags, each with Disenchant and Skip. /gph demo shows it with sample items.",
            "Disenchanting: only a weapon or armour missing from your bags counts as the disenchanted item, no longer a potion drunk at the same time.",
            "An instance reset found by the first enemy now gives the limit warning and, with gold per hour for instances, saves the session and offers a new one.",
        },
        de = {
            "Entzaubern-Liste (Verzauberer): Das Symbol in der Titelleiste des Gold-pro-Stunde-Fensters öffnet eine Liste der grünen und blauen Waffen und Rüstungen der Session in deinen Taschen, jeweils mit Entzaubern und Überspringen. /gph demo zeigt sie mit Beispiel-Items.",
            "Entzaubern: Nur eine Waffe oder Rüstung, die aus den Taschen fehlt, zählt als entzaubertes Item, nicht mehr ein gleichzeitig getrunkener Trank.",
            "Ein Instanz-Reset, den erst der erste Gegner zeigt, gibt jetzt die Limit-Warnung und speichert bei Gold pro Stunde für Instanzen die Session und bietet eine neue an.",
        } },
    { "1.4.6",
        en = {
            "Item names in the chat lines no longer start with \"||cnIQ3:\"; they show in their quality colour.",
        },
        de = {
            "Itemnamen in den Chatzeilen beginnen nicht mehr mit \"||cnIQ3:\", sie erscheinen in ihrer Qualitätsfarbe.",
        } },
    { "1.4.5",
        en = {
            "Fix: logging in on another character no longer takes the items of the running session out of it.",
            "Disenchanting: the materials count only when the item came from the session.",
            "The disenchant value has the 5% auction house cut taken off too.",
        },
        de = {
            "Fix: Einloggen mit einem anderen Charakter nimmt die Items der laufenden Session nicht mehr heraus.",
            "Entzaubern: Die Materialien zählen nur, wenn das Item aus der Session stammt.",
            "Beim Entzauberungswert wird jetzt auch die 5 % Auktionshausgebühr abgezogen.",
        } },
    { "1.4.4",
        en = {
            "Stands on its own: its own font (Barlow Condensed) instead of the one of EllesmereUI / ElvUI, no link to Nibbelz Loot or Nova Instance Tracker. AH price addons stay optional.",
        },
        de = {
            "Komplett eigenständig: eigene Schrift (Barlow Condensed) statt der von EllesmereUI / ElvUI, keine Verbindung mehr zu Nibbelz Loot oder Nova Instance Tracker. AH-Preisaddons bleiben optional.",
        } },
    { "1.4.3",
        en = {
            "Fix: Lua error \"Farm.lua:1321: attempt to call a nil value\" on every bag change (the item count is asked the new way).",
            "Disenchanting takes the item out of the session reliably, also with bag addons (Bagnon, Baganator).",
            "The older styles EllesmereUI, Naowh, Naowh Midnight and Dark are gone (Naowh becomes Midnight, the others Nibbelz style).",
            "Works without other addons: without EllesmereUI or ElvUI, buttons showed no text. Now the game font is used then.",
        },
        de = {
            "Fix: Lua-Fehler \"Farm.lua:1321: attempt to call a nil value\" bei jeder Taschenänderung (die Itemanzahl wird über die neue Schnittstelle abgefragt).",
            "Entzaubern nimmt das Item jetzt zuverlässig aus der Session, auch mit Taschen-Addons (Bagnon, Baganator).",
            "Die älteren Stile EllesmereUI, Naowh, Naowh Midnight und Dark sind entfernt (Naowh wird zu Midnight, die anderen zu Nibbelz-Stil).",
            "Läuft ohne andere Addons: Ohne EllesmereUI oder ElvUI hatten Buttons keine Schrift. Jetzt wird dann die Spielschrift genommen.",
        } },
    { "1.4.2",
        en = {
            "Gold per hour: AH values have the 5% auction house cut taken off, so they show what a sale really brings in.",
            "Items that leave your bags (a key used, a quest item taken, an item destroyed) are taken out of the session; selling, mailing, the AH and trades are not.",
            "Disenchanting: the dust, essences and shards replace the item and count with their AH value, also with \"Vendor value\".",
        },
        de = {
            "Gold pro Stunde: Bei AH-Werten wird die 5 % Auktionshausgebühr abgezogen, sie zeigen also, was ein Verkauf wirklich einbringt.",
            "Items, die aus den Taschen verschwinden (Schlüssel benutzt, Questitem weg, Item zerstört), werden aus der Session genommen; Verkaufen, Post, AH und Handel nicht.",
            "Entzaubern: Staub, Essenzen und Splitter ersetzen das Item und zählen mit ihrem AH-Wert, auch bei \"Händlerwert\".",
        } },
    { "1.4.1",
        en = {
            "Gold per hour: a disenchanted item is taken out of the session, its materials count instead (before both counted).",
            "The breakdown below Items always adds up now; the most valuable item uses the value that counts; missing prices are looked up again.",
            "The gold per hour window can be resized: drag the corner at the bottom right (double-click: default size).",
        },
        de = {
            "Gold pro Stunde: Ein entzaubertes Item wird aus der Session genommen, stattdessen zählen die Materialien (vorher zählte beides).",
            "Die Aufschlüsselung unter Items geht jetzt immer auf; das wertvollste Item nimmt den gezählten Wert; fehlende Preise werden erneut abgefragt.",
            "Das Gold-pro-Stunde-Fenster ist skalierbar: Ecke unten rechts ziehen (Doppelklick: Standardgröße).",
        } },
    { "1.4.0",
        en = {
            "Gold per hour adds up now: Coins + Items - Repairs = Total. Below Items you see where their value comes from: Vendor, AH and Disenchant, each with the number of items.",
            "Choose what counts: Best value (all three), Vendor + AH, Vendor + Disenchant, AH + Disenchant or one alone. Each item counts with the highest of the chosen ones. Click the line above the stats to switch.",
            "Hover the stats: the item value with each choice side by side, and how many items have no price.",
            "Items list: a second line \"V · AH · DE\" for each item, the value that counts in white.",
        },
        de = {
            "Gold pro Stunde rechnet jetzt nachvollziehbar: Münzen + Items - Reparaturen = Gesamt. Unter Items siehst du, woher ihr Wert kommt: Händler, AH und Entzaubern, jeweils mit Anzahl.",
            "Auswählen, was zählt: Bester Wert (alle drei), Händler + AH, Händler + Entzaubern, AH + Entzaubern oder eins allein. Jedes Item zählt mit dem höchsten der gewählten Werte. Umschalten per Klick auf die Zeile über den Werten.",
            "Maus über die Werte: der Itemwert für jede Auswahl nebeneinander und wie viele Items keinen Preis haben.",
            "Itemliste: eine zweite Zeile \"H · AH · E\" pro Item, der gezählte Wert in Weiß.",
        } },
    { "1.3.1",
        en = {
            "The gold per hour window stays open: combat, loading screens, the map or Esc no longer close it, only the X or /gph. Open before a /reload, it opens again. Option \"Keep the window open\" (on).",
        },
        de = {
            "Das Gold-pro-Stunde-Fenster bleibt offen: Kampf, Ladebildschirme, die Karte oder Esc schließen es nicht mehr, nur noch das X oder /gph. War es vor einem /reload offen, geht es wieder auf. Option \"Fenster bleibt offen\" (an).",
        } },
    { "1.3.0",
        en = {
            "Six new window styles: Turquoise, Midnight, Frost, Arcane, Graphite and Gold. Pick one under Options > General > Style (/nif).",
            "For these styles also: Corners (Round, Soft, Square) and Title bar (Line or Filled), right below Style. Needs a UI reload.",
            "The old \"Midnight\" is now called \"Naowh Midnight\". Titles and labels that are too long shrink instead of running under the buttons.",
        },
        de = {
            "Sechs neue Fensterstile: Türkis, Midnight, Frost, Arkan, Graphit und Gold. Auswahl unter Optionen > Allgemein > Stil (/nif).",
            "Für diese Stile außerdem: Ecken (Rund, Weich, Eckig) und Kopfleiste (Linie oder Farbig), direkt unter Stil. Braucht ein UI-Neuladen.",
            "Das alte \"Midnight\" heißt jetzt \"Naowh Midnight\". Zu lange Titel und Beschriftungen werden kleiner, statt unter die Buttons zu laufen.",
        } },
    { "1.2.0",
        en = {
            "Gold per hour per instance run: switch on \"Instances: ask to start, save on reset\" in the options (/nif). Entering an instance asks to start; a reset saves the session and ends it.",
            "Instance window: each of the five places shows its dungeon and when it frees up; the list shows \"free in 32:10\" on every entry that still counts (also in the tooltips of the bar and the minimap button).",
            "A reset by the group leader now reaches the whole group (also from a leader with Nova Instance Tracker): after dying or logging out you still know the next run is a new instance.",
            "Day limit off by default: WoW Forever has none. \"Too many instances\" shows what the tracker counts.",
        },
        de = {
            "Gold pro Stunde pro Instanzlauf: In den Optionen (/nif) \"Instanz: Start fragen, Reset speichert\" einschalten. Beim Betreten einer Instanz wird gefragt, ob gestartet werden soll; ein Reset speichert die Session und beendet sie.",
            "Instanzfenster: Jeder der fünf Plätze zeigt seinen Dungeon und wann er frei wird; die Liste zeigt \"frei in 32:10\" bei jedem Eintrag, der noch zählt (auch in den Tooltips der Leiste und des Minimap-Buttons).",
            "Ein Reset durch den Gruppenleiter erreicht jetzt die ganze Gruppe (auch von einem Leiter mit Nova Instance Tracker): Auch nach Tod oder Ausloggen weißt du, dass der nächste Lauf eine neue Instanz ist.",
            "Tageslimit standardmäßig aus: WoW Forever hat keins. \"Zu viele Instanzen\" zeigt, was der Tracker zählt.",
        } },
    { "1.1.0",
        en = {
            "Instances: the gold looted per instance works now (coins + item value, also while inside). /reload inside no longer starts a new entry.",
            "Dying and running back is no longer a new instance. A reset is still noticed: the first enemy inside tells.",
            "Instance window: the five places of the hour with their countdowns, a Reset button (also /inst reset) that tells the group.",
            "Warnings on screen when the limit is full and when an instance is free again. The day limit (30 in 24 hours) is counted too.",
            "Gold per hour: a gold goal (Options or /gph goal 100) with progress and time left. Repairs and purchases are taken off.",
            "Gold per hour: XP and kills, a Zones tab, grey items at vendor value, right-click an item to not count it, right-click to post a session to the chat.",
        },
        de = {
            "Instanzen: Das gelootete Gold pro Instanz funktioniert jetzt (Münzen + Itemwert, auch während du drin bist). /reload in der Instanz macht keinen neuen Eintrag mehr.",
            "Sterben und Zurücklaufen ist keine neue Instanz mehr. Ein Reset wird trotzdem erkannt: Der erste Gegner drin verrät es.",
            "Instanzfenster: die fünf Plätze der Stunde mit Countdown und ein Zurücksetzen-Button (auch /inst reset), der der Gruppe Bescheid gibt.",
            "Warnungen auf dem Bildschirm, wenn das Limit voll ist und wenn eine Instanz wieder frei ist. Das Tageslimit (30 in 24 Stunden) wird mitgezählt.",
            "Gold pro Stunde: ein Gold-Ziel (Optionen oder /gph goal 100) mit Fortschritt und Restzeit. Reparaturen und Einkäufe werden abgezogen.",
            "Gold pro Stunde: XP und Kills, ein Gebiete-Tab, graue Items zum Händlerwert, Rechtsklick auf ein Item zählt es nicht mit, Rechtsklick postet eine Session in den Chat.",
        } },
    { "1.0.1",
        en = {
            "Instance reset while you were logged out now counts: logging in inside counts as a new instance; when it turns out to be the same as before, it is merged back (\"Same instance as before\").",
            "The instance's number is now also read from spell casts, so it is known right after your first spell or buff inside.",
            "Gold per hour: the history tab shows your saved sessions again (it broke with a Lua error).",
        },
        de = {
            "Instanz-Reset, während du ausgeloggt warst, zählt jetzt: Einloggen in einer Instanz zählt als neue Instanz; stellt sie sich als dieselbe wie vorher heraus, werden beide wieder zusammengelegt (\"Gleiche Instanz wie vorher\").",
            "Die Nummer der Instanz wird jetzt auch aus Zaubern gelesen, sie ist also gleich nach deinem ersten Zauber oder Buff drin bekannt.",
            "Gold pro Stunde: Der Verlauf zeigt deine gespeicherten Sessions wieder an (er brach mit einem Lua-Fehler ab).",
        } },
    { "1.0.0",
        en = {
            "Gold per hour and the instance tracker are now their own addon. Your farm sessions, instance list and settings were taken over from Nibbelz Loot.",
            "Instance tracker (/inst): every dungeon you enter, the 5 per hour limit (account-wide) and when the next one is free. Small limit bar: /inst bar.",
            "Gold per hour: /gph. Options: /nif. Minimap button: left-click options, right-click gold per hour, Shift + click instances or the limit bar.",
        },
        de = {
            "Gold pro Stunde und der Instanz-Tracker sind jetzt ein eigenes Addon. Deine Farm-Sessions, die Instanzliste und die Einstellungen wurden aus Nibbelz Loot übernommen.",
            "Instanz-Tracker (/inst): jeder Dungeon, den du betrittst, das 5-pro-Stunde-Limit (accountweit) und wann der nächste frei ist. Kleine Limit-Leiste: /inst bar.",
            "Gold pro Stunde: /gph. Optionen: /nif. Minimap-Button: Linksklick Optionen, Rechtsklick Gold pro Stunde, Shift + Klick Instanzen oder Limit-Leiste.",
        } },
}

-------------------------------------------------------------------------------
--  Versions
-------------------------------------------------------------------------------
local function Parts(v)
    local a, b, c = tostring(v or ""):match("^(%d+)%.?(%d*)%.?(%d*)")
    return tonumber(a) or 0, tonumber(b) or 0, tonumber(c) or 0
end

-- true when version a is newer than b.
local function Newer(a, b)
    local a1, a2, a3 = Parts(a)
    local b1, b2, b3 = Parts(b)
    if a1 ~= b1 then return a1 > b1 end
    if a2 ~= b2 then return a2 > b2 end
    return a3 > b3
end

local function Current()
    local getMeta = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
    return getMeta and getMeta(ADDON_NAME, "Version") or NOTES[1][1]
end

-- The notes since version `since` (all when nil), newest first, at most SHOW_MAX.
local function Since(since)
    local list = {}
    for _, n in ipairs(NOTES) do
        if not since or Newer(n[1], since) then list[#list + 1] = n end
        if #list >= SHOW_MAX then break end
    end
    return list
end

-------------------------------------------------------------------------------
--  Window
-------------------------------------------------------------------------------
local frame, scroll, content, text

local function Build()
    frame = St.Window("NibbelzInstanceFarmWhatsNewFrame", 440, 360, L["What's new"], "whatsnew")
    frame:Place({ "CENTER", UIParent, "CENTER", 0, 80 })
    frame:SetFrameStrata("DIALOG")
    frame:Hide()
    tinsert(UISpecialFrames, "NibbelzInstanceFarmWhatsNewFrame")

    local logo = frame.bar:CreateTexture(nil, "OVERLAY")
    logo:SetSize(16, 16)
    logo:SetPoint("LEFT", 10, 0)
    logo:SetTexture("Interface\\Icons\\INV_Misc_Bag_10_Blue")
    logo:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    frame.title:ClearAllPoints()
    frame.title:SetPoint("LEFT", logo, "RIGHT", 6, 0)

    -- The notes scroll (mouse wheel) when they are longer than the window.
    scroll = CreateFrame("ScrollFrame", nil, frame)
    scroll:SetPoint("TOPLEFT", 14, -38)
    scroll:SetPoint("BOTTOMRIGHT", -14, 72)
    content = CreateFrame("Frame", nil, scroll)
    content:SetSize(412, 10)
    scroll:SetScrollChild(content)
    text = St.Text(content, 12)
    text:SetPoint("TOPLEFT")
    text:SetWidth(408)
    text:SetJustifyH("LEFT")
    text:SetJustifyV("TOP")
    text:SetWordWrap(true)
    text:SetSpacing(3)
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(self, delta)
        local range = self:GetVerticalScrollRange()
        self:SetVerticalScroll(max(0, min(range, self:GetVerticalScroll() - delta * 30)))
    end)

    local ok = St.Button(frame, L["Got it"], 110, 24, function() frame:Hide() end)
    ok:SetPoint("BOTTOMRIGHT", -12, 12)
    local opts = St.Button(frame, L["Options"], 110, 24, function()
        frame:Hide()
        ns.Options:Open()
    end)
    opts:SetPoint("RIGHT", ok, "LEFT", -8, 0)
    -- Switch the popup off for good (it can still be opened with /nif news).
    frame.off = St.Checkbox(frame, L["Don't show the changelog any more"], function(on)
        ns.db.opts.whatsNewOff = on or nil
        if ns.Options and ns.Options.Sync then ns.Options:Sync() end
    end)
    frame.off:SetPoint("BOTTOMLEFT", 12, 42)
    frame.off:SetWidth(300)
    local hint = St.Text(frame, 10)
    hint:SetPoint("BOTTOMLEFT", 14, 19)
    hint:SetText(L["Again any time: /nif news"])
    hint:SetTextColor(1, 1, 1, 0.4)
end

-- all: show the latest notes even without an update (/nif news).
function WN:Show(all)
    if not ns.db then return end
    local notes = Since((not all) and ns.db.seenVersion or nil)
    if #notes == 0 then notes = Since(nil) end
    if not frame then Build() end
    local r, g, b = St.Accent()
    local accent = format("|cff%02x%02x%02x", r * 255, g * 255, b * 255)
    local lines = {}
    for i, n in ipairs(notes) do
        if i > 1 then lines[#lines + 1] = " " end
        lines[#lines + 1] = accent .. "v" .. n[1] .. "|r"
        for _, line in ipairs(ns.IS_DE and n.de or n.en) do
            lines[#lines + 1] = "|cffd0d0d0-|r " .. line
        end
    end
    text:SetText(table.concat(lines, "\n"))
    content:SetHeight(text:GetStringHeight() + 6)
    scroll:SetVerticalScroll(0)
    frame.off:SetChecked(ns.db.opts.whatsNewOff == true)
    frame.title:SetText(St.BrandTitle(format(L["What's new in v%s"], Current())))
    frame:Show()
    frame:Raise()
end

-------------------------------------------------------------------------------
--  At login: once per new version
-------------------------------------------------------------------------------
local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:SetScript("OnEvent", function()
    if not ns.db then return end
    local db, cur = ns.db, Current()
    local seen = db.seenVersion
    -- Switched off: just note the version, show nothing.
    if db.opts.whatsNewOff then
        db.seenVersion = cur
        return
    end
    if not seen then
        -- No version noted yet: show the notes when there is data already (taken
        -- over from Nibbelz Loot), nothing on a fresh install. Not together with
        -- the style choice: that one comes first.
        db.seenVersion = cur
        if ns.hadData and not db.opts.chooseStyle then   -- ns.hadData: set in Core.lua at load
            C_Timer.After(4, function() WN:Show(true) end)
        end
        return
    end
    if Newer(cur, seen) then
        C_Timer.After(4, function()
            WN:Show()
            db.seenVersion = cur
        end)
    end
end)
