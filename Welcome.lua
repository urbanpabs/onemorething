-- The welcome page (issue #224, Paula, Jan 2): a first-run tour of what One More Thing does, in
-- our own skin (#223): a header with the logo and version, eight feature cards in two columns
-- (an icon, a short title, one line), the commands, and one clear "Let's go" beside a quiet
-- "Settings". Shown once per account (db.tourSeen): on the first login after install, and once
-- for existing players after the update that adds it (not when they turned Update notes off).
-- Never in a fight: it waits for the fight to end. /omt welcome and Help's "Getting started"
-- show it again.
--
-- "Getting set up" (the window this page grew from, principle 25: add, never take away) is one
-- click away on it, unchanged: a short checklist that updates itself as things get set up, the
-- controller's reopen button, and Preview the card. The controller nudge opens it directly.

local ADDON, ns = ...

local T = ns.T
local READY = "Interface\\RaidFrame\\ReadyCheck-Ready"
local WAITING = "Interface\\RaidFrame\\ReadyCheck-Waiting"
local WIDTH = 470            -- Getting set up
local TOUR_WIDTH = 560       -- the tour
local PAD, GAP = 16, 10      -- the tour's margin, and the room between its cards
local CARD_PAD, CARD_ICON = 10, 28

-- The eight feature cards (issue #224): icon, title, one line. Each says what's true today.
local FEATURES = {
    { "Interface\\Icons\\INV_Misc_Map_01", "It pops up in town", "Near a vendor or trainer with a recipe for you, a small card shows it." },
    { "Interface\\Icons\\INV_Misc_Spyglass_01", "Waypoints in one click", "Click a row for a map pin, or an arrow with TomTom." },
    { "Interface\\Icons\\INV_Misc_GroupNeedMore", "Your alts too", "Recipes your other characters can use, on their own tabs." },
    { "Interface\\Icons\\INV_Letter_15", "Mail it to your alt", "Mail a recipe to an alt and the card follows it until they learn it." },
    { "Interface\\Icons\\INV_Misc_Map02", "The overview", "Click the minimap button: every profession, and what to learn next." },
    { "Interface\\Icons\\INV_Misc_Coin_02", "Buy to resell", "With Auctionator: vendor recipes worth reselling. Turn it on in Auctions." },
    { "Interface\\Icons\\INV_Misc_Book_11", "Collections", "The journal also lists the mounts, pets and toys you haven't collected." },
    { "Interface\\Icons\\INV_Misc_Note_02", "Right-click for more", "Right-click a row to star it, hide it, link it or see it on the map." },
}
ns.WELCOME_FEATURES = FEATURES   -- (tests)
local COMMANDS = {
    { "/omt", "the card for where you are" },
    { "/omt overview", "every profession at a glance" },
    { "/omt welcome", "this page again" },
}

local frame, setup, tour
ns.MemFrames("others", function() return frame end)   -- (issue #175, /omt mem)
local items = {}
local cards = {}
local view = "tour"

local function Item(index)
    local item = items[index]
    if item then return item end
    item = {}
    item.mark = setup:CreateTexture(nil, "ARTWORK")
    item.mark:SetSize(18, 18)
    item.text = setup:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    item.text:SetJustifyH("LEFT")
    item.text:SetWidth(WIDTH - 70)
    items[index] = item
    return item
end

-- Closed with a button: a quick fade (the skin, #223), and getting started counts as done
local function Done(after)
    ns.db.onboarded = true
    if not frame then return end
    if ns.Skin then ns.Skin.Close(frame, after) else frame:Hide(); if after then after() end end
end

-- A child frame that fills the window (two points: the game and the tests both place it)
local function Fill(parent)
    local f = CreateFrame("Frame", nil, parent)
    f:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, 0)
    f:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, 0)
    return f
end

-- A quiet button: words only, in the muted color, brighter where you point
local function Quiet(parent, words, onClick)
    local b = CreateFrame("Button", nil, parent)
    b:SetHeight(22)
    b.text = b:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    b.text:SetPoint("CENTER", b, "CENTER", 0, 0)
    b.words = words
    local P = ns.Skin and ns.Skin.PALETTE
    local function Color(c) if c then b.text:SetTextColor(c[1], c[2], c[3]) end end
    Color(P and P.muted)
    b:SetScript("OnEnter", function() Color(P and P.text) end)
    b:SetScript("OnLeave", function() Color(P and P.muted) end)
    b:SetScript("OnClick", onClick)
    return b
end

-- One feature card: a rounded panel (the skin) with its icon, title and line
local function Card(index)
    local c = cards[index]
    if c then return c end
    local P = ns.Skin.PALETTE
    c = CreateFrame("Frame", nil, tour)
    ns.Skin.Panel(c, 6, P.cardTop, P.cardBottom)
    c.icon = c:CreateTexture(nil, "ARTWORK")
    c.icon:SetSize(CARD_ICON, CARD_ICON)
    c.icon:SetPoint("TOPLEFT", CARD_PAD, -CARD_PAD)
    c.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    c.title = c:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    c.title:SetPoint("TOPLEFT", c.icon, "TOPRIGHT", 8, 0)
    c.title:SetJustifyH("LEFT")
    c.title:SetTextColor(P.text[1], P.text[2], P.text[3])
    c.line = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    c.line:SetPoint("TOPLEFT", c.title, "BOTTOMLEFT", 0, -3)
    c.line:SetJustifyH("LEFT")
    c.line:SetTextColor(P.muted[1], P.muted[2], P.muted[3])
    -- a soft glow where you point (with Effects on)
    c.glow = ns.Skin.Glow(c, P.accent, 10)
    c:EnableMouse(true)
    c:SetScript("OnEnter", function() c.glow:SetShown(true) end)
    c:SetScript("OnLeave", function() c.glow:SetShown(false) end)
    cards[index] = c
    return c
end

local function Build()
    frame = CreateFrame("Frame", "OneMoreThingWelcome", UIParent, "BackdropTemplate")
    frame:SetSize(TOUR_WIDTH, 300)
    frame:SetPoint("CENTER", 0, 80)
    frame:SetFrameStrata("DIALOG")
    frame:SetMovable(true)
    frame:SetClampedToScreen(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", function(self) self:StartMoving() end)
    frame:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
    tinsert(UISpecialFrames, "OneMoreThingWelcome")   -- Escape closes it

    -- the modern look is the skin: a rounded panel, lighter at the top; the Forever-style frame,
    -- the game's own backdrop (ns.ApplyStyle decides)
    local accent = frame:CreateTexture(nil, "ARTWORK")
    frame.accent = accent
    accent:SetColorTexture(0.85, 0.68, 0.25, 0.9)
    accent:SetPoint("TOPLEFT", 10, -1)    -- (inside the rounded corners)
    accent:SetPoint("TOPRIGHT", -10, -1)
    accent:SetHeight(2)
    if ns.Skin then ns.Skin.Window(frame, 10, 0.96) else ns.ApplyStyle(frame, 0.96) end

    local icon = frame:CreateTexture(nil, "ARTWORK")
    icon:SetSize(44, 44)
    icon:SetPoint("TOPLEFT", 14, -14)
    icon:SetTexture(ns.ICON)

    frame.title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    frame.title:SetPoint("TOPLEFT", icon, "TOPRIGHT", 10, -4)

    frame.sub = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    frame.sub:SetPoint("TOPLEFT", frame.title, "BOTTOMLEFT", 0, -4)

    frame.version = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    frame.version:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -34, -20)

    local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -3, -3)
    close:SetScript("OnClick", function() Done() end)
    frame.close = close

    ---------------------------------------------------------------------------
    -- The tour (issue #224)
    tour = Fill(frame)
    frame.tour = tour
    frame.commandsTitle = tour:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    frame.commands = {}
    for i = 1, #COMMANDS do
        local fs = tour:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        fs:SetJustifyH("LEFT")
        frame.commands[i] = fs
    end
    -- (measures a button's words, so each fits in every language)
    frame.measure = tour:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    frame.measure:Hide()
    frame.letsGo = CreateFrame("Button", nil, tour, "UIPanelButtonTemplate")
    frame.letsGo:SetHeight(24)
    frame.letsGo:SetPoint("BOTTOMRIGHT", tour, "BOTTOMRIGHT", -PAD, 14)
    frame.letsGo:SetScript("OnClick", function() Done() end)
    frame.tourSettings = Quiet(tour, "Settings", function() Done(); ns.OpenSettings() end)
    frame.tourSettings:SetPoint("RIGHT", frame.letsGo, "LEFT", -10, 0)
    frame.setupLink = Quiet(tour, "Getting set up", function() ns.ShowWelcome("setup") end)
    frame.setupLink:SetPoint("BOTTOMLEFT", tour, "BOTTOMLEFT", PAD - 6, 14)

    ---------------------------------------------------------------------------
    -- Getting set up (the window as it was; every part of it still here)
    setup = Fill(frame)
    frame.setup = setup
    frame.intro = setup:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    frame.intro:SetPoint("TOPLEFT", 16, -72)
    frame.intro:SetWidth(WIDTH - 32)
    frame.intro:SetJustifyH("LEFT")
    frame.intro:SetText("When you arrive somewhere with something for you, a small card shows it: recipes from"
        .. " vendors, trainers and quests, mobs and dungeon bosses that drop one, a trainer who can raise your"
        .. " skill cap, and recipes for your other characters. Click a row for a waypoint. When you're done, it"
        .. " tucks itself away.")

    frame.checkTitle = setup:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    frame.checkTitle:SetText("Getting set up")

    frame.gotIt = CreateFrame("Button", nil, setup, "UIPanelButtonTemplate")
    frame.gotIt:SetSize(100, 22)
    frame.gotIt:SetText("Got it")
    frame.gotIt:SetPoint("BOTTOMRIGHT", -12, 12)
    frame.gotIt:SetScript("OnClick", function() Done() end)

    frame.settings = CreateFrame("Button", nil, setup, "UIPanelButtonTemplate")
    frame.settings:SetSize(100, 22)
    frame.settings:SetText("Settings")
    frame.settings:SetPoint("RIGHT", frame.gotIt, "LEFT", -6, 0)
    frame.settings:SetScript("OnClick", function() Done(); ns.OpenSettings() end)

    -- Controller players: pick the button that reopens the card, right here
    frame.padKey = CreateFrame("Button", nil, setup, "UIPanelButtonTemplate")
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

    frame.preview = CreateFrame("Button", nil, setup, "UIPanelButtonTemplate")
    frame.preview:SetSize(140, 22)
    frame.preview:SetText("Preview the card")
    frame.preview:SetPoint("BOTTOMLEFT", 12, 12)
    frame.preview:SetScript("OnClick", function() ns.ShowDemo() end)
end

-- The tour, laid out in the player's language: cards two by two, each row as tall as its
-- taller card, then the commands, then the buttons
local function LayoutTour()
    local P = ns.Skin.PALETTE
    frame:SetWidth(TOUR_WIDTH)
    frame.title:SetText(T("Welcome to One More Thing"))
    frame.title:SetTextColor(P.accent[1], P.accent[2], P.accent[3])
    frame.sub:SetText(T("Something for you, right where you are."))
    frame.version:SetText("v" .. tostring(ns.VERSION))
    frame.version:Show()
    local colW = (TOUR_WIDTH - 2 * PAD - GAP) / 2
    local textW = colW - CARD_PAD * 2 - CARD_ICON - 8
    local y = -72
    for row = 0, math.ceil(#FEATURES / 2) - 1 do
        local h = CARD_PAD * 2 + CARD_ICON
        local pair = {}
        for col = 1, 2 do
            local i = row * 2 + col
            local f = FEATURES[i]
            if f then
                local c = Card(i)
                c.icon:SetTexture(f[1])
                c.title:SetWidth(textW); c.title:SetText(T(f[2]))
                c.line:SetWidth(textW); c.line:SetText(T(f[3]))
                h = math.max(h, CARD_PAD * 2 + c.title:GetStringHeight() + 3 + c.line:GetStringHeight())
                pair[#pair + 1] = { c, col }
            end
        end
        for _, it in ipairs(pair) do
            local c, col = it[1], it[2]
            c:ClearAllPoints()
            c:SetPoint("TOPLEFT", tour, "TOPLEFT", PAD + (col - 1) * (colW + GAP), y)
            c:SetSize(colW, h)
            c:Show()
        end
        y = y - h - GAP
    end
    y = y - 4
    frame.commandsTitle:ClearAllPoints()
    frame.commandsTitle:SetPoint("TOPLEFT", tour, "TOPLEFT", PAD, y)
    frame.commandsTitle:SetText(T("Commands"))
    y = y - 18
    local hex = string.format("|cff%02x%02x%02x", P.accent[1] * 255, P.accent[2] * 255, P.accent[3] * 255)
    for i, cmd in ipairs(COMMANDS) do
        local fs = frame.commands[i]
        fs:ClearAllPoints()
        fs:SetPoint("TOPLEFT", tour, "TOPLEFT", PAD + 4, y)
        fs:SetWidth(TOUR_WIDTH - 2 * PAD - 4)
        fs:SetText(hex .. cmd[1] .. "|r   " .. T(cmd[2]))
        y = y - math.max(14, fs:GetStringHeight()) - 4
    end
    -- the buttons, each as wide as its words
    frame.measure:SetText(T("Let's go"))
    frame.letsGo:SetText(T("Let's go"))
    frame.letsGo:SetWidth(math.max(110, frame.measure:GetStringWidth() + 32))
    for _, q in ipairs({ frame.tourSettings, frame.setupLink }) do
        q.text:SetText(T(q.words))
        q:SetWidth(q.text:GetStringWidth() + 12)
    end
    frame:SetHeight(-y + 12 + 24 + 14)
end

local function ShowView(which)
    view = which
    tour:SetShown(which == "tour")
    setup:SetShown(which == "setup")
    if which == "tour" then
        LayoutTour()
    else
        frame:SetWidth(WIDTH)
        frame.title:SetText("Welcome to One More Thing")
        frame.title:SetTextColor(1, 0.82, 0)
        frame.sub:SetText("Something for you, right where you are.")
        frame.version:Hide()
    end
end

function ns.RefreshWelcome()
    if not (frame and frame:IsShown()) then return end
    if view ~= "setup" then return end   -- (the tour lays itself out when it shows)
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
        lines[#lines + 1] = { true, "The pin on your minimap: left-click opens the overview, right-click opens settings." }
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

function ns._WelcomeView() return frame and frame:IsShown() and view or nil end   -- (tests)
function ns._WelcomeCards() return cards end

-- which: "setup" for Getting set up (the controller nudge); the tour otherwise. It opens with
-- the skin's tween: up 12 pixels while it fades in (at once with Effects off or in a fight).
function ns.ShowWelcome(which)
    if not frame then Build() end
    ns.DetectKnown()
    if ns.Gamepad then ns.Gamepad.WantFocus(frame) end   -- you asked for it (or it's your first login): the controller goes in
    local wasShown = frame:IsShown()
    ShowView(which == "setup" and "setup" or "tour")
    if ns.Skin and (not wasShown or frame.omtClosing) then ns.Skin.Open(frame) else frame:Show() end
    ns.RefreshWelcome()
end

-- At login (Core.lua, 3 seconds in): the tour, once per account. A new install sees it first;
-- an existing player sees it once after the update that adds it, unless they turned Update
-- notes off. Never in a fight: it waits until the fight is over.
local waiter
ns.MemFrames("others", function() return waiter end)
function ns.WelcomeAtLogin()
    local db = ns.db
    if not db or db.tourSeen then return end   -- (once: never again unless they ask)
    if InCombatLockdown and InCombatLockdown() then
        if not waiter then
            waiter = CreateFrame("Frame")
            waiter:SetScript("OnEvent", function(self)
                self:UnregisterEvent("PLAYER_REGEN_ENABLED")
                ns.Guard("welcome", ns.WelcomeAtLogin)
            end)
        end
        pcall(waiter.RegisterEvent, waiter, "PLAYER_REGEN_ENABLED")
        return
    end
    if db.onboarded and db.whatsNew == false then db.tourSeen = true; return end   -- (they asked for no update notes)
    db.tourSeen = true
    ns.ShowWelcome()
end
function ns._WelcomeWaiter() return waiter end   -- (tests)
