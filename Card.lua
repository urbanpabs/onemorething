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
ns.MemFrames("card rows", function() return rows end)   -- (issue #175, /omt mem)
ns.MemFrames("card rows", function()
    local buttons = {}
    for _, text in ipairs(groups) do buttons[#buttons + 1] = text.button end
    return buttons
end)
local currentList, currentZone = {}, nil
local collapseTimer
local expanded, offset = false, 0   -- "Show all" view and how far it's scrolled
local openGroups = {}                -- variant groups you've opened ("Leggings: 6 versions")
ns.MemCache("open groups", function() return openGroups end)
local compactTab                     -- compact card: nil (just the bar), "recipes" or "mail"
local TABS_HEIGHT = 44               -- the row of category buttons under the compact bar
local Layout                        -- defined below; the card's buttons call it
local shownList                     -- the rows the open list shows (tabbed card: the open tab's)
-- Headings that start folded until you open one: "Later" and "Drops in this zone" (#68), so a
-- long list for another day or a farm doesn't crowd what's here now
local START_FOLDED = { later = true, zone = true }
local laterTabOpen = false            -- the tabbed card's Later tab is open: you opened it on purpose (#75)
function ns.StartsFolded(key)
    local kind = tostring(key):match("^(%a+):") or ""
    if laterTabOpen and kind == "later" then return false end
    return START_FOLDED[kind] or false
end
local lastItems, lastDrawn = {}, {}  -- what the last layout could show, and what it drew (for the tests)
local VIEW_HEIGHT = MAX_ROWS * ROW_HEIGHT + 3 * GROUP_HEIGHT   -- room for rows in the "Show all" view
-- You can drag the card shorter or taller (Kal66, Dec 20: lots of alts, and the card was huge even
-- folded): the list then scrolls in that height
local MIN_VIEW, MAX_VIEW = 3 * ROW_HEIGHT + GROUP_HEIGHT, 40 * ROW_HEIGHT
local function ViewHeight() return (ns.db and ns.db.listHeight) or VIEW_HEIGHT end
-- How the list opens: short, or all of it scrolling (CookieCurse, Dec 20: "always open in Show
-- all"), and always scrolling once you've set the card's height
local function StartOpen() return (ns.db and (ns.db.openAll or ns.db.listHeight)) and true or false end
function ns._StartOpen() return StartOpen() end   -- (tests)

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

local function Backdrop(frame, alpha) ns.ApplyStyle(frame, alpha) end   -- (Core.lua: modern or Forever look)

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

-- The pill keeps its own spot (Paula, Dec 13: "keep the pill in the same location it already
-- was in"). It used to share the card's saved position, which put it somewhere else whenever
-- the card was scaled or moved. The first time, it goes where the card's top-left corner is.
local function PlacePill()
    if not pill then return end
    pill:ClearAllPoints()
    local p = ns.db and ns.db.pillPos
    if p then
        pill:SetPoint(p[1], UIParent, p[2], p[3], p[4])
        return
    end
    local left, top = card and card.GetLeft and card:GetLeft(), card and card.GetTop and card:GetTop()
    if left and top and card.GetEffectiveScale and UIParent.GetEffectiveScale then
        local s = card:GetEffectiveScale() / UIParent:GetEffectiveScale()
        ns.db.pillPos = { "TOPLEFT", "BOTTOMLEFT", math.floor(left * s + 0.5), math.floor(top * s + 0.5) }
        pill:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", ns.db.pillPos[3], ns.db.pillPos[4])
    else
        PlaceAtSaved(pill)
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
        if self == pill then
            local point, _, relativePoint, x, y = self:GetPoint(1)
            if point then ns.db.pillPos = { point, relativePoint, x, y } end
        else
            SavePosition(self)   -- (the card: the pill stays where it is)
        end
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

-- Ask the game for its own tooltip (an item or a spell) for a row, in `tip` (GameTooltip unless
-- given). True when it drew one for this row. An id the game doesn't know (an old one, or Forever
-- moved the recipe) clears and hides the tooltip, which drops its owner: then we take it back so
-- our plain lines still show (issue #20).
local function GameTip(owner, method, id, tip)
    tip = tip or GameTooltip
    local fn = tip[method]
    if type(fn) ~= "function" or not id then return false end
    local ok = pcall(fn, tip, id)
    local lines = ok and tip.NumLines and tip:NumLines() or 0
    local owned = not tip.IsOwned or tip:IsOwned(owner)
    if ok and owned and lines > 0 then return true end
    tip:SetOwner(owner, "ANCHOR_NONE")   -- placed with the row's other tooltips (ns.PlaceTooltips)
    return false
end

-- Does the tooltip have a line starting with this? (The game's own "Reagents:" line, say.) Lines
-- can be secret on Forever: those count as no.
local function TipHasLine(tip, pattern)
    local name = tip.GetName and tip:GetName()
    local n = tip.NumLines and tip:NumLines() or 0
    if type(name) ~= "string" then return false end
    for i = 1, n do
        local fs = _G[name .. "TextLeft" .. i]
        local ok, text = pcall(function() return fs and fs:GetText() end)
        if ok and type(text) == "string" and not (issecretvalue and issecretvalue(text)) and text:find(pattern) then return true end
    end
    return false
end

-- What a trainer recipe makes, beside the recipe, like the trainer window (issue #30, CookieCurse).
-- The item goes in GameTooltip, set from its item link the way the game sets item tooltips: other
-- addons (gear analysis, auction prices) add their lines to GameTooltip only, and only GameTooltip
-- has the game's compare tooltips, so something you can wear also shows what you're wearing there
-- (issue #59, CookieCurse: in a tooltip of our own, those lines were missing). The recipe then goes in a
-- tooltip of its own beside the row. Not loaded yet: the recipe shows at once in GameTooltip, and
-- the item joins it when the game has it (GET_ITEM_INFO_RECEIVED). Never an empty tooltip.
local recipeTip, makesWaiting
function ns.RecipeTooltip()
    if recipeTip == nil then
        local ok, tip = pcall(CreateFrame, "GameTooltip", "OneMoreThingRecipeTooltip", UIParent, "GameTooltipTemplate")
        recipeTip = ok and tip or false
    end
    return recipeTip or nil
end
-- the recipe's own tooltip, when the game made one we can draw in
local function RecipeTip()
    local tip = ns.RecipeTooltip()
    if tip and tip.SetOwner and tip.SetText and tip.AddLine and tip.NumLines and tip.Show and tip.Hide then return tip end
end
local function ItemLoaded(itemID)
    if C_Item and C_Item.IsItemDataCachedByID then
        local ok, v = pcall(C_Item.IsItemDataCachedByID, itemID)
        if ok and v ~= nil and not (issecretvalue and issecretvalue(v)) then return v == true end
    end
    return true   -- the game can't say: ask for the tooltip, which says nothing when it doesn't know it
end
-- The item's link, as the game would hand it to a tooltip; its plain id as a link otherwise
local function ItemLink(itemID)
    local getInfo = C_Item and C_Item.GetItemInfo
    if getInfo then
        local ok, _, link = pcall(getInfo, itemID)
        if ok and type(link) == "string" and not (issecretvalue and issecretvalue(link)) then return link end
    end
    return "item:" .. itemID
end
local function Wearable(itemID)
    if not (C_Item and C_Item.IsEquippableItem) then return false end
    local ok, v = pcall(C_Item.IsEquippableItem, itemID)
    return ok and v == true
end
local function HideMakes()
    makesWaiting = nil
    if recipeTip and recipeTip.Hide then recipeTip:Hide() end
end
-- A row's tooltips side by side, out from the card on the side of the screen with room, never on
-- top of each other (issue #64, CookieCurse: with the card on the left, the game put what you're
-- wearing over the recipe; on the right, the screen's edge pushed what it makes onto the recipe).
-- `tips` in order out from the row (the recipe's tooltip, then what it makes); what you're wearing
-- (GameTooltip's compare tooltips) comes after them, or under what it makes when there isn't room.
local TIP_GAP = 2
local function InParent(f, x)   -- a frame's length in UIParent's units
    local ok, s = pcall(function() return f:GetEffectiveScale() / UIParent:GetEffectiveScale() end)
    return x * (ok and type(s) == "number" and s > 0 and s or 1)
end
local function TipWidth(f)
    local w = f.GetWidth and f:GetWidth()
    return type(w) == "number" and InParent(f, w) or 0
end
local function Shown(f) return f and f.IsShown and f:IsShown() and true or false end
function ns.PlaceTooltips(owner, tips)
    local compare = {}
    for _, t in ipairs(type(GameTooltip.shoppingTooltips) == "table" and GameTooltip.shoppingTooltips or {}) do
        if Shown(t) and t.SetPoint then compare[#compare + 1] = t end
    end
    -- room on each side of the row, in UIParent's units (unknown: all the room in the world)
    -- out from the card's edge, not the row's (a row sits inside the card), level with the row
    local function Edges(f)
        local l, r = f and f.GetLeft and f:GetLeft(), f and f.GetRight and f:GetRight()
        if type(l) == "number" and type(r) == "number" then return l, r end
    end
    local rowL, rowR = Edges(owner)
    local cardL, cardR = Edges(card)
    local edge = (rowL and cardL) and card or owner
    local left, right = cardL or rowL, cardR or rowR
    local dxL, dxR = (rowL and cardL) and (cardL - rowL) or 0, (rowR and cardR) and (cardR - rowR) or 0
    local roomL, roomR = math.huge, math.huge
    local screen = UIParent.GetWidth and UIParent:GetWidth()
    if left and type(screen) == "number" and screen > 0 then
        roomL, roomR = InParent(edge, left), screen - InParent(edge, right)
    end
    local main = 0
    for _, t in ipairs(tips) do main = main + TipWidth(t) + TIP_GAP end
    local all = main
    for _, t in ipairs(compare) do all = all + TipWidth(t) + TIP_GAP end
    local toRight
    if roomR >= all then toRight = true
    elseif roomL >= all then toRight = false
    elseif roomR >= main then toRight = true
    elseif roomL >= main then toRight = false
    else toRight = roomR >= roomL end
    local function Side(right) return right and "TOPLEFT" or "TOPRIGHT", right and "TOPRIGHT" or "TOPLEFT", right and TIP_GAP or -TIP_GAP end
    local point, rel, gap = Side(toRight)
    -- a narrow screen with the card in the middle, where they don't fit side by side on either
    -- side: the recipe on the other side of the card, the rest on this one
    local split = #tips > 1 and main > math.max(roomL, roomR)
    local prev
    for i, t in ipairs(tips) do
        t:ClearAllPoints()
        if split and i == 1 then
            local p, r = Side(not toRight)
            t:SetPoint(p, owner, r, toRight and dxL or dxR, 0)
        else
            t:SetPoint(point, prev or owner, rel, prev and gap or (toRight and dxR or dxL), 0)
            prev = t
        end
    end
    local used = 0
    for i, t in ipairs(tips) do if not (split and i == 1) then used = used + TipWidth(t) + TIP_GAP end end
    for _, t in ipairs(compare) do used = used + TipWidth(t) + TIP_GAP end
    local below = used > (toRight and roomR or roomL)
    for i, t in ipairs(compare) do
        if t.ClearAllPoints then t:ClearAllPoints() end
        if below and i == 1 then
            t:SetPoint(point, tips[#tips], toRight and "BOTTOMLEFT" or "BOTTOMRIGHT", 0, -TIP_GAP)
        else
            t:SetPoint(point, prev, rel, gap, 0)
        end
        prev = t
    end
end

-- What it makes in GameTooltip, beside the recipe's tooltip. False when the game couldn't draw it.
local function ShowMakes(owner, itemID, beside)
    if not (GameTooltip.SetHyperlink and GameTooltip.NumLines) then return false end
    GameTooltip:SetOwner(owner, "ANCHOR_NONE")
    if GameTooltip.ClearAllPoints then GameTooltip:ClearAllPoints() end
    GameTooltip:SetPoint("TOPLEFT", beside, "TOPRIGHT", 2, 0)
    local ok = pcall(GameTooltip.SetHyperlink, GameTooltip, ItemLink(itemID))
    local owned = not GameTooltip.IsOwned or GameTooltip:IsOwned(owner)
    if not (ok and owned and GameTooltip:NumLines() > 0) then return false end
    GameTooltip:Show()
    -- something you can wear: what you're wearing in that slot, the game's own compare
    if ns.db.recipeCompare and Wearable(itemID) and GameTooltip_ShowCompareItem then
        pcall(GameTooltip_ShowCompareItem, GameTooltip)
    end
    ns.PlaceTooltips(owner, { beside, GameTooltip })
    return true
end
-- The game loaded an item: if it's what the row we're pointing at makes, show it now
function ns.OnItemLoaded(itemID)
    local w = makesWaiting
    if not (w and w.itemID == itemID) then return end
    makesWaiting = nil
    local still = GameTooltip.IsOwned and GameTooltip:IsOwned(w.owner)
    local enter = still and w.owner.GetScript and w.owner:GetScript("OnEnter")
    if enter then enter(w.owner) end
end

-- Lines that don't fit their room are cut with "…" (issue #42, Paula: text overran the card), and
-- the row's tooltip says all of it. Room is measured with the game's own fonts.
local ELLIPSIS = "\226\128\166"
local NAME_LEFT = 32        -- a row's text starts after its icon (2 + 22 + 8)
local SUB_RIGHT = 70        -- and ends before the star, waypoint and hide buttons (5 + 16 + 5 + 20 + 6 + 16 + 2)
local function TextWidth(fs)
    local w = fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth() or fs:GetStringWidth()
    return w or 0
end
-- Set `text` (then `keep`, which always stays, like the gem) on a font string, cut to `room` wide.
-- True when it was cut. Color codes stay whole and an open color is closed.
function ns.FitText(fs, text, room, keep)
    keep = keep or ""
    fs:SetText(text .. keep)
    if TextWidth(fs) <= room then return false end
    local units, i = {}, 1   -- { s, visible }
    while i <= #text do
        local c = text:sub(i, i)
        local tok
        local visible = true
        if c == "|" then
            local nx = text:sub(i + 1, i + 1)
            if nx == "c" then tok, visible = text:sub(i, i + 9), false
            elseif nx == "r" then tok, visible = "|r", false
            elseif nx == "T" then local close = text:find("|t", i + 2, true); tok = text:sub(i, close and close + 1 or #text)
            else tok = text:sub(i, i + 1) end
        else
            local b = c:byte()
            local len = b >= 0xF0 and 4 or b >= 0xE0 and 3 or b >= 0xC0 and 2 or 1
            tok = text:sub(i, i + len - 1)
        end
        units[#units + 1] = { s = tok, visible = visible }
        i = i + #tok
    end
    local function Cut(k)
        local out, seen, open = {}, 0, false
        for _, u in ipairs(units) do
            if u.visible then
                if seen >= k then break end
                seen = seen + 1
            end
            out[#out + 1] = u.s
        end
        -- no dangling space or separator before the "…"
        while #out > 0 and (out[#out] == " " or out[#out] == "\194\183" or out[#out]:find("^|c")) do
            table.remove(out)
        end
        for _, piece in ipairs(out) do
            if piece:find("^|c") then open = true elseif piece == "|r" then open = false end
        end
        return table.concat(out) .. ELLIPSIS .. (open and "|r" or "") .. keep
    end
    local visibleCount = 0
    for _, u in ipairs(units) do if u.visible then visibleCount = visibleCount + 1 end end
    local lo, hi = 0, visibleCount - 1
    while lo < hi do
        local mid = math.floor((lo + hi + 1) / 2)
        fs:SetText(Cut(mid))
        if TextWidth(fs) <= room then lo = mid else hi = mid - 1 end
    end
    fs:SetText(Cut(lo))
    return true
end

-- What a row's click and buttons do, in one place: the row menu (issue #167) runs the same
-- functions, so its items always do what the buttons do. g: the row's group of versions.
local function RowClick(e, g)
    if ns.Calm then ns.Calm.Clicked() end
    if g then
        openGroups[g.key] = not openGroups[g.key] or nil
        Layout()
    else
        ns.Waypoint(e)
    end
end
local function RowHide(e, g)
    for _, m in ipairs(g and g.members or { e }) do ns.Ignore(m) end
    GameTooltip_Hide()
    ns.RefreshCard()
end
local function RowStarred(e, g)
    if not g then return e.pinned and true or false end
    for _, m in ipairs(g.members) do if not m.pinned then return false end end
    return true
end
local function RowStar(e, g)
    if g then
        -- star (or un-star) every version at once
        local allStarred = RowStarred(e, g)
        for _, m in ipairs(g.members) do
            if (m.pinned and true or false) == allStarred then ns.TogglePin(m) end
        end
    else
        ns.TogglePin(e)
    end
    GameTooltip_Hide()
    ns.RefreshCard()
end
local hoveredRow   -- the row under the mouse, or the controller's focus (the row menu's binding)

local function GetRow(index)
    local row = rows[index]
    if row then return row end
    row = CreateFrame("Button", nil, card)
    -- right-click: the row menu (issue #167); with it off, right-click does nothing, as before
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row:SetSize(WIDTH - 20, ROW_HEIGHT)
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    row:GetHighlightTexture():SetAlpha(0.35)

    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(22, 22)
    row.icon:SetPoint("LEFT", 2, 0)
    row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    row.ring = ns.SkillRing(row, row.icon)   -- (issue #214: the skill color, with icons on)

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
        hoveredRow = self
        local e = self.errand
        if not e then return end
        if self.ShowButtons then self:ShowButtons() end
        local menuLine = ns.db.rowMenu and ns.T("Right-click for more.") or nil
        if self.variants then
            local g = self.variants
            HideMakes()
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(string.format("%s: %d versions", g.base, #g.members), 1, 1, 1)
            for _, m in ipairs(g.members) do GameTooltip:AddLine(m.recipe or m.name, 0.8, 0.8, 0.8) end
            if self.subFull then GameTooltip:AddLine(self.subFull, 0.8, 0.8, 0.8, true) end
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("Click to " .. (openGroups[g.key] and "close the list." or "see them all."), 0.5, 0.8, 1)
            GameTooltip:AddLine("The star stars every version.", 0.5, 0.8, 1)
            if menuLine then GameTooltip:AddLine(menuLine, 0.5, 0.8, 1) end
            GameTooltip:Show()
            return
        end
        -- What it makes goes in GameTooltip beside the recipe, which then takes a tooltip of its
        -- own (issue #59); not loaded yet, the recipe alone in GameTooltip until it is
        HideMakes()
        local product = e.product and not e.itemID and ns.db.trainerMakes and e.product or nil
        local recipeTT = product and RecipeTip()
        if recipeTT and not ItemLoaded(product) then
            recipeTT = nil
            makesWaiting = { owner = self, itemID = product }
            if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, product) end
        end
        local tt = recipeTT or GameTooltip
        tt:SetOwner(self, "ANCHOR_NONE")   -- placed once drawn (ns.PlaceTooltips, issue #64)
        -- The row's own lines, below the game's tooltip for the recipe
        local function RowLines(tt)
            if self.subFull then tt:AddLine(self.subFull, 0.8, 0.8, 0.8, true) end
            if e.pinned then tt:AddLine("Starred", 1, 0.82, 0) end
            if e.newChar then
                tt:AddLine("For a character you haven't made yet (" .. (e.prof or "") .. ").", 0.5, 0.75, 1, true)
            elseif e.sale and e.held then
                tt:AddLine(string.format("You have %d of these%s, so there's no need to buy more.", e.held,
                    e.heldExpired and ", back from auctions that expired" or ""), 0.5, 0.75, 1, true)
            elseif e.sale and e.noBuy == "expired" then
                tt:AddLine(string.format("Your last %d auctions of this expired and none sold in the last two weeks, so it isn't suggested for resale.",
                    e.ownExpired or 0), 1, 0.7, 0.3, true)
            elseif e.sale and e.noBuy == "stale" then
                tt:AddLine(string.format("Auctionator's price for this is %d days old, so it isn't counted as worth reselling until a fresh scan.",
                    e.priceAge or 0), 1, 0.7, 0.3, true)
            elseif e.sale and e.noBuy == "unsold" then
                tt:AddLine("None of your characters has sold this on the auction house yet. Auctionator's price is what sellers are asking, not what buyers pay, so it isn't suggested for resale.",
                    1, 0.7, 0.3, true)
            elseif e.sale then
                tt:AddLine("Buy this from " .. (e.who or "the vendor") .. " and list it on the auction house. You'd make at least "
                    .. (ns.Money(ns.db.saleMin or 0) or "") .. ", your minimum.", 0.5, 0.75, 1, true)
                if e.tryOne then
                    tt:AddLine("None of your characters has sold this yet: try one first, and buy more once it sells.", 1, 0.7, 0.3, true)
                end
            elseif ns.WorthNoting(e.listedMargin) and e.listedAt and ns.Money and e.noBuy ~= "expired" then
                tt:AddLine("Listed on the auction house at about " .. (ns.Money(ns.About(e.listedAt)) or "")
                    .. ". None of your characters has sold one yet, so it isn't counted as a gain.", 0.6, 0.6, 0.6, true)
            end
            if e.margin and ns.Money and e.noBuy ~= "expired" then
                tt:AddLine(string.format("Auction house: %s%s. After the 5%% cut and the %s it costs here, you'd make %s (Auctionator's %s).",
                    e.about and "about " or "", ns.Money(e.about and ns.About(e.ahPrice) or e.ahPrice) or "?", ns.Money(e.copper) or "?",
                    ns.MarginText(e), e.priceAge and string.format("scan from %d days ago", e.priceAge) or "last scan"), 0.5, 1, 0.5, true)
                if e.marginHigh then
                    tt:AddLine("The low end is what you've sold it for yourself lately.", 0.5, 1, 0.5, true)
                end
            end
            if ns.WorthNoting(e.resale) and ns.Money then
                tt:AddLine("Also worth reselling: you'd make " .. (e.resaleAbout and "about " or "") .. (ns.Money(e.resaleAbout and ns.About(e.resale) or e.resale) or "")
                    .. " on the auction house after the 5% cut.", 0.5, 1, 0.5, true)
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
            local key, hex, label = ns.SkillColor(e)
            -- icons on (issue #214): the ring's words, said once with its color ("Green, skill-up")
            local said = self.ringKey and (", " .. label) or ""
            if key and e.learnAt then
                -- bought ahead (issue #154): when they can learn it, and its color then
                local mid = math.floor((e.yellowAt + e.grayAt) / 2)
                local who = e.alts and e.alts[1] and e.alts[1].name or e.forAlt or ""
                tt:AddLine(string.format("%s can learn it at %s %d (has %d), |cff%s%s%s|r once learned.  Orange until %d, yellow until %d, green until %d.",
                    who, e.prof or "", e.learnAt, e.rank or 0, hex, key, said, e.yellowAt, mid, e.grayAt), 0.8, 0.8, 0.8, true)
            elseif key then
                local mid = math.floor((e.yellowAt + e.grayAt) / 2)
                -- an alt's row: whose skill it is (the picture review, issue #155)
                local alt = e.forAlt and not e.newChar and not e.sale and e.alts and e.alts[1] and e.alts[1].name
                tt:AddLine(string.format("|cff%s%s%s|r at %s skill (%d).  Orange until %d, yellow until %d, green until %d.",
                    hex, (key:gsub("^%l", string.upper)), said, alt and (alt .. "'s") or "your", e.rank or 0, e.yellowAt, mid, e.grayAt), 0.8, 0.8, 0.8, true)
            end
            if e.cost and not e.exactPrice then
                tt:AddLine("~ list price from the game files; this vendor may charge less.", 0.9, 0.7, 0.3, true)
            end
            tt:AddLine(" ")
            tt:AddLine("Click for a waypoint to " .. (e.who or "them") .. ".", 0.5, 0.8, 1)
            if menuLine then tt:AddLine(menuLine, 0.5, 0.8, 1) end
        end
        -- where it comes from, by the row's kind (a quest said "Sold by" before the row sweep, #23)
        local function Source()
            if e.kind == "quest" then return "Quest: " .. (e.quest or "?") .. ", from " .. (e.who or "someone") end
            return (e.kind == "trainer" and "Taught by " or e.kind == "drop" and "Dropped by " or "Sold by ") .. (e.who or "someone")
        end
        -- the recipe: the game's own tooltip for its spell (or its name), where from, and the reagents
        local function Recipe(tip)
            if not (e.learnID and GameTip(self, "SetSpellByID", e.learnID, tip)) then
                tip:SetText(e.recipe, 1, 1, 1)
            end
            tip:AddLine(Source(), 0.8, 0.8, 0.8)
            -- the reagents, unless the game's tooltip already lists them
            local reagents = ns.ReagentText and ns.ReagentText(e.reagents)
            if reagents and not TipHasLine(tip, "^Reagents") then tip:AddLine("Reagents: " .. reagents, 1, 1, 1, true) end
        end
        -- One rule for every row, like the game's own windows (issue #30, CookieCurse): the recipe's
        -- tooltip, with our lines, and what it makes beside it. A recipe you buy or loot is an item
        -- whose tooltip already shows what it makes; a recipe you train is a spell, so the item it
        -- makes goes beside it (when the data knows it: e.product).
        self.omtLines = nil
        if e.itemID then
            if ns.rowTooltipHook then
                -- drawn by the tooltip hook, every time it redraws
                self.omtLines = RowLines
            end
            local drawn = GameTip(self, "SetItemByID", e.itemID)
            if drawn and ns.rowTooltipHook then GameTooltip:Show(); ns.PlaceTooltips(self, { GameTooltip }) return end
            self.omtLines = nil
            if not drawn then Recipe(GameTooltip) end
        else
            Recipe(tt)
        end
        RowLines(tt)
        tt:Show()
        if not recipeTT then ns.PlaceTooltips(self, { tt }) end
        -- what it makes beside it; the game can't draw it after all: the recipe alone, in GameTooltip
        if recipeTT and not ShowMakes(self, product, recipeTT) then
            recipeTT:Hide()
            GameTooltip:SetOwner(self, "ANCHOR_NONE")
            Recipe(GameTooltip)
            RowLines(GameTooltip)
            GameTooltip:Show()
            ns.PlaceTooltips(self, { GameTooltip })
        end
    end)
    row:SetScript("OnLeave", function(self)
        if hoveredRow == self then hoveredRow = nil end
        self.omtLines = nil; HideMakes(); GameTooltip_Hide()
        if self.HideButtons then self:HideButtons() end
    end)
    -- icons on (issue #214): hide and an unstarred star show while the row is pointed at, or has
    -- the controller's focus (the game's Gamepad UI runs the same OnEnter and OnLeave); the row
    -- menu has both too. Off, they always show, as before.
    function row.ShowButtons(self)
        self.hide:Show()
        self.pin:Show()
    end
    function row.HideButtons(self)
        if not ns.RowIcons() or hoveredRow == self or (self.IsMouseOver and self:IsMouseOver()) then return end
        self.hide:Hide()
        self.pin:SetShown(self.starred and true or false)
    end
    for _, b in ipairs({ row.hide, row.pin }) do
        b:SetScript("OnLeave", function() GameTooltip_Hide(); row:HideButtons() end)
    end
    row:SetScript("OnClick", function(self, button)
        if button == "RightButton" then
            if ns.RowMenu then ns.RowMenu.Toggle(self) end
            return
        end
        RowClick(self.errand, self.variants)
    end)
    row.way:SetScript("OnClick", function(self) RowClick(self:GetParent().errand) end)
    row.hide:SetScript("OnClick", function(self)
        local parent = self:GetParent()
        RowHide(parent.errand, parent.variants)
    end)
    row.pin:SetScript("OnClick", function(self)
        local parent = self:GetParent()
        RowStar(parent.errand, parent.variants)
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
        if ns.StartsFolded(self.key) then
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
    -- with icons on (issue #214), the same bar restyled to sit with the icon rows (shared, #212)
    text.pbar = ns.ProgressBar(card, BAR_WIDTH, 5)
    text.pbar:SetShown(false)
    text.ShowCount = function(self, known, total, y)
        if not (known and total and total > 0) then
            self.count:Hide(); self.barBg:Hide(); self.barFill:Hide(); self.pbar:SetShown(false); self.button.collection = nil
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
        local icons = ns.RowIcons()
        self.barBg:SetShown(barFits and not icons); self.barFill:SetShown(barFits and not icons)
        self.pbar.frame:ClearAllPoints()
        self.pbar.frame:SetPoint("RIGHT", self.count, "LEFT", -6, 0)
        self.pbar:Set(known, total)
        self.pbar:SetShown(barFits and icons)
        self.button.collection = { known = known, total = total }
    end
    text.HideAll = function(self) self:Hide(); self.frame:Hide(); self.icon:Hide(); self.toggle:Hide(); self.button:Hide()
        self.count:Hide(); self.barBg:Hide(); self.barFill:Hide(); self.pbar:SetShown(false) end
    groups[index] = text
    return text
end

-- A waypoint button on a heading: everything under that profession or section, so it's
-- neither one row nor the whole card
local heads = {}
ns.MemFrames("card rows", function() return heads end)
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

-- A mailed recipe's line: waiting to be learned, sent to sell, or what became of it
-- (Paula, Dec 13: Rime auctioned the Iron Shield Spike instead of learning it)
function ns.MailedLine(e)
    local who = e.mailed or "?"
    local learn = e.mailLearn ~= false
    local st = e.mailStatus
    local at = e.mailPrice and ns.Money and ns.Money(e.mailPrice)
    if st == "soldAH" then return "|cff80ff80" .. who .. " sold it on the auction house" .. (at and (" for " .. at) or "") .. "|r" end
    if st == "auctioned" then return "|cffffb347" .. who .. " put it up for auction" .. (at and (" at " .. at) or "")
        .. (learn and " instead of learning it" or "") .. "|r" end
    if st == "vendored" then return "|cffffb347" .. who .. " sold it to a vendor|r" end
    if st == "gone" then return "|cffffb347" .. who .. " doesn't have it anymore|r" end
    local still = learn and ", not learned yet" or ""
    if st == "bank" then return "|cff9d9d9din " .. who .. "'s bank" .. still .. "|r" end
    if st == "bags" then return "|cff9d9d9din " .. who .. "'s bags" .. still .. "|r" end
    return "|cff9d9d9dmailed to " .. who .. (learn and ", waiting for them to learn it" or "") .. "|r"
end

-- What you'd make: "~5g 89s", or "1g 20s to 5g 89s" after your own sales (issue #33); exact
-- only when the resale check is off
function ns.MarginText(e, margin)
    margin = margin or e.margin
    if not (ns.Money and margin) then return "" end
    if not e.about then return ns.Money(margin) or "" end
    if e.marginHigh and margin == e.margin then
        return (ns.Money(ns.About(margin)) or "") .. " to " .. (ns.Money(ns.About(e.marginHigh)) or "")
    end
    return "~" .. (ns.Money(ns.About(margin)) or "")
end
-- Why the card doesn't suggest reselling it, in a few words, or nil
function ns.ResaleWhy(e)
    if e.noBuy == "expired" then return string.format("your last %d expired, none sold", e.ownExpired or 0) end
    if e.noBuy == "stale" then return string.format("price from %d days ago", e.priceAge or 0) end
    if e.noBuy == "unsold" then return "no sales seen yet" end
end

-- The "new look" note on a row (issue #123), in the game's appearance-collection pink
local NEW_LOOK = "|cffff80ffnew look|r"
ns.NEW_LOOK = NEW_LOOK

-- Row icons (issue #214, Paula: "possibly with only visual cues"): where a row's recipe comes
-- from, a dungeon and a new look show as small icons in place of their words. The words are
-- never lost: with icons on, the row's tooltip always carries the words line as it reads with
-- icons off. Off (setting rowIcons, Interface), the row reads exactly as before.
local ROW_ICON_PATH = {
    vendor = { "Interface\\GossipFrame\\VendorGossipIcon" },
    trainer = { "Interface\\GossipFrame\\TrainerGossipIcon" },
    quest = { "Interface\\GossipFrame\\AvailableQuestIcon" },
    drop = { "Interface\\Icons\\INV_Misc_Bone_HumanSkull_01", true },
    dungeon = { "Interface\\Icons\\Achievement_Dungeon_GloryoftheHERO", true },
    look = { "Interface\\Icons\\INV_Misc_Eye_01", true },
}
ns.ROW_ICON = {}
for key, p in pairs(ROW_ICON_PATH) do
    ns.ROW_ICON[key] = p[2] and ("|T" .. p[1] .. ":14:14:0:0:64:64:5:59:5:59|t") or ("|T" .. p[1] .. ":14:14|t")
end
function ns.RowIcons() return (ns.db and ns.db.rowIcons) and true or false end
-- Can the game draw this icon? Asked once per icon (GetFileIDFromPath, guarded). A client that
-- can't say draws it; one that says the file isn't there, or errors, gets the words instead, so
-- a missing icon never leaves an empty gap between the dots.
local iconDraws = {}
ns.MemCache("row icons", function() return iconDraws end)
function ns.ForgetRowIcons() iconDraws = {} end
local function Cue(key)
    local ok = iconDraws[key]
    if ok == nil then
        local fn = _G.GetFileIDFromPath
        ok = true
        if type(fn) == "function" then
            local fine, id = pcall(fn, ROW_ICON_PATH[key][1])
            ok = fine and type(id) == "number" and id > 0 or false
        end
        iconDraws[key] = ok
    end
    return ok and ns.ROW_ICON[key] or nil
end
local SOURCE_WORD = { trainer = "trainer", drop = "mob", quest = "quest", vendor = "vendor" }
-- who has it, after its source's icon; with no icon, who then the source's word, as before
local function SourceCue(e)
    local key = e.kind == "trainer" and "trainer" or e.kind == "drop" and "drop" or e.kind == "quest" and "quest" or "vendor"
    local icon = Cue(key)
    if icon then return icon .. " " .. (e.who or "?") end
    return (e.who or "?") .. "  ·  " .. SOURCE_WORD[key]
end
-- a drop's chance as a number ("5%"), or nil when the game's data doesn't know it yet
local function DropPercent(e)
    return e.kind == "drop" and type(e.cost) == "string" and e.cost:match("^([%d%.]+%%) drop$") or nil
end

-- The skill color as a ring around a row's icon (issue #214): the game's orange, yellow, green or
-- gray, gray dashed so it reads without color. Shared, so other frames (the Overview) can wear it.
local RING_COLORS = { orange = { 1, 0.5, 0.25 }, yellow = { 1, 1, 0 }, green = { 0.25, 0.75, 0.25 }, gray = { 0.5, 0.5, 0.5 } }
local RING_SEGMENTS = 4   -- per side
function ns.SkillRing(parent, around)
    local ring = { parent = parent, around = around, segs = {} }
    for i = 1, 4 * RING_SEGMENTS do
        local t = parent:CreateTexture(nil, "OVERLAY")
        t:Hide()
        ring.segs[i] = t
    end
    function ring.Set(_, key)
        ring.key, ring.dashed = key, key == "gray"
        local c = key and RING_COLORS[key]
        local size = (around:GetWidth() or 22) + 2
        local step = size / RING_SEGMENTS
        local len = ring.dashed and (step / 2) or step
        for i, t in ipairs(ring.segs) do
            local side, n = math.floor((i - 1) / RING_SEGMENTS), (i - 1) % RING_SEGMENTS
            t:ClearAllPoints()
            if c then
                t:SetColorTexture(c[1], c[2], c[3], 1)
                if side == 0 then t:SetSize(len, 1.5); t:SetPoint("TOPLEFT", around, "TOPLEFT", -1 + n * step, 1)
                elseif side == 1 then t:SetSize(len, 1.5); t:SetPoint("BOTTOMLEFT", around, "BOTTOMLEFT", -1 + n * step, -1)
                elseif side == 2 then t:SetSize(1.5, len); t:SetPoint("TOPLEFT", around, "TOPLEFT", -1, 1 - n * step)
                else t:SetSize(1.5, len); t:SetPoint("TOPRIGHT", around, "TOPRIGHT", 1, 1 - n * step) end
                t:Show()
            else
                t:Hide()
            end
        end
    end
    return ring
end

-- A progress bar (issue #214, restyled to sit with the icon rows): a dark track in a thin frame,
-- filled by how far along it is. Shared with the Overview (#212). bar:Set(done, total) fills it.
function ns.ProgressBar(parent, width, height)
    local bar = {}
    bar.frame = parent:CreateTexture(nil, "ARTWORK")
    bar.frame:SetSize(width + 2, height + 2)
    bar.frame:SetColorTexture(0.85, 0.68, 0.25, 0.45)
    bar.bg = parent:CreateTexture(nil, "ARTWORK", nil, 1)
    bar.bg:SetPoint("TOPLEFT", bar.frame, "TOPLEFT", 1, -1)
    bar.bg:SetSize(width, height)
    bar.bg:SetColorTexture(0.05, 0.05, 0.05, 0.9)
    bar.fill = parent:CreateTexture(nil, "OVERLAY")
    bar.fill:SetHeight(height)
    bar.fill:SetPoint("LEFT", bar.bg, "LEFT", 0, 0)
    bar.fill:SetColorTexture(0.5, 0.75, 1, 0.95)
    bar.width = width
    function bar.Set(_, done, total)
        bar.done, bar.total = done, total
        bar.fill:SetWidth(math.max(1, width * math.min(1, (total and total > 0) and (done or 0) / total or 0)))
    end
    function bar.SetShown(_, on) bar.frame:SetShown(on); bar.bg:SetShown(on); bar.fill:SetShown(on) end
    function bar.IsShown() return bar.frame:IsShown() end
    return bar
end

-- The level what a row makes asks to wear, when it's above the level of whoever the row is for
-- (issue #160: Gray Leather Boots at level 14, they ask 15); nil when it's no obstacle, the game
-- doesn't say yet, or the row is for a character you haven't made
function ns.WearLevel(e)
    if type(e) ~= "table" or e.newChar or e.sale then return nil end
    if e.demoWearLevel ~= nil then return e.demoWearLevel or nil end   -- posting pictures only
    if not (ns.Looks and ns.Looks.MadeItem and ns.ItemMinLevel) then return nil end
    local need = ns.ItemMinLevel(ns.Looks.MadeItem(e))
    if type(need) ~= "number" then return nil end
    local theirs
    if e.forAlt then
        local a = e.alts and e.alts[1]
        local char = a and a.key and ns.db and ns.db.chars and ns.db.chars[a.key]
        theirs = a and (tonumber(a.level) or (char and tonumber(char.level)))
    else
        theirs = UnitLevel and tonumber(UnitLevel("player"))
    end
    if theirs and need > theirs then return need end
end

local function SubLine(e, icons)
    -- in the mail, away from any vendor: just that
    if e.kind == "mail" then return ns.MailedLine(e) end
    -- To resell: say what to do, so it can't read as "sell it to this vendor"
    if e.sale then
        local why = ns.ResaleWhy(e)
        -- copies you already have: what to do with them, never "buy more" (issue #33)
        if e.held then
            local have = "you have " .. e.held .. (e.heldExpired and " from expired auctions" or "")
            local todo = {}
            if e.relist and ns.Money then todo[#todo + 1] = "relist at ~" .. (ns.Money(ns.About(e.relist)) or "") end
            if e.vendorPrice and ns.Money then
                todo[#todo + 1] = (#todo > 0 and "or " or "") .. "sell to a vendor for " .. (ns.Money(e.vendorPrice) or "") .. " each"
            end
            local parts = { "|cff80c0ff" .. have .. (#todo > 0 and (": " .. table.concat(todo, ", ")) or "") .. "|r" }
            if why then parts[#parts + 1] = "|cffffb347" .. why .. "|r" end
            return table.concat(parts, "  ·  ")
        end
        -- the data isn't sure it sells: say so, and don't promise (issue #33)
        local parts = { why and ("|cffffb347" .. why .. "|r")
            or (icons and Cue("vendor") and (Cue("vendor") .. " |cff80c0ff" .. (e.who or "a vendor") .. "|r"))
            or ("|cff80c0ffbuy from " .. (e.who or "a vendor") .. "|r") }
        -- nobody of yours has sold one yet: one, never more (issue #73)
        if e.tryOne and not why then parts[#parts + 1] = "|cffffb347try one first|r" end
        if e.margin and ns.Money and not why then
            parts[#parts + 1] = icons and ("|cff80ff80+" .. ns.MarginText(e) .. " AH|r") or ("|cff80ff80make " .. ns.MarginText(e) .. " on the AH|r")
        end
        if e.cost then parts[#parts + 1] = (icons and "" or "costs ") .. (e.exactPrice and "" or "~") .. e.cost end
        if ns.Looks and ns.Looks.RowIsNew(e) then parts[#parts + 1] = icons and Cue("look") or NEW_LOOK end
        if e.limited then parts[#parts + 1] = "limited" end
        return table.concat(parts, "  ·  ")
    end
    -- where to raise a capped skill (issue #86): how close you are, what's in the way, then who,
    -- where and what it costs, and the auction house for a book that doesn't bind
    if e.capped and e.capMax and not e.forAlt then
        local prof = e.prof or ""
        local parts = { e.soon and string.format("|cff80ff80%s %d of %d: this is next|r", prof, e.rank or 0, e.capMax)
            or string.format("|cff80ff80%s is capped: %d of %d|r", prof, e.rank or e.capMax, e.capMax) }
        if e.needsLevel then parts[#parts + 1] = string.format("|cffffb347needs level %d|r", e.needsLevel) end
        if e.needSkill then parts[#parts + 1] = string.format("|cffffb347needs %s %d|r", prof, e.needSkill) end
        if icons then
            parts[#parts + 1] = SourceCue(e)
        else
            parts[#parts + 1] = e.who or "?"
            parts[#parts + 1] = e.kind == "trainer" and "trainer" or "vendor"
        end
        if e.zone then parts[#parts + 1] = e.zone end
        if e.cost then parts[#parts + 1] = (e.exactPrice and "" or "~") .. e.cost end
        if e.ahToo then parts[#parts + 1] = "or on the auction house" end
        return table.concat(parts, "  ·  ")
    end
    local parts = { e.who or "?", e.kind == "trainer" and "trainer" or e.kind == "drop" and "mob" or "vendor" }
    -- a dungeon's drop: say which dungeon (the waypoint goes to its entrance)
    if e.dungeon then parts[2] = "|cff80c0ffin " .. e.dungeon .. "|r" end
    -- a drop elsewhere in the zone: how far (issue #68)
    if e.zoneDrop then parts[2] = "|cff80c0ff" .. (e.yards and ("mob, about " .. e.yards .. " yards away") or "mob in this zone") .. "|r" end
    -- taught by a quest: say which (and its level)
    if e.quest then parts[2] = "|cff80c0ffquest: " .. e.quest .. ((e.questLevel or 0) > 0 and (" (level " .. e.questLevel .. ")") or "") .. "|r" end
    -- icons (issue #214): the source's icon before who has it, the dungeon's icon before its name,
    -- a distance in yards, a quest by its name; the words are in the row's tooltip
    if icons then
        parts = { SourceCue(e) }
        if e.dungeon then
            parts[#parts + 1] = Cue("dungeon") and (Cue("dungeon") .. " |cff80c0ff" .. e.dungeon .. "|r") or ("|cff80c0ffin " .. e.dungeon .. "|r")
        end
        if e.zoneDrop and e.yards then parts[#parts + 1] = "|cff80c0ff" .. e.yards .. " yd|r" end
        if e.quest then parts[#parts + 1] = "|cff80c0ff" .. e.quest .. ((e.questLevel or 0) > 0 and (" (level " .. e.questLevel .. ")") or "") .. "|r" end
    end
    -- what it costs first: it's the fact you act on here, and an auction note after it may be cut
    -- short with "…" (Paula, Dec 20: Filet of Redgill showed "listed at about 2g 40s, no sal…"
    -- and never its 1g 60s price)
    if icons and e.kind == "drop" then
        -- a drop's chance: the number beside the drop icon's name, nothing when it isn't known
        local pct = DropPercent(e)
        if pct then parts[#parts + 1] = pct end
    elseif e.cost then
        parts[#parts + 1] = (e.exactPrice and "" or "~") .. e.cost
    end
    -- what it makes has a look you haven't collected (issue #123): a note, never a new row;
    -- and when it asks a higher level to wear, the level (issue #160)
    if ns.Looks and ns.Looks.RowIsNew(e) then
        parts[#parts + 1] = icons and Cue("look") or NEW_LOOK
        local wear = ns.WearLevel(e)
        -- learning it already waits on that level or more: said once, there (the picture review)
        if wear and e.levelAhead and wear <= e.levelAhead then wear = nil end
        if wear then parts[#parts + 1] = string.format("|cffffb347wear at level %d|r", wear) end
    end
    -- an auction margin only when it's worth the trip: the same minimum as "Buy to resell"
    -- (Paula, Dec 14: "13s is nothing ... it would be meaningless in 5 min")
    if ns.WorthNoting(e.margin) and ns.Money and e.noBuy ~= "expired" then
        parts[#parts + 1] = "|cff80ff80+" .. ns.MarginText(e) .. " AH|r"
            .. (e.noBuy == "stale" and ("  |cffffb347(" .. ns.ResaleWhy(e) .. ")|r") or "")
    elseif ns.WorthNoting(e.listedMargin) and e.listedAt and ns.Money and e.noBuy ~= "expired" then
        -- a listed price isn't a sale: say what it is, muted (issue #73)
        parts[#parts + 1] = "|cff9d9d9dlisted at about " .. (ns.Money(ns.About(e.listedAt)) or "") .. ", no sales seen yet|r"
    end
    if e.limited then parts[#parts + 1] = "limited" end
    -- where it is in the trainer's window, whose sections can be folded shut (Blackmouth Oil)
    if e.section and e.kind == "trainer" then parts[#parts + 1] = "under " .. e.section end
    if e.capped then parts[#parts + 1] = "|cff80ff80you're at your cap: this raises it|r" end
    -- the data says a higher level, but no player has seen it: worth a look, not a promise
    if e.levelUnsure then parts[#parts + 1] = "|cffffb347may need level " .. e.levelUnsure .. "|r" end
    -- its profession's window hasn't been read yet (issue #176): said, never hidden
    if e.mayKnow then parts[#parts + 1] = "|cff9d9d9dmay know it already|r" end
    if e.untrained then parts[#parts + 1] = "|cff80ff80you can't gather until you train this|r"
    elseif e.learnProf then parts[#parts + 1] = "|cff80ff80doesn't use a profession slot|r"
    elseif e.rankUp then parts[#parts + 1] = "cap " .. e.rankUp end
    -- who the food or potion suits (issue #155): before the binding, so a long row cuts "BoE"
    -- first; pale gold, apart from the skill colors' green
    if e.suits then parts[#parts + 1] = "|cffffd27f" .. e.suits .. "|r" end
    local bindText = ns.BindText and ns.BindText(e.bind)
    if bindText then parts[#parts + 1] = (e.bind == "pickup" and "|cffffb347" .. bindText .. "|r") or bindText end
    -- also worth reselling: said on the row that won
    if ns.WorthNoting(e.resale) and ns.Money then
        parts[#parts + 1] = "|cff80ff80or resell: make " .. (e.resaleAbout and ("~" .. (ns.Money(ns.About(e.resale)) or "")) or (ns.Money(e.resale) or "")) .. "|r"
    end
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
        elseif e.learnAt then
            -- sold here, theirs with a little more skill: buy it now and save the trip (issue #154)
            line = string.format("|cff80c0ff%s, learn at %d|r  ·  ",
                e.inBags and ("in your bags, mail it to " .. e.forAlt) or ("for " .. e.forAlt), e.learnAt) .. line
        elseif e.mailed then
            -- sent: waiting for them to learn it
            line = ns.MailedLine(e) .. "  ·  " .. line
        elseif not e.newChar then
            line = "|cff80c0ff" .. (e.inBags and ("in your bags, mail it to " .. e.forAlt) or ("for " .. e.forAlt)) .. "|r  ·  " .. line
        end
        if e.newChar and e.held then line = "|cff80c0ffyou have it in your " .. e.held .. "|r  ·  " .. line end
        if e.blockedBy then line = "|cffff7070" .. e.blockedBy .. "|r  ·  " .. line end
    elseif e.blockedBy then
        line = "|cffff7070" .. e.blockedBy .. "|r  ·  " .. line
    elseif e.levelAhead and e.req and e.rank and e.req > e.rank then
        -- waiting on your skill and your level: both (issue #160)
        line = string.format("|cffffb347%d to go (needs %s%d), learn at level %d|r  ·  ", e.req - e.rank,
            e.reqSure and "" or "~", e.req, e.levelAhead) .. line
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

local FADE_SECONDS = 0.25   -- in and out alike (issue #204)

-- Stops a fade-out under way (the card is coming back): nothing it would have done happens
local function CancelFadeOut()
    if card and card.fadeOut and card.fadeOut:IsPlaying() then card.fadeOut:Stop() end
    if card then card.fadeDone = nil; card:SetAlpha(1) end
end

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
        if ns.RowMenu then ns.RowMenu.Close() end   -- (issue #167: the menu goes with its card)
        if card.quietHide then return end
        if card:IsShown() then return end   -- the whole interface hid (Alt+Z), not the card
        if ns.Calm then ns.Calm.Closed() end   -- (Escape)
        if collapseTimer then collapseTimer:Cancel(); collapseTimer = nil end
        if #currentList > 0 and ns.db.keepPill and pill then PlacePill(); pill:Show() end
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
    -- ...and up or down to set how tall the list is; right-click goes back to the usual height
    card.grip:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    card.grip:SetScript("OnMouseDown", function(_, button)
        if button == "RightButton" then return end
        card.sizing = true
        card.sizeFrom, card.viewFrom = card:GetHeight(), math.min(ViewHeight(), card.listUsed or ViewHeight())
        expanded = true
        card:StartSizing("BOTTOMRIGHT")
    end)
    card.grip:SetScript("OnClick", function(_, button)
        if button ~= "RightButton" then return end
        ns.db.listHeight = nil
        expanded, offset = StartOpen(), 0
        Layout()
    end)
    card.grip:SetScript("OnMouseUp", function(_, button)
        if button == "RightButton" then return end
        card:StopMovingOrSizing()
        card.sizing, card.sizeFrom = nil, nil
        ns.db.cardWidth = math.floor(W() + 0.5)
        SavePosition(card)
        Layout()
    end)
    card.grip:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Drag to resize the card", 1, 1, 1)
        GameTooltip:AddLine("Right-click: the usual height", 0.8, 0.8, 0.8)
        GameTooltip:Show()
    end)
    card.grip:SetScript("OnLeave", GameTooltip_Hide)
    card:SetScript("OnSizeChanged", function()
        if card.sizing and not card.inLayout then
            if card.sizeFrom then
                local v = card.viewFrom + (card:GetHeight() - card.sizeFrom)
                ns.db.listHeight = math.floor(math.max(MIN_VIEW, math.min(MAX_VIEW, v)) + 0.5)
            end
            Layout()
        end
    end)

    if ns.RowMenu then ns.RowMenu.Frame() end   -- (its own frame, made with the card: issue #167)

    card.accent = card:CreateTexture(nil, "ARTWORK")
    card.accent:SetColorTexture(0.85, 0.68, 0.25, 0.9)
    card.accent:SetPoint("TOPLEFT", 1, -1)
    card.accent:SetPoint("TOPRIGHT", -1, -1)
    card.accent:SetHeight(2)
    ns.ApplyStyle(card)                -- (again, now that the accent line exists)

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
    -- X, Escape and Later all do the same thing: shrink to the small reminder if you keep one,
    -- else close. "Done for this visit" is a right-click on the reminder (Paula, Dec 21: X made
    -- everything vanish while Later kept the reminder, and that felt inconsistent)
    card.close:SetScript("OnClick", function()
        if ns.Calm then ns.Calm.Closed() end
        ns.Collapse()
    end)

    -- the tabbed card's banner: a waypoint to its top thing to do (#75)
    card.bannerWay = CreateFrame("Button", nil, card)
    card.bannerWay:SetSize(18, 18)
    card.bannerWay:SetPoint("RIGHT", card.close, "LEFT", -2, 0)
    card.bannerWay:SetNormalTexture("Interface\\Icons\\INV_Misc_Map02")
    card.bannerWay:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    card.bannerWay:SetScript("OnClick", function(self) if self.errand then ns.Waypoint(self.errand) end end)
    card.bannerWay:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(ns.T("Waypoint to %s", self.errand and self.errand.who or "?"), 1, 1, 1)
        if card.titleFull then GameTooltip:AddLine(card.titleFull, 0.8, 0.8, 0.8, true) end
        GameTooltip:Show()
    end)
    card.bannerWay:SetScript("OnLeave", GameTooltip_Hide)
    card.bannerWay:Hide()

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

    -- Fold every profession on the card shut, or open them all, in one click (issue #65,
    -- CookieCurse: "I have a lot of alts"). A - while any is open, a + when all are shut.
    card.foldAll = CreateFrame("Button", nil, card)
    card.foldAll:SetSize(14, 14)
    card.foldAll:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    card.foldAll:SetScript("OnClick", function(self) ns.FoldAll(self.anyOpen) end)
    card.foldAll:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(self.anyOpen and "Fold them all away" or "Show them all", 1, 1, 1)
        GameTooltip:AddLine(self.anyOpen and "Folds every profession on the card. Click a heading to open one."
            or "Opens every profession on the card, \"Later\" too.", 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end)
    card.foldAll:SetScript("OnLeave", GameTooltip_Hide)
    card.foldAll:Hide()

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

    -- Compact card (Paula, Dec 13, after Forever Fishing's bar): one slim bar on arrival, and a
    -- button per category that opens just that list. Mail gets its own, so "waiting for Rime"
    -- rows don't crowd the recipes.
    card.tabs = {}
    local TAB_DEFS = {
        { key = "recipes", icon = "Interface\\Icons\\INV_Scroll_03", tip = "Recipes for you and your characters here" },
        { key = "mail", icon = "Interface\\Icons\\INV_Letter_15", tip = "In the mail: waiting for your characters to learn them" },
    }
    for i, def in ipairs(TAB_DEFS) do
        local tab = CreateFrame("Button", nil, card)
        tab:SetSize(32, 32)
        tab.key = def.key
        tab:SetNormalTexture(def.icon)
        tab:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
        tab.border = tab:CreateTexture(nil, "OVERLAY")
        tab.border:SetPoint("TOPLEFT", -2, 2)
        tab.border:SetPoint("BOTTOMRIGHT", 2, -2)
        tab.border:SetColorTexture(1, 0.82, 0, 0.35)
        tab.border:Hide()
        tab.count = tab:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
        tab.count:SetPoint("BOTTOMRIGHT", 4, -2)
        tab:SetScript("OnClick", function(self)
            compactTab = (compactTab ~= self.key) and self.key or nil
            expanded, offset = StartOpen(), 0
            Layout()
        end)
        tab:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(def.tip, 1, 1, 1, 1, true)
            GameTooltip:AddLine(compactTab == self.key and "Click to close" or "Click to open", 0.8, 0.8, 0.8)
            GameTooltip:Show()
        end)
        tab:SetScript("OnLeave", GameTooltip_Hide)
        tab:Hide()
        card.tabs[i] = tab
    end
    -- and settings, at the end of the row (Paula, Dec 13: "next to the envelope"); the gear in
    -- the corner steps aside while the card is compact
    card.tabGear = CreateFrame("Button", nil, card)
    card.tabGear:SetSize(32, 32)
    card.tabGear:SetNormalTexture("Interface\\Icons\\INV_Misc_Gear_01")
    card.tabGear:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    card.tabGear:SetScript("OnClick", function() ns.OpenSettings() end)
    card.tabGear:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Settings", 1, 1, 1)
        GameTooltip:Show()
    end)
    card.tabGear:SetScript("OnLeave", GameTooltip_Hide)
    card.tabGear:Hide()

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
    alpha:SetDuration(FADE_SECONDS)
    card.fade:SetScript("OnFinished", function() card:SetAlpha(1) end)
    -- ...and out the same way (Kal66, Jan 1, issue #204): same length, the reverse curve. The
    -- card stays clickable while it fades; in a fight it goes at once.
    card.fadeOut = card:CreateAnimationGroup()
    local out = card.fadeOut:CreateAnimation("Alpha")
    out:SetFromAlpha(1)
    out:SetToAlpha(0)
    out:SetDuration(FADE_SECONDS)
    card.fadeOut:SetScript("OnFinished", function()
        local done = card.fadeDone
        card.fadeDone = nil
        if done then done() end
    end)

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

---------------------------------------------------------------------------
-- The tabbed card (issue #75, Paula, Dec 20: "the long scroll list is the issue"). A banner with
-- the top thing to do here, a row of icon tabs (you, each character with something here, the
-- mail, resale, later, the Collections journal, settings) and one open list: the selected tab's.
-- It changes how the card is laid out, not what it knows: every row lands under exactly one tab.
---------------------------------------------------------------------------

local MAX_ALT_TABS = 3   -- the alts with the most here get their own tab; the rest share one
local TAB_ICON = {
    others = "Interface\\Icons\\Spell_Holy_PrayerOfFortitude",
    -- a plus: someone not made yet. Never a figure: a silhouette read as a portrait that failed
    -- to load (issue #151), and the portrait fallback keeps the silhouette
    new = "Interface\\Icons\\Spell_ChargePositive",
    mail = "Interface\\Icons\\INV_Letter_15",
    sale = "Interface\\Icons\\INV_Misc_Coin_02",
    later = "Interface\\Icons\\INV_Misc_PocketWatch_01",
    looks = "Interface\\Icons\\INV_Chest_Cloth_21",   -- vendor looks in town (issue #125)
    collections = "Interface\\Icons\\INV_Misc_Book_09",
    settings = "Interface\\Icons\\INV_Misc_Gear_01",
}
ns.TAB_ICON = TAB_ICON   -- (the settings page's Selling section wears the same coins, issue #85)

-- Which settings section a card tab's right-click opens (issue #85, Paula: "consistent as users
-- navigate"): your and your characters' tabs open Characters, the coins open Selling.
local TAB_SECTION = { me = "characters", alt = "characters", others = "characters", new = "characters",
    later = "characters", sale = "selling", mail = "recipes", collections = "look", looks = "look" }
function ns.TabSection(kind) return TAB_SECTION[kind] end

-- One row of icons, built once and used in both places (issue #85): the card's tabs and the settings
-- page's sections. The same size and frame, the same gold border on the selected one, the same
-- dimmed look for an empty one, and the same three-line tooltip: its name, one plain line, then
-- what a click does.
local IconTab = { SIZE = 34 }
ns.IconTab = IconTab
function IconTab.Create(parent)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(IconTab.SIZE, IconTab.SIZE)
    b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    b.border = b:CreateTexture(nil, "OVERLAY")
    b.border:SetPoint("TOPLEFT", -2, 2)
    b.border:SetPoint("BOTTOMRIGHT", 2, -2)
    b.border:SetColorTexture(1, 0.82, 0, 0.35)
    b.border:Hide()
    b.count = b:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
    b.count:SetPoint("BOTTOMRIGHT", 4, -2)
    b.iconTab = true
    return b
end
function IconTab.Look(b, icon, selected, empty)
    b.iconPath = icon
    b:SetNormalTexture(icon)
    local tex = b.GetNormalTexture and b:GetNormalTexture()
    if tex and tex.SetDesaturated then tex:SetDesaturated(empty and true or false) end
    if b.SetAlpha then b:SetAlpha(empty and 0.6 or 1) end
    b.border:SetShown(selected and true or false)
    b.selected, b.empty = selected and true or false, empty and true or false
end
function IconTab.Tip(owner, name, line, action)
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:SetText(name or "", 1, 1, 1)
    if line then GameTooltip:AddLine(line, 0.8, 0.8, 0.8, true) end
    if action then GameTooltip:AddLine(action, 0.5, 0.75, 1) end
    GameTooltip:Show()
end

-- the banner: our own icon, the one in the addon list (Paula, Dec 20)
ns.BANNER_ICON = ns.ICON or "Interface\\AddOns\\OneMoreThing\\Media\\Icon"
-- no race known: a plain silhouette, never the game's blank portrait (a blue question mark that read
-- as "something's wrong", Paula, Dec 20)
ns.PORTRAIT_FALLBACK = "Interface\\Icons\\INV_Misc_GroupLooking"
local CLASS_ART = { WARRIOR = "Warrior", PALADIN = "Paladin", HUNTER = "Hunter", ROGUE = "Rogue", PRIEST = "Priest",
    SHAMAN = "Shaman", MAGE = "Mage", WARLOCK = "Warlock", DRUID = "Druid" }
-- the game's race tokens, as its achievement portraits name them
local RACE_ART = { Human = "Human", Dwarf = "Dwarf", Gnome = "Gnome", NightElf = "Nightelf", Orc = "Orc",
    Tauren = "Tauren", Troll = "Troll", Scourge = "Undead", Undead = "Undead", BloodElf = "Bloodelf", Draenei = "Draenei" }

-- Art that may not be in the player's client yet (issue #163). Each race here lists the icons it
-- could have, by faction ("Alliance", "Horde" or "any") and gender, best first; one is used only
-- when the client says the file is there (ns.ArtExists), so a new patch turns it on with no release.
-- Forever's live client has no Skyborne portrait (issue #151); the 1.60.2 PTR is said to add one per
-- faction (High Order, Windshaper). Their real names aren't known yet (the community listfile,
-- wowdev/wow-listfile, had none on Dec 31): until a build shows them, this lists only the game's
-- usual pattern, which a client without the art never confirms. Add the real names here when known.
ns.FUTURE_RACE_ART = {
    Skyborne = {
        Alliance = { "Achievement_Character_Skyborne_HighOrder_%s", "Achievement_Character_HighOrder_%s" },
        Horde = { "Achievement_Character_Skyborne_Windshaper_%s", "Achievement_Character_Windshaper_%s" },
        any = { "Achievement_Character_Skyborne_%s" },
    },
}

-- Whether the client has this file. nil: it can't say (no GetFileIDFromPath), which counts as no.
local artSeen = {}
ns.MemCache("portrait art", function() return artSeen end)
function ns.ArtExists(path)
    if type(path) ~= "string" or path == "" then return false end
    if artSeen[path] ~= nil then return artSeen[path] end
    local fn = _G.GetFileIDFromPath
    local found = false
    if type(fn) == "function" then
        local ok, id = pcall(fn, path)
        found = ok and type(id) == "number" and id > 0 or false
    end
    artSeen[path] = found
    return found
end
function ns.ForgetArt() artSeen = {} end

-- A race's portrait that may not be in this client yet: the first one the client has, or nil
local function FutureArt(race, faction, sex)
    local future = ns.FUTURE_RACE_ART[race]
    if not future then return nil end
    local lists = {}
    if faction == "Alliance" or faction == "Horde" then lists[#lists + 1] = future[faction] end
    lists[#lists + 1] = future.any
    for _, list in ipairs(lists) do
        for _, pattern in ipairs(list or {}) do
            local path = "Interface\\Icons\\" .. string.format(pattern, sex)
            if ns.ArtExists(path) then return path end
        end
    end
    return nil
end

-- A character's portrait icon from their race and gender, or the game's blank portrait
function ns.PortraitIcon(char)
    local race = char and RACE_ART[char.race or ""]
    local sex = char and ((char.sex == 3 and "Female") or (char.sex == 2 and "Male"))
    if race and sex then return "Interface\\Icons\\Achievement_Character_" .. race .. "_" .. sex end
    if sex and char.race then
        local art = FutureArt(char.race, char.faction, sex)
        if art then return art end
    end
    -- not logged in since we started saving race and gender: their class icon, if we know it
    local class = char and CLASS_ART[tostring(char.class or ""):upper()]
    if class then return "Interface\\Icons\\ClassIcon_" .. class end
    return ns.PORTRAIT_FALLBACK
end

-- The one character of yours, other than the one you're playing, with this first name, or nil
-- when there's none or more than one (a portrait is never a guess)
function ns.OnlyAltNamed(name)
    local chars = ns.db and ns.db.chars
    if type(name) ~= "string" or name == "" or type(chars) ~= "table" then return nil end
    local want, found = name:lower():match("^[^-]+"), nil
    for key, char in pairs(chars) do
        local n = (type(char) == "table" and char.name or key:match("^[^-]+") or ""):lower()
        if n == want and key ~= ns.charKey then
            if found then return nil end
            found = char
        end
    end
    return found
end

-- Which tab a row belongs to: "me", "alt" (with the character's key and name), "new", "mail",
-- "sale" or "later". The same order the card's sections use, with the mail first.
function ns.TabOf(e)
    if e.look then return "looks" end
    if e.mailed or e.kind == "mail" then return "mail" end
    if e.later then return "later" end
    if e.sale then return "sale" end
    if e.newChar then return "new" end
    if e.forAlt then
        local a = e.alts and e.alts[1]
        local name = (a and a.name) or e.forAlt
        return "alt", (a and a.key) or ("name:" .. tostring(name)), name
    end
    return "me"
end

local function T(text, ...) return ns.T and ns.T(text, ...) or (select("#", ...) > 0 and string.format(text, ...) or text) end
local function N(n, one, many, ...) if n == 1 then return T(one, ...) end return T(many, n, ...) end

local function MyName()
    local name = UnitName and ns.Clean and ns.Clean(UnitName("player"))
    return (type(name) == "string" and name ~= "") and name or (ns.me and ns.me.name) or T("You")
end

-- The tabs for a list, in order, each { key, kind, name, icon, entries, tip }. Tabs with
-- nothing in them are there too (shown = false), except Collections and Settings, always shown.
function ns.CardTabs(list)
    local tabs, byAlt, alts = {}, {}, {}
    local me = { key = "me", kind = "me", name = MyName(), portrait = true, entries = {} }
    local others = { key = "others", kind = "others", name = T("Other characters"), icon = TAB_ICON.others, entries = {} }
    local bucket = {
        new = { key = "new", kind = "new", name = T("A new character"), icon = TAB_ICON.new, entries = {} },
        mail = { key = "mail", kind = "mail", name = T("In the mail"), icon = TAB_ICON.mail, entries = {} },
        sale = { key = "sale", kind = "sale", name = T("Auctions"), icon = TAB_ICON.sale, entries = {} },
        later = { key = "later", kind = "later", name = T("Later"), icon = TAB_ICON.later, entries = {} },
        looks = { key = "looks", kind = "looks", name = T("Looks"), icon = TAB_ICON.looks, entries = {} },
    }
    for _, e in ipairs(list or {}) do
        local kind, charKey, name = ns.TabOf(e)
        if kind == "me" then
            me.entries[#me.entries + 1] = e
        elseif kind == "alt" then
            local a = byAlt[charKey]
            if not a then
                local char = ns.CharByKey and ns.CharByKey(charKey)
                -- a row that names the character but not its key: find them by name (issue #163),
                -- only when one other character has it (Forever's first names repeat)
                if not char then char = ns.OnlyAltNamed(name) end
                a = { key = "alt:" .. charKey, kind = "alt", charKey = charKey, name = name, icon = ns.PortraitIcon(char), entries = {} }
                byAlt[charKey] = a
                alts[#alts + 1] = a
            end
            a.entries[#a.entries + 1] = e
        else
            bucket[kind].entries[#bucket[kind].entries + 1] = e
        end
    end
    -- the alts with the most here first; the ones past the limit share "Other characters"
    table.sort(alts, function(a, b)
        if #a.entries ~= #b.entries then return #a.entries > #b.entries end
        if tostring(a.name) ~= tostring(b.name) then return tostring(a.name) < tostring(b.name) end
        return a.key < b.key
    end)
    local own = {}
    for i, a in ipairs(alts) do if i <= MAX_ALT_TABS then own[a.charKey] = true end end
    if #alts > MAX_ALT_TABS then
        for _, e in ipairs(list or {}) do   -- (in the list's order: best first)
            local kind, charKey = ns.TabOf(e)
            if kind == "alt" and not own[charKey] then others.entries[#others.entries + 1] = e end
        end
    end
    tabs[1] = me
    for i = 1, math.min(#alts, MAX_ALT_TABS) do tabs[#tabs + 1] = alts[i] end
    tabs[#tabs + 1] = others
    for _, k in ipairs({ "new", "mail", "sale", "later", "looks" }) do tabs[#tabs + 1] = bucket[k] end
    tabs[#tabs + 1] = { key = "collections", kind = "collections", name = T("Collections"), icon = TAB_ICON.collections, always = true }
    tabs[#tabs + 1] = { key = "settings", kind = "settings", name = T("Settings"), icon = TAB_ICON.settings, always = true }
    for _, t in ipairs(tabs) do
        local n = t.entries and #t.entries or 0
        t.count = n
        -- every category is always there, dimmed when empty, so the menu never shifts (Paula,
        -- Dec 20: "keep the menu consistent ... I would want to see the category even if empty").
        -- Only per-character tabs come and go: an alt's tab shows when it has something here, and
        -- "Other characters" only past the alt limit.
        t.shown = t.always or n > 0 or t.kind == "me" or t.kind == "new" or t.kind == "mail" or t.kind == "sale" or t.kind == "later"
        t.empty = (t.entries and n == 0) and true or false
        -- one plain line on what's in it
        if t.kind == "me" or t.kind == "alt" then t.tip = N(n, "1 recipe for %s here", "%d recipes for %s here", t.name)
        elseif t.kind == "others" then t.tip = N(n, "1 recipe for your other characters", "%d recipes for your other characters")
        elseif t.kind == "new" then t.tip = N(n, "1 recipe for a character you haven't made yet", "%d recipes for a character you haven't made yet")
        elseif t.kind == "mail" then t.tip = N(n, "1 recipe in the mail, waiting to be learned", "%d recipes in the mail, waiting to be learned")
        elseif t.kind == "sale" then t.tip = N(n, "1 recipe to buy here and resell", "%d recipes to buy here and resell")
        elseif t.kind == "later" then t.tip = N(n, "1 recipe your characters can learn after a few more skill points", "%d recipes your characters can learn after a few more skill points")
        elseif t.kind == "looks" then t.tip = N(n, "1 look you haven't collected, sold here", "%d looks you haven't collected, sold here")
        elseif t.kind == "collections" then t.tip = T("What you haven't collected yet, in the game's Collections journal")
        else t.tip = T("One More Thing's settings") end
    end
    return tabs
end

-- The tab that opens by default: yours, or the first one with something in it
function ns.DefaultTab(tabs)
    if tabs[1] and tabs[1].count > 0 then return tabs[1].key end
    for _, t in ipairs(tabs) do if t.entries and t.count > 0 then return t.key end end
end

-- The banner's line: the top thing to do here ("Kendor Kabonka has 2 Cooking recipes for you")
function ns.TopAction(tabs)
    local tab
    for _, t in ipairs(tabs) do if t.entries and t.count > 0 then tab = t break end end
    if not tab then return nil end
    local top = tab.entries[1]
    if tab.kind == "mail" or top.kind == "mail" then
        return N(tab.count, "1 recipe in the mail, waiting to be learned", "%d recipes in the mail, waiting to be learned"), top
    end
    -- the line counts only what it names: the same vendor, profession and (under "Other
    -- characters") the same character (issue #136: "2 Enchanting recipes for Ash", one Ash's)
    local function For(e) local a = e.alts and e.alts[1] return (a and a.name) or e.forAlt end
    local n = 0
    for _, e in ipairs(tab.entries) do
        if e.who == top.who and e.prof == top.prof and (tab.kind ~= "others" or For(e) == For(top)) then n = n + 1 end
    end
    local who, prof = top.who or "?", top.prof or ""
    if tab.kind == "me" then
        if n == 1 then return T("%s has 1 %s recipe for you", who, prof), top end
        return T("%s has %d %s recipes for you", who, n, prof), top
    elseif tab.kind == "alt" then
        if n == 1 then return T("%s has 1 %s recipe for %s", who, prof, tab.name), top end
        return T("%s has %d %s recipes for %s", who, n, prof, tab.name), top
    elseif tab.kind == "others" then
        local name = For(top) or ""
        if n == 1 then return T("%s has 1 %s recipe for %s", who, prof, name), top end
        return T("%s has %d %s recipes for %s", who, n, prof, name), top
    elseif tab.kind == "new" then
        if n == 1 then return T("%s has 1 %s recipe for a new character", who, prof), top end
        return T("%s has %d %s recipes for a new character", who, n, prof), top
    elseif tab.kind == "sale" then
        if n == 1 then return T("%s has 1 %s recipe to resell", who, prof), top end
        return T("%s has %d %s recipes to resell", who, n, prof), top
    elseif tab.kind == "looks" then
        -- vendor looks (issue #125) are gear, not recipes
        if n == 1 then return T("%s sells 1 look you haven't collected", who), top end
        return T("%s sells %d looks you haven't collected", who, n), top
    elseif tab.kind == "later" then
        if n == 1 then return T("%s has 1 %s recipe for later", who, prof), top end
        return T("%s has %d %s recipes for later", who, n, prof), top
    end
    -- a kind with no line of its own gets none, never another kind's words (issue #136); the
    -- harness's top line sweep fails on it
    return nil, top
end

-- The Collections journal, from its tab: the game's own toggle, guarded (it isn't in every client)
function ns.OpenCollections()
    if InCombatLockdown and InCombatLockdown() then
        ns.Print(T("the Collections journal opens after the fight."))
        return false
    end
    if ToggleCollectionsJournal and pcall(ToggleCollectionsJournal) then return true end
    if C_AddOns and C_AddOns.LoadAddOn then pcall(C_AddOns.LoadAddOn, "Blizzard_Collections") end
    local journal = _G.CollectionsJournal
    if journal and journal.Show and pcall(journal.Show, journal) then return true end
    ns.Print(T("the Collections journal isn't available here."))
    return false
end

-- Your own tab wears the face of the character you're playing (issue #163), square (the game's
-- round mask read as a blue blob, Dec 20), over the race icon, which stays when the game can't
-- draw it. Setting liveFace. Returns whether the face is showing.
function ns.LiveFace(tex, empty)
    if not tex then return false end
    tex:Hide()
    if not (ns.db and ns.db.liveFace) or type(_G.SetPortraitTexture) ~= "function" then return false end
    if not pcall(_G.SetPortraitTexture, tex, "player", true) then return false end
    if tex.SetDesaturated then tex:SetDesaturated(empty and true or false) end
    tex:Show()
    return true
end

local cardTab                         -- the tabbed card's open tab (nil: the default one)
local ctabs = {}                      -- its tab buttons
ns.MemFrames("card tabs", function() return ctabs end)
ns.MemFrames("card tabs", function() return card and card.tabs end)
ns.MemFrames("the card", function() return card end)      -- (after its rows and tabs)
ns.MemFrames("others", function() return pill end)
ns.MemFrames("others", function() return recipeTip end)
local lastCardTabs = {}
local function GetCardTab(index)
    local tab = ctabs[index]
    if tab then return tab end
    tab = IconTab.Create(card)
    -- the player's own face (ns.LiveFace), over the icon
    tab.portrait = tab:CreateTexture(nil, "ARTWORK", nil, 1)
    tab.portrait:SetAllPoints()
    tab.portrait:Hide()
    -- right-click: the settings for what's in it (issue #85)
    tab:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    tab:SetScript("OnClick", function(self, button)
        local def = self.def
        if not def then return end
        if button == "RightButton" then ns.OpenSettings(ns.TabSection(def.kind)) return end
        if def.kind == "settings" then ns.OpenSettings() return end
        if def.kind == "collections" then ns.OpenCollections() return end
        if def.empty then return end
        -- compact: the open tab closes again, back to the slim banner
        if ns.db.compactCard and self.open then cardTab = "none" else cardTab = def.key end
        expanded, offset = StartOpen(), 0
        Layout()
    end)
    tab:SetScript("OnEnter", function(self)
        local def = self.def
        if not def then return end
        if def.empty then IconTab.Tip(self, def.name, T("Nothing here right now")) return end
        IconTab.Tip(self, def.name, def.tip, (self.open and ns.db.compactCard) and T("Click to close") or T("Click to open"))
    end)
    tab:SetScript("OnLeave", GameTooltip_Hide)
    ctabs[index] = tab
    return tab
end

-- Lays out the banner and the tabs; returns the open tab's rows (or nil: just the banner)
local function LayoutTabs(tabs, headExtra)
    lastCardTabs = tabs
    local byKey = {}
    for _, t in ipairs(tabs) do byKey[t.key] = t end
    -- the open tab: the one you picked while it still has something, else the default
    local open
    if cardTab == "none" and ns.db.compactCard then
        open = nil
    elseif cardTab and byKey[cardTab] and byKey[cardTab].count > 0 then
        open = cardTab
    else
        open = ns.DefaultTab(tabs)
    end
    if cardTab ~= "none" then cardTab = open end
    local shown = {}
    for _, t in ipairs(tabs) do if t.shown then shown[#shown + 1] = t end end
    -- as many as there are, sized to fit the card's width
    local step = math.min(IconTab.SIZE + 8, math.floor((W() - 28 + 8) / math.max(1, #shown)))
    local size = step - 8
    for _, b in ipairs(ctabs) do b:Hide(); b.def = nil end
    for i, t in ipairs(shown) do
        local b = GetCardTab(i)
        b.def, b.key, b.open = t, t.key, (t.key == open)
        b:SetSize(size, size)
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", 14 + (i - 1) * step, -50 - headExtra)
        b.portrait:Hide()
        -- an empty category: dimmed, and its tooltip says so
        IconTab.Look(b, t.portrait and ns.PortraitIcon(ns.me) or t.icon, b.open, t.empty)
        if t.portrait then ns.LiveFace(b.portrait, t.empty) end
        b.count:SetText((t.entries and t.count > 0) and tostring(t.count) or "")
        b:Show()
    end
    return open and byKey[open].entries or nil, tabs, open
end

function Layout()  -- (the local declared at the top)
    card.inLayout = true
    for _, row in ipairs(rows) do row:Hide(); row.errand, row.variants = nil, nil end
    for _, text in ipairs(groups) do text:HideAll() end
    card.more:Hide()
    card.showAll:Hide()

    -- What the rows are for: you (ready or soon), a character of yours, a new character, to sell
    local function Counts(list)
        local r, a, n, sa, d, m, l = 0, 0, 0, 0, 0, 0, 0
        for _, e in ipairs(list) do
            if e.sale then sa = sa + 1
            elseif e.later then l = l + 1
            elseif e.mailed then m = m + 1
            elseif (e.dungeon or e.zoneDrop) and not e.forAlt then d = d + 1
            elseif e.newChar then n = n + 1
            elseif e.forAlt then a = a + 1
            elseif e.ready then r = r + 1 end
        end
        return r, a, n, sa, d, m, l, #list - r - a - n - sa - d - m - l
    end
    local readyCount, altCount, newCount, saleCount, dungeonCount, mailedCount, laterCount, soonCount = Counts(currentList)
    local summary = readyCount .. " ready now"
    if soonCount > 0 then summary = summary .. ", " .. soonCount .. " coming soon" end
    if altCount > 0 then summary = summary .. ", " .. altCount .. " for your alts" end
    if mailedCount > 0 then summary = summary .. ", " .. mailedCount .. " in the mail" end
    if newCount > 0 then summary = summary .. ", " .. newCount .. " for a new character" end
    local zoneCount = 0
    for _, e in ipairs(currentList) do if e.zoneDrop and not (e.sale or e.later or e.newChar or e.forAlt or e.mailed) then zoneCount = zoneCount + 1 end end
    if dungeonCount - zoneCount > 0 then summary = summary .. ", " .. (dungeonCount - zoneCount) .. " in a dungeon" end
    if zoneCount > 0 then summary = summary .. ", " .. zoneCount .. " to farm in this zone" end
    if saleCount > 0 then summary = summary .. ", " .. saleCount .. " to resell" end
    if laterCount > 0 then summary = summary .. ", " .. laterCount .. " for later" end
    -- the tabbed card's banner: who you are and how much is here for you, then the top thing to do
    local tabbed = ns.db.cardTabs and true or false
    local cardTabs, topAction
    card.bannerWay:Hide()
    if tabbed then
        cardTabs = ns.CardTabs(currentList)
        local mine = cardTabs[1].count
        -- vendor looks are for you too: count them in the title
        for _, t in ipairs(cardTabs) do if t.kind == "looks" then mine = mine + (t.count or 0) end end
        local name = MyName()
        local title = (mine == 0 and T("%s: nothing for you here", name)) or (mine == 1 and T("%s: 1 thing here", name))
            or T("%s: %d things here", name, mine)
        card.icon:SetTexture(ns.BANNER_ICON)
        local action
        action, topAction = ns.TopAction(cardTabs)
        -- (the title shares its line with the waypoint, fold and close buttons)
        card.title:SetText(title)
        card.titleFull = ns.FitText(card.title, title, W() - 40 - 74) and title or nil
        card.subtitle:SetText(action or "")
        if topAction and topAction.mapID and topAction.x and topAction.y then
            card.bannerWay.errand = topAction
            card.bannerWay:Show()
        end
    else
        card.icon:SetTexture(ns.ICON)
        card.title:SetText("One more thing")
        card.titleFull = nil
        card.subtitle:SetText((currentZone or "Here") .. "  ·  " .. summary)
    end
    -- a long summary wraps to a second line inside the card, and the list moves down to fit
    -- (it ran past the edge in Stormwind, Dec 13). The title starts 40 in; the gear and close
    -- buttons take the top right, but the second line sits below them.
    card.subtitle:SetWidth(W() - 40 - 16)
    card.subtitle:SetJustifyH("LEFT")
    card.subtitle:SetWordWrap(true)
    -- (up to three lines: everything at once in a long-named place needs them, #42)
    if card.subtitle.SetMaxLines then card.subtitle:SetMaxLines(3) end
    local lines = card.subtitle.GetNumLines and card.subtitle:GetNumLines()
    if not lines or lines < 1 then lines = (card.subtitle:GetStringHeight() or 14) > 18 and 2 or 1 end
    local headExtra = (math.min(lines, 3) - 1) * 13

    -- Compact: the list below the bar is only the open category's (or nothing)
    local compact = ns.db.compactCard and true or false
    local full = currentList
    local list = full
    for _, tab in ipairs(card.tabs) do tab:Hide() end
    for _, b in ipairs(ctabs) do b:Hide() end
    card.tabGear:Hide()
    card.gear:SetShown(not compact and not tabbed)
    local openTab
    if tabbed then
        -- one list at a time: the open tab's (issue #75)
        local entries
        local _
        entries, _, openTab = LayoutTabs(cardTabs, headExtra)
        list = entries or {}
        compact = true    -- (the list sits under the row of tabs)
    end
    laterTabOpen = (tabbed and openTab == "later") and true or false
    if tabbed then
        -- (laid out above)
    elseif compact then
        local recipes, mail = {}, {}
        for _, e in ipairs(full) do
            if e.mailed or e.kind == "mail" then mail[#mail + 1] = e else recipes[#recipes + 1] = e end
        end
        local byKey = { recipes = recipes, mail = mail }
        if compactTab and #byKey[compactTab] == 0 then compactTab = nil end
        list = compactTab and byKey[compactTab] or {}
        local x = 14
        for _, tab in ipairs(card.tabs) do
            local n = #byKey[tab.key]
            if n > 0 then
                tab:ClearAllPoints()
                tab:SetPoint("TOPLEFT", x, -50 - headExtra)
                tab.count:SetText(tostring(n))
                tab.border:SetShown(compactTab == tab.key)
                tab:Show()
                x = x + 42
            end
        end
        card.tabGear:ClearAllPoints()
        card.tabGear:SetPoint("TOPLEFT", x, -50 - headExtra)
        card.tabGear:Show()
    end
    local sReady, sAlt, sNew, sSale, sDungeon, sMailed, sLater, sSoon = Counts(list)
    currentList = list   -- (the sections below read the shown list; put back at the end)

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
            local isFor = e.sale and "sale" or e.later and "later" or e.newChar and "new" or e.forAlt and "alt" or e.dungeon and "dungeon" or e.zoneDrop and "zone" or nil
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
                if ns.StartsFolded(key) then isFolded = not (ns.db.opened and ns.db.opened[key]) end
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
    if sReady > 0 and (sSoon + sAlt + sMailed + sNew + sSale + sDungeon + sLater) > 0 then
        local head = { kind = "soon", h = 32, text = "Available now", tip = "Waypoints for everything available now" }
        items[#items + 1] = head
        head.members = Collect(true, nil, true)
    else
        Collect(true)
    end
    if sSoon > 0 then
        local head = { kind = "soon", h = 32, text = "Coming soon", tip = "Waypoints for everything coming soon" }
        items[#items + 1] = head
        head.members = Collect(false, nil, true)
    end
    local function Section(count, text, tip, wantFor)
        if count == 0 then return end
        -- the tabbed card: the tab already says who these are for (#75)
        if tabbed and openTab ~= "me" then Collect(nil, wantFor) return end
        local head = { kind = "soon", h = 32, text = text, tip = tip }
        items[#items + 1] = head
        head.members = Collect(nil, wantFor, true)
    end
    local sZone = 0
    for _, e in ipairs(list) do if e.zoneDrop and not (e.sale or e.later or e.newChar or e.forAlt) then sZone = sZone + 1 end end
    Section(sDungeon - sZone, "In a dungeon here", "Waypoints to the dungeon entrances", "dungeon")
    Section(sZone, "Drops in this zone", "Waypoints to the mobs, nearest first", "zone")
    Section(sAlt + sMailed, "For your other characters", "Waypoints for everything for your other characters", "alt")
    Section(sNew, "For a new character", "Waypoints for everything for a new character", "new")
    Section(sSale, "Buy to resell on the auction house", "Waypoints to the vendors who sell these", "sale")
    Section(sLater, "Later, for your other characters", "Waypoints for what your other characters will need later", "later")
    currentList = full

    -- What counts as something on the card: a row, or a folded heading (which stands for its
    -- rows). Headings with nothing of theirs below them are trimmed from the bottom; a folded
    -- one must stay (they all vanished once, Dec 12).
    local function Content(it) return it.kind == "row" or (it.kind == "group" and it.folded) end

    -- Which of them fit: the first MAX_ROWS rows, or a scrolling window when showing all
    local first, last = 1, #items
    local view = ViewHeight()
    if expanded then
        local maxOffset = 0
        local used = 0
        for i = #items, 1, -1 do        -- the furthest you can scroll and still fill the view
            used = used + items[i].h
            if used > view then maxOffset = i; break end
        end
        offset = math.max(0, math.min(offset, maxOffset))
        first = offset + 1
        used = 0
        for i = first, #items do
            if used + items[i].h > view then last = i - 1; break end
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

    local top = -48 - headExtra
    local y = compact and (top - TABS_HEIGHT) or top
    local drawn = {}                  -- what this layout put on the card, top to bottom (for the tests)
    local rowIndex, groupIndex, shownRows = 0, 0, 0
    for i = first, math.min(last, #items) do
        local item = items[i]
        local e = item.e
        if item.kind == "group" then
            groupIndex = groupIndex + 1
            drawn[#drawn + 1] = item
            local group = GetGroup(groupIndex)
            local label = (e.forAlt or e.learnProf or e.look) and e.prof or string.format("%s  |cff9d9d9d%d|r", e.prof, e.rank or 0)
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
            if char and ns.Collection and ns.db.showCollection ~= false then known, total = ns.Collection(e.prof, char) end
            if e.demoCollection and ns.db.showCollection ~= false then known, total = e.demoCollection[1], e.demoCollection[2] end
            if e.look then known, total = nil, nil end   -- vendor looks: no profession to count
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
            local ringKey, hex, label = ns.SkillColor(e)
            local icons = ns.RowIcons()
            -- icons on (issue #214): the skill color is a ring around the recipe's icon, not words
            row.ringKey = icons and ringKey or nil
            row.ring:Set(row.ringKey)
            row.skill:SetText((hex and not icons) and ("|cff" .. hex .. label .. "|r") or "")
            -- each line fits beside the buttons, or is cut with "…" (the tooltip has all of it, #42)
            local rowWidth = row:GetWidth()
            local nameRoom = rowWidth - NAME_LEFT - SUB_RIGHT - 6 - TextWidth(row.skill)
            if g then
                local open = openGroups[g.key]
                ns.FitText(row.name, string.format("|c%s%s|r  |cff9d9d9d%d versions %s|r", color, g.base, #g.members,
                    open and "(click to close)" or "(click to see them)"), nameRoom)
            else
                ns.FitText(row.name, "|c" .. color .. (e.recipe or e.name or "?") .. "|r", nameRoom, e.only and ("  " .. ns.ONLY_ICON) or nil)
            end
            local sub = SubLine(e, icons)
            local words = icons and SubLine(e) or sub
            local subRoom = rowWidth - NAME_LEFT - SUB_RIGHT
            local cut = ns.FitText(row.sub, sub, subRoom)
            -- icons on: notes go to the tooltip, last first, before anything is cut short (#214)
            if icons and cut then
                local parts, from = {}, 1
                while true do
                    local at = sub:find("  ·  ", from, true)
                    parts[#parts + 1] = sub:sub(from, (at or 0) - 1)
                    if not at then break end
                    from = at + #"  ·  "
                end
                -- (the first part and who has it stay: the card's point is where to go)
                local who = SourceCue(e)
                local at = #parts
                while cut and at > 1 do
                    if parts[at] ~= who then
                        table.remove(parts, at)
                        cut = ns.FitText(row.sub, table.concat(parts, "  ·  "), subRoom)
                    end
                    at = at - 1
                end
            end
            -- (icons on: the tooltip always has the words, issue #214; off: only when it's cut short)
            row.subFull = (cut or icons) and words or nil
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
            -- icons on (issue #214): our map pin for the waypoint; hide (and an unstarred star) on hover
            row.starred = starred
            row.way:SetNormalTexture(icons and ns.BANNER_ICON or "Interface\\Icons\\INV_Misc_Map02")
            if icons and hoveredRow ~= row then row:HideButtons() else row:ShowButtons() end
            row:Show()
            y = y - ROW_HEIGHT
        end
    end

    -- Showing all: the card keeps one height while you scroll (it jumped as headings went by)
    if expanded then
        local total = 0
        for _, it in ipairs(items) do total = total + it.h end
        if total > view then y = math.min(y, top - (compact and TABS_HEIGHT or 0) - view) end
    end
    card.listUsed = (top - (compact and TABS_HEIGHT or 0)) - y   -- (how tall the list is now, for a drag)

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
    -- compact with nothing open: just the bar and its buttons, no footer
    local slim = compact and not (tabbed and openTab or (not tabbed and compactTab)) and #full > 0
    card.allButton:SetShown(not slim)
    card.doneButton:SetShown(not slim)
    card.firstRow = rows[1] and rows[1]:IsShown() and rows[1] or (slim and (tabbed and ctabs[1] or card.tabs[1])) or card.allButton
    shownList = list   -- ("Waypoints to all": what the open list shows)
    if ns.Gamepad and card:IsShown() then ns.Gamepad.Rescan() end
    card:SetHeight(slim and (-y + 8) or (-y + 42 + (ns.Gamepad and ns.Gamepad.FooterHeight(card) or 0)))
    local others = altCount + newCount + saleCount + dungeonCount
    pill.summary = (readyCount == 0 and others > 0)
        and string.format("%d for later", others) or string.format("%d ready now", readyCount)
    local waiting = readyCount > 0 and readyCount or others
    pill.count:SetText(waiting > 0 and tostring(waiting) or "")
    card.inLayout = nil
    lastItems, lastDrawn = items, drawn
    -- fold all / open all: once there's more than one heading to fold
    local heads, anyOpen = 0, false
    for _, it in ipairs(items) do
        if it.kind == "group" and it.foldKey then heads = heads + 1; anyOpen = anyOpen or not it.folded end
    end
    card.foldAll.anyOpen = anyOpen
    card.foldAll:SetNormalTexture(anyOpen and "Interface\\Buttons\\UI-MinusButton-Up" or "Interface\\Buttons\\UI-PlusButton-Up")
    card.foldAll:ClearAllPoints()
    card.foldAll:SetPoint("RIGHT", card.bannerWay:IsShown() and card.bannerWay or card.gear:IsShown() and card.gear or card.close, "LEFT", -4, 0)
    card.foldAll:SetShown(heads > 1)
    -- the row menu stays only while its row still shows the same recipe (issue #167)
    if ns.RowMenu then ns.RowMenu.AfterLayout() end
end

-- Fold every heading on the card (shut = true), or open every one, "Later" too (issue #65)
function ns.FoldAll(shut)
    ns.db.folded = ns.db.folded or {}
    ns.db.opened = ns.db.opened or {}
    for _, it in ipairs(lastItems or {}) do
        if it.kind == "group" and it.foldKey then
            if ns.StartsFolded(it.foldKey) then
                ns.db.opened[it.foldKey] = (not shut) or nil
            else
                ns.db.folded[it.foldKey] = shut and true or nil
            end
        end
    end
    Layout()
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
    local count = ns.WaypointAll((ns.db.cardTabs and shownList) or currentList)
    if count > 0 then
        ns.Print(string.format("set %d waypoint%s.", count, count == 1 and "" or "s"))
    end
end

function ns.ShowCard(list, zone, opened)
    Build()
    if ns.Calm then ns.Calm.Shown() end   -- (a pop-up marks itself after this, in ns.Check)
    if opened and ns.Gamepad then ns.Gamepad.WantFocus(card) end
    currentList, currentZone = list or {}, zone
    expanded, offset = StartOpen(), 0      -- a new arrival starts short and sweet
    compactTab = nil                 -- (compact: just the bar)
    cardTab = nil                    -- (tabbed: the default tab)
    wipe(openGroups)
    Layout()
    PlaceAtSaved(card)
    pill:Hide()
    CancelFadeOut()
    card:SetAlpha(0)
    card:Show()
    card.fade:Play()
    StartCollapseTimer()
end

-- instant: no fade (a fight starting, issue #204: never a fading window in combat)
function ns.Collapse(instant)
    if ns.RowMenu then ns.RowMenu.Close() end
    if not card or not card:IsShown() then return end
    if collapseTimer then collapseTimer:Cancel(); collapseTimer = nil end
    local function Gone()
        card.quietHide = true; card:Hide(); card.quietHide = nil
        card:SetAlpha(1)
        if #currentList > 0 and ns.db.keepPill then PlacePill(); pill:Show() end
    end
    local fighting = InCombatLockdown and InCombatLockdown()
    if instant or fighting or not card.fadeOut then
        CancelFadeOut()
        Gone()
        return
    end
    if card.fadeOut:IsPlaying() then return end   -- already on its way out
    if card.fade:IsPlaying() then card.fade:Stop() end
    card.fadeDone = Gone
    card.fadeOut:Play()
end

function ns.Expand()
    if not card then return end
    if ns.Calm then ns.Calm.Shown() end
    if ns.Gamepad then ns.Gamepad.WantFocus(card) end
    pill:Hide()
    CancelFadeOut()
    ns.RefreshCard(true)
    card:SetAlpha(0)
    card:Show()
    card.fade:Play()
    StartCollapseTimer()
end

-- Is the card up? (What's new waits until it isn't, issue #166)
function ns.CardShown() return card ~= nil and card:IsShown() or false end

function ns.HideAll()
    if ns.RowMenu then ns.RowMenu.Close() end
    if collapseTimer then collapseTimer:Cancel(); collapseTimer = nil end
    CancelFadeOut()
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

-- The preview: one example of everything the card can say (Paula, Dec 13: "an example detail
-- for each of our features"). Your own name and ranks where we can read them, and one of your
-- other characters' names (Rime if there isn't one yet).
function ns.ShowDemo()
    local mapID, _, _, zone = ns.Here()
    local profs = ns.Professions and ns.Professions() or {}
    local function Rank(name, fallback) local p = profs[name] return (p and p.rank) or fallback end
    local function Icon(name, fallback) local p = profs[name] return (p and p.icon) or fallback end
    local me = (UnitName and UnitName("player")) or "Kaldares"
    local alt = "Rime"
    for key, char in pairs(ns.db.chars or {}) do
        local n = char.name or key:match("^[^-]+")
        if n and n ~= me then alt = n break end
    end
    local level = (UnitLevel and tonumber(UnitLevel("player"))) or 12
    local cook, aid = Rank("Cooking", 115), Rank("First Aid", 83)
    local alch = Rank("Alchemy", 100)
    local cookIcon = Icon("Cooking", "Interface\\Icons\\INV_Misc_Food_15")
    local aidIcon = Icon("First Aid", "Interface\\Icons\\Spell_Holy_SealOfSacrifice")
    local alchIcon = Icon("Alchemy", "Interface\\Icons\\Trade_Alchemy")
    local scroll = "Interface\\Icons\\INV_Scroll_03"
    local n = 0
    local function E(t)
        n = n + 1
        t.ignoreKey, t.mapID = "demo" .. n, mapID
        t.x, t.y = t.x or (0.48 + n * 0.004), t.y or 0.5
        t.icon = t.icon or scroll
        t.quality = t.quality or 1
        return t
    end
    local altAlts = { { name = alt, rank = 192 } }
    local list = {
        demo = true,
        -- yours, now: a vendor recipe with a skill-up, a price and an auction margin; pinned
        E{ kind = "vendor", recipe = "Succulent Pork Ribs", prof = "Cooking", rank = cook, profIcon = cookIcon, req = 110,
           ready = true, cost = ns.Money(360), exactPrice = true, margin = 7400, pinned = true, yellowAt = 130, grayAt = 150,
           who = "Kendor Kabonka", demoCollection = { 17, 100 } },
        -- taught by a quest
        E{ kind = "vendor", recipe = "Strider Stew", prof = "Cooking", rank = cook, profIcon = cookIcon, req = 85, ready = true,
           quest = "Easy Strider Living", questLevel = 9, who = "Alanndarian Nightsong", yellowAt = 110, grayAt = 130 },
        -- a trainer, and one that raises your skill cap
        E{ kind = "trainer", recipe = "Wool Bandage", prof = "First Aid", rank = aid, profIcon = aidIcon, req = 80, ready = true,
           cost = ns.Money(250), who = "Shaina Fuller", yellowAt = 105, grayAt = 125, demoCollection = { 3, 25 } },
        -- where to raise a capped skill: here, a book a vendor sells (issue #86)
        E{ kind = "vendor", recipe = "Expert First Aid - Under Wraps", itemID = 16084, prof = "First Aid", rank = 150, capMax = 150,
           profIcon = aidIcon, req = 150, ready = true, capped = true, rankUp = 225, cost = ns.Money(9000), exactPrice = true,
           ahToo = true, zone = "Arathi Highlands", who = "Deneb Walker" },
        -- limited stock
        E{ kind = "vendor", recipe = "Elixir of Wisdom", prof = "Alchemy", rank = alch, profIcon = alchIcon, req = 90, ready = true,
           cost = ns.Money(225), exactPrice = true, limited = true, who = "Ulthir", yellowAt = 110, grayAt = 130,
           demoCollection = { 28, 136 } },
        -- coming soon: skill to go, the gem (only one vendor sells it), and your level
        E{ kind = "vendor", recipe = "Superior Mana Potion", prof = "Alchemy", rank = alch, profIcon = alchIcon, req = 260,
           reqSure = true, ready = false, only = "Ulthir", limited = true, cost = ns.Money(12000), exactPrice = true,
           quality = 2, who = "Ulthir" },
        E{ kind = "trainer", recipe = "Heavy Wool Bandage", prof = "First Aid", rank = aid, profIcon = aidIcon, req = 80,
           ready = false, levelAhead = level + 2, cost = ns.Money(500), who = "Shaina Fuller" },
        -- in a dungeon here
        E{ kind = "drop", recipe = "Recipe: Rumsey Rum", prof = "Cooking", rank = cook, profIcon = cookIcon, req = 100,
           ready = true, dungeon = "The Deadmines", who = "Defias Pirate" },
        -- for your other characters: a mob drop, one in the mail, one for later
        E{ kind = "drop", recipe = "Enchant Bracer - Minor Spirit", prof = "Enchanting", forAlt = alt, alts = altAlts,
           rank = 192, req = 60, who = "Greymist Coastrunner", resale = 9500, demoCollection = { 47, 176 } },
        E{ kind = "vendor", recipe = "Enchant Bracer - Deflection", prof = "Enchanting", forAlt = alt, alts = altAlts,
           mailed = alt, rank = 192, req = 235, who = "Mythrin'dir" },
        E{ kind = "vendor", recipe = "Lesser Wizard Oil", prof = "Enchanting", forAlt = alt, later = true, alts = altAlts,
           rank = 192, req = 200, itemID = 1, bind = "equip", who = "Vaean" },
        -- for a character you haven't made yet
        E{ kind = "vendor", recipe = "Fine Leather Gloves", prof = "Leatherworking", forAlt = "new", newChar = true,
           alts = {}, req = 75, who = "Telonis" },
        -- to resell on the auction house
        E{ kind = "vendor", recipe = "Blue Linen Robe", prof = "Tailoring", forAlt = "sale", sale = true, alts = {},
           margin = 5341, cost = ns.Money(300), who = "Elynna" },
    }
    for _, e in ipairs(list) do if e.rank and e.req and e.ready ~= false and not e.forAlt then e.ready = e.req <= e.rank or e.capped end end
    ns.db.opened = ns.db.opened or {}
    ns.db.opened["later:Enchanting"] = true      -- (so the "later" example shows)
    ns.ShowCard(list, (zone or "Somewhere") .. " (preview)")
    if not ns.db.compactCard then expanded, offset = true, 0; Layout() end   -- (all of it, scrolling)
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
function ns._RowRing(row) return row.ring.key, row.ring.dashed end   -- (tests: the skill ring, issue #214)
function ns._RowWidth() return rows[1] and rows[1]:GetWidth() end
function ns._HeadCounts() local out = {} for _, g in ipairs(groups) do if g:IsShown() then out[#out + 1] = { name = g:GetText(), count = g.count:IsShown() and g.count:GetText() or nil, bar = g.barBg:IsShown() or g.pbar:IsShown(), styled = g.pbar:IsShown() } end end return out end
function ns._PillFrame() return pill end
function ns._RowTop()   -- (tests: where the first thing under the header sits; the y of its last SetPoint)
    local f = card.sections[1].line:IsShown() and card.sections[1].line or rows[1]
    local p = f and f._points and f._points[#f._points]
    return p and p[#p]
end
function ns._Tabs() local out = {} for _, t in ipairs(card.tabs) do if t:IsShown() then out[#out + 1] = { key = t.key, count = t.count:GetText(), open = t.border:IsShown(), button = t } end end return out end
function ns._Rows() local out = {} for _, r in ipairs(rows) do if r:IsShown() and r.errand then out[#out + 1] = r end end return out end
function ns._RowNames() local out = {} for _, r in ipairs(rows) do if r:IsShown() and r.name then out[#out + 1] = r.name:GetText() end end return out end
function ns.RefreshCardList(list) currentList = list or currentList; Layout() end
function ns._CardTabs()
    local out = {}
    for _, b in ipairs(ctabs) do
        if b:IsShown() and b.def then
            out[#out + 1] = { key = b.key, kind = b.def.kind, name = b.def.name, count = b.count:GetText(), open = b.open,
                button = b, icon = b.iconPath, tip = b.def.tip, entries = b.def.entries, empty = b.def.empty }
        end
    end
    return out, lastCardTabs
end
function ns._BannerWay() return card.bannerWay end

---------------------------------------------------------------------------
-- The row menu (issue #167, Paula, Dec 31: "I love a good right click menu but we don't want to
-- remove functionality that exists today, people would be mad"; an idea from EasyFind, the idea
-- only). Right-click a row for a short menu: first what the row's click and buttons already do
-- (see versions, Waypoint, Star, Hide), through the same functions, then what no button does:
-- Link in chat, Wowhead link, Show on map. It adds a second way in and replaces nothing: every
-- click and button works as before, and with the setting off (rowMenu) right-click does nothing,
-- as in v0.10.33. An item that can't work for a row (no spot, no link yet, an item only Forever
-- has) isn't in its menu. Never in combat; a fight closes it.
--
-- Our own small frame, not the game's menus: MenuUtil isn't in Forever's API documentation
-- (data/sources/api) and UIDropDownMenu is known to taint, so neither is safe to build on. A
-- controller opens it with the "Row menu" key binding (Gamepad.lua).
---------------------------------------------------------------------------
local RM = {}
ns.RowMenu = RM
local menu, copyFrame
ns.MemFrames("row menu", function() return menu end)
ns.MemFrames("others", function() return copyFrame end)
local MENU_PAD, ITEM_HEIGHT, MENU_MIN, MENU_MAX = 8, 18, 120, 240
-- Room between the border and the words, on both sides, like the game's own menus (issue #205);
-- the highlight stays MENU_EDGE inside the border
local MENU_TEXT_ROOM, MENU_EDGE = 12, 2
-- Wowhead's classic site (the addon had no Wowhead links before); ids from here up are Forever's
-- own items and spells, which Wowhead doesn't have, so those rows get no link
local WOWHEAD = "https://www.wowhead.com/classic/%s=%d"
local WOWHEAD_MAX_ID = 200000

local function InCombat() return InCombatLockdown and InCombatLockdown() end
local function Clean(v)
    if type(v) ~= "string" or (issecretvalue and issecretvalue(v)) then return nil end
    return v
end

-- The row's link for the chat: its recipe item, else its recipe spell. Nil when the game can't
-- make one yet (an item it hasn't loaded: ask for it, and the next menu has it)
local function ChatLink(e)
    if e.itemID then
        if not (C_Item and C_Item.GetItemInfo) then return nil end
        local ok, _, link = pcall(C_Item.GetItemInfo, e.itemID)
        link = ok and Clean(link)
        if link and link:find("|H", 1, true) then return link end
        if C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, e.itemID) end
        return nil
    end
    if e.learnID and C_Spell and C_Spell.GetSpellLink then
        local ok, link = pcall(C_Spell.GetSpellLink, e.learnID)
        link = ok and Clean(link)
        if link and link:find("|H", 1, true) then return link end
    end
    return nil
end
local function CanSendLink()
    if ChatFrameUtil and (ChatFrameUtil.InsertLink or ChatFrameUtil.OpenChat) then return true end
    if ChatEdit_InsertLink then return true end
    if ChatFrame_OpenChat then return true end
    return false
end
-- Into the chat box you're typing in, or a new one with the link in it
local function SendLink(link)
    local done = false
    if ChatFrameUtil and ChatFrameUtil.InsertLink then
        local ok, v = pcall(ChatFrameUtil.InsertLink, link)
        done = ok and v
    elseif ChatEdit_InsertLink then
        local ok, v = pcall(ChatEdit_InsertLink, link)
        done = ok and v
    end
    if done then return true end
    if ChatFrameUtil and ChatFrameUtil.OpenChat then return (pcall(ChatFrameUtil.OpenChat, link)) end
    if ChatFrame_OpenChat then return (pcall(ChatFrame_OpenChat, link)) end
    return false
end

function ns.WowheadURL(e)
    local id, kind = e.itemID, "item"
    if type(id) ~= "number" then id, kind = e.learnID, "spell" end
    if type(id) ~= "number" or id <= 0 or id >= WOWHEAD_MAX_ID then return nil end
    return string.format(WOWHEAD, kind, id)
end

local function HasSpot(e) return e.mapID and e.x and e.y and true or false end
local function CanShowMap(e)
    if not HasSpot(e) then return false end
    if OpenWorldMap then return true end
    if WorldMapFrame and WorldMapFrame.SetMapID and ShowUIPanel then return true end
    return false
end
local function ShowMap(e)
    if OpenWorldMap then
        if pcall(OpenWorldMap, e.mapID) then return true end
    end
    if WorldMapFrame and WorldMapFrame.SetMapID and ShowUIPanel then
        return (pcall(function() ShowUIPanel(WorldMapFrame); WorldMapFrame:SetMapID(e.mapID) end))
    end
    return false
end

-- A small window with the link selected: an addon can't write the clipboard, so you press Ctrl+C
function ns.ShowCopyLink(url)
    if InCombat() or type(url) ~= "string" then return false end
    if not copyFrame then
        local f = CreateFrame("Frame", "OneMoreThingCopyLink", UIParent, "BackdropTemplate")
        f:SetFrameStrata("DIALOG")
        f:SetSize(360, 86)
        f:SetPoint("CENTER", UIParent, "CENTER", 0, 120)
        f:SetClampedToScreen(true)
        f:EnableMouse(true)
        f:Hide()
        ns.ApplyStyle(f, 0.96)
        if UISpecialFrames then tinsert(UISpecialFrames, "OneMoreThingCopyLink") end
        f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        f.title:SetPoint("TOPLEFT", 12, -12)
        f.close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
        f.close:SetSize(24, 24)
        f.close:SetPoint("TOPRIGHT", -3, -3)
        f.close:SetScript("OnClick", function() f:Hide() end)
        f.box = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
        f.box:SetSize(328, 20)
        f.box:SetPoint("TOPLEFT", 18, -34)
        f.box:SetAutoFocus(false)
        f.box:SetFontObject(ChatFontNormal)
        f.box:SetScript("OnEscapePressed", function() f:Hide() end)
        f.box:SetScript("OnEnterPressed", function() f:Hide() end)
        -- whatever is typed, the link stays as it was, selected
        f.box:SetScript("OnTextChanged", function(self, userInput)
            if userInput and f.url and self:GetText() ~= f.url then self:SetText(f.url); self:HighlightText() end
        end)
        f.hint = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        f.hint:SetPoint("TOPLEFT", 12, -62)
        f:SetScript("OnHide", function() if f.box.ClearFocus then f.box:ClearFocus() end end)
        copyFrame = f
    end
    local f = copyFrame
    f.title:SetText(T("Wowhead link"))
    f.hint:SetText(T("Press Ctrl+C to copy, then Escape."))
    f.url = url
    f.box:SetText(url)
    f:Show()
    f.box:SetFocus()
    f.box:HighlightText()
    return true
end
function ns._CopyLink() return copyFrame end   -- (tests)

-- What this row's menu offers: { key = English words, text = in your language, run = function }
local function MenuItems(e, g)
    local out = {}
    local function Add(key, run) out[#out + 1] = { key = key, text = T(key), run = run } end
    if g then Add(openGroups[g.key] and "Close versions" or "See versions", function() RowClick(e, g) end) end
    if HasSpot(e) then Add("Waypoint", function() RowClick(e) end) end
    Add(RowStarred(e, g) and "Remove star" or "Star", function() RowStar(e, g) end)
    Add("Hide", function() RowHide(e, g) end)
    if not g then   -- (a group's versions are different items: link one from its own row)
        local link = CanSendLink() and ChatLink(e)
        if link then Add("Link in chat", function() SendLink(link) end) end
        local url = ns.WowheadURL(e)
        if url then Add("Wowhead link", function() ns.ShowCopyLink(url) end) end
    end
    if CanShowMap(e) then Add("Show on map", function() ShowMap(e) end) end
    return out
end

local function MenuItem(i)
    local b = menu.items[i]
    if b then return b end
    b = CreateFrame("Button", nil, menu)
    b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.text:SetPoint("LEFT", MENU_TEXT_ROOM - MENU_EDGE, 0)
    b.text:SetJustifyH("LEFT")
    b:SetScript("OnClick", function(self)
        local run = self.run
        RM.Close()
        if run and not InCombat() then run() end
    end)
    menu.items[i] = b
    return b
end

local function MenuFrame()
    if menu then return menu end
    menu = CreateFrame("Frame", "OneMoreThingRowMenu", UIParent, "BackdropTemplate")
    menu:SetFrameStrata("DIALOG")
    menu:SetClampedToScreen(true)
    menu:EnableMouse(true)
    menu:Hide()
    ns.ApplyStyle(menu, 0.96)
    if UISpecialFrames then tinsert(UISpecialFrames, "OneMoreThingRowMenu") end   -- (Escape)
    menu.title = menu:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    menu.title:SetJustifyH("LEFT")
    menu.title:SetWordWrap(false)
    menu.items = {}
    menu:RegisterEvent("PLAYER_REGEN_DISABLED")
    pcall(menu.RegisterEvent, menu, "GLOBAL_MOUSE_DOWN")
    menu:SetScript("OnEvent", function(self, event)
        if event == "PLAYER_REGEN_DISABLED" then
            RM.Close()
            if copyFrame then copyFrame:Hide() end
        elseif event == "GLOBAL_MOUSE_DOWN" and RM.IsOpen() then
            -- a click anywhere else closes it (its own row toggles it on the click itself)
            if not self:IsMouseOver() and not (self.row and self.row:IsMouseOver()) then RM.Close() end
        end
    end)
    menu:SetScript("OnHide", function() RM.Close() end)   -- (Escape, or the controller's B)
    return menu
end

function RM.Open(row)
    if not (ns.db and ns.db.rowMenu) or InCombat() then return false end
    local e = row and row.errand
    if not e then return false end
    local g = row.variants
    local list = MenuItems(e, g)
    local m = MenuFrame()
    HideMakes()
    GameTooltip_Hide()
    m.row, m.errandKey, m.groupKey = row, e.ignoreKey, g and g.key
    m.shown = {}
    local widest = 0
    for i, it in ipairs(list) do
        local b = MenuItem(i)
        b.run, b.key = it.run, it.key
        b.text:SetText(it.text)
        widest = math.max(widest, TextWidth(b.text))
        m.shown[i] = { key = it.key, text = it.text, button = b }
    end
    for i = #list + 1, #m.items do m.items[i]:Hide() end
    local title = g and g.base or e.recipe or e.name or ""
    m.title:SetText(title)
    -- the words start MENU_TEXT_ROOM inside the border in either style, and end as far from the other side
    local inset = ns.StyleInset and ns.StyleInset() or 1
    local room = inset + MENU_TEXT_ROOM
    local w = math.floor(math.min(MENU_MAX + 2 * room, math.max(MENU_MIN, widest + 2 * room, TextWidth(m.title) + 2 * room)) + 0.5)
    m:SetSize(w, MENU_PAD + 16 + #list * ITEM_HEIGHT + MENU_PAD - 2)
    m.title:ClearAllPoints()
    m.title:SetPoint("TOPLEFT", room, -MENU_PAD)
    m.title:SetPoint("TOPRIGHT", -room, -MENU_PAD)
    ns.FitText(m.title, title, w - 2 * room)
    for i, it in ipairs(m.shown) do
        local b = it.button
        b:ClearAllPoints()
        b:SetSize(w - 2 * (inset + MENU_EDGE), ITEM_HEIGHT)
        b:SetPoint("TOPLEFT", m, "TOPLEFT", inset + MENU_EDGE, -(MENU_PAD + 16 + (i - 1) * ITEM_HEIGHT))
        b:Show()
    end
    if card and card.GetScale then m:SetScale(card:GetScale() or 1) end
    m:ClearAllPoints()
    m:SetPoint("TOPLEFT", row, "TOPRIGHT", 14, 2)
    m:Show()
    if ns.Gamepad then ns.Gamepad.MenuShown(m, m.shown[1] and m.shown[1].button) end
    return true
end

function RM.Close()
    if not menu then return end
    local was = menu.row ~= nil
    menu.row, menu.errandKey, menu.groupKey, menu.shown = nil, nil, nil, {}
    if menu:IsShown() then menu:Hide() end
    if was and ns.Gamepad then ns.Gamepad.MenuHidden(menu) end
end

function RM.IsOpen() return (menu and menu.row and menu:IsShown()) and true or false end
function RM.Toggle(row)
    if RM.IsOpen() and menu.row == row then RM.Close() return end
    RM.Close()
    RM.Open(row)
end
-- The controller's "Row menu" binding: the row it's on (it shows that row's tooltip, like the mouse)
function RM.ToggleFocused()
    if RM.IsOpen() then RM.Close() return end
    local row = hoveredRow
    if row and row:IsShown() and row.errand then RM.Open(row) end
end
-- After the card redraws: the menu stays only while its row still shows the same recipe
function RM.AfterLayout()
    if not RM.IsOpen() then return end
    local row = menu.row
    local g = row.variants
    if not (row:IsShown() and row.errand and row.errand.ignoreKey == menu.errandKey and (g and g.key) == menu.groupKey) then RM.Close() end
end
function RM.Frame() return MenuFrame() end   -- (tests and pictures)
function RM.Row() return menu and menu.row end
function RM.Items() return (menu and menu.shown) or {} end
