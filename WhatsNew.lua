-- What's new (issue #166, Paula): after an update, the first time you log in, a small card with
-- that release's changelog lines, once per version for the whole account. The lines are built
-- into the addon (WhatsNewData.lua, from CHANGELOG.md by tools/make_whatsnew.lua): no network.
-- They are English, as written in the changelog; the card's own words go through ns.T.
--
-- Never in a fight, over the card, the welcome, or a vendor or trainer window: it waits and
-- tries again (after the fight, when the window closes, and every few seconds), never dropped.
-- Not on a new install: the welcome covers that. Skipped a few versions: the newest, then
-- "and 2 earlier updates", which opens them. Setting whatsNew (Help); Help's "What's new"
-- button opens it any time. (The idea is EasyFind's; this is our own code.)
-- Each line is a box (issue #174): the feature's icon, a short title, one sentence, and "Show
-- me" when it names a setting (ns.SettingFor, Options.lua), which opens the settings there. The
-- icon is the one the changelog line names (issue #188, checked against data/icons.txt), else
-- the setting's, else the pin.

local ADDON, ns = ...
local T = ns.T

local W = {}
ns.WhatsNew = W

local WIDTH = 460
local BODY_TOP = -64      -- where the lines start, under the title
local BODY_MAX = 480      -- the most room the lines take; past it they scroll with the mouse wheel
-- Each line is a box (issue #174, Paula: "I do like the way the visual breaks out the features"):
-- the feature's icon, its title, its sentence, and "Show me" when it names a setting.
local BOX_X, BOX_W = 12, WIDTH - 24
local PAD, ICON_SIZE = 8, 28
local TEXT_X = BOX_X + PAD + ICON_SIZE + 10           -- the title and sentence, after the icon
local TEXT_W = BOX_X + BOX_W - PAD - TEXT_X
local SHOW_W, SHOW_H = 84, 20                          -- "Show me"
local TEXT_W_SHOW = TEXT_W - SHOW_W - 8                -- the words beside it
local TEXT_W_MORE = WIDTH - 16 - 18
local RETRY = 5           -- seconds between tries while it waits

---------------------------------------------------------------------------
-- Versions
---------------------------------------------------------------------------
local function Parts(v)
    if type(v) ~= "string" then return nil end
    local a, b, c = v:match("^v?(%d+)%.(%d+)%.(%d+)")
    if not a then return nil end
    return { tonumber(a), tonumber(b), tonumber(c) }
end

-- 1 when a is newer than b, -1 when older, 0 when the same (nil when either isn't a version)
function W.Compare(a, b)
    local pa, pb = Parts(a), Parts(b)
    if not (pa and pb) then return nil end
    for i = 1, 3 do
        if pa[i] ~= pb[i] then return pa[i] > pb[i] and 1 or -1 end
    end
    return 0
end

-- The version that is loaded, from the TOC (guarded: the game has moved this call before)
function W.CurrentVersion()
    local get = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
    if type(get) ~= "function" then return nil end
    local ok, v = pcall(get, ADDON, "Version")
    if ok and Parts(v) then return v end
    return nil
end

-- The releases after `since` up to `now`, newest first, from the built-in data
local function Between(since, now)
    local out = {}
    for _, rel in ipairs(ns.WHATS_NEW or {}) do
        if (W.Compare(rel.version, now) or 1) <= 0 and (since == nil or (W.Compare(rel.version, since) or -1) > 0) then
            out[#out + 1] = rel
        end
    end
    return out
end

---------------------------------------------------------------------------
-- The card
---------------------------------------------------------------------------
local frame
ns.MemFrames("What's new card", function() return frame end)   -- (issue #175, /omt mem)
local releases = {}     -- what it shows: the newest first, then the earlier ones
local open = false      -- the earlier ones unfolded
local offset = 1        -- the first item shown, when the lines scroll
local boxes, heads = {}, {}
local shownBoxes = {}   -- (tests: the boxes on the card now, top to bottom)
local shownItems = {}   -- (tests: every item on the card now: kind and version)

local function Box(i)
    local b = boxes[i]
    if b then return b end
    b = {}
    b.bg = frame:CreateTexture(nil, "BACKGROUND")
    b.bg:SetColorTexture(1, 1, 1, 0.06)
    b.icon = frame:CreateTexture(nil, "ARTWORK")
    b.icon:SetSize(ICON_SIZE, ICON_SIZE)
    b.title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    b.title:SetJustifyH("LEFT")
    b.title:SetWordWrap(false)
    b.text = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    b.text:SetJustifyH("LEFT")
    b.text:SetWordWrap(true)
    b.show = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    b.show:SetSize(SHOW_W, SHOW_H)
    b.show:SetScript("OnClick", function()
        ns.Guard("what's new", function()
            local setting = b.setting
            frame:Hide()   -- out of the settings' way
            if setting and ns.OpenSettings then ns.OpenSettings(setting.section) end
        end)
    end)
    boxes[i] = b
    return b
end

-- The setting a line names, for its icon and "Show me" (nil when it names none, or the settings
-- can't say)
local function SettingOf(title, text)
    if type(ns.SettingFor) ~= "function" then return nil end
    local ok, s = pcall(ns.SettingFor, title, text)
    if ok and type(s) == "table" and s.section then return s end
    return nil
end

local function Head(i)
    local h = heads[i]
    if h then return h end
    h = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    h:SetJustifyH("LEFT")
    heads[i] = h
    return h
end

local Layout

local function Build()
    frame = CreateFrame("Frame", "OneMoreThingWhatsNew", UIParent, "BackdropTemplate")
    frame:SetSize(WIDTH, 200)
    frame:SetPoint("CENTER", 0, 80)
    frame:SetFrameStrata("DIALOG")
    frame:SetMovable(true)
    frame:SetClampedToScreen(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", function(self) self:StartMoving() end)
    frame:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
    tinsert(UISpecialFrames, "OneMoreThingWhatsNew")   -- Escape closes it

    frame.accent = frame:CreateTexture(nil, "ARTWORK")
    frame.accent:SetColorTexture(0.85, 0.68, 0.25, 0.9)
    frame.accent:SetPoint("TOPLEFT", 1, -1)
    frame.accent:SetPoint("TOPRIGHT", -1, -1)
    frame.accent:SetHeight(2)
    ns.ApplyStyle(frame, 0.96)   -- (Core.lua: modern or Forever look)

    local icon = frame:CreateTexture(nil, "ARTWORK")
    icon:SetSize(32, 32)
    icon:SetPoint("TOPLEFT", 14, -14)
    icon:SetTexture(ns.ICON)

    frame.title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    frame.title:SetPoint("TOPLEFT", icon, "TOPRIGHT", 10, -1)
    frame.title:SetWidth(WIDTH - 56 - 40)
    frame.title:SetJustifyH("LEFT")
    frame.title:SetWordWrap(false)

    frame.sub = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    frame.sub:SetPoint("TOPLEFT", frame.title, "BOTTOMLEFT", 0, -4)
    frame.sub:SetJustifyH("LEFT")

    frame.close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
    frame.close:SetSize(32, 32)
    frame.close:SetPoint("TOPRIGHT", -3, -3)
    frame.close:SetScript("OnClick", function() frame:Hide() end)

    frame.gotIt = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    frame.gotIt:SetSize(100, 22)
    frame.gotIt:SetPoint("BOTTOMRIGHT", -12, 12)
    frame.gotIt:SetScript("OnClick", function() frame:Hide() end)

    frame.hint = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    frame.hint:SetPoint("BOTTOMLEFT", 16, 18)
    frame.hint:SetJustifyH("LEFT")

    -- "+ and 2 earlier updates": click to open them, again to fold them
    frame.more = CreateFrame("Button", nil, frame)
    frame.more:SetSize(TEXT_W_MORE, 20)
    frame.more.text = frame.more:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    frame.more.text:SetPoint("LEFT", 0, 0)
    frame.more.text:SetJustifyH("LEFT")
    frame.more:SetScript("OnClick", function()
        open = not open
        offset = 1
        Layout()
        if ns.Gamepad then ns.Gamepad.Rescan() end
    end)

    -- a long list scrolls, a line at a time, at a steady height
    if frame.EnableMouseWheel then frame:EnableMouseWheel(true) end
    frame:SetScript("OnMouseWheel", function(_, delta)
        offset = offset - (delta > 0 and 1 or -1)
        Layout()
    end)

    -- With the game's Gamepad UI on, the controller can reach its buttons (like the welcome)
    if ns.Gamepad then ns.Gamepad.Attach(frame, true) end
end

-- Every item the card holds, top to bottom: the newest release's lines, the "earlier" button,
-- and when it's open, each earlier release's version and lines
local function Items()
    local items = {}
    local newest = releases[1]
    for _, line in ipairs(newest.lines) do items[#items + 1] = { kind = "box", line = line, version = newest.version } end
    local earlier = #releases - 1
    if earlier > 0 then
        items[#items + 1] = { kind = "more", count = earlier }
        if open then
            for i = 2, #releases do
                items[#items + 1] = { kind = "head", text = T("Version %s", releases[i].version), version = releases[i].version }
                for _, line in ipairs(releases[i].lines) do items[#items + 1] = { kind = "box", line = line, version = releases[i].version } end
            end
        end
    end
    return items
end

function Layout()
    if not (frame and releases[1]) then return end
    frame.title:SetText(T("What's new in One More Thing"))
    frame.sub:SetText(T("Version %s", releases[1].version))
    frame.gotIt:SetText(T("Got it"))
    for _, b in ipairs(boxes) do b.bg:Hide(); b.icon:Hide(); b.title:Hide(); b.text:Hide(); b.show:Hide() end
    for _, h in ipairs(heads) do h:Hide() end
    frame.more:Hide()
    shownBoxes, shownItems = {}, {}

    -- how tall each item is, with the room above it
    local items = Items()
    local nBox, nHead = 0, 0
    for _, it in ipairs(items) do
        if it.kind == "box" then
            nBox = nBox + 1
            local b = Box(nBox)
            it.box = b
            -- a line from v0.10.34 on is a title and a sentence; older ones are one long line
            local title = type(it.line) == "table" and it.line.title or nil
            local text = type(it.line) == "table" and it.line.text or tostring(it.line)
            b.setting = SettingOf(title, text)
            -- the icon the line names (issue #188), else its setting's, else the pin
            local named = type(it.line) == "table" and type(it.line.icon) == "string" and it.line.icon ~= "" and it.line.icon or nil
            b.icon:SetTexture(named or b.setting and b.setting.icon or ns.ICON)
            b.title:SetText(title or "")
            b.show:SetText(T("Show me"))
            local w = b.setting and TEXT_W_SHOW or TEXT_W
            b.title:SetWidth(w)
            b.text:SetWidth(w)
            b.text:SetText(text)
            local th = title and (b.title:GetStringHeight() + 3) or 0
            b.titleH = th
            local inner = math.max(ICON_SIZE, th + math.max(12, b.text:GetStringHeight()), b.setting and SHOW_H or 0)
            it.h, it.gap = inner + 2 * PAD, 6
        elseif it.kind == "head" then
            nHead = nHead + 1
            it.fs = Head(nHead)
            it.fs:SetText(it.text)
            it.h, it.gap = 14, 10
        else
            frame.more.text:SetText(((open and "- ") or "+ ")
                .. (it.count == 1 and T("and 1 earlier update") or T("and %d earlier updates", it.count)))
            it.h, it.gap = 20, 6
        end
    end
    local total = 0
    for i, it in ipairs(items) do total = total + it.h + (i > 1 and it.gap or 0) end
    -- scrolling: the furthest it goes shows the last item at the bottom
    local scrolls = total > BODY_MAX
    local last = 1
    if scrolls then
        local room = 0
        for i = #items, 1, -1 do
            room = room + items[i].h + (i < #items and items[i + 1].gap or 0)
            if room > BODY_MAX then last = i + 1; break end
        end
    end
    offset = math.max(1, math.min(offset, last))

    local y, used = BODY_TOP, 0
    for i = offset, #items do
        local it = items[i]
        local gap = (i > offset) and it.gap or 0
        if used + gap + it.h > BODY_MAX then break end
        -- a version's heading never shows without a line under it (the picture review, Dec 31)
        local nxt = items[i + 1]
        if it.kind == "head" and not (nxt and used + gap + it.h + nxt.gap + nxt.h <= BODY_MAX) then break end
        y, used = y - gap, used + gap
        if it.kind == "box" then
            local b = it.box
            b.bg:ClearAllPoints()
            b.bg:SetPoint("TOPLEFT", BOX_X, y)
            b.bg:SetSize(BOX_W, it.h)
            b.bg:Show()
            b.icon:ClearAllPoints()
            b.icon:SetPoint("TOPLEFT", BOX_X + PAD, y - PAD)
            b.icon:Show()
            if b.titleH > 0 then
                b.title:ClearAllPoints()
                b.title:SetPoint("TOPLEFT", TEXT_X, y - PAD)
                b.title:Show()
            end
            b.text:ClearAllPoints()
            b.text:SetPoint("TOPLEFT", TEXT_X, y - PAD - b.titleH)
            b.text:Show()
            if b.setting then
                b.show:ClearAllPoints()
                b.show:SetPoint("TOPLEFT", BOX_X + BOX_W - PAD - SHOW_W, y - math.floor((it.h - SHOW_H) / 2))
                b.show:Show()
            end
            shownBoxes[#shownBoxes + 1] = b
        elseif it.kind == "head" then
            it.fs:ClearAllPoints()
            it.fs:SetPoint("TOPLEFT", 16, y)
            it.fs:Show()
        else
            frame.more:ClearAllPoints()
            frame.more:SetPoint("TOPLEFT", 16, y)
            frame.more:Show()
        end
        y, used = y - it.h, used + it.h
        shownItems[#shownItems + 1] = { kind = it.kind, version = it.version }
    end
    -- the card's own "Version 0.10.34" only over that version's lines; scrolled past them, it
    -- says these are earlier updates
    local newestShown = false
    for _, s in ipairs(shownItems) do if s.kind == "box" and s.version == releases[1].version then newestShown = true end end
    frame.sub:SetText(newestShown and T("Version %s", releases[1].version) or T("Earlier updates"))
    frame.hint:SetText(T("Scroll for more"))
    frame.hint:SetShown(scrolls and offset < last)
    local body = scrolls and BODY_MAX or used
    frame:SetHeight(-BODY_TOP + body + 14 + 22 + 12)
end

local function Show(list)
    if not frame then Build() end
    releases, open, offset = list, false, 1
    frame:Show()
    Layout()
end

---------------------------------------------------------------------------
-- When it shows
---------------------------------------------------------------------------
local pending          -- releases waiting for a calm moment
local shown = {}       -- (what's on it now, to bring back after a fight)
local atVendor, atTrainer = false, false
local waiting = false

-- Something else has the player's attention: a fight, the card, the welcome, a vendor or trainer
function W.Busy()
    if InCombatLockdown and InCombatLockdown() then return "combat" end
    if atVendor then return "vendor" end
    if atTrainer then return "trainer" end
    if ns.CardShown and ns.CardShown() then return "card" end
    if ns.WelcomeShown and ns.WelcomeShown() then return "welcome" end
    return nil
end

local TryShow
local function Later()
    if waiting or not pending then return end
    waiting = true
    C_Timer.After(RETRY, function() waiting = false; ns.Guard("what's new", TryShow) end)
end

function TryShow()
    if not pending then return end
    if W.Busy() then Later(); return end
    local list = pending
    pending = nil
    shown = list
    Show(list)
    -- seen once it shows: logging out before a calm moment keeps it for the next login
    if ns.db then ns.db.whatsNewSeen = W.CurrentVersion() or ns.db.whatsNewSeen end
end

-- At login: anything new since the last version this account saw?
function W.Consider()
    local db = ns.db
    if not db then return end
    local now = W.CurrentVersion()
    if not now then return end
    if not db.onboarded then db.whatsNewSeen = now; return end   -- a new install: the welcome covers it
    local seen = db.whatsNewSeen
    if seen and (W.Compare(now, seen) or 0) <= 0 then return end
    -- turned off: this version counts as seen, so turning it on later brings no old notes
    if not db.whatsNew then db.whatsNewSeen = now; return end
    local list = Between(seen, now)
    if seen == nil then list = { list[1] } end   -- (saved before What's new: this release alone)
    if #list == 0 then db.whatsNewSeen = now; return end
    pending = list
    TryShow()
end

-- Help's "What's new" button: this version's notes, and the earlier ones folded, any time
function W.Open()
    local now = W.CurrentVersion()
    local list = Between(nil, now or (ns.WHATS_NEW and ns.WHATS_NEW[1] and ns.WHATS_NEW[1].version))
    if #list == 0 then list = ns.WHATS_NEW or {} end
    if #list == 0 then return end
    pending = nil
    if not frame then Build() end
    if ns.Gamepad then ns.Gamepad.WantFocus(frame) end   -- you asked for it: the controller goes in
    shown = list
    Show(list)
end

local events = CreateFrame("Frame")
ns.MemFrames("others", function() return events end)
W.frame = events
for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED",
    "MERCHANT_SHOW", "MERCHANT_CLOSED", "TRAINER_SHOW", "TRAINER_CLOSED" }) do
    pcall(events.RegisterEvent, events, e)
end
events:SetScript("OnEvent", function(_, event)
    ns.Guard("what's new", function()
        if event == "PLAYER_ENTERING_WORLD" then
            -- after the welcome (3 seconds) and the first card check have had their moment
            C_Timer.After(6, function() ns.Guard("what's new", W.Consider) end)
        elseif event == "PLAYER_REGEN_DISABLED" then
            -- a fight: out of the way, and back after it
            if frame and frame:IsShown() then
                frame:Hide()
                pending = pending or shown
                Later()
            end
        elseif event == "MERCHANT_SHOW" then atVendor = true
        elseif event == "TRAINER_SHOW" then atTrainer = true
        else
            if event == "MERCHANT_CLOSED" then atVendor = false end
            if event == "TRAINER_CLOSED" then atTrainer = false end
            if pending then C_Timer.After(1, function() ns.Guard("what's new", TryShow) end) end
        end
    end)
end)

function W._Frame() return frame end   -- (tests)
function W._Boxes() return shownBoxes end
function W._Shown() return shownItems end
function W._Releases() return releases end
