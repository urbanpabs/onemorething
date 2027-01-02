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

---------------------------------------------------------------------------
-- The tokens (design v1, Paula, Jan 2): every color and size a window uses, mirroring
-- docs/design-system/tokens.json (the ISSUE 223 V1 test fails when the two differ). Windows
-- ask for a token by name (Skin.Color, Skin.Size, Skin.Font), never write a number or a hex
-- color of their own. Two themes: Forever (the game's gold dialog edge, warm dark brown), the
-- default, and Modern (flatter, cooler). Never "Classic": that is another game.
---------------------------------------------------------------------------
-- tokens:begin (the only hex colors in a window file: the ISSUE 223 V1 test skips this block)
Skin.TOKENS = {
    version = 1,
    themes = { "forever", "modern" },
    color = {
        ["ground"] = { forever = "#140d08", modern = "#0c1119" },
        ["panel"] = { forever = "#1f150d", modern = "#131b28" },
        ["panel-raised"] = { forever = "#2b1d11", modern = "#1a2537" },
        ["panel-lit"] = { forever = "#5a3410", modern = "#1d3a5e" },
        ["line"] = { forever = "#5a3f22", modern = "#2a3a54" },
        ["frame"] = { forever = "#c9a24a", modern = "#6f8fb8" },
        ["gold"] = { forever = "#ffd100", modern = "#ffd100" },
        ["ink"] = { forever = "#f2e8d5", modern = "#e8eef7" },
        ["muted"] = { forever = "#b3a285", modern = "#93a3ba" },
        ["accent"] = { forever = "#f0a020", modern = "#4c9bff" },
        ["accent-ink"] = { forever = "#1a0f05", modern = "#05121f" },
        ["glow"] = { forever = "#ffb347", modern = "#5cc8ff" },
        ["skill-orange"] = { forever = "#ff8040", modern = "#ff8040" },
        ["skill-yellow"] = { forever = "#ffff00", modern = "#ffff00" },
        ["skill-green"] = { forever = "#40bf40", modern = "#40bf40" },
        ["skill-gray"] = { forever = "#808080", modern = "#808080" },
        ["good"] = { forever = "#5fe3a1", modern = "#5fe3a1" },
        ["bad"] = { forever = "#ff6b6b", modern = "#ff6b6b" },
        ["q-uncommon"] = { forever = "#1eff00", modern = "#1eff00" },
        ["q-rare"] = { forever = "#0070dd", modern = "#3d8bff" },
        ["q-epic"] = { forever = "#a335ee", modern = "#b46cff" },
    },
    size = {
        ["space-1"] = 4, ["space-2"] = 8, ["space-3"] = 12, ["space-4"] = 16,
        ["row-height"] = 44, ["control-height"] = 28,
        ["radius-sm"] = 3, ["radius-md"] = 6, ["radius-lg"] = 10,
    },
    font = {   -- { size, line height, family } (body: the game's Friz Quadrata; numbers: its number font)
        ["window-title"] = { 22, 26, "body" }, ["section"] = { 16, 20, "body" }, ["name"] = { 15, 18, "body" },
        ["meta"] = { 12, 15, "body" }, ["help"] = { 12, 16, "body" },
        ["hero"] = { 44, 44, "numbers" }, ["count"] = { 13, 16, "numbers" },
    },
}
-- tokens:end
Skin.THEMES = { forever = true, modern = true }
-- The files built from the tokens: each window's v1 build adds itself, and from then on the
-- ISSUE 223 V1 test fails on a hex color it writes of its own (design v1, rule 2)
Skin.BUILT = { "Skin.lua" }
Skin.DEFAULT_THEME = "forever"

-- The theme our windows wear: the "theme" setting, Forever when it's unset or unknown
function Skin.Theme()
    local t = ns.db and ns.db.theme
    if Skin.THEMES[t] then return t end
    return Skin.DEFAULT_THEME
end

-- A "#rrggbb" hex color -> r, g, b from 0 to 1 (nil for anything else)
local function FromHex(hex)
    local r, g, b = tostring(hex or ""):match("^#(%x%x)(%x%x)(%x%x)$")
    if not r then return nil end
    return tonumber(r, 16) / 255, tonumber(g, 16) / 255, tonumber(b, 16) / 255
end
Skin.FromHex = FromHex

-- A color token in the current theme (or the one given): r, g, b, a. An unknown name is a
-- bug, and draws a loud magenta so a picture shows it (the test names it).
function Skin.Color(name, alpha, theme)
    local token = Skin.TOKENS.color[name]
    local r, g, b = FromHex(token and token[theme or Skin.Theme()])
    if not r then return 1, 0, 1, 1 end
    return r, g, b, alpha or 1
end
-- The same as a table { r, g, b, a }, for textures and gradients
function Skin.RGBA(name, alpha, theme)
    local r, g, b, a = Skin.Color(name, alpha, theme)
    return { r, g, b, a }
end
-- The same for text: the color code, the words, and "|r"
function Skin.Hex(name, theme)
    local token = Skin.TOKENS.color[name]
    local hex = token and token[theme or Skin.Theme()]
    return hex and hex:sub(2) or "ff00ff"
end
function Skin.Paint(name, words) return "|cff" .. Skin.Hex(name) .. tostring(words or "") .. "|r" end
-- A size token in pixels
function Skin.Size(name) return Skin.TOKENS.size[name] or 0 end
-- A text style: size, line height, and the game font object it starts from
function Skin.Font(name)
    local f = Skin.TOKENS.font[name] or Skin.TOKENS.font.meta
    return f[1], f[2], (f[3] == "numbers") and "NumberFontNormal" or "GameFontNormal"
end

-- The older palette names (the panels and glow below), read from the tokens in the current theme
Skin.PALETTE = {}
local PALETTE_TOKENS = {
    bgTop = { "panel", 0.96 }, bgBottom = { "ground", 0.97 },
    cardTop = { "panel-raised", 0.94 }, cardBottom = { "panel", 0.94 },
    line = { "line", 1 }, accent = { "accent", 1 }, text = { "ink", 1 }, muted = { "muted", 1 },
    good = { "good", 1 }, gold = { "gold", 1 }, frame = { "frame", 1 }, lit = { "panel-lit", 1 }, glow = { "glow", 1 },
}
function Skin.UseTheme(theme)
    for key, t in pairs(PALETTE_TOKENS) do
        local c = Skin.PALETTE[key] or {}
        c[1], c[2], c[3], c[4] = Skin.Color(t[1], t[2], theme)
        Skin.PALETTE[key] = c
    end
end
Skin.UseTheme(Skin.DEFAULT_THEME)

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
-- backdrop in the Forever theme (ns.ApplyStyle decides, then calls Skin.Restyle).
-- frame is made with BackdropTemplate.
function Skin.Window(frame, radius, alpha)
    Skin.Panel(frame, radius or 10)
    ns.ApplyStyle(frame, alpha or 0.96)
end
function Skin.Restyle(frame)
    if not (frame and frame.omtSkin) then return end
    local modern = frame.omtStyle ~= "forever"
    Skin.UseTheme(Skin.Theme())
    local skin = frame.omtSkin
    if skin.fill then Paint(skin.fill, skin.top, skin.bottom) end   -- (the palette's tables now hold this theme)
    if skin.edge then for _, t in ipairs(skin.edge) do Flat(t, skin.edgeColor or Skin.PALETTE.line) end end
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

---------------------------------------------------------------------------
-- Design v1 components (docs/design-system/README.md, "Components"). Each one takes its colors
-- and sizes from the tokens, and repaints itself when the theme changes (Skin.RestyleAll).
-- Windows adopt them in their own builds (#214, #212, #213, #224): this is the kit.
---------------------------------------------------------------------------
local themed = setmetatable({}, { __mode = "k" })   -- object -> its repaint
if ns.MemCache then ns.MemCache("skin's themed parts", function() return themed end) end   -- (issue #175, /omt mem)
-- Remembers how to paint obj and paints it now; Skin.RestyleAll paints them all again
function Skin.Themed(obj, paint)
    themed[obj] = paint
    ns.Guard("skin", paint, obj)
    return obj
end
-- The theme changed: the palette, every panel and every component in the new colors
function Skin.RestyleAll()
    Skin.UseTheme(Skin.Theme())
    for obj, paint in pairs(themed) do ns.Guard("skin", paint, obj) end
end

local function Tip(owner, title, line)
    if not (GameTooltip and owner and title) then return end
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    local r, g, b = Skin.Color("gold")
    GameTooltip:SetText(title, r, g, b)
    if line then local ir, ig, ib = Skin.Color("ink"); GameTooltip:AddLine(line, ir, ig, ib, true) end
    GameTooltip:Show()
end
local function Untip() if GameTooltip then GameTooltip:Hide() end end
-- words on hover, and the same words as the thing's name for screen readers
local function Name(frame, title, line)
    frame.omtName = title
    if frame.SetScript then
        frame:SetScript("OnEnter", function(self) Tip(self, self.omtName, self.omtTip) end)
        frame:SetScript("OnLeave", Untip)
    end
    frame.omtTip = line
end
Skin.Name = Name

-- Words in a text style (window-title, section, name, meta, help, hero, count) and a color token
function Skin.Text(parent, style, token, layer)
    local _, _, object = Skin.Font(style)
    local fs = parent:CreateFontString(nil, layer or "OVERLAY", object)
    fs.omtTextStyle, fs.omtToken = style, token or "ink"
    local size = Skin.Font(style)
    if fs.GetFont and fs.SetFont then
        local ok, path, _, flags = pcall(fs.GetFont, fs)
        if ok and path then pcall(fs.SetFont, fs, path, size, flags) end
    end
    return Skin.Themed(fs, function(s) s:SetTextColor(Skin.Color(s.omtToken)) end)
end

-- A flat piece of color on frame, in a token (the lit tab, a stripe, a bar)
function Skin.Fill(frame, token, alpha, layer)
    local t = frame:CreateTexture(nil, layer or "BACKGROUND")
    t:SetTexture("Interface\\Buttons\\WHITE8x8")
    t.omtToken, t.omtAlpha, t.omtTinted = token, alpha, true
    return Skin.Themed(t, function(s) s:SetVertexColor(Skin.Color(s.omtToken, s.omtAlpha)) end)
end

-- A rounded panel in tokens: top and bottom colors, and a line (false for none)
function Skin.Box(frame, radius, topToken, bottomToken, lineToken)
    local skin = Skin.Panel(frame, Skin.Size(radius or "radius-md"), Skin.RGBA(topToken or "panel-raised"),
        Skin.RGBA(bottomToken or topToken or "panel"), lineToken ~= false and Skin.RGBA(lineToken or "line") or false)
    skin.tokens = { radius or "radius-md", topToken or "panel-raised", bottomToken or topToken or "panel", lineToken }
    return Skin.Themed(frame, function(f)
        local t = f.omtSkin.tokens
        Skin.Panel(f, Skin.Size(t[1]), Skin.RGBA(t[2]), Skin.RGBA(t[3]), t[4] ~= false and Skin.RGBA(t[4] or "line") or false)
    end)
end

-- The header of every window: the icon disc, the title in gold, the version in muted, and the
-- close button. Returns { disc, icon, title, version, close }.
function Skin.Header(frame, title, version, icon)
    local pad = Skin.Size("space-4")
    local h = {}
    h.disc = CreateFrame("Frame", nil, frame)
    h.disc:SetSize(Skin.Size("control-height"), Skin.Size("control-height"))
    h.disc:SetPoint("TOPLEFT", frame, "TOPLEFT", pad, -pad)
    Skin.Box(h.disc, "radius-lg", "panel-lit", "panel", "frame")
    h.icon = h.disc:CreateTexture(nil, "ARTWORK")
    h.icon:SetPoint("TOPLEFT", 4, -4); h.icon:SetPoint("BOTTOMRIGHT", -4, 4)
    h.icon:SetTexture(icon or "Interface\\AddOns\\OneMoreThing\\Media\\Icon")
    h.title = Skin.Text(frame, "window-title", "gold")
    h.title:SetPoint("LEFT", h.disc, "RIGHT", Skin.Size("space-2"), 0)
    h.title:SetText(title or "")
    h.version = Skin.Text(frame, "meta", "muted")
    h.version:SetPoint("BOTTOMLEFT", h.title, "BOTTOMRIGHT", Skin.Size("space-2"), 1)
    h.version:SetText(version or "")
    h.close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
    h.close:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -Skin.Size("space-1"), -Skin.Size("space-1"))
    Name(h.close, CLOSE or "Close")
    return h
end

-- An icon tab: the icon, lit (panel-lit, and the glow with Effects on) when it's the open one,
-- its name on hover and for screen readers. tab:SetLit(on). onClick(tab) when clicked.
function Skin.Tab(parent, icon, name, onClick)
    local size = Skin.Size("row-height") - Skin.Size("space-2")
    local tab = CreateFrame("Button", nil, parent)
    tab:SetSize(size, size)
    Skin.Box(tab, "radius-sm", "panel-raised", "panel", "line")
    tab.glow = Skin.Glow(tab, Skin.PALETTE.glow, 8)
    tab.icon = tab:CreateTexture(nil, "ARTWORK")
    tab.icon:SetPoint("TOPLEFT", 5, -5); tab.icon:SetPoint("BOTTOMRIGHT", -5, 5)
    tab.icon:SetTexture(icon)
    Name(tab, name)
    function tab.SetLit(self, on)
        self.lit = on and true or false
        local t = self.omtSkin.tokens
        t[2], t[3], t[4] = on and "panel-lit" or "panel-raised", "panel", on and "frame" or "line"
        themed[self](self)
        self.icon:SetVertexColor(1, 1, 1, on and 1 or 0.75)
        self.glow:SetShown(on)
    end
    if onClick then tab:SetScript("OnClick", function(self) ns.Guard("skin", onClick, self) end) end
    tab:SetLit(false)
    return tab
end

-- A button that says what it does. primary: the window's one primary action, in accent.
function Skin.Button(parent, words, primary, onClick)
    local b = CreateFrame("Button", nil, parent)
    b:SetHeight(Skin.Size("control-height"))
    Skin.Box(b, "radius-sm", primary and "accent" or "panel-raised", primary and "accent" or "panel", primary and false or "line")
    b.label = Skin.Text(b, "name", primary and "accent-ink" or "ink")
    b.label:SetPoint("CENTER")
    -- b:SetLabel(words): new words, and the button widens to fit them (a long translation too)
    function b.SetLabel(self, text)
        self.label:SetText(text or "")
        local w = (self.label.GetStringWidth and self.label:GetStringWidth()) or 0
        self:SetWidth(math.max(Skin.Size("row-height") * 2, w + Skin.Size("space-3") * 2))
        self.omtName = text
    end
    b:SetLabel(words)
    b:SetScript("OnShow", function(self) self:SetLabel(self.label:GetText()) end)   -- (measured again once drawn)
    b.primary = primary and true or false
    Name(b, words)
    if onClick then b:SetScript("OnClick", function(self) ns.Guard("skin", onClick, self) end) end
    return b
end

-- A panel's section header: the name in gold, a count on the right ("0 / 16"), then the fold.
-- section:SetCount(text), section:SetFolded(on); onFold(section, folded) when the fold is clicked.
function Skin.Section(parent, name, count, onFold)
    local s = CreateFrame("Button", nil, parent)
    s:SetHeight(Skin.Size("control-height"))
    s.name = Skin.Text(s, "section", "gold")
    s.name:SetPoint("LEFT", 0, 0)
    s.name:SetText(name or "")
    s.fold = Skin.Text(s, "section", "muted")
    s.fold:SetPoint("RIGHT", 0, 0)
    s.count = Skin.Text(s, "count", "muted")
    s.count:SetPoint("RIGHT", s.fold, "LEFT", -Skin.Size("space-2"), 0)
    function s.SetCount(self, text) self.count:SetText(text or "") end
    function s.SetFolded(self, on) self.folded = on and true or false; self.fold:SetText(on and "+" or "-") end
    s:SetCount(count)
    s:SetFolded(false)
    Name(s, name)
    s:SetScript("OnClick", function(self)
        self:SetFolded(not self.folded)
        if onFold then ns.Guard("skin", onFold, self, self.folded) end
    end)
    return s
end

-- The one help line at the bottom of a panel, in muted
function Skin.Help(parent, words)
    local fs = Skin.Text(parent, "help", "muted")
    fs:SetJustifyH("LEFT")
    fs:SetText(words or "")
    return fs
end

-- A category medallion: a group on the card is an icon with its count beside it, the word on
-- hover and for screen readers. medallion:SetCount(n).
function Skin.Medallion(parent, icon, count, word)
    local size = Skin.Size("control-height")
    local m = CreateFrame("Frame", nil, parent)
    m:SetSize(size, size)
    Skin.Box(m, "radius-lg", "panel-lit", "panel", "frame")
    m.icon = m:CreateTexture(nil, "ARTWORK")
    m.icon:SetPoint("TOPLEFT", 4, -4); m.icon:SetPoint("BOTTOMRIGHT", -4, 4)
    m.icon:SetTexture(icon)
    m.count = Skin.Text(m, "count", "ink")
    m.count:SetPoint("LEFT", m, "RIGHT", Skin.Size("space-1"), 0)
    function m.SetCount(self, n) self.count:SetText(n and tostring(n) or "") end
    m:SetCount(count)
    if m.EnableMouse then m:EnableMouse(true) end
    Name(m, word)
    return m
end

---------------------------------------------------------------------------
-- Danger skulls (Paula, Jan 2: "better to err on side of caution we don't want folks mad they
-- got killed going for loot"). A mob drop's level against yours; a range counts its top; no
-- level known, no skulls, never a guess.
---------------------------------------------------------------------------
-- The top of a level: 12, "12", "10-12", { 10, 12 } or { min = 10, max = 12 } (nil if unknown)
local function TopLevel(level)
    if type(level) == "number" then return level > 0 and level or nil end
    if type(level) == "string" then
        local top = nil
        for n in level:gmatch("%d+") do top = math.max(top or 0, tonumber(n)) end
        return (top and top > 0) and top or nil
    end
    if type(level) == "table" then
        local top = nil
        for _, v in pairs(level) do
            local n = TopLevel(v)
            if n then top = math.max(top or 0, n) end
        end
        return top
    end
    return nil
end
Skin.TopLevel = TopLevel

Skin.SKULL_WORDS = {
    "Near your level: take care",
    "Above you: be careful",
    "Well above you: bring a friend",
}
-- How many skulls, their color token, and the words: 0 (and nils) when either level is unknown
-- or the mob is 3 or more below you; 1 gold within 2 levels; 2 gold at 3 or 4 above; 3 red
-- at 5 or more above.
function Skin.Skulls(mobLevel, myLevel)
    local top, mine = TopLevel(mobLevel), TopLevel(myLevel)
    if not (top and mine) then return 0 end
    local diff = top - mine
    local n = (diff <= -3 and 0) or (diff <= 2 and 1) or (diff <= 4 and 2) or 3
    if n == 0 then return 0 end
    return n, (n == 3) and "bad" or "gold", ns.T(Skin.SKULL_WORDS[n])
end

Skin.SKULL = "Interface\\TargetingFrame\\UI-TargetingFrame-Skull"
-- Up to three skulls in a row, for a drop's row: skulls:SetLevels(mobLevel, myLevel). Shows
-- nothing (and takes no room) when Skin.Skulls says 0.
function Skin.SkullIcons(parent)
    local size = Skin.Size("space-3") + Skin.Size("space-1")
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(size, size)
    f.icons = {}
    for i = 1, 3 do
        local t = f:CreateTexture(nil, "ARTWORK")
        t:SetTexture(Skin.SKULL)
        t.omtTinted = true   -- (the game's skull, in gold or red)
        t:SetSize(size, size)
        t:SetPoint("LEFT", f, "LEFT", (i - 1) * (size - 2), 0)
        t:Hide()
        f.icons[i] = t
    end
    function f.SetLevels(self, mobLevel, myLevel)
        local n, token, words = Skin.Skulls(mobLevel, myLevel)
        self.n, self.token = n, token
        for i, t in ipairs(self.icons) do
            if i <= n then t:SetVertexColor(Skin.Color(token)); t:Show() else t:Hide() end
        end
        self:SetWidth(n > 0 and (n * (size - 2) + 2) or 1)
        self.omtName, self.omtTip = words, nil
        if n > 0 then self:Show() else self:Hide() end
        return n
    end
    Skin.Themed(f, function(self) if self.n and self.n > 0 then self:SetLevels(self.mob, self.mine) end end)
    local set = f.SetLevels
    function f.SetLevels(self, mobLevel, myLevel) self.mob, self.mine = mobLevel, myLevel; return set(self, mobLevel, myLevel) end
    if f.EnableMouse then f:EnableMouse(true) end
    Name(f, nil)
    f:SetLevels(nil, nil)
    return f
end
