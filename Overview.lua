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
    -- (issue #212) each row also keeps where it turns yellow and gray, and its icon, for the skill colors
    local function Offer(name, skill, source, who, spots, ids, extra, yellowAt, grayAt, icon, itemID)
        if not (name and skill) or Knows(char, name, ids) then return end
        local key = name:lower()
        local cur = best[key]
        local mapID, x, y = Spot(spots)
        local city = mapID and S.cities and S.cities[mapID] or false
        -- the better source wins; between equals, one in a city (where you'd actually go)
        if cur and (SOURCE_RANK[cur.source] < SOURCE_RANK[source]
            or (SOURCE_RANK[cur.source] == SOURCE_RANK[source] and (cur.city or not city))) then return end
        best[key] = { name = name, skill = skill, source = source, who = who, mapID = mapID, x = x, y = y,
                      recipe = name, extra = extra, city = city, yellowAt = yellowAt, grayAt = grayAt,
                      icon = icon, itemID = itemID, prof = prof,
                      spellID = source == "trainer" and ids[1] or nil, learnID = ids[source == "trainer" and 2 or 1] }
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
                Offer(sp[1], sp[3], "trainer", t and t[1], t and t[3], { id, sp[6] }, nil, sp[7], sp[8])
            end
        end
    end
    local function FromItem(itemID, profIndex, skill, source, who, spots, learnID, extra, yellowAt, grayAt)
        if S.profs[profIndex] ~= prof then return end
        local item = S.items[itemID]
        local name = item and ns.RecipeFromItemName(item[1])
        Offer(name, skill, source, who, spots, { learnID }, extra, yellowAt, grayAt,
              item and item[3] ~= 0 and item[3] or nil, itemID)
    end
    for _, v in pairs(S.vendors or {}) do
        if FactionOK(v[2], faction) then
            for _, row in ipairs(v[4] or {}) do
                FromItem(row[1], row[2], row[3], "vendor", v[1], v[3], row[7], nil, row[8], row[9])
            end
        end
    end
    for _, q in pairs(S.quests or {}) do
        if FactionOK(q[4], faction) then
            for _, row in ipairs(q[6] or {}) do
                if row[1] ~= 0 then FromItem(row[1], row[2], row[3], "quest", q[1], q[5], row[4], nil, row[5], row[6]) end
            end
        end
    end
    for _, d in pairs(S.drops or {}) do
        if FactionOK(d[2], faction) then
            for _, row in ipairs(d[4] or {}) do
                FromItem(row[1], row[2], row[3], "drop", d[1], d[3], row[5], row[4], row[6], row[7])
            end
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
-- What do I do next? (issue #212, Paula, Jan 1: "let's make the visual context ui/ux to drive
-- the user's behavior not walls of text. think icons, button clicks.") Each profession answers
-- one question: the next step (a rank or cap book, else the recipe that gives the most skill),
-- then what gives skill now, what opens soon, what's later, and the gray ones to collect.
-- Setting `overviewSteps`; off, the overview is the one from issue #197.
---------------------------------------------------------------------------
-- Gathering professions (and Poisons) are about their skill, not a recipe count
O.SKILL_ONLY = { Herbalism = true, Skinning = true, Fishing = true, Mining = true, Poisons = true }

-- The game's skill color for a recipe at this skill: orange, yellow, green, gray, or nil (not known)
function O.Color(r, rank)
    if not (r and r.yellowAt and r.grayAt) then return nil end
    return (ns.SkillColor({ yellowAt = r.yellowAt, grayAt = r.grayAt, rank = rank or 0 }))
end
local COLOR_ORDER = { orange = 1, yellow = 2, green = 3 }

-- The rank or cap book that raises this profession's cap, for this character: the best source
-- (a capital first), the skill and level it asks, and whether they can take it now
function O.RankUp(char, prof)
    local S = ns.SEED
    local p = char and char.profs and char.profs[prof]
    if not (S and p and p.max and p.max > 0 and p.max < 300) then return nil end
    local want, faction, rank = p.max + 75, char.faction, tonumber(p.rank) or 0
    local best, bestScore
    local function Offer(spots, make)
        for _, spot in ipairs(type(spots) == "table" and spots or {}) do
            local score = (S.cities and S.cities[spot[1]]) and 2 or 1
            if not bestScore or score > bestScore then
                bestScore = score
                best = make()
                best.mapID, best.x, best.y = spot[1], spot[2] / 10000, spot[3] / 10000
            end
        end
    end
    for _, t in pairs(S.trainers or {}) do
        if FactionOK(t[2], faction) then
            for _, id in ipairs(t[4] or {}) do
                local sp = S.spells[id]
                if sp and S.profs[sp[2]] == prof and sp[9] == want and ns.SpellFactionOK(id) then
                    Offer(t[3], function()
                        return { kind = "trainer", name = sp[1], recipe = sp[1], who = t[1], needSkill = sp[3] or 0,
                                 level = ns.RankLevel and ns.RankLevel(id) or nil, copper = sp[4] }
                    end)
                end
            end
        end
    end
    for _, v in pairs(S.vendors or {}) do
        if FactionOK(v[2], faction) and (not ns.HolidayOpen or ns.HolidayOpen(v[5])) then
            for _, row in ipairs(v[4] or {}) do
                local cap, of = ns.BookRank(row[1])
                if cap == want and of == prof then
                    local item = S.items[row[1]]
                    Offer(v[3], function()
                        return { kind = "book", name = item[1], recipe = item[1], who = v[1], needSkill = row[3] or 0,
                                 itemID = row[1], icon = item[3] ~= 0 and item[3] or nil, copper = row[4],
                                 level = ns.ItemMinLevel and ns.ItemMinLevel(row[1]) or nil }
                    end)
                end
            end
        end
    end
    if best then
        best.cap = want
        local level = tonumber(char.level)
        best.needsLevel = best.level and level and best.level > level and best.level or nil
        best.ready = rank >= (best.needSkill or 0) and not best.needsLevel
    end
    return best
end

-- The sections, in Paula's order: next step, gives skill now, coming soon, later, collect (gray)
function O.Sections(char, prof)
    local p = char and char.profs and char.profs[prof]
    local rank = p and tonumber(p.rank) or 0
    local now, soon, later, collect = {}, {}, {}, {}
    for _, r in ipairs(O.Recipes(char, prof)) do
        -- a rank's book (the Expert Cookbook) is the next step, not a recipe to list
        if r.itemID and ns.BookRank(r.itemID) then
        elseif r.skill <= rank then
            local c = O.Color(r, rank)
            r.color = c
            if c == "gray" then collect[#collect + 1] = r else now[#now + 1] = r end
        elseif r.skill <= rank + COMING then soon[#soon + 1] = r
        else later[#later + 1] = r end
    end
    -- gives skill now: orange, then yellow, then green (a color not known last), nearest your skill first
    table.sort(now, function(a, b)
        local ca, cb = COLOR_ORDER[a.color] or 4, COLOR_ORDER[b.color] or 4
        if ca ~= cb then return ca < cb end
        if a.skill ~= b.skill then return a.skill > b.skill end
        return a.name < b.name
    end)
    -- at the cap nothing gives skill until the next rank (review of #216): those recipes wait at the
    -- top of Coming soon, saying so; at the last cap (or with no rank to learn) they're to collect
    local up = p and O.RankUp(char, prof)
    local capped = p and (p.max or 0) > 0 and rank >= p.max
    if capped then
        local wait = {}
        for _, r in ipairs(now) do
            if up then r.afterRank = true; wait[#wait + 1] = r else collect[#collect + 1] = r end
        end
        for _, r in ipairs(soon) do wait[#wait + 1] = r end
        soon, now = wait, {}
    end
    -- the next step: raise the cap when it's time (at the cap, or once you have the skill it asks),
    -- else the recipe that gives the most skill, else the first that opens soon
    local step
    -- (a gathering profession is about its skill: its next rank is the step, with the skill it asks)
    if up and (up.ready or O.SKILL_ONLY[prof] or rank >= (p.max or 0) - ns.CAP_SOON or rank >= (up.needSkill or 0)) then
        step = up
    elseif now[1] then
        step = { kind = "recipe", row = now[1] }
    elseif soon[1] then
        step = { kind = "recipe", row = soon[1] }
    elseif up then
        step = up      -- (a gathering profession: its next rank is its only step, with the skill it asks)
    end
    -- a gathering profession is about its skill: its recipes stay reachable, folded (review of #216)
    local gather = O.SKILL_ONLY[prof] or nil
    return {
        step = step,
        { key = "now", title = T("Gives skill now"), rows = now, folded = gather },
        { key = "soon", title = T("Coming soon"), rows = soon, folded = gather },
        { key = "later", title = T("Later"), rows = later, folded = true },
        { key = "collect", title = T("Collect"), rows = collect, folded = true },
    }
end

-- The header's numbers: professions at their cap, of all this character has
function O.Capped(char)
    local capped, n = 0, 0
    for _, p in pairs(type(char) == "table" and char.profs or {}) do
        if (p.max or 0) > 0 then
            n = n + 1
            if (p.rank or 0) >= p.max then capped = capped + 1 end
        end
    end
    return capped, n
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
    -- (issue #212) the list shows there's more below it
    frame.more = frame.right:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    frame.more:SetPoint("BOTTOMRIGHT", -12, 8)
    frame.more:SetJustifyH("RIGHT")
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
    b:SetScript("OnClick", function(self) current.key, current.tile, current.offset, current.folded = self.key, nil, 0, nil Layout() end)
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

---------------------------------------------------------------------------
-- Next steps (issue #212): icons and buttons, the words on hover
---------------------------------------------------------------------------
local stiles, srows, sheads = {}, {}, {}
local STILE_H, STILE_GAP = 44, 6
local SROW_H, SHEAD_H, STEP_H = 30, 24, 46
local PIN = ns.ICON or "Interface\\AddOns\\OneMoreThing\\Media\\Icon"
local SOURCE_ICON = { trainer = "Interface\\Icons\\INV_Misc_Head_Human_01", vendor = "Interface\\Icons\\INV_Misc_Coin_01",
                      quest = "Interface\\Icons\\INV_Misc_Note_01", drop = "Interface\\Icons\\INV_Misc_Bag_10",
                      book = "Interface\\Icons\\INV_Misc_Book_11" }
O.SOURCE_ICON = SOURCE_ICON
-- the game's skill colors (as the card's rows use them)
local MARK = { orange = { 1, 0.5, 0.25 }, yellow = { 1, 1, 0 }, green = { 0.25, 0.75, 0.25 }, gray = { 0.5, 0.5, 0.5 } }
local COLOR_WORDS = { orange = "orange: skill-up", yellow = "yellow: skill-up", green = "green: skill-up", gray = "gray: no skill-up" }

-- The bars look like the card's (its profession bars, Card.lua); ns.BAR_STYLE, when the card sets
-- one, is used here too, so a restyle of the card's bars (issue #214) carries over
local function BarStyle()
    local s = type(ns.BAR_STYLE) == "table" and ns.BAR_STYLE or nil
    return (s and s.back) or { 1, 1, 1, 0.12 }, (s and s.fill) or { 0.5, 0.75, 1, 0.9 }
end
local function SkillBar(parent, w, h)
    local back, fillColor = BarStyle()
    local bg = parent:CreateTexture(nil, "ARTWORK")
    bg:SetColorTexture(back[1], back[2], back[3], back[4] or 1)
    bg:SetSize(w, h)
    local fill = parent:CreateTexture(nil, "OVERLAY")
    fill:SetColorTexture(fillColor[1], fillColor[2], fillColor[3], fillColor[4] or 1)
    fill:SetHeight(h)
    fill:SetPoint("LEFT", bg, "LEFT", 0, 0)
    return bg, fill
end

local function Tip(self)
    if not (GameTooltip and self.tip) then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    for i, line in ipairs(self.tip) do
        if i == 1 then GameTooltip:SetText(line, 1, 1, 1) else GameTooltip:AddLine(line, 0.85, 0.85, 0.85, true) end
    end
    GameTooltip:Show()
end
local function Untip() if GameTooltip then GameTooltip:Hide() end end

-- A row's words for its tooltip: what it is, what it needs, its skill color, who has it and where
local function RowTip(r, rank)
    local tip = { r.name, string.format(T("needs %d"), r.skill) }
    local c = r.skill <= (rank or 0) and not r.afterRank and O.Color(r, rank) or nil
    if c then tip[#tip + 1] = T(COLOR_WORDS[c]) end
    if r.afterRank then tip[#tip + 1] = T("skill-up after your next rank") end
    local parts = {}
    if r.who then parts[#parts + 1] = r.who end
    parts[#parts + 1] = T(SOURCE_WORDS[r.source])
    local zone = ZoneName(r.mapID)
    if zone then parts[#parts + 1] = zone end
    tip[#tip + 1] = table.concat(parts, " · ")
    if r.mapID then tip[#tip + 1] = T("Click the pin for a waypoint.") end
    return tip
end

-- A row's icon: what the recipe makes, once the game has that item's icon (review of #216), else
-- the recipe item's own, else where it comes from
function O.RowIcon(r)
    local S = ns.SEED
    local product
    for _, id in ipairs({ r.spellID or false, r.learnID or false }) do
        local mk = id and S and ((S.makes and S.makes[id]) or (S.crafts and S.crafts[id]))
        product = product or (type(mk) == "table" and mk[1]) or (type(mk) == "number" and mk) or nil
    end
    local icon = product and ns.ItemIcon and ns.ItemIcon(product)
    return icon or r.icon or SOURCE_ICON[r.source]
end

-- One size and one inset for every waypoint pin on the right, the next step's and each row's, so
-- they line up in one column: the next step's button is as wide as a row, and its border needs the inset
local PIN_SIZE, PIN_INSET = 20, 8

local function PinButton(parent)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(PIN_SIZE, PIN_SIZE)
    b:SetNormalTexture(PIN)
    b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    b:SetScript("OnClick", function(self) if self.row then ns.Waypoint(self.row) end end)
    b:SetScript("OnEnter", Tip)
    b:SetScript("OnLeave", Untip)
    return b
end

local function StepTile(i)
    if stiles[i] then return stiles[i] end
    local w = LEFT_W
    local b = Button(frame, w, STILE_H)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetSize(28, 28)
    b.icon:SetPoint("LEFT", 6, 0)
    b.name = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    b.name:SetPoint("TOPLEFT", b.icon, "TOPRIGHT", 6, 1)
    b.name:SetWidth(w - 150)
    b.name:SetJustifyH("LEFT")
    b.name:SetWordWrap(false)
    b.skill = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.skill:SetPoint("TOPRIGHT", b, "TOPRIGHT", -34, -7)
    b.skill:SetJustifyH("RIGHT")
    b.barW = w - 46 - 34
    b.barBack, b.barFill = SkillBar(b, b.barW, 6)
    b.barBack:SetPoint("BOTTOMLEFT", b.icon, "BOTTOMRIGHT", 6, 1)
    b.step = b:CreateTexture(nil, "ARTWORK")      -- the next step's icon: a book, a trainer, a recipe
    b.step:SetSize(22, 22)
    b.step:SetPoint("RIGHT", -6, 0)
    b:SetScript("OnEnter", Tip)
    b:SetScript("OnLeave", Untip)
    b:SetScript("OnClick", function(self)
        if self.here then
            frame:Hide()
            ns.Check(true)
            return
        end
        current.tile, current.offset, current.folded = self.prof, 0, nil
        Layout()
    end)
    stiles[i] = b
    return b
end

local function StepRow(i)
    if srows[i] then return srows[i] end
    local w = WIDTH - LEFT_W - 60
    local r = CreateFrame("Frame", nil, frame.right)
    r:SetSize(w, SROW_H)
    if r.EnableMouse then r:EnableMouse(true) end
    r.mark = r:CreateTexture(nil, "ARTWORK")      -- the skill color, beside the icon
    r.mark:SetSize(4, 24)
    r.mark:SetPoint("LEFT", 0, 0)
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(24, 24)
    r.icon:SetPoint("LEFT", 8, 0)
    r.name = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    r.name:SetPoint("TOPLEFT", r.icon, "TOPRIGHT", 8, 1)
    r.name:SetWidth(w - 70)
    r.name:SetJustifyH("LEFT")
    r.name:SetWordWrap(false)
    r.src = r:CreateTexture(nil, "ARTWORK")       -- where it comes from: trainer, vendor, quest, drop
    r.src:SetSize(12, 12)
    r.src:SetPoint("TOPLEFT", r.name, "BOTTOMLEFT", 0, -2)
    r.where = r:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    r.where:SetPoint("LEFT", r.src, "RIGHT", 4, 0)
    r.where:SetWidth(w - 86)
    r.where:SetJustifyH("LEFT")
    r.where:SetWordWrap(false)
    r.way = PinButton(r)
    r.way:SetPoint("RIGHT", -PIN_INSET, 0)
    r:SetScript("OnEnter", Tip)
    r:SetScript("OnLeave", Untip)
    srows[i] = r
    return r
end

local function StepHead(i)
    if sheads[i] then return sheads[i] end
    local w = WIDTH - LEFT_W - 60
    local h = CreateFrame("Button", nil, frame.right)
    h:SetSize(w, SHEAD_H - 4)
    h.text = h:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    h.text:SetPoint("LEFT", 0, 0)
    h.text:SetJustifyH("LEFT")
    h.fold = h:CreateTexture(nil, "ARTWORK")      -- the game's plus and minus buttons
    h.fold:SetSize(14, 14)
    h.fold:SetPoint("RIGHT", -4, 0)
    h:SetScript("OnEnter", Tip)
    h:SetScript("OnLeave", Untip)
    h:SetScript("OnClick", function(self)
        current.folded = current.folded or {}
        current.folded[self.key] = not self.isFolded
        Layout()
    end)
    sheads[i] = h
    return h
end

local function StepButton()
    if frame.next then return frame.next end
    local w = WIDTH - LEFT_W - 60
    local b = Button(frame.right, w, STEP_H - 6)
    b:SetBackdropBorderColor(0.85, 0.68, 0.25, 1)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetSize(30, 30)
    b.icon:SetPoint("LEFT", 5, 0)
    b.name = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    b.name:SetPoint("TOPLEFT", b.icon, "TOPRIGHT", 8, -2)
    b.name:SetWidth(w - 80)
    b.name:SetJustifyH("LEFT")
    b.name:SetWordWrap(false)
    b.where = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.where:SetPoint("TOPLEFT", b.name, "BOTTOMLEFT", 0, -3)
    b.where:SetWidth(w - 80)
    b.where:SetJustifyH("LEFT")
    b.where:SetWordWrap(false)
    b.pin = b:CreateTexture(nil, "ARTWORK")
    b.pin:SetSize(PIN_SIZE, PIN_SIZE)
    b.pin:SetPoint("RIGHT", -PIN_INSET, 0)   -- the same spot as every row's pin below it (Paula, Jan 1: "not aligned")
    b.pin:SetTexture(PIN)
    b:SetScript("OnClick", function(self) if self.row then ns.Waypoint(self.row) end end)
    b:SetScript("OnEnter", Tip)
    b:SetScript("OnLeave", Untip)
    frame.next = b
    return b
end

function O.StepsOn() return not (ns.db and ns.db.overviewSteps == false) end

-- The step's icon, its words for the tile and button, and the row to send to ns.Waypoint
local function StepParts(step, rank)
    if not step then return nil end
    if step.kind == "recipe" then
        local r = step.row
        local tip = RowTip(r, rank)
        tip[1] = string.format(T("Next: %s"), r.name)
        return { icon = O.RowIcon(r), name = r.name, row = r, tip = tip,
                 where = table.concat({ tostring(r.skill), r.who or T(SOURCE_WORDS[r.source]), ZoneName(r.mapID) }, " · "),
                 color = O.Color(r, rank) }
    end
    local zone = ZoneName(step.mapID)
    local parts = {}
    if step.needsLevel then parts[#parts + 1] = string.format(T("level %d"), step.needsLevel) end
    if not step.ready and (step.needSkill or 0) > rank then parts[#parts + 1] = string.format(T("needs %d"), step.needSkill) end
    if step.who then parts[#parts + 1] = step.who end
    if zone then parts[#parts + 1] = zone end
    local tip = { string.format(T("Next: %s"), step.name),
                  string.format(T("raises your cap to %d"), step.cap),
                  step.kind == "book" and T("a book a vendor sells") or T("a trainer teaches it") }
    if #parts > 0 then tip[#tip + 1] = table.concat(parts, " · ") end
    tip[#tip + 1] = T("Click for a waypoint.")
    return { icon = step.kind == "book" and (step.icon or SOURCE_ICON.book) or SOURCE_ICON.trainer, name = step.name,
             row = step, tip = tip, where = table.concat(parts, " · ") }
end

local function NewLayout(pick, sum)
    local char = pick.char
    local capped, n = O.Capped(char)
    frame.title:SetText(string.format(T("%s · %d of %d professions capped"), char.name or "?", capped, n))
    frame.sub:SetText("")      -- the labeled header only (review of #216)
    frame.barBack:Hide(); frame.barFill:Hide()
    if not frame.stepBack then      -- the header's bar, in the card's style like the tiles'
        frame.stepBack, frame.stepFill = SkillBar(frame, WIDTH - 340, 6)
        frame.stepBack:SetPoint("TOPRIGHT", -50, -31)
    end
    if n > 0 then SetBar(frame.stepBack, frame.stepFill, WIDTH - 340, capped, n) end
    -- tiles: What's here first (this character only), then each profession: skill of cap, its bar
    -- and its next step's icon; the words on hover
    local list = {}
    if pick.key == ns.charKey then list[#list + 1] = { here = true } end
    for _, p in ipairs(sum.profs) do list[#list + 1] = p end
    if not current.tile then
        for _, p in ipairs(sum.profs) do current.tile = current.tile or p.name end
    end
    local picked
    for i, t in ipairs(list) do
        local b = StepTile(i)
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", 14, -96 - (i - 1) * (STILE_H + STILE_GAP))
        b.here, b.prof = t.here, t.name
        b.step:Hide(); b.stepIcon = nil
        if t.here then
            b.icon:SetTexture(ns.ICON)
            b.name:SetText(T("What's here"))
            b.skill:SetText("")
            b.barBack:Hide(); b.barFill:Hide()
            b.tip = { T("What's here"), T("Open the card") }
        else
            b.icon:SetTexture(t.icon or "Interface\\Icons\\INV_Misc_Book_09")
            b.name:SetText(t.name)
            b.skill:SetText(string.format("%d / %d", t.rank, t.max))
            SetBar(b.barBack, b.barFill, b.barW, t.rank, t.max)
            -- built once per character while the window is open, not on every scroll step or fold (#175)
            if not (current.steps and current.steps.key == pick.key) then current.steps = { key = pick.key, by = {} } end
            local secs = current.steps.by[t.name]
            if not secs then secs = O.Sections(char, t.name); current.steps.by[t.name] = secs end
            if t.name == current.tile then picked = secs end
            local parts = StepParts(secs.step, t.rank)
            b.tip = { t.name, string.format(T("skill %d of %d"), t.rank, t.max) }
            if not O.SKILL_ONLY[t.name] then
                if t.total then
                    b.tip[#b.tip + 1] = string.format(T("%d of %d recipes known"), t.known, t.total)
                else
                    b.tip[#b.tip + 1] = string.format(T("Open your %s window once to count its recipes."), t.name)
                end
            end
            if parts then
                b.stepIcon = parts.icon
                b.step:SetTexture(parts.icon)
                b.step:Show()
                b.tip[#b.tip + 1] = parts.tip[1]
            end
        end
        local on = (not t.here) and t.name == current.tile
        b:SetBackdropBorderColor(on and 0.85 or 0.3, on and 0.68 or 0.3, on and 0.25 or 0.32, 1)
        b:Show()
    end
    if not current.tile then
        frame.right.title:SetText("")
        frame.right.empty:SetText(T("Open your profession windows once, and your progress shows here."))
        frame.right.empty:Show()
        return
    end
    local prof = char.profs and char.profs[current.tile] or {}
    local rank = prof.rank or 0
    frame.right.title:SetText(current.tile)
    local secs = picked or O.Sections(char, current.tile)
    current.folded = current.folded or {}
    local lines = {}
    local parts = StepParts(secs.step, rank)
    if parts then lines[#lines + 1] = { step = parts, h = STEP_H } end
    for _, sec in ipairs(secs) do
        if #sec.rows > 0 then
            local folded = current.folded[sec.key]
            if folded == nil then folded = sec.folded or false end
            lines[#lines + 1] = { head = sec, folded = folded, h = SHEAD_H }
            if not folded then
                for _, r in ipairs(sec.rows) do lines[#lines + 1] = { row = r, h = SROW_H } end
            end
        end
    end
    if #lines == 0 then
        frame.right.empty:SetText(T("Nothing left to learn here."))
        frame.right.empty:Show()
        return
    end
    -- scrolls a line at a time; "12 more" at the bottom while there's more below
    local bottom = HEIGHT - 96 - 12 - 24
    local function Fits(from)
        local y = 40
        for k = from, #lines do
            if y + lines[k].h > bottom then return k - 1 end
            y = y + lines[k].h
        end
        return #lines
    end
    local maxOffset = 0
    while maxOffset < #lines - 1 and Fits(maxOffset + 1) < #lines do maxOffset = maxOffset + 1 end
    current.offset = math.max(0, math.min(current.offset, maxOffset))
    local last = Fits(current.offset + 1)
    local y, ri, hi = -40, 0, 0
    for k = current.offset + 1, last do
        local l = lines[k]
        if l.step then
            local b = StepButton()
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", 12, y)
            b.icon:SetTexture(l.step.icon)
            b.name:SetText(l.step.name)
            b.where:SetText(l.step.where)
            b.row, b.tip = l.step.row, l.step.tip
            if l.step.row.mapID then b.pin:Show() else b.pin:Hide() end
            b:Show()
        elseif l.head then
            hi = hi + 1
            local h = StepHead(hi)
            h:ClearAllPoints()
            h:SetPoint("TOPLEFT", 12, y - 2)
            h.key, h.isFolded, h.top = l.head.key, l.folded, y
            h.text:SetText(string.format("%s  (%d)", l.head.title, #l.head.rows))
            local c = l.head.key == "collect" and MARK.gray or (l.head.key == "now" and MARK.green) or { 1, 0.82, 0 }
            h.text:SetTextColor(c[1], c[2], c[3])
            h.foldIcon = l.folded and "Interface\\Buttons\\UI-PlusButton-Up" or "Interface\\Buttons\\UI-MinusButton-Up"
            h.fold:SetTexture(h.foldIcon)
            h.tip = { l.folded and T("Click to open") or T("Click to fold") }
            h:Show()
        else
            ri = ri + 1
            local r = StepRow(ri)
            local row = l.row
            r:ClearAllPoints()
            r:SetPoint("TOPLEFT", 12, y)
            r.top = y
            -- (the color once you can learn it: a recipe that opens later has none yet)
            local c = row.skill <= rank and not row.afterRank and O.Color(row, rank) or nil
            local m = c and MARK[c]
            if m then r.mark:SetColorTexture(m[1], m[2], m[3], 1); r.mark:Show() else r.mark:Hide() end
            r.iconPath = O.RowIcon(row)
            r.icon:SetTexture(r.iconPath); r.icon:Show()
            r.name:SetText(row.name)
            r.src:SetTexture(SOURCE_ICON[row.source]); r.src:Show()
            local where = { tostring(row.skill) }
            if row.who then where[#where + 1] = row.who end
            local zone = ZoneName(row.mapID)
            if zone then where[#where + 1] = zone end
            r.where:SetText(table.concat(where, " · "))
            r.tip = RowTip(row, rank)
            r.way.row = row
            r.way.tip = { T("Waypoint"), row.who and zone and (row.who .. " · " .. zone) or row.who or zone }
            if row.mapID then r.way:Show() else r.way:Hide() end
            r:Show()
        end
        y = y - l.h
    end
    local below = 0
    for k = last + 1, #lines do if lines[k].row or lines[k].head then below = below + 1 end end
    if below > 0 then
        frame.more:SetText(string.format(T("%d more"), below))
        frame.more:Show()
    end
end

Layout = function()
    local chars = O.Characters()
    local pick
    for _, c in ipairs(chars) do if c.key == current.key then pick = c end end
    pick = pick or chars[1]
    HideAll(tabs); HideAll(tiles); HideAll(rows); HideAll(heads)
    HideAll(stiles); HideAll(srows); HideAll(sheads)
    if frame.next then frame.next:Hide() end
    if frame.stepBack then frame.stepBack:Hide(); frame.stepFill:Hide() end
    frame.more:Hide()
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
    if O.StepsOn() then return NewLayout(pick, sum) end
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
    current.steps, current.folded = nil, nil
    Layout()
    frame:Show()
    if ns.Gamepad and ns.Gamepad.Rescan then ns.Gamepad.Rescan() end
    return true
end

-- a setting changed: an open overview redraws at once
function O.Refresh()
    if not (frame and frame:IsShown()) then return end
    current.offset, current.cacheKey, current.groups, current.steps = 0, nil, nil, nil
    Layout()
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
function O._StepTiles() return stiles end
function O._StepRows() return srows end
function O._StepHeads() return sheads end
ns.MemFrames("others", function() return frame end)   -- (issue #175, /omt mem)
