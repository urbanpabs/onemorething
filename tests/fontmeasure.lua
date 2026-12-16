-- Text measured the way the game draws it (issue #42). The fake game's font strings measure
-- their text with the advance widths of the game's own fonts (tests/fontwidths.lua, built by
-- tools/make_fontwidths.py), at the sizes the game's font objects use, and work out where each
-- one sits from its anchors. FontMeasure.CardProblems(card) lists every line of text on the
-- card that runs past its space, past the card's edge, or under a button or another line.
local ROOT = ...
dofile((ROOT or "./") .. "tests/fontwidths.lua")

FontMeasure = {}
local M = FontMeasure

-- The game's font objects (1.60 Classic client, FontStyles): Friz Quadrata for game text,
-- Arial Narrow for numbers and chat
M.FONT_OBJECTS = {
  GameFontNormal = { "FRIZQT__.TTF", 12 }, GameFontHighlight = { "FRIZQT__.TTF", 12 },
  GameFontDisable = { "FRIZQT__.TTF", 12 }, GameFontGreen = { "FRIZQT__.TTF", 12 }, GameFontRed = { "FRIZQT__.TTF", 12 },
  GameFontNormalSmall = { "FRIZQT__.TTF", 10 }, GameFontHighlightSmall = { "FRIZQT__.TTF", 10 },
  GameFontDisableSmall = { "FRIZQT__.TTF", 10 },
  GameFontNormalLarge = { "FRIZQT__.TTF", 16 }, GameFontHighlightLarge = { "FRIZQT__.TTF", 16 },
  GameFontNormalHuge = { "FRIZQT__.TTF", 20 },
  GameTooltipText = { "FRIZQT__.TTF", 12 },
  NumberFontNormal = { "ARIALN.TTF", 14 }, NumberFontNormalSmall = { "ARIALN.TTF", 12 },
  ChatFontNormal = { "ARIALN.TTF", 14 },
}
M.DEFAULT_FONT = "GameFontNormal"
-- Kerning: the tables carry each font's legacy kern pairs, but whether the game applies them
-- isn't known here. Off, so a line is measured at its widest (kerning only ever narrows these).
M.KERN = false

local function Font(fs)
  local f = M.FONT_OBJECTS[fs and rawget(fs, "_font") or M.DEFAULT_FONT] or M.FONT_OBJECTS[M.DEFAULT_FONT]
  return FONT_WIDTHS[f[1]], f[2]
end

-- UTF-8 to code points (Lua 5.1 strings are bytes)
local function Codepoints(s)
  local out, i, n = {}, 1, #s
  while i <= n do
    local c = s:byte(i)
    local cp, len = c, 1
    if c >= 0xF0 then cp, len = c % 0x08, 4
    elseif c >= 0xE0 then cp, len = c % 0x10, 3
    elseif c >= 0xC0 then cp, len = c % 0x20, 2 end
    for k = 1, len - 1 do cp = cp * 64 + ((s:byte(i + k) or 0x80) % 0x40) end
    out[#out + 1] = cp
    i = i + len
  end
  return out
end

-- The text the game draws, as runs: { text = "..." } or { space = width } for an inline texture.
-- Color codes and link wrappers draw nothing; "||" is one bar; |n is a new line.
function M.Runs(text, size)
  local runs, plain, i, s = {}, {}, 1, tostring(text or "")
  local function flush() if #plain > 0 then runs[#runs + 1] = { text = table.concat(plain) }; plain = {} end end
  while i <= #s do
    local ch = s:sub(i, i)
    if ch == "|" then
      local nxt = s:sub(i + 1, i + 1)
      if nxt == "c" then i = i + 10
      elseif nxt == "r" then i = i + 2
      elseif nxt == "|" then plain[#plain + 1] = "|"; i = i + 2
      elseif nxt == "n" then plain[#plain + 1] = "\n"; i = i + 2
      elseif nxt == "T" or nxt == "A" then
        local close = s:find("|" .. (nxt == "T" and "t" or "a"), i + 2, true) or #s
        local spec = s:sub(i + 2, close - 1)
        local parts = {}
        for p in (spec .. ":"):gmatch("([^:]*):") do parts[#parts + 1] = p end
        local h = tonumber(parts[2]) or 0
        local w = tonumber(parts[3]) or 0
        if h == 0 then h = size end
        if w == 0 then w = h end
        flush(); runs[#runs + 1] = { space = w }
        i = close + 2
      elseif nxt == "H" then
        local close = s:find("|h", i + 2, true)   -- |Hdata|h: the data draws nothing
        i = close and close + 2 or #s + 1
      elseif nxt == "h" then i = i + 2
      else plain[#plain + 1] = ch; i = i + 1 end
    else
      local nextBar = s:find("|", i, true) or #s + 1   -- (plain text up to the next code at once)
      plain[#plain + 1] = s:sub(i, nextBar - 1); i = nextBar
    end
  end
  flush()
  return runs
end

-- Width of one line of plain text in a font at a size
local function PlainWidth(font, size, s)
  local w, prev = 0, nil
  local adv, notdef = font.adv, font.notdef
  if not M.KERN and not s:find("[\128-\255]") then
    for i = 1, #s do w = w + (adv[s:byte(i)] or notdef) end   -- (plain ASCII: a byte is a character)
    return w * size / font.unitsPerEm
  end
  for _, cp in ipairs(Codepoints(s)) do
    w = w + (adv[cp] or notdef)
    if M.KERN and prev and font.kern[prev] then w = w + (font.kern[prev][cp] or 0) end
    prev = cp
  end
  return w * size / font.unitsPerEm
end

-- The text as lines, each a list of runs (split at new lines)
local function Lines(text, size)
  local lines, cur = {}, {}
  for _, run in ipairs(M.Runs(text, size)) do
    if run.text and run.text:find("\n", 1, true) then
      local pieces = {}
      for p in (run.text .. "\n"):gmatch("(.-)\n") do pieces[#pieces + 1] = p end
      for k, p in ipairs(pieces) do
        if p ~= "" then cur[#cur + 1] = { text = p } end
        if k < #pieces then lines[#lines + 1] = cur; cur = {} end
      end
    else
      cur[#cur + 1] = run
    end
  end
  lines[#lines + 1] = cur
  return lines
end

local function RunsWidth(font, size, runs)
  local w = 0
  for _, run in ipairs(runs) do w = w + (run.space or PlainWidth(font, size, run.text)) end
  return w
end

-- How wide a string draws on one line (its widest line), as GetStringWidth/GetUnboundedStringWidth
local widthCache = {}
function M.Width(fs, text)
  local font, size = Font(fs)
  text = tostring((text == nil and rawget(fs, "_text") or text) or "")
  local key = (fs and rawget(fs, "_font") or "") .. "\0" .. text
  local cached = widthCache[key]
  if cached then return cached end
  local widest = 0
  for _, line in ipairs(Lines(text, size)) do widest = math.max(widest, RunsWidth(font, size, line)) end
  widthCache[key] = widest
  return widest
end

-- Word wrap like the game: break at spaces; a word wider than the line stays whole and runs
-- over (the game doesn't break words unless told to). Returns the line count and the widest word.
local wrapCache = {}
function M.Wrap(fs, width, text)
  text = tostring((text == nil and rawget(fs, "_text") or text) or "")
  local key = (rawget(fs, "_font") or "") .. "\0" .. width .. "\0" .. text
  local hit = wrapCache[key]
  if hit then return hit[1], hit[2] end
  local count, widest = M.WrapNow(fs, width, text)
  wrapCache[key] = { count, widest }
  return count, widest
end
function M.WrapNow(fs, width, text)
  local font, size = Font(fs)
  local count, widestWord = 0, 0
  for _, line in ipairs(Lines(text == nil and rawget(fs, "_text") or text, size)) do
    -- words: plain text split at spaces; a texture is part of the word it touches
    local words, cur = {}, 0
    local spaceW = PlainWidth(font, size, " ")
    for _, run in ipairs(line) do
      if run.space then cur = cur + run.space
      else
        local t = run.text
        local first = true
        for piece, sp in (t):gmatch("([^ ]*)( *)") do
          if not first or piece ~= "" or sp ~= "" then
            cur = cur + PlainWidth(font, size, piece)
            if sp ~= "" then words[#words + 1] = { w = cur, gap = #sp * spaceW }; cur = 0 end
          end
          first = false
        end
      end
    end
    if cur > 0 or #words == 0 then words[#words + 1] = { w = cur, gap = 0 } end
    local lines, used = 1, 0
    for k, word in ipairs(words) do
      widestWord = math.max(widestWord, word.w)
      local prevGap = k > 1 and words[k - 1].gap or 0
      if used > 0 and used + prevGap + word.w > width + 0.01 then lines = lines + 1; used = word.w
      else used = used + (used > 0 and prevGap or 0) + word.w end
    end
    count = count + lines
  end
  return count, widestWord
end

function M.LineHeight(fs) local _, size = Font(fs) return size end

local lineCache = {}
local function LineCount(text)
  text = tostring(text or "")
  local n = lineCache[text]
  if not n then n = #Lines(text, 12); lineCache[text] = n end
  return n
end

-- GetNumLines: the lines it draws (at most its SetMaxLines)
function M.NumLines(fs)
  local w = rawget(fs, "_w")
  local lines
  if not w or w <= 0 or rawget(fs, "_wrap") == false then lines = LineCount(rawget(fs, "_text"))
  else lines = M.Wrap(fs, w) end
  if rawget(fs, "_maxLines") and rawget(fs, "_maxLines") > 0 then lines = math.min(lines, rawget(fs, "_maxLines")) end
  return lines
end

-- GetStringHeight: one line per line of text, more when it wraps in its width
function M.Height(fs)
  local w = rawget(fs, "_w")
  local lines
  if not w or w <= 0 or rawget(fs, "_wrap") == false then lines = LineCount(rawget(fs, "_text"))
  else lines = M.Wrap(fs, w) end
  if rawget(fs, "_maxLines") and rawget(fs, "_maxLines") > 0 then lines = math.min(lines, rawget(fs, "_maxLines")) end
  return lines * M.LineHeight(fs)
end

---------------------------------------------------------------------------
-- Where things are: anchors, like the game resolves them (left/right, top/bottom)
---------------------------------------------------------------------------
-- Each frame and font string under its parent, so a check walks only the card's own
local function AddChild(parent, child)
  if type(parent) ~= "table" then return end
  local kids = rawget(parent, "_kids") or {}
  rawset(parent, "_kids", kids)
  kids[#kids + 1] = child
end
function M.NewString(fs, parent, template)
  fs._parent, fs._font = parent, template
  AddChild(parent, fs)
end
function M.NewFrame(f, parent)
  f._parent = parent
  AddChild(parent, f)
end

-- SetPoint(point [, relativeTo [, relativePoint]] [, x, y]); the same point again replaces it
function M.SetPoint(s, point, a, b, c, d)
  local rel, relPoint, x, y
  if type(a) == "number" or a == nil then x, y = a, b
  else
    rel = a
    if type(b) == "string" then relPoint, x, y = b, c, d else x, y = b, c end
  end
  if type(rel) == "string" then rel = _G[rel] end
  local anchors = rawget(s, "_anchors") or {}
  rawset(s, "_anchors", anchors)
  point = point:upper()
  for k = #anchors, 1, -1 do if anchors[k].point == point then table.remove(anchors, k) end end
  anchors[#anchors + 1] = { point = point, rel = rel, relPoint = (relPoint or point):upper(), x = x or 0, y = y or 0 }
end
function M.ClearAllPoints(s) rawset(s, "_anchors", nil) end

local FX, FY = {}, {}
local function FracX(p)
  local v = FX[p]
  if not v then v = p:find("LEFT") and 0 or p:find("RIGHT") and 1 or 0.5; FX[p] = v end
  return v
end
local function FracY(p)
  local v = FY[p]
  if not v then v = p:find("TOP") and 0 or p:find("BOTTOM") and 1 or 0.5; FY[p] = v end
  return v
end

-- A region's rectangle in the card's space (left 0, top 0, y goes down negative), or nil
local function Rect(r, card, memo, depth)
  if r == card then return { l = 0, r = rawget(card, "_w") or 0, t = 0, b = -(rawget(card, "_h") or 0) } end
  if memo[r] ~= nil then return memo[r] or nil end
  if (depth or 0) > 40 then return nil end
  memo[r] = false
  local anchors = rawget(r, "_anchors")
  if not anchors or #anchors == 0 then return nil end
  local hx, vy = {}, {}
  for _, a in ipairs(anchors) do
    local rel = a.rel or rawget(r, "_parent")
    local rr = rel and Rect(rel, card, memo, (depth or 0) + 1)
    if not rr then return nil end
    local fx, fy = FracX(a.point), FracY(a.point)
    local ax = rr.l + FracX(a.relPoint) * (rr.r - rr.l) + a.x
    local ay = rr.t + FracY(a.relPoint) * (rr.b - rr.t) + a.y
    hx[#hx + 1] = { f = fx, v = ax }
    vy[#vy + 1] = { f = fy, v = ay }
  end
  -- An edge wins over a middle: TOPLEFT and RIGHT set the top from the first, not a height from
  -- both (how the card's rows place their two lines beside the buttons)
  local function Edges(list)
    local edges = {}
    for _, c in ipairs(list) do if c.f ~= 0.5 then edges[#edges + 1] = c end end
    return #edges > 0 and edges or list
  end
  hx, vy = Edges(hx), Edges(vy)
  local isText = rawget(r, "_kind") == "fs"
  local function Solve(list, natural)
    local first = list[1]
    for k = 2, #list do
      if list[k].f ~= first.f then
        local size = (list[k].v - first.v) / (list[k].f - first.f)
        return first.v - first.f * size, size, true
      end
    end
    local size = natural()
    return first.v - first.f * size, size, false
  end
  local left, width, boundW = Solve(hx, function()
    if rawget(r, "_w") and rawget(r, "_w") > 0 then return rawget(r, "_w") end
    return isText and M.Width(r) or 0
  end)
  -- (y goes down: from top to bottom is a negative size)
  local top, down = Solve(vy, function()
    if isText then return -M.Height(r) end
    return -(rawget(r, "_h") or 0)
  end)
  local rect = { l = left, r = left + width, t = top, b = top + down, boundW = boundW or (rawget(r, "_w") and rawget(r, "_w") > 0) }
  memo[r] = rect
  return rect
end

-- (for tests/render.lua: where a region sits, from the card's top left)
function M.Rect(r, card, memo) return Rect(r, card, memo or {}) end

local function Visible(r, card)
  local x = r
  while x do
    if x == card then return true end
    if not (rawget(x, "_shown") or not rawget(x, "_toggled")) then return false end
    x = rawget(x, "_parent")
  end
  return false
end

local plainCache = {}
local function Plain(text)
  if plainCache[text] then return plainCache[text] end
  local out = {}
  for _, run in ipairs(M.Runs(text, 12)) do out[#out + 1] = run.text or "[icon]" end
  plainCache[text] = table.concat(out)
  return plainCache[text]
end

local function IsAncestor(a, r)
  local x = rawget(r, "_parent")
  while x do if x == a then return true end x = rawget(x, "_parent") end
  return false
end

-- Every line of text on the card that runs past its space: wider than its width on one line,
-- more lines than it may wrap to, past the card's edge (inside its border), or over a button
-- or another line of text. Returns a list of plain sentences (empty when it all fits).
function M.CardProblems(card)
  local problems, memo = {}, {}
  local bd = rawget(card, "_backdrop")
  local inset = bd and (bd.insets and bd.insets.left or bd.edgeSize) or 0
  local W, H = rawget(card, "_w") or 0, rawget(card, "_h") or 0
  local texts, buttons = {}, {}
  local function Walk(x)
    for _, k in ipairs(rawget(x, "_kids") or {}) do
      if rawget(k, "_kind") == "fs" then
        if rawget(k, "_text") and Plain(rawget(k, "_text")):find("%S") and Visible(k, card) then
          local rect = Rect(k, card, memo)
          if rect then texts[#texts + 1] = { fs = k, rect = rect } end
        end
      elseif rawget(k, "_shown") or not rawget(k, "_toggled") then
        if rawget(k, "_kind") == "Button" and rawget(k, "_w") and rawget(k, "_h") and rawget(k, "_w") > 0 and rawget(k, "_w") <= 32 and rawget(k, "_h") <= 32 then
          local rect = Rect(k, card, memo)
          if rect then buttons[#buttons + 1] = { f = k, rect = rect } end
        end
        Walk(k)
      end
    end
  end
  Walk(card)
  local function Say(fmt, ...) problems[#problems + 1] = string.format(fmt, ...) end
  for _, t in ipairs(texts) do
    local fs, rc = t.fs, t.rect
    local label = Plain(rawget(fs, "_text"))
    local width = M.Width(fs)
    if rc.boundW then
      local room = rc.r - rc.l
      if rawget(fs, "_wrap") == false then
        if width > room + 0.5 then Say("\"%s\" is %.0f wide, its line has %.0f", label, width, room) end
      else
        local lines, widestWord = M.Wrap(fs, room)
        if widestWord > room + 0.5 then Say("\"%s\" has a word %.0f wide in a line of %.0f", label, widestWord, room) end
        if rawget(fs, "_maxLines") and rawget(fs, "_maxLines") > 0 and lines > rawget(fs, "_maxLines") then
          Say("\"%s\" needs %d lines, it may use %d", label, lines, rawget(fs, "_maxLines"))
        end
      end
    end
    -- what it draws: its text, from where its justification puts it
    local drawnL, drawnR = rc.l, rc.r
    if not rc.boundW then drawnR = rc.l + width end
    if rawget(fs, "_wrap") == false and rc.boundW then drawnR = math.min(rc.r, rc.l + width) end
    -- (the game centers the lines in a taller box: anchors to the top and a middle make one)
    local textH = M.Height(fs)
    local mid = (rc.t + rc.b) / 2
    local drawnT, drawnB = rc.t, rc.b
    if rc.t - rc.b > textH then drawnT, drawnB = mid + textH / 2, mid - textH / 2 end
    if drawnL < inset - 0.5 or drawnR > W - inset + 0.5 or drawnT > -inset + 0.5 or drawnB < -H + inset - 0.5 then
      Say("\"%s\" runs past the card's edge (%.0f to %.0f of %.0f wide, %.0f to %.0f of %.0f tall)", label, drawnL, drawnR, W, -drawnT, -drawnB, H)
    end
    t.drawn = { l = drawnL, r = drawnR, t = drawnT, b = drawnB }
  end
  local function Overlap(a, b) return math.min(a.r, b.r) - math.max(a.l, b.l) > 1 and math.min(a.t, b.t) - math.max(a.b, b.b) > 1 end
  for i, t in ipairs(texts) do
    for j = i + 1, #texts do
      local u = texts[j]
      if Overlap(t.drawn, u.drawn) then
        Say("\"%s\" runs into \"%s\"", Plain(rawget(t.fs, "_text")), Plain(rawget(u.fs, "_text")))
      end
    end
    for _, b in ipairs(buttons) do
      if not IsAncestor(b.f, t.fs) and Overlap(t.drawn, b.rect) then
        Say("\"%s\" runs under a button (%s)", Plain(rawget(t.fs, "_text")), tostring(b.f._tip or rawget(b.f, "_kind")))
      end
    end
  end
  return problems
end

-- The settings page (issue #58, CookieCurse: "Text is overlapping on 'More options' again").
-- The same rules as the card, over every control on the page, whatever it is, so a new setting
-- is checked the day it's added: every line of text (labels, values, headings, the words on
-- buttons) fits its space and stays on the page, and no text or control runs into another
-- line of text or another control (a checkbox, button, slider or edit box), across or down.
-- page: the settings frame, its size set to the room the game gives it. Returns plain sentences.
local CONTROL_KINDS = { Button = "button", CheckButton = "checkbox", Slider = "slider", EditBox = "edit box" }
function M.PageProblems(page)
  local problems, memo = {}, {}
  local W, H = rawget(page, "_w") or 0, rawget(page, "_h") or 0
  local texts, controls = {}, {}
  local function Shown(x) return rawget(x, "_shown") or not rawget(x, "_toggled") end
  local function Walk(x)
    for _, k in ipairs(rawget(x, "_kids") or {}) do
      if rawget(k, "_kind") == "fs" then
        if rawget(k, "_text") and Plain(rawget(k, "_text")):find("%S") and Shown(k) then
          local rect = Rect(k, page, memo)
          if rect then texts[#texts + 1] = { fs = k, rect = rect } end
        end
      elseif Shown(k) then
        if CONTROL_KINDS[rawget(k, "_kind")] then
          local rect = Rect(k, page, memo)
          if rect and rect.r - rect.l > 0 and rect.t - rect.b > 0 then controls[#controls + 1] = { f = k, rect = rect } end
        end
        Walk(k)
      end
    end
  end
  Walk(page)
  local function Say(fmt, ...) problems[#problems + 1] = string.format(fmt, ...) end
  local function Name(c)
    local own = rawget(c.f, "_text")
    if type(own) == "string" and Plain(own):find("%S") then return "the \"" .. Plain(own) .. "\" button" end
    for _, k in ipairs(rawget(c.f, "_kids") or {}) do   -- a checkbox goes by its label
      local t = rawget(k, "_kind") == "fs" and rawget(k, "_text")
      if t and Plain(t):find("%S") then return "the \"" .. Plain(t) .. "\" " .. CONTROL_KINDS[rawget(c.f, "_kind")] end
    end
    local kind = CONTROL_KINDS[rawget(c.f, "_kind")]
    return (kind:find("^[aeiou]") and "an " or "a ") .. kind
  end
  local function Off(d)
    return d.l < -0.5 or d.r > W + 0.5 or d.t > 0.5 or d.b < -H - 0.5
  end
  -- a button's own words: one line, centered, with a little room at each side
  for _, c in ipairs(controls) do
    local own = rawget(c.f, "_text")
    if rawget(c.f, "_kind") == "Button" and type(own) == "string" and Plain(own):find("%S") then
      local w, room = M.Width(c.f, own), c.rect.r - c.rect.l
      if w > room - 8 + 0.5 then Say("\"%s\" is %.0f wide, its button %.0f", Plain(own), w, room) end
    end
    if Off(c.rect) then
      Say("%s runs past the page's edge (%.0f to %.0f of %.0f wide, %.0f to %.0f of %.0f tall)", Name(c),
        c.rect.l, c.rect.r, W, -c.rect.t, -c.rect.b, H)
    end
  end
  for _, t in ipairs(texts) do
    local fs, rc = t.fs, t.rect
    local label = Plain(rawget(fs, "_text"))
    local width = M.Width(fs)
    local room = rc.r - rc.l
    if rc.boundW then
      if rawget(fs, "_wrap") == false then
        if width > room + 0.5 then Say("\"%s\" is %.0f wide, its line has %.0f (cut short)", label, width, room) end
      else
        local lines, widestWord = M.Wrap(fs, room)
        if widestWord > room + 0.5 then Say("\"%s\" has a word %.0f wide in a line of %.0f", label, widestWord, room) end
        if rawget(fs, "_maxLines") and rawget(fs, "_maxLines") > 0 and lines > rawget(fs, "_maxLines") then
          Say("\"%s\" needs %d lines, it may use %d", label, lines, rawget(fs, "_maxLines"))
        end
      end
    end
    -- what it draws: its words where its justification puts them (the game centers by default)
    local drawnL, drawnR = rc.l, rc.r
    if not rc.boundW then drawnR = rc.l + width
    elseif width < room then
      local justify = rawget(fs, "_justify") or "CENTER"
      if justify == "LEFT" then drawnR = rc.l + width
      elseif justify == "RIGHT" then drawnL = rc.r - width
      else drawnL = rc.l + (room - width) / 2; drawnR = drawnL + width end
    end
    local textH = M.Height(fs)
    local mid = (rc.t + rc.b) / 2
    local drawnT, drawnB = rc.t, rc.b
    if rc.t - rc.b > textH then drawnT, drawnB = mid + textH / 2, mid - textH / 2 end
    t.drawn = { l = drawnL, r = drawnR, t = drawnT, b = drawnB }
    if Off(t.drawn) then
      Say("\"%s\" runs past the page's edge (%.0f to %.0f of %.0f wide, %.0f to %.0f of %.0f tall)", label,
        drawnL, drawnR, W, -drawnT, -drawnB, H)
    end
  end
  local function Overlap(a, b) return math.min(a.r, b.r) - math.max(a.l, b.l) > 1 and math.min(a.t, b.t) - math.max(a.b, b.b) > 1 end
  for i, t in ipairs(texts) do
    local label = Plain(rawget(t.fs, "_text"))
    for j = i + 1, #texts do
      local u = texts[j]
      if Overlap(t.drawn, u.drawn) then Say("\"%s\" runs into \"%s\"", label, Plain(rawget(u.fs, "_text"))) end
    end
    for _, c in ipairs(controls) do
      if not IsAncestor(c.f, t.fs) and Overlap(t.drawn, c.rect) then Say("\"%s\" runs into %s", label, Name(c)) end
    end
  end
  for i, c in ipairs(controls) do
    for j = i + 1, #controls do
      local d = controls[j]
      if not IsAncestor(c.f, d.f) and not IsAncestor(d.f, c.f) and Overlap(c.rect, d.rect) then
        Say("%s runs into %s", Name(c), Name(d))
      end
    end
  end
  return problems
end
