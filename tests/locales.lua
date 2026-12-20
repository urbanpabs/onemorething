-- The player's language (Paula, issue #43: "many Forever players can't read the card").
-- Loaded by tests/harness.lua once the settings sweep exists. The rules:
--  * every string we show is listed in Locales/enUS.lua, and every language has all of them,
--    with the same %s and color codes, so no player ever sees a key or a broken line;
--  * an untranslated client gets English, esMX gets the Spanish, and a missing or broken
--    translation falls back to English instead of an error;
--  * "Show it in English" relabels the open page at once, shows only on translated clients,
--    and does nothing when it's off;
--  * the whole settings sweep passes in every language, measured with the game's fonts.
local ns = ...
local Locale = ns.Locale
assert(Locale and ns.T, "a locale module with one lookup function")

local LANGS = { "deDE", "esES", "frFR" }
local NAMES = { enUS = "English", deDE = "German", esES = "Spanish", frFR = "French" }

-- 1. Every language has every string, and nothing that isn't one of ours
local function Specifiers(s)
  local out = {}
  for spec in s:gmatch("%%[%-%d%.]*[sdif%%]") do out[#out + 1] = spec end
  return table.concat(out, " ")
end
local function Count(s, pattern) local n = 0 for _ in s:gmatch(pattern) do n = n + 1 end return n end
local en = Locale.strings.enUS
assert(en, "English is registered")
local enCount = 0
for key, v in pairs(en) do
  enCount = enCount + 1
  assert(v == true, "enUS lists keys only (true): " .. key)
  assert(not key:find("\226\128\148"), "no em dashes in our words: " .. key)
end
for _, code in ipairs(LANGS) do
  local t = Locale.strings[code]
  assert(t, code .. " is registered")
  for key in pairs(en) do
    local s = t[key]
    assert(type(s) == "string" and s:find("%S"), string.format("%s has no translation for %q", code, key))
    assert(Specifiers(s) == Specifiers(key), string.format("%s: %q keeps the same %%s as %q", code, s, key))
    assert(Count(s, "|c") == Count(key, "|c") and Count(s, "|r") == Count(key, "|r"), code .. ": same color codes in " .. s)
    assert(Count(s, '"') % 2 == 0, code .. ": quotes come in pairs in " .. s)
    assert(not s:find("\226\128\148"), code .. ": no em dashes in " .. s)
    assert((key:match("^%s*") == s:match("^%s*")), code .. ": keeps the leading spaces of " .. key)
  end
  for key in pairs(t) do assert(en[key], code .. " translates a string we don't show: " .. key) end
end
print(string.format("LOCALES: %d strings, all translated in %s", enCount, table.concat(LANGS, ", ")))

-- 2. Which language: the client's, English when there is none, Spanish for esMX
local savedGetLocale = GetLocale
local function Client(code) GetLocale = function() return code end; Locale.Set(nil) end
Client("deDE"); assert(Locale.Active() == "deDE" and ns.T("Clear") == "Löschen", "a German client reads German")
Client("esMX"); assert(Locale.Active() == "esES" and ns.T("Clear") == "Borrar", "esMX reads the Spanish")
Client("enGB"); assert(ns.T("Clear") == "Clear", "enGB reads English")
Client("ptBR"); assert(ns.T("Clear") == "Clear", "an untranslated client gets English")
assert(ns.T("Reopen key: %s", "F5") == "Reopen key: F5", "formats in the fallback too")
GetLocale = nil; Locale.Set(nil); assert(ns.T("Clear") == "Clear", "no GetLocale at all: English")
GetLocale = function() return nil end; assert(ns.T("Clear") == "Clear", "GetLocale without an answer: English")
-- a missing line shows English, never the key or nothing
Client("deDE")
local de = Locale.strings.deDE
local kept = de["Clear"]; de["Clear"] = nil
assert(ns.T("Clear") == "Clear", "a missing German line shows English")
de["Clear"] = ""; assert(ns.T("Clear") == "Clear", "an empty German line shows English")
de["Clear"] = kept
-- a translation whose format doesn't fit falls back to English, without an error
local keptKey = de["Reopen key: %s"]; de["Reopen key: %s"] = "Taste: %d"
assert(ns.T("Reopen key: %s", "F5") == "Reopen key: F5", "a broken format falls back to English")
de["Reopen key: %s"] = keptKey
assert(ns.T("Reopen key: %s", "F5") == "Taste: F5", "and formats in German")
print("ISSUE 43 LANGUAGE CHOICE PASSED")

-- 3. "Show it in English": on a translated client only, at once, nothing when off
local L = ns.SettingsLayout
local C = L.controls
assert(L.english and C, "the English setting is on the settings page")
assert(ns.db.english == false, "off by default")
Client("deDE")
L.Open("look")
assert(L.english:IsShown(), "German client: Look has \"Show it in English\"")
assert(L.english.label._text == "Auf Englisch anzeigen", "in German: " .. tostring(L.english.label._text))
assert(C.preview._text == "Karte ansehen" and L.sectionButtons[6].label._text ~= "Help", "the page reads German: " .. tostring(C.preview._text))
L.Open("popups")
assert(not L.english:IsShown(), "only in its own section")
L.Open("look")
L.english:SetChecked(true); L.english:GetScript("OnClick")(L.english)
assert(ns.db.english == true and Locale.Active() == "enUS", "ticked: English")
assert(C.preview._text == "Preview the card" and L.sectionButtons[6].label._text == "Help", "the open page reads English at once: " .. tostring(C.preview._text))
assert(L.english:IsShown(), "still there to untick")
L.english:SetChecked(false); L.english:GetScript("OnClick")(L.english)
assert(ns.db.english == false and C.preview._text == "Karte ansehen", "unticked: German again")
Client("enUS"); ns.panel:Refresh()
assert(not L.english:IsShown(), "English client: no English setting, and no gap (it's last in its section)")
assert(C.preview._text == "Preview the card", "English client reads English")
L.Open("popups")
print("ISSUE 43 ENGLISH SETTING PASSED")

-- 4. Every language: every string resolves, and the settings page fits, measured in the game's fonts
local missing = {}
Locale.OnMissing = function(text, code)
  if Locale.strings[code] then missing[#missing + 1] = code .. ": " .. text end
end
local function Hover(f)
  local enter = f and f:GetScript("OnEnter")
  if not enter then return end
  local tt = FakeTooltip()
  enter(f)
  assert(tt.shown and tt.Text():find("%S"), "a tooltip shows")
  tt.Restore()
end
local function ButtonsFit(lang)
  for name, c in pairs(C) do
    if c._kind == "Button" and type(c._text) == "string" and c._text ~= "" and (c._w or 0) > 32 then
      local w = FontMeasure.Width(c, c._text)
      assert(w <= c._w - 8, string.format("%s: the %s button's \"%s\" is %.0f wide, the button %d", lang, name, c._text, w, c._w))
    end
  end
end
local function EverySectionFits(lang)
  for _, def in ipairs(ns.SETTINGS_SECTIONS) do
    L.Open(def.key)
    for name, c in pairs(C) do
      if c._shown and type(c.label) == "table" and not c.autoLabel and c.label._w and c.label._w > 0 then
        assert(c.label:GetStringWidth() <= c.label._w + 0.5, string.format("%s: \"%s\" (%s) is %.0f wide, its room %d",
          lang, tostring(c.label._text), name, c.label:GetStringWidth(), c.label._w))
      end
      if c._shown then Hover(c) end
    end
    Hover(L.sectionButtons[1])
    ButtonsFit(lang)
  end
  -- "Later, for other characters: up to" (issue #57): its widest values fit their box, and the
  -- whole row stays inside the narrowest page
  local later = L.laterAhead
  for _, v in ipairs({ ns.T("all"), "+275" }) do
    local w = FontMeasure.Width(later.value, v)
    assert(w <= later.value._w, string.format("%s: the later value \"%s\" is %.0f wide, its box %d", lang, v, w, later.value._w))
  end
  print(string.format("%s: \"%s\" %.0f of %d", lang, later.label._text, later.label:GetStringWidth(), later.label._w))
  local narrowest = SETTINGS_CANVASES[#SETTINGS_CANVASES][1]
  assert(16 + 24 + later._w <= narrowest - 16, lang .. ": the later setting stays on the narrowest page (the page check sees the rest, #58)")
  -- the reopen key's button while it waits for a key
  local waiting = ns.T("Press a key or button...")
  assert(FontMeasure.Width(C.key, waiting) <= C.key._w - 8, lang .. ": the key button fits " .. waiting)
  L.Open("characters"); ns.db.forNew = true; ns.panel:Refresh()
  Hover(C.watchToggle)
  ns.db.forNew = false
  L.Open("popups")
  Hover(C.key)
  -- a long key name is cut to fit its button, and its tooltip says all of it (#58)
  GetBindingKey, GetBindingText = function() return "SHIFT-MOUSEWHEELDOWN" end, function() return "Shift-Mouse Wheel Down" end
  ns.panel:Refresh()
  assert(FontMeasure.Width(C.key, C.key._text) <= C.key._w - 8 and C.key._text:find("\226\128\166$"), lang .. ": a long key is cut to fit: " .. C.key._text)
  local tt = FakeTooltip(); C.key:GetScript("OnEnter")(C.key)
  assert(tt.Text():find("Shift-Mouse Wheel Down", 1, true), lang .. ": the tooltip says the whole key: " .. tt.Text())
  tt.Restore()
  GetBindingKey, GetBindingText = nil, nil
  ns.panel:Refresh()
  C.unhide:GetScript("OnClick")(C.unhide)
end
for _, code in ipairs({ "enUS", "deDE", "esES", "frFR" }) do
  Client(code)
  ns.panel:Refresh()
  SettingsSweep(NAMES[code])
  EverySectionFits(NAMES[code])
  -- "Show it in English" ticked: English words on every section, the setting there to untick (#58)
  if code ~= "enUS" then
    ns.db.english = true; Locale.Set(nil)
    for _, def in ipairs(ns.SETTINGS_SECTIONS) do
      L.Open(def.key)
      SETTINGS_PAGE_FITS("Show it in English ticked")
      if def.key == "look" then assert(L.english:IsShown() and C.preview._text == "Preview the card", "English words, the setting there to untick") end
    end
    ns.db.english = false; Locale.Set(nil); L.Open("popups")
  end
  -- the credits keep the sources' own words (ForeverDB.net asks for "Data from ForeverDB.net")
  assert(ns.CREDITS:find("Data from ForeverDB.net", 1, true), "the required credit stays as asked")
end
Locale.OnMissing = nil
assert(#missing == 0, "strings shown without a line in Locales:\n" .. table.concat(missing, "\n"))
Client("enUS"); ns.panel:Refresh()
GetLocale = savedGetLocale

-- 5. The store page says what it does in each language
local toc = io.open("OneMoreThing.toc"):read("*a")
for _, code in ipairs({ "deDE", "esES", "esMX", "frFR" }) do
  assert(toc:find("## Notes%-" .. code .. ": %S"), "the TOC describes the addon in " .. code)
end
print("ISSUE 43 PASSED")
