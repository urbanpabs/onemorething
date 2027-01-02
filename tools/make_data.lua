-- Builds Data.lua from ForeverDB: recipe vendors and profession trainers with map spots.
-- Usage (Lua 5.1), from the repo root:
--   FOREVERDB=path/to/ForeverDB FOREVERDB_FULL=path/to/ForeverDB_Full SLA_CSV=path/to/SkillLineAbility.csv \
--     RECIPEFINDER_DATA=path/to/RecipeFinder/Data/ForeverDB.lua lua tools/make_data.lua Data.lua
-- RECIPEFINDER_DATA is optional (Forever's new trainer recipes, see below).
-- FDBNET_DATA is optional: ForeverDB.net's addon Data folder (trainer skills, recipes not in Forever).
-- SEEN_DIR (default data/seen): /omt exports from players, applied last.
-- ForeverDB is GPL-3.0 (see LICENSE-DATA.txt). SkillLineAbility comes from wago.tools for the Forever build.
local function dir(name, default) local v = os.getenv(name) or default; if v:sub(-1) ~= "/" then v = v .. "/" end return v end
local function load_into(path, env) local c = assert(loadfile(path)); setfenv(c, env); c() end
local env, fenv = {}, {}
for _, f in ipairs({"ForeverDB.lua","ForeverDB_2.lua","ForeverDB_3.lua","ForeverDB_4.lua","ForeverDB_5.lua"}) do load_into(dir("FOREVERDB", "ForeverDB")..f, env) end
local fdir = dir("FOREVERDB_FULL", "ForeverDB_Full")
for _, f in ipairs({"ForeverDB_Full.lua","ForeverDB_Full_2.lua","ForeverDB_Full_3.lua","ForeverDB_Full_4.lua","ForeverDB_Full_5.lua","ForeverDB_Full_6.lua","ForeverDB_Full_7.lua","ForeverDB_Full_8.lua","ForeverDB_Full_9.lua","ForeverDB_Full_10.lua"}) do load_into(fdir..f, fenv) end
local D, F = env.ForeverDB, fenv.ForeverDBFull

-- Forever's own skill-up colors per recipe spell, from SkillLineAbility (wago.tools CSV, build 1.60.1.71346):
-- [spellID] = { yellow from, gray from }
local SLA = {}
local SLAFAC = {}   -- [spellID] = "A" or "H": only that faction can learn it
local SLALINE = {}  -- [spellID] = { [skill line] = true }: where Forever's client files it
-- [spellID] = { [skill line] = true }: AcquireMethod 3, the line's trainers don't teach it (issue #77:
-- Forever moved healing potions to First Aid, and marks Alchemy's old ones 3; every recipe an
-- Alchemy trainer really teaches has 0, and players' trainer exports agree)
local SLANOTTAUGHT = {}
local levelSure = {}   -- [trainer spellID] = true: a player saw its level requirement in game
do
  local f = io.open(os.getenv("SLA_CSV") or "SkillLineAbility.csv")
  if f then
    local header = f:read("*l")
    local cols = {}
    local i = 0
    for name in (header .. ","):gmatch("([^,]*),") do i = i + 1; cols[name] = i end
    for line in f:lines() do
      local fields = {}
      for v in (line .. ","):gmatch("([^,]*),") do fields[#fields + 1] = v end
      local spell = tonumber(fields[cols.Spell])
      local low, high = tonumber(fields[cols.TrivialSkillLineRankLow]), tonumber(fields[cols.TrivialSkillLineRankHigh])
      if spell and low and high and high > 0 then SLA[spell] = { low, high } end
      -- Which profession Forever's client files the recipe under (the data audit, issue #23)
      local line = tonumber(fields[cols.SkillLine] or "")
      if spell and line then SLALINE[spell] = SLALINE[spell] or {}; SLALINE[spell][line] = true end
      if spell and line and fields[cols.AcquireMethod] == "3" then
        SLANOTTAUGHT[spell] = SLANOTTAUGHT[spell] or {}; SLANOTTAUGHT[spell][line] = true
      end
      -- One faction's version of a recipe (Faction Banner: a Horde one and an Alliance one,
      -- same name, same trainer; an Alliance player was offered the Horde one, Dec 12)
      local mask = tonumber(fields[cols.RaceMasks_0] or "")
      if spell and mask and mask ~= 0 and mask ~= -1 then
        if mask < 0 then mask = mask + 4294967296 end
        local function bit(b) return math.floor(mask / 2 ^ b) % 2 == 1 end
        local alliance = bit(0) or bit(2) or bit(3) or bit(6)   -- Human, Dwarf, Night Elf, Gnome
        local horde = bit(1) or bit(4) or bit(5) or bit(7)      -- Orc, Undead, Tauren, Troll
        if alliance ~= horde then SLAFAC[spell] = alliance and "A" or "H" end
      end
    end
    f:close()
  end
end

local PROFS = { "Alchemy", "Blacksmithing", "Cooking", "Enchanting", "Engineering", "First Aid", "Fishing", "Leatherworking", "Tailoring", "Mining", "Herbalism", "Skinning" }
local PI = {} for i, p in ipairs(PROFS) do PI[p] = i end
local SUBCLASS = { [1]="Leatherworking", [2]="Tailoring", [3]="Engineering", [4]="Blacksmithing", [5]="Cooking", [6]="Alchemy", [7]="First Aid", [8]="Enchanting", [9]="Fishing" }
local SKILLLINE = { [171]="Alchemy", [164]="Blacksmithing", [185]="Cooking", [333]="Enchanting", [202]="Engineering", [129]="First Aid", [356]="Fishing", [165]="Leatherworking", [197]="Tailoring", [186]="Mining", [182]="Herbalism", [393]="Skinning" }

-- What's Training? by Sveng (MIT, data/sources/whatstraining): Forever's own recipe data
-- ("Camelot" is Forever's name in the game files). Its profession ranks carry Forever's real
-- level requirements (Journeyman Cook: none; Journeyman Fishing: 10, as players saw), and its
-- sources list vendors, trainers, the quests that teach recipes and the bosses that drop them.
local WT = { recipes = {}, sources = {}, srcOf = {}, level = {}, teach = {}, prof = {}, skill = {}, how = {} }
do
  local dirWT = os.getenv("WT_DATA") or "data/sources/whatstraining"
  local wtns = { Recipes = {}, L = setmetatable({}, { __index = function(_, k) return k end }) }   -- (its translations aren't needed)
  local any = false
  for _, prof in ipairs({ "Alchemy", "Blacksmithing", "Cooking", "Enchanting", "Engineering", "FirstAid", "Fishing",
      "Herbalism", "Leatherworking", "Mining", "Skinning", "Tailoring" }) do
    local c = loadfile(dirWT .. "/recipes/" .. prof .. ".lua")
    if c then setfenv(c, setmetatable({}, { __index = _G })); c(nil, wtns); any = true end
  end
  for line, list in pairs(wtns.Recipes) do
    local profName = SKILLLINE[line]
    for _, r in ipairs(list) do
      if r.spell then
        WT.prof[r.spell], WT.skill[r.spell] = profName, r.skill
        if r.rank and r.level then WT.level[r.spell] = r.level end
        if r.teach then WT.teach[r.spell] = r.teach end
        if type(r.source) == "table" then WT.how[r.spell] = table.concat(r.source, ", ") end
      end
    end
  end
  local wenv = setmetatable({}, { __index = _G })
  local c = loadfile(dirWT .. "/sources/Data.lua")
  if c then
    setfenv(c, wenv); c()
    local data = wenv.WhatsTraining_RecipeSourcesData
    for _, prof in ipairs({ "Alchemy", "Blacksmithing", "Cooking", "Enchanting", "Engineering", "FirstAid", "Fishing",
        "Herbalism", "Leatherworking", "Mining", "Skinning", "Tailoring" }) do
      local cp = loadfile(dirWT .. "/sources/" .. prof .. ".lua")
      if cp then setfenv(cp, wenv); cp() end
    end
    WT.sources, WT.srcOf = data.sources or {}, data.recipes or {}
  end
  local n = 0 for _ in pairs(WT.srcOf) do n = n + 1 end
  print("What's Training: recipes", any and "loaded" or "MISSING", "recipe sources", n)
end

-- AllTheThings (MIT, data/sources/att, its Forever "Camelot" database): which NPC sells or drops
-- which recipe, as one more witness. Not used for levels: it carries Classic's (Journeyman Cook
-- at 10, where Forever has none).
local ATT = {}
-- AllTheThings' holiday headers carry the game's event (e=): quests and NPCs under one only
-- happen during it (Fariel Starsong's Lunar Festival quests, Dec 13). Their event numbers:
local ATT_EVENT = { [1] = "darkmoon", [9] = "loveintheair", [13] = "childrensweek", [14] = "winterveil",
  [16] = "hallowsend", [17] = "harvest", [18] = "lunar" }
local ATT_HOLIDAY_QUEST, ATT_HOLIDAY_NPC = {}, {}
do
  local dirATT = os.getenv("ATT_DATA") or "data/sources/att"
  local handlers = {}
  local function node(kind) return function(id, ...)
    local props
    if type(id) == "table" then props, id = id, nil end
    for i = 1, select("#", ...) do local a = select(i, ...); if type(a) == "table" then props = a end end
    return { k = kind, id = id, p = props or {} } end end
  local U = setmetatable({}, { __index = function(_, key)
    if key == "AddEventHandler" then return function(_, fn) handlers[#handlers + 1] = fn end end
    if type(key) == "string" and key:find("^Create") then return node(key:sub(7)) end
    return setmetatable({}, { __index = function() return 0 end, __call = function() return {} end })
  end })
  local cats, files = {}, 0
  for _, f in ipairs({ "Instances", "Professions", "WorldDrops", "Zones", "Holidays" }) do
    local fh = io.open(dirATT .. "/" .. f .. ".lua", "rb")
    if fh then
      local src = fh:read("*a"); fh:close()
      src = src:gsub("^\239\187\191", "")   -- (a byte-order mark Lua 5.1 can't read)
      local c = loadstring(src, f)
      if c then handlers = {}; c("AllTheThings", U); for _, fn in ipairs(handlers) do pcall(fn, cats) end; files = files + 1 end
    end
  end
  local n = 0
  local function walk(t, npc, ev)
    if type(t) ~= "table" then return end
    if t.p and type(t.p.e) == "number" then ev = t.p.e end
    if t.k == "NPC" and type(t.id) == "number" and t.id > 0 then npc = t.id end
    if ev and ATT_EVENT[ev] and type(t.id) == "number" and t.id > 0 then
      if t.k == "Quest" then ATT_HOLIDAY_QUEST[t.id] = ATT_EVENT[ev] end
      if t.k == "NPC" then ATT_HOLIDAY_NPC[t.id] = ATT_EVENT[ev] end
    end
    local itemID = (t.k == "Item" and type(t.id) == "number" and t.id) or (t.k == "Recipe" and t.p and type(t.p.itemID) == "number" and t.p.itemID)
    if itemID then
      if npc and not ATT[npc .. ":" .. itemID] then ATT[npc .. ":" .. itemID] = true; n = n + 1 end
      for _, cr in ipairs(t.p and t.p.crs or {}) do if not ATT[cr .. ":" .. itemID] then ATT[cr .. ":" .. itemID] = true; n = n + 1 end end
    end
    if t.p and t.p.g then for _, ch in ipairs(t.p.g) do walk(ch, npc, ev) end end
    if t.p then for _, ch in ipairs(t.p) do walk(ch, npc, ev) end end   -- (some headers list children directly)
    if not t.k then for _, ch in pairs(t) do walk(ch, npc, ev) end end
  end
  walk(cats, nil)
  print("AllTheThings: files", files, "npc:item pairs", n)
end

-- world -> map conversion from Forever's own map bounds (checked: 87% of known spots within 1.5%)
local bounds, cities = {}, {}
for _, r in pairs(D.umaa) do
  if r[8] and not bounds[r[1]] then bounds[r[1]] = { inst = r[2], minX = r[8], minY = r[9], maxX = r[11], maxY = r[12] } end
end
local SKIP_MAPS = { [947] = true, [1414] = true, [1415] = true }
-- Whole-world and continent maps (type 0 to 2) are never "here", and a waypoint on one goes
-- nowhere. Forever has spare copies, 1463 Eastern Kingdoms and 1464 Kalimdor, that were read as
-- capitals (Cookie, Dec 13: Malorne Bladeleaf's spot on 1464 beat the trainer on Zephras Isle).
for m, u in pairs(D.umap) do if type(u[3]) == "number" and u[3] <= 2 then SKIP_MAPS[m] = true end end
for m, u in pairs(D.umap) do if u[4] == 0 and not SKIP_MAPS[m] then cities[m] = true end end
-- Zone borders (issue #78): a map is a rectangle that overlaps its neighbors, so a spawn falls
-- inside several maps' rectangles (a Windshear Geomancer in Stonetalon also landed on the
-- Barrens' top edge). ForeverDB's zbord has each zone's real border, from Forever's client
-- terrain, as polygons in that map's own 0-1000 coordinates. A spot counts for a map only if
-- it's inside the map's border; maps without one (cities, small maps) keep the rectangle.
local BORDERS = {}   -- [uiMapID] = { polygon, ... }
for _, z in pairs(D.zbord or {}) do
  if type(z) == "table" and (z.ui or 0) > 0 and type(z.m) == "table" and #z.m > 0 then BORDERS[z.ui] = z.m end
end
local function InPolygon(poly, x, y)
  local inside, j = false, #poly - 1
  for i = 1, #poly - 1, 2 do
    local xi, yi, xj, yj = poly[i], poly[i + 1], poly[j], poly[j + 1]
    if (yi > y) ~= (yj > y) and x < (xj - xi) * (y - yi) / (yj - yi) + xi then inside = not inside end
    j = i
  end
  return inside
end
-- true: inside the map's border (or the map has none); x, y are 0-1
local function InZone(m, x, y)
  local polys = BORDERS[m]
  if not polys then return true end
  for _, poly in ipairs(polys) do if InPolygon(poly, x * 1000, y * 1000) then return true end end
  return false
end
local BORDER_DROPPED, borderNoted = {}, {}   -- for the audit: "name: map" spots taken off, outside that zone's border
local function NoteBorder(s) if not borderNoted[s] then borderNoted[s] = true; BORDER_DROPPED[#BORDER_DROPPED + 1] = s end end
-- One world point -> every map it's on: { {map, x, y}, ... } (0-1), border-checked. A point no
-- border claims (borders are drawn a little inside the coast) keeps every rectangle it's in.
local function Project(inst, wx, wy, skipCities)
  local all, kept = {}, {}
  for m, b in pairs(bounds) do
    if not SKIP_MAPS[m] and not (skipCities and cities[m]) and b.inst == inst then
      local x = (b.maxY - wy) / (b.maxY - b.minY)
      local y = (b.maxX - wx) / (b.maxX - b.minX)
      if x >= 0 and x <= 1 and y >= 0 and y <= 1 then
        all[#all + 1] = { m, x, y }
        if InZone(m, x, y) then kept[#kept + 1] = all[#all] end
      end
    end
  end
  local claimed = false
  for _, p in ipairs(kept) do if BORDERS[p[1]] then claimed = true end end
  if not claimed then return all, {} end
  local dropped = {}
  for _, p in ipairs(all) do if not InZone(p[1], p[2], p[3]) then dropped[#dropped + 1] = p[1] end end
  return kept, dropped
end
local function Spots(npc)
  local out = {}
  local w = D.spw["c" .. npc]
  if w and w[1] then
    local kept, dropped = Project(w[1][1], w[1][2], w[1][3], false)
    for _, p in ipairs(kept) do out[#out + 1] = { p[1], math.floor(p[2] * 10000 + 0.5), math.floor(p[3] * 10000 + 0.5) } end
    local n = D.npc[npc]
    for _, m in ipairs(dropped) do NoteBorder((n and n[1] or ("npc " .. npc)) .. " (" .. npc .. "): map " .. m) end
  end
  if #out == 0 and D.spm["c" .. npc] then
    for m, xy in pairs(D.spm["c" .. npc]) do
      if not SKIP_MAPS[m] then out[#out + 1] = { m, xy[1] * 10, xy[2] * 10 } end
    end
  end
  table.sort(out, function(a, b) return a[1] < b[1] end)
  return out
end

-- vendors
local vendors, items, nv, nvi, nospot = {}, {}, 0, 0, 0
local inv = {}
local function add(npc, it)
  local r = D.item[it]
  if r and r[5] == 9 and SUBCLASS[r[6]] then inv[npc] = inv[npc] or {}; inv[npc][it] = true end
end
for it, list in pairs(D.vend) do for _, npc in ipairs(list) do add(npc, it) end end   -- vend is [item] = { npc, ... }
for npc, rows in pairs(D.vp) do for it in pairs(rows) do add(npc, it) end end
for npc, rows in pairs(D.vendx) do for it in pairs(rows) do add(npc, it) end end
for npc, set in pairs(inv) do
  local n = D.npc[npc]
  local spots = Spots(npc)
  if n and #spots > 0 then
    local rows = {}
    for it in pairs(set) do
      local r = D.item[it]
      -- Seen in Forever at this vendor = exact; otherwise the item's list price from the game files
      local seen = (D.vp[npc] and D.vp[npc][it] and D.vp[npc][it][1])
        or (D.vendx[npc] and D.vendx[npc][it] and D.vendx[npc][it].p)
      local price = seen or (D.iprice[it] and D.iprice[it][1]) or 0
      local exact = seen and 1 or 0
      -- The recipe spell this item teaches (so the addon can ask the game if you know it)
      local learn = 0
      for _, eff in ipairs(D.ieff[it] or {}) do
        if eff[2] == 6 and eff[1] then learn = eff[1] end
      end
      local limited = (D.vlim[npc] and D.vlim[npc][it]) and 1 or 0
      local c = SLA[learn] or { 0, 0 }
      rows[#rows + 1] = { it, PI[SUBCLASS[r[6]]], tonumber(r[11]) or 0, price, limited, exact, learn, c[1], c[2] }
      items[it] = { r[1], r[2] or 1, r[8] or 0 }
      nvi = nvi + 1
    end
    table.sort(rows, function(a, b) return a[1] < b[1] end)
    vendors[npc] = { n[1], D.nfac[npc] or "", spots, rows }
    nv = nv + 1
  elseif n then nospot = nospot + 1 end
end

-- mob drops: recipes that drop from mobs out in the world, at 1% or better.
-- Every spawn counts (a mob roams a camp, not one spot), merged into a few spots per map.
-- (spw is { { instance, x, y, x, y, ... }, ... }: every spawn, not just the first, issue #78, so a
-- mob that really lives in two zones has spots in both)
local function AllSpots(npc)
  local out, seen, dropped, perMap = {}, {}, {}, {}
  for _, w in ipairs(D.spw["c" .. npc] or {}) do
    local inst = w[1]
    for i = 2, #w - 1, 2 do
      local kept, off = Project(inst, w[i], w[i + 1], true)
      for _, m in ipairs(off) do dropped[m] = true end
      for _, p in ipairs(kept) do
        local m, x, y = p[1], p[2], p[3]
        local cell = m .. ":" .. math.floor(x * 20) .. ":" .. math.floor(y * 20)   -- one spot per 5% square
        if not seen[cell] then
          seen[cell] = true
          out[#out + 1] = { m, math.floor(x * 10000 + 0.5), math.floor(y * 10000 + 0.5) }
        end
      end
    end
  end
  table.sort(out, function(a, b) if a[1] ~= b[1] then return a[1] < b[1] end if a[2] ~= b[2] then return a[2] < b[2] end return a[3] < b[3] end)
  local capped = {}   -- at most 12 spots on each map
  for _, sp in ipairs(out) do
    perMap[sp[1]] = (perMap[sp[1]] or 0) + 1
    if perMap[sp[1]] <= 12 then capped[#capped + 1] = sp end
  end
  local n = D.npc[npc] or (F.npc and F.npc[npc])
  for m in pairs(dropped) do
    if not perMap[m] then NoteBorder((n and n[1] or ("npc " .. npc)) .. " (" .. npc .. "): map " .. m) end
  end
  return capped
end
local drops, nd, ndi, ndungeon = {}, 0, 0, 0
-- A mob inside a dungeon (Unstable Sentinel in the City of Dalaran, Dec 12: its Blueprint:
-- Spinning Wheel never reached the card): placed at the dungeon's entrance, with its name
-- Classic dungeon bosses (Cookie in the Deadmines) are recorded by where they stand on the
-- dungeon's own map: find the dungeon whose map that is
-- (Blackrock Depths' map has an area of its own with no entrance listed: matched by name)
local dungeonByMap, dngByName = {}, {}
for areaID, d in pairs(D.dng or {}) do if type(d[3]) == "table" then dngByName[d[1]] = dngByName[d[1]] or areaID end end
for areaID, a in pairs(D.area or {}) do
  if type(a) == "table" and a[2] and a[2] ~= 0 and a[2] ~= 1 then
    local found = (D.dng and D.dng[areaID] and areaID) or dngByName[a[1]]
    if found then dungeonByMap[a[2]] = found end
  end
end
local function Dungeon(npc)
  local ind = D.ind and D.ind["c" .. npc]
  local areaID = ind and ind[1]
  if not areaID then
    local w = D.spw["c" .. npc]
    areaID = w and w[1] and dungeonByMap[w[1][1]]
  end
  local d = areaID and D.dng and D.dng[areaID]
  if not (d and type(d[3]) == "table") then return nil end
  local spots = {}
  for i = 1, #d[3] - 2, 3 do spots[#spots + 1] = { d[3][i], d[3][i + 1] * 10, d[3][i + 2] * 10 } end
  if #spots == 0 then return nil end
  return d[1], spots
end
-- ForeverDB's drop table is per item: D.drop[item] = { mob, chance, mob, chance, ... }
-- (its README: "per item: {source, chance per 10000}"). Turn it round so every mob has its list.
-- It used to be read as mob -> items too, which made up drops whenever an item's number was
-- also an NPC's: Mageroyal is 785, so its mobs' numbers were read as recipes the Skeletal
-- Warder drops. And a recipe whose number was also an NPC's lost all its real mobs: Recipe:
-- Cooked Crab Claw is 2698, and so is George Candarte (Paula, Dec 13: it dropped from a
-- Greymist Raider while she farmed).
local dropLists = {}
for item, list in pairs(D.drop) do
  local r = D.item[item]
  if r and r[5] == 9 then
    for i = 1, #list - 1, 2 do
      local mob = list[i]
      dropLists[mob] = dropLists[mob] or {}
      local l = dropLists[mob]
      l[#l + 1] = item; l[#l + 1] = list[i + 1] or 0
    end
  end
end
-- How many mobs drop each item: a boss's own drop has one to three; a world drop, dozens
local sources = {}
for _, list in pairs(dropLists) do
  for i = 1, #list, 2 do sources[list[i]] = (sources[list[i]] or 0) + 1 end
end
for npc, list in pairs(dropLists) do
  local rows = {}
  local dungeonName, dungeonSpots = Dungeon(npc)
  for i = 1, #list, 2 do
    local it, chance = list[i], list[i + 1] or 0
    local r = D.item[it]
    local junk = r and r[1] and (r[1]:find("Deprecated") or r[1]:find(" OLD$") or r[1]:find("^%[") or r[1]:find("UNUSED"))
    -- chance is in hundredths of a percent; in a dungeon an unrecorded chance (0) still counts
    -- (Forever's new drops often have none yet)
    -- (only a boss's own drop: a world drop with no chance recorded would flood the card)
    -- (gathering professions' Blueprints have no subclass: their skill line says which)
    local profName = r and (SUBCLASS[r[6]] or (r[6] == 0 and SKILLLINE[r[10]]))
    if r and r[5] == 9 and profName and (chance >= 100 or (dungeonName and chance == 0 and (sources[it] or 0) <= 3))
      and not junk then
      local learn = 0
      for _, eff in ipairs(D.ieff[it] or {}) do
        if eff[2] == 6 and eff[1] then learn = eff[1] end
      end
      local c = SLA[learn] or { 0, 0 }
      rows[#rows + 1] = { it, PI[profName], tonumber(r[11]) or 0, chance, learn, c[1], c[2] }
      items[it] = { r[1], r[2] or 1, r[8] or 0 }
    end
  end
  local n = D.npc[npc] or (F.npc and F.npc[npc])
  -- Mobs you can fight: no friendly faction, not a level 1 critter
  local fightable = n and (D.nfac[npc] or "") == "" and (tonumber(n[4]) or 0) > 1
  if #rows > 0 and fightable then
    local spots = AllSpots(npc)
    if #spots > 0 then
      table.sort(rows, function(a, b) return a[1] < b[1] end)
      drops[npc] = { n[1], "", spots, rows }
      nd = nd + 1; ndi = ndi + #rows
    end
  end
  if #rows > 0 and not drops[npc] and dungeonName and n then
    table.sort(rows, function(a, b) return a[1] < b[1] end)
    drops[npc] = { n[1], "", dungeonSpots, rows, dungeonName }
    nd = nd + 1; ndi = ndi + #rows; ndungeon = ndungeon + 1
  end
end

-- What's Training's boss drops: a recipe a dungeon boss drops, placed at the dungeon's entrance
-- (it has the five camping Blueprints ForeverDB couldn't place)
local wtBoss = 0
for spell, src in pairs(WT.srcOf) do
  local item, profName = WT.teach[spell], WT.prof[spell]
  local r = item and D.item[item]
  -- only a boss's own drop (three bosses or fewer): world drops list dozens and would flood the card
  local bossCount = 0
  for _, drop in ipairs(src.drops or {}) do if drop.category == "boss" then bossCount = bossCount + #(drop.sources or {}) end end
  for _, drop in ipairs(bossCount <= 3 and src.drops or {}) do
    local d = drop.category == "boss" and D.dng and D.dng[drop.area]
    if r and profName and d and type(d[3]) == "table" then
      local spots = {}
      for i = 1, #d[3] - 2, 3 do spots[#spots + 1] = { d[3][i], d[3][i + 1] * 10, d[3][i + 2] * 10 } end
      for _, idx in ipairs(drop.sources or {}) do
        local who = WT.sources[idx]
        if who and who.kind == "npc" and who.id then
          local entry = drops[who.id]
          if not entry then
            entry = { who.name or (D.npc[who.id] and D.npc[who.id][1]) or "?", "", spots, {}, d[1] }
            drops[who.id] = entry
            nd = nd + 1
          end
          local has = false
          for _, row in ipairs(entry[4]) do if row[1] == item then has = true end end
          if not has then
            local c = SLA[spell] or { 0, 0 }
            entry[4][#entry[4] + 1] = { item, PI[profName], WT.skill[spell] or tonumber(r[11]) or 0, 0, spell, c[1], c[2] }
            items[item] = items[item] or { r[1], r[2] or 1, r[8] or 0 }
            ndi = ndi + 1; wtBoss = wtBoss + 1
          end
        end
      end
    end
  end
end
print("What's Training: boss drops added", wtBoss)

-- Mob levels for danger skulls (design v1, #236; Paula, Jan 2: "better to err on side of caution").
-- ForeverDB's own creature levels (minLevel, maxLevel), for every mob that drops a recipe here. A
-- mob ForeverDB has no level for (none, 0, or a bad range) gets no entry: no level known, no skulls.
local mobLevels, noLevel = {}, {}
for npc, d in pairs(drops) do
  local n = D.npc[npc] or (F.npc and F.npc[npc])
  local lo, hi = n and tonumber(n[3]), n and tonumber(n[4])
  if lo and hi and lo >= 1 and hi >= lo and hi <= 100 and lo == math.floor(lo) and hi == math.floor(hi) then
    mobLevels[npc] = { lo, hi }
  else
    noLevel[#noLevel + 1] = string.format("%s (%d): ForeverDB has no level for it", d[1], npc)
  end
end

-- trainers
local trainers, spells, nt, nts = {}, {}, 0, 0
-- Profession ranks (Apprentice X, Journeyman X...) are kept too, with the skill cap each one
-- gives as field 9, so the card can say when a trainer here can raise your cap.
local RANK = { Apprentice = 75, Journeyman = 150, Expert = 225, Artisan = 300 }
local RANK_NOUN = { Alchemist = "Alchemy", Blacksmith = "Blacksmithing", Cook = "Cooking", Enchanting = "Enchanting",
  Engineer = "Engineering", ["First Aid"] = "First Aid", Fishing = "Fishing", Herbalist = "Herbalism",
  Leatherworking = "Leatherworking", Miner = "Mining", Skinning = "Skinning", Tailor = "Tailoring",
  -- Forever's own client names its ranks by the profession ("Journeyman Mining")
  Alchemy = "Alchemy", Blacksmithing = "Blacksmithing", Cooking = "Cooking", Engineering = "Engineering",
  Herbalism = "Herbalism", Mining = "Mining", Tailoring = "Tailoring" }
for npc, tr in pairs(D.trainer) do
  local list = {}
  for sid, s in pairs(tr.s or {}) do
    local prof = SKILLLINE[s[2]]
    local ts = D.tspell[sid]
    local sp = F.spell[sid]
    -- Forever's own client name first (its spell table), the Classic server's trainer table after
    -- it: Forever renamed 21 of them, like "Journeyman Herbalist" to "Journeyman Herbalism" and
    -- Mighty Troll's Blood Potion to Elixir (Paula, Dec 14: the card listed both names)
    local clientName = sp and type(sp.n) == "string" and sp.n:match("^%s*(.-)%s*$") or nil
    if clientName == "" then clientName = nil end
    local name = clientName or (ts and ts.n)
    local rankWord, rankOf
    if name then rankWord, rankOf = name:match("^(%a+) (.+)$") end
    local cap = RANK[rankWord or ""] and RANK_NOUN[rankOf or ""] and RANK[rankWord] or nil
    if cap then prof = RANK_NOUN[rankOf] end   -- "Journeyman Herbalist": Apprentice ranks have no skill line
    if prof and name and name ~= prof and (cap or not RANK[rankWord or ""]) then
      list[#list + 1] = sid
      local learnID = (ts and ts.learn) or sid
      local c = SLA[learnID] or { 0, 0 }
      spells[sid] = { name, PI[prof], tonumber(s[3]) or 0, tonumber(s[1]) or 0, tonumber(s[4]) or 0, learnID, c[1], c[2], cap }
    end
  end
  local n = D.npc[npc]
  local spots = Spots(npc)
  if #list > 0 and n and #spots > 0 then
    table.sort(list)
    trainers[npc] = { n[1], D.nfac[npc] or "", spots, list }
    nt = nt + 1; nts = nts + #list
  end
end

-- Forever's new trainer recipes (patterns, plans and formulas trainers sell in Forever,
-- e.g. Frothing Slippers). ForeverDB's trainer table doesn't have them yet; foreverdb.net
-- does. Optional input: RecipeFinder's Data/ForeverDB.lua (GPL-3.0, by quaantax), which is
-- built from the foreverdb.net developer API ("Data from ForeverDB.net", GPL-3.0 with an
-- attribution term). Set RECIPEFINDER_DATA to its path to include them.
local extraRows, extraTrainers, extraSpells, extraCosts = 0, 0, 0, 0
local notTrainerRows = 0   -- RecipeFinder trainer recipes What's Training says no trainer teaches
local rfPath = os.getenv("RECIPEFINDER_DATA")
local rfProduct = {}   -- [recipe spellID] = the item it makes (RecipeFinder's "product")
if rfPath then
  local rns = {}
  local chunk = assert(loadfile(rfPath)); setfenv(chunk, setmetatable({}, { __index = _G })); chunk("RecipeFinder", rns)
  local R = rns.Data
  local RFPROF = { alchemy = "Alchemy", blacksmithing = "Blacksmithing", cooking = "Cooking", enchanting = "Enchanting",
    engineering = "Engineering", firstaid = "First Aid", fishing = "Fishing", leatherworking = "Leatherworking",
    tailoring = "Tailoring", mining = "Mining" }
  -- which NPCs really train which profession (drops odd rows)
  local teaches = {}
  for rprof, list in pairs(R.trainers or {}) do
    for i = 1, #list, 2 do teaches[list[i]] = teaches[list[i]] or {}; teaches[list[i]][rprof] = true end
  end
  -- spells we already have, by the recipe they teach and by profession and name. Never by name
  -- alone: Forever moved some recipes to another profession under the same name (issue #20: First
  -- Aid's Lesser Healing Potion was matched to Alchemy's and listed on First Aid trainers).
  local keyByLearn, keyByName = {}, {}
  for key, sp in pairs(spells) do keyByLearn[sp[6]] = key; keyByName[sp[2] .. ":" .. sp[1]:lower()] = key end
  local soldByVendor = {}
  for _, v in pairs(vendors) do for _, r in ipairs(v[4]) do if r[7] ~= 0 then soldByVendor[r[7]] = true end end end
  local fromForeverDB = {} for npc in pairs(trainers) do fromForeverDB[npc] = true end
  local counted = {}
  local rkeys = {} for k in pairs(R.recipes) do rkeys[#rkeys + 1] = k end table.sort(rkeys)
  for _, r in pairs(R.recipes) do if r.spell and r.product then rfProduct[r.spell] = r.product end end
  for _, rkey in ipairs(rkeys) do
    local r = R.recipes[rkey]
    local prof = RFPROF[r.prof]
    local name = r.name and r.name:gsub("^[^:]+:%s*", "")
    if prof and name and r.spell and not soldByVendor[r.spell] then
      local key = keyByLearn[r.spell] or keyByName[PI[prof] .. ":" .. name:lower()]
      local isNew = key == nil
      -- What's Training is Forever's own recipe data: a recipe it knows only from drops, vendors
      -- or quests is no trainer's (issue #9: RecipeFinder put Troll's Blood Elixir, from a dropped
      -- recipe, on Yelmak in Orgrimmar, who doesn't teach it).
      local wt = WT.srcOf[r.spell]
      local notTrainers = wt and not wt.trainers
      if notTrainers then
        for _, src in ipairs(r.sources or {}) do if src.type == "trainer" then notTrainerRows = notTrainerRows + 1 break end end
      end
      for _, src in ipairs(not notTrainers and r.sources or {}) do
        if src.type == "trainer" and teaches[src.npc] and teaches[src.npc][r.prof] then
          -- ForeverDB's own trainers keep their lists; we only add Forever's new recipes to
          -- them. Trainers ForeverDB doesn't have get their whole list from foreverdb.net.
          if isNew or not fromForeverDB[src.npc] then
            if not trainers[src.npc] then
              local n = R.npcs and R.npcs[src.npc]
              local z = n and n.zspawns
              if n and z and z[1] and z[2] and z[3] then
                trainers[src.npc] = { n.name, n.faction or "", { { z[1], math.floor(z[2] * 100 + 0.5), math.floor(z[3] * 100 + 0.5) } }, {} }
                extraTrainers = extraTrainers + 1
              end
            end
            local t = trainers[src.npc]
            if t then
              if isNew and not spells[r.spell] then
                local c = SLA[r.spell] or { r.colors and r.colors[2] or 0, r.colors and r.colors[4] or 0 }
                spells[r.spell] = { name, PI[prof], r.skill or 0, src.cost or 0, 0, r.spell, c[1], c[2] }
              end
              local id = key or r.spell
              local dup = false
              for _, x in ipairs(t[4]) do if x == id then dup = true break end end
              if not dup then t[4][#t[4] + 1] = id; extraRows = extraRows + 1 end
              if isNew and not counted[r.spell] then counted[r.spell] = true; extraSpells = extraSpells + 1 end
            end
          end
        end
      end
    end
  end
  for _, t in pairs(trainers) do table.sort(t[4]) end

  -- Vendor recipes bought with something other than gold (Merchant's Favor and the like)
  -- or needing a reputation: appended to each vendor row as currency ID, amount,
  -- faction ID and standing (1 Hated .. 4 Neutral, 5 Friendly .. 8 Exalted).
  for npc, v in pairs(vendors) do
    for _, row in ipairs(v[4]) do
      local r = R.recipes[row[1]]
      if r then
        local cur, amount = 0, 0
        for _, src in ipairs(r.sources or {}) do
          if src.type == "vendor" and src.npc == npc and src.costs and src.costs[1] == "currency" then
            cur, amount = src.costs[2] or 0, src.costs[3] or 0
          end
        end
        local fac, rank = r.rep or 0, r.repRank or 0
        if cur ~= 0 or fac ~= 0 then
          row[10], row[11], row[12], row[13] = cur, amount, fac, rank
          extraCosts = extraCosts + 1
        end
      end
    end
  end
  print("Forever trainer recipes added", extraSpells, "trainer rows", extraRows, "new trainers", extraTrainers, "vendor rows with Favor or reputation", extraCosts)
  print("RecipeFinder: recipes What's Training says no trainer teaches, kept off trainers", notTrainerRows)
end

-- ForeverDB.net's own addon (FDBNET_DATA = its Data folder; GPL-3.0 with a credit line, see
-- LICENSE-DATA.txt). Two things it knows better than the others, measured against what players
-- saw in game (Dec 12, 2026):
--  * trainer skills: it matched more of them than ForeverDB or RecipeFinder, so its number is
--    used when it has one (not 0);
--  * recipes it marks as not in Forever (Season of Discovery, events, old or duplicate items):
--    those vendor rows are dropped, unless a player saw them for sale (data/seen wins).
-- Recipes still without a skill (Forever's new ones) get the skill where they turn yellow:
-- right for most of them, and never says "ready" too early.
local seenSold, seenEmpty = {}, {}
do
  local p = io.popen('ls "' .. (os.getenv("SEEN_DIR") or "data/seen") .. '"/*.txt 2>/dev/null')
  if p then
    for path in p:lines() do
      for line in io.lines(path) do
        local id, rest = line:match("^V (%d+) [^:]*:%s?(.*)$")
        if id then
          seenEmpty[tonumber(id)] = true
          for itemID in rest:gmatch("(%d+)@") do seenSold[tonumber(id) .. ":" .. itemID] = true end
        end
      end
    end
    p:close()
  end
end
local netDir = os.getenv("FDBNET_DATA")
if netDir then
  local net = {}
  for _, f in ipairs({ "Recipes.lua", "NPCs.lua" }) do
    local c = assert(loadfile(netDir .. "/" .. f)); setfenv(c, setmetatable({}, { __index = _G })); c("ForeverDB", net)
  end
  local netSkill = {}
  for _, list in pairs(net.recipes or {}) do
    for _, r in ipairs(list) do if (r[3] or 0) > 0 then netSkill[r[2]] = r[3] end end
  end
  local skillFromNet, skillFromYellow, dropped = 0, 0, 0
  for _, sp in pairs(spells) do
    local v = netSkill[sp[1]]
    if v and v == sp[3] then sp[10] = 1 end            -- both sources agree: confirmed
    if v and v ~= sp[3] then sp[3] = v; skillFromNet = skillFromNet + 1 end
    if (sp[3] or 0) == 0 and (sp[7] or 0) > 0 and not sp[9] and not sp[1]:match("^Apprentice ") then
      sp[3] = sp[7]; skillFromYellow = skillFromYellow + 1
    end
  end
  -- Profession trainers ForeverDB has no spot for (Cookie, Dec 13: Halassa Fernbreeze, the
  -- Herbalism trainer in Shen'dar Village on Zephras Isle). ForeverDB.net lists her as one, with
  -- her spot. She gets the Apprentice and Journeyman ranks most trainers of that profession
  -- teach, nothing higher: some trainers stop at Journeyman, and a rank she doesn't teach would
  -- send players to her for nothing.
  local addedTrainers = 0
  for profName, list in pairs(net.profTrainers or {}) do
    local pi = PI[profName]
    local count = {}
    for _, t in pairs(trainers) do
      for _, sid in ipairs(t[4]) do
        local sp = spells[sid]
        if sp and sp[2] == pi and (sp[9] == 75 or sp[9] == 150) then count[sid] = (count[sid] or 0) + 1 end
      end
    end
    local bestFor = {}
    for sid, c in pairs(count) do
      local cap = spells[sid][9]
      if not bestFor[cap] or c > count[bestFor[cap]] or (c == count[bestFor[cap]] and sid < bestFor[cap]) then bestFor[cap] = sid end
    end
    local ranks = {}
    for _, sid in pairs(bestFor) do ranks[#ranks + 1] = sid end
    table.sort(ranks)
    for _, npc in ipairs(list) do
      local n = net.npcs and net.npcs[npc]
      if pi and #ranks > 0 and not trainers[npc] and n and n[3] and n[4] and n[5] and not SKIP_MAPS[n[3]] then
        trainers[npc] = { n[1], n[6] or "", { { n[3], math.floor(n[4] * 100 + 0.5), math.floor(n[5] * 100 + 0.5) } }, ranks }
        addedTrainers = addedTrainers + 1
      end
    end
  end
  print("ForeverDB.net: profession trainers ForeverDB had no spot for, added", addedTrainers)
  for npc, v in pairs(vendors) do
    local keep = {}
    for _, row in ipairs(v[4]) do
      local info = row[7] and net.recipeInfo and net.recipeInfo[row[7]]
      if info and info.sp and not seenSold[npc .. ":" .. row[1]] then dropped = dropped + 1 else keep[#keep + 1] = row end
    end
    v[4] = keep
  end
  -- Two witnesses: a vendor recipe stays only if ForeverDB.net also lists that vendor selling it,
  -- or a player opened that vendor (then what they saw decides, below). One source alone was where
  -- nearly all the recipes players couldn't find came from (Dec 12, 2026).
  local netSells, opened, oneWitness = {}, {}, 0
  for item, list in pairs(net.sold or {}) do for i = 1, #list, 4 do netSells[list[i] .. ":" .. item] = true end end
  -- AllTheThings is a witness too
  for key in pairs(ATT) do netSells[key] = true end
  -- What's Training is a witness too: a vendor it lists for a recipe counts
  for spell, src in pairs(WT.srcOf) do
    local item = WT.teach[spell]
    for _, idx in ipairs(src.vendors or {}) do
      local v = WT.sources[idx]
      if item and v and v.id then netSells[v.id .. ":" .. item] = true end
    end
  end
  for key in pairs(seenSold) do opened[tonumber(key:match("^(%d+):"))] = true end
  for npc, v in pairs(vendors) do
    if not opened[npc] and not seenEmpty[npc] then
      local keep = {}
      for _, row in ipairs(v[4]) do
        -- ForeverDB.net keeps only a few vendors per item for widely sold ones (soldCount says how
        -- many there really are): for those, its silence isn't evidence, so the row stays
        local truncated = net.soldCount and type(net.soldCount[row[1]]) == "number"
        if netSells[npc .. ":" .. row[1]] or truncated then keep[#keep + 1] = row else oneWitness = oneWitness + 1 end
      end
      v[4] = keep
    end
  end
  print("two witnesses: vendor recipes only one source lists, dropped", oneWitness)
  -- Vendors from later game versions (Season of Discovery, The Burning Crusade: NPC numbers from
  -- 17000 up) that ForeverDB.net has never heard of aren't in Forever (Marcy Baker, Dec 12)
  local goneVendors = 0
  if net.npcs then
    for npc in pairs(vendors) do
      if npc >= 17000 and not net.npcs[npc] then
        local seenHere = false
        for key in pairs(seenSold) do if key:match("^" .. npc .. ":") then seenHere = true break end end
        if not seenHere then vendors[npc] = nil; goneVendors = goneVendors + 1 end
      end
    end
  end
  print("ForeverDB.net: vendors from later game versions, dropped", goneVendors)
  -- Holiday vendors only stand in town during their holiday (Khole Jinglepocket in Stormwind,
  -- Dec 12: Winter Veil starts Dec 15). Mark them so the card only shows them then.
  local seasonal = 0
  for npc, v in pairs(vendors) do
    local n = net.npcs and net.npcs[npc]
    if n and n[2] == "Smokywood Pastures" then v[5] = "winterveil"; seasonal = seasonal + 1 end
    -- the Darkmoon Faire's vendors stand there only while the Faire is in town (issue #2)
    if n and type(n[2]) == "string" and n[2]:find("Darkmoon") then v[5] = "darkmoon"; seasonal = seasonal + 1 end
  end
  for npc, v in pairs(vendors) do
    if not v[5] and ATT_HOLIDAY_NPC[npc] then v[5] = ATT_HOLIDAY_NPC[npc]; seasonal = seasonal + 1 end
  end
  print("ForeverDB.net and AllTheThings: holiday vendors marked", seasonal)
  print("ForeverDB.net: trainer skills taken from it", skillFromNet, "skills from where they turn yellow", skillFromYellow,
    "vendor recipes it marks as not in Forever, dropped", dropped)
end

-- What's Training's levels for profession ranks: Forever's own (ForeverDB carries Classic's).
-- Where both agree, the level is confirmed; where they differ, What's Training wins, and the
-- card says "may need level N" until a player confirms it.
do
  local changed, agreed = 0, 0
  for key, sp in pairs(spells) do
    local wl = WT.level[sp[6]] or WT.level[key]
    if wl then
      if sp[5] == wl then levelSure[key] = true; agreed = agreed + 1
      else sp[5] = wl; changed = changed + 1 end
    end
  end
  print("What's Training: rank levels changed", changed, "confirmed", agreed)
end

-- The data audit (issue #23): every recipe row checked against Forever's own client data, the
-- SkillLineAbility table for build 1.60.1 and the client's spell names. Our sources started from
-- Classic, and Forever changed a lot; players shouldn't be the ones to find where.
--  * profession: the skill line Forever files the recipe under wins over the sources;
--  * trainer: a trainer only teaches the professions its ranks are for (or, with no ranks, the
--    one most of its recipes are), so a recipe of another profession comes off that trainer;
--  * name: the client's own name for the recipe wins;
--  * skill: a recipe is learnable before it turns yellow, never after. A skill past the client's
--    yellow is wrong: the row gets the yellow and is marked unsure ("~");
--  * where the client has no answer (no skill line), the row stays but is marked unsure.
-- It runs before what players saw (data/seen), which still has the final word.
-- AUDIT holds the counts, written to data/audit.txt next to Data.lua; the harness fails when a
-- disagreement is left in the data.
local AUDIT = { checked = 0, profession = {}, offTrainer = {}, renamed = {}, skillPastYellow = {}, noAnswer = {},
  itemProfession = {}, notTaught = {}, notTaughtItem = {}, borderDropped = BORDER_DROPPED }
local LINEOF = {} for line, p in pairs(SKILLLINE) do LINEOF[p] = line end
-- AcquireMethod 3 on the recipe's own profession line: Forever's trainers of that line don't teach it
local function NotTaught(spell, prof)
  local lines = spell and SLANOTTAUGHT[spell]
  return lines and prof and LINEOF[prof] and lines[LINEOF[prof]] or false
end
local function ClientProf(spell)
  local lines = spell and SLALINE[spell]
  if not lines then return nil end
  for line in pairs(lines) do if SKILLLINE[line] then return SKILLLINE[line] end end
  return nil
end
local function Note(list, s) list[#list + 1] = s end
do
  for key, sp in pairs(spells) do
    if not sp[9] then
      AUDIT.checked = AUDIT.checked + 1
      local cp = ClientProf(sp[6]) or ClientProf(key)
      if not cp then
        Note(AUDIT.noAnswer, sp[1] .. " (" .. key .. ")")
        sp[10] = nil
      elseif PI[cp] ~= sp[2] then
        Note(AUDIT.profession, sp[1] .. " (" .. key .. "): " .. PROFS[sp[2]] .. " -> " .. cp)
        sp[2] = PI[cp]
      end
      local fs = F.spell and (F.spell[sp[6]] or F.spell[key])
      local clientName = fs and type(fs.n) == "string" and fs.n:match("^%s*(.-)%s*$") or nil
      if clientName and clientName ~= "" and clientName ~= sp[1] then
        Note(AUDIT.renamed, sp[1] .. " (" .. key .. ") -> " .. clientName)
        sp[1] = clientName
      end
      if (sp[7] or 0) > 0 and (sp[3] or 0) > sp[7] then
        Note(AUDIT.skillPastYellow, sp[1] .. " (" .. key .. "): needs " .. sp[3] .. ", yellow at " .. sp[7])
        sp[3] = sp[7]; sp[10] = nil
      end
    end
  end
  local notTaughtSpell = {}
  for npc, t in pairs(trainers) do
    local profsOf, count = {}, {}
    for _, key in ipairs(t[4]) do
      local sp = spells[key]
      if sp and sp[9] then profsOf[sp[2]] = true end
      if sp and not sp[9] then count[sp[2]] = (count[sp[2]] or 0) + 1 end
    end
    if not next(profsOf) then
      local best
      for pi, c in pairs(count) do if not best or c > count[best] or (c == count[best] and pi < best) then best = pi end end
      if best then profsOf[best] = true end
    end
    local keep = {}
    for _, key in ipairs(t[4]) do
      local sp = spells[key]
      if sp and not sp[9] and (NotTaught(sp[6], PROFS[sp[2]]) or NotTaught(key, PROFS[sp[2]])) then
        Note(AUDIT.notTaught, sp[1] .. " (" .. key .. ", " .. PROFS[sp[2]] .. ") off " .. t[1] .. " (" .. npc .. ")")
        notTaughtSpell[key] = true
      elseif sp and not profsOf[sp[2]] then
        Note(AUDIT.offTrainer, sp[1] .. " (" .. key .. ", " .. PROFS[sp[2]] .. ") off " .. t[1] .. " (" .. npc .. ")")
      else keep[#keep + 1] = key end
    end
    t[4] = keep
  end
  -- a recipe no trainer teaches any more leaves the data (no "Alchemy: Healing Potion" to look up)
  for _, t in pairs(trainers) do for _, key in ipairs(t[4]) do notTaughtSpell[key] = nil end end
  for key in pairs(notTaughtSpell) do spells[key] = nil end
  local function Item(rows, prof, learn, what)
    for _, row in ipairs(rows) do
      local cp = ClientProf(row[learn])
      AUDIT.checked = AUDIT.checked + 1
      -- Forever marks some recipe items' spells AcquireMethod 3 too (Purification Potion); what 3
      -- means for a recipe you learn from an item isn't known yet, so they stay, listed for a check
      if NotTaught(row[learn], cp or PROFS[row[prof]]) then
        Note(AUDIT.notTaughtItem, what .. " item " .. row[1] .. " (spell " .. row[learn] .. ")")
      end
      if cp and PI[cp] ~= row[prof] then
        Note(AUDIT.itemProfession, what .. " item " .. row[1] .. ": " .. tostring(PROFS[row[prof]]) .. " -> " .. cp)
        row[prof] = PI[cp]
      end
    end
  end
  for _, v in pairs(vendors) do Item(v[4], 2, 7, "vendor") end
  for _, v in pairs(drops) do Item(v[4], 2, 5, "drop") end
  print("data audit (trainers, vendors, drops): rows checked", AUDIT.checked, "profession fixed", #AUDIT.profession, "off a trainer of another profession", #AUDIT.offTrainer,
    "renamed to the client's name", #AUDIT.renamed, "skill past yellow, marked unsure", #AUDIT.skillPastYellow,
    "item recipes' profession fixed", #AUDIT.itemProfession, "no client answer, kept unsure", #AUDIT.noAnswer,
    "not taught on that line, taken off trainers", #AUDIT.notTaught, "recipe items with that mark, kept", #AUDIT.notTaughtItem)
end

-- What players really saw (data/seen/*.txt, from /omt export): the game itself is the final word.
-- Trainers: a recipe's skill is the same at every trainer, so a seen skill fixes it everywhere,
-- and a recipe seen at a trainer that the data doesn't list there is added to that trainer.
-- Vendors: the seen skill wins, and a recipe the vendor didn't sell is dropped (unless it's
-- limited stock, which can just be sold out). Recipes missing from the data can't be added
-- from an export (it has no names or icons): they're counted for the next data source.
local seenDir = os.getenv("SEEN_DIR") or "data/seen"
local seenFiles = {}
do
  local p = io.popen('ls "' .. seenDir .. '"/*.txt 2>/dev/null')
  if p then for line in p:lines() do seenFiles[#seenFiles + 1] = line end p:close() end
  table.sort(seenFiles)
end
if #seenFiles > 0 then
  local recipeReq, recipeLevel, vendorSeen, trainerSeen = {}, {}, {}, {}
  for _, path in ipairs(seenFiles) do
    for line in io.lines(path) do
      local kind, id, rest = line:match("^([VT]) (%d+) [^:]*: (.*)$")
      id = tonumber(id)
      -- A player's report of what the trainer showed: "S Journeyman Cook level 0  (who, when, where)"
      local sName, sLevel = line:match("^S (.-) level (%d+)")
      if sName then recipeLevel[sName] = tonumber(sLevel) end
      if kind == "V" and id then
        vendorSeen[id] = vendorSeen[id] or {}
        for itemID, req in rest:gmatch("(%d+)@(%d+)") do vendorSeen[id][tonumber(itemID)] = tonumber(req) end
      elseif kind == "T" and id then
        trainerSeen[id] = trainerSeen[id] or {}
        for entry in (rest .. ";"):gmatch("%s*(.-);") do
          local name, req, lvl = entry:match("^(.-)@(%d+)/L(%d+)$")   -- newer exports carry the level
          if not name then name, req = entry:match("^(.-)@(%d+)$") end
          if name and lvl then recipeLevel[name] = tonumber(lvl) end
          if name and name ~= "" then
            recipeReq[name] = tonumber(req)
            trainerSeen[id][name] = tonumber(req)
          end
        end
      end
    end
  end
  -- Profession ranks by the game's own name: Forever's trainers say "Journeyman Herbalism" where
  -- the old data says "Journeyman Herbalist" (Paula, Dec 14: a player's export already showed it,
  -- and the card listed both). When players saw a profession's ranks under another noun, every
  -- rank of that profession takes it: the game names them all the same way.
  local RANK_WORD = { Apprentice = 75, Journeyman = 150, Expert = 225, Artisan = 300 }
  local seenNoun = {}   -- [profession index] = the noun players saw
  for name in pairs(recipeReq) do
    local word, noun = name:match("^(%a+) (.+)$")
    if word and RANK_WORD[word] then
      for _, sp in pairs(spells) do
        local w, n = sp[1]:match("^(%a+) (.+)$")
        if w == word and sp[9] == RANK_WORD[word] and n ~= noun and name ~= sp[1] then
          -- the same profession? the seen noun has to name it ("Herbalism" for Herbalism)
          if PROFS[sp[2]] and (noun == PROFS[sp[2]] or PROFS[sp[2]]:find(noun, 1, true)) then seenNoun[sp[2]] = noun end
        end
      end
    end
  end
  local renamed = 0
  for _, sp in pairs(spells) do
    local w = sp[1]:match("^(%a+) ")
    local noun = seenNoun[sp[2]]
    if noun and w and RANK_WORD[w] and sp[9] == RANK_WORD[w] and sp[1] ~= w .. " " .. noun then
      sp[1] = w .. " " .. noun; renamed = renamed + 1
    end
  end
  print("seen in game: profession ranks renamed to the game's names", renamed)
  local skillFixed, added, dropped, vendorFixed, notInData, levelFixed = 0, 0, 0, 0, 0, 0
  local addedSeen = 0
  local keyByName = {}
  for key, sp in pairs(spells) do
    keyByName[sp[1]] = keyByName[sp[1]] or key
    local req = recipeReq[sp[1]]
    if req and sp[3] ~= req then sp[3] = req; skillFixed = skillFixed + 1 end
    if req then sp[10] = 1 end                           -- a player saw it: confirmed
    local lvl = recipeLevel[sp[1]]
    if lvl and sp[5] ~= lvl then sp[5] = lvl; levelFixed = levelFixed + 1 end
    if lvl then levelSure[key] = true end                -- a player saw the level
  end
  for npc, seenHere in pairs(trainerSeen) do
    local t = trainers[npc]
    if t then
      local has = {}
      for _, key in ipairs(t[4]) do has[spells[key] and spells[key][1] or ""] = true end
      for name in pairs(seenHere) do
        local key = keyByName[name]
        if key and not has[name] then t[4][#t[4] + 1] = key; has[name] = true; added = added + 1 end
      end
      table.sort(t[4])
    end
  end
  for npc, seenHere in pairs(vendorSeen) do
    local v = vendors[npc]
    if v then
      local keep, inData = {}, {}
      for _, row in ipairs(v[4]) do
        inData[row[1]] = true
        local req = seenHere[row[1]]
        if req then
          if row[3] ~= req then row[3] = req; vendorFixed = vendorFixed + 1 end
          keep[#keep + 1] = row
        elseif row[5] == 1 then
          keep[#keep + 1] = row
        else
          dropped = dropped + 1
        end
      end
      v[4] = keep
      -- A recipe players saw here that the data lacks (issue #91: Forever's new Winter Veil
      -- patterns, which our ForeverDB snapshot didn't list at the Smokywood Pastures vendors) is
      -- added when ForeverDB knows the item: its name, icon, profession and the spell it teaches.
      -- Only when it doesn't can it wait for the next data source.
      local ids = {} for itemID in pairs(seenHere) do if not inData[itemID] then ids[#ids + 1] = itemID end end
      table.sort(ids)
      for _, itemID in ipairs(ids) do
        local r = D.item[itemID]
        local learn = 0
        for _, eff in ipairs(D.ieff[itemID] or {}) do if eff[2] == 6 and eff[1] then learn = eff[1] end end
        if r and r[5] == 9 and SUBCLASS[r[6]] and learn ~= 0 then
          local seenPrice = D.vp[npc] and D.vp[npc][itemID] and D.vp[npc][itemID][1]
          local price = seenPrice or (D.iprice[itemID] and D.iprice[itemID][1])
            or (F.iprice and F.iprice[itemID] and F.iprice[itemID][1]) or 0
          local limited = (D.vlim[npc] and D.vlim[npc][itemID]) and 1 or 0
          local c = SLA[learn] or { 0, 0 }
          v[4][#v[4] + 1] = { itemID, PI[SUBCLASS[r[6]]], seenHere[itemID], price, limited, seenPrice and 1 or 0, learn, c[1], c[2] }
          items[itemID] = items[itemID] or { r[1], r[2] or 1, r[8] or 0 }
          addedSeen = addedSeen + 1
        else
          notInData = notInData + 1
        end
      end
      table.sort(v[4], function(a, b) return a[1] < b[1] end)
    end
  end
  print("seen in game (" .. #seenFiles .. " exports): trainer skills fixed", skillFixed, "levels fixed", levelFixed, "recipes added to trainers", added,
    "vendor skills fixed", vendorFixed, "vendor recipes not sold, dropped", dropped, "seen but not in the data, added", addedSeen,
    "seen but unknown to ForeverDB", notInData)
end

-- write
local out = {}
local function w(s) out[#out + 1] = s end
local function q(s) return string.format("%q", s) end
local function spots(t) local p = {} for _, s in ipairs(t) do p[#p + 1] = "{" .. s[1] .. "," .. s[2] .. "," .. s[3] .. "}" end return "{" .. table.concat(p, ",") .. "}" end
w("-- One More Thing: built-in recipe vendors and profession trainers for WoW: Forever.")
-- ForeverDB's exact version (its .toc), so a later rebuild can use the same snapshot
local fdbVersion
do
  local ft = io.open(dir("FOREVERDB", "ForeverDB") .. "ForeverDB.toc")
  if ft then for line in ft:lines() do fdbVersion = fdbVersion or line:match("^## Version:%s*(%S+)") end ft:close() end
end
w("-- Generated from ForeverDB " .. tostring(D.meta.build) .. (fdbVersion and (" (version " .. fdbVersion .. ")") or "")
  .. " (GPL-3.0; its sources and licences are in LICENSE-DATA.txt).")
if rfPath then w("-- Plus Forever's new trainer recipes: Data from ForeverDB.net (https://foreverdb.net), via RecipeFinder by quaantax (GPL-3.0).") end
w("-- Trainer skills and recipes not in Forever: Data from ForeverDB.net (https://foreverdb.net), GPL-3.0.")
w("-- Corrected by what players saw in game (data/seen, from /omt export).")
w("-- Positions are map coordinates x 10000. Do not edit by hand: rerun the generator.")
w("local _, ns = ...")
w("local S = {}")
w("ns.SEED = S")
w("S.build = " .. q(D.meta.build))
w("S.colors = " .. q("Forever 1.60.1.71346 SkillLineAbility"))
w("S.profs = {" .. (function() local p = {} for _, n in ipairs(PROFS) do p[#p+1] = q(n) end return table.concat(p, ",") end)() .. "}")
local c = {} for m in pairs(cities) do c[#c+1] = "[" .. m .. "]=true" end table.sort(c)
w("S.cities = {" .. table.concat(c, ",") .. "}")
w("-- [itemID] = { name, quality, icon }")
w("S.items = {")
local keys = {} for k in pairs(items) do keys[#keys+1] = k end table.sort(keys)
for _, k in ipairs(keys) do local r = items[k] w("[" .. k .. "]={" .. q(r[1]) .. "," .. r[2] .. "," .. r[3] .. "},") end
w("}")
w("-- [npcID] = { name, faction (A, H, AH or empty), spots { {map, x, y} }, recipes { {itemID, prof, skill, copper, limited, price seen in Forever (1) or list price (0), recipe spellID taught, yellow from, gray from} } , holiday (only there during it: winterveil) }")
w("S.vendors = {")
keys = {} for k in pairs(vendors) do keys[#keys+1] = k end table.sort(keys)
for _, k in ipairs(keys) do
  local v = vendors[k]
  local rows = {} for _, r in ipairs(v[4]) do rows[#rows+1] = "{" .. table.concat(r, ",") .. "}" end
  w("[" .. k .. "]={" .. q(v[1]) .. "," .. q(v[2]) .. "," .. spots(v[3]) .. ",{" .. table.concat(rows, ",") .. "}" .. (v[5] and ("," .. q(v[5])) or "") .. "},")
end
w("}")
w("-- [trainer spellID] = { name, prof, skill, copper, level, recipe spellID it teaches, yellow from, gray from, skill cap (profession ranks only, else 0), skill confirmed (1: two sources agree or a player saw it) }")
w("S.spells = {")
keys = {} for k in pairs(spells) do keys[#keys+1] = k end table.sort(keys)
for _, k in ipairs(keys) do local s = spells[k]
  local tail = s[10] and ("," .. (s[9] or 0) .. ",1") or (s[9] and ("," .. s[9]) or "")
  w("[" .. k .. "]={" .. q(s[1]) .. "," .. s[2] .. "," .. s[3] .. "," .. s[4] .. "," .. s[5] .. "," .. s[6] .. "," .. s[7] .. "," .. s[8] .. tail .. "},") end
w("}")
-- What each trainer recipe makes, for the card's icon and tooltip (issue #21): ForeverDB's own
-- spell table first (the item the game's spell creates, and its reagents), RecipeFinder's product
-- for Forever's new recipes. Profession ranks make nothing.
w("-- [trainer spellID] = { item it makes, reagent itemID, count, reagent itemID, count, ... }")
w("S.makes = {")
do
  local nMakes = 0
  keys = {} for k, sp in pairs(spells) do if not sp[9] then keys[#keys+1] = k end end table.sort(keys)
  for _, k in ipairs(keys) do
    local learn = spells[k][6]
    local product = (F.smake and (F.smake[learn] or F.smake[k])) or rfProduct[learn] or rfProduct[k]
    if type(product) == "number" and product > 0 then
      local parts = { product }
      local fs = F.spell and (F.spell[learn] or F.spell[k])
      local reag = {}
      for id, n in pairs(fs and fs.reag or {}) do reag[#reag + 1] = { tonumber(id), tonumber(n) or 1 } end
      table.sort(reag, function(a, b) return a[1] < b[1] end)
      for _, r in ipairs(reag) do parts[#parts + 1] = r[1]; parts[#parts + 1] = r[2] end
      w("[" .. k .. "]={" .. table.concat(parts, ",") .. "},")
      nMakes = nMakes + 1
    end
  end
  print("trainer recipes with what they make", nMakes, "of", #keys)
end
w("}")
w("-- [trainer spellID] = 1: a player saw its level requirement in game (others are the data's guess)")
w("S.levelSure = {")
keys = {} for k in pairs(levelSure) do keys[#keys+1] = k end table.sort(keys)
for _, k in ipairs(keys) do w("[" .. k .. "]=1,") end
w("}")
w("-- [trainer spellID] = \"A\" or \"H\": only that faction can learn it (Faction Banner)")
w("S.spellFaction = {")
keys = {} for k, sp in pairs(spells) do if SLAFAC[sp[6]] or SLAFAC[k] then keys[#keys+1] = k end end table.sort(keys)
for _, k in ipairs(keys) do w("[" .. k .. "]=" .. q(SLAFAC[spells[k][6]] or SLAFAC[k]) .. ",") end
w("}")
w("-- [npcID] = { name, faction, spots, spellIDs }")
w("S.trainers = {")
keys = {} for k in pairs(trainers) do keys[#keys+1] = k end table.sort(keys)
for _, k in ipairs(keys) do local t = trainers[k] w("[" .. k .. "]={" .. q(t[1]) .. "," .. q(t[2]) .. "," .. spots(t[3]) .. ",{" .. table.concat(t[4], ",") .. "}},") end
w("}")
w("-- [npcID] = { name, faction, spots, recipes that drop { {itemID, prof, skill, chance in hundredths of a percent, recipe spellID taught, yellow from, gray from} } }")
-- Quests that teach a recipe or reward one, from What's Training: shown near whoever starts them
local quests, nq = {}, 0
for spell, src in pairs(WT.srcOf) do
  local profName = WT.prof[spell]
  local item = WT.teach[spell]
  local r = item and D.item[item]
  local name = (r and r[1]) or (F.spell and F.spell[spell] and F.spell[spell].n) or (D.tspell and D.tspell[spell] and D.tspell[spell].n)
  for _, qd in ipairs(profName and name and src.quests or {}) do
    for _, alt in ipairs(qd.alternatives or {}) do
      local qid = alt.id
      local spots, giver = {}, nil
      for _, idx in ipairs(alt.starts or {}) do
        local st = WT.sources[idx]
        if st and not giver then giver = st end
        for _, place in ipairs(st and st.places or {}) do
          local p = place.pins
          if p and p[1] and p[2] and place.map then spots[#spots + 1] = { place.map, math.floor(p[1] * 100 + 0.5), math.floor(p[2] * 100 + 0.5) } end
        end
      end
      if qid and giver and #spots > 0 then
        local side = alt.sides and #alt.sides == 1 and (alt.sides[1] == "Alliance" and "A" or alt.sides[1] == "Horde" and "H") or ""
        local q = quests[qid]
        if not q then
          q = { qd.name or "?", qd.level or 0, giver.name or "?", side, spots, {} }
          quests[qid] = q
          nq = nq + 1
        end
        local c = SLA[spell] or { 0, 0 }
        -- the data audit: Forever's client files the recipe under its profession
        local cp = ClientProf(spell)
        AUDIT.checked = AUDIT.checked + 1
        if cp and cp ~= profName then Note(AUDIT.itemProfession, "quest " .. qid .. " recipe " .. spell .. ": " .. profName .. " -> " .. cp) end
        q[6][#q[6] + 1] = { item or 0, PI[cp or profName], WT.skill[spell] or 0, spell, c[1], c[2], name }
        if item and r then items[item] = items[item] or { r[1], r[2] or 1, r[8] or 0 } end
      end
    end
  end
end
print("What's Training: quests that teach recipes", nq)
local holidayQuests = 0
for qid, q in pairs(quests) do
  if ATT_HOLIDAY_QUEST[qid] then q[7] = ATT_HOLIDAY_QUEST[qid]; holidayQuests = holidayQuests + 1 end
end
print("AllTheThings: holiday quests marked", holidayQuests)

-- The data audit's report (issue #23), next to the data: what Forever's own client data corrected.
-- The weekly data refresh shows its counts in its report (tools/data_report.lua).
do
  local KINDS = {
    { "profession", "Trainer recipes filed under another profession than Forever's" },
    { "offTrainer", "Recipes on a trainer who doesn't teach that profession, taken off" },
    { "renamed", "Trainer recipes renamed to Forever's own name" },
    { "skillPastYellow", "Skills past where Forever turns the recipe yellow, now the yellow and marked unsure" },
    { "itemProfession", "Vendor, drop and quest recipes filed under another profession than Forever's" },
    { "noAnswer", "Trainer recipes Forever's client data has no profession for, kept and marked unsure" },
    { "notTaught", "Trainer recipes Forever marks not taught on that profession (AcquireMethod 3), taken off" },
    { "notTaughtItem", "Recipe items whose spell Forever marks AcquireMethod 3, kept (what 3 means for items is unconfirmed)" },
    { "borderDropped", "NPCs and mobs taken off a map whose rectangle holds them but whose zone border doesn't (issue #78)" },
    { "noSource", "Recipes our sources know, with a recipe item, that no vendor, trainer, drop or quest here gives (issue #91)" },
    { "noLevel", "Mobs that drop a recipe with no level in ForeverDB: they get no danger skulls (#236)" },
  }
  AUDIT.noLevel = noLevel
  -- Recipes with nowhere to get them (issue #91: the Winter Veil patterns were in our sources, with
  -- nothing to say where they're sold, so the card never showed them). Every recipe What's Training
  -- (Forever's own recipe data) knows with a recipe item, that no row here teaches. What's Training's
  -- own word for where it comes from is on each line: world drops are left off the card on purpose,
  -- a vendor or quest is a gap to fill when a Forever source confirms it.
  do
    local has = {}
    for _, v in pairs(vendors) do for _, r in ipairs(v[4]) do has[r[1]] = true; if r[7] ~= 0 then has["s" .. r[7]] = true end end end
    for _, v in pairs(drops) do for _, r in ipairs(v[4]) do has[r[1]] = true; has["s" .. (r[5] or 0)] = true end end
    for _, v in pairs(quests) do for _, r in ipairs(v[6]) do if r[1] ~= 0 then has[r[1]] = true end has["s" .. (r[4] or 0)] = true end end
    for key, sp in pairs(spells) do has["s" .. key] = true; has["s" .. (sp[6] or 0)] = true end
    AUDIT.noSource = {}
    for spell, item in pairs(WT.teach) do
      if not has[item] and not has["s" .. spell] then
        local r = D.item[item]
        AUDIT.noSource[#AUDIT.noSource + 1] = string.format("%s (%d), %s %d: What's Training says %s",
          (r and r[1]) or ("item " .. item), item, WT.prof[spell] or "?", WT.skill[spell] or 0, WT.how[spell] or "nothing")
      end
    end
  end
  for _, k in ipairs(KINDS) do table.sort(AUDIT[k[1]]) end
  local r = {
    "# Data audit: every recipe row checked against Forever's own client data",
    "# (SkillLineAbility and spell names for client 1.60.1). Written by tools/make_data.lua; do not edit.",
    "# Forever's client wins where a source disagrees; what players saw (data/seen) wins over both.",
    "checked " .. AUDIT.checked,
  }
  for _, k in ipairs(KINDS) do r[#r + 1] = k[1] .. " " .. #AUDIT[k[1]] .. "  # " .. k[2] end
  for _, k in ipairs(KINDS) do
    if #AUDIT[k[1]] > 0 then
      r[#r + 1] = ""
      r[#r + 1] = "## " .. k[2]
      for _, line in ipairs(AUDIT[k[1]]) do r[#r + 1] = "- " .. line end
    end
  end
  local fa = assert(io.open(os.getenv("AUDIT_OUT") or "data/audit.txt", "w")) fa:write(table.concat(r, "\n"), "\n") fa:close()
end
w("-- [questID] = { quest name, quest level, who starts it, faction, spots, recipes { {itemID (0: taught directly), prof, skill, recipe spellID, yellow, gray, name} }, holiday (only during it: lunar, winterveil, ...) }")
w("S.quests = {")
keys = {} for k in pairs(quests) do keys[#keys+1] = k end table.sort(keys)
for _, k in ipairs(keys) do
  local v = quests[k]
  local rows = {}
  for _, r in ipairs(v[6]) do rows[#rows+1] = "{" .. r[1] .. "," .. r[2] .. "," .. r[3] .. "," .. r[4] .. "," .. r[5] .. "," .. r[6] .. "," .. q(r[7]) .. "}" end
  w("[" .. k .. "]={" .. q(v[1]) .. "," .. v[2] .. "," .. q(v[3]) .. "," .. q(v[4]) .. "," .. spots(v[5]) .. ",{" .. table.concat(rows, ",") .. "}" .. (v[7] and ("," .. q(v[7])) or "") .. "},")
end
w("}")
w("-- [npcID] = { name, faction, spots, recipes { {itemID, prof, skill, chance in hundredths of a percent (0: not recorded), recipe spellID, yellow, gray} }, dungeon (its spots are the entrance) }")
w("S.drops = {")
keys = {} for k in pairs(drops) do keys[#keys+1] = k end table.sort(keys)
for _, k in ipairs(keys) do
  local v = drops[k]
  local rows = {} for _, r in ipairs(v[4]) do rows[#rows+1] = "{" .. table.concat(r, ",") .. "}" end
  w("[" .. k .. "]={" .. q(v[1]) .. "," .. q(v[2]) .. "," .. spots(v[3]) .. ",{" .. table.concat(rows, ",") .. "}" .. (v[5] and ("," .. q(v[5])) or "") .. "},")
end
w("}")
w("-- [npcID] = lowest level * 1000 + highest level: ForeverDB's levels for the mobs in S.drops (#236: danger")
w("-- skulls; one number, not a table, to keep memory down, read with ns.MobLevel). No known level, no entry.")
w("S.mobLevels = {")
keys = {} for k in pairs(mobLevels) do keys[#keys+1] = k end table.sort(keys)
for _, k in ipairs(keys) do w("[" .. k .. "]=" .. (mobLevels[k][1] * 1000 + mobLevels[k][2]) .. ",") end
w("}")
print("mobs with recipe drops", nd, "drop rows", ndi, "of them in dungeons (at the entrance)", ndungeon)
print("mob levels (danger skulls)", #keys, "of", nd, "mobs; no level known", #noLevel)
-- What each recipe item makes (issue #123: the card's "new look" note), by the recipe spell it
-- teaches: ForeverDB's own spell table, then RecipeFinder's product. Trainer recipes are in S.makes.
do
  local learnSpells = {}
  for _, v in pairs(vendors) do for _, r in ipairs(v[4]) do if r[7] and r[7] ~= 0 then learnSpells[r[7]] = true end end end
  for _, v in pairs(drops) do for _, r in ipairs(v[4]) do if r[5] and r[5] ~= 0 then learnSpells[r[5]] = true end end end
  for _, v in pairs(quests) do for _, r in ipairs(v[6]) do if r[4] and r[4] ~= 0 then learnSpells[r[4]] = true end end end
  local trainerLearn = {}
  for k, sp in pairs(spells) do trainerLearn[k] = true; trainerLearn[sp[6]] = true end
  w("-- [recipe spellID a recipe item or quest teaches] = item it makes")
  w("S.crafts = {")
  keys = {} for k in pairs(learnSpells) do if not trainerLearn[k] then keys[#keys+1] = k end end table.sort(keys)
  local n = 0
  for _, k in ipairs(keys) do
    local product = (F.smake and F.smake[k]) or (D.smake and D.smake[k]) or rfProduct[k]
    if type(product) == "number" and product > 0 then w("[" .. k .. "]=" .. product .. ","); n = n + 1 end
  end
  w("}")
  print("recipe items with what they make", n, "of", #keys)
end
-- Vendor gear (issue #125: vendor looks in town; shared with vendor treasures, #90): weapons and
-- armor in a slot whose look the game collects, only where players saw them for sale in Forever
-- (ForeverDB's vendor recordings, with the price they saw). Nothing from older games' lists
-- alone: a gap means a vendor shows less, never a guess. Holiday vendors are left out.
do
  local LOOK_SLOT = { [1] = true, [3] = true, [4] = true, [5] = true, [6] = true, [7] = true, [8] = true, [9] = true,
    [10] = true, [13] = true, [14] = true, [15] = true, [16] = true, [17] = true, [19] = true, [20] = true,
    [21] = true, [22] = true, [23] = true, [26] = true }
  local stock, gear, nRows, nNpc, skipped = {}, {}, 0, 0, 0
  for npc, rows in pairs(D.vp or {}) do
    local n = D.npc[npc]
    local holiday = (D.nevent and D.nevent[npc]) or ATT_HOLIDAY_NPC[npc]
    local list = {}
    for it, seen in pairs(rows) do
      local r = D.item[it]
      if r and (r[5] == 2 or r[5] == 4) and LOOK_SLOT[r[7]] and (r[2] or 0) >= 1 then
        local price = type(seen) == "table" and tonumber(seen[1]) or nil
        if price and price > 0 then
          list[#list + 1] = { it, price, (D.vlim[npc] and D.vlim[npc][it]) and 1 or 0 }
          gear[it] = { r[1], r[2] or 1, r[8] or 0 }
        end
      end
    end
    if #list > 0 then
      local sp = n and Spots(npc) or {}
      if n and #sp > 0 and not holiday then
        table.sort(list, function(a, b) return a[1] < b[1] end)
        stock[npc] = { n[1], D.nfac[npc] or "", sp, list }
        nRows, nNpc = nRows + #list, nNpc + 1
      else skipped = skipped + 1 end
    end
  end
  w("-- [itemID] = { name, quality, icon }: gear vendors sell")
  w("S.gear = {")
  keys = {} for k in pairs(gear) do keys[#keys+1] = k end table.sort(keys)
  for _, k in ipairs(keys) do local g = gear[k] w("[" .. k .. "]={" .. q(g[1]) .. "," .. g[2] .. "," .. g[3] .. "},") end
  w("}")
  w("-- [npcID] = { name, faction, spots, gear { {itemID, copper seen in Forever, limited} } }")
  w("S.stock = {")
  keys = {} for k in pairs(stock) do keys[#keys+1] = k end table.sort(keys)
  for _, k in ipairs(keys) do
    local v = stock[k]
    local rows = {} for _, r in ipairs(v[4]) do rows[#rows+1] = "{" .. table.concat(r, ",") .. "}" end
    w("[" .. k .. "]={" .. q(v[1]) .. "," .. q(v[2]) .. "," .. spots(v[3]) .. ",{" .. table.concat(rows, ",") .. "}},")
  end
  w("}")
  print("vendor gear seen in Forever", nRows, "at", nNpc, "vendors; left out (holiday or no spot)", skipped)
end
local f = assert(io.open((arg and arg[1]) or "Data.lua", "w")) f:write(table.concat(out, "\n"), "\n") f:close()
print("vendors", nv, "recipes sold", nvi, "skipped (no spot)", nospot, "trainers", nt + extraTrainers, "trainer rows", nts + extraRows, "spells", (function() local c=0 for _ in pairs(spells) do c=c+1 end return c end)())
