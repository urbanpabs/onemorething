-- Controller support: with the game's Gamepad UI on, the card joins its controller
-- navigation like a built-in window (D-pad between rows, A for a waypoint, B to close),
-- with the game's own button prompts. Uses Blizzard's Gamepad UI functions only, and
-- does nothing when they aren't there or Gamepad UI is off.
--
-- A card that pops up by itself never takes the controller away from you: it only gets
-- focus when you open it yourself (the pill, the minimap button, or a key binding).
local ADDON, ns = ...

local G = {}
ns.Gamepad = G

function G.InUse()
    if not (InputUtil and InputUtil.IsGamepadUIEnabled) then return false end
    local ok, on = pcall(InputUtil.IsGamepadUIEnabled)
    return ok and on == true
end

local function Manager()
    return GamepadMode and GamepadMode.FrameControlsManager
end

local function InCombat()
    return InCombatLockdown and InCombatLockdown()
end

-- Native prompts at the bottom of the card: Ⓐ Waypoint, Ⓑ Close
local FOOTER_HEIGHT = 24
function G.FooterHeight(card)
    return (card and card.gamepadFooter) and FOOTER_HEIGHT or 0
end

local function BuildFooter(card)
    if card.gamepadFooter ~= nil or not GamepadSharedUtility then return end
    card.gamepadFooter = false
    local ok, footer = pcall(function()
        local f = GamepadSharedUtility.CreatePromptedBindingFooter(card)
        if GAMEPAD_FACE_BOTTOM and GamepadSharedUtility.CreatePromptedBinding then
            local select = GamepadSharedUtility.CreatePromptedBinding(GAMEPAD_FACE_BOTTOM, nil, "Waypoint")
            if select.SetVisibilityType and PromptedBindingMixin and PromptedBindingMixin.VISIBILITY_TYPE then
                select:SetVisibilityType(PromptedBindingMixin.VISIBILITY_TYPE.ALWAYS)
            end
            f:AddPromptedBinding(select)
        end
        f:AddStandardBackPrompt(CLOSE or "Close")
        f:SetAnchorOffsets(10, 6)
        f:Finalize()
        return f
    end)
    if ok and footer then card.gamepadFooter = footer end
end

-- The player opened this window themselves: let the controller go into it the next time it shows
-- (per window, so a request never carries over to a card that later pops up by itself)
function G.WantFocus(frame)
    if frame and G.InUse() then frame.padWantFocus = true end
end

-- noFooter: the small pill gets navigation, not the prompt footer
function G.Attach(card, noFooter)
    if card.gamepadAttached or not G.InUse() or not Manager() then return end
    card.gamepadAttached = true
    if not noFooter then BuildFooter(card) end
    card:HookScript("OnShow", function(self)
        local focus = self.padWantFocus and true or false
        self.padWantFocus = nil
        if InCombat() then return end
        C_Timer.After(0, function()
            if not self:IsShown() or InCombat() then return end
            pcall(Manager().FrameShown, Manager(), self, true, focus)
            if focus and SmartNavigation and SmartNavigation.SetTargetButtonForFrame and self.firstRow then
                pcall(SmartNavigation.SetTargetButtonForFrame, SmartNavigation, self, self.firstRow)
            end
            if self.gamepadFooter and self.gamepadFooter.Refresh then pcall(self.gamepadFooter.Refresh, self.gamepadFooter) end
        end)
    end)
    card:HookScript("OnHide", function(self)
        if Manager() then pcall(Manager().FrameHidden, Manager(), self) end
    end)
end

-- The card's rows change in place (Show all, a group of versions opened, a new NPC reached):
-- ask the controller navigation to look at its buttons again, a frame later, outside combat
function G.Rescan()
    if not G.InUse() or InCombat() then return end
    local nav = SmartNavigation
    if type(nav) ~= "table" or type(nav.RefreshButtonGroups) ~= "function" then return end
    C_Timer.After(0, function() pcall(nav.RefreshButtonGroups, nav) end)
end

-- The row menu (issue #167): with the "Row menu" binding, the controller opens it on the row it's
-- on; the menu then takes the controller, starting on its first item: the D-pad moves between
-- items, A chooses one and B closes it, as in the game's own windows. Never in combat.
function G.MenuShown(menu, first)
    if not G.InUse() or not Manager() or InCombat() then return end
    pcall(Manager().FrameShown, Manager(), menu, true, true)
    if first and SmartNavigation and SmartNavigation.SetTargetButtonForFrame then
        pcall(SmartNavigation.SetTargetButtonForFrame, SmartNavigation, menu, first)
    end
end
function G.MenuHidden(menu)
    if G.InUse() and Manager() then pcall(Manager().FrameHidden, Manager(), menu) end
end

-- Key bindings (Key Bindings > One More Thing). They also work on a controller:
-- bind them in the game's gamepad bindings.
BINDING_HEADER_ONEMORETHING = "One More Thing"
BINDING_NAME_ONEMORETHING_TOGGLE = "Show or hide the card"
BINDING_NAME_ONEMORETHING_WAYPOINTS = "Waypoints to all"
BINDING_NAME_ONEMORETHING_MENU = ns.T and ns.T("Row menu") or "Row menu"   -- (issue #167)

-- Setting the reopen key from our own settings page: the next key or controller button
-- you press becomes "Show or hide the card". Escape cancels; never in combat.
local TOGGLE = "ONEMORETHING_TOGGLE"
local IGNORE = { LSHIFT = true, RSHIFT = true, LCTRL = true, RCTRL = true, LALT = true, RALT = true,
    UNKNOWN = true, LeftButton = true, RightButton = true }
-- These cancel instead of becoming the key: Escape, and a controller's B, Start and Back
-- (what a controller player presses to back out)
local CANCEL = { ESCAPE = true, PAD2 = true, PADFORWARD = true, PADBACK = true }

function G.CurrentKey()
    local key = GetBindingKey and GetBindingKey(TOGGLE)
    if not key then return nil end
    return (GetBindingText and GetBindingText(key)) or key
end

local catcher
ns.MemFrames("others", function() return catcher end)   -- (issue #175, /omt mem)
function G.CaptureKey(done)
    if InCombatLockdown and InCombatLockdown() then
        ns.Print("you can set the key after the fight.")
        return
    end
    if not catcher then
        catcher = CreateFrame("Frame", nil, UIParent)
        catcher:SetFrameStrata("TOOLTIP")
        catcher:SetAllPoints()
        catcher:Hide()
    end
    local function Finish(key)
        catcher:Hide()
        catcher.token = nil
        catcher:SetScript("OnKeyDown", nil)
        catcher:SetScript("OnGamePadButtonDown", nil)
        if key and not CANCEL[key] and SetBinding then
            local mods = (IsAltKeyDown and IsAltKeyDown() and "ALT-" or "")
                .. (IsControlKeyDown and IsControlKeyDown() and "CTRL-" or "")
                .. (IsShiftKeyDown and IsShiftKeyDown() and "SHIFT-" or "")
            local full = mods .. key
            local old = GetBindingKey and GetBindingKey(TOGGLE)
            if old then SetBinding(old) end
            SetBinding(full, TOGGLE)
            if SaveBindings and GetCurrentBindingSet then SaveBindings(GetCurrentBindingSet()) end
            ns.Print("reopen the card with " .. ((GetBindingText and GetBindingText(full)) or full) .. ".")
        end
        if done then done() end
    end
    local function OnKey(_, key)
        if IGNORE[key] then return end
        Finish(key)
    end
    catcher:SetScript("OnKeyDown", OnKey)
    if catcher.EnableGamePadButton then
        catcher:EnableGamePadButton(true)
        catcher:SetScript("OnGamePadButtonDown", OnKey)
    end
    catcher:EnableKeyboard(true)
    catcher:Show()
    -- Nothing pressed in 10 seconds: give up quietly, nothing changes
    local token = {}
    catcher.token = token
    if C_Timer and C_Timer.After then
        C_Timer.After(10, function() if catcher.token == token and catcher:IsShown() then Finish(nil) end end)
    end
    ns.Print("press the key or controller button that should reopen the card (B or Escape cancels).")
end

function G.ClearKey()
    if InCombatLockdown and InCombatLockdown() then return end
    local old = GetBindingKey and GetBindingKey(TOGGLE)
    if old and SetBinding then
        SetBinding(old)
        if SaveBindings and GetCurrentBindingSet then SaveBindings(GetCurrentBindingSet()) end
    end
end

function G.Binding(action)
    if action == "toggle" then
        local card = _G.OneMoreThingCard
        if card and card:IsShown() then
            ns.Collapse()
        else
            ns.Check(true)   -- opened by you: the card takes the controller
        end
    elseif action == "waypoints" then
        if ns.WaypointCurrent then ns.WaypointCurrent() end
    elseif action == "menu" then
        if ns.RowMenu then ns.RowMenu.ToggleFocused() end
    end
end
-- (Bindings.xml calls the global; tests call this load's own through ns.Gamepad)
OneMoreThing_Binding = G.Binding
