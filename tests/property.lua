-- Property tests for the card's rules (issue #144, Paula, Dec 30): thousands of made-up
-- characters, each one built from a seeded random generator, and for each the card is built and
-- checked against rules that must always hold, whatever the character:
--   1. a rank row never says "learn now" (ready, under "Available now") when your level or skill
--      is too low, and when it's held back it names the level or skill needed;
--   2. a recipe the character already knows never shows for them;
--   3. one row per recipe on the card;
--   4. no row promises what the data marks unsure (it says "may need" or "~" instead);
--   5. every row fits (the font-measured check, FontMeasure.CardProblems);
--   6. holiday rows only while the calendar has the holiday;
--   7. a recipe sold here that an alt can learn within 100 skill points (mailable, not limited stock)
--      is on the alt's tab with "learn at N", never only under Later (issue #154).
-- The truth each rule checks against comes from the data and the fake game here, never from the
-- addon's own answer (Forever's rank levels are written out below, as the game asks them).
--
-- Loaded by tests/harness.lua after the every-row sweep. The seed is fixed, so a failure
-- reproduces; OMT_PROP_SEED=<n> tries another seed, OMT_PROP_COUNT=<n> more or fewer characters,
-- and OMT_PROP_ONLY=<i> just character i (with the seed it failed on). A failure prints the seed,
-- the character's number and the whole character.
local ns = ...
local S = ns.SEED
local db, me = ns.db, ns.me

local SEED = tonumber(os.getenv("OMT_PROP_SEED") or "") or 144
local COUNT = tonumber(os.getenv("OMT_PROP_COUNT") or "") or 2000
local ONLY = tonumber(os.getenv("OMT_PROP_ONLY") or "")

-- A tiny random generator in plain Lua 5.1 numbers (Park and Miller's: every step stays an exact
-- integer below 2^53, so it gives the same numbers on every machine)
local function Random(seed)
  local state = (math.floor(seed) % 2147483646) + 1
  local R = {}
  function R.next() state = (state * 16807) % 2147483647; return state end
  function R.int(a, b) return a + (R.next() % (b - a + 1)) end      -- a..b
  function R.chance(p) return (R.next() % 1000000) < p * 1000000 end
  function R.pick(t) return t[R.int(1, #t)] end
  return R
end

-- What the game asks, written out here (not read from the addon): the level each rank asks in
-- Forever, by the cap it gives (Paula, Dec 23, issue #113: Artisan asks level 35, gathering too)
local FOREVER_RANK_LEVEL = { [75] = 0, [150] = 10, [225] = 20, [300] = 35 }
-- the fake game's level for the books that raise a cap (issue #86; Expert Fishing asks 20)
local BOOK_LEVEL = { [150] = 10, [225] = 20, [300] = 35 }
-- the game's calendar titles for the holidays the data marks (Winter Veil goes by its dates)
local CALENDAR = { darkmoon = "Darkmoon Faire", lunar = "Lunar Festival", hallowsend = "Hallow's End",
  loveintheair = "Love is in the Air", childrensweek = "Children's Week", harvest = "Harvest Festival" }
local CLASSES = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID" }
local PRIMARY = { "Alchemy", "Blacksmithing", "Enchanting", "Engineering", "Herbalism", "Leatherworking", "Mining",
  "Skinning", "Tailoring" }
local SECONDARY = { "Cooking", "First Aid", "Fishing" }
local TIERS = { 75, 150, 225, 300 }

local function WinterVeil(d)   -- Dec 15 6:00 to Jan 2 6:00
  local at = d.month * 10000 + d.day * 100 + d.hour
  return at >= 121506 or at < 10206
end
local function HolidayHere(h, d)
  if h == "winterveil" then return WinterVeil(d) end
  return d.events[CALENDAR[h] or "?"] == true
end

-- Every place a character can stand: each NPC's spots in the data, and the holiday ones apart
local places, holidayPlaces = {}, {}
do
  local function Sorted(t) local k = {} for id in pairs(t or {}) do k[#k + 1] = id end table.sort(k) return k end
  local function Add(kind, id, spots, holiday)
    for _, s in ipairs(spots or {}) do
      local p = { kind = kind, id = id, mapID = s[1], x = s[2] / 10000, y = s[3] / 10000 }
      places[#places + 1] = p
      if holiday then holidayPlaces[#holidayPlaces + 1] = p end
    end
  end
  for _, id in ipairs(Sorted(S.vendors)) do Add("vendor", id, S.vendors[id][3], S.vendors[id][5]) end
  for _, id in ipairs(Sorted(S.trainers)) do Add("trainer", id, S.trainers[id][3]) end
  for _, id in ipairs(Sorted(S.drops)) do Add("drop", id, S.drops[id][3]) end
  for _, id in ipairs(Sorted(S.quests)) do Add("quest", id, S.quests[id][5], S.quests[id][7]) end
  assert(#places > 1000 and #holidayPlaces > 0, "places to stand: " .. #places .. ", holiday ones: " .. #holidayPlaces)
end

-- The recipes taught or sold at a place, for a character's professions (some become known)
local function RecipesAt(p, profs)
  local out = {}
  local function Add(prof, recipe, learnID) if prof and profs[prof] and recipe then out[#out + 1] = { prof = prof, recipe = recipe, learnID = learnID } end end
  if p.kind == "vendor" then
    for _, r in ipairs(S.vendors[p.id][4]) do
      local it = S.items[r[1]]
      if it and not ns.BookRank(r[1]) then Add(S.profs[r[2]], ns.RecipeFromItemName(it[1]), (r[7] or 0) ~= 0 and r[7] or nil) end
    end
  elseif p.kind == "trainer" then
    for _, sid in ipairs(S.trainers[p.id][4]) do
      local sp = S.spells[sid]
      if sp and (sp[9] or 0) == 0 then Add(S.profs[sp[2]], sp[1], sp[6]) end
    end
  elseif p.kind == "drop" then
    for _, r in ipairs(S.drops[p.id][4]) do
      local it = S.items[r[1]]
      if it then Add(S.profs[r[2]], ns.RecipeFromItemName(it[1]), (r[5] or 0) ~= 0 and r[5] or nil) end
    end
  else
    for _, r in ipairs(S.quests[p.id][6]) do
      local it = r[1] ~= 0 and S.items[r[1]] or nil
      Add(S.profs[r[2]], it and ns.RecipeFromItemName(it[1]) or r[7], r[4])
    end
  end
  return out
end

local function MakeCharacter(i)
  local R = Random(SEED * 100003 + i)
  local c = { n = i, class = R.pick(CLASSES), level = R.int(1, 60), faction = R.chance(0.5) and "Horde" or "Alliance", profs = {} }
  -- up to two professions, and each secondary one by chance; skill 1 to 300, often near a cap
  local picked = {}
  for _ = 1, R.int(0, 2) do picked[R.pick(PRIMARY)] = true end
  for _, p in ipairs(SECONDARY) do if R.chance(0.5) then picked[p] = true end end
  local names = {} for p in pairs(picked) do names[#names + 1] = p end
  table.sort(names)
  for _, p in ipairs(names) do
    local max = R.pick(TIERS)
    local rank = R.chance(0.4) and math.max(1, max - R.int(0, 6)) or R.int(1, max)
    c.profs[p] = { rank = rank, max = max, icon = 900000 + #p }
  end
  -- where: by an NPC (a holiday one now and then), or a little way off
  local p = R.chance(0.15) and R.pick(holidayPlaces) or R.pick(places)
  c.place = p
  -- most stand where something is for them: one of this place's professions too
  if R.chance(0.7) then
    local here = RecipesAt(p, setmetatable({}, { __index = function() return true end }))
    local r = #here > 0 and R.pick(here)
    if r and not c.profs[r.prof] then
      local max = R.pick(TIERS)
      c.profs[r.prof] = { rank = R.chance(0.4) and math.max(1, max - R.int(0, 6)) or R.int(1, max), max = max, icon = 900000 + #r.prof }
    end
  end
  c.mapID = p.mapID
  c.x = math.max(0, math.min(1, p.x + (R.int(0, 600) - 300) / 10000))
  c.y = math.max(0, math.min(1, p.y + (R.int(0, 600) - 300) / 10000))
  -- when: any day, Winter Veil's edges often; the calendar has each other holiday by chance
  if R.chance(0.4) then
    local days = { { 12, 14 }, { 12, 15 }, { 12, 16 }, { 12, 31 }, { 1, 1 }, { 1, 2 }, { 1, 3 } }
    local d = R.pick(days)
    c.date = { month = d[1], day = d[2], hour = R.int(0, 23) }
  else
    c.date = { month = R.int(1, 12), day = R.int(1, 28), hour = R.int(0, 23) }
  end
  c.date.events = {}
  for _, title in pairs(CALENDAR) do if R.chance(0.3) then c.date.events[title] = true end end
  -- what they know: some of the recipes right here, by name, or by spell when it has one
  c.known, c.knownIDs, c.knownList = {}, {}, {}
  for _, r in ipairs(RecipesAt(p, c.profs)) do
    if R.chance(0.35) then
      if r.learnID and R.chance(0.3) then c.knownIDs[r.learnID] = true else c.known[r.recipe:lower()] = true end
      c.knownList[#c.knownList + 1] = r
    end
  end
  return c
end

local function Describe(c)
  local profs = {}
  for p, v in pairs(c.profs) do profs[#profs + 1] = string.format("%s %d/%d", p, v.rank, v.max) end
  table.sort(profs)
  local events = {} for t in pairs(c.date.events) do events[#events + 1] = t end
  table.sort(events)
  local known = {} for _, r in ipairs(c.knownList) do known[#known + 1] = r.prof .. ": " .. r.recipe end
  return string.format("character %d: %s level %d %s, %s; at map %d (%.4f, %.4f) by %s %s; %d/%d %d:00, calendar: %s; knows: %s",
    c.n, c.class, c.level, c.faction, #profs > 0 and table.concat(profs, ", ") or "no professions",
    c.mapID, c.x, c.y, c.place.kind, tostring(c.place.id), c.date.month, c.date.day, c.date.hour,
    #events > 0 and table.concat(events, ", ") or "nothing", #known > 0 and table.concat(known, "; ") or "nothing")
end

-- The data's own answers, found from the row (never from what the addon decided)
local function SeedID(key, prefix) return key and tonumber(key:match("^" .. prefix .. "(%d+)$")) end
local function TrainerSpell(e)
  local npc = SeedID(e.npcKey, "npc")
  local t = npc and S.trainers[npc]
  if not t then return nil end
  for _, sid in ipairs(t[4]) do
    local sp = S.spells[sid]
    if sp and S.profs[sp[2]] == e.prof and ((e.rankUp and sp[9] == e.rankUp) or (not e.rankUp and sp[1] == e.recipe)) then return sp, sid end
  end
end
-- the rank spells for a profession and cap, anywhere (a capped row names the nearest trainer)
local rankSpells = {}
for sid, sp in pairs(S.spells) do
  if (sp[9] or 0) > 0 then
    local k = S.profs[sp[2]] .. ":" .. sp[9]
    rankSpells[k] = rankSpells[k] or {}
    rankSpells[k][#rankSpells[k] + 1] = sp
  end
end

local function Plain(s) return (s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end

-- What a rank row asks, by the game: { level, skill }, or nil when the row isn't a rank
local function RankAsks(e, c)
  if not e.rankUp or e.forAlt then return nil end
  if e.untrained then return { level = 0, skill = 0 } end
  if e.kind == "vendor" then   -- a book (issue #86)
    local npc = SeedID(e.npcKey, "npc")
    local skill = 0
    for _, v in pairs(npc and { S.vendors[npc] } or S.vendors) do
      for _, r in ipairs(v[4]) do if r[1] == e.itemID then skill = r[3] or 0 end end
    end
    return { level = BOOK_LEVEL[e.rankUp] or 0, skill = skill }
  end
  local sp = not e.capped and TrainerSpell(e)
  local list = sp and { sp } or rankSpells[(e.prof or "?") .. ":" .. e.rankUp] or {}
  -- (several trainers' copies: the easiest one's)
  local level, skill
  for _, s in ipairs(list) do
    if not e.capped or s[1] == e.recipe then
      local l = math.max(s[5] or 0, FOREVER_RANK_LEVEL[e.rankUp] or 0)
      level = level and math.min(level, l) or l
      skill = skill and math.min(skill, s[3] or 0) or (s[3] or 0)
    end
  end
  if not level then return { unknown = true } end
  if e.learnProf then skill = 0 end
  return { level = level, skill = skill }
end

-- The fake game for one character
local function Enter(c)
  ns.Professions = function() return c.profs end
  UnitLevel = function() return c.level end
  UnitFactionGroup = function() return c.faction end
  UnitClass = function() return c.class:sub(1, 1) .. c.class:sub(2):lower(), c.class, 1 end
  MAPID, ZONE, PX, PY = c.mapID, "Prop " .. c.mapID, c.x, c.y
  local known = {} for p in pairs(c.profs) do known[p] = true end
  me.knownProf = known
  me.known, me.knownIDs = {}, {}
  for k in pairs(c.known) do me.known[k] = true end
  for k in pairs(c.knownIDs) do me.knownIDs[k] = true end
  C_DateAndTime = { GetCurrentCalendarTime = function() return { month = c.date.month, monthDay = c.date.day, hour = c.date.hour, minute = 0 } end }
  local titles = {} for t in pairs(c.date.events) do titles[#titles + 1] = t end
  table.sort(titles)
  C_Calendar = { GetNumDayEvents = function() return #titles end, GetDayEvent = function(_, _, i) return { title = titles[i] } end }
end

-- The rules, for one character's list and card; returns the broken ones
local function Check(c, list, fit, stats)
  local out = {}
  local function Broke(rule, e, what)
    out[#out + 1] = string.format("rule %d (%s): %s", rule, e and tostring(e.prof) .. " " .. tostring(e.recipe) or "card", what)
  end
  local seen = {}
  for _, e in ipairs(list) do
    local sub = Plain(ns._SubLine(e))
    -- 1. a rank: "learn now" only when level and skill allow it; held back, it says what for
    local asks = RankAsks(e, c)
    if asks and asks.unknown then
      Broke(1, e, "a rank row the data has no trainer or book for (cap " .. tostring(e.rankUp) .. ")")
    elseif asks then
      local p = c.profs[e.prof]
      local skill = p and p.rank or 0
      local lowLevel, lowSkill = c.level < asks.level, skill < asks.skill
      if e.ready and (lowLevel or lowSkill) then
        Broke(1, e, string.format("says learn now at level %d, skill %d; it asks level %d, skill %d", c.level, skill, asks.level, asks.skill))
      end
      if not e.ready then
        local saysLevel = sub:find("level " .. asks.level, 1, true)
        local saysSkill = sub:find("needs ~?" .. asks.skill .. "%f[%D]") or sub:find("needs " .. tostring(e.prof) .. " " .. asks.skill, 1, true)
        if (lowLevel and not saysLevel and not (lowSkill and saysSkill)) or (not lowLevel and lowSkill and not saysSkill) then
          Broke(1, e, string.format("held back at level %d, skill %d (asks level %d, skill %d) without saying why: %s", c.level, skill, asks.level, asks.skill, sub))
        end
      end
      for n in sub:gmatch("needs level (%d+)") do
        if tonumber(n) ~= asks.level then Broke(1, e, "says needs level " .. n .. ", the game asks " .. asks.level) end
      end
      for n in sub:gmatch("at level (%d+)") do
        if tonumber(n) ~= asks.level then Broke(1, e, "says at level " .. n .. ", the game asks " .. asks.level) end
      end
    end
    -- 2. known: never shown for them (a cap book is known by the cap, not the name)
    if not e.forAlt and not e.rankUp and e.recipe and (c.known[e.recipe:lower()] or (e.learnID and c.knownIDs[e.learnID])) then
      Broke(2, e, "the character already knows it")
    end
    -- 3. one row per recipe (one per rank)
    local key = (e.forAlt and "alt:" or "") .. (e.look and ("look:" .. tostring(e.itemID)) or (e.rankUp and not e.forAlt)
      and ("rank:" .. tostring(e.prof) .. ":" .. e.rankUp) or (tostring(e.prof) .. ":" .. tostring(e.recipe)))
    if seen[key] then Broke(3, e, "two rows (" .. tostring(seen[key].who) .. ", " .. tostring(e.who) .. ")") end
    seen[key] = e
    -- 4. nothing the data isn't sure of, said as sure
    if e.builtIn and not e.forAlt then
      if e.kind == "trainer" and not e.rankUp then
        local sp, sid = TrainerSpell(e)
        if sp then
          local lvl = sp[5] or 0
          local sure = S.levelSure and S.levelSure[sid] == 1
          if lvl > c.level and not sure then stats.unsure = stats.unsure + 1 end
          if not e.ready and sp[10] ~= 1 then stats.unsure = stats.unsure + 1 end
          if lvl > c.level and not sure and not sub:find("may need level " .. lvl, 1, true) then
            Broke(4, e, "the data isn't sure it needs level " .. lvl .. ", and the row doesn't say may: " .. sub)
          end
          if not sure and (sub:find("at level " .. lvl, 1, true) or sub:find("needs level " .. lvl, 1, true)) then
            Broke(4, e, "says level " .. lvl .. " as sure: " .. sub)
          end
          if sp[10] ~= 1 and sub:find("%(needs %d") then Broke(4, e, "the data isn't sure of the skill, and the row says it exactly: " .. sub) end
        end
      elseif e.kind == "vendor" and e.cost and not e.currencyID then
        local npc = SeedID(e.npcKey, "npc")
        local v = npc and S.vendors[npc]
        for _, r in ipairs(v and v[4] or {}) do
          if r[1] == e.itemID and r[6] ~= 1 and (r[10] or 0) == 0 then stats.unsure = stats.unsure + 1 end
          if r[1] == e.itemID and r[6] ~= 1 and (r[10] or 0) == 0 and not sub:find("~" .. e.cost, 1, true) then
            Broke(4, e, "the data isn't sure of the price, and the row says it exactly: " .. sub)
          end
        end
      end
    end
    -- 6. a holiday's NPC or quest: only while the calendar has it
    local npc, quest = SeedID(e.npcKey, "npc"), SeedID(e.npcKey, "quest")
    local holiday = (npc and e.kind == "vendor" and S.vendors[npc] and S.vendors[npc][5]) or (quest and S.quests[quest] and S.quests[quest][7])
    if holiday and not HolidayHere(holiday, c.date) then
      Broke(6, e, holiday .. " isn't on the calendar on " .. c.date.month .. "/" .. c.date.day .. " " .. c.date.hour .. ":00")
    end
  end
  -- on the card: every row once, under one heading, and (on the fit subset) every line fits
  if #list > 0 then
    ns.ShowCard(list, "Prop")
    ns._ShowAll(true)
    local count = {}
    for _, it in ipairs(ns._CardItems()) do
      if it.kind == "group" then for _, m in ipairs(it.members or {}) do count[m] = (count[m] or 0) + 1 end end
    end
    for _, e in ipairs(list) do
      if (count[e] or 0) ~= 1 then Broke(3, e, "on the card " .. (count[e] or 0) .. " times") end
    end
    if fit then
      for _, p in ipairs(FontMeasure.CardProblems(ns._CardFrame())) do Broke(5, nil, p) end
    end
    ns._ShowAll(false)
  end
  return out
end

-- Run them all
local saved = { ns.Professions, UnitLevel, UnitFactionGroup, UnitClass, MAPID, ZONE, PX, PY, me.knownProf, me.known, me.knownIDs,
  C_DateAndTime, C_Calendar, C_Item, C_TooltipInfo, db.trainers, db.vendors, db.ignored, db.pins, db.profOff, db.lowWindow,
  db.forNew, db.forSale, db.altRecipes, db.lookVendor }
db.trainers, db.vendors, db.ignored, db.pins, db.profOff, db.lowWindow = {}, {}, {}, {}, {}, -1
db.forNew, db.forSale, db.altRecipes, db.lookVendor = false, false, false, false
-- the game knows every item: a book asks its level, nothing binds; tooltips aren't read here
local bookLevel = {}
for _, v in pairs(S.vendors) do
  for _, r in ipairs(v[4]) do local cap = ns.BookRank(r[1]) if cap then bookLevel[r[1]] = BOOK_LEVEL[cap] end end
end
C_Item = {
  GetItemIconByID = function(id) return 500000 + id end, GetItemNameByID = function(id) return "Item " .. id end,
  RequestLoadItemDataByID = function() end,
  GetItemInfo = function(id) return "Item " .. id, nil, 2, 1, bookLevel[id] or 0 end,
}
C_TooltipInfo = { GetItemByID = function() return nil end }
local failures, fitted, stats = {}, 0, { rows = 0, ranks = 0, heldRanks = 0, knownTried = 0, holidayRows = 0, unsure = 0 }
local started = os.clock()
for i = (ONLY or 1), (ONLY or COUNT) do
  local c = MakeCharacter(i)
  Enter(c)
  local list = ns.Errands(c.mapID, ZONE, c.x, c.y)
  local broke = Check(c, list, true, stats)
  fitted = fitted + 1
  stats.rows = stats.rows + #list
  stats.knownTried = stats.knownTried + #c.knownList
  for _, e in ipairs(list) do
    if e.rankUp then stats.ranks = stats.ranks + 1; if not e.ready then stats.heldRanks = stats.heldRanks + 1 end end
    local npc, quest = SeedID(e.npcKey, "npc"), SeedID(e.npcKey, "quest")
    if (npc and e.kind == "vendor" and S.vendors[npc] and S.vendors[npc][5]) or (quest and S.quests[quest] and S.quests[quest][7]) then
      stats.holidayRows = stats.holidayRows + 1
    end
  end
  if #broke > 0 and #failures < 5 then
    failures[#failures + 1] = Describe(c) .. "\n    " .. table.concat(broke, "\n    ", 1, math.min(#broke, 6))
  end
end
-- 7. (issue #154) a recipe sold here that an alt can learn within 100 skill points, mailable and not
-- limited stock, is on that alt's tab with "learn at N", never only under Later; and nothing farther
-- off, or limited, says "learn at". A second pass: each character gets one alt, by its own seed.
local altStats = { checked = 0, buyAhead = 0, later = 0 }
do
  local savedAlt = { db.chars, db.altRecipes, db.buyAhead, db.laterAhead, ns.BindType, me.faction }
  db.altRecipes, db.buyAhead, db.laterAhead = true, true, ns.LATER_ALL
  ns.BindType = function() return "equip" end   -- the game knows every item, and each can be mailed
  local vendorPlaces = {}
  for _, p in ipairs(places) do if p.kind == "vendor" then vendorPlaces[#vendorPlaces + 1] = p end end
  local ALT_COUNT = ONLY and 1 or math.max(1, math.floor(COUNT / 4))
  for i = (ONLY or 1), (ONLY or ALT_COUNT) do
    local c = MakeCharacter(i)
    local R = Random(SEED * 7919 + i)
    local p = R.pick(vendorPlaces)
    c.place, c.mapID, c.x, c.y = p, p.mapID, p.x, p.y
    local here = RecipesAt(p, setmetatable({}, { __index = function() return true end }))
    local prof = #here > 0 and R.pick(here).prof or "Cooking"
    local alt = { name = "Propalt", class = R.pick(CLASSES), profs = { [prof] = { rank = R.int(1, 300), max = 300 } },
      knownProf = { [prof] = true }, known = {}, knownIDs = {} }
    Enter(c)
    me.faction = nil
    db.chars = { [ns.charKey] = me, ["Propalt-Prop"] = alt }
    local broke = {}
    for _, e in ipairs(ns.Errands(c.mapID, ZONE, c.x, c.y)) do
      local npc = SeedID(e.npcKey, "npc")
      if e.forAlt == "Propalt" and e.kind == "vendor" and npc and S.vendors[npc] and not e.blockedBy then
        for _, r in ipairs(S.vendors[npc][4]) do
          if r[1] == e.itemID then
            local gap, limited = (r[3] or 0) - alt.profs[prof].rank, r[5] == 1
            local should = gap > 0 and gap <= 100 and not limited
            local sub = Plain(ns._SubLine(e))
            altStats.checked = altStats.checked + 1
            if e.learnAt then altStats.buyAhead = altStats.buyAhead + 1 elseif e.later then altStats.later = altStats.later + 1 end
            if should and (e.later or e.learnAt ~= r[3] or not sub:find("learn at " .. r[3], 1, true)) then
              broke[#broke + 1] = string.format("rule 7 (%s %s): %d points off, sold here, not limited, but %s: %s", prof, tostring(e.recipe), gap,
                e.later and "only under Later" or "no learn at", sub)
            elseif e.learnAt and not should then
              broke[#broke + 1] = string.format("rule 7 (%s %s): says learn at %s, %d points off%s", prof, tostring(e.recipe),
                tostring(e.learnAt), gap, limited and ", limited stock" or "")
            end
          end
        end
      end
    end
    if #broke > 0 and #failures < 5 then
      failures[#failures + 1] = Describe(c) .. string.format("; alt Propalt %s %d", prof, alt.profs[prof].rank)
        .. "\n    " .. table.concat(broke, "\n    ", 1, math.min(#broke, 6))
    end
  end
  db.chars, db.altRecipes, db.buyAhead, db.laterAhead, ns.BindType, me.faction = unpack(savedAlt, 1, 6)
end

ns.HideAll()
ns.Professions, UnitLevel, UnitFactionGroup, UnitClass, MAPID, ZONE, PX, PY, me.knownProf, me.known, me.knownIDs,
  C_DateAndTime, C_Calendar, C_Item, C_TooltipInfo, db.trainers, db.vendors, db.ignored, db.pins, db.profOff, db.lowWindow,
  db.forNew, db.forSale, db.altRecipes, db.lookVendor = unpack(saved, 1, 25)
if #failures > 0 then
  print("PROPERTY TESTS FAILED, seed " .. SEED .. " (reproduce: OMT_PROP_SEED=" .. SEED .. " OMT_PROP_ONLY=<character> lua tests/harness.lua)")
  for _, f in ipairs(failures) do print("  " .. f) end
  error("property tests: a card rule broke (seed " .. SEED .. ")")
end
-- the rules had something to check: not a run where every card was empty
if not ONLY and COUNT >= 2000 then
  assert(stats.ranks > 200 and stats.heldRanks > 50 and stats.knownTried > 500 and stats.holidayRows > 0 and stats.unsure > 200,
    "the characters reach every rule: " .. stats.ranks .. " rank rows, " .. stats.heldRanks .. " held back, " .. stats.knownTried
    .. " known recipes, " .. stats.holidayRows .. " holiday rows, " .. stats.unsure .. " unsure facts")
  assert(altStats.buyAhead > 50 and altStats.later > 50, "rule 7 reaches both sides: " .. altStats.buyAhead
    .. " bought ahead, " .. altStats.later .. " under Later")
end
print(string.format("PROPERTY RULE 7 (buy ahead for alts): %d alt rows checked, %d on the alt's tab, %d under Later",
  altStats.checked, altStats.buyAhead, altStats.later))
print(string.format("PROPERTY TESTS PASSED: seed %d, %d characters, %d rows (%d ranks, %d held back, %d holiday, %d unsure facts), %d known recipes kept off, %d cards measured, %.1fs",
  SEED, ONLY and 1 or COUNT, stats.rows, stats.ranks, stats.heldRanks, stats.holidayRows, stats.unsure, stats.knownTried, fitted, os.clock() - started))
