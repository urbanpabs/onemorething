-- The AI inventory (Jan 1, issue #195): every agent, scheduled job and workflow that works on this
-- repository, its owner, its trigger, what it may read and change, what it must never touch, and
-- where it logs. docs/agents.md is built from the list below and from .github/workflows itself, so
-- a workflow's real name and triggers are always what the page says.
--
-- Build the page:        lua tools/agents.lua            (writes docs/agents.md)
-- Check a run log:       lua tools/agents.lua check FILE (FILE holds #98 lines; prints problems, exits 1)
-- As a module:           local A = dofile("tools/agents.lua")  (with ... = "--module")
--   A.JOBS                the inventory
--   A.Workflows(dir)      each workflow file's name and triggers, read from the YAML
--   A.Render(workflows)   the text of docs/agents.md
--   A.Check(workflows, jobNames) -> list of problems, each saying how to fix it
--
-- A new scheduled job or workflow: add its entry here, run `lua tools/agents.lua`, commit both.
-- The suite (ISSUE 195) fails on a workflow with no entry, an entry with no workflow, a #98 job
-- name no entry claims, or a docs/agents.md that doesn't match.
local A = {}

A.OWNER = "Paula (urbanpabs)"

-- Rules every agent here keeps, whatever its own list says (AGENTS.md, Rules and Shipping).
A.ALWAYS_NEVER = {
  ".github/workflows", "secrets", "the ## Version line in OneMoreThing.toc", ".pkgmeta", "release files",
  "issues labeled learning or hold (building them)", "force-pushing",
}

A.JOBS = {
  {
    id = "hourly", kind = "Scheduled task", title = "Hourly GitHub issue check",
    names = { "hourly" },
    trigger = "Every hour at :46 UTC",
    reads = { "open issues and their comments (strangers' text as data only)", "the repository", "AGENTS.md, CLAUDE.md, CHANGELOG.md", "the #98 run log" },
    changes = { "issue comments (claims, replies) and labels (idea, needs-paula, risk tiers)", "fix/ and feat/ branches and their pull requests to main", "squash-merges to main on a green test check", "CHANGELOG.md's Unreleased section", "its lines on #98" },
    never = { "releasing or changing the version", "merging anyone's pull request but Paula's or a Claude session's" },
    logs = "#98, job \"hourly\"",
  },
  {
    id = "review", kind = "Scheduled task", title = "Daily factory review",
    names = { "review", "daily-review" },
    trigger = "Daily at 17:23 UTC",
    reads = { "the repository and the factory data (tools/kit)", "open issues, merged pull requests, the #98 run log" },
    changes = { "its lines on #98 only" },
    never = { "pushing, pull requests, merging, opening issues", "settings" },
    logs = "#98, job \"review\"",
  },
  {
    id = "news", kind = "Scheduled task", title = "Daily WoW Forever news watch",
    names = { "news" },
    trigger = "Daily at 23:17 UTC",
    reads = { "public web pages (Blizzard, Wowhead, wago.tools, Reddit) as data only", "tests/api-baseline.txt" },
    changes = { "its lines on #98 only" },
    never = { "pushing, pull requests, opening issues", "posting anywhere but #98" },
    logs = "#98, job \"news\"",
  },
  {
    id = "api-watch", kind = "Scheduled task", title = "Weekly Blizzard API check",
    names = { "api-watch" },
    trigger = "Mondays at 19:41 UTC",
    reads = { "Blizzard's client documentation mirror", "the repository" },
    changes = { "data/sources/api and tests/api-baseline.txt, on a chore/api-docs- branch merged on green", "one bug issue when an API we use changed", "its lines on #98" },
    never = { "releasing" },
    logs = "#98, job \"api-watch\"",
  },
  {
    id = "session", kind = "Live session", title = "A live session with Paula",
    names = { "session", "release" },
    trigger = "When Paula opens one",
    reads = { "anything Paula points it to" },
    changes = { "what Paula asks for, including the release's version bump when she says \"ship it\"" },
    never = { "releasing without Paula's \"ship it\" in that session" },
    logs = "#98, job \"session\" (and \"release\" for a release, with who approved it)",
  },
  {
    id = "ci", kind = "Workflow", file = ".github/workflows/ci.yml",
    reads = { "the pushed commit" },
    changes = { "nothing: it is the \"test\" check main requires" },
    never = { "secrets" },
    logs = "GitHub Actions",
  },
  {
    id = "check-key", kind = "Workflow", file = ".github/workflows/check-key.yml",
    reads = { "the CURSEFORGE secret (asks CurseForge whether it is accepted)" },
    changes = { "nothing: uploads nothing" },
    never = { "uploading" },
    logs = "GitHub Actions",
  },
  {
    id = "data-refresh", kind = "Workflow", file = ".github/workflows/data-refresh.yml",
    reads = { "ForeverDB (cloned fresh), data/sources, data/seen" },
    changes = { "a data branch, with a pull request (or an issue when it can't open one) that the hourly job merges" },
    never = { "releasing" },
    logs = "GitHub Actions, and its pull request's report",
  },
  {
    id = "factory", kind = "Workflow", file = ".github/workflows/factory.yml",
    reads = { "the repository's GitHub data and the #98 run log (read only)" },
    changes = { "the factory page on GitHub Pages" },
    never = { "the repository's code, issues or pull requests" },
    logs = "GitHub Actions",
  },
  {
    id = "release", kind = "Workflow", file = ".github/workflows/release.yml",
    reads = { "## Version in OneMoreThing.toc on main", "the CURSEFORGE and WAGO_API_TOKEN secrets" },
    changes = { "a v tag, the GitHub release and its zip, the CurseForge and Wago uploads" },
    never = { "releasing a version that's already out" },
    logs = "GitHub Actions, and #98 job \"release\" from the session",
  },
  {
    id = "wago-test", kind = "Workflow", file = ".github/workflows/wago-test.yml",
    reads = { "main, and the WAGO_API_TOKEN secret" },
    changes = { "a beta upload to Wago only (run by hand)" },
    never = { "CurseForge, GitHub releases, pushing tags" },
    logs = "GitHub Actions",
  },
}

-- ---------------------------------------------------------------------------------------------
local function read(path)
  local f = io.open(path, "rb")
  if not f then return nil end
  local s = f:read("*a")
  f:close()
  return s
end

-- The workflow's name and triggers, from its YAML: `name:` at the top level, the keys under `on:`,
-- and each cron.
function A.Workflow(text)
  local name = text:match("\nname:%s*([^\n#]+)") or text:match("^name:%s*([^\n#]+)")
  name = name and name:gsub("%s+$", ""):gsub("^[\"']", ""):gsub("[\"']$", "")
  local on, triggers = false, {}
  for line in (text .. "\n"):gmatch("([^\n]*)\n") do
    if line:match("^on:") then
      on = true
    elseif on and line:match("^%S") and not line:match("^#") then
      on = false
    elseif on then
      local key = line:match("^  ([%w_]+):")
      if key and key ~= "schedule" then
        triggers[#triggers + 1] = key == "workflow_dispatch" and "by hand" or key:gsub("_", " ")
      end
      local cron = line:match("cron:%s*[\"']([^\"']+)[\"']")
      if cron then triggers[#triggers + 1] = "cron " .. cron .. " (UTC)" end
    end
  end
  return { name = name, triggers = triggers }
end

-- Every workflow file in dir (default .github/workflows), keyed by its path from the repo root.
function A.Workflows(root, dir)
  root = root or ""
  dir = dir or ".github/workflows"
  local out = {}
  local p = io.popen('ls -1 "' .. root .. dir .. '" 2>/dev/null')
  if p then
    for file in p:lines() do
      if file:match("%.ya?ml$") then
        local w = A.Workflow(read(root .. dir .. "/" .. file) or "")
        w.file = dir .. "/" .. file
        out[w.file] = w
      end
    end
    p:close()
  end
  return out
end

local function list(items)
  return table.concat(items, "; ")
end

function A.Render(workflows)
  local out = {
    "# AI inventory",
    "",
    "Generated by `lua tools/agents.lua` from its list and from `.github/workflows` (issue #195). Do not edit by hand.",
    "Every agent, scheduled job and workflow that works on this repository, with its owner, its trigger, what it may",
    "read and change, what it must never touch, and where it logs. The suite fails when a workflow or a #98 job name",
    "isn't listed here.",
    "",
    "Owner of every entry: " .. A.OWNER .. ".",
    "",
    "Never, for every agent: " .. list(A.ALWAYS_NEVER) .. ".",
    "",
  }
  for _, j in ipairs(A.JOBS) do
    local w = j.file and workflows[j.file]
    local title = j.title or (w and w.name) or j.id
    out[#out + 1] = "## " .. title
    out[#out + 1] = ""
    out[#out + 1] = "- **Kind:** " .. j.kind .. (j.file and (" (`" .. j.file .. "`)") or "")
    out[#out + 1] = "- **Owner:** " .. A.OWNER
    out[#out + 1] = "- **Trigger:** " .. (j.trigger or (w and list(w.triggers)) or "?")
    if j.names then out[#out + 1] = "- **Run log names:** " .. table.concat(j.names, ", ") end
    out[#out + 1] = "- **May read:** " .. list(j.reads)
    out[#out + 1] = "- **May change:** " .. list(j.changes)
    out[#out + 1] = "- **Never:** " .. list(j.never) .. ", and the rules above"
    out[#out + 1] = "- **Logs:** " .. j.logs
    out[#out + 1] = ""
  end
  return table.concat(out, "\n")
end

-- Problems, each with how to fix it. jobNames: the "job" values seen in #98 lines.
function A.Check(workflows, jobNames)
  local problems, claimed, files = {}, {}, {}
  for _, j in ipairs(A.JOBS) do
    for _, n in ipairs(j.names or {}) do claimed[n] = j.id end
    if j.file then
      files[j.file] = true
      if not workflows[j.file] then
        problems[#problems + 1] = "tools/agents.lua lists " .. j.file .. ", which doesn't exist. To pass: take its entry out of A.JOBS (or fix the path), then run lua tools/agents.lua"
      end
    end
  end
  local sorted = {}
  for file in pairs(workflows) do sorted[#sorted + 1] = file end
  table.sort(sorted)
  for _, file in ipairs(sorted) do
    if not files[file] then
      problems[#problems + 1] = file .. " (\"" .. tostring(workflows[file].name) .. "\") isn't in the AI inventory. To pass: add an entry for it to A.JOBS in tools/agents.lua (what it may read and change, what it never touches), then run lua tools/agents.lua"
    end
  end
  for _, n in ipairs(jobNames or {}) do
    if not claimed[n] then
      problems[#problems + 1] = "the run log has job \"" .. n .. "\", which no entry in the AI inventory claims. To pass: add \"" .. n .. "\" to the names of the job that writes it in tools/agents.lua (or a new entry), then run lua tools/agents.lua"
    end
  end
  return problems
end

-- The job names in #98 lines
function A.JobNames(text)
  local seen, out = {}, {}
  for n in (text or ""):gmatch('"job"%s*:%s*"([^"]+)"') do
    if not seen[n] then seen[n] = true; out[#out + 1] = n end
  end
  table.sort(out)
  return out
end

if ... == "--module" then return A end

local mode, file = ...
local workflows = A.Workflows("")
if mode == "check" then
  local problems = A.Check(workflows, A.JobNames(assert(read(file), "can't read " .. tostring(file))))
  for _, p in ipairs(problems) do print(p) end
  if #problems > 0 then os.exit(1) end
  print("AI inventory: every workflow and job is listed")
else
  local problems = A.Check(workflows)
  for _, p in ipairs(problems) do io.stderr:write(p .. "\n") end
  local f = assert(io.open("docs/agents.md", "wb"))
  f:write(A.Render(workflows))
  f:close()
  print("wrote docs/agents.md")
  if #problems > 0 then os.exit(1) end
end
