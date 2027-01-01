-- Every failure says how to pass (Jan 1, issue #195; the "four keystrokes" point). When the suite
-- fails, tests/harness.lua prints the failure and then this footer: the rule in AGENTS.md that the
-- failing test stands for, where the test is, and how to rerun it. A failure message that already
-- says how to fix it keeps saying so; the footer adds the way back to the rule.
--
-- local How = dofile("tools/howtopass.lua")
--   How.Footer(message, root) -> the "How to pass" text for a failure message (with its traceback)
local How = {}

local function read(path)
  local f = io.open(path, "rb")
  if not f then return nil end
  local s = f:read("*a")
  f:close()
  return s
end

-- The AGENTS.md rule that names issue n: its bold title, or the start of its line.
function How.Rule(agents, n)
  local best
  for line in ((agents or "") .. "\n"):gmatch("([^\n]*)\n") do
    if line:match("^%- ") and (line:find("issue #" .. n .. "[^%d]") or line:find("#" .. n .. "[%),;]")) then
      local title = line:match("^%- %*%*(.-)%*%*")
      best = title or line:sub(3, 160)
      if line:find("issue #" .. n .. "[^%d]") then break end
    end
  end
  return best
end

function How.Footer(message, root)
  message = tostring(message or "")
  root = root or ""
  local out = { "How to pass:" }
  local issue = message:match("ISSUE (%d+)") or message:match("issue #(%d+)")
  local at = message:match("tests/([%w_]+%.lua:%d+):") or message:match("(harness%.lua:%d+)")
  if issue then
    local rule = How.Rule(read(root .. "AGENTS.md"), issue)
    out[#out + 1] = "- The test stands for issue #" .. issue .. (rule and (": AGENTS.md, \"" .. rule .. "\". Read that rule first.") or ". Read the issue and its line in AGENTS.md first.")
  end
  if at then out[#out + 1] = "- The failing check is at tests/" .. at .. "." end
  if message:find("seed", 1, true) and message:find("OMT_PROP", 1, true) == nil then
    out[#out + 1] = "- A property test: rerun just it with OMT_PROP_SEED=<seed> OMT_PROP_ONLY=<character> lua tests/harness.lua."
  end
  out[#out + 1] = "- Fix the cause, not the test: a check changes only when the rule it stands for changes (AGENTS.md, Testing)."
  out[#out + 1] = "- Then rerun from the repo root: lua tests/harness.lua (it must end with NO HIDDEN ERRORS), and luacheck *.lua."
  return table.concat(out, "\n")
end

return How
