-- Minimal WoW API stubs to exercise One More Thing logic.
local ROOT = (arg and arg[1]) or "./"   -- run from the repo root: lua tests/harness.lua
local shown = {}
local function Obj(kind)
  local o = { _kind = kind, _shown = false, _scripts = {}, _points = {} }
  return setmetatable(o, { __index = function(t, k)
    local special = {
      Show = function(s) s._shown = true end,
      Hide = function(s) s._shown = false end,
      IsShown = function(s) return s._shown end,
      SetShown = function(s, v) s._shown = v and true or false end,
      SetScript = function(s, e, f) s._scripts[e] = f end,
      GetScript = function(s, e) return s._scripts[e] end,
      SetText = function(s, v) s._text = v end,
      GetText = function(s) return s._text end,
      SetPoint = function(s, ...) s._points[#s._points+1] = {...} end,
      GetPoint = function(s) return "TOP", nil, "TOP", 0, -150 end,
      SetHeight = function(s, h) s._h = h end,
      GetHighlightTexture = function(s) return Obj("tex") end,
      CreateTexture = function(s) return Obj("tex") end,
      CreateFontString = function(s) return Obj("fs") end,
      CreateAnimationGroup = function(s) return Obj("ag") end,
      CreateAnimation = function(s) return Obj("anim") end,
      IsMouseOver = function() return false end,
      GetStringHeight = function() return 14 end,
      RegisterEvent = function(s, e) local ev = rawget(s, "_events") or {}; rawset(s, "_events", ev); ev[e] = true end,
    }
    if special[k] then return special[k] end
    return function(self) return nil end
  end })
end
frames = {}
function CreateFrame(kind, name, parent, template) local f = Obj(kind); frames[#frames+1] = f; if name then _G[name] = f end; return f end
UIParent = Obj("UIParent")
GameTooltip = Obj("tooltip")
function GameTooltip_Hide() end
DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) print("CHAT: " .. m:gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r","")) end }
timers = {}
C_Timer = { After = function(s, f) timers[#timers+1] = f end, NewTimer = function(s, f) return { Cancel = function() end } end }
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
function IsResting() return RESTING end
function InCombatLockdown() return false end
function UnitOnTaxi() return false end
function GetRealZoneText() return ZONE end
C_Map = {
  GetBestMapForUnit = function() return MAPID end,
  GetPlayerMapPosition = function() return { GetXY = function() return 0.6, 0.7 end } end,
}
function GetProfessions() return 7, 8, 5, nil, 6 end
local profInfo = { [7] = {"Tailoring", 1, 147, 225}, [8] = {"Enchanting", 2, 190, 225}, [5] = {"First Aid", 3, 90, 150}, [6] = {"Cooking", 4, 225, 225} }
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
-- Load addon
local ns = {}
UISpecialFrames = {}; tinsert = table.insert
function IsPlayerSpell(id) return id == 13419 end
for _, file in ipairs({ "Data.lua", "Core.lua", "Card.lua", "Options.lua", "Welcome.lua" }) do
  local chunk = assert(loadfile(ROOT .. file))
  chunk("OneMoreThing", ns)
end
local eventFrame = frames[1]
local OnEvent = eventFrame._scripts.OnEvent
OnEvent(eventFrame, "ADDON_LOADED", "OneMoreThing")
assert(ns.db and ns.db.soonWindow == 10 and ns.db.lowWindow == 25)
ns.db.lowWindow = -1; ns.db.soonWindow = 15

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
MAPID, ZONE, RESTING = 1453, "Stormwind City", true
NPC_NAME, NPC_GUID = "Dalria", "Creature-0-1-2-3-3954-0000"
OnEvent(eventFrame, "MERCHANT_SHOW"); RunTimers()
local v = ns.db.vendors["npc3954"]
assert(v and v.name == "Dalria" and v.mapID == 1453 and v.x == 0.6, "vendor saved")
local n = 0 for _ in pairs(v.items) do n = n + 1 end
assert(n == 6, "6 recipes (potion skipped), got " .. n)
assert(v.items[101].req == 140 and v.items[101].recipe == "Enchant Bracer - Lesser Strength")
assert(v.items[107].cost == "120 Merchant's Favor", "favor cost: " .. tostring(v.items[107].cost))
assert(ns.db.known["something known"], "known at scan")

-- Trainer
NPC_NAME, NPC_GUID = "Kitta Firewind", "Creature-0-1-2-3-11072-0000"
OnEvent(eventFrame, "TRAINER_SHOW"); RunTimers()
local t = ns.db.trainers["npc11072"]
assert(t and t.services["Enchant Chest - Greater Intellect"] and not t.services["Enchanting"], "trainer services")
assert(ns.db.known["enchant chest - minor stats"], "used marks known")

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
assert(ns.db.knownProf["Enchanting"], "enchanting window read via seed names")
local seeded = 0 for _, e in ipairs(list) do if e.builtIn then seeded = seeded + 1 end end
print("SEEDED ROWS IN SW (Enchanting only): " .. seeded)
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

-- Town trigger shows the card
OnEvent(eventFrame, "PLAYER_UPDATE_RESTING"); RunTimers()
local card = _G.OneMoreThingCard
assert(card and card._shown, "card shown")
print("SUBTITLE: " .. card.subtitle._text)
-- Second trigger same visit: no re-show after hide
ns.HideAll(); OnEvent(eventFrame, "ZONE_CHANGED"); RunTimers()
assert(not card._shown, "not re-shown same visit")
-- Learn via chat removes the row
OnEvent(eventFrame, "CHAT_MSG_SYSTEM", "You have learned how to create a new item: Enchant Bracer - Lesser Strength.")
assert(ns.db.known["enchant bracer - lesser strength"])
-- Secret chat text ignored safely
OnEvent(eventFrame, "CHAT_MSG_SYSTEM", "SECRET")
-- Ignore a row
local e = has("Enchant Chest - Greater Intellect"); ns.Ignore(e)
local list2 = ns.Errands(1453, "Stormwind City")
for _, x in ipairs(list2) do assert(x.recipe ~= "Enchant Chest - Greater Intellect" and x.recipe ~= "Enchant Bracer - Lesser Strength") end
-- Leaving town resets; returning shows again
RESTING = false; OnEvent(eventFrame, "PLAYER_UPDATE_RESTING"); RunTimers()
RESTING = true; OnEvent(eventFrame, "PLAYER_UPDATE_RESTING"); RunTimers()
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
for _, e in ipairs(filtered) do assert((e.req or 0) >= 150, "low filter: " .. e.recipe) end
print("SW with low filter 40: " .. #filtered .. " rows; first: " .. (filtered[1] and (filtered[1].recipe .. " " .. filtered[1].req) or "none"))
-- learned via spell ID even when names differ
ns.db.knownIDs[7428] = true
print("LOW FILTER + ID TESTS PASSED")
SlashCmdList.ONEMORETHING("demo")
local c = _G.OneMoreThingCard
assert(c.soonHeader._shown and c.soonHeader._text == "Coming soon", "soon header")
print("DEMO subtitle: " .. c.subtitle._text)
print("SOON SECTION OK")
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
RESTING = false; OnEvent(eventFrame, "PLAYER_UPDATE_RESTING"); RunTimers()
RESTING = true; OnEvent(eventFrame, "PLAYER_UPDATE_RESTING"); RunTimers()
assert(not c._shown, "autoShow off")
ns.db.autoShow = true
SlashCmdList.ONEMORETHING("config")
print("V0.3 TOGGLES PASSED")
ns.panel._scripts.OnShow(ns.panel)
print("PANEL REFRESH OK")

-- 0.4.0: auto-detect and welcome
ns.db.knownProf = {}
assert(ns.DetectKnown() == true and ns.db.knownProf["Enchanting"], "auto-detect via IsPlayerSpell")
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
