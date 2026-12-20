-- Settings page (Options > AddOns > One More Thing) and the minimap button.

local ADDON, ns = ...

ns.ICON = "Interface\\AddOns\\OneMoreThing\\Media\\Icon"

---------------------------------------------------------------------------
-- Small controls
---------------------------------------------------------------------------

-- Any change shows on the card right away (if it's open), not at the next arrival
-- The credit lines at the bottom of the settings page: two lines, each with room for about 145
-- characters at this font; longer runs past the panel's edge (Dec 12, 2026). The tests check both.
ns.CREDITS = "Built-in data: the ForeverDB addon by Fatedfr. Data from ForeverDB.net (foreverdb.net),"
    .. " also via RecipeFinder by quaantax."
ns.CREDITS2 = "Also from What's Training? by Sveng and AllTheThings (both MIT)."
ns.CREDITS_MAX = 140

local T = ns.T

-- Every fixed text on the page, so it can be shown again in the player's language when
-- "Show it in English" changes (issue #43): Word(fontString or button, English text)
local words = {}
local function Word(obj, text)
    words[#words + 1] = { obj, text }
    obj:SetText(T(text))
end

local function CardFollows()
    if ns.RefreshCard then ns.RefreshCard() end
end

local function Checkbox(parent, label, tip, get, set)
    local box = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    box:SetSize(26, 26)
    box.label = box:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    box.label:SetPoint("LEFT", box, "RIGHT", 2, 1)
    if label ~= "" then Word(box.label, label) end
    box.key = label
    if type(box.Text) == "table" and box.Text.SetText then box.Text:SetText("") end
    if type(box.text) == "table" and box.text.SetText then box.text:SetText("") end
    box:SetScript("OnClick", function(self)
        set(self:GetChecked() and true or false)
        if parent.Refresh then parent:Refresh() end
        CardFollows()
    end)
    if tip then
        box:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(T(label), 1, 1, 1)
            GameTooltip:AddLine(T(tip), 0.8, 0.8, 0.8, true)
            GameTooltip:Show()
        end)
        box:SetScript("OnLeave", GameTooltip_Hide)
    end
    box.Load = function(self) self:SetChecked(get() and true or false) end
    return box
end

-- A number with - and + buttons (simpler and sturdier than a slider).
-- The label gets a fixed width so the buttons never sit on top of it.
local LABEL_WIDTH = 260
local function Stepper(parent, label, minValue, maxValue, step, get, set, format, labelWidth)
    labelWidth = labelWidth or LABEL_WIDTH
    local row = CreateFrame("Frame", nil, parent)
    row:SetSize(4 + labelWidth + 6 + 24 + 2 + 50 + 2 + 24, 26)   -- label, -, value, +
    row.label = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    row.label:SetPoint("LEFT", 4, 0)
    row.label:SetWidth(math.max(labelWidth, 1))
    row.label:SetJustifyH("LEFT")
    row.label:SetWordWrap(false)
    if label ~= "" then Word(row.label, label) else row.label:SetText("") end
    row.minus = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
    row.minus:SetSize(24, 20)
    row.minus:SetText("-")
    row.minus:SetPoint("LEFT", row.label, "RIGHT", 6, 0)
    row.value = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    row.value:SetWidth(50)
    row.value:SetPoint("LEFT", row.minus, "RIGHT", 2, 0)
    row.plus = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
    row.plus:SetSize(24, 20)
    row.plus:SetText("+")
    row.plus:SetPoint("LEFT", row.value, "RIGHT", 2, 0)
    local function Show()
        row.value:SetText(format and format(get()) or tostring(get()))
    end
    local function Change(delta)
        local v = math.max(minValue, math.min(maxValue, (get() or 0) + delta))
        set(v)
        Show()
        CardFollows()
    end
    row.minus:SetScript("OnClick", function() Change(-step) end)
    row.plus:SetScript("OnClick", function() Change(step) end)
    row.Load = Show
    row.SetEnabledState = function(self, on)
        self.minus:SetEnabled(on); self.plus:SetEnabled(on)
        self.label:SetAlpha(on and 1 or 0.5); self.value:SetAlpha(on and 1 or 0.5)
    end
    return row
end

local function Header(parent, text)
    local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    Word(fs, text)
    return fs
end

-- Right column start. The settings canvas is about 660 wide, so the column plus
-- its 180-wide buttons must end before that (Forever drew 500 + 180 past the edge).
local RIGHT_X = 450
-- The right column's room, in points: anything wider runs past the panel's edge
-- (the "worth at least" stepper's + button did, Dec 12, 2026). The tests check it.
local RIGHT_WIDTH = 230
-- The page's height, in points (from Paula's screenshot, Dec 12: the right column ran into the
-- buttons at the bottom), and where the right column has to stop: above the line over the buttons
local PAGE_HEIGHT, TOP_ROOM, BOTTOM_ROOM = 600, 72, 36 + 30 + 8
-- (pageWidth, pageHeight: the room the game gives the page; the tests check every control on it)
ns.SettingsLayout = { rightWidth = RIGHT_WIDTH, rightHeight = PAGE_HEIGHT - TOP_ROOM - BOTTOM_ROOM,
    pageWidth = RIGHT_X + RIGHT_WIDTH, pageHeight = PAGE_HEIGHT }

local function Button(parent, text, width, onClick)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width or 180, 22)
    if text ~= "" then Word(b, text) end
    if onClick then b:SetScript("OnClick", onClick) end
    return b
end

---------------------------------------------------------------------------
-- The page
---------------------------------------------------------------------------

local panel
local controls = {}
local profBoxes = {}
local watchBoxes = {}
local watchHeader
local WATCHABLE = { "Alchemy", "Blacksmithing", "Cooking", "Enchanting", "Engineering", "First Aid", "Fishing",
    "Leatherworking", "Tailoring" }

-- Every checkbox's text keeps to its column: one line, cut short with "..." rather than
-- running into the next column or off the page (Cookie, Dec 12: text overlapping and
-- running out of the frame, likely with a bigger font)
local function FitLabels(list, columnWidth)
    for _, control in ipairs(list) do
        if type(control.label) == "table" and not control.minus and not control.autoLabel then
            local indent = type(control.indent) == "number" and control.indent or 0
            control.label:SetWidth(columnWidth - indent - 30)
            control.label:SetJustifyH("LEFT")
            control.label:SetWordWrap(false)
        end
    end
end
ns.SettingsFitLabels = FitLabels

local function Stack(list, anchor, x, y, gap, columnWidth)
    if columnWidth then FitLabels(list, columnWidth) end
    local previous
    for _, control in ipairs(list) do
        control:ClearAllPoints()
        if previous then
            local space = type(control.gap) == "number" and control.gap or gap or 4
            local indent = (type(control.indent) == "number" and control.indent or 0)
                - (type(previous.indent) == "number" and previous.indent or 0)
            control:SetPoint("TOPLEFT", previous, "BOTTOMLEFT", indent, -space)
        else
            control:SetPoint("TOPLEFT", anchor, "TOPLEFT", x, y)
        end
        previous = control
    end
end

local function BuildPanel()
    local db = ns.db
    panel = CreateFrame("Frame")
    panel.name = "One More Thing"

    local icon = panel:CreateTexture(nil, "ARTWORK")
    icon:SetSize(40, 40)
    icon:SetPoint("TOPLEFT", 16, -14)
    icon:SetTexture(ns.ICON)

    local title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
    title:SetPoint("LEFT", icon, "RIGHT", 8, 6)
    title:SetText("One More Thing")
    local sub = panel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -3)
    sub.Load = function() sub:SetText(T("Pops up when you arrive somewhere with something for you.") .. "  v" .. ns.VERSION) end
    sub.Load()
    controls.subtitle = sub

    -- The page answers three questions: when does it pop up, what does it show, and whose
    -- professions. Everything else waits behind "More options". One section opens at a time,
    -- so the page never runs off the bottom.
    local LEFT_X, TOP_Y = 16, -72
    local advOpen, watchOpen = false, false

    -- When it pops up
    local when = Header(panel, "When it pops up")
    controls.autoShow = Checkbox(panel, "Pop up when I arrive near something for me",
        "Walking, flying, a portal or your hearthstone: when you get near a vendor, trainer or mob with something for you.",
        function() return db.autoShow end, function(v) db.autoShow = v end)
    controls.sound = Checkbox(panel, "Play a soft ping",
        nil, function() return db.sound end, function(v) db.sound = v end)
    controls.hideInCombat = Checkbox(panel, "Tuck it away in a fight",
        nil, function() return db.hideInCombat end, function(v) db.hideInCombat = v end)

    -- What it shows
    local what = Header(panel, "What it shows")
    what.gap = 11   -- (11, not 14: room for "Trainer recipes: show what they make", issue #21)
    controls.npcs = Checkbox(panel, "Vendors and trainers",
        "Recipes sold by vendors and taught by trainers where you are.",
        function() return db.includeVendors and db.includeTrainers end,
        function(v) db.includeVendors = v; db.includeTrainers = v end)
    controls.drops = Checkbox(panel, "Mobs nearby that drop recipes",
        "Out in the world: mobs around you that drop a recipe you can use, with the drop chance.",
        function() return db.includeDrops end, function(v) db.includeDrops = v end)
    controls.ranks = Checkbox(panel, "Trainers who can raise my skill cap",
        "Near your skill cap with a trainer here who teaches the next rank. Also tells you once about Cooking, First Aid and Fishing if you don't have them.",
        function() return db.trainRanks end, function(v) db.trainRanks = v end)
    controls.margin = Checkbox(panel, "Auction margin (with Auctionator)",
        "On vendor recipes that don't bind: what they sell for on the auction house, and what you'd make after the 5% cut. Uses Auctionator's last scan; only shown when there's a gain.",
        function() return db.showMargin end, function(v) db.showMargin = v end)
    controls.only = Checkbox(panel, "Mark recipes only one vendor sells",
        "A small gem on recipes no other vendor on your side sells, in limited stock. They show even before you have the skill, so you can buy them while you're here.",
        function() return db.markOnly end, function(v) db.markOnly = v end)
    controls.makes = Checkbox(panel, "Recipes: show what they make",
        "Pointing at a recipe shows its tooltip with the reagents, and what it makes in a second tooltip beside it, like the trainer window. Rows for recipes you train wear the icon of what they make. Untick for the recipe's tooltip alone and a plain scroll.",
        function() return db.trainerMakes end, function(v) db.trainerMakes = v; if ns.RefreshCard then ns.RefreshCard() end end)
    ns.SettingsLayout.makes = controls.makes
    controls.style = Checkbox(panel, "Forever-style frame (the game's gold border)",
        "Our windows in the game's own look: its dark dialog background and gold border. Untick for the slim modern panel.",
        function() return db.cardStyle == "forever" end,
        function(v) db.cardStyle = v and "forever" or "modern"; if ns.RestyleAll then ns.RestyleAll() end end)
    controls.compact = Checkbox(panel, "Compact card: a slim bar, lists on a click",
        "The card arrives as one slim line with a button per category (recipes, mail). Click one to open just that list.",
        function() return db.compactCard end, function(v) db.compactCard = v; if ns.RefreshCard then ns.RefreshCard() end end)
    controls.collection = Checkbox(panel, "How much of each profession I've collected",
        "On each profession heading: a thin bar and \"42 of 118\", out of the recipes found so far. Under your other characters' sections, it's theirs.",
        function() return db.showCollection end, function(v) db.showCollection = v; if ns.RefreshCard then ns.RefreshCard() end end)
    controls.showSoon = Checkbox(panel, "Coming soon, up to",
        "Recipes that need a little more skill, with how many points to go.",
        function() return db.showSoon end, function(v) db.showSoon = v end)
    controls.showSoon.label:SetWidth(0)
    controls.showSoon.autoLabel = true   -- sized to its text: the number follows it
    controls.soon = Stepper(panel, "", 5, 50, 5,
        function() return db.soonWindow end, function(v) db.soonWindow = v end, nil, 0)
    controls.soon:SetPoint("LEFT", controls.showSoon.label, "RIGHT", -4, 0)
    controls.soonSuffix = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    controls.soonSuffix:SetPoint("LEFT", controls.soon.plus, "RIGHT", 6, 0)
    Word(controls.soonSuffix, "points ahead")

    -- Elsewhere in the game: the Collections journal (issue #15)
    local elsewhere = Header(panel, "Elsewhere in the game")
    elsewhere.gap = 11
    controls.uncollected = Checkbox(panel, "Collections: show what I haven't collected",
        "Mounts, pets, toys and appearances: the journal shows the ones you don't have yet too, not only your own. Learned from Uncollected by Brandon Birkholz.",
        function() return db.showUncollected and not ns.Collections.SteppedAside() end,
        function(v) db.showUncollected = v; ns.Guard("collections setting", ns.Collections.SettingChanged) end)
    ns.SettingsLayout.uncollected = controls.uncollected

    local leftList = { when, controls.autoShow, controls.sound, controls.hideInCombat,
        what, controls.npcs, controls.drops, controls.ranks, controls.margin, controls.only, controls.makes, controls.collection, controls.compact, controls.style, controls.showSoon,
        elsewhere, controls.uncollected }
    Stack(leftList, panel, LEFT_X, TOP_Y, 1, RIGHT_X - LEFT_X - 16)
    ns.SettingsLayout.leftList = leftList   -- (tests: it has to end above the buttons too)

    -- Right column: your professions; recipes for someone else (and why); the reopen key
    local profHeader = Header(panel, "Your professions")
    panel.profHeader = profHeader
    local forHeader = Header(panel, "Also show recipes for")
    forHeader.gap = 12
    panel.forHeader = forHeader
    controls.alts = Checkbox(panel, "My other characters",
        "What your other characters can learn, from what they know. Log in once on each so I know their professions.",
        function() return db.altRecipes end, function(v) db.altRecipes = v end)
    controls.forNew = Checkbox(panel, "A character I haven't made yet",
        "Every recipe of the professions you pick, including ones your characters know, since a new character won't.",
        function() return db.forNew end, function(v) db.forNew = v; if v then watchOpen = true end end)
    controls.forSale = Checkbox(panel, "Selling on the auction house",
        "Vendor recipes from any profession that you could buy here and resell, after the 5% cut. Needs Auctionator's prices.",
        function() return db.forSale end, function(v) db.forSale = v end)
    controls.saleMin = Stepper(panel, "at least", 10, 1000, 10,
        function() return math.floor((db.saleMin or 5000) / 100) end, function(v) db.saleMin = v * 100 end,
        function(v) return (ns.Money and ns.Money(v * 100)) or (v .. "s") end, 80)
    ns.SettingsLayout.saleMin = controls.saleMin
    -- (issue #33: one old price told Paula to buy six that all expired)
    controls.resaleCheck = Checkbox(panel, "Check price age and my sales",
        "Resale advice counts only a recent price, stops when your last auctions of a recipe expired unsold, and says what you already have instead of \"buy more\".",
        function() return db.resaleCheck end, function(v) db.resaleCheck = v; if ns.RefreshCard then ns.RefreshCard() end end)
    ns.SettingsLayout.resaleCheck = controls.resaleCheck
    controls.needsAuctionator = CreateFrame("Frame", nil, panel)
    controls.needsAuctionator:SetSize(RIGHT_WIDTH - 28, 14)
    controls.needsAuctionator.text = controls.needsAuctionator:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    controls.needsAuctionator.text:SetPoint("LEFT")
    Word(controls.needsAuctionator.text, "needs the Auctionator addon")
    controls.needsAuctionator:Hide()
    controls.watchToggle = CreateFrame("Button", nil, panel)
    controls.watchToggle:SetSize(230, 22)
    controls.watchToggle.text = controls.watchToggle:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    controls.watchToggle.text:SetPoint("LEFT", 4, 0)
    controls.watchToggle:SetScript("OnClick", function()
        watchOpen = not watchOpen
        if watchOpen then advOpen = false end
        panel:Refresh()
    end)
    controls.watchToggle:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(T("Professions for a new character"), 1, 1, 1)
        GameTooltip:AddLine(T("Pick the professions your next character will have."), 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end)
    controls.watchToggle:SetScript("OnLeave", GameTooltip_Hide)

    local keyHeader = Header(panel, "Shortcut")
    keyHeader.gap = 14
    panel.keyHeader = keyHeader
    -- The key or controller button that reopens the card, set right here
    controls.key = Button(panel, "", 200)   -- (its text: Load, below)
    controls.key:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    controls.key:SetScript("OnClick", function(self, button)
        if button == "RightButton" then
            ns.Gamepad.ClearKey()
            panel:Refresh()
            return
        end
        self:SetText(T("Press a key or button..."))
        ns.Gamepad.CaptureKey(function() panel:Refresh() end)
    end)
    controls.key:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(T("Reopen the card"), 1, 1, 1)
        local key = ns.Gamepad and ns.Gamepad.CurrentKey()
        if key and self.cut then GameTooltip:AddLine(T("Reopen key: %s", key), 1, 0.82, 0) end   -- (all of it)
        GameTooltip:AddLine(T("Click, then press any key or controller button. It shows or hides the card from anywhere. B or Escape cancels; Clear removes it."), 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end)
    controls.key:SetScript("OnLeave", GameTooltip_Hide)
    -- A long key name ("Shift-Mouse Wheel Down") is cut with "…" to fit the button, and its
    -- tooltip says all of it (issue #58)
    local keyMeasure = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    keyMeasure:Hide()
    controls.key.Load = function(self)
        local key = ns.Gamepad and ns.Gamepad.CurrentKey()
        self.cut = ns.FitText(keyMeasure, T("Reopen key: %s", key or T("none")), self:GetWidth() - 10)
        self:SetText(keyMeasure:GetText())
    end
    controls.key.gap = 6
    controls.keyClear = Button(panel, "Clear", 62, function()   -- (room for "Löschen", issue #43)
        ns.Gamepad.ClearKey()
        panel:Refresh()
    end)
    controls.keyClear:SetPoint("LEFT", controls.key, "RIGHT", 4, 0)
    controls.key:SetWidth(150)

    -- One row of actions at the bottom, and More options at its right end
    local BAR_Y = 36
    controls.preview = Button(panel, "Preview the card", 140, function() ns.ShowDemo() end)
    controls.preview:SetPoint("BOTTOMLEFT", LEFT_X, BAR_Y)
    controls.welcome = Button(panel, "Getting started", 130, function() ns.ShowWelcome() end)
    controls.welcome:SetPoint("LEFT", controls.preview, "RIGHT", 6, 0)
    controls.bug = Button(panel, "Report a bug", 120, function() ns.ShowBugReport() end)
    controls.bug:SetPoint("LEFT", controls.welcome, "RIGHT", 6, 0)
    controls.more = Button(panel, "More options", 130, function()
        advOpen = not advOpen
        if advOpen then watchOpen = false end
        panel:Refresh()
    end)
    controls.more:SetPoint("BOTTOMLEFT", RIGHT_X + 70, BAR_Y)
    local bar = panel:CreateTexture(nil, "ARTWORK")
    bar:SetColorTexture(1, 1, 1, 0.12)
    bar:SetHeight(1)
    bar:SetPoint("BOTTOMLEFT", LEFT_X, BAR_Y + 30)
    bar:SetPoint("BOTTOMRIGHT", -16, BAR_Y + 30)

    -- More options: the rarely changed settings. Open, they take the left column's place, from
    -- its top, and "Fewer options" brings that column back. (They used to sit in two columns
    -- above the action row, under the left column: as that column grew they ran into it, issue #58.)
    local adv = {}
    local advHeader = Header(panel, "More options")
    -- Our own words in English on a translated client (issue #43). Shown only when there is a
    -- translation, at the top of its column, so English clients see no gap.
    controls.english = Checkbox(panel, "Show it in English",
        "One More Thing's own words in English. Names from the game, like recipes and places, stay in your game's language.",
        function() return db.english end, function(v) db.english = v; if ns.RefreshCard then ns.RefreshCard() end end)
    ns.SettingsLayout.english = controls.english
    ns.SettingsLayout.controls = controls   -- (tests: every control, in every language)
    controls.autoShowSoon = Checkbox(panel, "Pop up for coming soon too",
        "Normally the card waits until something is ready to learn now.",
        function() return db.autoShowSoon end, function(v) db.autoShowSoon = v end)
    controls.autoShowGray = Checkbox(panel, "Pop up for no skill-up",
        "Gray recipes still show on the card; this lets them pop it up by themselves too.",
        function() return db.autoShowGray end, function(v) db.autoShowGray = v end)
    controls.soundPinned = Checkbox(panel, "Ping only for starred",
        "Star a recipe on the card to put it first. With this on, only starred recipes ping.",
        function() return db.soundPinnedOnly end, function(v) db.soundPinnedOnly = v end)
    controls.minimap = Checkbox(panel, "Minimap button",
        "Left-click: show what's here.  Right-click: these settings.",
        function() return not db.minimap.hide end,
        function(v) db.minimap.hide = not v; ns.UpdateMinimap() end)
    controls.keepPill = Checkbox(panel, "Keep a small reminder",
        "The little \"One more thing\" bar stays until you move on. Right-click it to dismiss.",
        function() return db.keepPill end, function(v) db.keepPill = v end)
    controls.collapse = Stepper(panel, "Shrink after (seconds)", 0, 120, 5,
        function() return db.collapseAfter end, function(v) db.collapseAfter = v end,
        function(v) return v == 0 and T("never") or tostring(v) end, 150)
    controls.showLow = Checkbox(panel, "Show recipes far below my skill",
        "Older, cheaper recipes: handy for offering more enchants or crafts to other players.",
        function() return db.lowWindow < 0 end,
        function(v) db.lowWindow = v and -1 or (db.lastLowWindow or 25) end)
    controls.low = Stepper(panel, "  ...otherwise up to", 5, 150, 5,
        function() return db.lowWindow < 0 and (db.lastLowWindow or 25) or db.lowWindow end,
        function(v) db.lastLowWindow = v; if db.lowWindow >= 0 then db.lowWindow = v end end, nil, 150)
    -- How far ahead "Later, for your other characters" looks (issue #57); the top shows all
    controls.laterAhead = Stepper(panel, "Later, for other characters: up to", 25, ns.LATER_ALL or 300, 25,
        function() return db.laterAhead end, function(v) db.laterAhead = v end,
        function(v) return v >= (ns.LATER_ALL or 300) and T("all") or ("+" .. v) end, 210)
    controls.laterAhead:EnableMouse(true)
    controls.laterAhead:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(T("Later, for other characters: up to"), 1, 1, 1)
        GameTooltip:AddLine(T("Their recipes up to this many skill points above their skill. At the top, all of them."), 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end)
    controls.laterAhead:SetScript("OnLeave", GameTooltip_Hide)
    ns.SettingsLayout.laterAhead = controls.laterAhead
    controls.unhide = Button(panel, "Show hidden recipes", 160, function()
        wipe(db.ignored)
        ns.Print(T("hidden recipes are back."))
    end)
    -- (issue #59: the trainer window compares what a recipe makes with what you wear)
    controls.compare = Checkbox(panel, "Recipes: compare with my gear",
        "Pointing at a recipe that makes something you can wear also shows what you're wearing in that slot, like the trainer window. Needs \"Recipes: show what they make\".",
        function() return db.recipeCompare end, function(v) db.recipeCompare = v end)
    ns.SettingsLayout.compare = controls.compare
    -- (issue #68, Jenology: drops anywhere in the zone, worth a detour to farm)
    controls.zoneDrops = Checkbox(panel, "Recipe drops: the whole zone",
        "Mobs anywhere in the zone that drop a recipe you can use, under \"Drops in this zone\" on the card, nearest first. They never pop the card up by themselves. Untick for only the mobs around you.",
        function() return db.zoneDrops end, function(v) db.zoneDrops = v end)
    ns.SettingsLayout.zoneDrops = controls.zoneDrops
    -- (issue #73, under More options for room: a fresh price on a recipe nobody buys cost Paula her gold)
    controls.resaleProven = Checkbox(panel, "Resale: only items I've seen sell",
        "Recipes count as worth reselling only once one of your characters has sold one. Until then the card says what it's listed at, and \"try one first\" if you turn this off.",
        function() return db.resaleProven end, function(v) db.resaleProven = v; if ns.RefreshCard then ns.RefreshCard() end end)
    ns.SettingsLayout.resaleProven = controls.resaleProven
    -- (issue #75, Paula, Dec 20: "the long scroll list is the issue")
    controls.cardTabs = Checkbox(panel, "Card: tabs, one list at a time",
        "A banner with the top thing to do here, and a tab for you, each of your characters, the mail, resale and later. Click one to see just its list. Untick for one long list.",
        function() return db.cardTabs end, function(v) db.cardTabs = v; if ns.RefreshCard then ns.RefreshCard() end end)
    ns.SettingsLayout.cardTabs = controls.cardTabs
    controls.forget = Button(panel, "Forget opened vendors", 170, function()
        wipe(db.vendors); wipe(db.trainers)
        ns.Print(T("forgot the vendors and trainers you opened. The built-in list is still there."))
    end)
    controls.unhide.gap, controls.forget.gap = 6, 4
    adv = { advHeader, controls.english, controls.autoShowSoon, controls.autoShowGray, controls.soundPinned,
        controls.minimap, controls.keepPill, controls.collapse, controls.showLow, controls.low,
        controls.laterAhead, controls.compare, controls.zoneDrops, controls.resaleProven, controls.cardTabs, controls.unhide, controls.forget }
    -- what More options takes the place of
    local basic = { controls.soon, controls.soonSuffix }
    for _, c in ipairs(leftList) do basic[#basic + 1] = c end

    -- Credits (foreverdb.net asks for this line wherever its data is used)
    local credits = panel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    credits:SetPoint("BOTTOMLEFT", 16, 12)
    credits:SetJustifyH("LEFT")
    -- Two lines, each must fit: the tests keep them within CREDITS_MAX characters
    credits:SetText(ns.CREDITS)
    local credits2 = panel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    credits2:SetPoint("BOTTOMLEFT", credits, "TOPLEFT", 0, 2)
    credits2:SetJustifyH("LEFT")
    credits2:SetText(ns.CREDITS2)

    function panel:Refresh()
        for _, w in ipairs(words) do w[1]:SetText(T(w[2])) end
        for _, c in pairs(controls) do if c.Load then c:Load() end end
        controls.soon:SetEnabledState(db.showSoon)
        controls.low:SetEnabledState(db.lowWindow >= 0)
        controls.autoShowSoon:SetEnabled(db.autoShow and db.showSoon)
        controls.sound:SetEnabled(db.autoShow)
        controls.autoShowGray:SetEnabled(db.autoShow)
        controls.soundPinned:SetEnabled(db.autoShow and db.sound)
        controls.compare:SetEnabled(db.trainerMakes)
        controls.resaleProven:SetEnabled(Auctionator and Auctionator.API and true or false)   -- (needs its prices)
        -- with Uncollected installed, it handles the journal: say so instead of offering ours
        local aside = ns.Collections and ns.Collections.SteppedAside()
        controls.uncollected.label:SetText(aside and T("Collections: the %s addon handles it", aside)
            or T("Collections: show what I haven't collected"))
        controls.uncollected:SetEnabled(not aside)
        for _, c in ipairs(basic) do c:SetShown(not advOpen) end
        for _, c in ipairs(adv) do c:SetShown(advOpen) end
        controls.english:SetShown(advOpen and (ns.Locale.Translated() or db.english == true))
        -- (in one column from the top: "Show it in English" only on translated clients, so
        -- English clients see no gap)
        local advList = {}
        for _, c in ipairs(adv) do if c:IsShown() then advList[#advList + 1] = c end end
        Stack(advList, self, LEFT_X, TOP_Y, 1, RIGHT_X - LEFT_X - 16)
        ns.SettingsLayout.advList = advList
        controls.more:SetText(T(advOpen and "Fewer options" or "More options"))

        -- Your professions
        local profs = ns.Professions()
        local names = {}
        for name in pairs(profs) do names[#names + 1] = name end
        table.sort(names)
        for _, box in ipairs(profBoxes) do box:Hide() end
        local list = {}
        -- with the watch list open, it takes this space (the settings page has room for one list)
        if watchOpen and db.forNew then names = {} end
        -- the heading only over a list (it showed empty while the picks took its place)
        self.profHeader:SetShown(#names > 0)
        if #names > 0 then list[1] = self.profHeader end
        for i, name in ipairs(names) do
            local box = profBoxes[i]
            if not box then
                box = Checkbox(self, "", nil, function() return true end, function() end)   -- (the game's name, set below)
                profBoxes[i] = box
            end
            box.label:SetText(string.format("%s  |cff9d9d9d%d|r%s", name, profs[name].rank,
                (ns.me.knownProf[name] or ns.NO_WINDOW[name]) and "" or ("  |cffffb347" .. T("(open it once)") .. "|r")))
            box:SetScript("OnClick", function(b) db.profOff[name] = not b:GetChecked() or nil; CardFollows() end)
            box:SetChecked(not db.profOff[name])
            box:Show()
            list[#list + 1] = box
        end

        -- Recipes for someone else, by reason
        for _, box in ipairs(watchBoxes) do box:Hide() end
        list[#list + 1] = self.forHeader
        controls.alts:Load(); controls.alts:Show(); list[#list + 1] = controls.alts
        controls.forNew:Load(); controls.forNew:Show(); list[#list + 1] = controls.forNew
        if db.forNew then
            local picked = 0
            for _, name in ipairs(WATCHABLE) do if db.watchProfs[name] then picked = picked + 1 end end
            controls.watchToggle.text:SetText((watchOpen and "- " or "+ ") .. T("Professions")
                .. (picked > 0 and string.format("  |cff9d9d9d(%d)|r", picked) or ("  |cffffb347" .. T("(pick some)") .. "|r")))
            controls.watchToggle.text:SetWidth(200)
            controls.watchToggle.text:SetJustifyH("LEFT")
            controls.watchToggle:SetWidth(200)
            controls.watchToggle.gap = 0
            controls.watchToggle.indent = 24
            controls.watchToggle:Show()
            list[#list + 1] = controls.watchToggle
            if watchOpen then
                for i, name in ipairs(WATCHABLE) do
                    local box = watchBoxes[i]
                    if not box then
                        box = Checkbox(self, "", nil, function() return true end, function() end)
                        box:SetSize(22, 22)   -- a little smaller: nine of them have to fit above "Shortcut"
                        watchBoxes[i] = box
                    end
                    box.label:SetText(T(name))   -- (saved by its English name)
                    box.indent = 24
                    box:SetScript("OnClick", function(b)
                        db.watchProfs[name] = b:GetChecked() or nil
                        self:Refresh()          -- the count next to "Professions"
                        CardFollows()
                    end)
                    box:SetChecked(db.watchProfs[name] and true or false)
                    box:Show()
                    list[#list + 1] = box
                end
            end
        else
            controls.watchToggle:Hide()
        end
        controls.forSale:Load(); controls.forSale:Show(); list[#list + 1] = controls.forSale
        local hasPrices = Auctionator and Auctionator.API and true or false
        controls.forSale:SetEnabled(hasPrices)
        controls.forSale.label:SetText(T("Selling on the auction house"))
        -- (said on a line of its own: next to the label it ran past the column)
        if not hasPrices then
            controls.needsAuctionator:Show(); controls.needsAuctionator.indent = 28; controls.needsAuctionator.gap = -4
            list[#list + 1] = controls.needsAuctionator
        else
            controls.needsAuctionator:Hide()
        end
        if db.forSale and hasPrices then
            controls.saleMin.Load(); controls.saleMin:Show(); controls.saleMin.indent = 24
            list[#list + 1] = controls.saleMin
        else
            controls.saleMin:Hide()
        end
        if hasPrices then
            controls.resaleCheck:Load(); controls.resaleCheck:Show(); controls.resaleCheck.indent = 24
            list[#list + 1] = controls.resaleCheck
        else
            controls.resaleCheck:Hide()
        end

        -- The reopen key, under "Controller" when you play with one
        local onPad = ns.Gamepad and ns.Gamepad.InUse()
        self.keyHeader:SetText(T(onPad and "Controller" or "Shortcut"))
        -- Always there, whatever else is open: the one place to change your reopen button
        self.keyHeader:Show()
        controls.key:Show()
        controls.keyClear:SetShown(ns.Gamepad and ns.Gamepad.CurrentKey() ~= nil)
        list[#list + 1] = self.keyHeader
        list[#list + 1] = controls.key
        Stack(list, self, RIGHT_X, TOP_Y, 1, RIGHT_WIDTH)
        ns.SettingsLayout.rightList = list
    end

    ns.SettingsLayout.OpenPicks = function() watchOpen, advOpen = true, false; panel:Refresh() end   -- (tests)
    ns.SettingsLayout.SetOpen = function(watch, adv) watchOpen, advOpen = watch, adv; panel:Refresh() end
    panel:SetScript("OnShow", function(self) self:Refresh() end)
    ns.panel = panel

    if Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory then
        local category = Settings.RegisterCanvasLayoutCategory(panel, panel.name)
        Settings.RegisterAddOnCategory(category)
        ns.settingsCategory = category
    elseif InterfaceOptions_AddCategory then
        InterfaceOptions_AddCategory(panel)
    end
end

-- Open the game's settings on our page. The game has changed how this works over time, so it
-- tries each way it offers, and remembers what happened for /omt debug and bug reports.
local function OurCategoryShown()
    local panelShown = SettingsPanel and SettingsPanel.IsShown and SettingsPanel:IsShown()
    local current = SettingsPanel and SettingsPanel.GetCurrentCategory and SettingsPanel:GetCurrentCategory()
    return panelShown and current ~= nil and current == ns.settingsCategory, current
end

function ns.OpenSettings()
    if InCombatLockdown and InCombatLockdown() then
        ns.Print(T("settings open after the fight."))
        return
    end
    local cat = ns.settingsCategory
    if cat and Settings then
        local id = cat.GetID and cat:GetID() or cat.ID
        local tried = {}
        local function Try(name, fn, ...)
            local ok = pcall(fn, ...)
            tried[#tried + 1] = name .. (ok and "" or " (failed)")
            return ok
        end
        if C_SettingsUtil and C_SettingsUtil.OpenSettingsPanel then
            Try("OpenSettingsPanel", C_SettingsUtil.OpenSettingsPanel, id)
        end
        if Settings.OpenToCategory then Try("OpenToCategory", Settings.OpenToCategory, id) end
        local function Settle()
            if OurCategoryShown() then return end
            if SettingsPanel and SettingsPanel.SelectCategory then
                Try("SelectCategory", SettingsPanel.SelectCategory, SettingsPanel, cat, true)
            end
            if not OurCategoryShown() and Settings.OpenToCategory then
                Try("OpenToCategory again", Settings.OpenToCategory, id)
            end
        end
        local function Note()
            local ours, current = OurCategoryShown()
            ns.lastSettingsOpen = string.format("id %s (%s): %s, landed on %s", tostring(id), type(id),
                table.concat(tried, ", "), ours and "our page" or tostring(current and (current.GetName and current:GetName() or current.name) or "?"))
        end
        -- The window builds itself as it opens: settle on our page once it's up
        if C_Timer and C_Timer.After then
            C_Timer.After(0, function() Settle(); C_Timer.After(0.2, function() Settle(); Note() end) end)
        else
            Settle(); Note()
        end
    elseif InterfaceOptionsFrame_OpenToCategory and panel then
        InterfaceOptionsFrame_OpenToCategory(panel)
        InterfaceOptionsFrame_OpenToCategory(panel)
    end
end

---------------------------------------------------------------------------
-- Minimap button (LibDBIcon, so minimap button collectors like Leatrix can gather it)
---------------------------------------------------------------------------

local LDB = LibStub and LibStub("LibDataBroker-1.1", true)
local DBIcon = LibStub and LibStub("LibDBIcon-1.0", true)
local registered = false

local function BuildMinimap()
    if not (LDB and DBIcon) then return end
    local launcher = LDB:NewDataObject("OneMoreThing", {
        type = "launcher",
        label = "One More Thing",
        icon = ns.ICON,
        OnClick = function(_, button)
            if button == "RightButton" then ns.OpenSettings() else ns.Check(true) end
        end,
        OnTooltipShow = function(tip)
            tip:AddLine("One More Thing")
            tip:AddLine(T("Left-click: show what's here"), 1, 1, 1)
            tip:AddLine(T("Right-click: settings"), 1, 1, 1)
        end,
    })
    if launcher then
        DBIcon:Register("OneMoreThing", launcher, ns.db.minimap)
        registered = true
    end
end

function ns.UpdateMinimap()
    if not (registered and DBIcon) then return end
    if ns.db.minimap.hide then DBIcon:Hide("OneMoreThing") else DBIcon:Show("OneMoreThing") end
end

function ns.OnReady()
    BuildPanel()
    BuildMinimap()
    ns.UpdateMinimap()
end
