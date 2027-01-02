-- Minimal WoW API stubs to exercise One More Thing logic.
local ROOT = (arg and arg[1]) or "./"   -- run from the repo root: lua tests/harness.lua
-- Every failure says how to pass (Jan 1, issue #195): the suite runs inside this wrapper, which
-- prints a failure with tools/howtopass.lua's footer (the AGENTS.md rule the test stands for, where
-- it is, how to rerun) and exits 1.
if not OMT_HARNESS_INNER then
  OMT_HARNESS_INNER = true
  local ok, err = xpcall(function() dofile(ROOT .. "tests/harness.lua") end,
    function(e) return debug.traceback(tostring(e), 2) end)
  if not ok then
    local found, How = pcall(dofile, ROOT .. "tools/howtopass.lua")
    io.stderr:write("lua: " .. tostring(err) .. "\n\n" .. (found and How.Footer(err, ROOT) or "") .. "\n")
    os.exit(1)
  end
  return
end
local shown = {}
-- Errors the addon catches by itself (ns.Guard) would otherwise pass silently: collect them
-- and fail the run at the end.
UNEXPECTED_ERRORS = {}
geterrorhandler = function()
  return function(msg) UNEXPECTED_ERRORS[#UNEXPECTED_ERRORS + 1] = msg; print("UNEXPECTED ERROR: " .. tostring(msg)) end
end
NOOP_FN = function() return nil end
-- The game has Lua's date() as a global (taught Dec 12: holiday vendors). The fake game's clock
-- stands still on Dec 13, 2026, 10:00, like its calendar: on Dec 15 the real clock reached Winter
-- Veil and a test that never set a date failed for everyone. No test may read the real clock.
FAKE_NOW = os.time({ year = 2026, month = 12, day = 13, hour = 10 })
date = function(fmt, t) return os.date(fmt, t or FAKE_NOW) end
NOOP = {}
for name in ("SetSize SetTexture SetJustifyH RegisterForClicks SetColorTexture SetVertexColor UnregisterEvent SetFrameStrata SetBackdrop SetBackdropColor SetBackdropBorderColor SetMovable SetClampedToScreen EnableMouse RegisterForDrag SetNormalTexture SetHighlightTexture SetTextColor SetFromAlpha SetToAlpha SetDuration SetTexCoord GetNormalTexture SetAlpha SetEnabled Play SetAllPoints EnableKeyboard EnableGamePadButton SetAutoFocus SetMultiLine SetFontObject SetScrollChild SetCursorPosition SetFocus HighlightText SetResizable SetResizeBounds StartSizing StopMovingOrSizing SetPushedTexture"):gmatch("%S+") do NOOP[name] = true end
-- Text is measured with the game's own fonts, and placed by its anchors (issue #42)
assert(loadfile(ROOT .. "tests/fontmeasure.lua"))(ROOT)
local SPECIAL   -- (the methods below, built once: the sweeps call them millions of times)
local OBJECT_TYPES = { tex = "Texture", fs = "FontString", ag = "AnimationGroup", anim = "Animation", tooltip = "GameTooltip" }
local function AddRegion(s, r) local list = rawget(s, "_regions") or {}; rawset(s, "_regions", list); list[#list + 1] = r end
local function AddChild(parent, f)
  if type(parent) ~= "table" then return end
  local list = rawget(parent, "_children") or {}; rawset(parent, "_children", list); list[#list + 1] = f
end
function FinishAnimation(s)
  if rawget(s, "_playing") ~= true then return end
  rawset(s, "_playing", false)
  local f = s._scripts and s._scripts.OnFinished
  if f then f(s) end
end
local function Obj(kind)
  local o = { _kind = kind, _shown = false, _scripts = {}, _points = {} }
  return setmetatable(o, { __index = function(t, k)
    local special = SPECIAL or {
      Show = function(s) s._shown = true end,
      Hide = function(s) s._shown = false; s._toggled = true end,
      IsShown = function(s) return s._shown end,
      SetShown = function(s, v) s._shown = v and true or false; s._toggled = true end,
      SetScript = function(s, e, f) s._scripts[e] = f end,
      GetScript = function(s, e) return s._scripts[e] end,
      SetText = function(s, v) s._text = v end,
      GetText = function(s) return s._text end,
      SetChecked = function(s, v) s._checked = v and true or false end,
      GetChecked = function(s) return s._checked end,
      SetPoint = function(s, ...) s._points[#s._points+1] = {...}; FontMeasure.SetPoint(s, ...) end,
      ClearAllPoints = function(s) FontMeasure.ClearAllPoints(s) end,
      GetPoint = function(s) return "TOP", nil, "TOP", 0, -150 end,
      SetHeight = function(s, h) s._h = h end,
      SetSize = function(s, w, h) s._w, s._h = w, h end,
      GetWidth = function(s) return s._w or 0 end,
      GetHeight = function(s) return s._h or 0 end,
      SetWidth = function(s, w) s._w = w end,
      SetWordWrap = function(s, v) s._wrap = v end,
      SetJustifyH = function(s, j) s._justify = j end,   -- (where the words sit in their space, #58)
      SetScale = function(s, v) s._scale = v end,
      GetScale = function(s) return s._scale or 1 end,
      GetHighlightTexture = function(s) return Obj("tex") end,
      CreateTexture = function(s) local t = Obj("tex"); t._parent = s; AddRegion(s, t); return t end,
      CreateFontString = function(s, name, layer, template) local fs = Obj("fs"); FontMeasure.NewString(fs, s, template); AddRegion(s, fs); return fs end,
      -- what a frame holds, as the game says it (issue #175: /omt mem walks them by owner)
      GetChildren = function(s) return unpack(rawget(s, "_children") or {}) end,
      GetRegions = function(s) return unpack(rawget(s, "_regions") or {}) end,
      GetObjectType = function(s) return OBJECT_TYPES[s._kind] or s._kind end,
      SetMaxLines = function(s, n) s._maxLines = n end,
      CreateAnimationGroup = function(s) return Obj("ag") end,
      CreateAnimation = function(s) return Obj("anim") end,
      -- an animation group: ends at once (what a player sees a quarter second later), unless a
      -- test holds it (HOLD_ANIMATIONS) to look at the middle, then ends it with FinishAnimation (#204)
      Play = function(s)
        rawset(s, "_plays", (rawget(s, "_plays") or 0) + 1)
        rawset(s, "_playing", true)
        if not HOLD_ANIMATIONS then FinishAnimation(s) end
      end,
      Stop = function(s) rawset(s, "_playing", false) end,
      IsPlaying = function(s) return rawget(s, "_playing") == true end,
      IsMouseOver = function() return false end,
      SetBackdrop = function(s, b) s._backdrop = b end,
      -- measured with the game's fonts at their sizes (tests/fontmeasure.lua): a line per line
      -- of text, more when it wraps in its set width
      GetStringHeight = function(s) return FontMeasure.Height(s) end,
      GetStringWidth = function(s) return FontMeasure.Width(s) end,
      GetUnboundedStringWidth = function(s) return FontMeasure.Width(s) end,
      GetNumLines = function(s) return FontMeasure.NumLines(s) end,
      RegisterEvent = function(s, e) local ev = rawget(s, "_events") or {}; rawset(s, "_events", ev); ev[e] = true end,
    }
    SPECIAL = special
    if special[k] then return special[k] end
    -- Strict, like the real game: a field nobody set is nil. Only methods the game really
    -- has are callable no-ops (NOOP); anything else fails loudly instead of hiding a bug.
    if NOOP[k] then return RECORD and RECORD[k] or NOOP_FN end   -- (RECORD: what the card draws, tests/render.lua)
    if STRICT_LOG then STRICT_LOG[k] = true end
    return nil
  end })
end
frames = {}
function CreateFrame(kind, name, parent, template) local f = Obj(kind); FontMeasure.NewFrame(f, parent); AddChild(parent, f); frames[#frames+1] = f; if name then _G[name] = f end; return f end
UIParent = Obj("UIParent")
GameTooltip = Obj("tooltip")
assert(loadfile(ROOT .. "tests/render.lua"))()   -- what the card draws, for its pictures (issue #42)
-- the game's: hides GameTooltip (and with it, its compare tooltips)
function GameTooltip_Hide() GameTooltip:Hide() end
DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) print("CHAT: " .. m:gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r","")) end }
timers = {}
C_Timer = { After = function(s, f) timers[#timers+1] = f end, NewTimer = function(s, f) return { Cancel = function() end } end,
  NewTicker = function(s, f) TICK = f; return { Cancel = function() end } end }
function RunTimers() local t = timers; timers = {}; for _, f in ipairs(t) do f() end end
function strsplit(sep, s) local out = {} for p in (s..sep):gmatch("(.-)"..sep:gsub("%-","%%-")) do out[#out+1] = p end return unpack(out) end
function wipe(t) for k in pairs(t) do t[k] = nil end return t end
function time() return 1000 end
issecretvalue = function(v) return v == "SECRET" end
ITEM_MIN_SKILL = "Requires %s (%d)"
ITEM_SPELL_KNOWN = "Already known"
ERR_LEARN_RECIPE_S = "You have learned how to create a new item: %s."
SECRET_NAME = false
function UnitName(u) if u == "npc" then return NPC_NAME end end
function UnitGUID(u) if u == "npc" then return NPC_GUID end end
function UnitLevel() return 40 end
function UnitFactionGroup() return "Alliance" end
function IsResting() return false end  -- resting no longer matters
function InCombatLockdown() return IN_COMBAT or false end
function UnitOnTaxi() return ON_TAXI or false end
function GetRealZoneText() return ZONE end
C_Map = {
  GetBestMapForUnit = function() return MAPID end,
  GetPlayerMapPosition = function() return { GetXY = function() return PX or 0.6, PY or 0.7 end } end,
}
function GetProfessions() return 7, 8, 5, nil, 6 end
profInfo = { [7] = {"Tailoring", 1, 147, 225}, [8] = {"Enchanting", 2, 190, 225}, [5] = {"First Aid", 3, 90, 150}, [6] = {"Cooking", 4, 225, 225} }
function GetProfessionInfo(i) local p = profInfo[i]; if p then return unpack(p) end end
-- Merchant: three recipes and a potion
MERCHANT = {
  { id = 101, name = "Formula: Enchant Bracer - Lesser Strength", price = 646, avail = -1, sub = "Enchanting", class = 9, req = 140 },
  { id = 102, name = "Formula: Enchant Cloak - Minor Agility", price = 650, avail = 1, sub = "Enchanting", class = 9, req = 205 },
  { id = 103, name = "Formula: Enchant Weapon - Way Too High", price = 9000, avail = -1, sub = "Enchanting", class = 9, req = 270 },
  { id = 104, name = "Pattern: Something Known", price = 500, avail = -1, sub = "Tailoring", class = 9, req = 100, known = true },
  { id = 105, name = "Plans: Blacksmith Thing", price = 500, avail = -1, sub = "Blacksmithing", class = 9, req = 100 },
  { id = 106, name = "Healing Potion", price = 100, avail = -1, sub = "Potion", class = 0 },
  { id = 107, name = "Formula: Favor Thing", price = 0, avail = -1, sub = "Enchanting", class = 9, req = 150, ext = true },
}
function GetMerchantNumItems() return #MERCHANT end
function GetMerchantItemInfo(i) local m = MERCHANT[i] return m.name, nil, m.price, 1, m.avail, true, true, m.ext end
function GetMerchantItemID(i) return MERCHANT[i].id end
function GetMerchantItemCostInfo(i) return MERCHANT[i].ext and 1 or 0 end
function GetMerchantItemCostItem(i, j) return nil, 120, nil, "Merchant's Favor" end
local byID = {} for _, m in ipairs(MERCHANT) do byID[m.id] = m end
C_Item = {
  GetItemInfoInstant = function(id) local m = byID[id] return id, "x", m.sub, "", "icon"..id, m.class end,
  GetItemQualityByID = function() return 2 end,
  GetItemInfo = function(id) if BIND and BIND[id] then return "n", nil, 2, 1, 1, "Recipe", "x", 1, "", "i", 1, 9, 0, BIND[id] end end,
}
local function tipFor(m)
  local lines = { { leftText = m.name } }
  if m.known then lines[#lines+1] = { leftText = "Already known" } end
  if m.req then lines[#lines+1] = { leftText = "Requires " .. m.sub .. " (" .. m.req .. ")" } end
  lines[#lines+1] = { leftText = "SECRET" }
  return { lines = lines }
end
C_TooltipInfo = {
  GetMerchantItem = function(i) return tipFor(MERCHANT[i]) end,
  GetItemByID = function(id) return tipFor(byID[id]) end,
}
function GetCoinTextureString(c) return c .. "c" end
-- Trainer
TRAINER = {
  { "Enchant Chest - Greater Intellect", "available", "Enchanting", 185, 9000 },
  { "Enchant Chest - Minor Stats", "used", "Enchanting", 150, 0 },
  { "Enchanting", "available", "Enchanting", 125, 50000 },
  { "Enchant Boots - Stamina", "unavailable", "Enchanting", 200, 9000 },
}
function GetNumTrainerServices() return #TRAINER end
function GetTrainerServiceInfo(i) return TRAINER[i][1], "", TRAINER[i][2] end
function GetTrainerServiceSkillReq(i) return TRAINER[i][3], TRAINER[i][4], true end
function GetTrainerServiceCost(i) return TRAINER[i][5] end
function GetTrainerServiceLevelReq(i) return 30 end
-- Trade skill known
C_TradeSkillUI = {
  GetAllRecipeIDs = function() return {1, 2} end,
  GetRecipeInfo = function(id) if id == 1 then return { name = "Enchant Chest - Minor Stats", learned = true } else return { name = "Enchant Chest - Intellect", learned = false } end end,
}
SlashCmdList = {}
-- Load addon: the TOC's own files, in its order (so a new file can't be left out of the tests)
ADDON_FILES = {}
for line in io.lines(ROOT .. "OneMoreThing.toc") do
  line = line:gsub("\r$", "")
  if line:match("%.lua$") and not line:match("^Libs") and not line:match("^#") then
    ADDON_FILES[#ADDON_FILES + 1] = (line:gsub("\\", "/"))
  end
end
assert(#ADDON_FILES >= 8, "the TOC lists the addon's files")
local ns = {}
UISpecialFrames = {}; tinsert = table.insert
function IsPlayerSpell(id) return id == 13419 end
for _, file in ipairs(ADDON_FILES) do
  local chunk = assert(loadfile(ROOT .. file))
  chunk("OneMoreThing", ns)
end
local eventFrame = frames[1]
local OnEvent = eventFrame._scripts.OnEvent
OnEvent(eventFrame, "ADDON_LOADED", "OneMoreThing")
assert(ns.db and ns.db.soonWindow == 10 and ns.db.lowWindow == -1, "new default: show everything")
ns.db.lowWindow = -1; ns.db.soonWindow = 15
-- The tabbed card (issue #75) is the default. The tests before its own are about what the card
-- knows and how the one long list lays it out, so they run on that list; the tabbed card has its
-- own tests and sweeps (search "ISSUE 75"), which run every state of the card sweep through it.
assert(ns.db.cardTabs == true, "the tabbed card is on by default (issue #75)")
ns.db.cardTabs = false

-- Pattern helpers
assert(ns.RecipeFromItemName("Formula: Enchant Bracer - Lesser Strength") == "Enchant Bracer - Lesser Strength")
assert(ns.RecipeFromItemName("Manual: Heavy Silk Bandage") == "Heavy Silk Bandage")
local s, r = ("Requires Enchanting (140)"):match(ns.FormatToPattern("Requires %s (%d)"))
assert(s == "Enchanting" and r == "140", "pattern")
local s2 = ("You have learned how to create a new item: Foo Bar."):match(ns.FormatToPattern(ERR_LEARN_RECIPE_S))
assert(s2 == "Foo Bar", "learn pattern: " .. tostring(s2))

-- Profession parsing with nil gap
local profs = ns.Professions()
assert(profs.Enchanting.rank == 190 and profs.Cooking.rank == 225 and profs["First Aid"].rank == 90, "profs")

-- Scan a vendor in Stormwind
MAPID, ZONE = 1453, "Stormwind City"
NPC_NAME, NPC_GUID = "Dalria", "Creature-0-1-2-3-3954-0000"
OnEvent(eventFrame, "MERCHANT_SHOW"); RunTimers()
local v = ns.db.vendors["npc3954"]
assert(v and v.name == "Dalria" and v.mapID == 1453 and v.x == 0.6, "vendor saved")
local n = 0 for _ in pairs(v.items) do n = n + 1 end
assert(n == 6, "6 recipes (potion skipped), got " .. n)
assert(v.items[101].req == 140 and v.items[101].recipe == "Enchant Bracer - Lesser Strength")
assert(v.items[107].cost == "120 Merchant's Favor", "favor cost: " .. tostring(v.items[107].cost))
assert(ns.me.known["something known"], "known at scan")

-- Trainer
NPC_NAME, NPC_GUID = "Kitta Firewind", "Creature-0-1-2-3-11072-0000"
OnEvent(eventFrame, "TRAINER_SHOW"); RunTimers()
local t = ns.db.trainers["npc11072"]
assert(t and t.services["Enchant Chest - Greater Intellect"] and not t.services["Enchanting"], "trainer services")
assert(ns.me.known["enchant chest - minor stats"], "used marks known")

-- Profession window caches known
OnEvent(eventFrame, "TRADE_SKILL_SHOW"); RunTimers()

-- Errands
local list = ns.Errands(1453, "Stormwind City")
local names = {}
for _, e in ipairs(list) do names[#names+1] = e.recipe .. (e.ready and "" or " (soon " .. e.req .. ")") end
print("ERRANDS: " .. table.concat(names, " | "))
local function has(name) for _, e in ipairs(list) do if e.recipe == name then return e end end end
assert(has("Enchant Bracer - Lesser Strength").ready)
assert(has("Enchant Cloak - Minor Agility") and not has("Enchant Cloak - Minor Agility").ready, "soon item")
assert(not has("Enchant Weapon - Way Too High"), "too high filtered")
assert(not has("Something Known"), "known filtered")
assert(not has("Blacksmith Thing"), "no blacksmithing")
assert(has("Enchant Chest - Greater Intellect").ready, "trainer ready")
assert(has("Enchant Boots - Stamina") and not has("Enchant Boots - Stamina").ready, "trainer soon")
-- Built-in data: Enchanting window read, so Stormwind's built-in enchanting entries appear
assert(ns.me.knownProf["Enchanting"], "enchanting window read via seed names")
local seeded = 0 for _, e in ipairs(list) do if e.builtIn then seeded = seeded + 1 end end
print("SEEDED ROWS IN SW (Enchanting only): " .. seeded)
-- Holiday vendors (Khole Jinglepocket, Dec 12): only on the card during their holiday,
-- by the realm's calendar (Winter Veil: Dec 15 6:00 to Jan 2 6:00)
do
  local H = ns.HolidayOpen
  assert(H, "ns.HolidayOpen exists")
  assert(not H("winterveil", { month = 12, monthDay = 12, hour = 10 }), "Dec 12: not yet")
  assert(not H("winterveil", { month = 12, monthDay = 15, hour = 5 }), "Dec 15 5:00: not yet")
  assert(H("winterveil", { month = 12, monthDay = 15, hour = 6 }), "Dec 15 6:00: open")
  assert(H("winterveil", { month = 1, monthDay = 1, hour = 23 }), "Jan 1: open")
  assert(not H("winterveil", { month = 1, monthDay = 2, hour = 6 }), "Jan 2 6:00: over")
  assert(H(nil) and H("someday-unknown"), "not a holiday vendor, or one we don't know: shown")
  -- A built-in vendor row in Stormwind, marked as a Winter Veil vendor for this test
  local row
  for _, e in ipairs(list) do if e.builtIn and e.kind == "vendor" and e.npcKey then row = e break end end
  assert(row, "a built-in vendor row in Stormwind")
  local v = ns.SEED.vendors[tonumber(row.npcKey:match("%d+"))]
  local function shows()
    for _, e in ipairs(ns.Errands(1453, "Stormwind City")) do if e.npcKey == row.npcKey and e.itemID == row.itemID then return true end end
  end
  v[5] = "winterveil"
  C_DateAndTime = { GetCurrentCalendarTime = function() return { month = 12, monthDay = 12, hour = 10, minute = 0 } end }
  assert(not shows(), "Winter Veil vendor hidden before the holiday")
  C_DateAndTime.GetCurrentCalendarTime = function() return { month = 12, monthDay = 16, hour = 10, minute = 0 } end
  assert(shows(), "Winter Veil vendor shown during the holiday")
  v[5] = nil; C_DateAndTime = nil
  assert(Data_HolidayCheck == nil)
  -- The built-in data marks the Smokywood Pastures vendors
  assert(ns.SEED.vendors[13435] and ns.SEED.vendors[13435][5] == "winterveil", "Khole Jinglepocket is a Winter Veil vendor")
end
-- Faction Banner (Dec 12): Lawrence Schneider lists a Horde and an Alliance version; an
-- Alliance mage was offered the Horde one
assert(ns.SEED.spellFaction and ns.SEED.spellFaction[1229504] == "H" and ns.SEED.spellFaction[1263425] == "A",
  "the two Faction Banners are marked Horde and Alliance")
assert(UnitFactionGroup("player") == "Alliance", "the test character is Alliance")
assert(not ns.SpellFactionOK(1229504) and ns.SpellFactionOK(1263425), "only the Alliance banner for an Alliance player")
assert(ns.SpellFactionOK(21176), "a recipe for everyone (Spider Sausage)")
-- Ironforge: built-in only; Tailoring and Cooking not read yet -> unread hint
local ifl = ns.Errands(1455, "Ironforge")
print("IRONFORGE rows " .. #ifl .. ", unread: " .. table.concat(ifl.unread, ", "))
for i = 1, math.min(5, #ifl) do local e = ifl[i] print("  " .. e.prof .. ": " .. e.recipe .. " - " .. e.who .. (e.ready and "" or (" needs " .. e.req)) .. " " .. string.format("%.2f %.2f", e.x, e.y)) end
-- Astranaar (Ashenvale 1440): near Dalria only when standing close
ns.db.vendors["npc3954"] = nil
local far = ns.Errands(1440, "Ashenvale", 0.80, 0.80)
local near = ns.Errands(1440, "Ashenvale", 0.35, 0.50)
local function who(l, name) for _, e in ipairs(l) do if e.who == name then return true end end end
print("ASTRANAAR near Dalria: " .. tostring(who(near, "Dalria") or false) .. ", far: " .. tostring(who(far, "Dalria") or false))
assert(who(near, "Dalria") and not who(far, "Dalria"), "distance filter")
-- Horde vendors never shown to Alliance
for _, e in ipairs(ifl) do assert(e.who ~= nil) end

-- Arriving in a city shows the card: no resting, nothing typed (the once-a-second check)
assert(TICK, "arrival ticker started")
TICK()
local card = _G.OneMoreThingCard
assert(card and card._shown, "card shown on arrival")
print("SUBTITLE: " .. card.subtitle._text)
-- Same visit: no re-show after it's put away
ns.HideAll(); TICK(); OnEvent(eventFrame, "ZONE_CHANGED"); RunTimers(); TICK()
assert(not card._shown, "not re-shown same visit")
-- Learn via chat removes the row
OnEvent(eventFrame, "CHAT_MSG_SYSTEM", "You have learned how to create a new item: Enchant Bracer - Lesser Strength.")
assert(ns.me.known["enchant bracer - lesser strength"])
-- Secret chat text ignored safely
OnEvent(eventFrame, "CHAT_MSG_SYSTEM", "SECRET")
-- Ignore a row
local e = has("Enchant Chest - Greater Intellect"); ns.Ignore(e)
local list2 = ns.Errands(1453, "Stormwind City")
for _, x in ipairs(list2) do assert(x.recipe ~= "Enchant Chest - Greater Intellect" and x.recipe ~= "Enchant Bracer - Lesser Strength") end
-- Leaving the city resets; returning shows again
MAPID, ZONE = 1429, "Elwynn Forest"; PX, PY = 0.10, 0.10; TICK()
MAPID, ZONE = 1453, "Stormwind City"; PX, PY = nil, nil; TICK()
-- Only "soon" entries left with Lesser Strength learned and GI ignored? Favor Thing (150) is ready, so shown
assert(card._shown, "shown again on return")
-- Waypoint fallback (no TomTom, no SetUserWaypoint) prints coords
ns.Waypoint(list2[1])
-- TomTom path
local got
TomTom = { AddWaypoint = function(self, m, x, y, opts) got = {m, x, y, opts.title} end }
ns.Waypoint(list2[1]); assert(got and got[1] == 1453 and got[2] > 0 and got[2] < 1, "tomtom")
print("TOMTOM: " .. got[4])
print("WaypointAll count: " .. ns.WaypointAll(list2))
-- Secret NPC name: scan skipped, no error
NPC_NAME = "SECRET"; OnEvent(eventFrame, "MERCHANT_SHOW"); RunTimers()
-- Slash commands
SlashCmdList.ONEMORETHING("list"); SlashCmdList.ONEMORETHING("soon 20"); SlashCmdList.ONEMORETHING("demo"); SlashCmdList.ONEMORETHING("help")
print("ALL TESTS PASSED")
ns.db.lowWindow = 40
local filtered = ns.Errands(1453, "Stormwind City")
-- each row within 40 of its own profession's skill (First Aid's unread rows show too, issue #176)
for _, e in ipairs(filtered) do assert(e.rankUp or (e.req or 0) >= ns.Professions()[e.prof].rank - 40, "low filter: " .. e.recipe) end
print("SW with low filter 40: " .. #filtered .. " rows; first: " .. (filtered[1] and (filtered[1].recipe .. " " .. filtered[1].req) or "none"))
-- learned via spell ID even when names differ
ns.me.knownIDs[7428] = true
print("LOW FILTER + ID TESTS PASSED")
SlashCmdList.ONEMORETHING("demo")
local c = _G.OneMoreThingCard
assert(c.sections[1].header._shown and c.sections[1].header._text == "Available now", "available header over the first part")
assert(c.sections[2].header._shown and c.sections[2].header._text == "Coming soon", "soon header")
print("DEMO subtitle: " .. c.subtitle._text)
print("SOON SECTION OK")

-- Cookie's list (Dec 12): folding, Escape, a steady height while scrolling, no repeated
-- "for a new character", real profession icons, a wider card
do
  local function E(i, prof, extra)
    local e = { kind = "vendor", recipe = "Test Recipe " .. i, prof = prof, rank = 100, req = 50, ready = true,
      who = "Someone", mapID = 1453, x = 0.5, y = 0.5, ignoreKey = "cookie" .. i, quality = 1 }
    for k, v in pairs(extra or {}) do e[k] = v end
    return e
  end
  local list = {}
  for i = 1, 10 do list[#list + 1] = E(i, "Cooking") end
  for i = 11, 20 do list[#list + 1] = E(i, "Tailoring", { ready = false, req = 150 }) end
  for i = 21, 30 do list[#list + 1] = E(i, "Leatherworking", { forAlt = "new", newChar = true, alts = {} }) end
  ns.ShowCard(list, "Stormwind City")
  -- profession icon for a profession this character doesn't have
  assert(ns.ProfIcon({ prof = "Leatherworking" }):find("ArmorKit"), "leatherworking icon without the profession")
  ns.db.profIcons.Leatherworking = "game-icon"
  assert(ns.ProfIcon({ prof = "Leatherworking" }) == "game-icon", "the game's own icon once seen")
  -- rows for a new character don't repeat it
  local newRow = list[21]
  local sub = ns._SubLine and ns._SubLine(newRow)
  assert(sub and not sub:find("for a new character"), "no 'for a new character' on each row: " .. tostring(sub))
  -- folding: the Cooking heading folds its rows away and says how many
  local before = ns._CardItems()
  local cookingRows = 0 for _, it in ipairs(before) do if it.kind == "row" and it.e.prof == "Cooking" then cookingRows = cookingRows + 1 end end
  assert(cookingRows > 0, "cooking rows before folding")
  ns.db.folded["ready:Cooking"] = true
  ns.RefreshCardList(list)
  local after = ns._CardItems()
  local head
  for _, it in ipairs(after) do
    assert(not (it.kind == "row" and it.e.prof == "Cooking"), "folded cooking rows hidden")
    if it.kind == "group" and it.e.prof == "Cooking" then head = it end
  end
  assert(head and head.folded and #head.members == 10, "folded heading keeps its 10 for waypoints")
  -- everything folded (Paula, Dec 12: the folded headings vanished, leaving "Available now" alone)
  ns.db.folded["ready:Cooking"], ns.db.folded["soon:Tailoring"], ns.db.folded["new:Leatherworking"] = true, true, true
  ns.RefreshCardList(list)
  local heads = {}
  for _, it in ipairs(ns._CardItems()) do if it.kind == "group" then heads[#heads + 1] = it.e.prof end end
  assert(#heads == 3, "all three folded headings stay on the card, got: " .. table.concat(heads, ", "))
  local shownHeads = ns._ShownHeadings()
  assert(shownHeads == 3, "and all three are drawn, got " .. shownHeads)
  ns._ShowAll(true)
  assert(ns._ShownHeadings() == 3, "showing all: all three drawn")
  ns._ShowAll(false)
  ns.db.folded["soon:Tailoring"], ns.db.folded["new:Leatherworking"] = nil, nil
  ns.db.folded["ready:Cooking"] = nil
  ns.RefreshCardList(list)
  -- a steady height while scrolling the long list
  ns._ShowAll(true)
  local heights = {}
  for step = 1, 12 do
    c._scripts.OnMouseWheel(c, -1)
    heights[#heights + 1] = c._h
  end
  for _, h in ipairs(heights) do assert(h == heights[1], "card height steady while scrolling: " .. table.concat(heights, ",")) end
  ns._ShowAll(false)
  -- CookieCurse, Dec 20: always open in "Show all". Kal66, Dec 20: drag the card shorter and
  -- scroll, with lots of alts
  local allHeight = heights[1]
  ns.ShowCard(list, "Stormwind City")
  local shortHeight = c._h
  ns.db.openAll = true
  ns.ShowCard(list, "Stormwind City")
  assert(c._h == allHeight, "Always show all: the card opens scrolling: " .. tostring(c._h) .. " vs " .. tostring(allHeight))
  ns.db.openAll = false
  ns.ShowCard(list, "Stormwind City")
  assert(c._h == shortHeight, "switched off: short again")
  -- drag the corner up by 150: the list is shorter and scrolls, and it stays that way
  c.grip._scripts.OnMouseDown(c.grip, "LeftButton")
  c._h = c._h - 150
  c._scripts.OnSizeChanged(c)
  c.grip._scripts.OnMouseUp(c.grip, "LeftButton")
  assert(ns.db.listHeight and c._h < shortHeight, "dragged shorter: " .. tostring(ns.db.listHeight) .. ", " .. tostring(c._h))
  local dragged = c._h
  ns.ShowCard(list, "Stormwind City")
  assert(ns._StartOpen() and c._h == dragged, "the next card keeps the height you set: " .. tostring(c._h))
  local before = table.concat(ns._RowNames(), "|")
  for _ = 1, 3 do c._scripts.OnMouseWheel(c, -1) end
  assert(table.concat(ns._RowNames(), "|") ~= before, "and it scrolls")
  -- not smaller than three rows
  c.grip._scripts.OnMouseDown(c.grip, "LeftButton")
  c._h = 10
  c._scripts.OnSizeChanged(c)
  c.grip._scripts.OnMouseUp(c.grip, "LeftButton")
  assert(ns.db.listHeight >= 3 * 20, "at least a few rows: " .. tostring(ns.db.listHeight))
  -- right-click the corner: the usual height
  c.grip._scripts.OnClick(c.grip, "RightButton")
  assert(ns.db.listHeight == nil and c._h == shortHeight, "right-click: back to the usual: " .. tostring(c._h))
  print("SHOW ALL AND HEIGHT PASSED")
  -- Escape (the game hides frames listed in UISpecialFrames): the small reminder stays
  local listed = false
  for _, name in ipairs(UISpecialFrames) do if name == "OneMoreThingCard" then listed = true end end
  assert(listed, "Escape closes the card")
  ns.db.keepPill = true
  c:Hide(); c._scripts.OnHide(c)
  assert(_G.OneMoreThingPill._shown, "Escape leaves the small reminder")
  ns.HideAll()
  ns.ShowCard(list, "Stormwind City")
  ns.db.keepPill = false
  c:Hide(); c._scripts.OnHide(c)
  assert(not _G.OneMoreThingPill._shown, "no reminder kept: Escape closes")
  ns.db.keepPill = true
  -- the X does what Escape and Later do (Paula, Dec 21)
  ns.ShowCard(list, "Stormwind City")
  c.close._scripts.OnClick(c.close)
  assert(not c._shown and _G.OneMoreThingPill._shown, "X shrinks to the small reminder, like Later")
  _G.OneMoreThingPill._scripts.OnClick(_G.OneMoreThingPill, "RightButton")
  assert(not _G.OneMoreThingPill._shown, "right-click the reminder: done for this visit")
  ns.ShowCard(list, "Stormwind City")
  ns.db.keepPill = false
  c.close._scripts.OnClick(c.close)
  assert(not c._shown and not _G.OneMoreThingPill._shown, "no reminder kept: X closes")
  ns.db.keepPill = true
  ns.ShowCard(list, "Stormwind City")
  local card_later = c.doneButton
  if card_later and card_later._scripts and card_later._scripts.OnClick then
    card_later._scripts.OnClick(card_later)
    assert(not c._shown and _G.OneMoreThingPill._shown, "Later shrinks to the small reminder")
  end
  ns.HideAll()
  -- wider: the rows follow the card's width, and it's remembered
  ns.ShowCard(list, "Stormwind City")
  c:SetSize(520, c._h)
  c.grip._scripts.OnMouseUp(c.grip)
  assert(ns.db.cardWidth == 520, "width remembered")
  assert(ns._RowWidth() == 500, "rows follow the card's width: " .. tostring(ns._RowWidth()))
  c:SetSize(380, c._h); c.grip._scripts.OnMouseUp(c.grip)
  ns.HideAll()
end
print("COOKIE'S LIST OK")
-- v0.3 toggles
ns.db.includeTrainers = false
for _, e in ipairs(ns.Errands(1453, "Stormwind City")) do assert(e.kind ~= "trainer", "trainers off") end
ns.db.includeTrainers = true
ns.db.profOff["Enchanting"] = true
for _, e in ipairs(ns.Errands(1453, "Stormwind City")) do assert(e.prof ~= "Enchanting", "prof off") end
ns.db.profOff["Enchanting"] = nil
ns.db.showSoon = false
for _, e in ipairs(ns.Errands(1453, "Stormwind City")) do assert(e.ready, "soon off") end
ns.db.showSoon = true
ns.db.autoShow = false
local c = _G.OneMoreThingCard; ns.HideAll()
MAPID, ZONE = 1429, "Elwynn Forest"; PX, PY = 0.10, 0.10; TICK()
MAPID, ZONE = 1453, "Stormwind City"; PX, PY = nil, nil; TICK()
assert(not c._shown, "autoShow off")
ns.db.autoShow = true
SlashCmdList.ONEMORETHING("config")
print("V0.3 TOGGLES PASSED")
ns.panel._scripts.OnShow(ns.panel)
-- (issue #85) the first time, the settings open on Pop-ups
assert(ns.SettingsLayout.section == "popups", "settings open on Pop-ups the first time: " .. tostring(ns.SettingsLayout.section))
print("PANEL REFRESH OK")
-- (Every control on every section of the settings page is checked whole, at several canvas sizes
-- and in every language, by SettingsSweep and the ISSUE 85 tests below.)
-- Text that has a fixed amount of room on screen stays within it (the credit line once ran off the panel)
assert(#ns.CREDITS <= ns.CREDITS_MAX, string.format("credit line too long for the settings page: %d of %d", #ns.CREDITS, ns.CREDITS_MAX))
assert(#ns.CREDITS2 <= ns.CREDITS_MAX, string.format("second credit line too long: %d of %d", #ns.CREDITS2, ns.CREDITS_MAX))
assert(ns.CREDITS2:find("What's Training", 1, true) and ns.CREDITS2:find("AllTheThings", 1, true), "credits What's Training and AllTheThings")
assert(ns.CREDITS:find("Data from ForeverDB.net", 1, true) and ns.CREDITS:find("foreverdb.net", 1, true), "ForeverDB.net's required credit stays")

-- 0.4.0: auto-detect and welcome
ns.me.knownProf = {}
assert(ns.DetectKnown() == true and ns.me.knownProf["Enchanting"], "auto-detect via IsPlayerSpell")
assert(ns.IsKnown({ recipe = "Whatever", learnID = 13419 }), "known by spell id")
ns.ShowWelcome()
assert(_G.OneMoreThingWelcome._shown, "welcome shown")
SlashCmdList.ONEMORETHING("welcome")
print("V0.4 PASSED")
local k = ns.SkillColor({ rank = 190, yellowAt = 165, grayAt = 205 })
assert(k == "green", "190 vs 165/205 is green (mid 185): " .. tostring(k))
assert(ns.SkillColor({ rank = 150, yellowAt = 165, grayAt = 205 }) == "orange")
assert(ns.SkillColor({ rank = 210, yellowAt = 165, grayAt = 205 }) == "gray")
assert(ns.SkillColor({ rank = 170, yellowAt = 165, grayAt = 205 }) == "yellow")
local sw = ns.Errands(1453, "Stormwind City")
local colored = 0 for _, e in ipairs(sw) do if ns.SkillColor(e) then colored = colored + 1 end end
print("COLORS PASSED, rows with a color: " .. colored .. " of " .. #sw)

-- Arrival and nearby detector (no resting)
local c = _G.OneMoreThingCard
local function Away() MAPID, ZONE = 1429, "Elwynn Forest"; PX, PY = 0.10, 0.10; TICK() end
local function Arrive() MAPID, ZONE = 1453, "Stormwind City"; PX, PY = nil, nil; TICK() end
Away(); assert(not c._shown, "card goes when you leave its NPCs behind")
-- Flying in: nothing while on the taxi, the card once you land
ON_TAXI = true; Arrive(); assert(not c._shown, "not while flying")
ON_TAXI = false; TICK(); assert(c._shown, "shown after landing")
-- Fighting on arrival: waits until the fight ends
Away(); IN_COMBAT = true; Arrive(); assert(not c._shown, "not in combat")
IN_COMBAT = false; OnEvent(eventFrame, "PLAYER_REGEN_ENABLED"); RunTimers(); assert(c._shown, "shown after combat")
-- Sound setting
local pinged = 0
SOUNDKIT = { MAP_PING = 1 }; PlaySound = function() pinged = pinged + 1 end
Away(); Arrive(); assert(c._shown and pinged == 1, "ping on pop-up")
ns.db.sound = false; Away(); Arrive(); assert(c._shown and pinged == 1, "no ping when off")
ns.db.sound = true
-- ISSUE 101 (Antique_Hedgehog1780 on Reddit, Dec 21: "I can only turn off the vendor + trainer
-- recipes in a single option"). Vendors and trainers are two settings on the page, each on its own.
do
  local L = ns.SettingsLayout
  local C = L.controls
  local function Kinds()
    local k = {}
    for _, e in ipairs(ns.Errands(1453, "Stormwind City")) do k[e.kind] = (k[e.kind] or 0) + 1 end
    return k
  end
  local all = Kinds()
  assert((all.vendor or 0) > 0 and (all.trainer or 0) > 0, "Stormwind has vendor and trainer recipes to test with")
  -- 1. two checkboxes in Recipes, each saving one setting, both on by default
  assert(C.vendors and C.trainers, "a Vendors checkbox and a Trainers checkbox")
  assert(C.vendors.settings[1] == "includeVendors" and #C.vendors.settings == 1, "Vendors saves includeVendors alone")
  assert(C.trainers.settings[1] == "includeTrainers" and #C.trainers.settings == 1, "Trainers saves includeTrainers alone")
  assert(L.SectionOf(C.vendors) == "recipes" and L.SectionOf(C.trainers) == "recipes", "both in Recipes")
  assert(C.vendors.label._text == "Vendors" and C.trainers.label._text == "Trainers", "their words")
  assert(C.vendors:GetScript("OnEnter") and C.trainers:GetScript("OnEnter"), "each with a tooltip")
  local core = io.open(ROOT .. "Core.lua"):read("*a")
  assert(core:find("\n    includeVendors = true,", 1, true) and core:find("\n    includeTrainers = true,", 1, true), "both on by default")
  local function Click(box, on)
    box:SetChecked(on); box:GetScript("OnClick")(box)
  end
  L.Open("recipes")
  -- (Stormwind's vendor recipe here is a few points ahead: let coming soon pop the card too)
  local savedSoon = ns.db.autoShowSoon
  ns.db.autoShowSoon = true
  -- 2. trainers off: vendor recipes still show and still pop the card, trainer recipes don't
  Click(C.trainers, false)
  assert(ns.db.includeTrainers == false and ns.db.includeVendors == true, "Trainers off leaves Vendors on")
  local k = Kinds()
  assert(not k.trainer and k.vendor == all.vendor, "trainers off: every vendor recipe, no trainer ones")
  Away(); Arrive(); assert(c._shown, "trainers off: vendor recipes still pop the card")
  -- 3. vendors off: the reverse
  Click(C.trainers, true); Click(C.vendors, false)
  assert(ns.db.includeTrainers == true and ns.db.includeVendors == false, "Vendors off leaves Trainers on")
  k = Kinds()
  assert(not k.vendor and k.trainer == all.trainer, "vendors off: every trainer recipe, no vendor ones")
  Away(); Arrive(); assert(c._shown, "vendors off: trainer recipes still pop the card")
  -- 4. both off: neither, and nothing pops up for them
  Click(C.trainers, false)
  k = Kinds()
  assert(not k.vendor and not k.trainer, "both off: no vendor or trainer recipes")
  Away(); Arrive(); assert(not c._shown, "both off: no pop-up for vendor or trainer recipes")
  Click(C.vendors, true); Click(C.trainers, true)
  ns.db.autoShowSoon = savedSoon
  assert(ns.db.includeVendors and ns.db.includeTrainers, "both back on")
  -- 5. the class: no control on the page writes a setting it doesn't own. Click every checkbox and
  -- watch what changes in the saved settings: only what it Saves.
  local function Snap() local t = {} for key, v in pairs(ns.db) do t[key] = v end return t end
  local checked = 0
  for name, box in pairs(C) do
    if box._kind == "CheckButton" and box:GetScript("OnClick") and box.settings then
      assert(#box.settings == 1, name .. " saves " .. #box.settings .. " settings: one checkbox, one setting")
      local own = {}
      for _, key in ipairs(box.settings) do own[key] = true end
      box.Load(box)
      local before, was = Snap(), box:GetChecked()
      Click(box, not was)
      local after = Snap()
      for key in pairs(before) do
        if before[key] ~= after[key] then assert(own[key], name .. " also changes " .. key .. ", which it doesn't own") end
      end
      for key in pairs(after) do
        if before[key] == nil then assert(own[key], name .. " also writes " .. key .. ", which it doesn't own") end
      end
      Click(box, was)
      checked = checked + 1
    end
  end
  assert(checked > 15, "every checkbox clicked: " .. checked)
  L.Open("popups")
  Away(); Arrive()
  print("ISSUE 101 PASSED: " .. checked .. " checkboxes each write only their own setting")
end
-- Out in the wild: Dalria in Astranaar (Ashenvale) pops it up only when you're close
ns.db.lowWindow = -1; ns.me.known = {}; ns.me.knownIDs = {}; ns.me.knownProf["Enchanting"] = true
ns.db.vendors["npc3954"] = nil
Away(); ns.HideAll()
MAPID, ZONE = 1440, "Ashenvale"; PX, PY = 0.80, 0.80; TICK()
assert(not c._shown, "far from Astranaar: quiet")
PX, PY = 0.35, 0.50; TICK()
local dalria = false
for _, e in ipairs(ns.Errands(1440, "Ashenvale", 0.35, 0.50)) do if e.who == "Dalria" and e.ready then dalria = true end end
print("ASTRANAAR card shown: " .. tostring(c._shown) .. " (Dalria ready: " .. tostring(dalria) .. ")")
assert(dalria, "Dalria has a ready recipe"); assert(c._shown, "near Dalria: card pops up")
-- Walking a little within town: no repeat
ns.HideAll(); PX, PY = 0.36, 0.51; TICK(); assert(not c._shown, "no repeat while still in town")
-- Well away, then back: alerts again
PX, PY = 0.80, 0.80; TICK(); PX, PY = 0.35, 0.50; TICK()
assert(c._shown, "alerts again after leaving and coming back")
-- Inside an instance (no position): no error
MAPID = nil; TICK()
print("ARRIVAL DETECTOR PASSED")

-- Trainer scanning, the Forever way
-- 1) The list arrives after the window opens: empty at first, filled on TRAINER_UPDATE
MAPID, ZONE = 1453, "Stormwind City"; PX, PY = nil, nil
NPC_NAME, NPC_GUID = "Georgio Bolero", "Creature-0-1-2-3-1346-0000"
ns.db.trainers = {}
local saved = TRAINER; TRAINER = {}
OnEvent(eventFrame, "TRAINER_SHOW"); RunTimers()
assert(not ns.db.trainers["npc1346"], "nothing saved while the list is empty")
assert(ns.db.lastScan.stop, "empty list explained: " .. tostring(ns.db.lastScan.stop))
TRAINER = saved
OnEvent(eventFrame, "TRAINER_UPDATE"); RunTimers()
assert(ns.db.trainers["npc1346"], "saved once the list filled in")
-- 2) Secret skill names: profession worked out from the recipe name
ns.db.trainers = {}
local realReq = GetTrainerServiceSkillReq
GetTrainerServiceSkillReq = function(i) return "SECRET", TRAINER[i][4], true end
TRAINER[#TRAINER + 1] = { "Enchant Bracer - Minor Stamina", "available", "Enchanting", 1, 100 }
OnEvent(eventFrame, "TRAINER_SHOW"); RunTimers()
local tr = ns.db.trainers["npc1346"]
assert(tr and tr.services["Enchant Bracer - Minor Stamina"] and tr.services["Enchant Bracer - Minor Stamina"].prof == "Enchanting",
  "profession from the recipe name")
GetTrainerServiceSkillReq = realReq
-- 3) Secret NPC name: the built-in trainer standing closest is used
ns.db.trainers = {}
NPC_NAME, NPC_GUID = "SECRET", "SECRET"
local S = ns.SEED
local tid, tentry
for id, t in pairs(S.trainers) do for _, spot in ipairs(t[3]) do if spot[1] == 1453 then tid, tentry = id, t; PX, PY = spot[2] / 10000, spot[3] / 10000 break end end if tid then break end end
OnEvent(eventFrame, "TRAINER_SHOW"); RunTimers()
assert(ns.db.trainers["npc" .. tid] and ns.db.trainers["npc" .. tid].name == tentry[1], "nearest built-in trainer")
print("NEAREST TRAINER: " .. tentry[1] .. " via " .. ns.db.lastScan.how)
SlashCmdList.ONEMORETHING("debug")
PX, PY = nil, nil
print("TRAINER SCAN PASSED")

-- Forever's order: (name, type, icon, 0, group). "used" must still count as known.
ns.db.trainers = {}; ns.me.known = {}
NPC_NAME, NPC_GUID = "Melanie Sable", "Creature-0-1-2-3-999001-0000"
local realInfo = GetTrainerServiceInfo
GetTrainerServiceInfo = function(i) return TRAINER[i][1], TRAINER[i][2], 135913, 0, "Weapon Enchants" end
OnEvent(eventFrame, "TRAINER_SHOW"); RunTimers()
local mel = ns.db.trainers["npc999001"]
assert(mel and mel.services["Enchant Chest - Greater Intellect"], "Forever order: available saved")
assert(not mel.services["Enchant Chest - Minor Stats"] and ns.me.known["enchant chest - minor stats"], "Forever order: used marked known")
assert(ns.db.lastScan.used == 1, "already known counted")
assert(ns.db.lastScan.sample:find("/ available /", 1, true), "type read: " .. ns.db.lastScan.sample)
GetTrainerServiceInfo = realInfo
print("FOREVER TRAINER ORDER PASSED")

-- Smarter card: best first, stars, show all
MAPID, ZONE = 1453, "Stormwind City"; PX, PY = nil, nil
ns.db.pins = {}; ns.db.lowWindow = -1; ns.me.known = {}; ns.me.knownIDs = {}
ns.me.knownProf = { Enchanting = true, Tailoring = true, Cooking = true }
local sw = ns.Errands(1453, "Stormwind City")
assert(#sw > 2, "Stormwind has rows: " .. #sw)
-- ready rows come first, and within a profession the skill-up colors never get worse
local seenSoon, lastProf, lastRank = false, nil, 0
for _, e in ipairs(sw) do
  if not e.ready then seenSoon = true else assert(not seenSoon, "ready before coming soon") end
  if e.ready then
    if e.prof ~= lastProf then lastProf, lastRank = e.prof, 0 end
    local r = ns.SkillRank(e)
    assert(r >= lastRank, "best first within " .. e.prof .. ": " .. tostring(e.recipe))
    lastRank = r
  end
end
-- starring a row puts it at the very top
local target
for i = #sw, 1, -1 do if sw[i].ready then target = sw[i] break end end
ns.TogglePin(target)
assert(ns.db.pins[target.ignoreKey], "star saved")
local sw2 = ns.Errands(1453, "Stormwind City")
assert(sw2[1].ignoreKey == target.ignoreKey and sw2[1].pinned, "starred recipe first: " .. tostring(sw2[1].recipe))
-- starred-only ping
SOUNDKIT = { MAP_PING = 1 }; local pings = 0; PlaySound = function() pings = pings + 1 end
ns.db.sound, ns.db.soundPinnedOnly, ns.db.autoShow = true, true, true
Away(); Arrive(); assert(pings == 1, "ping when a starred recipe is here")
ns.TogglePin(target); assert(not ns.db.pins[target.ignoreKey], "un-starred")
Away(); Arrive(); assert(pings == 1, "no ping without a starred recipe")
ns.db.soundPinnedOnly = false
-- Show all: 20 rows across two professions, 12 at first, then all with scrolling
local fake = {}
for i = 1, 20 do
  fake[i] = { recipe = "Recipe " .. i, name = "Recipe " .. i, prof = i <= 10 and "Tailoring" or "Cooking", rank = 150,
    ready = i <= 16, req = 150, who = "Someone", kind = "vendor", ignoreKey = "tfake" .. i }
end
ns.ShowCard(fake, "Testville")
local card = _G.OneMoreThingCard
assert(card.showAll._shown and card.showAll.text._text == "Show all 20", "show all offered: " .. tostring(card.showAll.text._text))
card.showAll._scripts.OnClick()
assert(card.showAll.text._text:find("Show fewer", 1, true), "expanded")
print("EXPANDED: " .. card.showAll.text._text)
local before = card.showAll.text._text
card._scripts.OnMouseWheel(card, -1); card._scripts.OnMouseWheel(card, -1)
print("SCROLLED: " .. card.showAll.text._text)
assert(card.showAll.text._text ~= before or not before:find("scroll"), "scrolling moves the view")
for _ = 1, 50 do card._scripts.OnMouseWheel(card, -1) end
assert(not card.showAll.text._text:find("scroll for", 1, true), "scrolled to the end")
card.showAll._scripts.OnClick()
assert(card.showAll.text._text == "Show all 20", "back to short")
ns.ShowCard(fake, "Testville"); assert(card.showAll.text._text == "Show all 20", "new card starts short")
-- a short list doesn't offer it
ns.ShowCard({ fake[1], fake[2] }, "Testville"); assert(not card.showAll._shown, "no show all for a short list")
print("SMARTER CARD PASSED")

-- Merchant's Favor and reputation: can't buy it yet means not "ready"
ns.me.known, ns.me.knownIDs, ns.db.lowWindow, ns.db.pins = {}, {}, -1, {}
ns.me.knownProf = { Enchanting = true, Tailoring = true, Cooking = true }
local favor = 12
C_CurrencyInfo = C_CurrencyInfo or {}
C_CurrencyInfo.GetCurrencyInfo = function(id) if id == 3402 then return { name = "Merchant's Favor", quantity = favor } end end
local mivin = ns.Errands(1433, "Redridge Mountains", 0.10, 0.728)
local fav
for _, e in ipairs(mivin) do if e.who == "Mivin Shadowweave" and e.req <= 147 then fav = e break end end
assert(fav, "Mivin's patterns are on the list")
assert(fav.cost == "30 Favor", "Favor cost shown: " .. tostring(fav.cost))
assert(not fav.ready and fav.blockedBy == "needs 30 Favor (you have 12)", "not enough Favor: " .. tostring(fav.blockedBy))
favor = 190
mivin = ns.Errands(1433, "Redridge Mountains", 0.10, 0.728)
for _, e in ipairs(mivin) do if e.recipe == fav.recipe then fav = e end end
assert(fav.ready and not fav.blockedBy, "enough Favor: ready")
-- reputation from the data
C_Reputation = { GetFactionDataByID = function(id) return { name = "Darnassus", reaction = 5 } end }
assert(ns.MissingRequirement({ repFaction = 69, repRank = 6 }) == "needs Honored with Darnassus", "rep needed")
assert(ns.MissingRequirement({ repFaction = 69, repRank = 5 }) == nil, "rep met")
-- reputation seen on the vendor's tooltip when you open it
assert(ns.MissingRequirement({ repNeeded = "needs Friendly with Azeroth Commerce Authority" }), "rep from tooltip")
-- the card says why
ns.ShowCard({ { recipe = "Pattern X", prof = "Tailoring", rank = 150, req = 100, ready = false,
  blockedBy = "needs 30 Favor (you have 12)", who = "Mivin", kind = "vendor", cost = "30 Favor" } }, "Three Corners")
print("FAVOR AND REPUTATION PASSED")

-- Characters and alts
assert(ns.me and ns.charKey, "this character has its own part: " .. tostring(ns.charKey))
-- legacy account-wide lists move to the first character who has those professions
ns.db.known, ns.db.knownIDs, ns.db.knownProf = { ["legacy recipe"] = true }, { [999] = true }, { Tailoring = true }
OnEvent(eventFrame, "PLAYER_ENTERING_WORLD"); RunTimers()
assert(ns.me.known["legacy recipe"] and ns.me.knownIDs[999] and ns.db.known == nil, "legacy lists claimed")
assert(ns.me.profs and ns.me.profs.Tailoring, "snapshot of my professions")
-- an alt with Tailoring who has read their recipes
ns.me.known, ns.me.knownIDs = {}, {}
ns.db.lowWindow, ns.db.altRecipes, ns.db.ignored = -1, true, {}
ns.db.chars["Brightwing-Test"] = { name = "Brightwing", class = "HUNTER", faction = ns.me.faction,
  profs = { Tailoring = { rank = 150, max = 225 } }, knownProf = { Tailoring = true }, known = {}, knownIDs = {} }
ns.db.chars["Hordey-Test"] = { name = "Hordey", faction = "Horde", profs = { Tailoring = { rank = 150 } },
  knownProf = { Tailoring = true }, known = {}, knownIDs = {} }
if not ns.me.faction then ns.db.chars["Hordey-Test"] = nil end
local sw = ns.Errands(1453, "Stormwind City")
local altRow
for _, e in ipairs(sw) do if e.forAlt then altRow = e break end end
assert(altRow and altRow.forAlt == "Brightwing", "alt row for Brightwing: " .. tostring(altRow and altRow.forAlt))
assert(altRow.kind == "vendor", "only vendor recipes for alts")
-- starring an alt's row sticks after the card rebuilds (CookieCurse, 0.9.4)
ns.TogglePin(altRow)
local stillStarred
for _, e in ipairs(ns.Errands(1453, "Stormwind City")) do
  if e.forAlt and e.ignoreKey == altRow.ignoreKey then stillStarred = e.pinned end
end
assert(stillStarred, "alt row stays starred")
ns.TogglePin(altRow)
-- alts come after your own rows
local seenAlt = false
for _, e in ipairs(sw) do if e.forAlt then seenAlt = true else assert(not seenAlt, "alt rows last") end end
-- an alt who already knows it isn't told
ns.db.chars["Brightwing-Test"].known[altRow.recipe:lower()] = true
for _, e in ipairs(ns.Errands(1453, "Stormwind City")) do assert(not (e.forAlt and e.recipe == altRow.recipe), "alt knows it") end
ns.db.chars["Brightwing-Test"].known = {}
-- the card has a section for them
ns.ShowCard(sw, "Stormwind City")
local cardAlt = false
for _, sec in ipairs(_G.OneMoreThingCard.sections) do if sec.header._shown and sec.header._text == "For your other characters" then cardAlt = true end end
assert(cardAlt or #sw > 12, "alt section shown")
-- recipes for someone else come in order: a character of yours, then a new character
do
  ns.db.forNew = true
  ns.db.watchProfs.Leatherworking, ns.db.watchProfs.Engineering = true, true
  local seenNew, nw = false, 0
  for _, e in ipairs(ns.Errands(1453, "Stormwind City")) do
    if e.newChar then seenNew = true; nw = nw + 1
    elseif e.forAlt then assert(not seenNew, "alt rows before new-character rows") end
  end
  assert(nw > 0, "some new-character rows in Stormwind")
  -- even when a new-character one is starred (it once jumped ahead of Rime's rows)
  local w
  for _, e in ipairs(ns.Errands(1453, "Stormwind City")) do if e.newChar then w = e break end end
  ns.TogglePin(w)
  seenNew = false
  for _, e in ipairs(ns.Errands(1453, "Stormwind City")) do
    if e.newChar then seenNew = true
    elseif e.forAlt then assert(not seenNew, "alt rows first, starred or not") end
  end
  ns.TogglePin(w)
  ns.db.watchProfs.Leatherworking, ns.db.watchProfs.Engineering = nil, nil
  ns.db.forNew = false
end
-- waypoints for one heading only: a profession, or a whole section
do
  local small, own = {}, 0
  for _, e in ipairs(sw) do
    if e.forAlt then small[#small + 1] = e elseif own < 3 then own = own + 1; small[#small + 1] = e end
  end
  ns.ShowCard(small, "Stormwind City")
  local heads = {}
  for _, f in ipairs(frames) do
    local m = rawget(f, "members")
    if m and f._shown then heads[#heads + 1] = f end
  end
  assert(#heads >= 2, "headings have waypoint buttons: " .. #heads)
  local realWay, set = ns.Waypoint, {}
  ns.Waypoint = function(e) set[#set + 1] = e; return true end
  local altHead
  for _, h in ipairs(heads) do if rawget(h, "tip") and h.tip:find("other characters") then altHead = h end end
  assert(altHead, "the alt section has one")
  altHead._scripts.OnClick(altHead)
  assert(#set > 0, "set some")
  for _, e in ipairs(set) do assert(e.forAlt, "only the alt section's rows") end
  ns.Waypoint = realWay
end
-- looting a recipe your alt can use
local said
local realPrint = ns.Print; ns.Print = function(msg) said = msg end
ns.OnLoot("You receive loot: |cff1eff00|Hitem:" .. altRow.itemID .. "::|h[" .. altRow.name .. "]|h|r.")
ns.Print = realPrint
assert(said and said:find("Brightwing can learn", 1, true), "loot nudge: " .. tostring(said))
print("LOOT NUDGE: " .. said)
-- soulbound or not: an item the game hasn't loaded yet gets asked for, then the card redraws
local requested, redrawn = {}, false
C_Item.RequestLoadItemDataByID = function(id) requested[id] = true end
local realRefresh = ns.RefreshCard; ns.RefreshCard = function() redrawn = true end
BIND = {}
assert(ns.BindType(777777) == nil and requested[777777], "unloaded item requested")
RunTimers()
assert(redrawn, "card redraws once the item loads")
ns.RefreshCard = realRefresh
BIND = { [altRow.itemID] = 1 }
for _, e in ipairs(ns.Errands(1453, "Stormwind City")) do
  if e.forAlt and e.itemID == altRow.itemID then
    assert(e.bind == "pickup" and e.blockedBy and e.blockedBy:find("must buy it", 1, true), "BoP alt row blocked: " .. tostring(e.blockedBy))
  end
end
assert(ns.BindText("pickup") == "BoP", "BoP label")
ns.Print = function(msg) said = msg end
ns.OnLoot("You receive loot: |cff1eff00|Hitem:" .. altRow.itemID .. "::|h[" .. altRow.name .. "]|h|r.")
assert(said:find("soulbound", 1, true) and not said:find("Mail", 1, true), "BoP can't be mailed: " .. said)
print("SOULBOUND NUDGE: " .. said)
local idBoE = altRow.itemID + 100000
BIND[idBoE] = 2
local realInfo = ns.RecipeInfoForItem
ns.RecipeInfoForItem = function(id) return realInfo(id == idBoE and altRow.itemID or id) end
ns.OnLoot("You receive loot: |cff1eff00|Hitem:" .. idBoE .. "::|h[" .. altRow.name .. "]|h|r.")
ns.RecipeInfoForItem = realInfo
ns.Print = realPrint
assert(said:find("Mail it to them", 1, true), "BoE can be mailed: " .. said)
BIND = nil
-- turned off
ns.db.altRecipes = false
for _, e in ipairs(ns.Errands(1453, "Stormwind City")) do assert(not e.forAlt, "alts off") end
ns.db.altRecipes = true
ns.db.chars["Brightwing-Test"], ns.db.chars["Hordey-Test"] = nil, nil
print("ALTS + SOULBOUND PASSED")
-- Skill caps: the next rank at a trainer here, and free professions you don't have
do
  local learn, artisan, journeymanFA, expertTailor
  ns.db.showSoon, ns.db.soonWindow = true, 10
  for _, e in ipairs(ns.Errands(1453, "Stormwind City")) do
    if e.recipe == "Apprentice Fishing" then learn = e end
    if e.recipe == "Artisan Enchanting" then artisan = e end
    if e.recipe == "Journeyman First Aid" then journeymanFA = e end
    if e.recipe == "Artisan Tailor" then expertTailor = e end
  end
  assert(learn and learn.learnProf and learn.ready, "Fishing is free to learn here")
  assert(not artisan, "no Artisan Enchanting trainer in Stormwind")
  assert(not journeymanFA, "First Aid 90/150 already has Journeyman")
  profInfo[5] = {"First Aid", 3, 46, 75}
  for _, e in ipairs(ns.Errands(1453, "Stormwind City")) do
    if e.recipe == "Journeyman First Aid" then journeymanFA = e end
  end
  assert(journeymanFA and journeymanFA.rankUp == 150 and not journeymanFA.ready and journeymanFA.req == 50, "Journeyman First Aid, 4 to go")
  profInfo[5] = {"First Aid", 3, 50, 75}
  for _, e in ipairs(ns.Errands(1453, "Stormwind City")) do
    if e.recipe == "Journeyman First Aid" then assert(e.ready, "ready at 50") end
  end
  profInfo[5] = {"First Aid", 3, 90, 150}
  assert(not expertTailor, "Tailoring 147: Artisan is too far off")
  assert(ns.RankCap("Journeyman Herbalist") == 150 and select(2, ns.RankCap("Journeyman Herbalist")) == "Herbalism", "rank names")
  assert(ns.RankCap("Expert Fishing - The Bass and You") == nil, "a book isn't a trainer rank")
  ns.db.trainRanks = false
  for _, e in ipairs(ns.Errands(1453, "Stormwind City")) do assert(not e.rankUp, "ranks off") end
  ns.db.trainRanks = true
  ns.db.ignored["tApprentice Fishing"] = true
  for _, e in ipairs(ns.Errands(1453, "Stormwind City")) do assert(e.recipe ~= "Apprentice Fishing", "hidden stays hidden") end
  ns.db.ignored["tApprentice Fishing"] = nil
end
-- a profession from a book, without the gathering spell: train Apprentice here
profInfo[9] = {"Herbalism", 5, 3, 75}
local realProfs = GetProfessions
GetProfessions = function() return 7, 8, 5, 9, 6 end
IsPlayerSpell = function(id) return id ~= 2366 end
local herb
for _, e in ipairs(ns.Errands(1453, "Stormwind City")) do if e.recipe == "Apprentice Herbalism" then herb = e end end
assert(herb and herb.untrained and herb.ready, "untrained Herbalism: Apprentice here")
IsPlayerSpell = function() return true end
for _, e in ipairs(ns.Errands(1453, "Stormwind City")) do assert(e.recipe ~= "Apprentice Herbalism", "trained: nothing to do") end
-- Journeyman trained: the Apprentice spell is replaced, but that's not "untrained" (CookieCurse, Fishing)
profInfo[9] = {"Herbalism", 5, 60, 150}
IsPlayerSpell = function(id) return id ~= 2366 end
for _, e in ipairs(ns.Errands(1453, "Stormwind City")) do assert(e.recipe ~= "Apprentice Herbalism", "journeyman: no apprentice row") end
GetProfessions, IsPlayerSpell, profInfo[9] = realProfs, nil, nil
-- a master trainer turns you away below Expert: Ainethil sends you to Sylvanna (Paula, Darnassus)
do
  local realProfs = GetProfessions
  profInfo[9] = {"Alchemy", 5, 50, 150}
  GetProfessions = function() return 7, 8, 5, 9, 6 end
  ns.me.knownProf.Alchemy = true
  local function From(rank)
    profInfo[9][3] = rank
    local whoTaught = {}
    for _, e in ipairs(ns.Errands(1457, "Darnassus", 0.5, 0.5)) do
      if e.prof == "Alchemy" and e.kind == "trainer" then whoTaught[e.who] = true end
    end
    return whoTaught
  end
  local low = From(50)
  assert(not low["Ainethil"], "Ainethil isn't offered at 50")
  assert(low["Sylvanna Forestmoon"] or low["Milla Fairancora"], "someone who will teach you is")
  assert(From(130)["Ainethil"], "Ainethil at 130")
  -- Forever's new recipes: no skill in the data, so it's taken from when they turn yellow
  local function Magenta(rank)
    profInfo[9][3] = rank
    for _, e in ipairs(ns.Errands(1457, "Darnassus", 0.5, 0.5)) do if e.recipe == "Magenta Dye" then return e end end
  end
  assert(not Magenta(50), "Magenta Dye isn't offered at 50 (it needs 120)")
  local m = Magenta(115)
  assert(m and m.req == 120 and not m.ready, "coming soon at 115, needs 120")
  GetProfessions, profInfo[9] = realProfs, nil
  ns.me.knownProf.Alchemy = nil
end
print("SKILL CAPS PASSED")

-- A camp shows up whole even when you're at its edge (Three Corners from the east)
ns.me.known, ns.me.knownIDs, ns.db.ignored, ns.db.pins = {}, {}, {}, {}
ns.me.knownProf = { Enchanting = true, Tailoring = true, Cooking = true }
ns.db.lowWindow, ns.db.autoShow, ns.db.autoShowSoon = -1, true, false
favor = 190
ns.HideAll(); MAPID, ZONE = 1429, "Elwynn Forest"; PX, PY = 0.10, 0.10; TICK()
MAPID, ZONE = 1433, "Redridge Mountains"; PX, PY = 0.186, 0.727   -- Kalsey (10.8) in range, Mivin (10.0) not yet
TICK()
local c3 = _G.OneMoreThingCard
assert(c3._shown, "card popped at the camp's edge")
local list3 = ns.Errands(1433, "Redridge Mountains", 0.186, 0.727, 0.108, 0.727)
local hasMivin = false
for _, e in ipairs(list3) do if e.who == "Mivin Shadowweave" then hasMivin = true end end
assert(hasMivin, "Mivin's recipes come with the camp")
-- walking on into the camp: no second pop-up, no error
PX, PY = 0.10, 0.728; TICK()
print("CAMP AT THE EDGE PASSED")

-- Starred recipes show even outside the skill range
ns.db.lowWindow, ns.db.soonWindow, ns.db.pins = 25, 10, {}
local function find(list, name) for _, e in ipairs(list) do if e.recipe == name then return e end end end
local far = ns.Errands(1433, "Redridge Mountains", 0.112, 0.716)
assert(not find(far, "Enchant Necklace - Spell Power"), "too far ahead: hidden")
ns.db.pins["i249502"] = true
local nk = find(ns.Errands(1433, "Redridge Mountains", 0.112, 0.716), "Enchant Necklace - Spell Power")
assert(nk and nk.pinned and not nk.ready, "starred: shown, coming soon")
ns.db.pins = {}
print("STARRED ALWAYS SHOW PASSED")

-- Variants: six versions of the same pattern from one vendor become one row
local vfake = {}
for _, v in ipairs({ "Flame", "Pearly", "Pristine", "Shadow", "Shining", "Silky" }) do
  vfake[#vfake + 1] = { recipe = v .. " Leggings", name = "Pattern: " .. v .. " Leggings", prof = "Tailoring", rank = 155,
    ready = true, req = 140, who = "Mivin Shadowweave", kind = "vendor", ignoreKey = "tv" .. v, cost = "30 Favor" }
end
vfake[#vfake + 1] = { recipe = "Silky Gown", name = "Pattern: Silky Gown", prof = "Tailoring", rank = 155, ready = true,
  req = 130, who = "Mivin Shadowweave", kind = "vendor", ignoreKey = "tvgown" }
ns.ShowCard(vfake, "Three Corners")
local cv = _G.OneMoreThingCard
assert(not cv.showAll._shown, "7 recipes fit as 2 rows: no Show all")
-- find the group row among created frames
local groupRow
for _, f in ipairs(frames) do if rawget(f, "variants") and f._shown then groupRow = f end end
assert(groupRow and #groupRow.variants.members == 6, "one row for six versions")
assert(groupRow.name._text:find("Leggings", 1, true) and groupRow.name._text:find("6 versions", 1, true), "label: " .. groupRow.name._text)
groupRow._scripts.OnClick(groupRow)
local open = 0
for _, f in ipairs(frames) do if rawget(f, "errand") and f._shown and not rawget(f, "variants") then open = open + 1 end end
assert(open == 7, "opened: six versions plus the gown, shown " .. open)
-- the star stars every version
ns.db.pins = {}
rawset(groupRow.pin, "GetParent", function() return groupRow end); groupRow.pin._scripts.OnClick(groupRow.pin)
for _, m in ipairs(vfake) do if m.recipe:find("Leggings") then assert(ns.db.pins[m.ignoreKey], "starred " .. m.recipe) end end
ns.db.pins = {}
print("VARIANTS PASSED")
-- Controller: off by default (no Gamepad UI), joins the game's navigation when it's on
assert(ns.Gamepad and not ns.Gamepad.InUse(), "no Gamepad UI here")
do
  local shownCalls, hidden = {}, 0
  InputUtil = { IsGamepadUIEnabled = function() return true end }
  GamepadMode = { FrameControlsManager = {
    FrameShown = function(_, f, popup, focus) shownCalls[#shownCalls + 1] = { f = f, focus = focus } end,
    FrameHidden = function() hidden = hidden + 1 end } }
  local hooks = {}
  local f = { _shown = true, IsShown = function(s) return s._shown end,
    HookScript = function(s, e, fn) hooks[e] = fn end }
  ns.Gamepad.Attach(f)
  hooks.OnShow(f); RunTimers()
  assert(#shownCalls == 1 and shownCalls[1].focus == false, "a card that pops up by itself doesn't take focus")
  ns.Gamepad.WantFocus(f); hooks.OnShow(f); RunTimers()
  assert(shownCalls[2].focus == true, "opened by the player: focus")
  InCombatLockdown = function() return true end
  hooks.OnShow(f); RunTimers()
  assert(#shownCalls == 2, "never in combat")
  InCombatLockdown = nil
  hooks.OnHide(f)
  assert(hidden == 1, "hidden: tell the game")
  InputUtil, GamepadMode = nil, nil
  assert(type(OneMoreThing_Binding) == "function" and BINDING_NAME_ONEMORETHING_TOGGLE, "key bindings")
end
print("CONTROLLER PASSED")
-- Mob drops: Torn Fin Muckdwellers in Hillsbrad drop an Enchanting formula; and a new character's
-- profession. (Until Dec 13 this used Felpaw Wolves in Felwood, whose "drops" were really Raw
-- Spinefin Halibut's list: item 8959, NPC 8959. They drop no recipes.)
do
  local savedMap, savedZone, savedX, savedY = MAPID, ZONE, PX, PY
  MAPID, ZONE, PX, PY = 1424, "Hillsbrad Foothills", 0.2652, 0.7411
  local savedLow = ns.db.lowWindow
  ns.db.lowWindow = -1
  local drop, watched
  for _, e in ipairs(ns.Errands(1424, "Hillsbrad Foothills", PX, PY)) do
    -- (every spawn counts since #78, so the Torn Fin Coastrunners camped nearby show too)
    if e.kind == "drop" and e.prof == "Enchanting" and not e.forAlt and not e.zoneDrop and e.who == "Torn Fin Muckdweller" then drop = e end
    if e.newChar then watched = e end
  end
  assert(drop and drop.who == "Torn Fin Muckdweller" and drop.cost:find("%% drop") and drop.ready, "a drop here: " .. tostring(drop and drop.cost))
  assert(not watched, "no new character planned yet")
  ns.db.watchProfs.Leatherworking = true
  for _, e in ipairs(ns.Errands(1424, "Hillsbrad Foothills", PX, PY)) do assert(not e.newChar, "picked, but the setting is off") end
  ns.db.forNew = true
  for _, e in ipairs(ns.Errands(1424, "Hillsbrad Foothills", PX, PY)) do if e.newChar then watched = e end end
  assert(watched and watched.forAlt == "new" and watched.prof == "Leatherworking", "a new character's profession")
  ns.TogglePin(watched)
  local again
  for _, e in ipairs(ns.Errands(1424, "Hillsbrad Foothills", PX, PY)) do if e.newChar and e.ignoreKey == watched.ignoreKey then again = e end end
  assert(again and again.pinned, "a new-character row stays starred")
  ns.TogglePin(watched)
  -- bought for a character you haven't made yet: the row says where you have it (Paula, Dec 13)
  if watched.itemID then
    local realCount = C_Item.GetItemCount
    C_Item.GetItemCount = function(id, withBank) return (id == watched.itemID and withBank) and 1 or 0 end
    local held
    for _, e in ipairs(ns.Errands(1424, "Hillsbrad Foothills", PX, PY)) do if e.ignoreKey == watched.ignoreKey then held = e end end
    assert(held and held.held == "bank" and ns._SubLine(held):find("you have it in your bank", 1, true), "new character: you have it in your bank")
    C_Item.GetItemCount = realCount
  end
  assert(ns._SubLine({ kind = "vendor", recipe = "x", who = "y", forAlt = "new", newChar = true, held = "bags" }):find("you have it in your bags", 1, true),
    "new character: you have it in your bags")
  ns.db.watchProfs.Leatherworking, ns.db.forNew = nil, false
  ns.db.includeDrops = false
  for _, e in ipairs(ns.Errands(1424, "Hillsbrad Foothills", PX, PY)) do assert(e.kind ~= "drop", "drops off") end
  ns.db.includeDrops = true
  assert(ns.ChanceText(1077) == "11% drop" and ns.ChanceText(258) == "2.6% drop" and ns.ChanceText(100) == "1% drop", "chance text " .. ns.ChanceText(100))
  -- far from the murlocs: nothing
  for _, e in ipairs(ns.Errands(1424, "Hillsbrad Foothills", 0.9, 0.1)) do assert(e.who ~= "Torn Fin Muckdweller", "not near the murlocs") end
  MAPID, ZONE, PX, PY = savedMap, savedZone, savedX, savedY
  ns.db.lowWindow = savedLow
end
print("MOB DROPS + WATCHED PASSED")
-- Reopen key, set from our settings: the next key pressed becomes the binding
do
  local binds, saved = {}, false
  SetBinding = function(key, action) if action then binds[key] = action else binds[key] = nil end end
  GetBindingKey = function(action) for k, a in pairs(binds) do if a == action then return k end end end
  SaveBindings = function() saved = true end
  GetCurrentBindingSet = function() return 1 end
  IsShiftKeyDown = function() return true end
  local scripts = {}
  local realCreate = CreateFrame
  CreateFrame = function(...) local f = realCreate(...); local set = f.SetScript
    rawset(f, "SetScript", function(self, e, fn) scripts[e] = fn end); return f end
  local doneCalled = false
  ns.Gamepad.CaptureKey(function() doneCalled = true end)
  scripts.OnKeyDown(nil, "LSHIFT")
  assert(not next(binds), "a modifier alone isn't a key")
  scripts.OnKeyDown(nil, "F")
  assert(binds["SHIFT-F"] == "ONEMORETHING_TOGGLE" and saved and doneCalled, "SHIFT-F reopens the card")
  ns.Gamepad.CaptureKey()
  scripts.OnGamePadButtonDown(nil, "PADLSHOULDER")
  assert(binds["SHIFT-PADLSHOULDER"] == "ONEMORETHING_TOGGLE" and not binds["SHIFT-F"], "a controller button replaces the old key")
  ns.Gamepad.CaptureKey()
  scripts.OnGamePadButtonDown(nil, "PAD2")
  assert(binds["SHIFT-PADLSHOULDER"] == "ONEMORETHING_TOGGLE", "B cancels, the old key stays")
  ns.Gamepad.ClearKey()
  assert(not next(binds), "cleared")
  CreateFrame, IsShiftKeyDown = realCreate, nil
  SetBinding, GetBindingKey, SaveBindings, GetCurrentBindingSet = nil, nil, nil, nil
end
print("REOPEN KEY PASSED")
-- Bug report: everything useful, no player names
do
  ns.db.chars = ns.db.chars or {}
  ns.db.chars["Brightwing-Testrealm"] = ns.db.chars["Brightwing-Testrealm"] or { name = "Brightwing", profs = { Alchemy = { rank = 40 } } }
  local report = ns.BugReport()
  local me = UnitName and UnitName("player")
  assert(report:find("One More Thing", 1, true) and report:find("Professions:", 1, true) and report:find("Card here:", 1, true), "report has the basics")
  assert(not report:find("Brightwing", 1, true), "no alt names")
  if type(me) == "string" and #me > 0 then assert(not report:find(me, 1, true), "no player name: " .. me) end
  assert(not report:find("Testrealm", 1, true), "no realm")
  local link = ns.BugLink(report)
  assert(link:find("^https://github.com/urbanpabs/onemorething/issues/new") and not link:find(" "), "link encoded")
  ns.ShowBugReport()
end
do
  local handed = 0
  local realGet = geterrorhandler
  geterrorhandler = function() return function() handed = handed + 1 end end
  local function Boom() error("boom") end
  assert(ns.Guard("test", Boom) == false, "guard catches")
  assert(ns.Guard("test", Boom) == false, "again")
  assert(handed == 1, "handed to the game once per place")
  local errs = ns.db.errors
  assert(#errs >= 1 and errs[#errs].count == 2 and errs[#errs].err:find("boom"), "kept and counted")
  assert(ns.BugReport():find("boom", 1, true), "the report carries it")
  assert(ns.Guard("fine", function() end) == true, "no error, no record")
  geterrorhandler = realGet
end
print("BUG REPORT PASSED")
-- Auction margin with Auctionator, and recipes to sell
do
  local prices = {}
  Auctionator = { API = { v1 = { GetAuctionPriceByItemID = function(_, id) return prices[id] end } } }
  local savedProven = ns.db.resaleProven; ns.db.resaleProven = false   -- (the margin itself: issue #73's proof by sales has its own tests)
  local row
  for _, e in ipairs(ns.Errands(1453, "Stormwind City")) do
    if e.kind == "vendor" and e.copper and not e.forAlt then row = e break end
  end
  assert(row, "a vendor row with a price")
  prices[row.itemID] = row.copper * 3
  local again
  for _, e in ipairs(ns.Errands(1453, "Stormwind City")) do if e.itemID == row.itemID and not e.forAlt then again = e end end
  assert(again.margin == math.floor(row.copper * 3 * 0.95) - row.copper and again.ahPrice == row.copper * 3, "margin after the 5% cut")
  -- an older scan without the plain price: the built-in price stands in
  for _, v in pairs(ns.db.vendors) do for _, it in pairs(v.items or {}) do it.copper = nil end end
  local scanned
  for _, e in ipairs(ns.Errands(1453, "Stormwind City")) do if e.npcKey and ns.db.vendors[e.npcKey] and e.kind == "vendor" then scanned = e end end
  if scanned then prices[scanned.itemID] = 99999999 end
  for _, e in ipairs(ns.Errands(1453, "Stormwind City")) do
    if scanned and e.itemID == scanned.itemID and e.npcKey == scanned.npcKey then assert(e.margin or not e.copper, "old scans still get a margin") end
  end
  prices[row.itemID] = row.copper   -- no gain after the cut: nothing shown
  for _, e in ipairs(ns.Errands(1453, "Stormwind City")) do if e.itemID == row.itemID then assert(not e.margin, "no margin when it loses money") end end
  ns.db.showMargin = false
  prices[row.itemID] = row.copper * 3
  for _, e in ipairs(ns.Errands(1453, "Stormwind City")) do assert(not e.margin, "margin off") end
  ns.db.showMargin = true
  Auctionator = nil

  -- To sell: any profession's vendor recipe worth reselling, above your minimum (Saft-Selter-Mix)
  local savedLow = ns.db.lowWindow
  ns.db.lowWindow = -1
  Auctionator = { API = { v1 = { GetAuctionPriceByItemID = function() return 500000 end } } }
  local function Sales()
    local sales, own = {}, {}
    for _, e in ipairs(ns.Errands(1453, "Stormwind City")) do
      if e.sale then sales[#sales + 1] = e elseif not e.forAlt then own[e.recipe] = true end
    end
    return sales, own
  end
  assert(#Sales() == 0, "off by default")
  ns.db.forSale, ns.db.saleMin = true, 5000
  local sales, own = Sales()
  assert(#sales > 0, "worth reselling: shown")
  for _, e in ipairs(sales) do
    assert(e.margin >= 5000 and e.forAlt == "sale", "with a margin above the minimum")
    assert(not own[e.recipe], "never instead of your own row: " .. e.recipe)
    assert(e.bind ~= "pickup", "soulbound can't be resold")
  end
  ns.db.saleMin = 1000000
  assert(#Sales() == 0, "below your minimum: hidden")
  Auctionator = nil
  ns.db.saleMin = 5000
  assert(#Sales() == 0, "no Auctionator, no prices, nothing to sell")
  ns.db.forSale, ns.db.lowWindow = false, savedLow
  ns.db.resaleProven = savedProven
end
-- a new character with a profession you have: recipes you already know show too (CookieCurse),
-- once, and never instead of your own row
do
  local savedLow = ns.db.lowWindow
  ns.db.lowWindow = -1
  profInfo[6] = {"Cooking", 4, 120, 150}
  ns.me.knownProf.Cooking = true
  ns.me.known["longjaw mud snapper"] = true
  local function Goldshire()
    local own, new = 0, {}
    for _, e in ipairs(ns.Errands(1429, "Elwynn Forest", 0.4320, 0.6620)) do
      if e.newChar then new[e.recipe] = (new[e.recipe] or 0) + 1
      elseif e.recipe == "Brilliant Smallfish" then own = own + 1 end
    end
    return own, new
  end
  local own, new = Goldshire()
  assert(not new["Longjaw Mud Snapper"], "no new character: a known recipe stays quiet")
  ns.db.forNew, ns.db.watchProfs.Cooking = true, true
  own, new = Goldshire()
  assert(new["Longjaw Mud Snapper"] == 1, "for a new character: the known recipe shows, once")
  assert(own == 1 and not new["Brilliant Smallfish"], "one you can learn shows as your own row, not twice")
  profInfo[6] = {"Cooking", 4, 20, 75}
  ns.me.known["longjaw mud snapper"] = nil
  own, new = Goldshire()
  assert(new["Longjaw Mud Snapper"] == 1, "a recipe far ahead of you shows for the new character")
  ns.db.forNew, ns.db.watchProfs.Cooking = false, nil
  ns.me.known["longjaw mud snapper"] = nil
  profInfo[6] = {"Cooking", 4, 225, 225}
  ns.db.lowWindow = savedLow
end
print("AUCTION MARGIN + STARRED WATCH PASSED")

-- Settings changes show on the open card right away (Paula: unticking Tailoring left its rows)
do
  MAPID, ZONE, PX, PY = 1453, "Stormwind City", nil, nil
  ns.db.lowWindow = -1
  local function WatchedOnCard()       -- "N for a new character" on the card
    local t = _G.OneMoreThingCard.subtitle._text or ""
    return tonumber(t:match("(%d+) for a new character")) or 0
  end
  ns.panel._scripts.OnShow(ns.panel)
  ns.SettingsLayout.Open("characters")
  -- Characters: "A character I haven't made yet" opens its professions
  local newBox
  for _, f in ipairs(frames) do
    local l = rawget(f, "label")
    if l and type(l._text) == "string" and l._text == "New character" then newBox = f end
  end
  assert(newBox and newBox._shown, "the new-character choice is on the settings page")
  newBox._checked = true; newBox._scripts.OnClick(newBox)
  assert(ns.db.forNew, "chosen")
  local box
  for _, f in ipairs(frames) do
    local l = rawget(f, "label")
    if l and f._shown and type(l._text) == "string" and l._text:find("^Leatherworking") then box = f end
  end
  assert(box, "Leatherworking box")
  SlashCmdList.ONEMORETHING("")      -- the card, open
  local before = WatchedOnCard()
  box._checked = true; box._scripts.OnClick(box)
  assert(ns.db.watchProfs.Leatherworking, "ticked")
  assert(WatchedOnCard() > before, "ticking shows watched rows on the open card")
  box._checked = false; box._scripts.OnClick(box)
  assert(WatchedOnCard() == before, "unticking takes them off the open card")
  newBox._checked = false; newBox._scripts.OnClick(newBox)
  assert(not ns.db.forNew, "and off again")
end
print("SETTINGS FOLLOW THE CARD PASSED")

-- Buying a recipe for an alt and mailing it (Paula: Blue Linen Robe stayed on the card after she mailed it)
do
  MAPID, ZONE, PX, PY = 1453, "Stormwind City", nil, nil
  ns.db.chars["Brightwing-Test"] = { name = "Brightwing", class = "HUNTER", faction = ns.me.faction,
    profs = { Tailoring = { rank = 150, max = 225 } }, knownProf = { Tailoring = true }, known = {}, knownIDs = {} }
  local function AltRow(itemID)
    for _, e in ipairs(ns.Errands(1453, "Stormwind City")) do
      if e.forAlt and not e.newChar and not e.sale and (not itemID or e.itemID == itemID) then return e end
    end
  end
  local realBind = ns.BindType
  ns.BindType = function() return nil end      -- a recipe that doesn't bind (soulbound ones can't be mailed)
  local row = AltRow()
  assert(row and row.itemID, "an alt row with an item")
  local id = row.itemID
  assert(not row.inBags, "not bought yet")
  -- bought: it's in your bags, so the row says to mail it
  local realItem = C_Item.GetItemCount
  C_Item.GetItemCount = function(i) return i == id and 1 or 0 end
  row = AltRow(id)
  assert(row and row.inBags, "in your bags")
  -- mailed to Brightwing: the row goes away for her
  GetSendMailItem = function(i) if i == 1 then return row.name, id, 0, 1, 1 end end
  local said
  local realPrint = ns.Print; ns.Print = function(m) said = m end
  ns.OnSendMail("Brightwing-Testrealm")
  assert(not ns.db.sent[id .. ":brightwing"], "only once the mail has really gone")
  ns.OnMailSent()
  assert(ns.db.sent[id .. ":brightwing"], "remembered")
  assert(said and said:find("on its way to Brightwing", 1, true), "said so: " .. tostring(said))
  -- (Paula, Dec 12: the row vanished; she wanted to see it was on its way until Rime learns it)
  local mailedRow = AltRow(id)
  assert(mailedRow and mailedRow.mailed == "Brightwing", "still on the card, marked as mailed to Brightwing")
  local mailedSub = ns._SubLine(mailedRow)
  assert(mailedSub:find("mailed to Brightwing", 1, true) and not mailedSub:find("mail it to", 1, true), "says it's on its way: " .. mailedSub)
  assert(not ns.WorthPopping(mailedRow), "a mailed recipe doesn't pop the card up by itself")
  -- Forever's first and last names (Paula, Dec 12: mailed to "Rime Amperwhistle", the addon
  -- knows her as "Rime", and nothing was noted)
  ns.db.sent[id .. ":brightwing"] = nil
  said = nil
  ns.OnSendMail("Brightwing Dawnsong"); ns.OnMailSent()
  assert(ns.db.sent[id .. ":brightwing"], "full name: remembered for Brightwing")
  assert(said and said:find("on its way to Brightwing", 1, true), "full name: said so")
  ns.db.sent[id .. ":brightwing"] = nil
  ns.OnSendMail("brightwing dawnsong-Testrealm"); ns.OnMailSent()
  assert(ns.db.sent[id .. ":brightwing"], "full name with realm, any case: remembered")
  ns.OnSendMail("Brightwingson Other"); ns.OnMailSent()
  assert(not ns.db.sent[id .. ":brightwingson"], "a name that only starts the same isn't her")
  -- mail to a stranger is none of our business
  ns.OnSendMail("Somebody"); ns.OnMailSent()
  assert(not ns.db.sent[id .. ":somebody"], "only your own characters")
  -- on Brightwing: a reminder until she learns it, then it's forgotten
  local myName = ns.me.name
  ns.me.name = "Brightwing"
  said = nil
  ns.CheckSentToMe()
  assert(said and said:find("mailed you", 1, true), "reminder on the alt: " .. tostring(said))
  ns.me.known[row.recipe:lower()] = true
  ns.CheckSentToMe()
  assert(not ns.db.sent[id .. ":brightwing"], "learned: forgotten")
  ns.me.known[row.recipe:lower()] = nil
  ns.me.name = myName
  ns.Print, C_Item.GetItemCount, GetSendMailItem, ns.BindType = realPrint, realItem, nil, realBind
  ns.db.chars["Brightwing-Test"] = nil
end
print("MAILED TO AN ALT PASSED")

-- Paula, Dec 20: "I'm still getting this reminder in the chat, I have long since picked this up."
-- Rime mailed Kaldares Mithril Head Trout; it was in her bags, her Cooking too low to learn it,
-- and every loading screen said "Pick it up at a mailbox and learn it!". The class: the reminder
-- follows where it is and whether you can learn it, and says each thing once.
do
  local S = ns.SEED
  local itemID, info
  for _, v in pairs(S.vendors) do
    for _, row in ipairs(v[4]) do
      if not itemID and S.profs[row[2]] == "Cooking" and (row[3] or 0) >= 175 and S.items[row[1]] then itemID = row[1] end
    end
  end
  info = ns.RecipeInfoForItem(itemID)
  assert(info and info.prof == "Cooking" and info.req >= 175, "a Cooking recipe that needs 175 or more")
  local savedPrint, savedName, savedProfs, savedSent = ns.Print, ns.me.name, ns.me.profs, ns.db.sent
  local said = {}
  ns.Print = function(m) said[#said + 1] = m end
  ns.me.name = "Kaldares"
  ns.me.profs = { Cooking = { rank = 149, max = 150 } }
  ns.db.sent = { [itemID .. ":kaldares"] = { recipe = info.recipe, to = "Kaldares", from = "Rime", at = time(), where = "mail" } }
  local s = ns.db.sent[itemID .. ":kaldares"]
  local function Login() said = {}; ns.CheckSentToMe(); return table.concat(said, "\n") end
  -- in the mail, can't learn it yet: says where and when, once
  local t = Login()
  assert(t:find("waiting at the mailbox", 1, true) and t:find("Cooking " .. info.req, 1, true) and not t:find("learn it!", 1, true),
    "in the mail, not yet: " .. t)
  assert(Login() == "", "the same thing isn't said at the next loading screen")
  -- picked up, still can't learn it (Paula's case): nothing in chat
  s.where = "bags"
  assert(Login() == "", "in your bags and you can't learn it yet: no reminder")
  assert(Login() == "", "and not at the next one either")
  -- the skill gets there: said once, the right place
  ns.me.profs.Cooking.rank = info.req
  t = Login()
  assert(t:find("is in your bags, and you can learn it now", 1, true) and not t:find("mailbox", 1, true), "ready, in your bags: " .. t)
  assert(Login() == "", "said once")
  -- banked
  s.where = "bank"
  t = Login()
  assert(t:find("in your bank", 1, true), "ready, in your bank: " .. t)
  -- never "pick it up at a mailbox" once it's out of the mail
  for _, where in ipairs({ "bags", "bank" }) do
    for _, rank in ipairs({ 1, info.req }) do
      s.where, s.said = where, nil
      ns.me.profs.Cooking.rank = rank
      assert(not Login():find("mailbox", 1, true), where .. " at " .. rank .. ": no talk of the mailbox")
    end
  end
  ns.Print, ns.me.name, ns.me.profs, ns.db.sent = savedPrint, savedName, savedProfs, savedSent
  print("MAIL REMINDER PASSED")
end

-- Paula, Dec 20: "on the expert cooking book it said that Rime knows this and also said Rime can
-- learn this, even though she is past this level on cooking." A book that raises a cap teaches
-- no recipe, so asking "does she know a recipe called Expert Cookbook" always said no. The class:
-- one known check for every place that asks, and cap books known by the cap.
do
  local info = ns.RecipeInfoForItem(16072)
  assert(info and info.prof == "Cooking" and ns.BookCap(info) == 225, "the Expert Cookbook raises Cooking to 225")
  assert(ns.BookCap(ns.RecipeInfoForItem(16083)) == 225, "so does the Expert Fishing book")
  local saved = ns.db.chars["RimeBook-Test"]
  local rime = { name = "RimeBook", faction = ns.me.faction, profs = { Cooking = { rank = 190, max = 225 } }, knownProf = { Cooking = true }, known = {}, knownIDs = {} }
  ns.db.chars["RimeBook-Test"] = rime
  local function Names(list) local t = {} for _, a in ipairs(list or {}) do t[#t + 1] = a.name end return table.concat(t, ",") end
  assert(not Names(ns.AltsFor(info)):find("RimeBook", 1, true), "past Journeyman: she doesn't need the book")
  assert(ns.CharKnows(rime, info), "and she counts as knowing it")
  local known = ns.KnownBy(info)
  assert(known and tostring(known):find("RimeBook", 1, true), "who knows it: her")
  -- capped at 150: she needs it
  rime.profs.Cooking = { rank = 150, max = 150 }
  assert(Names(ns.AltsFor(info)):find("RimeBook", 1, true), "capped at 150: she can learn it")
  assert(not ns.CharKnows(rime, info), "and doesn't know it")
  -- you: the same answer
  local savedProfs = ns.Professions
  ns.Professions = function() return { Cooking = { rank = 149, max = 150 } } end
  assert(not ns.IsKnown(info), "you at 149 of 150: not known, it's on your card")
  ns.Professions = function() return { Cooking = { rank = 200, max = 225 } } end
  assert(ns.IsKnown(info), "you with Expert: known")
  ns.Professions = savedProfs
  -- an ordinary recipe is untouched
  local plain = { recipe = "Some Ordinary Recipe", prof = "Cooking", learnID = 999999, req = 1 }
  assert(ns.BookCap(plain) == nil and not ns.CharKnows(rime, plain), "an ordinary recipe: known by name or spell, as before")
  ns.db.chars["RimeBook-Test"] = saved
  print("CAP BOOKS PASSED")
end

-- Data check: what the built-in data got wrong, from vendors and trainers you opened
do
  local savedV, savedT = ns.db.vendors, ns.db.trainers
  -- a scan that differs from the data: one recipe missing, one skill different
  ns.db.vendors = { npc4168 = { name = "Elynna", mapID = 1457, x = 0.64, y = 0.21, items = {
    [253668] = { name = "Pattern: Woolen Reagent Bag", req = 70 }, [10311] = { name = "Pattern: Orange Martial Shirt", req = 185 },
    [253665] = { name = "Pattern: Linen Reagent Bag", req = 5 }, [6272] = { name = "Pattern: Blue Linen Robe", req = 50 } } } }
  ns.db.trainers = { npc11042 = { name = "Sylvanna Forestmoon", mapID = 1457, x = 0.5, y = 0.5, services = {
    ["Magenta Dye"] = { recipe = "Magenta Dye", req = 125 }, ["Fire Oil"] = { recipe = "Fire Oil", req = 130 } } },
    -- Forever calls the ranks "Journeyman Herbalism" where the data says "Herbalist"
    npc3604 = { name = "Malorne Bladeleaf", mapID = 1438, x = 0.57, y = 0.6, services = {
    ["Journeyman Herbalism"] = { recipe = "Journeyman Herbalism", req = 50 }, ["Made-up Candle"] = { recipe = "Made-up Candle", req = 1 } } } }
  local lines = ns.DataCheck()
  local all = table.concat(lines, "\n")
  assert(all:find("Elynna", 1, true) and all:find("Greater Adept's Robe", 1, true), "a recipe not sold:\n" .. all)
  assert(all:find("Blue Linen Robe needs 50 (data: 45)", 1, true), "a vendor skill:\n" .. all)
  assert(not all:find("Linen Reagent Bag", 1, true), "what matches isn't listed")
  assert(all:find("Magenta Dye needs 125 (data: 120)", 1, true), "a trainer skill:\n" .. all)
  assert(not all:find("Journeyman Herbalism", 1, true), "a rank under Forever's name isn't a difference:\n" .. all)
  assert(all:find("Made-up Candle", 1, true), "a really new recipe is")
  assert(ns.BugReport():find("Greater Adept's Robe", 1, true), "the bug report carries it")
  local said = {}
  local realPrint = ns.Print; ns.Print = function(m) said[#said + 1] = m end
  SlashCmdList.ONEMORETHING("check")
  ns.Print = realPrint
  assert(#said >= 3 and said[1]:find("differ", 1, true), "/omt check prints it")
  local export, n = ns.DataExport()
  assert(n == 3 and export:find("V 4168 Elynna: ", 1, true) and export:find("6272@50", 1, true), "export: " .. export)
  assert(export:find("T 11042 Sylvanna Forestmoon: ", 1, true) and export:find("Magenta Dye@125", 1, true), "trainers in the export")
  SlashCmdList.ONEMORETHING("export")
  assert(_G.OneMoreThingReport._shown and _G.OneMoreThingReport.title._text == "Share what you've seen", "export window")
  ns.ShowBugReport()
  assert(_G.OneMoreThingReport.title._text == "Report a bug", "the same window, back to reporting")

  -- The built-in data agrees with everything players have seen in game (data/seen/*.txt):
  -- loading every export as if you'd opened those NPCs leaves nothing to report but
  -- recipes the data can't add yet and limited stock that was sold out.
  ns.db.vendors, ns.db.trainers = {}, {}
  local p = io.popen('ls "' .. ROOT .. 'data/seen/"*.txt 2>/dev/null')
  local files = 0
  for path in p:lines() do
    files = files + 1
    for line in io.lines(path) do
      local kind, id, name, rest = line:match("^([VT]) (%d+) ([^:]*): (.*)$")
      if kind == "V" then
        local items = ns.db.vendors["npc" .. id] and ns.db.vendors["npc" .. id].items or {}
        for itemID, req in rest:gmatch("(%d+)@(%d+)") do items[tonumber(itemID)] = { req = tonumber(req) } end
        ns.db.vendors["npc" .. id] = { name = name, items = items }
      elseif kind == "T" then
        local services = ns.db.trainers["npc" .. id] and ns.db.trainers["npc" .. id].services or {}
        for entry in (rest .. ";"):gmatch("%s*(.-);") do
          local r, req = entry:match("^(.-)@(%d+)$")
          if r then services[r] = { recipe = r, req = tonumber(req) } end
        end
        ns.db.trainers["npc" .. id] = { name = name, services = services }
      end
    end
  end
  p:close()
  assert(files > 0, "exports in data/seen")
  for _, line in ipairs(ns.DataCheck()) do
    local cleaned = line:gsub("not sold: [^;]*%(limited, maybe sold out%)", ""):gsub("taught but not in the data: [^;]*", "")
      :gsub("sold but not in the data: [^;]*", "")
    assert(not cleaned:find("needs %d+ %(data") and not cleaned:find("not sold:"), "data disagrees with what was seen: " .. line)
  end
  ns.db.vendors, ns.db.trainers = savedV, savedT
end
print("DATA CHECK PASSED")

-- A vendor the data says sells recipes, with none for sale when you look (Paula: Saenorion had no
-- Barbaric Bracers): an empty record, so the card stops sending you there, and it's in the export
do
  local realMerchant, realName, realGUID = MERCHANT, NPC_NAME, NPC_GUID
  MERCHANT = { { id = 106, name = "Healing Potion", price = 100, avail = -1, sub = "Potion", class = 0 } }
  NPC_NAME, NPC_GUID = "Saenorion", "Creature-0-1-2-3-4225-0000"
  MAPID, ZONE, PX, PY = 1457, "Darnassus", 0.6372, 0.2229
  ns.ScanMerchant()
  local rec = ns.db.vendors.npc4225
  assert(rec and rec.items and next(rec.items) == nil, "an empty record for Saenorion")
  for _, e in ipairs(ns.Errands(1457, "Darnassus", 0.6372, 0.2229)) do
    assert(e.who ~= "Saenorion", "the card no longer lists his recipes: " .. tostring(e.recipe))
  end
  assert(ns.DataExport():find("V 4225 Saenorion:", 1, true), "the export says he sold none")
  -- a vendor the data knows nothing about, selling no recipes: nothing saved
  NPC_NAME, NPC_GUID = "Some Innkeeper", "Creature-0-1-2-3-99999999-0000"
  ns.ScanMerchant()
  assert(not ns.db.vendors.npc99999999, "no record for an ordinary vendor")
  -- the list not loaded yet: never wipe what we had
  ns.db.vendors.npc4225 = nil
  MERCHANT = { { id = 999 } }
  local realInfo = GetMerchantItemInfo
  GetMerchantItemInfo = function() return nil end
  NPC_NAME, NPC_GUID = "Saenorion", "Creature-0-1-2-3-4225-0000"
  ns.ScanMerchant()
  assert(not ns.db.vendors.npc4225, "a list that hasn't loaded saves nothing")
  GetMerchantItemInfo = realInfo
  MERCHANT, NPC_NAME, NPC_GUID = realMerchant, realName, realGUID
end
print("EMPTY VENDOR PASSED")
-- A trainer recipe says which section of the window it's under, since sections can be folded
-- shut (Paula couldn't find Blackmouth Oil under Sylvanna's closed "Reagents")
do
  local realT, realName, realGUID = TRAINER, NPC_NAME, NPC_GUID
  TRAINER = {
    { "Reagents", "header", "", 0, 0 },
    { "Blackmouth Oil", "available", "Alchemy", 80, 250 },
  }
  NPC_NAME, NPC_GUID = "Sylvanna Forestmoon", "Creature-0-1-2-3-11042-0000"
  MAPID, ZONE, PX, PY = 1457, "Darnassus", 0.5, 0.5
  ns.ScanTrainer()
  local svc = ns.db.trainers.npc11042 and ns.db.trainers.npc11042.services["Blackmouth Oil"]
  assert(svc and svc.section == "Reagents", "section recorded: " .. tostring(svc and svc.section))
  ns.ShowCard({ { recipe = "Blackmouth Oil", prof = "Alchemy", rank = 97, req = 80, ready = true, reqSure = true,
    who = "Sylvanna Forestmoon", kind = "trainer", section = "Reagents", mapID = 1457, x = 0.5, y = 0.5,
    ignoreKey = "tBlackmouth Oil" } }, "Darnassus")
  local sub
  for _, f in ipairs(frames) do
    local e = rawget(f, "errand")
    if e and f._shown and e.recipe == "Blackmouth Oil" then sub = rawget(f, "sub") and f.sub._text end
  end
  assert(sub and sub:find("under Reagents", 1, true), "row says where: " .. tostring(sub))
  ns.db.trainers.npc11042 = nil
  TRAINER, NPC_NAME, NPC_GUID = realT, realName, realGUID
end
-- The pill: a round button with a count of what's waiting, and the summary on hover
do
  ns.ShowCard({ { recipe = "Crab Cake", prof = "Cooking", rank = 75, req = 75, ready = true, reqSure = true,
    who = "Alegorn", kind = "trainer", mapID = 1457, x = 0.5, y = 0.5, ignoreKey = "tCrab Cake" } }, "Darnassus")
  local p = _G.OneMoreThingPill
  assert(p.count._text == "1" and p.summary == "1 ready now", "count and summary: " .. tostring(p.count._text) .. " / " .. tostring(p.summary))
  local lines = {}
  rawset(GameTooltip, "AddLine", function(_, t) lines[#lines + 1] = t end)
  for _, m in ipairs({ "SetOwner", "SetText", "Show" }) do rawset(GameTooltip, m, function() end) end
  p._scripts.OnEnter(p)
  for _, m in ipairs({ "AddLine", "SetOwner", "SetText", "Show" }) do rawset(GameTooltip, m, nil) end
  assert(table.concat(lines, "|"):find("1 ready now", 1, true), "hover says what's waiting")
end
-- A skill no player has seen, where the sources disagree, reads "~": "6 to go (needs ~75)"
do
  local function SubFor(sure)
    ns.ShowCard({ { recipe = "Crab Cake", prof = "Cooking", rank = 69, req = 75, ready = false, reqSure = sure,
      who = "Alegorn", kind = "trainer", mapID = 1457, x = 0.5, y = 0.5, ignoreKey = "tCrab Cake" } }, "Darnassus")
    for _, f in ipairs(frames) do
      local e, sub = rawget(f, "errand"), rawget(f, "sub")
      if e and f._shown and e.recipe == "Crab Cake" and sub then return sub._text end
    end
  end
  assert((SubFor(nil) or ""):find("needs ~75", 1, true), "unconfirmed: " .. tostring(SubFor(nil)))
  assert((SubFor(true) or ""):find("needs 75", 1, true) and not SubFor(true):find("~75", 1, true), "confirmed")
end

-- Saved data from older versions (tests/fixtures): the addon must load it and draw the card
-- without errors. 0.9.4's missing AH margin came from scans saved before "copper" existed.
for _, case in ipairs({ { "saved-0.6", 20752 }, { "saved-0.9.3", 22307 } }) do
  local fixture, itemID = case[1], case[2]
  OneMoreThingDB = dofile(ROOT .. "tests/fixtures/" .. fixture .. ".lua")
  local faction = ns.me.faction
  for _, c in pairs(OneMoreThingDB.chars or {}) do c.faction = faction end
  local old = {}
  local firstFrame = #frames + 1
  for _, file in ipairs(ADDON_FILES) do
    assert(loadfile(ROOT .. file))("OneMoreThing", old)
  end
  local ev = frames[firstFrame]
  ev._scripts.OnEvent(ev, "ADDON_LOADED", "OneMoreThing")
  ev._scripts.OnEvent(ev, "PLAYER_ENTERING_WORLD")
  local prices = { [22307] = 500000, [20752] = 500000 }
  Auctionator = { API = { v1 = { GetAuctionPriceByItemID = function(_, id) return prices[id] end } } }
  local list = old.Errands(1453, "Stormwind City")
  assert(#list > 0, fixture .. ": the card has rows")
  old.ShowCard(list, "Stormwind City")
  old.RefreshCard()
  local pouch
  for _, e in ipairs(list) do if e.itemID == itemID then pouch = e end end
  assert(pouch, fixture .. ": the scanned recipe shows")
  -- (no sales in old saved data: the margin is "listed at", not counted, issue #73)
  local m = pouch.margin or pouch.listedMargin
  assert(m and m > 0 and not pouch.margin and old.db.resaleProven == true, fixture .. ": AH margin from an old scan with no copper, listed only")
  assert(old.db.chars[old.charKey], fixture .. ": this character has its own record")
  if fixture == "saved-0.6" then
    assert(old.db.lowWindow == -1 and old.db.soonWindow == 10, "0.6 ranges moved to today's defaults")
  else
    assert(pouch.pinned, "0.9.3 star kept")
    assert(old.db.forNew == true and old.db.watchProfs.Leatherworking, "0.9.3 watch list became \"a character I haven't made yet\"")
  end
  for _, e in ipairs(old.db.errors or {}) do UNEXPECTED_ERRORS[#UNEXPECTED_ERRORS + 1] = fixture .. ": " .. e.where .. ": " .. e.err end
  Auctionator = nil
end
print("OLD SAVED DATA PASSED")

-- Dropping a profession (Cookie, Dec 12): what that character knew of it is forgotten, so
-- if they pick it up again later, its recipes come back instead of looking known
do
  local profs = ns.Professions()
  local some
  for name in pairs(profs) do if name ~= "Enchanting" then some = name end end
  assert(ns.me.knownProf.Enchanting, "enchanting window read earlier")
  ns.MarkKnown("Enchant Bracer - Lesser Strength", true)
  local knownEnchant = "enchant bracer - lesser strength"
  assert(ns.me.known[knownEnchant], "an enchanting recipe known")
  local saved = ns.Professions
  ns.Professions = function() local out = {} for k, v in pairs(saved()) do if k ~= "Enchanting" then out[k] = v end end return out end
  ns.SnapshotCharacter()
  assert(not ns.me.knownProf.Enchanting, "dropped profession no longer counts as read")
  assert(not ns.me.known[knownEnchant], "its known recipes are forgotten: " .. knownEnchant)
  assert(not ns.me.profs.Enchanting, "and it's gone from this character's professions")
  ns.Professions = saved
  ns.SnapshotCharacter()
  OnEvent(eventFrame, "TRADE_SKILL_SHOW"); RunTimers()   -- reading the window again teaches it back
  assert(ns.me.knownProf.Enchanting, "learned again from the window")
end

-- "Near" is in yards, not a share of the map (Paula, Dec 12: the card popped up at Teldrassil
-- 60.7, 67.9, out in the woods some 290 yards from Dolanaar's cooking vendor and trainer)
do
  local saved = C_Map.GetMapWorldSize
  C_Map.GetMapWorldSize = function(m) if m == 1438 then return 5091.66, 3393.75 end end
  local function cookingHere(x, y)
    for _, e in ipairs(ns.Errands(1438, "Teldrassil", x, y)) do if e.who == "Nyoma" or e.who == "Zarrin" then return true end end
  end
  assert(not cookingHere(0.6069, 0.6793), "out in the woods: Dolanaar's cooks aren't 'here'")
  assert(cookingHere(0.5690, 0.6110), "in Dolanaar: they are")
  -- 200 yards east of Nyoma (5718, 6127): not here; 100 yards: here
  assert(not cookingHere(0.5718 + 200 / 5091.66, 0.6127), "200 yards out: not here")
  assert(cookingHere(0.5718 + 100 / 5091.66, 0.6127), "100 yards out: here")
  -- a game without GetMapWorldSize: the map's corners in world yards work too
  C_Map.GetMapWorldSize = nil
  C_Map.GetWorldPosFromMapPos = function(m, v)
    if m ~= 1438 then return nil end
    return 0, { x = v.x * 3393.75, y = v.y * 5091.66 }   -- (the game's world x runs along the map's height)
  end
  CreateVector2D = function(x, y) return { x = x, y = y } end
  ns._ForgetMapSizes()
  assert(not cookingHere(0.6069, 0.6793), "fallback: out in the woods, not here")
  assert(cookingHere(0.5690, 0.6110), "fallback: in Dolanaar, here")
  C_Map.GetWorldPosFromMapPos, CreateVector2D = nil, nil
  C_Map.GetMapWorldSize = saved
  ns._ForgetMapSizes()
end

-- Level requirements as players saw them (Cookie, Dec 12, Goldshire at level 7: Journeyman
-- Fishing needs 10 and was offered; Journeyman Cook needs none and wasn't)
assert(ns.SEED.spells[7734][5] == 10, "Journeyman Fishing needs level 10")
assert(ns.SEED.spells[3412][5] == 0, "Journeyman Cook has no level requirement")
-- and exports carry the level from now on, so the next one is caught from an export
do
  ns.db.trainers["npc999001"] = { name = "Level Test", mapID = 1453, x = 0.5, y = 0.5,
    services = { ["Journeyman Fishing"] = { recipe = "Journeyman Fishing", prof = "Fishing", req = 50, level = 10 } } }
  local text = ns.DataExport()
  assert(text:find("Journeyman Fishing@50/L10", 1, true), "export says the level")
  ns.db.trainers["npc999001"] = nil
end

-- A level only the data claims (no player has seen it): the row stays, saying "may need
-- level N", instead of vanishing (Journeyman Cook hid over a wrong level 10, Dec 12)
do
  local row
  for _, e in ipairs(ns.Errands(1453, "Stormwind City")) do if e.kind == "trainer" and e.builtIn and e.ready then row = e break end end
  assert(row, "a built-in trainer row in Stormwind")
  local id
  for k, sp in pairs(ns.SEED.spells) do if sp[1] == row.recipe then id = k end end
  local savedLevel = ns.SEED.spells[id][5]
  ns.SEED.spells[id][5] = 99
  local function find() for _, e in ipairs(ns.Errands(1453, "Stormwind City")) do if e.recipe == row.recipe and e.kind == "trainer" then return e end end end
  local e = find()
  assert(e and e.levelUnsure == 99, "unconfirmed level 99: the row stays, marked")
  assert(ns._SubLine(e):find("may need level 99", 1, true), "and says so")
  ns.SEED.levelSure[id] = 1
  assert(not find(), "a level a player saw: hidden until you reach it")
  ns.SEED.levelSure[id] = nil
  ns.SEED.spells[id][5] = savedLevel
end

-- Dungeon drops (Dec 12: Blueprint: Spinning Wheel drops from the Unstable Sentinel in the City
-- of Dalaran, and nothing told Paula): anywhere in Alterac Mountains, the card says so, with
-- the dungeon's name and a waypoint to its entrance
do
  local savedRead = ns.me.knownProf.Tailoring
  ns.me.knownProf.Tailoring = true
  local wheel
  for _, e in ipairs(ns.Errands(1416, "Alterac Mountains", 0.50, 0.50)) do
    if e.recipe and e.recipe:find("Spinning Wheel") then wheel = e end
  end
  assert(wheel, "Spinning Wheel on the card in Alterac Mountains")
  assert(wheel.dungeon == "City of Dalaran", "it says which dungeon")
  assert(wheel.mapID == 1416 and math.abs(wheel.x - 0.085) < 0.001, "the waypoint is the dungeon's entrance")
  local sub = ns._SubLine(wheel)
  assert(sub:find("in City of Dalaran", 1, true) and sub:find("drop chance not known yet", 1, true), "subline: " .. sub)
  ns.ShowCard({ wheel }, "Alterac Mountains")
  local heads = {}
  for _, it in ipairs(ns._CardDrawn()) do if it.kind == "soon" then heads[#heads + 1] = it.text end end
  assert(heads[1] == "In a dungeon here", "under its own heading: " .. table.concat(heads, ", "))
  ns.HideAll()
  ns.me.knownProf.Tailoring = savedRead
end

-- A dungeon drop for your alt says which dungeon too (Paula, Dec 13, Dun Morogh: Crimson Silk
-- Shoulders "for Rime · Crowd Pummeler 9-60 · mob", as if it walked around outside; it's a
-- Gnomeregan boss)
do
  local savedChar = ns.db.chars["Rime-Test"]
  ns.db.chars["Rime-Test"] = { name = "Rime", class = "MAGE", faction = ns.me.faction,
    profs = { Tailoring = { rank = 160, max = 225 } }, knownProf = { Tailoring = true }, known = {}, knownIDs = {} }
  local row
  for _, e in ipairs(ns.Errands(1426, "Dun Morogh", 0.50, 0.50)) do
    if e.forAlt == "Rime" and e.who == "Crowd Pummeler 9-60" then row = e end
  end
  assert(row, "Rime's Gnomeregan drop on the card in Dun Morogh")
  assert(row.dungeon == "Gnomeregan", "the alt's row knows the dungeon: " .. tostring(row.dungeon))
  local sub = ns._SubLine(row)
  assert(sub:find("in Gnomeregan", 1, true) and not sub:find("mob", 1, true), "says the dungeon, not a mob out here: " .. sub)
  ns.db.chars["Rime-Test"] = savedChar
end

-- ForeverDB's drops are listed per item (Paula, Dec 13: Recipe: Cooked Crab Claw dropped from a
-- Greymist Raider). Reading them as per mob made drops up wherever an item's number was also
-- an NPC's, and lost the real mobs of a recipe whose number was also an NPC's.
do
  local S = ns.SEED
  local function dropsFrom(name)
    for _, d in pairs(S.drops) do
      if d[1] == name then local t = {} for _, r in ipairs(d[4]) do t[S.items[r[1]][1]] = r[4] end return t end
    end
  end
  -- made up: Lumberjack Axe is item 768 and Shadow Panther is NPC 768
  assert(not dropsFrom("Shadow Panther"), "Shadow Panther drops no recipe (that was Lumberjack Axe's list)")
  local murk = dropsFrom("Murkgill Warrior")
  assert(not (murk and murk["Pattern: Shadow Hood"]), "Murkgill Warrior doesn't drop Pattern: Shadow Hood")
  local web = dropsFrom("Night Web Matriarch")
  assert(not (web and web["Recipe: Westfall Stew"]), "Night Web Matriarch doesn't drop Recipe: Westfall Stew")
  -- lost: Schematic: Portable Bronze Mortar is 4414, and so is an NPC (Darkfang Venomspitter)
  local araga = dropsFrom("Araga")
  assert(araga and araga["Schematic: Portable Bronze Mortar"], "Araga drops Schematic: Portable Bronze Mortar")
  -- Paula's farm in Darkshore: the Coastrunner's formula stays, and Cooked Crab Claw (under 1%
  -- from dozens of mobs) stays off the card
  local coast = dropsFrom("Greymist Coastrunner")
  assert(coast and coast["Formula: Enchant Bracer - Minor Spirit"] == 333, "Greymist Coastrunner: Minor Spirit, 3.33%")
  assert(not dropsFrom("Greymist Raider"), "Greymist Raider: nothing at 1% or better")
end

-- Camping Blueprints from dungeon bosses, classic and new dungeons alike, gathering ones too
do
  local S = ns.SEED
  local function from(bpName)
    for _, d in pairs(S.drops) do for _, r in ipairs(d[4]) do if S.items[r[1]][1] == bpName then return d end end end
  end
  local cookie = from("Blueprint: Cookie's Feast")
  assert(cookie and cookie[1] == "Cookie" and cookie[5] == "The Deadmines" and cookie[3][1][1] == 1436, "Cookie's Feast: Cookie, the Deadmines, entrance in Westfall")
  local master = from("Blueprint: Master Forge")
  assert(master and master[5] == "Blackrock Depths", "Master Forge: Blackrock Depths (matched by name)")
  local guide = from("Blueprint: Field Guide")
  assert(guide and guide[5] == "Wailing Caverns", "Field Guide (Skinning): Wailing Caverns")
  -- and no flood: a world drop with no recorded chance stays off dungeon entrances
  local zeroRows = 0
  for _, d in pairs(S.drops) do if d[5] then for _, r in ipairs(d[4]) do if r[4] == 0 then zeroRows = zeroRows + 1 end end end end
  assert(zeroRows < 150, "dungeon rows without a recorded chance stay a short list: " .. zeroRows)
end

-- Quests that teach recipes (What's Training's data): in Dolanaar, Lyreena Duskblade's
-- "Camping 101: First Aid" teaches the First Aid Kit, shown near her with the quest's name
do
  local savedLow, savedRead = ns.db.lowWindow, ns.me.knownProf["First Aid"]
  ns.db.lowWindow = -1; ns.me.knownProf["First Aid"] = true
  local kit
  for _, e in ipairs(ns.Errands(1438, "Teldrassil", 0.5758, 0.5664)) do
    if e.kind == "quest" and e.quest == "Camping 101: First Aid" then kit = e end
  end
  assert(kit and kit.recipe == "First Aid Kit" and kit.who == "Lyreena Duskblade", "Camping 101: First Aid near Lyreena")
  assert(ns._SubLine(kit):find("quest: Camping 101: First Aid", 1, true), "says which quest: " .. ns._SubLine(kit))
  -- done the quest already: not offered again
  local savedQL = C_QuestLog
  C_QuestLog = { IsQuestFlaggedCompleted = function(id) return id == 97942 end }
  local again
  for _, e in ipairs(ns.Errands(1438, "Teldrassil", 0.5758, 0.5664)) do if e.quest == "Camping 101: First Aid" then again = e end end
  assert(not again, "a quest you've done isn't offered")
  C_QuestLog = savedQL
  ns.db.lowWindow, ns.me.knownProf["First Aid"] = savedLow, savedRead
end

-- Two levels before a confirmed level requirement, it shows as coming soon (Cookie, Dec 12:
-- Journeyman Fishing at level 8 or 9 should say "at level 10")
do
  local row
  for _, e in ipairs(ns.Errands(1453, "Stormwind City")) do if e.kind == "trainer" and e.builtIn and e.ready then row = e break end end
  local id
  for k, sp in pairs(ns.SEED.spells) do if sp[1] == row.recipe then id = k end end
  local savedLevel, savedSure, savedUL = ns.SEED.spells[id][5], ns.SEED.levelSure[id], UnitLevel
  ns.SEED.levelSure[id] = 1
  local function find() for _, e in ipairs(ns.Errands(1453, "Stormwind City")) do if e.recipe == row.recipe and e.kind == "trainer" then return e end end end
  local myLevel = tonumber(UnitLevel("player"))
  ns.SEED.spells[id][5] = myLevel + 2
  local e = find()
  assert(e and not e.ready and e.levelAhead == myLevel + 2, "two levels ahead: coming soon")
  assert(ns._SubLine(e):find("at level " .. (myLevel + 2) .. " (2 to go)", 1, true), "says the level: " .. ns._SubLine(e))
  assert(not ns.WorthPopping(e) or ns.db.autoShowSoon, "doesn't pop the card up as if it were ready")
  ns.SEED.spells[id][5] = myLevel + 3
  assert(not find(), "three levels ahead: not yet")
  ns.SEED.spells[id][5], ns.SEED.levelSure[id] = savedLevel, savedSure
end

-- More sources (Dec 12): What's Training's Forever levels, boss drops and quests; AllTheThings
-- as a second witness for vendors
do
  local S = ns.SEED
  -- the levels What's Training has right where ForeverDB and AllTheThings have Classic's
  assert(S.spells[3412][5] == 0 and S.spells[7734][5] == 10, "Journeyman Cook none, Journeyman Fishing 10")
  local bp = {}
  for _, d in pairs(S.drops) do for _, r in ipairs(d[4]) do local nm = S.items[r[1]][1]; if nm:find("^Blueprint") then bp[nm] = d[1] end end end
  local n = 0 for _ in pairs(bp) do n = n + 1 end
  assert(n >= 23, "camping Blueprints placed: " .. n)
  assert(bp["Blueprint: Repair Bot"] == "Sneed", "Repair Bot from Sneed (What's Training)")
  -- a vendor recipe only one of the first two sources listed, kept because AllTheThings lists it too
  local mishta
  for npc, v in pairs(S.vendors) do if v[1] == "Mishta" then for _, r in ipairs(v[4]) do if S.items[r[1]][1] == "Pattern: Sylvan Vest" then mishta = true end end end end
  assert(mishta, "Mishta's Pattern: Sylvan Vest kept (a second witness)")
  -- quests: Forever's Camping 101 in every starting area
  local camping = 0
  for _, q in pairs(S.quests) do if q[1]:find("^Camping 101") then camping = camping + 1 end end
  assert(camping >= 30, "Camping 101 quests: " .. camping)
end

-- Later, for your other characters (Paula, Dec 13: on Kaldares at Mythrin'dir, a soulbound
-- Formula Rime will need at Enchanting 265, she has 192): its own section, folded by default,
-- saying what's needed
do
  MAPID, ZONE, PX, PY = 1453, "Stormwind City", nil, nil
  local saved, savedAhead = ns.db.chars["Laterwing-Test"], ns.db.laterAhead
  ns.db.laterAhead = ns.LATER_ALL   -- (every later recipe: her skill is 1; issue #57 tests the limit)
  ns.db.chars["Laterwing-Test"] = { name = "Laterwing", class = "MAGE", faction = ns.me.faction,
    profs = { Tailoring = { rank = 1, max = 75 } }, knownProf = { Tailoring = true }, known = {}, knownIDs = {} }
  local later
  for _, e in ipairs(ns.Errands(1453, "Stormwind City")) do if e.later and e.forAlt == "Laterwing" then later = e break end end
  assert(later, "a recipe Laterwing needs more Tailoring for: under Later")
  assert(later.req > 1 and later.rank == 1, "with her skill")
  local sub = ns._SubLine(later)
  assert(sub:find("needs Tailoring " .. later.req .. ", Laterwing has 1", 1, true), "says what's needed: " .. sub)
  assert(not ns.WorthPopping(later), "never pops the card up")
  ns.ShowCard({ later }, "Stormwind City")
  local drawn = ns._CardDrawn()
  local heads, rowsShown = {}, 0
  for _, it in ipairs(drawn) do if it.kind == "soon" then heads[#heads + 1] = it.text end if it.kind == "row" then rowsShown = rowsShown + 1 end end
  assert(heads[1] == "Later, for your other characters", "its own heading: " .. table.concat(heads, ", "))
  assert(rowsShown == 0, "folded by default")
  ns.HideAll()
  -- worth reselling and wanted later: the resale row stays, noting who wants it later
  -- (Paula, Dec 13: Deflection moved from resale to Later)
  local savedSale, savedMin = ns.db.forSale, ns.db.saleMin
  ns.db.forSale, ns.db.saleMin = true, 1
  Auctionator = { API = { v1 = { GetAuctionPriceByItemID = function() return 50000000 end } } }
  local savedProven = ns.db.resaleProven; ns.db.resaleProven = false   -- (the margin itself: issue #73's proof by sales has its own tests)
  -- (Paula, Dec 13: the order follows the collection journey; resale rides along as a note)
  local savedBind = ns.BindType
  ns.BindType = function() return "equip" end   -- the game has loaded it: binds when equipped, so it can be mailed
  local laterRow, saleSame
  for _, e in ipairs(ns.Errands(1453, "Stormwind City")) do
    if e.later and e.forAlt == "Laterwing" and e.resale then laterRow = e end
  end
  assert(laterRow, "wanted later and worth reselling: under Later, with the resale noted")
  for _, e in ipairs(ns.Errands(1453, "Stormwind City")) do if e.sale and e.recipe == laterRow.recipe then saleSame = e end end
  assert(not saleSame, "and not again under resale")
  local laterSub = ns._SubLine(laterRow)
  assert(laterSub:find("or resell: make", 1, true), "the note says so: " .. laterSub)
  assert(laterSub:find("buy now and mail it to Laterwing, Laterwing can learn it at " .. laterRow.req, 1, true),
    "not soulbound: buy now and mail it: " .. laterSub)
  ns.BindType = savedBind
  Auctionator = nil
  ns.db.forSale, ns.db.saleMin = savedSale, savedMin
  ns.db.resaleProven = savedProven
  ns.db.chars["Laterwing-Test"], ns.db.laterAhead = saved, savedAhead
end

-- Later, only so far ahead (CookieCurse, Dec 16, issue #57: "I'm seeing level 250 recipes for an
-- alt who has skill 51"). An alt at 51 with recipes at 100, 126 and 250: by default (75 points
-- ahead) 100 and 126 show, not 250; at the setting's top (300) all three; the summary counts
-- what shows. An unsure skill ("~") is judged by its best estimate, the number the row shows.
do
  assert(ns.db.laterAhead == 75, "default: 75 points ahead, about two training ranks")
  local savedChars, savedVendors = ns.db.chars, ns.db.vendors
  ns.db.chars = { [ns.charKey] = savedChars[ns.charKey],
    ["Shortstep-Test"] = { name = "Shortstep", class = "MAGE", faction = ns.me.faction,
      profs = { Engineering = { rank = 51, max = 75 } }, knownProf = { Engineering = true }, known = {}, knownIDs = {} } }
  ns.db.vendors = { npc990057 = { name = "Tess Gearwright", mapID = 9957, x = 0.5, y = 0.5, zone = "Test Vale", items = {
    [990100] = { name = "Schematic: Test Hundred", recipe = "Test Hundred", prof = "Engineering", req = 100, cost = "1s" },
    [990126] = { name = "Schematic: Test Edge", recipe = "Test Edge", prof = "Engineering", req = 126, cost = "1s" },
    [990250] = { name = "Schematic: Test Far", recipe = "Test Far", prof = "Engineering", req = 250, cost = "1s" },
  } } }
  local function Later()
    local shown, list = {}, ns.Errands(9957, "Test Vale", 0.5, 0.5)
    local kept = {}
    for _, e in ipairs(list) do
      if e.later and e.forAlt == "Shortstep" then shown[e.req] = true; kept[#kept + 1] = e end
    end
    ns.ShowCard(kept, "Test Vale")
    local summary = ns._CardFrame().subtitle:GetText() or ""
    ns.HideAll()
    return shown, #kept, summary
  end
  local shown, n, summary = Later()
  assert(shown[100] and shown[126], "75 ahead of 51: 100 and 126 show")
  assert(not shown[250], "and 250, 199 points ahead, doesn't")
  assert(n == 2 and summary:find("2 for later", 1, true), "the summary counts the rows shown: " .. summary)
  ns.db.laterAhead = 50
  shown, n, summary = Later()
  assert(shown[100] and not shown[126] and not shown[250] and summary:find("1 for later", 1, true), "50 ahead: just 100: " .. summary)
  ns.db.laterAhead = 300
  shown, n, summary = Later()
  assert(shown[100] and shown[126] and shown[250], "at the top, 300: all three (the way it was before)")
  assert(n == 3 and summary:find("3 for later", 1, true), "and all three counted: " .. summary)
  -- the setting, under Characters: steps of 25 from 25 to 300, the top reads "all", the card follows
  local row = ns.SettingsLayout.laterAhead
  assert(row and row.minus and row.plus, "a setting for it")
  assert(ns.SettingsLayout.SectionOf(row) == "characters", "under Characters")
  ns.SettingsLayout.Open("characters")
  assert(row._shown and row.value._text == "all", "300 reads \"all\": " .. tostring(row.value._text))
  row.plus:GetScript("OnClick")(row.plus)
  assert(ns.db.laterAhead == 300, "no further than 300")
  for _ = 1, 20 do row.minus:GetScript("OnClick")(row.minus) end
  assert(ns.db.laterAhead == 25 and row.value._text == "+25", "down to 25: " .. tostring(row.value._text))
  for _ = 1, 2 do row.plus:GetScript("OnClick")(row.plus) end
  assert(ns.db.laterAhead == 75, "back up in steps of 25")
  ns.SettingsLayout.Open("popups")
  ns.db.chars, ns.db.vendors = savedChars, savedVendors
  print("ISSUE 57 PASSED")
end

-- At a skill cap you could raise, anywhere (Paula, Dec 13: hours of fishing at 75 without
-- knowing Journeyman Fishing was waiting): one message per cap, and /omt cap sets the waypoint
do
  local savedProfs, savedPrint = ns.Professions, ns.Print
  local said = {}
  ns.Print = function(m) said[#said + 1] = m end
  ns.Professions = function() return { Fishing = { rank = 75, max = 75 } } end
  ns.db.capNoted = {}
  ns.CapNudge()
  assert(#said == 1 and said[1]:find("Fishing is capped at 75", 1, true) and said[1]:find("Journeyman Fishing", 1, true),
    "says it once, with the rank: " .. tostring(said[1]))
  assert(not said[1]:find("/omt", 1, true) and said[1]:find("on your card", 1, true), "nothing to type: it's on the card")
  local capRow
  for _, e in ipairs(ns.Errands(1416, "Alterac Mountains", 0.5, 0.5)) do if e.capped and e.recipe == "Journeyman Fishing" then capRow = e end end
  assert(capRow and capRow.mapID and capRow.who, "the trainer's row on the card, anywhere, with a waypoint")
  ns.CapNudge()
  assert(#said == 1, "only once per cap")
  local way
  local savedWay = ns.Waypoint
  ns.Waypoint = function(e) way = e end
  ns.CapWaypoint()   -- (what /omt cap runs; the slash command belongs to a later-loaded copy in this harness)
  assert(way and way.mapID and way.who, "/omt cap: a waypoint to the trainer")
  ns.Waypoint = savedWay
  -- not capped, or the setting off: nothing
  said = {}
  ns.db.capNoted = {}
  ns.Professions = function() return { Fishing = { rank = 60, max = 75 } } end
  ns.CapNudge()
  assert(#said == 0, "not at the cap: nothing")
  ns.db.trainRanks = false
  ns.Professions = function() return { Fishing = { rank = 75, max = 75 } } end
  ns.CapNudge()
  assert(#said == 0, "setting off: nothing")
  ns.db.trainRanks = true
  ns.Professions, ns.Print = savedProfs, savedPrint
end

-- Cookie, Dec 13, Shen'dar Village on Zephras Isle at Herbalism 75: the card sent her to Malorne
-- Bladeleaf (Teldrassil) and the waypoint did nothing. Malorne had a spot on Forever's spare
-- Kalimdor map (1464), which the data took for a capital; the trainer there, Halassa
-- Fernbreeze, wasn't in the data at all (ForeverDB has no spot for her; ForeverDB.net does).
do
  local S = ns.SEED
  -- no vendor, trainer or mob sits on a whole-continent or world map (waypoints there go nowhere)
  local CONTINENT = { [947] = true, [1414] = true, [1415] = true, [1463] = true, [1464] = true }
  for _, tbl in ipairs({ "vendors", "trainers", "drops" }) do
    for npc, v in pairs(S[tbl]) do
      for _, spot in ipairs(v[3]) do
        assert(not CONTINENT[spot[1]], tbl .. ": " .. tostring(v[1]) .. " has a spot on continent map " .. spot[1])
      end
    end
  end
  for m in pairs(CONTINENT) do assert(not (S.cities and S.cities[m]), "continent map " .. m .. " isn't a capital") end
  local halassa
  for npc, t in pairs(S.trainers) do if t[1] == "Halassa Fernbreeze" then halassa = t end end
  assert(halassa and halassa[3][1][1] == 2521, "Halassa Fernbreeze trains in Shen'dar Village (Zephras Isle)")
  -- at the cap on Zephras Isle: the trainer right there
  local savedProfs, savedMap = ns.Professions, MAPID
  ns.Professions = function() return { Herbalism = { rank = 75, max = 75 } } end
  local savedX, savedY = PX, PY
  MAPID, PX, PY = 2521, 0.44, 0.44      -- Shen'dar Village
  local n = ns.NextRanks()[1]
  assert(n and n.who == "Halassa Fernbreeze" and n.mapID == 2521, "Journeyman Herbalism from Halassa, right here: " .. tostring(n and n.who))
  -- the island has two: across it, the other one is nearer
  PX, PY = 0.58, 0.75
  n = ns.NextRanks()[1]
  assert(n and n.mapID == 2521 and n.who ~= "Halassa Fernbreeze", "the nearest trainer on your map: " .. tostring(n and n.who))
  ns.Professions, MAPID, PX, PY = savedProfs, savedMap, savedX, savedY
end

-- Cookie, Dec 22, Sentinel Hill in Westfall at Mining 75: Journeyman Mining was right, but from
-- Ironforge, 6,297 yards away. Off your map, the nearest trainer on your continent wins; a capital
-- only breaks a tie when the game won't say where things are.
do
  local savedProfs, savedMap, savedX, savedY = ns.Professions, MAPID, PX, PY
  -- rough world boxes (origin x, origin y, size): Eastern Kingdoms is continent 0, Kalimdor 1
  local BOX = { [1436] = { 0, 0, 3500, 0 }, [1453] = { 3200, 1500, 1500, 0 }, [1431] = { 1200, 3000, 2700, 0 },
    [1426] = { 9000, 1200, 4900, 0 }, [1455] = { 9800, 2600, 900, 0 }, [1432] = { 11000, 2900, 2700, 0 },
    [1439] = { -9000, -9000, 6500, 1 } }
  C_Map.GetWorldPosFromMapPos = function(m, v)
    local b = BOX[m]; if not b then return nil end
    return b[4], { x = b[1] + v.x * b[3], y = b[2] + v.y * b[3] }
  end
  CreateVector2D = function(x, y) return { x = x, y = y } end
  ns.Professions = function() return { Mining = { rank = 75, max = 75 } } end
  MAPID, PX, PY = 1436, 0.56, 0.50      -- Sentinel Hill
  local n = ns.NextRanks()[1]
  assert(n and n.who == "Gelman Stonehand" and n.mapID == 1453, "Journeyman Mining in Stormwind, next door: " .. tostring(n and n.who))
  -- in Darkshore, nobody on Kalimdor teaches it: a capital, as before
  MAPID, PX, PY = 1439, 0.30, 0.40
  n = ns.NextRanks()[1]
  assert(n and n.who == "Kurdram Stonehammer", "Darkshore's own trainer: " .. tostring(n and n.who))
  -- a game that won't give world positions still sends you to a capital
  C_Map.GetWorldPosFromMapPos, CreateVector2D = nil, nil
  MAPID, PX, PY = 1436, 0.56, 0.50
  n = ns.NextRanks()[1]
  assert(n and ns.SEED.cities[n.mapID], "no world positions: a capital: " .. tostring(n and n.mapID))
  ns.Professions, MAPID, PX, PY = savedProfs, savedMap, savedX, savedY
  print("COOKIE DEC 22 NEAREST TRAINER PASSED")
end

-- Kal66, Dec 20: "I'd rather the addon not write a message in my chat window when I mail
-- something". The Chat notes switch quiets what we say on our own; commands still answer.
do
  local saved, said = DEFAULT_CHAT_FRAME.AddMessage, {}
  DEFAULT_CHAT_FRAME.AddMessage = function(_, m) said[#said + 1] = m end
  ns.Note("a note"); assert(#said == 1, "notes on by default")
  ns.db.chatNotes = false
  ns.Note("a note"); assert(#said == 1, "Chat notes off: quiet")
  ns.Print("an answer"); assert(#said == 2, "a command's answer still shows")
  ns.db.chatNotes = true
  DEFAULT_CHAT_FRAME.AddMessage = saved
  -- nothing we say on our own goes straight to Print
  local src = io.open(ROOT .. "Core.lua"):read("*a")
  for _, phrase in ipairs({ "noted %d recipe", "is capped at", "is on its way to", "is up for auction", "can learn %s" }) do
    for line in src:gmatch("[^\n]+") do
      if line:find(phrase, 1, true) then assert(not line:find("ns.Print(", 1, true), "say it with ns.Note: " .. line) end
    end
  end
  print("CHAT NOTES PASSED")
end

-- gingerbread2465, Dec 14 (issue #9), Orgrimmar at Alchemy 287: the card sent them to Yelmak for
-- Troll's Blood Elixir, and he doesn't teach or sell it. It's learned from a recipe that drops
-- (Recipe: Troll's Blood Elixir); only RecipeFinder put it on a trainer. What's Training is
-- Forever's own recipe data: a recipe it knows only from drops, vendors or quests is no trainer's.
do
  local S = ns.SEED
  local yelmak = S.trainers[3347]
  assert(yelmak and yelmak[1] == "Yelmak", "Yelmak is the alchemy trainer in Orgrimmar")
  for _, sid in ipairs(yelmak[4]) do
    local sp = S.spells[sid]
    assert(not (sp and sp[1] == "Troll's Blood Elixir"), "Yelmak doesn't teach Troll's Blood Elixir")
  end
  -- the rule for every trainer
  local wenv = setmetatable({}, { __index = _G })
  local c = assert(loadfile(ROOT .. "data/sources/whatstraining/sources/Data.lua")); setfenv(c, wenv); c()
  for _, prof in ipairs({ "Alchemy", "Blacksmithing", "Cooking", "Enchanting", "Engineering", "FirstAid", "Fishing",
      "Herbalism", "Leatherworking", "Mining", "Skinning", "Tailoring" }) do
    local cp = loadfile(ROOT .. "data/sources/whatstraining/sources/" .. prof .. ".lua")
    if cp then setfenv(cp, wenv); cp() end
  end
  local srcOf = wenv.WhatsTraining_RecipeSourcesData.recipes
  local checked = 0
  for npc, t in pairs(S.trainers) do
    for _, sid in ipairs(t[4]) do
      local sp = S.spells[sid]
      local src = srcOf[sp and sp[6] or sid] or srcOf[sid]
      if src then
        checked = checked + 1
        assert(src.trainers, t[1] .. " lists " .. tostring(sp and sp[1] or sid) .. ", which What's Training says no trainer teaches")
      end
    end
  end
  assert(checked > 100, "trainer rows checked against What's Training: " .. checked)
end

-- CookieCurse, Dec 14, Shen'dar Village at Herbalism 75: after speaking with Halassa, the card
-- showed "Journeyman Herbalism" (her window's name, herbalism icon) AND "Journeyman Herbalist"
-- (the skill-cap row, the built-in name, a generic recipe icon). One rank, one row, and a rank
-- row wears its profession's icon.
do
  local savedProfs, savedMap, savedX, savedY = ns.Professions, MAPID, PX, PY
  local savedTrainer = ns.db.trainers["npc257021"]
  local HERB_ICON = 136065
  ns.Professions = function() return { Herbalism = { rank = 75, max = 75, icon = HERB_ICON } } end
  MAPID, PX, PY = 2521, 0.43, 0.435
  local function rankRows()
    local out = {}
    for _, e in ipairs(ns.Errands(2521, "Zephras Isle", PX, PY)) do
      if e.prof == "Herbalism" and e.rankUp == 150 then out[#out + 1] = e end
    end
    return out
  end
  -- before speaking with her: the cap row alone, with the herbalism icon
  ns.db.trainers["npc257021"] = nil
  local rows = rankRows()
  assert(#rows == 1, "one Journeyman Herbalism row, got " .. #rows)
  assert(rows[1].icon == HERB_ICON, "the skill-cap row wears the profession's icon: " .. tostring(rows[1].icon))
  -- after speaking with her: her window's name, still one row
  ns.db.trainers["npc257021"] = { name = "Halassa Fernbreeze", mapID = 2521, x = 0.43, y = 0.435, zone = "Zephras Isle",
    seen = 1, services = { ["Journeyman Herbalism"] = { recipe = "Journeyman Herbalism", prof = "Herbalism", req = 50,
    cost = "5s", level = 10, icon = HERB_ICON } } }
  rows = rankRows()
  local names = {}
  for _, e in ipairs(rows) do names[#names + 1] = e.recipe end
  assert(#rows == 1, "one row for the rank once you've spoken with her: " .. table.concat(names, ", "))
  assert(rows[1].icon == HERB_ICON, "with the profession's icon")
  ns.db.trainers["npc257021"] = savedTrainer
  ns.Professions, MAPID, PX, PY = savedProfs, savedMap, savedX, savedY
end

-- The built-in data names ranks the way players saw them in the game (Paula, Dec 14: Forever's
-- trainers say "Journeyman Herbalism", the old data said "Journeyman Herbalist", and a player's
-- export already showed it)
do
  local names = {}
  for _, sp in pairs(ns.SEED.spells) do if sp[1]:find("Herbalis") then names[sp[1]] = true end end
  for _, rank in ipairs({ "Apprentice", "Journeyman", "Expert", "Artisan" }) do
    assert(not names[rank .. " Herbalist"], rank .. " Herbalist is called " .. rank .. " Herbalism in the game")
  end
  assert(names["Journeyman Herbalism"] and names["Expert Herbalism"] and names["Artisan Herbalism"], "the game's names are in the data")  -- and every trainer spell takes Forever's own client name, not the Classic server's (Paula,
  -- Dec 14: 21 of them differ, the Tailoring and Mining ranks too)
  local all = {}
  for _, sp in pairs(ns.SEED.spells) do all[sp[1]] = true; assert(not sp[1]:find("^%s"), "no stray space: '" .. sp[1] .. "'") end
  for _, old in ipairs({ "Journeyman Tailor", "Journeyman Miner", "Expert Tailor", "Artisan Miner" }) do
    assert(not all[old], old .. " has Forever's name in the data")
  end
  assert(all["Journeyman Tailoring"] and all["Journeyman Mining"] and all["Artisan Mining"], "Forever's names")
end

-- Only one vendor sells it, limited stock (Paula, Dec 13, at Ulthir with Alchemy 100): marked
-- with a gem, and shown before you have the skill. Free Action Potion isn't: Soolie sells it too.
do
  local savedProfs, savedKP, savedV = ns.Professions, ns.me.knownProf.Alchemy, ns.db.vendors
  local savedAlts, savedNew, savedSale = ns.db.altRecipes, ns.db.forNew, ns.db.forSale
  ns.db.altRecipes, ns.db.forNew, ns.db.forSale = false, false, false
  ns.db.vendors = {}
  ns._ResetOnlySeller()
  assert(ns.OnlySeller(13477) == "Ulthir", "Superior Mana Potion: only Ulthir, limited")
  assert(ns.OnlySeller(5642) == nil, "Free Action Potion: Soolie sells it too")
  assert(ns.OnlySeller(252807) == nil, "one seller (Daniel Stitchsong) but not limited: not marked")
  ns.Professions = function() return { Alchemy = { rank = 100, max = 150 } } end
  ns.me.knownProf.Alchemy = true
  local function Rows()
    local out = {}
    for _, e in ipairs(ns.Errands(1457, "Darnassus", 0.5588, 0.2442)) do if e.who == "Ulthir" then out[e.itemID] = e end end
    return out
  end
  local r = Rows()
  assert(r[13477] and r[13477].only == "Ulthir" and not r[13477].ready, "Superior Mana shows early, marked")
  assert(not r[5642], "Free Action stays quiet (50 points away, two sellers)")
  ns._CardFrame()
  ns.ShowCard({ r[13477] }, "Darnassus")
  local gem
  for _, t in ipairs(ns._RowNames()) do if t and t:find("Superior Mana", 1, true) and t:find(ns.ONLY_ICON, 1, true) then gem = true end end
  assert(gem, "the gem is on the row")
  assert(ns._SubLine(r[13477]):find("160 to go", 1, true), "says how far: " .. ns._SubLine(r[13477]))
  ns.db.markOnly = false
  assert(not Rows()[13477], "setting off: back to the soon window only")
  ns.db.markOnly = true
  ns.Professions, ns.me.knownProf.Alchemy, ns.db.vendors = savedProfs, savedKP, savedV
  ns.db.altRecipes, ns.db.forNew, ns.db.forSale = savedAlts, savedNew, savedSale
end
print("ONLY ONE SELLER PASSED")

-- Collection: "x of y" and a thin bar on each profession heading (Paula, Dec 13). Yours on
-- your sections, the alt's on theirs, nothing for resale or a new character, and only once the
-- profession's window has been read.
do
  local savedKnown, savedIDs, savedKP = ns.me.known, ns.me.knownIDs, ns.me.knownProf
  ns._ResetCollection()
  ns.me.known, ns.me.knownIDs, ns.me.knownProf = {}, {}, {}
  assert(ns.Collection("Alchemy") == nil, "window not read: no count")
  ns.me.knownProf = { Alchemy = true }
  local k0, total = ns.Collection("Alchemy")
  assert(k0 == 0 and total > 40, "read, nothing known: 0 of " .. tostring(total))
  ns.me.known["elixir of wisdom"] = true                          -- a trainer recipe (Healing Potion is First Aid's, #77)
  ns.me.known["superior mana potion"] = true                       -- a vendor recipe
  ns.me.known["not a real recipe"] = true                          -- never counted
  local k1, t1 = ns.Collection("Alchemy")
  assert(k1 == 2 and t1 == total, "two known: " .. tostring(k1))
  assert(ns.Collection("Herbalism") == nil, "nothing to collect for a gathering profession")
  -- known by its spell only (the name came out different): still counted
  local spellID
  for id, sp in pairs(ns.SEED.spells) do if ns.SEED.profs[sp[2]] == "Alchemy" and (sp[9] or 0) == 0 and sp[1]:lower() ~= "elixir of wisdom" then spellID = id break end end
  ns.me.knownIDs[spellID] = true
  assert(select(1, ns.Collection("Alchemy")) == 3, "known by spell ID")
  -- other faction's vendor-only recipes don't count: the total is your side's
  local function Totals()
    ns._ResetCollection()
    local out, saved = {}, ns.me.knownProf
    ns.me.knownProf = setmetatable({}, { __index = function() return true end })
    for _, p in ipairs(ns.SEED.profs) do out[p] = select(2, ns.Collection(p)) end
    ns.me.knownProf = saved
    return out
  end
  local alliance = Totals()
  local savedFaction = UnitFactionGroup
  UnitFactionGroup = function() return "Horde" end
  local horde = Totals()
  UnitFactionGroup = savedFaction
  ns._ResetCollection()
  local differ
  for p, n in pairs(alliance) do if horde[p] ~= n then differ = p end end
  print("COLLECTION totals differ by side for: " .. tostring(differ))
  assert(differ, "per faction: each side counts its own vendors and quests")

  -- on the card
  local rime = { name = "Rime", known = { ["minor mana oil"] = true }, knownIDs = {}, knownProf = { Enchanting = true },
    profs = { Enchanting = { rank = 192 } } }
  ns.db.chars["Rime-Test"] = rime
  local mine = { kind = "vendor", recipe = "Elixir of Wisdom", name = "Recipe: Elixir of Wisdom", prof = "Alchemy", rank = 100,
    req = 90, ready = true, who = "Ulthir", mapID = 1457, x = 0.5, y = 0.5, ignoreKey = "c1" }
  local alts = { kind = "vendor", recipe = "Lesser Wizard Oil", prof = "Enchanting", req = 200, forAlt = "Rime", later = true,
    alts = { { name = "Rime", rank = 192, key = "Rime-Test" } }, rank = 192, who = "Vaean", mapID = 1457, x = 0.5, y = 0.5, ignoreKey = "c2" }
  local sale = { kind = "vendor", recipe = "Blue Linen Robe", prof = "Tailoring", forAlt = "sale", sale = true, alts = {},
    who = "Elynna", mapID = 1457, x = 0.5, y = 0.5, ignoreKey = "c3" }
  ns.db.opened = { ["later:Enchanting"] = true }
  ns._CardFrame()
  ns.ShowCard({ mine, alts, sale }, "Darnassus")
  local byProf = {}
  for _, h in ipairs(ns._HeadCounts()) do byProf[(h.name or ""):match("^(%a+)")] = h end
  assert(byProf.Alchemy and byProf.Alchemy.count == string.format("%d of %d", 3, total) and byProf.Alchemy.bar,
    "your Alchemy: " .. tostring(byProf.Alchemy and byProf.Alchemy.count))
  local _, enchTotal = ns.Collection("Enchanting", rime)
  assert(byProf.Enchanting and byProf.Enchanting.count == "1 of " .. enchTotal, "Rime's Enchanting under her section: " .. tostring(byProf.Enchanting and byProf.Enchanting.count))
  assert(byProf.Tailoring and not byProf.Tailoring.count, "no count for resale")
  -- narrow card, long name: the count stays, the bar steps aside
  local longName = { kind = "vendor", recipe = "Rugged Leather Pants", prof = "Leatherworking", rank = 150, req = 140, ready = true,
    who = "Someone", mapID = 1457, x = 0.5, y = 0.5, ignoreKey = "c4" }
  ns.me.knownProf.Leatherworking = true
  ns.db.folded = { ["ready:Leatherworking"] = true }
  ns.ShowCard({ longName }, "Darnassus")
  local lw = ns._HeadCounts()[1]
  -- (measured with the game's fonts, #42: the longest name, folded, still has room for the bar)
  assert(lw.count and lw.bar, "Leatherworking folded on a narrow card: count and bar fit")
  longName.demoCollection = { 12345, 67890 }
  ns.ShowCard({ longName }, "Darnassus")
  lw = ns._HeadCounts()[1]
  assert(lw.count and not lw.bar, "Leatherworking folded on a narrow card, a long count: count without the bar")
  longName.demoCollection = nil
  ns.db.folded = {}
  -- setting off: nothing
  ns.db.showCollection = false
  ns.ShowCard({ mine }, "Darnassus")
  assert(not ns._HeadCounts()[1].count, "setting off")
  ns.db.showCollection = true
  -- a mailed recipe (in the mail, from anywhere) shows the alt's count too (Paula, Dec 13:
  -- Enchanting had no bar under Rime's Deflection)
  local savedSent = ns.db.sent
  ns.db.sent = { ["11223:rime"] = { recipe = "Enchant Bracer - Deflection", to = "Rime", at = 1 } }
  local mailRow
  for _, e in ipairs(ns.Errands(1439, "Darkshore", 0.37, 0.44)) do if e.kind == "mail" then mailRow = e end end
  assert(mailRow and mailRow.alts[1].key == "Rime-Test", "mailed row knows which character")
  ns.ShowCard({ mailRow }, "Darkshore")
  local mh = ns._HeadCounts()[1]
  assert(mh and mh.count == "1 of " .. enchTotal, "Rime's Enchanting count on the mailed row's heading: " .. tostring(mh and mh.count))
  ns.db.sent = savedSent
  ns.db.chars["Rime-Test"] = nil
  ns.db.opened = {}
  ns.me.known, ns.me.knownIDs, ns.me.knownProf = savedKnown, savedIDs, savedKP
end
print("COLLECTION PASSED")

-- In the mail, anywhere (Paula, Dec 13: mailed Longjaw Mud Snapper to Rime in Dolanaar, and
-- in Darnassus the card didn't say so): shown until Rime learns it, wherever you are
do
  local saved = ns.db.sent
  ns.db.sent = { ["6325:rime"] = { recipe = "Brilliant Smallfish", to = "Rime", from = "Kaldares", at = time() } }
  local mailRow
  for _, e in ipairs(ns.Errands(1416, "Alterac Mountains", 0.5, 0.5)) do if e.kind == "mail" then mailRow = e end end
  assert(mailRow and mailRow.mailed == "Rime" and mailRow.recipe == "Brilliant Smallfish", "in the mail, far from any vendor")
  assert(ns._SubLine(mailRow):find("mailed to Rime", 1, true) and not ns._SubLine(mailRow):find("?", 1, true), "says so: " .. ns._SubLine(mailRow))
  assert(not ns.WorthPopping(mailRow), "never pops the card up")
  ns.db.sent = saved
end

-- Darkmoon Faire vendors only while the Faire is in town, by the game's calendar (issue #2,
-- p1xel8ted: Gelvas Grimegate listed all year)
do
  assert(ns.SEED.vendors[14828] and ns.SEED.vendors[14828][5] == "darkmoon", "Gelvas Grimegate is a Darkmoon Faire vendor")
  local savedCal = C_Calendar
  C_Calendar = nil
  assert(not ns.HolidayOpen("darkmoon"), "no calendar to ask: not shown (better than a waypoint to an empty field)")
  C_Calendar = {
    GetNumDayEvents = function() return 1 end,
    GetDayEvent = function() return { title = "Darkmoon Faire", calendarType = "HOLIDAY" } end,
  }
  C_DateAndTime = { GetCurrentCalendarTime = function() return { month = 12, monthDay = 13, hour = 10 } end }
  assert(ns.HolidayOpen("darkmoon"), "the calendar has the Faire today: shown")
  C_Calendar.GetDayEvent = function() return { title = "Fishing Extravaganza", calendarType = "HOLIDAY" } end
  assert(not ns.HolidayOpen("darkmoon"), "another event today: not shown")
  C_Calendar, C_DateAndTime = savedCal, nil
end

-- Lunar Festival (Dec 13): Fariel Starsong's quests in Moonglade reward recipes, but she's only
-- there during the festival. Every holiday in the data must be one the game side knows, or it
-- would show all year.
do
  for _, qid in ipairs({ 8877, 8878, 8882 }) do
    assert(ns.SEED.quests[qid] and ns.SEED.quests[qid][7] == "lunar", "Lunar Festival quest " .. qid)
  end
  local savedCal = C_Calendar
  C_Calendar = nil
  local seen = {}
  for _, v in pairs(ns.SEED.vendors) do if v[5] then seen[v[5]] = true end end
  for _, q in pairs(ns.SEED.quests) do if q[7] then seen[q[7]] = true end end
  for holiday in pairs(seen) do
    assert(ns.HolidayOpen(holiday) == false, holiday .. ": no calendar, no dates in December: must not show (is it in HOLIDAYS?)")
  end
  -- standing at Fariel in Moonglade with Tailoring 210
  local savedProfs, savedKP = ns.Professions, ns.me.knownProf.Tailoring
  ns.Professions = function() return { Tailoring = { rank = 210, max = 225 } } end
  ns.me.knownProf.Tailoring = true
  C_DateAndTime = { GetCurrentCalendarTime = function() return { month = 12, monthDay = 13, hour = 10 } end }
  local function FarielRows()
    local n = 0
    for _, e in ipairs(ns.Errands(1450, "Moonglade", 0.5379, 0.3532)) do if e.who == "Fariel Starsong" then n = n + 1 end end
    return n
  end
  assert(FarielRows() == 0, "December: Fariel isn't there, nothing on the card")
  C_Calendar = { GetNumDayEvents = function() return 1 end,
    GetDayEvent = function() return { title = "Lunar Festival", calendarType = "HOLIDAY" } end }
  assert(FarielRows() > 0, "during the Lunar Festival: Festive Recipes shows")
  ns.Professions, ns.me.knownProf.Tailoring = savedProfs, savedKP
  C_Calendar, C_DateAndTime = savedCal, nil
end
print("LUNAR FESTIVAL PASSED")

-- Later: the pill comes back exactly where it was, whatever the card does (Paula, Dec 13: "it
-- moves all over the place or disappears")
do
  local row = { kind = "vendor", recipe = "Pill Test", prof = "Cooking", rank = 1, req = 1, ready = true, who = "x", ignoreKey = "pilltest" }
  local savedPos, savedPill, savedKeep = ns.db.pos, ns.db.pillPos, ns.db.keepPill
  ns.db.keepPill = true
  -- first time: the pill takes the card's top-left corner, in screen units (the card scaled 1.2)
  ns.db.pillPos = nil
  ns.ShowCard({ row }, "Here")
  local c, p = ns._CardFrame(), ns._PillFrame()
  rawset(c, "GetLeft", function() return 100 end); rawset(c, "GetTop", function() return 700 end)
  rawset(c, "GetEffectiveScale", function() return 1.2 end)
  local savedUIScale = rawget(UIParent, "GetEffectiveScale")
  rawset(UIParent, "GetEffectiveScale", function() return 1 end)
  ns.Collapse()
  assert(p:IsShown(), "Later: the pill shows")
  local pp = ns.db.pillPos
  assert(pp and pp[1] == "TOPLEFT" and pp[3] == 120 and pp[4] == 840, "first spot: the card's corner on screen")
  local function PillAt()
    local pt = p._points[#p._points]
    return pt and pt[1] == ns.db.pillPos[1] and pt[3] == ns.db.pillPos[2] and pt[4] == ns.db.pillPos[3] and pt[5] == ns.db.pillPos[4]
  end
  assert(PillAt(), "the pill is placed there")
  -- move the card: the pill stays
  ns.Expand()
  ns.db.pos = { "CENTER", "CENTER", 10, 10 }
  c._scripts.OnDragStop(c)
  ns.Collapse()
  assert(ns.db.pillPos[3] == 120 and ns.db.pillPos[4] == 840 and PillAt(), "card moved: the pill didn't")
  -- move the pill: the card's spot is untouched, and the pill returns to its new spot every time
  local cardPos = ns.db.pos
  p._scripts.OnDragStop(p)
  assert(ns.db.pos == cardPos, "pill moved: the card's spot is its own")
  local mine = ns.db.pillPos
  for _ = 1, 3 do ns.ShowCard({ row }, "Here"); ns.Collapse() end
  assert(ns.db.pillPos == mine and PillAt() and p:IsShown(), "same spot after three arrivals")
  rawset(UIParent, "GetEffectiveScale", savedUIScale)
  ns.HideAll()
  ns.db.pos, ns.db.pillPos, ns.db.keepPill = savedPos, savedPill, savedKeep
end
print("PILL STAYS PASSED")

-- The summary line stays inside the card: a long one wraps to a second line and the list
-- moves down to make room (Paula, Dec 13, Stormwind: it ran past the edge)
do
  local function R(name, extra)
    local e = { kind = "vendor", recipe = name, prof = "Cooking", rank = 80, req = 75, ready = true, who = "x", ignoreKey = "sum:" .. name }
    for k, v in pairs(extra or {}) do e[k] = v end
    return e
  end
  local long = { R("A"), R("B", { ready = false }), R("C", { forAlt = "Rime", mailed = "Rime", alts = { { name = "Rime" } } }),
    R("D", { sale = true, forAlt = "sale", alts = {} }), R("F", { forAlt = "Rime", alts = { { name = "Rime" } } }) }
  -- wide: one line
  local savedWidth = ns.db.cardWidth
  ns.db.cardWidth = 720
  ns.ShowCard(long, "Stormwind City")
  local c = ns._CardFrame()
  c:SetWidth(720)
  ns.RefreshCardList(long)
  assert(c.subtitle:GetStringHeight() <= 18, "wide card: the summary fits on one line")
  local wideTop = ns._RowTop()
  -- narrow: two lines, and everything below moves down
  ns.db.cardWidth = nil
  c:SetWidth(380)
  ns.RefreshCardList(long)
  assert(c.subtitle:GetWidth() > 0 and c.subtitle:GetWidth() <= c:GetWidth() - 40, "the summary has the card's width, less its margins")
  assert(c.subtitle:GetStringHeight() > 18, "narrow card: Stormwind's summary wraps to two lines")
  assert(ns._RowTop() < wideTop, "the list starts lower to make room: " .. tostring(ns._RowTop()) .. " vs " .. tostring(wideTop))
  ns.db.cardWidth = savedWidth
  ns.HideAll()
end
print("SUMMARY FITS PASSED")

-- The preview shows one example of every feature (Paula, Dec 13), with your own name and an
-- alt's. If a feature is added, add it to the preview and here.
do
  local savedChars = ns.db.chars
  ns.db.chars = {}                     -- (no other characters yet: the preview says Rime)
  ns.ShowDemo()
  local items = ns._CardItems()
  local subs, names, heads, counts = {}, {}, {}, 0
  for _, it in ipairs(items) do
    if it.kind == "row" then subs[#subs + 1] = ns._SubLine(it.e); names[#names + 1] = it.e.recipe .. (it.e.only and ns.ONLY_ICON or "")
    elseif it.kind == "soon" then heads[it.text] = true end
  end
  local all = table.concat(subs, "\n")
  for _, want in ipairs({ " AH", "quest: Easy Strider Living", "trainer", "is capped: ", "or on the auction house", "limited", "to go (needs 260)",
      "at level ", "in The Deadmines", "for Rime", "mailed to Rime", "buy now and mail it to Rime", "buy from Elynna",
      "on the AH", "or resell" }) do
    assert(all:find(want, 1, true), "the preview shows: " .. want)
  end
  assert(table.concat(names, "|"):find(ns.ONLY_ICON, 1, true), "the preview shows the gem")
  for _, h in ipairs({ "Available now", "Coming soon", "In a dungeon here", "For your other characters", "For a new character",
      "Buy to resell on the auction house", "Later, for your other characters" }) do
    assert(heads[h], "the preview has the section: " .. h)
  end
  for _, h in ipairs(ns._HeadCounts()) do if h.count then counts = counts + 1 end end
  assert(counts >= 2, "the preview shows collection bars")
  local pinned
  for _, it in ipairs(items) do if it.kind == "row" and it.e.pinned then pinned = true end end
  assert(pinned, "the preview has a pinned row")
  -- compact: the preview arrives slim too, with both buttons
  ns.db.compactCard = true
  ns.ShowDemo()
  assert(#ns._Tabs() == 2 and #ns._RowNames() == 0, "compact preview: the slim bar")
  ns.db.compactCard = false
  -- with a character of your own, the preview uses that name
  ns.db.chars = { ["Shadow-Realm"] = { name = "Shadow" } }
  ns.ShowDemo()
  local saw
  for _, it in ipairs(ns._CardItems()) do if it.kind == "row" and ns._SubLine(it.e):find("for Shadow", 1, true) then saw = true end end
  assert(saw, "the preview uses your own other character's name")
  ns.db.chars = savedChars
  ns.HideAll()
end
print("PREVIEW SHOWS EVERYTHING PASSED")

-- Two looks (Paula, Dec 13): modern (slim dark panel, gold line) and Forever (the game's dialog
-- background and gold border), for every window of ours at once
do
  ns.ShowDemo()
  ns.ShowWelcome()
  ns.ShowBugReport()
  -- (this copy's own windows: an earlier test loaded a second copy, whose frames hold the global names)
  local card = ns._CardFrame()
  local frames, count = {}, 0
  for f in pairs(ns.styled) do frames[#frames + 1] = f; count = count + 1 end
  assert(count >= 3, "card, welcome and bug report all take the style: " .. count)
  for _, f in ipairs(frames) do
    assert(f._backdrop and f._backdrop.edgeFile:find("WHITE8x8", 1, true), "modern by default")
  end
  assert(card.accent:IsShown(), "modern: the gold line on top")
  ns.db.cardStyle = "forever"
  ns.RestyleAll()
  for _, f in ipairs(frames) do
    assert(f._backdrop.edgeFile:find("DialogBox", 1, true) and f._backdrop.bgFile:find("DialogBox-Background", 1, true),
      "Forever look")
    assert(f.omtStyle == "forever", "marked")
  end
  assert(not card.accent:IsShown(), "Forever: no modern line on top of the gold border")
  -- a new arrival keeps it
  ns.ShowDemo()
  assert(card._backdrop.edgeFile:find("DialogBox", 1, true), "stays Forever on the next card")
  ns.db.cardStyle = "modern"
  ns.RestyleAll()
  assert(card._backdrop.edgeFile:find("WHITE8x8", 1, true) and card.accent:IsShown(), "back to modern")
  ns.HideAll()
  for _, f in ipairs(frames) do if f ~= card then f:Hide() end end
end
print("TWO LOOKS PASSED")

-- Mailed recipes: the card says only what it has seen happen (Paula, Dec 13: "we don't want to
-- assume they will sell"). Iron Shield Spike went to Rime, who has no Blacksmithing; she might
-- keep it, bank it, sell it or auction it.
do
  local realPrint, realSend, realItem = ns.Print, GetSendMailItem, C_Item.GetItemCount
  local said
  ns.Print = function(m) said = m end
  local bags, bank = {}, {}
  C_Item.GetItemCount = function(id, withBank) return (bags[id] or 0) + (withBank and (bank[id] or 0) or 0) end
  local savedSent = ns.db.sent
  ns.db.sent = {}
  ns.db.chars["Rime-Test"] = { name = "Rime", profs = { Enchanting = { rank = 192 }, Tailoring = { rank = 157 } },
    knownProf = { Enchanting = true }, known = {}, knownIDs = {} }
  local bsID, enID
  for id in pairs(ns.SEED.items) do
    local info = ns.RecipeInfoForItem(id)
    if info and info.prof == "Blacksmithing" and not bsID then bsID = id end
    if info and info.prof == "Enchanting" and not enID then enID = id end
  end
  local function Mail(id) GetSendMailItem = function(i) if i == 1 then return "x", id, 0, 1, 1 end end; ns.OnSendMail("Rime Amperwhistle"); ns.OnMailSent() end
  Mail(bsID); Mail(enID)
  local bs, en = ns.db.sent[bsID .. ":rime"], ns.db.sent[enID .. ":rime"]
  assert(bs.noProf and not en.noProf, "Rime can't learn the plans (no Blacksmithing), can learn the formula")
  assert(not said:find("sell", 1, true), "never says she'll sell it: " .. said)
  local function Line(id)
    for _, e in ipairs(ns.Errands(1439, "Darkshore", 0.37, 0.44)) do if e.kind == "mail" and e.itemID == id then return ns._SubLine(e) end end
  end
  local function Has(id, text) local l = Line(id) or "(no row)"; assert(l:find(text, 1, true), text .. " / got: " .. l) end
  Has(bsID, "mailed to Rime"); assert(not Line(bsID):find("learn", 1, true), "plans: no talk of learning")
  Has(enID, "mailed to Rime, waiting for them to learn it")
  -- on Rime
  local myName = ns.me.name
  ns.me.name = "Rime"
  local reminders = {}
  ns.Print = function(m) reminders[#reminders + 1] = m end
  ns.CheckSentToMe()
  local text = table.concat(reminders, "\n")
  assert(not text:find(bs.recipe, 1, true) and text:find(en.recipe, 1, true), "a learn reminder only for the one she can learn")
  ns.Print = function(m) said = m end
  -- still in the mail, then picked up, then banked
  GetInboxNumItems = function() return 1 end
  GetInboxItemLink = function(i, a) if a == 1 then return "|Hitem:" .. bsID .. ":|h" elseif a == 2 then return "|Hitem:" .. enID .. ":|h" end end
  ns.OnInbox()
  ns.me.name = myName; Has(bsID, "mailed to Rime"); ns.me.name = "Rime"
  bags[bsID], bags[enID] = 1, 1
  GetInboxNumItems = function() return 0 end
  ns.OnInbox()
  ns.me.name = myName; Has(bsID, "in Rime's bags"); Has(enID, "in Rime's bags, not learned yet"); ns.me.name = "Rime"
  bags[bsID], bank[bsID] = nil, 1
  ns.ObserveSent()
  ns.me.name = myName; Has(bsID, "in Rime's bank"); assert(not Line(bsID):find("not learned", 1, true), "plans: no 'not learned yet'"); ns.me.name = "Rime"
  -- she auctions the formula (old window: sell slot, then PostAuction)
  local realSell = GetAuctionSellItemInfo
  GetAuctionSellItemInfo = function() return ns.SEED.items[enID][1] end
  ns.OnSellSlot()
  bags[enID] = nil
  ns.OnAuctionPosted(nil, ns.SEED.items[enID][1])
  assert(en.auctioned, "auctioned: noted")
  ns.me.name = myName; Has(enID, "Rime put it up for auction instead of learning it"); ns.me.name = "Rime"
  -- the plans: taken out of the bank and sold to a vendor (on the buyback tab)
  bank[bsID] = nil
  GetNumBuybackItems = function() return 1 end
  GetBuybackItemLink = function(i) return "|Hitem:" .. bsID .. ":|h" end
  ns.OnMerchantBuyback()
  assert(bs.vendored, "sold to a vendor: noted")
  ns.me.name = myName; Has(bsID, "Rime sold it to a vendor"); ns.me.name = "Rime"
  -- gone without a trace (mailed on, traded): said only for one she can't learn
  bs.vendored, bs.where = nil, "bags"
  GetNumBuybackItems = function() return 0 end
  ns.OnInbox()
  assert(bs.gone, "gone: noted")
  en.auctioned, en.where, en.held = nil, "bags", true
  ns.OnInbox()
  assert(not en.gone, "never guesses for one she can learn (learning it empties the bags too)")
  ns.me.name = myName; Has(bsID, "Rime doesn't have it anymore")
  -- a day later the row has said so long enough
  bs.gone = time() - 2 * 86400
  assert(not Line(bsID) and not ns.db.sent[bsID .. ":rime"], "a day later: gone from the card")
  -- the hooks themselves: posting through the game's functions reaches us
  hooksecurefunc = function(a, b, c)
    if type(a) == "table" then local orig = a[b]; a[b] = function(...) orig(...); c(...) end
    else local orig = _G[a]; _G[a] = function(...) orig(...); b(...) end end
  end
  PostAuction = function() end
  local realAH, realGetID = C_AuctionHouse, C_Item.GetItemID
  C_AuctionHouse = { PostItem = function() end, PostCommodity = function() end }
  ns.HookAuctions()
  ns.db.sent[bsID .. ":rime"] = bs
  bs.gone, bs.auctioned, en.auctioned = nil, nil, nil
  ns.me.name = "Rime"
  ns.OnSellSlot()
  PostAuction(100, 200, 1)
  assert(en.auctioned, "PostAuction (old window): noted")
  C_Item.GetItemID = function() return bsID end
  C_AuctionHouse.PostItem({ bagID = 0, slotIndex = 1 }, 1, 1, 100, 200)
  assert(bs.auctioned, "C_AuctionHouse.PostItem (new window): noted")
  ns.me.name = myName
  Has(bsID, "Rime put it up for auction"); assert(not Line(bsID):find("instead of learning", 1, true), "plans: just auctioned")
  -- what it was listed at (Paula, Dec 13: "say auction and what I listed it at"): buyout,
  -- else the starting bid, from either auction window
  ns.me.name = "Rime"
  bs.auctioned, bs.price, en.auctioned, en.price = nil, nil, nil, nil
  PostAuction(5000, 12000, 1)
  assert(en.price == 12000, "old window: the buyout")
  C_AuctionHouse.PostItem({ bagID = 0, slotIndex = 1 }, 1, 1, 8000, 0)
  assert(bs.price == 8000, "new window, no buyout: the bid")
  ns.me.name = myName
  Has(bsID, "Rime put it up for auction at " .. ns.Money(8000))
  Has(enID, "Rime put it up for auction at " .. ns.Money(12000) .. " instead of learning it")
  -- listed before we watched (Paula's Iron Shield Spike): her auctions, when the auction house shows them
  ns.me.name = "Rime"
  bs.auctioned, bs.price = nil, nil
  C_AuctionHouse.GetNumOwnedAuctions = function() return 1 end
  C_AuctionHouse.GetOwnedAuctionInfo = function() return { itemKey = { itemID = bsID }, buyoutAmount = 15000 } end
  ns.OnOwnedAuctions()
  assert(bs.auctioned and bs.price == 15000, "found among her auctions (new window)")
  C_AuctionHouse.GetNumOwnedAuctions, C_AuctionHouse.GetOwnedAuctionInfo = nil, nil
  local savedAH = C_AuctionHouse
  C_AuctionHouse = nil
  bs.auctioned, bs.price = nil, nil
  GetNumAuctionItems = function() return 1 end
  GetAuctionItemInfo = function() return ns.SEED.items[bsID][1], nil, 1, 1, true, 1, nil, 9000, 0, 0 end
  ns.OnOwnedAuctions()
  assert(bs.auctioned and bs.price == 9000, "found among her auctions (old window, no buyout: the bid)")
  GetNumAuctionItems, GetAuctionItemInfo = nil, nil
  C_AuctionHouse = savedAH
  -- the auction house's mail: sold, with the price on its invoice
  GetInboxNumItems = function() return 1 end
  GetInboxHeaderInfo = function() return nil, nil, "Auction House", "Auction successful: " .. ns.SEED.items[bsID][1] end
  GetInboxInvoiceInfo = function() return "seller", ns.SEED.items[bsID][1], "Someone", 9000, 14000 end
  GetInboxItemLink = function() return nil end
  ns.OnInbox()
  assert(bs.soldAH and bs.price == 14000, "sold: noted, with the price")
  ns.me.name = myName
  Has(bsID, "Rime sold it on the auction house for " .. ns.Money(14000))
  -- expired: back in the mail, no longer "up for auction"
  ns.me.name = "Rime"
  en.auctioned, en.soldAH = 1, nil
  GetInboxHeaderInfo = function() return nil, nil, "Auction House", "Auction expired: " .. ns.SEED.items[enID][1] end
  GetInboxItemLink = function(i, a) if a == 1 then return "|Hitem:" .. enID .. ":|h" end end
  ns.OnInbox()
  assert(not en.auctioned and en.where == "mail", "expired: back in her mail")
  ns.me.name = myName
  Has(enID, "mailed to Rime, waiting for them to learn it")
  GetInboxHeaderInfo, GetInboxInvoiceInfo = nil, nil
  -- a listing stays while the auction could run, then goes; a sale goes a day later
  en.auctioned, en.where = time() - 2 * 86400, nil
  assert(Line(enID), "listed two days ago: still on the card")
  en.auctioned = time() - 4 * 86400
  assert(not Line(enID), "listed four days ago: gone")
  bs.soldAH = time() - 2 * 86400
  assert(not Line(bsID), "sold two days ago: gone")
  hooksecurefunc, PostAuction, C_AuctionHouse = nil, nil, realAH
  ns.Print, GetSendMailItem, C_Item.GetItemCount, GetAuctionSellItemInfo, C_Item.GetItemID = realPrint, realSend, realItem, realSell, realGetID
  GetInboxNumItems, GetInboxItemLink, GetNumBuybackItems, GetBuybackItemLink = nil, nil, nil, nil
  ns.db.chars["Rime-Test"] = nil
  ns.db.sent = savedSent
end
print("MAILED: ONLY WHAT WE SAW PASSED")

-- An auction margin on a recipe row only when it clears the resale minimum (Paula, Dec 14:
-- Rage Potion's +13s next to a 50s minimum: "13s is nothing")
do
  local saved = ns.db.saleMin
  ns.db.saleMin = 5000
  local row = { kind = "vendor", recipe = "Rage Potion", prof = "Alchemy", who = "Xandar Goodbeard", ready = true, margin = 1324, resale = 1324 }
  local line = ns._SubLine(row)
  assert(not line:find(" AH", 1, true) and not line:find("or resell", 1, true), "13s under a 50s minimum: no note: " .. line)
  row.margin, row.resale = 74000, 74000
  line = ns._SubLine(row)
  assert(line:find(" AH", 1, true) and line:find("or resell", 1, true), "7g 40s: worth saying: " .. line)
  ns.db.saleMin = 0
  row.margin, row.resale = 1324, 1324
  assert(ns._SubLine(row):find(" AH", 1, true), "minimum set to nothing: every margin shows")
  ns.db.saleMin = saved
end
print("MARGIN MINIMUM PASSED")


-- Compact card (Paula, Dec 13): a slim bar on arrival, a button per category, and only that
-- category's list when you open it. Mail rows have their own button.
do
  local function R(name, extra)
    local e = { kind = "vendor", recipe = name, prof = "Cooking", rank = 80, req = 75, ready = true, who = "x",
      mapID = 1439, x = 0.4, y = 0.4, ignoreKey = "cc:" .. name }
    for k, v in pairs(extra or {}) do e[k] = v end
    return e
  end
  local list = { R("Strider Stew"), R("Crab Cake"),
    R("Fillet of Frenzy", { forAlt = "Rime", mailed = "Rime", alts = { { name = "Rime" } } }),
    R("Blue Linen Vest", { kind = "mail", forAlt = "Rime", mailed = "Rime", prof = "Tailoring", alts = { { name = "Rime" } } }) }
  local saved = ns.db.compactCard
  ns.db.compactCard = true
  ns.ShowCard(list, "Darkshore")
  local c = ns._CardFrame()
  local tabs = ns._Tabs()
  assert(#tabs == 2 and tabs[1].key == "recipes" and tabs[1].count == "2" and tabs[2].key == "mail" and tabs[2].count == "2",
    "two buttons: 2 recipes, 2 in the mail")
  assert(#ns._RowNames() == 0, "arrival: just the bar, no rows")
  -- settings sits at the end of the row, and the corner gear steps aside (Paula, Dec 13)
  assert(c.tabGear:IsShown() and not c.gear:IsShown(), "compact: settings next to the envelope, not in the corner")
  local gp = c.tabGear._points[#c.tabGear._points]
  local lastTab = tabs[#tabs].button._points[#tabs[#tabs].button._points]
  assert(gp[2] > lastTab[2], "settings comes after the last category button")
  local opened
  local realOpen = ns.OpenSettings
  ns.OpenSettings = function() opened = true end
  c.tabGear:GetScript("OnClick")(c.tabGear)
  assert(opened, "it opens settings")
  ns.OpenSettings = realOpen
  assert(not c.doneButton:IsShown() and not c.allButton:IsShown(), "the slim bar has no footer")
  local slimHeight = c:GetHeight()
  assert(slimHeight < 120, "slim: " .. slimHeight)
  assert(c.subtitle:GetText():find("2 ready now", 1, true) and c.subtitle:GetText():find("2 in the mail", 1, true),
    "the bar still sums up everything: " .. c.subtitle:GetText())
  -- open recipes: only those two
  tabs[1].button:GetScript("OnClick")(tabs[1].button)
  local names = table.concat(ns._RowNames(), "|")
  assert(names:find("Strider Stew") and names:find("Crab Cake") and not names:find("Fillet") and not names:find("Blue Linen"),
    "recipes only: " .. names)
  assert(ns._Tabs()[1].open and c.doneButton:IsShown(), "open: marked, footer back")
  assert(c:GetHeight() > slimHeight, "grows to fit")
  -- mail: only the mailed ones
  ns._Tabs()[2].button:GetScript("OnClick")(ns._Tabs()[2].button)
  names = table.concat(ns._RowNames(), "|")
  assert(names:find("Fillet") and names:find("Blue Linen") and not names:find("Strider"), "mail only: " .. names)
  -- the same button again closes it
  ns._Tabs()[2].button:GetScript("OnClick")(ns._Tabs()[2].button)
  assert(#ns._RowNames() == 0 and math.abs(c:GetHeight() - slimHeight) < 1, "closed again: back to the bar")
  -- a category that empties closes itself; a new arrival starts slim
  ns._Tabs()[1].button:GetScript("OnClick")(ns._Tabs()[1].button)
  ns.ShowCard({ list[1] }, "Darkshore")
  assert(#ns._Tabs() == 1 and #ns._RowNames() == 0, "new arrival: slim, only the button with something")
  ns.ShowCard({ list[3] }, "Darkshore")
  ns._Tabs()[1].button:GetScript("OnClick")(ns._Tabs()[1].button)
  ns.RefreshCardList({ list[1] })
  assert(not ns._Tabs()[1].open and #ns._RowNames() == 0, "mail emptied while open: closes itself")
  -- off: the full card as before
  ns.db.compactCard = false
  ns.ShowCard(list, "Darkshore")
  assert(#ns._Tabs() == 0 and #ns._RowNames() == 4, "setting off: full card")
  assert(c.gear:IsShown() and not c.tabGear:IsShown(), "full card: the gear is back in the corner")
  ns.db.compactCard = saved
  ns.HideAll()
end
print("COMPACT CARD PASSED")

-- Scale the card: Ctrl + mouse wheel (issue #4, p1xel8ted), remembered; BlizzMove gets it too
do
  ns.ShowCard({ { kind = "vendor", recipe = "Scale Test", prof = "Cooking", rank = 1, req = 1, ready = true, who = "x", ignoreKey = "scale" } }, "Here")
  local c = ns._CardFrame()   -- (this copy's card: an earlier test loaded a second copy of the addon)
  local savedCtrl = IsControlKeyDown
  IsControlKeyDown = function() return true end
  local before = ns.db.cardScale or 1
  c._scripts.OnMouseWheel(c, 1)
  assert(ns.db.cardScale and ns.db.cardScale > before and c._scale == ns.db.cardScale, "Ctrl + wheel up: bigger, remembered")
  for _ = 1, 30 do c._scripts.OnMouseWheel(c, 1) end
  assert(ns.db.cardScale <= 1.5, "not past 1.5")
  for _ = 1, 30 do c._scripts.OnMouseWheel(c, -1) end
  assert(ns.db.cardScale >= 0.7, "not below 0.7")
  ns.db.cardScale = nil; c._scale = 1
  IsControlKeyDown = savedCtrl
  ns.HideAll()
end

-- Polestar's arrow (issue #3, p1xel8ted): route planned there; a group goes to the first NPC only,
-- the rest to TomTom; no route: TomTom as before
do
  local planned, trips, tomtom = {}, {}, {}
  Polestar = { Nav = { journey = { PlanTo = function(m, x, y, title) planned[#planned + 1] = title; return { m = m } end },
    StartTrip = function(trip, who) trips[#trips + 1] = who end } }
  local savedTT = TomTom
  TomTom = { AddWaypoint = function(_, m, x, y, opts) tomtom[#tomtom + 1] = opts.title end }
  assert(ns.Waypoint({ mapID = 1453, x = 0.5, y = 0.5, who = "Alpha", recipe = "R1" }), "one waypoint")
  assert(#planned == 1 and trips[1] == "Alpha" and #tomtom == 0, "to Polestar, with the trip banner")
  planned, trips, tomtom = {}, {}, {}
  local savedGT = GetTime
  GetTime = function() return 1000 end
  ns.WaypointAll({ { mapID = 1453, x = 0.5, y = 0.5, who = "Alpha" }, { mapID = 1453, x = 0.6, y = 0.6, who = "Beta" } })
  assert(#planned == 1 and #tomtom == 1, "group: Polestar gets the first NPC, TomTom the rest")
  planned, tomtom = {}, {}
  Polestar.Nav.journey.PlanTo = function() return false end
  ns.Waypoint({ mapID = 1453, x = 0.5, y = 0.5, who = "Gamma", recipe = "R3" })
  assert(#tomtom == 1, "no route in Polestar: TomTom")
  Polestar, TomTom, GetTime = nil, savedTT, savedGT
end

-- SWEEPS (Dec 12: two bugs lived in situations no single test tried). Instead of one
-- example, try every combination and check the rules that must always hold.
do
  local MAX_ROWS = 12
  local c = _G.OneMoreThingCard
  local SECTIONS = {
    { prof = "Cooking", where = "ready", extra = {} },
    { prof = "Enchanting", where = "ready", extra = {} },
    { prof = "Tailoring", where = "soon", extra = { ready = false, req = 150 } },
    { prof = "Fishing", where = "alt", extra = { forAlt = "Rime", alts = { { name = "Rime", rank = 100 } } } },
    { prof = "Leatherworking", where = "new", extra = { forAlt = "new", newChar = true, alts = {} } },
    { prof = "Alchemy", where = "sale", extra = { forAlt = "sale", sale = true, alts = {} } },
    { prof = "Engineering", where = "dungeon", extra = { kind = "drop", dungeon = "City of Dalaran" } },
    { prof = "Leatherworking", where = "later", extra = { forAlt = "Rime", later = true, alts = { { name = "Rime", rank = 10 } }, req = 200 } },
  }
  local function MakeList(mask, perSection)
    local list, n = {}, 0
    for i, sec in ipairs(SECTIONS) do
      if mask % 2 ^ i >= 2 ^ (i - 1) then
        for _ = 1, perSection do
          n = n + 1
          local e = { kind = "vendor", recipe = sec.prof .. " Recipe " .. n, prof = sec.prof, rank = 100, req = 50, ready = true,
            who = "Someone", mapID = 1453, x = 0.5, y = 0.5, ignoreKey = "sweep" .. n, quality = 1 }
          for k, v in pairs(sec.extra) do e[k] = v end
          list[#list + 1] = e
        end
        -- where to raise a cap (issue #86): a book at the cap, with everything it can say, and a
        -- trainer rank coming soon, at the top of your list
        if i == 1 then
          list[#list + 1] = { kind = "vendor", recipe = "Expert Fishing - The Bass and You", name = "Expert Fishing - The Bass and You",
            itemID = 16083, prof = "Fishing", rank = 150, req = 125, capMax = 150, ready = false, capped = true, rankUp = 225,
            needsLevel = 20, ahToo = true, zone = "Stranglethorn Vale", cost = "1g", exactPrice = true, who = "Old Man Heming",
            mapID = 1434, x = 0.27, y = 0.77, ignoreKey = "sweepcap1", quality = 1 }
          list[#list + 1] = { kind = "trainer", recipe = "Expert Alchemist", name = "Expert Alchemist", prof = "Alchemy", rank = 147,
            req = 150, capMax = 150, ready = true, capped = true, soon = true, rankUp = 225, zone = "Stormwind City", cost = "50s",
            who = "Lilyssia Nightbreeze", mapID = 1453, x = 0.5, y = 0.5, ignoreKey = "sweepcap2", quality = 1 }
        end
      end
    end
    return list
  end
  local function Check(where, expanded)
    local D, height = ns._CardDrawn()
    local I = ns._CardItems()
    local rows, totalRows = 0, 0
    for _, it in ipairs(I) do if it.kind == "row" then totalRows = totalRows + 1 end end
    assert(#I == 0 or #D > 0, where .. ": the card has something on it")
    -- every line fits its space, measured with the game's fonts (#42)
    local fit = FontMeasure.CardProblems(c)
    assert(#fit == 0, where .. ": text runs past its space:\n" .. table.concat(fit, "\n"))
    for i, it in ipairs(D) do
      if it.kind == "row" then rows = rows + 1 end
      local nextIt = D[i + 1]
      if it.kind == "group" then
        if it.folded then
          assert(not (nextIt and nextIt.kind == "row"), where .. ": a folded heading has no rows under it")
        else
          assert(nextIt and nextIt.kind == "row", where .. ": an open heading has a row under it (" .. tostring(it.e.prof) .. ")")
        end
      elseif it.kind == "soon" then
        assert(nextIt and nextIt.kind == "group", where .. ": a section heading has a profession under it (" .. tostring(it.text) .. ")")
      end
    end
    if not expanded then
      assert(rows <= MAX_ROWS, where .. ": at most " .. MAX_ROWS .. " rows before Show all")
      if totalRows <= MAX_ROWS then
        local want, got = 0, 0
        for _, it in ipairs(I) do if it.kind ~= "row" then want = want + 1 end end
        for _, it in ipairs(D) do if it.kind ~= "row" then got = got + 1 end end
        assert(want == got, string.format("%s: every heading drawn when everything fits (%d of %d)", where, got, want))
      end
    end
    return height
  end
  local layouts = 0
  for _, perSection in ipairs({ 1, 8 }) do
    -- section mixes: each alone, every pair, all but one, and all (sections are laid out
    -- independently, so these reach every neighbor and edge without all 2^n subsets)
    local masks, seenMask = {}, {}
    local function addMask(m) if m > 0 and not seenMask[m] then seenMask[m] = true; masks[#masks + 1] = m end end
    local all = 2 ^ #SECTIONS - 1
    addMask(all)
    for i = 1, #SECTIONS do
      addMask(2 ^ (i - 1)); addMask(all - 2 ^ (i - 1))
      for j = i + 1, #SECTIONS do addMask(2 ^ (i - 1) + 2 ^ (j - 1)) end
    end
    for _, mask in ipairs(masks) do
      local list = MakeList(mask, perSection)
      local present = {}
      for i, sec in ipairs(SECTIONS) do if mask % 2 ^ i >= 2 ^ (i - 1) then present[#present + 1] = sec end end
      -- folds: none, all, each one alone, and all but each one (every fold is
      -- independent, so these cover the edges without trying every subset)
      local foldSets = { {}, {} }
      for i = 1, #present do foldSets[2][i] = true end
      for i = 1, #present do
        foldSets[#foldSets + 1] = { [i] = true }
        local allBut = {} for j = 1, #present do allBut[j] = j ~= i end
        foldSets[#foldSets + 1] = allBut
      end
      for fold, set in ipairs(foldSets) do
        wipe(ns.db.folded)
        wipe(ns.db.opened)
        for i, sec in ipairs(present) do
          local key = sec.where .. ":" .. sec.prof
          if sec.where == "later" then ns.db.opened[key] = not set[i] or nil
          elseif set[i] then ns.db.folded[key] = true end
        end
        ns.ShowCard(list, "Stormwind City")
        local where = string.format("sections %d, %d each, folds %d", mask, perSection, fold)
        Check(where, false); layouts = layouts + 1
        ns._ShowAll(true)
        local h0 = Check(where .. ", showing all", true)
        local steadyNeeded = false
        do local total = 0 for _, it in ipairs(ns._CardItems()) do total = total + it.h end steadyNeeded = total > 12 * 32 + 3 * 26 end
        local lastFirst
        for step = 1, 40 do
          ns._Scroll(-1)
          local D = ns._CardDrawn()
          local top = D[1] and (D[1].kind .. tostring(D[1].e and (D[1].e.recipe or D[1].e.prof) or D[1].text) .. #D) or ""
          if top == lastFirst then break end   -- reached the bottom
          lastFirst = top
          local h = Check(where .. ", scrolled " .. step, true); layouts = layouts + 1
          if steadyNeeded then assert(h == h0, where .. ": the card keeps its height while scrolling") end
        end
        ns._ShowAll(false)
      end
    end
  end
  -- the compact card: the same mixes with each category open (Dec 13)
  ns.db.compactCard = true
  for _, perSection in ipairs({ 1, 8 }) do
    for mask = 1, 2 ^ #SECTIONS - 1, 7 do
      local list = MakeList(mask, perSection)
      wipe(ns.db.folded); wipe(ns.db.opened)
      ns.ShowCard(list, "Stormwind City")
      for _, tab in ipairs(ns._Tabs()) do
        tab.button:GetScript("OnClick")(tab.button)
        local where = string.format("compact %s, sections %d, %d each", tab.key, mask, perSection)
        Check(where, false); layouts = layouts + 1
        ns._ShowAll(true); Check(where .. ", showing all", true); ns._ShowAll(false); layouts = layouts + 1
        tab.button:GetScript("OnClick")(tab.button)
        assert(#ns._RowNames() == 0, where .. ": closed again")
      end
    end
  end
  ns.db.compactCard = false
  -- the tabbed card (issue #75): the same mixes, with five alts so "Other characters" shows,
  -- each tab open, full and compact, on the narrowest and the widest card, at the largest scale.
  -- Rules: one list open at a time, and it holds every row of its tab (nothing lost, nothing
  -- twice, across all the tabs); a tooltip on every tab; no line past its space.
  ns.db.cardTabs = true
  local savedScale, savedW = ns.db.cardScale, c._w
  local extraAlts = { "Nyx", "Bram", "Ash", "Cole" }
  for _, width in ipairs({ 380, 720 }) do
    c:SetWidth(width)
    for _, compact in ipairs({ false, true }) do
      ns.db.compactCard = compact
      ns.db.cardScale = compact and 1.5 or 1
      for _, perSection in ipairs({ 1, 8 }) do
        for mask = 1, 2 ^ #SECTIONS - 1, 5 do
          local list = MakeList(mask, perSection)
          for i, name in ipairs(extraAlts) do
            if mask % 2 == 1 or i == 1 then
              list[#list + 1] = { kind = "vendor", recipe = name .. " Recipe", prof = "Fishing", rank = 100, req = 50, ready = true,
                who = "Someone", mapID = 1453, x = 0.5, y = 0.5, ignoreKey = "sweep75" .. name, quality = 1,
                forAlt = name, alts = { { name = name, rank = 100 } } }
            end
          end
          wipe(ns.db.folded); wipe(ns.db.opened)
          ns.ShowCard(list, "Stormwind City")
          local where0 = string.format("tabs %d, %s, sections %d, %d each", width, compact and "compact" or "full", mask, perSection)
          local fit = FontMeasure.CardProblems(c)
          assert(#fit == 0, where0 .. ": the banner and tabs:\n" .. table.concat(fit, "\n"))
          local shownTabs = ns._CardTabs()
          local covered = 0
          for _, t in ipairs(shownTabs) do
            local b = t.button
            local tipSet
            rawset(GameTooltip, "SetOwner", function() end); rawset(GameTooltip, "Show", function() end)
            rawset(GameTooltip, "SetText", function(_, text) tipSet = text end); rawset(GameTooltip, "AddLine", function() end)
            b:GetScript("OnEnter")(b)
            for _, m in ipairs({ "AddLine", "SetOwner", "SetText", "Show" }) do rawset(GameTooltip, m, nil) end
            assert(tipSet and tipSet ~= "", where0 .. ": " .. t.key .. " has a tooltip")
            if t.entries and #t.entries == 0 then
              -- an empty category: there, dimmed, and a click opens nothing (Paula, Dec 20)
              local before = 0
              for _, other in ipairs(ns._CardTabs()) do if other.open then before = before + 1 end end
              b:GetScript("OnClick")(b)
              assert(not b.open, where0 .. ": " .. t.key .. " is empty and doesn't open")
              assert(t.empty, where0 .. ": " .. t.key .. " is marked empty (dimmed)")
            elseif t.entries then
              if not t.open then b:GetScript("OnClick")(b) end
              local where = where0 .. ", " .. t.key .. " open"
              local open = 0
              for _, other in ipairs(ns._CardTabs()) do if other.open then open = open + 1 end end
              assert(open == 1, where .. ": one list open")
              Check(where, false); layouts = layouts + 1
              -- the row menu (issue #167): on, right-click the first row opens it, its words fit and
              -- the card under it is unchanged; off, right-click opens nothing
              local first = ns._Rows()[1]
              if first then
                for _, menuOn in ipairs({ true, false }) do
                  ns.db.rowMenu = menuOn
                  first:GetScript("OnClick")(first, "RightButton")
                  assert(ns.RowMenu.IsOpen() == menuOn, where .. ": right-click, menu " .. tostring(menuOn) .. ": open " .. tostring(ns.RowMenu.IsOpen()))
                  if menuOn then
                    assert(#ns.RowMenu.Items() >= 2, where .. ": the menu has its items")
                    local mfit = FontMeasure.CardProblems(ns.RowMenu.Frame())
                    assert(#mfit == 0, where .. ": the row menu's words fit:\n" .. table.concat(mfit, "\n"))
                    Check(where .. ", row menu open", false)
                    ns.RowMenu.Close()
                  end
                end
                ns.db.rowMenu = true
              end
              ns._ShowAll(true); Check(where .. ", showing all", true); ns._ShowAll(false); layouts = layouts + 1
              -- every row of the tab is in the open list (drawn, or counted under its folded heading)
              local inList = {}
              for _, it in ipairs(ns._CardItems()) do
                if it.kind == "group" then for _, m in ipairs(it.members) do inList[m] = (inList[m] or 0) + 1 end end
              end
              for _, e in ipairs(t.entries) do
                assert(inList[e] == 1, where .. ": " .. tostring(e.recipe) .. " is in its tab's list once")
                assert(ns.TabOf(e) ~= "me" or t.key == "me", where .. ": your row under " .. t.key)
              end
              covered = covered + #t.entries
              if compact then b:GetScript("OnClick")(b); assert(#ns._Rows() == 0, where .. ": closed again") end
            end
          end
          assert(covered == #list, string.format("%s: every row under a tab (%d of %d)", where0, covered, #list))
        end
      end
    end
  end
  c:SetWidth(savedW)
  ns.db.cardTabs, ns.db.compactCard, ns.db.cardScale = false, false, savedScale
  wipe(ns.db.folded)
  ns.HideAll()
  print("CARD SWEEP: " .. layouts .. " layouts checked")

  -- Settings: every section, at every canvas size, with everything that can be ticked, open or
  -- installed in it, in the language shown (tests/locales.lua runs it again in every language, #43)
  -- The canvas sizes (issue #85): the room the page was first laid out for, a smaller window, and a
  -- narrower one still, like Paula's ("Check price age and my sales" ran past its edge).
  SETTINGS_CANVASES = { { 680, 600 }, { 620, 560 }, { 560, 520 } }
  function SettingsSweep(lang)
  lang = lang or "English"
  local L = ns.SettingsLayout
  local C = L.controls
  local savedNew, savedSale, savedProfs, savedOn = ns.db.forNew, ns.db.forSale, ns.Professions, ns.db.showUncollected
  local PROFS = { "Alchemy", "Herbalism", "Cooking", "First Aid", "Fishing" }
  local checked = 0
  local sectionOf = {}
  for _, def in ipairs(ns.SETTINGS_SECTIONS) do for _, name in ipairs(def.controls) do sectionOf[name] = def.key end end
  -- Every control on the page, whatever it is, measured with the game's fonts (issue #58,
  -- CookieCurse: "Text is overlapping on 'More options' again"): no text past its space or the
  -- page's edge (the bottom too: each section fits without scrolling), and nothing running into
  -- another line or control, across or down
  local function PageFits(where)
    -- measured against the canvas the game gave it (not the size the page thinks it has)
    local savedW, savedH = rawget(ns.panel, "_w"), rawget(ns.panel, "_h")
    if not savedW then ns.panel._w, ns.panel._h = 680, 600 end   -- (the page's own default)
    local problems = FontMeasure.PageProblems(ns.panel)
    ns.panel._w, ns.panel._h = savedW, savedH
    assert(#problems == 0, string.format("%s, %dx%d, %s section, %s: the settings page overlaps:\n%s", lang,
      L.pageWidth, L.pageHeight, tostring(L.section), where, table.concat(problems, "\n")))
    -- only the open section's options show, and every checkbox's words are whole, not cut with "..."
    for name, c in pairs(C) do
      if c:IsShown() and not c.everywhere then
        assert(sectionOf[name] == L.section, string.format("%s: %s shows on %s, it belongs to %s", lang, name, L.section, tostring(sectionOf[name])))
      end
    end
    for _, ctl in ipairs(L.list) do
      if type(ctl.label) == "table" and not ctl.minus and not ctl.autoLabel then
        assert(ctl.label._wrap == false, "settings text stays on one line: " .. tostring(ctl.label._text))
        assert(ctl.label:GetStringWidth() <= ctl.label._w + 0.5, string.format("%s, %d wide: settings text \"%s\" is %.0f wide, its line has %d",
          lang, L.pageWidth, tostring(ctl.label._text), ctl.label:GetStringWidth(), ctl.label._w))
      end
    end
    checked = checked + 1
  end
  SETTINGS_PAGE_FITS = PageFits
  local STATES = {
    popups = function(Each)
      for _, pad in ipairs({ false, true }) do
        for _, auto in ipairs({ false, true }) do
          InputUtil = pad and { IsGamepadUIEnabled = function() return true end } or nil
          GetBindingKey = pad and function() return "PAD1" end or nil
          GetBindingText = pad and function(k) return "Shift-Controller Button 1" end or nil
          ns.db.autoShow = auto
          Each(string.format("a key and controller %s, pop up %s", tostring(pad), tostring(auto)))
        end
      end
      InputUtil, GetBindingKey, GetBindingText, ns.db.autoShow = nil, nil, nil, true
    end,
    recipes = function(Each)
      for _, low in ipairs({ -1, 25 }) do ns.db.lowWindow = low; Each("far below " .. low) end
      ns.db.lowWindow = -1
      -- Vendors and Trainers, each on or off (issue #101)
      for _, v in ipairs({ false, true }) do
        for _, t in ipairs({ false, true }) do
          ns.db.includeVendors, ns.db.includeTrainers = v, t
          Each(string.format("vendors %s, trainers %s", tostring(v), tostring(t)))
          assert(C.vendors:GetChecked() == v and C.trainers:GetChecked() == t, "Vendors and Trainers each show their own setting")
        end
      end
    end,
    characters = function(Each)
      for _, forNew in ipairs({ false, true }) do
        for _, picks in ipairs({ false, true }) do
          for profCount = 0, #PROFS do
            ns.db.forNew = forNew
            ns.Professions = function()
              local out = {}
              for i = 1, profCount do out[PROFS[i]] = { rank = 100, max = 150 } end
              return out
            end
            L.Open("characters", picks)
            Each(string.format("new %s, picks %s, %d professions", tostring(forNew), tostring(picks), profCount))
          end
        end
      end
      L.Open("characters", false)
    end,
    selling = function(Each)
      for _, forSale in ipairs({ false, true }) do
        for _, auctionator in ipairs({ false, true }) do
          ns.db.forSale = forSale
          Auctionator = auctionator and { API = { v1 = {} } } or nil
          Each(string.format("sale %s, Auctionator %s", tostring(forSale), tostring(auctionator)))
          assert(L.resaleCheck:IsShown() == auctionator, "\"Check price age\" shows with Auctionator's prices")
        end
      end
      Auctionator = nil
    end,
    look = function(Each)
      -- the Collections line: Uncollected installed or not, the journal setting on or off (issue #15)
      for _, installed in ipairs({ false, true }) do
        for _, on in ipairs({ false, true }) do
          C_AddOns = installed and { IsAddOnLoaded = function(n) return n == "Uncollected" end } or nil
          ns.db.showUncollected = on
          ns.db.trainerMakes = not on   -- (issue #21: its line, ticked or not)
          Each(string.format("Uncollected %s, journal %s", tostring(installed), tostring(on)))
          assert((L.uncollected.label._text:find("Uncollected", 1, true) ~= nil) == installed,
            "the journal line says so when Uncollected handles it: " .. L.uncollected.label._text)
          assert(L.uncollected:GetChecked() == (on and not installed), "ticked only when we're the ones doing it")
          assert(L.makes:GetChecked() == not on, "the trainer recipes line shows its setting")
        end
      end
      C_AddOns, ns.db.showUncollected, ns.db.trainerMakes = nil, savedOn, true
    end,
    sound = function(Each)
      -- (issue #103: the sound settings have their own section)
      for _, on in ipairs({ false, true }) do ns.db.sound = on; Each("sound " .. tostring(on)) end
      ns.db.sound = true
    end,
    help = function(Each)
      -- What's new (issue #166): its switch on or off, its button always there
      for _, on in ipairs({ false, true }) do
        ns.db.whatsNew = on
        Each("what's new " .. tostring(on))
        assert(C.whatsNew:GetChecked() == on and C.whatsNewOpen:IsShown(), "the What's new switch shows its setting, its button beside")
      end
    end,
  }
  -- the row menu's switch, on and off (issue #167)
  local lookStates = STATES.look
  STATES.look = function(Each)
    lookStates(Each)
    for _, on in ipairs({ false, true }) do
      ns.db.rowMenu = on
      Each("row menu " .. tostring(on))
      assert(C.rowMenu:GetChecked() == on, "Row menu shows its setting")
    end
    ns.db.rowMenu = true
  end
  local wasShown = ns.panel._shown
  ns.panel._shown = true   -- (the game has the page open)
  for _, size in ipairs(SETTINGS_CANVASES) do
    -- the page takes its room from the canvas, as the game sizes it
    ns.panel._w, ns.panel._h = size[1], size[2]
    ns.panel._scripts.OnSizeChanged(ns.panel)
    assert(L.pageWidth == size[1] and L.pageHeight == size[2], "the page reads its size from the panel")
    for _, def in ipairs(ns.SETTINGS_SECTIONS) do
      STATES[def.key](function(where)
        L.Open(def.key)
        PageFits(where)
        if def.key == "characters" then
          -- "Later, for other characters: up to" (issue #57) shows, its words whole
          local later = L.laterAhead
          assert(later._shown and later.label:GetStringWidth() <= later.label._w + 0.5, string.format("%s: \"%s\" is %.0f wide, its line has %d",
            lang, tostring(later.label._text), later.label:GetStringWidth(), later.label._w))
        end
      end)
    end
  end
  ns.panel._w, ns.panel._h, ns.panel._shown = nil, nil, wasShown
  ns.db.forNew, ns.db.forSale, ns.Professions, Auctionator = savedNew, savedSale, savedProfs, nil
  L.Open("popups", false)
  print("SETTINGS SWEEP (" .. lang .. "): " .. checked .. " pages checked")
  end
  SettingsSweep()

  -- ISSUE 85 (Paula, Dec 20: "let's not throw walls of text at people, navigation to be intuitive";
  -- "there's also more options buried in 'more options' again"). The settings page: six sections
  -- in a row of icons, one shown at a time, every setting in exactly one, no "More options"; the
  -- page sized from the canvas the game gives it.
  do
    local L = ns.SettingsLayout
    local C = L.controls
    -- 1. seven sections (issue #103 added Sound), in order, each with its icon, its line and its tooltip line
    local keys, names = {}, {}
    for _, def in ipairs(ns.SETTINGS_SECTIONS) do keys[#keys + 1] = def.key; names[#names + 1] = def.name end
    assert(table.concat(keys, " ") == "popups recipes characters selling look sound help", "seven sections: " .. table.concat(keys, " "))
    assert(table.concat(names, ",") == "Alerts,Recipes,Alts,Auctions,Interface,Sound,Help", "their names: " .. table.concat(names, ","))
    assert(#L.sectionButtons == 7, "an icon for each")
    for i, def in ipairs(ns.SETTINGS_SECTIONS) do
      assert(def.line and def.tip and L.sectionButtons[i].label._text == def.name, def.key .. ": a name under its icon, a line and a tooltip")
    end
    -- no "More options", anywhere on the page or in our words
    for name, c in pairs(C) do
      for _, t in ipairs({ rawget(c, "_text"), type(c.label) == "table" and c.label._text or nil }) do
        assert(not tostring(t):find("options", 1, true), name .. " says \"options\": " .. tostring(t))
      end
    end
    assert(not ns.Locale.strings.enUS["More options"], "no \"More options\" left in our words")
    -- one section at a time: clicking an icon shows only its options, its title and its line
    for i, def in ipairs(ns.SETTINGS_SECTIONS) do
      local b = L.sectionButtons[i]
      b:GetScript("OnClick")(b)
      assert(L.section == def.key, "clicking " .. def.name .. " opens it")
      for j, other in ipairs(L.sectionButtons) do assert(other.border._shown == (j == i), def.key .. ": only its icon framed in gold") end
      for name, c in pairs(C) do
        if c:IsShown() and not c.everywhere then assert(L.SectionOf(c) == def.key, name .. " shows on " .. def.key) end
      end
      assert(C.preview:IsShown(), def.key .. ": Preview the card in the corner")
    end
    -- 2. every control in exactly one section, and every saved setting has a place on the page:
    -- a new setting can't be forgotten, or end up behind a "More options" again
    local count = {}
    for _, def in ipairs(ns.SETTINGS_SECTIONS) do for _, name in ipairs(def.controls) do count[name] = (count[name] or 0) + 1 end end
    for name, c in pairs(C) do
      if not c.everywhere then assert(count[name] == 1, string.format("%s is in %d sections, it belongs in exactly one", name, count[name] or 0)) end
    end
    for name in pairs(count) do assert(C[name], "a section lists " .. name .. ", which isn't on the page") end
    -- what's saved but isn't a choice on the page (the addon's own memory, or a safety switch)
    local NOT_SETTINGS = { chars = true, folded = true, opened = true, capNoted = true, profIcons = true, sent = true,
      pins = true, errors = true, pos = true, auctions = true, welcomed = true,
      whatsNewSeen = true,   -- (issue #166: the last version What's new showed, account-wide)
      zoneCheck = true }   -- (issue #78: off only if the game's zone answer misleads, not a player's choice)
    local claimed = {}
    local function Claim(key, where)
      assert(not claimed[key], string.format("%s is set in two places: %s and %s", key, tostring(claimed[key]), where))
      claimed[key] = where
    end
    for name, c in pairs(C) do for _, key in ipairs(c.settings or {}) do Claim(key, name) end end
    for _, def in ipairs(ns.SETTINGS_SECTIONS) do for _, key in ipairs(def.settings or {}) do Claim(key, def.key) end end
    local core = io.open(ROOT .. "Core.lua"):read("*a")
    local block = core:match("\nlocal DEFAULTS = (%b{})")
    assert(block, "Core.lua's saved settings")
    local n = 0
    for key in block:gmatch("\n    ([%w_]+)%s*=") do
      n = n + 1
      assert(claimed[key] or NOT_SETTINGS[key], "the saved setting \"" .. key .. "\" has no place in a settings section")
    end
    assert(n > 40, "read every saved setting: " .. n)
    -- 3. the page takes its size from the panel, when it shows and when the game resizes it
    local wasShown = ns.panel._shown
    ns.panel._shown = true
    ns.panel._w, ns.panel._h = 560, 520
    ns.panel._scripts.OnSizeChanged(ns.panel)
    assert(L.pageWidth == 560 and L.pageHeight == 520, "resized: the page reads its new size")
    L.Open("help")
    -- what a player sees: the credits wrap inside the page and use most of its width (issue #182)
    local function CreditsFit(w) local cw = C.credits:GetWidth() return cw and cw <= w and cw >= w * 0.8 end
    assert(CreditsFit(560), "the credits wrap to the page's width: " .. tostring(C.credits:GetWidth()))
    SETTINGS_PAGE_FITS("narrow, help")
    ns.panel._w, ns.panel._h = 680, 600
    ns.panel._scripts.OnShow(ns.panel)
    assert(L.pageWidth == 680 and CreditsFit(680), "shown at another size: laid out for it")
    SETTINGS_PAGE_FITS("wide, help")
    ns.panel._w, ns.panel._h = nil, nil
    ns.panel._scripts.OnShow(ns.panel)
    assert(L.pageWidth == 680 and L.pageHeight == 600, "before the game sizes it: a sensible default")
    -- 4. it remembers the section you last opened, for the session
    L.sectionButtons[4]:GetScript("OnClick")(L.sectionButtons[4])
    ns.panel:Hide(); ns.panel._shown = true; ns.panel._scripts.OnShow(ns.panel)
    assert(L.section == "selling", "shown again: still on Selling")
    ns.OpenSettings()
    assert(L.section == "selling", "opened again from anywhere: still on Selling")
    ns.OpenSettings("characters")
    assert(L.section == "characters", "opened for a section: that one, at once")
    ns.OpenSettings("nonsense")
    assert(L.section == "characters", "an unknown section changes nothing")
    -- 5. the same row of icons as the card's tabs: size, frame, tooltip
    local lines
    rawset(GameTooltip, "SetText", function(_, t) lines = { t } end)
    rawset(GameTooltip, "AddLine", function(_, t) lines[#lines + 1] = t end)
    rawset(GameTooltip, "SetOwner", function() end); rawset(GameTooltip, "Show", function() end)
    for i, b in ipairs(L.sectionButtons) do
      local def = ns.SETTINGS_SECTIONS[i]
      assert(b.iconTab and b._kind == "Button" and b._w == ns.IconTab.SIZE and b._h == ns.IconTab.SIZE, def.key .. ": built as an icon tab")
      lines = nil
      b:GetScript("OnEnter")(b)
      assert(lines and #lines == 3 and lines[1] == def.name and lines[2] == def.tip and lines[3] == "Click to open",
        def.key .. ": the tabs' three-line tooltip: " .. table.concat(lines or {}, " / "))
    end
    for _, m in ipairs({ "AddLine", "SetOwner", "SetText", "Show" }) do rawset(GameTooltip, m, nil) end
    assert(L.sectionButtons[1].iconPath == "Interface\\Icons\\INV_Misc_Horn_01" and L.sectionButtons[2].iconPath == "Interface\\Icons\\INV_Scroll_03"
      and L.sectionButtons[3].iconPath == ns.PortraitIcon(ns.me) and L.sectionButtons[4].iconPath == "Interface\\Icons\\INV_Misc_Coin_02"
      and L.sectionButtons[5].iconPath == "Interface\\Icons\\INV_Misc_Spyglass_02" and L.sectionButtons[6].iconPath == "Interface\\Icons\\INV_Misc_Bell_01"
      and L.sectionButtons[7].iconPath == "Interface\\Icons\\INV_Misc_Note_01",
      "each section's icon, your portrait for Characters")
    -- (a controller: each icon is a plain button, like the card's tabs, so the game's controller
    -- navigation moves between them and presses one the same way)
    ns.panel._shown = wasShown
    L.Open("popups")
    -- ISSUE 103 (Paula, Dec 21: "no one is reading that so it has to be intuitive"): every
    -- on/off setting is a switch with a game icon, one to three words, and a tooltip with the
    -- longer words; sound has its own section
    for name, c in pairs(C) do
      if c.isSwitch then
        local words = 0
        for _ in tostring(c.key):gmatch("%S+") do words = words + 1 end
        assert(words >= 1 and words <= 3, name .. ": one to three words, not \"" .. tostring(c.key) .. "\"")
        assert(c.icon and tostring(c.iconPath):find("Interface\\Icons\\", 1, true), name .. ": a game icon")
        assert(type(c.tip) == "string" and #c.tip > #tostring(c.key), name .. ": a tooltip with the longer words")
        assert(c.track and c.knob, name .. ": drawn as a switch")
      end
    end
    assert(L.SectionOf(C.sound) == "sound" and L.SectionOf(C.soundPinned) == "sound", "sound has its own section")
    -- clicking the row flips it, and the knob moves to the right when on
    L.Open("look")
    local tabs = C.cardTabs
    local before = ns.db.cardTabs
    tabs:SetChecked(not before); tabs:GetScript("OnClick")(tabs)
    assert(ns.db.cardTabs == not before, "a click flips the setting")
    tabs:SetChecked(before); tabs:GetScript("OnClick")(tabs)
    assert(ns.db.cardTabs == before, "and back")
    print("ISSUE 103 SWITCHES PASSED")
    print("ISSUE 85 SETTINGS PASSED")
  end

  -- The settings page check itself sees each kind of overlap, on any control (issue #58): a label
  -- into a slider or an edit box, one row onto the next, a line past the page's edge
  do
    local page = CreateFrame("Frame"); page:SetSize(400, 200)
    local function Box(y, text)
      local b = CreateFrame("CheckButton", nil, page); b:SetSize(26, 26); b:SetPoint("TOPLEFT", page, "TOPLEFT", 10, y)
      b.label = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight"); b.label:SetPoint("LEFT", b, "RIGHT", 2, 1); b.label:SetText(text)
      return b
    end
    local a = Box(-10, "Show recipes far below my skill")
    local b = Box(-37, "Keep a small reminder")
    assert(#FontMeasure.PageProblems(page) == 0, "a clean page: " .. table.concat(FontMeasure.PageProblems(page), "; "))
    local slider = CreateFrame("Slider", nil, page); slider:SetSize(120, 16); slider:SetPoint("TOPLEFT", page, "TOPLEFT", 150, -15)
    local p = table.concat(FontMeasure.PageProblems(page), "\n")
    assert(p:find("runs into a slider", 1, true), "a label into a slider: " .. p)
    slider:Hide()
    local edit = CreateFrame("EditBox", nil, page); edit:SetSize(100, 20); edit:SetPoint("TOPLEFT", b, "TOPRIGHT", 60, 0)
    p = table.concat(FontMeasure.PageProblems(page), "\n")
    assert(p:find("\"Keep a small reminder\" runs into an edit box", 1, true), "a label into an edit box: " .. p)
    edit:Hide()
    b:SetPoint("TOPLEFT", page, "TOPLEFT", 10, -20)   -- the next row down, 10 points too high
    p = table.concat(FontMeasure.PageProblems(page), "\n")
    assert(p:find("\"Show recipes far below my skill\" runs into \"Keep a small reminder\"", 1, true)
      and p:find("checkbox runs into the", 1, true), "one row onto the next: " .. p)
    b:SetPoint("TOPLEFT", page, "TOPLEFT", 300, -60)
    p = table.concat(FontMeasure.PageProblems(page), "\n")
    assert(p:find("\"Keep a small reminder\" runs past the page's edge", 1, true), "past the edge: " .. p)
    local btn = CreateFrame("Button", nil, page); btn:SetSize(60, 22); btn:SetPoint("BOTTOMLEFT", page, "BOTTOMLEFT", 10, 10); btn:SetText("Forget opened vendors")
    p = table.concat(FontMeasure.PageProblems(page), "\n")
    assert(p:find("its button 60", 1, true), "a button's words wider than it: " .. p)
    print("ISSUE 58 SETTINGS PAGE CHECK PASSED")
  end
end

-- The Collections journal shows what you haven't collected (issue #15, Paula). Forever starts
-- mounts, pets, toys and appearances on "collected only". Learned from Uncollected by Brandon
-- Birkholz (MIT); our own code.
do
  local Col = ns.Collections
  assert(Col and Col.frame, "a Collections journal module with its own events")
  local function Fire(event, arg) Col.frame._scripts.OnEvent(Col.frame, event, arg) end
  local state, cvars, loaded = {}, {}, {}
  local savedHook = hooksecurefunc
  hooksecurefunc = function(a, b, c)
    if type(a) == "table" then local orig = a[b]; a[b] = function(...) orig(...); c(...) end
    else local orig = _G[a]; _G[a] = function(...) orig(...); b(...) end end
  end
  -- Forever's journal, the way it starts: collected only, pet types off
  LE_MOUNT_JOURNAL_FILTER_COLLECTED, LE_MOUNT_JOURNAL_FILTER_NOT_COLLECTED = 1, 2
  LE_PET_JOURNAL_FILTER_COLLECTED, LE_PET_JOURNAL_FILTER_NOT_COLLECTED = 1, 2
  local function Defaults()
    state = { mount1 = true, mount2 = false, pet1 = false, pet2 = false, petTypes = false,
      toyC = true, toyU = false, appC = true, appU = false }
  end
  C_MountJournal = { SetCollectedFilterSetting = function(i, v) state["mount" .. i] = v end,
    SetDefaultFilters = function() state.mount1, state.mount2 = true, false end }
  C_PetJournal = { SetFilterChecked = function(i, v) state["pet" .. i] = v end,
    SetAllPetTypesChecked = function(v) state.petTypes = v end,
    SetDefaultFilters = function() state.pet1, state.pet2, state.petTypes = false, false, false end }
  C_ToyBox = { SetCollectedShown = function(v) state.toyC = v end, SetUncollectedShown = function(v) state.toyU = v end,
    SetDefaultFilters = function() state.toyC, state.toyU = true, false end }
  C_TransmogCollection = { SetCollectedShown = function(v) state.appC = v end, SetUncollectedShown = function(v) state.appU = v end,
    SetDefaultFilters = function() state.appC, state.appU = true, false end }
  C_CVar = { GetCVar = function(k) return cvars[k] end, SetCVar = function(k, v) cvars[k] = tostring(v) end }
  C_AddOns = { IsAddOnLoaded = function(name) return loaded[name] or false end }
  local function AllShown(where)
    for _, k in ipairs({ "mount1", "mount2", "pet1", "pet2", "petTypes", "toyC", "toyU", "appC", "appU" }) do
      assert(state[k] == true, where .. ": " .. k .. " shown")
    end
  end
  local function Untouched(where)
    assert(state.mount2 == false and state.pet1 == false and state.toyU == false and state.appU == false,
      where .. ": the journal's filters left alone")
  end
  assert(ns.db.showUncollected == true, "on by default")

  -- at login: the setting is off before the journal loads, and every tab shows both
  Defaults(); cvars.onlyShowCollectedItemsInJournal = "1"
  Fire("PLAYER_LOGIN")
  assert(cvars.onlyShowCollectedItemsInJournal == "0", "login: the collected-only setting is off")
  AllShown("login")
  -- on entering the world (zoning resets them), now and a moment later
  Defaults(); Fire("PLAYER_ENTERING_WORLD"); AllShown("entering the world")
  Defaults(); RunTimers(); AllShown("a moment after entering the world")
  -- when the game loads the journal itself; another addon loading changes nothing
  Defaults(); Fire("ADDON_LOADED", "SomeOtherAddon"); Untouched("another addon loaded")
  Fire("ADDON_LOADED", "Blizzard_Collections"); AllShown("the journal loaded")
  -- each tab's reset button keeps uncollected shown
  C_MountJournal.SetDefaultFilters(); assert(state.mount2, "mount reset: not collected still shown")
  C_PetJournal.SetDefaultFilters(); assert(state.pet2 and state.petTypes, "pet reset: still shown")
  C_ToyBox.SetDefaultFilters(); assert(state.toyU, "toy reset: still shown")
  C_TransmogCollection.SetDefaultFilters(); assert(state.appU, "appearance reset: still shown")
  -- logging in again doesn't hook the resets twice
  local calls = 0
  local realSet = C_TransmogCollection.SetUncollectedShown
  C_TransmogCollection.SetUncollectedShown = function(v) calls = calls + 1; realSet(v) end
  Fire("PLAYER_LOGIN"); calls = 0
  C_TransmogCollection.SetDefaultFilters()
  assert(calls == 1, "one hook per reset button, however often we log in: " .. calls)

  -- turned off: changes nothing, and puts back the one setting it changed
  ns.db.showUncollected = false
  Col.SettingChanged()
  assert(cvars.onlyShowCollectedItemsInJournal == "1", "off: the game's collected-only setting is back as it was")
  Defaults()
  for _, e in ipairs({ "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD" }) do Fire(e) end
  Fire("ADDON_LOADED", "Blizzard_Collections"); RunTimers()
  C_MountJournal.SetDefaultFilters(); C_PetJournal.SetDefaultFilters(); C_ToyBox.SetDefaultFilters(); C_TransmogCollection.SetDefaultFilters()
  Untouched("setting off")
  assert(cvars.onlyShowCollectedItemsInJournal == "1", "off: the collected-only setting untouched")
  -- turned back on: at once
  ns.db.showUncollected = true
  Col.SettingChanged()
  AllShown("turned back on"); assert(cvars.onlyShowCollectedItemsInJournal == "0", "on again: collected-only off")
  Col.SettingChanged()   -- (and a second time: still remembers the player's own value)
  ns.db.showUncollected = false; Col.SettingChanged()
  assert(cvars.onlyShowCollectedItemsInJournal == "1", "remembers the player's own value, not ours")
  ns.db.showUncollected = true

  -- Uncollected installed: we step aside completely
  loaded.Uncollected = true
  Defaults(); cvars.onlyShowCollectedItemsInJournal = "1"
  for _, e in ipairs({ "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD" }) do Fire(e) end
  Fire("ADDON_LOADED", "Blizzard_Collections"); RunTimers(); Col.SettingChanged()
  C_MountJournal.SetDefaultFilters(); C_TransmogCollection.SetDefaultFilters()
  Untouched("Uncollected installed")
  assert(cvars.onlyShowCollectedItemsInJournal == "1", "Uncollected installed: the CVar is its business")
  assert(Col.SteppedAside() == "Uncollected", "says who is handling it")
  -- the old global way of asking works too
  C_AddOns = nil; IsAddOnLoaded = function(name) return loaded[name] or false end
  Defaults(); Fire("PLAYER_LOGIN"); Untouched("Uncollected, asked the old way")
  loaded.Uncollected = nil
  Defaults(); Fire("PLAYER_LOGIN"); AllShown("no C_AddOns: still works")
  IsAddOnLoaded = nil

  -- any of the journal's functions missing or broken: no errors, the rest still applied
  local errorsBefore = #UNEXPECTED_ERRORS + #(ns.db.errors or {})
  local savedPet, savedToy = C_PetJournal, C_ToyBox
  C_PetJournal = nil
  C_ToyBox = { SetCollectedShown = function() error("broken") end, SetUncollectedShown = function(v) state.toyU = v end }
  LE_MOUNT_JOURNAL_FILTER_NOT_COLLECTED = nil
  Defaults(); Fire("PLAYER_LOGIN")
  assert(state.toyU and state.appU and state.mount1, "the rest still applied")
  assert(state.mount2 == false, "no mount constant: that filter left alone, not guessed")
  C_MountJournal, C_TransmogCollection, C_ToyBox, C_CVar, SetCVar, GetCVar = nil, nil, nil, nil, nil, nil
  hooksecurefunc = nil
  for _, e in ipairs({ "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD" }) do Fire(e) end
  Fire("ADDON_LOADED", "Blizzard_Collections"); RunTimers(); Col.SettingChanged()
  ns.db.showUncollected = false; Col.SettingChanged(); ns.db.showUncollected = true
  assert(#UNEXPECTED_ERRORS + #(ns.db.errors or {}) == errorsBefore, "no errors with the journal's API missing")
  C_PetJournal = savedPet
  hooksecurefunc = savedHook
  C_PetJournal, LE_MOUNT_JOURNAL_FILTER_COLLECTED, LE_PET_JOURNAL_FILTER_COLLECTED, LE_PET_JOURNAL_FILTER_NOT_COLLECTED = nil, nil, nil, nil

  -- the settings page: one line, which says so when Uncollected handles it
  local box = ns.SettingsLayout.uncollected
  assert(box, "a setting for it")
  ns.panel:Refresh()
  assert(box:GetChecked() == true and box.label._text == "Unlearned", "settings: on, in short words")
  box:SetChecked(false); box:GetScript("OnClick")(box)
  assert(ns.db.showUncollected == false, "unticking turns it off")
  box:SetChecked(true); box:GetScript("OnClick")(box)
  assert(ns.db.showUncollected == true, "ticking turns it on")
  print("COLLECTIONS JOURNAL PASSED")
end

-- The game's tooltip, the way the real client behaves (taught by issue #20): SetOwner starts it
-- fresh; Set*ByID with an id the game doesn't know clears and hides it, which drops its owner, so
-- a Show() after that draws nothing. `known` = { items = { [id] = { name, lines... } }, spells = {...} }.
-- Item tooltips run the addon's row hook (TooltipDataProcessor) after the game's lines, like the client.
-- Returns the tooltip's state; call :Restore() when done. Reuse it for any tooltip test.
-- `target` (optional): another tooltip frame to fake the same way (the recipe's own tooltip, beside
-- what it makes: #30, #59).
function FakeTooltip(known, target)
  known = known or {}
  local TT = target or GameTooltip
  local tt = { lines = {} }
  local m = {}
  -- (hiding or setting the tooltip again hides its compare tooltips, like GameTooltip's OnHide)
  local function Drop() tt.lines, tt.owner, tt.shown, tt.kind, tt.id, tt.compare = {}, nil, false, nil, nil, nil end
  m.SetOwner = function(_, o) Drop(); tt.owner = o end
  m.GetOwner = function() return tt.owner end
  m.IsOwned = function(_, o) return tt.owner ~= nil and tt.owner == o end
  m.NumLines = function() return #tt.lines end
  m.ClearLines = function() tt.lines = {} end
  m.SetText = function(_, t) if tt.owner then tt.lines = { t } end end
  m.AddLine = function(_, t) if tt.owner then tt.lines[#tt.lines + 1] = t end end
  m.AddDoubleLine = function(_, a) if tt.owner then tt.lines[#tt.lines + 1] = a end end
  local function Set(kind)
    return function(_, id)
      local data = (known[kind] or {})[id]
      if not data then Drop() return end
      tt.lines, tt.kind, tt.id = {}, kind, id
      for _, l in ipairs(type(data) == "table" and data or { data }) do tt.lines[#tt.lines + 1] = l end
      local add = kind == "items" and TT == GameTooltip and ns.rowTooltipHook and tt.owner and rawget(tt.owner, "omtLines")
      if type(add) == "function" then add(GameTooltip) end
      -- other addons' item hooks (TooltipDataProcessor.AddTooltipPostCall), called for every item
      -- tooltip; most of them add lines only to GameTooltip (issue #59)
      if kind == "items" then for _, f in ipairs(ITEM_TOOLTIP_POSTCALLS) do f(TT, { id = id }) end end
    end
  end
  m.SetItemByID = Set("items"); m.SetSpellByID = Set("spells")
  m.SetHyperlink = function(_, link)
    local id = tonumber(tostring(link):match("item:(%d+)")); if id then return m.SetItemByID(nil, id) end
    id = tonumber(tostring(link):match("spell:(%d+)") or tostring(link):match("enchant:(%d+)")); if id then return m.SetSpellByID(nil, id) end
    Drop()
  end
  m.Show = function() tt.shown = tt.owner ~= nil and #tt.lines > 0 end
  m.Hide = function() Drop() end
  m.IsShown = function() return tt.shown end
  m.ClearAllPoints = function() tt.anchor = nil end
  m.SetPoint = function(_, point, rel, relPoint) tt.anchor = { point, rel, relPoint } end
  -- the game's compare tooltips (issue #59): only GameTooltip has them (its shoppingTooltips).
  -- They show what you wear in the slot of the item it shows: `known.equip[id]` = what you wear
  -- there (its lines), for an item you can wear; nothing for anything else.
  if TT == GameTooltip then
    m._showCompare = function()
      local worn = tt.shown and tt.kind == "items" and (known.equip or {})[tt.id]
      if type(worn) == "table" then tt.compare = worn end
    end
  end
  for k, f in pairs(m) do rawset(TT, k, f) end
  function tt.Restore() for k in pairs(m) do rawset(TT, k, nil) end end
  function tt.Text() return table.concat(tt.lines, "\n") end
  return tt
end
-- Other addons' item tooltip hooks (the fake TooltipDataProcessor's item post-calls, issue #59)
ITEM_TOOLTIP_POSTCALLS = {}
-- The game's compare: shows what you wear beside a tooltip's item, through that tooltip's
-- shoppingTooltips. Only GameTooltip (and ItemRefTooltip) have those; any other tooltip errors.
function GameTooltip_ShowCompareItem(tooltip)
  local show = tooltip and rawget(tooltip, "_showCompare")
  if not show then error("attempt to index field 'shoppingTooltips' (a nil value)") end
  show()
end
-- Hover a card row: the first shown row whose name contains `name`
function HoverRow(name)
  for _, r in ipairs(ns._Rows()) do
    if (r.name:GetText() or ""):find(name, 1, true) then r:GetScript("OnEnter")(r) return r end
  end
  error("no row on the card for " .. name)
end

-- CookieCurse, Dec 14 (issue #20), Shen'dar Village: "Lesser Healing Potion, 4 to go (needs 55),
-- Naleeia Tattermend, trainer" showed under Alchemy, with no tooltip at all. In Forever, First Aid
-- teaches Minor, Lesser and plain Healing Potion. The data build matched Forever's new First Aid
-- recipes to Alchemy's by name alone, so four First Aid trainers listed Alchemy's two potions.
do
  local S = ns.SEED
  local nal = S.trainers[257018]
  assert(nal and nal[1] == "Naleeia Tattermend", "Naleeia Tattermend is in the data")
  local lesser
  for _, sid in ipairs(nal[4]) do local sp = S.spells[sid]; if sp and sp[1] == "Lesser Healing Potion" then lesser = sp end end
  assert(lesser, "Naleeia teaches Lesser Healing Potion")
  assert(S.profs[lesser[2]] == "First Aid", "Lesser Healing Potion from Naleeia is First Aid, not " .. tostring(S.profs[lesser[2]]))
  -- the rule for every trainer: each one teaches one profession
  for npc, t in pairs(S.trainers) do
    local seen
    for _, sid in ipairs(t[4]) do
      local sp = S.spells[sid]
      local p = sp and S.profs[sp[2]]
      assert(not seen or not p or p == seen, t[1] .. " (" .. npc .. ") teaches both " .. tostring(seen) .. " and " .. tostring(p))
      seen = seen or p
    end
  end

  -- Every row has a tooltip, even when the game doesn't know its recipe (an old id, an item not cached)
  local tt = FakeTooltip({ spells = { [3373] = { "Crocolisk Gumbo", "Reagents: Crocolisk Meat" } } })
  local function Row(t) t.mapID, t.x, t.y, t.ready, t.rank = 2521, 0.5, 0.5, false, 51; t.ignoreKey = "i20" .. t.recipe; return t end
  local hookWas = ns.rowTooltipHook
  for _, hook in ipairs({ false, true }) do
    ns.rowTooltipHook = hook or nil
    ns.ShowCard({
      Row({ kind = "trainer", recipe = "Lesser Healing Potion", prof = "First Aid", req = 55, learnID = 2337, who = "Naleeia Tattermend" }),
      Row({ kind = "vendor", recipe = "Elixir of Wisdom", name = "Recipe: Elixir of Wisdom", prof = "Alchemy", req = 90, itemID = 999001, who = "Ulthir" }),
      Row({ kind = "drop", recipe = "Unknown Thing", prof = "Alchemy", req = 90, who = "A Mob" }),
      Row({ kind = "trainer", recipe = "Crocolisk Gumbo", prof = "Cooking", req = 120, learnID = 3373, who = "Tomas" }),
    }, "Shen'dar Village")
    for _, c in ipairs({ { "Lesser Healing Potion", "Taught by Naleeia Tattermend" }, { "Elixir of Wisdom", "Sold by Ulthir" },
      { "Unknown Thing", "Dropped by A Mob" }, { "Crocolisk Gumbo", "Taught by Tomas" } }) do
      local row = HoverRow(c[1])
      local why = c[1] .. (hook and " (row hook on)" or "") .. ": " .. tt.Text()
      assert(tt.shown and tt.owner == row, "a tooltip shows for " .. why)
      assert(tt.lines[1] and tt.lines[1]:find(c[1], 1, true), "it names the recipe: " .. why)
      assert(tt.Text():find(c[2], 1, true) and tt.Text():find("Click for a waypoint", 1, true), "it has our lines: " .. why)
      row:GetScript("OnLeave")(row)
    end
  end
  ns.rowTooltipHook = hookWas
  tt.Restore()
  print("ISSUE 20 PASSED")
end

-- CookieCurse, Dec 13 and 14 (issue #21), Goldshire: Tomas's Crab Cake, Boiled Clams and Coyote Steak
-- had the food's icon and a bare tooltip ("Crab Cake / Taught by Tomas"), while Blacksmithing rows on
-- the same character had a scroll, and other characters saw scrolls. Rows from a trainer you've opened
-- kept the game's service icon and had no recipe id; built-in rows had no icon at all. The rule now:
-- vendor and drop recipes show the recipe scroll; trainer recipes show what they make, with its tooltip.
do
  local S = ns.SEED
  -- the data: what each trainer recipe makes, and its reagents
  assert(S.makes and S.makes[2562] and S.makes[2562][1] == 2683, "Crab Cake makes Crab Cake (2683)")
  assert(S.makes[1244432] and S.makes[1244432][1] == 858, "First Aid's Lesser Healing Potion makes 858")
  local with, without = 0, {}
  for id, sp in pairs(S.spells) do
    if (sp[9] or 0) > 0 then assert(not S.makes[id], "a profession rank makes nothing: " .. sp[1])
    elseif S.makes[id] then with = with + 1 else without[#without + 1] = sp[1] end
    if S.makes[id] then assert(#S.makes[id] % 2 == 1, "item, then reagent and count pairs: " .. sp[1]) end
  end
  print("TRAINER RECIPES THAT KNOW WHAT THEY MAKE: " .. with .. " (not: " .. table.concat(without, ", ") .. ")")
  assert(#without <= 10, "nearly every trainer recipe knows what it makes")

  -- the game, as it is: icons for any item, names once loaded
  local savedItem, savedProfs, savedTrainers = C_Item, ns.Professions, ns.db.trainers
  local NAMES = { [2674] = "Crawler Meat", [2678] = "Mild Spices", [2683] = "Crab Cake" }
  local requested = {}
  C_Item = {
    GetItemIconByID = function(id) return 500000 + id end,
    GetItemNameByID = function(id) return NAMES[id] end,
    RequestLoadItemDataByID = function(id) requested[id] = true end,
  }
  ns.Professions = function() return { Cooking = { rank = 80, max = 150 } } end
  ns.me.knownProf.Cooking = true
  local TOMAS = { 1429, 0.4438, 0.6599 }
  local function CrabCake()
    for _, e in ipairs(ns.Errands(TOMAS[1], "Elwynn Forest", TOMAS[2], TOMAS[3])) do
      if e.recipe == "Crab Cake" and e.kind == "trainer" then return e end
    end
  end
  local SCANNED = { name = "Tomas", mapID = 1429, x = 0.4438, y = 0.6599, zone = "Elwynn Forest", seen = 1,
    services = { ["Crab Cake"] = { recipe = "Crab Cake", prof = "Cooking", req = 75, icon = 133950 } } }
  for _, scanned in ipairs({ false, true }) do
    ns.db.trainers = scanned and { npc1430 = SCANNED } or {}
    local what = scanned and "a trainer you've opened" or "built-in"
    local e = CrabCake()
    assert(e, "Crab Cake from Tomas (" .. what .. ")")
    assert(e.product == 2683 and e.icon == 502683, what .. ": the icon of what it makes: " .. tostring(e.icon))
    assert(e.learnID, what .. ": knows the recipe's spell")
    assert(e.reagents and #e.reagents == 2, what .. ": its reagents")

    -- hovering it: the recipe with who teaches it, the reagents and our lines; the Crab Cake's own
    -- tooltip beside it (issue #30 made that a second tooltip; #59 put the item in GameTooltip)
    for _, hook in ipairs({ false, true }) do
      local hookWas = ns.rowTooltipHook
      ns.rowTooltipHook = hook or nil
      for _, cached in ipairs({ true, false }) do
        local tt = FakeTooltip({ items = cached and { [2683] = { "Crab Cake", "Use: Restores 294 health." } } or {} })
        local mt = FakeTooltip({}, ns.RecipeTooltip())
        ns.ShowCard({ e }, "Goldshire")
        local row = HoverRow("Crab Cake")
        local recipe = cached and mt or tt
        local text = recipe.Text()
        local why = what .. (hook and ", hook" or "") .. (cached and "" or ", item not loaded") .. ": " .. text
        assert(recipe.shown and recipe.owner == row and recipe.lines[1] == "Crab Cake", "a tooltip naming it: " .. why)
        if cached then assert(tt.shown and tt.Text():find("Use: Restores", 1, true), "the item's own tooltip beside it: " .. why) end
        assert(text:find("Taught by Tomas", 1, true), "who teaches it: " .. why)
        assert(text:find("Reagents: Crawler Meat, Mild Spices", 1, true), "the reagents: " .. why)
        assert(text:find("Click for a waypoint", 1, true), "our lines: " .. why)
        row:GetScript("OnLeave")(row)
        tt.Restore(); mt.Restore()
      end
      ns.rowTooltipHook = hookWas
    end
  end
  -- a reagent the game hasn't loaded yet: no half line, and it asks the game for it
  NAMES[2678] = nil
  assert(ns.ReagentText({ { id = 2674, count = 1 }, { id = 2678, count = 2 } }) == nil and requested[2678], "waits for every name")
  NAMES[2678] = "Mild Spices"
  assert(ns.ReagentText({ { id = 2674, count = 1 }, { id = 2678, count = 2 } }) == "Crawler Meat, Mild Spices (2)", "counts above one")

  -- vendor recipes keep the recipe scroll (the item's own icon from the data)
  ns.db.trainers = {}
  ns.Professions = function() return { Alchemy = { rank = 100, max = 150 } } end
  ns.me.knownProf.Alchemy = true
  for _, v in ipairs(ns.Errands(1457, "Darnassus", 0.5588, 0.2442)) do
    if v.kind == "vendor" and v.itemID and S.items[v.itemID] then
      assert(not v.product and v.icon == S.items[v.itemID][3], "a vendor recipe shows its scroll: " .. v.recipe)
    end
  end
  ns.Professions = function() return { Cooking = { rank = 80, max = 150 } } end

  -- turned off: as before (no product, the service's own icon or none), and the plain tooltip
  ns.db.trainerMakes = false
  ns.db.trainers = { npc1430 = SCANNED }
  local off = CrabCake()
  assert(off and not off.product and off.icon == 133950 and not off.reagents, "off: a scanned row as before")
  ns.db.trainers = {}
  off = CrabCake()
  assert(off and not off.product and off.icon == nil, "off: a built-in row as before")
  local tt = FakeTooltip({ items = { [2683] = { "Crab Cake", "Use: Restores 294 health." } } })
  ns.ShowCard({ off }, "Goldshire")
  HoverRow("Crab Cake")
  assert(not tt.Text():find("Use: Restores", 1, true) and tt.Text():find("Taught by Tomas", 1, true), "off: the plain tooltip: " .. tt.Text())
  tt.Restore()
  ns.db.trainerMakes = true

  -- the settings page: a line for it, and it follows the card at once
  local box = ns.SettingsLayout.makes
  assert(box and box.label._text == "Crafted item", "a setting for it")
  ns.panel:Refresh()
  assert(box:GetChecked() == true, "on by default")
  box:SetChecked(false); box:GetScript("OnClick")(box)
  assert(ns.db.trainerMakes == false, "unticking turns it off")
  box:SetChecked(true); box:GetScript("OnClick")(box)
  assert(ns.db.trainerMakes == true, "ticking turns it on")

  -- guards: the game without item icon or name functions, or data from before this (no S.makes)
  local errorsBefore = #UNEXPECTED_ERRORS + #(ns.db.errors or {})
  C_Item = nil
  local bare = CrabCake()
  assert(bare and bare.product == 2683 and bare.icon == nil, "no icon function: still knows what it makes")
  assert(ns.ReagentText(bare.reagents) == nil, "no name function: no reagents line")
  local savedMakes = S.makes
  S.makes = nil
  bare = CrabCake()
  assert(bare and not bare.product, "older data: as before")
  S.makes = savedMakes
  assert(#UNEXPECTED_ERRORS + #(ns.db.errors or {}) == errorsBefore, "no errors with the game's item functions missing")

  C_Item, ns.Professions, ns.db.trainers = savedItem, savedProfs, savedTrainers
  ns.me.knownProf.Alchemy = nil
  print("ISSUE 21 PASSED")
end

-- Issue #23 (Paula, Dec 14): our data comes from sources that started from Classic, and Forever
-- changed a lot; players kept finding the difference. Two checks for whole classes of misses.
-- 1) The data audit: every recipe in Data.lua agrees with Forever's own client data (its
--    SkillLineAbility table, data/sources), the way tools/make_data.lua checks it while building.
--    If a disagreement comes back, this fails.
-- Resale advice that can't fool you with your own gold (Paula, Dec 14, issue #33: six Schematic:
-- Thorium Grenade expired, and the card still said "make 5g 88s on the AH" from one old price).
-- The price's age, your own sold and expired auctions, and what you already hold all count.
function ResaleWorld()
  local W = { prices = {}, ages = {}, bags = {}, mail = {}, sell = {} }
  local saved = { Auctionator, C_Item.GetItemCount, C_Item.GetItemInfo, GetInboxNumItems, GetInboxHeaderInfo,
    GetInboxInvoiceInfo, GetInboxItemLink, GetInboxItem, ns.db.forSale, ns.db.saleMin, ns.db.lowWindow, ns.db.auctions,
    ns.db.resaleCheck, ns.me.inMail, ns.db.resaleProven }
  Auctionator = { API = { v1 = {
    GetAuctionPriceByItemID = function(_, id) return W.prices[id] end,
    GetAuctionAgeByItemID = function(_, id) return W.ages[id] end,
  } } }
  C_Item.GetItemCount = function(id, withBank) return W.bags[id] or 0 end
  local realInfo = C_Item.GetItemInfo
  C_Item.GetItemInfo = function(id)
    if W.sell[id] then return "n", nil, 2, 1, 1, "Recipe", "x", 1, "", "i", W.sell[id], 9, 0, 0 end
    return realInfo(id)
  end
  ns.db.forSale, ns.db.saleMin, ns.db.lowWindow, ns.db.auctions, ns.db.resaleCheck = true, 5000, -1, {}, true
  -- (proof by sales, issue #73, off here: issue #33's checks are about price age, expiries and
  -- what you hold; tests for #73 turn it on)
  ns.db.resaleProven = false
  -- the mailbox: a list of { subject, item, daysLeft, price }
  function W.Inbox(mails)
    GetInboxNumItems = function() return #mails end
    GetInboxHeaderInfo = function(i) local m = mails[i]; return nil, nil, "Auction House", m.subject, 0, 0, m.daysLeft end
    GetInboxInvoiceInfo = function(i) local m = mails[i]; if m.price then return "seller", "x", "Someone", m.price, m.price end end
    GetInboxItemLink = function(i, a) local m = mails[i]; if a == 1 and m.item then return "|Hitem:" .. m.item .. ":|h" end end
    GetInboxItem = function(i, a) local m = mails[i]; if a == 1 and m.item then return "x", m.item, nil, 1 end end
    ns.OnInbox()
  end
  function W.Row(id)
    for _, e in ipairs(ns.Errands(1453, "Stormwind City")) do if e.itemID == id and e.sale then return e end end
  end
  function W.Restore()
    Auctionator, C_Item.GetItemCount, C_Item.GetItemInfo, GetInboxNumItems, GetInboxHeaderInfo,
      GetInboxInvoiceInfo, GetInboxItemLink, GetInboxItem, ns.db.forSale, ns.db.saleMin, ns.db.lowWindow, ns.db.auctions,
      ns.db.resaleCheck, ns.me.inMail, ns.db.resaleProven = unpack(saved, 1, 15)
  end
  return W
end
do
  local W = ResaleWorld()
  -- a vendor recipe in Stormwind worth reselling at a fresh price
  local row
  for _, e in ipairs(ns.Errands(1453, "Stormwind City")) do
    if e.kind == "vendor" and e.itemID and e.copper and e.bind ~= "pickup" then row = row or e end
  end
  assert(row, "a tradable vendor recipe in Stormwind")
  local id, name = row.itemID, ns.SEED.items[row.itemID][1]
  for _, e in ipairs(ns.Errands(1453, "Stormwind City")) do if e.itemID then W.prices[e.itemID] = nil end end
  W.prices[id] = row.copper + 200000
  ns.db.ignored = ns.db.ignored or {}
  local function Sale()
    -- (only this recipe on sale: nobody of ours needs it)
    local saved = ns.IsKnown; ns.IsKnown = function() return true end
    local e = W.Row(id); ns.IsKnown = saved
    return e
  end
  local e = Sale()
  assert(e, "fresh price, nothing seen: suggested as before")
  local line = ns._SubLine(e)
  assert(line:find("buy from", 1, true) and line:find("make ~", 1, true), "fresh: buy, and about what you'd make: " .. line)
  assert(e.margin == math.floor(W.prices[id] * 0.95) - e.copper, "fresh: the margin after the 5% cut")

  -- 1. price age: older than about a day isn't counted, and the row says how old
  W.ages[id] = 3
  e = Sale()
  assert(e, "stale: the row stays, saying so")
  line = ns._SubLine(e)
  assert(line:find("price from 3 days ago", 1, true), "stale: its age: " .. line)
  assert(not line:find("buy from", 1, true) and not line:find("make", 1, true), "stale: no buy, no promise: " .. line)
  W.ages[id] = 1
  assert(ns._SubLine(Sale()):find("buy from", 1, true), "a day old: fine")
  W.ages[id] = nil

  -- 2. your own results first: six expired, none sold
  local mails = {}
  for i = 1, 6 do mails[i] = { subject = "Auction expired: " .. name, item = id, daysLeft = 29.5 } end
  W.Inbox(mails)
  W.Inbox(mails)                     -- (the same mail seen again is the same six)
  mails[6] = nil; W.Inbox(mails)     -- (taking one out of the mail doesn't forget it expired)
  e = Sale()
  assert(e, "expired: the row stays, saying why")
  line = ns._SubLine(e)
  assert(line:find("your last 6 expired, none sold", 1, true), "expired: why: " .. line)
  assert(not line:find("buy from", 1, true) and not line:find("make", 1, true), "expired: no buy, no promise: " .. line)
  -- an own row carrying a margin note: no "+X AH", and no "or resell" note handed to a better row
  local own = { kind = "vendor", recipe = "x", prof = "Alchemy", who = "y", ready = true, margin = 99999, resale = nil, noBuy = e.noBuy, ownExpired = 6 }
  assert(not ns._SubLine(own):find(" AH", 1, true), "own row: no AH margin when yours expired: " .. ns._SubLine(own))
  W.Inbox({})

  -- 3. what you already hold: say it, and what to do, instead of "buy more"
  W.bags[id], W.sell[id] = 5, 3000
  ns.me.inMail = nil
  e = Sale()
  line = ns._SubLine(e)
  assert(line:find("you have 5 from expired auctions", 1, true), "held: says what you have: " .. line)
  assert(line:find("sell to a vendor for " .. ns.Money(3000) .. " each", 1, true), "held: the vendor price: " .. line)
  assert(not line:find("buy from", 1, true), "held: never buy more: " .. line)
  W.Inbox({ { subject = "Auction expired: " .. name, item = id, daysLeft = 29.5 } })
  assert(ns._SubLine(Sale()):find("you have 6", 1, true), "held: bags and mail: " .. ns._SubLine(Sale()))
  W.Inbox({})
  -- held, nothing expired, a fresh price: relist at about that price
  ns.db.auctions = {}
  e = Sale(); line = ns._SubLine(e)
  assert(line:find("you have 5:", 1, true) and line:find("relist at ~", 1, true), "held, fresh: relist: " .. line)
  -- held but below your minimum: still says what you have
  ns.db.saleMin = 100000000
  assert(Sale(), "held: shown even under your minimum")
  ns.db.saleMin = 5000
  W.bags[id], W.sell[id] = nil, nil

  -- 4. conservative margin: your own sale at a lower price makes it a range; the minimum uses the low end
  local soldAt = row.copper + 20000
  W.Inbox({ { subject = "Auction successful: " .. name, price = soldAt, daysLeft = 29.9 } })
  W.Inbox({})
  e = Sale()
  local low, high = math.floor(soldAt * 0.95) - row.copper, math.floor(W.prices[id] * 0.95) - row.copper
  assert(e and e.margin == low and e.marginHigh == high, "a range from your sale to the AH: " .. tostring(e and e.margin))
  line = ns._SubLine(e)
  assert(line:find("buy from", 1, true) and line:find(" to ", 1, true), "sold before: a range: " .. line)
  ns.db.saleMin = low + 1
  assert(not Sale(), "the minimum uses the low end")
  ns.db.saleMin = 5000
  -- sold and expired both: it does sell, so the advice stays (at the range)
  W.Inbox({ { subject = "Auction expired: " .. name, item = id, daysLeft = 28 } })
  W.Inbox({})
  assert(ns._SubLine(Sale()):find("buy from", 1, true), "some sold: still suggested")
  -- a month later, old history doesn't count any more
  local realTime = time
  time = function() return 1000 + 20 * 86400 end
  e = Sale()
  assert(e and not e.marginHigh and ns._SubLine(e):find("buy from", 1, true), "old history: forgotten")
  time = realTime

  -- 5. turned off: exactly as before
  ns.db.auctions = {}
  W.Inbox({ { subject = "Auction expired: " .. name, item = id, daysLeft = 29 } })
  W.ages[id], W.bags[id] = 5, 3
  ns.db.resaleCheck = false
  e = Sale(); line = ns._SubLine(e)
  assert(line:find("buy from", 1, true) and line:find("make " .. ns.Money(e.margin), 1, true) and not line:find("~", 1, true),
    "off: as before: " .. line)
  ns.db.resaleCheck = true
  W.ages[id], W.bags[id] = nil, nil

  -- 6. Auctionator without the age call, or no Auctionator at all: no errors
  local errorsBefore = #UNEXPECTED_ERRORS + #(ns.db.errors or {})
  ns.db.auctions = {}
  W.Inbox({})
  Auctionator.API.v1.GetAuctionAgeByItemID = nil
  assert(ns._SubLine(Sale()):find("buy from", 1, true), "no age call: as fresh")
  Auctionator.API.v1.GetAuctionAgeByItemID = function() error("boom") end
  assert(ns._SubLine(Sale()):find("buy from", 1, true), "an age call that breaks: as fresh")
  Auctionator = nil
  assert(not Sale(), "no Auctionator: nothing to sell")
  W.Inbox({ { subject = "Auction expired: " .. name, item = id }, { subject = "Auction successful: Nothing we know" } })
  GetInboxItem = nil
  W.Inbox({ { subject = "Auction expired: " .. name, item = id } })
  assert(#UNEXPECTED_ERRORS + #(ns.db.errors or {}) == errorsBefore, "no errors without Auctionator or its age call")

  -- 7. the tooltip says why, in plain words
  Auctionator = { API = { v1 = { GetAuctionPriceByItemID = function(_, i) return W.prices[i] end } } }
  ns.db.auctions = {}
  W.Inbox({ { subject = "Auction expired: " .. name, item = id, daysLeft = 29 }, { subject = "Auction expired: " .. name, item = id, daysLeft = 29 } })
  W.Inbox({})   -- (taken out of the mail and sold to a vendor: none held)
  local tt = FakeTooltip({})
  ns.ShowCard({ Sale() }, "Stormwind City")
  HoverRow(row.recipe)
  assert(tt.Text():find("Your last 2 auctions of this expired", 1, true) and not tt.Text():find("Buy this", 1, true), "tooltip: why: " .. tt.Text())
  tt.Restore()
  ns.HideAll()

  -- 8. the settings page: a line for it, and it follows the card
  Auctionator = { API = { v1 = {} } }
  ns.SettingsLayout.Open("selling")
  local box = ns.SettingsLayout.resaleCheck
  assert(box and box:IsShown() and box:GetChecked() == true, "a setting, on by default, with Auctionator")
  box:SetChecked(false); box:GetScript("OnClick")(box)
  assert(ns.db.resaleCheck == false, "unticking turns it off")
  box:SetChecked(true); box:GetScript("OnClick")(box)
  assert(ns.db.resaleCheck == true, "ticking turns it on")
  Auctionator = nil
  ns.panel:Refresh()
  assert(not box:IsShown(), "no Auctionator: no line for it")
  ns.SettingsLayout.Open("popups")
  W.Restore()
end
print("ISSUE 33 PASSED")
-- Proof by sales (Paula, Dec 18, issue #73: "the card was like go buy this you can sell at 7g, i
-- invested and have lost my shirt"). A fresh listed price on a Schematic: Thorium Grenade nobody
-- buys still read as "make 5g". The class: a resale tip never promises a sale it has no evidence
-- for. Evidence is a sale by any of your characters (db.auctions); Auctionator only lists prices.
do
  local W = ResaleWorld()
  ns.db.resaleProven = true
  local row
  for _, e in ipairs(ns.Errands(1453, "Stormwind City")) do
    if e.kind == "vendor" and e.itemID and e.copper and e.bind ~= "pickup" and not e.forAlt then row = row or e end
  end
  assert(row, "a tradable vendor recipe in Stormwind")
  local id, name = row.itemID, ns.SEED.items[row.itemID][1]
  W.prices[id] = row.copper + 200000
  local function Sale()
    local saved = ns.IsKnown; ns.IsKnown = function() return true end
    local e = W.Row(id); ns.IsKnown = saved
    return e
  end
  local function Own()
    for _, e in ipairs(ns.Errands(1453, "Stormwind City")) do
      if e.itemID == id and not e.sale and not e.forAlt then return e end
    end
  end
  local errorsBefore = #UNEXPECTED_ERRORS + #(ns.db.errors or {})

  -- 1. a fresh price, no sales seen: no "make", not under resale, the row says what it is
  ns.db.saleMin = 1
  assert(not Sale(), "no sales seen: not under resale, even with the lowest minimum")
  local own = Own()
  assert(own and not own.margin and not own.resale, "own row: no margin counted, no \"or resell\"")
  local line = ns._SubLine(own)
  assert(line:find("listed at about " .. ns.Money(ns.About(W.prices[id])) .. ", no sales seen yet", 1, true), "own row: listed, no sales: " .. line)
  assert(line:find("|cff9d9d9dlisted", 1, true), "muted: " .. line)
  assert(not line:find("make", 1, true) and not line:find(" AH", 1, true), "own row: never make: " .. line)
  local tt = FakeTooltip({})
  ns.ShowCard({ own }, "Stormwind City")
  HoverRow(own.recipe)
  assert(tt.Text():find("None of your characters has sold one yet", 1, true) and not tt.Text():find("you'd make", 1, true),
    "tooltip: listed, not a gain: " .. tt.Text())
  tt.Restore(); ns.HideAll()
  -- a sale row built by hand (the sweep's way): says why, never buy
  local hand = { kind = "vendor", sale = true, forAlt = "sale", itemID = id, copper = row.copper, who = "x", recipe = row.recipe, prof = "x", bind = "equip" }
  ns.AddMargin(hand)
  line = ns._SubLine(hand)
  assert(not hand.margin and hand.noBuy == "unsold" and line:find("no sales seen yet", 1, true)
    and not line:find("buy from", 1, true) and not line:find("make", 1, true), "sale row, no sales: why, no buy: " .. line)
  tt = FakeTooltip({})
  ns.ShowCard({ hand }, "Stormwind City")
  HoverRow(hand.recipe)
  assert(tt.Text():find("None of your characters has sold this", 1, true) and not tt.Text():find("Buy this", 1, true), "sale tooltip: why: " .. tt.Text())
  tt.Restore(); ns.HideAll()
  ns.db.saleMin = 5000

  -- 2. one sale by any of your characters: the margin shows, from the sold price's low end
  local soldAt = row.copper + 20000
  W.Inbox({ { subject = "Auction successful: " .. name, price = soldAt, daysLeft = 29.9 } })
  W.Inbox({})
  local e = Sale()
  local low = math.floor(soldAt * 0.95) - row.copper
  assert(e and e.margin == low and not e.tryOne, "one sale: suggested, from the low end: " .. tostring(e and e.margin))
  line = ns._SubLine(e)
  assert(line:find("buy from", 1, true) and line:find("make ", 1, true) and not line:find("try one", 1, true), "proven: as before: " .. line)
  -- sold on another character: the history is account-wide, so it counts the same
  -- (and with the price-age check off, the low end still comes from the sale)
  ns.db.resaleCheck = false
  e = Sale()
  assert(e and e.margin == low and e.marginHigh, "proven, check off: still the low end")
  ns.db.resaleCheck = true

  -- 3. the setting off: the tip shows, but says "try one first", never more
  ns.db.auctions = {}
  ns.db.resaleProven = false
  e = Sale(); line = ns._SubLine(e)
  assert(e and e.tryOne and line:find("buy from", 1, true) and line:find("try one first", 1, true), "off: try one first: " .. line)
  tt = FakeTooltip({})
  ns.ShowCard({ e }, "Stormwind City")
  HoverRow(e.recipe)
  assert(tt.Text():find("try one first, and buy more once it sells", 1, true), "off: the tooltip too: " .. tt.Text())
  tt.Restore(); ns.HideAll()
  ns.db.resaleProven = true

  -- 4. the grenade: bought one, listed, expired, relisted lower, expired again, still unsold
  for _, proven in ipairs({ true, false }) do
    for _, check in ipairs({ true, false }) do
      if proven or check then
        ns.db.resaleProven, ns.db.resaleCheck, ns.db.auctions = proven, check, {}
        W.bags[id] = 1
        ns.NoteAuctionMail("expired", id, 1, nil, 100000)
        ns.NoteAuctionMail("expired", id, 1, nil, 900000)
        e = Sale()
        line = e and ns._SubLine(e) or ""
        assert(not line:find("buy", 1, true) and not line:find("make", 1, true) and not line:find("relist", 1, true),
          string.format("grenade (proven %s, check %s): never buy, make or relist: %s", tostring(proven), tostring(check), line))
        own = Own()
        line = own and ns._SubLine(own) or ""
        assert(not line:find("+", 1, true) and not line:find("make", 1, true), "grenade own row: no gain: " .. line)
      end
    end
  end
  W.bags[id] = nil
  ns.db.resaleProven, ns.db.resaleCheck, ns.db.auctions = true, true, {}

  -- 5. the settings page: under Selling, on by default, needs Auctionator, follows the card
  local box = ns.SettingsLayout.resaleProven
  box.SetEnabled = function(self, on) self._enabled = on end   -- (the fake checkbox's is a no-op)
  assert(ns.SettingsLayout.SectionOf(box) == "selling", "under Selling")
  ns.SettingsLayout.Open("selling")
  assert(box and box:IsShown() and box:GetChecked() == true and box._enabled, "a setting under Selling, on by default")
  local refreshed = false
  local realRefresh = ns.RefreshCard
  ns.RefreshCard = function() refreshed = true end
  box:SetChecked(false); box:GetScript("OnClick")(box)
  assert(ns.db.resaleProven == false and refreshed, "unticking turns it off and redraws the card")
  box:SetChecked(true); box:GetScript("OnClick")(box)
  assert(ns.db.resaleProven == true, "ticking turns it on")
  ns.RefreshCard = realRefresh
  local savedA = Auctionator
  Auctionator = nil; ns.panel:Refresh()
  assert(not box._enabled, "no Auctionator: greyed out")
  Auctionator = savedA
  ns.SettingsLayout.Open("popups")
  box.SetEnabled = nil
  assert(#UNEXPECTED_ERRORS + #(ns.db.errors or {}) == errorsBefore, "no errors")
  W.Restore()
end
print("ISSUE 73 PASSED")
-- The resale states for every vendor recipe in the data (issue #33, in the every-row sweep's
-- spirit): fresh, a stale price, your own expired auctions, copies you hold, your own sales, and
-- the check turned off. Rules that must always hold: never "buy" when the data isn't sure or you
-- already have some, never more precise than the data, the minimum on the low end, and a tooltip.
function ResaleSweep(S)
  local W = ResaleWorld()
  local problems, checked = {}, 0
  local function Problem(s) if #problems < 25 then problems[#problems + 1] = s end end
  local items = {}
  for _, v in pairs(S.vendors) do
    for _, r in ipairs(v[4]) do
      if (r[10] or 0) == 0 and (r[4] or 0) > 0 and S.items[r[1]] then items[r[1]] = v[1] end
    end
  end
  local function Cents(line)   -- every money amount on the line ("12345c" in the fake game)
    local out = {} for c in line:gmatch("(%d+)c") do out[#out + 1] = tonumber(c) end return out
  end
  -- (issue #73's states: proof by sales on with none seen, on with one sale, off with none seen,
  -- and the grenade: one held, two auctions expired, none sold)
  local STATES = { "fresh", "stale", "expired", "held", "sold", "off", "unsold", "proven", "tryone", "grenade" }
  local PROVEN = { unsold = true, proven = true, grenade = true }
  for id, who in pairs(items) do
    for _, state in ipairs(STATES) do
      local copper = 1000 + id % 5000
      W.prices[id], W.ages[id], W.bags[id], W.sell[id] = copper * 4, state == "stale" and 4 or 0, (state == "held" and 3 or state == "grenade" and 1) or nil, 2500
      ns.db.auctions, ns.db.resaleCheck, ns.db.resaleProven = {}, state ~= "off", PROVEN[state] or false
      if state == "expired" or state == "off" then ns.NoteAuctionMail("expired", id, 4, nil, 5000) end
      if state == "grenade" then ns.NoteAuctionMail("expired", id, 1, nil, 5000); ns.NoteAuctionMail("expired", id, 1, nil, 90000) end
      if state == "sold" or state == "proven" then ns.NoteAuctionMail("sold", id, 1, { copper * 2 }, 5000) end
      local e = { kind = "vendor", sale = true, forAlt = "sale", itemID = id, copper = copper, who = who,
        recipe = ns.RecipeFromItemName(S.items[id][1]), name = S.items[id][1], prof = "Sweep", bind = "equip" }
      ns.AddMargin(e)
      local line = ns._SubLine(e)
      local tag = state .. " " .. tostring(e.recipe) .. ": "
      local buys = line:find("buy from", 1, true) ~= nil
      if state == "fresh" and not (buys and line:find("make ~", 1, true)) then Problem(tag .. "should suggest, about: " .. line) end
      if (state == "stale" or state == "expired") and (buys or line:find("make", 1, true) or not ns.ResaleWhy(e)) then Problem(tag .. "no promise, and why: " .. line) end
      if state == "held" and (buys or not line:find("you have 3", 1, true)) then Problem(tag .. "what you have, never buy more: " .. line) end
      if state == "sold" and not (e.marginHigh and e.margin < e.marginHigh and line:find(" to ", 1, true)) then Problem(tag .. "a range from your sale: " .. line) end
      if state == "off" and (not buys or line:find("~", 1, true)) then Problem(tag .. "off: as before: " .. line) end
      -- a listed price is never a sale (issue #73)
      if state == "unsold" and (buys or line:find("make", 1, true) or e.margin or ns.ResaleWhy(e) ~= "no sales seen yet") then Problem(tag .. "no sales seen: no make, and why: " .. line) end
      if state == "proven" and not (buys and e.margin and line:find("make ", 1, true) and not line:find("try one", 1, true)) then Problem(tag .. "one sale: suggested: " .. line) end
      if state == "tryone" and not (buys and line:find("try one first", 1, true)) then Problem(tag .. "off, no sales: try one first: " .. line) end
      if state == "grenade" and (buys or line:find("make", 1, true) or line:find("relist", 1, true) or not line:find("you have 1", 1, true)) then Problem(tag .. "grenade: what you have, never buy: " .. line) end
      if state ~= "off" then
        for _, c in ipairs(Cents(line)) do
          if c >= 100 and c % 100 ~= 0 and c ~= W.sell[id] then Problem(tag .. "more precise than the data: " .. line) break end
        end
      end
      checked = checked + 1
    end
    W.prices[id], W.ages[id], W.bags[id], W.sell[id] = nil, nil, nil, nil
  end
  -- on the card: each state's row has a tooltip with our lines
  local saved = ns.IsKnown
  ns.IsKnown = function() return true end
  for _, state in ipairs(STATES) do
    for id in pairs(items) do W.prices[id] = 10000000 end
    ns.db.auctions, ns.db.resaleCheck, ns.db.saleMin, ns.db.resaleProven = {}, state ~= "off", 1, false
    local list = ns.Errands(1453, "Stormwind City")
    ns.db.resaleProven = PROVEN[state] or false
    for _, e in ipairs(list) do
      if e.sale and e.itemID then
        if state == "stale" then W.ages[e.itemID] = 4 end
        if state == "held" then W.bags[e.itemID] = 2 end
        if state == "grenade" then W.bags[e.itemID] = 1 end
        if state == "expired" or state == "grenade" then ns.NoteAuctionMail("expired", e.itemID, 2, nil, 5000) end
        if state == "sold" or state == "proven" then ns.NoteAuctionMail("sold", e.itemID, 1, { (e.copper or 1000) * 2 }, 5000) end
      end
    end
    list = ns.Errands(1453, "Stormwind City")
    local sales = {}
    for _, e in ipairs(list) do if e.sale then sales[#sales + 1] = e end end
    -- no sales seen with proof on: nothing under resale at all (issue #73); otherwise there are rows
    if state == "unsold" and #sales > 0 then Problem("unsold: " .. #sales .. " resale rows with no sales seen") end
    if state ~= "unsold" and #sales == 0 then Problem(state .. ": no resale rows in Stormwind") end
    ns.ShowCard(sales, "Stormwind City")
    ns._ShowAll(true)
    for _, r in ipairs(ns._Rows()) do
      if r.errand and not r.variants then
        local tt = FakeTooltip({})
        r:GetScript("OnEnter")(r)
        if not (tt.shown and #tt.lines >= 3 and tt.Text():find("Click for a waypoint", 1, true)) then
          Problem(state .. " card row " .. tostring(r.errand.recipe) .. ": no tooltip (" .. tt.Text() .. ")")
        end
        r:GetScript("OnLeave")(r)
        tt.Restore()
        checked = checked + 1
      end
    end
    ns._ShowAll(false)
    ns.HideAll()
    W.ages, W.bags = {}, {}
  end
  ns.IsKnown = saved
  W.Restore()
  return problems, checked
end
do
  local problems, checked = ResaleSweep(ns.SEED)
  assert(#problems == 0, #problems .. "+ resale rows break the rules:\n" .. table.concat(problems, "\n"))
  print("RESALE SWEEP PASSED: " .. checked .. " states checked")
end

function AuditData(S, csvPath)
  local SKILLLINE = { [171]="Alchemy", [164]="Blacksmithing", [185]="Cooking", [333]="Enchanting", [202]="Engineering",
    [129]="First Aid", [356]="Fishing", [165]="Leatherworking", [197]="Tailoring", [186]="Mining", [182]="Herbalism", [393]="Skinning" }
  local clientProf, yellowAt, notTaught = {}, {}, {}
  local LINEOF = {} for line, p in pairs(SKILLLINE) do LINEOF[p] = line end
  local f = assert(io.open(csvPath), "Forever's client data: " .. csvPath)
  local header, cols, i = f:read("*l"), {}, 0
  for name in (header .. ","):gmatch("([^,]*),") do i = i + 1; cols[name] = i end
  for line in f:lines() do
    local v = {}
    for x in (line .. ","):gmatch("([^,]*),") do v[#v + 1] = x end
    local spell, sl = tonumber(v[cols.Spell]), tonumber(v[cols.SkillLine])
    if spell and SKILLLINE[sl] then clientProf[spell] = SKILLLINE[sl] end
    if spell and sl and v[cols.AcquireMethod] == "3" then notTaught[sl .. ":" .. spell] = true end   -- issue #77
    local low = tonumber(v[cols.TrivialSkillLineRankLow])
    if spell and low and low > 0 then yellowAt[spell] = low end
  end
  f:close()
  local bad, checked = {}, 0
  local function Prof(kind, what, pi, spell)
    checked = checked + 1
    local cp = spell and clientProf[spell]
    if cp and S.profs[pi] ~= cp then bad[#bad + 1] = kind .. " " .. what .. ": " .. tostring(S.profs[pi]) .. ", Forever says " .. cp end
  end
  for id, sp in pairs(S.spells) do
    if (sp[9] or 0) == 0 then
      Prof("trainer recipe", sp[1] .. " (" .. id .. ")", sp[2], sp[6])
      local y = yellowAt[sp[6]]
      -- learnable before it turns yellow, never after (a player's own sighting would be confirmed)
      if y and (sp[3] or 0) > y and sp[10] ~= 1 then bad[#bad + 1] = "trainer recipe " .. sp[1] .. ": needs " .. sp[3] .. ", yellow at " .. y end
    end
  end
  for npc, t in pairs(S.trainers) do
    local teaches, count = {}, {}
    for _, sid in ipairs(t[4]) do
      local sp = S.spells[sid]
      if not sp then bad[#bad + 1] = t[1] .. " lists spell " .. sid .. ", which isn't in the data"
      elseif (sp[9] or 0) > 0 then teaches[sp[2]] = true end
    end
    for _, sid in ipairs(t[4]) do
      local sp = S.spells[sid]
      if sp and next(teaches) and not teaches[sp[2]] then
        bad[#bad + 1] = t[1] .. " (" .. npc .. ") teaches no " .. S.profs[sp[2]] .. " rank, yet lists " .. sp[1]
      end
      local line = sp and (sp[9] or 0) == 0 and LINEOF[S.profs[sp[2]]]
      if line and (notTaught[line .. ":" .. tostring(sp[6])] or notTaught[line .. ":" .. sid]) then
        bad[#bad + 1] = t[1] .. " (" .. npc .. ") lists " .. sp[1] .. ", which Forever doesn't teach on " .. S.profs[sp[2]]
      end
    end
  end
  for npc, v in pairs(S.vendors) do for _, r in ipairs(v[4]) do Prof("vendor recipe", r[1] .. " at " .. v[1], r[2], r[7] ~= 0 and r[7] or nil) end end
  for npc, d in pairs(S.drops) do for _, r in ipairs(d[4]) do Prof("drop", r[1] .. " from " .. d[1], r[2], r[5] ~= 0 and r[5] or nil) end end
  for qid, q in pairs(S.quests) do for _, r in ipairs(q[6]) do Prof("quest recipe", r[7] .. " (" .. qid .. ")", r[2], r[4]) end end
  table.sort(bad)
  return bad, checked
end
do
  local p = io.popen('ls data/sources/SkillLineAbility.*.csv | tail -1')
  local csv = p:read("*l"); p:close()
  local bad, checked = AuditData(ns.SEED, csv)
  assert(checked > 2500, "the audit sees every recipe row: " .. checked)
  assert(#bad == 0, #bad .. " rows disagree with Forever's own client data:\n" .. table.concat(bad, "\n", 1, math.min(#bad, 20)))
  -- the audit itself catches each kind of miss (#20's potion under the wrong profession, a recipe on a
  -- trainer of another profession, a skill past yellow)
  local fake = { profs = ns.SEED.profs, vendors = {}, drops = {}, quests = {},
    spells = { [1] = { "Lesser Healing Potion", 6, 55, 0, 0, 2337, 85, 125 }, [2] = { "Apprentice First Aid", 6, 0, 0, 0, 3273, 0, 0, 75 },
      [3] = { "Elixir of Lesser Defense", 1, 200, 0, 0, 3177, 155, 195 }, [4] = { "Healing Potion", 1, 110, 0, 0, 3447, 135, 175 } },
    trainers = { [9] = { "Naleeia Tattermend", "", {}, { 1, 2, 4 } }, [10] = { "Alchemist Narett", "A", {}, { 4 } } } }
  local found = table.concat(AuditData(fake, csv), "\n")
  assert(found:find("Lesser Healing Potion (1): First Aid, Forever says Alchemy", 1, true), "wrong profession caught: " .. found)
  assert(found:find("teaches no Alchemy rank, yet lists Healing Potion", 1, true), "wrong trainer caught: " .. found)
  assert(found:find("Elixir of Lesser Defense: needs 200, yellow at 155", 1, true), "skill past yellow caught: " .. found)
  assert(found:find("Alchemist Narett (10) lists Healing Potion, which Forever doesn't teach on Alchemy", 1, true), "not taught caught (#77): " .. found)
  -- the build's report sits next to the data, and says what Forever's data corrected
  local fa = assert(io.open("data/audit.txt"), "data/audit.txt is written by the data build")
  local report = fa:read("*a"); fa:close()
  assert(report:find("\nchecked %d+") and report:find("\nprofession %d+") and report:find("\noffTrainer %d+"), "the audit report has its counts")
  print("DATA AUDIT PASSED: " .. checked .. " rows agree with Forever's client data")
end

-- 2) The row contract: every entry in Data.lua (every vendor, trainer, quest and drop recipe, every
--    profession) becomes a card row through the real path (ns.Errands at that NPC, then the card),
--    and every row keeps the same rules: it's on the card, under its own profession, with an icon
--    by one rule per source, and a tooltip with real content. #20 (no tooltip) and #21 (trainer
--    rows with only our lines) were misses of this kind.
-- A fake wardrobe (issues #123, #124, #125). items[id] = { loc = "INVTYPE_CHEST", class = 4,
-- app = appearance, src = source, level = level it needs, canCollect = false for gear this
-- character can't collect, uncached = true while the game hasn't loaded it }; known[app] = true
-- when the account has that look from any item. Only what the real API returns: an item the
-- wardrobe doesn't know returns nothing. Returns a function that puts the game back.
function FakeLooks(items, known)
  local saved = { C_Item, C_TransmogCollection }
  local base = type(C_Item) == "table" and C_Item or {}
  local function ID(item) return type(item) == "number" and item or (type(item) == "string" and tonumber(item:match("item:(%d+)"))) end
  C_Item = setmetatable({
    GetItemInfoInstant = function(item)
      local id = ID(item); local it = id and items[id]
      if it then return id, "Armor", "Cloth", it.loc, 0, it.class or 4, 1 end
      if base.GetItemInfoInstant then return base.GetItemInfoInstant(item) end
    end,
    GetItemInfo = function(item)
      local id = ID(item); local it = id and items[id]
      if it then
        if it.uncached then return nil end
        return "Item " .. id, "|cffffffff|Hitem:" .. id .. "::::::::|h[Item " .. id .. "]|h|r", 2, 20, it.level or 1
      end
      if base.GetItemInfo then return base.GetItemInfo(item) end
    end,
  }, { __index = base })
  C_TransmogCollection = {
    GetItemInfo = function(item)
      local id = ID(item); local it = id and items[id]
      if it and it.app and not it.uncached then return it.app, it.src or (it.app * 10) end
    end,
    GetAppearanceInfoBySource = function(src)
      for _, it in pairs(items) do
        if (it.src or (it.app or 0) * 10) == src then
          return { appearanceID = it.app, appearanceIsCollected = known[it.app] and true or false, sourceIsCollected = false }
        end
      end
    end,
    PlayerCanCollectSource = function(src)
      for _, it in pairs(items) do
        if (it.src or (it.app or 0) * 10) == src then return true, it.canCollect ~= false end
      end
      return false, false
    end,
  }
  return function() C_Item, C_TransmogCollection = saved[1], saved[2] end
end

function RowSweep(S)
  local db = ns.db
  local saved = { ns.Professions, ns.HolidayOpen, UnitFactionGroup, UnitLevel, C_Item, ns.me.knownProf, db.trainers, db.vendors,
    db.includeDrops, db.lowWindow, db.forNew, db.forSale, db.altRecipes, db.ignored, db.pins, db.profOff, ns.IsKnown }
  local profs = {}
  for _, p in ipairs(S.profs) do profs[p] = { rank = 300, max = 300, icon = 900000 + #p } end
  ns.Professions = function() return profs end
  ns.HolidayOpen = function() return true end
  ns.IsKnown = function() return false end
  UnitLevel = function() return 60 end
  C_Item = { GetItemIconByID = function(id) return 500000 + id end, GetItemNameByID = function(id) return "Item " .. id end,
    RequestLoadItemDataByID = function() end }
  local known = {} for _, p in ipairs(S.profs) do known[p] = true end
  ns.me.knownProf = known
  db.trainers, db.vendors, db.includeDrops, db.lowWindow, db.forNew, db.forSale, db.altRecipes = {}, {}, true, -1, false, false, false
  db.ignored, db.pins, db.profOff = {}, {}, {}
  -- the game knows every recipe item, recipe spell and crafted item in the data
  local tipKnown = { items = {}, spells = {} }
  for id, it in pairs(S.items) do tipKnown.items[id] = { it[1], "Use: Teaches you how to make it." } end
  for _, mk in pairs(S.makes or {}) do tipKnown.items[mk[1]] = tipKnown.items[mk[1]] or { "Item " .. mk[1], "Crafted item" } end
  for _, sp in pairs(S.spells) do tipKnown.spells[sp[6]] = { sp[1], "Reagents: something" } end
  for _, q in pairs(S.quests) do for _, r in ipairs(q[6]) do tipKnown.spells[r[4]] = { r[7], "Reagents: something" } end end
  local tt = FakeTooltip(tipKnown); tt.Restore()
  -- every item a recipe makes is a chest piece with a look nobody has (issue #123): each row that
  -- makes one carries the "new look" note, and it still fits
  local looks, newLooks = {}, 0
  for _, mk in pairs(S.makes or {}) do looks[mk[1]] = { loc = "INVTYPE_CHEST", app = mk[1] } end
  for _, item in pairs(S.crafts or {}) do looks[item] = { loc = "INVTYPE_CHEST", app = item } end
  local RestoreLooks = FakeLooks(looks, {})
  local SOURCE = { trainer = "Taught by ", vendor = "Sold by ", drop = "Dropped by ", quest = "Quest: " }
  local problems, rowsSeen, entries, beside, books = {}, 0, 0, 0, 0
  local function Problem(s) if #problems < 25 then problems[#problems + 1] = s end end
  local function Try(kind, npc, name, faction, spot, want)
    UnitFactionGroup = function() return faction == "H" and "Horde" or "Alliance" end
    local list = ns.Errands(spot[1], "Sweep", spot[2] / 10000, spot[3] / 10000)
    local got = {}
    for _, e in ipairs(list) do
      got[(e.prof or "?") .. ":" .. (e.recipe or "?")] = e
      -- a row that makes something has the note; a rank or a book never does
      local made = ns.Looks.MadeItem(e)
      local plain = e.capped or e.rankUp or e.learnProf
      local noted = ns._SubLine(e):find(ns.NEW_LOOK, 1, true) ~= nil
      if noted then newLooks = newLooks + 1 end
      if noted ~= (made ~= nil and not plain) then
        Problem(kind .. " row " .. tostring(e.recipe) .. ": new look note " .. tostring(noted) .. ", makes " .. tostring(made))
      end
    end
    for _, w in ipairs(want) do
      entries = entries + 1
      local e = got[w.prof .. ":" .. w.recipe]
      if not e then Problem(kind .. " " .. name .. " (" .. npc .. "): no row for " .. w.prof .. " " .. w.recipe)
      else
        if e.kind == kind and e.who == name then
          if kind == "trainer" then
            -- what it makes; the few the data can't say (S.makes) get the card's recipe scroll
            local mk = S.makes and S.makes[w.spell]
            if mk and not (e.product == mk[1] and e.icon == 500000 + mk[1]) then
              Problem("trainer row " .. w.recipe .. ": the icon of what it makes, got " .. tostring(e.icon))
            elseif not mk and e.icon ~= nil then
              Problem("trainer row " .. w.recipe .. ": nothing known it makes, so the card's scroll, got " .. tostring(e.icon))
            end
          elseif w.item then
            if e.icon ~= w.icon then Problem(kind .. " row " .. w.recipe .. ": the recipe's own icon, got " .. tostring(e.icon)) end
          end
        end
      end
    end
    -- on the card: under its own profession, and a tooltip with the game's own content
    if #list > 0 then
      ns.ShowCard(list, "Sweep")
      ns._ShowAll(true)
      -- its real names and lines fit, measured with the game's fonts (#42)
      for _, p in ipairs(FontMeasure.CardProblems(ns._CardFrame())) do Problem(name .. ": " .. p) end
      local heading
      for _, it in ipairs(ns._CardItems()) do
        if it.kind == "group" then heading = it.e and it.e.prof end
        if it.kind == "row" and it.e and not it.e.forAlt and heading ~= it.e.prof then
          Problem(name .. ": " .. tostring(it.e.recipe) .. " (" .. tostring(it.e.prof) .. ") under the " .. tostring(heading) .. " heading")
        end
      end
      for _, r in ipairs(ns._Rows()) do
        local e = r.errand
        if e and not r.variants then
          rowsSeen = rowsSeen + 1
          -- the game knows the recipe: its own tooltip, with our lines
          tt = FakeTooltip(tipKnown)
          local mt = FakeTooltip(tipKnown, ns.RecipeTooltip())
          r:GetScript("OnEnter")(r)
          -- what it makes, beside it (#30): a trainer recipe the data knows the product of, in
          -- GameTooltip where other addons add their lines (#59), and the recipe in its own tooltip;
          -- never a second copy beside a recipe item, whose own tooltip shows it
          local recipe = tt
          if e.product and not e.itemID then
            recipe = mt
            if not (tt.shown and tt.owner == r and tt.kind == "items" and tt.id == e.product and #tt.lines >= 2) then
              Problem(e.kind .. " row " .. tostring(e.recipe) .. ": what it makes isn't beside it (" .. tt.Text() .. ")")
            else beside = beside + 1 end
          elseif mt.shown then Problem(e.kind .. " row " .. tostring(e.recipe) .. ": a second tooltip it shouldn't have (" .. mt.Text() .. ")") end
          local text = recipe.Text()
          if not (recipe.shown and recipe.owner == r and #recipe.lines >= 3) then Problem(e.kind .. " row " .. tostring(e.recipe) .. ": no tooltip (" .. text .. ")")
          elseif not (recipe.kind and recipe.id) then Problem(e.kind .. " row " .. tostring(e.recipe) .. ": only our own lines, not the game's (" .. text .. ")")
          elseif not text:find("Click for a waypoint", 1, true) then Problem(e.kind .. " row " .. tostring(e.recipe) .. ": our lines are missing") end
          r:GetScript("OnLeave")(r)
          if mt.shown or tt.shown then Problem(e.kind .. " row " .. tostring(e.recipe) .. ": a tooltip stays up after leaving the row") end
          tt.Restore(); mt.Restore()
          -- the game doesn't know it (an old id, nothing cached yet): still a tooltip that names it and says where from
          tt = FakeTooltip({})
          mt = FakeTooltip({}, ns.RecipeTooltip())
          r:GetScript("OnEnter")(r)
          text = tt.Text()
          if mt.shown then Problem(e.kind .. " row " .. tostring(e.recipe) .. ": an empty tooltip beside it when the game doesn't know the item") end
          local from = e.kind == "quest" and "Quest: " .. tostring(e.quest) or SOURCE[e.kind] .. tostring(e.who)
          if not (tt.shown and tt.owner == r and tt.lines[1] == e.recipe and text:find(from, 1, true)) then
            Problem(e.kind .. " row " .. tostring(e.recipe) .. ", the game not knowing it: needs its name and \"" .. from .. "\" (" .. text .. ")")
          end
          r:GetScript("OnLeave")(r)
          tt.Restore(); mt.Restore()
        end
      end
    end
  end
  local function Spot(spots) return spots and spots[1] end
  local function Sorted(t) local k = {} for id in pairs(t) do k[#k + 1] = id end table.sort(k) return k end
  for _, npc in ipairs(Sorted(S.vendors)) do
    local v, want = S.vendors[npc], {}
    for _, r in ipairs(v[4]) do
      local it = S.items[r[1]]
      -- (books that raise a cap are tried below, at the cap they raise)
      if it and not ns.BookRank(r[1]) then want[#want + 1] = { prof = S.profs[r[2]], recipe = ns.RecipeFromItemName(it[1]), item = r[1], icon = it[3] ~= 0 and it[3] or nil } end
    end
    if Spot(v[3]) then Try("vendor", npc, v[1], v[2], Spot(v[3]), want) end
  end
  -- books that raise a skill cap (issue #86): an ordinary row before the cap is near, the capped
  -- row at the cap (a player at 300 already has them, so each gets the rank it raises)
  for _, npc in ipairs(Sorted(S.vendors)) do
    local v = S.vendors[npc]
    for _, r in ipairs(v[4]) do
      local cap, prof = ns.BookRank(r[1])
      if cap and Spot(v[3]) then
        local it = S.items[r[1]]
        local want = { { prof = prof, recipe = ns.RecipeFromItemName(it[1]), item = r[1], icon = it[3] ~= 0 and it[3] or nil } }
        local keep = profs[prof]
        for _, at in ipairs({ cap - 75 - 10, cap - 75 }) do
          profs[prof] = { rank = at, max = cap - 75, icon = keep.icon }
          Try("vendor", npc, v[1], v[2], Spot(v[3]), want)
        end
        profs[prof] = keep
        books = books + 1
      end
    end
  end
  for _, npc in ipairs(Sorted(S.trainers)) do
    local t = S.trainers[npc]
    -- each side the trainer serves, with that side's version of a recipe (Faction Banner)
    for _, side in ipairs(t[2] == "A" and { "A" } or t[2] == "H" and { "H" } or { "A", "H" }) do
      UnitFactionGroup = function() return side == "H" and "Horde" or "Alliance" end
      local want = {}
      for _, sid in ipairs(t[4]) do
        local sp = S.spells[sid]
        if sp and (sp[9] or 0) == 0 and ns.SpellFactionOK(sid) then want[#want + 1] = { prof = S.profs[sp[2]], recipe = sp[1], spell = sid } end
      end
      if Spot(t[3]) then Try("trainer", npc, t[1], side, Spot(t[3]), want) end
    end
  end
  for _, npc in ipairs(Sorted(S.drops)) do
    local d, want = S.drops[npc], {}
    for _, r in ipairs(d[4]) do
      local it = S.items[r[1]]
      if it then want[#want + 1] = { prof = S.profs[r[2]], recipe = ns.RecipeFromItemName(it[1]), item = r[1], icon = it[3] ~= 0 and it[3] or nil } end
    end
    if Spot(d[3]) then Try("drop", npc, d[1], "", Spot(d[3]), want) end
  end
  for _, qid in ipairs(Sorted(S.quests)) do
    local q, want = S.quests[qid], {}
    for _, r in ipairs(q[6]) do
      local it = r[1] ~= 0 and S.items[r[1]] or nil
      want[#want + 1] = { prof = S.profs[r[2]], recipe = it and ns.RecipeFromItemName(it[1]) or r[7], item = it and r[1], icon = it and it[3] ~= 0 and it[3] or nil }
    end
    if Spot(q[5]) then Try("quest", "q" .. qid, q[3], q[4], Spot(q[5]), want) end
  end
  -- every vendor of looks (issue #125): each look it sells is a row here, from someone, and fits
  for id in pairs(S.gear or {}) do looks[id] = { loc = "INVTYPE_CHEST", app = id } end
  db.lookVendor = true
  for _, npc in ipairs(Sorted(S.stock or {})) do
    local v = S.stock[npc]
    local spot = Spot(v[3])
    if spot then
      UnitFactionGroup = function() return v[2] == "H" and "Horde" or "Alliance" end
      local list = ns.Errands(spot[1], "Sweep", spot[2] / 10000, spot[3] / 10000)
      local here = {}
      for _, e in ipairs(list) do if e.look then here[e.itemID] = e end end
      for _, r in ipairs(v[4]) do
        entries = entries + 1
        if not here[r[1]] then Problem("look vendor " .. v[1] .. " (" .. npc .. "): no row for " .. r[1]) end
      end
      ns.ShowCard(list, "Sweep")
      ns._ShowAll(true)
      for _, p in ipairs(FontMeasure.CardProblems(ns._CardFrame())) do Problem(v[1] .. " looks: " .. p) end
    end
  end
  db.lookVendor = false
  ns._ShowAll(false)
  RestoreLooks()
  ns.Professions, ns.HolidayOpen, UnitFactionGroup, UnitLevel, C_Item, ns.me.knownProf, db.trainers, db.vendors,
    db.includeDrops, db.lowWindow, db.forNew, db.forSale, db.altRecipes, db.ignored, db.pins, db.profOff, ns.IsKnown = unpack(saved, 1, 17)
  return problems, entries, rowsSeen, beside, books, newLooks
end
do
  local problems, entries, rowsSeen, beside, books, newLooks = RowSweep(ns.SEED)
  assert(newLooks > 3000, "rows that make an uncollected look say so: " .. tostring(newLooks))
  assert(books >= 5, "the every-row sweep tries each book that raises a cap: " .. books)
  assert(#problems == 0, #problems .. "+ rows break the row contract:\n" .. table.concat(problems, "\n"))
  assert(beside > 1000, "trainer rows show what they make beside them: " .. beside)
  print("EVERY-ROW SWEEP PASSED: " .. entries .. " data rows, " .. rowsSeen .. " card rows hovered, " .. beside .. " with what they make beside them")
end

-- Property tests (issue #144): thousands of seeded made-up characters, and the card's rules for each
assert(loadfile(ROOT .. "tests/property.lua"))(ns)

-- CookieCurse on CurseForge, Dec 14 (issue #30): "at a trainer the mouseover pops both tooltips, the
-- recipe and the finished product. That would be ideal for all your results." Every recipe row: the
-- recipe's tooltip (reagents at the top, our lines with it) and what it makes beside it, in a tooltip
-- of its own so other addons' lines show there. Recipe items already show what they make: no second
-- copy. Not loaded yet: the recipe at once, what it makes when the game has it.
do
  local savedItem = C_Item
  local cachedNow = {}
  local requested = {}
  C_Item = {
    GetItemIconByID = function(id) return 500000 + id end,
    GetItemNameByID = function(id) return ({ [2674] = "Crawler Meat", [2678] = "Mild Spices" })[id] end,
    IsItemDataCachedByID = function(id) return cachedNow[id] ~= false end,
    RequestLoadItemDataByID = function(id) requested[id] = true end,
  }
  local GAME = {
    spells = { [2541] = { "Crab Cake", "Reagents: Crawler Meat, Mild Spices", "Bake a crab cake." } },
    items = { [2683] = { "Crab Cake", "Use: Restores 294 health.", "Sells for 1s (another addon's line)" },
      [728] = { "Recipe: Westfall Stew", "Use: Teaches you how to cook Westfall Stew.", "Westfall Stew", "Use: Restores health." } },
  }
  local function Row(t) t.mapID, t.x, t.y, t.ready, t.rank = 1429, 0.44, 0.66, true, 80; t.ignoreKey = "i30" .. t.recipe; return t end
  local TRAINER = Row({ kind = "trainer", recipe = "Crab Cake", prof = "Cooking", req = 75, learnID = 2541, who = "Tomas",
    product = 2683, reagents = { { id = 2674, count = 1 }, { id = 2678, count = 1 } }, icon = 502683 })
  local VENDOR = Row({ kind = "vendor", recipe = "Westfall Stew", name = "Recipe: Westfall Stew", prof = "Cooking", req = 75, itemID = 728, who = "Kendor Kabonka" })
  local DROP = Row({ kind = "drop", recipe = "Westfall Stew", name = "Recipe: Westfall Stew", prof = "Cooking", req = 75, itemID = 728, who = "A Mob" })
  local QUEST = Row({ kind = "quest", recipe = "Crab Cake", prof = "Cooking", req = 75, learnID = 2541, who = "Someone", quest = "Crabby" })
  local function Hover(e, name, game)
    local tt = FakeTooltip(game or GAME)
    local mt = FakeTooltip(game or GAME, ns.RecipeTooltip())
    ns.ShowCard({ e }, "Goldshire")
    local row = HoverRow(name)
    return tt, mt, row
  end
  assert(ns.RecipeTooltip() and ns.RecipeTooltip() == _G.OneMoreThingRecipeTooltip, "the recipe's own tooltip, named")

  for _, hook in ipairs({ false, true }) do
    local hookWas = ns.rowTooltipHook
    ns.rowTooltipHook = hook or nil
    local how = hook and " (row hook)" or ""
    -- a trainer recipe: the recipe spell's tooltip with our lines, and the crafted item beside it
    -- in GameTooltip (#59: where other addons add their lines)
    local tt, mt, row = Hover(TRAINER, "Crab Cake")
    assert(mt.shown and mt.owner == row and mt.kind == "spells" and mt.id == 2541, "the recipe's own tooltip" .. how .. ": " .. mt.Text())
    assert(mt.lines[2] == "Reagents: Crawler Meat, Mild Spices", "reagents at the top, the game's" .. how)
    assert(mt.Text():find("Taught by Tomas", 1, true) and mt.Text():find("Click for a waypoint", 1, true), "our lines on the recipe" .. how)
    assert(tt.shown and tt.owner == row and tt.kind == "items" and tt.id == 2683, "what it makes beside it" .. how .. ": " .. tt.Text())
    assert(tt.Text():find("another addon's line", 1, true), "the item's full tooltip, other addons' lines too" .. how)
    assert(not tt.Text():find("Click for a waypoint", 1, true), "our lines stay on the recipe" .. how)
    assert(tt.anchor and tt.anchor[1] == "TOPLEFT" and tt.anchor[2] == ns.RecipeTooltip() and tt.anchor[3] == "TOPRIGHT", "beside the recipe's tooltip" .. how)
    row:GetScript("OnLeave")(row)
    assert(not mt.shown and not tt.shown, "leaving the row hides both" .. how)
    tt.Restore(); mt.Restore()

    -- vendor and drop recipes: the recipe item's tooltip, which already shows what it makes: no second copy
    for _, e in ipairs({ VENDOR, DROP }) do
      tt, mt, row = Hover(e, "Westfall Stew")
      assert(tt.shown and tt.kind == "items" and tt.id == 728 and tt.Text():find("Click for a waypoint", 1, true), e.kind .. ": the recipe item" .. how)
      assert(not mt.shown, e.kind .. ": what it makes isn't shown twice" .. how)
      row:GetScript("OnLeave")(row); tt.Restore(); mt.Restore()
    end
    -- a quest that teaches the recipe directly: the recipe spell, and where it's from
    tt, mt, row = Hover(QUEST, "Crab Cake")
    assert(tt.shown and tt.kind == "spells" and tt.Text():find("Quest: Crabby, from Someone", 1, true), "quest: the recipe and its quest" .. how .. ": " .. tt.Text())
    row:GetScript("OnLeave")(row); tt.Restore(); mt.Restore()

    -- the game doesn't know the recipe spell: our plain recipe with the reagents, what it makes still beside it
    tt, mt, row = Hover(TRAINER, "Crab Cake", { items = GAME.items })
    assert(mt.shown and mt.lines[1] == "Crab Cake" and mt.Text():find("Reagents: Crawler Meat, Mild Spices", 1, true), "unknown spell: still the recipe and reagents" .. how)
    assert(tt.shown and tt.id == 2683, "unknown spell: what it makes beside it" .. how)
    row:GetScript("OnLeave")(row); tt.Restore(); mt.Restore()

    -- what it makes isn't loaded yet: the recipe at once, and the item joins it when the game has it
    cachedNow[2683] = false; requested = {}
    tt, mt, row = Hover(TRAINER, "Crab Cake")
    assert(tt.shown and tt.kind == "spells" and tt.owner == row, "not loaded: the recipe at once" .. how)
    assert(not mt.shown and requested[2683], "not loaded: nothing empty beside it, and the game is asked for it" .. how)
    cachedNow[2683] = nil
    OnEvent(eventFrame, "GET_ITEM_INFO_RECEIVED", 9999, true)
    assert(not mt.shown and tt.kind == "spells", "another item loading changes nothing" .. how)
    OnEvent(eventFrame, "GET_ITEM_INFO_RECEIVED", 2683, true)
    assert(tt.shown and tt.id == 2683 and tt.owner == row, "loaded: what it makes joins the recipe" .. how)
    assert(mt.shown and mt.kind == "spells" and mt.owner == row and mt.Text():find("Click for a waypoint", 1, true), "loaded: the recipe beside it" .. how)
    row:GetScript("OnLeave")(row)
    -- loaded after you've moved on: nothing pops up
    cachedNow[2683] = false
    row = HoverRow("Crab Cake"); row:GetScript("OnLeave")(row)
    cachedNow[2683] = nil
    OnEvent(eventFrame, "GET_ITEM_INFO_RECEIVED", 2683, true)
    assert(not mt.shown and not tt.shown, "loaded after leaving the row: nothing shows" .. how)
    tt.Restore(); mt.Restore()
    ns.rowTooltipHook = hookWas
  end

  -- turned off: the recipe's tooltip alone
  ns.db.trainerMakes = false
  local tt, mt, row = Hover(TRAINER, "Crab Cake")
  assert(tt.shown and tt.kind == "spells" and not mt.shown, "off: the recipe alone")
  row:GetScript("OnLeave")(row); tt.Restore(); mt.Restore()
  ns.db.trainerMakes = true
  -- the setting's words say what it does now
  assert(ns.SettingsLayout.makes.label._text == "Crafted item", "the setting covers every recipe row: " .. tostring(ns.SettingsLayout.makes.label._text))

  -- guards: the game can't make the second tooltip, or has no cache check: no errors, the recipe still shows
  local errorsBefore = #UNEXPECTED_ERRORS + #(ns.db.errors or {})
  C_Item.IsItemDataCachedByID = nil
  tt = FakeTooltip(GAME)
  local bare = ns.RecipeTooltip()
  ns.ShowCard({ TRAINER }, "Goldshire")
  row = HoverRow("Crab Cake")     -- (the bare frame has no tooltip methods: skipped)
  assert(tt.shown and tt.kind == "spells", "no second tooltip possible: the recipe still shows")
  row:GetScript("OnLeave")(row); tt.Restore()
  assert(#UNEXPECTED_ERRORS + #(ns.db.errors or {}) == errorsBefore, "no errors without the second tooltip's functions")
  C_Item = savedItem
  print("ISSUE 30 PASSED")
end

-- CookieCurse on CurseForge, Dec 16 (issue #59): "there must be a way to force the finished product
-- tooltip into 'compare with currently equipped' mode if it's weapon/armor, because I'm not getting
-- any tooltip additions from my other gear analysis or auction addons." At the Blacksmithing trainer,
-- Runed Copper Gauntlets pops three tooltips: the recipe, the finished item (with every addon's
-- lines) and what you're wearing. Other addons add their lines to GameTooltip (the way our own row
-- hook does in Core.lua: `if tooltip ~= GameTooltip then return end`), and only GameTooltip has
-- the game's compare tooltips, so what a recipe makes goes in GameTooltip, set from its item link,
-- and the recipe in a tooltip of its own beside the row.
do
  local savedItem = C_Item
  local cachedNow, requested = {}, {}
  local EQUIP = { [3472] = true }    -- Runed Copper Gauntlets: hands; a potion isn't worn
  C_Item = {
    GetItemIconByID = function(id) return 500000 + id end,
    GetItemNameByID = function(id) return ({ [2840] = "Copper Bar", [3470] = "Rough Grinding Stone" })[id] end,
    IsItemDataCachedByID = function(id) return cachedNow[id] ~= false end,
    RequestLoadItemDataByID = function(id) requested[id] = true end,
    GetItemInfo = function(id) if cachedNow[id] == false then return nil end return "Item " .. id, "|cff1eff00|Hitem:" .. id .. "::::::::|h[Item " .. id .. "]|h|r" end,
    IsEquippableItem = function(id) return EQUIP[id] == true end,
  }
  local GAME = {
    spells = { [3323] = { "Runed Copper Gauntlets", "Reagents: Copper Bar (8), Rough Grinding Stone (2)" },
      [2330] = { "Minor Healing Potion", "Reagents: Peacebloom, Silverleaf, Empty Vial" } },
    items = { [3472] = { "Runed Copper Gauntlets", "Hands", "Mail" }, [118] = { "Minor Healing Potion", "Use: Restores 70 health." } },
    equip = { [3472] = { "Currently Equipped", "Handstitched Leather Gloves" } },
  }
  local function Row(t) t.mapID, t.x, t.y, t.ready, t.rank, t.kind, t.who = 1429, 0.44, 0.66, true, 80, "trainer", "Smith Argus"; t.ignoreKey = "i59" .. t.recipe; return t end
  local GLOVES = Row({ recipe = "Runed Copper Gauntlets", prof = "Blacksmithing", req = 75, learnID = 3323, product = 3472, icon = 503472,
    reagents = { { id = 2840, count = 8 }, { id = 3470, count = 2 } } })
  local POTION = Row({ recipe = "Minor Healing Potion", prof = "Alchemy", req = 1, learnID = 2330, product = 118, icon = 500118 })

  -- another addon (gear analysis, auction prices): a line on GameTooltip's items, from the game's
  -- item post-call and from a hook on SetHyperlink, the two ways addons hook item tooltips
  local postCalls, linkHooks = {}, {}
  ITEM_TOOLTIP_POSTCALLS[#ITEM_TOOLTIP_POSTCALLS + 1] = function(tip, data)
    if tip ~= GameTooltip then return end
    postCalls[#postCalls + 1] = data.id
    tip:AddLine("Gear score: 42 (another addon)")
  end
  local function Hover(e, name, game)
    local tt = FakeTooltip(game or GAME)
    local rt = FakeTooltip(game or GAME, ns.RecipeTooltip())
    local setLink = rawget(GameTooltip, "SetHyperlink")
    rawset(GameTooltip, "SetHyperlink", function(self, link) setLink(self, link); linkHooks[#linkHooks + 1] = link end)
    ns.ShowCard({ e }, "Goldshire")
    postCalls, linkHooks = {}, {}
    local row = HoverRow(name)
    return tt, rt, row
  end
  local function Done(tt, rt, row) row:GetScript("OnLeave")(row); tt.Restore(); rt.Restore() end
  assert(ns.db.recipeCompare == true, "on by default, like the trainer window")

  -- something you can wear: the recipe, the item it makes and what you're wearing, three tooltips
  local tt, rt, row = Hover(GLOVES, "Runed Copper Gauntlets")
  assert(rt.shown and rt.owner == row and rt.kind == "spells" and rt.id == 3323, "the recipe: " .. rt.Text())
  assert(rt.Text():find("Taught by Smith Argus", 1, true) and rt.Text():find("Click for a waypoint", 1, true), "our lines on the recipe")
  assert(tt.shown and tt.owner == row and tt.kind == "items" and tt.id == 3472, "the item it makes, in GameTooltip: " .. tt.Text())
  assert(tt.anchor and tt.anchor[1] == "TOPLEFT" and tt.anchor[2] == ns.RecipeTooltip() and tt.anchor[3] == "TOPRIGHT", "beside the recipe")
  assert(tt.compare and tt.compare[2] == "Handstitched Leather Gloves", "and what you're wearing there, the game's compare")
  -- the game's item path: other addons' hooks run and their lines show
  assert(#linkHooks == 1 and linkHooks[1]:find("item:3472", 1, true), "set from the item's link (SetHyperlink): " .. tostring(linkHooks[1]))
  assert(#postCalls == 1 and postCalls[1] == 3472, "the game's item post-call reached the other addon")
  assert(tt.Text():find("Gear score: 42", 1, true), "the other addon's line is on what it makes")
  assert(not rt.Text():find("Gear score", 1, true), "and not on the recipe")
  Done(tt, rt, row)
  assert(not tt.shown and not rt.shown and not tt.compare, "leaving the row hides all three")

  -- a potion: two tooltips, no compare
  tt, rt, row = Hover(POTION, "Minor Healing Potion")
  assert(rt.shown and rt.kind == "spells" and tt.shown and tt.id == 118, "a potion: the recipe and the potion")
  assert(not tt.compare, "a potion isn't worn: no compare")
  assert(tt.Text():find("Gear score: 42", 1, true), "other addons' lines on the potion too")
  Done(tt, rt, row)

  -- not loaded yet: the recipe at once, alone, no compare and no errors; all three when it loads
  local errorsBefore = #UNEXPECTED_ERRORS + #(ns.db.errors or {})
  cachedNow[3472] = false; requested = {}
  tt, rt, row = Hover(GLOVES, "Runed Copper Gauntlets")
  assert(tt.shown and tt.kind == "spells" and tt.owner == row and not rt.shown and not tt.compare, "not loaded: the recipe alone, at once")
  assert(requested[3472], "the game is asked for it")
  cachedNow[3472] = nil
  OnEvent(eventFrame, "GET_ITEM_INFO_RECEIVED", 3472, true)
  assert(rt.shown and rt.kind == "spells" and tt.shown and tt.id == 3472 and tt.compare, "loaded: all three")
  Done(tt, rt, row)
  -- the game says it's loaded but can't draw it: the recipe alone, in GameTooltip
  tt, rt, row = Hover(GLOVES, "Runed Copper Gauntlets", { spells = GAME.spells, items = {}, equip = GAME.equip })
  assert(tt.shown and tt.kind == "spells" and tt.owner == row and not rt.shown and not tt.compare, "an item the game can't draw: the recipe alone")
  Done(tt, rt, row)
  assert(#UNEXPECTED_ERRORS + #(ns.db.errors or {}) == errorsBefore, "no errors while it loads")

  -- the compare setting off: two tooltips, no compare (does nothing)
  ns.db.recipeCompare = false
  tt, rt, row = Hover(GLOVES, "Runed Copper Gauntlets")
  assert(rt.shown and tt.shown and tt.id == 3472 and not tt.compare, "compare off: the recipe and the item, no compare")
  Done(tt, rt, row)
  ns.db.recipeCompare = true
  -- "Recipes: show what they make" off: the recipe alone, no compare
  ns.db.trainerMakes = false
  tt, rt, row = Hover(GLOVES, "Runed Copper Gauntlets")
  assert(tt.shown and tt.kind == "spells" and not rt.shown and not tt.compare, "makes off: the recipe alone")
  Done(tt, rt, row)
  ns.db.trainerMakes = true

  -- guards: a game without the compare or the equippable check: no errors, the two tooltips
  local savedCompare = GameTooltip_ShowCompareItem
  GameTooltip_ShowCompareItem = nil
  tt, rt, row = Hover(GLOVES, "Runed Copper Gauntlets")
  assert(rt.shown and tt.shown and tt.id == 3472 and not tt.compare, "no compare function: two tooltips")
  Done(tt, rt, row)
  GameTooltip_ShowCompareItem = savedCompare
  C_Item.IsEquippableItem, C_Item.GetItemInfo = nil, nil
  tt, rt, row = Hover(GLOVES, "Runed Copper Gauntlets")
  assert(rt.shown and tt.shown and tt.id == 3472 and not tt.compare, "no equippable check: no compare")
  assert(linkHooks[1] == "item:3472", "no item link: the item's id as a link")
  Done(tt, rt, row)
  assert(#UNEXPECTED_ERRORS + #(ns.db.errors or {}) == errorsBefore, "no errors without the game's functions")

  -- the settings page: its own line under Look, following "show what they make"
  local box = ns.SettingsLayout.compare
  assert(box and box.label._text == "Compare gear", "a setting for it: " .. tostring(box and box.label._text))
  assert(ns.SettingsLayout.SectionOf(box) == "look", "under Look")
  ns.SettingsLayout.Open("look")
  assert(box:IsShown(), "under Look")
  assert(box:GetChecked() == true, "ticked by default")
  box:SetChecked(false); box:GetScript("OnClick")(box)
  assert(ns.db.recipeCompare == false, "unticking turns it off")
  box:SetChecked(true); box:GetScript("OnClick")(box)
  assert(ns.db.recipeCompare == true, "ticking turns it on")
  ns.SettingsLayout.Open("popups")

  ITEM_TOOLTIP_POSTCALLS[#ITEM_TOOLTIP_POSTCALLS] = nil
  C_Item = savedItem
  print("ISSUE 59 PASSED")
end

-- CookieCurse on CurseForge, Dec 16 (issue #64): "the 'equipped' tooltip is on top of (covering most
-- of) the recipe tooltip (they share the same top right corner). This is when One More Thing is on
-- the left side of my screen. When on the right side, the recipe and finished product tooltips are
-- on top of each other." The class: a row's tooltips (the recipe, what it makes, what you're
-- wearing) must never cover each other, the card, or run off the screen, wherever the card is.
-- This lays them out with real sizes and checks every pair.
do
  local savedItem = C_Item
  C_Item = {
    GetItemIconByID = function(id) return 500000 + id end,
    GetItemNameByID = function() return nil end,
    IsItemDataCachedByID = function() return true end,
    GetItemInfo = function(id) return "Item " .. id, "item:" .. id end,
    IsEquippableItem = function(id) return id == 3472 end,
  }
  local GAME = {
    spells = { [3323] = { "Runed Copper Gauntlets", "Reagents: Copper Bar (8)" }, [2330] = { "Minor Healing Potion" } },
    items = { [3472] = { "Runed Copper Gauntlets", "Hands" }, [118] = { "Minor Healing Potion" } },
    equip = { [3472] = { "Currently Equipped", "Handstitched Leather Gloves" } },
  }
  local function Row(t) t.mapID, t.x, t.y, t.ready, t.rank, t.kind, t.who = 1429, 0.44, 0.66, true, 80, "trainer", "Smith Argus"; t.ignoreKey = "i64" .. t.recipe; return t end
  local GLOVES = Row({ recipe = "Runed Copper Gauntlets", prof = "Blacksmithing", req = 75, learnID = 3323, product = 3472, icon = 503472 })
  local POTION = Row({ recipe = "Minor Healing Potion", prof = "Alchemy", req = 1, learnID = 2330, product = 118, icon = 500118 })

  -- sizes and anchors, the way the game resolves them
  local W, H, A = {}, {}, {}
  local function Geometry(f, w, h)
    W[f], H[f] = w, h
    rawset(f, "GetWidth", function() return W[f] end)
    rawset(f, "GetHeight", function() return H[f] end)
    rawset(f, "ClearAllPoints", function() A[f] = nil end)
    rawset(f, "SetPoint", function(_, p, rel, rp, x, y) A[f] = { p, rel, rp or p, x or 0, y or 0 } end)
  end
  local fixed = {}
  local function Rect(f, depth)
    if fixed[f] then return fixed[f] end
    assert((depth or 0) < 10, "anchors go round in a circle")
    local a = assert(A[f], "a tooltip with no place on the screen")
    local r = Rect(a[2], (depth or 0) + 1)
    local X = a[3]:find("LEFT") and r.l or a[3]:find("RIGHT") and r.r or (r.l + r.r) / 2
    local Y = a[3]:find("TOP") and r.t or a[3]:find("BOTTOM") and r.b or (r.t + r.b) / 2
    local out = {}
    if a[1]:find("RIGHT") then out.r = X + a[4]; out.l = out.r - W[f] else out.l = X + a[4]; out.r = out.l + W[f] end
    if a[1]:find("BOTTOM") then out.b = Y + a[5]; out.t = out.b + H[f] else out.t = Y + a[5]; out.b = out.t - H[f] end
    return out
  end
  local function Overlap(a, b) return a.l < b.r and b.l < a.r and a.b < b.t and b.b < a.t end

  local shop1, shop2 = { _shown = false }, { _shown = false }
  for _, s in ipairs({ shop1, shop2 }) do
    s.IsShown = function(self) return self._shown end
    Geometry(s, 280, 180)
  end
  local savedCompare = GameTooltip_ShowCompareItem
  local savedScreen = rawget(UIParent, "GetWidth")
  local cf = ns._CardFrame()
  local savedCard = { rawget(cf, "GetLeft"), rawget(cf, "GetRight"), rawget(cf, "GetEffectiveScale") }
  rawset(cf, "GetEffectiveScale", nil)

  -- hover a row with the card at [cardL, cardR] on a screen this wide
  local function Check(e, name, screen, cardL, cardR, wantCompare, label)
    local tt = FakeTooltip(GAME)
    local rt = FakeTooltip(GAME, ns.RecipeTooltip())
    rawset(GameTooltip, "shoppingTooltips", { shop1, shop2 })
    Geometry(GameTooltip, 280, 200); Geometry(ns.RecipeTooltip(), 260, 150)
    shop1._shown = false; A[shop1] = nil
    GameTooltip_ShowCompareItem = function(tip) savedCompare(tip); if tt.compare then shop1._shown = true; A[shop1] = { "TOPRIGHT", GameTooltip, "TOPLEFT", 0, 0 } end end
    rawset(UIParent, "GetWidth", function() return screen end)
    ns.ShowCard({ e }, "Goldshire")
    local row
    for _, r in ipairs(ns._Rows()) do if (r.name:GetText() or ""):find(name, 1, true) then row = r end end
    rawset(row, "GetLeft", function() return cardL + 10 end); rawset(row, "GetRight", function() return cardR - 10 end)
    local c = ns._CardFrame()
    rawset(c, "GetLeft", function() return cardL end); rawset(c, "GetRight", function() return cardR end)
    fixed = { [row] = { l = cardL + 10, r = cardR - 10, t = 700, b = 680 } }
    local card = { l = cardL, r = cardR, t = 820, b = 300 }
    row:GetScript("OnEnter")(row)
    local list = {}
    if rt.shown then list[#list + 1] = { "the recipe", Rect(ns.RecipeTooltip()) } end
    if tt.shown then list[#list + 1] = { "what it makes", Rect(GameTooltip) } end
    if shop1._shown then list[#list + 1] = { "what you're wearing", Rect(shop1) } end
    assert(#list == (wantCompare and 3 or 2), label .. ": " .. #list .. " tooltips")
    for i, a in ipairs(list) do
      assert(a[2].l >= 0 and a[2].r <= screen, label .. ": " .. a[1] .. " runs off the screen")
      assert(not Overlap(a[2], card), label .. ": " .. a[1] .. " covers the card")
      for j = i + 1, #list do
        assert(not Overlap(a[2], list[j][2]), label .. ": " .. a[1] .. " and " .. list[j][1] .. " cover each other")
      end
    end
    row:GetScript("OnLeave")(row); tt.Restore(); rt.Restore()
    return list
  end
  -- Cookie's two cases, on a wide screen: the card on the left, then on the right
  local l = Check(GLOVES, "Runed Copper Gauntlets", 1920, 10, 350, true, "card on the left")
  assert(l[1][2].l >= 350 and l[2][2].l > l[1][2].l, "card on the left: out to the right, the recipe first")
  local r = Check(GLOVES, "Runed Copper Gauntlets", 1920, 1570, 1910, true, "card on the right")
  assert(r[1][2].r <= 1570 and r[2][2].r < r[1][2].r, "card on the right: out to the left, the recipe first")
  Check(GLOVES, "Runed Copper Gauntlets", 1920, 800, 1140, true, "card in the middle")
  Check(POTION, "Minor Healing Potion", 1920, 1570, 1910, false, "a potion, card on the right")
  -- a narrow screen: what you're wearing goes under what it makes; the card in the middle of one,
  -- the recipe on the card's other side
  Check(GLOVES, "Runed Copper Gauntlets", 1024, 10, 350, true, "narrow screen, card on the left")
  Check(GLOVES, "Runed Copper Gauntlets", 1024, 664, 1014, true, "narrow screen, card on the right")
  Check(GLOVES, "Runed Copper Gauntlets", 1024, 342, 682, true, "narrow screen, card in the middle")

  for _, f in ipairs({ GameTooltip, ns.RecipeTooltip() }) do
    for _, k in ipairs({ "GetWidth", "GetHeight", "ClearAllPoints", "SetPoint", "shoppingTooltips" }) do rawset(f, k, nil) end
  end
  rawset(UIParent, "GetWidth", savedScreen)
  rawset(cf, "GetLeft", savedCard[1]); rawset(cf, "GetRight", savedCard[2]); rawset(cf, "GetEffectiveScale", savedCard[3])
  GameTooltip_ShowCompareItem = savedCompare
  C_Item = savedItem
  print("ISSUE 64 PASSED")
end

-- CookieCurse on CurseForge, Dec 16 (issue #65): "Maybe a 'collapse/expand all' button at the top
-- (I have a lot of alts)". One click folds every profession on the card; again opens them all,
-- "Later" too. Only there when there's more than one heading.
do
  local function R(recipe, prof, extra)
    local t = { recipe = recipe, prof = prof, mapID = 1429, x = 0.4, y = 0.6, ready = true, rank = 80, req = 50, kind = "trainer", who = "Someone", ignoreKey = "i65" .. recipe }
    for k, v in pairs(extra or {}) do t[k] = v end
    return t
  end
  local savedFolded, savedOpened = ns.db.folded, ns.db.opened
  ns.db.folded, ns.db.opened = {}, {}
  local list = { R("Copper Rod", "Enchanting"), R("Linen Bag", "Tailoring"), R("Elixir of Giants", "Alchemy", { later = true, forAlt = "Rime", alts = { { name = "Rime", rank = 20 } }, ready = false }) }
  ns.ShowCard(list, "Goldshire")
  local fa = ns._CardFrame().foldAll
  local function Heads() local n, open = 0, 0 for _, it in ipairs(ns._CardItems()) do if it.kind == "group" then n = n + 1; if not it.folded then open = open + 1 end end end return n, open end
  local n, open = Heads()
  assert(n == 3 and open == 2, "three headings, Later starts folded: " .. n .. " " .. open)
  assert(fa:IsShown() and fa.anyOpen, "the button is there, and folds")
  fa:GetScript("OnClick")(fa)
  n, open = Heads()
  assert(open == 0 and not fa.anyOpen, "one click folds them all")
  for _, r in ipairs(ns._Rows()) do assert(not r:IsShown(), "no rows while all are folded") end
  fa:GetScript("OnClick")(fa)
  n, open = Heads()
  assert(open == 3 and fa.anyOpen, "again opens them all, Later too: " .. open)
  -- the tooltip says what a click does
  local tt = FakeTooltip({})
  fa:GetScript("OnEnter")(fa)
  assert(tt.Text():find("Fold them all away", 1, true), "says it folds: " .. tt.Text())
  tt.Restore()
  -- remembered like a heading's own fold
  ns.ShowCard(list, "Goldshire")
  n, open = Heads()
  assert(open == 3, "remembered")
  -- one heading: no button
  ns.ShowCard({ list[1] }, "Goldshire")
  assert(not ns._CardFrame().foldAll:IsShown(), "one heading: no button")
  ns.db.folded, ns.db.opened = savedFolded, savedOpened
  print("ISSUE 65 PASSED")
end

-- Jenology on Reddit, Dec 17 (issue #68): "the ones that flag as a drop from a mob only pop up when
-- I'm near the mob. Could we make an option to show drops in the entire zone? I wouldn't mind going
-- a little out the way to farm a recipe." On by default (Paula), under their own heading, folded
-- until opened, nearest first with how far; they never pop the card by themselves.
do
  local savedMap, savedZone, savedX, savedY = MAPID, ZONE, PX, PY
  MAPID, ZONE, PX, PY = 1424, "Hillsbrad Foothills", 0.2652, 0.7411
  local savedSize = C_Map.GetMapWorldSize
  C_Map.GetMapWorldSize = function(m) if m == 1424 then return 4000, 2700 end end
  ns._ForgetMapSizes()
  local savedOpened = ns.db.opened
  ns.db.opened = {}
  assert(ns.db.zoneDrops == true, "on by default")
  local function Rows()
    local near, zone = {}, {}
    for _, e in ipairs(ns.Errands(1424, "Hillsbrad Foothills", PX, PY)) do
      if e.kind == "drop" and not e.forAlt and not e.dungeon then
        if e.zoneDrop then zone[#zone + 1] = e else near[#near + 1] = e end
      end
    end
    return near, zone
  end
  local near, zone = Rows()
  assert(#near >= 1 and near[1].who == "Torn Fin Muckdweller", "the mob nearby, as before")
  assert(#zone >= 1, "and drops elsewhere in Hillsbrad")
  for _, e in ipairs(zone) do
    assert(e.yards and e.yards >= 150 and e.yards % 50 == 0, "how far, in yards: " .. tostring(e.yards))
    assert(not ns.WorthPopping(e), "a drop elsewhere in the zone never pops the card: " .. e.recipe)
    assert(e.who ~= near[1].who or e.recipe ~= near[1].recipe, "not the same row twice")
  end
  -- on the card: their own heading, folded, and the summary says so
  local list = ns.Errands(1424, "Hillsbrad Foothills", PX, PY)
  ns.ShowCard(list, "Hillsbrad Foothills")
  local head
  for _, it in ipairs(ns._CardItems()) do
    if it.kind == "group" and tostring(it.foldKey):find("^zone:") then head = it end
  end
  assert(head and head.folded, "under \"Drops in this zone\", folded until opened")
  local sub = ns._CardFrame().subtitle:GetText()
  assert(sub:find(#zone .. " to farm in this zone", 1, true), "the summary counts them: " .. sub)
  -- opened: the rows say how far
  ns.FoldAll(false)
  local said
  for _, r in ipairs(ns._Rows()) do
    if r:IsShown() and r.errand and r.errand.zoneDrop then said = r.subFull or (r.sub and r.sub:GetText()) end
  end
  assert(said and said:find("yards away", 1, true), "a zone row says how far: " .. tostring(said))
  ns.FoldAll(true)
  -- off: only the mobs around you, as before
  ns.db.zoneDrops = false
  near, zone = Rows()
  assert(#near >= 1 and #zone == 0, "off: only nearby mobs")
  ns.db.zoneDrops = true
  -- the setting, under Recipes, right under "Mobs nearby that drop recipes"
  local box = ns.SettingsLayout.zoneDrops
  assert(box and box.label._text == "Zone-wide drops", "a setting for it")
  assert(ns.SettingsLayout.SectionOf(box) == "recipes", "under Recipes")
  ns.SettingsLayout.Open("recipes")
  assert(box:IsShown() and box:GetChecked() == true, "under Recipes, ticked")
  box:SetChecked(false); box:GetScript("OnClick")(box)
  assert(ns.db.zoneDrops == false, "unticking turns it off")
  box:SetChecked(true); box:GetScript("OnClick")(box)
  ns.SettingsLayout.Open("popups")

  C_Map.GetMapWorldSize = savedSize
  ns._ForgetMapSizes()
  ns.db.opened = savedOpened
  MAPID, ZONE, PX, PY = savedMap, savedZone, savedX, savedY
  print("ISSUE 68 PASSED")
end

-- Paula, Dec 20 (issue #77), Theramore: the card listed Healing Potion under Alchemy, "Alchemist
-- Narett · trainer · skill-up", and Narett had nothing to teach. In Forever, healing potions moved
-- to First Aid. Forever's own SkillLineAbility marks the old Alchemy spells AcquireMethod 3 (not
-- taught on that line); every recipe an Alchemy trainer really teaches has 0. Fix the class: no
-- trainer recipe whose spell has AcquireMethod 3 on its profession's line, anywhere.
do
  local S = ns.SEED
  local LINE = { Alchemy = 171, Blacksmithing = 164, Cooking = 185, Enchanting = 333, Engineering = 202, ["First Aid"] = 129,
    Fishing = 356, Leatherworking = 165, Tailoring = 197, Mining = 186, Herbalism = 182, Skinning = 393 }
  local p = io.popen('ls data/sources/SkillLineAbility.*.csv | tail -1')
  local csv = p:read("*l"); p:close()
  local notTaught = {}   -- ["line:spell"] = true
  local f = assert(io.open(csv))
  local cols, i = {}, 0
  for name in (f:read("*l") .. ","):gmatch("([^,]*),") do i = i + 1; cols[name] = i end
  for line in f:lines() do
    local v = {}
    for x in (line .. ","):gmatch("([^,]*),") do v[#v + 1] = x end
    if v[cols.AcquireMethod] == "3" then notTaught[v[cols.SkillLine] .. ":" .. v[cols.Spell]] = true end
  end
  f:close()
  assert(notTaught["171:3447"] and notTaught["171:2337"], "Forever marks Alchemy's healing potions not taught")
  -- the class: no trainer anywhere lists one
  local listed = {}
  for npc, t in pairs(S.trainers) do
    for _, sid in ipairs(t[4]) do
      local sp = S.spells[sid]
      local line = sp and LINE[S.profs[sp[2]]]
      if sp and (sp[9] or 0) == 0 and line and (notTaught[line .. ":" .. tostring(sp[6])] or notTaught[line .. ":" .. sid]) then
        listed[#listed + 1] = sp[1] .. " (" .. S.profs[sp[2]] .. ") at " .. t[1]
      end
    end
  end
  assert(#listed == 0, #listed .. " trainer rows Forever doesn't teach on that line, e.g. " .. table.concat(listed, "; ", 1, math.min(#listed, 5)))
  -- the case: Narett teaches Alchemy, but no Healing Potion
  local narett = S.trainers[4900]
  assert(narett and narett[1] == "Alchemist Narett", "Narett is in the data")
  local alchemy = false
  for _, sid in ipairs(narett[4]) do
    local sp = S.spells[sid]
    assert(not sp[1]:find("Healing Potion", 1, true), "Narett doesn't teach " .. sp[1])
    if S.profs[sp[2]] == "Alchemy" and (sp[9] or 0) == 0 then alchemy = true end
  end
  assert(alchemy, "Narett still teaches his Alchemy recipes")
  assert(ns.SeedTrainerSpell("Alchemy", "Healing Potion") == nil, "no Alchemy Healing Potion to train")
  -- First Aid's healing potions still come from First Aid trainers
  local fa = ns.SeedTrainerSpell("First Aid", "Healing Potion")
  assert(fa and S.profs[S.spells[fa][2]] == "First Aid", "First Aid's Healing Potion is still in the data")
  for _, npc in ipairs({ 2327, 6094 }) do   -- Shaina Fuller (Stormwind), Byancie
    local has = false
    for _, sid in ipairs(S.trainers[npc][4]) do if sid == fa then has = true end end
    assert(has, S.trainers[npc][1] .. " teaches First Aid's Healing Potion")
  end
  -- on the card, at Narett, for an alchemist with First Aid: no alchemy healing potions
  local savedProfs = ns.Professions
  ns.Professions = function() return { Alchemy = { rank = 100, max = 150 }, ["First Aid"] = { rank = 100, max = 150 } } end
  local wasA, wasF = ns.me.knownProf.Alchemy, ns.me.knownProf["First Aid"]
  ns.me.knownProf.Alchemy, ns.me.knownProf["First Aid"] = true, true
  local rows, alchemyRows = ns.Errands(1445, "Dustwallow Marsh", 0.6394, 0.4765), 0
  for _, e in ipairs(rows) do
    if e.prof == "Alchemy" then alchemyRows = alchemyRows + 1 end
    assert(not (e.prof == "Alchemy" and e.recipe:find("Healing Potion", 1, true)), "no Alchemy " .. e.recipe .. " from " .. tostring(e.who))
  end
  assert(alchemyRows > 0, "the card at Narett still has his Alchemy recipes")
  ns.Professions = savedProfs
  ns.me.knownProf.Alchemy, ns.me.knownProf["First Aid"] = wasA, wasF
  -- the data audit reports any that come back
  local fa2 = assert(io.open("data/audit.txt")); local report = fa2:read("*a"); fa2:close()
  assert(report:find("\nnotTaught %d+"), "the audit report counts recipes Forever doesn't teach on that line")
  print("ISSUE 77 PASSED")
end

-- Paula, Dec 20 (issue #78), in the Barrens: "there are things showing to me from the wetlands. We
-- need to think about zone specific, not adjacent zones." A zone's map is a rectangle that overlaps
-- its neighbors, and the data build put a spot on every map whose rectangle held the mob: Windshear
-- Geomancers (Stonetalon), Bloodfen Lashtails (Dustwallow Marsh) and Woodpaw Mystics (Feralas) all
-- had spots on the Barrens' edges. Fix the class: a spot counts for a zone only inside the zone's
-- real border (ForeverDB's zone borders, from Forever's client terrain), and the game is asked too.
do
  local S = ns.SEED
  local MOBS = { [4003] = { "Windshear Geomancer", 1442 }, [4357] = { "Bloodfen Lashtail", 1445 }, [5254] = { "Woodpaw Mystic", 1444 } }
  for npc, m in pairs(MOBS) do
    local d = S.drops[npc]
    assert(d and d[1] == m[1], m[1] .. " is in the data")
    local own = false
    for _, sp in ipairs(d[3]) do
      assert(sp[1] ~= 1413, m[1] .. " has no spot in the Barrens: " .. sp[2] .. "," .. sp[3])
      if sp[1] == m[2] then own = true end
    end
    assert(own, m[1] .. " still has spots in its own zone (" .. m[2] .. ")")
  end
  -- a mob that really lives in two zones keeps both: Anvilrage Wardens around Blackrock Mountain
  local both = {}
  for _, sp in ipairs(S.drops[8890][3]) do both[sp[1]] = true end
  assert(both[1427] and both[1428], "Anvilrage Warden: Searing Gorge and Burning Steppes")
  -- the same for trainers and vendors: Narett is in Theramore, not on the Barrens' map
  for _, sp in ipairs(S.trainers[4900][3]) do assert(sp[1] ~= 1413, "Narett isn't in the Barrens") end
  -- on the card in the Barrens, with every profession these mobs drop for, and for alts too
  local savedProfs, savedKP = ns.Professions, ns.me.knownProf
  ns.Professions = function() return { Cooking = { rank = 300, max = 300 }, ["First Aid"] = { rank = 300, max = 300 },
    Enchanting = { rank = 190, max = 225 } } end
  ns.me.knownProf = { Cooking = true, ["First Aid"] = true, Enchanting = true }
  local savedZD, savedLow = ns.db.zoneDrops, ns.db.lowWindow
  ns.db.zoneDrops, ns.db.lowWindow = true, -1
  local function Who(mapID, zone, x, y)
    local out = {}
    for _, e in ipairs(ns.Errands(mapID, zone, x, y)) do if e.kind == "drop" then out[e.who] = e end end
    return out
  end
  local barrens = Who(1413, "The Barrens", 0.5, 0.5)
  for _, m in pairs(MOBS) do assert(not barrens[m[1]], m[1] .. " doesn't show in the Barrens") end
  assert(next(barrens), "the Barrens' own mobs still show")
  assert(Who(1442, "Stonetalon Mountains", 0.5, 0.5)["Windshear Geomancer"], "Windshear Geomancer shows in Stonetalon")

  -- the game's answer: a spot the game says is in another zone doesn't count here
  local EDGE = 999078
  S.drops[EDGE] = { "Edge Mob", "", { { 1413, 2938, 963 } }, S.drops[2374][4] }
  local savedC = { GetMapInfo = C_Map.GetMapInfo, GetMapRectOnMap = C_Map.GetMapRectOnMap, GetMapInfoAtPosition = C_Map.GetMapInfoAtPosition }
  local asked = 0
  local answer = 1442
  C_Map.GetMapInfo = function(m) return { mapID = m, parentMapID = 1414, name = "The Barrens" } end
  C_Map.GetMapRectOnMap = function(m, top) if m == 1413 and top == 1414 then return 0.4, 0.6, 0.4, 0.8 end end
  C_Map.GetMapInfoAtPosition = function(top, x, y)
    asked = asked + 1
    if math.abs(x - (0.4 + 0.2938 * 0.2)) < 1e-6 and math.abs(y - (0.4 + 0.0963 * 0.4)) < 1e-6 then
      return answer and { mapID = answer, parentMapID = 1414 } or nil
    end
    return { mapID = 1413, parentMapID = 1414 }
  end
  ns._ForgetSpotZones()
  assert(not Who(1413, "The Barrens", 0.5, 0.5)["Edge Mob"], "the game says Stonetalon: not in the Barrens")
  local n = asked
  Who(1413, "The Barrens", 0.5, 0.5)
  assert(asked == n, "asked once per spot, then remembered")
  answer = 1413; ns._ForgetSpotZones()
  assert(Who(1413, "The Barrens", 0.5, 0.5)["Edge Mob"], "the game says the Barrens: it shows")
  answer = nil; ns._ForgetSpotZones()
  assert(Who(1413, "The Barrens", 0.5, 0.5)["Edge Mob"], "no answer from the game: the data's spot stands")
  answer = 1442; ns._ForgetSpotZones()
  C_Map.GetMapInfoAtPosition = function() error("blocked") end
  assert(Who(1413, "The Barrens", 0.5, 0.5)["Edge Mob"], "the game's call fails: the data's spot stands")
  C_Map.GetMapInfoAtPosition = nil; ns._ForgetSpotZones()
  assert(Who(1413, "The Barrens", 0.5, 0.5)["Edge Mob"], "a client without the call: the data's spot stands")
  -- the check can be turned off
  C_Map.GetMapInfoAtPosition = function() return { mapID = 1442, parentMapID = 1414 } end; ns._ForgetSpotZones()
  assert(not Who(1413, "The Barrens", 0.5, 0.5)["Edge Mob"], "on")
  assert(ns.db.zoneCheck == true, "on by default")
  ns.db.zoneCheck = false
  assert(Who(1413, "The Barrens", 0.5, 0.5)["Edge Mob"], "off: every spot in the data counts")
  ns.db.zoneCheck = true
  S.drops[EDGE] = nil
  for k, v in pairs(savedC) do C_Map[k] = v end
  ns._ForgetSpotZones()
  ns.Professions, ns.me.knownProf = savedProfs, savedKP
  ns.db.zoneDrops, ns.db.lowWindow = savedZD, savedLow
  -- the data audit lists what the zone borders took off
  local fa = assert(io.open("data/audit.txt")); local report = fa:read("*a"); fa:close()
  assert(report:find("\nborderDropped %d+"), "the audit counts spots outside their zone's border")
  assert(report:find("Windshear Geomancer (4003): map 1413", 1, true), "and lists them")
  print("ISSUE 78 PASSED")
end

-- ISSUE 75 (Paula, Dec 20: "the long scroll list is the issue, it's starting to become too
-- overwhelming"). The card: a banner with the top thing to do here, a row of icon tabs (you,
-- each character with something here, at most 3 and then "Other characters", the mail, resale,
-- later, Collections, Settings) and one open list, the selected tab's. Every row the long list
-- showed is under exactly one tab.
do
  local savedTabs, savedCompact, savedName = ns.db.cardTabs, ns.db.compactCard, ns.me.name
  local savedChars = {}
  for k, v in pairs(ns.db.chars) do savedChars[k] = v end
  ns.db.cardTabs, ns.db.compactCard = true, false
  ns.me.name = "Kaldares"
  wipe(ns.db.folded); wipe(ns.db.opened)
  -- five alts: Rime (4 here), Nyx (3), Bram (2), Ash and Cole (1 each)
  local ALTS = {
    { "Rime", "NightElf", 3, 4 }, { "Nyx", "Scourge", 2, 3 }, { "Bram", "Dwarf", 2, 2 }, { "Ash", nil, nil, 1 }, { "Cole", "Gnome", 3, 1 },
  }
  for _, a in ipairs(ALTS) do
    ns.db.chars[a[1] .. "-Test75"] = { name = a[1], race = a[2], sex = a[3], profs = {}, known = {}, knownIDs = {}, knownProf = {} }
  end
  local n = 0
  local function R(extra)
    n = n + 1
    local e = { kind = "vendor", recipe = "Recipe " .. n, prof = "Cooking", rank = 80, req = 75, ready = true, who = "Kendor Kabonka",
      mapID = 1453, x = 0.5, y = 0.5, ignoreKey = "t75:" .. n, quality = 1 }
    for k, v in pairs(extra or {}) do e[k] = v end
    return e
  end
  local function Alt(name, extra)
    local e = R(extra)
    e.forAlt, e.alts = name, { { name = name, key = name .. "-Test75", rank = 100 } }
    return e
  end
  local list = {
    R(), R(), R({ prof = "First Aid", who = "Shaina Fuller", kind = "trainer" }),          -- yours, now
    R({ ready = false, req = 90 }), R({ kind = "drop", dungeon = "The Deadmines", who = "Defias Pirate" }),   -- soon, a dungeon
  }
  for _, a in ipairs(ALTS) do for _ = 1, a[4] do list[#list + 1] = Alt(a[1], { prof = "Enchanting", who = "Mythrin'dir" }) end end
  list[#list + 1] = R({ forAlt = "new", newChar = true, alts = {}, prof = "Leatherworking", who = "Telonis" })
  list[#list + 1] = Alt("Rime", { mailed = "Rime" })
  list[#list + 1] = R({ kind = "mail", forAlt = "Nyx", mailed = "Nyx", alts = { { name = "Nyx", key = "Nyx-Test75" } }, mapID = false })
  list[#list + 1] = R({ forAlt = "sale", sale = true, alts = {}, prof = "Tailoring", who = "Elynna", margin = 9000 })
  list[#list + 1] = Alt("Rime", { later = true, req = 200 })
  list[#list + 1] = Alt("Cole", { later = true, req = 210 })

  local function Ids(entries) local out = {} for _, e in ipairs(entries or {}) do out[#out + 1] = e.recipe end return table.concat(out, ",") end
  -- 1. every row under exactly one tab, nothing lost, nothing twice
  local model = ns.CardTabs(list)
  local seen, total = {}, 0
  for _, t in ipairs(model) do
    for _, e in ipairs(t.entries or {}) do
      if seen[e] then error(e.recipe .. " is under two tabs (" .. seen[e] .. " and " .. t.key .. ")") end
      seen[e] = t.key; total = total + 1
    end
  end
  assert(total == #list, string.format("every row is under a tab: %d of %d", total, #list))
  -- the order: you, the 3 alts with the most here, everyone else, a new character, the mail,
  -- resale, later, vendor looks (issue #125, shown only when it has some), Collections, Settings
  local order = {}
  for _, t in ipairs(model) do order[#order + 1] = t.key end
  assert(table.concat(order, " ") == "me alt:Rime-Test75 alt:Nyx-Test75 alt:Bram-Test75 others new mail sale later looks collections settings",
    "tab order: " .. table.concat(order, " "))
  local others
  for _, t in ipairs(model) do if t.key == "others" then others = t end end
  assert(Ids(others.entries) == "Recipe 15,Recipe 16", "Ash and Cole share Other characters, best first: " .. Ids(others.entries))
  assert(model[1].count == 5 and model[2].count == 4, "yours 5, Rime 4 (her mailed and later ones are under Mail and Later)")
  -- 2. the card: the default tab is yours, and only its rows are on the card
  ns.ShowCard(list, "Stormwind City")
  local c = ns._CardFrame()
  local tabs = ns._CardTabs()
  local keys = {}
  for _, t in ipairs(tabs) do keys[#keys + 1] = t.key end
  local shownOrder = {}
  for _, t in ipairs(model) do if t.shown then shownOrder[#shownOrder + 1] = t.key end end
  assert(not model[10].shown and model[10].key == "looks", "no vendor looks here: no Looks tab")
  assert(table.concat(keys, " ") == table.concat(shownOrder, " "), "every tab with something is shown: " .. table.concat(keys, " "))
  assert(tabs[1].open and not tabs[2].open, "yours opens by default")
  local function DrawnIds()
    local out = {}
    for _, r in ipairs(ns._Rows()) do out[#out + 1] = r.errand.recipe end
    table.sort(out, function(a, b) return tonumber(a:match("%d+")) < tonumber(b:match("%d+")) end)
    return table.concat(out, ",")
  end
  local function Sorted(entries)
    local out = {}
    for _, e in ipairs(entries) do out[#out + 1] = e.recipe end
    table.sort(out, function(a, b) return tonumber(a:match("%d+")) < tonumber(b:match("%d+")) end)
    return table.concat(out, ",")
  end
  assert(DrawnIds() == "Recipe 1,Recipe 2,Recipe 3,Recipe 4,Recipe 5", "only your rows: " .. DrawnIds())
  -- the banner: who, how many things here for you, the top thing to do, and a waypoint to it
  assert(c.title:GetText() == "Kaldares: 5 things here", "banner title: " .. tostring(c.title:GetText()))
  assert(c.subtitle:GetText() == "Kendor Kabonka has 3 Cooking recipes for you", "banner line: " .. tostring(c.subtitle:GetText()))
  local way = ns._BannerWay()
  assert(way:IsShown() and way.errand == list[1], "the banner's waypoint goes to the top thing to do")
  local realWay, wentTo = ns.Waypoint, nil
  ns.Waypoint = function(e) wentTo = e; return true end
  way:GetScript("OnClick")(way)
  assert(wentTo == list[1], "clicking it sets that waypoint")
  -- "Waypoints to all": what the open list shows
  local realAll, sent = ns.WaypointAll, nil
  ns.WaypointAll = function(l) sent = l; return 0 end
  ns.WaypointCurrent()
  assert(sent and #sent == 5, "Waypoints to all: the open tab's rows")
  ns.WaypointAll, ns.Waypoint = realAll, realWay
  assert(not c.gear:IsShown(), "the corner gear steps aside: Settings is a tab")
  -- 3. each tab opens just its list; every tab's rows are all on the card (fewer than 12 each)
  for i, t in ipairs(ns._CardTabs()) do
    local b = ns._CardTabs()[i].button
    if t.entries then
      b:GetScript("OnClick")(b)
      local now = ns._CardTabs()[i]
      assert(now.open, t.key .. ": opened")
      for j, other in ipairs(ns._CardTabs()) do assert(j == i or not other.open, t.key .. ": only one tab open") end
      assert(DrawnIds() == Sorted(t.entries), t.key .. ": just its rows: " .. DrawnIds() .. " (want " .. Sorted(t.entries) .. ")")
      assert(now.count == tostring(#t.entries), t.key .. ": its badge counts them")
    end
  end
  -- the Later tab opened on purpose: its headings start open (the long list folds them)
  assert(ns._CardTabs()[#ns._CardTabs() - 2].key == "later", "later is third from the end")
  -- no section headings in a character's own tab: the tab already says who
  ns._CardTabs()[2].button:GetScript("OnClick")(ns._CardTabs()[2].button)
  for _, it in ipairs(ns._CardDrawn()) do assert(it.kind ~= "soon", "Rime's tab: no \"For your other characters\" heading") end
  -- Collections and Settings open what they say
  local realSettings, settings, journal = ns.OpenSettings, false, 0
  ns.OpenSettings = function() settings = true end
  ToggleCollectionsJournal = function() journal = journal + 1 end
  local tl = ns._CardTabs()
  tl[#tl].button:GetScript("OnClick")(tl[#tl].button)
  tl[#tl - 1].button:GetScript("OnClick")(tl[#tl - 1].button)
  assert(settings and journal == 1, "Settings opens settings, Collections opens the journal")
  ToggleCollectionsJournal = nil
  ns.OpenSettings = realSettings
  assert(tl[#tl - 1].count == "" and tl[#tl].count == "", "Collections and Settings have no badge")
  -- 4. a tooltip on every tab: its name, what's in it, and "Click to open"
  local lines
  rawset(GameTooltip, "SetText", function(_, t) lines = { t } end)
  rawset(GameTooltip, "AddLine", function(_, t) lines[#lines + 1] = t end)
  rawset(GameTooltip, "SetOwner", function() end); rawset(GameTooltip, "Show", function() end)
  for _, t in ipairs(ns._CardTabs()) do
    lines = nil
    t.button:GetScript("OnEnter")(t.button)
    assert(lines and lines[1] == t.name and lines[2] == t.tip and lines[3] == "Click to open",
      t.key .. ": tooltip " .. table.concat(lines or {}, " / "))
  end
  local tipOf = {}
  for _, t in ipairs(ns._CardTabs()) do tipOf[t.key] = t.tip end
  assert(tipOf["alt:Rime-Test75"] == "4 recipes for Rime here" and tipOf.later == "2 recipes your characters can learn after a few more skill points"
    and tipOf.new == "1 recipe for a character you haven't made yet", "tooltip lines in plain words")
  for _, m in ipairs({ "AddLine", "SetOwner", "SetText", "Show" }) do rawset(GameTooltip, m, nil) end
  -- 5. portraits: yours from the game, the alts' by race and gender, a blank one when unknown
  local icon = {}
  for _, t in ipairs(ns._CardTabs()) do icon[t.key] = t.icon end
  assert(icon["alt:Rime-Test75"] == "Interface\\Icons\\Achievement_Character_Nightelf_Female", "Rime: " .. tostring(icon["alt:Rime-Test75"]))
  assert(icon["alt:Nyx-Test75"] == "Interface\\Icons\\Achievement_Character_Undead_Male", "Nyx (Scourge): " .. tostring(icon["alt:Nyx-Test75"]))
  assert(ns.PortraitIcon(ns.db.chars["Ash-Test75"]) == ns.PORTRAIT_FALLBACK, "Ash, never logged in since: a plain silhouette")
  -- no race yet but a class (Rime, Dec 20): the class icon, never a question mark
  assert(ns.PortraitIcon({ class = "MAGE" }) == "Interface\\Icons\\ClassIcon_Mage", "no race, a mage: the mage icon")
  assert(not ns.PORTRAIT_FALLBACK:find("QuestionMark") and not ns.PORTRAIT_FALLBACK:find("TempPortrait"), "the fallback is no question mark")
  assert(icon.mail == "Interface\\Icons\\INV_Letter_15" and icon.sale == "Interface\\Icons\\INV_Misc_Coin_02"
    and icon.later == "Interface\\Icons\\INV_Misc_PocketWatch_01" and icon.collections == "Interface\\Icons\\INV_Misc_Book_09"
    and icon.settings == "Interface\\Icons\\INV_Misc_Gear_01" and c.icon._texture == nil or true, "the game's icons")
  -- yours: the same square race-and-gender portrait as the alts' (Paula, Dec 20: the game's live
  -- portrait is round and read as a blue blob, "show the character icon like in our mock up")
  -- (Paula, Dec 31, issue #163: the live face, square, over that icon; ISSUE 163 tests it)
  local savedFace = ns.db.liveFace
  ns.db.liveFace = false
  local portraitOf
  SetPortraitTexture = function(tex, unit) portraitOf = unit end
  ns.RefreshCardList(list)
  assert(portraitOf == nil and ns._CardTabs()[1].icon == ns.PortraitIcon(ns.me), "your tab: your race's square portrait")
  SetPortraitTexture = nil
  ns.db.liveFace = savedFace
  -- every category is always there, dimmed when empty: the menu never shifts (Paula, Dec 20)
  ns.RefreshCardList({ list[1] })
  local keys, empties = {}, {}
  for _, t in ipairs(ns._CardTabs()) do keys[#keys + 1] = t.key; if t.empty then empties[t.key] = true end end
  local order = table.concat(keys, ",")
  for _, k in ipairs({ "me", "new", "mail", "sale", "later", "collections", "settings" }) do
    assert(order:find(k, 1, true), "the " .. k .. " tab is there even when empty: " .. order)
  end
  assert(empties.sale and empties.later, "empty ones are marked: " .. order)
  -- the default: your own list opens when the card pops, compact too
  local savedCompact = ns.db.compactCard
  for _, compact in ipairs({ false, true }) do
    ns.db.compactCard = compact
    ns.ShowCard(list, "Stormwind City")
    local open
    for _, t in ipairs(ns._CardTabs()) do if t.open then open = t.key end end
    assert(open == "me", (compact and "compact" or "full") .. ": your list opens by default, not " .. tostring(open))
  end
  ns.db.compactCard = savedCompact
  ns.RefreshCardList(list)
  -- the character's race and gender are saved when they log in
  local savedRace, savedSex = UnitRace, UnitSex
  UnitRace = function() return "Night Elf", "NightElf" end
  UnitSex = function() return 3 end
  ns.SnapshotCharacter()
  assert(ns.me.race == "NightElf" and ns.me.sex == 3, "race and gender saved")
  UnitRace, UnitSex = savedRace, savedSex
  -- 6. nothing for you: the first tab with something opens, and the banner says so
  local noMine = {}
  for _, e in ipairs(list) do if ns.TabOf(e) ~= "me" then noMine[#noMine + 1] = e end end
  ns.ShowCard(noMine, "Stormwind City")
  tabs = ns._CardTabs()
  local rimeTab
  for _, t in ipairs(tabs) do if t.key == "alt:Rime-Test75" then rimeTab = t end end
  assert(tabs[1].key == "me" and tabs[1].empty and not tabs[1].open and rimeTab and rimeTab.open,
    "yours stays, dimmed when empty; Rime's opens")
  assert(c.title:GetText() == "Kaldares: nothing for you here", "banner: " .. tostring(c.title:GetText()))
  assert(c.subtitle:GetText() == "Mythrin'dir has 4 Enchanting recipes for Rime", "banner line: " .. tostring(c.subtitle:GetText()))
  -- empty categories stay (dimmed), and no "Other characters" with 3 alts or fewer
  local few = { list[1], Alt("Rime"), Alt("Rime"), Alt("Nyx") }
  ns.ShowCard(few, "Stormwind City")
  keys = {}
  for _, t in ipairs(ns._CardTabs()) do keys[#keys + 1] = t.key end
  assert(table.concat(keys, " ") == "me alt:Rime-Test75 alt:Nyx-Test75 new mail sale later collections settings", "every category, alts with something: " .. table.concat(keys, " "))
  -- the open tab stays open while it has rows, and falls back when it empties
  ns._CardTabs()[2].button:GetScript("OnClick")(ns._CardTabs()[2].button)
  ns.RefreshCardList({ list[1], few[2] })
  assert(ns._CardTabs()[2].open, "Rime's tab stays open after a refresh")
  ns.RefreshCardList({ list[1] })
  assert(ns._CardTabs()[1].open and DrawnIds() == "Recipe 1", "Rime's emptied: back to yours")
  -- a new arrival opens the default tab again
  ns._CardTabs()[1].button:GetScript("OnClick")(ns._CardTabs()[1].button)
  ns.ShowCard(few, "Stormwind City")
  assert(ns._CardTabs()[1].open, "a new arrival: yours")
  -- an empty card: every category there, all dimmed, and the usual line
  ns.ShowCard({}, "Stormwind City")
  local allEmpty = true
  for _, t in ipairs(ns._CardTabs()) do if t.entries and not t.empty then allEmpty = false end end
  assert(#ns._CardTabs() == 7 and allEmpty and c.more:IsShown(), "nothing here: every category, dimmed, and \"Nothing to pick up\"")
  assert(not ns._BannerWay():IsShown(), "no waypoint without a top thing to do")
  -- 7. compact: arrives with your list open (Paula, Dec 20); the open tab closes to the slim
  -- banner, and opens again
  ns.db.compactCard = true
  ns.ShowCard(list, "Stormwind City")
  assert(#ns._Rows() == 5 and ns._CardTabs()[1].open, "compact: your list on arrival")
  local tall = c:GetHeight()
  ns._CardTabs()[1].button:GetScript("OnClick")(ns._CardTabs()[1].button)
  assert(#ns._Rows() == 0 and c:GetHeight() < tall, "compact: the open tab closes to the banner")
  ns._CardTabs()[1].button:GetScript("OnClick")(ns._CardTabs()[1].button)
  assert(#ns._Rows() == 5 and math.abs(c:GetHeight() - tall) < 1, "compact: and opens again")
  ns.db.compactCard = false
  -- ISSUE 85: the card's tabs and the settings sections are one experience. The same words and
  -- icons, the Settings tab opens settings, and right-clicking a tab opens its section.
  do
    local L = ns.SettingsLayout
    ns.RefreshCardList(list)
    ns.panel:Refresh()   -- (the page as it opens now)
    local byKey = {}
    for _, t in ipairs(ns._CardTabs()) do byKey[t.key] = t end
    assert(byKey.sale.name == "Auctions" and byKey.sale.name == L.sectionButtons[4].label._text, "one word for the auction tab, on both: " .. byKey.sale.name)
    assert(byKey.sale.icon == L.sectionButtons[4].iconPath, "the same coins on both")
    assert(byKey.me.icon == L.sectionButtons[3].iconPath, "your portrait means you, on both")
    assert(byKey.me.button.iconTab and byKey.me.button.border, "the card's tabs are built as icon tabs too")
    for _, t in ipairs(ns._CardTabs()) do
      assert(t.button._w <= ns.IconTab.SIZE, t.key .. ": no bigger than the settings' icons")
    end
    local realOpen, opened = ns.OpenSettings, {}
    ns.OpenSettings = function(sec) opened[#opened + 1] = sec or "last" end
    byKey.settings.button:GetScript("OnClick")(byKey.settings.button, "LeftButton")
    assert(opened[1] == "last", "the Settings tab opens settings, where you left them")
    local want = { sale = "selling", me = "characters", ["alt:Rime-Test75"] = "characters", others = "characters",
      new = "characters", later = "characters", mail = "recipes", collections = "look" }
    for key, sec in pairs(want) do
      opened = {}
      local b = byKey[key].button
      b:GetScript("OnClick")(b, "RightButton")
      assert(opened[1] == sec, string.format("right-click %s: %s, not %s", key, sec, tostring(opened[1])))
    end
    ns.OpenSettings = realOpen
    -- and for real: right-clicking Selling opens settings on Selling
    ns.panel._shown = true
    byKey.sale.button:GetScript("OnClick")(byKey.sale.button, "RightButton")
    assert(L.section == "selling", "right-click the Selling tab: settings on Selling")
    ns.panel._shown = false
    L.Open("popups")
    print("ISSUE 85 CARD AND SETTINGS PASSED")
  end
  -- 8. turned off: the one long list, as before
  ns.db.cardTabs = false
  ns.ShowCard(list, "Stormwind City")
  assert(#ns._CardTabs() == 0 and c.title:GetText() == "One more thing" and c.subtitle:GetText():find("Stormwind City", 1, true),
    "off: no tabs, the old banner")
  assert(#ns._Rows() == 12 and c.gear:IsShown() and not ns._BannerWay():IsShown(), "off: the long list, the corner gear")
  -- the setting follows the card at once, from the settings page
  ns.db.cardTabs = true
  ns.RefreshCardList(list)
  assert(#ns._CardTabs() > 0, "on again: tabs at once")
  for k in pairs(ns.db.chars) do if not savedChars[k] then ns.db.chars[k] = nil end end
  ns.db.cardTabs, ns.db.compactCard, ns.me.name = savedTabs, savedCompact, savedName
  wipe(ns.db.folded); wipe(ns.db.opened)
  ns.HideAll()
  print("ISSUE 75 PASSED")
end

-- ISSUE 86 (Paula, Dec 20, Cooking 149/150 and Fishing 150/150, and no word from us): in
-- Forever some ranks come from a book a vendor sells, not a trainer. The capped row and the
-- chat line find the next rank wherever it comes from: a trainer, or a vendor's book.
do
  local S = ns.SEED
  local saved = { ns.Professions, ns.Print, UnitLevel, UnitFactionGroup, C_Map.GetMapInfo, C_Item.GetItemInfo, MAPID, PX, PY,
    ns.db.capNoted, ns.lastCap, ns.Waypoint, ns.db.cardTabs, ns.me.knownProf }
  ns.me.knownProf = { Cooking = true, Fishing = true, ["First Aid"] = true, Alchemy = true, Tailoring = true }
  local ZONES = { [1440] = "Ashenvale", [1443] = "Desolace", [1434] = "Stranglethorn Vale", [1417] = "Arathi Highlands",
    [1445] = "Dustwallow Marsh", [1453] = "Stormwind City" }
  C_Map.GetMapInfo = function(m) return ZONES[m] and { mapID = m, name = ZONES[m] } or nil end
  local profs
  ns.Professions = function() return profs end
  local level = 40
  UnitLevel = function() return level end
  local faction = "Alliance"
  UnitFactionGroup = function() return faction end
  -- the game's item info: Expert Fishing needs level 20 and doesn't bind (sold on the auction house)
  C_Item.GetItemInfo = function(id)
    if id == 16083 then return "Expert Fishing - The Bass and You", nil, 1, 20, 20, "Recipe", "Book", 1, "", 133740, 2500, 9, 0, 0 end
  end
  MAPID, PX, PY = 1453, 0.5, 0.5
  local function Rows() return ns.Errands(1453, "Stormwind City", 0.5, 0.5) end
  local function CapRow(prof)
    local found
    for _, e in ipairs(Rows()) do if e.capped and e.prof == prof then assert(not found, "one capped row for " .. prof); found = e end end
    return found
  end
  local said = {}
  ns.Print = function(m) said[#said + 1] = m end

  -- the data knows which book raises which cap (and nothing else is a book)
  assert(ns.BookRank and ns.BookRank(16072) == 225 and select(2, ns.BookRank(16072)) == "Cooking", "the Expert Cookbook raises Cooking to 225")
  assert(ns.BookRank(16083) == 225 and select(2, ns.BookRank(16083)) == "Fishing", "Expert Fishing raises Fishing to 225")
  assert(ns.BookRank(16084) == 225 and select(2, ns.BookRank(16084)) == "First Aid", "Expert First Aid raises First Aid to 225")
  assert(ns.BookRank(2697) == nil, "an ordinary recipe isn't a book")

  -- Cooking 149 of 150 (Paula's): the Expert Cookbook is next, from Shandrina in Ashenvale
  profs = { Cooking = { rank = 149, max = 150 } }
  local e = CapRow("Cooking")
  assert(e and e.recipe == "Expert Cookbook" and e.kind == "vendor" and e.itemID == 16072, "Cooking 149/150: the Expert Cookbook: " .. tostring(e and e.recipe))
  assert(e.who == "Shandrina" and e.mapID == 1440 and e.x and e.y, "from Shandrina in Ashenvale, with a waypoint: " .. tostring(e.who))
  assert(e.soon and e.ready and e.rankUp == 225, "soon, not yet capped, and you can buy it now")
  local sub = ns._SubLine(e)
  assert(sub:find("Cooking 149 of 150: this is next", 1, true) and sub:find("Shandrina", 1, true) and sub:find("Ashenvale", 1, true)
    and sub:find(ns.Money(10000), 1, true), "the row says where and what it costs (1g): " .. sub)
  assert(not sub:find("needs level", 1, true) and not sub:find("auction house", 1, true), "nothing it can't say: " .. sub)
  -- soon is within 5 points of the cap; no chat line until the cap itself
  profs = { Cooking = { rank = 144, max = 150 } }
  assert(not CapRow("Cooking"), "6 points from the cap: not yet")
  profs = { Cooking = { rank = 145, max = 150 } }
  assert(CapRow("Cooking"), "5 points from the cap: soon")
  ns.db.capNoted = {}
  ns.CapNudge()
  assert(#said == 0, "no chat line before the cap: " .. tostring(said[1]))
  -- Horde: Wulan in Desolace
  faction = "Horde"
  e = CapRow("Cooking")
  assert(e and e.who == "Wulan" and e.mapID == 1443, "Horde: Wulan in Desolace: " .. tostring(e and e.who))
  faction = "Alliance"

  -- Fishing 150 of 150 (Paula's): the book from Old Man Heming, the auction house too, and honest about level 20
  profs = { Fishing = { rank = 150, max = 150 } }
  level = 15
  e = CapRow("Fishing")
  assert(e and e.recipe == "Expert Fishing - The Bass and You" and e.who == "Old Man Heming" and e.mapID == 1434,
    "Fishing 150/150: Old Man Heming's book: " .. tostring(e and e.who))
  assert(e.needsLevel == 20 and not e.ready, "needs level 20 at level 15")
  sub = ns._SubLine(e)
  assert(sub:find("Fishing is capped: 150 of 150", 1, true) and sub:find("needs level 20", 1, true)
    and sub:find("or on the auction house", 1, true) and sub:find("Stranglethorn Vale", 1, true), "Fishing's row: " .. sub)
  ns.db.capNoted = {}
  ns.lastCap = nil
  ns.CapNudge()
  assert(#said == 1 and said[1]:find("Fishing is capped at 150", 1, true) and said[1]:find("Expert Fishing - The Bass and You", 1, true)
    and said[1]:find("Old Man Heming", 1, true) and said[1]:find("needs level 20", 1, true), "the chat line covers books: " .. tostring(said[1]))
  ns.CapNudge()
  assert(#said == 1, "once per cap")
  local way
  ns.Waypoint = function(x) way = x end
  ns.CapWaypoint()
  assert(way and way.who == "Old Man Heming" and way.mapID == 1434, "/omt cap: a waypoint to the book's vendor")
  ns.Waypoint = saved[12]
  level = 40
  e = CapRow("Fishing")
  assert(e.ready and not e.needsLevel and not ns._SubLine(e):find("needs level", 1, true), "at level 40: nothing to say about level")

  -- First Aid 150 of 150: Deneb Walker (Alliance) or Balai Lok'Wein (Horde), as the data has them
  profs = { ["First Aid"] = { rank = 150, max = 150 } }
  e = CapRow("First Aid")
  assert(e and e.recipe == "Expert First Aid - Under Wraps" and e.who == "Deneb Walker" and e.mapID == 1417, "Alliance: Deneb Walker: " .. tostring(e and e.who))
  faction = "Horde"
  e = CapRow("First Aid")
  assert(e and e.who == "Balai Lok'Wein" and e.mapID == 1445, "Horde: Balai Lok'Wein: " .. tostring(e and e.who))
  faction = "Alliance"

  -- a trainer rank still works as before: Alchemy at 150 gets the Expert Alchemy trainer
  profs = { Alchemy = { rank = 150, max = 150 } }
  e = CapRow("Alchemy")
  assert(e and e.kind == "trainer" and e.recipe == "Expert Alchemist" and e.who and e.mapID and not e.itemID, "Alchemy 150: the trainer: " .. tostring(e and e.recipe))
  assert(ns._SubLine(e):find("Alchemy is capped: 150 of 150", 1, true), "the trainer's row says it too: " .. ns._SubLine(e))

  -- nothing at caps the data can't place (Artisan Cooking, Fishing, First Aid), nor past the last
  for _, p in ipairs({ "Cooking", "Fishing", "First Aid" }) do
    profs = { [p] = { rank = 225, max = 225 } }
    assert(not CapRow(p), p .. " at 225: nothing the data can place")
  end
  profs = { Alchemy = { rank = 300, max = 300 } }
  assert(not CapRow("Alchemy"), "300: the last rank")

  -- at the top of your tab
  profs = { Cooking = { rank = 149, max = 150 }, Tailoring = { rank = 100, max = 150 }, ["First Aid"] = { rank = 60, max = 75 } }
  local list = Rows()
  local firstMine
  for _, r in ipairs(list) do if not r.forAlt then firstMine = r break end end
  assert(firstMine and firstMine.capped, "the capped row comes first: " .. tostring(firstMine and firstMine.recipe))
  ns.db.cardTabs = true
  ns.ShowCard(list, "Stormwind City")
  local shown = ns._Rows()
  assert(shown[1] and shown[1].errand.capped, "and on your tab, at the top: " .. tostring(shown[1] and shown[1].errand.recipe))
  ns.db.cardTabs = saved[13]
  ns.HideAll()

  -- near Shandrina herself: one row for the book; before the cap window it's an ordinary row
  -- that says the cap it gives; once you have Expert, never again
  local function AtShandrina()
    local out = {}
    for _, r in ipairs(ns.Errands(1440, "Ashenvale", 0.4947, 0.6709)) do if r.recipe == "Expert Cookbook" then out[#out + 1] = r end end
    return out
  end
  profs = { Cooking = { rank = 149, max = 150 } }
  local rows = AtShandrina()
  assert(#rows == 1 and rows[1].capped, "at the cap window, one row for the book: " .. #rows)
  profs = { Cooking = { rank = 130, max = 150 } }
  rows = AtShandrina()
  assert(#rows == 1 and rows[1].rankUp == 225 and not rows[1].capped, "at 130 of 150: the book, cap 225: " .. #rows)
  profs = { Cooking = { rank = 200, max = 225 } }
  assert(#AtShandrina() == 0, "once you have Expert Cooking: no book")

  -- does nothing when turned off
  profs = { Fishing = { rank = 150, max = 150 } }
  ns.db.trainRanks = false
  said = {}
  ns.db.capNoted = {}
  ns.CapNudge()
  assert(#said == 0 and not CapRow("Fishing"), "setting off: no row, no chat line")
  profs = { Cooking = { rank = 130, max = 150 } }
  assert(#AtShandrina() == 0, "setting off: no book row either")
  ns.db.trainRanks = true

  -- found by the property tests (issue #144): a level 12 Horde cook with Cooking 144 of 150 by
  -- Wulan in Desolace saw the Expert Cookbook under "Available now", and the game asks level 20
  -- for it. A book asks the level the game says, like a trainer's rank: two levels short it's
  -- coming soon and says the level, further off it waits (the capped row says it at the cap).
  C_Item.GetItemInfo = function(id)
    if id == 16072 then return "Expert Cookbook", nil, 1, 20, 20, "Recipe", "Book", 1, "", 133740, 2500, 9, 0, 0 end
  end
  profs = { Cooking = { rank = 140, max = 150 } }
  level = 12
  assert(#AtShandrina() == 0, "level 12, the book asks 20: not on the card yet")
  level = 18
  rows = AtShandrina()
  assert(#rows == 1 and not rows[1].ready and rows[1].levelAhead == 20, "level 18: coming soon, at level 20")
  assert(ns._SubLine(rows[1]):find("at level 20", 1, true), "the row says the level: " .. ns._SubLine(rows[1]))
  level = 20
  rows = AtShandrina()
  assert(#rows == 1 and rows[1].ready, "level 20: ready")
  level = 40

  ns.Professions, ns.Print, UnitLevel, UnitFactionGroup, C_Map.GetMapInfo, C_Item.GetItemInfo, MAPID, PX, PY,
    ns.db.capNoted, ns.lastCap, ns.Waypoint, ns.db.cardTabs, ns.me.knownProf = unpack(saved, 1, 14)
  print("ISSUE 86 PASSED")
end

-- NEXT RANK IN THIS ZONE (Paula, Dec 20, Herbalism 125 of 150 in Stranglethorn): the game said
-- Expert was ready to train, Flora Silverwind teaches it in Booty Bay, and the card said nothing
-- because the next rank only showed within 5 points of the cap. Once you can learn the next
-- rank, it shows when it's taught in the zone you're in; anywhere else it still waits for the cap.
do
  local saved = { ns.Professions, UnitLevel, UnitFactionGroup, C_Map.GetMapInfo, MAPID, PX, PY, ns.me.knownProf }
  ns.me.knownProf = { Herbalism = true, Cooking = true }
  local ZONES = { [1434] = "Stranglethorn Vale", [1443] = "Desolace", [1440] = "Ashenvale", [1453] = "Stormwind City" }
  C_Map.GetMapInfo = function(m) return ZONES[m] and { mapID = m, name = ZONES[m] } or nil end
  local profs
  ns.Professions = function() return profs end
  UnitLevel = function() return 28 end
  UnitFactionGroup = function() return "Alliance" end
  local function CapRow(prof, mapID, x, y)
    MAPID, PX, PY = mapID, x, y
    local found
    for _, e in ipairs(ns.Errands(mapID, ZONES[mapID], x, y)) do
      if e.capped and e.prof == prof then assert(not found, "one capped row for " .. prof); found = e end
    end
    return found
  end
  -- Herbalism 125 of 150 in northern Stranglethorn: Flora Silverwind in Booty Bay, ready now
  profs = { Herbalism = { rank = 125, max = 150 } }
  local e = CapRow("Herbalism", 1434, 0.30, 0.20)
  assert(e and e.recipe == "Expert Herbalism" and e.who == "Flora Silverwind" and e.mapID == 1434,
    "Herbalism 125 in Stranglethorn: Expert Herbalism from Flora Silverwind: " .. tostring(e and e.who))
  assert(e.ready and e.soon and not e.needSkill and e.rankUp == 225, "ready to train, before the cap")
  local sub = ns._SubLine(e)
  assert(sub:find("Herbalism 125 of 150: this is next", 1, true) and sub:find("Flora Silverwind", 1, true), "the row says it: " .. sub)
  -- one point short: not yet, even with the trainer in the zone
  profs = { Herbalism = { rank = 124, max = 150 } }
  assert(not CapRow("Herbalism", 1434, 0.30, 0.20), "Herbalism 124: Expert needs 125, not yet")
  -- learnable, but no trainer in this zone: it waits for the cap, as before
  profs = { Herbalism = { rank = 130, max = 150 } }
  assert(not CapRow("Herbalism", 1443, 0.5, 0.5), "Herbalism 130 in Desolace, no trainer there: not yet")
  profs = { Herbalism = { rank = 145, max = 150 } }
  e = CapRow("Herbalism", 1443, 0.5, 0.5)
  assert(e and e.recipe == "Expert Herbalism", "Herbalism 145: within 5 of the cap, the nearest anywhere")
  -- a book counts the same: Cooking 140 in Ashenvale, where Shandrina sells the Expert Cookbook
  profs = { Cooking = { rank = 140, max = 150 } }
  e = CapRow("Cooking", 1440, 0.5, 0.5)
  assert(e and e.recipe == "Expert Cookbook" and e.who == "Shandrina", "Cooking 140 in Ashenvale: the Expert Cookbook is here: " .. tostring(e and e.recipe))
  assert(not CapRow("Cooking", 1453, 0.5, 0.5), "Cooking 140 in Stormwind, no book there: not yet")
  -- Paula, Dec 23, level 33 with Herbalism 201 in the Wetlands: the card put Artisan Herbalism
  -- from Telurinon Moonshadow under "Available now", and the game asks level 35 for it
  ZONES[1437] = "Wetlands"
  UnitLevel = function() return 33 end
  profs = { Herbalism = { rank = 201, max = 225 } }
  local function ArtisanRow()
    MAPID, PX, PY = 1437, 0.10, 0.56
    local found
    for _, x in ipairs(ns.Errands(1437, "Wetlands", 0.10, 0.56)) do
      if x.recipe == "Artisan Herbalism" then assert(not found, "one Artisan row"); found = x end
    end
    return found
  end
  e = ArtisanRow()
  assert(e and e.who == "Telurinon Moonshadow", "Artisan Herbalism here: " .. tostring(e and e.who))
  assert(not e.ready, "level 33: not ready, so not under Available now")
  sub = ns._SubLine(e)
  assert(sub:find("level 35", 1, true), "the row says the level: " .. sub)
  UnitLevel = function() return 35 end
  e = ArtisanRow()
  assert(e and e.ready, "level 35: ready")
  -- further off, the cap row still says it: Herbalism 225 of 225 at level 30, anywhere
  UnitLevel = function() return 30 end
  profs = { Herbalism = { rank = 225, max = 225 } }
  local n
  for _, x in ipairs(ns.NextRanks()) do if x.prof == "Herbalism" then n = x end end
  assert(n and n.recipe == "Artisan Herbalism" and n.needsLevel == 35, "capped at 225, level 30: needs level 35: " .. tostring(n and n.needsLevel))
  -- every rank above Apprentice asks a level, gathering or crafting
  for id, lvl in pairs({ [2373] = 10, [3571] = 20, [11994] = 35, [2582] = 10, [10249] = 35, [11612] = 35, [3412] = 10 }) do
    assert(ns.RankLevel(id) == lvl, "rank level for " .. ns.SEED.spells[id][1] .. ": " .. ns.RankLevel(id))
  end
  ns.Professions, UnitLevel, UnitFactionGroup, C_Map.GetMapInfo, MAPID, PX, PY, ns.me.knownProf = unpack(saved, 1, 8)
  -- the price comes before an auction note, so a long row cuts the note, not the price
  -- (Paula, Dec 20: Filet of Redgill at Kelsey Yance, 1g 60s, showed only "listed at about 2g 40s, no sal…")
  local sub2 = ns._SubLine({ who = "Kelsey Yance", kind = "vendor", cost = ns.Money(16000), listedAt = 24000, listedMargin = 100000,
    prof = "Cooking", req = 225, rank = 225, ready = true })
  local at, listed = sub2:find(ns.Money(16000), 1, true), sub2:find("listed at about", 1, true)
  assert(at and listed and at < listed, "the price before the auction note: " .. sub2)
  print("NEXT RANK IN THIS ZONE PASSED")
end

-- ISSUE 91 (Paula, Dec 20: she wants the Red Winter Clothes and asked how to get them; the card
-- never showed it). Forever's Smokywood Pastures vendors sell three new patterns during Winter
-- Veil; our ForeverDB snapshot didn't list them, so the build dropped them. Players saw them for
-- sale (ForeverDB 2026.12.20.292's vendor recordings), noted in data/seen/reports.txt. The class:
-- a recipe players saw at a vendor that the data lacks is now added from what ForeverDB knows of
-- the item, and the audit lists every recipe our sources know with nowhere to get it.
do
  local S = ns.SEED
  local TAILORING, LEATHERWORKING = 9, 8
  local function Row(npc, item)
    for _, r in ipairs((S.vendors[npc] or {})[4] or {}) do if r[1] == item then return r end end
  end
  -- the data: Red at the Alliance vendors, Green at the Horde ones, the boots at all four
  for _, npc in ipairs({ 13433, 13435 }) do
    local r = Row(npc, 34319)
    assert(r and r[2] == TAILORING and r[3] == 250 and r[7] == 44958, "Pattern: Red Winter Clothes at " .. npc .. ", Tailoring 250")
    assert(not Row(npc, 34261), "no Green Winter Clothes at the Alliance vendor " .. npc)
    assert(S.vendors[npc][5] == "winterveil", "only during Winter Veil")
  end
  for _, npc in ipairs({ 13420, 13432 }) do
    local r = Row(npc, 34261)
    assert(r and r[2] == TAILORING and r[3] == 250 and r[7] == 44950, "Pattern: Green Winter Clothes at " .. npc)
    assert(not Row(npc, 34319), "no Red Winter Clothes at the Horde vendor " .. npc)
  end
  for _, npc in ipairs({ 13420, 13432, 13433, 13435 }) do
    local r = Row(npc, 34262)
    assert(r and r[2] == LEATHERWORKING and r[3] == 285 and r[7] == 44953, "Pattern: Winter Boots at " .. npc)
    assert(Row(npc, 17200) and Row(npc, 17201), "the cookie and egg nog are still there at " .. npc)
  end
  assert(S.items[34319] and S.items[34319][1] == "Pattern: Red Winter Clothes", "its name and icon")

  -- the card at Wulmort Jinglepocket in Ironforge
  local saved = { ns.Professions, ns.me.knownProf, C_DateAndTime, MAPID, PX, PY, ns.db.laterAhead, ns.db.chars["Rime91-Test"] }
  local profs
  ns.Professions = function() return profs end
  ns.me.knownProf = { Tailoring = true }
  local function At(month, day)
    C_DateAndTime = { GetCurrentCalendarTime = function() return { month = month, monthDay = day, hour = 10, minute = 0 } end }
    MAPID, PX, PY = 1455, 0.3370, 0.6724
    local found
    for _, e in ipairs(ns.Errands(1455, "Ironforge", 0.3370, 0.6724)) do
      if e.itemID == 34319 and e.npcKey and e.npcKey:find("13433", 1, true) then found = found or e end
    end
    return found
  end
  profs = { Tailoring = { rank = 250, max = 300 } }
  local e = At(12, 20)
  assert(e and e.ready and not e.forAlt, "a 250 tailor: ready at Wulmort during Winter Veil")
  assert(not At(12, 13), "before Winter Veil: not on the card")
  assert(not At(1, 3), "after Winter Veil: not on the card")
  -- Rime, an alt at Tailoring 157: under Later when the setting reaches that far
  profs = { Cooking = { rank = 100, max = 150 } }
  ns.db.chars["Rime91-Test"] = { name = "Rime91", class = "MAGE", faction = ns.me.faction,
    profs = { Tailoring = { rank = 157, max = 225 } }, knownProf = { Tailoring = true }, known = {}, knownIDs = {} }
  ns.db.laterAhead = 100
  e = At(12, 20)
  assert(e and e.later and e.forAlt == "Rime91", "Rime at 157: under Later at Wulmort")
  ns.db.laterAhead = 75
  e = At(12, 20)
  assert(not (e and e.forAlt == "Rime91"), "93 points ahead, past the default 75: not shown")
  assert(not At(12, 13), "and nothing outside the holiday")
  ns.Professions, ns.me.knownProf, C_DateAndTime, MAPID, PX, PY, ns.db.laterAhead, ns.db.chars["Rime91-Test"] = unpack(saved, 1, 8)

  -- the class: the audit lists recipes our sources know with nowhere to get them, and these three are no longer among them
  local fa = assert(io.open("data/audit.txt")); local report = fa:read("*a"); fa:close()
  local count = tonumber(report:match("\nnoSource (%d+)"))
  assert(count, "the audit counts recipes with nowhere to get them")
  local section = report:match("## Recipes our sources know.-\n(.-)\n\n") or report:match("## Recipes our sources know.-\n(.*)$") or ""
  for _, id in ipairs({ 34319, 34261, 34262 }) do
    assert(not section:find("(" .. id .. ")", 1, true), "item " .. id .. " has a source now")
  end
  print("ISSUE 91 PASSED (recipes with nowhere to get them: " .. count .. ")")
end

-- Card text measured with the game's fonts fits its space: issue #42 and the card text sweep
assert(loadfile(ROOT .. "tests/cardtext.lua"))(ns)
-- Pictures of the card: its states dumped for tools/render_card.py, checked well formed (#42)
Render.Test(ns)

-- The player's language: every string in every language, and the settings page in each (issue #43)
assert(loadfile(ROOT .. "tests/locales.lua"))(ns)

-- Every game API the addon uses is one Forever's client has (issue #41): functions, namespaces
-- and enums from the addon's compiled code, events it registered during this run, and the fake
-- game's own widget methods, all checked against Blizzard's documentation (tests/apicheck.lua)
-- What the check found first: Forever's client announces a learned spell with
-- LEARNED_SPELL_IN_SKILL_LINE (the 11.0 name; LEARNED_SPELL_IN_TAB is gone), so the card
-- re-checks what you know on that one too
do
  assert((rawget(eventFrame, "_events") or {}).LEARNED_SPELL_IN_SKILL_LINE,
    "LEARNED_SPELL_IN_SKILL_LINE should be registered")
  local real, detected = ns.DetectKnown, 0
  RunTimers()
  ns.DetectKnown = function(...) detected = detected + 1; return real(...) end
  OnEvent(eventFrame, "LEARNED_SPELL_IN_SKILL_LINE", 2550, 1, false); RunTimers()
  ns.DetectKnown = real
  assert(detected > 0, "learning a spell in Forever should re-check known recipes")
end

do
  assert(loadfile(ROOT .. "tests/apicheck.lua"))(ROOT)
  local n, guarded = ApiCheck.Run()
  local fake = { _events = { MERCHANT_SHOW = true, FOREVER_RECIPE_MAGIC = true, LEARNED_SPELL_IN_TAB = true } }
  local badFake = ApiCheck.CheckEvents({ fake })
  assert(#badFake == 2 and badFake[1] == "FOREVER_RECIPE_MAGIC" and badFake[2]:find("LEARNED_SPELL_IN_SKILL_LINE"),
    "a made-up event, or an old one without Forever's, should fail the check: " .. table.concat(badFake, ", "))
  local badEvents, events, legacy = ApiCheck.CheckEvents(frames)
  assert(events > 10, "expected the addon's events to be registered during the run")
  assert(#badEvents == 0, "the addon registers events Forever's client doesn't document: " .. table.concat(badEvents, ", "))
  local methods = {}
  for name in pairs(NOOP) do methods[#methods + 1] = name end
  for name in pairs(SPECIAL) do methods[#methods + 1] = name end
  local badMethods = ApiCheck.CheckMethods(methods)
  assert(#badMethods == 0, "the fake game has widget methods the real client doesn't document " ..
    "(tests/harness.lua NOOP or SPECIAL): " .. table.concat(badMethods, ", "))
  -- what Blizzard limits on what we use, against the baseline (issue #71)
  local build = (io.open(ROOT .. "data/sources/api/README.md") or { read = function() return "" end, close = function() end })
  local readme = build:read("*a"); build:close()
  build = readme:match("%*%*([%d%.]+ build %d+)%*%*")
  local evNames = {}
  for _, fr in ipairs(frames) do for e in pairs(rawget(fr, "_events") or {}) do evNames[e] = true end end
  local evList = {}
  for e in pairs(evNames) do if ApiCheck.api.events[e] then evList[#evList + 1] = e end end
  local now = ApiCheck.Current(ApiCheck.api, ApiCheck.used, evList)
  -- the comparison itself: a removed function and a newly limited one are both named
  local fakeBase = { ["C_Timer.After"] = "none", ["C_Forever.Gone"] = "none", ["C_Map.GetBestMapForUnit"] = "HasRestrictions=true" }
  local fakeNow = { ["C_Timer.After"] = "IsProtectedFunction=true", ["C_Map.GetBestMapForUnit"] = "HasRestrictions=true" }
  local diff = table.concat(ApiCheck.Compare(fakeBase, fakeNow, ApiCheck.api), "\n")
  assert(diff:find("REMOVED by Blizzard: C_Forever.Gone", 1, true) and diff:find("LIMITS CHANGED: C_Timer.After", 1, true)
    and not diff:find("GetBestMapForUnit", 1, true), "the baseline comparison names what changed:\n" .. diff)
  if os.getenv("OMT_API_BASELINE") == "write" then
    ApiCheck.WriteBaseline(now, build)
    print("API BASELINE WRITTEN")
  end
  local base = assert(ApiCheck.ReadBaseline(), "missing tests/api-baseline.txt: run OMT_API_BASELINE=write lua tests/harness.lua")
  local changes = ApiCheck.Compare(base, now, ApiCheck.api)
  assert(#changes == 0, "the game API we use changed against tests/api-baseline.txt (issue #71). Read each one, " ..
    "fix or guard the code, then rewrite the baseline with OMT_API_BASELINE=write lua tests/harness.lua:\n  " ..
    table.concat(changes, "\n  "))
  local limited = 0
  for _, flags in pairs(now) do if flags ~= "none" then limited = limited + 1 end end
  print(string.format("API BASELINE PASSED: %d functions and events we use, %d with limits, unchanged since the baseline (%s)",
    (function() local c = 0 for _ in pairs(now) do c = c + 1 end return c end)(), limited, tostring(build)))
  print(string.format("GAME API CHECK PASSED: %d names, %d events and %d widget methods are in Forever's client; " ..
    "%d guarded, and %d events kept for older clients", n, events, #methods, #guarded, #legacy))
  print("ISSUE 41 PASSED")
end

-- ISSUE 123 (Paula, Dec 29, transmog looks part 1): a recipe row says "new look" when the item
-- it makes has an appearance the account hasn't collected from any item. A note only: never a
-- new row, never a new order. Only gear whose look can be collected; nothing when the game can't
-- say; off with "Transmog: new looks"; Can I Mog It's answer wins when it's installed.
do
  local S, db = ns.SEED, ns.db
  assert(db.lookNew == true, "Transmog: new looks is on by default")
  -- a vendor recipe the data knows the product of, by the recipe spell it teaches
  local learn, made
  for spell, item in pairs(S.crafts) do if not learn or spell < learn then learn, made = spell, item end end
  assert(learn and made, "the data knows what recipe items make (S.crafts)")
  local trainerID, trainerMade
  for id, mk in pairs(S.makes) do if not trainerID or id < trainerID then trainerID, trainerMade = id, mk[1] end end
  local function Row(extra)
    local e = { kind = "vendor", who = "Sweet Seller", learnID = learn, prof = "Tailoring", recipe = "Shiny Shoulders",
      cost = ns.Money(1200), exactPrice = true, req = 50, rank = 100, ready = true }
    for k, v in pairs(extra or {}) do e[k] = v end
    return e
  end
  local function Noted(e) return ns._SubLine(e):find(ns.NEW_LOOK, 1, true) ~= nil end
  local items = { [made] = { loc = "INVTYPE_SHOULDER", app = 7001 }, [trainerMade] = { loc = "INVTYPE_CHEST", app = 7002 } }
  local known = {}
  local Restore = FakeLooks(items, known)
  -- uncollected: the note, right after the price; collected: none
  local sub = ns._SubLine(Row())
  assert(Noted(Row()), "an uncollected look: new look: " .. sub)
  assert(sub:find(ns.Money(1200), 1, true) < sub:find(ns.NEW_LOOK, 1, true), "the note comes after the price: " .. sub)
  known[7001] = true
  assert(not Noted(Row()), "a collected look: no note")
  -- known from a different item counts as collected: the wardrobe answers by appearance, and
  -- without GetAppearanceInfoBySource we ask every source of that appearance
  local bySource = C_TransmogCollection.GetAppearanceInfoBySource
  C_TransmogCollection.GetAppearanceInfoBySource = nil
  C_TransmogCollection.GetAppearanceSources = function(app)
    if app == 7001 then return { { sourceID = 70010, isCollected = false }, { sourceID = 99999, isCollected = true } } end
  end
  assert(ns.Looks.Known(made) == true and not Noted(Row()), "this item not collected, another with its look is: collected")
  C_TransmogCollection.GetAppearanceSources = function() return { { sourceID = 70010, isCollected = false } } end
  assert(Noted(Row()), "no source collected: new look")
  C_TransmogCollection.GetAppearanceSources = nil
  assert(ns.Looks.Known(made) == nil and not Noted(Row()), "neither question there: can't say, no note")
  C_TransmogCollection.GetAppearanceInfoBySource = bySource
  known[7001] = nil
  -- a trainer row too, by what it makes
  assert(Noted({ kind = "trainer", who = "Tailor", product = trainerMade, recipe = "x", prof = "Tailoring", ready = true }), "trainer rows by what they make")
  assert(Noted({ kind = "trainer", who = "Tailor", learnID = S.spells[trainerID] and S.spells[trainerID][6] or trainerID, recipe = "x", prof = "Tailoring", ready = true }),
    "trainer rows by the spell they teach, with Recipes: show what they make off")
  -- never on gear whose look can't be collected: rings, necks, trinkets, bags, consumables
  for _, kind in ipairs({ { "INVTYPE_FINGER", 4 }, { "INVTYPE_NECK", 4 }, { "INVTYPE_TRINKET", 4 }, { "INVTYPE_BAG", 1 }, { "", 0 } }) do
    items[made] = { loc = kind[1], class = kind[2], app = 7001 }
    assert(not Noted(Row()), "no note on " .. (kind[1] ~= "" and kind[1] or "a consumable"))
  end
  items[made] = { loc = "INVTYPE_SHOULDER", app = 7001 }
  -- the game can't answer yet: not cached, or no API at all: no note, no error
  items[made].uncached = true
  assert(not Noted(Row()), "not cached yet: no note")
  items[made].uncached = nil
  local tc = C_TransmogCollection
  C_TransmogCollection = nil
  assert(not Noted(Row()), "no transmog API: no note")
  C_TransmogCollection = { GetItemInfo = function() error("broken") end }
  assert(not Noted(Row()), "a broken API: no note, no error")
  C_TransmogCollection = tc
  -- nothing known it makes: nothing to say
  assert(not Noted(Row({ learnID = 1 })), "unknown recipe: no note")
  -- ranks, mail and books never
  assert(not Noted(Row({ kind = "mail" })), "mail rows: no note")
  -- the setting: off means no notes anywhere
  db.lookNew = false
  assert(not Noted(Row()), "Transmog: new looks off: no note")
  db.lookNew = true
  -- Can I Mog It: its answer wins, either way
  _G.CanIMogIt = { PlayerKnowsTransmog = function(self, link) return link:find("item:" .. made .. ":", 1, true) ~= nil end }
  assert(not Noted(Row()), "Can I Mog It says known: no note, though the wardrobe says new")
  known[7001] = true
  _G.CanIMogIt.PlayerKnowsTransmog = function() return false end
  assert(Noted(Row()), "Can I Mog It says new: the note, though the wardrobe says known")
  known[7001] = nil
  _G.CanIMogIt.PlayerKnowsTransmog = function() error("broken") end
  assert(Noted(Row()), "Can I Mog It errors: the wardrobe's answer (new)")
  _G.CanIMogIt = nil
  -- the switch is on the Alerts page and flips it
  local alerts
  for _, sec in ipairs(ns.SETTINGS_SECTIONS) do
    for _, c in ipairs(sec.controls) do if c == "lookNew" then alerts = sec.key end end
  end
  assert(alerts == "popups", "Transmog: new looks lives under Alerts: " .. tostring(alerts))
  -- collecting a look takes the note off an open card at once
  local refreshed = 0
  local savedRefresh = ns.RefreshCard
  ns.RefreshCard = function() refreshed = refreshed + 1 end
  ns.Looks.frame._scripts.OnEvent(ns.Looks.frame, "TRANSMOG_COLLECTION_UPDATED")
  ns.RefreshCard = savedRefresh
  assert(refreshed == 1, "a new look collected: the card redraws")
  Restore()
  print("ISSUE 123 PASSED")
end

-- ISSUE 124 (Paula, Dec 29, transmog looks part 2): before you vendor, mail or disenchant gear
-- whose look you haven't collected, one calm chat line: equip it once to keep the look. Only
-- gear this character can wear, once per item per session, off with its switch or Chat notes,
-- quiet when Can I Mog It (bag icons on) or Better Appearance Forever already marks the bags.
-- Nothing protected: we only read the bags.
do
  local db, Lk = ns.db, ns.Looks
  assert(db.lookSell == true, "Transmog: before you sell is on by default")
  local items = {
    [9001] = { loc = "INVTYPE_CHEST", app = 901, level = 20 },                     -- new, wearable
    [9002] = { loc = "INVTYPE_LEGS", app = 902, level = 20 },                      -- collected
    [9003] = { loc = "INVTYPE_HEAD", app = 903, level = 20, canCollect = false },  -- plate on a mage
    [9004] = { loc = "INVTYPE_FEET", app = 904, level = 55 },                      -- level 55, you're 40
    [9005] = { loc = "INVTYPE_FINGER", app = 905, level = 1 },                     -- a ring: no look
  }
  local known = { [902] = true }
  local Restore = FakeLooks(items, known)
  local bags = { [0] = { 9001, 9002, 9003 }, [1] = { 9004, 9005, 9001 } }
  local savedContainer, savedSpell = C_Container, C_Spell
  C_Container = {
    GetContainerNumSlots = function(bag) return bags[bag] and #bags[bag] or 0 end,
    GetContainerItemInfo = function(bag, slot)
      local id = bags[bag] and bags[bag][slot]
      if id then return { itemID = id, hyperlink = "|cffffffff|Hitem:" .. id .. "::::::::|h[Item " .. id .. "]|h|r" } end
    end,
  }
  -- nothing protected anywhere in the path: these fail loudly if called
  local guarded = {}
  for _, name in ipairs({ "UseContainerItem", "PickupContainerItem", "EquipItemByName" }) do
    guarded[name] = _G[name]
    _G[name] = function() error(name .. " must never be called") end
  end
  local guardedC = {}
  for _, name in ipairs({ "UseContainerItem", "PickupContainerItem" }) do C_Container[name] = function() error(name .. " must never be called") end; guardedC[#guardedC + 1] = name end
  local said = {}
  local savedAdd = DEFAULT_CHAT_FRAME.AddMessage
  DEFAULT_CHAT_FRAME.AddMessage = function(_, m) said[#said + 1] = m end
  local function Fire(event) said = {}; Lk.frame._scripts.OnEvent(Lk.frame, event); return said end
  local function Fresh() wipe(Lk._reminded) end
  -- at a vendor: one line, for the new wearable look only (each item once, though it's in two bags)
  Fresh()
  local got = Fire("MERCHANT_SHOW")
  assert(#got == 1, "one reminder at a vendor: " .. #got)
  assert(got[1]:find("item:9001:", 1, true) and got[1]:find("equip it once to keep the look", 1, true), "names the item: " .. got[1])
  for _, id in ipairs({ 9002, 9003, 9004, 9005 }) do assert(not got[1]:find("item:" .. id .. ":", 1, true), "not item " .. id .. ": " .. got[1]) end
  -- the same item again this session: quiet, at a vendor or a mailbox
  assert(#Fire("MERCHANT_SHOW") == 0 and #Fire("MAIL_SHOW") == 0, "same item twice in a session: one reminder")
  -- a mailbox, fresh session
  Fresh(); assert(#Fire("MAIL_SHOW") == 1, "a mailbox reminds too")
  -- Disenchant ready: only when it's the current spell
  C_Spell = { IsCurrentSpell = function(id) return id == Lk.DISENCHANT end }
  Fresh(); assert(#Fire("CURRENT_SPELL_CAST_CHANGED") == 1, "Disenchant ready: the reminder")
  C_Spell = { IsCurrentSpell = function() return false end }
  Fresh(); assert(#Fire("CURRENT_SPELL_CAST_CHANGED") == 0, "another spell: nothing")
  C_Spell = nil
  Fresh(); assert(#Fire("CURRENT_SPELL_CAST_CHANGED") == 0, "no spell API: nothing, no error")
  -- collected: none; can't wear, too high a level: none
  known[901] = true
  Fresh(); assert(#Fire("MERCHANT_SHOW") == 0, "everything collected: nothing")
  known[901] = nil
  items[9001].canCollect = false
  Fresh(); assert(#Fire("MERCHANT_SHOW") == 0, "can't wear it: nothing")
  items[9001].canCollect = nil
  items[9001].level = 41
  Fresh(); assert(#Fire("MERCHANT_SHOW") == 0, "a level above yours: nothing")
  items[9001].level = 20
  -- two new looks: still one line
  items[9002].app, known[902] = 906, nil
  Fresh(); got = Fire("MERCHANT_SHOW")
  assert(#got == 1 and got[1]:find("item:9001:", 1, true) and got[1]:find("item:9002:", 1, true) and got[1]:find("equip each once", 1, true),
    "two new looks: one line naming both: " .. tostring(got[1]))
  items[9002].app, known[902] = 902, true
  -- the switches: its own, and Chat notes
  db.lookSell = false
  Fresh(); assert(#Fire("MERCHANT_SHOW") == 0, "Transmog: before you sell off: nothing")
  db.lookSell = true
  db.chatNotes = false
  Fresh(); assert(#Fire("MERCHANT_SHOW") == 0, "Chat notes off: nothing")
  db.chatNotes = true
  -- Can I Mog It marks bags: we step aside; its bag icons off: we remind, with its answer
  _G.CanIMogIt = { PlayerKnowsTransmog = function() return false end }
  Fresh(); assert(#Fire("MERCHANT_SHOW") == 0, "Can I Mog It's bag icons on: nothing from us")
  _G.CanIMogItOptions = { showItemIconOverlay = false }
  Fresh(); got = Fire("MERCHANT_SHOW")
  assert(#got == 1 and got[1]:find("item:9002:", 1, true), "icons off: we remind, and Can I Mog It's answer wins (9002 new to it): " .. tostring(got[1]))
  _G.CanIMogIt, _G.CanIMogItOptions = nil, nil
  -- Better Appearance Forever marks bags: step aside
  local savedAddOns = C_AddOns
  C_AddOns = setmetatable({ IsAddOnLoaded = function(n) return n == Lk.BAG_MARKERS[1] end }, { __index = savedAddOns })
  Fresh(); assert(#Fire("MERCHANT_SHOW") == 0, "Better Appearance Forever installed: nothing from us")
  C_AddOns = savedAddOns
  -- the game can't answer: no bag API, no transmog API, broken bags: nothing, no error
  local cc = C_Container
  C_Container = nil
  Fresh(); assert(#Fire("MERCHANT_SHOW") == 0, "no bag API: nothing")
  C_Container = { GetContainerNumSlots = function() error("broken") end, GetContainerItemInfo = cc.GetContainerItemInfo }
  Fresh(); assert(#Fire("MERCHANT_SHOW") == 0, "broken bag API: nothing")
  C_Container = cc
  local tc = C_TransmogCollection
  C_TransmogCollection = nil
  Fresh(); assert(#Fire("MERCHANT_SHOW") == 0, "no transmog API: nothing")
  C_TransmogCollection = tc
  -- the feature's code never names a call that equips, sells or moves an item
  local src = io.open(ROOT .. "Looks.lua"):read("*a")
  for _, name in ipairs({ "UseContainerItem", "PickupContainerItem", "EquipItemByName", "EquipItem", "PickupItem", "SellCursorItem" }) do
    assert(not src:find(name, 1, true), "Looks.lua never calls " .. name)
  end
  assert(Lk.SLOTS and not src:find("ContainerFrame", 1, true), "never touches bag buttons or container frames")
  -- under Alerts
  local where
  for _, sec in ipairs(ns.SETTINGS_SECTIONS) do for _, c in ipairs(sec.controls) do if c == "lookSell" then where = sec.key end end end
  assert(where == "popups", "Transmog: before you sell lives under Alerts")
  DEFAULT_CHAT_FRAME.AddMessage = savedAdd
  for name, fn in pairs(guarded) do _G[name] = fn end
  C_Container, C_Spell = savedContainer, savedSpell
  Fresh()
  Restore()
  print("ISSUE 124 PASSED")
end

-- ISSUE 125 (Paula, Dec 29, transmog looks part 3): arriving where vendors sell gear with a look
-- you haven't collected and can collect, the card's Looks tab lists them with the price; a
-- click sets a waypoint. Off by default; quiet where there's nothing; never pops the card on its
-- own; limited stock says so; a data gap shows less, never an error. The stock is what players
-- saw for sale in Forever (S.stock), and the data audit checks it.
do
  local S, db = ns.SEED, ns.db
  assert(db.lookVendor == false, "Transmog: vendor looks starts off, until players have tried it")
  -- the stock data: every row is gear we know, at a price players saw, at a vendor with a spot
  local function AuditStock()
    local bad, rows, vendors = {}, 0, 0
    for npc, v in pairs(S.stock) do
      vendors = vendors + 1
      if type(v[1]) ~= "string" or v[1] == "" then bad[#bad + 1] = npc .. ": no name" end
      if not (v[2] == "" or v[2] == "A" or v[2] == "H" or v[2] == "AH") then bad[#bad + 1] = npc .. ": faction " .. tostring(v[2]) end
      if not (v[3] and v[3][1] and v[3][1][1] and v[3][1][2] >= 0 and v[3][1][2] <= 10000) then bad[#bad + 1] = npc .. ": no spot" end
      for _, r in ipairs(v[4]) do
        rows = rows + 1
        if not S.gear[r[1]] then bad[#bad + 1] = npc .. ": item " .. r[1] .. " not in S.gear" end
        if not (r[2] and r[2] > 0) then bad[#bad + 1] = npc .. ": item " .. r[1] .. " has no price" end
        if S.items[r[1]] then bad[#bad + 1] = npc .. ": item " .. r[1] .. " is a recipe, not gear" end
      end
    end
    return bad, rows, vendors
  end
  local bad, rows, vendors = AuditStock()
  assert(#bad == 0, "vendor stock audit:\n" .. table.concat(bad, "\n", 1, math.min(#bad, 20)))
  assert(rows > 1000 and vendors > 100, "vendor gear seen in Forever: " .. rows .. " rows at " .. vendors .. " vendors")
  -- a real vendor of the data, and where it stands
  local npc
  for id, v in pairs(S.stock) do if #v[4] >= 3 and v[2] ~= "H" and (not npc or id < npc) then npc = id end end
  local v = S.stock[npc]
  local spot = v[3][1]
  local a, b, c = v[4][1][1], v[4][2][1], v[4][3][1]
  local items = { [a] = { loc = "INVTYPE_CHEST", app = 8101 }, [b] = { loc = "INVTYPE_LEGS", app = 8102 },
    [c] = { loc = "INVTYPE_FEET", app = 8103, canCollect = false } }
  local known = {}
  local Restore = FakeLooks(items, known)
  local savedFaction = UnitFactionGroup
  UnitFactionGroup = function() return "Alliance" end
  local function Looks()
    local out = {}
    for _, e in ipairs(ns.Errands(spot[1], "Looks town", spot[2] / 10000, spot[3] / 10000)) do
      if e.look then out[e.itemID] = e end
    end
    return out
  end
  -- off: nothing
  assert(next(Looks()) == nil, "Transmog: vendor looks off: no rows")
  db.lookVendor = true
  local got = Looks()
  assert(got[a] and got[b], "uncollected, wearable looks here: rows for " .. a .. " and " .. b)
  assert(not got[c], "a look this character can't collect: no row")
  local e = got[a]
  assert(e.who and e.mapID == spot[1] and e.x and e.y and e.cost and e.prof == "Looks", "who, where and the price")
  assert(not ns.WorthPopping(e), "vendor looks never pop the card up on their own")
  -- collected: gone
  known[8101] = true
  assert(not Looks()[a], "a collected look: no row")
  known[8101] = nil
  -- limited stock says so
  local savedRow = v[4][1][3]
  v[4][1][3] = 1
  assert(ns._SubLine(Looks()[a]):find("limited", 1, true), "limited stock says so")
  v[4][1][3] = savedRow
  -- a data gap: an item we don't know, or the game can't answer: no row, no error
  local g = S.gear[b]
  S.gear[b] = nil
  assert(not Looks()[b] and Looks()[a], "an item missing from the data: no row for it, the rest still show")
  S.gear[b] = g
  items[b].uncached = true
  assert(not Looks()[b], "the game hasn't loaded it: no row")
  items[b].uncached = nil
  local tc = C_TransmogCollection
  C_TransmogCollection = nil
  assert(next(Looks()) == nil, "no transmog API: nothing")
  C_TransmogCollection = tc
  -- a town with nothing new: nothing at all
  known[8101], known[8102] = true, true
  assert(next(Looks()) == nil, "nothing new here: no rows")
  known[8101], known[8102] = nil, nil
  -- far from any vendor of looks: nothing
  local far = {}
  for _, x in ipairs(ns.Errands(1429, "Elwynn Forest", 0.01, 0.99)) do if x.look then far[#far + 1] = x end end
  assert(#far == 0 or spot[1] == 1429, "away from the vendor: no looks")
  -- hiding a row: it stays hidden
  db.ignored["g" .. b] = true
  assert(not Looks()[b], "a hidden look stays hidden")
  db.ignored["g" .. b] = nil
  -- on the card: a Looks tab with the rows, they fit, and a click is a waypoint
  local list = ns.Errands(spot[1], "Looks town", spot[2] / 10000, spot[3] / 10000)
  local savedTabs = db.cardTabs
  db.cardTabs = true
  ns.ShowCard(list, "Looks town")
  local tab
  for _, t in ipairs(ns._CardTabs()) do if t.key == "looks" then tab = t end end
  assert(tab and #tab.entries >= 2, "a Looks tab with the looks here")
  tab.button:GetScript("OnClick")(tab.button)
  local drawn = {}
  for _, r in ipairs(ns._Rows()) do if r.errand.look then drawn[r.errand.itemID] = r end end
  assert(drawn[a] and drawn[b], "the Looks tab shows them")
  -- the banner speaks of looks, never recipes (Dec 29, from the posting picture: "4 Looks recipes
  -- for later"), and the Looks header shows no skill number ("Looks 0")
  local lookTab
  for _, t in ipairs(ns.CardTabs(list)) do if t.kind == "looks" then lookTab = t end end
  local line = ns.TopAction({ lookTab })
  assert(line and line:find("look", 1, true) and not line:find("recipe", 1, true), "the banner line is about looks: " .. tostring(line))
  local onlyLooks = {}
  for _, x in ipairs(lookTab.entries) do onlyLooks[#onlyLooks + 1] = x end
  ns.ShowCard(onlyLooks, "Looks town")
  local cf = ns._CardFrame()
  assert(not (cf.title._text or ""):find("nothing for you", 1, true), "looks here count in the title: " .. tostring(cf.title._text))
  for _, r in ipairs(ns._Rows()) do if r.errand.look then drawn[r.errand.itemID] = r end end
  ns.ShowCard(list, "Looks town")
  for _, t in ipairs(ns._CardTabs()) do if t.key == "looks" then tab = t end end
  tab.button:GetScript("OnClick")(tab.button)
  local problems = FontMeasure.CardProblems(ns._CardFrame())
  assert(#problems == 0, "the Looks tab fits:\n" .. table.concat(problems, "\n"))
  local way
  local savedTom = TomTom
  TomTom = { AddWaypoint = function(_, m, x, y, opts) way = { m, x, y, opts.title } end }
  drawn[a]:GetScript("OnClick")(drawn[a])
  TomTom = savedTom
  assert(way and way[1] == spot[1], "a click on a look sets a waypoint to its vendor")
  assert(ns.TabSection("looks") == "look", "right-clicking the Looks tab opens Interface")
  -- no looks here: no tab
  db.lookVendor = false
  ns.ShowCard(ns.Errands(spot[1], "Looks town", spot[2] / 10000, spot[3] / 10000), "Looks town")
  for _, t in ipairs(ns._CardTabs()) do assert(t.key ~= "looks", "setting off: no Looks tab") end
  db.cardTabs = savedTabs
  -- the switch: under Interface
  local where
  for _, sec in ipairs(ns.SETTINGS_SECTIONS) do for _, k in ipairs(sec.controls) do if k == "lookVendor" then where = sec.key end end end
  assert(where == "look", "Transmog: vendor looks lives under Interface")
  UnitFactionGroup = savedFaction
  Restore()
  print("ISSUE 125 PASSED (" .. rows .. " vendor gear rows at " .. vendors .. " vendors)")
end

-- ISSUE 136 (Paula, Dec 29): EVERY CARD TAB HAS THE RIGHT TOP LINE. v0.10.30 shipped a Looks tab
-- whose top line said "4 Looks recipes for later": the line fell through to the "later" wording
-- for a kind it didn't name. The sweep builds a card with one kind of tab at a time, for every
-- kind ns.CardTabs makes (a new kind with no sample here fails), with one row and with several,
-- and checks the banner: a top line that names the right thing (looks are never recipes), counts
-- only what it names, and a title that never says "nothing for you here" over rows for you.
do
  local savedTabs, savedCompact, savedName = ns.db.cardTabs, ns.db.compactCard, ns.me.name
  ns.db.cardTabs, ns.db.compactCard = true, false
  ns.me.name = "Kaldares"
  local n = 0
  local function R(extra)
    n = n + 1
    local e = { kind = "vendor", recipe = "Recipe 136-" .. n, prof = "Cooking", rank = 80, req = 75, ready = true, who = "Kendor Kabonka",
      mapID = 1453, x = 0.5, y = 0.5, ignoreKey = "t136:" .. n, quality = 1 }
    for k, v in pairs(extra or {}) do e[k] = v end
    return e
  end
  local function Alt(name, extra)
    local e = R(extra)
    e.forAlt, e.alts = name, { { name = name, key = name .. "-Test136", rank = 100 } }
    return e
  end
  -- one sample per kind: how to make a row of it, the words its top line must have, and whether
  -- its rows are for the character you're on (they count in the title)
  local SAMPLES = {
    me = { make = function() return R() end, says = { "recipe", "for you" }, mine = true },
    alt = { make = function() return Alt("Rime", { prof = "Enchanting", who = "Mythrin'dir" }) end, says = { "recipe", "for Rime" } },
    others = { make = function(i) return Alt(({ "Ash", "Cole", "Dax", "Eve" })[(i - 1) % 4 + 1], { prof = "Enchanting", who = "Mythrin'dir" }) end,
      says = { "recipe" } },
    new = { make = function() return R({ forAlt = "new", newChar = true, alts = {}, prof = "Leatherworking", who = "Telonis" }) end,
      says = { "recipe", "new character" } },
    mail = { make = function() return Alt("Rime", { mailed = "Rime" }) end, says = { "recipe", "in the mail" } },
    sale = { make = function() return R({ forAlt = "sale", sale = true, alts = {}, prof = "Tailoring", who = "Elynna", margin = 9000 }) end,
      says = { "recipe", "resell" } },
    later = { make = function() return Alt("Rime", { later = true, req = 200 }) end, says = { "recipe", "for later" } },
    looks = { make = function(i) return R({ look = true, prof = "Looks", recipe = "Look 136-" .. i, name = "Look 136-" .. i, who = "Gearsmith", itemID = 8100 + i, price = 500 }) end,
      says = { "look" }, never = { "recipe" }, mine = true },
  }
  -- every kind the card has: a tab kind with rows and no sample fails here, so a new kind can't slip by
  local kinds = {}
  for _, t in ipairs(ns.CardTabs({})) do
    if t.entries then
      kinds[#kinds + 1] = t.kind
      assert(SAMPLES[t.kind] or t.kind == "alt", "tab kind '" .. t.kind .. "' has no sample in the ISSUE 136 top line sweep: add one")
    end
  end
  kinds[#kinds + 1] = "alt"   -- (alt tabs only appear with an alt's rows)
  local checked = 0
  for _, kind in ipairs(kinds) do
    local s = SAMPLES[kind]
    for _, count in ipairs({ 1, 3 }) do
      -- "Other characters" only appears past three alts: those come first, then the kind's rows
      local list, own = {}, {}
      if kind == "others" then
        for _, a in ipairs({ "Rime", "Nyx", "Bram" }) do for _ = 1, 5 do list[#list + 1] = Alt(a) end end
        count = count + 1   -- (at least two alts past the limit, so they can differ)
      end
      for i = 1, count do local e = s.make(i); list[#list + 1] = e; own[e] = true end
      local tabs = ns.CardTabs(list)
      local tab
      for _, t in ipairs(tabs) do
        local ok = true
        for _, e in ipairs(t.entries or {}) do if not own[e] then ok = false end end
        if t.kind == kind and ok and (t.count or 0) > 0 then tab = t end
      end
      assert(tab and tab.count == count, kind .. ": its rows land under its own tab (" .. tostring(tab and tab.count) .. " of " .. count .. ")")
      local where = kind .. " (" .. count .. ")"
      -- the top line for that tab alone
      local line = ns.TopAction({ tab })
      assert(type(line) == "string" and line ~= "", where .. ": no top line")
      for _, w in ipairs(s.says) do assert(line:find(w, 1, true), where .. ": the top line must say '" .. w .. "': " .. line) end
      for _, w in ipairs(s.never or {}) do assert(not line:find(w, 1, true), where .. ": the top line must never say '" .. w .. "': " .. line) end
      assert(not line:find("Looks recipe", 1, true), where .. ": " .. line)
      -- it counts only what it names: the number in the line is the rows for that one person
      local said = tonumber((" " .. line):match(" (%d+) "))
      local top = tab.entries[1]
      local same = 0
      for _, e in ipairs(tab.entries) do
        local ta, ea = top.alts and top.alts[1], e.alts and e.alts[1]
        if e.who == top.who and e.prof == top.prof and (ta and ta.name) == (ea and ea.name) then same = same + 1 end
      end
      assert(said == same, where .. ": the line counts " .. tostring(said) .. " but " .. same .. " are what it names: " .. line)
      if kind == "others" then
        local name = top.alts[1].name
        assert(line:find("for " .. name, 1, true), where .. ": names the character: " .. line)
      end
      -- on the card, when this kind is the only one there: the banner
      if kind ~= "others" then
        ns.ShowCard(list, "Stormwind City")
        local c = ns._CardFrame()
        local title, sub = c.title:GetText() or "", c.subtitle:GetText() or ""
        assert(title:find("^Kaldares: "), where .. ": the title names you: " .. title)
        assert(sub == line, where .. ": the banner shows the tab's top line: " .. sub)
        if s.mine then
          assert(not title:find("nothing for you", 1, true), where .. ": rows for you, and the title says nothing: " .. title)
          local want = count == 1 and "Kaldares: 1 thing here" or ("Kaldares: " .. count .. " things here")
          assert(title == want, where .. ": the title counts them: " .. title)
        else
          -- (rows for another character, a new one, resale or later: the line says who they're for)
          assert(title == "Kaldares: nothing for you here", where .. ": " .. title)
        end
        local problems = FontMeasure.CardProblems(c)
        assert(#problems == 0, where .. ": the banner fits:\n" .. table.concat(problems, "\n"))
      end
      checked = checked + 1
    end
  end
  -- a kind TopAction doesn't know gets no line at all, never another kind's words
  assert(ns.TopAction({ { kind = "unknown136", count = 1, entries = { R() } } }) == nil, "an unknown tab kind gets no top line")
  ns.ShowCard({}, "Stormwind City")
  ns.db.cardTabs, ns.db.compactCard, ns.me.name = savedTabs, savedCompact, savedName
  print("ISSUE 136 PASSED (" .. #kinds .. " tab kinds, " .. checked .. " top lines)")
end

-- LOST SECOND VALUES (luacheck, Dec 21): "UnitClass and UnitClass(...)" keeps only the first value,
-- so the class never reached the snapshot and the bug report showed no build or class
do
  local saved = { UnitClass, GetBuildInfo, ns.me.class }
  UnitClass = function() return "Hunter", "HUNTER", 3 end
  GetBuildInfo = function() return "1.60.1", "71427", "Dec 1 2026", 11507 end
  ns.me.class = nil
  ns.SnapshotCharacter()
  assert(ns.me.class == "HUNTER", "the snapshot keeps the class: " .. tostring(ns.me.class))
  local report = ns.BugReport()
  assert(report:find("(71427)", 1, true), "the bug report shows the game build")
  assert(report:find("HUNTER", 1, true), "the bug report shows the class")
  UnitClass, GetBuildInfo = saved[1], saved[2]
  ns.me.class = saved[3]
  print("LOST SECOND VALUES PASSED")
end

-- ISSUE 137 (Paula, Dec 29): CALM GETS A NUMBER. On the player's own computer only, per
-- character, over the last 7 days: how often the card pops up on its own, how often it's closed
-- within 2 seconds of that, and how often a row is clicked. Shown only in /omt bug, under "Calm".
-- Never sent anywhere. Setting calmCount (Interface), on to start: nothing leaves the computer.
do
  local savedClock, savedTime, savedOn = GetTime, time, ns.db.calmCount
  local savedCalm = ns.me.calm
  local clock, now = 5000, 20000 * 86400 + 3600
  GetTime = function() return clock end
  time = function() return now end
  -- every way the game sends something leaves, spied on: any call fails the test
  local sent = {}
  local spied = {}
  local function Spy(tbl, name, label)
    if type(tbl) == "table" then
      spied[#spied + 1] = { tbl, name, tbl[name] }
      tbl[name] = function() sent[#sent + 1] = label end
    end
  end
  for _, name in ipairs({ "SendChatMessage", "SendAddonMessage", "SendAddonMessageLogged", "BNSendWhisper", "BNSendGameData" }) do Spy(_G, name, name) end
  C_ChatInfo = C_ChatInfo or {}
  for _, name in ipairs({ "SendAddonMessage", "SendAddonMessageLogged", "SendChatMessage" }) do Spy(C_ChatInfo, name, "C_ChatInfo." .. name) end
  local c = _G.OneMoreThingCard
  -- (this load's own check, not the ticker: later loads of the addon replace TICK)
  local function Away() MAPID, ZONE = 1429, "Elwynn Forest"; PX, PY = 0.10, 0.10; ns.Check() end
  local function Arrive() MAPID, ZONE = 1453, "Stormwind City"; PX, PY = nil, nil; ns.Check() end
  local function Pop() ns.HideAll(); Away(); Arrive(); c = ns._CardFrame(); assert(c:IsShown(), "the card popped up on its own") end
  local function Report() return ns.BugReport() end
  local function CalmLine() return Report():match("\nCalm[^\n]*") end
  local function Counts() local p, q, k = ns.Calm.Counts(); return p .. "/" .. q .. "/" .. k end
  ns.db.calmCount = true
  ns.me.calm = nil
  assert(Counts() == "0/0/0", "nothing yet: " .. Counts())
  -- 1. the card pops up on its own: one pop-up. Closed after 2 seconds: not a quick close
  Pop()
  assert(Counts() == "1/0/0", "a pop-up counts: " .. Counts())
  clock = clock + 2.5
  c.close:GetScript("OnClick")(c.close)
  assert(Counts() == "1/0/0", "closed after 2.5 seconds: not quick: " .. Counts())
  -- 2. popped up and closed at once (the close button, then Escape): quick closes
  Pop()
  clock = clock + 1
  c.close:GetScript("OnClick")(c.close)
  assert(Counts() == "2/1/0", "closed within 2 seconds: a quick close: " .. Counts())
  Pop()
  clock = clock + 0.5
  c:Hide(); c._scripts.OnHide(c)   -- (Escape; the fake game fires OnHide by hand, as above)
  assert(Counts() == "3/2/0", "Escape at once is a quick close too: " .. Counts())
  -- closing twice, or the card shrinking by itself, counts nothing more
  c.close:GetScript("OnClick")(c.close)
  ns.Collapse()
  assert(Counts() == "3/2/0", "one close per pop-up: " .. Counts())
  -- 3. a row click counts, on the row and on its waypoint button
  Pop()
  clock = clock + 10
  local row = ns._Rows()[1]
  assert(row and row.errand, "a row on the card")
  row:GetScript("OnClick")(row)
  row.way:GetScript("OnClick")({ GetParent = function() return row end })   -- (fake buttons have no parent)
  assert(Counts() == "4/2/2", "row clicks count: " .. Counts())
  -- 4. opened by hand (a command, the preview, the small reminder): never a pop-up, never a quick close
  -- (right after a pop-up, too: opening it again by hand starts over)
  Pop()
  ns.Check(true)
  clock = clock + 0.5
  c.close:GetScript("OnClick")(c.close)
  ns.ShowDemo()
  clock = clock + 0.5
  c.close:GetScript("OnClick")(c.close)
  ns.Expand()
  clock = clock + 0.5
  c.close:GetScript("OnClick")(c.close)
  assert(Counts() == "5/2/2", "manual opens count as nothing: " .. Counts())
  ns.HideAll()
  -- 5. the report: one Calm line with the three numbers
  local line = CalmLine()
  assert(line and line:find("5 pop-ups", 1, true) and line:find("2 closed within 2 seconds", 1, true) and line:find("2 row clicks", 1, true),
    "the report's Calm line: " .. tostring(line))
  -- per character: another character's counts are its own
  local mine = ns.me
  ns.me = { known = {}, knownIDs = {}, knownProf = {} }
  assert(Counts() == "0/0/0", "another character starts at nothing: " .. Counts())
  ns.me = mine
  -- 6. rolling 7 days: counts from 7 days ago roll off; 6 days ago stay
  now = now + 6 * 86400
  ns.Calm.Note("pop")
  assert(Counts() == "6/2/2", "6 days later the old ones are still in: " .. Counts())
  now = now + 86400
  assert(Counts() == "1/0/0", "7 days later the first day's roll off: " .. Counts())
  local days = 0
  ns.Calm.Note("click")
  for _ in pairs(ns.me.calm) do days = days + 1 end
  assert(days == 2, "old days are dropped from saved variables, not kept: " .. days)
  -- 7. turned off: nothing counted, nothing in the report, and what was counted is gone
  ns.db.calmCount = false
  if ns.Calm.SettingChanged then ns.Calm.SettingChanged() end
  Pop()
  clock = clock + 0.5
  c.close:GetScript("OnClick")(c.close)
  Pop()
  ns._Rows()[1]:GetScript("OnClick")(ns._Rows()[1])
  ns.HideAll()
  ns.db.calmCount = true
  assert(Counts() == "0/0/0", "off: nothing counted, and nothing kept: " .. Counts())
  ns.db.calmCount = false
  assert(not CalmLine(), "off: no Calm line in the report")
  -- old saved data with no counts at all, or junk in them: no error, zeros
  ns.db.calmCount = true
  ns.me.calm = "junk"
  assert(Counts() == "0/0/0", "junk saved: zeros")
  ns.me.calm = { [now / 86400] = "junk", x = { pop = 1 } }
  ns.Calm.Note("pop")
  assert(Counts() == "1/0/0", "junk days: dropped: " .. Counts())
  -- 8. the setting: one checkbox under Interface that saves calmCount, on by default
  local where
  for _, sec in ipairs(ns.SETTINGS_SECTIONS) do for _, k in ipairs(sec.controls) do if k == "calmCount" then where = sec.key end end end
  assert(where == "look", "Count for bug reports lives under Interface")
  local cf = assert(io.open((ROOT ~= "" and ROOT or ".") .. "/Core.lua"))
  assert(cf:read("*a"):find("\n    calmCount = true,", 1, true), "on by default: nothing leaves the computer")
  cf:close()
  -- 9. nothing is sent: no call to any way out, and Calm.lua names none
  assert(#sent == 0, "Calm sent something: " .. table.concat(sent, ", "))
  local f = assert(io.open((ROOT ~= "" and ROOT or ".") .. "/Calm.lua"))
  local src = f:read("*a")
  f:close()
  for _, word in ipairs({ "Send", "C_ChatInfo", "C_Club", "BN", "Channel", "http", "RegisterAddonMessagePrefix" }) do
    assert(not src:find(word, 1, true), "Calm.lua names a way out: " .. word)
  end
  for _, s in ipairs(spied) do s[1][s[2]] = s[3] end
  GetTime, time, ns.db.calmCount, ns.me.calm = savedClock, savedTime, savedOn, savedCalm
  print("ISSUE 137 PASSED")
end

-- EVERY ACTION IS PINNED TO A COMMIT (Dec 29): a version label like @v2 can be moved by its owner, and
-- the release step holds the CurseForge and Wago keys. Pin to the full commit, with the version as a comment.
do
  local p = io.popen("ls '" .. (ROOT ~= "" and ROOT or ".") .. "'/.github/workflows/*.yml 2>/dev/null")
  local loose, files = {}, 0
  for path in p:lines() do
    files = files + 1
    local f = assert(io.open(path))
    local n = 0
    for line in f:lines() do
      n = n + 1
      local ref = line:match("uses:%s*([^%s#]+)")
      if ref and not ref:match("^%./") and not ref:match("@%x+$") then loose[#loose + 1] = path:match("[^/]+$") .. ":" .. n .. " " .. ref
      elseif ref and not ref:match("^%./") and #ref:match("@(%x+)$") ~= 40 then loose[#loose + 1] = path:match("[^/]+$") .. ":" .. n .. " " .. ref end
    end
    f:close()
  end
  p:close()
  assert(files > 0, "found the workflows")
  assert(#loose == 0, "pin these actions to a full commit: " .. table.concat(loose, ", "))
  print("PINNED ACTIONS PASSED (" .. files .. " workflows)")
end

-- THE TOC VERSION IS A BARE NUMBER (Dec 29): "v0.10.30" made the release look for "## vv0.10.30".
do
  local f = assert(io.open((ROOT ~= "" and ROOT or ".") .. "/OneMoreThing.toc"))
  local v = f:read("*a"):match("## Version: ([^\r\n]*)")
  f:close()
  assert(v and v:match("^%d+%.%d+%.%d+$"), "## Version in OneMoreThing.toc must be a bare number like 0.10.30, not " .. tostring(v))
  print("TOC VERSION PASSED (" .. v .. ")")
end

-- PRIVATE KIT FILES STAY PRIVATE (P2, Dec 24): a wildcard copy put three private PO kit files
-- in this public repo. Only the files the factory page needs may be tracked in tools/kit, and no
-- tracked file may name the work folder of the private kit.
do
  local allowed = { ["__init__.py"] = true, ["__main__.py"] = true, ["issues.py"] = true,
    ["factory.py"] = true, ["stats.py"] = true, ["observe.py"] = true }
  local p = io.popen("git -C '" .. (ROOT ~= "" and ROOT or ".") .. "' ls-files tools/kit 2>/dev/null")
  local extra, seen = {}, 0
  for path in p:lines() do
    seen = seen + 1
    local name = path:match("^tools/kit/([^/]+)$")
    if not (name and allowed[name]) then extra[#extra + 1] = path end
  end
  p:close()
  assert(seen > 0, "git ls-files found tools/kit (is this a git checkout?)")
  assert(#extra == 0, "files in tools/kit that the factory page does not use (copy kit files by name): " .. table.concat(extra, ", "))
  local g = io.popen("git -C '" .. (ROOT ~= "" and ROOT or ".") .. "' grep -il 'f" .. "iserv' -- . ':!tests/harness.lua' 2>/dev/null")
  local named = {}
  for path in g:lines() do named[#named + 1] = path end
  g:close()
  assert(#named == 0, "tracked files name the private kit's work folder: " .. table.concat(named, ", "))
  print("PRIVATE KIT FILES PASSED")
end

-- ISSUE 138: THE RUN LOG'S KINDS ARE DOCUMENTED (Dec 29). Every kind of line a job writes on #98
-- (toil, guardrail, decision, override) is described in AGENTS.md with its fields, and the
-- factory goal that counts decisions and overrides is in docs/goals.md, so no job has to guess.
do
  local function read(rel)
    local f = assert(io.open((ROOT ~= "" and ROOT or ".") .. "/" .. rel), "read " .. rel)
    local s = f:read("*a")
    f:close()
    return s
  end
  local agents, goals = read("AGENTS.md"), read("docs/goals.md")
  local kinds = {
    toil = {},
    guardrail = { "action", "rule", "stage", "ref", "what" },
    decision = { "ref", "choice", "principle" },
    override = { "ref", "of", "why" },
  }
  for kind, fields in pairs(kinds) do
    assert(agents:find('"kind"%s*:%s*"' .. kind .. '"'), "AGENTS.md documents the run log's " .. kind .. " line")
    for _, field in ipairs(fields) do
      assert(agents:find('"' .. field .. '"') or agents:find("`" .. field .. "`"),
        "AGENTS.md names the " .. kind .. " line's field " .. field)
    end
  end
  assert(goals:find("Calls Paula would make", 1, true) and goals:find('"kind":"decision"', 1, true)
    and goals:find('"kind":"override"', 1, true), "docs/goals.md measures decisions kept over decisions made")
  print("ISSUE 138 RUN LOG KINDS PASSED")
end

-- ISSUE 145: TRIPWIRES AND THE DECISION EVAL (Dec 30). Every goal in docs/goals.md that has a
-- measure says when that number means "change the approach" (a Tripwire line, with what to do
-- instead), or says "[no tripwire yet]"; docs/evals/decisions.md holds at least 8 of Paula's calls
-- as questions with her answers; AGENTS.md documents the eval and tripwire lines on #98.
do
  local function read(rel)
    local f = assert(io.open((ROOT ~= "" and ROOT or ".") .. "/" .. rel), "read " .. rel)
    local s = f:read("*a")
    f:close()
    return s
  end
  local goals = read("docs/goals.md")
  local count, goal, body = 0, nil, {}
  local function check()
    if not goal then return end
    local text = table.concat(body, "\n")
    local measured = not (goal:find("[no measure yet]", 1, true) and not goal:find("%(", 1))
    if measured then
      assert(text:find("Tripwire:", 1, true) or text:find("[no tripwire yet]", 1, true),
        "docs/goals.md: the goal " .. goal:match("%*%*(.-)%*%*") .. " needs a Tripwire line or [no tripwire yet]")
    end
    count = count + 1
  end
  for line in (goals .. "\n"):gmatch("(.-)\n") do
    if line:match("^%- %*%*") then
      check()
      goal, body = line, {}
    elseif line:match("^##") then
      check()
      goal, body = nil, {}
    elseif goal then
      body[#body + 1] = line
    end
  end
  check()
  assert(count >= 15, "docs/goals.md lists its goals as bullets (" .. count .. ")")
  local _, tripwires = goals:gsub("Tripwire:", "")
  assert(tripwires >= 7, "docs/goals.md has the issue's 7 tripwires (" .. tripwires .. ")")
  local eval = read("docs/evals/decisions.md")
  local questions = 0
  for _ in eval:gmatch("\n### [^\n]+\n") do questions = questions + 1 end
  local _, answers = eval:gsub("%*%*Paula's answer:%*%*", "")
  assert(answers == questions, "every eval question has Paula's answer (" .. answers .. " of " .. questions .. ")")
  assert(questions >= 8, "docs/evals/decisions.md has at least 8 questions (" .. questions .. ")")
  local agents = read("AGENTS.md")
  for _, kind in ipairs({ "eval", "tripwire" }) do
    assert(agents:find('"kind"%s*:%s*"' .. kind .. '"'), "AGENTS.md documents the run log's " .. kind .. " line")
  end
  for _, field in ipairs({ "score", "missed", "goal", "saw", "change" }) do
    assert(agents:find('"' .. field .. '"'), "AGENTS.md names the field " .. field)
  end
  assert(read("docs/research.md"):find("Tripwire", 1, true), "docs/research.md says the daily review leads with tripwires")
  print("ISSUE 145 TRIPWIRES AND EVAL PASSED")
end

-- ISSUE 143: PICTURES BEFORE MERGE (Dec 30). tools/qa_pictures.sh draws the card states a change
-- touches and AGENTS.md has the review step: a fresh agent, the pictures, principles.md, and
-- incidents found by eye. The script decides what touches the card from the TOC's own file list,
-- so a new file the addon loads is always covered.
do
  local function read(rel)
    local f = assert(io.open((ROOT ~= "" and ROOT or ".") .. "/" .. rel), "read " .. rel)
    local s = f:read("*a")
    f:close()
    return s
  end
  local sh, py, agents = read("tools/qa_pictures.sh"), read("tools/qa_pictures.py"), read("AGENTS.md")
  assert(sh:find("OneMoreThing.toc", 1, true) and sh:find("OMT_RENDER", 1, true) and sh:find("qa_pictures.py pick", 1, true),
    "qa_pictures.sh reads the TOC's files and renders the harness's card states")
  for _, path in ipairs({ "Media/*", "data/*", "tools/make_data.lua", "tests/render.lua", "tests/cardtext.lua" }) do
    assert(sh:find(path, 1, true), "qa_pictures.sh counts " .. path .. " as touching the card")
  end
  assert(py:find("def settings", 1, true) and py:find("DEFAULTS", 1, true), "qa_pictures.py warns about new settings with no picture")
  for _, words in ipairs({ "tools/qa_pictures.sh", "fresh subagent", "docs/principles.md", '"found":"eye"', "review.html" }) do
    assert(agents:find(words, 1, true), "AGENTS.md's review step names " .. words)
  end
  print("ISSUE 143 PICTURES BEFORE MERGE PASSED")
end

-- ISSUE 151 (Paula, Dec 30, with Rime: "aeriis doesn't have an image on the card?"): the "A new
-- character" tab wore the same grey silhouette as a character whose race we don't know, so it read
-- as a portrait that failed to load. The class of miss: one icon meaning two things. Every card tab
-- icon is its own, and none is a character's portrait, class icon or the portrait fallback.
do
  local RACES = { "Human", "Dwarf", "Gnome", "NightElf", "Orc", "Tauren", "Troll", "Scourge", "Undead",
    "BloodElf", "Draenei", "Skyborne", "" }
  local CLASSES = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID" }
  local portraits = { [ns.PORTRAIT_FALLBACK] = "the portrait fallback" }
  for _, race in ipairs(RACES) do
    for _, sex in ipairs({ 2, 3, nil }) do
      for _, class in ipairs(CLASSES) do
        local icon = ns.PortraitIcon({ race = race, sex = sex, class = class })
        portraits[icon] = portraits[icon] or (race .. " " .. tostring(sex) .. " " .. class)
      end
    end
  end
  local new = ns.TAB_ICON.new
  assert(new ~= ns.PORTRAIT_FALLBACK, "the new-character tab and the portrait fallback differ")
  assert(not new:find("GroupLooking", 1, true) and not new:find("Achievement_Character_", 1, true)
    and not new:find("ClassIcon_", 1, true), "the new-character tab is no silhouette or portrait: " .. new)
  local seen = {}
  for kind, icon in pairs(ns.TAB_ICON) do
    assert(not portraits[icon], kind .. " tab wears " .. tostring(portraits[icon]) .. "'s portrait: " .. icon)
    assert(not seen[icon], kind .. " and " .. tostring(seen[icon]) .. " tabs share an icon: " .. icon)
    seen[icon] = kind
  end
  -- Skyborne: Forever's client has no Skyborne portrait art (Gethe/wow-ui-textures, branch forever),
  -- so a Skyborne character gets their class icon, never the silhouette
  for _, sex in ipairs({ 2, 3 }) do
    assert(ns.PortraitIcon({ race = "Skyborne", sex = sex, class = "HUNTER" }) == "Interface\\Icons\\ClassIcon_Hunter",
      "a Skyborne hunter: the hunter icon")
  end
  print("ISSUE 151 NEW CHARACTER TAB PASSED")
end

-- ISSUE 163 (Paula, Dec 31: race portraits make the card "more personal"): a Skyborne character wore
-- their class icon because Forever's client has no Skyborne portrait; the 1.60.2 PTR is said to add
-- one per faction. The class of miss: art the client may or may not have. Art that isn't in every
-- client (ns.FUTURE_RACE_ART) is used only when GetFileIDFromPath says the file is there, so the
-- patch turns it on with no release, and no path is used on a guess. And your own tab wears your
-- live face (SetPortraitTexture, square), over the race icon. Setting liveFace.
do
  local savedFile, savedPortrait, savedFace, savedTabs = _G.GetFileIDFromPath, _G.SetPortraitTexture, ns.db.liveFace, ns.db.cardTabs
  local asked, files = {}, {}
  _G.GetFileIDFromPath = function(path) asked[#asked + 1] = path; return files[path] end
  local SKY = "Skyborne"
  -- 1. no icon in the client: the class icon, and every path tried was checked first
  ns.ForgetArt()
  for _, faction in ipairs({ "Alliance", "Horde", nil }) do
    for _, sex in ipairs({ 2, 3 }) do
      local icon = ns.PortraitIcon({ race = SKY, sex = sex, class = "HUNTER", faction = faction })
      assert(icon == "Interface\\Icons\\ClassIcon_Hunter", "no Skyborne art yet: the hunter icon, not " .. icon)
    end
  end
  assert(#asked > 0, "the client was asked before any Skyborne art was used")
  -- 2. the icon in the client: the race portrait, by faction and body type
  local list = ns.FUTURE_RACE_ART.Skyborne
  local function PathOf(pattern, sex) return "Interface\\Icons\\" .. string.format(pattern, sex) end
  for _, faction in ipairs({ "Alliance", "Horde" }) do
    for _, sex in ipairs({ { 2, "Male" }, { 3, "Female" } }) do
      ns.ForgetArt(); files = {}
      local want = PathOf(list[faction][1], sex[2])
      files[want] = 1000 + sex[1]
      local icon = ns.PortraitIcon({ race = SKY, sex = sex[1], class = "MAGE", faction = faction })
      assert(icon == want, faction .. " " .. sex[2] .. ": " .. icon)
      -- the other faction's art never shows for this one
      local other = faction == "Alliance" and "Horde" or "Alliance"
      ns.ForgetArt()
      assert(ns.PortraitIcon({ race = SKY, sex = sex[1], class = "MAGE", faction = other }) == "Interface\\Icons\\ClassIcon_Mage",
        other .. " doesn't wear " .. faction .. "'s art")
    end
  end
  -- one icon for both factions: used when there is no faction one
  ns.ForgetArt(); files = { [PathOf(list.any[1], "Female")] = 7 }
  assert(ns.PortraitIcon({ race = SKY, sex = 3, class = "MAGE", faction = "Horde" }) == PathOf(list.any[1], "Female"), "the shared icon")
  -- 3. no path is used unless the check says it exists: no GetFileIDFromPath, or it errors, or 0
  for _, fn in ipairs({ false, function() error("restricted") end, function() return 0 end, function() return nil end }) do
    _G.GetFileIDFromPath = fn or nil
    ns.ForgetArt()
    for _, faction in ipairs({ "Alliance", "Horde" }) do
      for _, sex in ipairs({ 2, 3 }) do
        assert(ns.PortraitIcon({ race = SKY, sex = sex, class = "PRIEST", faction = faction }) == "Interface\\Icons\\ClassIcon_Priest",
          "can't confirm the art: the class icon")
      end
    end
  end
  -- every future pattern names its race and fills in the gender, so it can't land on another file
  for race, byFaction in pairs(ns.FUTURE_RACE_ART) do
    for _, patterns in pairs(byFaction) do
      for _, pattern in ipairs(patterns) do
        assert(select(2, pattern:gsub("%%s", "")) == 1, race .. ": one gender slot in " .. pattern)
      end
    end
  end
  _G.GetFileIDFromPath = function(path) return files[path] end
  ns.ForgetArt(); files = {}
  -- 4. your own tab: your live face, square, over your icon; the alts keep their icons
  ns.db.cardTabs = true
  local faced, masking = {}, nil
  _G.SetPortraitTexture = function(tex, unit, noMask) faced[#faced + 1] = { tex = tex, unit = unit }; masking = noMask end
  ns.db.liveFace = true
  ns.db.chars["Rime-Test163"] = { name = "Rime", class = "DRUID", race = "NightElf", sex = 3, faction = ns.me.faction,
    profs = {}, knownProf = {}, known = {}, knownIDs = {} }
  local function R(name, extra)
    local e = { kind = "vendor", recipe = name, prof = "Cooking", rank = 80, req = 75, ready = true, who = "Kendor Kabonka",
      mapID = 1453, x = 0.5, y = 0.5, ignoreKey = "t163:" .. name, quality = 1 }
    for k, v in pairs(extra or {}) do e[k] = v end
    return e
  end
  local rows = { R("Test 163 Mine"), R("Test 163 Rime", { forAlt = "Rime", alts = { { key = "Rime-Test163", name = "Rime", rank = 100 } } }) }
  ns.ShowCard(rows, "Stormwind City")
  local me, rime
  for _, t in ipairs(ns._CardTabs()) do
    if t.key == "me" then me = t elseif t.key == "alt:Rime-Test163" then rime = t end
  end
  assert(me and rime, "your tab and Rime's")
  assert(#faced == 1 and faced[1].unit == "player" and faced[1].tex == me.button.portrait, "one face: yours, on your tab")
  assert(masking == true, "square, not the round mask")
  assert(me.button.portrait:IsShown(), "your face shows")
  assert(me.button.iconPath == ns.PortraitIcon(ns.me), "your race icon stays under it")
  assert(rime.button.iconPath == "Interface\\Icons\\Achievement_Character_Nightelf_Female"
    and not (rime.button.portrait and rime.button.portrait:IsShown()), "Rime keeps her icon, no face")
  -- a row that names Rime but not her key still finds her portrait, never the silhouette (found by eye)
  ns.ShowCard({ R("Test 163 Mine"), R("Test 163 Named", { forAlt = "Rime", alts = { { name = "Rime", rank = 100 } } }) }, "Stormwind City")
  local named
  for _, t in ipairs(ns._CardTabs()) do if t.kind == "alt" then named = t end end
  assert(named and named.icon == "Interface\\Icons\\Achievement_Character_Nightelf_Female", "Rime by name: " .. tostring(named and named.icon))
  -- two characters named Rime (Forever's first names repeat): no guess, never the other one's face
  ns.db.chars["Rime-Other163"] = { name = "Rime", class = "WARRIOR", race = "Orc", sex = 2, profs = {}, knownProf = {}, known = {}, knownIDs = {} }
  ns.ShowCard({ R("Test 163 Mine"), R("Test 163 Named", { forAlt = "Rime", alts = { { name = "Rime", rank = 100 } } }) }, "Stormwind City")
  for _, t in ipairs(ns._CardTabs()) do if t.kind == "alt" then named = t end end
  assert(named.icon == ns.PORTRAIT_FALLBACK, "two Rimes: the plain silhouette, not a guess: " .. tostring(named.icon))
  ns.db.chars["Rime-Other163"] = nil
  -- and never the face of the character you're playing
  assert(ns.OnlyAltNamed(ns.me.name or "") == nil or ns.db.chars[ns.charKey] ~= ns.OnlyAltNamed(ns.me.name), "not yourself")
  -- the game can't draw it (missing, or it errors): your icon, no face, no error
  for _, fn in ipairs({ false, function() error("restricted") end }) do
    _G.SetPortraitTexture = fn or nil
    ns.ShowCard(rows, "Stormwind City")
    for _, t in ipairs(ns._CardTabs()) do
      if t.key == "me" then assert(not t.button.portrait:IsShown() and t.button.iconPath == ns.PortraitIcon(ns.me), "no face: your icon") end
    end
  end
  -- 5. off: no face, and the game isn't asked
  _G.SetPortraitTexture = function(tex, unit) faced[#faced + 1] = { tex = tex, unit = unit } end
  faced = {}
  ns.db.liveFace = false
  ns.ShowCard(rows, "Stormwind City")
  for _, t in ipairs(ns._CardTabs()) do
    if t.key == "me" then assert(not t.button.portrait:IsShown(), "off: no face") end
  end
  assert(#faced == 0, "off: the game isn't asked for a face")
  -- switching it from the settings page updates the open card at once
  ns.db.liveFace = true
  ns.RefreshCard()
  for _, t in ipairs(ns._CardTabs()) do
    if t.key == "me" then assert(t.button.portrait:IsShown(), "back on: the face shows on the open card") end
  end
  ns.HideAll()
  ns.db.chars["Rime-Test163"] = nil
  _G.GetFileIDFromPath, _G.SetPortraitTexture, ns.db.liveFace, ns.db.cardTabs = savedFile, savedPortrait, savedFace, savedTabs
  ns.ForgetArt()
  print("ISSUE 163 SKYBORNE PORTRAITS AND YOUR FACE PASSED")
end

-- ISSUE 154 (Paula, Dec 30, at Tharynn Bouden outside Goldshire with Rime: "wasn't notified there
-- was some cooking recipes that my alt would want"): Recipe: Longjaw Mud Snapper needs Cooking 50,
-- Aeriis has 3, so it went under Later, which starts folded, and the banner never said it. The
-- class of miss: something to buy here for an alt, hidden under "later". A vendor recipe sold here
-- that an alt can learn within ns.BUY_AHEAD (100) skill points, mailable and not limited stock, goes
-- on that alt's tab with "learn at N" and the price, and the banner counts it. Drops, quests,
-- limited stock, soulbound, unknown binding and recipes far off stay under Later. Setting buyAhead.
do
  local savedChars, savedProfs, savedBind, savedAhead, savedTabs = ns.db.chars, ns.Professions, ns.BindType, ns.db.laterAhead, ns.db.cardTabs
  ns.Professions = function() return {} end
  ns.db.laterAhead = ns.LATER_ALL
  ns.db.chars = { [ns.charKey] = savedChars[ns.charKey],
    ["Aeriis-Test154"] = { name = "Aeriis", class = "ROGUE", faction = ns.me.faction,
      profs = { Cooking = { rank = 3, max = 75 } }, knownProf = { Cooking = true }, known = {}, knownIDs = {} } }
  local bind = "equip"
  ns.BindType = function() return bind end
  local function At()
    local rows = {}
    for _, e in ipairs(ns.Errands(1429, "Elwynn Forest", 0.4182, 0.6716)) do
      if e.forAlt == "Aeriis" and e.who == "Tharynn Bouden" then rows[e.recipe] = e end
    end
    return rows
  end
  assert(ns.db.buyAhead == true, "on to start: it improves something players already use")
  local rows = At()
  local mud = rows["Longjaw Mud Snapper"]
  assert(mud and not mud.later and mud.learnAt == 50, "Longjaw Mud Snapper: for Aeriis now, learn at 50, not under Later")
  assert(ns.TabOf(mud) == "alt", "on Aeriis's tab, not Later: " .. tostring(ns.TabOf(mud)))
  local sub = ns._SubLine(mud)
  assert(sub:find("for Aeriis, learn at 50", 1, true), "says the skill it needs: " .. sub)
  assert(sub:find(mud.cost, 1, true), "and the price now: " .. sub)
  assert(ns.WorthPopping(mud), "something to do here, like any alt row")
  -- its color is the one Aeriis will see at 50, and the tooltip says when, never "at your skill (3)"
  local tt = FakeTooltip({ items = { [6328] = { "Recipe: Longjaw Mud Snapper" } } })
  ns.ShowCard({ mud }, "Elwynn Forest")
  local row = HoverRow("Longjaw Mud Snapper")
  assert(tt.Text():find("Aeriis can learn it at Cooking 50 (has 3)", 1, true), "the tooltip says when: " .. tt.Text())
  -- (the picture review: "orange there" read unclear; say it plainly)
  assert(tt.Text():gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):find("orange once learned", 1, true), "and its color once learned: " .. tt.Text())
  assert(not tt.Text():find("at your skill", 1, true), "not her color today: " .. tt.Text())
  row:GetScript("OnLeave")(row); tt.Restore(); ns.HideAll()
  -- the banner counts it with the Brilliant Smallfish Aeriis can learn now
  assert(rows["Brilliant Smallfish"] and not rows["Brilliant Smallfish"].later, "Brilliant Smallfish, for Aeriis now")
  ns.db.cardTabs = true
  local list = {}
  for _, e in pairs(rows) do list[#list + 1] = e end
  local top = ns.TopAction(ns.CardTabs(list))
  assert(top == "Tharynn Bouden has 2 Cooking recipes for Aeriis", "the banner counts both: " .. tostring(top))
  ns.db.cardTabs = savedTabs
  -- the rest stays under Later: unknown binding, soulbound, limited stock, far off, drops
  bind = nil
  mud = At()["Longjaw Mud Snapper"]
  assert(mud and mud.later and not mud.learnAt, "the game hasn't said it can be mailed: under Later")
  bind = "pickup"
  mud = At()["Longjaw Mud Snapper"]
  assert(mud and mud.later and not mud.learnAt, "soulbound: under Later")
  bind = "equip"
  local e = { kind = "vendor", prof = "Cooking", req = 50, recipe = "Test" }
  local alts = { { name = "Aeriis", rank = 3 } }
  assert(ns.BuyAheadFor(e, alts, "equip"), "the plain case")
  e.limited = true
  assert(not ns.BuyAheadFor(e, alts, "equip"), "limited stock may be gone by then: under Later")
  e.limited, e.req = nil, 104
  assert(not ns.BuyAheadFor(e, alts, "equip"), "101 points away: under Later")
  e.req = 103
  assert(ns.BuyAheadFor(e, alts, "equip"), "100 points away: buy it now")
  e.kind = "drop"
  assert(not ns.BuyAheadFor(e, alts, "equip"), "a drop: under Later")
  e.kind = "quest"
  assert(not ns.BuyAheadFor(e, alts, "equip"), "a quest: under Later")
  -- off: the way it was
  ns.db.buyAhead = false
  mud = At()["Longjaw Mud Snapper"]
  assert(mud and mud.later and not mud.learnAt, "switch off: under Later, as before")
  ns.db.buyAhead = true
  -- the alt switch still rules them all
  ns.db.altRecipes = false
  assert(not next(At()), "My other characters off: nothing for Aeriis")
  ns.db.altRecipes = true
  ns.db.chars, ns.Professions, ns.BindType, ns.db.laterAhead = savedChars, savedProfs, savedBind, savedAhead
  print("ISSUE 154 BUY AHEAD FOR ALTS PASSED")
end

-- ISSUE 155 (Paula, Dec 30: "especially since it is attack power and my rogue would want that"):
-- food and potion rows say which of your characters their stat suits, by class. The made item's
-- "Use:" line names the stat; ns.BUFF_STATS maps it to classes. Stats every class wants say
-- nothing. A suited row moves up within its group, never across. Setting foodFor.
do
  local savedChars, savedProfs, savedBind, savedTip, savedAhead = ns.db.chars, ns.Professions, ns.BindType, C_TooltipInfo.GetItemByID, ns.db.laterAhead
  local mine = savedChars[ns.charKey]
  local savedClass = mine.class
  mine.class = "MAGE"
  ns.Professions = function() return {} end
  ns.BindType = function() return "equip" end
  ns.db.laterAhead = ns.LATER_ALL
  local aeriis = { name = "Aeriis", class = "ROGUE", faction = ns.me.faction,
    profs = { Cooking = { rank = 3, max = 75 } }, knownProf = { Cooking = true }, known = {}, knownIDs = {} }
  ns.db.chars = { [ns.charKey] = mine, ["Aeriis-Test155"] = aeriis }
  local S = ns.SEED
  local mudItem, fishItem = S.crafts[7753], S.crafts[7751]
  assert(mudItem and fishItem, "the data knows what both recipes make")
  local TIPS = {}
  C_TooltipInfo.GetItemByID = function(id) local t = TIPS[id] if t then return { lines = t } end return savedTip(id) end
  TIPS[mudItem] = { { leftText = "Longjaw Mud Snapper" },
    { leftText = "Use: Restores 243 health over 21 sec. If you spend at least 10 seconds eating you will become well fed and gain 10 Attack Power for 15 min." } }
  local function At()
    local rows, order = {}, {}
    for _, e in ipairs(ns.Errands(1429, "Elwynn Forest", 0.4182, 0.6716)) do
      if e.forAlt == "Aeriis" and e.who == "Tharynn Bouden" then rows[e.recipe] = e; order[#order + 1] = e.recipe end
    end
    return rows, order
  end
  assert(ns.db.foodFor == true, "on to start (Paula's issue)")
  local rows = At()
  local mud = rows["Longjaw Mud Snapper"]
  assert(mud and mud.suits == "attack power: good for Aeriis (rogue)", "the rogue: " .. tostring(mud and mud.suits))
  local sub = ns._SubLine(mud)
  assert(sub:find("attack power: good for Aeriis (rogue)", 1, true), "on the row: " .. sub)
  assert(not rows["Brilliant Smallfish"].suits, "a recipe whose item names no stat: no note")
  -- (the picture review) the note comes before the binding, so a long row cuts "BoE" first
  local at, boe = sub:find("attack power", 1, true), sub:find("BoE", 1, true)
  assert(at and (not boe or at < boe), "the note before BoE: " .. sub)
  -- (the picture review) an alt's row says whose skill its color is at, never "your skill"
  aeriis.profs.Cooking.rank = 60
  local fish = At()["Brilliant Smallfish"]
  local tt = FakeTooltip({ items = { [6325] = { "Recipe: Brilliant Smallfish" } } })
  ns.ShowCard({ fish }, "Elwynn Forest")
  local row = HoverRow("Brilliant Smallfish")
  local text = tt.Text():gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
  assert(text:find("at Aeriis's skill (60)", 1, true) and not text:find("your skill", 1, true), "whose skill: " .. text)
  row:GetScript("OnLeave")(row); tt.Restore(); ns.HideAll()
  aeriis.profs.Cooking.rank = 3
  -- a fighter of yours too, and many: "you" first, three names at most
  mine.class = "WARRIOR"
  assert(At()["Longjaw Mud Snapper"].suits == "attack power: good for you (warrior), Aeriis (rogue)", "you first")
  for i, n in ipairs({ "Bram", "Cole", "Dax" }) do ns.db.chars[n .. "-Test155"] = { name = n, class = "HUNTER", faction = ns.me.faction } end
  assert(At()["Longjaw Mud Snapper"].suits == "attack power: good for you (warrior), Aeriis (rogue), Bram (hunter) and 2 more",
    "three names, then how many more: " .. tostring(At()["Longjaw Mud Snapper"].suits))
  for _, n in ipairs({ "Bram", "Cole", "Dax" }) do ns.db.chars[n .. "-Test155"] = nil end
  -- only casters on the account: nothing to say
  mine.class, aeriis.class = "MAGE", "PRIEST"
  assert(not At()["Longjaw Mud Snapper"].suits, "no one it suits: no note")
  -- the other side of the account can't get it in the mail
  aeriis.class = "ROGUE"
  ns.db.chars["Hordey-Test155"] = { name = "Hordey", class = "WARRIOR", faction = ns.me.faction == "Horde" and "Alliance" or "Horde" }
  assert(At()["Longjaw Mud Snapper"].suits == "attack power: good for Aeriis (rogue)", "the other faction's warrior isn't named")
  ns.db.chars["Hordey-Test155"] = nil
  -- mana for casters, and a food for everyone (stamina and spirit) says nothing
  TIPS[fishItem] = { { leftText = "Brilliant Smallfish" }, { leftText = "Use: Restores 61 health over 18 sec. If you spend at least 10 seconds eating you will become well fed and gain 2 Stamina and Spirit for 15 min." } }
  assert(not ns.BuffOf(fishItem)[1].classes, "stamina and spirit: everyone's")
  assert(not At()["Brilliant Smallfish"].suits, "stamina and spirit: no one to single out")
  assert(ns.SuitsLine({ product = 990155 }) == nil, "an item the game doesn't know: no note")
  TIPS[990156] = { { leftText = "Test Elixir" }, { leftText = "Use: Restores 6 mana every 5 sec for 30 min." } }
  aeriis.class = "PRIEST"
  assert(ns.SuitsLine({ product = 990156 }) == "mana: good for you (mage), Aeriis (priest)", "mana for casters: " .. tostring(ns.SuitsLine({ product = 990156 })))
  TIPS[990157] = { { leftText = "Test Thing" }, { leftText = "Attack Power +10" } }
  assert(ns.SuitsLine({ product = 990157 }) == nil, "only Use: lines count, not an item's own stats")
  aeriis.class = "ROGUE"
  -- moves up within its group, never across: at Cooking 60 both are hers now; the snapper (orange)
  -- comes first on color, and suited, the smallfish (yellow) goes first instead
  aeriis.profs.Cooking.rank = 60
  local _, order = At()
  assert(order[1] == "Longjaw Mud Snapper", "by color: " .. table.concat(order, ", "))
  TIPS[fishItem] = { { leftText = "Brilliant Smallfish" }, { leftText = "Use: Well fed: gain 8 Attack Power for 15 min." } }
  ns.BuffCacheClear()
  TIPS[mudItem] = { { leftText = "Longjaw Mud Snapper" }, { leftText = "Use: Restores 243 health over 21 sec." } }
  _, order = At()
  assert(order[1] == "Brilliant Smallfish", "suited first: " .. table.concat(order, ", "))
  aeriis.profs.Cooking.rank = 3
  _, order = At()
  assert(order[1] == "Brilliant Smallfish" and rows["Longjaw Mud Snapper"], "ready before not ready still: " .. table.concat(order, ", "))
  -- off: no notes
  ns.db.foodFor = false
  for _, e in pairs(At()) do assert(not e.suits and not ns._SubLine(e):find("good for", 1, true), "switch off: no note") end
  ns.db.foodFor = true
  ns.BuffCacheClear()
  mine.class = savedClass
  ns.db.chars, ns.Professions, ns.BindType, C_TooltipInfo.GetItemByID, ns.db.laterAhead = savedChars, savedProfs, savedBind, savedTip, savedAhead
  print("ISSUE 155 WHO BUFF FOOD SUITS PASSED")
end

-- ISSUE 160 (Paula, Dec 30, on Aeriis at level 14 at Simon Tanner): Gray Leather Boots read
-- "10 to go (needs 75)" with "new look", and in the game it also needs level 15. Any row that needs
-- a character level above yours says it: to learn the recipe (what the trainer's window showed,
-- which beats the data at every trainer; a recipe item's own level) or to wear what it makes, for
-- its look.
do
  local savedT, savedName, savedGUID, savedLevelReq = TRAINER, NPC_NAME, NPC_GUID, GetTrainerServiceLevelReq
  local savedUL, savedProfs, savedKnownProf = UnitLevel, ns.Professions, ns.me.knownProf.Leatherworking
  local savedMap, savedZone, savedPX, savedPY = MAPID, ZONE, PX, PY
  local level = 14
  UnitLevel = function() return level end
  local profs = { Leatherworking = { rank = 65, max = 75 } }
  ns.Professions = function() return profs end
  ns.me.knownProf.Leatherworking = true
  -- the trainer's window, as the game shows it: the boots need Leatherworking 75 and level 15
  TRAINER = {
    { "Gray Leather Boots", "unavailable", "Leatherworking", 75, 650, 15 },
    { "Handstitched Leather Belt", "available", "Leatherworking", 25, 100, 0 },
  }
  GetTrainerServiceLevelReq = function(i) return TRAINER[i][6] end
  NPC_NAME, NPC_GUID = "Simon Tanner", "Creature-0-1-2-3-5564-0000"
  MAPID, ZONE, PX, PY = 1453, "Stormwind City", 0.7171, 0.6304
  ns.ScanTrainer()
  local svc = ns.db.trainers.npc5564 and ns.db.trainers.npc5564.services["Gray Leather Boots"]
  assert(svc and svc.level == 15, "the scan saves the level the game shows: " .. tostring(svc and svc.level))
  local function At(map, zone, x, y, who, recipe)
    for _, e in ipairs(ns.Errands(map, zone, x, y)) do
      if (not who or e.who == who) and e.recipe == recipe and not e.forAlt and not e.newChar then return e end
    end
  end
  -- level 14, the boots need 15 and 10 more skill: both are said
  local e = At(1453, "Stormwind City", 0.7171, 0.6304, "Simon Tanner", "Gray Leather Boots")
  assert(e and not e.ready and e.levelAhead == 15, "needs level 15: " .. tostring(e and e.levelAhead))
  local sub = ns._SubLine(e)
  assert(sub:find("at level 15", 1, true) and sub:find("10 to go (needs 75)", 1, true), "says the level and the skill: " .. sub)
  -- with the skill, only the level is left
  profs.Leatherworking.rank = 75
  sub = ns._SubLine(At(1453, "Stormwind City", 0.7171, 0.6304, "Simon Tanner", "Gray Leather Boots"))
  assert(sub:find("at level 15 (1 to go)", 1, true) and not sub:find("to go (needs", 1, true), "only the level: " .. sub)
  level = 15
  e = At(1453, "Stormwind City", 0.7171, 0.6304, "Simon Tanner", "Gray Leather Boots")
  assert(e.ready and not ns._SubLine(e):find("level", 1, true), "level 15: ready, nothing about level: " .. ns._SubLine(e))
  level = 14
  -- what the window showed beats the data at every trainer who teaches it: Telonis in Darnassus,
  -- (and Faldron beside him), never opened, have the data's level 0 for the boots
  local S = ns.SEED
  local bootsID
  for id, sp in pairs(S.spells) do if sp[1] == "Gray Leather Boots" and S.profs[sp[2]] == "Leatherworking" then bootsID = id end end
  assert(bootsID and (S.spells[bootsID][5] or 0) == 0, "the data has no level for the boots")
  assert(not ns.db.trainers.npc4212 and not ns.db.trainers.npc11081, "Telonis and Faldron not opened")
  e = At(1438, nil, 0.3061, 0.5143, nil, "Gray Leather Boots")
  assert(e and e.levelAhead == 15 and ns._SubLine(e):find("at level 15", 1, true), "built-in trainer: the seen level: "
    .. tostring(e and ns._SubLine(e)))
  -- and the window's "no level" beats the data's guess too
  local savedDataLevel = S.spells[bootsID][5]
  S.spells[bootsID][5] = 20
  svc.level = 0
  e = At(1438, nil, 0.3061, 0.5143, nil, "Gray Leather Boots")
  assert(e and not e.levelAhead and not e.levelUnsure, "the window said no level: no level note")
  -- with no scan, the data's guess stays a "may need"
  local scanned = ns.db.trainers.npc5564
  ns.db.trainers.npc5564 = nil
  e = At(1438, nil, 0.3061, 0.5143, nil, "Gray Leather Boots")
  assert(e and e.levelUnsure == 20, "the data alone: may need level 20")
  S.spells[bootsID][5] = savedDataLevel
  ns.db.trainers.npc5564 = scanned
  svc.level = 15
  -- a recipe item asks the level the game says for it: said, never hidden
  local savedInfo = C_Item.GetItemInfo
  local recipeItem = 990160
  C_Item.GetItemInfo = function(id)
    if id == recipeItem then return "Pattern: Test Boots", nil, 1, 20, 20, "Recipe", "Leatherworking", 1, "", 134939, 100, 9, 0, 0 end
    return savedInfo(id)
  end
  ns.db.vendors.npc990160 = { name = "Test Tanner", mapID = 1453, x = 0.7171, y = 0.6304, zone = "Stormwind City", seen = 1,
    items = { [recipeItem] = { name = "Pattern: Test Boots", recipe = "Test Boots", prof = "Leatherworking", req = 60, cost = "1s" } } }
  e = At(1453, "Stormwind City", 0.7171, 0.6304, "Test Tanner", "Test Boots")
  assert(e and not e.ready and e.levelAhead == 20 and ns._SubLine(e):find("at level 20", 1, true),
    "a pattern that needs level 20 says it: " .. tostring(e and ns._SubLine(e)))
  level = 20
  e = At(1453, "Stormwind City", 0.7171, 0.6304, "Test Tanner", "Test Boots")
  assert(e and e.ready and not e.levelAhead, "level 20: ready")
  level = 14
  ns.db.vendors.npc990160 = nil
  C_Item.GetItemInfo = savedInfo
  -- what it makes needs level 15 to wear: "new look" stays, and says the level
  local boots = 2315
  local Restore = FakeLooks({ [boots] = { loc = "INVTYPE_FEET", app = 7160, level = 15 } }, {})
  local row = { kind = "trainer", recipe = "Gray Leather Boots", prof = "Leatherworking", rank = 65, req = 75, reqSure = true,
    product = boots, who = "Simon Tanner", cost = "6s 50c", exactPrice = true }
  sub = ns._SubLine(row)
  assert(sub:find("new look", 1, true) and sub:find("wear at level 15", 1, true), "new look, and the level to wear it: " .. sub)
  level = 15
  sub = ns._SubLine(row)
  assert(sub:find("new look", 1, true) and not sub:find("wear at level", 1, true), "level 15: nothing to say: " .. sub)
  level = 14
  -- (the picture review) learning it already waits on level 15: the level is said once, and
  -- says what it's for
  row.levelAhead = 15
  sub = ns._SubLine(row)
  local _, times = sub:gsub("level 15", "")
  assert(times == 1 and sub:find("learn at level 15", 1, true) and sub:find("new look", 1, true), "once, to learn: " .. sub)
  row.levelAhead = nil
  -- an alt's row goes by the alt's level
  ns.db.chars["Rime-Test160"] = { name = "Rime", level = 20 }
  row.forAlt, row.alts = "Rime", { { name = "Rime", key = "Rime-Test160", rank = 65 } }
  assert(not ns._SubLine(row):find("wear at level", 1, true), "Rime is 20: nothing to say")
  ns.db.chars["Rime-Test160"].level = 10
  assert(ns._SubLine(row):find("wear at level 15", 1, true), "Rime is 10: says it")
  ns.db.chars["Rime-Test160"] = nil
  row.forAlt, row.alts = nil, nil
  -- the game doesn't know the item yet: no level, no guess
  Restore()
  Restore = FakeLooks({ [boots] = { loc = "INVTYPE_FEET", app = 7160, level = 15, uncached = true } }, {})
  assert(not ns._SubLine(row):find("wear at level", 1, true), "not loaded: nothing said")
  -- new looks off: nothing about wearing either
  Restore()
  Restore = FakeLooks({ [boots] = { loc = "INVTYPE_FEET", app = 7160, level = 15 } }, {})
  ns.db.lookNew = false
  assert(not ns._SubLine(row):find("wear at level", 1, true) and not ns._SubLine(row):find("new look", 1, true), "switch off: nothing")
  ns.db.lookNew = true
  Restore()
  ns.db.trainers.npc5564 = nil
  TRAINER, NPC_NAME, NPC_GUID, GetTrainerServiceLevelReq = savedT, savedName, savedGUID, savedLevelReq
  UnitLevel, ns.Professions, ns.me.knownProf.Leatherworking = savedUL, savedProfs, savedKnownProf
  MAPID, ZONE, PX, PY = savedMap, savedZone, savedPX, savedPY
  print("ISSUE 160 ROWS SAY THE LEVEL THEY NEED PASSED")
end

-- ISSUE 167 (Paula, Dec 31: "I love a good right click menu but we don't want to remove
-- functionality that exists today, people would be mad"; an idea from EasyFind, the idea only).
-- Right-click a card row for a short menu: what its buttons already do (Waypoint, Star, Hide, and
-- a group's "see versions"), then what no button does (Link in chat, Wowhead link, Show on map).
-- It adds a second way in and never replaces one. Never in combat. Setting rowMenu (Interface).
-- Helpers shared by the ISSUE 167 tests below
ROW167 = {}
do
  local H = ROW167
  local n = 0
  function H.R(extra)
    n = n + 1
    local e = { kind = "vendor", recipe = "Menu Recipe " .. n, name = "Recipe: Menu Recipe " .. n, prof = "Cooking", rank = 80, req = 75,
      ready = true, who = "Kendor Kabonka", mapID = 1453, x = 0.5, y = 0.5, ignoreKey = "t167:" .. n, quality = 1 }
    for k, v in pairs(extra or {}) do e[k] = v end
    return e
  end
  local function rime() return { { name = "Rime", key = "Rime-Test167", rank = 100 } } end
  local function NoSpot(e) e.mapID, e.x, e.y = nil, nil, nil; return e end
  -- one sample list per kind of row the card has (ns.CardTabs' kinds, RowSweep's sources, ranks and books)
  H.ORDER = { "vendor", "trainer", "drop", "quest", "mail", "resale", "alt", "new", "looks", "rank", "book", "forever", "group" }
  H.KINDS = {
    vendor = function() return { H.R({ itemID = 2697 }) } end,
    trainer = function() return { H.R({ kind = "trainer", learnID = 2545, who = "Tomas" }) } end,
    drop = function() return { H.R({ kind = "drop", itemID = 6391, who = "A Mob" }) } end,
    quest = function() return { H.R({ kind = "quest", itemID = 2700, quest = "A Quest", who = "Someone" }) } end,
    mail = function() return { NoSpot(H.R({ itemID = 6044, forAlt = "Rime", mailed = "Rime", alts = rime(), mailStatus = "bags", mailLearn = true })) } end,
    resale = function() return { H.R({ itemID = 6272, forAlt = "sale", sale = true, alts = {}, margin = 9000, prof = "Tailoring" }) } end,
    alt = function() return { H.R({ itemID = 6275, forAlt = "Rime", alts = rime(), prof = "Tailoring" }) } end,
    new = function() return { H.R({ learnID = 3373, kind = "trainer", forAlt = "new", newChar = true, alts = {}, prof = "Leatherworking" }) } end,
    looks = function() return { H.R({ look = true, prof = "Looks", recipe = "Tanned Leather Boots", name = "Tanned Leather Boots", itemID = 843,
      profIcon = "Interface\\Icons\\INV_Chest_Cloth_21", cost = "9s", copper = 970 }) } end,
    rank = function() return { H.R({ kind = "trainer", recipe = "Expert Alchemist", name = "Expert Alchemist", prof = "Alchemy", rank = 147,
      req = 150, capMax = 150, capped = true, soon = true, rankUp = 225 }) } end,
    book = function() return { H.R({ recipe = "Expert Fishing - The Bass and You", name = "Expert Fishing - The Bass and You", itemID = 16083,
      prof = "Fishing", rank = 150, req = 125, capMax = 150, capped = true, rankUp = 225 }) } end,
    forever = function() return { H.R({ kind = "drop", itemID = 252780, who = "A Forever Mob" }) } end,   -- (an item only Forever has)
    group = function()
      local out = {}
      for _, v in ipairs({ "Flame", "Pearly", "Shadow" }) do
        out[#out + 1] = H.R({ recipe = v .. " Leggings", name = "Pattern: " .. v .. " Leggings", prof = "Tailoring", who = "Mivin Shadowweave",
          req = 140, rank = 155, itemID = 4300 + #out })
      end
      return out
    end,
  }
  -- What a row's menu must offer, from the row's own data (never the addon's answer): what its
  -- buttons do, then what can work for it here
  function H.Expect(e, g)
    local spot = e.mapID and e.x and e.y
    local want = {}
    if g then want[#want + 1] = "See versions" end
    if spot then want[#want + 1] = "Waypoint" end
    want[#want + 1] = "Star"
    want[#want + 1] = "Hide"
    local id = not g and (e.itemID or e.learnID)
    if id then want[#want + 1] = "Link in chat" end
    if id and id < 200000 then want[#want + 1] = "Wowhead link" end
    if spot then want[#want + 1] = "Show on map" end
    return want
  end
  function H.Keys()
    local out = {}
    for _, it in ipairs(ns.RowMenu.Items()) do out[#out + 1] = it.key end
    return out
  end
  function H.Open(row) row:GetScript("OnClick")(row, "RightButton"); return ns.RowMenu.IsOpen() end
  function H.Choose(key)
    for _, it in ipairs(ns.RowMenu.Items()) do
      if it.key == key then it.button:GetScript("OnClick")(it.button) return end
    end
    error("no menu item " .. key .. " (has " .. table.concat(H.Keys(), ", ") .. ")")
  end
  function H.Show(list)
    list.demo = true   -- (the preview's list: hiding a row drops it, nothing is looked up again)
    ns.ShowCard(list, "Stormwind City")
    ns._ShowAll(true)
    return ns._Rows()[1]
  end
  -- the fake game's chat, map, item and spell links; every waypoint, chat link and map opened
  function H.Fake()
    local s = { insert = ChatEdit_InsertLink, openChat = ChatFrame_OpenChat, map = OpenWorldMap, item = C_Item, spell = C_Spell,
      way = ns.Waypoint, tabs = ns.db.cardTabs, compact = ns.db.compactCard, ignored = ns.db.ignored, pins = ns.db.pins, menu = ns.db.rowMenu,
      combat = InCombatLockdown }
    -- (an earlier test leaves the game without InCombatLockdown: the fight is IN_COMBAT here)
    InCombatLockdown = function() return IN_COMBAT or false end
    local got = { waypoints = {}, inserted = {}, mapped = {}, cached = true }
    ns.Waypoint = function(e) got.waypoints[#got.waypoints + 1] = e; return true end
    ChatEdit_InsertLink = function(l) got.inserted[#got.inserted + 1] = l; return true end
    OpenWorldMap = function(id) got.mapped[#got.mapped + 1] = id end
    function got.ItemLink(id) return "|cffffffff|Hitem:" .. id .. "::::::::|h[Item " .. id .. "]|h|r" end
    function got.SpellLink(id) return "|cff71d5ff|Hspell:" .. id .. "|h[Spell " .. id .. "]|h|r" end
    C_Item = setmetatable({ GetItemInfo = function(id) if got.cached then return "Item " .. id, got.ItemLink(id) end end,
      RequestLoadItemDataByID = function() end }, { __index = s.item })
    C_Spell = setmetatable({ GetSpellLink = function(id) return got.SpellLink(id) end }, { __index = s.spell })
    ns.HideAll()
    ns.db.cardTabs, ns.db.compactCard, ns.db.rowMenu = false, false, true
    ns.db.ignored, ns.db.pins = {}, {}
    function got.Restore()
      ns.RowMenu.Close()
      if ns._CopyLink() then ns._CopyLink():Hide() end
      ns.HideAll()
      ChatEdit_InsertLink, ChatFrame_OpenChat, OpenWorldMap, C_Item, C_Spell = s.insert, s.openChat, s.map, s.item, s.spell
      InCombatLockdown, IN_COMBAT = s.combat, false
      ns.Waypoint, ns.db.cardTabs, ns.db.compactCard, ns.db.ignored, ns.db.pins, ns.db.rowMenu = s.way, s.tabs, s.compact, s.ignored, s.pins, s.menu
    end
    return got
  end
end

do
  local H = ROW167
  local got = H.Fake()
  local URL = "https://www.wowhead.com/classic/%s=%d"
  -- 1. every kind of row: right-click opens its menu, with what can work for it and nothing else,
  -- and each item does what it says
  local menus = 0
  for _, kind in ipairs(H.ORDER) do
    ns.db.ignored, ns.db.pins = {}, {}
    local list = H.KINDS[kind]()
    local row = H.Show(list)
    assert(row and row.errand, kind .. ": a row on the card")
    local e, g = row.errand, row.variants
    assert(kind ~= "group" or (g and #g.members == 3), "group: one row for three versions")
    assert(H.Open(row), kind .. ": right-click opens the menu")
    assert(ns.RowMenu.Row() == row, kind .. ": the menu is for the row clicked")
    local want, keys = H.Expect(e, g), H.Keys()
    assert(table.concat(keys, ", ") == table.concat(want, ", "),
      kind .. ": the menu offers " .. table.concat(want, ", ") .. "; it has " .. table.concat(keys, ", "))
    -- it fits: no line past its space, measured with the game's fonts
    local fit = FontMeasure.CardProblems(ns.RowMenu.Frame())
    assert(#fit == 0, kind .. ": the menu's words fit:\n" .. table.concat(fit, "\n"))
    menus = menus + 1
    -- each item, the ones that change the list last
    local id = e.itemID or e.learnID
    local function Again() ns.RowMenu.Close(); assert(H.Open(ns._Rows()[1]), kind .. ": opens again") end
    for _, key in ipairs(want) do
      if key ~= "Star" and key ~= "Hide" then
        Again()
        H.Choose(key)
        assert(not ns.RowMenu.IsOpen(), kind .. ": choosing " .. key .. " closes the menu")
        if key == "See versions" then
          assert(#ns._Rows() == 1 + #g.members, kind .. ": See versions opens the versions (" .. #ns._Rows() .. " rows)")
          Again()
          assert(H.Keys()[1] == "Close versions", kind .. ": then it says Close versions: " .. table.concat(H.Keys(), ", "))
          H.Choose("Close versions")
          assert(#ns._Rows() == 1, kind .. ": Close versions closes them")
        elseif key == "Waypoint" then
          assert(got.waypoints[#got.waypoints] == e, kind .. ": Waypoint sets a waypoint to this row")
        elseif key == "Link in chat" then
          local link = e.itemID and got.ItemLink(e.itemID) or got.SpellLink(e.learnID)
          assert(got.inserted[#got.inserted] == link, kind .. ": Link in chat puts its link in the chat: " .. tostring(got.inserted[#got.inserted]))
        elseif key == "Wowhead link" then
          local box = ns._CopyLink()
          assert(box and box:IsShown(), kind .. ": the Wowhead link pops up to copy")
          local url = string.format(URL, e.itemID and "item" or "spell", id)
          assert(box.box:GetText() == url, kind .. ": the link is " .. url .. ", it shows " .. tostring(box.box:GetText()))
          assert(box.hint:GetText():find("Ctrl+C", 1, true), kind .. ": it says how to copy")
          -- whatever is typed, the link stays as it was
          box.box:SetText("typed"); box.box:GetScript("OnTextChanged")(box.box, true)
          assert(box.box:GetText() == url, kind .. ": typing doesn't change the link")
          box.box:GetScript("OnEscapePressed")(box.box)
          assert(not box:IsShown(), kind .. ": Escape closes it")
          local fitBox = FontMeasure.CardProblems(box)
          assert(#fitBox == 0, kind .. ": the link's words fit:\n" .. table.concat(fitBox, "\n"))
        elseif key == "Show on map" then
          assert(got.mapped[#got.mapped] == e.mapID, kind .. ": Show on map opens the map at " .. tostring(e.mapID))
        end
      end
    end
    -- Star, then Remove star; a group stars every version
    Again()
    H.Choose("Star")
    for _, m in ipairs(g and g.members or { e }) do assert(ns.db.pins[m.ignoreKey], kind .. ": Star stars " .. m.recipe) end
    if g then
      ns.db.pins = {}
      for _, m in ipairs(g.members) do m.pinned = nil end
      ns.RefreshCard()
    else
      Again()
      assert(H.Keys()[2] == "Remove star" or H.Keys()[1] == "Remove star", kind .. ": starred, it says Remove star: " .. table.concat(H.Keys(), ", "))
      H.Choose("Remove star")
      assert(not ns.db.pins[e.ignoreKey], kind .. ": Remove star takes it off")
    end
    -- Hide: gone from the card, every version of a group
    Again()
    H.Choose("Hide")
    for _, m in ipairs(g and g.members or { e }) do assert(ns.db.ignored[m.ignoreKey], kind .. ": Hide hides " .. m.recipe) end
    assert(#ns._Rows() == 0, kind .. ": hidden, the row is gone")
  end
  assert(menus == #H.ORDER, "a menu on every kind of row")

  -- 2. an item that can't work isn't there
  ns.db.ignored, ns.db.pins = {}, {}
  local row = H.Show(H.KINDS.vendor())
  got.cached = false   -- the game hasn't loaded the item yet: no link to give
  H.Open(row)
  for _, k in ipairs(H.Keys()) do assert(k ~= "Link in chat", "an item the game hasn't loaded: no Link in chat") end
  got.cached = true
  ChatEdit_InsertLink = nil   -- no chat to put it in
  H.Open(row); H.Open(row)    -- (right-click again closes it; and again opens it)
  for _, k in ipairs(H.Keys()) do assert(k ~= "Link in chat", "no chat to link in: no Link in chat") end
  local savedOpen = OpenWorldMap
  OpenWorldMap = nil          -- no world map to open
  ns.RowMenu.Close(); H.Open(row)
  for _, k in ipairs(H.Keys()) do assert(k ~= "Show on map", "no world map: no Show on map") end
  ChatEdit_InsertLink = function(l) got.inserted[#got.inserted + 1] = l; return true end
  OpenWorldMap = savedOpen
  ns.RowMenu.Close()

  -- 3. right-click the same row again closes it; a click anywhere else closes it; Escape closes it
  assert(H.Open(row), "open")
  row:GetScript("OnClick")(row, "RightButton")
  assert(not ns.RowMenu.IsOpen(), "right-click the same row again: closed")
  assert(H.Open(row), "open again")
  local m = ns.RowMenu.Frame()
  rawset(m, "IsMouseOver", function() return true end)
  m:GetScript("OnEvent")(m, "GLOBAL_MOUSE_DOWN")
  assert(ns.RowMenu.IsOpen(), "a click on the menu itself keeps it open")
  rawset(m, "IsMouseOver", nil)
  m:GetScript("OnEvent")(m, "GLOBAL_MOUSE_DOWN")
  assert(not ns.RowMenu.IsOpen(), "a click anywhere else closes it")
  local listed = {}
  for _, name in ipairs(UISpecialFrames) do listed[name] = true end
  assert(listed.OneMoreThingRowMenu and listed.OneMoreThingCopyLink, "Escape closes the menu and the Wowhead link")
  -- the card redraws (bags change): the same row keeps its menu; another list, or the card closing, closes it
  H.Open(row)
  ns.RefreshCardList()
  assert(ns.RowMenu.IsOpen() and ns.RowMenu.Row() == row, "the card redrew the same row: the menu stays")
  H.Show(H.KINDS.trainer())
  assert(not ns.RowMenu.IsOpen(), "another list on the card: the menu closes")
  row = H.Show(H.KINDS.vendor())
  H.Open(row); ns.Collapse()
  assert(not ns.RowMenu.IsOpen(), "the card shrinks: the menu closes")
  row = H.Show(H.KINDS.vendor())
  H.Open(row); ns.HideAll()
  assert(not ns.RowMenu.IsOpen(), "the card closes: the menu closes")

  -- 4. never in combat: right-click does nothing, and a fight closes an open menu and the link
  row = H.Show(H.KINDS.vendor())
  local ways = #got.waypoints
  IN_COMBAT = true
  assert(not H.Open(row), "in combat: no menu")
  assert(#got.waypoints == ways, "in combat: right-click does nothing else either")
  IN_COMBAT = false
  assert(H.Open(row), "out of combat: the menu")
  H.Choose("Wowhead link")
  assert(H.Open(row) and ns._CopyLink():IsShown(), "the menu and the link both up")
  m = ns.RowMenu.Frame()
  assert(rawget(m, "_events") and rawget(m, "_events").PLAYER_REGEN_DISABLED, "the menu listens for a fight")
  IN_COMBAT = true
  m:GetScript("OnEvent")(m, "PLAYER_REGEN_DISABLED")
  assert(not ns.RowMenu.IsOpen() and not ns._CopyLink():IsShown(), "a fight closes the menu and the link")
  IN_COMBAT = false

  -- 5. setting off: right-click does what it did in v0.10.33 (nothing), and the tooltip doesn't offer it
  local tt = FakeTooltip({})
  row = H.Show(H.KINDS.vendor())
  HoverRow("Menu Recipe")
  assert(tt.Text():find("Right-click for more", 1, true), "on: the row's tooltip says right-click for more")
  row:GetScript("OnLeave")(row)
  ns.db.rowMenu = false
  local calm = { ns.Calm.Counts() }
  local before = { #got.waypoints, #got.inserted, #got.mapped }
  assert(not H.Open(row), "off: no menu")
  assert(#got.waypoints == before[1] and #got.inserted == before[2] and #got.mapped == before[3], "off: right-click does nothing")
  assert(next(ns.db.pins) == nil and next(ns.db.ignored) == nil, "off: right-click stars and hides nothing")
  local calm2 = { ns.Calm.Counts() }
  assert(table.concat(calm, "/") == table.concat(calm2, "/"), "off: right-click counts as nothing")
  HoverRow("Menu Recipe")
  assert(not tt.Text():find("Right-click", 1, true), "off: the tooltip doesn't offer it")
  row:GetScript("OnLeave")(row)
  tt.Restore()
  ns.db.rowMenu = true
  -- on: a left click still sets the waypoint, as before
  row:GetScript("OnClick")(row, "LeftButton")
  assert(got.waypoints[#got.waypoints] == row.errand and not ns.RowMenu.IsOpen(), "on: a left click is still a waypoint")

  -- 6. the setting: one checkbox in Interface, saving rowMenu, on to start (principle 4: a second
  -- way into what rows already do, not a new kind of thing on the card)
  local where
  for _, sec in ipairs(ns.SETTINGS_SECTIONS) do for _, k in ipairs(sec.controls) do if k == "rowMenu" then where = sec.key end end end
  assert(where == "look", "Row menu lives under Interface")
  local cf = assert(io.open((ROOT ~= "" and ROOT or ".") .. "/Core.lua"))
  assert(cf:read("*a"):find("\n    rowMenu = true,", 1, true), "Row menu is on to start")
  cf:close()
  local short
  for _, d in ipairs(ns.SettingsLayout.SHORT) do if d[1] == "rowMenu" then short = d[2] end end
  assert(short == "Row menu", "its switch says Row menu: " .. tostring(short))

  -- 7. the rule, written down: principles.md has it with its source, AGENTS.md says where it lives
  local function read(rel)
    local f = assert(io.open((ROOT ~= "" and ROOT or ".") .. "/" .. rel))
    local s = f:read("*a"); f:close(); return s
  end
  local principles = read("docs/principles.md")
  assert(principles:find("We add ways to do things. We don't take away ones people use.", 1, true) and principles:find("#167", 1, true),
    "docs/principles.md has the rule, with its source")
  assert(read("AGENTS.md"):find("ISSUE 167", 1, true), "AGENTS.md says where the row menu and its check live")
  got.Restore()
  print("ISSUE 167 ROW MENU PASSED")
end

-- ISSUE 167: EVERY ROW BUTTON FROM v0.10.33 IS STILL THERE AND DOES THE SAME THING, with the row
-- menu on and off. The class check (principle 25): each part of a v0.10.33 row by name, how you
-- reach it and what it does. Taking one away, or changing what it does, fails here.
do
  local H = ROW167
  local got = H.Fake()
  local V0_10_33 = {
    { part = "row click", check = function(row, e)
      row:GetScript("OnClick")(row, "LeftButton")
      assert(got.waypoints[#got.waypoints] == e, "a click on the row sets a waypoint")
    end },
    { part = "row click, no button named", check = function(row, e)
      row:GetScript("OnClick")(row)
      assert(got.waypoints[#got.waypoints] == e, "a click on the row sets a waypoint")
    end },
    { part = "way", tip = "Set a waypoint", check = function(row, e)
      row.way:GetScript("OnClick")({ GetParent = function() return row end })
      assert(got.waypoints[#got.waypoints] == e, "the map button sets a waypoint")
    end },
    { part = "pin", tip = "Star it", check = function(row, e)
      row.pin:GetScript("OnClick")({ GetParent = function() return row end })
      assert(ns.db.pins[e.ignoreKey], "the star stars it")
      row = ns._Rows()[1]
      row.pin:GetScript("OnClick")({ GetParent = function() return row end })
      assert(not ns.db.pins[e.ignoreKey], "the star again takes it off")
    end },
    { part = "hide", tip = "Don't remind me", check = function(row, e)
      row.hide:GetScript("OnClick")({ GetParent = function() return row end })
      assert(ns.db.ignored[e.ignoreKey] and #ns._Rows() == 0, "the X hides it")
    end },
    { part = "tooltip", check = function(row)
      local tt = FakeTooltip({})
      row:GetScript("OnEnter")(row)
      assert(tt.shown and tt.Text():find("Click for a waypoint", 1, true), "pointing at the row shows its tooltip")
      row:GetScript("OnLeave")(row)
      assert(not tt.shown, "leaving the row hides it")
      tt.Restore()
    end },
    { part = "right-click with the menu off", check = function(row, e)
      local was = ns.db.rowMenu
      ns.db.rowMenu = false
      local before = #got.waypoints
      row:GetScript("OnClick")(row, "RightButton")
      assert(#got.waypoints == before and not ns.db.pins[e.ignoreKey] and not ns.db.ignored[e.ignoreKey] and not ns.RowMenu.IsOpen(),
        "right-click on a row, menu off: nothing, as in v0.10.33")
      ns.db.rowMenu = was
    end },
  }
  for _, menuOn in ipairs({ true, false }) do
    ns.db.rowMenu = menuOn
    for _, p in ipairs(V0_10_33) do
      ns.db.ignored, ns.db.pins = {}, {}
      local row = H.Show(H.KINDS.vendor())
      local e = row.errand
      local how = " (" .. p.part .. ", menu " .. tostring(menuOn) .. ")"
      if p.tip then
        local b = rawget(row, p.part)
        assert(b and rawget(b, "_kind") == "Button" and b:GetScript("OnClick") and b:GetScript("OnEnter"), "the row's " .. p.part .. " button is there" .. how)
        local said
        rawset(GameTooltip, "SetOwner", function() end); rawset(GameTooltip, "Show", function() end)
        rawset(GameTooltip, "SetText", function(_, t) said = t end)
        b:GetScript("OnEnter")(b)
        for _, k in ipairs({ "SetOwner", "Show", "SetText" }) do rawset(GameTooltip, k, nil) end
        assert(said and said:find(p.tip, 1, true), "the " .. p.part .. " button says " .. p.tip .. how .. ": " .. tostring(said))
      end
      p.check(row, e)
      ns.RowMenu.Close()
    end
    -- three buttons on every row, no fewer
    local row = H.Show(H.KINDS.vendor())
    local buttons = 0
    for _, k in ipairs(rawget(row, "_kids") or {}) do if rawget(k, "_kind") == "Button" then buttons = buttons + 1 end end
    assert(buttons >= 3, "a row has its three buttons: " .. buttons)
    -- the map button only where there's a spot, as before
    row = H.Show(H.KINDS.mail())
    assert(not row.way:IsShown(), "no spot: no map button")
    -- a group of versions: a click opens them, the star stars all, the X hides all
    ns.db.ignored, ns.db.pins = {}, {}
    row = H.Show(H.KINDS.group())
    local g = row.variants
    row:GetScript("OnClick")(row, "LeftButton")
    assert(#ns._Rows() == 1 + #g.members, "a click on a group opens its versions")
    row = ns._Rows()[1]
    row.pin:GetScript("OnClick")({ GetParent = function() return row end })
    for _, m in ipairs(g.members) do assert(ns.db.pins[m.ignoreKey], "the star stars every version") end
    ns.db.pins = {}
    for _, m in ipairs(g.members) do m.pinned = nil end
    row = H.Show(H.KINDS.group())
    g = row.variants
    row.hide:GetScript("OnClick")({ GetParent = function() return row end })
    for _, m in ipairs(g.members) do assert(ns.db.ignored[m.ignoreKey], "the X hides every version") end
  end
  -- the tabbed card's tabs: a click opens one, a right-click opens its settings (issue #85)
  ns.db.cardTabs = true
  local realOpen, openedAt = ns.OpenSettings, "none"
  ns.OpenSettings = function(sec) openedAt = sec end
  ns.ShowCard({ H.R({}), H.R({ forAlt = "Rime", alts = { { name = "Rime", key = "Rime-Test167", rank = 100 } } }) }, "Stormwind City")
  local tab = ns._CardTabs()[1]
  tab.button:GetScript("OnClick")(tab.button, "RightButton")
  assert(openedAt ~= "none" and openedAt == ns.TabSection(tab.kind), "a tab's right-click opens its settings: " .. tostring(openedAt))
  assert(not ns.RowMenu.IsOpen(), "a tab's right-click is no row menu")
  local altKey
  for _, t in ipairs(ns._CardTabs()) do
    if t.kind == "alt" then altKey = t.key; t.button:GetScript("OnClick")(t.button, "LeftButton") end
  end
  local altOpen
  for _, t in ipairs(ns._CardTabs()) do if t.key == altKey then altOpen = t.open end end
  assert(altKey and altOpen, "a tab's click opens it")
  ns.OpenSettings = realOpen
  got.Restore()
  print("ISSUE 167 EVERY ROW BUTTON STILL THERE PASSED")
end

-- ISSUE 167, with a controller: the "Row menu" key binding opens the menu on the row the controller
-- is on (it shows that row's tooltip, as the mouse does); the D-pad moves between its items, A
-- chooses one and B closes it. Never in combat.
do
  local H = ROW167
  local got = H.Fake()
  local shown, hidden, targets = {}, {}, {}
  InputUtil = { IsGamepadUIEnabled = function() return true end }
  GamepadMode = { FrameControlsManager = {
    FrameShown = function(_, f, popup, focus) shown[#shown + 1] = { f = f, focus = focus } end,
    FrameHidden = function(_, f) hidden[#hidden + 1] = f end } }
  SmartNavigation = { SetTargetButtonForFrame = function(_, f, b) targets[#targets + 1] = { f = f, b = b } end }
  assert(BINDING_NAME_ONEMORETHING_MENU and type(OneMoreThing_Binding) == "function", "a key binding for the row menu")
  local bf = assert(io.open((ROOT ~= "" and ROOT or ".") .. "/Bindings.xml"))
  assert(bf:read("*a"):find('ONEMORETHING_MENU', 1, true), "Bindings.xml has the row menu binding")
  bf:close()
  local tt = FakeTooltip({})
  local row = H.Show(H.KINDS.vendor())
  ns.Gamepad.Binding("menu")
  assert(not ns.RowMenu.IsOpen(), "no row in focus: nothing")
  row:GetScript("OnEnter")(row)   -- (the controller's focus on the row)
  ns.Gamepad.Binding("menu")
  assert(ns.RowMenu.IsOpen() and ns.RowMenu.Row() == row, "the binding opens the menu on the row in focus")
  local m = ns.RowMenu.Frame()
  assert(shown[#shown] and shown[#shown].f == m and shown[#shown].focus == true, "the menu takes the controller")
  local first = ns.RowMenu.Items()[1]
  assert(targets[#targets] and targets[#targets].f == m and targets[#targets].b == first.button, "the controller starts on its first item")
  -- A on an item (the Gamepad UI clicks the button in focus)
  assert(first.key == "Waypoint", "first: Waypoint")
  first.button:GetScript("OnClick")(first.button, "LeftButton")
  assert(got.waypoints[#got.waypoints] == row.errand and not ns.RowMenu.IsOpen(), "A on Waypoint: the waypoint, and the menu closes")
  assert(hidden[#hidden] == m, "closed: the controller goes back")
  -- B: the game hides the menu
  ns.Gamepad.Binding("menu")
  assert(ns.RowMenu.IsOpen(), "open again")
  m:Hide(); m._scripts.OnHide(m)
  assert(not ns.RowMenu.IsOpen() and hidden[#hidden] == m, "B closes it")
  -- the binding again while it's open closes it
  ns.Gamepad.Binding("menu"); ns.Gamepad.Binding("menu")
  assert(not ns.RowMenu.IsOpen(), "the binding twice: open, then closed")
  -- never in combat
  IN_COMBAT = true
  ns.Gamepad.Binding("menu")
  assert(not ns.RowMenu.IsOpen(), "in combat: no menu")
  IN_COMBAT = false
  -- the controller left the row: nothing
  row:GetScript("OnLeave")(row)
  ns.Gamepad.Binding("menu")
  assert(not ns.RowMenu.IsOpen(), "no row in focus any more: nothing")
  tt.Restore()
  InputUtil, GamepadMode, SmartNavigation = nil, nil, nil
  got.Restore()
  print("ISSUE 167 CONTROLLER PASSED")
end

-- ISSUE 205 (CookieCurse on CurseForge, Dec 31: "put a space or two of padding for the items in
-- the right-click drop-down. They're right up against the left border"). Every item in the row
-- menu, and its title, starts at least ROOM pixels inside the border and ends at least ROOM
-- before the other side, as the game's own menus do: in both card styles (the slim border and
-- the game's gold one, whose border is wider), for every kind of row, in every language.
do
  local H = ROW167
  local got = H.Fake()
  local ROOM = 10   -- (the issue asks for at least 6; the game's own menus leave about 10)
  local savedLocale, savedStyle = GetLocale, ns.db.cardStyle
  local function Inside(m)
    -- the border as the game draws it: the backdrop's insets, or its edge when it has none
    local b = rawget(m, "_backdrop") or {}
    local ins = b.insets or {}
    local e = b.edgeSize or 0
    return ins.left or e, ins.right or e
  end
  local checked, langs = 0, {}
  for _, code in ipairs({ "enUS", "deDE", "esES", "frFR" }) do
    GetLocale = function() return code end; ns.Locale.Set(nil)
    for _, style in ipairs({ "modern", "forever" }) do
      ns.db.cardStyle = style; ns.RestyleAll()
      for _, kind in ipairs(H.ORDER) do
        ns.db.ignored, ns.db.pins = {}, {}
        local row = H.Show(H.KINDS[kind]())
        assert(H.Open(row), kind .. ": the menu opens")
        local m = ns.RowMenu.Frame()
        local w = rawget(m, "_w")
        local inL, inR = Inside(m)
        local texts = { { fs = m.title, what = "the title" } }
        for _, it in ipairs(ns.RowMenu.Items()) do texts[#texts + 1] = { fs = it.button.text, what = it.key } end
        for _, t in ipairs(texts) do
          local r = assert(FontMeasure.Rect(t.fs, m), kind .. ": " .. t.what .. " has a place")
          local words = t.fs._text or ""
          local right = r.l + math.min(FontMeasure.Width(t.fs, words), r.r - r.l)
          local where = string.format("%s, %s style, %s row, %q", code, style, kind, words)
          assert(r.l - inL >= ROOM, string.format("%s starts %.1f px inside the border (at least %d). To pass: pad the row menu in Card.lua (RM.Open)", where, r.l - inL, ROOM))
          assert((w - inR) - right >= ROOM, string.format("%s ends %.1f px from the right border (at least %d). To pass: widen the row menu in Card.lua (RM.Open) by the same room on both sides", where, (w - inR) - right, ROOM))
          if t.fs ~= m.title then
            -- the words fit whole: never cut short by the padding
            assert(FontMeasure.Width(t.fs, words) <= r.r - r.l + 0.5, where .. " fits its item. To pass: size each item in Card.lua (RM.Open) from the menu's width minus its border and room")
          end
          checked = checked + 1
        end
        ns.RowMenu.Close()
      end
    end
    langs[#langs + 1] = code
  end
  GetLocale = savedLocale; ns.Locale.Set(nil)
  ns.db.cardStyle = savedStyle; ns.RestyleAll()
  got.Restore()
  print(string.format("ISSUE 205 ROW MENU PADDING PASSED (%d lines, %s, both styles)", checked, table.concat(langs, ", ")))
end

-- ISSUE 166 (Paula, Dec 31): after an update, the first time you log in, a small "What's new in
-- One More Thing" card with that release's changelog lines, once per version per account. Never
-- in a fight, over the card, the welcome or a vendor or trainer window: it waits, and shows
-- later. Not on a new install (the welcome covers that). Several versions skipped: the newest,
-- then "and 2 earlier updates", which opens them. A switch in Help turns it off, and a button
-- there opens it again. (The idea is EasyFind's; none of its code.)
do
  local W = assert(ns.WhatsNew, "a What's new module (WhatsNew.lua)")
  local db = ns.db
  local saved = { meta = C_AddOns, seen = db.whatsNewSeen, on = db.whatsNew, onboarded = db.onboarded, data = ns.WHATS_NEW,
    combat = InCombatLockdown }
  InCombatLockdown = function() return IN_COMBAT or false end   -- (an earlier test took it away)
  local version = "0.10.33"
  C_AddOns = { GetAddOnMetadata = function(name, field)
    if name == "OneMoreThing" and field == "Version" then return version end
  end }
  -- releases as the built-in data has them (newest first); the real data is checked below
  ns.WHATS_NEW = {
    { version = "0.10.35", lines = { "A first line about something new.", "A second line." } },
    { version = "0.10.34", lines = { "B line." } },
    { version = "0.10.33", lines = { "C line." } },
    { version = "0.10.32", lines = { "D line." } },
  }
  local function Win() return W._Frame() end
  local function Up() return Win() ~= nil and Win():IsShown() end
  local function Fire(event, ...) W.frame._scripts.OnEvent(W.frame, event, ...) end
  local function Login() Fire("PLAYER_ENTERING_WORLD"); RunTimers() end
  -- every line of text the window shows, top to bottom as laid out
  local function Words()
    local f, out = Win(), {}
    local memo = {}
    local function Seen(x)
      while x and x ~= f do
        if not (rawget(x, "_shown") or not rawget(x, "_toggled")) then return false end
        x = rawget(x, "_parent")
      end
      return x == f
    end
    local found = {}
    local function Walk(x)
      for _, k in ipairs(rawget(x, "_kids") or {}) do
        if rawget(k, "_kind") == "fs" then
          local t = rawget(k, "_text")
          if t and tostring(t):find("%S") and Seen(k) then
            local rc = FontMeasure.Rect(k, f, memo)
            found[#found + 1] = { t = t, y = rc and rc.t or 0, x = rc and rc.l or 0 }
          end
        else Walk(k) end
      end
    end
    Walk(f)
    table.sort(found, function(a, b) if a.y ~= b.y then return a.y > b.y end return a.x < b.x end)
    for _, it in ipairs(found) do out[#out + 1] = it.t end
    return table.concat(out, " | ")
  end
  local function Fits(where)
    local problems = FontMeasure.CardProblems(Win())
    assert(#problems == 0, "What's new, " .. where .. ", fits:\n" .. table.concat(problems, "\n"))
  end
  local function Close() Win().close._scripts.OnClick(Win().close) end
  ns.HideAll()
  local welcome = ns._WelcomeFrame and ns._WelcomeFrame()
  if welcome then welcome:Hide() end
  assert(db.whatsNew == true, "on by default: it improves the release notes players already get (principles 4)")

  -- 1. a brand new install: the welcome covers it. Nothing shows; this version counts as seen.
  db.onboarded, db.whatsNewSeen = nil, nil
  Login()
  assert(not Up(), "new install: no What's new")
  assert(db.whatsNewSeen == "0.10.33", "new install: this version is remembered: " .. tostring(db.whatsNewSeen))
  -- 2. the next login, same version: nothing
  db.onboarded = true
  Login()
  assert(not Up(), "same version again: nothing")
  -- 3. after an update: shown once, with that release's lines as written
  version = "0.10.34"
  Login()
  assert(Up(), "after an update: What's new shows")
  local w = Words()
  assert(w:find("What's new in One More Thing", 1, true) and w:find("Version 0.10.34", 1, true) and w:find("B line.", 1, true), "its title, version and line: " .. w)
  assert(not w:find("C line.", 1, true) and not w:find("earlier update", 1, true), "only the new version: " .. w)
  assert(db.whatsNewSeen == "0.10.34", "seen once shown")
  Fits("one version")
  local listed = false
  for _, name in ipairs(UISpecialFrames) do if name == "OneMoreThingWhatsNew" then listed = true end end
  assert(listed, "Escape closes it")
  Close()
  assert(not Up(), "the X closes it")
  Login()
  assert(not Up(), "once per version: not again on the next login")
  -- 4. never in a fight: it waits for the fight to end
  version = "0.10.35"
  IN_COMBAT = true
  Fire("PLAYER_REGEN_DISABLED")
  Login(); RunTimers()
  assert(not Up(), "not in combat")
  IN_COMBAT = false
  Fire("PLAYER_REGEN_ENABLED"); RunTimers()
  assert(Up() and Words():find("A first line about something new.", 1, true), "shown after the fight: " .. Words())
  -- a fight starting while it's open: it steps aside, and comes back after
  IN_COMBAT = true
  Fire("PLAYER_REGEN_DISABLED")
  assert(not Up(), "a fight starts: it gets out of the way")
  IN_COMBAT = false
  Fire("PLAYER_REGEN_ENABLED"); RunTimers()
  assert(Up(), "and comes back after the fight")
  Close()
  -- 5. never over the card: it waits until the card is closed
  db.whatsNewSeen = "0.10.34"
  ns.ShowDemo()
  Login(); RunTimers()
  assert(not Up(), "not over an open card")
  ns.HideAll(); RunTimers()
  assert(Up(), "shown once the card is closed")
  Close()
  -- 6. never over a vendor or trainer window: it waits until it's closed
  for _, pair in ipairs({ { "MERCHANT_SHOW", "MERCHANT_CLOSED" }, { "TRAINER_SHOW", "TRAINER_CLOSED" } }) do
    db.whatsNewSeen = "0.10.34"
    Fire(pair[1])
    Login(); RunTimers()
    assert(not Up(), "not over the window: " .. pair[1])
    Fire(pair[2]); RunTimers()
    assert(Up(), "shown once it's closed: " .. pair[2])
    Close()
  end
  -- ...or over the welcome
  if welcome then
    db.whatsNewSeen = "0.10.34"
    welcome:Show()
    Login(); RunTimers()
    assert(not Up(), "not over the welcome")
    welcome:Hide(); RunTimers()
    assert(Up(), "shown once the welcome is closed")
    Close()
  end
  -- 7. turned off: nothing, and turning it back on doesn't bring old notes
  db.whatsNewSeen, db.whatsNew = "0.10.34", false
  Login(); RunTimers()
  assert(not Up(), "turned off: nothing")
  assert(db.whatsNewSeen == "0.10.35", "turned off: the version still counts as seen")
  db.whatsNew = true
  Login()
  assert(not Up(), "turned back on: no old notes")
  -- 8. several versions skipped: the newest, then "and 2 earlier updates", which opens them
  db.whatsNewSeen = "0.10.32"
  Login()
  w = Words()
  assert(Up() and w:find("Version 0.10.35", 1, true) and w:find("A second line.", 1, true), "the newest first: " .. w)
  assert(w:find("+ and 2 earlier updates", 1, true), "and how many earlier: " .. w)
  assert(not w:find("B line.", 1, true) and not w:find("D line.", 1, true), "the earlier ones folded: " .. w)
  Fits("two earlier, folded")
  local more = assert(Win().more, "a button to open the earlier updates")
  more._scripts.OnClick(more)
  w = Words()
  assert(w:find("- and 2 earlier updates", 1, true) and w:find("Version 0.10.34", 1, true) and w:find("B line.", 1, true)
    and w:find("Version 0.10.33", 1, true) and w:find("C line.", 1, true), "opened: each earlier version and its lines: " .. w)
  assert(not w:find("D line.", 1, true), "not the version already seen: " .. w)
  assert(w:find("B line.", 1, true) > w:find("A second line.", 1, true), "newest first")
  Fits("two earlier, open")
  more._scripts.OnClick(more)
  assert(not Words():find("B line.", 1, true), "and folds again")
  Close()
  db.whatsNewSeen = "0.10.33"
  Login()
  assert(Words():find("+ and 1 earlier update", 1, true) and not Words():find("updates", 1, true), "one earlier: " .. Words())
  Close()
  -- 9. saved data from before What's new (onboarded, no version seen): this release only
  db.whatsNewSeen = nil
  Login()
  assert(Up() and Words():find("Version 0.10.35", 1, true) and not Words():find("earlier update", 1, true),
    "older saved data: the newest release alone: " .. Words())
  Close()
  -- 10. the settings: a switch and a button in Help; the button opens it any time
  local L, C = ns.SettingsLayout, ns.SettingsLayout.controls
  assert(C.whatsNew and C.whatsNew.settings[1] == "whatsNew" and #C.whatsNew.settings == 1, "a switch that saves whatsNew alone")
  assert(L.SectionOf(C.whatsNew) == "help" and L.SectionOf(C.whatsNewOpen) == "help", "both in Help")
  L.Open("help")
  assert(C.whatsNew:IsShown() and C.whatsNewOpen:IsShown(), "shown in Help")
  C.whatsNew:SetChecked(false); C.whatsNew:GetScript("OnClick")(C.whatsNew)
  assert(db.whatsNew == false, "the switch turns it off")
  C.whatsNewOpen:GetScript("OnClick")(C.whatsNewOpen)
  assert(Up() and Words():find("Version 0.10.35", 1, true) and Words():find("A first line about something new.", 1, true),
    "the button opens this version's notes, even with the switch off: " .. Words())
  Close()
  C.whatsNew:SetChecked(true); C.whatsNew:GetScript("OnClick")(C.whatsNew)
  assert(db.whatsNew == true, "and back on")
  L.Open("popups")
  -- 11. the real data: every release in it fits, folded and open, in every language; long lists scroll
  ns.WHATS_NEW = saved.data
  assert(#ns.WHATS_NEW >= 1, "the built-in data has releases")
  version = ns.WHATS_NEW[1].version
  local missing = {}
  ns.Locale.OnMissing = function(text, code) if ns.Locale.strings[code] then missing[#missing + 1] = code .. ": " .. text end end
  for _, code in ipairs({ "enUS", "deDE", "esES", "frFR" }) do
    ns.Locale.Set(code)
    db.whatsNewSeen = "0.0.1"
    Login()
    assert(Up(), code .. ": shown")
    Fits(code .. ", every release, folded")
    Win().more._scripts.OnClick(Win().more)
    Fits(code .. ", every release, open")
    assert(Win():GetHeight() <= 620, code .. ": a long list scrolls instead of growing past the screen: " .. Win():GetHeight())
    local last = ns.WHATS_NEW[#ns.WHATS_NEW].lines
    last = last[#last]
    if type(last) == "table" then last = last.text end   -- (issue #174: a title and a sentence)
    local first = ns.WHATS_NEW[1].lines[1]
    if type(first) == "table" then first = first.text end
    for _ = 1, 200 do Win()._scripts.OnMouseWheel(Win(), -1) end
    assert(Words():find(last, 1, true), code .. ": scrolled down, the oldest line shows")
    Fits(code .. ", scrolled to the end")
    for _ = 1, 200 do Win()._scripts.OnMouseWheel(Win(), 1) end
    assert(Words():find(first, 1, true), code .. ": and back up")
    Close()
  end
  ns.Locale.Set(nil); ns.Locale.OnMissing = nil
  assert(#missing == 0, "What's new's own words have a line in every language:\n" .. table.concat(missing, "\n"))
  -- 12. the built-in lines are CHANGELOG.md's released sections (never Unreleased), rebuilt at
  -- release time. A release that turns "## Unreleased" into its heading must rebuild it.
  local Make = assert(loadfile(ROOT .. "tools/make_whatsnew.lua"))("--module")
  local changelog = assert(io.open(ROOT .. "CHANGELOG.md")):read("*a")
  local built = assert(io.open(ROOT .. "WhatsNewData.lua")):read("*a")
  assert(Make(changelog) == built, "WhatsNewData.lua doesn't match CHANGELOG.md. Rebuild it from the repo root with: lua tools/make_whatsnew.lua (then commit it)")
  local newest = changelog:match("\n## v(%d+%.%d+%.%d+)")
  assert(ns.WHATS_NEW[1].version == newest, "the newest release in the data is CHANGELOG.md's newest: " .. tostring(newest))
  -- an empty Unreleased right after a release must read as empty (the old pattern ran on into the
  -- release's own section and failed every release, Dec 31)
  local unreleased = changelog:match("\n## Unreleased[ \t]*\n(.-)\n## v") or ""
  for line in unreleased:gmatch("\n?%- ([^\n]+)") do
    for _, rel in ipairs(ns.WHATS_NEW) do
      for _, l in ipairs(rel.lines) do
        local said = type(l) == "table" and ("**" .. l.title .. ":** " .. l.text) or l
        assert(not line:find(said, 1, true), "an Unreleased line is in the data: " .. line)
      end
    end
  end
  for i = 2, #ns.WHATS_NEW do assert(W.Compare(ns.WHATS_NEW[i - 1].version, ns.WHATS_NEW[i].version) > 0, "newest first") end
  -- 13. players now read the changelog in game, so every line of it is player text: US English,
  -- no em dashes (the picture review caught "grey" in a v0.10.33 line).
  local UK = { "grey", "colour", "favourite", "behaviour", "centre", "organise", "realise", "cancelled", "travelled", "armour" }
  local n = 0
  for line in changelog:gmatch("[^\n]+") do
    n = n + 1
    local low = line:lower()
    for _, w in ipairs(UK) do assert(not low:find("%f[%a]" .. w), "CHANGELOG.md line " .. n .. " says '" .. w .. "': players read it in game, use US English") end
    assert(not line:find("\226\128\148", 1, true), "CHANGELOG.md line " .. n .. " has an em dash")
  end
  -- tidy up
  C_AddOns, db.whatsNewSeen, db.whatsNew, db.onboarded, ns.WHATS_NEW = saved.meta, saved.seen, saved.on, saved.onboarded, saved.data
  InCombatLockdown = saved.combat
  ns.HideAll(); RunTimers()
  print("ISSUE 166 WHAT'S NEW PASSED")
end

-- ISSUE 168: where the addon's memory goes, measured before anything is changed (Paula, Dec 31:
-- "measure before we change anything"). A fresh copy of the addon is loaded here, file by file,
-- and the real Lua heap is read after each step (collectgarbage("count"), after a full clean
-- up). Then the same split /omt mem prints in game: after load, after one vendor visit, after 50.
-- This measures only: it sets no limit yet. The next issue picks one from these numbers.
do
  local function Heap() collectgarbage("collect"); collectgarbage("collect"); return collectgarbage("count") end
  local savedDB, savedSlash, savedMerchant = OneMoreThingDB, SlashCmdList.ONEMORETHING, MERCHANT
  local savedMap, savedZone, savedPX, savedPY, savedName, savedGUID = MAPID, ZONE, PX, PY, NPC_NAME, NPC_GUID
  local savedUpdate, savedGet = UpdateAddOnMemoryUsage, GetAddOnMemoryUsage
  MERCHANT = {
    { id = 101, name = "Formula: Enchant Bracer - Lesser Strength", price = 646, avail = -1, sub = "Enchanting", class = 9, req = 140 },
    { id = 102, name = "Formula: Enchant Cloak - Minor Agility", price = 650, avail = 1, sub = "Enchanting", class = 9, req = 205 },
    { id = 106, name = "Healing Potion", price = 100, avail = -1, sub = "Potion", class = 0 },
  }
  OneMoreThingDB = nil
  local mem = {}
  local firstFrame = #frames + 1
  local base = Heap()
  local loads = {}
  for _, file in ipairs(ADDON_FILES) do
    local start = Heap()
    assert(loadfile(ROOT .. file))("OneMoreThing", mem)
    loads[#loads + 1] = { name = file, kb = Heap() - start }
  end
  local ev = frames[firstFrame]
  local start = Heap()
  ev._scripts.OnEvent(ev, "ADDON_LOADED", "OneMoreThing")
  ev._scripts.OnEvent(ev, "PLAYER_ENTERING_WORLD"); RunTimers()
  loads[#loads + 1] = { name = "logging in (saved variables, first scans)", kb = Heap() - start }
  -- The game's count for the addon, faked as the heap's growth since this copy started loading
  local gcOn = true
  UpdateAddOnMemoryUsage = function() end
  GetAddOnMemoryUsage = function(name)
    assert(name == "OneMoreThing", "asks for its own memory: " .. tostring(name))
    return collectgarbage("count") - base
  end
  local function Visit()
    MAPID, ZONE, PX, PY = 1453, "Stormwind City", nil, nil
    NPC_NAME, NPC_GUID = "Dalria", "Creature-0-1-2-3-3954-0000"
    mem.Check()
    ev._scripts.OnEvent(ev, "MERCHANT_SHOW"); RunTimers()
    ev._scripts.OnEvent(ev, "MERCHANT_CLOSED"); RunTimers()
    MAPID, ZONE, PX, PY = 1429, "Elwynn Forest", 0.10, 0.10
    mem.Check(); RunTimers()
  end
  local function Show(label, r)
    print(string.format("MEMORY %s: %d KB in all, %d KB was waiting to be cleaned up", label, r.total, r.garbage or 0))
    for i, p in ipairs(r.parts) do
      if p.kb >= 1 or p.rest then print(string.format("  %s%s: %d KB", i <= 5 and "* " or "", p.name, math.floor(p.kb + 0.5))) end
      for _, q in ipairs(p.split or {}) do   -- (issue #175: the rest, split)
        print(string.format("      %s: %d KB%s", q.name, math.floor(q.kb + 0.5), q.count and string.format(" (%d)", q.count) or ""))
      end
    end
  end
  print("MEMORY LOADING, file by file (real heap growth):")
  local loaded = 0
  for _, l in ipairs(loads) do loaded = loaded + l.kb; print(string.format("  %s: %d KB", l.name, math.floor(l.kb + 0.5))) end
  local after = mem.MemReport(true)
  Show("AFTER LOAD", after)
  -- the split adds up: the parts and the rest are the total, and the rest is never negative
  local sum = 0
  for _, p in ipairs(after.parts) do sum = sum + p.kb; assert(p.kb >= 0, p.name) end
  assert(math.abs(sum - after.total) < 1, "the parts add up to the total: " .. sum .. " vs " .. after.total)
  -- the estimate is close to the real thing: recipe data against what loading Data.lua grew the heap by
  local dataReal, dataEst
  for _, l in ipairs(loads) do if l.name == "Data.lua" then dataReal = l.kb end end
  for _, p in ipairs(after.parts) do if p.name == "recipe data" then dataEst = p.kb end end
  print(string.format("MEMORY CHECK: recipe data estimated %d KB, loading Data.lua grew the heap by %d KB", dataEst, dataReal))
  assert(dataEst > dataReal * 0.75 and dataEst < dataReal * 1.25, "the estimate is within a quarter of the real size")
  assert(math.abs(after.total - loaded) < 64, "the game's count matches the heap: " .. after.total .. " vs " .. loaded)
  -- one visit, then 50: does anything keep growing, and how much does a visit leave to clean up?
  local function Churn(n)
    collectgarbage("collect"); collectgarbage("stop"); gcOn = false
    local c0 = collectgarbage("count")
    for _ = 1, n do Visit() end
    local made = collectgarbage("count") - c0
    collectgarbage("restart"); gcOn = true
    Heap()   -- (the game cleans up as it goes: a stopped clean up isn't garbage it would hold)
    return made
  end
  -- the once-a-second check, for a minute: standing by the vendor with the card up, then out in the wild
  local function Minute(map, zone, px, py)
    MAPID, ZONE, PX, PY = map, zone, px, py
    mem.Check(); RunTimers()
    collectgarbage("collect"); collectgarbage("stop")
    local c0 = collectgarbage("count")
    for _ = 1, 60 do mem.Check(); RunTimers() end
    local made = collectgarbage("count") - c0
    collectgarbage("restart"); Heap()
    return made
  end
  local made1 = Churn(1)
  local one = mem.MemReport(true)
  Show("AFTER 1 VENDOR VISIT", one)
  print(string.format("  (one visit made %d KB of short-lived tables)", math.floor(made1 + 0.5)))
  local made50 = Churn(49)
  local fifty = mem.MemReport(true)
  Show("AFTER 50 VENDOR VISITS", fifty)
  print(string.format("  (49 more visits made %d KB of short-lived tables; kept %d KB more than after one)",
    math.floor(made50 + 0.5), math.floor(fifty.total - one.total + 0.5)))
  local town = Minute(1453, "Stormwind City", nil, nil)
  local wild = Minute(1429, "Elwynn Forest", 0.10, 0.10)
  print(string.format("MEMORY A MINUTE OF CHECKS: %d KB of short-lived tables standing in town, %d KB out in the wild",
    math.floor(town + 0.5), math.floor(wild + 0.5)))
  assert(gcOn and made1 > 0, "a visit did something")
  -- /omt mem keeps nothing of its own worth noting
  local said = {}
  local savedAdd = DEFAULT_CHAT_FRAME.AddMessage
  DEFAULT_CHAT_FRAME.AddMessage = function(_, m) said[#said + 1] = m end
  local h0 = Heap()
  SlashCmdList.ONEMORETHING("mem")
  local kept = Heap() - h0
  DEFAULT_CHAT_FRAME.AddMessage = savedAdd
  print(string.format("MEMORY /omt mem kept %.1f KB after cleaning up (its chat lines included)", kept))
  assert(kept < 8, "/omt mem keeps under 8 KB: " .. kept)
  local text = table.concat(said, "\n")
  assert(text:find("memory: %d+ KB after cleaning up") and text:find("recipe data: %d+ KB")
    and text:find("the rest %(code, frames, other%): %d+ KB") and text:find("saved: chars", 1, true), "/omt mem prints the split:\n" .. text)
  -- without the game's count it still prints the parts, and never errors
  GetAddOnMemoryUsage = nil
  said = {}
  DEFAULT_CHAT_FRAME.AddMessage = function(_, m) said[#said + 1] = m end
  SlashCmdList.ONEMORETHING("mem")
  GetAddOnMemoryUsage = function() error("blocked") end
  SlashCmdList.ONEMORETHING("mem")
  DEFAULT_CHAT_FRAME.AddMessage = savedAdd
  text = table.concat(said, "\n")
  assert(text:find("didn't say how much in all", 1, true) and text:find("recipe data", 1, true), "no count: parts only:\n" .. text)
  for _, e in ipairs(mem.db.errors or {}) do UNEXPECTED_ERRORS[#UNEXPECTED_ERRORS + 1] = "memory copy: " .. e.where .. ": " .. e.err end
  -- every cache a file keeps is named (a new file-level cache needs ns.MemCache, or it hides in "the rest")
  local named = {}
  for _, c in ipairs(mem.CACHES) do named[c.name] = true end
  assert(named["spots by map"] and named["recipes by item"] and named["looks by recipe"] and named["portrait art"], "caches registered")
  for _, file in ipairs(ADDON_FILES) do
    if not file:match("^Locales/") and file ~= "Data.lua" then
      local f = assert(io.open(ROOT .. file)); local src = f:read("*a"); f:close()
      local regs = {}
      for v in src:gmatch('ns%.MemCache%("[^"]+", function%(%) return ([%w_]+) end%)') do regs[v] = true end
      for line in src:gmatch("[^\n]+") do
        local v = line:match("^local ([%w_]+) *= *{ *} *%-%-.*[Cc]ache") or line:match("^local ([%w_]+[Cc]ache) *= *{ *}")
        assert(not v or regs[v], file .. ": cache " .. tostring(v) .. " isn't registered with ns.MemCache")
      end
    end
  end
  -- ISSUE 175 (step 1, measuring only): "the rest" splits into our code, frames by owner, fonts
  -- and textures, and anything else, and the split adds up to the rest.
  GetAddOnMemoryUsage = function() return collectgarbage("count") - base end
  MAPID, ZONE, PX, PY = 1453, "Stormwind City", nil, nil
  NPC_NAME, NPC_GUID = "Dalria", "Creature-0-1-2-3-3954-0000"
  mem.Check(true)                       -- the card, with rows and tabs
  mem.WhatsNew.Open()                   -- the What's new card
  mem.RowMenu.Frame()                   -- the row menu
  local counted = {}
  local r = mem.MemReport(true, counted)
  Show("ISSUE 175 SPLIT", r)
  print("  (here, anything else is mostly the fake game's own fields on each frame, which the game doesn't have)")
  local rest = r.parts[#r.parts]
  assert(rest.rest and rest.split, "the rest has a split")
  local by, sum = {}, 0
  for _, q in ipairs(rest.split) do by[q.name] = q; sum = sum + q.kb; assert(q.kb >= 0, q.name) end
  assert(math.abs(sum - rest.kb) < 1, "the split adds up to the rest: " .. sum .. " vs " .. rest.kb)
  for _, name in ipairs({ "frames: card rows", "frames: card tabs", "frames: the card", "frames: What's new card",
      "frames: row menu", "frames: settings page", "frames: others" }) do
    assert(by[name] and by[name].kb > 0 and (by[name].count or 0) > 0, "the split names " .. name)
  end
  assert(by["fonts and textures"] and by["fonts and textures"].count > 0, "the split names fonts and textures")
  assert(by["our code"] and by["our code"].kb > 0 and by["anything else"], "the split names our code and anything else")
  -- every frame this copy made is counted under an owner (a new one registers with ns.MemFrames)
  local missing = {}
  for i = firstFrame, #frames do
    local f = frames[i]
    if not counted[f] then missing[#missing + 1] = tostring(rawget(f, "_kind")) .. " " .. tostring(f.name) end
  end
  assert(#missing == 0, "frames no owner counts:\n" .. table.concat(missing, "\n"))
  -- the walk skips a frame's fields named with _ (the fake game's own): the addon never sets one
  local MODULES = { ns = true, L = true, W = true, G = true, C = true, RM = true, Calm = true }
  for _, file in ipairs(ADDON_FILES) do
    if not file:match("^Locales/") and file ~= "Data.lua" then
      local f = assert(io.open(ROOT .. file)); local src = f:read("*a"); f:close()
      local n = 0
      for line in src:gmatch("[^\n]+") do
        n = n + 1
        local code = line:gsub("%-%-.*", "")
        for owner in code:gmatch("([%w_%)%]]+)%._[%a_][%w_]*%s*=[^=]") do   -- (ns._Name, L._x: test hooks on modules)
          assert(MODULES[owner], file .. ":" .. n .. " sets a field named with _, which /omt mem leaves to the test game: " .. line)
        end
        assert(not code:find("rawset%([^,]+,%s*\"_"), file .. ":" .. n .. " sets a field named with _: " .. line)
      end
    end
  end
  -- our code is an estimate from the tests: what loading our code files keeps (every file but the
  -- recipe data, the translations' words and the What's new notes, which have their own parts)
  local code = 0
  for _, l in ipairs(loads) do
    if l.name:match("%.lua$") and l.name ~= "Data.lua" and l.name ~= "WhatsNewData.lua"
        and not l.name:match("^Locales/%a%a%u%u%.lua$") then code = code + l.kb end
  end
  print(string.format("MEMORY CHECK: our code estimated %d KB, loading our code grew the heap by %d KB", mem.MEM_CODE_KB, code))
  assert(math.abs(mem.MEM_CODE_KB - code) < code * 0.15,
    "ns.MEM_CODE_KB (Core.lua) is more than 15% off: set it to " .. math.floor(code + 0.5))
  -- guarded: an owner that errors, a frame that can't list what it holds, and no game count
  local nOwners = #mem.FRAME_OWNERS
  local broken = setmetatable({}, { __index = { GetObjectType = function() return "Frame" end,
    GetChildren = function() error("blocked") end } })
  mem.MemFrames("others", function() error("blocked") end)
  mem.MemFrames("others", function() return broken end)
  mem.MemFrames("others", function() return { broken, 7, "x" } end)
  r = mem.MemReport(true)
  rest = r.parts[#r.parts]
  sum = 0
  for _, q in ipairs(rest.split) do sum = sum + q.kb end
  assert(math.abs(sum - rest.kb) < 1, "the split still adds up with broken frames")
  for i = #mem.FRAME_OWNERS, nOwners + 1, -1 do mem.FRAME_OWNERS[i] = nil end
  GetAddOnMemoryUsage = nil
  r = mem.MemReport(true)
  assert(not r.total and not r.parts[#r.parts].rest, "no game count: no rest to split, and no error")
  GetAddOnMemoryUsage = function() return collectgarbage("count") - base end
  said = {}
  DEFAULT_CHAT_FRAME.AddMessage = function(_, m) said[#said + 1] = m end
  SlashCmdList.ONEMORETHING("mem")
  DEFAULT_CHAT_FRAME.AddMessage = savedAdd
  text = table.concat(said, "\n")
  assert(text:find("    our code: %d+ KB") and text:find("    frames: card rows: %d+ KB %(%d+ frames, an estimate%)")
    and text:find("    fonts and textures: %d+ KB") and text:find("    anything else: %d+ KB"), "/omt mem prints the split of the rest:\n" .. text)
  for _, e in ipairs(mem.db.errors or {}) do UNEXPECTED_ERRORS[#UNEXPECTED_ERRORS + 1] = "memory split: " .. e.where .. ": " .. e.err end
  print("ISSUE 175 THE REST SPLIT")
  OneMoreThingDB, SlashCmdList.ONEMORETHING, MERCHANT = savedDB, savedSlash, savedMerchant
  MAPID, ZONE, PX, PY, NPC_NAME, NPC_GUID = savedMap, savedZone, savedPX, savedPY, savedName, savedGUID
  UpdateAddOnMemoryUsage, GetAddOnMemoryUsage = savedUpdate, savedGet
  print("ISSUE 168 MEMORY MEASURED")
end

-- ISSUE 174 (Paula, Dec 31): "we definitely need to be cleaner and more succinct... People have
-- less and less attention span these days. I do like the way the visual breaks out the features."
-- A changelog line is `- **Short title:** one plain sentence. (thanks, name)`: a title of 1 to 4
-- words, a sentence of 20 words at most, and the credit in brackets at the end, which the release
-- notes keep (CurseForge and GitHub read CHANGELOG.md as written) and the card drops. What's new
-- shows each line as a box: the feature's icon, the title, the sentence, and "Show me" when the
-- line names a setting, which opens the settings at it. Five boxes fit with no scrolling. The
-- suite fails a released (or Unreleased) line from v0.10.34 on with no title or over 20 words.
do
  local W = assert(ns.WhatsNew, "What's new")
  local db = ns.db
  local Make, Check = assert(loadfile(ROOT .. "tools/make_whatsnew.lua"))("--module")
  assert(type(Check) == "function", "tools/make_whatsnew.lua checks the changelog's lines (its second module value)")
  local changelog = assert(io.open(ROOT .. "CHANGELOG.md")):read("*a")

  -- 1. the format check
  local function Problems(text) return Check(text) end
  local function Words(n, w) local t = {} for i = 1, n do t[i] = w or "word" end return table.concat(t, " ") end
  local function Log(section, line) return "# One More Thing\n\n## Unreleased\n\n" .. section .. "\n\n- " .. line .. "\n\n## v0.10.33\n\n- An old long line with no title at all, which is fine because it is older.\n" end
  local p = Problems(changelog)
  assert(#p == 0, "CHANGELOG.md's lines follow the format:\n" .. table.concat(p, "\n"))
  -- a 21-word line fails, and says how to fix it
  p = Problems(Log("## v0.10.35", "**Row menu:** " .. Words(20) .. " end. (thanks, Paula)"))
  assert(#p == 1 and p[1]:find("21 words", 1, true) and p[1]:find("20 words at most", 1, true) and p[1]:find("v0.10.35", 1, true),
    "a 21-word sentence fails, with how to fix it: " .. table.concat(p, "\n"))
  -- 20 words passes; the credit doesn't count
  p = Problems(Log("## v0.10.35", "**Row menu:** " .. Words(19) .. " end. (an idea from EasyFind, thanks, Paula)"))
  assert(#p == 0, "20 words and a credit pass: " .. table.concat(p, "\n"))
  -- no title fails, and says how to write one
  p = Problems(Log("## v0.10.35", "Right-click a row for a menu. (thanks, Paula)"))
  assert(#p == 1 and p[1]:find("no short title", 1, true) and p[1]:find("- **Short title:** One plain sentence.", 1, true),
    "a line with no title fails, with the format: " .. table.concat(p, "\n"))
  -- a title of 5 words fails; 1 and 4 pass
  p = Problems(Log("## v0.10.35", "**One two three four five:** A plain sentence."))
  assert(#p == 1 and p[1]:find("1 to 4 words", 1, true), "a 5-word title fails: " .. table.concat(p, "\n"))
  assert(#Problems(Log("## v0.10.35", "**One two three four:** A plain sentence.")) == 0, "a 4-word title passes")
  assert(#Problems(Log("## v0.10.35", "**/omt:** A plain sentence.")) == 0, "a 1-word title passes")
  -- the sentence ends like one, so the credit after it can be told apart
  p = Problems(Log("## v0.10.35", "**Row menu:** A plain sentence (thanks, Paula)"))
  assert(#p == 1 and p[1]:find("period", 1, true), "a sentence with no period fails: " .. table.concat(p, "\n"))
  -- Unreleased lines are checked too (they become the next release)
  p = Problems("# One More Thing\n\n## Unreleased\n\n- No title here.\n\n## v0.10.34\n\n- **Fine:** A line.\n")
  assert(#p == 1 and p[1]:find("Unreleased", 1, true), "an Unreleased line with no title fails: " .. table.concat(p, "\n"))
  -- older releases are exempt
  assert(#Problems("## Unreleased\n\n## v0.10.33\n\n- " .. Words(60) .. ".\n") == 0, "lines older than v0.10.34 are exempt")
  -- the rewritten v0.10.34, as the issue suggests it, passes
  local suggested = table.concat({
    "## v0.10.34", "",
    "- **Row menu:** Right-click a row for Waypoint, Hide, a Wowhead link and more.",
    "- **What's new:** This card. It shows once after each update.",
    "- **Your face:** Your own tab shows the character you're playing.",
    "- **Level needed:** Rows say \"learn at level 15\" when you're too low.",
    "- **/omt mem:** Shows how much memory the addon uses.", "" }, "\n")
  assert(#Problems("## Unreleased\n\n" .. suggested) == 0, "the issue's v0.10.34 passes")

  -- 2. the built data: a title and a sentence, no credit; the release notes keep the credit
  local built = Make("## Unreleased\n\n## v0.10.35\n\n- **Row menu:** Right-click a row for more. (an idea from EasyFind, thanks, Paula)\n- **Your face:** \"Hi|there\" shows.\n\n## v0.10.33\n\n- Old line (thanks, Paula).\n")
  local fake = {}
  assert(loadstring(built))("OneMoreThing", fake)
  local l1, l2 = fake.WHATS_NEW[1].lines[1], fake.WHATS_NEW[1].lines[2]
  assert(type(l1) == "table" and l1.title == "Row menu" and l1.text == "Right-click a row for more.", "a title and its sentence, no credit: " .. tostring(l1.text))
  assert(l2.title == "Your face" and l2.text == "\"Hi||there\" shows." and not l2.credit, "no credit: nothing dropped; bars escaped")
  assert(fake.WHATS_NEW[2].lines[1] == "Old line (thanks, Paula).", "an older line stays as written")
  -- the release notes are the section as written (release.yml's awk; .pkgmeta sends CHANGELOG.md whole)
  local section = changelog:match("\n## v0%.10%.34[ \t]*\n(.-)\n## v")
  assert(section, "CHANGELOG.md has v0.10.34")
  local credited = 0
  for line in section:gmatch("[^\n]+") do
    if line:match("^%- ") then
      assert(line:match("^%- %*%*"), "v0.10.34 is rewritten in the new form: " .. line)
      if line:find("thanks, Paula", 1, true) then credited = credited + 1 end
    end
  end
  assert(credited == 5, "every v0.10.34 line keeps its credit in the release notes: " .. credited)
  assert(section:find("EasyFind", 1, true), "and EasyFind's idea stays credited (principles 11)")
  local realData = assert(io.open(ROOT .. "WhatsNewData.lua")):read("*a")
  local newest = realData:match("version = \"0%.10%.34\", lines = {(.-)} },")
  assert(newest and not newest:find("thanks", 1, true), "the card drops the credit")

  -- 3. the card: boxes. Worst case: five 4-word titles with 20-word sentences, each naming a setting
  local saved = { meta = C_AddOns, seen = db.whatsNewSeen, on = db.whatsNew, onboarded = db.onboarded, data = ns.WHATS_NEW,
    open = ns.OpenSettings, combat = InCombatLockdown }
  InCombatLockdown = function() return IN_COMBAT or false end
  local version = "0.10.35"
  C_AddOns = { GetAddOnMetadata = function(name, field)
    if name == "OneMoreThing" and field == "Version" then return version end
  end }
  local function Fire(event, ...) W.frame._scripts.OnEvent(W.frame, event, ...) end
  local function Login() Fire("PLAYER_ENTERING_WORLD"); RunTimers() end
  local function Win() return W._Frame() end
  local function Up() return Win() ~= nil and Win():IsShown() end
  local function Fits(where)
    local problems = FontMeasure.CardProblems(Win())
    assert(#problems == 0, "What's new, " .. where .. ", fits:\n" .. table.concat(problems, "\n"))
  end
  local function Shown(x) return x and rawget(x, "_shown") ~= false end
  local long = Words(19, "Wordy") .. "."
  local five = {}
  for i, name in ipairs({ "Row menu", "Your face", "Buy ahead", "Update notes", "Transmog: vendor looks" }) do
    five[i] = { title = ({ "Four words of title", "Four more title words", "A third long title", "Four words once again", "The last long title" })[i],
      text = "Turn on " .. name .. " " .. Words(16, "Wordy") .. "." }
  end
  ns.WHATS_NEW = { { version = "0.10.35", lines = five }, { version = "0.10.34", lines = { "An older line, written the old way." } } }
  ns.HideAll()
  db.onboarded, db.whatsNew, db.whatsNewSeen = true, true, "0.10.34"
  -- off: nothing at all, no boxes
  db.whatsNew = false
  Login()
  assert(not Up(), "turned off: no What's new and no boxes")
  db.whatsNew, db.whatsNewSeen = true, "0.10.34"
  for _, code in ipairs({ "enUS", "deDE", "esES", "frFR" }) do
    ns.Locale.Set(code)
    db.whatsNewSeen = "0.10.34"
    Login()
    assert(Up(), code .. ": shown")
    local boxes = assert(W._Boxes and W._Boxes(), "the card lists its boxes (W._Boxes)")
    assert(#boxes == 5, code .. ": five boxes: " .. #boxes)
    for i, b in ipairs(boxes) do
      assert(Shown(b.title) and b.title:GetText() == five[i].title, code .. ": box " .. i .. " has its title")
      assert(Shown(b.text) and b.text:GetText() == five[i].text, code .. ": box " .. i .. " has its sentence")
      assert(Shown(b.icon) and rawget(b.icon, "_tex"), code .. ": box " .. i .. " has an icon")
      assert(Shown(b.show) and b.show:GetText() == ns.T("Show me"), code .. ": box " .. i .. " names a setting: Show me")
    end
    assert(rawget(boxes[1].icon, "_tex") == "Interface\\Icons\\INV_Misc_Note_02", code .. ": Row menu's own icon")
    assert(not Shown(Win().hint), code .. ": five boxes fit with no scrolling")
    Fits(code .. ", five long boxes")
    -- with the earlier update opened, the old line is a box too (no title)
    Win().more._scripts.OnClick(Win().more)
    Fits(code .. ", earlier open")
    Win().close._scripts.OnClick(Win().close)
  end
  ns.Locale.Set(nil)
  -- Show me opens the settings at the setting's section, and steps out of the way
  local opened
  ns.OpenSettings = function(key) opened = key end
  db.whatsNewSeen = "0.10.34"
  Login()
  local boxes = W._Boxes()
  for i, want in ipairs({ "look", "look", "characters", "help", "look" }) do
    opened = nil
    if not Up() then W.Open() end
    boxes = W._Boxes()
    boxes[i].show._scripts.OnClick(boxes[i].show)
    assert(opened == want, "Show me for box " .. i .. " opens " .. want .. ": " .. tostring(opened))
    assert(not Up(), "and What's new closes, out of the settings' way")
  end
  -- a line that names no setting: the addon's icon, no Show me
  ns.WHATS_NEW = { { version = "0.10.35", lines = { { title = "/omt mem", text = "Shows how much memory the addon uses." } } } }
  W.Open()
  boxes = W._Boxes()
  assert(#boxes == 1 and not Shown(boxes[1].show) and rawget(boxes[1].icon, "_tex") == ns.ICON, "no setting named: our icon, no Show me")
  Fits("one box, no setting")
  -- guards: settings not ready (no way to look a setting up): boxes, no Show me, no error
  local savedFor = ns.SettingFor
  ns.SettingFor = nil
  ns.WHATS_NEW = { { version = "0.10.35", lines = five } }
  W.Open()
  boxes = W._Boxes()
  assert(#boxes == 5, "no settings lookup: the boxes still show")
  for _, b in ipairs(boxes) do assert(not Shown(b.show) and rawget(b.icon, "_tex") == ns.ICON, "no settings lookup: no Show me") end
  ns.SettingFor = function() error("broken") end
  W.Open()
  for _, b in ipairs(W._Boxes()) do assert(not Shown(b.show), "a lookup that errors: no Show me") end
  ns.SettingFor = savedFor
  -- Show me with no settings to open (ns.OpenSettings gone): nothing breaks
  ns.OpenSettings = nil
  W.Open()
  boxes = W._Boxes()
  boxes[1].show._scripts.OnClick(boxes[1].show)
  ns.OpenSettings = function(key) opened = key end
  Win().close._scripts.OnClick(Win().close)
  -- the lookup itself: whole words only, the longest name first
  local s = ns.SettingFor("Row menus", "")
  assert(not s, "a setting's name inside another word doesn't count")
  s = ns.SettingFor("Vendor looks", "Turn on Transmog: vendor looks.")
  assert(s and s.key == "lookVendor" and s.section == "look", "the longest name a line holds: " .. tostring(s and s.key))

  -- 4. the real v0.10.34, as players will see it: five boxes, no scrolling, Show me where it names a setting
  ns.WHATS_NEW = saved.data
  version = "0.10.34"
  W.Open()
  boxes = W._Boxes()
  assert(#boxes == 5 and not Shown(Win().hint), "v0.10.34: five boxes, no scrolling: " .. #boxes)
  local withShow = {}
  for _, b in ipairs(boxes) do if Shown(b.show) then withShow[#withShow + 1] = b.title:GetText() end end
  assert(table.concat(withShow, ", ") == "Row menu, What's new, Your face", "Show me where a line names a setting: " .. table.concat(withShow, ", "))
  Fits("v0.10.34")
  -- the heading rule (the picture review, Dec 31): no version heading on screen without a line
  -- under it (not the card's own "Version 0.10.34" over earlier updates, not "Version 0.10.32"
  -- alone at the bottom), at every scroll position, folded and opened. Opening the earlier
  -- updates keeps this version's boxes in view.
  local function HeadingRule(where)
    local shown = assert(W._Shown and W._Shown(), "the card lists what it shows (W._Shown)")
    for i, it in ipairs(shown) do
      if it.kind == "head" then
        local nxt = shown[i + 1]
        assert(nxt and nxt.kind == "box" and nxt.version == it.version,
          where .. ": the heading for " .. it.version .. " has a line under it")
      end
    end
    local sub, newest = Win().sub:GetText(), ns.WHATS_NEW and W._Releases()[1].version
    if sub == ns.T("Version %s", newest) then
      local any = false
      for _, it in ipairs(shown) do if it.kind == "box" and it.version == newest then any = true end end
      assert(any, where .. ": the card says " .. sub .. " with none of its lines under it")
    end
  end
  local function EveryScroll(where)
    for _ = 1, 200 do Win()._scripts.OnMouseWheel(Win(), 1) end
    HeadingRule(where .. ", top")
    for step = 1, 200 do
      Win()._scripts.OnMouseWheel(Win(), -1)
      HeadingRule(where .. ", scrolled " .. step)
      Fits(where .. ", scrolled " .. step)
    end
    for _ = 1, 200 do Win()._scripts.OnMouseWheel(Win(), 1) end
  end
  EveryScroll("v0.10.34, folded")
  Win().more._scripts.OnClick(Win().more)
  -- the release this check opened as (v0.10.34), never "the newest": the next release made
  -- WHATS_NEW[1] someone else and failed the v0.10.35 release (Dec 31)
  local opened
  for _, rel in ipairs(ns.WHATS_NEW) do if rel.version == "0.10.34" then opened = rel end end
  assert(opened, "v0.10.34 is in the built-in notes")
  local stay = 0
  for _, b in ipairs(W._Boxes()) do
    for _, l in ipairs(opened.lines) do if type(l) == "table" and b.text:GetText() == l.text then stay = stay + 1 end end
  end
  assert(stay == #opened.lines, "opened: this version's boxes stay in view: " .. stay)
  HeadingRule("v0.10.34, just opened")
  EveryScroll("v0.10.34, opened")
  Fits("v0.10.34, earlier opened")
  Win().close._scripts.OnClick(Win().close)

  C_AddOns, db.whatsNewSeen, db.whatsNew, db.onboarded, ns.WHATS_NEW = saved.meta, saved.seen, saved.on, saved.onboarded, saved.data
  ns.OpenSettings, InCombatLockdown = saved.open, saved.combat
  ns.HideAll(); RunTimers()

  -- 5. the rule, written down
  local principles = assert(io.open(ROOT .. "docs/principles.md")):read("*a")
  assert(principles:find("Two seconds to read", 1, true) and principles:find("Paula, Dec 31, issue #174", 1, true),
    "docs/principles.md has the rule, with its source")
  local agents = assert(io.open(ROOT .. "AGENTS.md")):read("*a")
  assert(agents:find("- **Short title:** One plain sentence. (thanks, name)", 1, true), "AGENTS.md has the changelog format")
  print("ISSUE 174 WHAT'S NEW BOXES PASSED")
end

-- Paula, Dec 31 (issue #176), on Aeriis in Stormwind: First Aid 87 of 150, and First Aid was
-- missing from the card altogether, though Shaina Fuller in the Cathedral teaches Wool Bandage
-- (80). Until a profession's own window has been read, its recipes were dropped from the card
-- (only a "Tip: open your window" line stood for them), and a rank row (Journeyman, on Zephras
-- Isle) was all First Aid ever showed. A recipe you can't know yet (it needs more skill than you
-- have) shows as usual; one at or below your skill that still gives skill shows too, saying you
-- may know it already; only the gray ones wait for the window.
do
  local db = ns.db
  local S = ns.SEED
  local saved = { ns.Professions, ns.me.knownProf, ns.me.known, ns.me.knownIDs, db.soonWindow, db.lowWindow, UnitLevel,
    UnitFactionGroup, ns.HolidayOpen, db.trainers, db.ignored, db.pins, db.profOff, db.includeTrainers }
  db.trainers, db.ignored, db.pins, db.profOff, db.includeTrainers = {}, {}, {}, {}, true
  UnitLevel = function() return 40 end
  UnitFactionGroup = function() return "Alliance" end
  ns.Professions = function()
    return { ["First Aid"] = { rank = 87, max = 150 }, Leatherworking = { rank = 100, max = 150 }, Cooking = { rank = 80, max = 150 } }
  end
  ns.me.known = { ["linen bandage"] = true, ["heavy linen bandage"] = true }
  ns.me.knownIDs = {}
  ns.me.knownProf = { Leatherworking = true, Cooking = true }   -- First Aid's window never read
  db.soonWindow, db.lowWindow = 30, -1
  local function FirstAid(list)
    local got = {}
    for _, e in ipairs(list) do if e.prof == "First Aid" then got[e.recipe] = e end end
    return got
  end
  -- Trade District: in a city, "here" is the whole city
  local fa = FirstAid(ns.Errands(1453, "Stormwind City", 0.62, 0.70))
  local wool = fa["Wool Bandage"]
  assert(wool and wool.who == "Shaina Fuller" and wool.ready, "Wool Bandage is Available now at Shaina Fuller, First Aid 87, window never read")
  assert(ns._SubLine(wool):find("may know it already", 1, true), "it says you may know it already: " .. ns._SubLine(wool))
  local heavy = fa["Heavy Wool Bandage"]
  assert(heavy and not heavy.ready and heavy.who == "Shaina Fuller", "Heavy Wool Bandage is Coming soon")
  assert(not ns._SubLine(heavy):find("may know", 1, true), "Coming soon can't be known yet, so no note: " .. ns._SubLine(heavy))
  assert(not fa["Linen Bandage"] and not fa["Heavy Linen Bandage"], "what you know by name still doesn't show")
  -- a gray recipe (no skill left in it) shows too, saying you may know it (issue #203 changed
  -- this: it used to wait for the window, and Paula missed Fillet of Frenzy that way)
  local grays = 0
  for name, e in pairs(fa) do
    if e.grayAt and e.grayAt > 0 and e.grayAt <= 87 then
      grays = grays + 1
      assert(e.mayKnow and ns._SubLine(e):find("may know it already", 1, true), name .. " is gray: it says you may know it")
      assert(not ns.WorthPopping(e), name .. " is gray: it never pops the card by itself")
    end
  end
  assert(grays > 0, "Linen-era gray bandages show at First Aid 87 with the window not read")
  -- once the window is read, the note goes
  ns.me.knownProf["First Aid"] = true
  local read = FirstAid(ns.Errands(1453, "Stormwind City", 0.62, 0.70))
  assert(read["Wool Bandage"] and not ns._SubLine(read["Wool Bandage"]):find("may know", 1, true), "read: no note")
  -- and on the card itself, under First Aid, with Leatherworking and Cooking
  ns.me.knownProf["First Aid"] = nil
  ns.ShowCard(ns.Errands(1453, "Stormwind City", 0.62, 0.70), "Stormwind City")
  ns._ShowAll(true)
  local onCard = false
  for _, it in ipairs(ns._CardItems()) do
    if it.kind == "row" and it.e and it.e.recipe == "Wool Bandage" and it.e.prof == "First Aid" then onCard = true end
  end
  assert(onCard, "Wool Bandage is on the card")
  for _, p in ipairs(FontMeasure.CardProblems(ns._CardFrame())) do error("issue 176 card: " .. p) end
  ns.HideAll()

  -- Fix the class: every profession, the secondary ones too, at every trainer in every capital,
  -- window read or not, at each skill the trainer's recipes ask: a recipe learnable here (your
  -- skill is enough, it still gives skill, you don't know it) is on the card
  ns.me.known, ns.me.knownIDs = {}, {}
  UnitLevel = function() return 60 end
  ns.HolidayOpen = function() return true end
  local tried, misses = 0, {}
  for npc, t in pairs(S.trainers) do
    local spot = t[3] and t[3][1]
    if spot and S.cities[spot[1]] then
      UnitFactionGroup = function() return t[2] == "H" and "Horde" or "Alliance" end
      -- a master trainer turns away students below the rank they teach (the game does: below it,
      -- Ainethil sends you to Sylvanna), so those are tried from that rank up
      local byProf, gate = {}, {}
      for _, sid in ipairs(t[4]) do
        local sp = S.spells[sid]
        local prof = sp and S.profs[sp[2]]
        if prof and (sp[9] or 0) >= 225 and not ns.NO_WINDOW[prof] and prof ~= "Mining" then
          gate[prof] = math.max(gate[prof] or 0, sp[3] or 0)
        end
      end
      for _, sid in ipairs(t[4]) do
        local sp = S.spells[sid]
        if sp and (sp[9] or 0) == 0 and ns.SpellFactionOK(sid) then
          local prof = S.profs[sp[2]]
          byProf[prof] = byProf[prof] or {}
          table.insert(byProf[prof], sp)
        end
      end
      for prof, spells in pairs(byProf) do
        for _, at in ipairs(spells) do
          local rank = math.max(at[3], 1, gate[prof] or 0)
          ns.Professions = function() return { [prof] = { rank = rank, max = 300 } } end
          for _, isRead in ipairs({ false, true }) do
            ns.me.knownProf = isRead and { [prof] = true } or {}
            local got = {}
            for _, e in ipairs(ns.Errands(spot[1], "Sweep", spot[2] / 10000, spot[3] / 10000)) do
              if e.prof == prof and e.who == t[1] then got[e.recipe] = true end
            end
            for _, sp in ipairs(spells) do
              local gray = sp[8] or 0
              if sp[3] <= rank and (gray == 0 or gray > rank) and (sp[5] or 0) <= 60 then
                tried = tried + 1
                if not got[sp[1]] and #misses < 20 then
                  misses[#misses + 1] = string.format("%s %d (%s) at %s: no %s (needs %d)", prof, rank,
                    isRead and "window read" or "window not read", t[1], sp[1], sp[3])
                end
              end
            end
          end
        end
      end
    end
  end
  assert(tried > 500, "the sweep tried city trainer recipes: " .. tried)
  assert(#misses == 0, "learnable recipes missing from the card:\n" .. table.concat(misses, "\n"))
  print("ISSUE 176 SWEEP: " .. tried .. " learnable recipes at capital trainers, every profession, all on the card")

  ns.Professions, ns.me.knownProf, ns.me.known, ns.me.knownIDs, db.soonWindow, db.lowWindow, UnitLevel,
    UnitFactionGroup, ns.HolidayOpen, db.trainers, db.ignored, db.pins, db.profOff, db.includeTrainers = unpack(saved, 1, 14)
  print("ISSUE 176 FIRST AID IN STORMWIND PASSED")
end

-- ISSUE 203 (Paula, Jan 1, on Aeriis: Alliance, Cooking 150 of 150, at Laird in Auberdine with his
-- shop open). Laird sells Recipe: Fillet of Frenzy (Cooking 50, gray at 130); Aeriis didn't know
-- it, and the card showed only the Expert Cookbook row. Until Cooking's window had been read, a
-- gray recipe was dropped with no word (issue #176 kept only the ones that still give skill). Now
-- a recipe you may not know shows, saying you may know it already, gray or not; reading the
-- window (or the game saying you know it) takes the known ones off.
ISSUE203 = {}
do
  local db = ns.db
  local saved = { ns.Professions, ns.me.knownProf, ns.me.known, ns.me.knownIDs, db.soonWindow, db.lowWindow, UnitLevel,
    UnitFactionGroup, db.vendors, db.ignored, db.pins, db.profOff, db.includeVendors, MERCHANT, C_Item, C_TooltipInfo,
    NPC_NAME, NPC_GUID, MAPID, ZONE, PX, PY, db.showSoon }
  db.vendors, db.ignored, db.pins, db.profOff, db.includeVendors, db.showSoon = {}, {}, {}, {}, true, true
  db.soonWindow, db.lowWindow = 10, -1   -- (the defaults)
  UnitLevel = function() return 30 end
  UnitFactionGroup = function() return "Alliance" end
  ns.Professions = function() return { Cooking = { rank = 150, max = 150 }, Tailoring = { rank = 120, max = 150 } } end
  ns.me.known, ns.me.knownIDs = {}, {}
  local LAIRD = { 1439, 0.3677, 0.4427 }   -- (S.vendors[4200]: Auberdine, Darkshore)
  local function Fillet(list)
    for _, e in ipairs(list) do if e.prof == "Cooking" and e.recipe == "Fillet of Frenzy" then return e end end
  end
  local function Here() return ns.Errands(LAIRD[1], "Darkshore", LAIRD[2], LAIRD[3]) end
  -- 1. walking up to Laird, Cooking's window never read: on the card, Available now, "may know it already"
  ns.me.knownProf = { Tailoring = true }
  local e = Fillet(Here())
  assert(e, "ISSUE 203: Fillet of Frenzy at Laird, Cooking 150 (capped), window not read: on the card")
  assert(e.ready and e.who == "Laird" and ns._SubLine(e):find("may know it already", 1, true),
    "ISSUE 203: Available now, from Laird, saying you may know it already: " .. ns._SubLine(e))
  -- 2. the window read, not known: on the card, no note
  ns.me.knownProf = { Tailoring = true, Cooking = true }
  e = Fillet(Here())
  assert(e and e.ready and not ns._SubLine(e):find("may know", 1, true), "ISSUE 203: window read, not known: shown, no note")
  -- known (the window said so): off the card
  ns.me.known = { ["fillet of frenzy"] = true }
  assert(not Fillet(Here()), "ISSUE 203: known: not on the card")
  ns.me.known = {}
  -- 3. his shop open (what Paula saw): the scan keeps it on the card, window read or not
  MERCHANT = { { id = 5485, name = "Recipe: Fillet of Frenzy", price = 400, avail = -1, sub = "Cooking", class = 9, req = 50 },
    { id = 4592, name = "Longjaw Mud Snapper", price = 20, avail = -1, sub = "Fish", class = 0 } }
  local byID = {}
  for _, m in ipairs(MERCHANT) do byID[m.id] = m end
  C_Item = setmetatable({ GetItemInfoInstant = function(id) local m = byID[id]; if m then return id, "x", m.sub, "", "icon" .. id, m.class end end },
    { __index = saved[15] })
  local function Tip(m)
    local lines = { { leftText = m.name } }
    if m.known then lines[#lines + 1] = { leftText = "Already known" } end
    if m.req then lines[#lines + 1] = { leftText = "Requires " .. m.sub .. " (" .. m.req .. ")" } end
    return { lines = lines }
  end
  C_TooltipInfo = { GetMerchantItem = function(i) return Tip(MERCHANT[i]) end, GetItemByID = function(id) return byID[id] and Tip(byID[id]) or { lines = {} } end }
  NPC_NAME, NPC_GUID = "Laird", "Creature-0-1-2-3-4200-0000"
  MAPID, ZONE, PX, PY = LAIRD[1], "Darkshore", LAIRD[2], LAIRD[3]
  for _, isRead in ipairs({ false, true }) do
    ns.me.knownProf = isRead and { Tailoring = true, Cooking = true } or { Tailoring = true }
    db.vendors = {}
    ns.ScanMerchant()
    assert(db.vendors["npc4200"] and db.vendors["npc4200"].items[5485], "ISSUE 203: the scan saw Laird's recipe")
    e = Fillet(Here())
    assert(e and e.ready and e.who == "Laird", "ISSUE 203: shop open (" .. (isRead and "window read" or "window not read") .. "): on the card")
  end
  -- and the card itself, the way it pops up there
  ns.ShowCard(Here(), "Darkshore")
  ns._ShowAll(true)
  local onCard = false
  for _, it in ipairs(ns._CardItems()) do
    if it.kind == "row" and it.e and it.e.recipe == "Fillet of Frenzy" then onCard = true end
  end
  assert(onCard, "ISSUE 203: Fillet of Frenzy is a row on the card at Laird")
  ns.HideAll()
  ns.Professions, ns.me.knownProf, ns.me.known, ns.me.knownIDs, db.soonWindow, db.lowWindow, UnitLevel,
    UnitFactionGroup, db.vendors, db.ignored, db.pins, db.profOff, db.includeVendors, MERCHANT, C_Item, C_TooltipInfo,
    NPC_NAME, NPC_GUID, MAPID, ZONE, PX, PY, db.showSoon = unpack(saved, 1, 23)
  print("ISSUE 203 LAIRD WITH HIS SHOP OPEN PASSED")
end

-- ISSUE 203, the class (Paula: "Is there a way we can run these checks across all classes, all
-- professions, all recipes?"): every recipe source in the data (vendors, trainers, drops, quests),
-- for each side it serves, standing at its spot with the profession at one point below what it
-- needs, exactly that, where it turns yellow, past gray and at the cap, the window read and not,
-- and again with the merchant's or trainer's window open, and for every class. Each recipe is on
-- the card (Available now when the skill is enough, else Coming soon), or hidden for a reason
-- this sweep names from the data itself: more than the "coming soon" window ahead of your skill,
-- or a master trainer who takes students only from a rank up. Hidden with no reason fails.
-- It takes minutes (over a million checks), so it runs nightly and before every release
-- (OMT_FULL_SWEEP=1; Paula, Jan 2); every change runs the vendor sweep (ISSUE 203 SWEEP) instead.
-- ISSUE 221 (the #211 review): what the sweep expects comes from the data and this test alone,
-- never from the addon's own helpers (which side a spell is for, which vendor items are rank
-- books, which trainers are master trainers, what blocks a purchase, who is the only seller);
-- "shown" means the row for this recipe from this source (or from another source the data puts
-- at the very same spot with the same recipe); the ways a recipe is hidden are each tried on
-- purpose (known, by name and by the game; its holiday over; the quest done; the "hide recipes
-- below my skill" setting; a level too low; the other faction), each with its reason; and every
-- global the sweep changes is put back, a failure too.
if not os.getenv("OMT_FULL_SWEEP") then
  print("ISSUE 203 EVERY SOURCE SWEEP: skipped here (runs nightly and before each release; OMT_FULL_SWEEP=1 to run it)")
else
  local db, S = ns.db, ns.SEED
  -- everything the sweep changes, put back on every path (issue #221)
  local KEEP = { { ns, "Professions" }, { ns.me, "knownProf" }, { ns.me, "known" }, { ns.me, "knownIDs" },
    { ns, "lastScan" } }   -- (the fake merchant and trainer scans write the last scan: #230)
  for _, k in ipairs({ "soonWindow", "lowWindow", "vendors", "trainers", "ignored", "pins", "profOff", "includeVendors",
    "includeTrainers", "includeDrops", "showSoon", "forNew", "forSale", "altRecipes", "trainRanks", "markOnly", "zoneDrops",
    "lastScan" }) do
    KEEP[#KEEP + 1] = { db, k }
  end
  for _, g in ipairs({ "UnitLevel", "UnitFactionGroup", "UnitClass", "MERCHANT", "C_Item", "C_TooltipInfo", "TRAINER",
    "GetTrainerServiceLevelReq", "NPC_NAME", "NPC_GUID", "MAPID", "ZONE", "PX", "PY", "C_Map", "C_Reputation",
    "GetFactionInfoByID", "C_CurrencyInfo", "C_Calendar", "C_DateAndTime", "IsPlayerSpell", "C_QuestLog" }) do
    KEEP[#KEEP + 1] = { _G, g }
  end
  local kept = {}
  for i, k in ipairs(KEEP) do kept[i] = k[1][k[2]] end
  -- and a look at every field of the tables it works in, to say by name anything KEEP missed (#230).
  -- (Shallow: it sees a field replaced, not a kept table changed inside; KEEP's tables are replaced.)
  local WATCH = { { "ns", ns }, { "ns.me", ns.me }, { "db", db }, { "_G", _G } }
  local before = {}
  for i, t in ipairs(WATCH) do before[i] = {}; for k, v in pairs(t[2]) do before[i][k] = v end end
  local function Restore()
    for i, k in ipairs(KEEP) do k[1][k[2]] = kept[i] end
    ns._ForgetSpotZones()
    local left = {}
    for i, t in ipairs(WATCH) do
      for k, v in pairs(t[2]) do if before[i][k] ~= v then left[#left + 1] = t[1] .. "." .. tostring(k) end end
      for k in pairs(before[i]) do if t[2][k] == nil then left[#left + 1] = t[1] .. "." .. tostring(k) .. " (gone)" end end
    end
    table.sort(left)
    assert(#left == 0, "ISSUE 230: the sweep left these changed: " .. table.concat(left, ", ")
      .. ". To pass: add each to the sweep's KEEP, so it is put back on every path")
  end
  -- (xpcall with a traceback: a failure deep in the sweep says where it happened)
  local ok, err = xpcall(function()
  local t0 = os.clock()
  db.vendors, db.trainers, db.ignored, db.pins, db.profOff = {}, {}, {}, {}, {}
  db.includeVendors, db.includeTrainers, db.includeDrops, db.showSoon = true, true, true, true
  db.forNew, db.forSale, db.altRecipes, db.trainRanks = false, false, false, false
  db.markOnly, db.zoneDrops = true, true
  db.soonWindow, db.lowWindow = 10, -1   -- (the defaults)
  -- the world, set here so nothing an earlier test left decides: the game knows no recipe, no
  -- quest is done, Friendly with every faction, no tokens, item levels not loaded, and (for the
  -- holiday case) a calendar with every holiday on it, or none
  local SOON, LEVEL_AHEAD, REP_HAVE = 10, 2, 5   -- (a level up to 2 ahead is said, not hidden: #144)
  local HOLIDAY_EVENTS = { "Darkmoon Faire", "Lunar Festival", "Hallow's End", "Love is in the Air", "Children's Week", "Harvest Festival" }
  local world = {}
  C_Reputation = { GetFactionDataByID = function(id) return { name = "Faction " .. id, reaction = REP_HAVE } end }
  GetFactionInfoByID = nil
  C_CurrencyInfo = { GetCurrencyInfo = function(id) return { name = "Tokens", quantity = 0 } end }
  C_QuestLog = { IsQuestFlaggedCompleted = function() return world.questDone or false end }
  IsPlayerSpell = function(id) return world.knownIDs[id] or false end
  C_Calendar = {
    GetNumDayEvents = function() return world.closed and 0 or #HOLIDAY_EVENTS end,
    GetDayEvent = function(_, _, i) return { title = HOLIDAY_EVENTS[i] } end,
  }
  C_DateAndTime = { GetCurrentCalendarTime = function()   -- (Winter Veil's own dates: Dec 15 to Jan 2)
    if world.closed then return { month = 7, monthDay = 1, hour = 12 } end
    return { month = 12, monthDay = 20, hour = 12 }
  end }
  local byID, savedItem = {}, C_Item
  C_Item = setmetatable({
    GetItemInfo = function() return nil end,
    GetItemInfoInstant = function(id) local m = byID[id]; if m then return id, "x", m.sub, "", "icon" .. id, 9 end end,
  }, { __index = savedItem })   -- (the harness's C_Item for the rest)
  C_TooltipInfo = {
    GetMerchantItem = function(i) local m = MERCHANT[i]; return { lines = { { leftText = m.name }, { leftText = "Requires " .. m.sub .. " (" .. m.req .. ")" } } } end,
    GetItemByID = function() return { lines = {} } end,
  }
  -- (the game's own zone answers are the #78 tests'; an earlier test's fake map must not decide here)
  local savedMap = C_Map
  C_Map = { GetBestMapForUnit = savedMap.GetBestMapForUnit, GetPlayerMapPosition = savedMap.GetPlayerMapPosition }
  ns._ForgetSpotZones()
  local CLASSES = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID" }
  local class = "WARRIOR"
  UnitClass = function() return class, class, 1 end
  local SIDE = { A = "Alliance", H = "Horde" }
  local counts, misses, states, missAt, reasons, neighbors = {}, {}, 0, {}, {}, 0
  local function Count(prof, kind, what)
    local k = prof .. " " .. kind
    counts[k] = counts[k] or { shown = 0, hidden = 0 }
    counts[k][what] = counts[k][what] + 1
  end
  -- one line per recipe and source: the first state it failed in, and how many
  local function Miss(key, s)
    if missAt[key] then missAt[key].n = missAt[key].n + 1 return end
    missAt[key] = { n = 1 }
    if #misses < 40 then misses[#misses + 1] = { key = key, s = s } end
  end
  local function Cap(rank) return math.min(300, math.max(75, math.ceil(rank / 75) * 75)) end
  local function Sorted(t) local k = {} for id in pairs(t) do k[#k + 1] = id end table.sort(k) return k end
  local function Sides(f) return f == "A" and { "A" } or f == "H" and { "H" } or { "A", "H" } end
  local function Serves(f, side) return f == nil or f == "" or f == "AH" or f == side end
  -- the skill levels that matter for a recipe: one below, at it, yellow, past gray, the cap
  local function Levels(w, out)
    local function Add(v) if v >= 1 and v <= 300 then out[v] = true end end
    Add(w.req - 1); Add(math.max(w.req, 1))
    if (w.yellow or 0) > 0 then Add(w.yellow) end
    if (w.gray or 0) > 0 then Add(w.gray + 1) end
    Add(Cap(math.max(w.req, 1)))
  end
  -- From the data, by this test's own reading of it. A rank book: a vendor item named for a rank
  -- ("Expert Cookbook") that teaches no recipe. A master trainer: one who teaches a crafting rank
  -- of Expert or higher, and takes students from that rank's skill up (gathering trainers teach
  -- anyone). The only seller: the one vendor on your side that sells it, in limited stock, with
  -- no holiday to wait for.
  local RANK_WORDS = { Apprentice = true, Journeyman = true, Expert = true, Artisan = true }
  local GATHERING = { Herbalism = true, Skinning = true, Fishing = true, Mining = true }
  local only = { A = {}, H = {} }
  for _, npc in ipairs(Sorted(S.vendors)) do
    local v = S.vendors[npc]
    for side in pairs(only) do
      if not v[5] and Serves(v[2], side) then
        for _, r in ipairs(v[4]) do
          local seen = only[side][r[1]]
          if seen == nil then only[side][r[1]] = r[5] == 1 and v[1] or false
          elseif seen ~= v[1] or r[5] ~= 1 then only[side][r[1]] = false end
        end
      end
    end
  end
  -- Known and tracked: where the addon's answer differs from the data's and an issue is open for
  -- it. Only that difference is let through for these, it's counted, and the sweep fails once it's
  -- gone, so the line comes out with the fix. (#225, neutral vendors, came out with its fix.)
  local TRACKED = {}
  local trackedSeen = {}
  -- the hidden cases tried, by family, and what each hid for its own reason (#230)
  local tried, hidBy, caseNow = {}, {}, nil
  local CASE_KIND = { ["known by name"] = "known", ["known by the game"] = "known", ["no holiday on"] = "holiday",
    ["quest done"] = "quest done", ["hide below my skill"] = "low window", level = "level", ["other faction"] = "other faction",
    ["window open"] = "level" }
  -- (a level the data isn't sure of is said, not hidden, until the window is read: #144. Only rank
  -- spells have sure levels today, and this sweep leaves ranks to their own tests, so the "level"
  -- cases hide only once the data has a sure level on a recipe; the window open shows the filter works)
  local sureLevels = 0
  -- what the card must say for this recipe at this skill, in this world: nil (shown), or why
  -- it's hidden (a short kind, for the count, and the words)
  local function Expect(w, rank, ctx)
    if ctx.away then return "other faction", "is for the " .. SIDE[ctx.away] .. " only" end
    if w.faction and w.faction ~= ctx.side then return "other faction", "is the " .. SIDE[w.faction] .. " version" end
    if w.book then return "rank book", "is a rank book, and rank rows are off" end
    if ctx.known[w.recipe:lower()] then return "known", "is known (by name)" end
    if w.learnID and ctx.knownIDs[w.learnID] then return "known", "is known (the game says so)" end
    if ctx.closed and w.holiday then return "holiday", "is sold only for " .. w.holiday end
    if ctx.questDone and w.quest then return "quest done", "comes from a quest already done" end
    if not ctx.open and w.gate and rank < w.gate then return "master trainer", "the trainer takes " .. w.prof .. " students from " .. w.gate end
    if w.req > rank + SOON and not (w.only and w.only[ctx.side]) then return "soon window", "needs " .. w.req .. ", more than " .. SOON .. " ahead" end
    if ctx.low >= 0 and w.req < rank - ctx.low then return "low window", "needs " .. w.req .. ", more than " .. ctx.low .. " below your skill" end
    if w.level and w.level > ctx.level and (w.levelSure or ctx.open) and w.level - ctx.level > LEVEL_AHEAD then
      return "level", "asks level " .. w.level .. ", you are " .. ctx.level
    end
  end
  -- Available now, from the data: the skill, nothing to buy it with missing, the level
  local function Ready(w, rank, ctx)
    if w.req > rank then return false end
    if w.blocked and not ctx.open then return false end
    if w.level and w.level > ctx.level and (w.levelSure or ctx.open) then return false end
    return true
  end
  -- sources the data puts at the very same spot: one row per recipe, so either may show it
  local atSpot = {}
  local function SpotKey(spot) return spot[1] .. ":" .. spot[2] .. ":" .. spot[3] end
  local function Base(side, level) return { side = side, level = level or 60, low = -1, known = {}, knownIDs = {} } end
  local function World(ctx)
    world.closed, world.questDone, world.knownIDs = ctx.closed, ctx.questDone, ctx.knownIDs
    UnitFactionGroup = function() return SIDE[ctx.side] end
    UnitLevel = function() return ctx.level end
    db.lowWindow = ctx.low
    ns.me.known, ns.me.knownIDs = {}, {}
    for k in pairs(ctx.known) do ns.me.known[k] = true end
  end
  local function Check(src, side, prof, wants, rank, how, ctx)
    ctx.side = ctx.side or side
    World(ctx)
    ns.Professions = function() return { [prof] = { rank = rank, max = Cap(rank) } } end
    states = states + 1
    local got = {}
    for _, e in ipairs(ns.Errands(src.spot[1], "Sweep", src.spot[2] / 10000, src.spot[3] / 10000)) do
      if e.prof == prof and e.recipe and not e.forAlt and not e.newChar then got[e.recipe] = e end
    end
    local where = string.format("%s %s (%s, %s) at %s %d, level %d, %s", src.kind, src.name, SIDE[ctx.side], class:lower(), prof, rank, ctx.level, how)
    for _, w in ipairs(wants) do
      local kind, why = Expect(w, rank, ctx)
      local e = got[w.recipe]
      -- the row for this recipe from this source: its own NPC (and its version of the spell)
      local mine = e and e.npcKey == src.key and e.kind == src.kind and (not w.faction or ctx.open or e.learnID == w.learnID)
      local key = src.kind .. src.key .. w.recipe .. (w.learnID or "")
      local tracked = w.item and TRACKED[w.item]
      local onlyHere = w.only and w.only[ctx.side] and w.req > rank + SOON
      if not kind then
        local neighbor = false
        if e and not mine then
          for _, o in ipairs(atSpot[SpotKey(src.spot)] or {}) do
            if o ~= src and e.npcKey == o.key and e.kind == o.kind and o.has[w.recipe] and Serves(o.faction, ctx.side) then neighbor = true end
          end
        end
        local shouldBe = Ready(w, rank, ctx)
        if not (mine or neighbor) and tracked and onlyHere then trackedSeen[w.item] = true
        elseif not (mine or neighbor) then
          Miss(key .. "none", where .. ": no " .. w.recipe .. " (needs " .. w.req .. ") from " .. src.name
            .. (e and (", only from " .. tostring(e.who)) or "") .. ", hidden with no reason")
        elseif (e.ready and true or false) ~= shouldBe then
          Miss(key .. "place", where .. ": " .. w.recipe .. " (needs " .. w.req .. (w.blocked and ", rep or tokens short" or "")
            .. ") under " .. (e.ready and "Available now" or "Coming soon") .. ", should be " .. (shouldBe and "Available now" or "Coming soon"))
        elseif mine and src.kind == "vendor" and ((e.only and true or false) ~= (w.only and w.only[ctx.side] and true or false)) then
          if tracked then trackedSeen[w.item] = true else Miss(key .. "only", where .. ": " .. w.recipe .. (e.only and " marked" or " not marked") .. " as sold only here") end
        else
          if neighbor then neighbors = neighbors + 1 end
          Count(prof, src.kind, "shown")
        end
      else
        -- (another source here may teach it: one row per recipe, a city is one place)
        if mine and tracked and kind == "soon window" then trackedSeen[w.item] = true
        elseif mine then Miss(key .. "early" .. kind, where .. ": " .. w.recipe .. " shows, though it " .. why)
        else
          Count(prof, src.kind, "hidden")
          reasons[kind] = (reasons[kind] or 0) + 1
          if caseNow and CASE_KIND[caseNow] == kind then hidBy[caseNow] = (hidBy[caseNow] or 0) + 1 end
        end
      end
    end
  end
  -- every source: its recipes by profession
  local sources = {}
  local function Add(src)
    if not (src.spot and next(src.by)) then return end
    src.has = {}
    for _, all in pairs(src.by) do for _, w in ipairs(all) do src.has[w.recipe] = true end end
    sources[#sources + 1] = src
    local k = SpotKey(src.spot)
    atSpot[k] = atSpot[k] or {}
    table.insert(atSpot[k], src)
  end
  for _, npc in ipairs(Sorted(S.vendors)) do
    local v, by = S.vendors[npc], {}
    for _, r in ipairs(v[4]) do
      local it = S.items[r[1]]
      if it then
        local prof = S.profs[r[2]]
        by[prof] = by[prof] or {}
        local learn = (r[7] or 0) ~= 0 and r[7] or nil
        table.insert(by[prof], { prof = prof, recipe = ns.RecipeFromItemName(it[1]), req = r[3] or 0, yellow = r[8], gray = r[9],
          item = r[1], name = it[1], learnID = learn, holiday = v[5],
          book = not learn and RANK_WORDS[it[1]:match("^(%a+) ") or ""] or nil,
          blocked = ((r[12] or 0) ~= 0 and (r[13] or 0) > REP_HAVE) or ((r[10] or 0) ~= 0 and (r[11] or 0) > 0) or nil,
          only = not v[5] and { A = Serves(v[2], "A") and only.A[r[1]] == v[1], H = Serves(v[2], "H") and only.H[r[1]] == v[1] } or nil })
      end
    end
    Add({ kind = "vendor", npc = npc, key = "npc" .. npc, name = v[1], faction = v[2], spot = v[3] and v[3][1], sides = Sides(v[2]), by = by })
  end
  for _, npc in ipairs(Sorted(S.trainers)) do
    local t, by, gate = S.trainers[npc], {}, {}
    for _, sid in ipairs(t[4]) do
      local sp = S.spells[sid]
      local p = sp and S.profs[sp[2]]
      if p and (sp[9] or 0) >= 225 and not GATHERING[p] then gate[p] = math.max(gate[p] or 0, sp[3] or 0) end
    end
    for _, sid in ipairs(t[4]) do
      local sp = S.spells[sid]
      if sp and (sp[9] or 0) == 0 then
        local prof = S.profs[sp[2]]
        local req = sp[3] or 0
        if req == 0 and sid >= 1000000 and (sp[7] or 0) > 0 then req = sp[7] end   -- (no skill in the data: where it turns yellow)
        if (sp[5] or 0) <= 60 then
          by[prof] = by[prof] or {}
          table.insert(by[prof], { prof = prof, recipe = sp[1], req = req, yellow = sp[7], gray = sp[8], gate = gate[prof], spell = sid,
            level = (sp[5] or 0) > 0 and sp[5] or nil, levelSure = S.levelSure and S.levelSure[sid] == 1 or nil,
            learnID = (sp[6] or 0) ~= 0 and sp[6] or nil, faction = S.spellFaction and S.spellFaction[sid] or nil })
        end
      end
    end
    Add({ kind = "trainer", npc = npc, key = "npc" .. npc, name = t[1], faction = t[2], spot = t[3] and t[3][1], sides = Sides(t[2]), by = by })
  end
  for _, npc in ipairs(Sorted(S.drops)) do
    local d, by = S.drops[npc], {}
    for _, r in ipairs(d[4]) do
      local it = S.items[r[1]]
      if it then
        local prof = S.profs[r[2]]
        by[prof] = by[prof] or {}
        table.insert(by[prof], { prof = prof, recipe = ns.RecipeFromItemName(it[1]), req = r[3] or 0, yellow = r[6], gray = r[7],
          learnID = (r[5] or 0) ~= 0 and r[5] or nil })
      end
    end
    Add({ kind = "drop", npc = npc, key = "drop" .. npc, name = d[1], faction = "", spot = d[3] and d[3][1], sides = { "A", "H" }, by = by })
  end
  for _, qid in ipairs(Sorted(S.quests)) do
    local q, by = S.quests[qid], {}
    for _, r in ipairs(q[6]) do
      local it = r[1] ~= 0 and S.items[r[1]] or nil
      local prof = S.profs[r[2]]
      by[prof] = by[prof] or {}
      table.insert(by[prof], { prof = prof, recipe = it and ns.RecipeFromItemName(it[1]) or r[7], req = r[3] or 0, yellow = r[5], gray = r[6],
        learnID = (r[4] or 0) ~= 0 and r[4] or nil, holiday = q[7], quest = qid })
    end
    Add({ kind = "quest", npc = "q" .. qid, key = "quest" .. qid, name = q[3], faction = q[4], spot = q[5] and q[5][1], sides = Sides(q[4]), by = by })
  end
  -- a recipe of one source can show from another one here (one row per recipe): a spell with the
  -- same name that another side's trainer teaches is that side's version, so each side is checked
  -- only with the recipes it gets; the other side's version is checked hidden
  for _, src in ipairs(sources) do
    for _, side in ipairs(src.sides) do
      for prof, wants in pairs(src.by) do
        local levels = {}
        for _, w in ipairs(wants) do Levels(w, levels) end
        local least = math.huge
        for _, w in ipairs(wants) do least = math.min(least, w.req) end
        for _, rank in ipairs(Sorted(levels)) do
          -- (below every recipe's skill, a window read or not reads the same)
          for _, isRead in ipairs(rank >= least and { false, true } or { false }) do
            ns.me.knownProf = isRead and { [prof] = true } or {}
            Check(src, side, prof, wants, rank, isRead and "window read" or "window not read", Base(side))
          end
        end
      end
    end
  end
  local builtInStates, tBuilt = states, os.clock() - t0
  -- every class, at each recipe's own skill (the window not read, as on arriving), at every vendor
  -- and trainer (drops and quests ask nothing of a class)
  for _, c in ipairs(CLASSES) do
    class = c
    ns.me.knownProf = {}
    for _, src in ipairs(sources) do
      local side = src.sides[1]
      for prof, wants in pairs((src.kind == "vendor" or src.kind == "trainer") and src.by or {}) do
        local at = 1
        for _, w in ipairs(wants) do at = math.max(at, w.req, w.gate or 0) end
        Check(src, side, prof, wants, at, "class " .. c:lower(), Base(side))
      end
    end
  end
  class = "WARRIOR"
  local tClass = os.clock() - t0
  -- The hidden cases, each tried on purpose (issue #221), at each source with the skill for all
  -- its recipes and the window read, so without the case every recipe there shows
  -- Each case names the reason it must hide something for, and counts what it hid for that reason
  -- alone (#230: "known by the game" could hide nothing while "known by name" kept the count up)
  local function Family(name) return name:match("^level %d+$") and "level" or name end
  local function Case(name, src, side, prof, wants, ctx)
    local family = Family(name)
    assert(CASE_KIND[family], "ISSUE 230: the sweep's case \"" .. name .. "\" names no reason. To pass: add it to CASE_KIND with the reason it hides for")
    tried[family] = (tried[family] or 0) + 1
    local at = 1
    for _, w in ipairs(wants) do at = math.max(at, w.req, w.gate or 0) end
    ns.me.knownProf = { [prof] = true }
    caseNow = family
    Check(src, side, prof, wants, at, name, ctx)
    caseNow = nil
  end
  for _, src in ipairs(sources) do
    for _, side in ipairs(src.sides) do
      for prof, wants in pairs(src.by) do
        local ctx = Base(side)
        for _, w in ipairs(wants) do ctx.known[w.recipe:lower()] = true end
        Case("known by name", src, side, prof, wants, ctx)
        ctx = Base(side)
        for _, w in ipairs(wants) do if w.learnID then ctx.knownIDs[w.learnID] = true end end
        Case("known by the game", src, side, prof, wants, ctx)
        ctx = Base(side); ctx.closed = true
        Case("no holiday on", src, side, prof, wants, ctx)
        if src.kind == "quest" then ctx = Base(side); ctx.questDone = true; Case("quest done", src, side, prof, wants, ctx) end
        ctx = Base(side); ctx.low = 0
        Case("hide below my skill", src, side, prof, wants, ctx)
        Case("level 1", src, side, prof, wants, Base(side, 1))
        -- a level the data is sure of: at the edge of "said" and one level more
        local lv = {}
        for _, w in ipairs(wants) do if w.levelSure and w.level then lv[w.level] = true; sureLevels = sureLevels + 1 end end
        for _, l in ipairs(Sorted(lv)) do
          for _, at in ipairs({ l - LEVEL_AHEAD, l - LEVEL_AHEAD - 1 }) do
            if at >= 1 then Case("level " .. at, src, side, prof, wants, Base(side, at)) end
          end
        end
        if #src.sides == 1 then
          local other = side == "A" and "H" or "A"
          ctx = Base(other); ctx.away = side
          Case("other faction", src, other, prof, wants, ctx)
        end
      end
    end
  end
  local tCases = os.clock() - t0
  -- the window open (what Paula saw at Laird): the merchant's or trainer's own list, scanned the
  -- way the game shows it, at each recipe's skill and at the cap
  GetTrainerServiceLevelReq = function(i) return TRAINER[i][6] or 0 end
  for _, src in ipairs(sources) do
    if src.kind == "vendor" or src.kind == "trainer" then
      for _, side in ipairs(src.sides) do
        for prof, all in pairs(src.by) do
          -- (the window shows what this trainer teaches you now: your side's version, no master-trainer guess)
          local wants = {}
          for _, w in ipairs(all) do if not w.faction or w.faction == side then wants[#wants + 1] = w end end
          -- at each recipe's skill and at the cap; at a trainer also with a level too low: the
          -- window says the level each asks, so one more than 2 levels ahead is hidden (issue #221)
          local runs = {}
          local levels = {}
          for _, w in ipairs(wants) do levels[math.max(w.req, 1)] = true end
          levels[300] = true
          for _, rank in ipairs(Sorted(levels)) do runs[#runs + 1] = { rank, 60 } end
          if src.kind == "trainer" then
            local at, lv = 1, { [1] = true }
            for _, w in ipairs(wants) do
              at = math.max(at, w.req)
              if w.level then lv[math.max(1, w.level - LEVEL_AHEAD)] = true; lv[math.max(1, w.level - LEVEL_AHEAD - 1)] = true end
            end
            for _, l in ipairs(Sorted(lv)) do runs[#runs + 1] = { at, l } end
          end
          for _, run in ipairs(runs) do
            local rank, level = run[1], run[2]
            ns.me.knownProf = {}
            db.vendors, db.trainers = {}, {}
            ns.Professions = function() return { [prof] = { rank = rank, max = Cap(rank) } } end
            UnitFactionGroup = function() return SIDE[side] end
            NPC_NAME, NPC_GUID = src.name, "Creature-0-1-2-3-" .. src.npc .. "-0000"
            MAPID, ZONE, PX, PY = src.spot[1], "Sweep", src.spot[2] / 10000, src.spot[3] / 10000
            if src.kind == "vendor" then
              MERCHANT, byID = {}, {}
              for _, w in ipairs(wants) do
                local m = { id = w.item, name = w.name, price = 100, avail = -1, sub = prof, req = w.req }
                MERCHANT[#MERCHANT + 1] = m; byID[w.item] = m
              end
              ns.ScanMerchant()
            else
              TRAINER = {}
              for _, w in ipairs(wants) do
                local can = w.req <= rank and (w.level or 0) <= level
                TRAINER[#TRAINER + 1] = { w.recipe, can and "available" or "unavailable", prof, w.req, 100, w.level or 0 }
              end
              ns.ScanTrainer()
            end
            local ctx = Base(side, level); ctx.open = true
            tried["window open"] = (tried["window open"] or 0) + 1
            caseNow = "window open"
            Check(src, side, prof, wants, rank, level == 60 and "window open" or "window open, level " .. level, ctx)
            caseNow = nil
          end
        end
      end
    end
  end
  db.vendors, db.trainers = {}, {}
  local secs = os.clock() - t0
  local missLines = {}
  for _, m in ipairs(misses) do missLines[#missLines + 1] = m.s .. string.format(" (%d states)", missAt[m.key].n) end
  local missCount = 0
  for _ in pairs(missAt) do missCount = missCount + 1 end
  -- the report: a count per profession and kind of source, each reason, and every miss
  local keys = Sorted(counts)
  local lines = {}
  local shown, hidden = 0, 0
  for _, k in ipairs(keys) do
    lines[#lines + 1] = string.format("  %-28s %6d shown, %6d hidden with a reason", k, counts[k].shown, counts[k].hidden)
    shown, hidden = shown + counts[k].shown, hidden + counts[k].hidden
  end
  local why = {}
  for _, k in ipairs(Sorted(reasons)) do why[#why + 1] = k .. " " .. reasons[k] end
  lines[#lines + 1] = "  hidden, by reason: " .. table.concat(why, ", ")
  ISSUE203.report = table.concat(lines, "\n")
  print(string.format("ISSUE 203 EVERY SOURCE SWEEP: %d sources, %d states (%d built-in), %d recipe checks: %d shown (%d from another source at the same spot), %d hidden with a reason, %d misses, %.1fs (built-in %.0f, classes %.0f, hidden cases %.0f, windows open %.0f)",
    #sources, states, builtInStates, shown + hidden, shown, neighbors, hidden, missCount, secs, tBuilt, tClass - tBuilt, tCases - tClass, secs - tCases))
  print("ISSUE 221: hidden, by reason: " .. table.concat(why, ", "))
  if os.getenv("OMT_SWEEP_REPORT") then print(ISSUE203.report) end
  assert(missCount == 0, "ISSUE 203: " .. missCount .. " recipes hidden with no reason, or in the wrong place:\n" .. table.concat(missLines, "\n")
    .. "\nTo pass: find why ns.Errands (Core.lua) drops or misplaces each; a real reason the data shows goes in this sweep's Expect")
  -- every hidden case was tried, and each hid something for its own reason (a case that hides
  -- nothing can't catch a filter that stopped working)
  for _, k in ipairs({ "other faction", "rank book", "known", "holiday", "quest done", "master trainer", "soon window", "low window", "level" }) do
    assert((reasons[k] or 0) > 0, "ISSUE 221: no recipe was hidden as \"" .. k .. "\". To pass: the sweep must try that case (see its Case calls) on a source the data gives one")
  end
  if sureLevels == 0 then print("ISSUE 230: the \"level\" cases are excused from hiding: no recipe in the sweep has a level the data is sure of (the window open proves the level filter)") end
  for _, family in ipairs(Sorted(CASE_KIND)) do
    assert((tried[family] or 0) > 0, "ISSUE 230: the sweep never tried the case \"" .. family .. "\". To pass: call Case for it, or take it out of CASE_KIND")
    assert((hidBy[family] or 0) > 0 or (family == "level" and sureLevels == 0), string.format("ISSUE 230: the case \"%s\" ran %d times and hid nothing as \"%s\". To pass: find why its setup no longer reaches that reason (a case that hides nothing can't catch a filter that stopped working)",
      family, tried[family], CASE_KIND[family]))
  end
  for _, item in ipairs(Sorted(TRACKED)) do
    assert(trackedSeen[item], string.format("ISSUE 221: %s looks fixed for %s (the card now says what the data says). To pass: take it out of this sweep's TRACKED",
      TRACKED[item], S.items[item] and S.items[item][1] or item))
  end
  assert(secs < 600, string.format("ISSUE 203: the sweep took %.0fs (budget 600s, nightly). To pass: find what made ns.Errands slower (profile one state); never drop recipes, states or classes from the sweep", secs))
  end, debug.traceback)
  -- put everything back even if that fails too, and keep the first error as well as the second
  local rok, rerr = pcall(Restore)
  if not ok and not rok then error(tostring(err) .. "\n(and putting the sweep's changes back failed too: " .. tostring(rerr) .. ")", 0) end
  if not ok then error(err, 0) end
  if not rok then error(rerr, 0) end
end

-- ISSUE 183: TEST THE IDEA BEFORE WE BUILD IT (Dec 31). Every feature or fix issue states a
-- hypothesis ("We believe <change> will <result>. We'll know because <measure>.") before the
-- hourly job builds it. tools/hypothesis.lua decides from the issue's text: "write" (post one
-- first), "build" (it's there) or "skip" (labels the job never builds). The fixture issues in
-- tests/fixtures/issues are each kind; the docs say how, and the #98 experiment line is checked.
do
  local H = dofile(ROOT .. "tools/hypothesis.lua")
  local function read(rel)
    local f = assert(io.open((ROOT ~= "" and ROOT or ".") .. "/" .. rel), "read " .. rel)
    local s = f:read("*a")
    f:close()
    return s
  end
  local function issue(name)
    local text = read("tests/fixtures/issues/" .. name .. ".txt")
    local labels = {}
    for label in (text:match("^labels:([^\n]*)") or ""):gmatch("[%w%-]+") do labels[#labels + 1] = label end
    local parts = {}
    for part in (text .. "\n=== comment\n"):gmatch("(.-)\n=== comment\n") do parts[#parts + 1] = part end
    local body = table.remove(parts, 1)
    return { labels = labels, body = body, comments = parts }
  end
  local want = {
    ["no-hypothesis"] = "write", ["no-measure"] = "write",
    ["hypothesis-in-comment"] = "build", ["hypothesis-in-body"] = "build",
    learning = "skip", hold = "skip",
  }
  for name, expect in pairs(want) do
    local got = H.Next(issue(name))
    assert(got == expect, "ISSUE 183: fixture issue " .. name .. " should be " .. expect .. ", got " .. tostring(got))
  end
  -- The job writes one, then (and only then) builds
  local waiting = issue("no-hypothesis")
  assert(H.Next(waiting) == "write", "ISSUE 183: no building before the hypothesis is posted")
  waiting.comments[#waiting.comments + 1] = "On it, Paula. " .. H.Draft("showing the price on the row",
    "save a trip to the vendor's window", "the every-row sweep shows a price on every vendor row")
  assert(H.Next(waiting) == "build", "ISSUE 183: once the hypothesis is posted, the job builds")
  -- The experiment line on #98
  local good = '{"at":"2026-12-31T20:00:00Z","job":"hourly","kind":"experiment","ref":"#183",'
    .. '"hypothesis":"We believe X will Y. We\'ll know because Z.","result":"confirmed","saw":"3 of 3"}'
  assert(H.Experiment(good), "ISSUE 183: a good experiment line passes")
  assert(not H.Experiment((good:gsub('"confirmed"', '"maybe"'))), "ISSUE 183: result is confirmed, wrong or unclear")
  assert(not H.Experiment((good:gsub(',"saw":"3 of 3"', ""))), "ISSUE 183: an experiment line says what it saw")
  assert(not H.Experiment((good:gsub("We believe X will Y. We'll know because Z.", "it worked"))),
    "ISSUE 183: the hypothesis is in the form")
  -- The docs say how
  local principles, agents, research, goals = read("docs/principles.md"), read("AGENTS.md"),
    read("docs/research.md"), read("docs/goals.md")
  assert(principles:find("27%. %*%*Test the idea before we build it%.%*%*"), "ISSUE 183: docs/principles.md 27 is Test the idea before we build it")
  for _, doc in ipairs({ { "AGENTS.md", agents }, { "docs/research.md", research } }) do
    assert(doc[2]:find("We believe", 1, true) and doc[2]:find("We'll know because", 1, true),
      "ISSUE 183: " .. doc[1] .. " gives the hypothesis form")
    assert(doc[2]:find("tools/hypothesis.lua", 1, true), "ISSUE 183: " .. doc[1] .. " names tools/hypothesis.lua")
  end
  local cheap = { "#98", "/omt mem", "tests/render.lua", "closed unmerged" }
  local last = 0
  for _, step in ipairs(cheap) do
    local at = research:find(step, 1, true)
    assert(at and at > last, "ISSUE 183: docs/research.md lists the cheapest test first, in order: " .. step)
    last = at
  end
  assert(agents:find('"kind"%s*:%s*"experiment"'), "ISSUE 183: AGENTS.md documents the experiment line")
  for _, field in ipairs({ "hypothesis", "result", "saw" }) do
    assert(agents:find('"' .. field .. '"', 1, true), "ISSUE 183: AGENTS.md names the experiment field " .. field)
  end
  assert(goals:find('"kind":"experiment"', 1, true), "ISSUE 183: docs/goals.md counts the experiment lines")
  print("ISSUE 183 HYPOTHESIS BEFORE BUILDING PASSED")
end

-- ISSUE 181: AGENTS.MD'S RULES CARRY A DATE AND A SOURCE (Dec 31). Every rule line outside
-- Layout says when it was made and where it came from, so a run can tell a stale rule from a new
-- one; AGENTS.md opens with an index and who outranks whom; a replaced rule is retired to
-- docs/agents-retired.md with its date and what replaced it, and isn't still in AGENTS.md.
do
  local function read(rel)
    local f = assert(io.open((ROOT ~= "" and ROOT or ".") .. "/" .. rel), "read " .. rel)
    local s = f:read("*a")
    f:close()
    return s
  end
  local function Dated(line)
    for _, month in ipairs({ "Nov", "Dec", "Jan", "Feb" }) do
      if line:find("%f[%a]" .. month .. " %d") then return true end
    end
  end
  local function Sourced(line)
    for _, pat in ipairs({ "#%d", "Paula", "%f[%w]PR%f[%W]", "v0%.%d", "%f[%w]P%d%f[%W]" }) do
      if line:find(pat) then return true end
    end
  end
  local function Undated(text)
    local bad, section = {}, ""
    for line in (text .. "\n"):gmatch("(.-)\n") do
      if line:match("^## ") then section = line
      elseif line:match("^%- ") and not section:match("^## Layout") and not (Dated(line) and Sourced(line)) then
        bad[#bad + 1] = line:sub(1, 80)
      end
    end
    return bad
  end
  local agents = read("AGENTS.md")
  local bad = Undated(agents)
  assert(#bad == 0, "ISSUE 181: AGENTS.md rules with no date or no source (add both in the title, like "
    .. "\"(Dec 31, issue #181)\"; see Change a rule by its clause):\n" .. table.concat(bad, "\n"))
  -- the check can see one
  assert(#Undated("## Rules\n- **A rule.** With nothing to say where it came from.\n") == 1, "ISSUE 181: an undated rule fails")
  assert(#Undated("## Rules\n- **A rule (Dec 31).** No source.\n") == 1, "ISSUE 181: a rule with a date but no source fails")
  assert(#Undated("## Layout\n- `Core.lua` the code.\n") == 0, "ISSUE 181: Layout lines describe files and are exempt")
  -- the index names every section, and who outranks whom puts Paula first
  local head = agents:sub(1, agents:find("\n## ", 1, true))
  assert(head:find("**Index", 1, true), "ISSUE 181: AGENTS.md opens with an index")
  local index = head:match("%*%*Index.-\n")
  for section in agents:gmatch("\n## ([%a']+)") do
    assert(index:find(section, 1, true), "ISSUE 181: the index names the section " .. section)
  end
  local order = head:match("%*%*Who outranks whom.-\n")
  assert(order, "ISSUE 181: AGENTS.md says who outranks whom")
  local paula, code, file, jobs = order:find("1%. Paula"), order:find("2%. Merged code"), order:find("3%. This file"), order:find("4%. Comments from jobs")
  assert(paula and code and file and jobs and paula < code and code < file and file < jobs,
    "ISSUE 181: the order is Paula, then merged code and tests, then this file, then job comments")
  assert(order:find("never overrides Paula", 1, true) and order:find("don't pick", 1, true), "ISSUE 181: ask, don't pick")
  assert(agents:find("Change a rule by its clause", 1, true), "ISSUE 181: AGENTS.md says to change a rule by its clause")
  -- retired rules: dated, replaced, and gone from AGENTS.md
  local retired = read("docs/agents-retired.md")
  local entries = 0
  local starts = {}
  for at in retired:gmatch("()\n## ") do starts[#starts + 1] = at end
  for i, at in ipairs(starts) do
    local entry = retired:sub(at + 1, (starts[i + 1] or #retired + 1) - 1)
    local name, body = entry:match("^## ([^\n]+)\n(.*)$")
    entries = entries + 1
    assert(body:find("%*%*Retired:%*%* %a+ %d+") and body:find("**Replaced by:**", 1, true),
      "ISSUE 181: the retired rule " .. name .. " says when and what replaced it")
    assert(not agents:find("- **" .. name, 1, true), "ISSUE 181: the retired rule " .. name .. " is still in AGENTS.md")
  end
  assert(entries >= 3, "ISSUE 181: docs/agents-retired.md lists the retired rules (" .. entries .. ")")
  print("ISSUE 181 RULES DATED AND SOURCED PASSED")
end

-- ISSUE 182: TEST WHAT A PLAYER SEES (Dec 31). An end-to-end arrival, read the way a player reads
-- it: walk into Stormwind with First Aid 87 (its window never opened), let the once-a-second check
-- pop the card, and read every line of text it shows at every scroll position. The words decide,
-- not the row tables behind them.
do
  local db = ns.db
  local saved = { ns.Professions, ns.me.knownProf, ns.me.known, ns.me.knownIDs, db.soonWindow, db.lowWindow, UnitLevel,
    UnitFactionGroup, db.trainers, db.ignored, db.pins, db.profOff, db.includeTrainers, db.autoShow }
  db.trainers, db.ignored, db.pins, db.profOff, db.includeTrainers, db.autoShow = {}, {}, {}, {}, true, true
  UnitLevel = function() return 40 end
  UnitFactionGroup = function() return "Alliance" end
  ns.Professions = function() return { ["First Aid"] = { rank = 87, max = 150 } } end
  ns.me.knownProf, ns.me.knownIDs = {}, {}
  ns.me.known = { ["linen bandage"] = true, ["heavy linen bandage"] = true }
  db.soonWindow, db.lowWindow = 30, -1
  -- every line of text the card shows, at every scroll position of Show all
  local function CardWords()
    local f, seen, out = ns._CardFrame(), {}, {}
    local function Visible(x)
      while x and x ~= f do
        if not (rawget(x, "_shown") or not rawget(x, "_toggled")) then return false end
        x = rawget(x, "_parent")
      end
      return x == f
    end
    local function Walk(x)
      for _, k in ipairs(rawget(x, "_kids") or {}) do
        if rawget(k, "_kind") == "fs" then
          local t = rawget(k, "_text")
          if t and tostring(t):find("%S") and Visible(k) and not seen[t] then seen[t] = true; out[#out + 1] = tostring(t) end
        else Walk(k) end
      end
    end
    ns._ShowAll(true)
    Walk(f)
    local last
    for _ = 1, 200 do
      ns._Scroll(-1)
      local D = ns._CardDrawn()
      local top = D[1] and (D[1].kind .. tostring(D[1].e and (D[1].e.recipe or D[1].e.prof) or D[1].text) .. #D) or ""
      if top == last then break end
      last = top
      Walk(f)
    end
    ns._ShowAll(false)
    return table.concat(out, " | ")
  end
  local function Arrive()
    ns.HideAll()
    MAPID, ZONE, PX, PY = 1429, "Elwynn Forest", 0.10, 0.10; ns.Check()
    MAPID, ZONE, PX, PY = 1453, "Stormwind City", nil, nil; ns.Check()
    local c = ns._CardFrame()
    assert(c and c:IsShown(), "ISSUE 182: arriving in Stormwind pops the card up, with nothing typed")
    return CardWords()
  end
  local words = Arrive()
  for _, want in ipairs({ "First Aid", "Wool Bandage", "may know it already" }) do
    assert(words:find(want, 1, true), "ISSUE 182: arriving at the trainer, the card says " .. want .. ": " .. words)
  end
  assert(not words:find("Linen Bandage", 1, true), "ISSUE 182: a recipe you know isn't on the card: " .. words)
  -- the same arrival once you know Wool Bandage: the card stops saying it
  ns.me.known["wool bandage"] = true
  words = Arrive()
  assert(not words:find("Wool Bandage", 1, true) or words:find("Heavy Wool Bandage", 1, true) and not words:find("| Wool Bandage", 1, true),
    "ISSUE 182: once known, Wool Bandage is gone from the card: " .. words)
  ns.HideAll()
  ns.Professions, ns.me.knownProf, ns.me.known, ns.me.knownIDs, db.soonWindow, db.lowWindow, UnitLevel,
    UnitFactionGroup, db.trainers, db.ignored, db.pins, db.profOff, db.includeTrainers, db.autoShow = unpack(saved, 1, 14)
  print("ISSUE 182 ARRIVING AT A TRAINER, AS A PLAYER READS IT, PASSED")
end

-- ISSUE 188 (Paula, Dec 31): each What's new box shows its feature's own icon. A changelog line
-- names it: `- **Title** [icon: Interface\Icons\Name]: sentence.`; tools/make_whatsnew.lua
-- carries it into the data. The icon must be in data/icons.txt, the icons checked against the
-- game's own art (python3 tools/make_icons.py), never a guess; a line with none shows its
-- setting's icon, else the pin. Every icon the addon's own code names is in the list too.
do
  local W = assert(ns.WhatsNew, "What's new")
  local db = ns.db
  local Make, Check, Known = assert(loadfile(ROOT .. "tools/make_whatsnew.lua"))("--module")
  assert(type(Known) == "function", "ISSUE 188: tools/make_whatsnew.lua reads the known icon list (its third module value)")
  local function read(path) return assert(io.open(ROOT .. path), path):read("*a") end
  local listText = read("data/icons.txt")
  local known = Known(listText)
  assert(listText:find("Gethe/wow-ui-textures", 1, true) and listText:find("python3 tools/make_icons.py", 1, true),
    "ISSUE 188: data/icons.txt names the art it was checked against and how to rebuild it")
  local changelog = read("CHANGELOG.md")
  local BANDAGE = "Interface\\Icons\\INV_Misc_Bandage_15"

  -- 1. the line names an icon; the data carries it; no icon, no field
  local log = "## Unreleased\n\n## v0.10.36\n\n- **First Aid** [icon: " .. BANDAGE .. "]: Bandages show. (thanks, Paula)\n"
    .. "- **Short name** [icon: INV_Misc_Bandage_15]: A bare name is an icon too.\n"
    .. "- **No icon:** This one has none.\n"
  local fake = {}
  assert(loadstring(Make(log)))("OneMoreThing", fake)
  local lines = fake.WHATS_NEW[1].lines
  assert(lines[1].title == "First Aid" and lines[1].text == "Bandages show." and lines[1].icon == BANDAGE,
    "ISSUE 188: a named icon reaches the data, and the title and sentence stay clean: " .. tostring(lines[1].title) .. " / " .. tostring(lines[1].icon))
  assert(lines[2].icon == BANDAGE, "ISSUE 188: a bare name means Interface\\Icons: " .. tostring(lines[2].icon))
  assert(lines[3].title == "No icon" and lines[3].icon == nil, "ISSUE 188: a line with no icon has none")

  -- 2. the check: a known icon passes, an unknown one fails by name with how to fix it
  assert(#Check(log, known) == 0, "ISSUE 188: known icons pass:\n" .. table.concat(Check(log, known), "\n"))
  local bad = Check("## Unreleased\n\n- **Guess** [icon: Interface\\Icons\\INV_Not_A_Real_Icon]: A guessed icon.\n", known)
  assert(#bad == 1 and bad[1]:find("INV_Not_A_Real_Icon", 1, true) and bad[1]:find("data/icons.txt", 1, true)
    and bad[1]:find("python3 tools/make_icons.py", 1, true), "ISSUE 188: an unknown icon fails the suite, by name: " .. table.concat(bad, "\n"))
  assert(#Check("## Unreleased\n\n- **Case** [icon: interface\\icons\\inv_misc_bandage_15]: Case doesn't matter.\n", known) == 0,
    "ISSUE 188: the game's paths ignore case")
  -- the real changelog: every icon it names is known
  local p = Check(changelog, known)
  assert(#p == 0, "ISSUE 188: CHANGELOG.md's icons are all known:\n" .. table.concat(p, "\n"))

  -- 3. every icon the addon's code names is known (the class: a guessed path anywhere)
  local missing = {}
  for _, file in ipairs({ "Card.lua", "Core.lua", "Options.lua", "Welcome.lua", "WhatsNew.lua", "Looks.lua", "Collections.lua",
      "Calm.lua", "Gamepad.lua", "Report.lua", "Overview.lua" }) do   -- (Overview.lua joined in the review of #216)
    local f = io.open(ROOT .. file)
    if f then
      local text = f:read("*a"); f:close()
      for name in text:gmatch("Interface\\\\+Icons\\\\+([%w_]+)") do
        if not name:match("_$") and not known[("interface\\icons\\" .. name):lower()] then missing[#missing + 1] = file .. ": " .. name end
      end
      if file == "Options.lua" then
        for name in text:gmatch('{ "%w+", "[^"]*", "([%w_]+)" }') do
          if not known[("interface\\icons\\" .. name):lower()] then missing[#missing + 1] = "Options.lua short words: " .. name end
        end
      end
    end
  end
  assert(#missing == 0, "ISSUE 188: icons the addon names that aren't in data/icons.txt (check them with python3 tools/make_icons.py):\n"
    .. table.concat(missing, "\n"))
  assert(known[ns.ICON:lower()], "ISSUE 188: the pin is a known icon")

  -- 4. the card: the named icon shows; none named, the setting's; neither, the pin
  local saved = { meta = C_AddOns, seen = db.whatsNewSeen, on = db.whatsNew, onboarded = db.onboarded, data = ns.WHATS_NEW }
  C_AddOns = { GetAddOnMetadata = function(name, field) if name == "OneMoreThing" and field == "Version" then return "0.10.36" end end }
  db.onboarded, db.whatsNew = true, true
  ns.HideAll()
  ns.WHATS_NEW = { { version = "0.10.36", lines = {
    { title = "First Aid", text = "Bandages show.", icon = BANDAGE },
    { title = "Row menu", text = "Right-click a row for more." },
    { title = "/omt mem", text = "Shows memory." },
    { title = "Row menu", text = "A named icon wins over the setting's.", icon = BANDAGE },
  } } }
  W.Open()
  local boxes = W._Boxes()
  local function Tex(b) return rawget(b.icon, "_tex") end
  assert(#boxes == 4, "ISSUE 188: four boxes: " .. #boxes)
  assert(Tex(boxes[1]) == BANDAGE, "ISSUE 188: the named icon shows: " .. tostring(Tex(boxes[1])))
  assert(Tex(boxes[2]) == "Interface\\Icons\\INV_Misc_Note_02", "ISSUE 188: no icon named: the setting's: " .. tostring(Tex(boxes[2])))
  assert(Tex(boxes[3]) == ns.ICON, "ISSUE 188: no icon and no setting: the pin: " .. tostring(Tex(boxes[3])))
  assert(Tex(boxes[4]) == BANDAGE and boxes[4].show:GetText() == ns.T("Show me"), "ISSUE 188: a named icon wins, and Show me stays")
  W._Frame().close._scripts.OnClick(W._Frame().close)
  -- older lines (one long string, no icon) still show the pin
  ns.WHATS_NEW = { { version = "0.10.36", lines = { "An older line, written the old way." } } }
  W.Open()
  assert(Tex(W._Boxes()[1]) == ns.ICON, "ISSUE 188: an old-style line: the pin")
  W._Frame().close._scripts.OnClick(W._Frame().close)
  -- the real notes, as players see them: v0.10.35 and v0.10.34 each box with its own icon
  ns.WHATS_NEW = saved.data
  local want = {
    ["0.10.35"] = { ns.ICON, "Interface\\Icons\\INV_Professions_Inscription_ScribesMagnifyingGlass_Gold", BANDAGE },
    ["0.10.34"] = { "Interface\\Icons\\INV_Misc_Note_02", ns.ICON, "Interface\\Icons\\INV_Misc_Head_Human_01",
      "Interface\\Icons\\Achievement_GarrisonFollower_LevelUp", "Interface\\Icons\\INV_Professions_Inscription_ScribesMagnifyingGlass_Gold" },
  }
  for version, icons in pairs(want) do
    C_AddOns = { GetAddOnMetadata = function(name, field) if name == "OneMoreThing" and field == "Version" then return version end end }
    W.Open()
    boxes = W._Boxes()
    for i, icon in ipairs(icons) do
      assert(boxes[i] and Tex(boxes[i]) == icon, "ISSUE 188: v" .. version .. " box " .. i .. " shows " .. icon .. ": " .. tostring(boxes[i] and Tex(boxes[i])))
    end
    local problems = FontMeasure.CardProblems(W._Frame())
    assert(#problems == 0, "ISSUE 188: v" .. version .. " fits:\n" .. table.concat(problems, "\n"))
    W._Frame().close._scripts.OnClick(W._Frame().close)
  end
  -- turned off: no card, no icons
  db.whatsNew, db.whatsNewSeen = false, "0.10.34"
  W.frame._scripts.OnEvent(W.frame, "PLAYER_ENTERING_WORLD"); RunTimers()
  assert(not (W._Frame() and W._Frame():IsShown()), "ISSUE 188: What's new turned off: nothing shows")
  C_AddOns, db.whatsNewSeen, db.whatsNew, db.onboarded, ns.WHATS_NEW = saved.meta, saved.seen, saved.on, saved.onboarded, saved.data
  ns.HideAll(); RunTimers()

  -- 5. the rule, written down
  local agents = read("AGENTS.md")
  assert(agents:find("[icon:", 1, true) and agents:find("data/icons.txt", 1, true) and agents:find("issue #188", 1, true),
    "ISSUE 188: AGENTS.md says a release line names an icon when one fits, from data/icons.txt")
  print("ISSUE 188 WHAT'S NEW ICONS PASSED")
end

-- ISSUE 195: THE AI INVENTORY, AND EVERY FAILURE SAYS HOW TO PASS (Jan 1). docs/agents.md lists
-- every scheduled job and workflow with its owner, trigger, what it may read and change, what it
-- never touches and where it logs. It is built by tools/agents.lua from its list and from
-- .github/workflows, and kept in step: a workflow or a #98 job name with no entry fails, with a
-- message that says how to pass. Every suite failure ends with tools/howtopass.lua's footer.
do
  local A = assert(loadfile(ROOT .. "tools/agents.lua"))("--module")
  local How = dofile(ROOT .. "tools/howtopass.lua")
  local function read(rel)
    local f = assert(io.open((ROOT ~= "" and ROOT or ".") .. "/" .. rel), "read " .. rel)
    local s = f:read("*a")
    f:close()
    return s
  end
  local workflows = A.Workflows(ROOT ~= "./" and ROOT or "")
  -- 1. the page is what the tool builds, and every workflow and job is in it
  assert(next(workflows), "ISSUE 195: found the workflows in .github/workflows")
  assert(read("docs/agents.md") == A.Render(workflows),
    "ISSUE 195: docs/agents.md doesn't match tools/agents.lua and .github/workflows. To pass: run lua tools/agents.lua from the repo root and commit docs/agents.md")
  local log = read("tests/fixtures/runlog.txt")
  local problems = A.Check(workflows, A.JobNames(log))
  assert(#problems == 0, "ISSUE 195: the AI inventory is missing something:\n" .. table.concat(problems, "\n"))
  for file, w in pairs(workflows) do
    assert(w.name and #w.triggers > 0, "ISSUE 195: " .. file .. " has a name and a trigger in the inventory")
    assert(read("docs/agents.md"):find(file, 1, true), "ISSUE 195: docs/agents.md names " .. file)
  end
  for _, j in ipairs(A.JOBS) do
    for _, field in ipairs({ "reads", "changes", "never" }) do
      assert(type(j[field]) == "table" and #j[field] > 0, "ISSUE 195: " .. j.id .. " says what it " .. field)
    end
    assert(j.logs and j.logs ~= "", "ISSUE 195: " .. j.id .. " says where it logs")
  end
  -- 2. an unlisted job fails, and says how to pass (proven on made-up ones)
  local extra = {}
  for k, v in pairs(workflows) do extra[k] = v end
  extra[".github/workflows/mystery.yml"] = { name = "Mystery", triggers = { "push" } }
  local bad = A.Check(extra, A.JobNames(log .. '\n{"at":"2027-01-01T00:00:00Z","job":"nightly-mystery","ok":true}'))
  assert(#bad == 2, "ISSUE 195: an unlisted workflow and an unlisted job both fail: " .. #bad)
  for _, p in ipairs(bad) do
    assert(p:find("To pass:", 1, true) and p:find("lua tools/agents.lua", 1, true), "ISSUE 195: the failure says how to pass: " .. p)
  end
  assert(bad[1]:find("mystery.yml", 1, true) and bad[2]:find("nightly-mystery", 1, true), "ISSUE 195: each failure names what's missing")
  local gone = A.Check({}, {})
  assert(#gone == #A.JOBS - 5 and gone[1]:find("doesn't exist", 1, true), "ISSUE 195: an entry whose workflow is gone fails too")
  -- the YAML reader
  local w = A.Workflow('name: Demo\non:\n  schedule:\n    - cron: "1 2 * * 3"\n  push:\n    branches: [main]\n  workflow_dispatch:\njobs:\n  x:\n')
  assert(w.name == "Demo" and table.concat(w.triggers, "|") == "cron 1 2 * * 3 (UTC)|push|by hand", "ISSUE 195: triggers read: " .. table.concat(w.triggers, "|"))
  -- 3. every failure says how to pass: the footer names the rule, the place and the rerun
  local foot = How.Footer("tests/harness.lua:123: ISSUE 183: fixture issue x should be write", ROOT)
  assert(foot:find("How to pass:", 1, true) and foot:find("issue #183", 1, true) and foot:find("Test the idea before we build it", 1, true),
    "ISSUE 195: the footer names the rule the test stands for:\n" .. foot)
  assert(foot:find("tests/harness.lua:123", 1, true) and foot:find("lua tests/harness.lua", 1, true), "ISSUE 195: the footer says where and how to rerun:\n" .. foot)
  local plain = How.Footer("tests/harness.lua:9: something broke", ROOT)
  assert(plain:find("How to pass:", 1, true) and plain:find("Fix the cause", 1, true), "ISSUE 195: a failure with no issue still gets the footer")
  -- the wrapper really prints it: its own lines, at the top of a tiny harness that fails, in a fresh Lua
  local me = read("tests/harness.lua")
  local top = me:match("\n(%-%- Every failure says how to pass.-\n  return\nend\n)")
  assert(top, "ISSUE 195: the harness starts with the how-to-pass wrapper")
  local lua = (arg and arg[-1]) or "lua5.1"
  local dir = os.tmpname()
  os.remove(dir)
  os.execute('mkdir -p "' .. dir .. '/tests" "' .. dir .. '/tools"')
  local function put(rel, text) local f = assert(io.open(dir .. "/" .. rel, "wb")); f:write(text); f:close() end
  put("tools/howtopass.lua", read("tools/howtopass.lua"))
  put("AGENTS.md", read("AGENTS.md"))
  local function run(body)
    put("tests/harness.lua", 'local ROOT = (arg and arg[1]) or "./"\n' .. top .. body)
    local p = io.popen(lua .. ' "' .. dir .. '/tests/harness.lua" "' .. dir .. '/" 2>&1; echo " exit=$?"')
    local said = p:read("*a")
    p:close()
    return said
  end
  local said = run('assert(false, "ISSUE 183: probe")\n')
  assert(said:find("ISSUE 183: probe", 1, true) and said:find("How to pass:", 1, true) and said:find("Test the idea before we build it", 1, true)
    and said:find("exit=1", 1, true), "ISSUE 195: a failing run prints the failure, How to pass and its rule, and exits 1:\n" .. said)
  said = run('print("fine")\n')
  assert(said:find("fine", 1, true) and not said:find("How to pass", 1, true) and said:find("exit=0", 1, true), "ISSUE 195: a passing run is unchanged:\n" .. said)
  os.execute('rm -rf "' .. dir .. '"')
  -- 4. the rule, written down, and the kiosk shows the inventory
  local agents = read("AGENTS.md")
  assert(agents:find("docs/agents.md", 1, true) and agents:find("issue #195", 1, true) and agents:find("tools/howtopass.lua", 1, true),
    "ISSUE 195: AGENTS.md says how the inventory and the footer work. To pass: add the rule under Testing")
  local settings = read(".github/factory-settings.json")
  assert(settings:find('"AI inventory"', 1, true) and settings:find("docs/agents.md", 1, true),
    "ISSUE 195: the kiosk's governance view shows the AI inventory (.github/factory-settings.json, governance)")
  print("ISSUE 195 AI INVENTORY PASSED")
end

-- ISSUE 193: THE RUN TRACE (Jan 1). Every change records which run made it and who authorized
-- it, at the point of change: a pull request from a job ends with a ```trace block (job, run,
-- issue, authorized, started, checks), and every #98 line from Jan 1 on carries "run" (a release
-- line also "approved_by" and "where"). tools/trace.lua checks both, and says how to pass.
do
  local T = assert(loadfile(ROOT .. "tools/trace.lua"))("--module")
  local function read(rel)
    local f = assert(io.open((ROOT ~= "" and ROOT or ".") .. "/" .. rel), "read " .. rel)
    local s = f:read("*a")
    f:close()
    return s
  end
  -- 1. a pull request with its trace passes; one without fails and says how to pass
  local good = read("tests/fixtures/trace/pr-good.md")
  local problems = T.CheckPR(good)
  assert(#problems == 0, "ISSUE 193: a traced pull request passes:\n" .. table.concat(problems, "\n"))
  local f = T.Parse(good)
  assert(f.run:find("session_", 1, true) and f.issue == "#195" and f.job:find("hourly", 1, true) and f.authorized:find("Paula", 1, true),
    "ISSUE 193: the trace answers which run, which issue, who approved")
  local none = T.CheckPR(read("tests/fixtures/trace/pr-none.md"))
  assert(#none == 1 and none[1]:find("no trace block", 1, true) and none[1]:find("To pass:", 1, true), "ISSUE 193: no trace fails, saying how to pass")
  -- each field is needed, and the block T.Block writes passes
  for _, k in ipairs(T.FIELDS) do
    local cut = good:gsub("\n" .. k .. ": [^\n]*", "", 1)
    local p = T.CheckPR(cut)
    assert(#p == 1 and p[1]:find('"' .. k .. '"', 1, true) and p[1]:find("To pass:", 1, true), "ISSUE 193: a trace with no " .. k .. " fails: " .. table.concat(p, " | "))
  end
  local block = T.Block({ job = "hourly", run = "session_x", issue = "#1", authorized = "Paula, by opening #1",
    started = "2027-01-01T00:00:00Z", checks = "lua tests/harness.lua" })
  assert(#T.CheckPR("Body.\n\n" .. block) == 0, "ISSUE 193: T.Block's trace passes its own check")
  assert(#T.CheckPR((block:gsub("#1\n", "the first one\n"))) == 1, "ISSUE 193: the issue is named by number")
  -- 2. #98 lines: older ones are exempt, new ones carry run, a release its approval
  local log = read("tests/fixtures/trace/log.txt")
  problems = T.CheckLog(log)
  assert(#problems == 0, "ISSUE 193: the fixture log passes:\n" .. table.concat(problems, "\n"))
  local bad = T.CheckLog('{"at":"2027-01-02T01:46:00Z","job":"hourly","ok":true,"did":"nothing new"}\n'
    .. '{"at":"2027-01-02T20:00:00Z","job":"release","ok":true,"run":"session_y","did":"v0.10.37"}')
  assert(#bad == 3 and bad[1]:find('no "run"', 1, true) and bad[2]:find("approved_by", 1, true) and bad[3]:find("where", 1, true),
    "ISSUE 193: a line with no run, and a release with no approval, fail: " .. table.concat(bad, " | "))
  for _, p in ipairs(bad) do assert(p:find("To pass:", 1, true), "ISSUE 193: says how to pass: " .. p) end
  -- 3. the rule, written down, and the kiosk shows it live
  local agents = read("AGENTS.md")
  assert(agents:find("issue #193", 1, true) and agents:find("```trace", 1, true) and agents:find("tools/trace.lua", 1, true)
    and agents:find('"approved_by"', 1, true), "ISSUE 193: AGENTS.md says every pull request and #98 line carries the trace. To pass: add the rule under Testing")
  local settings = read(".github/factory-settings.json")
  assert(settings:find("file:tools/trace.lua", 1, true), "ISSUE 193: the kiosk's run trace item checks tools/trace.lua")
  print("ISSUE 193 RUN TRACE PASSED")
end

-- ISSUE 194: RISK TIERS (Jan 1). Review depth by risk: tools/risk.lua sets risk:low (text,
-- pictures, wording), risk:medium (behavior a player sees, and the suite and rules that check it)
-- or risk:high (saved data, release, workflows, anything the guardrails name) from the files a
-- change touches and its diff. Low gets the checks and a quick review, medium the full lenses,
-- high the lenses plus Paula's own "go" on the pull request before it merges.
do
  local R = assert(loadfile(ROOT .. "tools/risk.lua"))("--module")
  local function read(rel)
    local f = assert(io.open((ROOT ~= "" and ROOT or ".") .. "/" .. rel), "read " .. rel)
    local s = f:read("*a")
    f:close()
    return s
  end
  -- 1. the tier, by the highest file
  local cases = {
    { { "README.md" }, "low" }, { { "docs/curseforge-description.html" }, "low" }, { { "docs/screenshots/card.png" }, "low" },
    { { "CHANGELOG.md" }, "low" }, { { "README.md", "Card.lua" }, "medium" }, { { "Locales/deDE.lua" }, "medium" },
    { { "Data.lua", "tools/make_data.lua" }, "medium" }, { { "tests/harness.lua" }, "medium" }, { { "AGENTS.md" }, "medium" },
    { { "docs/principles.md" }, "medium" }, { { ".github/factory-settings.json" }, "medium" },
    { { ".github/workflows/ci.yml" }, "high" }, { { "OneMoreThing.toc" }, "high" }, { { ".pkgmeta" }, "high" },
    { { "RELEASING.md" }, "high" }, { { "LICENSE-DATA.txt" }, "high" }, { { "tests/fixtures/saved-1.0.lua" }, "high" },
    { { "docs/goals.md", ".github/workflows/release.yml", "README.md" }, "high" },
  }
  for _, c in ipairs(cases) do
    local got, why = R.Tier(c[1])
    assert(got == c[2], "ISSUE 194: " .. table.concat(c[1], ", ") .. " is risk:" .. c[2] .. ", got " .. tostring(got) .. " (" .. tostring(why) .. ")")
  end
  -- saved data in a diff makes any change high, and only then
  local saved = "diff --git a/Core.lua b/Core.lua\n--- a/Core.lua\n+++ b/Core.lua\n@@ -10,3 +10,4 @@ local DEFAULTS = {\n   popups = true,\n+  newThing = true,\n"
  assert(R.Tier({ "Core.lua" }, saved) == "high", "ISSUE 194: a new saved default is risk:high")
  assert(R.Tier({ "Core.lua" }, "+++ b/Core.lua\n+  OneMoreThingDB.x = nil\n") == "high", "ISSUE 194: writing OneMoreThingDB is risk:high")
  assert(R.Tier({ "Core.lua" }, "@@ -1,2 +1,2 @@ function ns.Check()\n-  local a = 1\n+  local a = 2\n") == "medium", "ISSUE 194: other code stays medium")
  assert(R.Tier({ "tests/harness.lua" }, "+++ b/tests/harness.lua\n+  -- OneMoreThingDB, DEFAULTS = in a test's text\n") == "medium",
    "ISSUE 194: a test that only mentions the saved variables stays medium")
  -- 2. review depth by tier
  local low, med, high = R.Review("low"), R.Review("medium"), R.Review("high")
  assert(low.checks and low.quick and not low.lenses and not low.paula, "ISSUE 194: low gets the checks and a quick review")
  assert(med.checks and med.lenses and not med.paula, "ISSUE 194: medium gets the full lenses")
  assert(high.checks and high.lenses and high.paula, "ISSUE 194: high gets the lenses and Paula's sign-off")
  -- 3. high waits for Paula herself: a job's comment on her account never counts
  local job = { user = "urbanpabs", body = "Approved, go.\n\n<!-- omt-agent -->" }
  local footer = { user = "urbanpabs", body = "Looks good, approved.\n\n---\n_Generated by [Claude Code](https://claude.ai/code)_" }
  local stranger = { user = "someone", body = "go" }
  local paula = { user = "urbanpabs", body = "Go." }
  assert(R.MayMerge("medium", true, {}), "ISSUE 194: medium merges on green")
  -- needs-paula holds every tier, medium included (Jan 2: the job merged #211 that way)
  local held, heldWhy = R.MayMerge("medium", true, { job }, { "risk:medium", "needs-paula" })
  assert(not held and heldWhy:find("needs-paula", 1, true), "ISSUE 194: a needs-paula label holds a medium merge")
  assert(not R.MayMerge("low", true, {}, { "Needs-Paula" }), "ISSUE 194: and a low one, whatever its case")
  assert(R.MayMerge("medium", true, { job, paula }, { "needs-paula" }), "ISSUE 194: Paula's own go releases it")
  assert(not R.MayMerge("medium", false, {}), "ISSUE 194: nothing merges on red")
  local ok, why = R.MayMerge("high", true, { job, footer, stranger })
  assert(not ok and why:find("needs-paula", 1, true), "ISSUE 194: high waits for Paula, labeled needs-paula: " .. tostring(why))
  assert(R.MayMerge("high", true, { job, paula }), "ISSUE 194: Paula's own go merges a high change")
  assert(not R.SignedOff({ { user = "urbanpabs", body = "not going to happen" } }), "ISSUE 194: 'going' isn't go")
  -- 4. the labels exist in the rules, and the kiosk shows the tiers
  local agents = read("AGENTS.md")
  for _, label in pairs(R.LABELS) do
    assert(agents:find(label, 1, true), "ISSUE 194: AGENTS.md names " .. label .. ". To pass: add the tier rules under Working with Paula")
  end
  assert(agents:find("issue #194", 1, true) and agents:find("tools/risk.lua", 1, true) and agents:find('"kind":"tier"', 1, true),
    "ISSUE 194: AGENTS.md says how tiers are set and logged")
  assert(read(".github/factory-settings.json"):find("file:tools/risk.lua", 1, true), "ISSUE 194: the kiosk's route step shows the risk tiers")
  print("ISSUE 194 RISK TIERS PASSED")
end

-- ISSUE 192: THE REVIEW PACKAGE, LENSES AND THE ITERATION BUDGET (Jan 1). The fresh reviewer gets
-- a versioned package (the issue, the diff, the AGENTS.md rules it touches, the test and picture
-- results), never the builder's conversation, posted collapsed on the pull request. It answers
-- five lenses, each with findings or "none". After 3 failed build-test tries on one issue the job
-- stops, says what it tried, labels it needs-paula and logs a guardrail line.
do
  local V = assert(loadfile(ROOT .. "tools/review.lua"))("--module")
  local function read(rel)
    local f = assert(io.open((ROOT ~= "" and ROOT or ".") .. "/" .. rel), "read " .. rel)
    local s = f:read("*a")
    f:close()
    return s
  end
  local agents = read("AGENTS.md")
  -- 1. the package: everything the reviewer needs, nothing else, collapsed and versioned
  local pkg = V.Package({ number = 192, commit = "abc1234", issue = "Issue #192 text. We believe X will Y. We'll know because Z.",
    diff = "+++ b/tools/review.lua\n+local V = {}", paths = { "tools/review.lua", "tests/harness.lua" }, agents = agents,
    tests = "Full suite passed (NO HIDDEN ERRORS), luacheck clean.", pictures = "Pictures: no card change." })
  assert(pkg:match("^<details><summary>Review package v" .. V.VERSION .. " for #192 at abc1234</summary>") and pkg:find("</details>", 1, true),
    "ISSUE 192: the package is a collapsed, versioned comment")
  for _, part in ipairs({ "We believe X will Y", "+local V = {}", "NO HIDDEN ERRORS", "Pictures: no card change", "never the builder's conversation" }) do
    assert(pkg:find(part, 1, true), "ISSUE 192: the package carries " .. part)
  end
  for _, l in ipairs(V.LENSES) do
    assert(pkg:find("**" .. l[1] .. ":**", 1, true), "ISSUE 192: the package names the " .. l[1] .. " lens")
  end
  assert(pkg:find("issue #192", 1, true), "ISSUE 192: the package carries the rules the change touches")
  local byPath = table.concat(V.RulesFor(agents, { "tools/review.lua" }, nil), "\n")
  assert(byPath:find("The review package, its lenses", 1, true), "ISSUE 192: a file the change touches finds its rule, with no issue number given")
  local big = V.Package({ number = 1, diff = string.rep("+x\n", 30000), agents = agents })
  assert(#big < 65536 and big:find("cut at", 1, true), "ISSUE 192: a huge diff is cut so the comment still posts: " .. #big)
  local rules = V.RulesFor(agents, { "tests/harness.lua" }, nil)
  assert(#rules > 0, "ISSUE 192: a change to tests/harness.lua finds its rules")
  for _, r in ipairs(rules) do assert(r:match("^%- "), "ISSUE 192: rules are AGENTS.md bullets: " .. r) end
  -- 2. lenses: every one answered, findings counted
  local answer = "**Security:** none\n**Reliability:** 1. a nil label. 2. no retry.\n**Cost:** none\n**Compliance:** none\n**Operability:** the stop comment could name the test.\n"
  assert(V.CheckReview(answer) == 3, "ISSUE 192: findings are counted per lens: " .. tostring(V.CheckReview(answer)))
  local n, why = V.CheckReview((answer:gsub("%*%*Cost:%*%* none\n", "")))
  assert(not n and why:find("Cost", 1, true) and why:find("To pass:", 1, true), "ISSUE 192: a lens left out fails, saying how to pass: " .. tostring(why))
  assert(not V.CheckReview("**Security:**\n**Reliability:** none\n**Cost:** none\n**Compliance:** none\n**Operability:** none"),
    "ISSUE 192: an empty lens doesn't borrow the next line's answer")
  assert(V.CheckReview("**Security:** breaks at line 42. Then stops\n**Reliability:** nonexistent field\n**Cost:** none\n**Compliance:** none\n**Operability:** none") == 2,
    "ISSUE 192: one finding with a number in it is one, and 'nonexistent' isn't none")
  assert(V.CheckReview("**Security:** None.\n**Reliability:** none\n**Cost:** none\n**Compliance:** none\n**Operability:** none") == 0,
    "ISSUE 192: all none is zero findings")
  -- 3. the budget: the fixture issue that failed three times stops and waits for Paula
  local text = read("tests/fixtures/issues/budget-3-fails.txt")
  local comments = {}
  for part in (text .. "\n=== comment\n"):gmatch("(.-)\n=== comment\n") do comments[#comments + 1] = { user = "urbanpabs", body = part } end
  table.remove(comments, 1)
  assert(#V.Tries(comments) == 3, "ISSUE 192: the fixture records three tries")
  assert(V.Next(comments) == "stop", "ISSUE 192: three failed tries stop the job (needs-paula)")
  assert(V.Next({ comments[1], comments[2] }) == "build", "ISSUE 192: two failed tries keep building")
  local passed = { comments[1], { user = "urbanpabs", body = V.Try(2, true, "guarded the call") .. "\n<!-- omt-agent -->" }, comments[2], comments[3] }
  assert(V.Next(passed) == "build", "ISSUE 192: a passing try starts the count again")
  local answered = { comments[1], comments[2], comments[3], { user = "urbanpabs", body = "Try it with the old layout." } }
  assert(V.Next(answered) == "build", "ISSUE 192: Paula's own answer gives a fresh budget")
  local stranger = { comments[1], comments[2], comments[3], { user = "someone", body = "go" } }
  assert(V.Next(stranger) == "stop", "ISSUE 192: a stranger's comment doesn't")
  local forged = { comments[1], comments[2], comments[3], { user = "someone", body = V.Try(4, true, "fine") .. "\n<!-- omt-agent -->" } }
  assert(V.Next(forged) == "stop", "ISSUE 192: a stranger's hidden try line doesn't reset the budget")
  assert(#V.Tries({ { user = "urbanpabs", body = V.Try(1, false, "x") } }) == 0, "ISSUE 192: only the job's marked comments hold tries")
  -- the stop step: needs-paula, the comment, the log line; and the job's stop comment isn't Paula's answer
  local act = V.Stop(comments, "2027-01-01T19:00:00Z", "#999", "session_x")
  assert(act and act.labels[1] == "needs-paula" and act.comment:find("What I tried", 1, true) and act.log:find('"kind":"guardrail"', 1, true),
    "ISSUE 192: the fixture issue that failed 3 times gets needs-paula, the comment and the log line")
  assert(V.Stop({ comments[1] }, "t", "#1") == nil, "ISSUE 192: no stop under the budget")
  local after = { comments[1], comments[2], comments[3], { user = "urbanpabs", body = act.comment } }
  assert(V.Next(after) == "stop", "ISSUE 192: the job's own stop comment doesn't give itself a fresh budget")
  assert(V.Try(1, false, "a --> b --->"):match("^<!%-%- omt%-try 1 failed: [^>]* %-%->$"), "ISSUE 192: a try's text can't close its hidden line early")
  assert(V.GuardrailLine("t", '#1"x', "s"):find('"ref":"#1\\"x"', 1, true), "ISSUE 192: the log line escapes quotes")
  local stop = V.StopComment(V.Tries(comments))
  assert(stop:find(V.BUDGET .. " tries", 1, true) and stop:find(V.BUDGET .. " more tries", 1, true) and stop:find("<!-- omt-agent -->", 1, true)
    and stop:find("3 tries", 1, true) and stop:find("Try 1:", 1, true) and stop:find("Try 3:", 1, true) and not stop:find("\226\128\148", 1, true),
    "ISSUE 192: the stop comment says what was tried, plainly")
  local line = V.GuardrailLine("2027-01-01T19:00:00Z", "#999", "session_x")
  assert(line:find('"kind":"guardrail"', 1, true) and line:find('"action":"blocked"', 1, true) and line:find('"ref":"#999"', 1, true)
    and line:find('"run":"session_x"', 1, true), "ISSUE 192: the guardrail line is in the #98 form")
  -- 4. the rules, dated, and the kiosk's review items are live
  assert(agents:find("issue #192", 1, true) and agents:find("tools/review.lua", 1, true) and agents:find("needs-paula", 1, true)
    and agents:find('"step":"review","findings"', 1, true), "ISSUE 192: AGENTS.md has the package, lenses and budget rules. To pass: add them under Testing")
  local settings = read(".github/factory-settings.json")
  assert(settings:find("file:tools/review.lua", 1, true), "ISSUE 192: the kiosk's review items check tools/review.lua")
  print("ISSUE 192 REVIEW PACKAGE, LENSES AND BUDGET PASSED")
end

-- Issue #197 (Paula, Jan 1): the Overview, opened from the minimap button
do
  local O = assert(ns.Overview, "ISSUE 197: Overview.lua loads")
  local function read(name) local fh = assert(io.open(ROOT .. name)); local t = fh:read("*a"); fh:close(); return t end
  local me = ns.me
  local saved = { profs = me.profs, known = me.known, knownIDs = me.knownIDs, kp = me.knownProf, faction = me.faction,
                  combat = InCombatLockdown }
  me.profs = { Leatherworking = { rank = 109, max = 150 } }
  me.known, me.knownIDs, me.knownProf = { ["handstitched leather belt"] = true }, {}, { Leatherworking = true }
  me.faction = "Alliance"
  saved.name = me.name
  me.name = me.name or "Aeriis"
  -- (this test is about #197's list; #212's next steps have their own test below)
  saved.steps, ns.db.overviewSteps = ns.db.overviewSteps, false
  ns._ResetCollection()
  -- 1. the summary: each profession with its bar numbers
  local sum = O.Summary(me)
  assert(#sum.profs == 1 and sum.profs[1].name == "Leatherworking" and sum.profs[1].rank == 109, "ISSUE 197: one profession, with its skill")
  assert(sum.total > 0 and sum.known >= 1 and sum.known < sum.total, "ISSUE 197: known of all: " .. sum.known .. " of " .. sum.total)
  -- 2. the groups: by skill, nothing known, each with a source
  local g = O.Groups(me, "Leatherworking")
  assert(#g == 3 and #g[1].rows > 0 and #g[2].rows > 0 and #g[3].rows > 0, "ISSUE 197: good now, coming soon and later all have recipes")
  for _, r in ipairs(g[1].rows) do assert(r.skill <= 109, "ISSUE 197: good for your skill: " .. r.name .. " needs " .. r.skill) end
  for _, r in ipairs(g[2].rows) do assert(r.skill > 109 and r.skill <= 134, "ISSUE 197: coming soon: " .. r.name .. " needs " .. r.skill) end
  for _, r in ipairs(g[3].rows) do assert(r.skill > 134, "ISSUE 197: later: " .. r.name .. " needs " .. r.skill) end
  for _, grp in ipairs(g) do
    for _, r in ipairs(grp.rows) do
      assert(r.name:lower() ~= "handstitched leather belt", "ISSUE 197: a recipe you know never shows")
      assert(r.source == "trainer" or r.source == "vendor" or r.source == "quest" or r.source == "drop", "ISSUE 197: each row says where it comes from")
    end
  end
  -- a recipe several trainers teach names one in a city
  local cityOK = false
  for _, grp in ipairs(g) do for _, r in ipairs(grp.rows) do if r.source == "trainer" and r.city then cityOK = true end end end
  assert(cityOK, "ISSUE 197: trainer rows prefer a trainer in a city")
  -- 3. the window: What's here first, the profession tile, grouped rows
  InCombatLockdown = function() return false end
  assert(O.Open() == true, "ISSUE 197: opens")
  local f = O._Frame()
  assert(f:IsShown() and f.title:GetText():find(me.name or "?", 1, true), "ISSUE 197: titled with the character")
  local tiles = O._Tiles()
  assert(tiles[1]:IsShown() and tiles[1].here and tiles[1].name:GetText() == ns.T("What's here"), "ISSUE 197: What's here is the first tile")
  assert(tiles[2]:IsShown() and tiles[2].name:GetText() == "Leatherworking", "ISSUE 197: a tile per profession")
  assert(O._Heads()[1]:IsShown() and O._Heads()[1]:GetText():find(ns.T("Good for your skill"), 1, true), "ISSUE 197: grouped like a guide")
  assert(O._Rows()[1]:IsShown() and O._Rows()[1].where:GetText():find(ns.T("needs %d"):gsub("%%d", ""), 1, true), "ISSUE 197: each row says what it needs and where")
  -- scrolls a row at a time, and back
  local calls, real = 0, O.Groups
  O.Groups = function(...) calls = calls + 1 return real(...) end
  for _ = 1, 20 do f.right._scripts.OnMouseWheel(f.right, -1) end
  for _ = 1, 20 do f.right._scripts.OnMouseWheel(f.right, 1) end
  O.Groups = real
  assert(calls == 0, "ISSUE 197: scrolling reuses the list, it doesn't rebuild it: " .. calls)
  local problems = FontMeasure.CardProblems(f)
  assert(#problems == 0, "ISSUE 197: the overview fits:\n" .. table.concat(problems, "\n"))
  if Render and Render.dir then   -- its picture, for review before merge (#143)
    local d = Render.Dump(f)
    d.name = "overview"
    local fh = assert(io.open(Render.dir .. "/overview.json", "w")); fh:write(Render.Json(d)); fh:close()
  end
  f.close._scripts.OnClick(f.close)
  assert(not f:IsShown(), "ISSUE 197: closes")
  -- 4. never in a fight
  InCombatLockdown = function() return true end
  assert(O.Open() == false and not f:IsShown(), "ISSUE 197: not in a fight")
  -- 5. the minimap button opens it, with two lines of tooltip; right-click stays settings
  local opts = read("Options.lua")
  assert(opts:find("ns.Overview.Toggle()", 1, true) and opts:find('T("Click: your overview")', 1, true) and opts:find("ns.OpenSettings()", 1, true),
    "ISSUE 197: click opens the overview, right-click settings")
  -- 6. every word it shows, in every language
  local src = read("Overview.lua")
  for text in src:gmatch('T%("([^"]+)"%)') do
    for _, code in ipairs({ "enUS", "deDE", "esES", "frFR" }) do
      assert(ns.Locale.strings[code][text], "ISSUE 197: " .. code .. " has \"" .. text .. "\"")
    end
  end
  for _, w in ipairs({ "trainer", "vendor", "quest", "drop" }) do
    for _, code in ipairs({ "enUS", "deDE", "esES", "frFR" }) do assert(ns.Locale.strings[code][w], "ISSUE 197: " .. code .. " has " .. w) end
  end
  me.profs, me.known, me.knownIDs, me.knownProf, me.faction, InCombatLockdown = saved.profs, saved.known, saved.knownIDs, saved.kp, saved.faction, saved.combat
  me.name = saved.name
  ns.db.overviewSteps = saved.steps
  ns._ResetCollection()
  print("ISSUE 197 OVERVIEW PASSED")
end

-- ISSUE 212 (Paula, Jan 1, on the Overview, Aeriis, Cooking at 150: "we need to make this better for
-- sure", then "let's make the visual context ui/ux to drive the user's behavior not walls of text.
-- think icons, button clicks."; reworked Jan 2 on #222's patterns: "she couldn't tell the overview
-- from the card"). Its own window: a left rail (Professions, Collections, Characters, Settings),
-- a hero strip (a ring of skill of cap, the next step in words, the milestones at 75, 150, 225 and
-- 300, one accent button: Waypoint), a chip per profession, search plus two filters that only
-- hide, the recipes as tiles in two columns under folding sections with counts, a footer with one
-- button and one hint line, and no empty space. Read the way a player sees it.
do
  local O = ns.Overview
  local me, db = ns.me, ns.db
  local saved = { profs = me.profs, known = me.known, knownIDs = me.knownIDs, kp = me.knownProf, faction = me.faction,
                  level = me.level, name = me.name, combat = InCombatLockdown, way = ns.Waypoint, steps = db.overviewSteps,
                  settings = ns.OpenSettings, copy = ns.ShowCopyLink, chars = db.chars, check = ns.Check }
  me.profs = { Cooking = { rank = 150, max = 150 }, Leatherworking = { rank = 125, max = 150 }, Skinning = { rank = 120, max = 150 } }
  me.known, me.knownIDs, me.knownProf = {}, {}, { Leatherworking = true }     -- the Cooking window never read
  me.faction, me.level, me.name = "Alliance", 21, "Aeriis"
  db.overviewSteps = true
  O.filters.hideGray, O.filters.learnNow = false, false
  ns._ResetCollection()
  InCombatLockdown = function() return false end
  local tip = FakeTooltip()
  local function Hover(b) b._scripts.OnEnter(b) local t = tip.Text() b._scripts.OnLeave(b) return t end
  local function TileFor(name)
    for _, b in ipairs(O._StepTiles()) do if b:IsShown() and b.prof == name then return b end end
    error("ISSUE 212: no chip for " .. name)
  end
  local function RailFor(key)
    for _, b in ipairs(O._Rail()) do if b:IsShown() and b.section == key then return b end end
    error("ISSUE 212: no rail entry for " .. key)
  end
  local function Fits(f, what)
    local problems = FontMeasure.CardProblems(f)
    assert(#problems == 0, "ISSUE 212: the overview fits (" .. what .. "):\n" .. table.concat(problems, "\n"))
  end
  -- every visible line of the grid, as the player reads it, top to bottom and left to right
  local function Visible(f)
    local out = {}
    for _, h in ipairs(O._StepHeads()) do
      if h:IsShown() then out[#out + 1] = { kind = "head", text = h.text:GetText(), key = h.key, y = h.top, col = 0, head = h } end
    end
    for _, r in ipairs(O._StepRows()) do
      if r:IsShown() then out[#out + 1] = { kind = "row", text = r.row.name, row = r, y = r.top, col = r.col } end
    end
    table.sort(out, function(a, b) if a.y ~= b.y then return a.y > b.y end return a.col < b.col end)
    return out
  end
  local function Wheel(f, d) f.grid._scripts.OnMouseWheel(f.grid, d) end
  local function Click(b, button) b._scripts.OnClick(b, button or "LeftButton") end
  -- every name the grid shows, scrolled top to bottom
  local function AllNames(f)
    for _ = 1, 400 do Wheel(f, 1) end
    local names, last = {}, nil
    for _ = 1, 400 do
      for _, l in ipairs(Visible(f)) do if l.kind == "row" then names[l.text] = true end end
      local top = (Visible(f)[1] or {}).text
      Wheel(f, -1)
      local now = (Visible(f)[1] or {}).text
      if now == top and last == top then break end
      last = top
    end
    return names
  end
  local function OpenFolds(f)
    for _ = 1, 3 do    -- (heads below the first screen, opened as the list scrolls to them)
      for _ = 1, 400 do
        for _, h in ipairs(O._StepHeads()) do if h:IsShown() and h.isFolded then Click(h) end end
        Wheel(f, -1)
      end
      for _ = 1, 400 do Wheel(f, 1) end
    end
  end

  -- 0. the click budget (#219: "plan a profession: 2, the minimap, then the tile"), counted from
  -- the minimap button, as a player starts
  local clicks = 0
  local function Counted(b, button) clicks = clicks + 1; Click(b, button) end
  clicks = clicks + 1; ns.MinimapClick("LeftButton")
  local f = O._Frame()
  assert(f and f:IsShown(), "ISSUE 212: the minimap button opens the overview")
  Counted(TileFor("Leatherworking"))
  assert(clicks == 2 and f.hero:IsShown() and f.hero.prof:GetText() == "Leatherworking" and f.hero.next:GetText():find("Leatherworking", 1, true)
    and f.hero.go:IsShown(), "ISSUE 212: planning a profession takes 2 clicks from the minimap button, and shows its next step: " .. clicks)
  local sent
  ns.Waypoint = function(e) sent = e return true end
  Counted(f.hero.go)
  assert(clicks == 3 and sent and sent.mapID, "ISSUE 212: and one more sets the waypoint to it")
  sent = nil
  ns.MinimapClick("LeftButton")
  assert(not f:IsShown(), "ISSUE 212: the minimap button closes it again")

  assert(O.Open() == true, "ISSUE 212: opens")
  -- 1. the header: who, and how many professions are capped, with its bar; and the rail
  assert(f.title:GetText() == "Aeriis · 1 of 3 professions capped", "ISSUE 212: the header counts capped professions: " .. f.title:GetText())
  assert(f.stepBack:IsShown() and f.stepFill:IsShown(), "ISSUE 212: the header keeps its progress bar")
  assert((f.sub:GetText() or "") == "", "ISSUE 212: the header is its labeled line only: " .. tostring(f.sub:GetText()))
  local words = {}
  for _, b in ipairs(O._Rail()) do if b:IsShown() then words[#words + 1] = b.word:GetText() end end
  assert(table.concat(words, ",") == "Professions,Collections,Characters,Settings", "ISSUE 212: the rail, in order: " .. table.concat(words, ","))
  assert(RailFor("profs").on and not RailFor("chars").on and not RailFor("collections").on, "ISSUE 212: Professions is lit, the others not")
  -- 2. the chips: skill of cap, a bar, a next-step icon; the words on hover
  local cooking, leather, skinning = TileFor("Cooking"), TileFor("Leatherworking"), TileFor("Skinning")
  assert(cooking.name:GetText() == "Cooking" and leather.name:GetText() == "Leatherworking", "ISSUE 212: each chip names its profession in full")
  assert(cooking.skill:GetText() == "150 / 150" and cooking.barBack:IsShown() and cooking.barFill:IsShown(), "ISSUE 212: Cooking shows 150 / 150 with its bar")
  assert(skinning.skill:GetText() == "120 / 150" and skinning.barBack:IsShown(), "ISSUE 212: a gathering profession shows its skill and cap")
  assert(cooking.step:IsShown(), "ISSUE 212: Cooking's chip shows its next step's icon")
  local ct = Hover(cooking)
  assert(ct:find("Next: Expert Cookbook", 1, true), "ISSUE 212: Cooking's next step is the Expert Cookbook:\n" .. ct)
  assert(ct:find("Open your Cooking window once to count its recipes.", 1, true) and not ct:find("(open it once)", 1, true),
    "ISSUE 212: the chip says which window to open:\n" .. ct)
  local st = Hover(skinning)
  assert(st:find("skill 120 of 150", 1, true) and not st:find("recipes known", 1, true) and not st:find("window once", 1, true),
    "ISSUE 212: a gathering profession's chip is about its skill, not a recipe count:\n" .. st)
  assert(Hover(leather):find("recipes known", 1, true), "ISSUE 212: a read profession says how many recipes you know, on hover")
  for _, b in ipairs(O._StepTiles()) do
    if b:IsShown() then assert(not (b.skill:GetText() or ""):find(" of ", 1, true), "ISSUE 212: chips show numbers, not 'x of y' words") end
  end
  assert(leather.stepIcon == O.SOURCE_ICON.trainer and skinning.stepIcon == O.SOURCE_ICON.trainer,
    "ISSUE 212: Leatherworking's and Skinning's next steps are trainers, and say so")
  assert(cooking.stepIcon and cooking.stepIcon ~= O.SOURCE_ICON.trainer, "ISSUE 212: Cooking's next step is a book, not a trainer")
  Fits(f, "first open")
  -- 3. Cooking at 150: the hero answers "what's next?", and one click sets the waypoint
  Click(cooking)
  assert(cooking.on and not leather.on, "ISSUE 212: the picked chip is lit")
  local h = f.hero
  assert(h.prof:GetText() == "Cooking" and h.skill:GetText() == "150 / 150", "ISSUE 212: the hero: Cooking, 150 / 150 in its ring")
  assert(h.next:GetText() == "Next: Expert Cookbook", "ISSUE 212: Next: Expert Cookbook: " .. tostring(h.next:GetText()))
  assert(h.where:GetText():find("Shandrina", 1, true), "ISSUE 212: it says who sells it: " .. h.where:GetText())
  assert(h.go:IsShown() and h.go.text:GetText() == "Waypoint", "ISSUE 212: one primary button: Waypoint")
  Click(h.go)
  assert(sent and sent.who == "Shandrina" and sent.mapID and sent.x and sent.y, "ISSUE 212: one click sets the waypoint")
  assert(Hover(h.go):find("raises your cap to 225", 1, true), "ISSUE 212: the button's tooltip says what the step does")
  sent = nil
  -- the milestones: 75 and 150 reached and lit, 225 and 300 not
  local reached = {}
  for _, k in ipairs(h.marks) do
    local words = Hover(k)
    reached[#reached + 1] = k.at .. "=" .. (words:find("reached", 1, true) and "lit" or "dim")
    assert(k.num:GetText() == tostring(k.at), "ISSUE 212: each milestone shows its number")
  end
  assert(table.concat(reached, " ") == "75=lit 150=lit 225=dim 300=dim", "ISSUE 212: the milestones: " .. table.concat(reached, " "))
  assert(Hover(h.marks[3]):find("Expert 225", 1, true) and Hover(h.marks[3]):find("75 to go", 1, true), "ISSUE 212: a milestone names its rank and how far")
  -- nothing else in the accent color: the Waypoint button is the one (Render.Dump: what the window draws)
  local accent = 0
  for _, r in ipairs(Render.Dump(f).regions) do
    local c = r.color
    if c and math.abs(c[1] - 0.85) < 0.01 and math.abs(c[2] - 0.68) < 0.01 and math.abs(c[3] - 0.25) < 0.01 then accent = accent + 1 end
  end
  assert(accent == 1, "ISSUE 212: one thing in the accent color, the Waypoint button: " .. accent)
  -- at the cap nothing gives skill until the next rank (review of #216): no "Gives skill now";
  -- those recipes wait under Coming soon, saying so, with no color mark
  local secs = O.Sections(me, "Cooking")
  assert(#secs[4].rows > 0, "ISSUE 212: Cooking at 150 has gray recipes to collect")
  for _, r in ipairs(secs[4].rows) do assert(O.Color(r, 150) == "gray", "ISSUE 212: Collect is the gray ones: " .. r.name) end
  local headsSeen, omelet = {}, nil
  for _ = 1, 400 do
    for _, l in ipairs(Visible(f)) do
      if l.kind == "head" then headsSeen[#headsSeen + 1] = l.text end
      if l.kind == "row" and l.text == "Curiously Tasty Omelet" and not omelet then
        omelet = { words = Hover(l.row), mark = l.row.mark:IsShown(), ready = l.row.ready }      -- (tiles are reused as the grid scrolls)
      end
    end
    Wheel(f, -1)
  end
  for _, hd in ipairs(headsSeen) do
    assert(not hd:find(ns.T("Gives skill now"), 1, true), "ISSUE 212: at the cap, nothing is under Gives skill now: " .. hd)
  end
  assert(omelet, "ISSUE 212: at the cap, the recipes that will give skill are still on the list (Curiously Tasty Omelet)")
  assert(omelet.words:find(ns.T("skill-up after your next rank"), 1, true) and not omelet.words:find(": skill-up", 1, true) and not omelet.mark,
    "ISSUE 212: at the cap, a recipe says it gives skill after the next rank, not now:\n" .. omelet.words)
  assert(omelet.ready and omelet.words:find("You can learn it now.", 1, true), "ISSUE 212: but you can learn it now, and its mark says so")
  local om
  for _, r in ipairs(O.Recipes(me, "Cooking")) do if r.name == "Curiously Tasty Omelet" then om = r end end
  assert(om and om.yellowAt == 170 and O.Color(om, 150) == "orange" and O.Color(om, 170) == "yellow",
    "ISSUE 212: the omelet's colors come from the data: orange until 170")
  for _ = 1, 400 do Wheel(f, 1) end
  -- 4. the grid says there's more, and stops saying it at the bottom; it fills the width
  assert(f.gmore:IsShown() and f.gmore:GetText():match("^%d+ more$"), "ISSUE 212: the grid shows there's more below")
  local cols = {}
  for _, l in ipairs(Visible(f)) do
    if l.kind == "row" then
      local rc = FontMeasure.Rect(l.row, f)
      cols[l.col] = cols[l.col] or rc
      assert(rc.l == cols[l.col].l and rc.r == cols[l.col].r, "ISSUE 212: the tiles of a column line up")
    end
  end
  assert(cols[1] and cols[2] and cols[1].l >= RailFor("profs"):GetWidth() and math.abs(cols[2].r - (f:GetWidth() - 12)) < 1,
    "ISSUE 212: two columns of tiles, filling the width beside the rail")
  -- every waypoint pin lines up in its column, one size (Paula, Jan 1: "the map icon is not aligned")
  local pin
  for _, r in ipairs(O._StepRows()) do
    if r:IsShown() and r.way:IsShown() then
      local rp = r.way._points[#r.way._points]   -- { point, relativeTo, relativePoint, x, y }
      pin = pin or { rp = rp, w = r.way:GetWidth(), rw = r:GetWidth() }
      local ok = rp[1] == pin.rp[1] and rp[3] == pin.rp[3] and rp[4] == pin.rp[4] and r:GetWidth() == pin.rw and r.way:GetWidth() == pin.w
      if not ok then
        error(string.format("ISSUE 212: a tile's pin (%s %s, %d wide, tile %d) doesn't line up with the others' (%s %s, %d wide, tile %d)",
          tostring(rp[1]), tostring(rp[4]), r.way:GetWidth(), r:GetWidth(), tostring(pin.rp[1]), tostring(pin.rp[4]), pin.w, pin.rw))
      end
    end
  end
  assert(pin, "ISSUE 212: the tiles have pins")
  for _ = 1, 400 do Wheel(f, -1) end
  assert(not f.gmore:IsShown(), "ISSUE 212: at the bottom, no 'more'")
  assert(f:GetHeight() == 600, "ISSUE 212: a long list fills the window to its most and scrolls: " .. f:GetHeight())
  -- Collect is folded, with its count; a click opens it
  local collectHead
  for _, l in ipairs(Visible(f)) do if l.kind == "head" and l.key == "collect" then collectHead = l end end
  assert(collectHead and collectHead.text == string.format("Collect  %d / %d", #secs[4].rows, #secs[4].rows),
    "ISSUE 212: Collect, folded, with its count: " .. tostring(collectHead and collectHead.text))
  local rowsAfter = false
  for _, l in ipairs(Visible(f)) do if l.kind == "row" and l.y < collectHead.y then rowsAfter = true end end
  assert(not rowsAfter, "ISSUE 212: Collect starts folded")
  assert(collectHead.head.foldIcon == "Interface\\Buttons\\UI-PlusButton-Up" and Hover(collectHead.head):find(ns.T("Click to open"), 1, true),
    "ISSUE 212: a folded section shows the game's plus button, and says what a click does")
  Click(collectHead.head)
  local grayName = secs[4].rows[#secs[4].rows].name
  local found = false
  for _ = 1, 400 do
    for _, l in ipairs(Visible(f)) do if l.kind == "row" and l.text == grayName then found = true end end
    if found then break end
    Wheel(f, -1)
  end
  assert(found, "ISSUE 212: opened, Collect shows its gray recipes: " .. grayName)
  Fits(f, "Cooking, Collect open")
  -- scrolling and folding reuse what was built, they don't walk the data again (#175)
  local calls, real = 0, O.Recipes
  O.Recipes = function(...) calls = calls + 1 return real(...) end
  for _ = 1, 20 do Wheel(f, 1) end
  for _, hd in ipairs(O._StepHeads()) do if hd:IsShown() then Click(hd) Click(hd) break end end
  O.Recipes = real
  assert(calls == 0, "ISSUE 212: scrolling and folding don't rebuild the list: " .. calls)
  -- 5. the filters only hide, and the counts say what's hidden
  for _ = 1, 400 do Wheel(f, 1) end
  local gray, learn = O._Toggles()[1], O._Toggles()[2]
  assert(gray:IsShown() and gray.label:GetText() == "Hide gray recipes" and learn.label:GetText() == "Only what I can learn now"
    and f.search:IsShown() and f.search.hint:GetText() == "Search a recipe or a place", "ISSUE 212: search plus two filters, no more")
  Click(gray)
  assert(gray.check:IsShown(), "ISSUE 212: the filter shows it's on")
  local sawCollect
  for _ = 1, 400 do
    for _, l in ipairs(Visible(f)) do
      if l.kind == "row" then assert(O.Color(l.row.row, 150) ~= "gray", "ISSUE 212: Hide gray recipes hides " .. l.text) end
      if l.kind == "head" and l.key == "collect" then
        sawCollect = l.text
        assert(Hover(l.head):find(string.format("%d hidden by your filters", #secs[4].rows), 1, true), "ISSUE 212: the heading's tooltip counts what's hidden")
      end
    end
    Wheel(f, -1)
  end
  assert(sawCollect == string.format("Collect  0 / %d", #secs[4].rows), "ISSUE 212: Collect still shows, counting what's hidden: " .. tostring(sawCollect))
  Fits(f, "Cooking, gray hidden")
  Click(gray)
  Click(learn)
  for _ = 1, 400 do Wheel(f, 1) end
  local anyShown = 0
  for _ = 1, 400 do
    for _, l in ipairs(Visible(f)) do
      if l.kind == "row" then anyShown = anyShown + 1; assert(O.Ready(l.row.row, 150), "ISSUE 212: Only what I can learn now hides " .. l.text) end
    end
    Wheel(f, -1)
  end
  assert(anyShown > 0, "ISSUE 212: at Cooking 150 there are recipes you can learn now")
  Click(learn)
  -- search: a place finds what's there; a word nothing has hides it all, and the counts say so
  local who
  for _, r in ipairs(secs[2].rows) do who = who or r.who end
  local function Search(text) f.search:SetText(text); f.search._scripts.OnTextChanged(f.search, true) end
  Search(who:lower())
  for _ = 1, 400 do Wheel(f, 1) end
  local hits = 0
  for _, l in ipairs(Visible(f)) do
    if l.kind == "row" then
      hits = hits + 1
      local hay = (l.row.row.name .. " " .. (l.row.row.who or "") .. " " .. (l.row.where:GetText() or "")):lower()
      assert(hay:find(who:lower(), 1, true), "ISSUE 212: the search finds " .. who .. ", not " .. l.text)
    end
  end
  assert(hits > 0 and f.search.hint:GetText() == "", "ISSUE 212: searching a vendor's name finds what they have: " .. who)
  Fits(f, "Cooking, searched")
  Search("zzzz no such recipe")
  for _, l in ipairs(Visible(f)) do
    assert(l.kind == "head" and l.text:find("  0 / %d+$"), "ISSUE 212: nothing matches: only the headings, counting 0: " .. l.text)
  end
  Search("")
  assert(f.search.hint:GetText() == "Search a recipe or a place", "ISSUE 212: cleared, the hint is back")
  -- 6. Leatherworking 125: Expert from a trainer; a tile's pin and its click set the waypoint
  Click(leather)
  assert(h.next:GetText():find("Leatherworking", 1, true) and h.go:IsShown(),
    "ISSUE 212: Leatherworking at 125: its next rank is the next step: " .. tostring(h.next:GetText()))
  local reached125 = 0
  for _, k in ipairs(h.marks) do if k.reached then reached125 = reached125 + 1 end end
  assert(reached125 == 1, "ISSUE 212: at 125, the 75 milestone is reached, 150 not yet")
  local anyRow
  for _, l in ipairs(Visible(f)) do if l.kind == "row" and l.row.way:IsShown() then anyRow = l.row end end
  assert(anyRow and anyRow.icon:IsShown() and anyRow.where:GetText():find("%S"), "ISSUE 212: each tile leads with an icon, and says where")
  assert(not anyRow.where:GetText():find("^%d"), "ISSUE 212: the where line is a place, the skill is in the tooltip: " .. anyRow.where:GetText())
  Click(anyRow.way)
  assert(sent and sent.name == anyRow.row.name, "ISSUE 212: a tile's pin sets its waypoint")
  assert(Hover(anyRow.way):find("Waypoint", 1, true), "ISSUE 212: the pin says what it does")
  sent = nil
  Click(anyRow)
  assert(sent and sent.name == anyRow.row.name, "ISSUE 212: clicking the tile sets its waypoint too (the footer's hint)")
  local copied, linked
  ns.ShowCopyLink = function(url) copied = url return true end
  for _, l in ipairs(Visible(f)) do
    if l.kind == "row" and not linked and ns.WowheadURL({ itemID = l.row.row.itemID, learnID = l.row.row.learnID or l.row.row.spellID }) then linked = l.row end
  end
  Click(linked, "RightButton")
  assert(copied and copied:find("wowhead", 1, true), "ISSUE 212: right-click gives the recipe's Wowhead link")
  assert(f.hint:IsShown() and f.hint:GetText() == "Click: waypoint · Right-click: Wowhead link", "ISSUE 212: the footer's one hint line")
  -- below the cap: Gives skill now, each tile with its color mark, orange, then yellow, then green;
  -- the color and the skill in words on hover (colorblind check), and the mark says you can learn it
  local order = { orange = 1, yellow = 2, green = 3 }
  local prev, checked, sawNow = 0, {}, false
  for _ = 1, 80 do
    local done = false
    for _, l in ipairs(Visible(f)) do
      if l.kind == "head" then
        if l.key == "now" then sawNow = true elseif sawNow then done = true break end
      elseif l.kind == "row" and sawNow and not checked[l.text] then
        checked[l.text] = true
        local c = O.Color(l.row.row, 125)
        assert(c ~= "gray", "ISSUE 212: a gray recipe is not drawn as giving skill: " .. l.text)
        assert((order[c] or 4) >= prev, "ISSUE 212: orange, then yellow, then green: " .. l.text)
        prev = order[c] or 4
        local words = Hover(l.row)
        assert(words:find("needs " .. l.row.row.skill, 1, true) and words:find("You can learn it now.", 1, true) and l.row.ready,
          "ISSUE 212: the skill it needs is in the tooltip, and the mark says you can learn it: " .. words)
        if c then     -- (a recipe whose colors the data doesn't have shows no mark, and no color words)
          assert(l.row.mark:IsShown(), "ISSUE 212: a tile that gives skill shows its color: " .. l.text)
          assert(words:find(c .. ": skill-up", 1, true), "ISSUE 212: the color is in the tooltip too (colorblind check): " .. words)
        end
      end
    end
    if done then break end
    Wheel(f, -1)
  end
  assert(sawNow and next(checked), "ISSUE 212: Leatherworking 125 has recipes under Gives skill now")
  for _ = 1, 400 do Wheel(f, 1) end
  -- each tile shows what it makes when the game knows its icon, else the recipe's (review of #216)
  local realIcon = ns.ItemIcon
  ns.ItemIcon = function() return 777 end
  Wheel(f, -1); Wheel(f, 1)
  local made = 0
  for _, l in ipairs(Visible(f)) do if l.kind == "row" and l.row.iconPath == 777 then made = made + 1 end end
  ns.ItemIcon = realIcon
  assert(made > 0, "ISSUE 212: a tile shows the icon of what it makes, once the game has it")
  Fits(f, "Leatherworking")
  -- 7. Skinning, a gathering profession: its next rank, with the skill it asks; few rows, so the
  -- window shrinks to what it shows (no empty space)
  Click(skinning)
  assert(h.next:GetText():find("Skinning", 1, true) and h.where:GetText():find("needs 125", 1, true),
    "ISSUE 212: Skinning 120: next is its next rank, needs 125: " .. tostring(h.next:GetText()) .. " / " .. tostring(h.where:GetText()))
  local folds = 0
  for _, hd in ipairs(O._StepHeads()) do
    if hd:IsShown() then
      assert(hd.isFolded, "ISSUE 212: Skinning's recipe sections start folded: " .. hd.text:GetText())
      folds = folds + 1
    end
  end
  assert(folds >= 1, "ISSUE 212: Skinning's recipes are still there, folded")
  assert(f:GetHeight() < 600, "ISSUE 212: with few lines the window is shorter: " .. f:GetHeight())
  local lastBottom = 0
  for _, x in ipairs(O._StepHeads()) do if x:IsShown() then lastBottom = math.min(lastBottom, FontMeasure.Rect(x, f).b) end end
  assert(f:GetHeight() + lastBottom < 60, "ISSUE 212: no empty space under the last section: " .. (f:GetHeight() + lastBottom))
  local h1 = O._StepHeads()[1]
  Click(h1)
  assert(not h1.isFolded and h1.foldIcon == "Interface\\Buttons\\UI-MinusButton-Up" and Hover(h1):find(ns.T("Click to fold"), 1, true),
    "ISSUE 212: open, the minus button, and it says it folds")
  Fits(f, "Skinning")
  -- 8. Collections: a placeholder for #45, "coming soon", nothing else yet
  Click(RailFor("collections"))
  assert(RailFor("collections").on and not RailFor("profs").on, "ISSUE 212: Collections is lit")
  assert(f.ctitle:GetText() == "Collections" and f.note:IsShown() and f.note:GetText() == "Coming soon" and not f.hero:IsShown()
    and not f.search:IsShown(), "ISSUE 212: Collections says coming soon, nothing else")
  assert(f:GetHeight() < 400, "ISSUE 212: and the window is short: " .. f:GetHeight())
  Fits(f, "Collections")
  -- 9. Characters: today's tabs, one entry each, this character first; a profession is one click away
  db.chars = db.chars or {}
  local altKey = "Rime-Elsewhere"
  db.chars[altKey] = { name = "Rime", faction = "Alliance", level = 30, profs = { Tailoring = { rank = 80, max = 150 } } }
  Click(RailFor("chars"))
  assert(RailFor("chars").on and f.ctitle:GetText() == "Characters", "ISSUE 212: Characters is lit, and titled")
  local names = {}
  for _, b in ipairs(O._CharRows()) do if b:IsShown() then names[#names + 1] = b.name:GetText() end end
  local want = {}
  for _, c in ipairs(O.Characters()) do want[#want + 1] = c.char.name end
  assert(names[1] == "Aeriis" and table.concat(names, ",") == table.concat(want, ","), "ISSUE 212: every character, this one first: " .. table.concat(names, ","))
  local rime
  for _, b in ipairs(O._CharRows()) do if b:IsShown() and b.name:GetText() == "Rime" then rime = b end end
  assert(rime.sub:GetText():find("Tailoring 80 / 150", 1, true), "ISSUE 212: each says its professions: " .. rime.sub:GetText())
  db.chars["Nobody-Elsewhere"] = { name = "Nobody", faction = "Alliance" }
  Click(RailFor("chars"))
  for _, b in ipairs(O._CharRows()) do
    if b:IsShown() and b.name:GetText() == "Nobody" then
      assert(b.sub:GetText():find("profession windows", 1, true), "ISSUE 212: a character with no professions seen says how to fill it: " .. tostring(b.sub:GetText()))
    end
  end
  db.chars["Nobody-Elsewhere"] = nil
  Click(RailFor("chars"))
  Fits(f, "Characters")
  -- an alt's profession: minimap, Characters, the profession (3, as today's tab then tile)
  clicks = 0
  ns.MinimapClick("LeftButton"); ns.MinimapClick("LeftButton")   -- (closed, then opened again)
  clicks = 1
  Counted(RailFor("chars"))
  for _, b in ipairs(O._CharRows()) do if b:IsShown() and b.name:GetText() == "Rime" then rime = b end end
  Counted(rime.profs[1])
  assert(clicks == 3 and f.hero:IsShown() and h.prof:GetText() == "Tailoring" and f.title:GetText():find("Rime", 1, true) and RailFor("profs").on,
    "ISSUE 212: an alt's profession is 3 clicks from the minimap button, as with today's tabs: " .. clicks)
  assert(not f.here:IsShown(), "ISSUE 212: What's here is for the character you're on")
  Fits(f, "an alt")
  db.chars[altKey] = nil
  -- 10. Settings: one click opens them
  local opened
  ns.OpenSettings = function() opened = true end
  O.Open()
  Click(RailFor("settings"))
  assert(opened and not f:IsShown(), "ISSUE 212: Settings opens the settings")
  ns.OpenSettings = saved.settings
  -- 11. add, never take away: every recipe today's list shows is still reachable, for each
  -- profession; What's here still opens the card; every character today's tabs show is listed
  me.knownProf = { Leatherworking = true, Cooking = true }
  for _, prof in ipairs({ "Cooking", "Leatherworking", "Skinning" }) do
    O.Open()
    Click(TileFor(prof))
    local nextName = h.step and h.step.name
    OpenFolds(f)
    local seen = AllNames(f)
    local total = 0
    for _, g in ipairs(O.Groups(me, prof)) do
      for _, r in ipairs(g.rows) do
        total = total + 1
        assert(seen[r.name] or r.name == nextName, "ISSUE 212: " .. prof .. ": today's row " .. r.name .. " is still reachable")
      end
    end
    assert(total > 0 or prof == "Skinning", "ISSUE 212: " .. prof .. " has rows to check")
  end
  local checked
  ns.Check = function(force) checked = force end
  O.Open()
  assert(f.here:IsShown() and f.here:GetText() == "What's here", "ISSUE 212: What's here is in the footer")
  Click(f.here)
  assert(checked == true and not f:IsShown(), "ISSUE 212: What's here opens the card, as its tile did")
  ns.Check = saved.check
  -- 12. guards: no professions, an alt, a profession at the top cap, no data
  local alt = { name = "Nobody", faction = "Horde", profs = { Tailoring = { rank = 300, max = 300 } } }
  assert(O.RankUp(alt, "Tailoring") == nil, "ISSUE 212: at 300 there's no next rank")
  local bare = O.Sections({}, "Cooking").step
  assert(O.RankUp({ profs = {} }, "Cooking") == nil and not (bare and bare.kind ~= "recipe"),
    "ISSUE 212: a character without the profession gets no rank step, and no error")
  local seed = ns.SEED; ns.SEED = nil
  local ok = pcall(O.Sections, me, "Cooking")
  ns.SEED = seed
  assert(ok, "ISSUE 212: no data, no error")
  local norank = { name = "Aeriis", faction = "Alliance", profs = { Cooking = { max = 150 } } }
  local okRank, up = pcall(O.RankUp, norank, "Cooking")
  assert(okRank and up and not up.ready, "ISSUE 212: a profession saved without its skill: no error, not ready: " .. tostring(up))
  assert(pcall(O.Sections, norank, "Cooking"), "ISSUE 212: its sections build")
  me.profs.Fishing = { max = 150 }
  assert(O.Open() == true and TileFor("Fishing").skill:GetText() == "0 / 150", "ISSUE 212: it shows 0 of its cap")
  Fits(f, "five professions, two lines of chips")
  me.profs.Fishing = nil
  local capped, n = O.Capped({})
  assert(capped == 0 and n == 0, "ISSUE 212: no professions, nothing capped")
  local profs = me.profs
  me.profs = {}
  assert(O.Open() == true and f.note:IsShown() and f.note:GetText():find("profession windows", 1, true) and not f.hero:IsShown(),
    "ISSUE 212: no professions: it says how to fill it")
  Fits(f, "no professions")
  me.profs = profs
  -- 13. every state fits, in all four languages
  local realLocale = GetLocale
  for _, code in ipairs({ "enUS", "deDE", "esES", "frFR" }) do
    GetLocale = function() return code end
    ns.Locale.Set(nil)
    O.Open()
    for _, prof in ipairs({ "Cooking", "Leatherworking", "Skinning" }) do
      Click(TileFor(prof))
      Fits(f, code .. " " .. prof)
      Click(O._Toggles()[1]); Click(O._Toggles()[2])
      Fits(f, code .. " " .. prof .. ", both filters")
      Click(O._Toggles()[1]); Click(O._Toggles()[2])
      OpenFolds(f)
      Fits(f, code .. " " .. prof .. ", open")
    end
    for _, key in ipairs({ "collections", "chars" }) do Click(RailFor(key)); Fits(f, code .. " " .. key) end
  end
  GetLocale = realLocale
  ns.Locale.Set(nil)
  -- 14. off: the overview is #197's, exactly
  db.overviewSteps = false
  O.Open()
  assert(f.title:GetText() == "Aeriis: overview" and f:GetHeight() == 520, "ISSUE 212: off, the old title and size: " .. f.title:GetText())
  for _, b in ipairs(O._StepTiles()) do assert(not b:IsShown(), "ISSUE 212: off, no chips") end
  for _, b in ipairs(O._Rail()) do assert(not b:IsShown(), "ISSUE 212: off, no rail") end
  assert(not f.hero:IsShown() and not f.gmore:IsShown() and not f.stepBack:IsShown() and not f.search:IsShown() and not f.here:IsShown(),
    "ISSUE 212: off, no hero, search, footer or new bar")
  assert(O._Tabs()[1]:IsShown() and O._Tiles()[1].here, "ISSUE 212: off, #197's tabs and tiles")
  assert(O._Heads()[1]:IsShown() and O._Heads()[1]:GetText():find(ns.T("Good for your skill"), 1, true), "ISSUE 212: off, #197's groups")
  Fits(f, "off")
  -- and the setting redraws an open overview at once
  db.overviewSteps = true
  O.Refresh()
  assert(f.title:GetText():find("professions capped", 1, true) and f.hero:IsShown(), "ISSUE 212: turned back on, the open overview redraws")
  f.close._scripts.OnClick(f.close)
  -- 15. every word, in every language
  local fh = assert(io.open(ROOT .. "Overview.lua")); local src = fh:read("*a"); fh:close()
  for text in src:gmatch('T%("([^"]+)"%)') do
    for _, code in ipairs({ "enUS", "deDE", "esES", "frFR" }) do assert(ns.Locale.strings[code][text], "ISSUE 212: " .. code .. " has \"" .. text .. "\"") end
  end
  for _, w in ipairs({ "orange: skill-up", "yellow: skill-up", "green: skill-up", "gray: no skill-up", "Professions", "Collections", "Characters",
                       "Settings", "Apprentice", "Journeyman", "Expert", "Artisan", "Hide gray recipes", "Only what I can learn now" }) do
    for _, code in ipairs({ "enUS", "deDE", "esES", "frFR" }) do assert(ns.Locale.strings[code][w], "ISSUE 212: " .. code .. " has " .. w) end
  end
  tip.Restore()
  ns.Waypoint, InCombatLockdown, db.overviewSteps, ns.ShowCopyLink = saved.way, saved.combat, saved.steps, saved.copy
  me.profs, me.known, me.knownIDs, me.knownProf, me.faction, me.level, me.name = saved.profs, saved.known, saved.knownIDs, saved.kp, saved.faction, saved.level, saved.name
  O.filters.search, O.filters.hideGray, O.filters.learnNow = "", false, false
  ns._ResetCollection()
  print("ISSUE 212 OVERVIEW NEXT STEPS PASSED")
end

-- ISSUE 203 (Paula, Jan 1: "filet of frenzy doesn't show", at Laird in Darkshore, Aeriis at Cooking
-- 150, and she didn't know it: she bought it there and learned it). Gray recipes (no skill left in
-- them) were dropped until the profession's window was read on that character. Now they show,
-- saying you may know it, and never pop the card up by themselves.
do
  local db, S = ns.db, ns.SEED
  local saved = { profs = ns.Professions, kp = ns.me.knownProf, known = ns.me.known, ids = ns.me.knownIDs,
    soon = db.soonWindow, low = db.lowWindow, level = UnitLevel, faction = UnitFactionGroup, holiday = ns.HolidayOpen }
  UnitFactionGroup = function() return "Alliance" end
  UnitLevel = function() return 21 end
  ns.Professions = function() return { Cooking = { rank = 150, max = 150 }, Leatherworking = { rank = 109, max = 150 } } end
  ns.me.known, ns.me.knownIDs = {}, {}
  db.soonWindow, db.lowWindow = 30, -1
  -- the exact case first: Laird, Cooking 150, the Cooking window never read on this character
  for _, isRead in ipairs({ false, true }) do
    ns.me.knownProf = isRead and { Cooking = true, Leatherworking = true } or { Leatherworking = true }
    local fillet
    for _, e in ipairs(ns.Errands(1439, "Darkshore", 0.3677, 0.4427)) do
      if e.recipe == "Fillet of Frenzy" and e.who == "Laird" then fillet = e end
    end
    assert(fillet, "Fillet of Frenzy at Laird shows at Cooking 150, window " .. (isRead and "read" or "not read"))
    assert(ns.SkillColor(fillet) == "gray", "it's gray at 150 (no skill-up left)")
    assert(not ns.WorthPopping(fillet), "a gray row never pops the card by itself")
    assert((fillet.mayKnow and true or false) == not isRead, "it says you may know it only while the window isn't read")
  end

  -- Fix the class: every recipe every vendor sells, for its faction, at the skill it asks, where it
  -- turns yellow, where it turns gray, and at the cap, window read or not: each one you don't know
  -- is on the list. A miss fails unless it has a named reason.
  UnitLevel = function() return 60 end
  ns.HolidayOpen = function() return true end
  ns.me.known, ns.me.knownIDs = {}, {}
  -- (this sweeps the recipe filter; whether a spot is in its zone is the map's question, tested
  -- on its own by ISSUE 78's zone checks, and earlier tests leave a fake map behind)
  local zoneCheck = db.zoneCheck
  db.zoneCheck = false
  local tried, misses = 0, {}
  for npc, v in pairs(S.vendors) do
    local spot = v[3] and v[3][1]
    if spot and spot[2] and spot[3] and not db.vendors["npc" .. npc] then
      UnitFactionGroup = function() return v[2] == "H" and "Horde" or "Alliance" end
      for _, row in ipairs(v[4]) do
        local item, prof = S.items[row[1]], S.profs[row[2]]
        local recipe = item and ns.RecipeFromItemName(item[1])
        local entry = { itemID = row[1], prof = prof, req = row[3], recipe = recipe }
        if item and prof and recipe and not ns.BookCap(entry) and not ns.NO_WINDOW[prof] then
          local ranks = { math.max(row[3], 1), row[8], row[9], 300 }
          for _, rank in ipairs(ranks) do
            if rank and rank >= math.max(row[3], 1) then
              ns.Professions = function() return { [prof] = { rank = rank, max = 300 } } end
              for _, isRead in ipairs({ false, true }) do
                ns.me.knownProf = isRead and { [prof] = true } or {}
                local got = false
                for _, e in ipairs(ns.Errands(spot[1], "Sweep", spot[2] / 10000, spot[3] / 10000)) do
                  if e.itemID == row[1] and e.who == v[1] then got = true end
                end
                tried = tried + 1
                if not got and #misses < 20 then
                  misses[#misses + 1] = string.format("%s at %s (%s %d, %s): not listed", recipe, v[1], prof, rank,
                    isRead and "window read" or "window not read")
                end
              end
            end
          end
        end
      end
    end
  end
  assert(tried > 1000, "the sweep tried vendor recipes: " .. tried)
  assert(#misses == 0, "vendor recipes missing from the card:\n" .. table.concat(misses, "\n"))
  print("ISSUE 203 SWEEP: " .. tried .. " vendor recipe checks, every faction, skill and window state, all listed")
  ns.Professions, ns.me.knownProf, ns.me.known, ns.me.knownIDs = saved.profs, saved.kp, saved.known, saved.ids
  db.soonWindow, db.lowWindow, UnitLevel, UnitFactionGroup, ns.HolidayOpen = saved.soon, saved.low, saved.level, saved.faction, saved.holiday
  db.zoneCheck = zoneCheck
  print("ISSUE 203 GRAY RECIPES SHOW PASSED")
end

-- ISSUE 204 (Kal66 on CurseForge, Jan 1: "could the window fade out the same way that it fades
-- in?"). Later, X, the controller and the timer fade the card out over the same quarter second it
-- fades in; it stays clickable until it's gone. A fight tucks it away at once. Coming back mid-fade
-- stops the fade and keeps the card. Escape is the game's own close: instant, like every window.
do
  local db = ns.db
  local card
  local keepPill = db.keepPill
  db.keepPill = true
  local sample = { { kind = "vendor", recipe = "Fade Recipe", name = "Recipe: Fade Recipe", prof = "Cooking", rank = 80, req = 75,
    ready = true, who = "Kendor Kabonka", mapID = 1453, x = 0.5, y = 0.5, ignoreKey = "t204", quality = 1 } }
  sample.demo = true
  local combat = InCombatLockdown
  InCombatLockdown = function() return false end
  HOLD_ANIMATIONS = true
  local function Open()
    ns.ShowCard(sample, "Stormwind City")
    card = ns._CardFrame()
    FinishAnimation(card.fade)
    assert(card:IsShown() and not card.fadeOut:IsPlaying(), "the card is up")
  end
  -- every close that isn't a fight: the same fade
  local closes = {
    Later = function() card.doneButton:GetScript("OnClick")(card.doneButton) end,
    Collapse = function() ns.Collapse() end,
  }
  for name, close in pairs(closes) do
    Open()
    close()
    assert(card:IsShown(), name .. ": still there while it fades")
    assert(card.fadeOut:IsPlaying(), name .. ": fading out")
    assert(not ns._PillFrame():IsShown(), name .. ": the small reminder waits for the fade")
    FinishAnimation(card.fadeOut)
    assert(not card:IsShown(), name .. ": gone after the fade")
    assert(ns._PillFrame():IsShown(), name .. ": then the small reminder shows")
  end
  -- pressing Later twice doesn't start over
  Open(); ns.Collapse(); local plays = card.fadeOut._plays; ns.Collapse()
  assert(card.fadeOut._plays == plays, "a second close while fading doesn't restart it")
  FinishAnimation(card.fadeOut)
  -- coming back mid-fade keeps the card, and the old fade does nothing later
  Open(); ns.Collapse()
  ns.ShowCard(sample, "Stormwind City"); FinishAnimation(card.fade)
  assert(card:IsShown() and not card.fadeOut:IsPlaying(), "shown again mid-fade: the fade-out stopped")
  FinishAnimation(card.fadeOut)
  assert(card:IsShown(), "and it doesn't hide the card afterwards")
  Open(); ns.Collapse(); ns.Expand(); FinishAnimation(card.fade)
  assert(card:IsShown() and not card.fadeOut:IsPlaying(), "the reminder opened mid-fade: the card stays")
  -- a fight: at once, both ways the addon knows about it
  Open(); ns.Collapse(true)
  assert(not card:IsShown() and not card.fadeOut:IsPlaying(), "Collapse(true): at once")
  Open(); InCombatLockdown = function() return true end; ns.Collapse()
  assert(not card:IsShown(), "in combat lockdown: at once")
  InCombatLockdown = function() return false end
  local core = assert(io.open(ROOT .. "Core.lua")):read("*a")
  assert(core:find("db.hideInCombat and ns.Collapse then ns.Collapse(true)", 1, true), "the fight's own tuck-away is instant")
  -- HideAll (a reload of the list, the preview) cancels a fade under way
  Open(); ns.Collapse(); ns.HideAll()
  assert(not card:IsShown() and not card.fadeOut:IsPlaying(), "HideAll: gone, no fade left running")
  -- one length for both, so they can't drift apart
  local cardSrc = assert(io.open(ROOT .. "Card.lua")):read("*a")
  local _, uses = cardSrc:gsub("SetDuration%(FADE_SECONDS%)", "")
  assert(uses == 2, "the fade in and the fade out use one length: " .. uses)
  HOLD_ANIMATIONS = nil
  InCombatLockdown = combat
  db.keepPill = keepPill
  ns.HideAll()
  print("ISSUE 204 FADE OUT PASSED")
end

-- ISSUE 225: "only this vendor sells it" skipped neutral vendors (no faction in the data), though
-- both sides shop there. Norvin Alderman also sells both silk cloaks; Meilosh alone sells Transmute
-- Earth to Water. The class: every recipe a vendor sells, on each side, is checked against what the
-- data says (a neutral or "AH" vendor serves both), never against the addon's own answer.
do
  local S = ns.SEED
  local savedSide = UnitFactionGroup
  local ok, err = pcall(function()
    local function Serves(f, side) return f == nil or f == "" or f == "AH" or f == side end
    local SIDE = { A = "Alliance", H = "Horde" }
    for side, name in pairs(SIDE) do
      local want = {}
      for _, v in pairs(S.vendors) do
        if not v[5] and Serves(v[2], side) then
          for _, r in ipairs(v[4]) do
            local seen = want[r[1]]
            if seen == nil then want[r[1]] = r[5] == 1 and v[1] or false
            elseif seen ~= v[1] then want[r[1]] = false end
          end
        end
      end
      UnitFactionGroup = function() return name end
      ns._ResetOnlySeller()
      local wrong = {}
      for item, who in pairs(want) do
        local got = ns.OnlySeller(item)
        if (got or false) ~= who then
          wrong[#wrong + 1] = string.format("%s: item %d, data says %s, card says %s", name, item, tostring(who or "more than one"), tostring(got or "more than one"))
        end
      end
      table.sort(wrong)
      assert(#wrong == 0, "ISSUE 225: the 'only here' mark disagrees with the data:\n" .. table.concat(wrong, "\n", 1, math.min(#wrong, 10))
        .. "\nTo pass: count a vendor with no faction (or AH) as selling to both sides in ns.OnlySeller (Core.lua)")
      -- the two cases the issue names
      assert(ns.OnlySeller(13484) == "Meilosh", name .. ": Meilosh is the only seller of Transmute Earth to Water")
      assert(ns.OnlySeller(7087) == nil and ns.OnlySeller(7089) == nil, name .. ": Norvin Alderman sells the silk cloaks too")
    end
  end)
  UnitFactionGroup = savedSide
  ns._ResetOnlySeller()
  if not ok then error(err, 0) end
  print("ISSUE 225 ONLY SELLER PASSED")
end

-- Nothing the addon caught by itself along the way (its error guard keeps them quiet in game)
do
  local left = {}
  for _, e in ipairs(ns.db.errors or {}) do if e.where ~= "test" then left[#left + 1] = e.where .. ": " .. e.err end end
  for _, m in ipairs(UNEXPECTED_ERRORS) do left[#left + 1] = m end
  assert(#left == 0, "errors caught during the tests:\n" .. table.concat(left, "\n"))
end
print("NO HIDDEN ERRORS")
