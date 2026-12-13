-- The card: one quiet panel when you arrive in town, a small pill once you've seen it,
-- and nothing at all the rest of the time.

local ADDON, ns = ...

-- A small gem after a recipe only one vendor sells (limited stock)
ns.ONLY_ICON = "|TInterface\\Icons\\INV_Misc_Gem_Diamond_01:14:14:0:0:64:64:5:59:5:59|t"

local WIDTH = 380        -- the narrowest the card gets; drag its corner to widen it (Cookie, Dec 12)
local MAX_WIDTH = 720
local ROW_HEIGHT = 32
local GROUP_HEIGHT = 26
local MAX_ROWS = 12
local BAR_WIDTH = 50     -- the collection bar on a profession heading

local card, pill
local rows, groups = {}, {}
local currentList, currentZone = {}, nil
local collapseTimer
local expanded, offset = false, 0   -- "Show all" view and how far it's scrolled
local openGroups = {}                -- variant groups you've opened ("Leggings: 6 versions")
local Layout                        -- defined below; the card's buttons call it
local lastItems, lastDrawn = {}, {}  -- what the last layout could show, and what it drew (for the tests)
local VIEW_HEIGHT = MAX_ROWS * ROW_HEIGHT + 3 * GROUP_HEIGHT   -- room for rows in the "Show all" view

-- The card's width right now (you can widen it)
local function W()
    local w = card and card:GetWidth()
    return (w and w >= WIDTH) and w or WIDTH
end

-- Profession icons for rows of professions this character doesn't have (an alt's, a new
-- character's, one to resell). The game's own icon once any of your characters has shown it.
local PROF_ICON = {
    Alchemy = "Interface\\Icons\\Trade_Alchemy", Blacksmithing = "Interface\\Icons\\Trade_BlackSmithing",
    Enchanting = "Interface\\Icons\\Trade_Engraving", Engineering = "Interface\\Icons\\Trade_Engineering",
    Leatherworking = "Interface\\Icons\\INV_Misc_ArmorKit_17", Tailoring = "Interface\\Icons\\Trade_Tailoring",
    Cooking = "Interface\\Icons\\INV_Misc_Food_15", ["First Aid"] = "Interface\\Icons\\Spell_Holy_SealOfSacrifice",
    Fishing = "Interface\\Icons\\Trade_Fishing", Mining = "Interface\\Icons\\Trade_Mining",
    Herbalism = "Interface\\Icons\\Spell_Nature_NatureTouchGrow", Skinning = "Interface\\Icons\\INV_Misc_Pelt_Wolf_01",
}
function ns.ProfIcon(e)
    if not e then return nil end
    return e.profIcon or (ns.db and ns.db.profIcons and ns.db.profIcons[e.prof]) or PROF_ICON[e.prof or ""]
end

local QUALITY_COLOR = {
    [0] = "ff9d9d9d", [1] = "ffffffff", [2] = "ff1eff00", [3] = "ff0070dd", [4] = "ffa335ee",
}

local function Backdrop(frame, alpha)
    frame:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8x8",
        edgeFile = "Interface\\Buttons\\WHITE8x8",
        edgeSize = 1,
    })
    frame:SetBackdropColor(0.05, 0.06, 0.08, alpha or 0.92)
    frame:SetBackdropBorderColor(0.42, 0.36, 0.22, 0.9)
end

local function SavePosition(frame)
    local point, _, relativePoint, x, y = frame:GetPoint(1)
    if point then ns.db.pos = { point, relativePoint, x, y } end
end

local function PlaceAtSaved(frame)
    frame:ClearAllPoints()
    local pos = ns.db and ns.db.pos
    if pos then
        frame:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4])
    else
        frame:SetPoint("TOP", UIParent, "TOP", 0, -150)
    end
end

local function MakeDraggable(frame)
    frame:SetMovable(true)            -- (movable first: Forever refuses placement on frames that aren't)
    frame:SetClampedToScreen(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", function(self) self:StartMoving() end)
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        SavePosition(self)
        if self == card and pill then PlaceAtSaved(pill) end
        if self == pill and card then PlaceAtSaved(card) end
    end)
end

---------------------------------------------------------------------------
-- Rows
---------------------------------------------------------------------------

local function IconButton(parent, texture, size, tip)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(size, size)
    button:SetNormalTexture(texture)
    button:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(tip, 1, 1, 1)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", GameTooltip_Hide)
    return button
end

local function GetRow(index)
    local row = rows[index]
    if row then return row end
    row = CreateFrame("Button", nil, card)
    row:SetSize(WIDTH - 20, ROW_HEIGHT)
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    row:GetHighlightTexture():SetAlpha(0.35)

    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(22, 22)
    row.icon:SetPoint("LEFT", 2, 0)
    row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)

    row.hide = IconButton(row, "Interface\\Buttons\\UI-GroupLoot-Pass-Up", 16, "Don't remind me about this one")
    row.hide:SetPoint("RIGHT", -2, 0)

    row.way = IconButton(row, "Interface\\Icons\\INV_Misc_Map02", 20, "Set a waypoint")
    row.way:SetPoint("RIGHT", row.hide, "LEFT", -6, 0)

    -- Star: pin a recipe so it comes first (shared by all your characters)
    row.pin = IconButton(row, "Interface\\TargetingFrame\\UI-RaidTargetingIcon_1", 16,
        "Star it: starred recipes come first, on all your characters")
    row.pin:SetPoint("RIGHT", row.way, "LEFT", -5, 0)

    row.skill = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    row.skill:SetPoint("TOPRIGHT", row.pin, "TOPLEFT", -5, 0)
    row.skill:SetJustifyH("RIGHT")

    row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    row.name:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 8, 1)
    row.name:SetPoint("RIGHT", row.skill, "LEFT", -6, 0)
    row.name:SetJustifyH("LEFT")
    row.name:SetWordWrap(false)

    row.sub = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    row.sub:SetPoint("BOTTOMLEFT", row.icon, "BOTTOMRIGHT", 8, -1)
    row.sub:SetPoint("RIGHT", row.pin, "LEFT", -5, 0)
    row.sub:SetJustifyH("LEFT")
    row.sub:SetWordWrap(false)

    row:SetScript("OnEnter", function(self)
        local e = self.errand
        if not e then return end
        if self.variants then
            local g = self.variants
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(string.format("%s: %d versions", g.base, #g.members), 1, 1, 1)
            for _, m in ipairs(g.members) do GameTooltip:AddLine(m.recipe or m.name, 0.8, 0.8, 0.8) end
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("Click to " .. (openGroups[g.key] and "close the list." or "see them all."), 0.5, 0.8, 1)
            GameTooltip:AddLine("The star stars every version.", 0.5, 0.8, 1)
            GameTooltip:Show()
            return
        end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        -- The row's own lines, below the game's tooltip for the recipe
        local function RowLines(tt)
            if e.pinned then tt:AddLine("Starred", 1, 0.82, 0) end
            if e.newChar then
                tt:AddLine("For a character you haven't made yet (" .. (e.prof or "") .. ").", 0.5, 0.75, 1, true)
            elseif e.sale then
                tt:AddLine("Buy this from " .. (e.who or "the vendor") .. " and list it on the auction house. You'd make at least "
                    .. (ns.Money(ns.db.saleMin or 0) or "") .. ", your minimum.", 0.5, 0.75, 1, true)
            end
            if e.margin and ns.Money then
                tt:AddLine(string.format("Auction house: %s. After the 5%% cut and the %s it costs here, you'd make %s (Auctionator's last scan).",
                    ns.Money(e.ahPrice) or "?", ns.Money(e.copper) or "?", ns.Money(e.margin) or "?"), 0.5, 1, 0.5, true)
            end
            if e.resale and ns.Money then
                tt:AddLine("Also worth reselling: you'd make " .. (ns.Money(e.resale) or "") .. " on the auction house after the 5% cut.", 0.5, 1, 0.5, true)
            end
            if e.only then
                tt:AddLine(ns.ONLY_ICON .. " Only sold here", 1, 0.82, 0)
                tt:AddLine(e.only .. " is the only vendor on your side with this recipe, and the stock is limited."
                    .. ((e.req and e.rank and e.req > e.rank and not e.forAlt)
                        and string.format(" You can buy it now and learn it at %s %d.", e.prof or "", e.req) or ""), 1, 1, 1, true)
            end
            if e.blockedBy then tt:AddLine("You can't buy this yet: " .. e.blockedBy .. ".", 1, 0.45, 0.45, true) end
            if e.forAlt and e.alts and not e.itemID then
                for _, alt in ipairs(e.alts) do
                    tt:AddLine(string.format("%s can learn it (%s %d).", alt.name, e.prof or "", alt.rank or 0), 0.5, 0.75, 1, true)
                end
            end
            local key, hex = ns.SkillColor(e)
            if key then
                local mid = math.floor((e.yellowAt + e.grayAt) / 2)
                tt:AddLine(string.format("|cff%s%s|r at your skill (%d).  Orange until %d, yellow until %d, green until %d.",
                    hex, key:gsub("^%l", string.upper), e.rank or 0, e.yellowAt, mid, e.grayAt), 0.8, 0.8, 0.8, true)
            end
            if e.cost and not e.exactPrice then
                tt:AddLine("~ list price from the game files; this vendor may charge less.", 0.9, 0.7, 0.3, true)
            end
            tt:AddLine(" ")
            tt:AddLine("Click for a waypoint to " .. (e.who or "them") .. ".", 0.5, 0.8, 1)
        end
        if e.itemID then
            if ns.rowTooltipHook then
                self.omtLines = RowLines          -- drawn by the tooltip hook, every time it redraws
                GameTooltip:SetItemByID(e.itemID)
                GameTooltip:Show()
                return
            end
            GameTooltip:SetItemByID(e.itemID)   -- recipe tooltips show what they make
        elseif e.learnID and GameTooltip.SetSpellByID and pcall(GameTooltip.SetSpellByID, GameTooltip, e.learnID)
            and GameTooltip:NumLines() > 0 then
            -- the game's own tooltip for the recipe, with what it makes
            GameTooltip:AddLine("Taught by " .. (e.who or "a trainer"), 0.8, 0.8, 0.8)
        else
            GameTooltip:SetText(e.recipe, 1, 1, 1)
            GameTooltip:AddLine((e.kind == "trainer" and "Taught by " or e.kind == "drop" and "Dropped by " or "Sold by ")
                .. (e.who or "someone"), 0.8, 0.8, 0.8)
        end
        RowLines(GameTooltip)
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function(self) self.omtLines = nil; GameTooltip_Hide() end)
    row:SetScript("OnClick", function(self)
        if self.variants then
            local key = self.variants.key
            openGroups[key] = not openGroups[key] or nil
            Layout()
        else
            ns.Waypoint(self.errand)
        end
    end)
    row.way:SetScript("OnClick", function(self) ns.Waypoint(self:GetParent().errand) end)
    row.hide:SetScript("OnClick", function(self)
        local parent = self:GetParent()
        for _, m in ipairs(parent.variants and parent.variants.members or { parent.errand }) do ns.Ignore(m) end
        GameTooltip_Hide()
        ns.RefreshCard()
    end)
    row.pin:SetScript("OnClick", function(self)
        local parent = self:GetParent()
        if parent.variants then
            -- star (or un-star) every version at once
            local allStarred = true
            for _, m in ipairs(parent.variants.members) do if not m.pinned then allStarred = false end end
            for _, m in ipairs(parent.variants.members) do
                if (m.pinned and true or false) == allStarred then ns.TogglePin(m) end
            end
        else
            ns.TogglePin(parent.errand)
        end
        GameTooltip_Hide()
        ns.RefreshCard()
    end)

    rows[index] = row
    return row
end

local function GetGroup(index)
    local text = groups[index]
    if text then return text end
    text = card:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    text:SetJustifyH("LEFT")
    -- The profession's own icon in a thin gold frame, like the game's spellbook buttons
    text.frame = card:CreateTexture(nil, "ARTWORK")
    text.frame:SetSize(22, 22)
    text.frame:SetColorTexture(0.85, 0.68, 0.25, 0.9)
    text.icon = card:CreateTexture(nil, "OVERLAY")
    text.icon:SetPoint("TOPLEFT", text.frame, "TOPLEFT", 1, -1)
    text.icon:SetPoint("BOTTOMRIGHT", text.frame, "BOTTOMRIGHT", -1, 1)
    text.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    -- Fold a profession shut: click its heading (Cookie, Dec 12). A small + or - says which.
    text.toggle = card:CreateTexture(nil, "OVERLAY")
    text.toggle:SetSize(12, 12)
    text.button = CreateFrame("Button", nil, card)
    text.button:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    text.button:SetScript("OnClick", function(self)
        if not self.key then return end
        if self.key:find("^later:") then
            ns.db.opened = ns.db.opened or {}
            ns.db.opened[self.key] = not ns.db.opened[self.key] or nil
        else
            ns.db.folded[self.key] = not ns.db.folded[self.key] or nil
        end
        Layout()
    end)
    text.button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(self.folded and "Click to show these recipes" or "Click to fold these away", 1, 1, 1)
        local c = self.collection
        if c then
            GameTooltip:AddLine(string.format("%s %d of the %d %s recipes found so far.", c.who and (c.who .. " knows") or "You know",
                c.known, c.total, c.prof or ""), 0.8, 0.8, 0.8, true)
        end
        GameTooltip:Show()
    end)
    text.button:SetScript("OnLeave", GameTooltip_Hide)
    text.Place = function(self, x, y, iconTexture, key, folded)
        self.toggle:ClearAllPoints()
        self.toggle:SetPoint("TOPLEFT", card, "TOPLEFT", x, y - 5)
        self.toggle:SetTexture(folded and "Interface\\Buttons\\UI-PlusButton-Up" or "Interface\\Buttons\\UI-MinusButton-Up")
        self.toggle:Show()
        self.frame:ClearAllPoints()
        self.frame:SetPoint("TOPLEFT", card, "TOPLEFT", x + 16, y)
        self.icon:SetTexture(iconTexture or "Interface\\Icons\\INV_Misc_Note_01")
        self.frame:Show(); self.icon:Show()
        self:ClearAllPoints()
        self:SetPoint("LEFT", self.frame, "RIGHT", 6, 0)
        self:Show()
        self.button.key, self.button.folded = key, folded
        self.button:ClearAllPoints()
        self.button:SetPoint("TOPLEFT", card, "TOPLEFT", x - 2, y + 1)
        self.button:SetSize(W() - x - 40, GROUP_HEIGHT - 2)   -- leaves the waypoint button free
        self.button:Show()
    end
    -- How much of this profession is collected: a thin bar and "42 of 118", before the
    -- heading's waypoint button (Paula, Dec 13: "the visual context is better")
    text.count = card:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    text.count:SetJustifyH("RIGHT")
    text.barBg = card:CreateTexture(nil, "ARTWORK")
    text.barBg:SetSize(BAR_WIDTH, 4)
    text.barBg:SetColorTexture(1, 1, 1, 0.12)
    text.barFill = card:CreateTexture(nil, "OVERLAY")
    text.barFill:SetHeight(4)
    text.barFill:SetColorTexture(0.5, 0.75, 1, 0.9)
    text.barFill:SetPoint("LEFT", text.barBg, "LEFT", 0, 0)
    text.ShowCount = function(self, known, total, y)
        if not (known and total and total > 0) then
            self.count:Hide(); self.barBg:Hide(); self.barFill:Hide(); self.button.collection = nil
            return
        end
        self.count:ClearAllPoints()
        self.count:SetPoint("TOPRIGHT", card, "TOPRIGHT", -57, y - 6)
        self.count:SetText(string.format("%d of %d", known, total))
        self.count:Show()
        self.barBg:ClearAllPoints()
        self.barBg:SetPoint("RIGHT", self.count, "LEFT", -6, 0)
        self.barFill:SetWidth(math.max(1, BAR_WIDTH * math.min(1, known / total)))
        -- the bar only where it fits beside the profession's name (Leatherworking, folded, is long)
        -- (the name starts 54 in: toggle, icon, gap)
        local room = W() - 57 - (self.count:GetStringWidth() or 0) - 54 - (self:GetStringWidth() or 0)
        local barFits = room >= BAR_WIDTH + 16
        self.barBg:SetShown(barFits); self.barFill:SetShown(barFits)
        self.button.collection = { known = known, total = total }
    end
    text.HideAll = function(self) self:Hide(); self.frame:Hide(); self.icon:Hide(); self.toggle:Hide(); self.button:Hide()
        self.count:Hide(); self.barBg:Hide(); self.barFill:Hide() end
    groups[index] = text
    return text
end

-- A waypoint button on a heading: everything under that profession or section, so it's
-- neither one row nor the whole card
local heads = {}
local function GetHeadWay(index)
    local b = heads[index]
    if b then return b end
    b = CreateFrame("Button", nil, card)
    b:SetSize(18, 18)
    b:SetNormalTexture("Interface\\Icons\\INV_Misc_Map02")
    b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    local tex = b:GetNormalTexture(); if tex then tex:SetAlpha(0.8) end
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(self.tip or "Waypoints", 1, 1, 1)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", GameTooltip_Hide)
    b:SetScript("OnClick", function(self)
        local count = ns.WaypointAll(self.members)
        if count > 0 then ns.Print(string.format("set %d waypoint%s.", count, count == 1 and "" or "s")) end
    end)
    heads[index] = b
    return b
end

local function PlaceHeadWay(index, y, members, tip)
    local any = false
    for _, e in ipairs(members or {}) do if e.mapID and e.x and e.y then any = true break end end
    if not any then return end
    local b = GetHeadWay(index)
    b.members, b.tip = members, tip
    b:ClearAllPoints()
    b:SetPoint("TOPRIGHT", card, "TOPRIGHT", -33, y)
    b:Show()
end

local function SubLine(e)
    -- in the mail, away from any vendor: just that
    if e.kind == "mail" then return "|cff9d9d9dmailed to " .. (e.mailed or "?") .. ", waiting for them to learn it|r" end
    -- To resell: say what to do, so it can't read as "sell it to this vendor"
    if e.sale then
        local parts = { "|cff80c0ffbuy from " .. (e.who or "a vendor") .. "|r" }
        if e.margin and ns.Money then parts[#parts + 1] = "|cff80ff80make " .. (ns.Money(e.margin) or "") .. " on the AH|r" end
        if e.cost then parts[#parts + 1] = "costs " .. (e.exactPrice and "" or "~") .. e.cost end
        if e.limited then parts[#parts + 1] = "limited" end
        return table.concat(parts, "  ·  ")
    end
    local parts = { e.who or "?", e.kind == "trainer" and "trainer" or e.kind == "drop" and "mob" or "vendor" }
    -- a dungeon's drop: say which dungeon (the waypoint goes to its entrance)
    if e.dungeon then parts[2] = "|cff80c0ffin " .. e.dungeon .. "|r" end
    -- taught by a quest: say which (and its level)
    if e.quest then parts[2] = "|cff80c0ffquest: " .. e.quest .. ((e.questLevel or 0) > 0 and (" (level " .. e.questLevel .. ")") or "") .. "|r" end
    if e.margin and ns.Money then
        parts[#parts + 1] = "|cff80ff80+" .. (ns.Money(e.margin) or "") .. " AH|r"
    end
    if e.cost then parts[#parts + 1] = (e.exactPrice and "" or "~") .. e.cost end
    if e.limited then parts[#parts + 1] = "limited" end
    -- where it is in the trainer's window, whose sections can be folded shut (Blackmouth Oil)
    if e.section and e.kind == "trainer" then parts[#parts + 1] = "under " .. e.section end
    if e.capped then parts[#parts + 1] = "|cff80ff80you're at your cap: this raises it|r" end
    -- the data says a higher level, but no player has seen it: worth a look, not a promise
    if e.levelUnsure then parts[#parts + 1] = "|cffffb347may need level " .. e.levelUnsure .. "|r" end
    if e.untrained then parts[#parts + 1] = "|cff80ff80you can't gather until you train this|r"
    elseif e.learnProf then parts[#parts + 1] = "|cff80ff80doesn't use a profession slot|r"
    elseif e.rankUp then parts[#parts + 1] = "cap " .. e.rankUp end
    local bindText = ns.BindText and ns.BindText(e.bind)
    if bindText then parts[#parts + 1] = (e.bind == "pickup" and "|cffffb347" .. bindText .. "|r") or bindText end
    -- also worth reselling: said on the row that won
    if e.resale and ns.Money then parts[#parts + 1] = "|cff80ff80or resell: make " .. (ns.Money(e.resale) or "") .. "|r" end
    local line = table.concat(parts, "  ·  ")
    if e.forAlt then
        -- (rows for a new character sit under that heading: no need to say it on each one)
        if e.later then
            local who = e.alts and e.alts[1] and e.alts[1].name or e.forAlt or ""
            if e.itemID and (e.bind == "equip" or e.bind == "use") then
                -- confirmed not soulbound: something to do now, while you're here
                line = string.format("|cff80c0ff%s, %s can learn it at %d|r  ·  ",
                    e.inBags and ("in your bags, mail it to " .. who) or ("buy now and mail it to " .. who), who, e.req or 0) .. line
            else
                -- soulbound: they'll have to come back with more skill
                line = string.format("|cff9d9d9dneeds %s %d, %s has %d|r  ·  ", e.prof or "", e.req or 0, who, e.rank or 0) .. line
            end
        elseif e.mailed then
            -- sent: waiting for them to learn it
            line = "|cff9d9d9dmailed to " .. e.mailed .. ", waiting for them to learn it|r  ·  " .. line
        elseif not e.newChar then
            line = "|cff80c0ff" .. (e.inBags and ("in your bags, mail it to " .. e.forAlt) or ("for " .. e.forAlt)) .. "|r  ·  " .. line
        end
        if e.blockedBy then line = "|cffff7070" .. e.blockedBy .. "|r  ·  " .. line end
    elseif e.blockedBy then
        line = "|cffff7070" .. e.blockedBy .. "|r  ·  " .. line
    elseif e.levelAhead then
        -- waiting on your level, not your skill
        local gap = e.levelAhead - ((UnitLevel and tonumber(UnitLevel("player"))) or e.levelAhead)
        line = string.format("|cffffb347at level %d%s|r  ·  ", e.levelAhead, gap > 0 and string.format(" (%d to go)", gap) or "") .. line
    elseif not e.ready and e.req and e.rank then
        local gap = e.req - e.rank
        -- "~" when no player has seen this skill and the sources disagree
        line = string.format("|cffffb347%d to go (needs %s%d)|r  ·  ", gap, e.reqSure and "" or "~", e.req) .. line
    end
    return line
end

---------------------------------------------------------------------------
-- Building the card
---------------------------------------------------------------------------

local function Build()
    if card then return end

    card = CreateFrame("Frame", "OneMoreThingCard", UIParent, "BackdropTemplate")
    card:SetSize(math.max(WIDTH, math.min(MAX_WIDTH, ns.db and ns.db.cardWidth or WIDTH)), 120)
    card:SetFrameStrata("MEDIUM")
    card:Hide()
    Backdrop(card)
    MakeDraggable(card)
    if ns.db and ns.db.cardScale then card:SetScale(ns.db.cardScale) end
    -- BlizzMove players can scale it their usual way too (keeping the card's own dragging)
    if BlizzMoveAPI and BlizzMoveAPI.RegisterAddOnFrames then
        pcall(BlizzMoveAPI.RegisterAddOnFrames, BlizzMoveAPI, { OneMoreThing = { OneMoreThingCard = { NonDraggable = true } } })
    end

    -- Escape: like "Later" (shrinks to the small reminder if you keep one, else closes)
    if UISpecialFrames then tinsert(UISpecialFrames, "OneMoreThingCard") end
    card:SetScript("OnHide", function()
        if card.quietHide then return end
        if card:IsShown() then return end   -- the whole interface hid (Alt+Z), not the card
        if collapseTimer then collapseTimer:Cancel(); collapseTimer = nil end
        if #currentList > 0 and ns.db.keepPill and pill then pill:Show() end
    end)

    -- Drag the bottom-right corner to widen the card (lines cut off at the edge, Cookie, Dec 12)
    card:SetResizable(true)
    if card.SetResizeBounds then card:SetResizeBounds(WIDTH, 80, MAX_WIDTH, 2000)
    elseif card.SetMinResize then card:SetMinResize(WIDTH, 80); card:SetMaxResize(MAX_WIDTH, 2000) end
    card.grip = CreateFrame("Button", nil, card)
    card.grip:SetSize(14, 14)
    card.grip:SetPoint("BOTTOMRIGHT", -1, 1)
    card.grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    card.grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    card.grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    card.grip:SetScript("OnMouseDown", function() card.sizing = true; card:StartSizing("RIGHT") end)
    card.grip:SetScript("OnMouseUp", function()
        card:StopMovingOrSizing()
        card.sizing = nil
        ns.db.cardWidth = math.floor(W() + 0.5)
        SavePosition(card)
        Layout()
    end)
    card.grip:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Drag to make the card wider", 1, 1, 1)
        GameTooltip:Show()
    end)
    card.grip:SetScript("OnLeave", GameTooltip_Hide)
    card:SetScript("OnSizeChanged", function()
        if card.sizing and not card.inLayout then Layout() end
    end)

    card.accent = card:CreateTexture(nil, "ARTWORK")
    card.accent:SetColorTexture(0.85, 0.68, 0.25, 0.9)
    card.accent:SetPoint("TOPLEFT", 1, -1)
    card.accent:SetPoint("TOPRIGHT", -1, -1)
    card.accent:SetHeight(2)

    card.icon = card:CreateTexture(nil, "ARTWORK")
    card.icon:SetSize(26, 26)
    card.icon:SetPoint("TOPLEFT", 8, -9)
    card.icon:SetTexture(ns.ICON)

    card.title = card:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    card.title:SetPoint("TOPLEFT", card.icon, "TOPRIGHT", 6, -2)
    card.title:SetText("One more thing")

    card.subtitle = card:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    card.subtitle:SetPoint("TOPLEFT", card.title, "BOTTOMLEFT", 0, -3)

    card.close = CreateFrame("Button", nil, card, "UIPanelCloseButton")
    card.close:SetSize(24, 24)
    card.close:SetPoint("TOPRIGHT", -3, -3)
    card.close:SetScript("OnClick", function() ns.HideAll() end)

    card.gear = CreateFrame("Button", nil, card)
    card.gear:SetSize(16, 16)
    card.gear:SetPoint("RIGHT", card.close, "LEFT", -2, 0)
    card.gear:SetNormalTexture("Interface\\Buttons\\UI-OptionsButton")
    card.gear:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    card.gear:SetScript("OnClick", function() ns.OpenSettings() end)
    card.gear:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Settings", 1, 1, 1)
        GameTooltip:Show()
    end)
    card.gear:SetScript("OnLeave", GameTooltip_Hide)

    card.more = card:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    card.more:SetJustifyH("LEFT")

    -- "Show all 18" / "Show fewer": the long list scrolls with the mouse wheel
    card.showAll = CreateFrame("Button", nil, card)
    card.showAll:SetSize(200, 16)
    card.showAll.text = card.showAll:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    card.showAll.text:SetPoint("LEFT", 0, 0)
    card.showAll.text:SetJustifyH("LEFT")
    card.showAll:SetScript("OnClick", function()
        expanded, offset = not expanded, 0
        Layout()
    end)
    card.showAll:Hide()
    if card.EnableMouseWheel then card:EnableMouseWheel(true) end
    card:SetScript("OnMouseWheel", function(_, delta)
        -- Ctrl + wheel scales the card (issue #4), remembered
        if IsControlKeyDown and IsControlKeyDown() then
            local scale = math.max(0.7, math.min(1.5, (ns.db.cardScale or 1) + delta * 0.05))
            ns.db.cardScale = math.floor(scale * 100 + 0.5) / 100
            card:SetScale(ns.db.cardScale)
            return
        end
        if not expanded then return end
        offset = offset - delta
        Layout()
    end)

    card.hint = card:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    card.hint:Hide()

    -- Section headings ("Coming soon", "For your other characters")
    card.sections = {}
    -- (all one color, the blue of "for your other characters": Cookie, Dec 12)
    for i = 1, 7 do
        local header = card:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        header:SetTextColor(0.5, 0.75, 1)
        header:Hide()
        local line = card:CreateTexture(nil, "ARTWORK")
        line:SetColorTexture(0.5, 0.75, 1, 0.35)
        line:SetHeight(1)
        line:Hide()
        card.sections[i] = { header = header, line = line }
    end

    card.allButton = CreateFrame("Button", nil, card, "UIPanelButtonTemplate")
    card.allButton:SetSize(132, 21)
    card.allButton:SetText("Waypoints to all")
    card.allButton:SetPoint("BOTTOMLEFT", 10, 9)
    card.allButton:SetScript("OnClick", function() ns.WaypointCurrent() end)

    card.doneButton = CreateFrame("Button", nil, card, "UIPanelButtonTemplate")
    card.doneButton:SetSize(80, 21)
    card.doneButton:SetText("Later")
    card.doneButton:SetPoint("BOTTOMRIGHT", -18, 9)
    card.doneButton:SetScript("OnClick", function() ns.Collapse() end)

    -- Controller: join the game's Gamepad UI navigation (Gamepad.lua)
    if ns.Gamepad then
        ns.Gamepad.Attach(card)
        local lift = ns.Gamepad.FooterHeight(card)
        if lift > 0 then
            card.allButton:SetPoint("BOTTOMLEFT", 10, 9 + lift)
            card.doneButton:SetPoint("BOTTOMRIGHT", -18, 9 + lift)
        end
    end

    card.fade = card:CreateAnimationGroup()
    local alpha = card.fade:CreateAnimation("Alpha")
    alpha:SetFromAlpha(0)
    alpha:SetToAlpha(1)
    alpha:SetDuration(0.25)
    card.fade:SetScript("OnFinished", function() card:SetAlpha(1) end)

    -- The pill: what's left after the card shrinks. A small round button with our pin, like a
    -- minimap button, and a count of what's waiting. Click to open again; hover says what's in it.
    -- (Geometry of the game's own round buttons in Forever: 31 wide, a 50 ring at its top left.)
    pill = CreateFrame("Button", "OneMoreThingPill", UIParent)
    pill:SetSize(31, 31)
    pill:SetFrameStrata("MEDIUM")
    pill:Hide()
    MakeDraggable(pill)
    pill:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    pill.bg = pill:CreateTexture(nil, "BACKGROUND")
    pill.bg:SetSize(24, 24)
    pill.bg:SetPoint("CENTER")
    pill.bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    pill.icon = pill:CreateTexture(nil, "ARTWORK")
    pill.icon:SetSize(20, 20)
    pill.icon:SetPoint("CENTER")
    pill.icon:SetTexture(ns.ICON)
    pill.ring = pill:CreateTexture(nil, "OVERLAY")
    pill.ring:SetSize(50, 50)
    pill.ring:SetPoint("TOPLEFT")
    pill.ring:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    pill:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight", "ADD")
    -- how many things are waiting, small, at the bottom right
    pill.count = pill:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
    pill.count:SetPoint("BOTTOMRIGHT", 4, -2)
    pill.summary = "One more thing"
    -- Controller: the pill is reachable with the D-pad too (never grabs focus by itself)
    if ns.Gamepad then ns.Gamepad.Attach(pill, true) end
    pill:SetScript("OnClick", function(_, button)
        if IsShiftKeyDown and IsShiftKeyDown() then
            ns.OpenSettings()
        elseif button == "RightButton" then
            ns.HideAll()
        else
            ns.Expand()
        end
    end)
    pill:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText("One more thing", 1, 1, 1)
        if self.summary then GameTooltip:AddLine(self.summary, 1, 0.82, 0) end
        GameTooltip:AddLine("Left-click: open the list", 0.8, 0.8, 0.8)
        GameTooltip:AddLine("Right-click: done for this visit", 0.8, 0.8, 0.8)
        GameTooltip:AddLine("Shift-click: settings", 0.8, 0.8, 0.8)
        GameTooltip:Show()
    end)
    pill:SetScript("OnLeave", GameTooltip_Hide)
end

-- Variants: the same pattern sold in several versions by the same NPC (Mivin's Flame,
-- Pearly, Pristine... Leggings). Three or more become one row you can open. Starred
-- recipes always keep their own row.
local MIN_GROUP = 3
local function BaseName(name)
    if type(name) ~= "string" then return nil end
    return name:match("^%S+%s+(.+)$")
end
local function VariantKey(e)
    local base = BaseName(e.recipe or e.name)
    if not base or e.pinned then return nil end
    return table.concat({ e.who or "", e.kind or "", e.prof or "", tostring(e.req or 0),
        e.ready and "r" or (e.forAlt and "a" or "s"), base }, "|"), base
end
local function GroupVariants(entries)
    local counts = {}
    for _, e in ipairs(entries) do
        local key = VariantKey(e)
        if key then counts[key] = (counts[key] or 0) + 1 end
    end
    local out, placed = {}, {}
    for _, e in ipairs(entries) do
        local key, base = VariantKey(e)
        if key and counts[key] >= MIN_GROUP then
            local g = placed[key]
            if not g then
                g = { isGroup = true, key = key, base = base, members = {}, e = e }
                placed[key] = g
                out[#out + 1] = g
            end
            g.members[#g.members + 1] = e
        else
            out[#out + 1] = e
        end
    end
    return out
end

function Layout()  -- (the local declared at the top)
    card.inLayout = true
    for _, row in ipairs(rows) do row:Hide(); row.errand, row.variants = nil, nil end
    for _, text in ipairs(groups) do text:HideAll() end
    card.more:Hide()
    card.showAll:Hide()

    -- What the rows are for: you (ready or soon), a character of yours, a new character, to sell
    local readyCount, altCount, newCount, saleCount, dungeonCount, mailedCount, laterCount = 0, 0, 0, 0, 0, 0, 0
    for _, e in ipairs(currentList) do
        if e.sale then saleCount = saleCount + 1
        elseif e.later then laterCount = laterCount + 1
        elseif e.mailed then mailedCount = mailedCount + 1
        elseif e.dungeon and not e.forAlt then dungeonCount = dungeonCount + 1
        elseif e.newChar then newCount = newCount + 1
        elseif e.forAlt then altCount = altCount + 1
        elseif e.ready then readyCount = readyCount + 1 end
    end
    local soonCount = #currentList - readyCount - altCount - newCount - saleCount - dungeonCount - mailedCount - laterCount
    local summary = readyCount .. " ready now"
    if soonCount > 0 then summary = summary .. ", " .. soonCount .. " coming soon" end
    if altCount > 0 then summary = summary .. ", " .. altCount .. " for your alts" end
    if mailedCount > 0 then summary = summary .. ", " .. mailedCount .. " in the mail" end
    if newCount > 0 then summary = summary .. ", " .. newCount .. " for a new character" end
    if dungeonCount > 0 then summary = summary .. ", " .. dungeonCount .. " in a dungeon" end
    if saleCount > 0 then summary = summary .. ", " .. saleCount .. " to resell" end
    if laterCount > 0 then summary = summary .. ", " .. laterCount .. " for later" end
    card.subtitle:SetText((currentZone or "Here") .. "  ·  " .. summary)

    for _, sec in ipairs(card.sections) do sec.header:Hide(); sec.line:Hide() end
    for _, b in ipairs(heads) do b:Hide() end
    local headIndex = 0
    local sectionIndex = 0

    -- Everything the list could show, top to bottom (the list is already best first)
    local items = {}
    -- wantFor: nil for your own rows, or "alt", "new", "sale"
    local folded = ns.db.folded or {}
    local function Collect(wantReady, wantFor, headed)
        local where = wantFor or (wantReady and "ready" or "soon")
        local section = {}
        for _, e in ipairs(currentList) do
            local isFor = e.sale and "sale" or e.later and "later" or e.newChar and "new" or e.forAlt and "alt" or e.dungeon and "dungeon" or nil
            if isFor == wantFor and (wantFor or (e.ready and true or false) == wantReady) then
                section[#section + 1] = e
            end
        end
        -- under a section heading with a single profession, the section's button is enough
        local profCount, seen = 0, {}
        for _, e in ipairs(section) do if e.prof and not seen[e.prof] then seen[e.prof] = true; profCount = profCount + 1 end end
        local noWay = headed and profCount <= 1
        local lastProf, groupItem
        for _, entry in ipairs(GroupVariants(section)) do
            local e = entry.isGroup and entry.e or entry
            if e.prof ~= lastProf then
                lastProf = e.prof
                local key = where .. ":" .. tostring(e.prof)
                -- "Later" starts folded: only opened ones show their rows
                local isFolded = folded[key] and true or false
                if where == "later" then isFolded = not (ns.db.opened and ns.db.opened[key]) end
                groupItem = { kind = "group", e = e, h = GROUP_HEIGHT, members = {}, noWay = noWay,
                    foldKey = key, folded = isFolded }
                items[#items + 1] = groupItem
            end
            for _, m in ipairs(entry.isGroup and entry.members or { e }) do
                groupItem.members[#groupItem.members + 1] = m
            end
            if groupItem.folded then
                -- folded shut: the heading says how many, the rows stay out of the way
            elseif entry.isGroup then
                items[#items + 1] = { kind = "row", e = e, variants = entry, h = ROW_HEIGHT }
                if openGroups[entry.key] then
                    for _, m in ipairs(entry.members) do
                        items[#items + 1] = { kind = "row", e = m, member = true, h = ROW_HEIGHT }
                    end
                end
            else
                items[#items + 1] = { kind = "row", e = e, h = ROW_HEIGHT }
            end
        end
        return section
    end
    -- "Available now" over the first part once other parts follow it (Cookie, Dec 12)
    if readyCount > 0 and (soonCount + altCount + mailedCount + newCount + saleCount + dungeonCount + laterCount) > 0 then
        local head = { kind = "soon", h = 32, text = "Available now", tip = "Waypoints for everything available now" }
        items[#items + 1] = head
        head.members = Collect(true, nil, true)
    else
        Collect(true)
    end
    if soonCount > 0 then
        local head = { kind = "soon", h = 32, text = "Coming soon", tip = "Waypoints for everything coming soon" }
        items[#items + 1] = head
        head.members = Collect(false, nil, true)
    end
    local function Section(count, text, tip, wantFor)
        if count == 0 then return end
        local head = { kind = "soon", h = 32, text = text, tip = tip }
        items[#items + 1] = head
        head.members = Collect(nil, wantFor, true)
    end
    Section(dungeonCount, "In a dungeon here", "Waypoints to the dungeon entrances", "dungeon")
    Section(altCount + mailedCount, "For your other characters", "Waypoints for everything for your other characters", "alt")
    Section(newCount, "For a new character", "Waypoints for everything for a new character", "new")
    Section(saleCount, "Buy to resell on the auction house", "Waypoints to the vendors who sell these", "sale")
    Section(laterCount, "Later, for your other characters", "Waypoints for what your other characters will need later", "later")
    local totalRows = #currentList

    -- What counts as something on the card: a row, or a folded heading (which stands for its
    -- rows). Headings with nothing of theirs below them are trimmed from the bottom; a folded
    -- one must stay (they all vanished once, Dec 12).
    local function Content(it) return it.kind == "row" or (it.kind == "group" and it.folded) end

    -- Which of them fit: the first MAX_ROWS rows, or a scrolling window when showing all
    local first, last = 1, #items
    if expanded then
        local maxOffset = 0
        local used = 0
        for i = #items, 1, -1 do        -- the furthest you can scroll and still fill the view
            used = used + items[i].h
            if used > VIEW_HEIGHT then maxOffset = i; break end
        end
        offset = math.max(0, math.min(offset, maxOffset))
        first = offset + 1
        used = 0
        for i = first, #items do
            if used + items[i].h > VIEW_HEIGHT then last = i - 1; break end
            used = used + items[i].h
            last = i
        end
        -- a profession heading never sits alone at the bottom
        while last > first and not Content(items[last]) do last = last - 1 end
    else
        offset = 0
        local shown = 0
        for i, item in ipairs(items) do
            if item.kind == "row" then
                if shown >= MAX_ROWS then last = i - 1; break end
                shown = shown + 1
            end
            last = i
        end
        while last > 1 and not Content(items[last]) do last = last - 1 end
    end

    local y = -48
    local drawn = {}                  -- what this layout put on the card, top to bottom (for the tests)
    local rowIndex, groupIndex, shownRows = 0, 0, 0
    for i = first, math.min(last, #items) do
        local item = items[i]
        local e = item.e
        if item.kind == "group" then
            groupIndex = groupIndex + 1
            drawn[#drawn + 1] = item
            local group = GetGroup(groupIndex)
            local label = (e.forAlt or e.learnProf) and e.prof or string.format("%s  |cff9d9d9d%d|r", e.prof, e.rank or 0)
            if item.folded then label = label .. string.format("  |cff9d9d9d(%d)|r", #item.members) end
            group:SetText(label)
            group:Place(10, y - 2, ns.ProfIcon(e), item.foldKey, item.folded)
            -- collection: yours, or the alt's under their sections; not for resale or a new character
            local who, char
            if e.forAlt and not e.newChar and not e.sale then
                local alt = e.alts and e.alts[1]
                char = alt and ns.CharByKey and ns.CharByKey(alt.key)
                who = alt and alt.name
            elseif not e.forAlt then
                char = ns.me
            end
            local known, total
            if currentList.demo and e.demoCount then
                -- the preview's own numbers (the setting still decides whether they show)
                if ns.db.showCollection ~= false then known, total = e.demoCount[1], e.demoCount[2] end
            elseif char and ns.Collection and ns.db.showCollection ~= false then known, total = ns.Collection(e.prof, char) end
            group:ShowCount(known, total, y - 2)
            if group.button.collection then group.button.collection.who, group.button.collection.prof = who, e.prof end
            if not item.noWay then
                headIndex = headIndex + 1
                PlaceHeadWay(headIndex, y - 4, item.members, "Waypoints for these " .. (e.prof or "") .. " recipes")
            end
            y = y - GROUP_HEIGHT
        elseif item.kind == "soon" then
            sectionIndex = sectionIndex + 1
            drawn[#drawn + 1] = item
            local sec = card.sections[math.min(sectionIndex, #card.sections)]
            y = y - 6
            sec.line:ClearAllPoints()
            sec.line:SetPoint("TOPLEFT", 12, y)
            sec.line:SetPoint("TOPRIGHT", -12, y)
            sec.line:Show()
            sec.header:ClearAllPoints()
            sec.header:SetPoint("TOPLEFT", 12, y - 6)
            sec.header:SetText(item.text or "Coming soon")
            sec.header:Show()
            headIndex = headIndex + 1
            PlaceHeadWay(headIndex, y - 4, item.members, item.tip)
            y = y - 26
        else
            rowIndex = rowIndex + 1
            drawn[#drawn + 1] = item
            shownRows = shownRows + 1
            local row = GetRow(rowIndex)
            local g = item.variants
            row.errand, row.variants = e, g
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", item.member and 24 or 10, y)
            row:SetWidth(W() - 20 - (item.member and 14 or 0))
            row.icon:SetTexture(e.icon or "Interface\\Icons\\INV_Scroll_03")
            local color = QUALITY_COLOR[e.quality or 1] or QUALITY_COLOR[1]
            if g then
                local open = openGroups[g.key]
                row.name:SetText(string.format("|c%s%s|r  |cff9d9d9d%d versions %s|r", color, g.base, #g.members,
                    open and "(click to close)" or "(click to see them)"))
            else
                row.name:SetText("|c" .. color .. (e.recipe or e.name or "?") .. "|r" .. (e.only and ("  " .. ns.ONLY_ICON) or ""))
            end
            row.sub:SetText(SubLine(e))
            local _, hex, label = ns.SkillColor(e)
            row.skill:SetText(hex and ("|cff" .. hex .. label .. "|r") or "")
            row:SetAlpha((e.mailed or e.later) and 0.55 or ((e.ready or (e.forAlt and not e.blockedBy)) and 1 or 0.7))
            row.way:SetShown(e.mapID and e.x and e.y and true or false)
            local starred = e.pinned
            if g then
                starred = true
                for _, m in ipairs(g.members) do if not m.pinned then starred = false break end end
            end
            local pinTex = row.pin:GetNormalTexture()
            if pinTex then
                pinTex:SetDesaturated(not starred)
                pinTex:SetAlpha(starred and 1 or 0.35)
            end
            row:Show()
            y = y - ROW_HEIGHT
        end
    end

    -- Showing all: the card keeps one height while you scroll (it jumped as headings went by)
    if expanded then
        local total = 0
        for _, it in ipairs(items) do total = total + it.h end
        if total > VIEW_HEIGHT then y = math.min(y, -48 - VIEW_HEIGHT) end
    end

    local displayRows = 0
    for _, it in ipairs(items) do if it.kind == "row" then displayRows = displayRows + 1 end end
    if expanded or shownRows < displayRows then
        card.showAll:ClearAllPoints()
        card.showAll:SetPoint("TOPLEFT", 14, y - 2)
        if expanded then
            local below = 0
            for i = last + 1, #items do if items[i].kind == "row" then below = below + 1 end end
            card.showAll.text:SetText("Show fewer" .. (below > 0 and string.format("  |cff9d9d9d(scroll for %d more)|r", below) or ""))
        else
            card.showAll.text:SetText(string.format("Show all %d", displayRows))
        end
        card.showAll:Show()
        y = y - 18
    end

    if currentList.unread and #currentList.unread > 0 then
        card.hint:SetJustifyH("LEFT")
        card.hint:SetWidth(W() - 28)
        card.hint:ClearAllPoints()
        card.hint:SetPoint("TOPLEFT", 14, y - 4)
        local names = currentList.unread
        local listText = #names == 1 and names[1]
            or (table.concat(names, ", ", 1, #names - 1) .. " and " .. names[#names])
        card.hint:SetText("|cffffd100Tip:|r open your " .. listText .. (#names == 1 and " window" or " windows")
            .. " once so I can check which recipes here you already know.")
        card.hint:Show()
        y = y - 32
    else
        card.hint:Hide()
    end

    if #currentList == 0 and not (currentList.unread and #currentList.unread > 0) then
        card.more:ClearAllPoints()
        card.more:SetPoint("TOPLEFT", 14, y - 2)
        card.more:SetText("Nothing to pick up here right now.")
        card.more:SetWidth(W() - 28)
        card.more:Show()
        y = y - 30
    end

    card.allButton:SetEnabled(#currentList > 0)
    card.firstRow = rows[1] and rows[1]:IsShown() and rows[1] or card.allButton
    if ns.Gamepad and card:IsShown() then ns.Gamepad.Rescan() end
    card:SetHeight(-y + 42 + (ns.Gamepad and ns.Gamepad.FooterHeight(card) or 0))
    local others = altCount + newCount + saleCount + dungeonCount
    pill.summary = (readyCount == 0 and others > 0)
        and string.format("%d for later", others) or string.format("%d ready now", readyCount)
    local waiting = readyCount > 0 and readyCount or others
    pill.count:SetText(waiting > 0 and tostring(waiting) or "")
    card.inLayout = nil
    lastItems, lastDrawn = items, drawn
end

local function StartCollapseTimer()
    if collapseTimer then collapseTimer:Cancel(); collapseTimer = nil end
    local seconds = ns.db and ns.db.collapseAfter or 0
    if seconds <= 0 then return end
    collapseTimer = C_Timer.NewTimer(seconds, function()
        collapseTimer = nil
        if not card:IsShown() then return end
        if card:IsMouseOver() then
            StartCollapseTimer()      -- still reading: try again later
        else
            ns.Collapse()
        end
    end)
end

---------------------------------------------------------------------------
-- Public
---------------------------------------------------------------------------

function ns.WaypointCurrent()
    local count = ns.WaypointAll(currentList)
    if count > 0 then
        ns.Print(string.format("set %d waypoint%s.", count, count == 1 and "" or "s"))
    end
end

function ns.ShowCard(list, zone, opened)
    Build()
    if opened and ns.Gamepad then ns.Gamepad.WantFocus(card) end
    currentList, currentZone = list or {}, zone
    expanded, offset = false, 0      -- a new arrival starts short and sweet
    wipe(openGroups)
    Layout()
    PlaceAtSaved(card)
    PlaceAtSaved(pill)
    pill:Hide()
    card:SetAlpha(0)
    card:Show()
    card.fade:Play()
    StartCollapseTimer()
end

function ns.Collapse()
    if not card or not card:IsShown() then return end
    if collapseTimer then collapseTimer:Cancel(); collapseTimer = nil end
    card.quietHide = true; card:Hide(); card.quietHide = nil
    if #currentList > 0 and ns.db.keepPill then pill:Show() end
end

function ns.Expand()
    if not card then return end
    if ns.Gamepad then ns.Gamepad.WantFocus(card) end
    pill:Hide()
    ns.RefreshCard(true)
    card:SetAlpha(0)
    card:Show()
    card.fade:Play()
    StartCollapseTimer()
end

function ns.HideAll()
    if collapseTimer then collapseTimer:Cancel(); collapseTimer = nil end
    if card then card.quietHide = true; card:Hide(); card.quietHide = nil end
    if pill then pill:Hide() end
end

-- Re-reads the list (after hiding a row or learning a recipe)
-- New recipes nearby while the card (or its pill) is up: update it in place
function ns.UpdateCard(list, zone)
    if not card or not (card:IsShown() or pill:IsShown()) or currentList.demo then return end
    currentList, currentZone = list or currentList, zone or currentZone
    Layout()
end

function ns.RefreshCard(force)
    if not card or not (card:IsShown() or pill:IsShown() or force) then return end
    if currentList.demo then
        local kept = { demo = true }
        for _, e in ipairs(currentList) do
            if not (ns.db.ignored[e.ignoreKey]) then kept[#kept + 1] = e end
        end
        currentList = kept
    else
        local mapID, px, py, zone = ns.Here()
        if mapID then currentList, currentZone = ns.Errands(mapID, zone, px, py), zone end
    end
    Layout()
    if #currentList == 0 and pill:IsShown() then pill:Hide() end
end

-- Preview: every kind of row the card can show, in a few scenes, so anyone can see (and
-- screenshot) features their own characters don't meet the conditions for (Paula, Dec 13).
-- Each press of "Preview the card" (or /omt demo) shows the next scene; /omt demo 3 jumps.
-- Made-up rows: nothing here reads or changes what the addon knows.
local demoScene = 0
local DEMO_ICON = {
    scroll = "Interface\\Icons\\INV_Scroll_05", scrollB = "Interface\\Icons\\INV_Scroll_03",
    chest = "Interface\\Icons\\Spell_Holy_GreaterHeal", bandage = "Interface\\Icons\\INV_Misc_Bandage_15",
    food = "Interface\\Icons\\INV_Misc_Food_15", banner = "Interface\\Icons\\INV_BannerPVP_02",
    leather = "Interface\\Icons\\INV_Chest_Leather_01", cloth = "Interface\\Icons\\INV_Chest_Cloth_21",
    potion = "Interface\\Icons\\INV_Potion_51", bot = "Interface\\Icons\\INV_Gizmo_08",
    herb = "Interface\\Icons\\INV_Misc_Flower_02", fish = "Interface\\Icons\\Trade_Fishing",
    mining = "Interface\\Icons\\Trade_Mining",
}
function ns.DemoScenes()
    local mapID, _, _, zone = ns.Here()
    local profs = ns.Professions and ns.Professions() or {}
    local function P(name, fallbackRank, fallbackIcon)
        local p = profs[name]
        return (p and p.rank) or fallbackRank, (p and p.icon) or fallbackIcon
    end
    local enchRank, enchIcon = P("Enchanting", 190, "Interface\\Icons\\Trade_Engraving")
    local faRank, faIcon = P("First Aid", 90, "Interface\\Icons\\Spell_Holy_SealOfSacrifice")
    local cookRank, cookIcon = P("Cooking", 130, "Interface\\Icons\\INV_Misc_Food_15")
    -- one of your own alts' names when there is one, so the shot looks like yours
    local alt = "Rime"
    for key, char in pairs((ns.db and ns.db.chars) or {}) do
        if key ~= ns.charKey and type(char) == "table" and type(char.name) == "string" and char.name ~= "" then alt = char.name break end
    end
    local n = 0
    local function R(fields)
        n = n + 1
        local e = { kind = "vendor", quality = 1, exactPrice = true, who = "Example Vendor",
            mapID = mapID, x = 0.5, y = 0.5, ignoreKey = "demo" .. n }
        for k, v in pairs(fields) do e[k] = v end
        if e.req and e.rank and e.ready == nil and not e.forAlt then e.ready = e.req <= e.rank end
        return e
    end
    local E = { prof = "Enchanting", rank = enchRank, profIcon = enchIcon, demoCount = { 42, 118 } }
    local function Ench(t) for k, v in pairs(E) do if t[k] == nil then t[k] = v end end return R(t) end
    local AltE = { { name = alt, rank = 120 } }
    local scenes = {
        { title = "In town", list = {
            Ench({ recipe = "Enchant Bracer - Lesser Strength", req = 140, cost = ns.Money(646), quality = 2, icon = DEMO_ICON.scroll,
                yellowAt = 165, grayAt = 185, only = "Example Vendor", limited = true, pinned = true }),
            Ench({ kind = "trainer", recipe = "Enchant Chest - Greater Intellect", req = 185, cost = ns.Money(9000),
                icon = DEMO_ICON.chest, who = "Example Trainer", yellowAt = 205, grayAt = 225, section = "Chest" }),
            R({ recipe = "Heavy Silk Bandage", prof = "First Aid", rank = faRank, profIcon = faIcon, req = 90, cost = ns.Money(1000),
                icon = DEMO_ICON.bandage, yellowAt = 115, grayAt = 135, demoCount = { 9, 16 } }),
            Ench({ recipe = "Enchant Cloak - Minor Agility", req = enchRank + 9, ready = false, reqSure = true, cost = ns.Money(650),
                quality = 2, icon = DEMO_ICON.scroll, yellowAt = enchRank + 30, grayAt = enchRank + 50 }),
            Ench({ recipe = "Enchant Boots - Minor Speed", req = enchRank + 15, ready = false, cost = ns.Money(1200), exactPrice = false,
                quality = 2, icon = DEMO_ICON.scroll, yellowAt = enchRank + 35, grayAt = enchRank + 55 }),
            R({ kind = "trainer", recipe = "Journeyman Cooking", prof = "Cooking", rank = cookRank, profIcon = cookIcon, req = 0,
                ready = false, levelAhead = (UnitLevel and tonumber(UnitLevel("player")) or 8) + 2, rankUp = 150, who = "Example Trainer",
                icon = DEMO_ICON.food, cost = ns.Money(500), demoCount = { 23, 61 } }),
            Ench({ recipe = "Enchant Shield - Lesser Protection", req = 155, ready = false, cost = ns.Money(1500), quality = 2,
                icon = DEMO_ICON.scroll, blockedBy = "Requires Timbermaw Hold - Friendly" }),
        } },
        { title = "Your other characters", list = {
            Ench({ recipe = "Enchant Bracer - Minor Agility", req = 80, rank = 120, forAlt = alt, alts = AltE, cost = ns.Money(500),
                quality = 2, icon = DEMO_ICON.scroll, yellowAt = 100, grayAt = 120, bind = "use", demoCount = { 31, 118 } }),
            Ench({ recipe = "Enchant Cloak - Lesser Protection", req = 115, rank = 120, forAlt = alt, alts = AltE, inBags = true,
                quality = 2, icon = DEMO_ICON.scroll, yellowAt = 135, grayAt = 155, bind = "use", demoCount = { 31, 118 } }),
            Ench({ recipe = "Enchant Gloves - Mining", req = 120, rank = 120, forAlt = alt, alts = AltE, cost = ns.Money(1100),
                quality = 2, icon = DEMO_ICON.scroll, bind = "pickup", blockedBy = "soulbound, " .. alt .. " must buy it",
                demoCount = { 31, 118 } }),
            Ench({ kind = "mail", recipe = "Enchant Boots - Minor Stamina", req = 125, forAlt = alt, mailed = alt,
                alts = { { name = alt } }, prof = "In the mail", icon = DEMO_ICON.scroll, mapID = false, demoCount = false }),
            Ench({ recipe = "Enchant Bracer - Greater Stamina", req = 265, rank = 120, forAlt = alt, alts = AltE, later = true,
                itemID = 1, bind = "equip", cost = ns.Money(4000), quality = 2, icon = DEMO_ICON.scroll, demoCount = { 31, 118 } }),
            Ench({ recipe = "Enchant Weapon - Superior Striking", req = 300, rank = 120, forAlt = alt, alts = AltE, later = true,
                bind = "pickup", cost = ns.Money(9000), quality = 3, icon = DEMO_ICON.scroll, demoCount = { 31, 118 } }),
        } },
        { title = "Out in the world", list = {
            Ench({ kind = "drop", recipe = "Enchant Bracer - Minor Spirit", req = 60, cost = ns.ChanceText(333), quality = 2,
                icon = DEMO_ICON.scroll, who = "Greymist Coastrunner", yellowAt = 105, grayAt = 145 }),
            R({ kind = "drop", recipe = "Cookie's Feast", prof = "Cooking", rank = cookRank, profIcon = cookIcon, req = 75,
                cost = ns.ChanceText(0), dungeon = "The Deadmines", who = "Cookie", icon = DEMO_ICON.food, quality = 2,
                yellowAt = 100, grayAt = 125 }),
            R({ kind = "quest", recipe = "First Aid Kit", prof = "First Aid", rank = faRank, profIcon = faIcon, req = 1,
                quest = "Camping 101: First Aid", questLevel = 4, who = "Example Quest Giver", icon = DEMO_ICON.bandage,
                yellowAt = 20, grayAt = 20, demoCount = { 9, 16 } }),
            R({ kind = "trainer", recipe = "Expert Cook", prof = "Cooking", rank = 150, profIcon = cookIcon, req = 150, ready = true,
                rankUp = 225, capped = true, who = "Example Trainer", icon = DEMO_ICON.food, demoCount = { 23, 61 } }),
            R({ kind = "trainer", recipe = "Herb Gathering", prof = "Herbalism", rank = 1, req = 0, ready = true, rankUp = 75,
                untrained = true, who = "Example Trainer", icon = DEMO_ICON.herb, cost = ns.Money(10) }),
            R({ kind = "trainer", recipe = "Fishing", prof = "Fishing", rank = 0, req = 0, ready = true, rankUp = 75,
                learnProf = true, who = "Example Trainer", icon = DEMO_ICON.fish, cost = ns.Money(10) }),
            R({ kind = "trainer", recipe = "Journeyman Miner", prof = "Mining", rank = 50, req = 50, ready = true, rankUp = 150,
                levelUnsure = 10, who = "Example Trainer", icon = DEMO_ICON.mining, cost = ns.Money(500) }),
        } },
        { title = "Resale and a new character", list = {
            Ench({ recipe = "Enchant 2H Weapon - Lesser Intellect", req = 100, cost = ns.Money(500), quality = 2, icon = DEMO_ICON.scroll,
                yellowAt = 130, grayAt = 150, resale = 8400 }),
            R({ recipe = "Pattern: Red Linen Vest", prof = "Tailoring", req = 55, forAlt = "sale", alts = {}, sale = true,
                margin = 2150, cost = ns.Money(200), icon = DEMO_ICON.cloth, quality = 2 }),
            R({ recipe = "Recipe: Elixir of Wisdom", prof = "Alchemy", req = 90, forAlt = "sale", alts = {}, sale = true,
                margin = 1240, cost = ns.Money(225), icon = DEMO_ICON.potion, quality = 2, limited = true }),
            R({ recipe = "Pattern: Embossed Leather Gloves", prof = "Leatherworking", req = 55, forAlt = "new", alts = {}, newChar = true,
                cost = ns.Money(450), icon = DEMO_ICON.leather, quality = 2 }),
            R({ recipe = "Pattern: Fine Leather Belt", prof = "Leatherworking", req = 80, forAlt = "new", alts = {}, newChar = true,
                cost = ns.Money(800), icon = DEMO_ICON.leather, quality = 2, only = "Example Vendor" }),
        } },
        { title = "Three versions and a tip", list = {
            R({ kind = "trainer", recipe = "Horde Faction Banner", prof = "Tailoring", rank = 40, req = 9, icon = DEMO_ICON.banner,
                who = "Example Trainer", yellowAt = 20, grayAt = 20, demoCount = { 18, 92 } }),
            R({ kind = "trainer", recipe = "Alliance Faction Banner", prof = "Tailoring", rank = 40, req = 9, icon = DEMO_ICON.banner,
                who = "Example Trainer", yellowAt = 20, grayAt = 20, demoCount = { 18, 92 } }),
            R({ kind = "trainer", recipe = "Neutral Faction Banner", prof = "Tailoring", rank = 40, req = 9, icon = DEMO_ICON.banner,
                who = "Example Trainer", yellowAt = 20, grayAt = 20, demoCount = { 18, 92 } }),
            R({ kind = "trainer", recipe = "Sneed's Repair Bot", prof = "Engineering", rank = 140, req = 140, icon = DEMO_ICON.bot,
                who = "Example Trainer", quality = 3, yellowAt = 150, grayAt = 160, demoCount = { 5, 77 } }),
        }, unread = { "Alchemy" } },
    }
    for _, sc in ipairs(scenes) do
        sc.list.demo = true
        sc.list.unread = sc.unread
        for _, e in ipairs(sc.list) do if e.mapID == false then e.mapID = nil end end
    end
    return scenes, zone
end

function ns.ShowDemo(which)
    local scenes, zone = ns.DemoScenes()
    which = tonumber(which)
    if which and which >= 1 and which <= #scenes then demoScene = math.floor(which)
    else demoScene = demoScene % #scenes + 1 end
    local sc = scenes[demoScene]
    ns.ShowCard(sc.list, string.format("Preview %d of %d: %s", demoScene, #scenes, sc.title), nil)
    return demoScene, #scenes
end

-- For the tests (tests/harness.lua)
ns._SubLine = SubLine
function ns._CardItems() return lastItems end
function ns._CardFrame() return card end
function ns._CardDrawn() return lastDrawn, card:GetHeight() end
function ns._Scroll(delta) card:GetScript("OnMouseWheel")(card, delta) end
function ns._ShowAll(on) expanded, offset = on and true or false, 0; Layout() end
function ns._ShownHeadings()
    local n = 0
    for _, g in ipairs(groups) do if g:IsShown() then n = n + 1 end end
    return n
end
function ns._RowWidth() return rows[1] and rows[1]:GetWidth() end
function ns._HeadCounts() local out = {} for _, g in ipairs(groups) do if g:IsShown() then out[#out + 1] = { name = g:GetText(), count = g.count:IsShown() and g.count:GetText() or nil, bar = g.barBg:IsShown() } end end return out end
function ns._RowNames() local out = {} for _, r in ipairs(rows) do if r:IsShown() and r.name then out[#out + 1] = r.name:GetText() end end return out end
function ns.RefreshCardList(list) currentList = list or currentList; Layout() end
