-- Overview (issue #197, Paula, Jan 1): one window of each character's progress, opened from the
-- minimap button. "If folks are navigating to One More Thing, let's give them the overview."
-- Left: a tile per profession with a bar (recipes known of all there are), and "What's here",
-- which opens the card. Right: the tile's recipes you don't know yet, grouped the way a guide
-- groups by level: good for your skill now, coming soon (within COMING points), and later, each
-- with where to get it and a waypoint. Tabs across the top: this character, then your others.
-- The idea is Questie's Journey window; this is our own code, from data the addon already has
-- (the built-in vendors, trainers, drops and quests, and what your profession windows showed).
-- Never in a fight. Escape closes it.

local ADDON, ns = ...
local T = ns.T

local O = {}
ns.Overview = O

local WIDTH, HEIGHT = 760, 520
local LEFT_W = 300                      -- the tiles
local TILE_H, TILE_GAP = 44, 6
local ROW_H = 34                        -- a recipe row on the right
local COMING = 25                       -- "coming soon": within this many points of your skill
local SOURCE_RANK = { trainer = 1, vendor = 2, quest = 3, drop = 4 }

---------------------------------------------------------------------------
-- Data: only what the addon already knows
---------------------------------------------------------------------------
local function FactionOK(faction, charFaction)
    if not faction or faction == "" or faction == "AH" then return true end
    if charFaction == "Alliance" then return faction == "A" end
    if charFaction == "Horde" then return faction == "H" end
    return true
end

local function Spot(spots)
    local s = type(spots) == "table" and spots[1]
    if type(s) ~= "table" then return nil end
    return s[1], s[2] and s[2] / 10000, s[3] and s[3] / 10000
end

local zoneNames = {}
local function ZoneName(mapID)
    if not mapID then return nil end
    if zoneNames[mapID] == nil then
        local name = false
        if C_Map and C_Map.GetMapInfo then
            local ok, info = pcall(C_Map.GetMapInfo, mapID)
            if ok and type(info) == "table" and type(info.name) == "string" then name = info.name end
        end
        zoneNames[mapID] = name
    end
    return zoneNames[mapID] or nil
end

-- The characters, this one first, then the others by name
function O.Characters()
    local out, db = {}, ns.db
    if not (db and db.chars) then return out end
    local mine = ns.charKey
    if mine and db.chars[mine] then out[1] = { key = mine, char = db.chars[mine] } end
    local rest = {}
    for key, char in pairs(db.chars) do
        if key ~= mine and type(char) == "table" and char.name then rest[#rest + 1] = { key = key, char = char } end
    end
    table.sort(rest, function(a, b) return a.char.name < b.char.name end)
    for _, c in ipairs(rest) do out[#out + 1] = c end
    return out
end

-- Each profession this character has: skill, and how many of its recipes they know
function O.Summary(char)
    local profs, known, total = {}, 0, 0
    for name, p in pairs(type(char) == "table" and char.profs or {}) do
        local k, t = ns.Collection(name, char)
        profs[#profs + 1] = { name = name, rank = p.rank or 0, max = p.max or 0, known = k, total = t,
                              icon = ns.db and ns.db.profIcons and ns.db.profIcons[name] }
        if k then known, total = known + k, total + t end
    end
    table.sort(profs, function(a, b) return a.name < b.name end)
    return { profs = profs, known = known, total = total }
end

local function Knows(char, name, ids)
    if char.known and char.known[name:lower()] then return true end
    for _, id in ipairs(ids) do if id and id ~= 0 and char.knownIDs and char.knownIDs[id] then return true end end
    return false
end

-- The recipes this character doesn't know yet for one profession, each with its best source
function O.Recipes(char, prof)
    local S = ns.SEED
    if not (S and char and prof) then return {} end
    local faction = char.faction
    local best = {}
    local function Offer(name, skill, source, who, spots, ids, extra)
        if not (name and skill) or Knows(char, name, ids) then return end
        local key = name:lower()
        local cur = best[key]
        local mapID, x, y = Spot(spots)
        local city = mapID and S.cities and S.cities[mapID] or false
        -- the better source wins; between equals, one in a city (where you'd actually go)
        if cur and (SOURCE_RANK[cur.source] < SOURCE_RANK[source]
            or (SOURCE_RANK[cur.source] == SOURCE_RANK[source] and (cur.city or not city))) then return end
        best[key] = { name = name, skill = skill, source = source, who = who, mapID = mapID, x = x, y = y,
                      recipe = name, extra = extra, city = city }
    end
    -- trainers: the recipe spells they teach
    local teaches = {}
    for _, t in pairs(S.trainers or {}) do
        if FactionOK(t[2], faction) then
            for _, id in ipairs(t[4] or {}) do
                teaches[id] = teaches[id] or {}
                teaches[id][#teaches[id] + 1] = t
            end
        end
    end
    for id, sp in pairs(S.spells or {}) do
        if S.profs[sp[2]] == prof and (sp[9] or 0) == 0 and ns.SpellFactionOK(id) then
            for _, t in ipairs(teaches[id] or { false }) do
                Offer(sp[1], sp[3], "trainer", t and t[1], t and t[3], { id, sp[6] })
            end
        end
    end
    local function FromItem(itemID, profIndex, skill, source, who, spots, learnID, extra)
        if S.profs[profIndex] ~= prof then return end
        local item = S.items[itemID]
        local name = item and ns.RecipeFromItemName(item[1])
        Offer(name, skill, source, who, spots, { learnID }, extra)
    end
    for _, v in pairs(S.vendors or {}) do
        if FactionOK(v[2], faction) then
            for _, row in ipairs(v[4] or {}) do FromItem(row[1], row[2], row[3], "vendor", v[1], v[3], row[7]) end
        end
    end
    for _, q in pairs(S.quests or {}) do
        if FactionOK(q[4], faction) then
            for _, row in ipairs(q[6] or {}) do
                if row[1] ~= 0 then FromItem(row[1], row[2], row[3], "quest", q[1], q[5], row[4]) end
            end
        end
    end
    for _, d in pairs(S.drops or {}) do
        if FactionOK(d[2], faction) then
            for _, row in ipairs(d[4] or {}) do FromItem(row[1], row[2], row[3], "drop", d[1], d[3], row[5], row[4]) end
        end
    end
    local out = {}
    for _, r in pairs(best) do out[#out + 1] = r end
    table.sort(out, function(a, b) if a.skill ~= b.skill then return a.skill < b.skill end return a.name < b.name end)
    return out
end

-- Grouped: good for your skill now, coming soon, later
function O.Groups(char, prof)
    local rank = char and char.profs and char.profs[prof] and char.profs[prof].rank or 0
    local now, soon, later = {}, {}, {}
    for _, r in ipairs(O.Recipes(char, prof)) do
        if r.skill <= rank then now[#now + 1] = r
        elseif r.skill <= rank + COMING then soon[#soon + 1] = r
        else later[#later + 1] = r end
    end
    return { { title = T("Good for your skill"), rows = now, color = { 0.4, 1, 0.4 } },
             { title = T("Coming soon"), rows = soon, color = { 1, 0.82, 0 } },
             { title = T("Later"), rows = later, color = { 0.6, 0.6, 0.6 } } }
end

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------
local frame, tabs, tiles, rows, heads = nil, {}, {}, {}, {}
local current = { key = nil, tile = nil, offset = 0 }

local SOURCE_WORDS = { trainer = "trainer", vendor = "vendor", quest = "quest", drop = "drop" }

local function Where(r)
    local parts = { string.format(T("needs %d"), r.skill) }
    if r.who then parts[#parts + 1] = r.who end
    parts[#parts + 1] = T(SOURCE_WORDS[r.source])
    local zone = ZoneName(r.mapID)
    if zone then parts[#parts + 1] = zone end
    return table.concat(parts, " · ")
end

local Layout

local function Button(parent, w, h)
    local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
    b:SetSize(w, h)
    b:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
    b:SetBackdropColor(0.12, 0.12, 0.14, 0.9)
    b:SetBackdropBorderColor(0.3, 0.3, 0.32, 1)
    return b
end

local function Bar(parent, w)
    local back = parent:CreateTexture(nil, "ARTWORK")
    back:SetColorTexture(0.2, 0.2, 0.2, 1)
    back:SetSize(w, 8)
    local fill = parent:CreateTexture(nil, "OVERLAY")
    fill:SetColorTexture(0.2, 0.7, 0.2, 1)
    fill:SetHeight(8)
    fill:SetPoint("LEFT", back, "LEFT", 0, 0)
    return back, fill
end

local function SetBar(back, fill, w, known, total)
    local share = (known and total and total > 0) and math.min(1, known / total) or 0
    fill:SetWidth(math.max(1, w * share))
    if share <= 0 then fill:Hide() else fill:Show() end
    back:Show()
end

local function Build()
    frame = CreateFrame("Frame", "OneMoreThingOverview", UIParent, "BackdropTemplate")
    frame:SetSize(WIDTH, HEIGHT)
    frame:SetPoint("CENTER", 0, 40)
    frame:SetFrameStrata("DIALOG")
    frame:SetMovable(true)
    frame:SetClampedToScreen(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", function(self) self:StartMoving() end)
    frame:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
    tinsert(UISpecialFrames, "OneMoreThingOverview")   -- Escape closes it
    frame.accent = frame:CreateTexture(nil, "ARTWORK")
    frame.accent:SetColorTexture(0.85, 0.68, 0.25, 0.9)
    frame.accent:SetPoint("TOPLEFT", 1, -1)
    frame.accent:SetPoint("TOPRIGHT", -1, -1)
    frame.accent:SetHeight(2)
    ns.ApplyStyle(frame, 0.96)

    local icon = frame:CreateTexture(nil, "ARTWORK")
    icon:SetSize(32, 32)
    icon:SetPoint("TOPLEFT", 14, -14)
    icon:SetTexture(ns.ICON)
    frame.title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    frame.title:SetPoint("TOPLEFT", icon, "TOPRIGHT", 10, -1)
    frame.title:SetJustifyH("LEFT")
    frame.sub = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    frame.sub:SetPoint("TOPLEFT", frame.title, "BOTTOMLEFT", 0, -4)
    frame.sub:SetJustifyH("LEFT")
    frame.barBack, frame.barFill = Bar(frame, WIDTH - 340)
    frame.barBack:SetPoint("TOPRIGHT", -50, -30)

    frame.close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
    frame.close:SetSize(32, 32)
    frame.close:SetPoint("TOPRIGHT", -3, -3)
    frame.close:SetScript("OnClick", function() frame:Hide() end)

    frame.right = CreateFrame("Frame", nil, frame, "BackdropTemplate")
    frame.right:SetPoint("TOPLEFT", LEFT_W + 24, -96)
    frame.right:SetPoint("BOTTOMRIGHT", -12, 12)
    frame.right:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8" })
    frame.right:SetBackdropColor(0, 0, 0, 0.25)
    frame.right.title = frame.right:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    frame.right.title:SetPoint("TOPLEFT", 12, -10)
    frame.right.title:SetJustifyH("LEFT")
    frame.right.empty = frame.right:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    frame.right.empty:SetPoint("TOPLEFT", 12, -44)
    frame.right.empty:SetWidth(WIDTH - LEFT_W - 60)
    frame.right.empty:SetJustifyH("LEFT")
    if frame.right.EnableMouseWheel then frame.right:EnableMouseWheel(true) end
    frame.right:SetScript("OnMouseWheel", function(_, delta)
        current.offset = math.max(0, current.offset - (delta > 0 and 1 or -1))
        Layout()
    end)
end

local function Tab(i)
    if tabs[i] then return tabs[i] end
    local b = Button(frame, 110, 24)
    b.text = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    b.text:SetPoint("CENTER")
    b.text:SetWidth(100)
    b.text:SetWordWrap(false)
    b:SetScript("OnClick", function(self) current.key, current.tile, current.offset = self.key, nil, 0 Layout() end)
    tabs[i] = b
    return b
end

local function Tile(i)
    if tiles[i] then return tiles[i] end
    local b = Button(frame, (LEFT_W - TILE_GAP) / 2, TILE_H)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetSize(28, 28)
    b.icon:SetPoint("LEFT", 6, 0)
    b.name = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    b.name:SetPoint("TOPLEFT", b.icon, "TOPRIGHT", 6, 1)
    b.name:SetWidth((LEFT_W - TILE_GAP) / 2 - 46)
    b.name:SetJustifyH("LEFT")
    b.name:SetWordWrap(false)
    b.count = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.count:SetPoint("BOTTOMLEFT", b.icon, "BOTTOMRIGHT", 6, -1)
    b.count:SetJustifyH("LEFT")
    b.barBack, b.barFill = Bar(b, (LEFT_W - TILE_GAP) / 2 - 46)
    b.barBack:SetPoint("BOTTOMLEFT", b.icon, "BOTTOMRIGHT", 6, -8)
    b:SetScript("OnClick", function(self)
        if self.here then
            frame:Hide()
            ns.Check(true)
            return
        end
        current.tile, current.offset = self.prof, 0
        Layout()
    end)
    tiles[i] = b
    return b
end

local function Row(i)
    if rows[i] then return rows[i] end
    local r = CreateFrame("Frame", nil, frame.right)
    r:SetSize(WIDTH - LEFT_W - 60, ROW_H)
    r.name = r:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    r.name:SetPoint("TOPLEFT", 0, -2)
    r.name:SetWidth(WIDTH - LEFT_W - 100)
    r.name:SetJustifyH("LEFT")
    r.name:SetWordWrap(false)
    r.where = r:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    r.where:SetPoint("TOPLEFT", r.name, "BOTTOMLEFT", 0, -2)
    r.where:SetWidth(WIDTH - LEFT_W - 100)
    r.where:SetJustifyH("LEFT")
    r.where:SetWordWrap(false)
    r.way = CreateFrame("Button", nil, r)
    r.way:SetSize(20, 20)
    r.way:SetPoint("RIGHT", 0, 0)
    r.way:SetNormalTexture("Interface\\Minimap\\Tracking\\None")
    r.way:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    r.way:SetScript("OnClick", function(self) if self.row then ns.Waypoint(self.row) end end)
    r.way:SetScript("OnEnter", function(self)
        if not GameTooltip then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(T("Waypoint"))
        GameTooltip:Show()
    end)
    r.way:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    rows[i] = r
    return r
end

local function Head(i)
    if heads[i] then return heads[i] end
    local h = frame.right:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    h:SetJustifyH("LEFT")
    heads[i] = h
    return h
end

local function HideAll(list) for _, x in ipairs(list) do x:Hide() end end

Layout = function()
    local chars = O.Characters()
    local pick
    for _, c in ipairs(chars) do if c.key == current.key then pick = c end end
    pick = pick or chars[1]
    HideAll(tabs); HideAll(tiles); HideAll(rows); HideAll(heads)
    frame.right.empty:Hide()
    if not pick then
        frame.title:SetText(T("Overview"))
        frame.sub:SetText("")
        frame.barBack:Hide(); frame.barFill:Hide()
        frame.right.title:SetText("")
        return
    end
    current.key = pick.key
    local char = pick.char
    local sum = O.Summary(char)
    frame.title:SetText(string.format(T("%s: overview"), char.name or "?"))
    if sum.total > 0 then
        frame.sub:SetText(string.format(T("%d of %d recipes known"), sum.known, sum.total))
        SetBar(frame.barBack, frame.barFill, WIDTH - 340, sum.known, sum.total)
    else
        frame.sub:SetText(T("Open your profession windows once, and your progress shows here."))
        frame.barBack:Hide(); frame.barFill:Hide()
    end
    -- tabs: each character
    for i, c in ipairs(chars) do
        if i > 6 then break end
        local b = Tab(i)
        b.key = c.key
        b.text:SetText(c.char.name or "?")
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", 14 + (i - 1) * 116, -60)
        b:SetBackdropBorderColor(c.key == pick.key and 0.85 or 0.3, c.key == pick.key and 0.68 or 0.3, c.key == pick.key and 0.25 or 0.32, 1)
        b:Show()
    end
    -- tiles: What's here first (this character only), then each profession
    local list = {}
    if pick.key == ns.charKey then list[#list + 1] = { here = true } end
    for _, p in ipairs(sum.profs) do list[#list + 1] = p end
    if not current.tile then
        for _, p in ipairs(sum.profs) do current.tile = current.tile or p.name end
    end
    for i, t in ipairs(list) do
        local b = Tile(i)
        local col, line = (i - 1) % 2, math.floor((i - 1) / 2)
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", 14 + col * ((LEFT_W - TILE_GAP) / 2 + TILE_GAP), -96 - line * (TILE_H + TILE_GAP))
        b.here, b.prof = t.here, t.name
        if t.here then
            b.icon:SetTexture(ns.ICON)
            b.name:SetText(T("What's here"))
            b.count:SetText(T("Open the card"))
            b.barBack:Hide(); b.barFill:Hide()
        else
            b.icon:SetTexture(t.icon or "Interface\\Icons\\INV_Misc_Book_09")
            b.name:SetText(t.name)
            if t.total then
                b.count:SetText(string.format(T("%d of %d · skill %d"), t.known, t.total, t.rank))
                SetBar(b.barBack, b.barFill, (LEFT_W - TILE_GAP) / 2 - 46, t.known, t.total)
            else
                b.count:SetText(T("(open it once)"))
                b.barBack:Hide(); b.barFill:Hide()
            end
        end
        local on = (not t.here) and t.name == current.tile
        b:SetBackdropBorderColor(on and 0.85 or 0.3, on and 0.68 or 0.3, on and 0.25 or 0.32, 1)
        b:Show()
    end
    -- right: the picked profession's recipes, grouped, scrolling a row at a time
    if not current.tile then
        frame.right.title:SetText("")
        frame.right.empty:SetText(T("Open your profession windows once, and your progress shows here."))
        frame.right.empty:Show()
        return
    end
    frame.right.title:SetText(current.tile)
    -- built once per character and profession while the window is open, not on every scroll step
    -- (the list walks all the built-in data: rebuilding it per wheel tick made garbage, #175)
    local cacheKey = pick.key .. "|" .. current.tile
    if current.cacheKey ~= cacheKey then current.cacheKey, current.groups = cacheKey, O.Groups(char, current.tile) end
    local lines = {}
    for _, g in ipairs(current.groups) do
        if #g.rows > 0 then
            lines[#lines + 1] = { head = string.format("%s  (%d)", g.title, #g.rows), color = g.color }
            for _, r in ipairs(g.rows) do lines[#lines + 1] = { row = r, color = g.color } end
        end
    end
    if #lines == 0 then
        frame.right.empty:SetText(T("Nothing left to learn here."))
        frame.right.empty:Show()
        return
    end
    local room = math.floor((HEIGHT - 96 - 12 - 44) / ROW_H)
    current.offset = math.min(current.offset, math.max(0, #lines - room))
    local y, ri, hi = -40, 0, 0
    for n = current.offset + 1, math.min(#lines, current.offset + room) do
        local l = lines[n]
        if l.head then
            hi = hi + 1
            local h = Head(hi)
            h:ClearAllPoints()
            h:SetPoint("TOPLEFT", 12, y - 10)
            h:SetText(l.head)
            h:SetTextColor(l.color[1], l.color[2], l.color[3])
            h:Show()
        else
            ri = ri + 1
            local r = Row(ri)
            r:ClearAllPoints()
            r:SetPoint("TOPLEFT", 12, y)
            r.name:SetText(l.row.name)
            r.name:SetTextColor(l.color[1], l.color[2], l.color[3])
            r.where:SetText(Where(l.row))
            r.way.row = l.row
            if l.row.mapID then r.way:Show() else r.way:Hide() end
            r:Show()
        end
        y = y - ROW_H
    end
end

function O.Open(key)
    if InCombatLockdown and InCombatLockdown() then
        ns.Print(T("the overview opens after the fight."))
        return false
    end
    if not frame then Build() end
    current.key = key or ns.charKey
    current.tile, current.offset, current.cacheKey, current.groups = nil, 0, nil, nil
    Layout()
    frame:Show()
    if ns.Gamepad and ns.Gamepad.Rescan then ns.Gamepad.Rescan() end
    return true
end

function O.Toggle()
    if frame and frame:IsShown() then frame:Hide() return end
    O.Open()
end

function O._Frame() return frame end        -- (tests)
function O._Tiles() return tiles end
function O._Rows() return rows end
function O._Heads() return heads end
function O._Tabs() return tabs end
