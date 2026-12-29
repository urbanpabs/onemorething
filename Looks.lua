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
    return L.IsNew(L.MadeItem(e))
end

---------------------------------------------------------------------------
-- Events: a look you just collected comes off the card at once
---------------------------------------------------------------------------
local frame = CreateFrame("Frame")
L.frame = frame
for _, e in ipairs({ "TRANSMOG_COLLECTION_UPDATED" }) do pcall(frame.RegisterEvent, frame, e) end
L.handlers = {}
function L.handlers.TRANSMOG_COLLECTION_UPDATED()
    if ns.RefreshCard then ns.RefreshCard() end
end
frame:SetScript("OnEvent", function(_, event, ...)
    local fn = L.handlers[event]
    if fn then ns.Guard("looks " .. tostring(event), fn, ...) end
end)
