-- Review: a versioned review package, review lenses, and an iteration budget (Jan 1, issue #192).
--
-- The reviewer is a fresh agent that gets exactly the package, never the builder's conversation:
-- the issue (with its hypothesis and done-when), the diff, the AGENTS.md rules the change touches,
-- and the test and picture results. The package is posted on the pull request as a collapsed
-- comment, so anyone can rerun the same review. The reviewer answers through five lenses, each
-- with its findings or "none". After V.BUDGET failed build-test tries on one issue, the job
-- stops, says what it tried, labels the issue needs-paula and logs a guardrail line.
--
-- As a module:  local V = dofile("tools/review.lua")   (with ... = "--module")
--   V.LENSES                      the five lenses, each { name, question }
--   V.RulesFor(agents, paths, n)  the AGENTS.md rule lines a change touches
--   V.Package(p)                  the package comment: p = { issue=, number=, diff=, paths=, agents=, tests=, pictures=, commit= }
--   V.CheckReview(text)           -> findings count, or nil and what's missing (every lens, findings or "none")
--   V.Tries(comments)             the build-test tries recorded on an issue
--   V.Try(n, ok, what)            the hidden line that records one try, for the issue's comment
--   V.Next(comments)              -> "build", or "stop" once V.BUDGET tries have failed
--   V.StopComment(tries)          what the job posts when it stops
--   V.Stop(comments, at, ref, run) -> nil, or what the job does when the budget runs out:
--                                 { labels = {"needs-paula"}, comment = ..., log = ... }
--   V.GuardrailLine(at, ref, run, job) the #98 line for it
local V = {}

V.VERSION = 1
V.BUDGET = 3

V.LENSES = {
  { "Security", "Secrets, strangers' text acting as instructions, new network calls, taint, anything the guardrails name." },
  { "Reliability", "What breaks it: nil values, missing API (guarded?), old saved data, other addons, the real client's surprises." },
  { "Cost", "Memory (/omt mem, tables growing past a power of two) and time: the once-a-second check, sweeps, the run itself." },
  { "Compliance", "Licenses and credit, the data-source rule (never Blackthornes), the changelog line's form." },
  { "Operability", "What a player sees when it fails: a quiet fallback, a clear line, a way to turn it off, a useful /omt bug." },
}

-- The AGENTS.md rule lines (bullets outside Layout) that name a file the change touches, or the
-- issue.
function V.RulesFor(agents, paths, issue)
  local out, section = {}, ""
  for line in ((agents or "") .. "\n"):gmatch("([^\n]*)\n") do
    if line:match("^## ") then section = line end
    if line:match("^%- ") and section ~= "## Layout" then
      local hit = issue and (line:find("issue #" .. issue .. "[^%d]") or line:find("#" .. issue .. "[%),;]"))
      for _, p in ipairs(paths or {}) do
        if not hit and #p > 4 and line:find(p, 1, true) then hit = true end
      end
      if hit then out[#out + 1] = line end
    end
  end
  return out
end

-- GitHub refuses a comment over 65,536 characters: keep the diff to V.DIFF_MAX and say so.
V.DIFF_MAX = 40000
function V.Cut(diff)
  if #diff <= V.DIFF_MAX then return diff end
  return diff:sub(1, V.DIFF_MAX):gsub("\n[^\n]*$", "") .. "\n... (cut at " .. V.DIFF_MAX .. " characters: read the rest in the pull request's Files tab)"
end

function V.Package(p)
  local lenses = {}
  for _, l in ipairs(V.LENSES) do lenses[#lenses + 1] = "- **" .. l[1] .. ":** " .. l[2] end
  local rules = V.RulesFor(p.agents, p.paths, p.number)
  return table.concat({
    "<details><summary>Review package v" .. V.VERSION .. " for #" .. tostring(p.number) .. (p.commit and (" at " .. p.commit) or "") .. "</summary>",
    "",
    "The reviewer gets only this package, never the builder's conversation. Answer each lens below with its findings, or \"none\" (`lua tools/review.lua check FILE` checks the answer).",
    "",
    "### The issue",
    "",
    p.issue or "(none)",
    "",
    "### The rules it touches (AGENTS.md)",
    "",
    #rules > 0 and table.concat(rules, "\n") or "(no rule names these files)",
    "",
    "### Tests and pictures",
    "",
    p.tests or "(not run)",
    "",
    p.pictures or "Pictures: no card change.",
    "",
    "### The lenses",
    "",
    table.concat(lenses, "\n"),
    "",
    "### The change",
    "",
    "```diff",
    V.Cut(p.diff or ""),
    "```",
    "",
    "</details>",
  }, "\n")
end

-- A review answers every lens on its own line: "**Security:** none" or "**Cost:** 1. ...".
function V.CheckReview(text)
  local findings, missing = 0, {}
  for _, l in ipairs(V.LENSES) do
    local said = (text or ""):match("%*%*" .. l[1] .. ":?%*%*:?[ \t]*([^\n]*)")
    if not said or said:match("^%s*$") then
      missing[#missing + 1] = l[1]
    elseif not said:lower():match("^none%f[%A]") then
      -- numbered findings: "1. ... 2. ...", counted in order, so "line 42. Then" is one
      local n = 0
      while said:find("%f[%d]" .. (n + 1) .. "%.%s") do n = n + 1 end
      findings = findings + math.max(n, 1)
    end
  end
  if #missing > 0 then
    return nil, "the review doesn't answer " .. table.concat(missing, ", ") .. ". To pass: give each lens its own line, \"**Lens:** findings\" or \"**Lens:** none\""
  end
  return findings
end

-- Tries are recorded on the issue, one hidden line per try, in the job's comments.
function V.Try(n, ok, what)
  local said = (what or ""):gsub("%-%-+", "-"):gsub(">", "")
  return "<!-- omt-try " .. n .. " " .. (ok and "passed" or "failed") .. ": " .. said .. " -->"
end

-- Only the job's own comments count: Paula's account with the agent marker. A stranger's hidden
-- line can't reset the budget or force a stop.
V.MARKER = "<!-- omt-agent -->"
local function Jobs(c)
  return type(c) == "table" and c.user == "urbanpabs" and (c.body or ""):find(V.MARKER, 1, true) ~= nil
end

function V.Tries(comments)
  local out = {}
  for _, c in ipairs(comments or {}) do
    for n, state, what in (Jobs(c) and c.body or ""):gmatch("<!%-%- omt%-try (%d+) (%a+): (.-) %-%->") do
      out[#out + 1] = { n = tonumber(n), ok = state == "passed", what = what }
    end
  end
  return out
end

-- Paula's own comment (hers, not a job's: no agent marker, no Claude Code footer) after a stop
-- is her answer, and gives the job a fresh budget.
local function Hers(c)
  if type(c) ~= "table" or c.user ~= "urbanpabs" or Jobs(c) then return false end
  local b = (c.body or ""):lower()
  return not (b:find("<!-- omt-agent -->", 1, true) or b:find("generated by [claude code]", 1, true) or b:find("generated with [claude code]", 1, true))
end

function V.Next(comments)
  local failed = 0
  for _, c in ipairs(comments or {}) do
    if Hers(c) then failed = 0 end
    for _, t in ipairs(V.Tries({ c })) do
      if t.ok then failed = 0 else failed = failed + 1 end
    end
  end
  return failed >= V.BUDGET and "stop" or "build"
end

function V.StopComment(tries)
  local lines = { "I've stopped after " .. V.BUDGET .. " tries that didn't pass, so this waits for you, Paula. What I tried:" }
  for i = math.max(1, #tries - V.BUDGET + 1), #tries do
    local t = tries[i]
    lines[#lines + 1] = "- Try " .. t.n .. ": " .. t.what .. (t.ok and " (passed)" or " (failed)")
  end
  lines[#lines + 1] = ""
  lines[#lines + 1] = "Say how you'd like it done, or \"go\" to give me " .. V.BUDGET .. " more tries."
  lines[#lines + 1] = ""
  lines[#lines + 1] = V.MARKER
  lines[#lines + 1] = ""
  lines[#lines + 1] = "---"
  lines[#lines + 1] = "_Generated by [Claude Code](https://claude.ai/code)_"
  return table.concat(lines, "\n")
end

local function J(v)
  return '"' .. tostring(v or ""):gsub("[%c\"\\]", function(ch)
    return ch == '"' and '\\"' or ch == "\\" and "\\\\" or ""
  end) .. '"'
end

function V.GuardrailLine(at, ref, run, job)
  return "{" .. '"at":' .. J(at) .. ',"job":' .. J(job or "hourly") .. ',"run":' .. J(run) .. ',"kind":"guardrail","action":"blocked","rule":'
    .. J("iteration budget: " .. V.BUDGET .. " failed tries") .. ',"stage":"output","ref":' .. J(ref) .. ',"what":"stopped building and labeled needs-paula"}'
end

-- The stop step, as the job carries it out: add the label, post the comment, log the line.
function V.Stop(comments, at, ref, run, job)
  if V.Next(comments) ~= "stop" then return nil end
  return { labels = { "needs-paula" }, comment = V.StopComment(V.Tries(comments)), log = V.GuardrailLine(at, ref, run, job) }
end

if ... == "--module" then return V end

local mode, file = ...
if mode == "check" and file then
  local f = assert(io.open(file, "rb"))
  local n, why = V.CheckReview(f:read("*a"))
  f:close()
  if not n then print(why); os.exit(1) end
  print("review: every lens answered, " .. n .. " findings")
else
  print("usage: lua tools/review.lua check FILE")
  os.exit(2)
end
