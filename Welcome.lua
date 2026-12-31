-- Getting started: shown once on first login (and any time with /omt welcome).
-- A short checklist that updates itself as things get set up.

local ADDON, ns = ...

local READY = "Interface\\RaidFrame\\ReadyCheck-Ready"
local WAITING = "Interface\\RaidFrame\\ReadyCheck-Waiting"
local WIDTH = 470

local frame
ns.MemFrames("others", function() return frame end)   -- (issue #175, /omt mem)
local items = {}

local function Backdrop(f) ns.ApplyStyle(f, 0.96) end   -- (Core.lua: modern or Forever look)

local function Item(index)
    local item = items[index]
    if item then return item end
    item = {}
    item.mark = frame:CreateTexture(nil, "ARTWORK")
    item.mark:SetSize(18, 18)
    item.text = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    item.text:SetJustifyH("LEFT")
    item.text:SetWidth(WIDTH - 70)
    items[index] = item
    return item
end

local function Done()
    ns.db.onboarded = true
    if frame then frame:Hide() end
end

local function Build()
    frame = CreateFrame("Frame", "OneMoreThingWelcome", UIParent, "BackdropTemplate")
    frame:SetSize(WIDTH, 300)
    frame:SetPoint("CENTER", 0, 80)
    frame:SetFrameStrata("DIALOG")
    frame:SetMovable(true)
    frame:SetClampedToScreen(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", function(self) self:StartMoving() end)
    frame:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
    Backdrop(frame)
    tinsert(UISpecialFrames, "OneMoreThingWelcome")   -- Escape closes it

    local accent = frame:CreateTexture(nil, "ARTWORK")
    frame.accent = accent
    accent:SetColorTexture(0.85, 0.68, 0.25, 0.9)
    accent:SetPoint("TOPLEFT", 1, -1)
    accent:SetPoint("TOPRIGHT", -1, -1)
    accent:SetHeight(2)
    ns.ApplyStyle(frame, 0.96)

    local icon = frame:CreateTexture(nil, "ARTWORK")
    icon:SetSize(44, 44)
    icon:SetPoint("TOPLEFT", 14, -14)
    icon:SetTexture(ns.ICON)

    local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", icon, "TOPRIGHT", 10, -4)
    title:SetText("Welcome to One More Thing")

    local sub = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)
    sub:SetText("Something for you, right where you are.")

    frame.intro = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    frame.intro:SetPoint("TOPLEFT", 16, -72)
    frame.intro:SetWidth(WIDTH - 32)
    frame.intro:SetJustifyH("LEFT")
    frame.intro:SetText("When you arrive somewhere with something for you, a small card shows it: recipes from"
        .. " vendors, trainers and quests, mobs and dungeon bosses that drop one, a trainer who can raise your"
        .. " skill cap, and recipes for your other characters. Click a row for a waypoint. When you're done, it"
        .. " tucks itself away.")

    frame.checkTitle = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    frame.checkTitle:SetText("Getting set up")

    local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -3, -3)
    close:SetScript("OnClick", Done)

    frame.gotIt = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    frame.gotIt:SetSize(100, 22)
    frame.gotIt:SetText("Got it")
    frame.gotIt:SetPoint("BOTTOMRIGHT", -12, 12)
    frame.gotIt:SetScript("OnClick", Done)

    frame.settings = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    frame.settings:SetSize(100, 22)
    frame.settings:SetText("Settings")
    frame.settings:SetPoint("RIGHT", frame.gotIt, "LEFT", -6, 0)
    frame.settings:SetScript("OnClick", function() Done(); ns.OpenSettings() end)

    -- Controller players: pick the button that reopens the card, right here
    frame.padKey = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    frame.padKey:SetSize(170, 22)
    frame.padKey:SetText("Set the reopen button")
    frame.padKey:SetScript("OnClick", function(self)
        self:SetText("Press a button...")
        ns.Gamepad.CaptureKey(function()
            self:SetText("Set the reopen button")
            ns.RefreshWelcome()
        end)
    end)
    frame.padKey:Hide()

    -- With the game's Gamepad UI on, the controller can reach these buttons
    if ns.Gamepad then ns.Gamepad.Attach(frame, true) end

    frame.preview = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    frame.preview:SetSize(140, 22)
    frame.preview:SetText("Preview the card")
    frame.preview:SetPoint("BOTTOMLEFT", 12, 12)
    frame.preview:SetScript("OnClick", function() ns.ShowDemo() end)
end

function ns.RefreshWelcome()
    if not (frame and frame:IsShown()) then return end
    local db = ns.db
    local lines = {}

    -- Professions: do I know which recipes you have?
    local profs = ns.Professions()
    local names, missing = {}, {}
    for name, p in pairs(profs) do
        names[#names + 1] = name .. " " .. p.rank
        if not ns.me.knownProf[name] and not ns.NO_WINDOW[name] then missing[#missing + 1] = name end
    end
    table.sort(names); table.sort(missing)
    if #names == 0 then
        lines[#lines + 1] = { false, "Learn a crafting profession, and I'll start pointing out its recipes." }
    elseif #missing == 0 then
        lines[#lines + 1] = { true, "Your professions are ready: " .. table.concat(names, ", ") .. "." }
    else
        local list = #missing == 1 and missing[1]
            or (table.concat(missing, ", ", 1, #missing - 1) .. " and " .. missing[#missing])
        lines[#lines + 1] = { false, "Open your " .. list .. (#missing == 1 and " window" or " windows")
            .. " once (from your spellbook) so I can see which recipes you already know."
            .. " This list updates as you do." }
    end

    -- Waypoints
    local polestar = Polestar and Polestar.Nav and Polestar.Nav.journey and Polestar.Nav.journey.PlanTo
    if polestar then
        lines[#lines + 1] = { true, "Polestar found: clicking a recipe plans the route in Polestar's arrow." }
    elseif TomTom and TomTom.AddWaypoint then
        lines[#lines + 1] = { true, "TomTom found: clicking a recipe gives you its arrow to the vendor or trainer." }
    else
        lines[#lines + 1] = { true, "Clicking a recipe drops the game's own map pin on the vendor or trainer."
            .. " (Install TomTom if you'd like an arrow too.)" }
    end

    -- Minimap
    if db.minimap and not db.minimap.hide then
        lines[#lines + 1] = { true, "The pin on your minimap: left-click shows what's here, right-click opens settings." }
    else
        lines[#lines + 1] = { true, "Type /omt any time to see what's here, or /omt config for settings." }
    end

    -- Controller
    local pad = ns.Gamepad and ns.Gamepad.InUse()
    local padLine
    if pad then
        local key = ns.Gamepad.CurrentKey()
        if key then
            lines[#lines + 1] = { true, "Controller: " .. key .. " reopens the card any time. Change it in settings." }
        else
            lines[#lines + 1] = { false, "Playing with a controller? Pick a button that reopens the card any time"
                .. " (a combo like LT plus a face button works well)." }
            padLine = #lines
        end
    end

    -- Try it
    lines[#lines + 1] = { nil, "Try it: walk, fly or teleport into a town, and the card will appear in a moment." }

    local y = -72 - frame.intro:GetStringHeight() - 14
    frame.checkTitle:ClearAllPoints()
    frame.checkTitle:SetPoint("TOPLEFT", 16, y)
    y = y - 22
    for _, item in ipairs(items) do item.mark:Hide(); item.text:Hide() end
    for i, line in ipairs(lines) do
        local item = Item(i)
        item.mark:ClearAllPoints()
        item.mark:SetPoint("TOPLEFT", 18, y)
        if line[1] == nil then
            item.mark:SetTexture(ns.ICON)
        else
            item.mark:SetTexture(line[1] and READY or WAITING)
        end
        item.mark:Show()
        item.text:ClearAllPoints()
        item.text:SetPoint("TOPLEFT", item.mark, "TOPRIGHT", 8, -2)
        item.text:SetText(line[2])
        item.text:Show()
        y = y - math.max(20, item.text:GetStringHeight()) - 10
        if i == padLine then
            frame.padKey:ClearAllPoints()
            frame.padKey:SetPoint("TOPLEFT", item.text, "BOTTOMLEFT", 0, -6)
            y = y - 28
        end
    end
    frame.padKey:SetShown(padLine ~= nil)
    frame:SetHeight(-y + 46)
end

-- Is the welcome up? (What's new waits until it isn't, issue #166)
function ns.WelcomeShown() return frame ~= nil and frame:IsShown() or false end
function ns._WelcomeFrame() return frame end   -- (tests)

function ns.ShowWelcome()
    if not frame then Build() end
    ns.DetectKnown()
    if ns.Gamepad then ns.Gamepad.WantFocus(frame) end   -- you asked for it (or it's your first login): the controller goes in
    frame:Show()
    ns.RefreshWelcome()
end
