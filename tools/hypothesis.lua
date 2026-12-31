-- The hypothesis check (Dec 31, issue #183; docs/principles.md 27). Before building an issue, the
-- hourly job asks: does the issue (its body or any comment) state what we believe will happen and
-- how we'll know? If not, the job writes one as its first comment (with its claim), and builds only
-- once it is there. Bug fixes keep their own test too: a test that fails without the fix.
--
-- The form: "We believe <change> will <result>. We'll know because <measure or check>."
--
-- Use as a module:  local H = dofile("tools/hypothesis.lua")
--   H.Find(text)          -> the hypothesis sentence, or nil
--   H.Next(issue)         -> "skip", "write" or "build" for { labels = {...}, body = "...", comments = {"..."} }
--   H.Draft(change, result, measure) -> the sentence to post
--   H.Experiment(line)    -> true, or nil and what's wrong, for a #98 "kind":"experiment" line
-- Or from the shell:      lua tools/hypothesis.lua issue.txt   (prints "build" or "write")
local H = {}

-- Labels whose issues the hourly job never builds, so they need no hypothesis from it.
H.SKIP_LABELS = { ["factory-log"] = true, learning = true, hold = true, idea = true }

H.RESULTS = { confirmed = true, wrong = true, unclear = true }

local function plain(text)
  -- one line, lower case, curly quotes made straight, markdown emphasis dropped
  text = (text or ""):gsub("\r", ""):gsub("\226\128\153", "'"):gsub("[%*_`]", "")
  return text:gsub("%s+", " "):lower()
end

function H.Find(text)
  local s = plain(text)
  local a = s:find("we believe ", 1, true)
  while a do
    local rest = s:sub(a)
    local will = rest:find(" will ", 1, true)
    local know = rest:find("we'll know because ", 1, true) or rest:find("we will know because ", 1, true)
    if will and know and will < know then
      local stop = rest:find("[%.!]%s", know) or #rest
      local found = rest:sub(1, stop)
      -- the measure must say something
      if found:match("because%s+%S+") then return found end
    end
    a = s:find("we believe ", a + 1, true)
  end
end

function H.Next(issue)
  for _, label in ipairs(issue.labels or {}) do
    if H.SKIP_LABELS[label] then return "skip" end
  end
  if H.Find(issue.body) then return "build" end
  for _, c in ipairs(issue.comments or {}) do
    if H.Find(c) then return "build" end
  end
  return "write"
end

function H.Draft(change, result, measure)
  assert(change and result and measure, "a hypothesis needs the change, the result and the measure")
  return string.format("We believe %s will %s. We'll know because %s.", change, result, measure)
end

-- A #98 line: {"at":…,"job":…,"kind":"experiment","ref":"#n","hypothesis":"…","result":"confirmed|wrong|unclear","saw":"…"}
H.EXPERIMENT_FIELDS = { "at", "job", "kind", "ref", "hypothesis", "result", "saw" }

function H.Experiment(line)
  for _, field in ipairs(H.EXPERIMENT_FIELDS) do
    if not line:find('"' .. field .. '"%s*:%s*"[^"]+"') then return nil, "missing " .. field end
  end
  if not line:find('"kind"%s*:%s*"experiment"') then return nil, "kind is not experiment" end
  local result = line:match('"result"%s*:%s*"([^"]+)"')
  if not H.RESULTS[result] then return nil, "result must be confirmed, wrong or unclear, not " .. result end
  if not H.Find(line:match('"hypothesis"%s*:%s*"([^"]+)"')) then
    return nil, "hypothesis is not in the form We believe ... will ... We'll know because ..."
  end
  return true
end

-- From the shell: a text file with the issue's body and comments; a first line "labels: a, b" is optional.
if arg and arg[0] and arg[0]:match("hypothesis%.lua$") and arg[1] then
  local f = assert(io.open(arg[1]))
  local text = f:read("*a")
  f:close()
  local labels = {}
  local first = text:match("^labels:([^\n]*)")
  for label in (first or ""):gmatch("[%w%-]+") do labels[#labels + 1] = label end
  print(H.Next({ labels = labels, body = text }))
end

return H
