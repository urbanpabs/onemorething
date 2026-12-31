-- The Collections journal: show what you haven't collected (issue #15).
-- WoW Forever starts Mounts, Pets, Toys and Appearances on "collected only", so players can't
-- see what they're missing. This turns the journal's own filters to show both, at login, on
-- entering the world (zoning resets them), when the journal loads, and after each tab's reset
-- button. Learned from Uncollected by Brandon Birkholz (MIT); this is our own code. When
-- Uncollected is installed, it handles this and we do nothing.

local ADDON, ns = ...

local C = {}
ns.Collections = C

local CVAR = "onlyShowCollectedItemsInJournal"   -- on: Mounts, Pets and Toys hide their filter menu
local STEP_ASIDE = { "Uncollected" }              -- addons that already do this

-- The game's API, looked up each time (it may be missing or arrive late); never guessed.
local function Lib(name) local t = _G[name]; return type(t) == "table" and t or nil end
local function Const(name) local v = _G[name]; return type(v) == "number" and v or nil end
local function Call(fn, ...)
    if type(fn) ~= "function" then return false end
    return (pcall(fn, ...))
end

local function Loaded(name)
    local api = Lib("C_AddOns")
    local fn = (api and api.IsAddOnLoaded) or _G.IsAddOnLoaded
    if type(fn) ~= "function" then return false end
    local ok, loaded = pcall(fn, name)
    return ok and loaded and true or false
end

-- The addon handling the journal instead of us, if one is installed
function C.SteppedAside()
    for _, name in ipairs(STEP_ASIDE) do if Loaded(name) then return name end end
end

local function Active()
    return ns.db and ns.db.showUncollected and not C.SteppedAside()
end

-- Each journal tab: which library, and the calls that show collected and not collected.
-- A call whose function or constant is missing is skipped. Reuse: a new tab is one more entry.
C.TABS = {
    { lib = "C_MountJournal", calls = {
        { "SetCollectedFilterSetting", "LE_MOUNT_JOURNAL_FILTER_COLLECTED", true },
        { "SetCollectedFilterSetting", "LE_MOUNT_JOURNAL_FILTER_NOT_COLLECTED", true } } },
    { lib = "C_PetJournal", calls = {
        { "SetFilterChecked", "LE_PET_JOURNAL_FILTER_COLLECTED", true },
        { "SetFilterChecked", "LE_PET_JOURNAL_FILTER_NOT_COLLECTED", true },
        { "SetAllPetTypesChecked", nil, true } } },   -- Forever starts both pet types off: no pets at all
    { lib = "C_ToyBox", calls = {
        { "SetCollectedShown", nil, true },
        { "SetUncollectedShown", nil, true } } },
    { lib = "C_TransmogCollection", calls = {
        { "SetCollectedShown", nil, true },
        { "SetUncollectedShown", nil, true } } },
}

local function GetCVarValue(name)
    local api = Lib("C_CVar")
    local fn = (api and api.GetCVar) or _G.GetCVar
    if type(fn) ~= "function" then return nil end
    local ok, value = pcall(fn, name)
    if ok and value ~= nil then return tostring(value) end
end

local function SetCVarValue(name, value)
    local api = Lib("C_CVar")
    return Call((api and api.SetCVar) or _G.SetCVar, name, value)
end

-- The one account-wide game setting we change: remember the player's own value to put it back
local function TurnOffCollectedOnly()
    local now = GetCVarValue(CVAR)
    if now == nil or now == "0" then return end
    if ns.db.collectedOnlyWas == nil then ns.db.collectedOnlyWas = now end
    SetCVarValue(CVAR, "0")
end

local function PutBackCollectedOnly()
    local was = ns.db and ns.db.collectedOnlyWas
    if was == nil then return end
    if GetCVarValue(CVAR) == "0" then SetCVarValue(CVAR, was) end
    ns.db.collectedOnlyWas = nil
end

-- Each tab's reset button puts "collected only" back: show both again right after it
local hooked = {}
local function HookResets()
    if type(hooksecurefunc) ~= "function" then return end
    for _, tab in ipairs(C.TABS) do
        local lib = Lib(tab.lib)
        if lib and not hooked[lib] and type(lib.SetDefaultFilters) == "function" then
            hooked[lib] = true
            pcall(hooksecurefunc, lib, "SetDefaultFilters", function()
                if Active() then ns.Guard("collections reset", C.ShowTab, tab) end
            end)
        end
    end
end

function C.ShowTab(tab)
    local lib = Lib(tab.lib)
    if not lib then return end
    for _, call in ipairs(tab.calls) do
        local fn, constName, value = lib[call[1]], call[2], call[3]
        if constName then
            local id = Const(constName)
            if id then Call(fn, id, value) end
        else
            Call(fn, value)
        end
    end
end

-- Show collected and not collected in every tab (only when on, and nobody else does it)
function C.Apply()
    if not Active() then return end
    TurnOffCollectedOnly()
    HookResets()
    for _, tab in ipairs(C.TABS) do C.ShowTab(tab) end
end

-- The settings page calls this when the box changes
function C.SettingChanged()
    if C.SteppedAside() then return end
    if ns.db.showUncollected then C.Apply() else PutBackCollectedOnly() end
end

local frame = CreateFrame("Frame")
C.frame = frame
ns.MemFrames("others", function() return frame end)   -- (issue #175, /omt mem)
for _, e in ipairs({ "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "ADDON_LOADED" }) do
    pcall(frame.RegisterEvent, frame, e)
end
local function OnEvent(_, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 == "Blizzard_Collections" then C.Apply() end
        return
    end
    C.Apply()
    if event == "PLAYER_ENTERING_WORLD" and C_Timer and C_Timer.After then
        -- zoning resets the filters, sometimes a moment after this event
        C_Timer.After(1, function() ns.Guard("collections", C.Apply) end)
    end
end
frame:SetScript("OnEvent", function(...) ns.Guard("collections", OnEvent, ...) end)
