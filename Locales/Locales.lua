-- The player's language (issue #43). Our own words are looked up by their English text:
-- ns.T("Play a soft ping") gives the player's language when we have it, and the English
-- otherwise, so a missing translation shows English, never a key or an error.
-- Locales/enUS.lua lists every string we show; deDE, esES and frFR translate them.
-- Names from the game (recipes, items, zones) already come in the player's language.

local ADDON, ns = ...

local Locale = { strings = {} }
ns.Locale = Locale

-- Clients that read another language's translations
local SAME_AS = { enGB = "enUS", esMX = "esES" }

function Locale.Register(code, strings)
    Locale.strings[code] = strings
end

-- The game client's language, as one of ours where it shares one
function Locale.Client()
    local code = (type(GetLocale) == "function" and GetLocale()) or "enUS"
    if type(code) ~= "string" then code = "enUS" end
    return SAME_AS[code] or code
end

-- The language our words show in: the client's, unless "Show it in English" is ticked
function Locale.Active()
    if Locale.override then return Locale.override end
    if ns.db and ns.db.english then return "enUS" end
    return Locale.Client()
end

-- Is there a translation into the client's language? (The English setting shows only then.)
function Locale.Translated()
    local code = Locale.Client()
    return code ~= "enUS" and Locale.strings[code] ~= nil
end

-- For tests: show one language whatever the client is (nil goes back to the client's)
function Locale.Set(code) Locale.override = code end

-- Our words in the player's language. With more arguments, the text is a format
-- ("Reopen key: %s"); a translation whose format doesn't fit falls back to English.
function ns.T(text, ...)
    local code = Locale.Active()
    local strings = Locale.strings[code]
    local out = strings and strings[text]
    if out == nil and Locale.OnMissing then Locale.OnMissing(text, code) end   -- (tests)
    if type(out) ~= "string" or out == "" then out = text end
    if select("#", ...) == 0 then return out end
    local ok, formatted = pcall(string.format, out, ...)
    if ok then return formatted end
    ok, formatted = pcall(string.format, text, ...)
    return ok and formatted or text
end
