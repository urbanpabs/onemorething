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

-- Every on/off setting is a switch (issue #103, Paula, Dec 21: "no one is reading that so it has
-- to be intuitive"): a game icon, one to three words, and a switch at the end of the row. Click
-- anywhere on the row to flip it. The longer explanation is in its tooltip.
local SWITCH_W, SWITCH_H, ICON = 38, 20, 18
local ROW_MAX = 420   -- on a wide page the switch stays near its words
-- One control column (issue #213, Paula, Jan 1: "the form factor for all the slides are off"):
-- every switch and stepper's control fills the same column, SWITCH_W wide at the row's right end
-- (a stepper's - and + are as wide together as a switch, its value just left of them), on every
-- section. A sub-option indents only its icon and words (SUB), with a thin line back to its
-- parent, and dims when its parent is off; its control stays in the column.
local STEP_GAP, STEP_VALUE = 2, 60   -- (room for "9 gold 90 silver" in coins)
local STEP_BTN = (SWITCH_W - STEP_GAP) / 2
-- A setting that does nothing right now (what it needs is off): still there, clearly asleep, in
-- gray and faint, where a switch that is merely off keeps its white words at 0.6
local DIM = 0.3
local DIM_TEXT = { 0.55, 0.55, 0.55 }
local WHITE, GOLD = { 1, 1, 1 }, { 1, 0.82, 0 }
local function TextColor(fs, c) if fs.SetTextColor then fs:SetTextColor(c[1], c[2], c[3]) end end
-- In WoW Forever's own colors (Paula, Dec 22): on is the game's gold, off a dark leather brown,
-- and the knob is parchment.
local ON_COLOR, OFF_COLOR = { 1.00, 0.78, 0.10 }, { 0.27, 0.22, 0.15 }
local KNOB_ON, KNOB_OFF = { 1.00, 0.97, 0.86 }, { 0.72, 0.68, 0.60 }
-- A rounded switch, like the ones on phones and the web (Paula, Dec 22): a pill-shaped track
-- (a round cap at each end of a bar) and a round white knob with a soft shadow. The round
-- pieces are the game's own circle mask, by path; nothing of Blizzard's is shipped.
local DISC = "Interface\\CHARACTERFRAME\\TempPortraitAlphaMask"
local BAR = "Interface\\Buttons\\WHITE8X8"

local function Paint(box)
    local on, enabled = box:GetChecked() and true or false, box.enabled ~= false
    local c = on and ON_COLOR or OFF_COLOR
    for _, t in ipairs(box.trackParts) do t:SetVertexColor(c[1], c[2], c[3], enabled and 1 or DIM) end
    box.knob:ClearAllPoints()
    box.knob:SetPoint("CENTER", box.track, on and "RIGHT" or "LEFT", on and -SWITCH_H / 2 or SWITCH_H / 2, 0)
    box.on = on
    local k = on and KNOB_ON or KNOB_OFF
    box.knob:SetVertexColor(k[1], k[2], k[3], 1)
    box.knob:SetAlpha(enabled and 1 or 0.5)
    box.shadow:SetAlpha(enabled and 0.35 or 0.15)
    box.label:SetAlpha(not enabled and DIM or on and 1 or 0.6)
    TextColor(box.label, enabled and WHITE or DIM_TEXT)
    if box.icon then box.icon:SetAlpha(not enabled and DIM or on and 1 or 0.45) end
end

local function Checkbox(parent, label, tip, get, set, icon)
    local box = CreateFrame("CheckButton", nil, parent)
    box:SetSize(ROW_MAX, 24)
    box.isSwitch = true
    if icon then
        box.icon = box:CreateTexture(nil, "ARTWORK")
        box.icon:SetSize(ICON, ICON)
        box.icon:SetPoint("LEFT", 2, 0)
        box.icon:SetTexture(icon)
        box.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    end
    box.label = box:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    box.label:SetPoint("LEFT", box, "LEFT", ICON + 8, 0)
    box.label:SetJustifyH("LEFT")
    if label ~= "" then Word(box.label, label) end
    box.key = label
    -- the track: an invisible frame for its size, a bar between two round caps
    box.track = CreateFrame("Frame", nil, box)
    box.track:SetSize(SWITCH_W, SWITCH_H)
    box.track:SetPoint("RIGHT", box, "RIGHT", -2, 0)   -- (the control column, issue #213)
    local function Piece(tex, w, layer)
        local t = box.track:CreateTexture(nil, layer or "ARTWORK")
        t:SetTexture(tex)
        t:SetSize(w, SWITCH_H)
        return t
    end
    local capL, capR = Piece(DISC, SWITCH_H), Piece(DISC, SWITCH_H)
    capL:SetPoint("LEFT", box.track, "LEFT")
    capR:SetPoint("RIGHT", box.track, "RIGHT")
    local mid = Piece(BAR, SWITCH_W - SWITCH_H)
    mid:SetPoint("CENTER", box.track, "CENTER")
    box.trackParts = { capL, mid, capR }
    -- the knob: a white disc on a slightly bigger, see-through dark one
    box.shadow = box.track:CreateTexture(nil, "OVERLAY", nil, 1)
    box.shadow:SetTexture(DISC)
    box.shadow:SetSize(SWITCH_H - 2, SWITCH_H - 2)
    box.shadow:SetVertexColor(0, 0, 0, 1)
    box.knob = box.track:CreateTexture(nil, "OVERLAY", nil, 2)
    box.knob:SetTexture(DISC)
    box.knob:SetSize(SWITCH_H - 4, SWITCH_H - 4)
    box.knob:SetVertexColor(1, 1, 1, 1)
    box.shadow:SetPoint("CENTER", box.knob, "CENTER", 0, -1)
    box.highlight = box:CreateTexture(nil, "HIGHLIGHT")
    box.highlight:SetAllPoints()
    box.highlight:SetColorTexture(1, 1, 1, 0.06)
    local rawSet, rawEnabled = box.SetChecked, box.SetEnabled
    box.SetChecked = function(self, v) rawSet(self, v); Paint(self) end
    box.SetEnabled = function(self, v) rawEnabled(self, v); self.enabled = v and true or false; Paint(self) end
    box:SetScript("OnClick", function(self)
        Paint(self)
        set(self:GetChecked() and true or false)
        if parent.Refresh then parent:Refresh() end
        CardFollows()
    end)
    box:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(T(self.key ~= "" and self.key or (self.label:GetText() or "")), 1, 1, 1)
        if self.tip then GameTooltip:AddLine(T(self.tip), 0.8, 0.8, 0.8, true) end
        if self.why then GameTooltip:AddLine(self.why, 1, 0.6, 0.25, true) end   -- (asleep: what wakes it, issue #213)
        GameTooltip:Show()
    end)
    box:SetScript("OnLeave", GameTooltip_Hide)
    box.tip = tip
    box.Load = function(self) self:SetChecked(get() and true or false) end
    Paint(box)
    return box
end

-- Short words and a game icon on a switch: what was its label becomes its tooltip's text when
-- it had no other (issue #103)
local function Dress(box, short, icon)
    if not box.tip and box.key ~= "" then box.tip = box.key end
    for _, w in ipairs(words) do if w[1] == box.label then w[2] = short end end
    box.key = short
    box.label:SetText(T(short))
    if icon and not box.icon then
        box.icon = box:CreateTexture(nil, "ARTWORK")
        box.icon:SetSize(ICON, ICON)
        box.icon:SetPoint("LEFT", 2, 0)
        box.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    end
    if icon then box.iconPath = "Interface\\Icons\\" .. icon; box.icon:SetTexture(box.iconPath) end
    Paint(box)
    return box
end

-- A number with - and + buttons (simpler and sturdier than a slider), in the same column as the
-- switches (issue #213): an icon and a few words on the left, a compact minus, value and plus at
-- the column. The longer words are its tooltip.
local function Stepper(parent, label, minValue, maxValue, step, get, set, format, icon, tip)
    local row = CreateFrame("Frame", nil, parent)
    row:SetSize(ROW_MAX, 24)
    row.isStepper = true
    row.key, row.tip = label, tip
    if icon then
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(ICON, ICON)
        row.icon:SetPoint("LEFT", 2, 0)
        row.iconPath = "Interface\\Icons\\" .. icon
        row.icon:SetTexture(row.iconPath)
        row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    end
    row.label = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    row.label:SetPoint("LEFT", row, "LEFT", ICON + 8, 0)
    row.label:SetJustifyH("LEFT")
    row.label:SetWordWrap(false)
    Word(row.label, label)
    row.minus = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
    row.minus:SetSize(STEP_BTN, 20)
    row.minus:SetText("-")
    row.minus:SetPoint("LEFT", row, "RIGHT", -2 - SWITCH_W, 0)
    row.plus = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
    row.plus:SetSize(STEP_BTN, 20)
    row.plus:SetText("+")
    row.plus:SetPoint("LEFT", row.minus, "RIGHT", STEP_GAP, 0)
    row.value = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    row.value:SetWidth(STEP_VALUE)
    row.value:SetJustifyH("RIGHT")
    row.value:SetPoint("RIGHT", row.minus, "LEFT", -4, 0)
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
    row:EnableMouse(true)
    row:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(T(self.key), 1, 1, 1)
        if self.tip then GameTooltip:AddLine(T(self.tip), 0.8, 0.8, 0.8, true) end
        if self.why then GameTooltip:AddLine(self.why, 1, 0.6, 0.25, true) end
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", GameTooltip_Hide)
    row.Load = Show
    row.SetEnabledState = function(self, on)
        self.minus:SetEnabled(on); self.plus:SetEnabled(on)
        local a = on and 1 or DIM
        self.label:SetAlpha(a); self.value:SetAlpha(a); self.minus:SetAlpha(a); self.plus:SetAlpha(a)
        TextColor(self.label, on and WHITE or DIM_TEXT); TextColor(self.value, on and GOLD or DIM_TEXT)
        if self.icon then self.icon:SetAlpha(a) end
    end
    return row
end

local function Header(parent, text)
    local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    Word(fs, text)
    return fs
end

-- The page takes its size from the canvas the game gives it (issue #85: it assumed about 660
-- wide and ran past the edge of Paula's narrower one). These are only the fallback for before
-- the game has sized it; the tests run every section at several real sizes.
local DEFAULT_W, DEFAULT_H = 680, 600
local LEFT_X = 16
-- Where a section's options start, below the title row, the section icons and the section's
-- own title and line
local ROW_Y, SECTION_Y, CONTENT_Y = -52, -112, -152
ns.SettingsLayout = { pageWidth = DEFAULT_W, pageHeight = DEFAULT_H, contentTop = -CONTENT_Y }

local function Button(parent, text, width, onClick)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width or 180, 22)
    if text ~= "" then Word(b, text) end
    if onClick then b:SetScript("OnClick", onClick) end
    return b
end

-- The six sections (issue #85, Paula: "let's not throw walls of text at people, navigation to be
-- intuitive"). One shows at a time: its title, a one-line question, then its options. Every
-- setting lives in exactly one (the tests check it); there is no "More options". tip: what it
-- changes on the card, for its tooltip.
local SECTIONS = {
    { key = "popups", name = "Alerts", line = "When it pops up", icon = "Interface\\Icons\\INV_Misc_Horn_01",
        tip = "When the card pops up by itself.",
        controls = { "autoShow", "hideInCombat", "autoShowSoon", "autoShowGray",
            "keepPill", "collapse", "key", "keyClear", "minimap", "chatNotes", "lookNew", "lookSell" } },
    { key = "recipes", name = "Recipes", line = "What it tracks", icon = "Interface\\Icons\\INV_Scroll_03",
        tip = "Which recipes and trainers make it onto the card.",
        controls = { "vendors", "trainers", "drops", "zoneDrops", "ranks", "only", "showSoon", "soon", "soonSuffix", "showLow", "low",
            "unhide", "forget" } },
    { key = "characters", name = "Alts", line = "Whose recipes", portrait = true,
        tip = "Whose recipes the card lists: yours, your other characters' and a new character's.",
        controls = { "profHeader", "alts", "buyAhead", "laterAhead", "forNew", "watchToggle" }, settings = { "profOff", "watchProfs" } },
    { key = "selling", name = "Auctions", line = "Make gold", cardIcon = "sale",   -- (the card's coins)
        tip = "Auction prices on the card's rows, and its Selling tab.",
        controls = { "margin", "forSale", "needsAuctionator", "saleMin", "resaleCheck", "resaleProven" } },
    { key = "look", name = "Interface", line = "How it looks", icon = "Interface\\Icons\\INV_Misc_Spyglass_02",
        tip = "How the card, its rows and their tooltips look.",
        controls = { "cardTabs", "compact", "openAll", "style", "collection", "makes", "compare", "foodFor", "liveFace", "rowMenu", "uncollected", "lookVendor", "calmCount", "english" } },
    { key = "sound", name = "Sound", line = "What you hear", icon = "Interface\\Icons\\INV_Misc_Bell_01",
        tip = "The sound when the card pops up.",
        controls = { "sound", "soundPinned" } },
    { key = "help", name = "Help", line = "Getting started, a bug, credits", icon = "Interface\\Icons\\INV_Misc_Note_01",
        tip = "Getting started, reporting a bug, and where the data comes from.",
        controls = { "welcome", "bug", "whatsNewOpen", "whatsNew", "subtitle", "credits", "credits2" } },
}
ns.SETTINGS_SECTIONS = SECTIONS
-- The section you last opened, for this session; the page opens on Pop-ups the first time
local section = "popups"

---------------------------------------------------------------------------
-- Short words a player already knows, and a game icon (issue #103). The longer words are
-- each switch's tooltip.
local SHORT = {
    { "autoShow", "On arrival", "INV_Misc_Map_01" },
    { "hideInCombat", "Hide in combat", "Ability_DualWield" },
    { "autoShowSoon", "Upcoming recipes", "INV_Misc_PocketWatch_01" },
    { "autoShowGray", "Grays too", "INV_Scroll_03" },
    { "keepPill", "Minimize on close", "INV_Misc_Note_02" },
    { "minimap", "Minimap button", "INV_Misc_Spyglass_01" },
    { "chatNotes", "Chat notes", "INV_Letter_15" },
    { "lookNew", "Transmog: new looks", "INV_Chest_Cloth_21" },
    { "lookSell", "Transmog: before selling", "INV_Misc_Coin_03" },
    { "openAll", "Show all", "INV_Scroll_02" },
    { "vendors", "Vendors", "INV_Misc_Coin_01" },
    { "trainers", "Trainers", "INV_Misc_Book_09" },
    { "drops", "Mob drops", "INV_Misc_Bag_10" },
    { "zoneDrops", "Zone-wide drops", "INV_Misc_Map02" },
    { "ranks", "Next rank", "INV_Scroll_04" },
    { "only", "Limited supply", "INV_Misc_Gem_Pearl_04" },
    { "showSoon", "Coming soon", "INV_Misc_PocketWatch_02" },
    { "showLow", "Gray recipes", "INV_Scroll_03" },
    { "alts", "Alts", "INV_Misc_GroupNeedMore" },
    { "buyAhead", "Buy ahead", "INV_Misc_Coin_01" },
    { "forNew", "New character", "Spell_ChargePositive" },
    { "margin", "Flip profit", "INV_Misc_Coin_02" },
    { "forSale", "Worth selling", "INV_Misc_Bag_11" },
    { "resaleCheck", "Price check", "INV_Misc_Spyglass_02" },
    { "resaleProven", "Proven sellers", "Spell_Holy_SealOfWisdom" },
    { "cardTabs", "Tabs", "INV_Misc_Note_04" },
    { "compact", "Compact", "INV_Misc_Bag_08" },
    { "style", "Gold trim", "INV_Misc_Gem_Diamond_01" },
    { "collection", "Collection bars", "INV_Misc_Book_08" },
    { "makes", "Crafted item", "INV_Misc_Food_15" },
    { "compare", "Compare gear", "INV_Chest_Cloth_17" },
    { "foodFor", "Buff food", "INV_Misc_Food_15" },
    { "liveFace", "Your face", "Achievement_Character_Human_Female" },
    { "rowMenu", "Row menu", "INV_Misc_Note_02" },
    { "uncollected", "Unlearned", "INV_Misc_Book_11" },
    { "lookVendor", "Transmog: vendor looks", "INV_Chest_Cloth_21" },
    { "calmCount", "Calm counts", "INV_Misc_PocketWatch_01" },
    { "english", "English", "INV_Letter_01" },
    { "sound", "Sound", "INV_Misc_Bell_01" },
    { "soundPinned", "Favorites only", "Spell_ChargePositive" },
    { "whatsNew", "Update notes", "INV_Scroll_05" },
}

-- The setting a line of text names, by its short words as the game shows them (issue #174:
-- What's new's "Show me"): whole words only, the longest name first, the title before the
-- sentence. Returns { key, name, icon, section }, or nil.
local function Named(text, name)
    local from = 1
    while true do
        local a, b = text:find(name, from, true)
        if not a then return false end
        local before, after = text:sub(a - 1, a - 1), text:sub(b + 1, b + 1)
        if not before:match("[%w']") and not after:match("[%w']") then return true end
        from = a + 1
    end
end
function ns.SettingFor(title, text)
    for _, where in ipairs({ title or "", text or "" }) do
        local best
        for _, d in ipairs(SHORT) do
            if (not best or #d[2] > #best[2]) and Named(where, d[2]) then best = d end
        end
        if best then
            local section
            for _, def in ipairs(SECTIONS) do
                for _, c in ipairs(def.controls) do if c == best[1] then section = def.key end end
            end
            return { key = best[1], name = best[2], icon = "Interface\\Icons\\" .. best[3], section = section }
        end
    end
    return nil
end

---------------------------------------------------------------------------
-- The page
---------------------------------------------------------------------------

local panel
ns.MemFrames("settings page", function() return panel end)   -- (issue #175, /omt mem)
local controls = {}
local profBoxes = {}
local watchBoxes = {}
local WATCHABLE = { "Alchemy", "Blacksmithing", "Cooking", "Enchanting", "Engineering", "First Aid", "Fishing",
    "Leatherworking", "Tailoring" }

-- Every checkbox's text keeps to its column: one line, cut short with "..." rather than
-- running into the next column or off the page (Cookie, Dec 12: text overlapping and
-- running out of the frame, likely with a bigger font)
local function Indent(control) return type(control.indent) == "number" and control.indent or 0 end
-- A sub-option's thin line back to its parent (issue #213): down from the row above, then across
-- to its icon, under the parent's icon
local function Branch(control, indent)
    if indent <= 0 then if control.branch then control.branch:Hide(); control.branchAcross:Hide() end return end
    if not control.branch then
        control.branch = control:CreateTexture(nil, "ARTWORK")
        control.branch:SetColorTexture(1, 1, 1, 0.22)
        control.branch:SetWidth(1)
        control.branchAcross = control:CreateTexture(nil, "ARTWORK")
        control.branchAcross:SetColorTexture(1, 1, 1, 0.22)
        control.branchAcross:SetHeight(1)
    end
    local x = 2 + ICON / 2
    control.branch:ClearAllPoints()
    control.branch:SetPoint("TOPLEFT", control, "TOPLEFT", x, 3)
    control.branch:SetPoint("BOTTOMLEFT", control, "LEFT", x, 0)
    control.branchAcross:ClearAllPoints()
    control.branchAcross:SetPoint("LEFT", control, "LEFT", x, 0)
    control.branchAcross:SetWidth(indent - x)
    control.branch:Show(); control.branchAcross:Show()
end

-- Every row's text keeps to its column: one line, cut short with "..." rather than running into
-- the control column or off the page (Cookie, Dec 12: text overlapping and running out of the
-- frame, likely with a bigger font). Switches and steppers share one width, so their controls
-- line up (issue #213); a sub-option's indent moves its icon and words, never its control.
local function FitLabels(list, columnWidth)
    for _, control in ipairs(list) do
        if type(control.label) == "table" and not control.autoLabel then
            local indent = Indent(control)
            if control.isSwitch or control.isStepper then
                local w = math.min(ROW_MAX, columnWidth)
                control:SetWidth(w)
                if control.icon then
                    control.icon:ClearAllPoints()
                    control.icon:SetPoint("LEFT", control, "LEFT", 2 + indent, 0)
                end
                control.label:ClearAllPoints()
                control.label:SetPoint("LEFT", control, "LEFT", ICON + 8 + indent, 0)
                -- a stepper's value sits left of the column, so its words stop before it
                local controlW = 2 + SWITCH_W + (control.isStepper and 4 + STEP_VALUE or 0) + 6
                control.label:SetWidth(w - (ICON + 8 + indent) - controlW)
                Branch(control, indent)
            else
                control.label:SetWidth(columnWidth - indent - 30)
            end
            control.label:SetJustifyH("LEFT")
            control.label:SetWordWrap(false)
        end
    end
end
ns.SettingsFitLabels = FitLabels

-- Where a row's frame starts: switches and steppers always at the left edge (their indent is
-- inside the row), buttons and notes moved by their indent
local function FrameIndent(control)
    if control.isSwitch or control.isStepper then return 0 end
    return Indent(control)
end

local function Stack(list, anchor, x, y, gap, columnWidth)
    if columnWidth then FitLabels(list, columnWidth) end
    local previous
    for _, control in ipairs(list) do
        control:ClearAllPoints()
        if previous then
            local space = type(control.gap) == "number" and control.gap or gap or 4
            control:SetPoint("TOPLEFT", previous, "BOTTOMLEFT", FrameIndent(control) - FrameIndent(previous), -space)
        else
            control:SetPoint("TOPLEFT", anchor, "TOPLEFT", x + FrameIndent(control), y)
        end
        previous = control
    end
end

-- What a control saves, so the tests can check every saved setting has a place on the page
local function Saves(control, ...)
    control.settings = { ... }
    return control
end

-- A setting that does nothing right now, dimmed (never hidden), and why: its tooltip names what
-- to turn on (issue #213). why is already in the player's language.
local function Sleep(control, awake, why)
    awake = awake and true or false
    if control.isStepper then control:SetEnabledState(awake) else control:SetEnabled(awake) end
    control.why = (not awake) and why or nil
end
-- "Turn on Alts to use this." / "Turn off Gray recipes to use this.", with the switches' short
-- words as the page shows them
local function Wake(how, join, ...)
    local names = {}
    for i = 1, select("#", ...) do names[#names + 1] = T((select(i, ...))) end
    local list = table.concat(names, join and T(join) or ", ")
    return how == "off" and T("Turn off %s to use this.", list) or T("Turn on %s to use this.", list)
end

-- An amount in the game's coins, gold and silver, short enough for a stepper (issue #213: it read
-- "5000c"). Copper is left out: the steps are whole silver.
local COIN = "|TInterface\\MoneyFrame\\UI-%sIcon:0:0:2:0|t"
function ns.CoinText(copper)
    copper = math.floor(tonumber(copper) or 0)
    local gold, silver = math.floor(copper / 10000), math.floor(copper / 100) % 100
    local out = {}
    if gold > 0 then out[#out + 1] = gold .. COIN:format("Gold") end
    if silver > 0 or gold == 0 then out[#out + 1] = silver .. COIN:format("Silver") end
    return table.concat(out, " ")
end

local function BuildPanel()
    local db = ns.db
    panel = CreateFrame("Frame")
    panel.name = "One More Thing"

    local icon = panel:CreateTexture(nil, "ARTWORK")
    icon:SetSize(32, 32)
    icon:SetPoint("TOPLEFT", 16, -12)
    icon:SetTexture(ns.ICON)

    local title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
    title:SetPoint("LEFT", icon, "RIGHT", 8, 0)
    title:SetText("One More Thing")

    local watchOpen = false

    ---------------------------------------------------------------------------
    -- Pop-ups: when it shows up
    controls.autoShow = Saves(Checkbox(panel, "Pop up when I arrive near something for me",
        "Walking, flying, a portal or your hearthstone: when you get near a vendor, trainer or mob with something for you.",
        function() return db.autoShow end, function(v) db.autoShow = v end), "autoShow")
    controls.sound = Saves(Checkbox(panel, "Play a soft ping",
        nil, function() return db.sound end, function(v) db.sound = v end), "sound")
    controls.soundPinned = Saves(Checkbox(panel, "Ping only for starred",
        "Star a recipe on the card to put it first. With this on, only starred recipes ping.",
        function() return db.soundPinnedOnly end, function(v) db.soundPinnedOnly = v end), "soundPinnedOnly")
    controls.soundPinned.indent = 24
    controls.hideInCombat = Saves(Checkbox(panel, "Tuck it away in a fight",
        nil, function() return db.hideInCombat end, function(v) db.hideInCombat = v end), "hideInCombat")
    controls.autoShowSoon = Saves(Checkbox(panel, "Pop up for coming soon too",
        "Normally the card waits until something is ready to learn now.",
        function() return db.autoShowSoon end, function(v) db.autoShowSoon = v end), "autoShowSoon")
    controls.autoShowGray = Saves(Checkbox(panel, "Pop up for no skill-up",
        "Gray recipes still show on the card; this lets them pop it up by themselves too.",
        function() return db.autoShowGray end, function(v) db.autoShowGray = v end), "autoShowGray")
    controls.keepPill = Saves(Checkbox(panel, "Keep a small reminder",
        "The little \"One more thing\" bar stays until you move on. Right-click it to dismiss.",
        function() return db.keepPill end, function(v) db.keepPill = v end), "keepPill")
    -- (issue #213: its own row; it works with or without the reminder)
    controls.collapse = Saves(Stepper(panel, "Auto-shrink (sec)", 0, 120, 5,
        function() return db.collapseAfter end, function(v) db.collapseAfter = v end,
        function(v) return v == 0 and T("never") or tostring(v) end, "INV_Misc_PocketWatch_01",
        "Seconds before the card shrinks to a small bar. At 0, it never does."), "collapseAfter")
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
    controls.key.indent = 4
    controls.keyClear = Button(panel, "Clear", 62, function()   -- (room for "Löschen", issue #43)
        ns.Gamepad.ClearKey()
        panel:Refresh()
    end)
    controls.keyClear:SetPoint("LEFT", controls.key, "RIGHT", 4, 0)
    controls.key:SetWidth(150)
    controls.minimap = Saves(Checkbox(panel, "Minimap button",
        "Click: your overview.  Right-click: these settings.",
        function() return not db.minimap.hide end,
        function(v) db.minimap.hide = not v; ns.UpdateMinimap() end), "minimap")
    controls.minimap.gap = 6
    controls.chatNotes = Saves(Checkbox(panel, "Notes in the chat",
        "Short notes in your chat window, like a recipe your alt can learn or one on its way by mail. Commands you type always answer.",
        function() return db.chatNotes ~= false end, function(v) db.chatNotes = v end), "chatNotes")
    -- (issue #123) a note on recipe rows whose item has a look you haven't collected
    controls.lookNew = Saves(Checkbox(panel, "New looks on recipes",
        "A \"new look\" note on a recipe whose item has an appearance you haven't collected yet, from any item. Uses Can I Mog It when it's installed.",
        function() return db.lookNew end, function(v) db.lookNew = v end), "lookNew")
    -- (issue #124) before you vendor, mail or disenchant gear with a look you haven't collected
    controls.lookSell = Saves(Checkbox(panel, "Keep looks before I sell",
        "At a vendor, a mailbox or with Disenchant ready: one chat line naming gear in your bags with a look you haven't collected, that this character can wear. Equip it once to keep the look. Needs Chat notes.",
        function() return db.lookSell end, function(v) db.lookSell = v end), "lookSell")

    ---------------------------------------------------------------------------
    -- Recipes: what counts as something for you
    -- (issue #101, Antique_Hedgehog1780: hide trainer recipes, still see vendor ones) one checkbox
    -- per saved setting, so each can be turned off alone
    controls.vendors = Saves(Checkbox(panel, "Vendors",
        "Recipes sold by vendors where you are.",
        function() return db.includeVendors end, function(v) db.includeVendors = v end), "includeVendors")
    controls.trainers = Saves(Checkbox(panel, "Trainers",
        "Recipes taught by trainers where you are. Untick to skip trainer recipes and still see vendor ones.",
        function() return db.includeTrainers end, function(v) db.includeTrainers = v end), "includeTrainers")
    controls.drops = Saves(Checkbox(panel, "Mobs nearby that drop recipes",
        "Out in the world: mobs around you that drop a recipe you can use, with the drop chance.",
        function() return db.includeDrops end, function(v) db.includeDrops = v end), "includeDrops")
    -- (issue #68, Jenology: drops anywhere in the zone, worth a detour to farm)
    controls.zoneDrops = Saves(Checkbox(panel, "...anywhere in the zone",
        "Mobs anywhere in the zone that drop a recipe you can use, under \"Drops in this zone\" on the card, nearest first. They never pop the card up by themselves. Untick for only the mobs around you.",
        function() return db.zoneDrops end, function(v) db.zoneDrops = v end), "zoneDrops")
    controls.zoneDrops.indent = 24
    ns.SettingsLayout.zoneDrops = controls.zoneDrops
    controls.ranks = Saves(Checkbox(panel, "Trainers who can raise my skill cap",
        "Near your skill cap with a trainer here who teaches the next rank. Also tells you once about Cooking, First Aid and Fishing if you don't have them.",
        function() return db.trainRanks end, function(v) db.trainRanks = v end), "trainRanks")
    controls.only = Saves(Checkbox(panel, "Mark recipes only one vendor sells",
        "A small gem on recipes no other vendor on your side sells, in limited stock. They show even before you have the skill, so you can buy them while you're here.",
        function() return db.markOnly end, function(v) db.markOnly = v end), "markOnly")
    controls.showSoon = Saves(Checkbox(panel, "Coming soon, up to",
        "Recipes that need a little more skill, with how many points to go.",
        function() return db.showSoon end, function(v) db.showSoon = v end), "showSoon")
    controls.soon = Saves(Stepper(panel, "Points ahead", 5, 50, 5,
        function() return db.soonWindow end, function(v) db.soonWindow = v end, nil, "INV_Misc_PocketWatch_02",
        "How many skill points ahead Coming soon looks."), "soonWindow")
    controls.soon.indent = 24
    controls.soonSuffix = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")   -- (no longer shown)
    controls.soonSuffix:SetText("")
    controls.showLow = Saves(Checkbox(panel, "Show recipes far below my skill",
        "Older, cheaper recipes: handy for offering more enchants or crafts to other players.",
        function() return db.lowWindow < 0 end,
        function(v) db.lowWindow = v and -1 or (db.lastLowWindow or 25) end), "lowWindow")
    -- (issue #213: it was "...otherwise up to", half a sentence)
    controls.low = Stepper(panel, "Skill below me", 5, 150, 5,
        function() return db.lowWindow < 0 and (db.lastLowWindow or 25) or db.lowWindow end,
        function(v) db.lastLowWindow = v; if db.lowWindow >= 0 then db.lowWindow = v end end, nil, "INV_Scroll_03",
        "With Gray recipes off: recipes up to this many skill points below yours still show.")
    -- (its own row, not under Gray recipes: it counts only while Gray recipes is off)
    controls.unhide = Saves(Button(panel, "Show hidden recipes", 160, function()
        wipe(db.ignored)
        ns.Print(T("hidden recipes are back."))
    end), "ignored")
    controls.unhide.gap = 8
    controls.unhide.indent = 4
    controls.forget = Saves(Button(panel, "Forget opened vendors", 170, function()
        wipe(db.vendors); wipe(db.trainers)
        ns.Print(T("forgot the vendors and trainers you opened. The built-in list is still there."))
    end), "vendors", "trainers")
    controls.forget:SetPoint("LEFT", controls.unhide, "RIGHT", 6, 0)

    ---------------------------------------------------------------------------
    -- Characters: who it looks out for (your professions are drawn in Refresh)
    controls.profHeader = Header(panel, "Your professions")
    controls.alts = Saves(Checkbox(panel, "My other characters",
        "What your other characters can learn, from what they know. Log in once on each so I know their professions.",
        function() return db.altRecipes end, function(v) db.altRecipes = v end), "altRecipes")
    controls.alts.gap = 8
    -- How far ahead "Later, for your other characters" looks (issue #57); the top shows all
    controls.laterAhead = Saves(Stepper(panel, "Later", 25, ns.LATER_ALL or 300, 25,
        function() return db.laterAhead end, function(v) db.laterAhead = v end,
        function(v) return v >= (ns.LATER_ALL or 300) and T("all") or ("+" .. v) end, "Achievement_GarrisonFollower_LevelUp",
        "Their recipes up to this many skill points above their skill. At the top, all of them."), "laterAhead")
    controls.laterAhead.indent = 24
    ns.SettingsLayout.laterAhead = controls.laterAhead
    -- (issue #154) sold here and theirs within 100 skill points: on their tab, not under Later
    controls.buyAhead = Saves(Checkbox(panel, "Buy ahead for my other characters",
        "Recipes sold here that one of your other characters can learn within 100 more skill points show on their tab with the skill they need, so you can buy them now and save the trip. Limited stock and soulbound recipes stay under Later.",
        function() return db.buyAhead end, function(v) db.buyAhead = v; if ns.RefreshCard then ns.RefreshCard() end end), "buyAhead")
    controls.buyAhead.indent = 24
    controls.forNew = Saves(Checkbox(panel, "A character I haven't made yet",
        "Every recipe of the professions you pick, including ones your characters know, since a new character won't.",
        function() return db.forNew end, function(v) db.forNew = v; if v then watchOpen = true end end), "forNew")
    controls.watchToggle = CreateFrame("Button", nil, panel)
    controls.watchToggle:SetSize(200, 22)
    controls.watchToggle.text = controls.watchToggle:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    controls.watchToggle.text:SetPoint("LEFT", 4, 0)
    controls.watchToggle.text:SetWidth(200)
    controls.watchToggle.text:SetJustifyH("LEFT")
    controls.watchToggle.gap = 0
    controls.watchToggle.indent = 24
    controls.watchToggle:SetScript("OnClick", function()
        watchOpen = not watchOpen
        panel:Refresh()
    end)
    controls.watchToggle:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(T("Professions for a new character"), 1, 1, 1)
        GameTooltip:AddLine(T("Pick the professions your next character will have."), 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end)
    controls.watchToggle:SetScript("OnLeave", GameTooltip_Hide)

    ---------------------------------------------------------------------------
    -- Selling: help me make gold
    controls.margin = Saves(Checkbox(panel, "Auction margin (with Auctionator)",
        "On vendor recipes that don't bind: what they sell for on the auction house, and what you'd make after the 5% cut. Uses Auctionator's last scan; only shown when there's a gain.",
        function() return db.showMargin end, function(v) db.showMargin = v end), "showMargin")
    controls.forSale = Saves(Checkbox(panel, "Selling on the auction house",
        "Vendor recipes from any profession that you could buy here and resell, after the 5% cut. Needs Auctionator's prices.",
        function() return db.forSale end, function(v) db.forSale = v end), "forSale")
    -- (issue #213: it was "at least", half a sentence)
    controls.saleMin = Saves(Stepper(panel, "Minimum profit", 10, 1000, 10,
        function() return math.floor((db.saleMin or 5000) / 100) end, function(v) db.saleMin = v * 100 end,
        function(v) return ns.CoinText(v * 100) end, "INV_Misc_Coin_03",
        "The least a recipe must make after the auction house's cut to show under Selling."), "saleMin")
    controls.saleMin.indent = 24
    ns.SettingsLayout.saleMin = controls.saleMin
    -- (issue #33: one old price told Paula to buy six that all expired)
    controls.resaleCheck = Saves(Checkbox(panel, "Check price age and my sales",
        "Resale advice counts only a recent price, stops when your last auctions of a recipe expired unsold, and says what you already have instead of \"buy more\".",
        function() return db.resaleCheck end, function(v) db.resaleCheck = v; if ns.RefreshCard then ns.RefreshCard() end end), "resaleCheck")
    controls.resaleCheck.indent = 24
    ns.SettingsLayout.resaleCheck = controls.resaleCheck
    -- (issue #73: a fresh price on a recipe nobody buys cost Paula her gold)
    controls.resaleProven = Saves(Checkbox(panel, "Only items I've seen sell",
        "Recipes count as worth reselling only once one of your characters has sold one. Until then the card says what it's listed at, and \"try one first\" if you turn this off.",
        function() return db.resaleProven end, function(v) db.resaleProven = v; if ns.RefreshCard then ns.RefreshCard() end end), "resaleProven")
    controls.resaleProven.indent = 24
    ns.SettingsLayout.resaleProven = controls.resaleProven
    controls.needsAuctionator = CreateFrame("Frame", nil, panel)
    controls.needsAuctionator:SetSize(200, 14)
    controls.needsAuctionator.text = controls.needsAuctionator:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    controls.needsAuctionator.text:SetPoint("LEFT")
    Word(controls.needsAuctionator.text, "needs the Auctionator addon")
    controls.needsAuctionator.indent = 28
    controls.needsAuctionator.gap = 1

    ---------------------------------------------------------------------------
    -- Look: how the card looks
    -- (issue #75, Paula, Dec 20: "the long scroll list is the issue")
    controls.cardTabs = Saves(Checkbox(panel, "Card: tabs, one list at a time",
        "A banner with the top thing to do here, and a tab for you, each of your characters, the mail, selling and later. Click one to see just its list. Untick for one long list.",
        function() return db.cardTabs end, function(v) db.cardTabs = v; if ns.RefreshCard then ns.RefreshCard() end end), "cardTabs")
    ns.SettingsLayout.cardTabs = controls.cardTabs
    controls.compact = Saves(Checkbox(panel, "Compact card: a slim bar, lists on a click",
        "The card arrives as one slim line with a button per category (recipes, mail). Click one to open just that list.",
        function() return db.compactCard end, function(v) db.compactCard = v; if ns.RefreshCard then ns.RefreshCard() end end), "compactCard")
    controls.style = Saves(Checkbox(panel, "Forever-style frame (the game's gold border)",
        "Our windows in the game's own look: its dark dialog background and gold border. Untick for the slim modern panel.",
        function() return db.cardStyle == "forever" end,
        function(v) db.cardStyle = v and "forever" or "modern"; if ns.RestyleAll then ns.RestyleAll() end end), "cardStyle")
    controls.collection = Saves(Checkbox(panel, "How much of each profession I've collected",
        "On each profession heading: a thin bar and \"42 of 118\", out of the recipes found so far. Under your other characters' sections, it's theirs.",
        function() return db.showCollection end, function(v) db.showCollection = v; if ns.RefreshCard then ns.RefreshCard() end end), "showCollection")
    controls.makes = Saves(Checkbox(panel, "Recipes: show what they make",
        "Pointing at a recipe shows its tooltip with the reagents, and what it makes in a second tooltip beside it, like the trainer window. Rows for recipes you train wear the icon of what they make. Untick for the recipe's tooltip alone and a plain scroll.",
        function() return db.trainerMakes end, function(v) db.trainerMakes = v; if ns.RefreshCard then ns.RefreshCard() end end), "trainerMakes")
    ns.SettingsLayout.makes = controls.makes
    -- (issue #59: the trainer window compares what a recipe makes with what you wear)
    controls.compare = Saves(Checkbox(panel, "Recipes: compare with my gear",
        "Pointing at a recipe that makes something you can wear also shows what you're wearing in that slot, like the trainer window. Needs \"Recipes: show what they make\".",
        function() return db.recipeCompare end, function(v) db.recipeCompare = v end), "recipeCompare")
    controls.compare.indent = 24
    ns.SettingsLayout.compare = controls.compare
    -- The Collections journal (issue #15)
    controls.uncollected = Saves(Checkbox(panel, "Collections: show what I haven't collected",
        "Mounts, pets, toys and appearances: the journal shows the ones you don't have yet too, not only your own. Learned from Uncollected by Brandon Birkholz.",
        function() return db.showUncollected and not ns.Collections.SteppedAside() end,
        function(v) db.showUncollected = v; ns.Guard("collections setting", ns.Collections.SettingChanged) end), "showUncollected")
    ns.SettingsLayout.uncollected = controls.uncollected
    -- (issue #125) vendors where you stand selling gear with a look you haven't collected
    controls.lookVendor = Saves(Checkbox(panel, "Vendor looks in town",
        "Vendors where you are that sell gear with a look you haven't collected and can wear, with the price, on the card's Looks tab. Click one for a waypoint. Only what players have seen for sale in Forever.",
        function() return db.lookVendor end, function(v) db.lookVendor = v; if ns.RefreshCard then ns.RefreshCard() end end), "lookVendor")
    -- Our own words in English on a translated client (issue #43): shown only when there is a
    -- translation, at the end of its section, so English clients see no gap
    controls.english = Saves(Checkbox(panel, "Show it in English",
        "One More Thing's own words in English. Names from the game, like recipes and places, stay in your game's language.",
        function() return db.english end, function(v) db.english = v; if ns.RefreshCard then ns.RefreshCard() end end), "english")
    ns.SettingsLayout.english = controls.english
    -- (issue #137) how calm the card is, counted on this computer, for the bug report
    controls.calmCount = Saves(Checkbox(panel, "Count pop-ups for bug reports",
        "On this computer only: how often the card pops up on its own, how often you close it within 2 seconds, and how often you click a row, over the last 7 days. Shown only in Report a bug. Never sent anywhere. Turning it off forgets the counts.",
        function() return db.calmCount end,
        function(v) db.calmCount = v; if ns.Calm then ns.Calm.SettingChanged() end end), "calmCount")
    -- (issue #155) food and potions say which of your characters their stat suits
    controls.foodFor = Saves(Checkbox(panel, "Say who food and potions suit",
        "Food and potion recipes that give attack power, spell power or mana say which of your characters it suits, by class, and come first among their recipes.",
        function() return db.foodFor end, function(v) db.foodFor = v; if ns.RefreshCard then ns.RefreshCard() end end), "foodFor")
    -- (issue #163) your own tab shows your character's face
    controls.liveFace = Saves(Checkbox(panel, "Show your face on your tab",
        "Your own tab on the card shows the face of the character you're playing. Off, it shows your race's icon.",
        function() return db.liveFace end, function(v) db.liveFace = v; if ns.RefreshCard then ns.RefreshCard() end end), "liveFace")
    -- (issue #167) right-click a row for a short menu; the row's buttons and clicks stay as they are
    controls.rowMenu = Saves(Checkbox(panel, "Right-click a row for a menu",
        "Right-click a row on the card for a short menu: a waypoint, a star, hide it, a link for the chat, its Wowhead link and the map. The row's buttons and clicks work as before.",
        function() return db.rowMenu end,
        function(v) db.rowMenu = v; if not v and ns.RowMenu then ns.RowMenu.Close() end; if ns.RefreshCard then ns.RefreshCard() end end), "rowMenu")
    controls.openAll = Saves(Checkbox(panel, "Always show the full list",
        "The card opens on its whole list and scrolls with the mouse wheel. Drag its corner to make it taller or shorter.",
        function() return db.openAll end, function(v) db.openAll = v; if ns.RefreshCard then ns.RefreshCard() end end), "openAll")

    ---------------------------------------------------------------------------
    -- Help: getting started, a bug, credits
    controls.welcome = Button(panel, "Getting started", 150, function() ns.ShowWelcome() end)
    controls.welcome.indent = 4
    controls.bug = Button(panel, "Report a bug", 150, function() ns.ShowBugReport() end)
    controls.bug:SetPoint("LEFT", controls.welcome, "RIGHT", 6, 0)
    -- (issue #166) what's new in this version, any time, and the switch for after an update
    controls.whatsNewOpen = Button(panel, "What's new", 110, function() ns.WhatsNew.Open() end)
    controls.whatsNewOpen:SetPoint("LEFT", controls.bug, "RIGHT", 6, 0)
    controls.whatsNew = Saves(Checkbox(panel, "What's new after an update",
        "After an update, the first time you log in: a short list of what changed in that version. Once per version, never in a fight.",
        function() return db.whatsNew end, function(v) db.whatsNew = v end), "whatsNew")
    controls.whatsNew.gap = 8
    controls.subtitle = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    controls.subtitle:SetJustifyH("LEFT")
    controls.subtitle.Load = function(self)
        self:SetText(T("Pops up when you arrive somewhere with something for you.") .. "  v" .. ns.VERSION)
    end
    controls.subtitle.gap = 14
    -- Credits (foreverdb.net asks for this line wherever its data is used); they wrap to the page
    controls.credits = panel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    controls.credits:SetJustifyH("LEFT")
    controls.credits:SetText(ns.CREDITS)
    controls.credits.gap = 10
    controls.credits2 = panel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    controls.credits2:SetJustifyH("LEFT")
    controls.credits2:SetText(ns.CREDITS2)
    controls.credits2.gap = 4

    for _, d in ipairs(SHORT) do Dress(controls[d[1]], d[2], d[3]) end
    ns.SettingsLayout.SHORT = SHORT

    -- Preview the card: in the top corner, on every section
    controls.preview = Button(panel, "Preview the card", 140, function() ns.ShowDemo() end)
    controls.preview:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -16, -16)
    controls.preview.everywhere = true
    ns.SettingsLayout.controls = controls   -- (tests: every control, in every language)

    ---------------------------------------------------------------------------
    -- The row of section icons, built the same way as the card's tabs (ns.IconTab)
    local sectionButtons = {}
    for i, def in ipairs(SECTIONS) do
        local b = ns.IconTab.Create(panel)
        b.def = def
        b.label = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        b.label:SetPoint("TOP", b, "BOTTOM", 0, -3)
        b.label:SetJustifyH("CENTER")
        b.label:SetWordWrap(false)
        Word(b.label, def.name)
        b:SetScript("OnClick", function(self)
            section = self.def.key
            panel:Refresh()
        end)
        b:SetScript("OnEnter", function(self)
            ns.IconTab.Tip(self, T(self.def.name), T(self.def.tip), T("Click to open"))
        end)
        b:SetScript("OnLeave", GameTooltip_Hide)
        sectionButtons[i] = b
    end
    ns.SettingsLayout.sectionButtons = sectionButtons
    local rule = panel:CreateTexture(nil, "ARTWORK")
    rule:SetColorTexture(1, 1, 1, 0.12)
    rule:SetHeight(1)
    local sectionTitle = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    sectionTitle:SetPoint("TOPLEFT", panel, "TOPLEFT", LEFT_X, SECTION_Y)
    sectionTitle:SetJustifyH("LEFT")
    sectionTitle:SetWordWrap(false)
    local sectionLine = panel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    sectionLine:SetPoint("TOPLEFT", sectionTitle, "BOTTOMLEFT", 0, -4)
    sectionLine:SetJustifyH("LEFT")
    sectionLine:SetWordWrap(false)

    local sectionOf = {}
    for _, def in ipairs(SECTIONS) do
        for _, name in ipairs(def.controls) do sectionOf[name] = def.key end
    end

    -- Each section's options, in order, with the ones that depend on others
    local function Build(key, W)
        local list = {}
        local function Add(c) c:Show(); list[#list + 1] = c end
        if key == "popups" then
            Add(controls.autoShow)
            Add(controls.hideInCombat); Add(controls.autoShowSoon); Add(controls.autoShowGray)
            Add(controls.keepPill); Add(controls.collapse)
            Add(controls.key)
            controls.keyClear:SetShown(ns.Gamepad and ns.Gamepad.CurrentKey() ~= nil)
            Add(controls.minimap); Add(controls.chatNotes)
            -- (issue #213: these two were listed here but never drawn)
            Add(controls.lookNew); Add(controls.lookSell)   -- (the two Transmog alerts together)
        elseif key == "recipes" then
            Add(controls.vendors); Add(controls.trainers); Add(controls.drops); Add(controls.zoneDrops); Add(controls.ranks); Add(controls.only)
            Add(controls.showSoon); Add(controls.soon)   -- (issue #213: dimmed when off, never hidden)
            Add(controls.showLow); Add(controls.low)
            Add(controls.unhide); controls.forget:Show()
        elseif key == "characters" then
            -- Your professions (with the picks open, they take this space)
            local profs = ns.Professions()
            local names = {}
            for name in pairs(profs) do names[#names + 1] = name end
            table.sort(names)
            if watchOpen and db.forNew then names = {} end
            if #names > 0 then Add(controls.profHeader) end
            for i, name in ipairs(names) do
                local box = profBoxes[i]
                if not box then
                    box = Checkbox(panel, "", nil, function() return true end, function() end)   -- (the game's name, set below)
                    profBoxes[i] = box
                end
                box.label:SetText(string.format("%s  |cff9d9d9d%d|r%s", name, profs[name].rank,
                    (ns.me.knownProf[name] or ns.NO_WINDOW[name]) and "" or ("  |cffffb347" .. T("(open it once)") .. "|r")))
                box:SetScript("OnClick", function(b) db.profOff[name] = not b:GetChecked() or nil; CardFollows() end)
                box:SetChecked(not db.profOff[name])
                Add(box)
            end
            Add(controls.alts); Add(controls.laterAhead); Add(controls.buyAhead)   -- (issue #213: Buy ahead was never drawn)
            controls.alts.gap = #names > 0 and 8 or 1
            Add(controls.forNew)
            if db.forNew then
                local picked = 0
                for _, name in ipairs(WATCHABLE) do if db.watchProfs[name] then picked = picked + 1 end end
                controls.watchToggle.text:SetText((watchOpen and "- " or "+ ") .. T("Professions")
                    .. (picked > 0 and string.format("  |cff9d9d9d(%d)|r", picked) or ("  |cffffb347" .. T("(pick some)") .. "|r")))
                Add(controls.watchToggle)
                if watchOpen then
                    for i, name in ipairs(WATCHABLE) do
                        local box = watchBoxes[i]
                        if not box then
                            box = Checkbox(panel, "", nil, function() return true end, function() end)
                            box:SetSize(22, 22)   -- a little smaller: nine of them fit under the toggle
                            watchBoxes[i] = box
                        end
                        box.label:SetText(T(name))   -- (saved by its English name)
                        box.indent = 24
                        box:SetScript("OnClick", function(b)
                            db.watchProfs[name] = b:GetChecked() or nil
                            panel:Refresh()          -- the count next to "Professions"
                            CardFollows()
                        end)
                        box:SetChecked(db.watchProfs[name] and true or false)
                        Add(box)
                    end
                end
            end
        elseif key == "selling" then
            local hasPrices = Auctionator and Auctionator.API and true or false
            Add(controls.margin); Add(controls.forSale)
            Sleep(controls.forSale, hasPrices, nil)   -- (the note below says why)
            -- (said on a line of its own: next to the label it ran past the column)
            if not hasPrices then Add(controls.needsAuctionator) end
            if hasPrices then Add(controls.saleMin); Add(controls.resaleCheck) end
            Add(controls.resaleProven)
            -- (issue #213) dimmed, never hidden, when what they weigh is off
            -- (the minimum and the price checks weigh both Flip profit and Worth selling)
            local selling = db.forSale or db.showMargin
            local wake = not hasPrices and T("needs the Auctionator addon") or Wake("on", " or ", "Flip profit", "Worth selling")
            Sleep(controls.saleMin, selling, wake)
            Sleep(controls.resaleCheck, hasPrices and selling, wake)
            Sleep(controls.resaleProven, hasPrices and selling, wake)   -- (needs its prices)
        elseif key == "look" then
            Add(controls.cardTabs); Add(controls.compact); Add(controls.openAll); Add(controls.style); Add(controls.collection)
            Add(controls.makes); Add(controls.compare); Add(controls.foodFor); Add(controls.liveFace); Add(controls.rowMenu)
            Add(controls.uncollected); Add(controls.lookVendor); Add(controls.calmCount)   -- (issue #213: five of these were never drawn)
            if ns.Locale.Translated() or db.english == true then Add(controls.english) end
        elseif key == "sound" then
            Add(controls.sound); Add(controls.soundPinned)
        elseif key == "help" then
            Add(controls.welcome); controls.bug:Show(); controls.whatsNewOpen:Show()
            Add(controls.whatsNew)
            Add(controls.subtitle)
            for _, fs in ipairs({ controls.subtitle, controls.credits, controls.credits2 }) do
                fs:SetWidth(W - 2 * LEFT_X)
                fs:SetWordWrap(true)
            end
            Add(controls.credits); Add(controls.credits2)
        end
        return list
    end

    function panel:Refresh()
        -- the room the game gives the page, read every time (on show and when it changes size)
        local W, H = self:GetWidth() or 0, self:GetHeight() or 0
        if W < 100 then W = DEFAULT_W end
        if H < 100 then H = DEFAULT_H end
        ns.SettingsLayout.pageWidth, ns.SettingsLayout.pageHeight = W, H
        for _, w in ipairs(words) do w[1]:SetText(T(w[2])) end
        for _, c in pairs(controls) do if c.Load then c:Load() end end
        -- what each setting needs to do anything (issue #213: checked against Core.lua by the
        -- sweep): asleep without it, and its tooltip says what to turn on
        Sleep(controls.soon, db.showSoon, Wake("on", nil, "Coming soon"))
        Sleep(controls.low, db.lowWindow >= 0, Wake("off", nil, "Gray recipes"))
        Sleep(controls.autoShowSoon, db.autoShow and db.showSoon, Wake("on", " and ", "On arrival", "Coming soon"))
        Sleep(controls.sound, db.autoShow, Wake("on", nil, "On arrival"))
        Sleep(controls.autoShowGray, db.autoShow, Wake("on", nil, "On arrival"))
        Sleep(controls.soundPinned, db.autoShow and db.sound, Wake("on", " and ", "On arrival", "Sound"))
        Sleep(controls.compare, db.trainerMakes, Wake("on", nil, "Crafted item"))
        Sleep(controls.zoneDrops, db.includeDrops, Wake("on", nil, "Mob drops"))
        Sleep(controls.laterAhead, db.altRecipes, Wake("on", nil, "Alts"))
        Sleep(controls.buyAhead, db.altRecipes, Wake("on", nil, "Alts"))
        Sleep(controls.lookSell, db.chatNotes ~= false, Wake("on", nil, "Chat notes"))
        -- with Uncollected installed, it handles the journal: say so instead of offering ours
        local aside = ns.Collections and ns.Collections.SteppedAside()
        controls.uncollected.label:SetText(aside and T("Uncollected: %s", aside) or T("Unlearned"))
        Sleep(controls.uncollected, not aside, nil)

        -- the section icons, spread over the page's width, the open one framed in gold
        local slot = math.min(96, math.floor((W - 2 * LEFT_X) / #SECTIONS))
        for i, b in ipairs(sectionButtons) do
            local def = b.def
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", panel, "TOPLEFT", LEFT_X + (i - 1) * slot + (slot - ns.IconTab.SIZE) / 2, ROW_Y)
            ns.IconTab.Look(b, def.portrait and ns.PortraitIcon(ns.me)
                or def.icon or ns.TAB_ICON[def.cardIcon],
                def.key == section, false)
            b.label:SetWidth(slot - 4)
            b:Show()
        end
        rule:ClearAllPoints()
        rule:SetPoint("TOPLEFT", panel, "TOPLEFT", LEFT_X, SECTION_Y + 8)
        rule:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -LEFT_X, SECTION_Y + 8)
        local def
        for _, d in ipairs(SECTIONS) do if d.key == section then def = d end end
        sectionTitle:SetText(T(def.name))
        sectionTitle:SetWidth(W - 2 * LEFT_X)
        sectionLine:SetText(T(def.line))
        sectionLine:SetWidth(W - 2 * LEFT_X)

        -- only the open section's options
        for name, c in pairs(controls) do if c.everywhere then c:Show() else c:Hide() end end
        for _, box in ipairs(profBoxes) do box:Hide() end
        for _, box in ipairs(watchBoxes) do box:Hide() end
        local list = Build(section, W)
        Stack(list, self, LEFT_X, CONTENT_Y, 1, W - 2 * LEFT_X)
        ns.SettingsLayout.list = list
        ns.SettingsLayout.section = section
    end

    -- (tests) which section holds a control, and open one (picks: the new character's professions)
    ns.SettingsLayout.SectionOf = function(control)
        for name, c in pairs(controls) do if c == control then return sectionOf[name] end end
    end
    ns.SettingsLayout.Open = function(key, picks)
        section = key or section
        if picks ~= nil then watchOpen = picks and true or false end
        panel:Refresh()
    end
    ns.SettingsLayout.OpenPicks = function() section = "characters"; watchOpen = true; panel:Refresh() end
    panel:SetScript("OnShow", function(self) self:Refresh() end)
    -- the game resizes its settings window: lay the page out again for the new room
    panel:SetScript("OnSizeChanged", function(self) if self:IsShown() then self:Refresh() end end)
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

-- sectionKey (optional): the section to open on, such as "selling" from the card's Selling tab
-- (issue #85); without one, the section you last had open
function ns.OpenSettings(sectionKey)
    if sectionKey then
        for _, def in ipairs(SECTIONS) do if def.key == sectionKey then section = sectionKey end end
        if panel and panel:IsShown() then panel:Refresh() end
    end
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
ns.MemFrames("others", function()   -- the minimap button (issue #175, /omt mem)
    if registered and DBIcon and DBIcon.GetMinimapButton then return DBIcon:GetMinimapButton("OneMoreThing") end
end)

local function BuildMinimap()
    if not (LDB and DBIcon) then return end
    local launcher = LDB:NewDataObject("OneMoreThing", {
        type = "launcher",
        label = "One More Thing",
        icon = ns.ICON,
        OnClick = function(_, button)
            -- Paula, Jan 1 (issue #197): "If folks are navigating to One More Thing, let's give them
            -- the overview." One click, nothing to remember; the card is its first tile.
            if button == "RightButton" then ns.OpenSettings() else ns.Overview.Toggle() end
        end,
        OnTooltipShow = function(tip)
            tip:AddLine("One More Thing")
            tip:AddLine(T("Click: your overview"), 1, 1, 1)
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
