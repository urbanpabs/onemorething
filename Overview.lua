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
ns.MemCache("overview zone names", function() return zoneNames end)
local function ZoneName(mapID)
    if not (mapID and C_Map and C_Map.GetMapInfo) then return nil end
    if zoneNames[mapID] == nil then
        local name = false
        local ok, info = pcall(C_Map.GetMapInfo, mapID)
        if ok and type(info) == "table" and type(info.name) == "string" then name = info.name end
        zoneNames[mapID] = name
    end
    return zoneNames[mapID] or nil
end
function O._ForgetZones() wipe(zoneNames) end      -- (tests: a game that names its maps)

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
-- Next steps (issue #212): icons and buttons, the words on hover. Reworked on Paula's word (Jan 2,
-- with the patterns in #222): the overview is its own window, not the card. A left rail
-- (Professions, Collections, Characters, Settings); a hero strip that answers "what's next?" (a
-- ring of skill of cap, the next step in words, the milestones at 75, 150, 225 and 300, and the
-- one accent button, Waypoint); a chip per profession (one click picks it); search plus two
-- filters that only hide; then the recipes as tiles in two columns, under folding sections that
-- count what they show of what they hold. A footer with one button and one hint line. The window
-- is as tall as what it shows. Our own code and our own frames (the skin is #223's).
---------------------------------------------------------------------------
local chips, cells, sheads, rail, charRows, toggles = {}, {}, {}, {}, {}, {}
local PIN = ns.ICON or "Interface\\AddOns\\OneMoreThing\\Media\\Icon"
local SOURCE_ICON = { trainer = "Interface\\Icons\\INV_Misc_Head_Human_01", vendor = "Interface\\Icons\\INV_Misc_Coin_01",
                      quest = "Interface\\Icons\\INV_Misc_Note_01", drop = "Interface\\Icons\\INV_Misc_Bag_10",
                      book = "Interface\\Icons\\INV_Misc_Book_11" }
O.SOURCE_ICON = SOURCE_ICON
-- the game's skill colors (as the card's rows use them)
local MARK = { orange = { 1, 0.5, 0.25 }, yellow = { 1, 1, 0 }, green = { 0.25, 0.75, 0.25 }, gray = { 0.5, 0.5, 0.5 } }
local COLOR_WORDS = { orange = "orange: skill-up", yellow = "yellow: skill-up", green = "green: skill-up", gray = "gray: no skill-up" }

-- The window's measures: a rail on the left, the content beside it
local PAD, RAIL_W, RAIL_H, RAIL_GAP = 12, 84, 58, 4
local TOP = 56                                   -- below the title
local CX = PAD + RAIL_W + PAD                    -- where the content starts
local CW = WIDTH - CX - PAD                      -- and its width
local HERO_H, CHIP_H, CHIP_GAP, SEARCH_H, GAP = 104, 36, 8, 22, 8
local CELL_H, CELL_GAP, SHEAD_H, CHAR_H = 40, 6, 24, 46
local CELL_W = (CW - CELL_GAP) / 2
local FOOT_H = 42
local MAX_H = 600
local MIN_H = TOP + 4 * (RAIL_H + RAIL_GAP) + PAD
local ACCENT = { 0.85, 0.68, 0.25 }              -- the one accent: the Waypoint button, nothing else
local LIT, DIM = { 1, 1, 1, 0.14 }, { 1, 1, 1, 0.04 }
local MILESTONES = { 75, 150, 225, 300 }
local RANK_WORDS = { [75] = "Apprentice", [150] = "Journeyman", [225] = "Expert", [300] = "Artisan" }
local RING_DOTS, RING_R = 28, 34
O.MILESTONES = MILESTONES
O.SECTIONS = { "profs", "collections", "chars", "settings" }
local RAIL = {
    profs = { word = "Professions", icon = "Interface\\Icons\\Trade_BlackSmithing" },
    collections = { word = "Collections", icon = "Interface\\Icons\\INV_Misc_Bag_10" },
    chars = { word = "Characters", icon = "Interface\\Icons\\INV_Misc_GroupLooking" },
    settings = { word = "Settings", icon = "Interface\\Icons\\INV_Misc_Gear_01" },
}

-- What the filters hide (for this session; they never change what's saved). They only hide:
-- each section's count says how many it shows of how many it holds.
local filters = { search = "", hideGray = false, learnNow = false }
O.filters = filters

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

-- A flat panel behind a frame (its two corners, so it sits where the frame does)
local function Panel(f, color, layer)
    local t = f:CreateTexture(nil, layer or "BACKGROUND")
    t:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
    t:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
    t:SetColorTexture(color[1], color[2], color[3], color[4] or 1)
    return t
end
local function Lit(t, on) t:SetColorTexture(on and LIT[1] or DIM[1], on and LIT[2] or DIM[2], on and LIT[3] or DIM[3], on and LIT[4] or DIM[4]) end

local function Tip(self)
    if not (GameTooltip and self.tip) then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    for i, line in ipairs(self.tip) do
        if i == 1 then GameTooltip:SetText(line, 1, 1, 1) else GameTooltip:AddLine(line, 0.85, 0.85, 0.85, true) end
    end
    GameTooltip:Show()
end
local function Untip() if GameTooltip then GameTooltip:Hide() end end

-- Can you learn it now: you have the skill it needs (at the cap it may give no skill-up yet)
function O.Ready(r, rank) return r.skill <= (rank or 0) end

-- A row's words for its tooltip: what it is, what it needs, its skill color, who has it and where
local function RowTip(r, rank)
    local tip = { r.name, string.format(T("needs %d"), r.skill) }
    local c = O.Ready(r, rank) and not r.afterRank and O.Color(r, rank) or nil
    if c then tip[#tip + 1] = T(COLOR_WORDS[c]) end
    if r.afterRank then tip[#tip + 1] = T("skill-up after your next rank") end
    if O.Ready(r, rank) then tip[#tip + 1] = T("You can learn it now.") end
    local parts = {}
    if r.who then parts[#parts + 1] = r.who end
    parts[#parts + 1] = T(SOURCE_WORDS[r.source])
    local zone = ZoneName(r.mapID)
    if zone then parts[#parts + 1] = zone end
    tip[#tip + 1] = table.concat(parts, " · ")
    if r.mapID then tip[#tip + 1] = T("Click for a waypoint.") end
    return tip
end

-- Does a row pass the filters: not gray (when hidden), one you can learn now (when asked), and
-- the search in its name, who has it or where
function O.Keep(r, rank, f)
    f = f or filters
    if f.hideGray and O.Color(r, rank) == "gray" then return false end
    if f.learnNow and not O.Ready(r, rank) then return false end
    local q = type(f.search) == "string" and f.search:match("^%s*(.-)%s*$") or ""
    if q ~= "" then
        local hay = table.concat({ r.name or "", r.who or "", ZoneName(r.mapID) or "" }, " "):lower()
        if not hay:find(q:lower(), 1, true) then return false end
    end
    return true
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

local function ProfIcon(name, icon)
    return icon or (ns.ProfIcon and ns.ProfIcon({ prof = name })) or "Interface\\Icons\\INV_Misc_Book_09"
end

-- One size and one inset for every waypoint pin, so the pins of a column of tiles line up
-- (Paula, Jan 1: "the map icon is not aligned")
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

function O.StepsOn() return not (ns.db and ns.db.overviewSteps == false) end

-- The step's icon, its words for the hero, and the row to send to ns.Waypoint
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

local function Go(section)
    if section == "settings" then
        frame:Hide()
        if ns.OpenSettings then ns.OpenSettings() end
        return
    end
    current.section, current.offset = section, 0
    Layout()
end

local function RailItem(i)
    if rail[i] then return rail[i] end
    local b = CreateFrame("Button", nil, frame)
    b:SetSize(RAIL_W, RAIL_H)
    b.bg = Panel(b, DIM)
    b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetSize(28, 28)
    b.icon:SetPoint("TOP", b, "TOP", 0, -7)
    b.word = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.word:SetPoint("TOP", b.icon, "BOTTOM", 0, -5)
    b.word:SetWidth(RAIL_W - 6)
    b.word:SetWordWrap(false)
    b:SetScript("OnClick", function(self) Go(self.section) end)
    b:SetScript("OnEnter", Tip)
    b:SetScript("OnLeave", Untip)
    rail[i] = b
    return b
end

local function Hero()
    if frame.hero then return frame.hero end
    local h = CreateFrame("Frame", nil, frame)
    h:SetSize(CW, HERO_H)
    h.bg = Panel(h, { 1, 1, 1, 0.05 })
    -- the ring: skill of cap, as dots around the number
    local cx, cy = PAD + RING_R + 4, HERO_H / 2
    h.dots = {}
    for i = 1, RING_DOTS do
        local a = 2 * math.pi * (i - 1) / RING_DOTS
        local d = h:CreateTexture(nil, "ARTWORK")
        d:SetSize(5, 5)
        d:SetPoint("CENTER", h, "TOPLEFT", math.floor(cx + RING_R * math.sin(a) + 0.5), math.floor(-cy + RING_R * math.cos(a) + 0.5))
        h.dots[i] = d
    end
    h.skill = h:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    h.skill:SetPoint("CENTER", h, "TOPLEFT", cx, -cy)
    local tx = cx + RING_R + 22
    local tw = CW - tx - 150          -- (set again to the Waypoint button's width as it draws)
    h.prof = h:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
    h.prof:SetPoint("TOPLEFT", h, "TOPLEFT", tx, -12)
    h.prof:SetWidth(tw)
    h.prof:SetJustifyH("LEFT")
    h.prof:SetWordWrap(false)
    h.next = h:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    h.next:SetPoint("TOPLEFT", h.prof, "BOTTOMLEFT", 0, -6)
    h.next:SetWidth(tw)
    h.next:SetJustifyH("LEFT")
    h.next:SetWordWrap(false)
    h.where = h:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    h.where:SetPoint("TOPLEFT", h.next, "BOTTOMLEFT", 0, -4)
    h.where:SetWidth(tw)
    h.where:SetJustifyH("LEFT")
    h.where:SetWordWrap(false)
    -- the milestones: the ranks at 75, 150, 225 and 300 on a track, the reached ones lit
    h.trackX, h.trackW = tx, CW - tx - 40
    h.track, h.trackFill = SkillBar(h, h.trackW, 3)
    h.track:SetPoint("TOPLEFT", h, "TOPLEFT", tx, -80)
    h.marks = {}
    for i, m in ipairs(MILESTONES) do
        local k = CreateFrame("Frame", nil, h)
        k:SetSize(16, 16)
        k:SetPoint("CENTER", h.track, "LEFT", math.floor(h.trackW * m / 300 + 0.5) - (i == #MILESTONES and 8 or 0), 0)
        if k.EnableMouse then k:EnableMouse(true) end
        k.icon = k:CreateTexture(nil, "OVERLAY")
        k.icon:SetSize(16, 16)
        k.icon:SetPoint("CENTER", k, "CENTER", 0, 0)
        k.num = h:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        k.num:SetPoint("TOP", k, "BOTTOM", 0, -1)
        k.num:SetText(tostring(m))
        k.at = m
        k:SetScript("OnEnter", Tip)
        k:SetScript("OnLeave", Untip)
        h.marks[i] = k
    end
    -- the one primary button, in the accent color: a waypoint to the next step
    local go = CreateFrame("Button", nil, h)
    go:SetSize(124, 32)
    go:SetPoint("TOPRIGHT", h, "TOPRIGHT", -14, -16)
    go.bg = Panel(go, { ACCENT[1], ACCENT[2], ACCENT[3], 1 }, "ARTWORK")
    go:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    go.pin = go:CreateTexture(nil, "OVERLAY")
    go.pin:SetSize(18, 18)
    go.pin:SetPoint("LEFT", go, "LEFT", 10, 0)
    go.pin:SetTexture(PIN)
    go.text = go:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    go.text:SetPoint("LEFT", go.pin, "RIGHT", 6, 0)
    go.text:SetWordWrap(false)
    go.text:SetTextColor(0.1, 0.07, 0.02)
    go:SetScript("OnClick", function(self) if self.row then ns.Waypoint(self.row) end end)
    go:SetScript("OnEnter", Tip)
    go:SetScript("OnLeave", Untip)
    h.go = go
    frame.hero = h
    return h
end

local function Chip(i)
    if chips[i] then return chips[i] end
    local b = CreateFrame("Button", nil, frame)
    b.bg = Panel(b, DIM)
    b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetSize(24, 24)
    b.icon:SetPoint("LEFT", b, "LEFT", 6, 0)
    b.name = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    b.name:SetPoint("TOPLEFT", b.icon, "TOPRIGHT", 6, 1)
    b.name:SetJustifyH("LEFT")
    b.name:SetWordWrap(false)
    b.skill = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.skill:SetPoint("BOTTOMLEFT", b.icon, "BOTTOMRIGHT", 6, -1)
    b.skill:SetJustifyH("LEFT")
    b.barBack, b.barFill = SkillBar(b, 10, 4)
    b.barBack:SetPoint("LEFT", b.skill, "RIGHT", 6, 0)
    b.step = b:CreateTexture(nil, "ARTWORK")      -- the next step's icon: a book, a trainer, a recipe
    b.step:SetSize(18, 18)
    b.step:SetPoint("RIGHT", b, "RIGHT", -6, 0)
    b:SetScript("OnEnter", Tip)
    b:SetScript("OnLeave", Untip)
    b:SetScript("OnClick", function(self)
        current.tile, current.offset, current.folded = self.prof, 0, nil
        Layout()
    end)
    chips[i] = b
    return b
end

local function Search()
    if frame.search then return frame.search end
    local s = CreateFrame("EditBox", nil, frame, "InputBoxTemplate")
    s:SetSize(210, SEARCH_H - 2)
    s:SetAutoFocus(false)
    s.bg = Panel(s, { 0, 0, 0, 0.35 })
    s.hint = s:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    s.hint:SetPoint("LEFT", s, "LEFT", 4, 0)
    s.hint:SetJustifyH("LEFT")
    s:SetScript("OnTextChanged", function(self)
        local text = self:GetText() or ""
        if text == filters.search then return end
        filters.search, current.offset = text, 0
        Layout()
    end)
    s:SetScript("OnEscapePressed", function(self) if self.ClearFocus then self:ClearFocus() end end)
    s:SetScript("OnEnterPressed", function(self) if self.ClearFocus then self:ClearFocus() end end)
    frame.search = s
    return s
end

local function Toggle(i)
    if toggles[i] then return toggles[i] end
    local b = CreateFrame("Button", nil, frame)
    b:SetHeight(SEARCH_H)
    b.box = b:CreateTexture(nil, "ARTWORK")
    b.box:SetSize(18, 18)
    b.box:SetPoint("LEFT", b, "LEFT", 0, 0)
    b.box:SetTexture("Interface\\Buttons\\UI-CheckBox-Up")
    b.check = b:CreateTexture(nil, "OVERLAY")
    b.check:SetSize(18, 18)
    b.check:SetPoint("LEFT", b, "LEFT", 0, 0)
    b.check:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
    b.label = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.label:SetPoint("LEFT", b.box, "RIGHT", 3, 0)
    b.label:SetJustifyH("LEFT")
    b:SetScript("OnClick", function(self)
        filters[self.key] = not filters[self.key]
        current.offset = 0
        Layout()
    end)
    b:SetScript("OnEnter", Tip)
    b:SetScript("OnLeave", Untip)
    toggles[i] = b
    return b
end

local function Grid()
    if frame.grid then return frame.grid end
    local g = CreateFrame("Frame", nil, frame)
    if g.EnableMouseWheel then g:EnableMouseWheel(true) end
    g:SetScript("OnMouseWheel", function(_, delta)
        current.offset = math.max(0, current.offset - (delta > 0 and 1 or -1))
        Layout()
    end)
    frame.grid = g
    return g
end

local function Cell(i)
    if cells[i] then return cells[i] end
    local r = CreateFrame("Button", nil, Grid())
    r:SetSize(CELL_W, CELL_H)
    if r.RegisterForClicks then r:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
    r.bg = Panel(r, DIM)
    r:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    r.mark = r:CreateTexture(nil, "ARTWORK")      -- the skill color, beside the icon
    r.mark:SetSize(3, CELL_H - 10)
    r.mark:SetPoint("LEFT", r, "LEFT", 3, 0)
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(28, 28)
    r.icon:SetPoint("LEFT", r, "LEFT", 10, 0)
    local room = CELL_W - 46 - PIN_SIZE - PIN_INSET - 16 - 12
    r.room = room
    r.name = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    r.name:SetPoint("TOPLEFT", r.icon, "TOPRIGHT", 8, 0)
    r.name:SetWidth(room)
    r.name:SetJustifyH("LEFT")
    r.name:SetWordWrap(false)
    r.where = r:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    r.where:SetPoint("TOPLEFT", r.name, "BOTTOMLEFT", 0, -4)
    r.where:SetWidth(room)
    r.where:SetJustifyH("LEFT")
    r.where:SetWordWrap(false)
    -- exactly two affordances: the map pin, and the mark that says you can learn it now
    r.way = PinButton(r)
    r.way:SetPoint("RIGHT", r, "RIGHT", -PIN_INSET, 0)
    r.done = r:CreateTexture(nil, "OVERLAY")
    r.done:SetSize(16, 16)
    r.done:SetPoint("RIGHT", r.way, "LEFT", -6, 0)
    r.done:SetTexture("Interface\\RaidFrame\\ReadyCheck-Ready")
    r:SetScript("OnClick", function(self, button)
        local row = self.row
        if not row then return end
        if button == "RightButton" then       -- more: the recipe's Wowhead link, to copy
            local url = ns.WowheadURL and ns.WowheadURL({ itemID = row.itemID, learnID = row.learnID or row.spellID })
            if url and ns.ShowCopyLink then ns.ShowCopyLink(url) end
        elseif row.mapID then
            ns.Waypoint(row)
        end
    end)
    r:SetScript("OnEnter", Tip)
    r:SetScript("OnLeave", Untip)
    cells[i] = r
    return r
end

local function StepHead(i)
    if sheads[i] then return sheads[i] end
    local h = CreateFrame("Button", nil, Grid())
    h:SetSize(CW, SHEAD_H - 4)
    h.fold = h:CreateTexture(nil, "ARTWORK")      -- the game's plus and minus buttons
    h.fold:SetSize(14, 14)
    h.fold:SetPoint("LEFT", h, "LEFT", 2, 0)
    h.text = h:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    h.text:SetPoint("LEFT", h.fold, "RIGHT", 6, 0)
    h.text:SetJustifyH("LEFT")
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

local function CharRow(i)
    if charRows[i] then return charRows[i] end
    local b = CreateFrame("Button", nil, Grid())
    b:SetSize(CW, CHAR_H - 6)
    b.bg = Panel(b, DIM)
    b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    b.name = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    b.name:SetPoint("TOPLEFT", b, "TOPLEFT", 10, -6)
    b.name:SetJustifyH("LEFT")
    b.name:SetWordWrap(false)
    b.sub = b:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    b.sub:SetPoint("TOPLEFT", b.name, "BOTTOMLEFT", 0, -4)
    b.sub:SetJustifyH("LEFT")
    b.sub:SetWordWrap(false)
    b.profs = {}
    b:SetScript("OnClick", function(self)
        current.key, current.section, current.tile, current.offset, current.folded = self.key, "profs", nil, 0, nil
        Layout()
    end)
    b:SetScript("OnEnter", Tip)
    b:SetScript("OnLeave", Untip)
    charRows[i] = b
    return b
end

-- A character's profession, one click from the Characters list (as today's tabs and tiles were)
local function CharProf(row, k)
    if row.profs[k] then return row.profs[k] end
    local p = CreateFrame("Button", nil, row)
    p:SetSize(28, 28)
    p.icon = p:CreateTexture(nil, "ARTWORK")
    p.icon:SetSize(28, 28)
    p.icon:SetPoint("CENTER", p, "CENTER", 0, 0)
    p:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    p:SetScript("OnClick", function(self)
        current.key, current.section, current.tile, current.offset, current.folded = self.key, "profs", self.prof, 0, nil
        Layout()
    end)
    p:SetScript("OnEnter", Tip)
    p:SetScript("OnLeave", Untip)
    row.profs[k] = p
    return p
end

local function Footer()
    if frame.here then return end
    frame.here = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    frame.here:SetSize(112, 22)
    frame.here:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", CX, PAD)
    frame.here:SetScript("OnClick", function()
        frame:Hide()
        ns.Check(true)
    end)
    frame.here:SetScript("OnEnter", Tip)
    frame.here:SetScript("OnLeave", Untip)
    frame.hint = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    frame.hint:SetJustifyH("LEFT")
    frame.gmore = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    frame.gmore:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -PAD - 4, PAD + 6)
    frame.gmore:SetJustifyH("RIGHT")
    frame.measure = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")   -- (measures a button's words; never shown)
    frame.measure:Hide()
    frame.ctitle = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
    frame.ctitle:SetPoint("TOPLEFT", frame, "TOPLEFT", CX + 4, -TOP - 6)
    frame.ctitle:SetJustifyH("LEFT")
    frame.note = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    frame.note:SetWidth(CW - 20)
    frame.note:SetJustifyH("LEFT")
end

-- Everything the reworked window draws, hidden (and the #197 window's parts, for the other way)
local function HideNew()
    HideAll(chips); HideAll(cells); HideAll(sheads); HideAll(rail); HideAll(charRows); HideAll(toggles)
    for _, key in ipairs({ "hero", "search", "here", "hint", "gmore", "ctitle", "note", "stepBack", "stepFill" }) do
        if frame[key] then frame[key]:Hide() end
    end
end

local function SetFit(fs, text, room)
    if ns.FitText then ns.FitText(fs, text, room) else fs:SetText(text) end
end

local function DrawHero(h, char, prof, secs)
    local p = char.profs and char.profs[prof] or {}
    local rank, max = tonumber(p.rank) or 0, tonumber(p.max) or 0
    local back, fill = BarStyle()
    local lit = max > 0 and math.floor(RING_DOTS * math.min(1, rank / max) + 0.5) or 0
    for i, d in ipairs(h.dots) do
        local c = i <= lit and fill or back
        d:SetColorTexture(c[1], c[2], c[3], i <= lit and 1 or (c[4] or 1))
    end
    h.skill:SetText(string.format("%d / %d", rank, max))
    -- the Waypoint button as wide as its word, in every language; the words beside it get the rest
    h.go.text:SetText(T("Waypoint"))
    local gw = h.go.text.GetStringWidth and h.go.text:GetStringWidth() or 60
    h.go.text:SetWidth(gw + 1)
    h.go:SetWidth(math.max(110, math.ceil(34 + gw + 14)))
    local tw = CW - h.trackX - h.go:GetWidth() - 28
    for _, fs in ipairs({ h.prof, h.next, h.where }) do fs:SetWidth(tw) end
    SetFit(h.prof, prof, tw)
    local parts = StepParts(secs and secs.step, rank)
    if parts then
        SetFit(h.next, string.format(T("Next: %s"), parts.name), tw)
        SetFit(h.where, parts.where, tw)
        h.go.row, h.go.tip = parts.row, parts.tip
        h.go:SetShown(parts.row.mapID and true or false)
    else
        SetFit(h.next, T("Nothing left to learn here."), tw)
        h.where:SetText("")
        h.go.row, h.go.tip = nil, nil
        h.go:Hide()
    end
    h.step = parts
    h.trackFill:SetWidth(math.max(1, h.trackW * math.min(1, rank / 300)))
    h.trackFill:SetShown(rank > 0)
    local icon = ProfIcon(prof, ns.db and ns.db.profIcons and ns.db.profIcons[prof])
    for _, k in ipairs(h.marks) do
        k.reached = rank >= k.at
        k.icon:SetTexture(icon)
        k.icon:SetAlpha(k.reached and 1 or 0.3)
        k.num:SetTextColor(k.reached and 1 or 0.5, k.reached and 1 or 0.5, k.reached and 1 or 0.5)
        k.tip = { string.format("%s %d", T(RANK_WORDS[k.at]), k.at),
                  k.reached and T("reached") or string.format(T("%d to go"), k.at - rank) }
        k:Show()
    end
    h:Show()
end

-- The lines under the search, in order: each section's heading (with what it shows of what it
-- holds), then its tiles two to a line
local function ProfLines(secs, rank)
    local lines = {}
    for _, sec in ipairs(secs) do
        local total = #sec.rows
        if total > 0 then
            local shown = {}
            for _, r in ipairs(sec.rows) do if O.Keep(r, rank) then shown[#shown + 1] = r end end
            local folded = current.folded[sec.key]
            if folded == nil then folded = sec.folded or false end
            lines[#lines + 1] = { head = sec, folded = folded, shown = #shown, total = total, h = SHEAD_H }
            if not folded then
                for k = 1, #shown, 2 do lines[#lines + 1] = { pair = { shown[k], shown[k + 1] }, h = CELL_H + CELL_GAP } end
            end
        end
    end
    return lines
end

local function DrawCell(c, row, rank)
    local col = O.Ready(row, rank) and not row.afterRank and O.Color(row, rank) or nil   -- (the color once it gives skill)
    local m = col and MARK[col]
    if m then c.mark:SetColorTexture(m[1], m[2], m[3], 1); c.mark:Show() else c.mark:Hide() end
    c.iconPath = O.RowIcon(row)
    c.icon:SetTexture(c.iconPath); c.icon:Show()
    SetFit(c.name, row.name, c.room)
    local zone = ZoneName(row.mapID)
    local where = row.who and zone and (row.who .. ", " .. zone) or row.who or zone or T(SOURCE_WORDS[row.source])
    SetFit(c.where, where, c.room)
    c.row, c.tip = row, RowTip(row, rank)
    c.ready = O.Ready(row, rank)
    c.done:SetAlpha(c.ready and 1 or 0.25)
    c.way.row = row
    c.way.tip = { T("Waypoint"), row.who and zone and (row.who .. " · " .. zone) or row.who or zone }
    c.way:SetShown(row.mapID and true or false)
    c:Show()
end

local function CharLines(chars, viewing)
    local lines = {}
    for _, c in ipairs(chars) do lines[#lines + 1] = { char = c, on = c.key == viewing, h = CHAR_H } end
    return lines
end

local function DrawChar(b, l, i)
    local c = l.char
    b.key = c.key
    Lit(b.bg, l.on)
    local sum = O.Summary(c.char)
    local n = math.min(#sum.profs, 6)
    local room = CW - 20 - n * 32 - 8
    SetFit(b.name, c.char.name or "?", room)
    local parts = {}
    if tonumber(c.char.level) then parts[#parts + 1] = string.format(T("level %d"), c.char.level) end
    for _, p in ipairs(sum.profs) do parts[#parts + 1] = string.format("%s %d / %d", p.name, p.rank, p.max) end
    if #sum.profs == 0 then parts[#parts + 1] = T("Open your profession windows once, and your progress shows here.") end
    SetFit(b.sub, table.concat(parts, " · "), room)
    b.tip = { c.char.name or "?", T("Click to see their professions.") }
    for _, p in ipairs(b.profs) do p:Hide() end
    for k = 1, n do
        local p, info = CharProf(b, k), sum.profs[k]
        p:ClearAllPoints()
        p:SetPoint("RIGHT", b, "RIGHT", -8 - (n - k) * 32, 0)
        p.key, p.prof = c.key, info.name
        p.icon:SetTexture(ProfIcon(info.name, info.icon))
        p.tip = { info.name, string.format(T("skill %d of %d"), info.rank, info.max) }
        p:Show()
    end
    b:Show()
    return i
end

local function NewLayout(pick, chars)
    HideNew()
    Footer()
    frame.right:Hide()
    frame.accent:Hide()
    frame.barBack:Hide(); frame.barFill:Hide()
    frame.sub:SetText("")      -- the labeled header only (review of #216)
    frame.title:SetTextColor(1, 1, 1)
    current.section = current.section or "profs"
    -- the rail: one click goes anywhere; the section you're in is lit
    for i, key in ipairs(O.SECTIONS) do
        local b = RailItem(i)
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD, -TOP - (i - 1) * (RAIL_H + RAIL_GAP))
        b.section = key
        b.icon:SetTexture(RAIL[key].icon)
        SetFit(b.word, T(RAIL[key].word), RAIL_W - 6)
        local on = key == current.section
        b.on = on
        Lit(b.bg, on)
        b.word:SetTextColor(on and 1 or 0.65, on and 1 or 0.65, on and 1 or 0.65)
        b.tip = { T(RAIL[key].word) }
        b:Show()
    end
    local char = pick and pick.char
    if char then
        local capped, n = O.Capped(char)
        frame.title:SetText(string.format(T("%s · %d of %d professions capped"), char.name or "?", capped, n))
        if not frame.stepBack then      -- the header's bar, in the card's style like the chips'
            frame.stepBack, frame.stepFill = SkillBar(frame, 200, 6)
            frame.stepBack:SetPoint("TOPLEFT", frame.title, "BOTTOMLEFT", 0, -6)
        end
        if n > 0 then SetBar(frame.stepBack, frame.stepFill, 200, capped, n) end
    else
        frame.title:SetText(T("Overview"))
    end
    local y, lines, rank = TOP, {}, 0
    local section = current.section
    frame.hint:ClearAllPoints()
    local here = pick and pick.key == ns.charKey
    if here then
        frame.here:SetText(T("What's here"))
        frame.measure:SetText(T("What's here"))
        frame.here:SetWidth(math.max(112, math.ceil((frame.measure:GetStringWidth() or 80) + 28)))
        frame.here.tip = { T("What's here"), T("Open the card") }
        frame.here:Show()
        frame.hint:SetPoint("LEFT", frame.here, "RIGHT", 12, 0)
    else
        frame.hint:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", CX, PAD + 6)
    end
    if section == "chars" then
        frame.ctitle:SetText(T("Characters")); frame.ctitle:Show()
        y = TOP + 30
        lines = CharLines(chars, pick and pick.key)
        frame.hint:SetText(T("Click a character to see their professions.")); frame.hint:Show()
    elseif section == "collections" then
        frame.ctitle:SetText(T("Collections")); frame.ctitle:Show()
        frame.note:ClearAllPoints()
        frame.note:SetPoint("TOPLEFT", frame.ctitle, "BOTTOMLEFT", 0, -10)
        frame.note:SetText(T("Coming soon")); frame.note:Show()
        y = TOP + 56
    elseif char then
        local sum = O.Summary(char)
        if not (current.tile and char.profs and char.profs[current.tile]) then
            current.tile = sum.profs[1] and sum.profs[1].name or nil
        end
        if not (current.steps and current.steps.key == pick.key) then current.steps = { key = pick.key, by = {} } end
        local function Secs(name)       -- built once per character while the window is open (#175)
            local secs = current.steps.by[name]
            if not secs then secs = O.Sections(char, name); current.steps.by[name] = secs end
            return secs
        end
        if not current.tile then
            frame.note:ClearAllPoints()
            frame.note:SetPoint("TOPLEFT", frame, "TOPLEFT", CX + 4, -TOP - 6)
            frame.note:SetText(T("Open your profession windows once, and your progress shows here.")); frame.note:Show()
            y = TOP + 40
        else
            local secs = Secs(current.tile)
            rank = tonumber((char.profs[current.tile] or {}).rank) or 0
            local h = Hero()
            h:ClearAllPoints()
            h:SetPoint("TOPLEFT", frame, "TOPLEFT", CX, -y)
            DrawHero(h, char, current.tile, secs)
            y = y + HERO_H + GAP
            -- a chip per profession, up to three to a line: one click picks it
            local cols = math.min(3, #sum.profs)
            local w = (CW - (cols - 1) * CHIP_GAP) / cols
            for i, t in ipairs(sum.profs) do
                local b = Chip(i)
                local col, line = (i - 1) % cols, math.floor((i - 1) / cols)
                b:SetSize(w, CHIP_H)
                b:ClearAllPoints()
                b:SetPoint("TOPLEFT", frame, "TOPLEFT", CX + col * (w + CHIP_GAP), -y - line * (CHIP_H + CHIP_GAP))
                b.prof = t.name
                b.icon:SetTexture(ProfIcon(t.name, t.icon))
                b.skill:SetText(string.format("%d / %d", t.rank, t.max))
                local skillW = b.skill.GetStringWidth and b.skill:GetStringWidth() or 50
                SetFit(b.name, t.name, w - 36 - 30)
                b.barW = math.max(10, w - 36 - 30 - skillW - 6)
                b.barBack:SetWidth(b.barW)
                SetBar(b.barBack, b.barFill, b.barW, t.rank, t.max)
                local parts = StepParts(Secs(t.name).step, t.rank)
                b.tip = { t.name, string.format(T("skill %d of %d"), t.rank, t.max) }
                if not O.SKILL_ONLY[t.name] then
                    if t.total then
                        b.tip[#b.tip + 1] = string.format(T("%d of %d recipes known"), t.known, t.total)
                    else
                        b.tip[#b.tip + 1] = string.format(T("Open your %s window once to count its recipes."), t.name)
                    end
                end
                b.stepIcon = parts and parts.icon or nil
                if parts then
                    b.step:SetTexture(parts.icon)
                    b.step:Show()
                    b.tip[#b.tip + 1] = parts.tip[1]
                else
                    b.step:Hide()
                end
                b.on = t.name == current.tile
                Lit(b.bg, b.on)
                b:Show()
            end
            y = y + math.ceil(#sum.profs / cols) * (CHIP_H + CHIP_GAP) - CHIP_GAP + GAP
            -- search, then the two filters
            local s = Search()
            s:ClearAllPoints()
            s:SetPoint("TOPLEFT", frame, "TOPLEFT", CX + 6, -y - 1)
            if (s:GetText() or "") ~= filters.search then s:SetText(filters.search) end
            s.hint:SetText(filters.search == "" and T("Search a recipe or a place") or "")
            s:Show()
            local x = CX + 6 + 210 + 18
            for i, f in ipairs({ { key = "hideGray", word = "Hide gray recipes" }, { key = "learnNow", word = "Only what I can learn now" } }) do
                local b = Toggle(i)
                b.key = f.key
                b.label:SetText(T(f.word))
                local lw = b.label.GetStringWidth and b.label:GetStringWidth() or 120
                b:SetWidth(18 + 3 + lw + 2)
                b:ClearAllPoints()
                b:SetPoint("TOPLEFT", frame, "TOPLEFT", x, -y)
                b.check:SetShown(filters[f.key] and true or false)
                b.tip = { T(f.word), T("The section counts show what's hidden.") }
                b:Show()
                x = x + 18 + 3 + lw + 18
            end
            y = y + SEARCH_H + GAP
            current.folded = current.folded or {}
            lines = ProfLines(secs, rank)
            if #lines == 0 then
                frame.note:ClearAllPoints()
                frame.note:SetPoint("TOPLEFT", frame, "TOPLEFT", CX + 4, -y)
                frame.note:SetText(T("Nothing left to learn here.")); frame.note:Show()
                y = y + 24
            end
            frame.hint:SetText(T("Click: waypoint · Right-click: Wowhead link")); frame.hint:Show()
        end
    else
        frame.note:ClearAllPoints()
        frame.note:SetPoint("TOPLEFT", frame, "TOPLEFT", CX + 4, -TOP - 6)
        frame.note:SetText(T("Open your profession windows once, and your progress shows here.")); frame.note:Show()
        y = TOP + 40
    end
    -- the grid: a line at a time with the wheel; as tall as what it shows, up to the window's most
    local g = Grid()
    local room = MAX_H - y - FOOT_H
    local function Fits(from)
        local used = 0
        for k = from, #lines do
            if used + lines[k].h > room then return k - 1, used end
            used = used + lines[k].h
        end
        return #lines, used
    end
    local maxOffset = 0
    while maxOffset < #lines - 1 and Fits(maxOffset + 1) < #lines do maxOffset = maxOffset + 1 end
    current.offset = math.max(0, math.min(current.offset, maxOffset))
    local last = Fits(current.offset + 1)
    g:ClearAllPoints()
    g:SetPoint("TOPLEFT", frame, "TOPLEFT", CX, -y)
    g:SetSize(CW, maxOffset > 0 and room or math.max(1, select(2, Fits(1))))
    g:Show()
    local gy, ci, hi, ri = 0, 0, 0, 0
    for k = current.offset + 1, last do
        local l = lines[k]
        if l.head then
            hi = hi + 1
            local h = StepHead(hi)
            h:ClearAllPoints()
            h:SetPoint("TOPLEFT", g, "TOPLEFT", 0, -gy - 2)
            h.key, h.isFolded, h.top = l.head.key, l.folded, -gy
            h.shown, h.total = l.shown, l.total
            h.text:SetText(string.format("%s  %d / %d", l.head.title, l.shown, l.total))
            local c = l.head.key == "collect" and MARK.gray or (l.head.key == "now" and MARK.green) or { 0.9, 0.9, 0.9 }
            h.text:SetTextColor(c[1], c[2], c[3])
            h.foldIcon = l.folded and "Interface\\Buttons\\UI-PlusButton-Up" or "Interface\\Buttons\\UI-MinusButton-Up"
            h.fold:SetTexture(h.foldIcon)
            h.tip = { l.folded and T("Click to open") or T("Click to fold") }
            if l.total > l.shown then h.tip[#h.tip + 1] = string.format(T("%d hidden by your filters"), l.total - l.shown) end
            h:Show()
        elseif l.pair then
            for col, row in ipairs(l.pair) do
                ci = ci + 1
                local c = Cell(ci)
                c:ClearAllPoints()
                c:SetPoint("TOPLEFT", g, "TOPLEFT", (col - 1) * (CELL_W + CELL_GAP), -gy)
                c.top, c.col = -gy, col
                DrawCell(c, row, rank)
            end
        elseif l.char then
            ri = ri + 1
            local b = CharRow(ri)
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", g, "TOPLEFT", 0, -gy)
            b.top = -gy
            DrawChar(b, l, ri)
        end
        gy = gy + l.h
    end
    local below = 0
    for k = last + 1, #lines do
        local l = lines[k]
        below = below + (l.pair and #l.pair or 1)
    end
    if below > 0 then
        frame.gmore:SetText(string.format(T("%d more"), below))
        frame.gmore:Show()
    end
    -- no empty space: the window is as tall as what it shows
    frame:SetHeight(math.max(MIN_H, math.floor(y + g:GetHeight() + FOOT_H + 0.5)))
end

Layout = function()
    local chars = O.Characters()
    local pick
    for _, c in ipairs(chars) do if c.key == current.key then pick = c end end
    pick = pick or chars[1]
    HideAll(tabs); HideAll(tiles); HideAll(rows); HideAll(heads)
    frame.more:Hide()
    frame.right.empty:Hide()
    if O.StepsOn() then
        if pick then current.key = pick.key end
        return NewLayout(pick, chars)
    end
    -- off: the overview from issue #197, exactly as it was
    HideNew()
    if frame.grid then frame.grid:Hide() end
    frame:SetHeight(HEIGHT)
    frame.right:Show()
    frame.accent:Show()
    frame.title:SetTextColor(1, 0.82, 0)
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
    current.steps, current.folded, current.section = nil, nil, "profs"
    filters.search = ""       -- (a search is for this look; the two filters stay for the session)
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
function O._StepTiles() return chips end     -- the profession chips
function O._StepRows() return cells end      -- the recipe tiles in the grid
function O._StepHeads() return sheads end
function O._Rail() return rail end
function O._CharRows() return charRows end
function O._Toggles() return toggles end
ns.MemFrames("others", function() return frame end)   -- (issue #175, /omt mem)
