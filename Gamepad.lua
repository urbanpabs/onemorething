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

local focusNext = false
-- The player opened the card themselves: let the controller go into it
function G.WantFocus() focusNext = true end

-- noFooter: the small pill gets navigation, not the prompt footer
function G.Attach(card, noFooter)
    if card.gamepadAttached or not G.InUse() or not Manager() then return end
    card.gamepadAttached = true
    if not noFooter then BuildFooter(card) end
    card:HookScript("OnShow", function(self)
        local focus = focusNext
        focusNext = false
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

-- Key bindings (Key Bindings > One More Thing). They also work on a controller:
-- bind them in the game's gamepad bindings.
BINDING_HEADER_ONEMORETHING = "One More Thing"
BINDING_NAME_ONEMORETHING_TOGGLE = "Show or hide the card"
BINDING_NAME_ONEMORETHING_WAYPOINTS = "Waypoints to all"

function OneMoreThing_Binding(action)
    if action == "toggle" then
        local card = _G.OneMoreThingCard
        if card and card:IsShown() then
            ns.Collapse()
        else
            G.WantFocus()
            ns.Check(true)
        end
    elseif action == "waypoints" then
        if ns.WaypointCurrent then ns.WaypointCurrent() end
    end
end
