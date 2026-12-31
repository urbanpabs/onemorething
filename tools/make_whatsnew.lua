-- Builds WhatsNewData.lua, the lines the "What's new" card shows (issue #166), from CHANGELOG.md.
--
--   lua tools/make_whatsnew.lua          (from the repo root: rewrites WhatsNewData.lua)
--
-- It reads the released "## vX.Y.Z" sections only (never "## Unreleased"), newest first, and
-- keeps the newest KEEP of them, each line as written. Run it whenever CHANGELOG.md's released
-- sections change: the release turns "## Unreleased" into the new version's heading, then runs
-- this. The harness fails until WhatsNewData.lua matches CHANGELOG.md, and names this command.
-- No network: the lines are built into the addon.
--
-- A line is `- **Short title:** One plain sentence. (thanks, name)` (issue #174, Paula: "we
-- definitely need to be cleaner and more succinct"): a title of 1 to 4 words, a sentence of 20
-- words at most that ends like one, then the credit in brackets. The release notes (CurseForge,
-- GitHub) are CHANGELOG.md as written, credit and all; the card gets the title and the sentence.
-- Check lists every line from v0.10.34 on (and Unreleased) that isn't in that form; lines older
-- than v0.10.34 are exempt and stay as written.
local KEEP = 10   -- releases kept: enough for a player who skipped a few months of updates
local FIRST_CHECKED = { 0, 10, 34 }   -- the first release written this way
local TITLE_MAX, SENTENCE_MAX = 4, 20
local FORMAT = "- **Short title:** One plain sentence. (thanks, name)"

local function Count(s) local n = 0 for _ in s:gmatch("%S+") do n = n + 1 end return n end

-- A line can name its box's icon (issue #188): `- **Title** [icon: Interface\Icons\Name]: sentence.`
-- (a bare name means Interface\Icons\Name). It must be in data/icons.txt, the icons checked
-- against the game's own art (python3 tools/make_icons.py); a line with none shows the
-- setting's icon, or the pin.
local ICONS_FILE, ICONS_TOOL = "data/icons.txt", "python3 tools/make_icons.py"
local function IconPath(name)
    name = name:gsub("^%s+", ""):gsub("%s+$", ""):gsub("/", "\\")
    if not name:find("\\", 1, true) then name = "Interface\\Icons\\" .. name end
    return name
end

-- the line's parts (without "- "): title, sentence, credit, icon; nil when it has no title
local function Split(line)
    local title, rest = line:match("^%*%*([^*]-):%*%*%s+(.-)%s*$")
    local icon
    if not title then
        title, icon, rest = line:match("^%*%*([^*]-)%*%*%s*%[icon:%s*([^%]]-)%s*%]:%s+(.-)%s*$")
        if not title then return nil end
        icon = IconPath(icon)
    end
    local sentence, credit = rest:match("^(.-[%.!%?][\"']?)%s+(%b())$")
    if not sentence then sentence = rest end
    return title, sentence, credit and credit:sub(2, -2), icon
end

-- data/icons.txt's text as a set of lowercase paths (the game's paths ignore case)
local function Known(text)
    local set = {}
    for line in ((text or "") .. "\n"):gmatch("([^\n]*)\n") do
        line = line:gsub("\r$", ""):gsub("^%s+", ""):gsub("%s+$", "")
        if line ~= "" and not line:match("^#") then set[line:lower()] = true end
    end
    return set
end

local function Checked(v)
    if v == "Unreleased" then return true end
    local a, b, c = v:match("^(%d+)%.(%d+)%.(%d+)$")
    local p = { tonumber(a), tonumber(b), tonumber(c) }
    for i = 1, 3 do if p[i] ~= FIRST_CHECKED[i] then return p[i] > FIRST_CHECKED[i] end end
    return true
end

-- Every line that isn't in the form, with how to fix it. known (Known's set): an icon a line
-- names must be in it.
local function Check(changelog, known)
    local problems, section, n = {}, nil, 0
    for line in (changelog .. "\n"):gmatch("([^\n]*)\n") do
        n = n + 1
        line = line:gsub("\r$", "")
        if line:match("^## ") then
            local v = line:match("^## v(%d+%.%d+%.%d+)%s*$") or (line:match("^## Unreleased%s*$") and "Unreleased")
            section = v and Checked(v) and v or nil
        elseif section and line:match("^%- ") then
            local where = string.format("CHANGELOG.md line %d (%s)", n, section == "Unreleased" and "Unreleased" or "v" .. section)
            local title, sentence, _, icon = Split(line:sub(3))
            if icon and known and not known[icon:lower()] then
                problems[#problems + 1] = string.format("%s names the icon %s, which isn't in %s, the icons checked against the game's own art. Pick one the game has and run %s (it checks it and adds it), or leave the icon out for the pin: %s",
                    where, icon, ICONS_FILE, ICONS_TOOL, line)
            end
            if not title then
                problems[#problems + 1] = where .. " has no short title. Write it as: " .. FORMAT
                    .. " (a title of 1 to 4 words, a sentence of 20 words at most, the credit in brackets at the end): " .. line
            else
                local tw, sw = Count(title), Count(sentence)
                if tw < 1 or tw > TITLE_MAX then
                    problems[#problems + 1] = string.format("%s: the title \"%s\" is %d words; keep it to 1 to 4 words. Format: %s", where, title, tw, FORMAT)
                end
                if sw > SENTENCE_MAX then
                    problems[#problems + 1] = string.format("%s: the sentence is %d words; keep it to 20 words at most (a player reads it in two seconds; details go in the setting's tooltip). Format: %s", where, sw, FORMAT)
                end
                if not sentence:match("[%.!%?][\"']?$") then
                    problems[#problems + 1] = where .. ": end the sentence with a period, then the credit in brackets. Format: " .. FORMAT
                end
            end
        end
    end
    return problems
end

local function Build(changelog)
    local releases, current = {}, nil
    for line in (changelog .. "\n"):gmatch("([^\n]*)\n") do
        line = line:gsub("\r$", "")
        if line:match("^## ") then
            current = nil
            local v = line:match("^## v(%d+%.%d+%.%d+)%s*$")
            if v and #releases < KEEP then
                current = { version = v, lines = {} }
                releases[#releases + 1] = current
            end
        elseif current and line:match("^%- ") then
            -- "|" starts a code in the game's text, so "||" draws one bar
            local text = line:sub(3):gsub("%s+$", "")
            local title, sentence, _, icon = Split(text)
            if title then
                current.lines[#current.lines + 1] = { title = (title:gsub("|", "||")), text = (sentence:gsub("|", "||")), icon = icon }
            else
                current.lines[#current.lines + 1] = (text:gsub("|", "||"))   -- (older lines, as written)
            end
        end
    end
    local out = {
        "-- Generated by tools/make_whatsnew.lua from CHANGELOG.md. Never edit by hand; rebuild with:",
        "--   lua tools/make_whatsnew.lua",
        "-- The \"What's new\" card's lines (issue #166): each release's changelog lines, newest first.",
        "-- They are English, as written in the changelog, and not ns.T strings; the card's own words are.",
        "-- From v0.10.34 on each is a title and one sentence, without the credit (issue #174),",
        "-- and the icon the line names, if any (issue #188).",
        "",
        "local ADDON, ns = ...",
        "",
        "ns.WHATS_NEW = {",
    }
    for _, rel in ipairs(releases) do
        if #rel.lines > 0 then
            out[#out + 1] = string.format("    { version = %q, lines = {", rel.version)
            for _, l in ipairs(rel.lines) do
                if type(l) == "table" and l.icon then
                    out[#out + 1] = string.format("        { title = %q, text = %q, icon = %q },", l.title, l.text, l.icon)
                elseif type(l) == "table" then
                    out[#out + 1] = string.format("        { title = %q, text = %q },", l.title, l.text)
                else
                    out[#out + 1] = string.format("        %q,", l)
                end
            end
            out[#out + 1] = "    } },"
        end
    end
    out[#out + 1] = "}"
    return table.concat(out, "\n") .. "\n"
end

if ... == "--module" then return Build, Check, Known end   -- (the harness checks the built file and the lines)

local f = assert(io.open("CHANGELOG.md"), "run from the repo root: CHANGELOG.md not found")
local text = f:read("*a")
f:close()
local kf = assert(io.open(ICONS_FILE), "run from the repo root: " .. ICONS_FILE .. " not found")
local known = Known(kf:read("*a"))
kf:close()
local problems = Check(text, known)
for _, p in ipairs(problems) do io.stderr:write("make_whatsnew: " .. p .. "\n") end
local built = Build(text)
local out = assert(io.open("WhatsNewData.lua", "w"))
out:write(built)
out:close()
local n = 0
for _ in built:gmatch("\n    { version = ") do n = n + 1 end
print(string.format("make_whatsnew: WhatsNewData.lua has %d releases", n))
if #problems > 0 then os.exit(1) end   -- (built anyway; the suite fails until the lines are fixed)
