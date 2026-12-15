-- What changed between two builds of Data.lua, in plain words, for the weekly data refresh.
-- Usage: lua tools/data_report.lua old/Data.lua Data.lua
local function load(path)
  local ns = {}
  assert(loadfile(path))("OneMoreThing", ns)
  return ns.SEED
end
local old, new = load(arg[1]), load(arg[2])

local function VendorRecipes(S)
  local out = {}
  for npc, v in pairs(S.vendors) do
    for _, r in ipairs(v[4]) do
      local item = S.items[r[1]]
      out[npc .. ":" .. r[1]] = string.format("%s at %s", item and item[1] or ("item " .. r[1]), v[1])
    end
  end
  return out
end
local function Skills(S)
  local out = {}
  for _, sp in pairs(S.spells) do out[sp[1]] = sp[3] end
  return out
end
local function Count(t) local n = 0 for _ in pairs(t) do n = n + 1 end return n end

local ov, nv = VendorRecipes(old), VendorRecipes(new)
local added, removed = {}, {}
for k, label in pairs(nv) do if not ov[k] then added[#added + 1] = label end end
for k, label in pairs(ov) do if not nv[k] then removed[#removed + 1] = label end end
table.sort(added); table.sort(removed)
local os_, ns_ = Skills(old), Skills(new)
local skills = {}
for name, req in pairs(ns_) do
  if os_[name] and os_[name] ~= req then skills[#skills + 1] = string.format("%s: %d -> %d", name, os_[name], req) end
end
table.sort(skills)

local function List(title, list)
  print(string.format("**%s: %d**", title, #list))
  for i = 1, math.min(#list, 25) do print("- " .. list[i]) end
  if #list > 25 then print(string.format("- and %d more", #list - 25)) end
  print("")
end
print(string.format("Vendors %d -> %d, trainers %d -> %d, mobs with recipe drops %d -> %d", Count(old.vendors), Count(new.vendors),
  Count(old.trainers), Count(new.trainers), Count(old.drops or {}), Count(new.drops or {})))
print("")
List("Vendor recipes added", added)
List("Vendor recipes removed", removed)
List("Trainer skills changed", skills)

-- The data audit (issue #23): what Forever's own client data corrected in this build
do
  local f = io.open(os.getenv("AUDIT_FILE") or "data/audit.txt")
  if f then
    print("**Checked against Forever's own client data** (data/audit.txt):")
    for line in f:lines() do
      local kind, n, what = line:match("^(%a+) (%d+)  # (.*)$")
      if kind then print(string.format("- %s: %s", what, n)) end
      local checked = line:match("^checked (%d+)$")
      if checked then print("- Recipe rows checked: " .. checked) end
    end
    f:close()
    print("")
  end
end
