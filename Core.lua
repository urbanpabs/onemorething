-- One More Thing: when you arrive somewhere with profession recipes for you (a city, a
-- town, a lone vendor out in the wild), shows the ones you can pick up right there. Built-in vendor and trainer data (Data.lua, from ForeverDB) is
-- corrected by what you see yourself when you open a vendor or trainer.

local ADDON, ns = ...
-- The version lives in one place: the TOC. Fall back for the test harness.
local GetMeta = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
ns.VERSION = (GetMeta and GetMeta(ADDON, "Version")) or "dev"

local db  -- OneMoreThingDB, set on ADDON_LOADED (shared by all your characters)
local me  -- this character's own part of it: db.chars[name-realm]
local CharKey, ClaimLegacyKnown

local DEFAULTS = {
    vendors = {},       -- [npc key] = { name, mapID, x, y, zone, seen, items = { [itemID] = {...} } }
    trainers = {},      -- [npc key] = { name, mapID, x, y, zone, seen, services = { [name] = {...} } }
    chars = {},         -- ["Name-Realm"] = { known, knownIDs, knownProf, profs, class, level, ... }
    lowWindow = -1,     -- hide recipes more than this many skill points below yours (-1 = show all: collect them all)
    laterAhead = 75,    -- "Later, for your other characters": up to this many skill points above theirs (ns.LATER_ALL = all)
    ignored = {},       -- ["i" .. itemID] or ["t" .. recipe name] = true
    forNew = false,     -- also show recipes for a character you haven't made yet (professions in watchProfs)
    forSale = false,    -- also show vendor recipes worth reselling on the auction house (with Auctionator)
    saleMin = 5000,     -- ...when you'd make at least this much (copper) after the 5% cut
    folded = {},        -- ["section:profession"] = true: profession headings you folded shut on the card
    opened = {},        -- ["later:profession"] = true: "Later" headings you opened (they start folded)
    capNoted = {},      -- ["profession:cap"] = true: told you once that this cap can be raised
    profIcons = {},     -- [profession] = icon, as the game shows it, for rows of professions you don't have
    sent = {},          -- ["itemID:alt name"] = { recipe, from, at }: recipes you mailed to an alt
    pins = {},          -- same keys: recipes you starred (shared by all your characters)
    errors = {},        -- the last few errors, for Report a bug
    soonWindow = 10,    -- also list recipes needing up to this many more skill points
    collapseAfter = 25, -- seconds before the card shrinks to a small pill (0 = never)
    pos = nil,          -- saved card position
    autoShow = true,        -- show the card when you arrive near recipes for you
    sound = true,           -- ...with a soft ping
    soundPinnedOnly = false, -- ...only when a starred recipe is there
    altRecipes = true,      -- also list vendor recipes your other characters could use
    buyAhead = true,        -- ...and ones sold here they can learn with a little more skill, on their own tab (issue #154)
    liveFace = true,        -- your own tab on the card wears your character's live face (issue #163)
    rowMenu = true,         -- right-click a card row for a short menu; its buttons work as before (issue #167)
    foodFor = true,         -- food and potion rows say which of your characters their stat suits, by class (issue #155)
    trainRanks = true,      -- trainers who can raise your skill cap, or teach a free profession you don't have
    autoShowSoon = false,   -- ...even when only "coming soon" recipes are there
    autoShowGray = false,   -- ...even when only recipes with no skill-up are there
    keepPill = true,        -- leave the small reminder after the card closes
    lookNew = true,         -- a "new look" note on recipe rows whose item has a look you haven't collected (issue #123)
    lookSell = true,        -- ...and before you sell, mail or disenchant gear with one: equip it once (issue #124)
    lookVendor = false,     -- ...and vendors here selling gear with one, on the card (issue #125; off until players have tried it)
    calmCount = true,       -- count pop-ups, quick closes and row clicks on this computer, for the bug report (issue #137)
    chatNotes = true,       -- short notes in the chat on their own (Kal66, Dec 20); commands always answer
    openAll = false,        -- the card opens on its whole list, scrolling (CookieCurse, Dec 20)
    hideInCombat = true,
    showSoon = true,
    includeVendors = true,
    includeTrainers = true,
    includeDrops = true,    -- mobs out in the world that drop a recipe you can use
    zoneDrops = true,       -- ...anywhere in the zone, not only nearby (issue #68, Jenology)
    zoneCheck = true,       -- built-in spots only count in the zone the game says they're in (issue #78)
    theme = "forever",      -- "forever" (the game's gold dialog edge, warm dark brown) or "modern" (flatter,
                            -- cooler); design v1, Jan 2. (Before it, cardStyle held the look.)
    effects = true,         -- our windows rise and fade in, fade out, and glow where you point; never in a fight (issue #223)
    compactCard = false,    -- a slim bar on arrival; a button per category opens its list
    cardTabs = true,        -- the card: a banner, a tab per character and kind, one list at a time (issue #75)
    showCollection = true,  -- "42 of 118" and a thin bar on each profession heading
    markOnly = true,        -- mark recipes only one vendor sells (limited stock), and show them early
    trainerMakes = true,    -- trainer recipes show what they make: its icon, and its tooltip with the reagents
    recipeCompare = true,   -- ...and when you can wear it, what you're wearing in that slot (issue #59)
    showMargin = true,      -- with Auctionator: what a vendor recipe sells for on the AH, after the 5% cut
    english = false,        -- our own words in English on a translated client (issue #43)
    resaleCheck = true,     -- ...checked against the price's age, your own sold and expired auctions, and what you hold (issue #33)
    resaleProven = true,    -- ...and only counted once one of your characters has sold it (issue #73)
    auctions = {},          -- [itemID] = { { kind = "sold"|"expired", n, prices, exp, at } }: the auction house's mail, as seen
    showUncollected = true, -- the Collections journal shows what you haven't collected (Collections.lua)
    watchProfs = {},        -- professions none of your characters have, watched anyway
    profOff = {},           -- [profession] = true to leave it out
    minimap = {},           -- LibDBIcon's saved position and hide flag
    welcomed = false,
    whatsNew = true,        -- after an update, a small card with what's new, once per version (issue #166)
    whatsNewSeen = nil,     -- ...the last version it showed (or skipped), for the whole account
}

---------------------------------------------------------------------------
-- Small helpers
---------------------------------------------------------------------------

-- WoW Forever hides some values ("secret values"); comparing or indexing one errors.
local function Secret(v)
    return issecretvalue and issecretvalue(v) or false
end

local function Clean(v)
    if v == nil or Secret(v) then return nil end
    return v
end
ns.Clean = Clean

-- Errors: the addon's entry points run inside a guard. A failure is kept (the last 10, also
-- across reloads) so Report a bug carries it without the player having to describe anything,
-- and it is handed to the game's error handler once, like any addon's error. (The pattern is
-- Manners' ns.Guard, by Sacha, MIT.)
ns.errors = {}
-- What the addon keeps in memory, for /omt mem (issue #168): each cache a file keeps registers
-- a way to read it, so the split can name it. Reading only: nothing here changes a cache.
ns.CACHES = {}
function ns.MemCache(name, get) ns.CACHES[#ns.CACHES + 1] = { name = name, get = get } end
-- The frames we make, by owner (issue #175): each file registers what holds its frames, next to
-- the local that holds them. get returns a frame, a list of frames, or nil (not made yet).
-- Owners: "card rows", "card tabs", "the card", "What's new card", "row menu", "settings page",
-- "others". Reading only: nothing here makes or changes a frame.
ns.FRAME_OWNERS = {}
function ns.MemFrames(owner, get) ns.FRAME_OWNERS[#ns.FRAME_OWNERS + 1] = { owner = owner, get = get } end
-- What loading our code files keeps (functions, and the small tables they set up), in KB. The
-- game can't measure code, so this is the harness's measure; its ISSUE 175 test fails, with the
-- new number, when this is more than 15% off.
ns.MEM_CODE_KB = 798
local shouted = {}
ns.MemCache("errors said once", function() return shouted end)
function ns.Guard(label, fn, ...)
    local ok, err = pcall(fn, ...)
    if ok then return true end
    label, err = tostring(label), tostring(err)
    local list = (ns.db and ns.db.errors) or ns.errors
    local at = date and date("%Y-%m-%d %H:%M") or ""
    local same
    for _, e in ipairs(list) do if e.where == label and e.err == err then same = e end end
    if same then
        same.count, same.at = (same.count or 1) + 1, at
    else
        list[#list + 1] = { at = at, where = label, err = err, count = 1, version = ns.VERSION }
        while #list > 10 do table.remove(list, 1) end
    end
    if not shouted[label] then
        shouted[label] = true
        local handler = geterrorhandler and geterrorhandler()
        if type(handler) == "function" then pcall(handler, "One More Thing: " .. label .. ": " .. err) end
    end
    return false
end

function ns.Print(msg)
    DEFAULT_CHAT_FRAME:AddMessage("|cff8fd3ffOne More Thing|r: " .. msg)
end
-- What we say on our own, not in answer to a command: off with the Chat notes switch (Kal66,
-- Dec 20: "I have a mail addon that does the same already")
function ns.Note(msg)
    if ns.db and ns.db.chatNotes == false then return end
    ns.Print(msg)
end

-- "Formula: Enchant Bracer - Lesser Strength" -> "Enchant Bracer - Lesser Strength"
function ns.RecipeFromItemName(itemName)
    if type(itemName) ~= "string" then return nil end
    local rest = itemName:match("^[^:]+:%s*(.+)$")
    return rest or itemName
end

-- Turns a game format string ("Requires %s (%d)") into a Lua pattern.
function ns.FormatToPattern(fmt)
    if type(fmt) ~= "string" then return nil end
    local p = fmt:gsub("%%%d%$", "%%")                    -- "%1$s" -> "%s"
    p = p:gsub("([%(%)%.%[%]%+%-%*%?%^%$])", "%%%1")      -- escape pattern characters
    p = p:gsub("%%s", "(.+)"):gsub("%%d", "(%%d+)")
    return "^" .. p .. "$"
end

local REQ_PATTERN = ns.FormatToPattern(ITEM_MIN_SKILL or "Requires %s (%d)")
local REQ_PATTERN_EN = "^Requires (.+) %((%d+)%)$"
local KNOWN_TEXT = ITEM_SPELL_KNOWN or "Already known"

-- Reads a tooltip data table: is it "Already known", and what skill does it need?
function ns.ReadTooltipData(data, profession)
    if type(data) ~= "table" or type(data.lines) ~= "table" then return nil, nil end
    local known, req
    for _, line in ipairs(data.lines) do
        local text = Clean(line.leftText)
        if type(text) == "string" then
            if text == KNOWN_TEXT then known = true end
            local skill, rank = text:match(REQ_PATTERN)
            if not skill then skill, rank = text:match(REQ_PATTERN_EN) end
            if skill and rank and (not profession or skill == profession) then
                req = tonumber(rank)
            end
        end
    end
    return known, req
end

local function TooltipForItemID(itemID)
    if not (C_TooltipInfo and C_TooltipInfo.GetItemByID) then return nil end
    local ok, data = pcall(C_TooltipInfo.GetItemByID, itemID)
    if ok then return data end
end

local function TooltipForMerchantItem(index)
    if not (C_TooltipInfo and C_TooltipInfo.GetMerchantItem) then return nil end
    local ok, data = pcall(C_TooltipInfo.GetMerchantItem, index)
    if ok then return data end
end

local function Money(copper)
    if type(copper) ~= "number" or copper <= 0 then return nil end
    local fn = (C_CurrencyInfo and C_CurrencyInfo.GetCoinTextureString) or GetCoinTextureString
    if fn then
        local ok, text = pcall(fn, copper)
        if ok and type(text) == "string" then return text end
    end
    return string.format("%.2fg", copper / 10000)
end
ns.Money = Money

-- Where you are standing: map, x, y (0-1), and the zone name.
function ns.Here()
    if not (C_Map and C_Map.GetBestMapForUnit) then return nil end
    local ok, mapID = pcall(C_Map.GetBestMapForUnit, "player")
    mapID = ok and Clean(mapID) or nil
    if not mapID then return nil end
    local x, y
    if C_Map.GetPlayerMapPosition then
        local okPos, pos = pcall(C_Map.GetPlayerMapPosition, mapID, "player")
        if okPos and pos and pos.GetXY then
            local px, py = pos:GetXY()
            x, y = Clean(px), Clean(py)
        end
    end
    local zone = GetRealZoneText and Clean(GetRealZoneText()) or nil
    return mapID, x, y, zone
end

-- The NPC you are talking to: a stable key, a name, and how we knew (for /omt debug).
-- Forever can hide unit names and IDs ("secret values"); then we use the built-in
-- vendor or trainer standing closest to you, and as a last resort the spot itself.
local function NearestSeedNpc(kind)
    local S = ns.SEED
    local mapID, px, py = ns.Here()
    if not (S and mapID and px and py) then return nil end
    local best, bestID, bestName = 0.03 * 0.03, nil, nil   -- within a few steps
    for npcID, entry in pairs(kind == "trainer" and S.trainers or S.vendors) do
        for _, spot in ipairs(entry[3]) do
            if spot[1] == mapID then
                local dx, dy = spot[2] / 10000 - px, spot[3] / 10000 - py
                local d = dx * dx + dy * dy
                if d < best then best, bestID, bestName = d, npcID, entry[1] end
            end
        end
    end
    if bestID then return "npc" .. bestID, bestName end
end

local function NpcIdentity(kind)
    local name = Clean(UnitName("npc"))
    local guid = Clean(UnitGUID("npc"))
    local npcID = type(guid) == "string" and select(6, strsplit("-", guid)) or nil
    if name then return (npcID and ("npc" .. npcID)) or name, name, "unit" end
    local key, seedName = NearestSeedNpc(kind)
    if key then return key, seedName, "nearest built-in " .. (kind or "npc") end
    local mapID, px, py = ns.Here()
    if mapID and px and py then
        return string.format("spot%d:%d:%d", mapID, px * 1000, py * 1000),
            (kind == "trainer" and "a trainer" or "a vendor"), "spot"
    end
    return nil, nil, "no name and no position"
end

-- Your professions and skill: { ["Enchanting"] = { rank = 190, max = 225, icon = ... } }
-- Professions with no recipe window to open (nothing to read, so never ask)
ns.NO_WINDOW = { Herbalism = true, Skinning = true, Fishing = true }
-- Secondary professions: don't use one of your two profession slots
ns.SECONDARY = { Cooking = true, ["First Aid"] = true, Fishing = true }

-- "Journeyman Herbalist" -> the skill cap it gives (150), or nil for an ordinary recipe
local RANK_CAP = { Apprentice = 75, Journeyman = 150, Expert = 225, Artisan = 300 }
-- The level each rank asks in Forever, by the cap it gives, for gathering too (Paula, Dec 23:
-- Artisan Herbalism asks level 35, and the card called it "Available now" at 33; the Classic data
-- says gathering ranks ask none)
local RANK_LEVEL = { [150] = 10, [225] = 20, [300] = 35 }
function ns.RankLevel(spellID)
    local sp = ns.SEED and ns.SEED.spells[spellID]
    if not sp then return 0 end
    return math.max(sp[5] or 0, RANK_LEVEL[sp[9]] or 0)
end
local RANK_NOUN = { Alchemist = "Alchemy", Blacksmith = "Blacksmithing", Cook = "Cooking", Enchanting = "Enchanting",
    Engineer = "Engineering", ["First Aid"] = "First Aid", Fishing = "Fishing", Herbalist = "Herbalism",
    Leatherworking = "Leatherworking", Miner = "Mining", Skinning = "Skinning", Tailor = "Tailoring",
    Alchemy = "Alchemy", Blacksmithing = "Blacksmithing", Cooking = "Cooking", Engineering = "Engineering",
    Herbalism = "Herbalism", Mining = "Mining", Tailoring = "Tailoring" }
function ns.RankCap(name)
    if type(name) ~= "string" then return nil end
    local word, rest = name:match("^(%a+) (.+)$")
    if word and RANK_CAP[word] and RANK_NOUN[rest] then return RANK_CAP[word], RANK_NOUN[rest] end
end

-- A book a vendor sells that raises a skill cap (issue #86: in Forever, Expert Cooking, Fishing
-- and First Aid come from books, not trainers): item -> the cap it gives and its profession.
-- In the data it's a vendor item that teaches no recipe and is named for a rank ("Expert Cookbook").
local bookRanks
ns.MemCache("rank books", function() return bookRanks end)
function ns.BookRank(itemID)
    local S = ns.SEED
    if not (S and type(itemID) == "number") then return nil end
    if not bookRanks then
        bookRanks = {}
        for _, v in pairs(S.vendors) do
            for _, row in ipairs(v[4]) do
                local item = S.items[row[1]]
                local word = item and (row[7] or 0) == 0 and item[1]:match("^(%a+) ")
                if word and RANK_CAP[word] and S.profs[row[2]] then bookRanks[row[1]] = { RANK_CAP[word], S.profs[row[2]] } end
            end
        end
    end
    local b = bookRanks[itemID]
    if b then return b[1], b[2] end
end

function ns.Professions()
    local out = {}
    if not (GetProfessions and GetProfessionInfo) then return out end
    local function Pack(...) return { n = select("#", ...), ... } end
    local list = Pack(pcall(GetProfessions))
    if not list[1] then return out end
    for i = 2, list.n do     -- the list can have nil gaps (no second profession, and so on)
        local index = list[i]
        if type(index) == "number" and not Secret(index) then
            local ok, name, icon, rank, maxRank = pcall(GetProfessionInfo, index)
            if ok and type(name) == "string" and not Secret(name) and type(rank) == "number" and not Secret(rank) then
                out[name] = { rank = rank, max = maxRank, icon = icon }
            if icon and ns.db and ns.db.profIcons then ns.db.profIcons[name] = icon end
            end
        end
    end
    return out
end

---------------------------------------------------------------------------
-- Known recipes (from your profession windows)
---------------------------------------------------------------------------

-- Built-in data: recipe name -> profession, so a learned recipe tells us which window was read
local seedProfOf
ns.MemCache("recipe professions", function() return seedProfOf end)
local function SeedProfOf(lowerName)
    if not seedProfOf then
        seedProfOf = {}
        local S = ns.SEED
        if S then
            for _, spell in pairs(S.spells) do
                seedProfOf[spell[1]:lower()] = S.profs[spell[2]]
                if spell[6] then seedProfOf[spell[6]] = S.profs[spell[2]] end
            end
            for _, vendor in pairs(S.vendors) do
                for _, row in ipairs(vendor[4]) do
                    local item = S.items[row[1]]
                    local recipe = item and ns.RecipeFromItemName(item[1])
                    if recipe then seedProfOf[recipe:lower()] = S.profs[row[2]] end
                end
            end
        end
    end
    return seedProfOf[lowerName]
end

function ns.MarkKnown(recipeName, fromWindow)
    if type(recipeName) == "string" and not Secret(recipeName) and recipeName ~= "" then
        local lower = recipeName:lower()
        me.known[lower] = true
        if fromWindow then
            local prof = SeedProfOf(lower)
            if prof then me.knownProf[prof] = true end
        end
    end
end

local function CacheKnownTradeSkill()
    if not (C_TradeSkillUI and C_TradeSkillUI.GetAllRecipeIDs and C_TradeSkillUI.GetRecipeInfo) then return end
    local ok, ids = pcall(C_TradeSkillUI.GetAllRecipeIDs)
    if not ok or type(ids) ~= "table" then return end
    for _, id in ipairs(ids) do
        local okInfo, info = pcall(C_TradeSkillUI.GetRecipeInfo, id)
        if okInfo and type(info) == "table" and Clean(info.learned) then
            ns.MarkKnown(Clean(info.name), true)
            local recipeID = Clean(info.recipeID) or id
            if type(recipeID) == "number" then
                me.knownIDs[recipeID] = true
                local prof = SeedProfOf(recipeID)
                if prof then me.knownProf[prof] = true end
            end
        end
    end
end

-- Older craft window (some clients use it for Enchanting)
local function CacheKnownCraft()
    if not (GetNumCrafts and GetCraftInfo) then return end
    local ok, count = pcall(GetNumCrafts)
    if not ok or type(count) ~= "number" then return end
    for i = 1, count do
        local okInfo, name, _, kind = pcall(GetCraftInfo, i)
        if okInfo and kind ~= "header" then ns.MarkKnown(Clean(name), true) end
    end
end

-- "You have learned how to create a new item: %s."
local LEARN_PATTERN = ns.FormatToPattern(ERR_LEARN_RECIPE_S or "You have learned how to create a new item: %s.")
local LEARN_SPELL_PATTERN = ns.FormatToPattern(ERR_LEARN_SPELL_S or "You have learned a new spell: %s.")

function ns.IsKnown(entry)
    local cap = ns.BookCap and ns.BookCap(entry)
    if cap then   -- a cap book: known once your cap is that high (never by name)
        local p = entry.prof and ns.Professions and ns.Professions()[entry.prof]
        return (p and p.max and p.max >= cap) and true or false
    end
    if entry.recipe and me.known[entry.recipe:lower()] then return true end
    -- Names can differ between Classic and Forever; the recipe's spell ID can't
    if entry.learnID then
        if me.knownIDs[entry.learnID] then return true end
        if IsPlayerSpell then
            local ok, has = pcall(IsPlayerSpell, entry.learnID)
            if ok and Clean(has) then me.knownIDs[entry.learnID] = true return true end
        end
    end
    if entry.itemID then
        local known = ns.ReadTooltipData(TooltipForItemID(entry.itemID))
        if known then
            ns.MarkKnown(entry.recipe)
            return true
        end
    end
    return false
end

-- Asks the game directly which recipes you know (no window needed), for every profession
-- you have. Works when the client answers IsPlayerSpell for recipes; otherwise the
-- profession windows still teach us, as before. Returns true if the game answered.
function ns.DetectKnown()
    local S = ns.SEED
    if not (S and IsPlayerSpell) then return false end
    local profs = ns.Professions()
    local answered = false
    local function Try(spellID, prof)
        if not spellID or spellID == 0 or not profs[prof] then return end
        local ok, has = pcall(IsPlayerSpell, spellID)
        if ok and Clean(has) then
            me.knownIDs[spellID] = true
            me.knownProf[prof] = true
            answered = true
        end
    end
    for _, spell in pairs(S.spells) do Try(spell[6], S.profs[spell[2]]) end
    for _, vendor in pairs(S.vendors) do
        for _, row in ipairs(vendor[4]) do Try(row[7], S.profs[row[2]]) end
    end
    ns.autoDetect = answered
    return answered
end

---------------------------------------------------------------------------
-- Scanning vendors and trainers
---------------------------------------------------------------------------

local RECIPE_CLASS = (Enum and Enum.ItemClass and Enum.ItemClass.Recipe) or 9

local function MerchantCount()
    if C_MerchantFrame and C_MerchantFrame.GetNumItems then
        local ok, n = pcall(C_MerchantFrame.GetNumItems)
        if ok and type(n) == "number" then return n end
    end
    if GetMerchantNumItems then
        local ok, n = pcall(GetMerchantNumItems)
        if ok and type(n) == "number" then return n end
    end
    return 0
end

local function MerchantItem(index)
    local name, price, numAvailable, extended
    if C_MerchantFrame and C_MerchantFrame.GetItemInfo then
        local ok, info = pcall(C_MerchantFrame.GetItemInfo, index)
        if ok and type(info) == "table" then
            name, price, numAvailable, extended = info.name, info.price, info.numAvailable, info.hasExtendedCost
        end
    end
    if not name and GetMerchantItemInfo then
        local ok, n, _, p, _, avail, _, _, ext = pcall(GetMerchantItemInfo, index)
        if ok then name, price, numAvailable, extended = n, p, avail, ext end
    end
    local itemID
    if GetMerchantItemID then
        local ok, id = pcall(GetMerchantItemID, index)
        if ok then itemID = id end
    end
    if not itemID and GetMerchantItemLink then
        local ok, link = pcall(GetMerchantItemLink, index)
        if ok and type(link) == "string" and not Secret(link) then
            itemID = tonumber(link:match("item:(%d+)"))
        end
    end
    return Clean(itemID), Clean(name), Clean(price), Clean(numAvailable), Clean(extended)
end

-- "12 Merchant's Favor" and the like, for items bought with something other than gold
local function ExtendedCostText(index)
    if not (GetMerchantItemCostInfo and GetMerchantItemCostItem) then return nil end
    local ok, count = pcall(GetMerchantItemCostInfo, index)
    if not ok or type(count) ~= "number" or count < 1 then return nil end
    local parts, currencyID, currencyAmount = {}, nil, nil
    for i = 1, count do
        local okItem, _, value, link, currencyName = pcall(GetMerchantItemCostItem, index, i)
        value, currencyName = okItem and Clean(value), okItem and Clean(currencyName)
        local label = currencyName
        if type(link) == "string" and not Secret(link) then
            label = label or link:match("%[(.-)%]")
            local id = tonumber(link:match("currency:(%d+)"))
            if id and not currencyID then currencyID, currencyAmount = id, tonumber(value) end
        end
        if value then parts[#parts + 1] = value .. " " .. (label or "tokens") end
    end
    if #parts == 0 then return nil end
    return table.concat(parts, " + "), currencyID, currencyAmount
end

-- A red "Requires <faction> - <standing>" line on a vendor's tooltip: you can't buy it yet
local REP_PATTERN = "^" .. (ITEM_REQ_REPUTATION or "Requires %s - %s")
    :gsub("([%^%$%(%)%.%[%]%*%+%-%?])", "%%%1"):gsub("%%s", "(.+)") .. "$"
local function RepNeededFromTooltip(data)
    if type(data) ~= "table" or type(data.lines) ~= "table" then return nil end
    for _, line in ipairs(data.lines) do
        local text = Clean(line.leftText)
        if type(text) == "string" then
            local faction, standing = text:match(REP_PATTERN)
            local color = line.leftColor
            local red = type(color) == "table" and (tonumber(Clean(color.r)) or 0) > 0.9
                and (tonumber(Clean(color.g)) or 1) < 0.3
            if faction and red then return "needs " .. standing .. " with " .. faction end
        end
    end
end

function ns.ScanMerchant()
    local key, npcName, how = NpcIdentity("vendor")
    ns.lastScan = { kind = "vendor", how = how, items = MerchantCount() }
    if not key then return end
    local mapID, x, y, zone = ns.Here()
    if not mapID then return end

    local items, newCount = {}, 0
    local old = db.vendors[key]
    local listed, unread = MerchantCount(), 0
    for index = 1, listed do
        local itemID, name, price, numAvailable, extended = MerchantItem(index)
        if not (itemID and name) then unread = unread + 1 end
        if itemID and name then
            local infoInstant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
            local _, _, subType, _, icon, classID = infoInstant(itemID)
            subType = Clean(subType)
            if classID == RECIPE_CLASS and type(subType) == "string" then
                local tip = TooltipForMerchantItem(index)
                local knownAtScan, req = ns.ReadTooltipData(tip, subType)
                local costText = Money(price)
                local currencyID, currencyAmount
                if extended then
                    local extra
                    extra, currencyID, currencyAmount = ExtendedCostText(index)
                    costText = (costText and extra) and (costText .. " + " .. extra) or extra or costText
                end
                local quality = C_Item and C_Item.GetItemQualityByID and Clean(C_Item.GetItemQualityByID(itemID)) or nil
                items[itemID] = {
                    name = name, recipe = ns.RecipeFromItemName(name), prof = subType, req = req,
                    cost = costText, icon = icon, quality = quality,
                    copper = (not extended and type(Clean(price)) == "number") and Clean(price) or nil,
                    limited = (type(numAvailable) == "number" and numAvailable >= 0) or nil,
                    currencyID = currencyID, currencyAmount = currencyAmount,
                    repNeeded = RepNeededFromTooltip(tip),
                }
                if knownAtScan then ns.MarkKnown(items[itemID].recipe) end
                if not (old and old.items and old.items[itemID]) then newCount = newCount + 1 end
            end
        end
    end

    local saved = 0
    for _ in pairs(items) do saved = saved + 1 end
    ns.lastScan.saved, ns.lastScan.who = saved, npcName
    db.lastScan = ns.lastScan
    if next(items) then
        db.vendors[key] = { name = npcName, mapID = mapID, x = x, y = y, zone = zone, seen = time(), items = items }
        if ns.MarkHere then ns.MarkHere(key) end
        if newCount > 0 and not old then
            ns.Note(string.format("noted %d recipe%s sold by %s.", newCount, newCount == 1 and "" or "s", npcName))
        end
    else
        -- No recipes for sale. For a vendor the built-in data says sells recipes, that's worth
        -- knowing (sold out, or the data is wrong): keep an empty record so the card stops
        -- sending you there. Only when the whole list was read, so a slow load can't wipe a vendor.
        local npcID = tonumber(key:match("^npc(%d+)$"))
        local seeded = npcID and ns.SEED and ns.SEED.vendors[npcID]
        if seeded and listed > 0 and unread == 0 then
            db.vendors[key] = { name = npcName, mapID = mapID, x = x, y = y, zone = zone, seen = time(), items = {} }
            if ns.MarkHere then ns.MarkHere(key) end
        elseif old then
            db.vendors[key] = nil   -- no longer sells recipes
        end
    end
end

local SERVICE_TYPES = { available = true, unavailable = true, used = true, header = true }

local PROF_NAMES
ns.MemCache("profession names", function() return PROF_NAMES end)
local function IsProfessionName(name)
    if not PROF_NAMES then
        PROF_NAMES = {}
        local S = ns.SEED
        for _, prof in pairs(S and S.profs or {}) do PROF_NAMES[prof] = true end
    end
    return PROF_NAMES[name] or ns.Professions()[name] ~= nil
end

-- Reads the open trainer window. Forever can fill the list a moment after the window
-- opens, so this runs a few times (and on every TRAINER_UPDATE); it saves as soon as
-- it finds something. What it saw is kept for /omt debug.
function ns.ScanTrainer()
    local diag = { kind = "trainer" }
    ns.lastScan, db.lastScan = diag, diag
    if not (GetNumTrainerServices and GetTrainerServiceInfo and GetTrainerServiceSkillReq) then
        diag.stop = "this client has no trainer functions"
        return
    end
    local key, npcName, how = NpcIdentity("trainer")
    diag.how, diag.who = how, npcName
    if not key then diag.stop = "couldn't tell who the trainer is" return end
    local mapID, x, y, zone = ns.Here()
    if not mapID then diag.stop = "no map position" return end

    local okCount, count = pcall(GetNumTrainerServices)
    count = okCount and Clean(count) or nil
    diag.count = count
    if type(count) ~= "number" then diag.stop = "the game didn't say how many services" return end
    if count == 0 then diag.stop = "the list was empty (still loading?)" return end

    local services, used, headers, noSkill = {}, 0, 0, 0
    local section       -- the heading a service sits under ("Reagents"): it can be folded shut
    for index = 1, count do
        -- Classic gives (name, rank, type); Forever gives (name, type, icon, ...).
        -- Take whichever of the two is a service type.
        local ok, name, second, third = pcall(GetTrainerServiceInfo, index)
        name = ok and Clean(name) or nil
        local category
        for _, v in ipairs({ ok and Clean(second) or false, ok and Clean(third) or false }) do
            if SERVICE_TYPES[v] then category = v break end
        end
        if category == "header" then
            headers = headers + 1
            section = type(name) == "string" and name or nil
        elseif name then
            local okReq, skill, rank = pcall(GetTrainerServiceSkillReq, index)
            skill, rank = okReq and Clean(skill), okReq and Clean(rank)
            if index == 1 or not diag.sample then
                diag.sample = string.format("%s / %s / %s %s", tostring(name), tostring(category),
                    tostring(skill), tostring(rank))
            end
            -- Forever may hide the skill name: work it out from the recipe instead
            if type(skill) ~= "string" then skill = SeedProfOf(name:lower()) end
            if type(skill) ~= "string" then
                noSkill = noSkill + 1
            elseif name ~= skill and not IsProfessionName(name) then   -- skip the rank itself
                if category == "used" then
                    ns.MarkKnown(name, true)
                    used = used + 1
                else
                    local cost = GetTrainerServiceCost and select(2, pcall(GetTrainerServiceCost, index)) or nil
                    local level = GetTrainerServiceLevelReq and select(2, pcall(GetTrainerServiceLevelReq, index)) or nil
                    local icon = GetTrainerServiceIcon and select(2, pcall(GetTrainerServiceIcon, index)) or nil
                    services[name] = {
                        recipe = name, prof = skill, req = tonumber(Clean(rank)),
                        cost = Money(Clean(cost)), level = tonumber(Clean(level)), icon = Clean(icon),
                        section = section,
                    }
                end
            end
        end
    end
    local saved = 0
    for _ in pairs(services) do saved = saved + 1 end
    diag.saved, diag.used, diag.headers, diag.noSkill = saved, used, headers, noSkill

    if next(services) then
        local old = db.trainers[key]
        db.trainers[key] = { name = npcName, mapID = mapID, x = x, y = y, zone = zone, seen = time(), services = services }
        if ns.MarkHere then ns.MarkHere(key) end
        if not old then
            ns.Note(string.format("noted %d recipe%s taught by %s.", saved, saved == 1 and "" or "s", npcName))
        end
    elseif used == 0 then
        diag.stop = "no recipes in the list"
    end
end

---------------------------------------------------------------------------
-- What to show here
---------------------------------------------------------------------------

-- Is a spot "here"? Cities count as one place; elsewhere, within about a town's width.
local NEAR = 0.08
local function IsCity(mapID)
    return ns.SEED and ns.SEED.cities[mapID] or false
end

-- Outside cities "here" is measured in yards: a share of the map was much more on big zones
-- (Teldrassil: the card came up in the woods, ~290 yards from Dolanaar, Dec 12). The game
-- gives each map's size in yards; without it, the old share of the map.
local NEAR_YARDS = 120   -- about the edge of a town (200 yards out felt like the woods, Dec 12)
local mapYards = {}
ns.MemCache("map sizes", function() return mapYards end)
local function MapYards(mapID)
    local known = mapYards[mapID]
    if known ~= nil then return known or nil end
    local w, h
    if C_Map and C_Map.GetMapWorldSize then
        local ok, a, b = pcall(C_Map.GetMapWorldSize, mapID)
        if ok and type(a) == "number" and type(b) == "number" and a > 0 and b > 0 then w, h = a, b end
    end
    if not w and C_Map and C_Map.GetWorldPosFromMapPos and CreateVector2D then
        local ok1, _, p0 = pcall(C_Map.GetWorldPosFromMapPos, mapID, CreateVector2D(0, 0))
        local ok2, _, p1 = pcall(C_Map.GetWorldPosFromMapPos, mapID, CreateVector2D(1, 1))
        if ok1 and ok2 and type(p0) == "table" and type(p1) == "table" and p0.x and p1.x then
            -- the game's world x runs along the map's height, its y along the width
            w, h = math.abs(p1.y - p0.y), math.abs(p1.x - p0.x)
            if w == 0 or h == 0 then w, h = nil, nil end
        end
    end
    mapYards[mapID] = w and { w, h } or false
    return mapYards[mapID] or nil
end
function ns._ForgetMapSizes() wipe(mapYards) end   -- (tests)
-- For the bug report: how "nearby" is measured on this map
function ns.NearMeasure(mapID)
    if IsCity(mapID) then return "the whole city" end
    local size = MapYards(mapID)
    return size and string.format("%d yards (map %dx%d)", NEAR_YARDS, size[1], size[2]) or "a share of the map (no map size from the game)"
end

-- How far it is, in yards, rounded to 50 (nil when the game doesn't give the map's size)
function ns.YardsTo(mapID, x, y, px, py)
    local size = MapYards(mapID)
    if not (size and x and y and px and py) then return nil end
    local dx, dy = (x - px) * size[1], (y - py) * size[2]
    return math.max(50, math.floor(math.sqrt(dx * dx + dy * dy) / 50 + 0.5) * 50)
end

-- Where a map spot is in the world: continent, then world x and y (nil when the game won't say)
function ns.WorldPos(mapID, x, y)
    if not (C_Map and C_Map.GetWorldPosFromMapPos and CreateVector2D and mapID and x and y) then return nil end
    local ok, c, pos = pcall(C_Map.GetWorldPosFromMapPos, mapID, CreateVector2D(x, y))
    c = ok and Clean(c)
    if type(c) ~= "number" or type(pos) ~= "table" then return nil end
    local wx, wy = Clean(pos.x), Clean(pos.y)
    if type(wx) ~= "number" or type(wy) ~= "number" then return nil end
    return c, wx, wy
end

-- Distance from (px, py) to (x, y) in "nearby" units: 1 = the edge of nearby
local function Reach(mapID, x, y, px, py)
    local size = MapYards(mapID)
    if size then
        local dx, dy = (x - px) * size[1], (y - py) * size[2]
        return math.sqrt(dx * dx + dy * dy) / NEAR_YARDS
    end
    local dx, dy = x - px, y - py
    return math.sqrt(dx * dx + dy * dy) / NEAR
end

local function Near(mapID, x, y, px, py)
    if IsCity(mapID) or not (x and y and px and py) then return true end
    return Reach(mapID, x, y, px, py) <= 1
end

-- Does an NPC of this faction in the data serve this side ("Alliance", "Horde" or nil)? No faction,
-- "" and "AH" are neutral: both sides shop there (issue #225: the only-seller check once skipped
-- them). One rule, used everywhere a faction from the data meets a character's side.
function ns.ServesSide(faction, side)
    if not faction or faction == "" or faction == "AH" then return true end
    if side == "Alliance" then return faction == "A" end
    if side == "Horde" then return faction == "H" end
    return true
end

local function FactionOK(faction)
    return ns.ServesSide(faction, UnitFactionGroup and Clean(UnitFactionGroup("player")))
end

-- Some recipes come in a Horde and an Alliance version under one name, at the same trainer
-- (Faction Banner): only your faction's version is for you
function ns.SpellFactionOK(spellID)
    local S = ns.SEED
    return FactionOK(S and S.spellFaction and S.spellFaction[spellID])
end

-- Is this spot really in this zone, by the game's own answer (issue #78)? A zone's map is a
-- rectangle that overlaps its neighbors, so a point on the Barrens' edge can be in Stonetalon.
-- The data build already checks every spot against Forever's zone borders; this asks the game
-- too, where it can say: the spot on the continent's map, and which zone is there. True when
-- the game can't say (no answer is never a reason to hide something). Asked once per spot.
local inZone = {}
ns.MemCache("spots in zones", function() return inZone end)
local function SpotInZone(mapID, x, y)
    if IsCity(mapID) then return true end   -- (a city sits inside its zone's rectangle)
    local key = mapID .. ":" .. x .. ":" .. y
    local known = inZone[key]
    if known ~= nil then return known end
    local answer = true
    if C_Map and C_Map.GetMapInfo and C_Map.GetMapRectOnMap and C_Map.GetMapInfoAtPosition then
        local ok, info = pcall(C_Map.GetMapInfo, mapID)
        local top = ok and type(info) == "table" and Clean(info.parentMapID)
        if type(top) == "number" and top > 0 then
            local ok2, minX, maxX, minY, maxY = pcall(C_Map.GetMapRectOnMap, mapID, top)
            if ok2 and type(minX) == "number" and type(maxX) == "number" and type(minY) == "number" and type(maxY) == "number" then
                local cx, cy = minX + x * (maxX - minX), minY + y * (maxY - minY)
                local ok3, at = pcall(C_Map.GetMapInfoAtPosition, top, cx, cy)
                local atID = ok3 and type(at) == "table" and Clean(at.mapID)
                -- another zone of the same continent: not here. This zone, a map inside it, the
                -- continent itself or no answer: here.
                if type(atID) == "number" and atID ~= mapID and atID ~= top and Clean(at.parentMapID) == top
                    and not IsCity(atID) then
                    answer = false
                end
            end
        end
    end
    inZone[key] = answer
    return answer
end
function ns._ForgetSpotZones() wipe(inZone) end   -- (tests)
ns.SpotInZone = SpotInZone

-- A built-in NPC's spot on this map, or nil
local function SeedSpot(spots, mapID)
    for _, spot in ipairs(spots) do
        if spot[1] == mapID and (not db.zoneCheck or SpotInZone(mapID, spot[2] / 10000, spot[3] / 10000)) then
            return spot[2] / 10000, spot[3] / 10000
        end
    end
end

-- A mob roams: its spot closest to you on this map
local function NearestSeedSpot(spots, mapID, px, py)
    local bx, by, best
    for _, spot in ipairs(spots) do
        if spot[1] == mapID and (not db.zoneCheck or SpotInZone(mapID, spot[2] / 10000, spot[3] / 10000)) then
            local x, y = spot[2] / 10000, spot[3] / 10000
            local d = (px and py) and ((x - px) ^ 2 + (y - py) ^ 2) or 0
            if not best or d < best then bx, by, best = x, y, d end
        end
    end
    return bx, by
end

-- Auctionator's last scanned price for an item, in copper, or nil (not installed, never seen)
-- What a trainer recipe makes (issue #21). Trainers teach spells, not recipe scrolls, so the row
-- shows the item it makes: its icon, and its tooltip with the reagents. Works for built-in rows
-- (their spell) and for trainers you've opened (found by profession and name, never name alone:
-- Forever has recipes with the same name in two professions, issue #20). Nil when the setting
-- is off or the data doesn't know.
local seedSpellByName
ns.MemCache("trainer spells", function() return seedSpellByName end)
function ns.SeedTrainerSpell(prof, recipe)
    local S = ns.SEED
    if not (S and S.spells and prof and type(recipe) == "string") then return nil end
    if not seedSpellByName then
        seedSpellByName = {}
        for id, sp in pairs(S.spells) do
            local p = S.profs[sp[2]]
            if p and not ((sp[9] or 0) > 0) then
                local k = p .. ":" .. sp[1]:lower()
                -- one per name: the lowest id, so it doesn't change from load to load
                if not seedSpellByName[k] or id < seedSpellByName[k] then seedSpellByName[k] = id end
            end
        end
    end
    return seedSpellByName[prof .. ":" .. recipe:lower()]
end

function ns.ItemIcon(itemID)
    if type(itemID) ~= "number" then return nil end
    local icon
    if C_Item and C_Item.GetItemIconByID then
        local ok, v = pcall(C_Item.GetItemIconByID, itemID); if ok then icon = Clean(v) end
    end
    if not icon and GetItemIcon then
        local ok, v = pcall(GetItemIcon, itemID); if ok then icon = Clean(v) end
    end
    return icon or nil
end

function ns.TrainerMakes(entry)
    local S = ns.SEED
    if not (db and db.trainerMakes and S and S.makes and entry) then return nil end
    local spellID = entry.spellID or ns.SeedTrainerSpell(entry.prof, entry.recipe)
    local mk = spellID and S.makes[spellID]
    if not mk or not mk[1] then return nil end
    local reagents
    if mk[2] then
        reagents = {}
        for i = 2, #mk - 1, 2 do reagents[#reagents + 1] = { id = mk[i], count = mk[i + 1] } end
    end
    local sp = S.spells[spellID]
    return { product = mk[1], reagents = reagents, icon = ns.ItemIcon(mk[1]), learnID = sp and sp[6] }
end

-- "Crocolisk Meat, Small Flame Sac (2)", or nil until the game has every name (it loads them on
-- request; the tooltip asks again next time)
function ns.ReagentText(reagents)
    if type(reagents) ~= "table" or #reagents == 0 then return nil end
    local out = {}
    for _, r in ipairs(reagents) do
        local name
        if C_Item and C_Item.GetItemNameByID then
            local ok, v = pcall(C_Item.GetItemNameByID, r.id); if ok then name = Clean(v) end
        end
        if not name and GetItemInfo then
            local ok, v = pcall(GetItemInfo, r.id); if ok then name = Clean(v) end
        end
        if type(name) ~= "string" or name == "" then
            if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, r.id) end
            return nil
        end
        out[#out + 1] = (r.count or 1) > 1 and string.format("%s (%d)", name, r.count) or name
    end
    return table.concat(out, ", ")
end

function ns.AuctionPrice(itemID)
    local api = Auctionator and Auctionator.API and Auctionator.API.v1
    if not (api and api.GetAuctionPriceByItemID and type(itemID) == "number") then return nil end
    local ok, price = pcall(api.GetAuctionPriceByItemID, "One More Thing", itemID)
    price = ok and Clean(price) or nil
    return type(price) == "number" and price > 0 and price or nil
end

-- How many days old Auctionator's price is (0: today), or nil when it can't say
function ns.AuctionAge(itemID)
    local api = Auctionator and Auctionator.API and Auctionator.API.v1
    if not (api and api.GetAuctionAgeByItemID and type(itemID) == "number") then return nil end
    local ok, age = pcall(api.GetAuctionAgeByItemID, "One More Thing", itemID)
    age = ok and Clean(age) or nil
    return type(age) == "number" and age >= 0 and age or nil
end

-- A vendor recipe you could resell: what it fetches on the AH after the 5% cut, minus what it
-- costs here. Only for recipes that don't bind and cost plain gold; only when it's a gain.
local AH_CUT = 0.05
-- Holiday vendors stand in town only during their holiday (Khole Jinglepocket in Stormwind
-- showed on Dec 12; Winter Veil starts Dec 15). Dates are the realm's calendar, opening and
-- closing at 6:00 like the game's events. A holiday we don't know: shown, as before.
local HOLIDAYS = {
    winterveil = { from = { 12, 15, 6 }, to = { 1, 2, 6 } },   -- Dec 15 6:00 to Jan 2 6:00
    darkmoon = { calendar = "Darkmoon" },                       -- whenever the game's calendar has it today
    -- the rest of Forever's holidays (AllTheThings marks their quests and NPCs; Dec 13): by the
    -- calendar too, so a year's dates never need updating. Hidden when the calendar can't say.
    lunar = { calendar = "Lunar Festival" },
    hallowsend = { calendar = "Hallow's End" },
    loveintheair = { calendar = "Love is in the Air" },
    childrensweek = { calendar = "Children's Week" },
    harvest = { calendar = "Harvest Festival" },
}
-- Does the game's calendar have an event today whose title has this word? nil: can't tell
local function CalendarToday(word)
    local C = C_Calendar
    if not (C and C.GetNumDayEvents and C.GetDayEvent) then return nil end
    local now = C_DateAndTime and C_DateAndTime.GetCurrentCalendarTime and C_DateAndTime.GetCurrentCalendarTime()
    local day = now and now.monthDay or tonumber(date("%d"))
    local ok, n = pcall(C.GetNumDayEvents, 0, day)
    if not ok or type(n) ~= "number" then return nil end
    for i = 1, n do
        local okE, ev = pcall(C.GetDayEvent, 0, day, i)
        local title = okE and type(ev) == "table" and Clean(ev.title)
        if type(title) == "string" and title:find(word, 1, true) then return true end
    end
    return false
end
function ns.HolidayOpen(holiday, now)
    local h = holiday and HOLIDAYS[holiday]
    if not h then return true end
    -- (the Faire moves each month: only the calendar knows; when it can't say, it's hidden)
    if h.calendar then return CalendarToday(h.calendar) == true end
    if not now then
        now = C_DateAndTime and C_DateAndTime.GetCurrentCalendarTime and C_DateAndTime.GetCurrentCalendarTime()
        if not now then local t = date("*t"); now = { month = t.month, monthDay = t.day, hour = t.hour } end
    end
    local function n(m, d, hr) return m * 10000 + d * 100 + hr end
    local at = n(now.month, now.monthDay, now.hour or 0)
    local from, to = n(h.from[1], h.from[2], h.from[3]), n(h.to[1], h.to[2], h.to[3])
    if from <= to then return at >= from and at < to end
    return at >= from or at < to   -- runs over the new year
end

-- The built-in price for a vendor recipe (the cheapest vendor's), for scans saved before
-- they kept the plain gold price
local seedPrice
ns.MemCache("vendor prices", function() return seedPrice end)
local function SeedPrice(itemID)
    local S = ns.SEED
    if not S then return nil end
    if not seedPrice then
        seedPrice = {}
        for _, v in pairs(S.vendors) do
            for _, row in ipairs(v[4]) do
                if (row[10] or 0) == 0 and (row[4] or 0) > 0 and (not seedPrice[row[1]] or row[4] < seedPrice[row[1]]) then
                    seedPrice[row[1]] = row[4]
                end
            end
        end
    end
    return seedPrice[itemID]
end

function ns.AddMargin(e)
    if not db or not (db.showMargin or e.sale) or e.kind ~= "vendor" or not e.itemID then return end
    if not e.copper and not e.currencyID and not (type(e.cost) == "string" and e.cost:find("+", 1, true)) then
        e.copper = SeedPrice(e.itemID)
    end
    if not e.copper then return end
    local bind = e.bind or ns.BindType(e.itemID)
    if bind == "pickup" then return end
    local ah = ns.AuctionPrice(e.itemID)
    if not ah then return end
    local net = math.floor(ah * (1 - AH_CUT)) - e.copper
    if net > 0 then e.ahPrice, e.margin = ah, net end
    ns.ResaleProven(e, ah)
    ns.ResaleCheck(e, ah)
end

-- Resale advice you can trust with your gold (Paula, Dec 14, issue #33: six Schematic: Thorium
-- Grenade expired while the card said "make 5g 88s" from one old price). One price isn't enough:
--   the price's age: older than about a day, it's said and not counted as worth reselling;
--   your own results first: recent auctions that expired with none sold stop the suggestion;
--   what you hold: copies in your bags, bank or mail are said, with what to do, never "buy more";
--   what you've sold it for: the margin becomes a range, and the minimum uses its low end.
local RESALE_RECENT = 14 * 86400   -- (your auctions from the last two weeks count)
local STALE_DAYS = 1               -- (Auctionator's age in days: 0 today, 1 yesterday)
function ns.AuctionHistory(itemID)
    local out = { sold = 0, expired = 0, prices = {} }
    local h = db and db.auctions and db.auctions[itemID]
    if type(h) ~= "table" then return out end
    local now = time and time() or 0
    for _, ev in ipairs(h) do
        if now - (ev.at or 0) <= RESALE_RECENT then
            if ev.kind == "expired" then out.expired = out.expired + (ev.n or 1)
            elseif ev.kind == "sold" then
                out.sold = out.sold + (ev.n or 1)
                for _, p in ipairs(ev.prices or {}) do out.prices[#out.prices + 1] = p end
            end
        end
    end
    return out
end
-- Every sale of it by any of your characters (db.auctions is account-wide), as long as it's kept
function ns.SoldEver(itemID)
    local n, prices = 0, {}
    local h = db and db.auctions and db.auctions[itemID]
    if type(h) ~= "table" then return n, prices end
    for _, ev in ipairs(h) do
        if ev.kind == "sold" then
            n = n + (ev.n or 1)
            for _, p in ipairs(ev.prices or {}) do prices[#prices + 1] = p end
        end
    end
    return n, prices
end
-- Proven by sales (Paula, Dec 18, issue #73: she bought a Schematic: Thorium Grenade on a fresh
-- price, and none sold, even relisted at about 1g). A listed price is what a seller hopes for,
-- not a sale. Until one of your characters has sold it:
--   the setting on: no margin, so it neither clears the resale minimum nor puts a row under
--     resale; a row there for another reason says what it's listed at, "no sales seen yet";
--   the setting off: the tip shows as before, but says "try one first", never "buy more".
-- (Auctionator's public API has prices and their age, nothing about sales: it can't prove one.)
function ns.ResaleProven(e, ah)
    if not (db and e and e.kind == "vendor" and e.itemID and ah) then return end
    local sold, prices = ns.SoldEver(e.itemID)
    if sold > 0 then
        -- proven: from the low end of what it sold for (ResaleCheck does this when it's on)
        if db.resaleProven and not db.resaleCheck and #prices > 0 and e.copper then
            local lo, hi = ah, ah
            for _, p in ipairs(prices) do lo, hi = math.min(lo, p), math.max(hi, p) end
            local netLo = math.floor(lo * (1 - AH_CUT)) - e.copper
            local netHi = math.floor(hi * (1 - AH_CUT)) - e.copper
            e.margin = netLo > 0 and netLo or nil
            e.marginHigh = (e.margin and netHi > netLo) and netHi or nil
            e.ahPrice = e.margin and ah or nil
        end
        return
    end
    e.unsold, e.listedAt = true, ah
    if db.resaleProven then
        e.listedMargin, e.margin, e.ahPrice, e.noBuy = e.margin, nil, nil, "unsold"
    else
        e.tryOne = true
    end
end
-- What you hold of it on this character: bags, bank and mail
function ns.HeldCount(itemID)
    local n = 0
    if C_Item and C_Item.GetItemCount then
        local ok, v = pcall(C_Item.GetItemCount, itemID, true); v = ok and Clean(v)
        if type(v) == "number" then n = v end
    elseif GetItemCount then
        local ok, v = pcall(GetItemCount, itemID, true); v = ok and Clean(v)
        if type(v) == "number" then n = v end
    end
    local mail = ns.me and type(ns.me.inMail) == "table" and ns.me.inMail[itemID]
    return n + (type(mail) == "number" and mail or 0)
end
-- What a vendor pays for one, or nil
function ns.VendorPrice(itemID)
    local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    if not getInfo then return nil end
    local ok, v = pcall(function() return select(11, getInfo(itemID)) end)
    v = ok and Clean(v) or nil
    return type(v) == "number" and v > 0 and v or nil
end
function ns.ResaleCheck(e, ah)
    if not (db and db.resaleCheck and e and e.kind == "vendor" and e.itemID and ah) then return end
    e.about = true                                     -- never more precise than one scan
    local age = ns.AuctionAge(e.itemID)
    if age and age > STALE_DAYS then e.priceAge, e.noBuy = age, "stale" end
    local hist = ns.AuctionHistory(e.itemID)
    if hist.expired > 0 and hist.sold == 0 then e.ownExpired, e.noBuy = hist.expired, "expired" end
    -- what you've sold it for: a range, its low end for the minimum
    if #hist.prices > 0 and e.copper then
        local lo, hi = ah, ah
        for _, p in ipairs(hist.prices) do lo, hi = math.min(lo, p), math.max(hi, p) end
        local netLo = math.floor(lo * (1 - AH_CUT)) - e.copper
        local netHi = math.floor(hi * (1 - AH_CUT)) - e.copper
        e.margin = netLo > 0 and netLo or nil
        e.marginHigh = (e.margin and netHi > netLo) and netHi or nil
        e.ahPrice = e.margin and ah or nil
    end
    if e.sale then
        local held = ns.HeldCount(e.itemID)
        if held > 0 then
            e.held, e.heldExpired = held, hist.expired > 0 or nil
            e.relist = not e.noBuy and ah or nil
            e.vendorPrice = ns.VendorPrice(e.itemID)
        end
    end
end
-- "about 5g 89s": to the silver, never more precise than the data
function ns.About(copper)
    if type(copper) ~= "number" then return nil end
    if copper >= 100 then copper = math.floor(copper / 100 + 0.5) * 100 end
    return copper
end

-- "12% drop"
function ns.ChanceText(hundredths)
    if (hundredths or 0) == 0 then return "drop chance not known yet" end   -- (Forever's new drops)
    local pct = (hundredths or 0) / 100
    if pct >= 10 then return string.format("%d%% drop", math.floor(pct + 0.5)) end
    return string.format("%.1f%% drop", pct):gsub("%.0%%", "%%")
end

-- Has any of your characters (this one included) got this profession?
function ns.AnyCharacterHas(prof)
    for _, char in pairs(db and db.chars or {}) do
        if type(char) == "table" and char.profs and char.profs[prof] then return true end
    end
    return false
end


-- Every errand for this place: recipes you have the profession for, don't know yet,
-- and can use now ("ready") or soon (within soonWindow skill points).
-- Your own scans win over the built-in data for the same NPC.
---------------------------------------------------------------------------
-- Things a recipe needs besides skill: Merchant's Favor (or another currency) and
-- reputation. Returns a short reason when you can't buy it yet, or nil.
---------------------------------------------------------------------------

local STANDING = { "Hated", "Hostile", "Unfriendly", "Neutral", "Friendly", "Honored", "Revered", "Exalted" }

local function CurrencyInfo(id)
    if not (id and C_CurrencyInfo and C_CurrencyInfo.GetCurrencyInfo) then return nil end
    local ok, info = pcall(C_CurrencyInfo.GetCurrencyInfo, id)
    if ok and type(info) == "table" then return info end
end

function ns.CurrencyText(id, amount)
    if not (id and amount and amount > 0) then return nil end
    local info = CurrencyInfo(id)
    local name = info and Clean(info.name)
    if id == 3402 then name = "Favor" end   -- Merchant's Favor: short and clear on the card
    return amount .. " " .. (type(name) == "string" and name or "tokens")
end

-- Your standing (1-8) and the faction's name, or nil if the game won't say
local function Standing(factionID)
    if C_Reputation and C_Reputation.GetFactionDataByID then
        local ok, data = pcall(C_Reputation.GetFactionDataByID, factionID)
        if ok and type(data) == "table" then
            return tonumber(Clean(data.reaction)), Clean(data.name)
        end
    end
    if GetFactionInfoByID then
        local ok, name, _, standing = pcall(GetFactionInfoByID, factionID)
        if ok then return tonumber(Clean(standing)), Clean(name) end
    end
end

function ns.MissingRequirement(entry)
    if entry.repFaction and (entry.repRank or 0) > 0 then
        local have, name = Standing(entry.repFaction)
        if have and have < entry.repRank then
            return string.format("needs %s with %s", STANDING[entry.repRank] or "more reputation", name or "a faction")
        end
    end
    if entry.repNeeded then return entry.repNeeded end    -- seen at the vendor: "Requires ... - Friendly"
    if entry.currencyID and (entry.currencyAmount or 0) > 0 then
        local info = CurrencyInfo(entry.currencyID)
        local have = info and tonumber(Clean(info.quantity))
        if have and have < entry.currencyAmount then
            return string.format("needs %s (you have %d)", ns.CurrencyText(entry.currencyID, entry.currencyAmount), have)
        end
    end
end

-- Your other characters (same faction) who could learn this recipe right now and
-- don't know it yet. Only characters whose known recipes we've read count, so we
-- never tell you to send something they already have.
-- Your other characters who have the profession but need more skill for this recipe: for the
-- "Later, for your other characters" part of the card (Paula, Dec 13: a soulbound Formula Rime
-- would have to come back for at Enchanting 265)
-- Sold by one vendor only, in limited stock: worth knowing before you have the skill, since
-- nobody else on your side has it (Paula, Dec 13: "if limited to this specific vendor that
-- would be good to know for sure"). Most Forever recipes have one seller (big supply vendors),
-- so limited stock is what makes it rare. Returns that vendor's name.
local onlyIndex, onlyFaction
ns.MemCache("only sellers", function() return onlyIndex end)
function ns.OnlySeller(itemID)
    local S = ns.SEED
    if not (itemID and S and S.vendors) then return nil end
    local faction = UnitFactionGroup and UnitFactionGroup("player")
    if not onlyIndex or onlyFaction ~= faction then
        onlyIndex, onlyFaction = {}, faction
        local side = Clean(faction)
        for _, v in pairs(S.vendors) do
            if not v[5] and ns.ServesSide(v[2], side) then
                for _, row in ipairs(v[4]) do
                    local seen = onlyIndex[row[1]]
                    if seen == nil then onlyIndex[row[1]] = (row[5] == 1) and v[1] or false
                    elseif seen ~= v[1] then onlyIndex[row[1]] = false end
                end
            end
        end
    end
    return onlyIndex[itemID] or nil
end
function ns._ResetOnlySeller() onlyIndex = nil end

-- Collection: how many of a profession's recipes a character knows, of all the ones in our
-- data for your side (Paula, Dec 13: "x of y for each category so folks would see how far
-- they are along"). Only once that profession's window has been read, so it's never a guess.
-- The total grows as the data does: the tooltip says "so far".
local collectionSets, collectionFaction
ns.MemCache("collection sets", function() return collectionSets end)
local function CollectionSets()
    local faction = UnitFactionGroup and UnitFactionGroup("player")
    if collectionSets and collectionFaction == faction then return collectionSets end
    collectionSets, collectionFaction = {}, faction
    local S = ns.SEED
    if not S then return collectionSets end
    local function Add(prof, name, id)
        if not (prof and name) then return end
        local set = collectionSets[prof] or {}
        collectionSets[prof] = set
        local lower = name:lower()
        set[lower] = set[lower] or {}
        if id then set[lower][#set[lower] + 1] = id end
    end
    for spellID, spell in pairs(S.spells or {}) do
        if (spell[9] or 0) == 0 and ns.SpellFactionOK(spellID) then
            Add(S.profs[spell[2]], spell[1], spellID)
            if spell[6] and spell[6] ~= 0 then Add(S.profs[spell[2]], spell[1], spell[6]) end
        end
    end
    local function FromItem(itemID, profIndex, learnID)
        local item = S.items[itemID]
        local recipe = item and ns.RecipeFromItemName(item[1])
        if recipe then Add(S.profs[profIndex], recipe, (learnID and learnID ~= 0) and learnID or nil) end
    end
    for _, v in pairs(S.vendors or {}) do
        if FactionOK(v[2]) then for _, row in ipairs(v[4]) do FromItem(row[1], row[2], row[7]) end end
    end
    for _, d in pairs(S.drops or {}) do
        for _, row in ipairs(d[4] or {}) do FromItem(row[1], row[2], row[5]) end
    end
    for _, q in pairs(S.quests or {}) do
        if FactionOK(q[4]) then
            for _, row in ipairs(q[6] or {}) do
                local recipe = row[7] and ns.RecipeFromItemName(row[7]) or (row[1] ~= 0 and S.items[row[1]] and ns.RecipeFromItemName(S.items[row[1]][1]))
                if recipe and row[1] ~= 0 then Add(S.profs[row[2]], recipe, (row[4] or 0) ~= 0 and row[4] or nil) end
            end
        end
    end
    return collectionSets
end

-- known, total; nil when the window hasn't been read or there's nothing to collect
function ns.Collection(prof, char)
    char = char or me
    if not (prof and char and char.knownProf and char.knownProf[prof]) then return nil end
    local set = CollectionSets()[prof]
    if not set then return nil end
    local known, total = 0, 0
    local names, ids = char.known or {}, char.knownIDs or {}
    for name, idList in pairs(set) do
        total = total + 1
        local has = names[name]
        if not has then for _, id in ipairs(idList) do if ids[id] then has = true break end end end
        if has then known = known + 1 end
    end
    if total == 0 then return nil end
    return known, total
end
-- Two looks for our windows (Paula, Dec 13: "a forever style and this sleeker modern style"):
-- modern, the slim dark panel with a thin gold edge; forever, the game's own dark dialog
-- background with its gold border. Every window of ours goes through here, so one setting
-- changes them all. If this client lacks the gold border, the classic dialog border stands in.
local GOLD_BORDER, PLAIN_BORDER = "Interface\\DialogFrame\\UI-DialogBox-Gold-Border", "Interface\\DialogFrame\\UI-DialogBox-Border"
local borderFile
local function ForeverBorder(frame)
    if borderFile then return borderFile end
    borderFile = GOLD_BORDER
    local probe = frame.CreateTexture and frame:CreateTexture()
    if probe then
        local ok = probe:SetTexture(GOLD_BORDER)
        if ok == false then borderFile = PLAIN_BORDER end
        probe:Hide()
    end
    return borderFile
end
ns.styled = ns.styled or {}
-- The theme (design v1, Jan 2): "forever" (the default) or "modern", from the "theme" setting
function ns.Theme() return (ns.Skin and ns.Skin.Theme()) or "forever" end
-- Design v1 (Jan 2): Forever is the default theme for a new player (nothing saved yet); a player
-- who already had a look (cardStyle, before v1) keeps it, so nobody's windows change under them.
-- Runs on the saved settings before the defaults fill them in.
function ns.KeepLook(saved)
    if type(saved) ~= "table" or saved.theme ~= nil or next(saved) == nil then return end
    saved.theme = (saved.cardStyle == "forever") and "forever" or "modern"
end
function ns.ApplyStyle(frame, alpha)
    if not (frame and frame.SetBackdrop) then return end
    ns.styled[frame] = alpha or 0.92
    local theme, Skin = ns.Theme(), ns.Skin
    local function Color(name, a) if Skin then return Skin.Color(name, a) end return 0.05, 0.06, 0.08, a or 1 end
    if theme == "forever" then
        -- the game's gold dialog edge on the warm dark brown ground
        frame:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = ForeverBorder(frame),
            tile = true, tileSize = 32, edgeSize = 24, insets = { left = 6, right = 6, top = 6, bottom = 6 } })
        frame:SetBackdropColor(Color("ground", alpha or 0.92))
        frame:SetBackdropBorderColor(1, 1, 1, 1)
        if frame.accent then frame.accent:Hide() end
    else
        frame:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
        frame:SetBackdropColor(Color("ground", alpha or 0.92))
        frame:SetBackdropBorderColor(Color("frame", 0.9))
        if frame.accent then frame.accent:Show() end
    end
    frame.omtStyle = theme
    if frame.omtSkin and Skin then Skin.Restyle(frame) end   -- (a window in our skin, issue #223)
end
function ns.RestyleAll()
    if ns.Skin then ns.Skin.RestyleAll() end
    for frame, alpha in pairs(ns.styled) do ns.ApplyStyle(frame, alpha) end
end
-- How wide the border ns.ApplyStyle draws is, in pixels on each side (issue #205: text inside a
-- styled frame keeps its distance from the border in either style)
function ns.StyleInset() return (ns.Theme() == "forever") and 6 or 1 end

-- A margin worth mentioning: at least the "Selling on the auction house: at least" amount
function ns.WorthNoting(copper)
    return type(copper) == "number" and copper > 0 and copper >= ((db and db.saleMin) or 0)
end

function ns.CharByKey(key) return key and db and db.chars and db.chars[key] end
-- Which of your characters has this name (a mailed recipe remembers the name it went to)
function ns.CharKeyByName(name)
    if not (name and db and db.chars) then return nil end
    local want = name:lower():match("^[^-]+")
    for key, char in pairs(db.chars) do
        local n = (char.name or key:match("^[^-]+") or ""):lower()
        if n == want then return key end
    end
end
function ns._ResetCollection() collectionSets = nil end

-- How far ahead "Later" looks (CookieCurse, Dec 16, issue #57: recipes at 250 for an alt at 51).
-- 75 is about two training ranks. At the setting's top, 300, there's no limit: every later
-- recipe, as before. A skill the data is unsure of ("~") is judged by its best estimate, the
-- number the row shows.
ns.LATER_ALL = 300
-- A vendor recipe an alt can learn within this many more skill points is "buy it now, save the
-- trip": on that alt's tab, not folded under Later (Paula, Dec 30, issue #154: Longjaw Mud
-- Snapper for Aeriis at Cooking 3 sat in Later at Tharynn Bouden)
ns.BUY_AHEAD = 100
-- A book that raises a skill's cap ("Expert Cookbook", "Expert Fishing - The Bass and You"):
-- the cap it gives, or nil for an ordinary recipe. It teaches no recipe, so a character "knows"
-- it once their cap is that high already (Paula, Dec 20: the Expert Cookbook said Rime could
-- learn it, her Cooking already past Journeyman).
function ns.BookCap(entry)
    if type(entry) ~= "table" or entry.learnID then return nil end
    local name = entry.name or entry.recipe
    local word = type(name) == "string" and name:match("^(%a+) ")
    return word and RANK_CAP[word] or nil
end

-- Does this saved character know it? One answer for every place that asks (alts now, alts
-- later, who knows it), so a fix here reaches them all.
function ns.CharKnows(char, entry)
    if type(char) ~= "table" or type(entry) ~= "table" then return false end
    local cap = ns.BookCap(entry)
    if cap then
        local p = entry.prof and char.profs and char.profs[entry.prof]
        return (p and p.max and p.max >= cap) and true or false
    end
    return ((entry.recipe and char.known and char.known[entry.recipe:lower()])
        or (entry.learnID and char.knownIDs and char.knownIDs[entry.learnID])) and true or false
end

function ns.AltsLater(entry)
    if not (db and db.chars and entry and entry.prof) then return nil end
    local out
    local ahead = tonumber(db.laterAhead) or 75
    local myFaction = me and me.faction
    for key, char in pairs(db.chars) do
        if key ~= ns.charKey and type(char) == "table" and char.profs and char.knownProf
            and (not myFaction or not char.faction or char.faction == myFaction) then
            local p = char.profs[entry.prof]
            local req = entry.req or 0
            if p and char.knownProf[entry.prof] and req > p.rank
                and (ahead >= ns.LATER_ALL or req - p.rank <= ahead) then
                local knows = ns.CharKnows(char, entry)
                if not knows then
                    out = out or {}
                    out[#out + 1] = { name = char.name or key:match("^[^-]+") or key, class = char.class, rank = p.rank, key = key }
                end
            end
        end
    end
    if out then table.sort(out, function(a, b) return a.rank > b.rank end) end
    return out
end

-- Of the alts who can learn a recipe later (ns.AltsLater), the ones it's worth buying for now
-- (issue #154): a vendor recipe, not limited stock (it may be gone by then), the game says it
-- can be mailed (unknown: it stays under Later), within ns.BUY_AHEAD skill points. Nil if none.
function ns.BuyAheadFor(entry, alts, bind)
    if not (db and db.buyAhead and entry and alts) then return nil end
    if (entry.kind or "vendor") ~= "vendor" or entry.limited then return nil end
    if not (bind == "equip" or bind == "use" or bind == "none") then return nil end
    local out
    for _, a in ipairs(alts) do
        if (entry.req or 0) - (a.rank or 0) <= ns.BUY_AHEAD then out = out or {}; out[#out + 1] = a end
    end
    return out
end

function ns.AltsFor(entry)
    if not (db and db.chars and entry and entry.prof) then return nil end
    local out
    local myFaction = me and me.faction
    for key, char in pairs(db.chars) do
        if key ~= ns.charKey and type(char) == "table" and char.profs and char.knownProf
            and (not myFaction or not char.faction or char.faction == myFaction) then
            local p = char.profs[entry.prof]
            local req = entry.req or 0
            if p and char.knownProf[entry.prof] and req <= p.rank
                and ((db.lowWindow or -1) < 0 or req >= p.rank - db.lowWindow) then
                local knows = ns.CharKnows(char, entry)
                if not knows then
                    out = out or {}
                    out[#out + 1] = { name = char.name or key:match("^[^-]+") or key, class = char.class,
                        rank = p.rank, key = key }
                end
            end
        end
    end
    if out then table.sort(out, function(a, b) return a.name < b.name end) end
    return out
end

---------------------------------------------------------------------------
-- Who a buff suits (Paula, Dec 30, issue #155: "especially since it is attack power and my
-- rogue would want that"). The made item's "Use:" line names its stat; a small class map says
-- who it helps. Stats every class wants (stamina, spirit) say nothing: no one to single out.
---------------------------------------------------------------------------
ns.BUFF_STATS = {
    { word = "attack power", find = { "attack power" },
      classes = { WARRIOR = true, ROGUE = true, HUNTER = true, DRUID = true, SHAMAN = true, PALADIN = true } },
    { word = "spell power", find = { "spell power", "spell damage", "damage and healing", "healing done", "magical spells" },
      classes = { MAGE = true, WARLOCK = true, PRIEST = true, DRUID = true, SHAMAN = true, PALADIN = true } },
    { word = "mana", find = { "mana" },
      classes = { MAGE = true, WARLOCK = true, PRIEST = true, DRUID = true, SHAMAN = true, PALADIN = true } },
    { word = "stamina", find = { "stamina" }, all = true },
    { word = "spirit", find = { "spirit" }, all = true },
}
local buffCache = {}
ns.MemCache("item buffs", function() return buffCache end)
-- The stats an item's "Use:" lines name, from the game's tooltip: a list of ns.BUFF_STATS entries,
-- false when it names none, nil while the game hasn't loaded the item
function ns.BuffOf(itemID)
    if type(itemID) ~= "number" then return false end
    if buffCache[itemID] ~= nil then return buffCache[itemID] end
    local data = TooltipForItemID(itemID)
    if type(data) ~= "table" or type(data.lines) ~= "table" or #data.lines == 0 then
        ns.LoadItemSoon(itemID)   -- (it asks a few times at most; until then, no note)
        return nil
    end
    local use = (type(_G.ITEM_SPELL_TRIGGER_ONUSE) == "string" and _G.ITEM_SPELL_TRIGGER_ONUSE) or "Use:"
    local found, seen = {}, {}
    for _, line in ipairs(data.lines) do
        local text = type(line) == "table" and Clean(line.leftText)
        if type(text) == "string" and (text:sub(1, #use) == use or text:sub(1, 4) == "Use:") then
            local low = text:lower()
            for _, stat in ipairs(ns.BUFF_STATS) do
                if not seen[stat] then
                    for _, w in ipairs(stat.find) do
                        if low:find(w, 1, true) then seen[stat] = true; found[#found + 1] = stat break end
                    end
                end
            end
        end
    end
    buffCache[itemID] = #found > 0 and found or false
    return buffCache[itemID]
end

function ns.BuffCacheClear() buffCache = {} end   -- (tests; the game's items don't change in a session)

-- What a row's recipe makes (Looks.lua's one rule for it, issue #123)
function ns.ProductOf(e)
    if not e then return nil end
    if type(e.product) == "number" then return e.product end
    return ns.Looks and ns.Looks.MadeItem and ns.Looks.MadeItem(e) or nil
end

-- "attack power: good for you (rogue), Aeriis (rogue)", or nil: when the setting is on, the made
-- item names a stat some classes want, and one of your characters (this side) is of those classes
function ns.SuitsLine(e)
    if not (db and db.foodFor and db.chars) then return nil end
    local buffs = ns.BuffOf(ns.ProductOf(e))
    if not buffs then return nil end
    local words, classes = {}, {}
    for _, stat in ipairs(buffs) do
        if not stat.all then
            words[#words + 1] = stat.word
            for c in pairs(stat.classes) do classes[c] = true end
        end
    end
    if #words == 0 then return nil end
    local you, names = nil, {}
    local myFaction = me and me.faction
    for key, char in pairs(db.chars) do
        local class = type(char) == "table" and type(char.class) == "string" and char.class:upper()
        if class and classes[class] and (not myFaction or not char.faction or char.faction == myFaction) then
            if key == ns.charKey then you = "you (" .. class:lower() .. ")"
            else names[#names + 1] = (char.name or key:match("^[^-]+") or key) .. " (" .. class:lower() .. ")" end
        end
    end
    table.sort(names)
    if you then table.insert(names, 1, you) end
    if #names == 0 then return nil end
    local more = #names - 3
    local shown = table.concat(names, ", ", 1, math.min(#names, 3)) .. (more > 0 and (" and " .. more .. " more") or "")
    return table.concat(words, " and ") .. ": good for " .. shown
end

-- Which of your characters already know a recipe ("you" first), for watched rows
function ns.KnownBy(entry)
    if not (db and db.chars and entry) then return nil end
    local names, youKnow = {}, false
    for key, char in pairs(db.chars) do
        if type(char) == "table" then
            local knows = ns.CharKnows(char, entry)
            if knows then
                if key == ns.charKey then youKnow = true
                else names[#names + 1] = char.name or key:match("^[^-]+") or key end
            end
        end
    end
    table.sort(names)
    if youKnow then table.insert(names, 1, "you") end
    if #names == 0 then return nil end
    if #names == 1 then return names[1] end
    -- "you and Kalderas", "you, Kalderas and Rime"
    return table.concat(names, ", ", 1, #names - 1) .. " and " .. names[#names]
end

local function AltNames(alts)
    local names = {}
    for _, a in ipairs(alts) do names[#names + 1] = a.name end
    return table.concat(names, ", ")
end
ns.AltNames = AltNames

-- A level requirement above yours: hidden when the game showed it (your own scan, or a
-- player saw it), but only the data's guess keeps the row with "may need level N"
-- (Journeyman Cook was hidden over a wrong level 10, Dec 12). Returns false to hide,
-- the level to say "may need", or nil when the level is no obstacle.
-- Two levels ahead of a requirement, the row shows as coming soon, "at level 10" (Cookie,
-- Dec 12: Journeyman Fishing at level 8 or 9). Returns: hide, unsure level, level ahead.
local LEVEL_AHEAD = 2
local function LevelGate(entry, level, builtIn)
    if not (entry.level and entry.level > 0 and type(level) == "number" and entry.level > level) then return false end
    if builtIn and not entry.levelSure then return false, entry.level end
    if entry.level - level <= LEVEL_AHEAD then return false, nil, entry.level end
    return true
end

-- cx, cy (optional): a second center, the NPC that just came into range, so a whole
-- camp shows up together even if you're still at its edge
function ns.Errands(mapID, zone, px, py, cx, cy)
    local function Here(m, x, y)
        return Near(m, x, y, px, py) or (cx and cy and Near(m, x, y, cx, cy)) or false
    end
    local profs = ns.Professions()
    local level = UnitLevel and Clean(UnitLevel("player")) or 60
    local list = { unread = {} }
    local unreadSeen = {}
    -- the level a trainer's window showed for a recipe, by profession and name: what the game
    -- said beats the data's guess at every trainer who teaches it (issue #160)
    local scannedLevel = {}
    for _, t in pairs(db.trainers) do
        for _, s in pairs(t.services or {}) do
            if type(s.level) == "number" and s.prof and s.recipe then
                local k = s.prof .. "|" .. s.recipe
                scannedLevel[k] = math.max(scannedLevel[k] or 0, s.level)
            end
        end
    end

    local function ConsiderForAlts(entry, place, ignoreKey)
        if not db.altRecipes or db.ignored[ignoreKey] or db.profOff[entry.prof] then return end
        local alts = ns.AltsFor(entry)
        local later
        if not alts then
            alts = entry.kind ~= "quest" and ns.AltsLater(entry)
            if not alts then return end
            later = true
        end
        -- Already mailed to them: the row stays, saying it's on its way, until they learn it
        -- (Paula, Dec 12: it vanished, and she wanted to see it was sent until Rime picks it up)
        local mailed, mailStatus, mailLearn, mailPrice
        if entry.itemID then
            local still, sentTo = {}, {}
            for _, a in ipairs(alts) do
                if db.sent[entry.itemID .. ":" .. a.name:lower()] then sentTo[#sentTo + 1] = a else still[#still + 1] = a end
            end
            if #still == 0 then
                mailed = AltNames(sentTo)
                local k = entry.itemID .. ":" .. sentTo[1].name:lower()
                mailStatus, mailLearn, mailPrice = ns.SentStatus(k, db.sent[k])
            else alts = still end
        end
        local bind = ns.BindType(entry.itemID)
        local blockedBy = ns.MissingRequirement(entry)
        -- (issue #154) sold right here, mailable, not limited stock, and close enough: buy it now
        local learnAt
        if later and not mailed and not blockedBy then
            local near = ns.BuyAheadFor(entry, alts, bind)
            if near then alts, later, learnAt = near, nil, entry.req end
        end
        if not blockedBy and bind == "pickup" then
            blockedBy = "soulbound, " .. (#alts == 1 and alts[1].name or "they")
                .. (entry.kind == "drop" and " must farm it" or " must buy it")
        end
        list[#list + 1] = {
            kind = entry.kind or "vendor", itemID = entry.itemID, recipe = entry.recipe, name = entry.name or entry.recipe,
            -- a dungeon's drop or a quest: say so on their row too (Paula, Dec 13: a Gnomeregan
            -- boss read as "mob", as if out here)
            dungeon = entry.dungeon, zoneDrop = entry.zoneDrop, yards = entry.yards, quest = entry.quest, questLevel = entry.questLevel,
            prof = entry.prof, rank = alts[1].rank, req = entry.req, forAlt = AltNames(alts), alts = alts,
            inBags = bind ~= "pickup" and ns.InBags(entry.itemID) or nil,
            cost = ns.CurrencyText(entry.currencyID, entry.currencyAmount) or entry.cost,
            icon = entry.icon, quality = entry.quality, limited = entry.limited, copper = entry.copper,
            who = place.name, mapID = place.mapID, x = place.x, y = place.y, ignoreKey = ignoreKey,
            builtIn = entry.builtIn, npcKey = place.key,
            exactPrice = entry.exactPrice or (entry.currencyID and true) or nil,
            yellowAt = entry.yellowAt, grayAt = entry.grayAt, learnID = entry.learnID,
            blockedBy = blockedBy, bind = bind, pinned = db.pins[ignoreKey] or nil,
            mailed = mailed, later = later, learnAt = learnAt, mailStatus = mailStatus, mailLearn = mailLearn, mailPrice = mailPrice,
            only = db.markOnly and entry.kind == "vendor" and ns.OnlySeller(entry.itemID) or nil,
            dist = (px and py and place.mapID == mapID and place.x and place.y)
                and ((place.x - px) ^ 2 + (place.y - py) ^ 2) or nil,
        }
    end

    -- For a character you haven't made yet: every recipe of the professions you picked, the
    -- ones your characters know included (a new character won't know them). Where you have a
    -- row of your own for it, that row wins.
    local function ConsiderNewChar(entry, place, kind, ignoreKey)
        if not db.forNew or kind == "trainer" or not db.watchProfs[entry.prof] or db.ignored[ignoreKey] then return end
        list[#list + 1] = {
            kind = kind, itemID = entry.itemID, recipe = entry.recipe, name = entry.name or entry.recipe,
            prof = entry.prof, req = entry.req, forAlt = "new", alts = {}, newChar = true,
            dungeon = entry.dungeon, zoneDrop = entry.zoneDrop, yards = entry.yards, quest = entry.quest, questLevel = entry.questLevel, held = ns.ItemWhere(entry.itemID),
            cost = ns.CurrencyText(entry.currencyID, entry.currencyAmount) or entry.cost,
            icon = entry.icon, quality = entry.quality, limited = entry.limited, copper = entry.copper,
            who = place.name, mapID = place.mapID, x = place.x, y = place.y, ignoreKey = ignoreKey,
            builtIn = entry.builtIn, npcKey = place.key, exactPrice = entry.exactPrice or (entry.currencyID and true) or nil,
            learnID = entry.learnID, blockedBy = ns.MissingRequirement(entry), bind = ns.BindType(entry.itemID),
            pinned = db.pins[ignoreKey] or nil,
            only = db.markOnly and kind == "vendor" and ns.OnlySeller(entry.itemID) or nil,
            dist = (px and py and place.mapID == mapID and place.x and place.y)
                and ((place.x - px) ^ 2 + (place.y - py) ^ 2) or nil,
        }
    end

    -- To sell on the auction house: any vendor recipe that doesn't bind, from any profession,
    -- kept only if Auctionator says you'd make at least your minimum (checked once prices are in)
    local function ConsiderForSale(entry, place, kind, ignoreKey)
        if not db.forSale or kind ~= "vendor" or not entry.itemID or db.ignored[ignoreKey] then return end
        if not ns.AuctionPrice then return end
        local bind = ns.BindType(entry.itemID)
        if bind == "pickup" then return end
        list[#list + 1] = {
            kind = "vendor", itemID = entry.itemID, recipe = entry.recipe, name = entry.name or entry.recipe,
            prof = entry.prof, req = entry.req, forAlt = "sale", alts = {}, sale = true,
            cost = ns.CurrencyText(entry.currencyID, entry.currencyAmount) or entry.cost,
            icon = entry.icon, quality = entry.quality, limited = entry.limited, copper = entry.copper,
            currencyID = entry.currencyID,
            who = place.name, mapID = place.mapID, x = place.x, y = place.y, ignoreKey = ignoreKey,
            builtIn = entry.builtIn, npcKey = place.key, exactPrice = entry.exactPrice or nil,
            learnID = entry.learnID, blockedBy = ns.MissingRequirement(entry), bind = bind,
            pinned = db.pins[ignoreKey] or nil,
            only = db.markOnly and ns.OnlySeller(entry.itemID) or nil,
            dist = (px and py and place.mapID == mapID and place.x and place.y)
                and ((place.x - px) ^ 2 + (place.y - py) ^ 2) or nil,
        }
    end

    -- A trainer who can raise your skill cap (next rank only), or teach a secondary
    -- profession you don't have yet
    local function ConsiderRank(entry, place, ignoreKey, builtIn, cap, rankProf)
        if not (db.trainRanks and db.includeTrainers) or db.ignored[ignoreKey] then return end
        local profName = rankProf or entry.prof
        if db.profOff[profName] then return end
        local prof = profs[profName]
        local learning = false
        local untrained = false
        if prof then
            local max = prof.max or 0
            -- A profession from a book can show up without its gathering spell (Herb Gathering,
            -- Skinning...): only the Apprentice training gives it
            -- Training a higher rank replaces the Apprentice spell, so its spell is gone then too:
            -- only a cap still at Apprentice (75) can mean "never trained"
            if cap == 75 and max <= 75 and ns.NO_WINDOW[profName] and entry.learnID and IsPlayerSpell then
                local ok, has = pcall(IsPlayerSpell, entry.learnID)
                untrained = ok and has == false
            end
            if not untrained and (cap <= max or cap > max + 75) then return end   -- have it, or not the next one
        else
            if cap ~= 75 or not ns.SECONDARY[profName] then return end
            learning = true
        end
        local hideForLevel, levelUnsure, levelAhead = LevelGate(entry, level, builtIn)
        if hideForLevel then return end
        local rank, req = prof and prof.rank or 0, untrained and 0 or entry.req or 0
        local starred = db.pins[ignoreKey]
        if not starred and req > rank + (db.showSoon and db.soonWindow or 0) then return end
        list[#list + 1] = {
            kind = "trainer", recipe = entry.recipe, name = entry.recipe, prof = profName,
            rank = rank, profIcon = prof and prof.icon, req = req, ready = req <= rank and not levelAhead,
            rankUp = cap, learnProf = learning or nil, untrained = untrained or nil, levelUnsure = levelUnsure,
            levelAhead = levelAhead,
            cost = entry.cost, icon = entry.icon or (prof and prof.icon) or (db.profIcons and db.profIcons[profName]) or nil,
            who = place.name, mapID = place.mapID, x = place.x, y = place.y,
            ignoreKey = ignoreKey, builtIn = builtIn, npcKey = place.key, exactPrice = not builtIn or nil,
            learnID = entry.learnID, pinned = starred or nil,
            dist = (px and py and place.mapID == mapID and place.x and place.y)
                and ((place.x - px) ^ 2 + (place.y - py) ^ 2) or nil,
        }
    end

    local function Consider(entry, place, kind, ignoreKey, builtIn)
        if kind == "trainer" then
            local cap, rankProf = entry.cap, entry.cap and entry.prof
            if not cap then cap, rankProf = ns.RankCap(entry.recipe) end
            if cap then return ConsiderRank(entry, place, ignoreKey, builtIn, cap, rankProf) end
        end
        if kind == "drop" and not db.includeDrops then return end
        if kind == "vendor" or kind == "drop" then
            entry.kind = kind
            ConsiderForAlts(entry, place, ignoreKey)
            ConsiderNewChar(entry, place, kind, ignoreKey)
            ConsiderForSale(entry, place, kind, ignoreKey)
        end
        local prof = profs[entry.prof]
        if not prof or db.ignored[ignoreKey] or db.profOff[entry.prof] then return end
        if kind == "vendor" and not db.includeVendors then return end
        -- a book that raises a cap (issue #86) is a rank: only the next one, and near the cap the
        -- capped row says it (with where else to get it)
        local bookCap = kind == "vendor" and ns.BookRank(entry.itemID)
        if bookCap then
            local max = prof.max or 0
            if not db.trainRanks or bookCap <= max or bookCap > max + 75 then return end
            if (prof.rank or 0) >= max - ns.CAP_SOON then return end
        end
        if kind == "trainer" and not db.includeTrainers then return end
        local mayKnow
        if builtIn and not me.knownProf[entry.prof] then
            -- We don't know which of these you have yet: ask for the window once
            if not unreadSeen[entry.prof] then
                unreadSeen[entry.prof] = true
                list.unread[#list.unread + 1] = entry.prof
            end
            -- but never drop the profession (issue #176: First Aid 87 in Stormwind, and no First
            -- Aid at all): one that needs more skill than you have can't be known yet; one you
            -- have the skill for shows, saying you may know it. Gray ones too (issue #203: Fillet
            -- of Frenzy at Laird, Cooking 150, and Paula didn't know it): a collector wants them,
            -- and a gray row never pops the card up by itself (ns.WorthPopping)
            if (entry.req or 0) <= (prof.rank or 0) then mayKnow = true end
        end
        if ns.IsKnown(entry) then return end
        local req = entry.req or 0
        -- Starred recipes always show, however far ahead or below your skill they are
        local starred = db.pins[ignoreKey]
        local only = db.markOnly and kind == "vendor" and ns.OnlySeller(entry.itemID) or nil
        if not starred and not only and req > prof.rank + (db.showSoon and db.soonWindow or 0) then return end
        if not starred and (db.lowWindow or -1) >= 0 and req < prof.rank - db.lowWindow then return end
        -- a book asks the level the game says for it, like a trainer's rank (found by the property
        -- tests, issue #144: the Expert Cookbook was "Available now" at level 12, and it asks 20)
        local gateBy = entry
        if bookCap then gateBy = { level = ns.ItemMinLevel(entry.itemID), levelSure = true } end
        local hideForLevel, levelUnsure, levelAhead = LevelGate(gateBy, level, builtIn)
        if hideForLevel then return end
        -- a recipe item asks the level the game says for it (issue #160): said, never hidden
        if not bookCap and not levelAhead and (kind == "vendor" or kind == "drop") and entry.itemID
            and type(level) == "number" then
            local need = ns.ItemMinLevel(entry.itemID)
            if need and need > level then levelAhead, levelUnsure = need, nil end
        end
        local blockedBy = ns.MissingRequirement(entry)
        local makes = kind == "trainer" and ns.TrainerMakes(entry) or nil
        list[#list + 1] = {
            product = makes and makes.product, reagents = makes and makes.reagents,
            kind = kind, itemID = entry.itemID, recipe = entry.recipe, name = entry.name or entry.recipe,
            prof = entry.prof, rank = prof.rank, profIcon = prof.icon, req = entry.req,
            ready = req <= prof.rank and not blockedBy and not levelAhead, blockedBy = blockedBy, levelUnsure = levelUnsure,
            levelAhead = levelAhead,
            dungeon = entry.dungeon, zoneDrop = entry.zoneDrop, yards = entry.yards, quest = entry.quest, questLevel = entry.questLevel,
            bind = (kind == "vendor" or kind == "drop") and ns.BindType(entry.itemID) or nil,
            cost = ns.CurrencyText(entry.currencyID, entry.currencyAmount) or entry.cost,
            icon = (makes and makes.icon) or entry.icon, quality = entry.quality, limited = entry.limited, copper = entry.copper,
            who = place.name, mapID = place.mapID, x = place.x, y = place.y, ignoreKey = ignoreKey,
            builtIn = builtIn, npcKey = place.key,
            exactPrice = entry.exactPrice or not builtIn or (entry.currencyID and true) or nil,  -- Favor costs are exact
            yellowAt = entry.yellowAt, grayAt = entry.grayAt, learnID = entry.learnID or (makes and makes.learnID),
            pinned = db.pins[ignoreKey] or nil, only = only,
            reqSure = (not builtIn) or entry.reqSure or (kind ~= "trainer") or nil,
            section = entry.section, rankUp = bookCap or nil, mayKnow = mayKnow,
            dist = (px and py and place.mapID == mapID and place.x and place.y)
                and ((place.x - px) ^ 2 + (place.y - py) ^ 2) or nil,
        }
    end

    -- Your own scans
    local seedVendors = ns.SEED and ns.SEED.vendors or {}
    for key, vendor in pairs(db.vendors) do
        local seed = seedVendors[tonumber(key:match("^npc(%d+)$") or 0)]
        if ((vendor.mapID == mapID and Here(mapID, vendor.x, vendor.y)) or (zone and vendor.zone == zone and vendor.mapID ~= mapID))
            and ns.HolidayOpen(seed and seed[5]) then
            vendor.key = key
            for itemID, item in pairs(vendor.items or {}) do
                item.itemID = itemID
                Consider(item, vendor, "vendor", "i" .. itemID)
            end
        end
    end
    for key, trainer in pairs(db.trainers) do
        if (trainer.mapID == mapID and Here(mapID, trainer.x, trainer.y)) or (zone and trainer.zone == zone and trainer.mapID ~= mapID) then
            trainer.key = key
            for _, service in pairs(trainer.services or {}) do
                Consider(service, trainer, "trainer", "t" .. service.recipe)
            end
        end
    end

    -- Built-in data (ForeverDB), for NPCs you haven't opened yourself
    local S = ns.SEED
    if S then
        for npcID, v in pairs(S.vendors) do
            if not db.vendors["npc" .. npcID] and FactionOK(v[2]) and ns.HolidayOpen(v[5]) then
                local x, y = SeedSpot(v[3], mapID)
                if x and Here(mapID, x, y) then
                    local place = { name = v[1], mapID = mapID, x = x, y = y, key = "npc" .. npcID }
                    for _, row in ipairs(v[4]) do
                        local item = S.items[row[1]]
                        if item then
                            Consider({
                                itemID = row[1], name = item[1], recipe = ns.RecipeFromItemName(item[1]),
                                prof = S.profs[row[2]], req = row[3], cost = Money(row[4]),
                                copper = ((row[10] or 0) == 0 and row[4] and row[4] > 0) and row[4] or nil,
                                limited = row[5] == 1 or nil, quality = item[2],
                                exactPrice = row[6] == 1 or nil,
                                learnID = (row[7] and row[7] ~= 0) and row[7] or nil,
                                yellowAt = row[8], grayAt = row[9],
                                icon = item[3] ~= 0 and item[3] or nil,
                                currencyID = (row[10] or 0) ~= 0 and row[10] or nil, currencyAmount = row[11],
                                repFaction = (row[12] or 0) ~= 0 and row[12] or nil, repRank = row[13],
                            }, place, "vendor", "i" .. row[1], true)
                        end
                    end
                end
            end
        end
        -- Quests that teach a recipe, near whoever starts them (Camping 101 in every starting
        -- area); not once you've done the quest
        for questID, qd in pairs(S.quests or {}) do
            if FactionOK(qd[4]) and not ns.QuestDone(questID) and ns.HolidayOpen(qd[7]) then
                local x, y = NearestSeedSpot(qd[5], mapID, px, py)
                if x and Here(mapID, x, y) then
                    local place = { name = qd[3], mapID = mapID, x = x, y = y, key = "quest" .. questID }
                    for _, row in ipairs(qd[6]) do
                        local item = row[1] ~= 0 and S.items[row[1]] or nil
                        Consider({
                            itemID = item and row[1] or nil, name = row[7],
                            recipe = item and ns.RecipeFromItemName(item[1]) or row[7],
                            prof = S.profs[row[2]], req = row[3], learnID = row[4],
                            yellowAt = row[5], grayAt = row[6], quality = item and item[2] or 1,
                            icon = item and item[3] ~= 0 and item[3] or nil,
                            quest = qd[1], questLevel = qd[2],
                        }, place, "quest", "q" .. row[4], true)
                    end
                end
            end
        end
        -- Mobs that drop a recipe, out in the world: the nearest of their spots
        for npcID, d in pairs(S.drops or {}) do
            local x, y = NearestSeedSpot(d[3], mapID, px, py)
            -- a dungeon's drops: anywhere in the zone its entrance is in (it's worth the trip).
            -- Out in the world, anywhere in the zone too (issue #68, Jenology: "I wouldn't mind
            -- going a little out the way to farm a recipe"), under their own heading; they never
            -- pop the card by themselves, only nearby ones do.
            local here = x and (d[5] or Here(mapID, x, y))
            local zoneWide = x and not here and db.zoneDrops
            if here or zoneWide then
                local place = { name = d[1], mapID = mapID, x = x, y = y, key = "drop" .. npcID }
                for _, row in ipairs(d[4]) do
                    local item = S.items[row[1]]
                    if item then
                        Consider({
                            itemID = row[1], name = item[1], recipe = ns.RecipeFromItemName(item[1]),
                            prof = S.profs[row[2]], req = row[3], quality = item[2],
                            cost = ns.ChanceText(row[4]), exactPrice = true,
                            learnID = (row[5] and row[5] ~= 0) and row[5] or nil,
                            yellowAt = row[6], grayAt = row[7],
                            icon = item[3] ~= 0 and item[3] or nil,
                            dungeon = d[5],
                            zoneDrop = zoneWide or nil,
                            yards = zoneWide and ns.YardsTo(mapID, x, y, px, py) or nil,
                        }, place, "drop", "i" .. row[1], true)
                    end
                end
            end
        end
        for npcID, t in pairs(S.trainers) do
            if not db.trainers["npc" .. npcID] and FactionOK(t[2]) then
                local x, y = SeedSpot(t[3], mapID)
                if x and Here(mapID, x, y) then
                    local place = { name = t[1], mapID = mapID, x = x, y = y, key = "npc" .. npcID }
                    -- A crafting master trainer (one who teaches Expert or higher) only takes students whose
                    -- skill has reached that rank: below it, Ainethil sends you to Sylvanna. Once you've
                    -- opened a trainer yourself, your own scan is used instead of this guess.
                    local gate = {}
                    for _, spellID in ipairs(t[4]) do
                        local spell = S.spells[spellID]
                        local p = spell and S.profs[spell[2]]
                        -- crafting only: gathering trainers still teach every rank to anyone
                        if p and spell[9] and spell[9] >= 225 and not ns.NO_WINDOW[p] and p ~= "Mining" then
                            gate[p] = math.max(gate[p] or 0, spell[3] or 0)
                        end
                    end
                    for _, spellID in ipairs(t[4]) do
                        local spell = S.spells[spellID]
                        local p = spell and S.profs[spell[2]]
                        local need = p and gate[p]
                        if need and ((profs[p] and profs[p].rank) or 0) < need then spell = nil end
                        if spell and not ns.SpellFactionOK(spellID) then spell = nil end
                        if spell then
                            -- A recipe still without a skill (0 in the data): use where it turns yellow.
                            -- Right for most of Forever's new recipes, and never "ready" too early.
                            -- (The data build already does this; this covers older data.)
                            local req = spell[3]
                            if (req or 0) == 0 and spellID >= 1000000 and (spell[7] or 0) > 0 then
                                req = spell[7]
                            end
                            local isRank = (spell[9] or 0) > 0
                            local seenLevel = not isRank and scannedLevel[(S.profs[spell[2]] or "") .. "|" .. spell[1]] or nil
                            Consider({
                                recipe = spell[1], prof = S.profs[spell[2]], req = req,
                                -- a rank asks Forever's level for it (Paula, Dec 23: Artisan Herbalism, 35);
                                -- a recipe, what a trainer's window showed, else the data (issue #160)
                                cost = Money(spell[4]), level = isRank and ns.RankLevel(spellID) or seenLevel or spell[5],
                                learnID = spell[6],
                                levelSure = isRank or seenLevel ~= nil or (S.levelSure and S.levelSure[spellID] == 1) or nil,
                                yellowAt = spell[7], grayAt = spell[8],
                                cap = (spell[9] or 0) > 0 and spell[9] or nil,
                                reqSure = spell[10] == 1 or nil,      -- two sources agree, or a player saw it
                                spellID = spellID,
                            }, place, "trainer", "t" .. spell[1], true)
                        end
                    end
                end
            end
        end
    end

    -- With Auctionator: what each tradable vendor recipe sells for, after the AH's 5% cut
    for _, e in ipairs(list) do
        if e.kind == "vendor" then ns.AddMargin(e) end
    end
    do
        local kept = { unread = list.unread }
        for _, e in ipairs(list) do
            -- (copies you hold: said whatever the margin, so the card never says "buy more")
            if not e.sale or e.held or (e.margin and e.margin >= (db.saleMin or 0)) then kept[#kept + 1] = e end
        end
        list = kept
    end

    -- At a cap you could raise: the trainer who teaches the next rank, wherever you are (Paula,
    -- Dec 13: nothing to type; click the row for the waypoint). A trainer nearby wins the tie.
    -- A book a vendor sells counts the same (issue #86), and so does being within a few points of
    -- the cap ("soon").
    if db.trainRanks then
        for _, n in ipairs(ns.NextRanks()) do
            local book = n.kind == "vendor"
            if not db.ignored["cap" .. n.recipe] and (book and db.includeVendors or not book and db.includeTrainers) then
                local bind = book and ns.BindType(n.itemID) or nil
                list[#list + 1] = {
                    kind = n.kind, itemID = n.itemID, recipe = n.recipe, name = n.recipe, prof = n.prof, rank = n.rank,
                    req = n.cap, capMax = n.cap, needSkill = n.needSkill, needsLevel = n.needsLevel,
                    ready = not n.needsLevel, rankUp = n.cap + 75, who = n.who, mapID = n.mapID, x = n.x, y = n.y,
                    zone = n.zone, soon = n.soon, cost = n.copper and n.copper > 0 and Money(n.copper) or nil,
                    exactPrice = n.exactPrice, bind = bind, ahToo = book and bind and bind ~= "pickup" or nil,
                    ignoreKey = "cap" .. n.recipe, builtIn = true, npcKey = "cap" .. n.prof, capped = true,
                    profIcon = ns.Professions()[n.prof] and ns.Professions()[n.prof].icon,
                    dist = (px and py and n.mapID == mapID) and ((n.x - px) ^ 2 + (n.y - py) ^ 2) or nil,
                }
                -- a rank wears its profession's icon, not a recipe scroll (CookieCurse, Dec 14); a
                -- book is an item, and wears its own
                local row = list[#list]
                row.icon = (book and n.icon) or row.profIcon or (db.profIcons and db.profIcons[n.prof]) or nil
            end
        end
    end

    -- In the mail: a recipe you sent an alt shows wherever you are until they learn it (Paula,
    -- Dec 13: mailed in Dolanaar, gone from the card in Darnassus)
    if db.altRecipes then
        local here = {}
        for _, e in ipairs(list) do if e.mailed and e.itemID then here[e.itemID] = true end end
        local myName = me and me.name and me.name:lower()
        for key, sent in pairs(db.sent or {}) do
            local itemID, to = key:match("^(%d+):(.+)$")
            itemID = tonumber(itemID)
            if ns.SentSaidLongEnough(sent) then db.sent[key] = nil
            elseif itemID and to ~= myName and not here[itemID] and not db.ignored["m" .. key] then
                local info = ns.RecipeInfoForItem(itemID) or {}
                local icon = C_Item and C_Item.GetItemIconByID and select(2, pcall(C_Item.GetItemIconByID, itemID)) or nil
                list[#list + 1] = {
                    kind = "mail", itemID = itemID, recipe = sent.recipe or info.recipe, name = info.name or sent.recipe,
                    prof = info.prof or "In the mail", req = info.req, forAlt = sent.to, mailed = sent.to,
                    alts = { { name = sent.to, key = ns.CharKeyByName(sent.to) } }, ignoreKey = "m" .. key, icon = Clean(icon), quality = 1,
                    mailStatus = select(1, ns.SentStatus(key, sent)), mailLearn = select(2, ns.SentStatus(key, sent)),
                    mailPrice = select(3, ns.SentStatus(key, sent)),
                }
                here[itemID] = true
            end
        end
    end

    -- The same recipe from several NPCs: keep the nearest (your own scans win a tie)
    local best, order = {}, {}
    for _, errand in ipairs(list) do
        local key = (errand.sale and "sale:" or errand.later and "later:" or errand.newChar and "new:" or errand.forAlt and "alt:" or "")
            .. (errand.recipe or errand.name or "")
        -- one row per rank, whatever it's called: a trainer's window says "Journeyman Herbalism",
        -- the built-in data "Journeyman Herbalist" (CookieCurse, Dec 14: both showed)
        if errand.rankUp and errand.prof and not errand.forAlt then key = "rank:" .. errand.prof .. ":" .. errand.rankUp end
        local have = best[key]
        if not have then
            best[key] = errand
            order[#order + 1] = key
        elseif errand.dist and (not have.dist or errand.dist < have.dist) then
            best[key] = errand
        end
    end
    local unique = { unread = list.unread }
    for _, key in ipairs(order) do
        local e = best[key]
        -- one row per recipe: your own, else a character of yours, else a new character, else to
        -- sell, else for later. Something you can act on now beats "later" (Paula, Dec 13:
        -- Deflection, worth reselling, had moved under Later for Rime)
        local name = e.recipe or e.name or ""
        -- The order follows the collection journey (Paula, Dec 13): you, an alt now, an alt later,
        -- a new character, then resale. One row, under the strongest reason; resale rides along
        -- as a note ("or resell: make 84s") on the row that wins.
        local covered = (e.later or e.newChar or e.sale) and (best[name] or best["alt:" .. name])
            or (e.newChar or e.sale) and best["later:" .. name]
            or e.sale and best["new:" .. name]
        if covered then
            if e.sale and e.margin and not (e.noBuy or e.held) and not covered.resale then
                covered.resale, covered.resaleAbout = e.margin, e.about
            end
        else
            unique[#unique + 1] = e
        end
    end
    list = unique
    -- who the food or potion suits (issue #155): a note on the row, and it moves up in its group
    if db.foodFor then
        for _, e in ipairs(list) do if not e.look then e.suits = ns.SuitsLine(e) end end
    end

    -- Best first: starred recipes, then the biggest skill-ups, then the nearest NPC.
    -- Professions stay together, ordered by their best recipe.
    local function Score(e)
        return (e.pinned and 0 or 1), ns.SkillRank(e)
    end
    local profBest = {}
    for _, e in ipairs(list) do
        local pin, color = Score(e)
        local b = profBest[e.prof]
        if not b or pin < b[1] or (pin == b[1] and color < b[2]) then profBest[e.prof] = { pin, color } end
    end
    -- (the same profession can head both your rows and your alts' rows)
    table.sort(list, function(a, b)
        if (a.forAlt and true or false) ~= (b.forAlt and true or false) then return not a.forAlt end
        -- in that part: a character of yours, then a new character, then to sell
        local ga = a.sale and 3 or a.newChar and 2 or 1
        local gb = b.sale and 3 or b.newChar and 2 or 1
        if ga ~= gb then return ga < gb end
        -- where to raise a capped skill: at the top (issue #86)
        if (a.capped and true or false) ~= (b.capped and true or false) then return a.capped and true or false end
        if (a.ready and true or false) ~= (b.ready and true or false) then return a.ready and true or false end
        if a.prof ~= b.prof then
            local pa, pb = profBest[a.prof], profBest[b.prof]
            if pa[1] ~= pb[1] then return pa[1] < pb[1] end
            if pa[2] ~= pb[2] then return pa[2] < pb[2] end
            return a.prof < b.prof
        end
        local apin, acolor = Score(a)
        local bpin, bcolor = Score(b)
        if apin ~= bpin then return apin < bpin end
        if (a.suits and true or false) ~= (b.suits and true or false) then return a.suits and true or false end
        if not a.ready and (a.req or 0) ~= (b.req or 0) then return (a.req or 0) < (b.req or 0) end -- soonest first
        if acolor ~= bcolor then return acolor < bcolor end
        if (a.dist or 9) ~= (b.dist or 9) then return (a.dist or 9) < (b.dist or 9) end
        if (a.req or 0) ~= (b.req or 0) then return (a.req or 0) > (b.req or 0) end
        return (a.name or "") < (b.name or "")
    end)
    -- vendor gear here with a look you haven't collected (issue #125): after every recipe
    if ns.Looks and ns.Looks.VendorRows then
        for _, e in ipairs(ns.Looks.VendorRows(mapID, Here, FactionOK, SeedSpot)) do list[#list + 1] = e end
    end
    return list
end

-- Star a recipe (or un-star it). Shared by all your characters.
function ns.TogglePin(errand)
    local key = errand and errand.ignoreKey
    if not key then return end
    db.pins[key] = (not db.pins[key]) or nil
    errand.pinned = db.pins[key]
    return errand.pinned
end

-- Skill-up color at your current skill, from Forever's own tables:
-- orange until yellow, yellow until halfway to gray, green until gray, then gray.
local SKILL_COLORS = {
    orange = { "ff8040", "skill-up" },
    yellow = { "ffff00", "skill-up" },
    green = { "40bf40", "skill-up" },
    gray = { "808080", "no skill-up" },
}
function ns.SkillColor(errand)
    local y, g = errand.yellowAt, errand.grayAt
    if not (y and g and g > 0) then return nil end
    -- bought ahead for an alt (issue #154): its color when they can learn it, not at today's skill
    local rank = math.max(errand.rank or 0, errand.learnAt or 0)
    local key
    if rank < y then key = "orange"
    elseif rank < math.floor((y + g) / 2) then key = "yellow"
    elseif rank < g then key = "green"
    else key = "gray" end
    local c = SKILL_COLORS[key]
    return key, c[1], c[2]
end

-- For sorting: orange 1, yellow 2, green 3, no color known 4, gray 5
local SKILL_RANK = { orange = 1, yellow = 2, green = 3, gray = 5 }
function ns.SkillRank(errand)
    return SKILL_RANK[(ns.SkillColor(errand))] or 4
end

function ns.Ignore(errand)
    if errand and errand.ignoreKey then db.ignored[errand.ignoreKey] = true end
end

---------------------------------------------------------------------------
-- Waypoints: TomTom if you have it, the game's own map pin if not
---------------------------------------------------------------------------

function ns.Waypoint(errand, quiet)
    if not (errand and errand.mapID and errand.x and errand.y) then
        if not quiet then ns.Print("no location saved for " .. (errand and errand.who or "that NPC") .. ".") end
        return false
    end
    local title = string.format("%s (%s)", errand.who or "?", errand.recipe or errand.name or "")
    -- Polestar (the guide addon) has its own arrow that doesn't follow TomTom by default (issue #3,
    -- p1xel8ted): plan the route there. It has one arrow, so a group of waypoints sends it to the
    -- first NPC and the rest go to TomTom or the map pin.
    local nav = Polestar and Polestar.Nav
    local journey = nav and nav.journey
    if journey and journey.PlanTo and not (quiet and ns.polestarGroup == GetTime()) then
        local ok, trip = pcall(journey.PlanTo, errand.mapID, errand.x * 100, errand.y * 100, title)
        if ok and trip then
            if nav.StartTrip and errand.who then
                pcall(nav.StartTrip, trip, errand.who, errand.recipe or errand.name, nil, { name = errand.who })
            end
            if quiet then ns.polestarGroup = GetTime() end
            return true
        end
    end
    if TomTom and TomTom.AddWaypoint then
        local ok = pcall(TomTom.AddWaypoint, TomTom, errand.mapID, errand.x, errand.y,
            { title = title, from = "One More Thing", persistent = false, minimap = true, world = true })
        if ok then return true end
    end
    if C_Map and C_Map.SetUserWaypoint and UiMapPoint and UiMapPoint.CreateFromCoordinates then
        local ok = pcall(function()
            if C_Map.CanSetUserWaypointOnMap and not C_Map.CanSetUserWaypointOnMap(errand.mapID) then error("no pin here") end
            C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(errand.mapID, errand.x, errand.y))
            if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then
                C_SuperTrack.SetSuperTrackedUserWaypoint(true)
            end
        end)
        if ok then return true end
    end
    if not quiet then
        ns.Print(string.format("%s is at %.1f, %.1f.", errand.who or "?", errand.x * 100, errand.y * 100))
    end
    return false
end

-- One waypoint per NPC for the whole list
function ns.WaypointAll(list)
    local done, count = {}, 0
    for _, errand in ipairs(list or {}) do
        local key = (errand.who or "") .. (errand.mapID or "")
        if not done[key] then
            done[key] = true
            if ns.Waypoint(errand, true) then count = count + 1 end
        end
    end
    return count
end

---------------------------------------------------------------------------
-- When to show the card: whenever you arrive near recipes for you
---------------------------------------------------------------------------
-- No resting and nothing to type. A light check once a second notices when you come
-- within reach of a recipe vendor or trainer, however you got there: walking, flying,
-- a portal, a teleport or your hearthstone. A whole city counts as one place.
-- Each NPC alerts you once, and again only after you've gone well away from it.

local pending = false
local alerted = {}   -- [npc key] = true while you're still around that NPC
ns.MemCache("NPCs nearby", function() return alerted end)
local shownBy        -- npc keys behind the card that popped up by itself
local REARM = 2      -- "well away" = this many times the nearby distance

local function FarFrom(mapID, x, y, px, py)
    if IsCity(mapID) or not (x and y and px and py) then return false end
    return Reach(mapID, x, y, px, py) > REARM
end

-- Built-in NPC spots, indexed by map once
local seedByMap
ns.MemCache("spots by map", function() return seedByMap end)
local function SeedSpots(mapID)
    local S = ns.SEED
    if not S then return {} end
    if not seedByMap then
        seedByMap = {}
        local function Add(npcID, entry)
            for _, spot in ipairs(entry[3]) do
                local m = spot[1]
                seedByMap[m] = seedByMap[m] or {}
                table.insert(seedByMap[m], { key = "npc" .. npcID, faction = entry[2],
                    x = spot[2] / 10000, y = spot[3] / 10000 })
            end
        end
        for npcID, v in pairs(S.vendors) do Add(npcID, v) end
        for npcID, t in pairs(S.trainers) do Add(npcID, t) end
        for npcID, d in pairs(S.drops or {}) do
            for _, spot in ipairs(d[3]) do
                local m = spot[1]
                seedByMap[m] = seedByMap[m] or {}
                table.insert(seedByMap[m], { key = "drop" .. npcID, faction = "", x = spot[2] / 10000, y = spot[3] / 10000 })
            end
        end
        for questID, qd in pairs(S.quests or {}) do
            for _, spot in ipairs(qd[5]) do
                local m = spot[1]
                seedByMap[m] = seedByMap[m] or {}
                table.insert(seedByMap[m], { key = "quest" .. questID, faction = qd[4], x = spot[2] / 10000, y = spot[3] / 10000 })
            end
        end
    end
    return seedByMap[mapID] or {}
end

-- Recipe NPCs on this map: key -> "near", "around" or "far"
local function NpcStates(mapID, zone, px, py)
    local states, spots = {}, {}
    local function Mark(key, x, y, sameZoneOtherMap)
        local state
        if sameZoneOtherMap or Near(mapID, x, y, px, py) then state = "near"
        elseif FarFrom(mapID, x, y, px, py) then state = "far"
        else state = "around" end
        -- An NPC with several spots (a roaming mob): the closest one decides
        if states[key] == "near" or (states[key] == "around" and state == "far") then return end
        states[key] = state
        if x and y then spots[key] = { x, y } end
    end
    for _, tbl in ipairs({ db.vendors, db.trainers }) do
        for key, npc in pairs(tbl) do
            if npc.mapID == mapID then Mark(key, npc.x, npc.y)
            elseif zone and npc.zone == zone then Mark(key, nil, nil, true) end
        end
    end
    for _, spot in ipairs(SeedSpots(mapID)) do
        if not (db.vendors[spot.key] or db.trainers[spot.key]) and FactionOK(spot.faction) then
            Mark(spot.key, spot.x, spot.y)
        end
    end
    return states, spots
end

-- At a skill cap you could raise, wherever you are (Paula, Dec 13: hours of fishing at 75 without
-- knowing Journeyman Fishing was waiting at the trainer): the next rank and who teaches it, or
-- (issue #86) the vendor who sells its book. From CAP_SOON points under the cap it's "soon".
ns.CAP_SOON = 5
local function ZoneName(mapID)
    local info = C_Map and C_Map.GetMapInfo and select(2, pcall(C_Map.GetMapInfo, mapID))
    return type(info) == "table" and Clean(info.name) or nil
end
-- The level an item needs, from the game (nil until it's loaded)
function ns.ItemMinLevel(itemID)
    local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    if not (getInfo and type(itemID) == "number") then return nil end
    local ok, lvl = pcall(function() return select(5, getInfo(itemID)) end)
    lvl = ok and Clean(lvl)
    if type(lvl) == "number" then return lvl end
    if ns.LoadItemSoon then ns.LoadItemSoon(itemID) end
end
local function NextRankFor(name, p)
    local S = ns.SEED
    if not (S and p and p.max and p.rank and p.max < 300) then return nil end
    -- within CAP_SOON of the cap: the next rank wherever it is. Earlier, once you can learn it,
    -- only when it's in the zone you're in (Paula, Dec 20: Herbalism 125, the game said Expert
    -- was ready, and Flora Silverwind in Booty Bay wasn't on the card)
    local soonWindow = p.rank >= p.max - ns.CAP_SOON
    local level = UnitLevel and tonumber(Clean(UnitLevel("player"))) or 60
    local mapID, px, py
    if ns.Here then mapID, px, py = ns.Here() end
    local best, bestScore, bestDist
    local myC, myX, myY
    if mapID and px and py then myC, myX, myY = ns.WorldPos(mapID, px, py) end
    local function Offer(spots, make, met)
        for _, spot in ipairs(spots) do
            -- one you can use now first; then here, then the nearest on your continent, then
            -- a capital, then anywhere (Cookie, Dec 22: Sentinel Hill, and Journeyman Mining
            -- came from Ironforge, 6,297 yards away, with Stormwind next door)
            local x, y = spot[2] / 10000, spot[3] / 10000
            local c, wx, wy
            if spot[1] ~= mapID and myC then c, wx, wy = ns.WorldPos(spot[1], x, y) end
            local sameContinent = c ~= nil and c == myC
            local score = (spot[1] == mapID and 3) or (sameContinent and 2.5)
                or (S.cities and S.cities[spot[1]] and 2) or 1
            if met then score = score + 10 end
            -- on your map, the nearest one (Cookie, Dec 13: two Herbalism trainers on
            -- Zephras Isle, and the card picked the far one); off it, the nearest in the world
            local dist
            if spot[1] == mapID and px and py then dist = (x - px) ^ 2 + (y - py) ^ 2
            elseif sameContinent then dist = (wx - myX) ^ 2 + (wy - myY) ^ 2 end
            if not bestScore or score > bestScore or (score == bestScore and dist and bestDist and dist < bestDist) then
                bestScore, bestDist = score, dist
                best = make()
                best.mapID, best.x, best.y = spot[1], spot[2] / 10000, spot[3] / 10000
            end
        end
    end
    for npcID, t in pairs(S.trainers) do
        if FactionOK(t[2]) then
            for _, spellID in ipairs(t[4]) do
                local sp = S.spells[spellID]
                if sp and S.profs[sp[2]] == name and sp[9] == p.max + 75 and ns.SpellFactionOK(spellID) then
                    -- a level it asks is said, not hidden, the same as a book's
                    local minLevel = ns.RankLevel(spellID)
                    local needsLevel = minLevel > level and minLevel or nil
                    local needSkill = (sp[3] or 0) > p.rank and sp[3] or nil
                    Offer(t[3], function()
                        return { kind = "trainer", recipe = sp[1], who = t[1], copper = sp[4],
                            needSkill = needSkill, needsLevel = needsLevel }
                    end, not (needSkill or needsLevel))
                end
            end
        end
    end
    -- a vendor's book (issue #86): the game says the level it needs; said, not hidden
    for npcID, v in pairs(S.vendors) do
        if FactionOK(v[2]) and ns.HolidayOpen(v[5]) then
            for _, row in ipairs(v[4]) do
                local cap, prof = ns.BookRank(row[1])
                if cap and prof == name and cap == p.max + 75 then
                    local minLevel = ns.ItemMinLevel(row[1])
                    local needsLevel = minLevel and minLevel > level and minLevel or nil
                    local needSkill = (row[3] or 0) > p.rank and row[3] or nil
                    local item = S.items[row[1]]
                    Offer(v[3], function()
                        return { kind = "vendor", itemID = row[1], recipe = item[1], who = v[1], copper = row[4],
                            exactPrice = row[6] == 1 or nil, icon = item[3] ~= 0 and item[3] or nil,
                            needsLevel = needsLevel, needSkill = needSkill }
                    end, not (needsLevel or needSkill))
                end
            end
        end
    end
    -- (and here, when all it lacks is your level: say so, so you know why you can't train it yet)
    local onlyLevel = best and bestScore == 3 and best.needsLevel and not best.needSkill
    if best and not soonWindow and not (bestScore and bestScore >= 13) and not onlyLevel then best = nil end
    if best then
        best.prof, best.cap, best.soon = name, p.max, p.rank < p.max or nil
        best.zone = ZoneName(best.mapID)
    end
    return best
end
function ns.NextRanks()
    local out = {}
    for name, p in pairs(ns.Professions()) do
        local n = NextRankFor(name, p)
        if n then n.rank = p.rank; out[#out + 1] = n end
    end
    return out
end

function ns.CapNudge()
    if not (db and db.trainRanks) then return end
    db.capNoted = db.capNoted or {}
    for name, p in pairs(ns.Professions()) do
        local key = name .. ":" .. tostring(p.max)
        -- (said once, at the cap itself; "soon" is only on the card)
        if not db.capNoted[key] and p.rank and p.max and p.rank >= p.max then
            local nextRank = NextRankFor(name, p)
            if nextRank then
                db.capNoted[key] = true
                ns.lastCap = nextRank
                local zone = nextRank.zone
                local needs = nextRank.needsLevel and string.format(" (it needs level %d)", nextRank.needsLevel) or ""
                ns.Note(string.format("%s is capped at %d. %s is on your card: %s%s%s. Click it for a waypoint.",
                    name, p.max, nextRank.recipe, nextRank.who, zone and (" in " .. zone) or "", needs))
                -- nothing to type: the card opens once, with the trainer's row to click
                if ns.Check then ns.Check(true) end
            end
        end
    end
end
function ns.CapWaypoint()
    local target = ns.lastCap
    if not target then
        for name, p in pairs(ns.Professions()) do target = target or NextRankFor(name, p) end
    end
    if target then ns.Waypoint(target) else ns.Print("no skill caps to raise right now.") end
end

-- Has this character done this quest? (Then its recipe isn't offered again.)
function ns.QuestDone(questID)
    local api = C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted
    if not api then return false end
    local ok, done = pcall(api, questID)
    return ok and Clean(done) == true
end

-- Does this row deserve popping the card up by itself? (Mailed ones are waiting on your alt.)
function ns.WorthPopping(errand)
    if errand.mailed or errand.later or errand.zoneDrop or errand.look then return false end
    local skillUp = db.autoShowGray or errand.pinned or ns.SkillColor(errand) ~= "gray"
    return skillUp and (errand.ready or (errand.forAlt and not errand.blockedBy) or db.autoShowSoon) and true or false
end

-- You're standing at this NPC right now (you just opened it): don't pop up for it
function ns.MarkHere(key)
    if key then alerted[key] = true end
end

local function PlayAlertSound(pinnedHere)
    if not db.sound then return end
    if db.soundPinnedOnly and not pinnedHere then return end
    local kit = SOUNDKIT and (SOUNDKIT.MAP_PING or SOUNDKIT.UI_WORLDQUEST_START)
    if kit and PlaySound then pcall(PlaySound, kit) end
end

function ns.Check(force)
    if not db then return end
    if force then
        local mapID, px, py, zone = ns.Here()
        if not mapID then return end
        shownBy = nil
        ns.ShowCard(ns.Errands(mapID, zone, px, py), zone, true)
        return
    end
    if InCombatLockdown and InCombatLockdown() then return end
    if UnitOnTaxi and UnitOnTaxi("player") then return end
    local mapID, px, py, zone = ns.Here()
    if not mapID then return end   -- no position (inside an instance)

    local states, spots = NpcStates(mapID, zone, px, py)
    -- Gone well away (or onto another map): that NPC can alert again next time
    for key in pairs(alerted) do
        if states[key] == nil or states[key] == "far" then alerted[key] = nil end
    end
    -- The card that popped up by itself goes once you've left all of its NPCs behind
    if shownBy then
        local stillHere = false
        for key in pairs(shownBy) do
            if alerted[key] then stillHere = true break end
        end
        if not stillHere then
            shownBy = nil
            if ns.HideAll then ns.HideAll() end
        end
    end

    local newly
    for key, state in pairs(states) do
        if state == "near" and not alerted[key] then
            alerted[key] = true
            newly = newly or {}
            newly[key] = true
        end
    end
    if not newly or not db.autoShow then return end
    -- Right after logging in the game may not have told us your professions yet:
    -- try again next second rather than letting these NPCs go by
    if not next(ns.Professions()) then
        for key in pairs(newly) do alerted[key] = nil end
        return
    end

    -- Center on the nearest NPC that just came into range, so its whole camp is listed
    local cx, cy, best
    for key in pairs(newly) do
        local spot = spots[key]
        if spot and px and py then
            local d = (spot[1] - px) ^ 2 + (spot[2] - py) ^ 2
            if not best or d < best then best, cx, cy = d, spot[1], spot[2] end
        end
    end
    local list = ns.Errands(mapID, zone, px, py, cx, cy)
    local worth, pinnedHere = false, false
    for _, errand in ipairs(list) do
        if errand.npcKey and newly[errand.npcKey] and ns.WorthPopping(errand) then
            worth = true
            if errand.pinned then pinnedHere = true end
        end
    end
    if worth then
        shownBy = shownBy or {}
        for key in pairs(newly) do shownBy[key] = true end
        ns.ShowCard(list, zone)
        if ns.Calm then ns.Calm.Popped() end
        PlayAlertSound(pinnedHere)
    elseif shownBy and ns.UpdateCard then
        -- The card is already up: fold the new NPCs' recipes in quietly, no second pop-up
        for key in pairs(newly) do shownBy[key] = true end
        ns.UpdateCard(list, zone)
    end
end

local function Soon()
    if pending then return end
    pending = true
    C_Timer.After(1, function() pending = false; ns.Check(false) end)
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------

---------------------------------------------------------------------------
-- Characters: each one keeps its own known recipes; a few facts about all of them
-- are kept so the card can say "your hunter could use this"
---------------------------------------------------------------------------

CharKey = function()
    local name = UnitName and Clean(UnitName("player"))
    local realm = (GetNormalizedRealmName and Clean(GetNormalizedRealmName()))
        or (GetRealmName and Clean(GetRealmName())) or ""
    if type(name) ~= "string" then return "me" end
    return name .. "-" .. (type(realm) == "string" and realm or "")
end

-- Before 0.7 the known lists were shared by the whole account. Give them to the
-- first character who actually has one of those professions, then retire them.
ClaimLegacyKnown = function()
    local legacyProf = db.knownProf
    if type(legacyProf) ~= "table" or not next(legacyProf) then
        db.known, db.knownIDs, db.knownProf = nil, nil, nil
        return
    end
    local mine = ns.Professions()
    local match = false
    for prof in pairs(legacyProf) do if mine[prof] then match = true break end end
    if not match then return end
    for k, v in pairs(db.known or {}) do me.known[k] = v end
    for k, v in pairs(db.knownIDs or {}) do me.knownIDs[k] = v end
    for k, v in pairs(legacyProf) do if mine[k] then me.knownProf[k] = v end end
    db.known, db.knownIDs, db.knownProf = nil, nil, nil
end

-- What this character is: for the alt nudges
function ns.SnapshotCharacter()
    if not me then return end
    -- (not "UnitClass and UnitClass(...)": "and" keeps only the first value, so the class was lost)
    local classFile
    if UnitClass then classFile = select(2, UnitClass("player")) end
    me.name = UnitName and Clean(UnitName("player")) or me.name
    me.class = Clean(classFile) or me.class
    me.level = UnitLevel and tonumber(Clean(UnitLevel("player"))) or me.level
    me.faction = UnitFactionGroup and Clean(UnitFactionGroup("player")) or me.faction
    -- race and gender: the portrait on this character's tab on the card (issue #75)
    if UnitRace then
        local _, raceFile = UnitRace("player")
        me.race = Clean(raceFile) or me.race
    end
    if UnitSex then me.sex = tonumber(Clean(UnitSex("player"))) or me.sex end
    local profs = {}
    for name, p in pairs(ns.Professions()) do profs[name] = { rank = p.rank, max = p.max } end
    if next(profs) then
        -- A profession you dropped (Cookie, Dec 12): forget what you knew of it, so if you
        -- take it up again its recipes show again instead of looking already known
        for prof in pairs(me.knownProf) do
            if not profs[prof] then
                me.knownProf[prof] = nil
                for name in pairs(me.known) do if SeedProfOf(name) == prof then me.known[name] = nil end end
                for id in pairs(me.knownIDs) do if SeedProfOf(id) == prof then me.knownIDs[id] = nil end end
            end
        end
        me.profs = profs
    end
    me.seen = time and time() or me.seen
end

-- Whether a recipe binds to whoever picks it up (can't be mailed to an alt).
-- "pickup", "equip", "use", or nil when the game hasn't loaded the item yet.
local BIND_NAMES = { [1] = "pickup", [2] = "equip", [3] = "use", [4] = "pickup" }  -- 4 = quest item
local bindCache = {}
ns.MemCache("bind types", function() return bindCache end)
function ns.BindType(itemID)
    if type(itemID) ~= "number" then return nil end
    if bindCache[itemID] then return bindCache[itemID] end
    local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    if not getInfo then return nil end
    local ok, bind = pcall(function() return select(14, getInfo(itemID)) end)
    bind = ok and Clean(bind)
    if type(bind) ~= "number" then
        ns.LoadItemSoon(itemID)
        return nil
    end
    bindCache[itemID] = BIND_NAMES[bind] or "none"
    return bindCache[itemID]
end
-- The game hasn't loaded this item yet: ask for it, then redraw the card once
-- (a few tries at most, so an item that never loads can't loop)
local loadTries, loadPending = {}, false
function ns.LoadItemSoon(itemID)
    loadTries[itemID] = (loadTries[itemID] or 0) + 1
    if loadTries[itemID] > 3 then return end
    if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, itemID) end
    if loadPending or not (C_Timer and C_Timer.After) then return end
    loadPending = true
    C_Timer.After(1, function()
        loadPending = false
        if ns.RefreshCard then ns.RefreshCard() end
    end)
end
function ns.BindText(bind)
    return (bind == "pickup" and "BoP") or (bind == "equip" and "BoE") or (bind == "use" and "BoU") or nil
end

-- What a recipe item teaches, from the built-in data or the game itself
local recipeByItem
ns.MemCache("recipes by item", function() return recipeByItem end)
function ns.RecipeInfoForItem(itemID)
    if type(itemID) ~= "number" then return nil end
    local S = ns.SEED
    if S and not recipeByItem then
        recipeByItem = {}
        for _, v in pairs(S.vendors) do
            for _, row in ipairs(v[4]) do
                local item = S.items[row[1]]
                if item and not recipeByItem[row[1]] then
                    recipeByItem[row[1]] = { itemID = row[1], name = item[1], recipe = ns.RecipeFromItemName(item[1]),
                        prof = S.profs[row[2]], req = row[3], learnID = (row[7] and row[7] ~= 0) and row[7] or nil }
                end
            end
        end
    end
    if recipeByItem and recipeByItem[itemID] then return recipeByItem[itemID] end
    local infoInstant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if not infoInstant then return nil end
    local ok, _, _, subType, _, _, classID = pcall(infoInstant, itemID)
    subType = ok and Clean(subType)
    if not ok or classID ~= RECIPE_CLASS or type(subType) ~= "string" then return nil end
    local name = C_Item and C_Item.GetItemNameByID and Clean(C_Item.GetItemNameByID(itemID))
    if type(name) ~= "string" then return nil end
    local _, req = ns.ReadTooltipData(TooltipForItemID(itemID), subType)
    return { itemID = itemID, name = name, recipe = ns.RecipeFromItemName(name), prof = subType, req = req or 0 }
end

-- You looted (or were given) a recipe one of your other characters could use
local LOOT_PATTERNS = {}
for _, fmt in ipairs({ LOOT_ITEM_SELF or "You receive loot: %s.", LOOT_ITEM_PUSHED_SELF or "You receive item: %s.",
    LOOT_ITEM_SELF_MULTIPLE or "You receive loot: %sx%d.", LOOT_ITEM_PUSHED_SELF_MULTIPLE or "You receive item: %sx%d." }) do
    LOOT_PATTERNS[#LOOT_PATTERNS + 1] = ns.FormatToPattern(fmt)
end
-- Data check: what the built-in data says about each vendor and trainer you've opened,
-- against what the game really showed you there. One line per NPC with a difference.
function ns.DataCheck()
    local S, out = ns.SEED, {}
    if not (S and db) then return out end
    local function Names(list, max)
        table.sort(list)
        local shown = {}
        for i = 1, math.min(#list, max or 6) do shown[i] = list[i] end
        return table.concat(shown, ", ") .. (#list > (max or 6) and string.format(" and %d more", #list - (max or 6)) or "")
    end
    local keys = {}
    for key in pairs(db.vendors or {}) do keys[#keys + 1] = key end
    table.sort(keys)
    for _, key in ipairs(keys) do
        local scan, id = db.vendors[key], tonumber(key:match("^npc(%d+)$"))
        local seed = id and S.vendors[id]
        if seed and scan.items then
            local missing, extra, skill = {}, {}, {}
            local inSeed = {}
            for _, row in ipairs(seed[4]) do
                inSeed[row[1]] = row
                local got = scan.items[row[1]]
                local item = S.items[row[1]]
                local name = item and item[1] or ("item " .. row[1])
                if not got then
                    missing[#missing + 1] = name .. (row[5] == 1 and " (limited, maybe sold out)" or "")
                elseif got.req and row[3] and got.req ~= row[3] then
                    skill[#skill + 1] = string.format("%s needs %d (data: %d)", name, got.req, row[3])
                end
            end
            for itemID, item in pairs(scan.items) do
                if not inSeed[itemID] then extra[#extra + 1] = (item.name or ("item " .. itemID)) .. " #" .. itemID end
            end
            local parts = {}
            if #missing > 0 then parts[#parts + 1] = "not sold: " .. Names(missing) end
            if #extra > 0 then parts[#parts + 1] = "sold but not in the data: " .. Names(extra) end
            if #skill > 0 then parts[#parts + 1] = "skill: " .. Names(skill) end
            if #parts > 0 then out[#out + 1] = string.format("%s (vendor %d): %s", seed[1], id, table.concat(parts, "; ")) end
        end
    end
    keys = {}
    for key in pairs(db.trainers or {}) do keys[#keys + 1] = key end
    table.sort(keys)
    for _, key in ipairs(keys) do
        local scan, id = db.trainers[key], tonumber(key:match("^npc(%d+)$"))
        local seed = id and S.trainers[id]
        if seed and scan.services then
            local extra, skill = {}, {}
            local inSeed = {}
            for _, spellID in ipairs(seed[4]) do
                local sp = S.spells[spellID]
                if sp then
                    inSeed[sp[1]] = true
                    -- rank names differ ("Journeyman Herbalist" in the data, "Journeyman Herbalism"
                    -- in Forever's window): match ranks by the cap and profession they give
                    local cap, capProf = ns.RankCap(sp[1])
                    if cap then inSeed["rank:" .. cap .. ":" .. capProf] = true end
                    local got = scan.services[sp[1]]
                    -- A recipe missing from the window says little: trainers leave out what you
                    -- know, and the window's own filters can hide the rest. Only skill differences count.
                    if got and got.req and sp[3] and got.req ~= sp[3] then
                        skill[#skill + 1] = string.format("%s needs %d (data: %d)", sp[1], got.req, sp[3])
                    end
                end
            end
            for name in pairs(scan.services) do
                local cap, capProf = ns.RankCap(name)
                local rankKey = cap and ("rank:" .. cap .. ":" .. capProf)
                if not inSeed[name] and not (rankKey and inSeed[rankKey]) then extra[#extra + 1] = name end
            end
            local parts = {}
            if #extra > 0 then parts[#parts + 1] = "taught but not in the data: " .. Names(extra) end
            if #skill > 0 then parts[#parts + 1] = "skill: " .. Names(skill) end
            if #parts > 0 then out[#out + 1] = string.format("%s (trainer %d): %s", seed[1], id, table.concat(parts, "; ")) end
        end
    end
    return out
end

-- Do you have this item in your bags (or bank) right now?
function ns.InBags(itemID)
    if type(itemID) ~= "number" then return false end
    local count = (C_Item and C_Item.GetItemCount and select(2, pcall(C_Item.GetItemCount, itemID, true)))
        or (GetItemCount and select(2, pcall(GetItemCount, itemID, true)))
    return type(count) == "number" and not Secret(count) and count > 0
end

-- Where you have it: "bags", "bank", or nil
local function Count(itemID, withBank)
    local ok, n = false, nil
    if C_Item and C_Item.GetItemCount then ok, n = pcall(C_Item.GetItemCount, itemID, withBank) end
    if not ok and GetItemCount then ok, n = pcall(GetItemCount, itemID, withBank) end
    return (ok and type(n) == "number" and not Secret(n)) and n or 0
end
function ns.ItemWhere(itemID)
    if type(itemID) ~= "number" then return nil end
    if Count(itemID, false) > 0 then return "bags" end
    if Count(itemID, true) > 0 then return "bank" end
    return nil
end

-- Mailing a recipe to one of your characters: remember it once the mail has gone, so the card
-- stops asking you to buy it, and the alt is reminded to learn it when they log in.
local outgoing
function ns.OnSendMail(recipient)
    outgoing = nil
    recipient = Clean(recipient)
    if type(recipient) ~= "string" or not (db and db.chars) then return end
    -- Forever names have a first and a last name ("Rime Amperwhistle"), and the game gives an
    -- addon only the first ("Rime"): match either, with or without the realm, in any case
    local to = (recipient:match("^([^-]+)") or recipient):lower():gsub("^%s+", ""):gsub("%s+$", "")
    local first = to:match("^(%S+)") or to
    local isMine
    for _, char in pairs(db.chars) do
        local name = type(char) == "table" and type(char.name) == "string" and char.name:lower()
        if name and (name == to or name == first) then isMine = char.name end
    end
    if not isMine then return end
    -- (more than one saved character can share a name, on another realm: any of them counts)
    local function CanLearn(prof)
        local seen
        for _, char in pairs(db.chars) do
            if type(char) == "table" and char.name == isMine and char.profs then
                seen = true
                if char.profs[prof] then return true end
            end
        end
        return not seen     -- nothing known about their professions: assume they'll learn it
    end
    for i = 1, (ATTACHMENTS_MAX_SEND or 12) do
        local ok, _, itemID = pcall(GetSendMailItem, i)
        itemID = ok and Clean(itemID) or nil
        local info = ns.RecipeInfoForItem(itemID)
        if info then
            outgoing = outgoing or {}
            -- sent to a character without that profession: they can't learn it now, so no "learn
            -- it" reminders. What they do with it (keep it, bank it, sell it) we watch for, never
            -- assume (Paula, Dec 13)
            local noProf = info.prof and not CanLearn(info.prof) or nil
            outgoing[#outgoing + 1] = { key = itemID .. ":" .. isMine:lower(), recipe = info.recipe, to = isMine,
                prof = info.prof, noProf = noProf }
        end
    end
end

function ns.OnMailSent()
    if not outgoing then return end
    local from = ns.me and ns.me.name or UnitName and UnitName("player")
    for _, o in ipairs(outgoing) do
        db.sent[o.key] = { recipe = o.recipe, to = o.to, from = from, at = time and time() or 0, prof = o.prof, noProf = o.noProf }
        ns.Note(string.format("noted: %s is on its way to %s.", o.recipe, o.to))
    end
    outgoing = nil
    if ns.RefreshCard then ns.RefreshCard() end
end

-- What became of a mailed recipe, only from what we've seen (Paula, Dec 13: "we don't want to
-- assume they will sell"): put up for auction, sold to a vendor, gone, or where it is now
-- (mail, bags, bank). Second value: whether they can learn it (they have the profession).
-- A day after it's auctioned, sold or gone, the row has said so long enough and goes.
local SAID_LONG_ENOUGH = 86400
local function CanLearnSent(key, s)
    if s.noProf or s.forSale then return false end          -- (forSale: notes from test builds)
    local itemID = tonumber((key or ""):match("^(%d+):"))
    local info = itemID and ns.RecipeInfoForItem(itemID)
    if not (info and info.prof and s.to and db and db.chars) then return true end
    local seen
    for _, char in pairs(db.chars) do
        if type(char) == "table" and char.name == s.to and char.profs then
            seen = true
            if char.profs[info.prof] then return true end
        end
    end
    return not seen
end
function ns.SentStatus(key, s)
    if not s then return nil end
    local learn = CanLearnSent(key, s)
    if s.soldAH then return "soldAH", learn, s.price end
    if s.auctioned then return "auctioned", learn, s.price end
    if s.vendored then return "vendored", learn end
    if s.gone then return "gone", learn end
    return s.where, learn                                   -- "mail", "bags", "bank" or nil
end
local function SaidLongEnough(s)
    if not (s and time) then return false end
    -- listed: it stays while the auction might run (two days at most), then a day more
    if s.auctioned and not s.soldAH then return (time() - s.auctioned) > 3 * SAID_LONG_ENOUGH end
    local when = s.soldAH or s.vendored or s.gone
    return when and (time() - when) > SAID_LONG_ENOUGH or false
end
ns.SentSaidLongEnough = SaidLongEnough

-- Mine: the notes for recipes sent to this character
local function MySent()
    local out = {}
    if not (db and db.sent and ns.me and ns.me.name) then return out end
    local mine = ns.me.name:lower()
    for key, s in pairs(db.sent) do
        local id, to = key:match("^(%d+):(.+)$")
        if to == mine and tonumber(id) then out[#out + 1] = { key = key, s = s, id = tonumber(id) } end
    end
    return out
end

-- Putting it up for auction. Works with the old auction window (item in the sell slot, then
-- PostAuction) and the new one (C_AuctionHouse.PostItem), and so with Auctionator.
local sellSlot
function ns.OnSellSlot()
    local ok, name = pcall(GetAuctionSellItemInfo)
    sellSlot = ok and Clean(name) or nil
end
-- (price: what it was listed at, buyout if there is one, else the starting bid; Paula, Dec 13:
-- "say auction and what I listed it at")
local function Matches(m, itemID, recipe)
    return (itemID and m.id == itemID) or (recipe and m.s.recipe and m.s.recipe:lower() == recipe:lower())
end
local function RecipeOf(name) return name and ns.RecipeFromItemName and ns.RecipeFromItemName(name) or name end
function ns.OnAuctionPosted(itemID, name, price, quiet)
    local recipe = RecipeOf(name)
    price = tonumber(Clean(price))
    for _, m in ipairs(MySent()) do
        local s = m.s
        if Matches(m, itemID, recipe) and not s.soldAH then
            local first = not s.auctioned
            s.auctioned = s.auctioned or (time and time() or 1)
            if price and price > 0 then s.price = price end
            s.gone, s.where = nil, nil
            if first and not quiet then
                ns.Note(string.format("noted: %s is up for auction%s. %s will see that on the card.", s.recipe or "it",
                    s.price and (" at " .. (Money(s.price) or "")) or "", s.from or "Your other character"))
            end
        end
    end
end
-- Sold on the auction house (the "Auction successful" mail), or back from an expired auction
function ns.OnAuctionSold(itemID, name, price)
    local recipe = RecipeOf(name)
    for _, m in ipairs(MySent()) do
        if Matches(m, itemID, recipe) and not m.s.soldAH then
            m.s.auctioned = m.s.auctioned or (time and time() or 1)
            m.s.soldAH = time and time() or 1
            price = tonumber(Clean(price))
            if price and price > 0 then m.s.price = price end
            m.s.gone, m.s.where = nil, nil
        end
    end
end
function ns.OnAuctionExpired(itemID, name)
    local recipe = RecipeOf(name)
    for _, m in ipairs(MySent()) do
        if Matches(m, itemID, recipe) and m.s.auctioned and not m.s.soldAH then
            m.s.auctioned, m.s.price, m.s.where = nil, nil, "mail"
        end
    end
end
-- Your auctions, when the auction house shows them (catches ones listed before we watched)
function ns.OnOwnedAuctions()
    local AH = C_AuctionHouse
    if AH and AH.GetNumOwnedAuctions and AH.GetOwnedAuctionInfo then
        local okN, n = pcall(AH.GetNumOwnedAuctions)
        for i = 1, (okN and Clean(n) or 0) do
            local ok, a = pcall(AH.GetOwnedAuctionInfo, i)
            if ok and type(a) == "table" and a.itemKey then
                ns.OnAuctionPosted(Clean(a.itemKey.itemID), nil, Clean(a.buyoutAmount) or Clean(a.bidAmount), true)
            end
        end
    elseif GetNumAuctionItems and GetAuctionItemInfo then
        local okN, n = pcall(GetNumAuctionItems, "owner")
        for i = 1, (okN and Clean(n) or 0) do
            local ok, name, _, _, _, _, _, _, minBid, _, buyout = pcall(GetAuctionItemInfo, "owner", i)
            if ok and name then ns.OnAuctionPosted(nil, Clean(name), (Clean(buyout) or 0) > 0 and buyout or minBid, true) end
        end
    end
end
function ns.HookAuctions()
    if not hooksecurefunc then return end
    if PostAuction then
        -- PostAuction(minBid, buyout, runTime, stackSize, numStacks)
        hooksecurefunc("PostAuction", function(minBid, buyout)
            ns.Guard("auction", ns.OnAuctionPosted, nil, sellSlot, (tonumber(buyout) or 0) > 0 and buyout or minBid)
        end)
    end
    local AH = C_AuctionHouse
    local function FromLocation(location, price)
        local ok, id = pcall(C_Item.GetItemID, location)
        ns.OnAuctionPosted(ok and Clean(id) or nil, nil, price)
    end
    -- PostItem(item, duration, quantity, bid, buyout); PostCommodity(item, duration, quantity, unitPrice)
    if AH and AH.PostItem then hooksecurefunc(AH, "PostItem", function(location, _, _, bid, buyout)
        ns.Guard("auction", FromLocation, location, (tonumber(buyout) or 0) > 0 and buyout or bid) end) end
    if AH and AH.PostCommodity then hooksecurefunc(AH, "PostCommodity", function(location, _, _, unitPrice)
        ns.Guard("auction", FromLocation, location, unitPrice) end) end
end

-- Sold to a vendor: it shows up on the vendor's buyback tab
function ns.OnMerchantBuyback()
    if not GetNumBuybackItems then return end
    local okN, n = pcall(GetNumBuybackItems)
    local sold = {}
    for i = 1, (okN and Clean(n) or 0) do
        local ok, link = pcall(GetBuybackItemLink, i)
        link = ok and Clean(link)
        local id = type(link) == "string" and tonumber(link:match("item:(%d+)"))
        if id then sold[id] = true end
    end
    for _, m in ipairs(MySent()) do
        if sold[m.id] and not m.s.vendored and not ns.ItemWhere(m.id) then m.s.vendored = time and time() or 1 end
    end
end

-- Where it is now, on the character it went to: bags or bank (and, at a mailbox, still in the
-- mail). Once they've had it, and it's in none of those, and nothing above explains it: gone.
-- Only said for ones they can't learn: a recipe that's learned leaves the bags too.
function ns.ObserveSent(inMail)
    for _, m in ipairs(MySent()) do
        local s = m.s
        if not (s.auctioned or s.vendored or s.gone) then
            local where = ns.ItemWhere(m.id) or (inMail and inMail[m.id] and "mail") or nil
            if where then
                s.where, s.held = where, true
            elseif inMail and s.held and not CanLearnSent(m.key, s) then
                s.gone = time and time() or 1
            elseif inMail and not inMail[m.id] and s.where == "mail" then
                s.where = nil
            end
        end
    end
end
local function SubjectItem(subject, format)
    if type(subject) ~= "string" or type(format) ~= "string" then return nil end
    local escaped = format:gsub("%%s", "\0"):gsub("([%(%)%.%+%-%*%?%[%]%^%$%%])", "%%%1"):gsub("%z", "(.+)")
    local pattern = "^" .. escaped .. "$"
    return subject:match(pattern)
end
-- A recipe item's id from its name (the auction house's mail names the item, nothing more)
local itemByName
ns.MemCache("items by name", function() return itemByName end)
local function ItemIDByName(name)
    local S = ns.SEED
    if type(name) ~= "string" or not (S and S.items) then return nil end
    if not itemByName then
        itemByName = {}
        for id, it in pairs(S.items) do
            local k = type(it[1]) == "string" and it[1]:lower()
            if k and (not itemByName[k] or id < itemByName[k]) then itemByName[k] = id end
        end
    end
    return itemByName[name:lower()]
end
-- The auction house's mail, kept as what happened to each item (issue #33). A mail is seen
-- every time the mailbox opens, so it's matched by when it leaves the mailbox (that doesn't
-- change): the same mail never counts twice, and taking it out doesn't forget it.
local MAIL_SAME = 3600
function ns.NoteAuctionMail(kind, itemID, n, prices, expires)
    if not (db and type(itemID) == "number" and n and n > 0) then return end
    if type(db.auctions) ~= "table" then db.auctions = {} end
    local now = time and time() or 0
    local h = db.auctions[itemID] or {}
    db.auctions[itemID] = h
    for _, ev in ipairs(h) do
        if ev.kind == kind and math.abs((ev.exp or 0) - expires) <= MAIL_SAME then
            if n > (ev.n or 0) then ev.n, ev.prices = n, prices or ev.prices end
            return
        end
    end
    h[#h + 1] = { kind = kind, n = n, prices = prices, exp = expires, at = now }
    -- small: a month, and the last 20
    for i = #h, 1, -1 do if now - (h[i].at or 0) > 30 * 86400 then table.remove(h, i) end end
    while #h > 20 do table.remove(h, 1) end
end

function ns.OnInbox()
    if not GetInboxNumItems then return end
    local inMail, held, seen = {}, {}, {}
    local now = time and time() or 0
    local okN, count = pcall(GetInboxNumItems)
    for i = 1, (okN and Clean(count) or 0) do
        -- the auction house's own mail: sold (with the price on its invoice), or expired
        local okH, _, _, _, subject, _, _, daysLeft = pcall(GetInboxHeaderInfo, i)
        subject = okH and Clean(subject)
        daysLeft = okH and Clean(daysLeft)
        local soldName = SubjectItem(subject, AUCTION_SOLD_MAIL_SUBJECT or "Auction successful: %s")
        local expiredName = SubjectItem(subject, AUCTION_EXPIRED_MAIL_SUBJECT or "Auction expired: %s")
        local firstID
        for a = 1, (ATTACHMENTS_MAX_RECEIVE or 16) do
            local ok, link = pcall(GetInboxItemLink, i, a)
            link = ok and Clean(link)
            local id = type(link) == "string" and tonumber(link:match("item:(%d+)"))
            if id then
                inMail[id] = true
                firstID = firstID or id
                local n = 1
                if GetInboxItem then
                    local okC, _, _, _, c = pcall(GetInboxItem, i, a)
                    c = okC and Clean(c)
                    if type(c) == "number" and c > 0 then n = c end
                end
                held[id] = (held[id] or 0) + n
            end
        end
        local price
        if soldName then
            if GetInboxInvoiceInfo then
                local okI, kind, _, _, bid, buyout = pcall(GetInboxInvoiceInfo, i)
                if okI and Clean(kind) == "seller" then price = (Clean(buyout) or 0) > 0 and buyout or bid end
            end
            ns.OnAuctionSold(nil, soldName, price)
        elseif expiredName then
            ns.OnAuctionExpired(nil, expiredName)
        end
        -- this item's sold and expired mail, grouped by when it leaves the mailbox
        local kind = soldName and "sold" or expiredName and "expired"
        local itemID = kind and (kind == "expired" and firstID or ItemIDByName(soldName or expiredName))
        if itemID then
            local expires = now + (type(daysLeft) == "number" and daysLeft * 86400 or 0)
            local g
            for _, s in ipairs(seen) do
                if s.kind == kind and s.id == itemID and math.abs(s.exp - expires) <= MAIL_SAME then g = s break end
            end
            if not g then g = { kind = kind, id = itemID, exp = expires, n = 0, prices = {} }; seen[#seen + 1] = g end
            g.n = g.n + 1
            price = tonumber(Clean(price))
            if price and price > 0 then g.prices[#g.prices + 1] = price end
        end
    end
    for _, g in ipairs(seen) do ns.NoteAuctionMail(g.kind, g.id, g.n, #g.prices > 0 and g.prices or nil, g.exp) end
    if ns.me then ns.me.inMail = held end
    ns.ObserveSent(inMail)
end

-- On the character it was sent to: learned it? Then forget it. Not yet? A friendly reminder.
function ns.CheckSentToMe()
    if not (db and db.sent and ns.me and ns.me.name) then return end
    local mine = ns.me.name:lower()
    local waiting = {}
    for key, s in pairs(db.sent) do
        if key:match(":(.+)$") == mine then
            local known = ns.me.known and s.recipe and ns.me.known[s.recipe:lower()]
            local stale = time and s.at and (time() - s.at) > 30 * 86400
            if known or stale or SaidLongEnough(s) then db.sent[key] = nil
            else
                local status, learn = ns.SentStatus(key, s)
                if learn and status ~= "auctioned" and status ~= "soldAH" and status ~= "vendored" and status ~= "gone" then
                    waiting[#waiting + 1] = { key = key, s = s }   -- (only ones they can learn)
                end
            end
        end
    end
    -- What it says follows where the recipe is and whether you can learn it yet, and it says it
    -- once per change, not at every loading screen (Paula, Dec 20: "I'm still getting this
    -- reminder in the chat, I have long since picked this up": it was in her bags, and her
    -- Cooking was too low to learn it).
    for _, w in ipairs(waiting) do
        local s = w.s
        local line, state = ns.SentReminder(s, tonumber(w.key:match("^(%d+):")))
        if line and s.said ~= state then
            s.said = state
            ns.Note(line)
        end
    end
end

-- The reminder for a recipe mailed to this character: the line to say (nil: nothing to say now)
-- and the state it describes, so the same thing is never said twice.
function ns.SentReminder(s, itemID)
    local from = s.from or "Your other character"
    local info = itemID and ns.RecipeInfoForItem(itemID)
    local prof, req = info and info.prof, info and info.req
    local p = prof and ns.me and ns.me.profs and ns.me.profs[prof]
    local rank = p and p.rank
    local ready = not (req and rank and rank < req)
    local where = s.where or "mail"
    if where == "mail" then
        if ready then
            return string.format("%s mailed you %s. It's waiting at the mailbox, ready to learn.", from, s.recipe), "mail:ready"
        end
        return string.format("%s mailed you %s. It's waiting at the mailbox. You can learn it at %s %d.",
            from, s.recipe, prof, req), "mail:later"
    end
    -- in your bags or bank: say nothing until you can learn it, then say so once
    if not ready then return nil, where .. ":later" end   -- (the card's mail tab still shows it)
    if where == "bags" then return string.format("%s is in your bags, and you can learn it now!", s.recipe), "bags:ready" end
    return string.format("%s is in your bank, and you can learn it now!", s.recipe), "bank:ready"
end

function ns.OnLoot(message)
    if not (db and db.altRecipes) or type(message) ~= "string" or Secret(message) then return end
    local link
    for _, pattern in ipairs(LOOT_PATTERNS) do
        link = message:match(pattern)
        if link then break end
    end
    local itemID = link and tonumber(link:match("item:(%d+)"))
    local info = ns.RecipeInfoForItem(itemID)
    if not info then return end
    local alts = ns.AltsFor(info)
    if not alts then return end
    local bind = ns.BindType(itemID)
    if bind == "pickup" then
        ns.Note(string.format("%s can learn %s, but it's soulbound. %s will need to get their own.",
            AltNames(alts), link, #alts == 1 and AltNames(alts) or "They"))
    elseif bind then
        ns.Note(string.format("%s can learn %s. Mail it to %s!", AltNames(alts), link,
            #alts == 1 and "them" or "one of them"))
    else
        ns.Note(string.format("%s can learn %s.", AltNames(alts), link))
    end
    if PlaySound and SOUNDKIT and db.sound then pcall(PlaySound, SOUNDKIT.MAP_PING or SOUNDKIT.UI_WORLDQUEST_START) end
end

-- One line on recipe tooltips (bags, auction house, vendors): which of your other
-- characters could learn it
function ns.HookRecipeTooltips()
    if not (TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType) then return end
    -- A card row's own lines (the gain on the AH, starred, the waypoint): added every time the
    -- item tooltip is drawn, so they survive other addons redrawing it once the item has loaded
    ns.rowTooltipHook = true
    pcall(TooltipDataProcessor.AddTooltipPostCall, Enum.TooltipDataType.Item, function(tooltip)
        if tooltip ~= GameTooltip then return end
        local owner = tooltip.GetOwner and tooltip:GetOwner()
        local add = owner and owner.omtLines
        if type(add) == "function" then pcall(add, tooltip) end
    end)
    pcall(TooltipDataProcessor.AddTooltipPostCall, Enum.TooltipDataType.Item, function(tooltip, data)
        if not (db and db.altRecipes) or tooltip ~= GameTooltip then return end
        local itemID = data and Clean(data.id)
        local info = ns.RecipeInfoForItem(itemID)
        if not info then return end
        local alts = ns.AltsFor(info)
        if alts then
            local soulbound = ns.BindType(itemID) == "pickup" and " (soulbound, they need their own)" or ""
            tooltip:AddLine("One More Thing: " .. AltNames(alts) .. " can learn this" .. soulbound, 0.5, 0.75, 1, true)
        end
    end)
end

local knownPending = false
local trainerPending = false
local function CacheKnownSoon()
    if knownPending then return end
    knownPending = true
    C_Timer.After(0.5, function()
        knownPending = false
        CacheKnownTradeSkill()
        CacheKnownCraft()
        if ns.RefreshWelcome then ns.RefreshWelcome() end
        if ns.RefreshCard then ns.RefreshCard() end
    end)
end

local frame = CreateFrame("Frame")
ns.MemFrames("others", function() return frame end)   -- (issue #175, /omt mem)
frame:RegisterEvent("ADDON_LOADED")
local function OnEvent(self, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 ~= ADDON then return end
        OneMoreThingDB = OneMoreThingDB or {}
        db = OneMoreThingDB
        ns.KeepLook(db)
        for key, value in pairs(DEFAULTS) do
            if db[key] == nil then db[key] = (type(value) == "table") and {} or value end
        end
        ns.db = db
        if ns.RestyleAll then ns.RestyleAll() end   -- (anything styled before the saved theme was read)
        ns.charKey = CharKey()
        me = db.chars[ns.charKey] or {}
        db.chars[ns.charKey] = me
        me.known, me.knownIDs, me.knownProf = me.known or {}, me.knownIDs or {}, me.knownProf or {}
        ns.me = me
        -- 0.4.0 narrowed the default ranges; move anyone still on the old defaults
        if (db.defaultsRev or 0) < 2 then
            if db.soonWindow == 15 then db.soonWindow = 10 end
            if db.lowWindow == 40 then db.lowWindow = 25 end
            db.defaultsRev = 2
        end
        -- 0.7: show every recipe you don't know by default (collect them all)
        if db.defaultsRev < 3 then
            if db.lowWindow == 25 then db.lowWindow = -1; db.lastLowWindow = 25 end
            db.defaultsRev = 3
        end
        -- 0.10: watching professions became "a character I haven't made yet"
        if db.defaultsRev < 4 then
            if next(db.watchProfs or {}) then db.forNew = true end
            db.defaultsRev = 4
        end
        if ns.OnReady then ns.OnReady() end
        for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_ENABLED", "ZONE_CHANGED",
            "ZONE_CHANGED_NEW_AREA", "ZONE_CHANGED_INDOORS", "MERCHANT_SHOW", "TRAINER_SHOW", "TRAINER_UPDATE",
            "TRADE_SKILL_SHOW", "TRADE_SKILL_LIST_UPDATE", "CRAFT_SHOW", "CRAFT_UPDATE",
            "CHAT_MSG_SYSTEM", "PLAYER_REGEN_DISABLED", "SKILL_LINES_CHANGED", "LEARNED_SPELL_IN_TAB", "LEARNED_SPELL_IN_SKILL_LINE", "CHAT_MSG_LOOT",
            "MAIL_SEND_SUCCESS", "MAIL_FAILED", "BAG_UPDATE_DELAYED", "NEW_AUCTION_UPDATE", "MAIL_INBOX_UPDATE",
            "MERCHANT_UPDATE", "BANKFRAME_OPENED", "AUCTION_OWNED_LIST_UPDATE", "OWNED_AUCTIONS_UPDATED",
            "GET_ITEM_INFO_RECEIVED" }) do
            pcall(self.RegisterEvent, self, e)
        end
        ns.HookRecipeTooltips()
        if hooksecurefunc and SendMail then
            hooksecurefunc("SendMail", function(recipient) ns.Guard("mail", ns.OnSendMail, recipient) end)
        end
        ns.HookAuctions()
        -- The arrival check: once a second, cheap (it only measures distances)
        if C_Timer.NewTicker then C_Timer.NewTicker(1, function() ns.Guard("arrival check", ns.Check, false) end) end
        self:UnregisterEvent("ADDON_LOADED")
        return
    end

    if event == "GET_ITEM_INFO_RECEIVED" then
        -- an item the game just loaded: what a hovered trainer recipe makes (issue #30)
        if ns.OnItemLoaded then ns.OnItemLoaded(Clean(arg1)) end
    elseif event == "MERCHANT_SHOW" then
        C_Timer.After(0.3, ns.ScanMerchant)   -- give the item list a moment to fill
    elseif event == "TRAINER_SHOW" then
        -- The list can arrive a moment after the window opens: look a few times
        C_Timer.After(0.3, ns.ScanTrainer)
        C_Timer.After(1.5, ns.ScanTrainer)
    elseif event == "TRAINER_UPDATE" then
        if not trainerPending then
            trainerPending = true
            C_Timer.After(0.3, function() trainerPending = false; ns.ScanTrainer() end)
        end
    elseif event == "TRADE_SKILL_SHOW" or event == "TRADE_SKILL_LIST_UPDATE"
        or event == "CRAFT_SHOW" or event == "CRAFT_UPDATE" then
        CacheKnownSoon()
    elseif event == "CHAT_MSG_SYSTEM" then
        local text = Clean(arg1)
        if type(text) == "string" then
            local learned = text:match(LEARN_PATTERN) or text:match(LEARN_SPELL_PATTERN)
            if learned then
                ns.MarkKnown(learned)
                if ns.RefreshCard then ns.RefreshCard() end
            end
        end
    elseif event == "SKILL_LINES_CHANGED" or event == "LEARNED_SPELL_IN_TAB" or event == "LEARNED_SPELL_IN_SKILL_LINE" then
        -- (Forever's client has the 11.0 name, LEARNED_SPELL_IN_SKILL_LINE; older clients the other, #41)
        C_Timer.After(1, function()
            ns.DetectKnown(); ns.SnapshotCharacter(); ns.CapNudge()
            if ns.RefreshCard then ns.RefreshCard() end
        end)
    elseif event == "CHAT_MSG_LOOT" then
        ns.OnLoot(arg1)
    elseif event == "MAIL_SEND_SUCCESS" then
        ns.OnMailSent()
    elseif event == "MAIL_FAILED" then
        outgoing = nil
    elseif event == "NEW_AUCTION_UPDATE" then
        ns.Guard("auction", ns.OnSellSlot)
    elseif event == "MAIL_INBOX_UPDATE" then
        ns.Guard("mailbox", ns.OnInbox)
    elseif event == "MERCHANT_UPDATE" then
        ns.Guard("buyback", ns.OnMerchantBuyback)
    elseif event == "BANKFRAME_OPENED" then
        ns.Guard("bank", ns.ObserveSent)
    elseif event == "AUCTION_OWNED_LIST_UPDATE" or event == "OWNED_AUCTIONS_UPDATED" then
        ns.Guard("your auctions", ns.OnOwnedAuctions)
    elseif event == "BAG_UPDATE_DELAYED" then
        ns.Guard("where it is", ns.ObserveSent)
        if ns.RefreshCard then ns.RefreshCard() end      -- "in your bags" on alt rows
    elseif event == "PLAYER_REGEN_DISABLED" then
        if db.hideInCombat and ns.Collapse then ns.Collapse(true) end   -- at once in a fight (#204)
    else
        if event == "PLAYER_ENTERING_WORLD" then
            ClaimLegacyKnown()
            ns.DetectKnown()
            ns.SnapshotCharacter()
            C_Timer.After(5, function() ns.Guard("mailed recipes", ns.CheckSentToMe) end)
            C_Timer.After(8, function() ns.Guard("skill caps", ns.CapNudge) end)
            -- ask the game to load its calendar, for the Darkmoon Faire's dates
            if C_Calendar and C_Calendar.OpenCalendar then pcall(C_Calendar.OpenCalendar) end
            if not db.onboarded and ns.ShowWelcome then
                C_Timer.After(3, ns.ShowWelcome)
            elseif not db.padNudged and ns.Gamepad and ns.ShowWelcome then
                -- Playing with a controller and no button to reopen the card yet: say so, once
                C_Timer.After(5, function()
                    if db.padNudged or not ns.Gamepad.InUse() or ns.Gamepad.CurrentKey() then return end
                    if InCombatLockdown and InCombatLockdown() then return end
                    db.padNudged = true
                    ns.ShowWelcome()
                end)
            end
        end
        Soon()
    end
end
frame:SetScript("OnEvent", function(...) ns.Guard("events", OnEvent, ...) end)

---------------------------------------------------------------------------
-- Where the addon's memory goes (issue #168, /omt mem). Measuring only.
---------------------------------------------------------------------------

-- A frame, texture or font string: the game's are tables holding their userdata at [0]
local function IsWidget(v)
    if type(rawget(v, 0)) == "userdata" then return true end
    if getmetatable(v) == nil then return false end
    local ok, f = pcall(function() return v.GetObjectType end)
    return ok and type(f) == "function"
end

-- About how many bytes a value holds in the game's Lua (64-bit Lua 5.1): a table's header, its
-- array and hash slots, and each string once (strings are shared, so `seen` counts each one
-- the first time any part reaches it). Frames are counted on their own (own = true walks one
-- frame's fields); functions are left to "our code".
local function Pow2(n) local p = 1 while p < n do p = p * 2 end return p end
local function MemBytes(v, seen, own)
    local kind = type(v)
    if kind == "string" then
        if seen[v] then return 0 end
        seen[v] = true
        return 25 + #v
    end
    if kind ~= "table" or seen[v] or (not own and IsWidget(v)) then return 0 end
    seen[v] = true
    local n, bytes = 0, 0
    for k, val in next, v do
        -- (on a frame, names starting with _ are the test game's own: the addon never sets one,
        -- and the ISSUE 175 test checks that)
        if not (own and type(k) == "string" and k:sub(1, 1) == "_") then
            n = n + 1
            bytes = bytes + MemBytes(k, seen) + MemBytes(val, seen)
        end
    end
    local arr = #v
    local hash = n - arr
    return bytes + 56 + 16 * arr + (hash > 0 and 40 * Pow2(hash) or 0)
end

local function AddonKB()
    if not (UpdateAddOnMemoryUsage and GetAddOnMemoryUsage) then return nil end
    local ok = pcall(UpdateAddOnMemoryUsage)
    local kb
    if ok then ok, kb = pcall(GetAddOnMemoryUsage, ADDON) end
    if ok and type(kb) == "number" and not Secret(kb) then return kb end
    return nil
end

-- Our frames, by owner (issue #175). Each frame, texture and font string is its table's fields,
-- as MemBytes counts them, and about WIDGET_BYTES for the game's side of it in Lua (an estimate:
-- its userdata and the handle the game keeps). A frame's children are its owner's; its textures
-- and font strings go to "fonts and textures". Every call is guarded: a frame that can't say what
-- it holds is counted alone.
local WIDGET_BYTES = 120
local function Held(obj, method)
    local f = type(obj) == "table" and obj[method]
    if type(f) ~= "function" then return {} end
    local out = { pcall(f, obj) }
    if not out[1] then return {} end
    table.remove(out, 1)
    return out
end
local function WalkFrames(seen, counted)
    local owners, order, regions = {}, {}, { kb = 0, count = 0 }
    local function Walk(obj, tally, depth)
        if type(obj) ~= "table" or seen[obj] or depth > 30 or not IsWidget(obj) then return end
        tally.kb = tally.kb + (WIDGET_BYTES + MemBytes(obj, seen, true)) / 1024
        tally.count = tally.count + 1
        if counted then counted[obj] = tally.name end
        for _, r in ipairs(Held(obj, "GetRegions")) do
            if type(r) == "table" and not seen[r] and IsWidget(r) then
                regions.kb = regions.kb + (WIDGET_BYTES + MemBytes(r, seen, true)) / 1024
                regions.count = regions.count + 1
            end
        end
        for _, child in ipairs(Held(obj, "GetChildren")) do Walk(child, tally, depth + 1) end
    end
    for _, o in ipairs(ns.FRAME_OWNERS) do
        local tally = owners[o.owner]
        if not tally then
            tally = { name = o.owner, kb = 0, count = 0 }
            owners[o.owner] = tally
            order[#order + 1] = tally
        end
        local ok, got = pcall(o.get)
        if ok and type(got) == "table" then
            if IsWidget(got) then Walk(got, tally, 0)
            else for _, f in pairs(got) do Walk(f, tally, 0) end end
        end
    end
    return order, regions
end

-- The rest, split (issue #175): our frames by owner, fonts and textures, our code (the harness's
-- measure), then anything else, so the parts always add up to the rest
local OWNER_NAMES = {
    ["card rows"] = "frames: card rows", ["card tabs"] = "frames: card tabs", ["the card"] = "frames: the card",
    ["What's new card"] = "frames: What's new card", ["row menu"] = "frames: row menu",
    ["settings page"] = "frames: settings page", ["others"] = "frames: others",
}
local function SplitRest(restKB, seen, counted)
    local T = ns.T or function(s, ...) return select("#", ...) > 0 and string.format(s, ...) or s end
    local owners, regions = WalkFrames(seen, counted)
    local split, left = {}, restKB
    local function Add(name, kb, count, note)
        kb = math.max(0, math.min(kb, left))
        left = left - kb
        split[#split + 1] = { name = name, kb = kb, count = count, note = note }
    end
    for _, o in ipairs(owners) do
        Add(T(OWNER_NAMES[o.name] or ("frames: " .. o.name)), o.kb, o.count, T("%d frames, an estimate", o.count))
    end
    Add(T("fonts and textures"), regions.kb, regions.count, T("%d fonts and textures, an estimate", regions.count))
    Add(T("our code"), ns.MEM_CODE_KB or 0, nil, T("an estimate, from the tests"))
    split[#split + 1] = { name = T("anything else"), kb = left }
    table.sort(split, function(a, b) return a.kb > b.kb end)
    return split
end

-- The split: { total = KB in all (the game's count), garbage = KB waiting to be cleaned up,
-- parts = { { name, kb }, ... } largest first, ending with "the rest" (code, frames and what
-- no part names), whose split lists our code, frames by owner, fonts and textures, and anything
-- else }. clean = true lets the game clean up first, which is how the total and the garbage are
-- told apart. counted (tests): a table that gets each frame the split counted, by owner.
function ns.MemReport(clean, counted)
    local before = AddonKB()
    local after = before
    if clean and collectgarbage then
        pcall(collectgarbage, "collect")
        after = AddonKB()
    end
    local seen, parts = {}, {}
    local function Part(name, value)
        local kb = MemBytes(value, seen) / 1024
        if kb > 0 then parts[#parts + 1] = { name = name, kb = kb } end
    end
    Part("recipe data", ns.SEED)
    Part("translations", ns.Locale and ns.Locale.strings)
    Part(ns.T and ns.T("what's new notes") or "what's new notes", ns.WHATS_NEW)
    local saved = type(OneMoreThingDB) == "table" and OneMoreThingDB or nil
    if saved then
        local keys = {}
        for k in pairs(saved) do keys[#keys + 1] = tostring(k) end
        table.sort(keys)
        for _, k in ipairs(keys) do Part("saved: " .. k, saved[k]) end
        Part("saved: the rest", saved)
    end
    for _, c in ipairs(ns.CACHES) do
        local ok, value = pcall(c.get)
        if ok then Part("cache: " .. c.name, value) end
    end
    table.sort(parts, function(a, b) return a.kb > b.kb end)
    local named = 0
    for _, p in ipairs(parts) do named = named + p.kb end
    if after then
        local rest = math.max(0, after - named)
        parts[#parts + 1] = { name = "the rest (code, frames, other)", kb = rest, rest = true, split = SplitRest(rest, seen, counted) }
    end
    seen = nil
    return { total = after, garbage = (before and after) and math.max(0, before - after) or nil, parts = parts }
end

local function KB(n) return string.format("%d KB", math.floor((n or 0) + 0.5)) end
function ns.PrintMemory()
    local r = ns.MemReport(true)
    if r.total then
        ns.Print(string.format("memory: %s after cleaning up (%s was waiting to be cleaned up).", KB(r.total), KB(r.garbage)))
    else
        ns.Print("memory: the game didn't say how much in all, so here are the parts I can measure.")
    end
    for _, p in ipairs(r.parts) do
        if p.kb >= 1 or p.rest then ns.Print("  " .. p.name .. ": " .. KB(p.kb)) end
        for _, q in ipairs(p.split or {}) do
            ns.Print("    " .. q.name .. ": " .. KB(q.kb) .. (q.note and (" (" .. q.note .. ")") or ""))
        end
    end
    if collectgarbage then pcall(collectgarbage, "collect") end   -- (the measuring's own tables)
end

---------------------------------------------------------------------------
-- Slash commands
---------------------------------------------------------------------------

SLASH_ONEMORETHING1 = "/omt"
SLASH_ONEMORETHING2 = "/onemorething"
local function Command(msg)
    msg = (msg or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    local cmd, rest = msg:match("^(%S*)%s*(.*)$")
    if cmd == "" or cmd == "show" then
        ns.Check(true)
    elseif cmd == "soon" then
        local n = tonumber(rest)
        if n and n >= 0 then
            db.soonWindow = math.floor(n)
            ns.Print("also showing recipes up to " .. db.soonWindow .. " skill points ahead.")
        else
            ns.Print("currently " .. db.soonWindow .. " skill points ahead. Example: /omt soon 20")
        end
    elseif cmd == "low" then
        if rest == "all" then
            db.lowWindow = -1
            ns.Print("showing every recipe, however far below your skill.")
        elseif tonumber(rest) and tonumber(rest) >= 0 then
            db.lowWindow = math.floor(tonumber(rest))
            ns.Print("hiding recipes more than " .. db.lowWindow .. " skill points below yours.")
        else
            ns.Print("currently " .. (db.lowWindow < 0 and "showing all" or (db.lowWindow .. " points below your skill"))
                .. ". Example: /omt low 60, or /omt low all")
        end
    elseif cmd == "collapse" then
        local n = tonumber(rest)
        if n and n >= 0 then
            db.collapseAfter = math.floor(n)
            ns.Print(n == 0 and "the card stays open until you close it." or ("the card shrinks after " .. n .. " seconds."))
        else
            ns.Print("currently " .. db.collapseAfter .. " seconds (0 = never). Example: /omt collapse 40")
        end
    elseif cmd == "cap" then
        ns.CapWaypoint()
    elseif cmd == "export" then
        if ns.ShowDataExport then ns.ShowDataExport() end
    elseif cmd == "check" then
        local lines = ns.DataCheck()
        if #lines == 0 then
            ns.Print("data check: every vendor and trainer you've opened matches the built-in data.")
        else
            ns.Print(string.format("data check: %d vendor%s or trainer%s differ from the built-in data (the card already uses what you saw):",
                #lines, #lines == 1 and "" or "s", #lines == 1 and "" or "s"))
            for _, line in ipairs(lines) do ns.Print("  " .. line) end
        end
    elseif cmd == "debug" then
        local scan = ns.lastScan or db.lastScan
        if not scan then
            ns.Print("nothing scanned yet. Open a trainer or vendor, then type /omt debug again.")
        else
            ns.Print(string.format("last %s: %s (found by: %s)", scan.kind or "?", tostring(scan.who), tostring(scan.how)))
            ns.Print(string.format("  services or items listed: %s, saved: %s, already known: %s, headers: %s, no skill: %s",
                tostring(scan.count or scan.items), tostring(scan.saved), tostring(scan.used),
                tostring(scan.headers), tostring(scan.noSkill)))
            if scan.sample then ns.Print("  first row (name / type / skill rank): " .. scan.sample) end
            if scan.stop then ns.Print("  stopped because: " .. scan.stop) end
        end
        local mapID, px, py, zone = ns.Here()
        ns.Print(string.format("  you are at map %s (%s) %.1f, %.1f", tostring(mapID), tostring(zone),
            (px or 0) * 100, (py or 0) * 100))
        local names = {}
        for name, p in pairs(ns.Professions()) do names[#names + 1] = name .. " " .. p.rank end
        ns.Print("  professions: " .. (#names > 0 and table.concat(names, ", ") or "none read yet"))
        if ns.lastSettingsOpen then ns.Print("  last settings open: " .. ns.lastSettingsOpen) end
    elseif cmd == "bug" or cmd == "report" then
        ns.ShowBugReport()
    elseif cmd == "mem" or cmd == "memory" then
        ns.PrintMemory()
    elseif cmd == "list" then
        local vendors, trainers, recipes = 0, 0, 0
        for _, v in pairs(db.vendors) do
            vendors = vendors + 1
            for _ in pairs(v.items or {}) do recipes = recipes + 1 end
        end
        for _, t in pairs(db.trainers) do
            trainers = trainers + 1
            for _ in pairs(t.services or {}) do recipes = recipes + 1 end
        end
        ns.Print(string.format("you've opened %d vendor%s and %d trainer%s (%d recipes).",
            vendors, vendors == 1 and "" or "s", trainers, trainers == 1 and "" or "s", recipes))
        if ns.SEED then
            local sv, st = 0, 0
            for _ in pairs(ns.SEED.vendors) do sv = sv + 1 end
            for _ in pairs(ns.SEED.trainers) do st = st + 1 end
            ns.Print(string.format("built-in list: %d recipe vendors and %d trainers (ForeverDB %s).", sv, st, ns.SEED.build))
        end
        local read = {}
        for prof in pairs(me.knownProf) do read[#read + 1] = prof end
        table.sort(read)
        ns.Print("professions I've read: " .. (#read > 0 and table.concat(read, ", ") or "none yet (open each profession window once)"))
    elseif cmd == "unhide" then
        wipe(db.ignored)
        ns.Print("hidden recipes are back.")
    elseif cmd == "reset" then
        wipe(db.vendors); wipe(db.trainers); wipe(db.ignored); db.pos = nil
        ns.Print("forgot the vendors and trainers you opened. (Known recipes and the built-in list are kept.)")
        if ns.HideAll then ns.HideAll() end
    elseif cmd == "demo" then
        ns.ShowDemo()
    elseif cmd == "welcome" then
        ns.ShowWelcome()
    elseif cmd == "config" or cmd == "settings" or cmd == "options" then
        ns.OpenSettings()
    elseif cmd == "overview" then
        ns.Overview.Open()
    elseif cmd == "minimap" then
        db.minimap.hide = not db.minimap.hide
        ns.UpdateMinimap()
        ns.Print(db.minimap.hide and "minimap button hidden." or "minimap button shown.")
    else
        ns.Print("commands:")
        ns.Print("  /omt - show the card for where you are now")
        ns.Print("  /omt config - settings (also under Options > AddOns)")
        ns.Print("  /omt minimap - show or hide the minimap button")
        ns.Print("  /omt soon <n> - also list recipes up to n skill points ahead (now " .. db.soonWindow .. ")")
        ns.Print("  /omt low <n> or all - how far below your skill to still list recipes (now "
            .. (db.lowWindow < 0 and "all" or db.lowWindow) .. ")")
        ns.Print("  /omt collapse <seconds> - when the card shrinks to a pill (0 = never)")
        ns.Print("  /omt list - what I remember")
        ns.Print("  /omt unhide - bring back recipes you hid")
        ns.Print("  /omt demo - preview the card")
        ns.Print("  /omt welcome - the getting-started window")
        ns.Print("  /omt reset - forget all vendors and trainers")
        ns.Print("  /omt bug - report a bug: a ready-to-paste report, no player names in it")
        ns.Print("  /omt check - where the built-in data differs from what vendors and trainers showed you")
        ns.Print("  /omt export - everything vendors and trainers showed you, ready to copy and share")
        ns.Print("  /omt debug - what the last trainer or vendor scan saw")
    end
end
SlashCmdList.ONEMORETHING = function(msg) ns.Guard("command /omt " .. tostring(msg), Command, msg) end
