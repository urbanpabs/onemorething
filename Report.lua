-- Report a bug: one report you can copy, with every player's name left out, and a GitHub link
-- that opens a new issue with the report already filled in. From the settings ("Report a bug")
-- or /omt bug. Nothing is sent anywhere: you copy it, you decide where it goes.
local ADDON, ns = ...

local ISSUES = "https://github.com/urbanpabs/onemorething/issues/new"
-- GitHub asks for an account before it shows the form (a player hit that, Dec 12), so the
-- copy-and-paste way is offered right alongside
local BUG_HOW = "The link is already selected: press |cffffd100Ctrl+C|r, paste it into your browser and press Submit."
    .. " It needs a free GitHub account. No account? Press |cffffd100Copy the report instead|r and paste it"
    .. " in a comment on our CurseForge page. No names are in it. Thank you!"

local function Clean(v) if ns.Clean then return ns.Clean(v) end return v end

local function OnOff(v) return v and "on" or "off" end

-- The report. Your character's name, realm, guild and your other characters' names are never in it.
function ns.BugReport()
    local db = ns.db or {}
    local lines = {}
    local function Add(s) lines[#lines + 1] = s end

    Add("**What happened?** (optional, a few words is plenty)")
    Add("")
    Add("")
    Add("---")
    Add("One More Thing " .. tostring(ns.VERSION))
    local version, build
    if GetBuildInfo then version, build = GetBuildInfo() end
    Add(string.format("Game: %s (%s), %s", tostring(version), tostring(build), tostring(GetLocale and GetLocale())))
    local pad = ns.Gamepad and ns.Gamepad.InUse()
    Add(string.format("Gamepad UI: %s · TomTom: %s", OnOff(pad), (TomTom and TomTom.AddWaypoint) and "yes" or "no"))

    local mapID, px, py, zone = ns.Here()
    local level = UnitLevel and Clean(UnitLevel("player"))
    local faction = UnitFactionGroup and Clean(UnitFactionGroup("player"))
    local class
    if UnitClass then class = select(2, UnitClass("player")) end
    Add(string.format("Where: map %s (%s) %.1f, %.1f · level %s %s %s", tostring(mapID), tostring(zone),
        (px or 0) * 100, (py or 0) * 100, tostring(level), tostring(faction), tostring(Clean(class))))

    if ns.NearMeasure and mapID then Add("Nearby means: " .. ns.NearMeasure(mapID)) end

    local names = {}
    for name, p in pairs(ns.Professions()) do
        local read = (ns.me and ns.me.knownProf[name]) and "" or " (window not read)"
        names[#names + 1] = string.format("%s %d/%d%s", name, p.rank or 0, p.max or 0, read)
    end
    table.sort(names)
    Add("Professions: " .. (#names > 0 and table.concat(names, ", ") or "none"))

    -- Other characters: how many and their professions, never their names
    local others, otherProfs = 0, {}
    for key, char in pairs(db.chars or {}) do
        if key ~= ns.charKey and type(char) == "table" then
            others = others + 1
            for prof, p in pairs(char.profs or {}) do otherProfs[#otherProfs + 1] = prof .. " " .. (p.rank or 0) end
        end
    end
    table.sort(otherProfs)
    Add(string.format("Other characters: %d%s", others,
        #otherProfs > 0 and (" (" .. table.concat(otherProfs, ", ") .. ")") or ""))

    Add(string.format("Settings: pop up %s, coming soon %s (+%s), far below %s, vendors %s, trainers %s, drops %s, alts %s, skill caps %s, hide in fight %s, shrink after %ss",
        OnOff(db.autoShow), OnOff(db.showSoon), tostring(db.soonWindow),
        (db.lowWindow or -1) < 0 and "all" or tostring(db.lowWindow),
        OnOff(db.includeVendors), OnOff(db.includeTrainers), OnOff(db.includeDrops), OnOff(db.altRecipes),
        OnOff(db.trainRanks), OnOff(db.hideInCombat), tostring(db.collapseAfter)))
    local off, watch = {}, {}
    for prof, v in pairs(db.profOff or {}) do if v then off[#off + 1] = prof end end
    for prof, v in pairs(db.watchProfs or {}) do if v then watch[#watch + 1] = prof end end
    table.sort(off); table.sort(watch)
    if #off > 0 then Add("Professions turned off: " .. table.concat(off, ", ")) end
    if #watch > 0 then Add("Also watching: " .. table.concat(watch, ", ")) end

    local S = ns.SEED
    if S then
        local function Count(t) local n = 0 for _ in pairs(t or {}) do n = n + 1 end return n end
        Add(string.format("Built-in data: ForeverDB %s · %d vendors, %d trainers, %d mobs with drops",
            tostring(S.build), Count(S.vendors), Count(S.trainers), Count(S.drops)))
    end
    local vendors, trainers = 0, 0
    for _ in pairs(db.vendors or {}) do vendors = vendors + 1 end
    for _ in pairs(db.trainers or {}) do trainers = trainers + 1 end
    Add(string.format("Opened yourself: %d vendors, %d trainers", vendors, trainers))
    -- how calm the card is here (issue #137): counted on this computer only, never sent
    local calm = ns.Calm and ns.Calm.ReportLine()
    if calm then Add(calm) end

    local scan = ns.lastScan or db.lastScan
    if scan then
        Add(string.format("Last scan: %s %s (found by %s) · listed %s, saved %s, known %s, headers %s, no skill %s%s",
            tostring(scan.kind), tostring(scan.who), tostring(scan.how), tostring(scan.count or scan.items),
            tostring(scan.saved), tostring(scan.used), tostring(scan.headers), tostring(scan.noSkill),
            scan.stop and (" · stopped: " .. scan.stop) or ""))
        if scan.sample then Add("First row: " .. scan.sample) end
    end

    if ns.lastSettingsOpen then Add("Last settings open: " .. ns.lastSettingsOpen) end

    -- Where the built-in data differs from what the game showed (players' scans correct our data)
    local check = ns.DataCheck and ns.DataCheck() or {}
    if #check > 0 then
        Add(string.format("Data check: %d differ", #check))
        for i = 1, math.min(#check, 15) do Add("  " .. check[i]) end
        if #check > 15 then Add(string.format("  and %d more", #check - 15)) end
    else
        Add("Data check: no differences")
    end

    -- Errors the addon caught by itself
    local errors = (db.errors and #db.errors > 0 and db.errors) or ns.errors or {}
    if #errors > 0 then
        Add(string.format("Errors caught: %d", #errors))
        for i = #errors, math.max(1, #errors - 4), -1 do
            local e = errors[i]
            Add(string.format("  %s v%s %s (x%d): %s", tostring(e.at), tostring(e.version), tostring(e.where),
                e.count or 1, tostring(e.err):sub(1, 300)))
        end
    else
        Add("Errors caught: none")
    end

    -- What the card would show here, right now
    if mapID then
        local ok, list = pcall(ns.Errands, mapID, zone, px, py)
        if ok and type(list) == "table" then
            Add(string.format("Card here: %d rows", #list))
            for i = 1, math.min(8, #list) do
                local e = list[i]
                Add(string.format("  %s · %s %s · %s · needs %s%s%s", tostring(e.name or e.recipe), tostring(e.prof),
                    tostring(e.rank or ""), tostring(e.kind), tostring(e.req),
                    e.ready and " · ready" or "", e.forAlt and " · for an alt" or ""))
            end
            if list.unread and #list.unread > 0 then Add("  windows not read: " .. table.concat(list.unread, ", ")) end
        elseif not ok then
            Add("Card here: error " .. tostring(list))
        end
    end
    return table.concat(lines, "\n")
end

-- A link that opens a new GitHub issue with the report filled in
local function Encode(s)
    return (s:gsub("[^%w%-%._~]", function(c) return string.format("%%%02X", string.byte(c)) end))
end

function ns.BugLink(report)
    local title = "Bug report (One More Thing " .. tostring(ns.VERSION) .. ")"
    local url = ISSUES .. "?title=" .. Encode(title) .. "&body=" .. Encode(report)
    if #url > 7500 then url = ISSUES end   -- too long for a link: paste the report instead
    return url
end

---------------------------------------------------------------------------
-- The window: the report to copy, and the link
---------------------------------------------------------------------------

local frame
ns.MemFrames("others", function() return frame end)   -- (issue #175, /omt mem)

local function Build()
    frame = CreateFrame("Frame", "OneMoreThingReport", UIParent, "BackdropTemplate")
    frame:SetSize(560, 420)
    frame:SetPoint("CENTER")
    frame:SetFrameStrata("DIALOG")
    frame:SetMovable(true)
    frame:SetClampedToScreen(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", function(self) self:StartMoving() end)
    frame:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
    ns.ApplyStyle(frame, 0.97)         -- (Core.lua: modern or Forever look)
    tinsert(UISpecialFrames, "OneMoreThingReport")   -- Escape closes it

    local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 16, -14)
    title:SetText("Report a bug")
    frame.title = title

    local how = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    frame.how = how
    how:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -8)
    how:SetWidth(528)
    how:SetJustifyH("LEFT")
    how:SetText(BUG_HOW)

    frame.link = CreateFrame("EditBox", nil, frame, "InputBoxTemplate")
    frame.link:SetSize(520, 22)
    frame.link:SetPoint("TOPLEFT", how, "BOTTOMLEFT", 6, -10)
    frame.link:SetAutoFocus(false)
    frame.link:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
    frame.link:SetScript("OnTextChanged", function(self, user) if user then self:SetText(self.value or "") self:HighlightText() end end)
    frame.link:SetScript("OnEscapePressed", function() frame:Hide() end)

    local what = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    what:SetPoint("TOPLEFT", frame.link, "BOTTOMLEFT", -6, -12)
    what:SetText("What the link sends (you can also paste this in a CurseForge or Reddit comment):")
    frame.what = what
    local scroll = CreateFrame("ScrollFrame", nil, frame, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", what, "BOTTOMLEFT", 0, -6)
    scroll:SetPoint("BOTTOMRIGHT", -32, 46)
    frame.text = CreateFrame("EditBox", nil, scroll)
    frame.text:SetMultiLine(true)
    frame.text:SetFontObject(ChatFontNormal)
    frame.text:SetWidth(500)
    frame.text:SetAutoFocus(false)
    frame.text:SetScript("OnEscapePressed", function() frame:Hide() end)
    frame.text:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
    scroll:SetScrollChild(frame.text)

    local copy = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    copy:SetSize(160, 22)
    copy:SetPoint("BOTTOMLEFT", 12, 12)
    copy:SetText("Copy the report instead")
    frame.copy = copy
    copy:SetScript("OnClick", function() frame.text:SetFocus(); frame.text:HighlightText() end)

    local close = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    close:SetSize(100, 22)
    close:SetPoint("BOTTOMRIGHT", -12, 12)
    close:SetText(CLOSE or "Close")
    close:SetScript("OnClick", function() frame:Hide() end)
end



function ns.ShowBugReport()
    if not frame then Build() end
    frame.title:SetText("Report a bug")
    frame.how:SetText(BUG_HOW)
    frame.what:SetText("What the link sends (you can also paste this in a CurseForge or Reddit comment):")
    frame.link:Show(); frame.copy:Show()
    local report = ns.BugReport()
    local link = ns.BugLink(report)
    frame.link.value = link
    frame.link:SetText(link)
    frame.link:SetCursorPosition(0)
    frame.text:SetText(report)
    frame:Show()
    frame.link:SetFocus()
    frame.link:HighlightText()
end

---------------------------------------------------------------------------
-- Data export: everything the vendors and trainers you opened really showed, in full,
-- so it can go back into the built-in data for everyone. No player names.
---------------------------------------------------------------------------

function ns.DataExport()
    local db = ns.db or {}
    local lines = { string.format("One More Thing data export, v%s, %s", tostring(ns.VERSION),
        date and date("%Y-%m-%d") or "") }
    local keys = {}
    for key in pairs(db.vendors or {}) do if key:match("^npc%d+$") then keys[#keys + 1] = key end end
    table.sort(keys)
    for _, key in ipairs(keys) do
        local v, items = db.vendors[key], {}
        for itemID, item in pairs(v.items or {}) do
            items[#items + 1] = string.format("%d@%s%s", itemID, tostring(item.req or "?"), item.limited and "L" or "")
        end
        table.sort(items)
        lines[#lines + 1] = string.format("V %s %s: %s", key:sub(4), tostring(v.name), table.concat(items, " "))
    end
    keys = {}
    for key in pairs(db.trainers or {}) do if key:match("^npc%d+$") then keys[#keys + 1] = key end end
    table.sort(keys)
    for _, key in ipairs(keys) do
        local t, services = db.trainers[key], {}
        for name, sv in pairs(t.services or {}) do services[#services + 1] = string.format("%s@%s%s", name, tostring(sv.req or "?"),
            type(sv.level) == "number" and ("/L" .. sv.level) or "") end
        table.sort(services)
        lines[#lines + 1] = string.format("T %s %s: %s", key:sub(4), tostring(t.name), table.concat(services, "; "))
    end
    return table.concat(lines, "\n"), #lines - 1
end

function ns.ShowDataExport()
    if not frame then Build() end
    local text, count = ns.DataExport()
    frame.title:SetText("Share what you've seen")
    frame.how:SetText(string.format("Everything the %d vendors and trainers you opened really showed. It's already selected:"
        .. " press |cffffd100Ctrl+C|r and paste it in a comment or a bug report. No names are in it. Thank you!", count))
    frame.what:SetText("")
    frame.link:Hide(); frame.copy:Hide()
    frame.text:SetText(text)
    frame:Show()
    frame.text:SetFocus()
    frame.text:HighlightText()
end
