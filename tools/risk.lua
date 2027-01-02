-- Risk tiers (Jan 1, issue #194): review depth by risk. A typo fix and a change to saved data can
-- both be five lines; they don't need the same review. The job sets a tier at the Sort step (on
-- the issue, from what it expects to touch) and again on the pull request (from what it touched),
-- as a label: risk:low, risk:medium or risk:high. The highest file wins.
--
--   low     text, pictures, wording: docs, the README, screenshots, the store page
--   medium  behavior a player sees, and the machinery that checks it: the addon's code and data,
--           translations, What's new, the test suite and tools, the rules agents follow
--   high    saved data, release, workflows, anything the guardrails name: .github/workflows,
--           .pkgmeta, RELEASING.md, the TOC, licenses, saved-data fixtures, and any diff that
--           touches the saved variables or their DEFAULTS
--
-- Review depth: low, the automated checks and a quick review. Medium, the full review lenses.
-- High, the full lenses plus Paula's explicit sign-off on the pull request before it merges.
--
-- As a module:  local R = dofile("tools/risk.lua")   (with ... = "--module")
--   R.Tier(paths, diff)       -> "low" | "medium" | "high", and the reason
--   R.Review(tier)            -> what the review needs: { checks, quick, lenses, paula }
--   R.SignedOff(comments)     -> true when Paula herself (not a job) said go on the pull request
--   R.MayMerge(tier, checksGreen, comments, labels) -> true, or false and why (needs-paula holds any tier)
-- From the shell:  lua tools/risk.lua [BASE]   (prints the label for the change from BASE, default origin/main)
local R = {}

R.TIERS = { low = 1, medium = 2, high = 3 }
R.LABELS = { low = "risk:low", medium = "risk:medium", high = "risk:high" }

-- First match wins, per file. Patterns are Lua patterns on the path from the repo root.
R.RULES = {
  { "^%.github/workflows/", "high", "a workflow" },
  { "^%.pkgmeta$", "high", "release packaging" },
  { "^RELEASING%.md$", "high", "the release steps" },
  { "%.toc$", "high", "the TOC (load order, version, saved variables)" },
  { "^LICENSE", "high", "a license" },
  { "^tests/fixtures/saved%-", "high", "saved data from older versions" },
  { "^%.github/", "medium", "the factory's settings or issue forms" },
  { "^docs/principles%.md$", "medium", "the principles every job decides from" },
  { "^docs/goals%.md$", "medium", "the measures every job decides from" },
  { "^docs/evals/", "medium", "the decision eval" },
  { "^docs/screenshots/", "low", "pictures" },
  { "^docs/", "low", "docs" },
  { "^README%.md$", "low", "the README" },
  { "^CHANGELOG%.md$", "low", "release notes wording" },
  { "%.png$", "low", "a picture" },
  { "%.tga$", "low", "a picture" },
  { "%.blp$", "low", "a picture" },
  { "%.md$", "low", "wording" },
  { ".", "medium", "code or data a player's game runs, or the suite that checks it" },
}
-- A low-path rule that still needs more: AGENTS.md and CLAUDE.md are the rules agents follow.
R.OVERRIDES = { ["AGENTS.md"] = { "medium", "the rules agents follow" }, ["CLAUDE.md"] = { "medium", "the rules agents follow" } }

-- Saved data in a diff: in the addon's own Lua files (the repo root), a changed line naming the
-- saved variables, or a hunk inside the DEFAULTS table. Tests and tools that only mention them
-- don't count (this change's own tests did, the first time it ran on itself).
function R.TouchesSaved(diff)
  local file
  for line in ((diff or "") .. "\n"):gmatch("([^\n]*)\n") do
    local path = line:match("^%+%+%+ b/(.+)$")
    if path then
      file = path
    elseif file and file:match("^[^/]+%.lua$") then
      if line:match("^@@.*@@.*DEFAULTS") then return true end
      if line:match("^[%+%-]") and not line:match("^%-%-%- ") then
        if line:find("OneMoreThingDB", 1, true) or line:find("SavedVariables", 1, true) or line:match("DEFAULTS%s*=") then
          return true
        end
      end
    end
  end
  return false
end

function R.FileTier(path)
  local o = R.OVERRIDES[path]
  if o then return o[1], o[2] end
  for _, rule in ipairs(R.RULES) do
    if path:match(rule[1]) then return rule[2], rule[3] end
  end
end

function R.Tier(paths, diff)
  local tier, why = "low", "no files"
  for _, path in ipairs(paths or {}) do
    local t, w = R.FileTier(path)
    if R.TIERS[t] > R.TIERS[tier] or why == "no files" then tier, why = t, path .. ": " .. w end
  end
  if R.TouchesSaved(diff) then tier, why = "high", "the diff touches saved data (OneMoreThingDB or its DEFAULTS)" end
  return tier, why
end

function R.Review(tier)
  assert(R.TIERS[tier], "a tier is low, medium or high")
  return { checks = true, quick = tier == "low", lenses = tier ~= "low", paula = tier == "high" }
end

-- Jobs post as Paula's account too: a job's comment carries the agent marker or the Claude Code
-- footer. Her own word is a comment without either that says go, approved or ship it.
function R.SignedOff(comments)
  for _, c in ipairs(comments or {}) do
    local body = (c.body or ""):lower()
    local job = body:find("<!-- omt-agent -->", 1, true) or body:find("generated by [claude code]", 1, true)
      or body:find("generated with [claude code]", 1, true)
    if c.user == "urbanpabs" and not job then
      local said = " " .. body:gsub("[^%w' ]", " ") .. " "
      if said:find(" go ", 1, true) or said:find(" approved ", 1, true) or said:find(" approve ", 1, true) or said:find(" ship it ", 1, true) then
        return true
      end
    end
  end
  return false
end

-- labels: the pull request's label names. A needs-paula label holds the merge at every tier, until
-- Paula's own go (Jan 2: the hourly job merged #211, a medium change labeled needs-paula, on green)
function R.MayMerge(tier, checksGreen, comments, labels)
  if not checksGreen then return false, "the test check isn't green" end
  for _, l in ipairs(labels or {}) do
    if tostring(l):lower() == "needs-paula" and not R.SignedOff(comments) then
      return false, "it's labeled needs-paula: wait for Paula's own \"go\" on the pull request, whatever its tier"
    end
  end
  if R.Review(tier).paula and not R.SignedOff(comments) then
    return false, "risk:high needs Paula's sign-off: label it needs-paula and wait for her \"go\" on the pull request"
  end
  return true
end

if ... == "--module" then return R end

-- From the shell: lua tools/risk.lua [BASE]  (the change from BASE, default origin/main, to the work tree)
local base = (...) or "origin/main"
local function run(cmd)
  local p = assert(io.popen(cmd))
  local out = p:read("*a")
  p:close()
  return out
end
local paths = {}
for line in run("git diff --name-only " .. base):gmatch("[^\n]+") do paths[#paths + 1] = line end
local tier, why = R.Tier(paths, run("git diff " .. base))
print(R.LABELS[tier] .. "  (" .. why .. ")")
