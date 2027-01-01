-- The run trace (Jan 1, issue #193): every change records which run made it and who authorized
-- it, at the point of change, so anyone can answer "which run, which issue, who approved, what
-- changed" from GitHub and #98 alone, with no chat history.
--
-- A pull request body from a job ends with a trace block:
--
--   ```trace
--   job: hourly
--   run: session_01...            (the session or workflow run ID)
--   issue: #193
--   authorized: Paula, by opening #193   (or: Paula, "ship it" in session ..., with a link)
--   started: 2027-01-01T17:46:32Z
--   checks: lua tests/harness.lua (NO HIDDEN ERRORS), luacheck *.lua
--   ```
--
-- Every #98 line carries "run" (the same ID); a release line also carries "approved_by" and
-- "where" (the session, or a link to the comment where Paula approved).
--
-- As a module:  local T = dofile("tools/trace.lua")   (with ... = "--module")
--   T.Block(fields)     -> the block to put in a pull request body
--   T.Parse(body)       -> the block's fields, or nil
--   T.CheckPR(body)     -> list of problems, each saying how to pass
--   T.CheckLine(line)   -> list of problems for one #98 JSON line
-- From the shell:
--   lua tools/trace.lua pr FILE    (a pull request body; exits 1 with what's missing)
--   lua tools/trace.lua log FILE   (#98 lines; checks every line dated from T.SINCE on)
local T = {}

T.FIELDS = { "job", "run", "issue", "authorized", "started", "checks" }
-- Lines before this were written before the trace existed, and are exempt.
T.SINCE = "2027-01-01T18:00:00Z"

function T.Block(f)
  local out = { "```trace" }
  for _, k in ipairs(T.FIELDS) do
    assert(f[k] and f[k] ~= "", "a trace needs " .. k)
    out[#out + 1] = k .. ": " .. f[k]
  end
  out[#out + 1] = "```"
  return table.concat(out, "\n")
end

function T.Parse(body)
  local block = (body or ""):gsub("\r", ""):match("```trace\n(.-)\n```")
  if not block then return nil end
  local f = {}
  for line in (block .. "\n"):gmatch("([^\n]*)\n") do
    local k, v = line:match("^%s*([%w_]+):%s*(.-)%s*$")
    if k and v ~= "" then f[k:lower()] = v end
  end
  return f
end

function T.CheckPR(body)
  local f = T.Parse(body)
  if not f then
    return { "no trace block. To pass: end the pull request body with T.Block's ```trace block (job, run, issue, authorized, started, checks): see tools/trace.lua" }
  end
  local problems = {}
  for _, k in ipairs(T.FIELDS) do
    if not f[k] then problems[#problems + 1] = "the trace block has no \"" .. k .. "\". To pass: add a line \"" .. k .. ": ...\" to it" end
  end
  if f.issue and not f.issue:match("#%d+") and f.issue:lower() ~= "none" then
    problems[#problems + 1] = "the trace's issue is \"" .. f.issue .. "\". To pass: name it as #<number> (or none, for a change no issue asked for)"
  end
  if f.started and not f.started:match("^%d%d%d%d%-%d%d%-%d%dT%d%d:%d%d") then
    problems[#problems + 1] = "the trace's started time isn't UTC ISO 8601. To pass: write it like 2027-01-01T17:46:32Z"
  end
  return problems
end

local function field(line, k)
  return line:match('"' .. k .. '"%s*:%s*"([^"]*)"')
end

function T.CheckLine(line)
  local problems = {}
  if not line:match("^%s*{") then return problems end
  local at = field(line, "at") or ""
  if at < T.SINCE then return problems end
  local job = field(line, "job") or "?"
  if not field(line, "run") or field(line, "run") == "" then
    problems[#problems + 1] = "a " .. job .. " line at " .. at .. " has no \"run\". To pass: add \"run\":\"<session or run ID>\", the same ID as its pull requests' trace"
  end
  if job == "release" then
    for _, k in ipairs({ "approved_by", "where" }) do
      if not field(line, k) or field(line, k) == "" then
        problems[#problems + 1] = "the release line at " .. at .. " has no \"" .. k .. "\". To pass: add \"approved_by\":\"Paula\" and \"where\":\"<the session, or a link to her comment>\""
      end
    end
  end
  return problems
end

function T.CheckLog(text)
  local problems = {}
  for line in ((text or "") .. "\n"):gmatch("([^\n]*)\n") do
    for _, p in ipairs(T.CheckLine(line)) do problems[#problems + 1] = p end
  end
  return problems
end

if ... == "--module" then return T end

local mode, file = ...
local f = io.open(file or "", "rb")
if not f or (mode ~= "pr" and mode ~= "log") then
  print("usage: lua tools/trace.lua pr|log FILE")
  os.exit(2)
end
local text = f:read("*a")
f:close()
local problems = mode == "pr" and T.CheckPR(text) or T.CheckLog(text)
for _, p in ipairs(problems) do print(p) end
if #problems > 0 then os.exit(1) end
print("trace: complete")
