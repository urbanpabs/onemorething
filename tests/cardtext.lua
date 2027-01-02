-- Card text fits its space, measured the way the game draws it (Paula, issue #42: "text overran
-- the card in game, and our tests didn't catch it, because the harness guesses text widths").
-- Loaded by tests/harness.lua once the card, FakeTooltip and HoverRow exist. The rule, checked by
-- FontMeasure.CardProblems (tests/fontmeasure.lua): every line of text on the card stays inside
-- its line, inside the card's border, and clear of buttons and other lines.
local ns = ...

-- Check the card as it is and at every scroll position of "Show all"; returns the problems
function CardTextProblems(where)
  local c = ns._CardFrame()
  local out = {}
  local function Check(at)
    if Render then Render.Sweep(ns, c, at) end   -- (its picture, when tools/posting_images.sh asks)
    for _, p in ipairs(FontMeasure.CardProblems(c)) do out[#out + 1] = at .. ": " .. p end
  end
  Check(where)
  ns._ShowAll(true)
  Check(where .. ", showing all")
  local lastTop
  for step = 1, 200 do
    ns._Scroll(-1)
    local D = ns._CardDrawn()
    local top = D[1] and (D[1].kind .. tostring(D[1].e and (D[1].e.recipe or D[1].e.prof) or D[1].text) .. #D) or ""
    if top == lastTop then break end
    lastTop = top
    Check(where .. ", scrolled " .. step)
  end
  ns._ShowAll(false)
  return out
end

local c = ns._CardFrame()
local savedW, savedStyle, savedCompact, savedTabs = c._w, ns.db.cardStyle, ns.db.compactCard, ns.db.cardTabs
c:SetWidth(380)   -- the narrowest card: the hardest case

-- A long recipe name and a long NPC name (the widest in the data) on the narrowest card: each
-- line is cut to fit with "…", and the row's tooltip still says all of it
do
  ns.db.cardStyle, ns.db.compactCard = "modern", false
  ns.RestyleAll()
  local long = { kind = "vendor", recipe = "Enchant 2H Weapon - Mighty Healing Power", name = "Formula: Enchant 2H Weapon - Mighty Healing Power",
    prof = "Enchanting", rank = 290, req = 300, ready = false, reqSure = true, who = "Quartermaster Miranda Breechlock", cost = "6g", limited = true,
    itemID = 999042, mapID = 1453, x = 0.5, y = 0.5, ignoreKey = "issue42", quality = 1, only = "Quartermaster Miranda Breechlock" }
  ns.ShowCard({ long }, "Stormwind City")
  local problems = FontMeasure.CardProblems(c)
  assert(#problems == 0, "a long recipe and NPC name fit the card:\n" .. table.concat(problems, "\n"))
  local row = ns._Rows()[1]
  local name, sub = row.name:GetText(), row.sub:GetText()
  assert(name:find("…", 1, true) and name:find("Enchant 2H Weapon", 1, true), "the name is cut with an ellipsis: " .. name)
  assert(name:find(ns.ONLY_ICON, 1, true), "the gem after a cut name stays: " .. name)
  assert(sub:find("…", 1, true), "the line under it is cut with an ellipsis: " .. sub)
  -- the tooltip has all of it: the game's own for the recipe, and the whole line under it
  for _, game in ipairs({ { items = { [999042] = { long.name, "Use: Teaches you how to make it." } } }, {} }) do
    local tt = FakeTooltip(game)
    HoverRow("Enchant 2H Weapon")
    local text = tt.Text()
    assert(text:find(long.recipe, 1, true), "the whole recipe name in the tooltip: " .. text)
    assert(text:find(long.who, 1, true), "the whole NPC name in the tooltip: " .. text)
    assert(text:find("limited", 1, true), "the whole line under it in the tooltip: " .. text)
    row:GetScript("OnLeave")(row)
    tt.Restore()
  end
  -- a name that fits stays whole, and no extra tooltip line
  local short = { kind = "vendor", recipe = "Elixir of Wisdom", prof = "Alchemy", rank = 100, req = 90, ready = true, who = "Ulthir",
    mapID = 1457, x = 0.5, y = 0.5, ignoreKey = "issue42b", quality = 1 }
  ns.ShowCard({ short }, "Darnassus")
  row = ns._Rows()[1]
  assert(not row.name:GetText():find("…", 1, true) and not row.sub:GetText():find("…", 1, true), "short lines stay whole")
  local tt = FakeTooltip({})
  HoverRow("Elixir of Wisdom")
  local n = 0
  for _, l in ipairs(tt.lines) do if tostring(l):find("Ulthir", 1, true) then n = n + 1 end end
  assert(n == 2, "no copy of a line that fits: " .. tt.Text())   -- ("Sold by Ulthir" and the waypoint line)
  row:GetScript("OnLeave")(row)
  tt.Restore()
  ns.HideAll()
  print("ISSUE 42 PASSED")
end

-- THE CARD TEXT SWEEP: every layout (sections, rows per section, folds, Show all and every scroll
-- position), full and compact, in both styles, with the widest names in the data on every row
do
  local S = ns.SEED
  local function Widest(list, font)
    local best, bestW = list[1], -1
    for _, s in ipairs(list) do
      local w = FontMeasure.Width({ _font = font }, s)
      if w > bestW then best, bestW = s, w end
    end
    return best
  end
  local recipes, npcs = {}, {}
  for _, it in pairs(S.items) do recipes[#recipes + 1] = ns.RecipeFromItemName(it[1]) end
  for _, sp in pairs(S.spells) do recipes[#recipes + 1] = sp[1] end
  for _, kind in ipairs({ "vendors", "trainers", "drops" }) do for _, v in pairs(S[kind]) do npcs[#npcs + 1] = v[1] end end
  table.sort(recipes); table.sort(npcs)
  local longRecipe, longNpc = Widest(recipes, "GameFontHighlight"), Widest(npcs, "GameFontDisableSmall")
  local SECTIONS = {
    { prof = "Leatherworking", extra = { unsold = true, listedAt = 123456, listedMargin = 12345 } },   -- (issue #73: "listed at about", muted)
    { prof = "Enchanting", extra = { ready = false, req = 150 } },
    { prof = "Blacksmithing", extra = { forAlt = "Rime", alts = { { name = "Rime", rank = 100 } } } },
    { prof = "Engineering", extra = { forAlt = "new", newChar = true, alts = {} } },
    { prof = "Alchemy", extra = { forAlt = "sale", sale = true, alts = {}, margin = 12345, about = true, tryOne = true } },   -- (issue #73: "try one first")
    { prof = "Tailoring", extra = { kind = "drop", dungeon = "The Temple of Atal'Hakkar" } },
    { prof = "First Aid", extra = { forAlt = "Rime", later = true, alts = { { name = "Rime", rank = 10 } }, req = 200 } },
    { prof = "Cooking", extra = { forAlt = "Rime", mailed = "Rime", mailStatus = "auctioned", mailPrice = 123456, alts = { { name = "Rime", rank = 100 } } } },
    -- four more characters, so the tabbed card (#75) has every tab, "Other characters" too, on the narrowest card
    { prof = "Fishing", extra = { forAlt = "Wwwwwwwwwwww", alts = { { name = "Wwwwwwwwwwww", rank = 100 } } } },
    { prof = "Mining", extra = { forAlt = "Mmmmmmmmmmmm", alts = { { name = "Mmmmmmmmmmmm", rank = 100 } } } },
    { prof = "Skinning", extra = { forAlt = "Nyx", alts = { { name = "Nyx", rank = 100 } } } },
    { prof = "Herbalism", extra = { forAlt = "Bram", alts = { { name = "Bram", rank = 100 } } } },
  }
  local function MakeList(mask, perSection)
    local list, n = {}, 0
    for i, sec in ipairs(SECTIONS) do
      if mask % 2 ^ i >= 2 ^ (i - 1) then
        for k = 1, perSection do
          n = n + 1
          -- the widest names, a skill color, a price, limited stock, the gem: everything a row can carry
          local e = { kind = "vendor", recipe = (k % 2 == 1) and longRecipe or (sec.prof .. " Recipe " .. n), prof = sec.prof, rank = 100, req = 50,
            ready = true, who = longNpc, cost = "12g 34s 56c", limited = true, only = (k == 1) and longNpc or nil,
            yellowAt = 120, grayAt = 160, mapID = 1453, x = 0.5, y = 0.5, ignoreKey = "textsweep" .. n, quality = 2 }
          for key, v in pairs(sec.extra) do e[key] = v end
          list[#list + 1] = e
        end
      end
    end
    return list
  end
  local masks = {}
  local all = 2 ^ #SECTIONS - 1
  masks[#masks + 1] = all
  for i = 1, #SECTIONS do masks[#masks + 1] = 2 ^ (i - 1) end
  local problems, layouts = {}, 0
  local savedChars = ns.db.chars
  local seen = {}
  local function Add(list)
    for _, p in ipairs(list) do
      local what = p:match(": (\".*)$") or p
      if not seen[what] and #problems < 30 then seen[what] = true; problems[#problems + 1] = p end
    end
  end
  -- the card's name in the tabbed card's banner: the widest a character's first name can be (12)
  local savedName = ns.me.name
  ns.me.name = "Wwwwwwwwwwww"
  -- { tabbed (#75), compact, row icons (#214) }
  local MODES = { { false, false }, { false, true }, { true, false }, { true, true }, { false, false, true }, { true, false, true }, { true, true, true } }
  local savedIcons = ns.db.rowIcons
  for _, style in ipairs({ "modern", "forever" }) do
    ns.db.cardStyle = style
    ns.RestyleAll()
    for _, mode in ipairs(MODES) do
      local tabbed, compact, icons = mode[1], mode[2], mode[3] or false
      ns.db.cardTabs, ns.db.compactCard, ns.db.rowIcons = tabbed, compact, icons
      for _, perSection in ipairs({ 1, 8 }) do
        for _, mask in ipairs(masks) do
          for _, foldAll in ipairs({ false, true }) do
            wipe(ns.db.folded); wipe(ns.db.opened)
            local list = MakeList(mask, perSection)
            for _, e in ipairs(list) do
              local where = e.sale and "sale" or e.later and "later" or e.newChar and "new" or e.forAlt and "alt" or e.dungeon and "dungeon" or (e.ready and "ready" or "soon")
              local key = where .. ":" .. e.prof
              if where == "later" then ns.db.opened[key] = not foldAll or nil elseif foldAll then ns.db.folded[key] = true end
            end
            ns.ShowCard(list, "The Temple of Atal'Hakkar")
            local where = string.format("%s, %s%s%s, sections %d, %d each%s", style, tabbed and "tabs, " or "", icons and "icons, " or "", compact and "compact" or "full", mask, perSection, foldAll and ", folded" or "")
            if tabbed then
              if Render then Render.Sweep(ns, c, where .. ", the banner") end
              for _, p in ipairs(FontMeasure.CardProblems(c)) do Add({ where .. ", the banner: " .. p }) end
              layouts = layouts + 1
              for i, tab in ipairs(ns._CardTabs()) do
                if tab.entries then
                  local b = ns._CardTabs()[i].button
                  if not ns._CardTabs()[i].open then b:GetScript("OnClick")(b) end
                  Add(CardTextProblems(where .. ", " .. tab.key .. " open")); layouts = layouts + 1
                  if compact then b:GetScript("OnClick")(b) end
                end
              end
            elseif compact then
              if Render then Render.Sweep(ns, c, where .. ", the bar") end
              for _, p in ipairs(FontMeasure.CardProblems(c)) do Add({ where .. ", the bar: " .. p }) end
              layouts = layouts + 1
              for _, tab in ipairs(ns._Tabs()) do
                tab.button:GetScript("OnClick")(tab.button)
                local found = CardTextProblems(where .. ", " .. tab.key .. " open")
                Add(found); layouts = layouts + 1
                tab.button:GetScript("OnClick")(tab.button)
              end
            else
              Add(CardTextProblems(where)); layouts = layouts + 1
            end
          end
        end
      end
      -- the preview: one of everything the card can say
      ns.db.chars = { ["Rime-Realm"] = { name = "Rime" } }   -- (the names the pictures use: Kaldares and Rime)
      ns.ShowDemo()
      local where = string.format("%s, %s%s%s, the preview", style, tabbed and "tabs, " or "", icons and "icons, " or "", compact and "compact" or "full")
      if tabbed then
        for i, tab in ipairs(ns._CardTabs()) do
          if tab.entries then
            local b = ns._CardTabs()[i].button
            if not ns._CardTabs()[i].open then b:GetScript("OnClick")(b) end
            Add(CardTextProblems(where .. ", " .. tab.key .. " open")); layouts = layouts + 1
            if compact then b:GetScript("OnClick")(b) end
          end
        end
      elseif compact then
        for _, tab in ipairs(ns._Tabs()) do
          tab.button:GetScript("OnClick")(tab.button)
          Add(CardTextProblems(where .. ", " .. tab.key .. " open")); layouts = layouts + 1
          tab.button:GetScript("OnClick")(tab.button)
        end
      else
        Add(CardTextProblems(where)); layouts = layouts + 1
      end
      ns.db.chars = savedChars
    end
  end
  ns.db.cardStyle, ns.db.compactCard, ns.db.cardTabs, ns.db.rowIcons = savedStyle, savedCompact, savedTabs, savedIcons
  ns.me.name = savedName
  ns.RestyleAll()
  wipe(ns.db.folded); wipe(ns.db.opened)
  ns.HideAll()
  assert(#problems == 0, #problems .. "+ lines run past their space on the card:\n" .. table.concat(problems, "\n"))
  print("CARD TEXT SWEEP: " .. layouts .. " layouts checked, widest recipe \"" .. longRecipe .. "\", widest NPC \"" .. longNpc .. "\"")
end
c:SetWidth(savedW)
