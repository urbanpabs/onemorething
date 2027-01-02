-- Pictures of the card (issue #42, slice 2). The fake game remembers what the card draws (textures,
-- colors, text colors, justification, the backdrop), and Render.Dump(card) writes down every
-- visible region where FontMeasure's anchor layout puts it, so tools/render_card.py can draw it
-- with the game's fonts: every state of the card text sweep, for review by eye and the CurseForge
-- gallery, and the posting states below (Kaldares and Rime), for the posting images.
--
-- Loaded by tests/harness.lua before the addon, to remember what the card draws; Render.Test(ns)
-- runs at the end. Nothing is written unless OMT_RENDER names a folder
-- (tools/posting_images.sh sets it); the test checks every dump either way.
Render = Render or {}
local R = Render
R.dir = os.getenv("OMT_RENDER")
if R.dir == "" then R.dir = nil end

---------------------------------------------------------------------------
-- What the card draws. These are methods the real client has (listed in the harness's NOOP);
-- here they also remember their arguments. They return nothing, like the NOOPs they stand for.
---------------------------------------------------------------------------
local function Register(tex)
  local p = rawget(tex, "_parent")
  if p and not rawget(tex, "_registered") then
    rawset(tex, "_registered", true)
    local list = rawget(p, "_texs") or {}
    rawset(p, "_texs", list)
    list[#list + 1] = tex
  end
end
RECORD = {
  SetTexture = function(s, path) rawset(s, "_tex", path); rawset(s, "_color", nil); Register(s) end,
  SetColorTexture = function(s, r, g, b, a) rawset(s, "_color", { r, g, b, a or 1 }); rawset(s, "_tex", nil); Register(s) end,
  SetTexCoord = function(s, ...) rawset(s, "_coord", { ... }) end,
  SetJustifyH = function(s, j) rawset(s, "_justify", j) end,
  SetTextColor = function(s, r, g, b, a) rawset(s, "_tcolor", { r, g, b, a or 1 }) end,
  SetBackdropColor = function(s, r, g, b, a) rawset(s, "_bdColor", { r, g, b, a or 1 }) end,
  SetBackdropBorderColor = function(s, r, g, b, a) rawset(s, "_bdBorder", { r, g, b, a or 1 }) end,
  SetNormalTexture = function(s, t) rawset(s, "_normal", t) end,
  SetAlpha = function(s, a) rawset(s, "_alpha", a) end,
  -- the skin's tints (issue #223): a flat color, a gradient (ColorMixin colors) and ADD blend
  SetVertexColor = function(s, r, g, b, a) rawset(s, "_vcolor", { r, g, b, a or 1 }); rawset(s, "_grad", nil) end,
  SetGradient = function(s, orientation, min, max)
    rawset(s, "_grad", { orientation = orientation, min = { min:GetRGBA() }, max = { max:GetRGBA() } }); rawset(s, "_vcolor", nil)
  end,
  SetBlendMode = function(s, mode) rawset(s, "_blend", mode) end,
}
-- Frames remember their template (UIPanelButtonTemplate, UIPanelCloseButton): they draw as the game's
if CreateFrame and not R.wrapped then
  R.wrapped = true
  local create = CreateFrame
  CreateFrame = function(kind, name, parent, template)
    local f = create(kind, name, parent, template)
    if type(f) == "table" then rawset(f, "_template", template) end
    return f
  end
end

---------------------------------------------------------------------------
-- The dump: what a card state draws, in the card's space (x right, y down, from its top left)
---------------------------------------------------------------------------
local function Shown(x) return rawget(x, "_shown") or not rawget(x, "_toggled") end
local function Visible(x, card)
  while x do
    if x == card then return true end
    if not Shown(x) then return false end
    x = rawget(x, "_parent")
  end
  return false
end
local function Alpha(x, card)
  local a = 1
  while x and x ~= card do a = a * (rawget(x, "_alpha") or 1); x = rawget(x, "_parent") end
  return a
end
local function Box(rc) return { x = rc.l, y = -rc.t, w = rc.r - rc.l, h = rc.t - rc.b } end
local function Copy(t) if type(t) ~= "table" then return t end local o = {} for k, v in pairs(t) do o[k] = Copy(v) end return o end

-- extra: { hover = row frame, tooltips = { ... } } (from Render.Hover)
function R.Dump(card, extra)
  extra = extra or {}
  local memo = {}
  local regions = {}
  local function Rect(r) return FontMeasure.Rect(r, card, memo) end
  local function Walk(f)
    if f ~= card and rawget(f, "_kind") == "Button" then
      local rc = Rect(f)
      if rc then
        local b = { kind = "button", template = rawget(f, "_template"), normal = rawget(f, "_normal"),
          text = rawget(f, "_text"), alpha = Alpha(f, card), rect = Box(rc) }
        -- the star: dim unless starred (Card.lua sets it on the star's normal texture, which the
        -- fake game doesn't have)
        local row = rawget(f, "_parent")
        if type(row) == "table" and rawget(row, "pin") == f then
          local e, starred = rawget(row, "errand"), nil
          local g = rawget(row, "variants")
          if g then starred = true; for _, m in ipairs(g.members) do if not m.pinned then starred = false end end
          else starred = e and e.pinned end
          b.dim = not starred
        end
        if f == extra.hover then b.hover = true end
        regions[#regions + 1] = b
      end
    end
    for _, t in ipairs(rawget(f, "_texs") or {}) do
      if Visible(t, card) and (rawget(t, "_tex") or rawget(t, "_color")) then
        local rc = Rect(t)
        if rc and rc.r - rc.l > 0 and rc.t - rc.b > 0 then
          local r = { kind = "texture", tex = rawget(t, "_tex"), color = Copy(rawget(t, "_color")),
            coord = Copy(rawget(t, "_coord")), alpha = Alpha(t, card), rect = Box(rc) }
          -- (the skin's textures, and the game's art it tints (omtTinted), carry their tint, gradient
          -- and blend; others draw as before)
          if tostring(r.tex or ""):find("Media\\Skin") or rawget(t, "omtTinted") then
            r.vertex, r.gradient, r.blend = Copy(rawget(t, "_vcolor")), Copy(rawget(t, "_grad")), rawget(t, "_blend")
          end
          regions[#regions + 1] = r
        end
      end
    end
    for _, k in ipairs(rawget(f, "_kids") or {}) do
      if rawget(k, "_kind") == "fs" and Visible(k, card) and tostring(rawget(k, "_text") or ""):find("%S") then
        local rc = Rect(k)
        if rc then
          local font = FontMeasure.FONT_OBJECTS[rawget(k, "_font") or FontMeasure.DEFAULT_FONT] or FontMeasure.FONT_OBJECTS[FontMeasure.DEFAULT_FONT]
          local w = rawget(k, "_w")
          regions[#regions + 1] = { kind = "text", text = rawget(k, "_text"), template = rawget(k, "_font") or FontMeasure.DEFAULT_FONT,
            font = font[1], size = font[2], color = Copy(rawget(k, "_tcolor")), justify = rawget(k, "_justify") or "CENTER",
            wrapWidth = (w and w > 0 and rawget(k, "_wrap") ~= false) and w or nil, maxLines = rawget(k, "_maxLines"),
            boundW = rc.boundW and true or false, lines = FontMeasure.NumLines(k), width = FontMeasure.Width(k),
            height = FontMeasure.Height(k), alpha = Alpha(k, card), rect = Box(rc) }
        end
      end
    end
    for _, k in ipairs(rawget(f, "_kids") or {}) do
      if rawget(k, "_kind") ~= "fs" and Visible(k, card) then Walk(k) end
    end
  end
  Walk(card)
  -- art the fake game made up (a profession icon "seen" as a number): name it by the line beside
  -- it, so the picture can show that profession's icon
  for _, t in ipairs(regions) do
    if t.kind == "texture" and t.tex and not tostring(t.tex):find("^Interface") then
      for _, f in ipairs(regions) do
        local gap = f.kind == "text" and f.rect.x - (t.rect.x + t.rect.w)
        if gap and gap >= 0 and gap <= 12 and math.abs((f.rect.y + f.rect.h / 2) - (t.rect.y + t.rect.h / 2)) < 6 then
          t.label = (f.text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):match("^(.-)%s%s") or f.text)
        end
      end
    end
  end
  local bd = rawget(card, "_backdrop") or {}
  local out = {
    w = rawget(card, "_w") or 0, h = rawget(card, "_h") or 0, style = rawget(card, "omtStyle") or "modern",
    compact = (R.ns and R.ns.db.compactCard) and true or false,
    backdrop = { bgFile = bd.bgFile, edgeFile = bd.edgeFile, edgeSize = bd.edgeSize, tile = bd.tile, tileSize = bd.tileSize,
      insets = Copy(bd.insets), color = Copy(rawget(card, "_bdColor")), border = Copy(rawget(card, "_bdBorder")) },
    regions = regions, tooltips = extra.tooltips or {},
  }
  if extra.hover then local rc = Rect(extra.hover); if rc then out.hover = Box(rc) end end
  return out
end

-- A well-formed dump, and every line of text drawn inside the card's border. Returns problems.
function R.Check(d)
  local out = {}
  local function Say(fmt, ...) out[#out + 1] = string.format(fmt, ...) end
  local function Num(v) return type(v) == "number" and v == v and v > -1e6 and v < 1e6 end
  if not (Num(d.w) and Num(d.h) and d.w > 0 and d.h > 0) then Say("the card has no size") end
  if not (d.backdrop and d.backdrop.bgFile and d.backdrop.edgeFile) then Say("no backdrop") end
  local inset = d.backdrop and (d.backdrop.insets and d.backdrop.insets.left or d.backdrop.edgeSize) or 0
  local texts = 0
  for i, r in ipairs(d.regions) do
    local rc = r.rect
    if not (rc and Num(rc.x) and Num(rc.y) and Num(rc.w) and Num(rc.h) and rc.w >= 0 and rc.h >= 0) then Say("region %d has no rectangle", i) end
    if not Num(r.alpha) then Say("region %d has no alpha", i) end
    if r.kind == "text" then
      texts = texts + 1
      if type(r.text) ~= "string" then Say("region %d: text is not a string", i) end
      if not FONT_WIDTHS[r.font] or not Num(r.size) or r.size <= 0 then Say("region %d: unknown font %s", i, tostring(r.font)) end
      if not (Num(r.lines) and r.lines >= 1 and Num(r.width) and Num(r.height)) then Say("region %d: no measure", i) end
      -- where it draws: its width (or its text's), its lines centered in a taller box
      local l = rc.x
      local rr = r.boundW and (rc.x + math.min(rc.w, r.wrapWidth and rc.w or r.width)) or (rc.x + r.width)
      local t, b = rc.y, rc.y + rc.h
      if rc.h > r.height then t = rc.y + (rc.h - r.height) / 2; b = t + r.height end
      if l < inset - 0.5 or rr > d.w - inset + 0.5 or t < inset - 0.5 or b > d.h - inset + 0.5 then
        Say("\"%s\" draws outside the card (%.0f to %.0f of %.0f, %.0f to %.0f of %.0f)", r.text, l, rr, d.w, t, b, d.h)
      end
    elseif r.kind == "texture" then
      if not (r.tex or r.color) then Say("region %d: a texture with no art or color", i) end
    elseif r.kind ~= "button" then
      Say("region %d: unknown kind %s", i, tostring(r.kind))
    end
  end
  if texts == 0 then Say("no text on the card") end
  for _, tip in ipairs(d.tooltips or {}) do
    if #tip.lines == 0 then Say("an empty tooltip") end
    for _, l in ipairs(tip.lines) do if type(l.text) ~= "string" then Say("a tooltip line is not text") end end
  end
  return out
end

---------------------------------------------------------------------------
-- JSON (the renderer's input)
---------------------------------------------------------------------------
local function Json(v, out)
  local t = type(v)
  if t == "table" then
    if #v > 0 or next(v) == nil then
      out[#out + 1] = "["
      for i, x in ipairs(v) do if i > 1 then out[#out + 1] = "," end Json(x, out) end
      out[#out + 1] = "]"
    else
      local keys = {}
      for k in pairs(v) do keys[#keys + 1] = tostring(k) end
      table.sort(keys)
      out[#out + 1] = "{"
      for i, k in ipairs(keys) do
        if i > 1 then out[#out + 1] = "," end
        Json(k, out); out[#out + 1] = ":"; Json(v[k] == nil and v[tonumber(k)] or v[k], out)
      end
      out[#out + 1] = "}"
    end
  elseif t == "string" then
    out[#out + 1] = '"' .. v:gsub('[%c"\\]', function(c)
      if c == '"' then return '\\"' elseif c == "\\" then return "\\\\" elseif c == "\n" then return "\\n" end
      return string.format("\\u%04x", c:byte())
    end) .. '"'
  elseif t == "number" then
    assert(v == v and v > -math.huge and v < math.huge, "a number that isn't one")
    out[#out + 1] = (v == math.floor(v) and v < 1e15 and v > -1e15) and string.format("%d", v) or string.format("%.4f", v)
  elseif t == "boolean" then out[#out + 1] = tostring(v)
  else out[#out + 1] = "null" end
end
function R.Json(v) local out = {} Json(v, out) return table.concat(out) end

local function Write(name, d)
  if not R.dir then return end
  local f = assert(io.open(R.dir .. "/" .. name .. ".json", "w"))
  f:write(R.Json(d)); f:close()
end

-- The card text sweep calls this for every state it checks (tests/cardtext.lua)
R.sweepCount = 0
function R.Sweep(ns, card, where)
  if not R.dir then return end
  R.ns = ns
  R.sweepCount = R.sweepCount + 1
  local slug = where:lower():gsub("[^%w]+", "-"):gsub("^%-+", ""):gsub("%-+$", ""):sub(1, 110)
  local d = R.Dump(card)
  d.name = where
  Write(string.format("sweep-%04d-%s", R.sweepCount, slug), d)
end

---------------------------------------------------------------------------
-- Tooltips: the recipe's tooltip and "what it makes" beside it (in GameTooltip, #59), with each line's color
---------------------------------------------------------------------------
-- known: what the game knows (FakeTooltip's form); lines may carry |c color codes
function R.Hover(ns, rowName, known)
  local tt = FakeTooltip(known)
  local mt = FakeTooltip(known, ns.RecipeTooltip())
  local function Colors(TT, t)
    for _, m in ipairs({ "SetText", "AddLine", "AddDoubleLine" }) do
      local fn = rawget(TT, m)
      rawset(TT, m, function(self, text, r, g, b, a, wrap)
        fn(self, text, r, g, b, a, wrap)
        if t.colorsFor ~= t.lines then t.colorsFor, t.colors = t.lines, {} end
        if m ~= "SetText" then wrap = a end   -- (AddLine(text, r, g, b, wrap); SetText(text, r, g, b, a, wrap))
        t.colors[#t.lines] = { r = r, g = g, b = b, wrap = wrap and true or false }
      end)
    end
  end
  Colors(GameTooltip, tt); Colors(ns.RecipeTooltip(), mt)
  -- a tooltip has its lines as font strings (GameTooltipTextLeft1...), which the card reads to
  -- not repeat the game's own "Reagents:" line
  rawset(GameTooltip, "GetName", function() return "GameTooltip" end)
  rawset(ns.RecipeTooltip(), "GetName", function() return "OneMoreThingRecipeTooltip" end)
  for i = 1, 30 do
    _G["GameTooltipTextLeft" .. i] = { GetText = function() return tt.lines[i] end }
    _G["OneMoreThingRecipeTooltipTextLeft" .. i] = { GetText = function() return mt.lines[i] end }
  end
  local row = HoverRow(rowName)
  local function Lines(t)
    local out = {}
    for i, l in ipairs(t.lines) do
      local c = (t.colorsFor == t.lines and t.colors[i]) or {}
      out[#out + 1] = { text = tostring(l), color = c.r and { c.r, c.g, c.b } or nil, wrap = c.wrap or false }
    end
    return out
  end
  local tips = {}
  -- the recipe beside the row, and what it makes beside the recipe (or the recipe alone, in GameTooltip)
  if mt.shown then tips[#tips + 1] = { name = "OneMoreThingRecipeTooltip", anchor = "ANCHOR_RIGHT", lines = Lines(mt) } end
  if tt.shown then tips[#tips + 1] = { name = "GameTooltip", anchor = mt.shown and "BESIDE" or "ANCHOR_RIGHT", lines = Lines(tt) } end
  local function Done()
    row:GetScript("OnLeave")(row); tt.Restore(); mt.Restore()
    rawset(GameTooltip, "GetName", nil); rawset(ns.RecipeTooltip(), "GetName", nil)
    for i = 1, 30 do _G["GameTooltipTextLeft" .. i] = nil; _G["OneMoreThingRecipeTooltipTextLeft" .. i] = nil end
  end
  return row, tips, Done
end

---------------------------------------------------------------------------
-- Posting states: what the release posts show (Paula, Dec 15). Kaldares is the main, Rime the
-- alt; recipes, NPCs, places, skills and prices come from the built-in data.
---------------------------------------------------------------------------
-- Gold the way the game writes it (GetCoinTextureString: a number and a coin per part)
local function Coins(c)
  c = tonumber(c) or 0
  local parts = {}
  local function Part(n, icon) parts[#parts + 1] = n .. "|TInterface\\MoneyFrame\\UI-" .. icon .. "Icon:0:0:2:0|t" end
  if c >= 10000 then Part(math.floor(c / 10000), "Gold") end
  if c % 10000 >= 100 then Part(math.floor(c % 10000 / 100), "Silver") end
  if c % 100 > 0 or c == 0 then Part(c % 100, "Copper") end
  return table.concat(parts, " ")
end

local function Posting(ns)
  local S = ns.SEED
  local n = 0
  local function Base(e)
    n = n + 1
    e.ignoreKey = e.ignoreKey or ("post" .. n)
    e.quality = e.quality or 1
    return e
  end
  -- a vendor's recipe from the data
  local function Vendor(npc, itemID, extra)
    local v = assert(S.vendors[npc], "vendor " .. npc)
    for _, it in ipairs(v[4]) do
      if it[1] == itemID then
        local item = S.items[itemID]
        local spot = v[3][#v[3]]
        local e = { kind = "vendor", recipe = ns.RecipeFromItemName(item[1]), name = item[1], prof = S.profs[it[2]], req = it[3],
          cost = ns.Money(it[4]), exactPrice = it[6] == 1, copper = it[4], limited = it[5] == 1 or nil, who = v[1], itemID = itemID,
          icon = item[3], quality = item[2], yellowAt = it[8], grayAt = it[9], mapID = spot[1], x = spot[2] / 10000, y = spot[3] / 10000 }
        for k, val in pairs(extra or {}) do e[k] = val end
        return Base(e)
      end
    end
    error("vendor " .. npc .. " doesn't sell " .. itemID)
  end
  local function Trainer(npc, spellID, extra)
    local t, sp = assert(S.trainers[npc]), assert(S.spells[spellID])
    local spot = t[3][1]
    local mk = S.makes[spellID]
    local e = { kind = "trainer", recipe = sp[1], prof = S.profs[sp[2]], req = sp[3], cost = ns.Money(sp[4]), exactPrice = true,
      who = t[1], learnID = sp[6], yellowAt = sp[7], grayAt = sp[8], mapID = spot[1], x = spot[2] / 10000, y = spot[3] / 10000,
      product = mk and mk[1] }
    if mk then e.reagents = {}; for i = 2, #mk, 2 do e.reagents[#e.reagents + 1] = { id = mk[i], count = mk[i + 1] } end end
    for k, val in pairs(extra or {}) do e[k] = val end
    return Base(e)
  end
  local function Drop(npc, itemID, extra)
    local d = assert(S.drops[npc])
    for _, it in ipairs(d[4]) do
      if it[1] == itemID then
        local item = S.items[itemID]
        local spot = d[3][1]
        local e = { kind = "drop", recipe = ns.RecipeFromItemName(item[1]), name = item[1], prof = S.profs[it[2]], req = it[3],
          who = d[1], itemID = itemID, icon = item[3], quality = item[2], yellowAt = it[6], grayAt = it[7], dungeon = d[5],
          mapID = spot[1], x = spot[2] / 10000, y = spot[3] / 10000 }
        for k, val in pairs(extra or {}) do e[k] = val end
        return Base(e)
      end
    end
    error("no drop " .. itemID)
  end
  local function Quest(questID, extra)
    local q = assert(S.quests[questID])
    local r = q[6][1]
    local item = S.items[r[1]]
    local spot = q[5][1]
    local e = { kind = "quest", recipe = ns.RecipeFromItemName(r[7]), name = r[7], prof = S.profs[r[2]], req = r[3], quest = q[1],
      questLevel = q[2], who = q[3], itemID = r[1] ~= 0 and r[1] or nil, icon = item and item[3], quality = item and item[2],
      yellowAt = r[5], grayAt = r[6], mapID = spot[1], x = spot[2] / 10000, y = spot[3] / 10000 }
    for k, val in pairs(extra or {}) do e[k] = val end
    return Base(e)
  end
  local function Ready(list) for _, e in ipairs(list) do if e.ready == nil then e.ready = (e.rank or 0) >= (e.req or 0) end end return list end
  local rime = function(rank) return { { name = "Rime", rank = rank } } end

  return {
    { key = "mailed", file = "post-1-mailed", width = 440, zone = "Ironforge", tab = "mail",
      caption = "Kaldares mailed Rime a recipe. Rime listed it on the auction house, and the card says so, price and all.",
      match = { "mail", "auction" },
      list = function() return Ready({
        Vendor(5160, 21099, { rank = 95, demoCollection = { 31, 118 } }),
        Base({ kind = "mail", recipe = "Iron Shield Spike", name = "Plans: Iron Shield Spike", prof = "Blacksmithing", req = 125,
          forAlt = "Rime", mailed = "Rime", alts = rime(110), mailStatus = "auctioned", mailLearn = true, mailPrice = 12000,
          itemID = 6044, icon = S.items[6044][3], quality = S.items[6044][2] }),
        Base({ kind = "mail", recipe = "Copper Chain Vest", name = "Plans: Copper Chain Vest", prof = "Blacksmithing", req = 35,
          forAlt = "Rime", mailed = "Rime", alts = rime(110), mailStatus = "bank", mailLearn = true, icon = 134942, quality = 1 }),
      }) end },
    { key = "quest-dungeon", file = "post-2-quest-and-dungeon", width = 420, zone = "Westfall", hover = "Totemic Leather Gloves",
      caption = "A quest that teaches a recipe, and a dungeon boss that drops one. Click either row for a waypoint.",
      match = { "quest", "dungeon" },
      list = function() return Ready({
        Quest(38, { rank = 140, demoCollection = { 44, 118 } }),
        Drop(644, 252780, { rank = 90, demoCollection = { 23, 134 } }),
      }) end },
    { key = "holiday", file = "post-3-winter-veil", width = 430, zone = "Stormwind City",
      caption = "Winter Veil is here. Holiday vendors like Khole Jinglepocket show up only while the holiday runs.",
      match = { "holiday", "Winter Veil", "festival" },
      list = function() return Ready({
        Vendor(13435, 17200, { rank = 30, demoCollection = { 9, 118 } }),
        Vendor(13435, 17201, { rank = 30, reqSure = true, demoCollection = { 9, 118 } }),
      }) end },
    { key = "tooltips", file = "post-4-two-tooltips", width = 380, zone = "Goldshire", hover = "Crab Cake",
      caption = "Point at a recipe for two tooltips: the recipe with its reagents, and what it makes.",
      match = { "two tooltips", "tooltip" },
      icons = { [2683] = "placeholder:Cooking", [2684] = "placeholder:Cooking", [2687] = "placeholder:Cooking" },
      game = {
        spells = { [2544] = { "Crab Cake", "Reagents: Crawler Meat, Mild Spices" } },
        items = { [2683] = { "Crab Cake", "|cff00ff00Use: Restores 294 health over 24 sec. Must remain seated while eating. If you spend at least 10 seconds eating you will become well fed and gain 4 Stamina and Spirit for 15 min.|r" } },
      },
      itemNames = { [2674] = "Crawler Meat", [2678] = "Mild Spices" },
      list = function() return Ready({
        Trainer(1430, 2562, { rank = 80, demoCollection = { 27, 118 } }),
        Trainer(1430, 2563, { rank = 80 }),
      }) end },
    { key = "resale", file = "post-5-resale-advice", width = 460, zone = "Darnassus", hover = "Blue Linen Robe",
      caption = "Resale advice reads your own auctions. If your last 6 expired and none sold, it won't tell you to buy more.",
      match = { "resale", "Resale", "auction" },
      list = function() return Ready({
        Vendor(4168, 6272, { forAlt = "sale", sale = true, alts = {}, noBuy = "expired", ownExpired = 6, margin = 4100, about = true }),
        Vendor(4168, 6275, { forAlt = "sale", sale = true, alts = {}, margin = 58900, about = true, ahPrice = 63000, priceAge = 1 }),
        Vendor(4168, 10311, { forAlt = "sale", sale = true, alts = {}, held = 6, heldExpired = true, relist = 19500, vendorPrice = 750 }),
      }) end },
    { key = "compact", file = "post-6-compact-and-full", width = 400, zone = "Ironforge", style = "forever", compare = true,
      caption = "Forever style, in full or compact: one slim bar on arrival, and a click opens the list.",
      match = { "Compact", "compact", "Forever-style" },
      list = function() return Ready({
        Vendor(5160, 21099, { rank = 95, demoCollection = { 31, 118 } }),
        Vendor(5162, 6328, { rank = 95 }),
        Base({ kind = "mail", recipe = "Iron Shield Spike", name = "Plans: Iron Shield Spike", prof = "Blacksmithing", req = 125,
          forAlt = "Rime", mailed = "Rime", alts = rime(110), mailStatus = "bags", mailLearn = true,
          itemID = 6044, icon = S.items[6044][3], quality = S.items[6044][2] }),
      }) end },
    -- what's new in this release (CHANGELOG "## Unreleased"): picked by tools/posting_images.sh
    { key = "tabs", file = "new-tabbed-card", width = 400, zone = "Darnassus",
      caption = "The card in tabs: the top thing to do here up top, then a tab for you, each of your characters, the mail and resale. One list at a time.",
      match = { "tabs", "one list at a time" }, whatsNew = true,
      list = function() return Ready({
        Vendor(4168, 6272, { rank = 95, demoCollection = { 31, 118 } }),
        Vendor(4168, 6275, { rank = 95 }),
        Vendor(4168, 10311, { forAlt = "Rime", alts = rime(110), rank = 110 }),
        Base({ kind = "mail", recipe = "Iron Shield Spike", name = "Plans: Iron Shield Spike", prof = "Blacksmithing", req = 125,
          forAlt = "Rime", mailed = "Rime", alts = rime(110), mailStatus = "bags", mailLearn = true,
          itemID = 6044, icon = S.items[6044][3], quality = S.items[6044][2] }),
        Vendor(4168, 253665, { forAlt = "sale", sale = true, alts = {}, margin = 58900, about = true, ahPrice = 63000, priceAge = 1 }),
      }) end },
    { key = "zone-drops", file = "new-zone-drops", width = 400, zone = "Hillsbrad Foothills",
      caption = "Recipe drops for the whole zone, nearest first, with how far away each mob is. Mobs close by still pop the card.",
      match = { "whole zone", "Drops in this zone" }, whatsNew = true,
      opened = { "zone:Alchemy", "zone:Cooking", "zone:Tailoring" },
      list = function() return Ready({
        Drop(2375, 6391, { rank = 100, demoCollection = { 38, 118 } }),
        Drop(2376, 249881, { rank = 130, demoCollection = { 41, 100 }, mapID = 1424, x = 0.4624, y = 0.6305, zoneDrop = true, yards = 550 }),
        Drop(2376, 6390, { rank = 100, demoCollection = { 38, 118 }, mapID = 1424, x = 0.4624, y = 0.6305, zoneDrop = true, yards = 550 }),
        Drop(2373, 6211, { rank = 155, demoCollection = { 52, 134 }, mapID = 1424, x = 0.6627, y = 0.6108, zoneDrop = true, yards = 1250 }),
      }) end },
    { key = "long-names", file = "new-long-names", width = 380, zone = "Eastern Plaguelands", hover = "Enchant Bracer - Healing",
      caption = "Long recipe and vendor names stay inside the card. Point at a row to read all of it.",
      match = { "Long recipe", "…" }, whatsNew = true,
      list = function() return Ready({
        Vendor(11536, 19446, { rank = 295, demoCollection = { 142, 189 } }),
        Vendor(11536, 19447, { rank = 295, reqSure = true, only = "Quartermaster Miranda Breechlock", demoCollection = { 142, 189 } }),
      }) end },
    { key = "rank-level", file = "new-rank-level", width = 420, zone = "Wetlands", hover = "Artisan Herbalism",
      caption = "Herbalism 201 at level 33: Artisan Herbalism is here, and the card says it needs level 35 instead of calling it ready.",
      match = { "level 35", "asks a higher level" }, whatsNew = true,
      list = function() return Ready({
        Trainer(1458, 11994, { rank = 201, ready = false, levelAhead = 35, demoCollection = { 40, 118 } }),
      }) end },
    { key = "row-level", file = "new-row-level", width = 420, zone = "Stormwind City", hover = "Gray Leather Boots",
      caption = "Leatherworking 65 at level 14, at Simon Tanner: Gray Leather Boots says the skill and the level it needs to learn, next to new look.",
      match = { "character level" }, whatsNew = true,
      list = function() return Ready({
        Trainer(5564, 2181, { rank = 65, req = 75, reqSure = true, ready = false, levelAhead = 15, demoNewLook = true,
          demoCollection = { 23, 61 } }),
        Trainer(5564, 2178, { rank = 65, ready = true, demoCollection = { 23, 61 } }),
      }) end },
    { key = "first-aid-unread", file = "new-first-aid-unread", width = 420, zone = "Stormwind City", hover = "Wool Bandage",
      caption = "Kaldares in Stormwind with First Aid 87, its window never opened: Wool Bandage is ready at Shaina Fuller and says you may know it already; Heavy Wool Bandage is coming soon.",
      match = { "Every profession shows" }, whatsNew = true,
      list = function() return Ready({
        Trainer(2327, 3282, { rank = 87, ready = true, mayKnow = true }),
        Trainer(2327, 3283, { rank = 87, req = 115, ready = false }),
      }) end },
    { key = "new-look", file = "new-look-recipes", width = 420, zone = "Darnassus", hover = "Blue Linen Robe",
      caption = "At the tailoring vendor: two patterns make robes with looks you haven't collected, and the card says new look.",
      match = { "new look" }, whatsNew = true,
      list = function() return Ready({
        Vendor(4168, 6272, { rank = 95, demoNewLook = true, demoCollection = { 31, 118 } }),
        Vendor(4168, 6275, { rank = 95, demoNewLook = true }),
        Vendor(4168, 10311, { rank = 95, demoNewLook = false, demoCollection = { 31, 118 } }),
      }) end },
    { key = "vendor-looks", file = "new-vendor-looks", width = 420, zone = "Dun Morogh", tab = "looks", hover = "Tanned Leather Boots",
      caption = "Kaldares in Kharanos with vendor looks on: leather she can wear with looks she hasn't collected, with the price. Click one for a waypoint.",
      match = { "vendor looks", "Vendor looks", "Looks tab" }, whatsNew = true,
      list = function()
        local out = {}
        for _, g in ipairs({ { 843, "Tanned Leather Boots", 970, 132592 }, { 844, "Tanned Leather Gloves", 648, 132939 },
            { 845, "Tanned Leather Pants", 1303, 134706 }, { 846, "Tanned Leather Jerkin", 1307, 132760 } }) do
          out[#out + 1] = Base({ kind = "vendor", look = true, itemID = g[1], recipe = g[2], name = g[2], prof = "Looks",
            profIcon = "Interface\\Icons\\INV_Chest_Cloth_21", icon = g[4], quality = 1, who = "Raena Flinthammer",
            mapID = 1426, x = 0.5633, y = 0.3030, cost = ns.Money(g[3]), copper = g[3], exactPrice = true,
            ready = true, reqSure = true, builtIn = true, ignoreKey = "g" .. g[1] })
        end
        return out
      end },
    { key = "buy-ahead", file = "new-buy-ahead", width = 420, zone = "Elwynn Forest", tab = "Rime-Render", hover = "Longjaw Mud Snapper",
      caption = "Kaldares at Tharynn Bouden: Rime can learn Longjaw Mud Snapper at Cooking 50, so it's on Rime's tab with the price, to buy now and save the trip.",
      match = { "learn at", "Buy ahead" }, whatsNew = true,
      list = function()
        local cook = function(rank) return { { name = "Rime", rank = rank, key = "Rime-Render" } } end
        return Ready({
          Vendor(66, 6325, { forAlt = "Rime", alts = cook(3), rank = 3, bind = "equip" }),
          Vendor(66, 6328, { forAlt = "Rime", alts = cook(3), rank = 3, learnAt = 50, ready = false, bind = "equip" }),
        })
      end },
    { key = "buff-food", file = "new-buff-food", width = 420, zone = "Elwynn Forest", tab = "Rime-Render", hover = "Longjaw Mud Snapper",
      caption = "Longjaw Mud Snapper gives attack power, so its row says it's good for Rime, a rogue, and it comes first among Rime's Cooking recipes.",
      match = { "attack power", "Buff food" }, whatsNew = true,
      list = function()
        local cook = function(rank) return { { name = "Rime", rank = rank, key = "Rime-Render" } } end
        return Ready({
          Vendor(66, 6328, { forAlt = "Rime", alts = cook(60), rank = 60, bind = "equip", suits = "attack power: good for Rime (rogue)" }),
          Vendor(66, 6325, { forAlt = "Rime", alts = cook(60), rank = 60, bind = "equip" }),
        })
      end },
    -- (issue #167) the row menu, open on a row: drawn as a box of its lines beside the row
    { key = "row-menu", file = "new-row-menu", width = 420, zone = "Elwynn Forest", menu = "Longjaw Mud Snapper",
      caption = "Right-click a row for a short menu: a waypoint, a star, hide it, a link for the chat, its Wowhead link and the map. Every button on the row works as before.",
      match = { "Right-click a row", "Row menu" }, whatsNew = true,
      list = function() return Ready({
        Vendor(66, 6328, { rank = 60, bind = "equip", demoCollection = { 22, 118 } }),
        Vendor(66, 6325, { rank = 60, bind = "equip" }),
      }) end },
    { key = "capped", file = "new-capped-skill", width = 420, zone = "Stormwind City", hover = "Expert Cookbook",
      caption = "Cooking 149 of 150: the card says the Expert Cookbook is next, who sells it and where. Click it for a waypoint.",
      match = { "capped", "raise it" }, whatsNew = true,
      list = function() return Ready({
        Vendor(3955, 16072, { rank = 149, req = 150, ready = true, capMax = 150, capped = true, soon = true, rankUp = 225,
          zone = "Ashenvale", demoCollection = { 40, 118 } }),
      }) end },
  }
end

local CHARACTERS = { Kaldares = true, Rime = true }

-- Show each posting state, check it, and write its dumps (full; compact bar and compact open too)
local function PostingShots(ns, write)
  R.ns = ns
  local c = ns._CardFrame()
  local saved = { w = c._w, style = ns.db.theme, compact = ns.db.compactCard, chars = ns.db.chars,
    coin = GetCoinTextureString, item = C_Item, folded = ns.db.folded, opened = ns.db.opened,
    icons = ns.db.profIcons, tabs = ns.db.cardTabs, name = ns.me.name }
  local shots, problems = {}, {}
  GetCoinTextureString = Coins
  -- Rime is a mage; her race isn't on file, so her tab wears the mage icon (demo rows tell the truth)
  ns.db.chars = { ["Rime-Realm"] = { name = "Rime", class = "MAGE" } }
  ns.db.profIcons = nil   -- (the game's own profession icons, not the test world's)
  ns.me.name = "Kaldares"
  for _, st in ipairs(Posting(ns)) do
    local list = st.list()
    for _, e in ipairs(list) do
      -- resale rows carry no skill colors (Core.lua, ConsiderForSale)
      if e.sale then e.yellowAt, e.grayAt = nil, nil end
      if st.icons and e.product and st.icons[e.product] then e.icon = st.icons[e.product] end
      for _, who in ipairs({ e.forAlt, e.mailed }) do
        if who and who ~= "sale" and who ~= "new" and not CHARACTERS[who] then problems[#problems + 1] = st.key .. ": a character named " .. who end
      end
    end
    ns.db.folded, ns.db.opened = {}, {}
    for _, key in ipairs(st.opened or {}) do ns.db.opened[key] = true end   -- (headings that start folded, open)
    C_Item = st.itemNames and {
      GetItemNameByID = function(id) return st.itemNames[id] end,
      IsItemDataCachedByID = function() return true end,
      GetItemIconByID = function() return nil end,
    } or saved.item
    c:SetWidth(st.width or 380)
    local function Shot(suffix, extra)
      local d = R.Dump(c, extra)
      d.name, d.key, d.caption, d.match, d.whatsNew, d.compare = st.key .. suffix, st.key, st.caption, st.match, st.whatsNew, st.compare
      for _, p in ipairs(FontMeasure.CardProblems(c)) do problems[#problems + 1] = st.key .. suffix .. ": " .. p end
      for _, p in ipairs(R.Check(d)) do problems[#problems + 1] = st.key .. suffix .. ": " .. p end
      shots[#shots + 1] = d
      if write then Write(st.file .. suffix, d) end
      return d
    end
    for _, compact in ipairs(st.compare and { false, true } or { false }) do
      -- the card players get: the tabbed card (issue #75), unless the state is about the long list
      ns.db.theme, ns.db.compactCard, ns.db.cardTabs = st.style or "modern", compact, st.tabs ~= false
      ns.RestyleAll()
      ns.ShowCard(list, st.zone)
      -- (a state about another tab opens it, as a player would)
      for _, t in ipairs(ns._CardTabs()) do if st.tab and t.key == st.tab and not t.open then t.button:GetScript("OnClick")(t.button) end end
      if compact then
        Shot("-compact")
        local tab = ns.db.cardTabs and ns._CardTabs()[1] or ns._Tabs()[1]
        tab.button:GetScript("OnClick")(tab.button)
        Shot("-compact-open")
      elseif st.menu then
        -- the row menu on that row, in a game with a chat, a world map and the item's link
        local row
        for _, r in ipairs(ns._Rows()) do if (r.name:GetText() or ""):find(st.menu, 1, true) then row = r end end
        local was = { ChatEdit_InsertLink, OpenWorldMap, C_Item, ns.db.rowMenu }
        ChatEdit_InsertLink = function() return true end
        OpenWorldMap = function() end
        C_Item = setmetatable({ GetItemInfo = function(id) return "Item", "|cffffffff|Hitem:" .. id .. "|h[Item]|h|r" end }, { __index = was[3] })
        ns.db.rowMenu = true
        if not (row and ns.RowMenu.Open(row)) then problems[#problems + 1] = st.key .. ": the row menu doesn't open" else
          local m = ns.RowMenu.Frame()
          local lines = { { text = m.title:GetText(), color = { 1, 0.82, 0 }, wrap = false } }
          for _, it in ipairs(ns.RowMenu.Items()) do lines[#lines + 1] = { text = it.text, color = { 1, 1, 1 }, wrap = false } end
          for _, p in ipairs(FontMeasure.CardProblems(m)) do problems[#problems + 1] = st.key .. " (menu): " .. p end
          -- (pad: where the menu's words start, so the picture shows its real room, issue #205)
          local pad = FontMeasure.Rect(m.title, m)
          Shot("", { hover = row, tooltips = { { name = "OneMoreThingRowMenu", anchor = "ANCHOR_RIGHT", lines = lines, pad = pad and pad.l } } })
          ns.RowMenu.Close()
        end
        ChatEdit_InsertLink, OpenWorldMap, C_Item, ns.db.rowMenu = was[1], was[2], was[3], was[4]
      elseif st.hover then
        local row, tips, Done = R.Hover(ns, st.hover, st.game or {})
        Shot("", { hover = row, tooltips = tips })
        Done()
      else
        Shot("")
      end
    end
  end
  -- What's new (issue #166): its own small card, from the built-in changelog lines, opened from
  -- Help as a player would; then its earlier updates opened
  if ns.WhatsNew then
    ns.db.theme = "modern"; ns.RestyleAll()
    ns.WhatsNew.Open()
    local f = ns.WhatsNew._Frame()
    local function WShot(suffix)
      local d = R.Dump(f)
      d.name, d.key, d.whatsNew = "whats-new" .. suffix, "whats-new", true
      d.caption = "After an update, the first time you log in: each change in a box, with Show me for its setting. Skipped a few? Open the earlier ones."
      d.match = { "What's new" }
      for _, p in ipairs(FontMeasure.CardProblems(f)) do problems[#problems + 1] = d.name .. ": " .. p end
      for _, p in ipairs(R.Check(d)) do problems[#problems + 1] = d.name .. ": " .. p end
      shots[#shots + 1] = d
      if write then Write("new-whats-new" .. suffix, d) end
    end
    WShot("")
    f.more:GetScript("OnClick")(f.more)
    WShot("-open")
    f:Hide()
  end
  -- The skin (issue #223, design v1): the kit every window builds from, in both themes: the
  -- header, icon tabs (the open one lit), a section with its count, a drop row with danger
  -- skulls, a medallion, the help line and the footer's two buttons (the primary in accent).
  if ns.Skin then
    local S = ns.Skin
    local effects, theme = ns.db.effects, ns.db.theme
    ns.db.effects = true
    for _, th in ipairs({ "forever", "modern" }) do
      ns.db.theme = th; ns.RestyleAll()
      local pad, gap = S.Size("space-4"), S.Size("space-2")
      local f = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
      f:SetSize(420, 336); f:SetPoint("CENTER")
      S.Window(f, S.Size("radius-lg"))
      S.Header(f, "One More Thing", "v1")
      local tabs = {}
      for i, t in ipairs({ { "INV_Misc_Book_09", "Recipes" }, { "INV_Misc_Coin_01", "Worth selling" }, { "INV_Letter_15", "Mail" } }) do
        local tab = S.Tab(f, "Interface\\Icons\\" .. t[1], t[2])
        tab:SetPoint("TOPLEFT", pad + (i - 1) * (S.Size("row-height") - gap + gap), -(pad + S.Size("control-height") + gap))
        tab:SetLit(i == 1)
        tabs[i] = tab
      end
      local lit = S.Text(f, "name", "ink")
      lit:SetPoint("LEFT", tabs[3], "RIGHT", S.Size("space-3"), 0)
      lit:SetText("Recipes")
      -- the card's groups as medallions, each with its count (the word on hover)
      local prev
      for _, m in ipairs({ { "INV_Misc_Map_01", 2, "Here now" }, { "INV_Misc_Coin_01", 1, "Worth selling" } }) do
        local med = S.Medallion(f, "Interface\\Icons\\" .. m[1], m[2], m[3])
        if prev then med:SetPoint("RIGHT", prev, "LEFT", -S.Size("space-4") - S.Size("space-2"), 0)
        else med:SetPoint("RIGHT", f, "TOPRIGHT", -pad - S.Size("space-4"), -(pad + S.Size("control-height") + gap + (S.Size("row-height") - gap) / 2)) end
        prev = med
      end
      local box = CreateFrame("Frame", nil, f)
      box:SetPoint("TOPLEFT", pad, -(pad + S.Size("control-height") + S.Size("row-height") + gap * 2))
      box:SetSize(420 - pad * 2, 164)
      S.Box(box, "radius-md", "panel", "panel", "line")
      local sec = S.Section(box, "Here now", "2 / 16")
      sec:SetPoint("TOPLEFT", S.Size("space-3"), -S.Size("space-1")); sec:SetPoint("RIGHT", box, "RIGHT", -S.Size("space-3"), 0)
      for i, r in ipairs({ { "Recipe: Rockscale Cod", "Defias Pirate, 8% drop", 18 }, { "Recipe: Murloc Fin Soup", "Murloc Oracle, 12% drop", 13 } }) do
        local row = CreateFrame("Frame", nil, box)
        row:SetPoint("TOPLEFT", S.Size("space-3"), -(S.Size("control-height") + S.Size("space-3") + (i - 1) * (S.Size("row-height") + S.Size("space-1"))))
        row:SetPoint("RIGHT", box, "RIGHT", -S.Size("space-3"), 0)
        row:SetHeight(S.Size("row-height"))
        S.Box(row, "radius-md", "panel-raised", "panel-raised", "line")
        local name = S.Text(row, "name", "ink"); name:SetPoint("TOPLEFT", S.Size("space-3"), -S.Size("space-2")); name:SetText(r[1])
        local where = S.Text(row, "meta", "muted"); where:SetPoint("TOPLEFT", name, "BOTTOMLEFT", 0, -S.Size("space-1")); where:SetText(r[2])
        local sk = S.SkullIcons(row); sk:SetPoint("RIGHT", row, "RIGHT", -S.Size("space-3"), 0)
        sk:SetLevels(r[3], 12)
      end
      local help = S.Help(box, "Skulls: the mob's level against yours.")
      help:SetPoint("BOTTOMLEFT", S.Size("space-3"), S.Size("space-2"))
      local go = S.Button(f, "Waypoints to all", true)
      go:SetPoint("BOTTOMRIGHT", -pad, pad)
      local later = S.Button(f, "Later")
      later:SetPoint("RIGHT", go, "LEFT", -gap, 0)
      local hint = S.Text(f, "help", "muted")
      hint:SetPoint("BOTTOMLEFT", pad, pad + S.Size("space-2")); hint:SetText("Click: waypoint")
      local d = R.Dump(f)
      d.name, d.key, d.whatsNew = "skin-" .. th, "skin-" .. th, true
      d.caption = "The " .. (th == "forever" and "Forever" or "Modern") .. " theme: the kit every window builds from."
      d.match = { "Effects", "rounded" }
      for _, p in ipairs(FontMeasure.CardProblems(f)) do problems[#problems + 1] = "skin-" .. th .. ": " .. p end
      for _, p in ipairs(R.Check(d)) do problems[#problems + 1] = "skin-" .. th .. ": " .. p end
      shots[#shots + 1] = d
      if write then Write("new-skin-" .. th, d) end
      f:Hide()
    end
    ns.db.effects, ns.db.theme = effects, theme
    ns.RestyleAll()
  end
  ns.HideAll()
  c:SetWidth(saved.w)
  ns.db.theme, ns.db.compactCard, ns.db.chars, ns.db.folded, ns.db.opened = saved.style, saved.compact, saved.chars, saved.folded, saved.opened
  ns.db.cardTabs, ns.me.name = saved.tabs, saved.name
  ns.RestyleAll()
  GetCoinTextureString, C_Item, ns.db.profIcons = saved.coin, saved.item, saved.icons
  return shots, problems
end

-- The test: every posting state's dump is well formed, its text lies inside the card (measured
-- by FontMeasure.CardProblems, and again from the dump itself), its tooltips have their lines,
-- and only Kaldares and Rime appear
function R.Test(ns)
  local shots, problems = PostingShots(ns, R.dir ~= nil)
  assert(#problems == 0, "the posting states draw cleanly:\n" .. table.concat(problems, "\n"))
  local byName = {}
  for _, d in ipairs(shots) do byName[d.name] = d end
  -- a known state: the mailed recipe on Rime, with its price
  local d = assert(byName["mailed"], "the mailed state")
  local saw
  for _, r in ipairs(d.regions) do
    if r.kind == "text" and r.text:find("Rime put it up for auction at", 1, true) and r.text:find("UI-GoldIcon", 1, true) then saw = true end
  end
  assert(saw, "the mailed row says Rime listed it, with the price")
  -- the recipe and what it makes, side by side: two tooltips that name different things (issue #182)
  local tips = byName["tooltips"].tooltips
  local first = tips[1] and tips[1].lines[1] and tips[1].lines[1].text
  local second = tips[2] and tips[2].lines[1] and tips[2].lines[1].text
  local function Has(tip, w) for _, l in ipairs(tip and tip.lines or {}) do if l.text:find(w, 1, true) then return true end end end
  assert(first and second and first:find("%S") and second:find("%S") and Has(tips[1], "Reagents") and not Has(tips[2], "Reagents"),
    "the recipe (with its reagents) and what it makes (without), each named: " .. tostring(first) .. " / " .. tostring(second))
  -- the row menu (issue #167): its title and every item, beside the row
  local menuShot = assert(byName["row-menu"], "the row menu state")
  local words = {}
  for _, l in ipairs(menuShot.tooltips[1].lines) do words[#words + 1] = l.text end
  local said = table.concat(words, "|")
  for _, w in ipairs({ "Longjaw Mud Snapper", "Waypoint", "Star", "Hide", "Link in chat", "Wowhead link", "Show on map" }) do
    assert(said:find(w, 1, true), "the row menu's picture has " .. w .. ": " .. said)
  end
  assert(byName["tooltips"].tooltips[1].lines[2].text:find("Reagents", 1, true), "reagents on the recipe's tooltip")
  assert(byName["compact-compact"] and byName["compact-compact-open"] and byName["compact"].style == "forever", "compact next to full, Forever style")
  -- What's new (issue #166): its title, then more of it once the earlier updates are open
  -- what a player reads, not how many text regions draw it (issue #182)
  local function Said(dd) local set = {} for _, r in ipairs(dd.regions) do if r.kind == "text" then set[r.text] = true end end return set end
  local wn, wo = assert(byName["whats-new"], "the What's new state"), assert(byName["whats-new-open"], "and opened")
  local titled
  for _, r in ipairs(wn.regions) do if r.kind == "text" and r.text == ns.T("What's new in One More Thing") then titled = true end end
  -- opened, more shows, or (when the newest notes already fill the card) it says to scroll for
  -- the rest: never tied to how long the newest release's lines are (v0.10.34's filled it, Dec 31)
  local scrollHint
  for _, r in ipairs(wo.regions) do if r.kind == "text" and r.text == ns.T("Scroll for more") then scrollHint = true end end
  local before, more = Said(wn), false
  for text in pairs(Said(wo)) do if not before[text] then more = true end end
  assert(titled and (more or scrollHint), "What's new: its title, and opening the earlier updates shows words that weren't there")
  -- a dump of a state that is drawn wrong fails the check (a line moved past the edge)
  local bad = R.Dump(ns._CardFrame())
  bad.regions[#bad.regions + 1] = { kind = "text", text = "past the edge", font = "FRIZQT__.TTF", size = 12, lines = 1, width = 80,
    height = 12, alpha = 1, boundW = false, rect = { x = bad.w - 20, y = 20, w = 80, h = 12 } }
  local found = R.Check(bad)
  assert(#found > 0 and found[#found]:find("past the edge", 1, true), "the check sees text outside the card")
  print(string.format("RENDER DUMPS PASSED: %d posting shots%s", #shots,
    R.dir and string.format(", %d sweep states written to %s", R.sweepCount, R.dir) or ""))
end
