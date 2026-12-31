-- Looks: appearances (transmog) the account hasn't collected yet (issues #123, #124, #125).
-- One place answers "is this look new to you?", so the card's "new look" note, the reminder
-- before you sell and the vendor looks in town all agree. When the game can't answer yet (the
-- item isn't loaded, the API is missing), the answer is nil and we say nothing: no guessing.
-- Can I Mog It's answer wins when it's installed. Every call is guarded.

local ADDON, ns = ...

local L = {}
ns.Looks = L

local function Clean(v) return ns.Clean and ns.Clean(v) or v end

-- Equip slots whose look the game collects: armor you see, shirts, tabards, cloaks, weapons and
-- off-hands. Rings, necks, trinkets, bags, ammo and relics never.
L.SLOTS = {
    INVTYPE_HEAD = true, INVTYPE_SHOULDER = true, INVTYPE_BODY = true, INVTYPE_CHEST = true,
    INVTYPE_ROBE = true, INVTYPE_WAIST = true, INVTYPE_LEGS = true, INVTYPE_FEET = true,
    INVTYPE_WRIST = true, INVTYPE_HAND = true, INVTYPE_CLOAK = true, INVTYPE_TABARD = true,
    INVTYPE_WEAPON = true, INVTYPE_SHIELD = true, INVTYPE_2HWEAPON = true, INVTYPE_WEAPONMAINHAND = true,
    INVTYPE_WEAPONOFFHAND = true, INVTYPE_HOLDABLE = true, INVTYPE_RANGED = true, INVTYPE_RANGEDRIGHT = true,
}
local WEAPON, ARMOR = 2, 4

-- Installed addons, by folder name (a name that isn't installed costs nothing)
local function Loaded(name)
    local fn = (C_AddOns and C_AddOns.IsAddOnLoaded) or _G.IsAddOnLoaded
    if type(fn) ~= "function" then return false end
    local ok, loaded = pcall(fn, name)
    return ok and Clean(loaded) and true or false
end
L.Loaded = Loaded

-- Addons that already mark looks in bags, vendor windows and mail (Paula, Dec 29: treat Better
-- Appearance Forever like Can I Mog It; step aside wherever it already shows the same thing)
L.BAG_MARKERS = { "BetterAppearanceForever", "BetterAppearance" }

-- Can I Mog It, if it's installed and answers
local function CIMI()
    local c = _G.CanIMogIt
    if type(c) == "table" and type(c.PlayerKnowsTransmog) == "function" then return c end
end

-- An item link for an id, when the game has it (Can I Mog It asks by link)
local function LinkFor(item)
    if type(item) == "string" then return item end
    if type(item) ~= "number" then return nil end
    local fn = (C_Item and C_Item.GetItemInfo) or _G.GetItemInfo
    if type(fn) ~= "function" then return nil end
    local ok, _, link = pcall(fn, item)
    link = ok and Clean(link) or nil
    return type(link) == "string" and link or nil
end

-- The item's id from an id or a link
local function IDOf(item)
    if type(item) == "number" then return item end
    if type(item) == "string" then return tonumber(item:match("item:(%d+)")) end
end

-- Is it gear whose look can be collected? true, false, or nil when the game can't say
function L.Collectable(item)
    local fn = (C_Item and C_Item.GetItemInfoInstant) or _G.GetItemInfoInstant
    if type(fn) ~= "function" or item == nil then return nil end
    local ok, id, _, _, equipLoc, _, classID = pcall(fn, item)
    if not ok or Clean(id) == nil then return nil end
    equipLoc, classID = Clean(equipLoc), Clean(classID)
    if classID ~= WEAPON and classID ~= ARMOR then return false end
    return L.SLOTS[equipLoc] and true or false
end

-- The game's appearance and source for an item, or nil
local function SourceOf(item)
    local fn = C_TransmogCollection and C_TransmogCollection.GetItemInfo
    if type(fn) ~= "function" then return nil end
    local ok, appearanceID, sourceID = pcall(fn, item)
    if not ok then return nil end
    return Clean(appearanceID), Clean(sourceID)
end

-- Does the account know this look, from this item or any other? true, false, or nil (can't say)
function L.Known(item)
    if item == nil then return nil end
    local c = CIMI()
    if c then
        local link = LinkFor(item)
        if link then
            local ok, known = pcall(c.PlayerKnowsTransmog, c, link)
            known = ok and Clean(known)
            if known == true or known == false then return known end
        end
    end
    local api = C_TransmogCollection
    if type(api) ~= "table" then return nil end
    local appearanceID, sourceID = SourceOf(item)
    local bySource = C_TransmogCollection.GetAppearanceInfoBySource
    if type(sourceID) == "number" and type(bySource) == "function" then
        local ok, info = pcall(bySource, sourceID)
        info = ok and Clean(info)
        if type(info) == "table" then
            local v = Clean(info.appearanceIsCollected)
            if v == true or v == false then return v end
        end
    end
    local allSources = C_TransmogCollection.GetAppearanceSources
    if type(appearanceID) == "number" and type(allSources) == "function" then
        local ok, sources = pcall(allSources, appearanceID)
        sources = ok and Clean(sources)
        if type(sources) == "table" and #sources > 0 then
            for _, s in ipairs(sources) do
                if type(s) == "table" and Clean(s.isCollected) == true then return true end
            end
            return false
        end
    end
    -- this very item only: a yes is a yes, a no could still be known from another item
    local id = IDOf(item)
    local hasItem = C_TransmogCollection.PlayerHasTransmog
    if id and type(hasItem) == "function" then
        local ok, has = pcall(hasItem, id)
        if ok and Clean(has) == true then return true end
    end
    return nil
end

-- A look you haven't collected, on gear whose look can be collected: true only when sure
function L.IsNew(item)
    if item == nil then return false end
    if L.Collectable(item) ~= true then return false end
    return L.Known(item) == false
end

-- Can this character collect it (right armor type, class)? true, false or nil (can't say)
function L.CanCollect(item)
    local fn = C_TransmogCollection and C_TransmogCollection.PlayerCanCollectSource
    if type(fn) ~= "function" then return nil end
    local _, sourceID = SourceOf(item)
    if type(sourceID) ~= "number" then return nil end
    local ok, hasData, canCollect = pcall(fn, sourceID)
    if not ok or Clean(hasData) ~= true then return nil end
    return Clean(canCollect) == true
end

-- The level it needs, or nil
function L.LevelOf(item)
    local fn = (C_Item and C_Item.GetItemInfo) or _G.GetItemInfo
    if type(fn) ~= "function" then return nil end
    local ok, _, _, _, _, minLevel = pcall(fn, item)
    minLevel = ok and Clean(minLevel)
    return type(minLevel) == "number" and minLevel or nil
end

---------------------------------------------------------------------------
-- What a recipe makes (issue #123): trainer recipes from S.makes, recipe items from S.crafts,
-- both found by the recipe spell they teach.
---------------------------------------------------------------------------
local byLearn
ns.MemCache("looks by recipe", function() return byLearn end)
local function MadeBySpell(learnID)
    local S = ns.SEED
    if not (S and learnID) then return nil end
    if not byLearn then
        byLearn = {}
        for id, mk in pairs(S.makes or {}) do
            local sp = S.spells and S.spells[id]
            if mk[1] then
                byLearn[id] = byLearn[id] or mk[1]
                if sp and sp[6] then byLearn[sp[6]] = byLearn[sp[6]] or mk[1] end
            end
        end
        for spell, item in pairs(S.crafts or {}) do byLearn[spell] = byLearn[spell] or item end
    end
    return byLearn[learnID]
end

function L.MadeItem(e)
    if type(e) ~= "table" then return nil end
    if e.product then return e.product end
    local learn = e.learnID
    if not learn and e.itemID and ns.RecipeInfoForItem then
        local info = ns.RecipeInfoForItem(e.itemID)
        learn = info and info.learnID
    end
    if not learn and e.kind == "trainer" and ns.SeedTrainerSpell then
        learn = ns.SeedTrainerSpell(e.prof, e.recipe)
    end
    return MadeBySpell(learn)
end

-- A card row's note: the item it makes has a look you haven't collected (setting lookNew)
function L.RowIsNew(e)
    if not (ns.db and ns.db.lookNew) then return false end
    if type(e) ~= "table" or e.kind == "mail" or e.capped or e.rankUp or e.learnProf then return false end
    if e.demoNewLook ~= nil then return e.demoNewLook end   -- preview and posting pictures only
    return L.IsNew(L.MadeItem(e))
end

---------------------------------------------------------------------------
-- Vendor looks in town (issue #125): vendors where you stand selling gear with a look you haven't
-- collected that this character can collect, with the price, as card rows under a Looks tab.
-- Stock is what players saw for sale in Forever (S.stock); a vendor the data doesn't know shows
-- nothing. Off by default (setting lookVendor). They never pop the card up on their own.
---------------------------------------------------------------------------
L.ICON = "Interface\\Icons\\INV_Chest_Cloth_21"

-- here(mapID, x, y), factionOK(faction) and seedSpot(spots, mapID) are the card's own rules for
-- where you stand (Core.lua's ns.Errands)
function L.VendorRows(mapID, here, factionOK, seedSpot)
    local out = {}
    local db, S = ns.db, ns.SEED
    if not (db and db.lookVendor and S and S.stock and S.gear and mapID) then return out end
    local best = {}   -- one row per look: the cheapest vendor here
    for npcID, v in pairs(S.stock) do
        if factionOK(v[2]) then
            local x, y = seedSpot(v[3], mapID)
            if x and here(mapID, x, y) then
                for _, row in ipairs(v[4]) do
                    local id, copper = row[1], row[2]
                    local g = S.gear[id]
                    local key = "g" .. id
                    if g and not (db.ignored and db.ignored[key]) and L.IsNew(id) and L.CanCollect(id) == true then
                        local was = best[id]
                        if not was or copper < was.copper then
                            best[id] = {
                                kind = "vendor", look = true, itemID = id, recipe = g[1], name = g[1], prof = "Looks",
                                profIcon = L.ICON, icon = (g[3] or 0) ~= 0 and g[3] or nil, quality = g[2],
                                who = v[1], mapID = mapID, x = x, y = y, npcKey = "npc" .. npcID, builtIn = true,
                                cost = ns.Money and ns.Money(copper) or nil, copper = copper, exactPrice = true,
                                limited = row[3] == 1 or nil, ready = true, reqSure = true, ignoreKey = key,
                                pinned = db.pins and db.pins[key] or nil,
                            }
                        end
                    end
                end
            end
        end
    end
    for _, e in pairs(best) do out[#out + 1] = e end
    table.sort(out, function(a, b)
        if a.who ~= b.who then return a.who < b.who end
        return a.itemID < b.itemID
    end)
    return out
end

---------------------------------------------------------------------------
-- Before you sell (issue #124): at a vendor, a mailbox or with Disenchant ready, gear in your
-- bags with a look you haven't collected, that this character can wear, gets one calm chat line:
-- equip it once to keep the look. Once per item per session. We only read the bags: no equipping,
-- selling or moving anything, ever, and nothing is drawn on bag buttons.
---------------------------------------------------------------------------
L.DISENCHANT = 13262
local reminded = {}   -- [itemID] = true: told you this session
ns.MemCache("looks reminded", function() return reminded end)
L._reminded = reminded

-- Can I Mog It marks these in your bags already, unless its bag icons are off; Better
-- Appearance Forever always does. Then we say nothing.
function L.BagsMarkedBy()
    if CIMI() or Loaded("CanIMogIt") then
        local opts = _G.CanIMogItOptions
        local off = type(opts) == "table" and opts.showItemIconOverlay == false
        if not off then return "Can I Mog It" end
    end
    for _, name in ipairs(L.BAG_MARKERS) do if Loaded(name) then return name end end
end

local function PlayerLevel()
    local lvl = UnitLevel and Clean(UnitLevel("player"))
    return type(lvl) == "number" and lvl or nil
end

-- Gear in the bags worth equipping once: { { id, link } }, each item once
function L.BagLooks()
    local out, seen = {}, {}
    local numSlots = C_Container and C_Container.GetContainerNumSlots
    local itemInfo = C_Container and C_Container.GetContainerItemInfo
    if type(numSlots) ~= "function" or type(itemInfo) ~= "function" then return out end
    local level = PlayerLevel()
    for bag = 0, (Clean(_G.NUM_BAG_SLOTS) or 4) do
        local ok, n = pcall(numSlots, bag)
        n = ok and Clean(n)
        for slot = 1, (type(n) == "number" and n or 0) do
            local okInfo, info = pcall(itemInfo, bag, slot)
            info = okInfo and Clean(info)
            local id = type(info) == "table" and Clean(info.itemID)
            local link = type(info) == "table" and Clean(info.hyperlink)
            if type(id) == "number" and not seen[id] then
                seen[id] = true
                local item = type(link) == "string" and link or id
                local need = L.LevelOf(item)
                if L.IsNew(item) and L.CanCollect(item) == true and not (need and level and need > level) then
                    out[#out + 1] = { id = id, link = type(link) == "string" and link or nil }
                end
            end
        end
    end
    return out
end

-- The reminder: one line, only for items not mentioned this session. Returns the line, or nil.
function L.RemindBeforeSelling()
    local db = ns.db
    if not (db and db.lookSell) or db.chatNotes == false then return nil end
    if L.BagsMarkedBy() then return nil end
    local fresh = {}
    for _, it in ipairs(L.BagLooks()) do
        if not reminded[it.id] then reminded[it.id] = true; fresh[#fresh + 1] = it end
    end
    if #fresh == 0 then return nil end
    local function Name(it) return it.link or ("item " .. it.id) end
    local line
    if #fresh == 1 then
        line = Name(fresh[1]) .. ": equip it once to keep the look."
    else
        local names = {}
        for i = 1, math.min(#fresh, 2) do names[#names + 1] = Name(fresh[i]) end
        local more = #fresh - #names
        line = table.concat(names, more > 0 and ", " or " and ")
            .. (more > 0 and string.format(" and %d more", more) or "")
            .. ": equip each once to keep its look."
    end
    if ns.Note then ns.Note(line) end
    return line
end

local function Disenchanting()
    local fn = C_Spell and C_Spell.IsCurrentSpell
    if type(fn) ~= "function" then return false end
    local ok, on = pcall(fn, L.DISENCHANT)
    return ok and Clean(on) == true
end

---------------------------------------------------------------------------
-- Events: a look you just collected comes off the card at once
---------------------------------------------------------------------------
local frame = CreateFrame("Frame")
L.frame = frame
ns.MemFrames("others", function() return frame end)   -- (issue #175, /omt mem)
for _, e in ipairs({ "TRANSMOG_COLLECTION_UPDATED", "MERCHANT_SHOW", "MAIL_SHOW", "CURRENT_SPELL_CAST_CHANGED" }) do
    pcall(frame.RegisterEvent, frame, e)
end
L.handlers = {}
function L.handlers.TRANSMOG_COLLECTION_UPDATED()
    if ns.RefreshCard then ns.RefreshCard() end
end
function L.handlers.MERCHANT_SHOW() L.RemindBeforeSelling() end
function L.handlers.MAIL_SHOW() L.RemindBeforeSelling() end
function L.handlers.CURRENT_SPELL_CAST_CHANGED()
    if Disenchanting() then L.RemindBeforeSelling() end
end
frame:SetScript("OnEvent", function(_, event, ...)
    local fn = L.handlers[event]
    if fn then ns.Guard("looks " .. tostring(event), fn, ...) end
end)
