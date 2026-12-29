-- Calm (issue #137): how calm the card is in real play, counted on the player's own computer.
-- Per character, over the last 7 days: how often the card popped up on its own, how often it
-- was closed within 2 seconds of that, and how often a row was clicked. The numbers live in
-- saved variables and show only in the bug report (/omt bug), under "Calm". Nothing here ever
-- leaves the computer. Setting calmCount (Interface) turns counting off, and forgets the counts.
local _, ns = ...

local Calm = {}
ns.Calm = Calm
Calm.DAYS = 7      -- the rolling window, in days
Calm.QUICK = 2     -- closed this many seconds or less after popping up: a quick close

local poppedAt     -- when the card last popped up on its own (GetTime), until it's closed

local function On() return ns.db and ns.db.calmCount ~= false and type(ns.me) == "table" end
local function Now() return (time and time()) or 0 end
local function Clock() return (GetTime and GetTime()) or 0 end
local function Today(now) return math.floor((now or Now()) / 86400) end

-- This character's days, with anything old or broken dropped
local function Days(today)
    local days = ns.me.calm
    if type(days) ~= "table" then days = {}; ns.me.calm = days end
    for day, d in pairs(days) do
        if type(day) ~= "number" or day ~= math.floor(day) or day <= today - Calm.DAYS or day > today or type(d) ~= "table" then
            days[day] = nil
        end
    end
    return days
end

-- Count one: "pop", "quick" or "click"
function Calm.Note(what, now)
    if not On() then return end
    local today = Today(now)
    local days = Days(today)
    local d = days[today] or {}
    days[today] = d
    d[what] = (tonumber(d[what]) or 0) + 1
end

-- Pop-ups, quick closes and row clicks over the last 7 days (zeros when off)
function Calm.Counts(now)
    if not On() then return 0, 0, 0 end
    local pops, quick, clicks = 0, 0, 0
    for _, d in pairs(Days(Today(now))) do
        pops = pops + (tonumber(d.pop) or 0)
        quick = quick + (tonumber(d.quick) or 0)
        clicks = clicks + (tonumber(d.click) or 0)
    end
    return pops, quick, clicks
end

-- The card popped up on its own (ns.Check, on arrival)
function Calm.Popped()
    if not On() then return end
    Calm.Note("pop")
    poppedAt = Clock()
end

-- The card was shown some other way, or again (by hand, the preview, the small reminder):
-- whatever comes next isn't a quick close of a pop-up
function Calm.Shown() poppedAt = nil end

-- The player closed the card (its close button, or Escape)
function Calm.Closed()
    local at = poppedAt
    poppedAt = nil
    if at and Clock() - at <= Calm.QUICK then Calm.Note("quick") end
end

-- A row (or its waypoint button) was clicked
function Calm.Clicked() Calm.Note("click") end

-- Turned off: forget what was counted, on every character
function Calm.SettingChanged()
    if ns.db and ns.db.calmCount == false then
        poppedAt = nil
        for _, char in pairs(ns.db.chars or {}) do if type(char) == "table" then char.calm = nil end end
        if type(ns.me) == "table" then ns.me.calm = nil end
    end
end

-- The bug report's line, or nil when counting is off
function Calm.ReportLine(now)
    if not On() then return nil end
    local pops, quick, clicks = Calm.Counts(now)
    return string.format("Calm (this character, last %d days): %d pop-up%s, %d closed within %d seconds, %d row click%s",
        Calm.DAYS, pops, pops == 1 and "" or "s", quick, Calm.QUICK, clicks, clicks == 1 and "" or "s")
end
