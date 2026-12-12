-- Settings page (Options > AddOns > One More Thing) and the minimap button.

local ADDON, ns = ...

ns.ICON = "Interface\\AddOns\\OneMoreThing\\Media\\Icon"

---------------------------------------------------------------------------
-- Small controls
---------------------------------------------------------------------------

local function Checkbox(parent, label, tip, get, set)
    local box = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    box:SetSize(26, 26)
    box.label = box:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    box.label:SetPoint("LEFT", box, "RIGHT", 2, 1)
    box.label:SetText(label)
    if type(box.Text) == "table" and box.Text.SetText then box.Text:SetText("") end
    if type(box.text) == "table" and box.text.SetText then box.text:SetText("") end
    box:SetScript("OnClick", function(self)
        set(self:GetChecked() and true or false)
        if parent.Refresh then parent:Refresh() end
    end)
    if tip then
        box:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(label, 1, 1, 1)
            GameTooltip:AddLine(tip, 0.8, 0.8, 0.8, true)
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
local function Stepper(parent, label, minValue, maxValue, step, get, set, format)
    local row = CreateFrame("Frame", nil, parent)
    row:SetSize(LABEL_WIDTH + 110, 26)
    row.label = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    row.label:SetPoint("LEFT", 4, 0)
    row.label:SetWidth(LABEL_WIDTH)
    row.label:SetJustifyH("LEFT")
    row.label:SetWordWrap(false)
    row.label:SetText(label)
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
    fs:SetText(text)
    return fs
end

-- Right column start. The settings canvas is about 660 wide, so the column plus
-- its 180-wide buttons must end before that (Forever drew 500 + 180 past the edge).
local RIGHT_X = 450

local function Button(parent, text, width, onClick)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width or 180, 22)
    b:SetText(text)
    b:SetScript("OnClick", onClick)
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

local function Stack(list, anchor, x, y, gap)
    local previous
    for _, control in ipairs(list) do
        control:ClearAllPoints()
        if previous then
            local space = type(control.gap) == "number" and control.gap or gap or 4
            control:SetPoint("TOPLEFT", previous, "BOTTOMLEFT", 0, -space)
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
    sub:SetText("Pops up when you arrive somewhere with something for you.  v" .. ns.VERSION)

    -- Left column: when and what
    local when = Header(panel, "When to show it")
    when.gap = 4
    controls.autoShow = Checkbox(panel, "Show the card when I arrive near recipes",
        "Walking, flying, a portal or your hearthstone: when you get near a vendor or trainer with something for you.",
        function() return db.autoShow end, function(v) db.autoShow = v end)
    controls.autoShowSoon = Checkbox(panel, "Also when only \"coming soon\" recipes are there",
        "Normally the card waits until something is ready to learn now.",
        function() return db.autoShowSoon end, function(v) db.autoShowSoon = v end)
    controls.sound = Checkbox(panel, "Play a soft ping when it pops up",
        nil, function() return db.sound end, function(v) db.sound = v end)
    controls.autoShowGray = Checkbox(panel, "...even for recipes with no skill-up",
        "Gray recipes still show on the card; this lets them pop it up by themselves too.",
        function() return db.autoShowGray end, function(v) db.autoShowGray = v end)
    controls.soundPinned = Checkbox(panel, "...only for starred recipes",
        "Star a recipe on the card to put it first. With this on, only starred recipes ping.",
        function() return db.soundPinnedOnly end, function(v) db.soundPinnedOnly = v end)
    controls.keepPill = Checkbox(panel, "Keep a small reminder after the card closes",
        "The little \"One more thing\" bar stays until you move on. Right-click it to dismiss.",
        function() return db.keepPill end, function(v) db.keepPill = v end)
    controls.hideInCombat = Checkbox(panel, "Tuck it away when a fight starts",
        nil, function() return db.hideInCombat end, function(v) db.hideInCombat = v end)
    controls.collapse = Stepper(panel, "Shrink the card after (seconds)", 0, 120, 5,
        function() return db.collapseAfter end, function(v) db.collapseAfter = v end,
        function(v) return v == 0 and "never" or tostring(v) end)

    local what = Header(panel, "What to list")
    what.gap = 18
    controls.vendors = Checkbox(panel, "Recipes sold by vendors",
        nil, function() return db.includeVendors end, function(v) db.includeVendors = v end)
    controls.trainers = Checkbox(panel, "Recipes taught by trainers",
        nil, function() return db.includeTrainers end, function(v) db.includeTrainers = v end)
    controls.drops = Checkbox(panel, "Recipes that drop from mobs around me",
        "Out in the world: mobs nearby that drop a recipe you can use, with the drop chance. Handy if you want to stay and farm.",
        function() return db.includeDrops end, function(v) db.includeDrops = v end)
    controls.alts = Checkbox(panel, "Recipes my other characters could use",
        "Log in once on each character so I know their professions and recipes. Then you'll see what to buy and mail them.",
        function() return db.altRecipes end, function(v) db.altRecipes = v end)
    controls.showSoon = Checkbox(panel, "Show \"Coming soon\" recipes",
        "Recipes that need a little more skill, with how many points to go.",
        function() return db.showSoon end, function(v) db.showSoon = v end)
    controls.soon = Stepper(panel, "      How many skill points ahead", 5, 50, 5,
        function() return db.soonWindow end, function(v) db.soonWindow = v end)
    controls.showLow = Checkbox(panel, "Include recipes far below my skill",
        "Older, cheaper recipes: handy for offering more enchants or crafts to other players.",
        function() return db.lowWindow < 0 end,
        function(v) db.lowWindow = v and -1 or (db.lastLowWindow or 25) end)
    controls.low = Stepper(panel, "      Otherwise, how far below my skill", 5, 150, 5,
        function() return db.lowWindow < 0 and (db.lastLowWindow or 25) or db.lowWindow end,
        function(v) db.lastLowWindow = v; if db.lowWindow >= 0 then db.lowWindow = v end end)

    local left = { when, controls.autoShow, controls.autoShowSoon, controls.autoShowGray, controls.sound, controls.soundPinned, controls.keepPill, controls.hideInCombat,
        controls.collapse, what, controls.vendors, controls.trainers, controls.drops, controls.alts, controls.showSoon, controls.soon,
        controls.showLow, controls.low }
    Stack(left, panel, 16, -72, 1)

    -- Right column: professions, minimap, actions
    local profHeader = Header(panel, "Professions")
    profHeader:SetPoint("TOPLEFT", panel, "TOPLEFT", RIGHT_X, -72)
    panel.profHeader = profHeader

    local extra = Header(panel, "Other")
    controls.minimap = Checkbox(panel, "Minimap button",
        "Left-click: show what's here.  Right-click: these settings.",
        function() return not db.minimap.hide end,
        function(v) db.minimap.hide = not v; ns.UpdateMinimap() end)
    controls.welcome = Button(panel, "Getting started", 180, function() ns.ShowWelcome() end)
    controls.welcome.gap = 10
    controls.preview = Button(panel, "Preview the card", 180, function() ns.ShowDemo() end)
    controls.preview.gap = 6
    controls.unhide = Button(panel, "Show hidden recipes again", 180, function()
        wipe(db.ignored)
        ns.Print("hidden recipes are back.")
    end)
    controls.bug = Button(panel, "Report a bug", 180, function() ns.ShowBugReport() end)
    controls.bug.gap = 6
    controls.forget = Button(panel, "Forget vendors I opened", 180, function()
        wipe(db.vendors); wipe(db.trainers)
        ns.Print("forgot the vendors and trainers you opened. The built-in list is still there.")
    end)
    -- The key or controller button that reopens the card, set right here
    controls.key = Button(panel, "Reopen key: none", 180, function(self)
        self:SetText("Press a key or button...")
        ns.Gamepad.CaptureKey(function() panel:Refresh() end)
    end)
    controls.key:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    controls.key:SetScript("OnClick", function(self, button)
        if button == "RightButton" then
            ns.Gamepad.ClearKey()
            panel:Refresh()
            return
        end
        self:SetText("Press a key or button...")
        ns.Gamepad.CaptureKey(function() panel:Refresh() end)
    end)
    controls.key:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Reopen the card", 1, 1, 1)
        GameTooltip:AddLine("Click, then press any key or controller button. It shows or hides the card from anywhere. Right-click to clear it.", 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end)
    controls.key:SetScript("OnLeave", GameTooltip_Hide)
    controls.key.Load = function(self)
        local key = ns.Gamepad and ns.Gamepad.CurrentKey()
        self:SetText("Reopen key: " .. (key or "none"))
    end
    controls.key.gap = 10
    controls.ranks = Checkbox(panel, "Trainers who can raise my skill cap",
        "When you're close to your skill cap and a trainer here teaches the next rank (Journeyman, Expert, Artisan). Also tells you once about a free profession you don't have (Cooking, First Aid, Fishing don't use a profession slot).",
        function() return db.trainRanks end, function(v) db.trainRanks = v end)
    panel.rightBottom = { extra, controls.ranks, controls.minimap, controls.key, controls.welcome, controls.preview, controls.unhide, controls.forget, controls.bug }

    -- Credits (foreverdb.net asks for this line wherever its data is used)
    local credits = panel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    credits:SetPoint("BOTTOMLEFT", 16, 12)
    credits:SetJustifyH("LEFT")
    credits:SetText("Built-in data: the ForeverDB addon by Fatedfr. Forever's new trainer recipes:"
        .. " Data from ForeverDB.net (foreverdb.net), via RecipeFinder by quaantax.")

    function panel:Refresh()
        for _, c in pairs(controls) do if c.Load then c:Load() end end
        controls.soon:SetEnabledState(db.showSoon)
        controls.low:SetEnabledState(db.lowWindow >= 0)
        controls.autoShowSoon:SetEnabled(db.autoShow and db.showSoon)
        controls.sound:SetEnabled(db.autoShow)
        controls.autoShowGray:SetEnabled(db.autoShow)
        controls.soundPinned:SetEnabled(db.autoShow and db.sound)
        -- Profession boxes, for the professions you have
        local profs = ns.Professions()
        local names = {}
        for name in pairs(profs) do names[#names + 1] = name end
        table.sort(names)
        for _, box in ipairs(profBoxes) do box:Hide() end
        local list = { self.profHeader }
        for i, name in ipairs(names) do
            local box = profBoxes[i]
            if not box then
                box = Checkbox(self, name, nil, function() return true end, function() end)
                profBoxes[i] = box
            end
            box.label:SetText(string.format("%s  |cff9d9d9d%d|r%s", name, profs[name].rank,
                (ns.me.knownProf[name] or ns.NO_WINDOW[name]) and "" or "  |cffffb347(open its window once)|r"))
            box.label:SetWidth(170)
            box.label:SetJustifyH("LEFT")
            box:SetScript("OnClick", function(b) db.profOff[name] = not b:GetChecked() or nil end)
            box:SetChecked(not db.profOff[name])
            box:Show()
            list[#list + 1] = box
        end
        -- Professions none of your characters has: watch them anyway (planning an alt)
        for _, box in ipairs(watchBoxes) do box:Hide() end
        local n = 0
        for _, name in ipairs(WATCHABLE) do
            if not profs[name] and not ns.AnyCharacterHas(name) then
                n = n + 1
                local box = watchBoxes[n]
                if not box then
                    box = Checkbox(self, name, "None of your characters has this profession. Watch it anyway, for an alt you're planning or recipes to resell.",
                        function() return true end, function() end)
                    watchBoxes[n] = box
                end
                if n == 1 then
                    watchHeader = watchHeader or Header(self, "Also watch")
                    watchHeader.gap = 12
                    watchHeader:Show()
                    list[#list + 1] = watchHeader
                end
                box.label:SetText(name)
                box.label:SetWidth(170)
                box.label:SetJustifyH("LEFT")
                box:SetScript("OnClick", function(b) db.watchProfs[name] = b:GetChecked() or nil end)
                box:SetChecked(db.watchProfs[name] and true or false)
                box:Show()
                list[#list + 1] = box
            end
        end
        if n == 0 and watchHeader then watchHeader:Hide() end
        local after = self.rightBottom[1]
        after.gap = 18
        for _, c in ipairs(self.rightBottom) do list[#list + 1] = c end
        Stack(list, self, RIGHT_X, -72, 1)
    end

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

function ns.OpenSettings()
    if InCombatLockdown and InCombatLockdown() then
        ns.Print("settings open after the fight.")
        return
    end
    if Settings and Settings.OpenToCategory and ns.settingsCategory then
        local id = ns.settingsCategory.GetID and ns.settingsCategory:GetID() or ns.settingsCategory.ID
        Settings.OpenToCategory(id)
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
            tip:AddLine("Left-click: show what's here", 1, 1, 1)
            tip:AddLine("Right-click: settings", 1, 1, 1)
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
