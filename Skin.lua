-- The skin (issue #223, Paula, Jan 2: "It's 'crisp'"): our own look for our windows. Rounded
-- panels by 9-slice, a gradient for depth, a soft glow by additive blending, and one small
-- tween engine for opening and closing. We learned the techniques from Books on map Forever;
-- the code and the textures are ours (tools/make_skin.py draws them).
--
--   Skin.Panel(frame, radius, top, bottom, edge)  a rounded fill, lighter at the top, with a line
--   Skin.Glow(frame, color, spread)               a halo around it (ADD blend), hidden until shown
--   Skin.Tween(key, spec)                         one value from a to b over a time, eased
--   Skin.Open(frame) / Skin.Close(frame, done)    slide in 12 pixels while fading in; fade out faster
--
-- "Effects" (db.effects, Interface) turns the motion and the glow off: windows then show and
-- hide at once. Never any motion in a fight. One hidden driver frame runs every tween, and it
-- stops itself (no OnUpdate) the moment none is left, so nothing runs while our windows are shut.
-- (The game has no reduce-motion setting for addons to read: C_AccessibilityOptions lists none.)

local ADDON, ns = ...

local Skin = {}
ns.Skin = Skin

Skin.MEDIA = {
    fill = "Interface\\AddOns\\OneMoreThing\\Media\\SkinFill",
    edge = "Interface\\AddOns\\OneMoreThing\\Media\\SkinEdge",
    glow = "Interface\\AddOns\\OneMoreThing\\Media\\SkinGlow",
    dot = "Interface\\AddOns\\OneMoreThing\\Media\\SkinDot",
}

-- One palette: One More Thing's gold on a warm dark (r, g, b, a)
Skin.PALETTE = {
    bgTop = { 0.12, 0.11, 0.09, 0.96 },
    bgBottom = { 0.05, 0.05, 0.06, 0.97 },
    cardTop = { 0.20, 0.17, 0.12, 0.90 },
    cardBottom = { 0.11, 0.10, 0.08, 0.90 },
    line = { 0.62, 0.50, 0.27, 0.80 },
    accent = { 0.96, 0.77, 0.32, 1 },
    text = { 0.96, 0.93, 0.86, 1 },
    muted = { 0.68, 0.64, 0.56, 1 },
    good = { 0.45, 0.85, 0.45, 1 },
}

Skin.OPEN_SECONDS = 0.22
Skin.CLOSE_SECONDS = 0.14   -- out faster than in
Skin.SLIDE = 12             -- pixels it rises while it fades in

---------------------------------------------------------------------------
-- Is motion allowed right now? (the setting, and never in a fight)
---------------------------------------------------------------------------
function Skin.Fighting() return (InCombatLockdown and InCombatLockdown()) and true or false end
function Skin.EffectsOn()
    if ns.db and ns.db.effects == false then return false end
    return not Skin.Fighting()
end

---------------------------------------------------------------------------
-- Colors on a texture: flat, or a vertical gradient (top to bottom), guarded
---------------------------------------------------------------------------
local function Flat(tex, c)
    tex:SetVertexColor(c[1], c[2], c[3], c[4] or 1)
end
local function Gradient(tex, top, bottom)
    -- SetGradient takes ColorMixin colors (CreateColor, the game's SharedXML); without either,
    -- the color halfway between
    if tex.SetGradient and CreateColor then
        local ok = pcall(function()
            tex:SetGradient("VERTICAL", CreateColor(bottom[1], bottom[2], bottom[3], bottom[4] or 1),
                CreateColor(top[1], top[2], top[3], top[4] or 1))
        end)
        if ok then return end
    end
    local mid = {}
    for i = 1, 4 do mid[i] = ((top[i] or 1) + (bottom[i] or 1)) / 2 end
    Flat(tex, mid)
end
local function Blend(tex, mode)
    if tex.SetBlendMode then pcall(tex.SetBlendMode, tex, mode) end
end
Skin.Gradient = Gradient

---------------------------------------------------------------------------
-- 9-slice: four corners at a fixed size, four edges and a middle that stretch
---------------------------------------------------------------------------
-- (texture coordinates: left, right, top, bottom; the middle column and row are one pixel wide)
local L, M1, M2, R = 0, 0.49, 0.51, 1
local PIECES = {
    { "TL", L, M1, L, M1 }, { "T", M1, M2, L, M1 }, { "TR", M2, R, L, M1 },
    { "L", L, M1, M1, M2 }, { "C", M1, M2, M1, M2 }, { "R", M2, R, M1, M2 },
    { "BL", L, M1, M2, R }, { "B", M1, M2, M2, R }, { "BR", M2, R, M2, R },
}

-- The nine textures on frame, the corners size wide, reaching out past its edges (out pixels)
local function Slice(frame, path, layer, size, out, middle, sublevel)
    local set = {}
    for _, p in ipairs(PIECES) do
        local name = p[1]
        if name ~= "C" or middle then
            local t = frame:CreateTexture(nil, layer, nil, sublevel or 0)
            t:SetTexture(path)
            t:SetTexCoord(p[2], p[3], p[4], p[5])
            set[name] = t
            set[#set + 1] = t
        end
    end
    local o = out or 0
    set.TL:SetPoint("TOPLEFT", frame, "TOPLEFT", -o, o); set.TL:SetSize(size, size)
    set.TR:SetPoint("TOPRIGHT", frame, "TOPRIGHT", o, o); set.TR:SetSize(size, size)
    set.BL:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", -o, -o); set.BL:SetSize(size, size)
    set.BR:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", o, -o); set.BR:SetSize(size, size)
    set.T:SetPoint("TOPLEFT", set.TL, "TOPRIGHT"); set.T:SetPoint("BOTTOMRIGHT", set.TR, "BOTTOMLEFT")
    set.B:SetPoint("TOPLEFT", set.BL, "TOPRIGHT"); set.B:SetPoint("BOTTOMRIGHT", set.BR, "BOTTOMLEFT")
    set.L:SetPoint("TOPLEFT", set.TL, "BOTTOMLEFT"); set.L:SetPoint("BOTTOMRIGHT", set.BL, "TOPRIGHT")
    set.R:SetPoint("TOPLEFT", set.TR, "BOTTOMLEFT"); set.R:SetPoint("BOTTOMRIGHT", set.BR, "TOPRIGHT")
    if set.C then set.C:SetPoint("TOPLEFT", set.TL, "BOTTOMRIGHT"); set.C:SetPoint("BOTTOMRIGHT", set.BR, "TOPLEFT") end
    return set
end

-- A panel's colors: the top row in the top color, the bottom row in the bottom one, the rows
-- between as a gradient. (Corners are small next to the panel, so this reads as one gradient
-- at any height, with nothing to redo when the window changes size.)
local function Paint(set, top, bottom)
    for _, k in ipairs({ "TL", "T", "TR" }) do Flat(set[k], top) end
    for _, k in ipairs({ "BL", "B", "BR" }) do Flat(set[k], bottom) end
    for _, k in ipairs({ "L", "C", "R" }) do if set[k] then Gradient(set[k], top, bottom) end end
end

-- Show or hide a set of pieces
local function Show(set, on)
    for _, t in ipairs(set) do if on then t:Show() else t:Hide() end end
end

-- frame gets a rounded panel: radius in pixels, top and bottom colors (default: the window's
-- background), edge the line's color (false for none). Returns the skin, kept on frame.omtSkin.
function Skin.Panel(frame, radius, top, bottom, edge)
    local P = Skin.PALETTE
    radius = radius or 8
    top, bottom = top or P.bgTop, bottom or P.bgBottom
    local skin = frame.omtSkin or {}
    frame.omtSkin = skin
    skin.fill = skin.fill or Slice(frame, Skin.MEDIA.fill, "BACKGROUND", radius, 0, true)
    Paint(skin.fill, top, bottom)
    if edge ~= false then
        skin.edge = skin.edge or Slice(frame, Skin.MEDIA.edge, "BORDER", radius, 0, false)
        for _, t in ipairs(skin.edge) do Flat(t, edge or P.line) end
    end
    skin.radius, skin.top, skin.bottom, skin.edgeColor = radius, top, bottom, edge
    return skin
end

-- Show or hide a panel's art (a window in the game's own Forever look draws its backdrop instead)
function Skin.ShowPanel(frame, on)
    local skin = frame and frame.omtSkin
    if not skin then return end
    if skin.fill then Show(skin.fill, on) end
    if skin.edge then Show(skin.edge, on) end
end

-- One of our windows in the skin: the rounded panel in the modern look, and the game's own
-- backdrop when "Forever-style frame" is on (ns.ApplyStyle decides, then calls Skin.Restyle).
-- frame is made with BackdropTemplate.
function Skin.Window(frame, radius, alpha)
    Skin.Panel(frame, radius or 10)
    ns.ApplyStyle(frame, alpha or 0.96)
end
function Skin.Restyle(frame)
    if not (frame and frame.omtSkin) then return end
    local modern = frame.omtStyle ~= "forever"
    Skin.ShowPanel(frame, modern)
    if modern and frame.SetBackdropColor then
        -- (the backdrop stays, see-through, so the game's frame code finds what it expects)
        frame:SetBackdropColor(0, 0, 0, 0)
        frame:SetBackdropBorderColor(0, 0, 0, 0)
    end
end

-- A soft halo around frame, added on top of what's under it (ADD blend), in color (the accent),
-- spread pixels out. Starts hidden; glow:SetShown(on) shows it, only while effects are on.
function Skin.Glow(frame, color, spread)
    color, spread = color or Skin.PALETTE.accent, spread or 12
    local set = Slice(frame, Skin.MEDIA.glow, "BACKGROUND", spread, spread - 2, false, -8)   -- (under the fill)
    for _, t in ipairs(set) do
        Blend(t, "ADD")
        Flat(t, { color[1], color[2], color[3], (color[4] or 1) * 0.55 })
        t:Hide()
    end
    local glow = { pieces = set }
    function glow.SetShown(_, on)
        Show(set, (on and Skin.EffectsOn()) and true or false)
    end
    function glow.IsShown() return set[1]:IsShown() and true or false end
    return glow
end

---------------------------------------------------------------------------
-- The tween engine: one hidden frame, one OnUpdate, only while something moves
---------------------------------------------------------------------------
local driver
ns.MemFrames("others", function() return driver end)   -- (issue #175, /omt mem)
local tweens, count = {}, 0

-- Easing: ease-out with a little overshoot for opening, plain ease-out otherwise
local EASE = {
    out = function(t) local u = 1 - t; return 1 - u * u * u end,
    back = function(t) local s, u = 1.4, t - 1; return 1 + (s + 1) * u * u * u + s * u * u end,
    linear = function(t) return t end,
}
Skin.EASE = EASE

local function Finish(key, tw)
    tweens[key] = nil
    count = count - 1
    if tw.step then tw.step(tw.to) end
    if tw.done then tw.done() end
end

local function Stop()
    if driver then driver:SetScript("OnUpdate", nil); driver:Hide() end
end

local function Update(_, elapsed)
    elapsed = tonumber(elapsed) or 0
    local instant = not Skin.EffectsOn()   -- (a fight started, or effects went off: to the end now)
    local now = {}
    for key, tw in pairs(tweens) do now[#now + 1] = { key, tw } end   -- (a done may start another)
    for _, kv in ipairs(now) do
        local key, tw = kv[1], kv[2]
        if tweens[key] == tw then   -- (not replaced or cancelled meanwhile)
            tw.t = tw.t + elapsed
            if instant or tw.t >= tw.duration then
                ns.Guard("skin", Finish, key, tw)
            elseif tw.step then
                ns.Guard("skin", tw.step, tw.from + (tw.to - tw.from) * tw.ease(tw.t / tw.duration))
            end
        end
    end
    if count <= 0 then count = 0; Stop() end
end
local function OnUpdate(...) ns.Guard("skin", Update, ...) end

-- Moves one value: spec = { from, to, duration (seconds), ease ("out", "back", "linear"),
-- step(value), done() }. A new tween with the same key replaces the old one (which never
-- finishes). With effects off, or in a fight, it jumps to the end at once.
function Skin.Tween(key, spec)
    if tweens[key] then tweens[key] = nil; count = count - 1 end
    local tw = { from = spec.from or 0, to = spec.to or 1, duration = spec.duration or Skin.OPEN_SECONDS,
        ease = EASE[spec.ease or "out"] or EASE.out, step = spec.step, done = spec.done, t = 0 }
    if not Skin.EffectsOn() or tw.duration <= 0 then
        count = count + 1
        tweens[key] = tw
        Finish(key, tw)
        if count <= 0 then count = 0; Stop() end
        return
    end
    if tw.step then tw.step(tw.from) end
    tweens[key] = tw
    count = count + 1
    if not driver then driver = CreateFrame("Frame") end
    driver:Show()
    driver:SetScript("OnUpdate", OnUpdate)
end

-- Stops a tween where it is; its done never runs
function Skin.Cancel(key)
    if tweens[key] then tweens[key] = nil; count = count - 1 end
    if count <= 0 then count = 0; Stop() end
end
function Skin.Running(key) if key == nil then return count > 0 end return tweens[key] ~= nil end
function ns._SkinDriver() return driver end   -- (tests)

---------------------------------------------------------------------------
-- Open and close
---------------------------------------------------------------------------
-- The one point a frame is placed by, when it has exactly one (else it only fades)
local function OnePoint(frame)
    if not (frame.GetNumPoints and frame.GetPoint) then return nil end
    local ok, n = pcall(frame.GetNumPoints, frame)
    if not ok or n ~= 1 then return nil end
    local point, rel, relPoint, x, y = frame:GetPoint(1)
    if not point then return nil end
    return { point, rel, relPoint, x or 0, y or 0 }
end

-- Shows frame: it rises 12 pixels into place while it fades in (ease-out, a little overshoot).
-- With effects off or in a fight: shown at once.
function Skin.Open(frame)
    if not frame then return end
    Skin.Cancel(frame)
    frame.omtClosing = nil
    -- (where it rests: kept while it moves, so opening again mid-way never leaves it lower)
    local where = frame.omtRest or (Skin.EffectsOn() and OnePoint(frame)) or nil
    frame.omtRest = where
    frame:SetAlpha(Skin.EffectsOn() and 0 or 1)
    frame:Show()
    Skin.Tween(frame, { from = 0, to = 1, duration = Skin.OPEN_SECONDS, ease = "back",
        step = function(v)
            frame:SetAlpha(math.max(0, math.min(1, v)))
            if where then
                frame:ClearAllPoints()
                frame:SetPoint(where[1], where[2], where[3], where[4], where[5] - Skin.SLIDE * (1 - v))
            end
        end,
        done = function() frame:SetAlpha(1); frame.omtRest = nil end })
end

-- Hides frame: a quicker fade out, then done() if given. With effects off or in a fight: at once.
function Skin.Close(frame, done)
    if not frame then return end
    if not frame:IsShown() then Skin.Cancel(frame); if done then done() end return end
    if frame.omtClosing then return end   -- already on its way out
    frame.omtClosing = true
    local start = (frame.GetAlpha and frame:GetAlpha()) or 1
    Skin.Tween(frame, { from = start, to = 0, duration = Skin.CLOSE_SECONDS, ease = "out",
        step = function(v) frame:SetAlpha(math.max(0, v)) end,
        done = function()
            frame.omtClosing = nil
            local rest = frame.omtRest
            if rest then
                frame.omtRest = nil
                frame:ClearAllPoints()
                frame:SetPoint(rest[1], rest[2], rest[3], rest[4], rest[5])
            end
            frame:Hide()
            frame:SetAlpha(1)
            if done then done() end
        end })
end
