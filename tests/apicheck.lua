-- Every game API the addon calls must exist in WoW Forever's client (issue #41, Paula, Dec 14:
-- "use the tools Blizzard makes available"). Idea learned from reading WowSim by Photronix2020
-- (ideas only, our own code).
--
-- The list of what exists comes from Blizzard's own API documentation for the Forever client,
-- kept in data/sources/api (see its README for the build and where it came from). What the addon
-- calls comes from its own compiled code: Lua compiles every file, and the bytecode names every
-- global it reads (GETGLOBAL) and every field read from a C_ namespace or Enum. Events come from
-- what the addon registers in the fake game while the suite runs.
--
-- A name the documentation doesn't have fails the check, unless the addon checks that it exists
-- before using it ("guarded": `if X then`, `X and X()`, `pcall(X, ...)`), or it is one of the
-- old FrameXML globals below, which the generated documentation doesn't cover.
local ROOT = ...
local M = {}
ApiCheck = M

local DOCS = ROOT .. "data/sources/api/Blizzard_APIDocumentationGenerated/"

-- Lua itself and the game's Lua additions (string and table helpers, error handlers)
local LUA = {}
for name in ([[_G _VERSION assert collectgarbage error getmetatable setmetatable ipairs pairs next pcall
  xpcall print rawequal rawget rawset select tonumber tostring type unpack string table math
  coroutine bit date time loadstring getfenv setfenv
  strsplit strjoin strtrim strlower strupper strlen strsub strfind strmatch strrep strbyte strchar
  gsub gmatch format tinsert tremove tContains wipe sort floor ceil abs min max mod sqrt random
  debugstack geterrorhandler seterrorhandler securecall issecure hooksecurefunc]]):gmatch("%S+") do
  LUA[name] = true
end

-- Old FrameXML and client globals the generated documentation doesn't list. Each one is in
-- Forever's interface code (github.com/Ketho/wow-ui-source-forever, 1.60.1 build 71309); add a
-- name here only after finding it there. Names the client doesn't have stay off this list, so
-- the addon must guard them (InterfaceOptions_AddCategory, IsAddOnLoaded and others are gone).
local FRAMEXML = {}
for name in ([[
  CreateFrame UIParent GameTooltip SlashCmdList     -- the client itself; used all over Blizzard's code
  DEFAULT_CHAT_FRAME                                 -- Blizzard_ChatFrameBase/Shared/ChatFrameUtil.lua
  UISpecialFrames                                    -- Blizzard_UIParentPanelManager/Shared/UIParentPanelManager.lua
  ChatFontNormal                                     -- Blizzard_Fonts_Shared/Shared/Fonts.xml
  GameTooltip_Hide                                   -- Blizzard_GameTooltip/Mainline/GameTooltip.lua
  Settings                                           -- Blizzard_Settings (the settings panel's API)
  GetCVar SetCVar                                    -- Blizzard_SharedXMLBase/CvarUtil.lua, wrapping C_CVar
]]):gsub("%-%-[^\n]*", ""):gmatch("%S+") do FRAMEXML[name] = true end

-- Widget methods written in Lua by Blizzard's interface code rather than the C API
local METHODS = {
  SetBackdrop = true, SetBackdropColor = true, SetBackdropBorderColor = true,   -- BackdropTemplateMixin, Blizzard_SharedXML/Backdrop.lua
}

-- Events the generated documentation leaves out, each seen in Forever's own interface code
local EVENTS = {
  CRAFT_SHOW = true,     -- Blizzard_Game/Classic/EventRouting.lua
}

-- Events older clients have and Forever doesn't (none of them appear in Forever's interface code).
-- The addon registers them inside pcall for older clients, so they're "guarded"; each names the
-- event or hook that does its job in Forever, and that one must be registered too.
local LEGACY_EVENTS = {
  LEARNED_SPELL_IN_TAB = "LEARNED_SPELL_IN_SKILL_LINE",    -- renamed in the 11.0 client
  AUCTION_OWNED_LIST_UPDATE = "OWNED_AUCTIONS_UPDATED",     -- the old auction house
  CRAFT_UPDATE = "CRAFT_SHOW",
  NEW_AUCTION_UPDATE = false,   -- the old sell slot; Forever's posts are caught by hooking C_AuctionHouse.PostItem
}

---------------------------------------------------------------------------------------------
-- What Blizzard limits (issue #71): each documented function and event carries flags like
-- HasRestrictions, IsProtectedFunction, SecretArguments or SecretReturns. Everything on an entry
-- but its name, shape and notes, as "Key=value" in a sorted, comma-separated string.
---------------------------------------------------------------------------------------------
local NOT_A_LIMIT = { Name = true, Type = true, LiteralName = true, Arguments = true, Returns = true, Payload = true,
  Documentation = true, MayReturnNothing = true, SynchronousEvent = true, UniqueEvent = true }
function M.Restrictions(entry)
  local out = {}
  for k, v in pairs(entry) do
    if type(k) == "string" and not NOT_A_LIMIT[k] and type(v) ~= "table" then out[#out + 1] = k .. "=" .. tostring(v) end
  end
  table.sort(out)
  return #out > 0 and table.concat(out, ",") or "none"
end

---------------------------------------------------------------------------------------------
-- What Forever's client has: functions, namespaces, events, enums and widget methods
---------------------------------------------------------------------------------------------
function M.LoadDocs()
  local api = { funcs = {}, namespaces = {}, events = {}, enums = {}, methods = {}, files = 0, flags = {} }
  local toc = assert(io.open(DOCS .. "Blizzard_APIDocumentationGenerated.toc"), "missing API documentation")
  -- (the documentation names default values like Enum.X.Y and Constants.Z: any name reads as
  -- a placeholder, so the files load without the game around them)
  local anything = setmetatable({}, {})
  local mt = getmetatable(anything)
  mt.__index = function() return anything end
  for _, op in ipairs({ "__add", "__sub", "__mul", "__div", "__mod", "__pow", "__unm", "__concat", "__call" }) do
    mt[op] = function() return anything end
  end
  local env = setmetatable({ APIDocumentation = {} }, { __index = function() return anything end })
  function env.APIDocumentation:AddDocumentationTable(t)
    if t.Type == "ScriptObject" then
      for _, f in ipairs(t.Functions or {}) do api.methods[f.Name] = true end
    else
      if t.Namespace then api.namespaces[t.Namespace] = true end
      for _, f in ipairs(t.Functions or {}) do
        local name = t.Namespace and (t.Namespace .. "." .. f.Name) or f.Name
        api.funcs[name] = true
        api.flags[name] = M.Restrictions(f)
      end
    end
    for _, e in ipairs(t.Events or {}) do
      api.events[e.LiteralName] = true
      api.flags["event:" .. e.LiteralName] = M.Restrictions(e)
    end
    for _, tb in ipairs(t.Tables or {}) do
      if tb.Type == "Enumeration" then api.enums[tb.Name] = true end
    end
  end
  for line in toc:lines() do
    local file = line:match("^%s*([%w_]+%.lua)%s*$")
    if file then
      local chunk = assert(loadfile(DOCS .. file))
      setfenv(chunk, env)
      chunk()
      api.files = api.files + 1
    end
  end
  toc:close()
  return api
end

---------------------------------------------------------------------------------------------
-- What the addon reads: a small reader for Lua 5.1 bytecode (string.dump of each file)
---------------------------------------------------------------------------------------------
local OP_GETGLOBAL, OP_GETTABLE, OP_SETGLOBAL, OP_SELF, OP_TEST, OP_TESTSET, OP_CALL = 5, 6, 7, 11, 26, 27, 28
-- instructions that don't write register A: SETGLOBAL SETUPVAL SETTABLE JMP EQ LT LE TEST
-- TAILCALL RETURN SETLIST CLOSE
local NO_WRITE = { [7] = true, [8] = true, [9] = true, [22] = true, [23] = true, [24] = true, [25] = true,
  [26] = true, [29] = true, [30] = true, [34] = true, [35] = true }

local function Reader(s)
  local pos = 1
  local r = {}
  local intSize, sizeT, numSize
  function r.byte() local b = s:byte(pos); pos = pos + 1; return b end
  function r.uint(n)
    local v, mul = 0, 1
    for i = 0, n - 1 do v = v + s:byte(pos + i) * mul; mul = mul * 256 end
    pos = pos + n
    return v
  end
  function r.int() return r.uint(intSize) end
  function r.str()
    local len = r.uint(sizeT)
    if len == 0 then return nil end
    local v = s:sub(pos, pos + len - 2)
    pos = pos + len
    return v
  end
  function r.header()
    assert(s:sub(1, 4) == "\27Lua" and s:byte(5) == 0x51, "not Lua 5.1 bytecode")
    assert(s:byte(7) == 1, "big-endian bytecode is not supported")
    intSize, sizeT, numSize = s:byte(8), s:byte(9), s:byte(11)
    assert(s:byte(10) == 4, "unexpected instruction size")
    pos = 13
  end
  function r.skip(n) pos = pos + n end
  function r.num() r.skip(numSize) end
  return r
end

local function ReadFunction(r, out)
  local fn = { code = {}, k = {}, lines = {} }
  r.str()                          -- source
  r.int(); r.int()                 -- lines defined
  r.byte(); r.byte(); r.byte(); r.byte()
  for i = 1, r.int() do fn.code[i] = r.uint(4) end
  for i = 1, r.int() do
    local t = r.byte()
    if t == 1 then r.byte(); fn.k[i - 1] = true
    elseif t == 3 then r.num(); fn.k[i - 1] = 0
    elseif t == 4 then fn.k[i - 1] = r.str()
    else fn.k[i - 1] = nil end
  end
  local protos = {}
  for i = 1, r.int() do protos[i] = ReadFunction(r, out) end
  for i = 1, r.int() do fn.lines[i] = r.int() end
  for i = 1, r.int() do r.str(); r.int(); r.int() end      -- locals
  for i = 1, r.int() do r.str() end                        -- upvalue names
  out[#out + 1] = fn
  return fn
end

local floor = math.floor
local function Decode(i)
  return i % 64, floor(i / 64) % 256, floor(i / 8388608) % 512, floor(i / 16384) % 512, floor(i / 16384)
end

-- Every global read, global written and namespace field read in a chunk of Lua source.
-- Each use: { name, line, guarded }.
function M.Uses(source, chunkname)
  local f = assert(loadstring(source, chunkname))
  local r = Reader(string.dump(f))
  r.header()
  local fns = {}
  ReadFunction(r, fns)
  local uses, sets = {}, {}
  for _, fn in ipairs(fns) do
    local reg = {}            -- register -> the global name or namespace field it holds
    local n = #fn.code
    for pc = 1, n do
      local op, a, b, c, bx = Decode(fn.code[pc])
      local name, viaG
      if op == OP_GETGLOBAL then
        name = fn.k[bx]
      elseif op == OP_GETTABLE and reg[b] and c >= 256 and type(fn.k[c - 256]) == "string" then
        local base = reg[b]
        -- `_G.X` is a deliberate lookup of something that may not be there (Collections.lua
        -- falls back to it and checks the type before calling), so it counts as guarded
        if base == "_G" then name = fn.k[c - 256]; viaG = true
        elseif base:match("^C_[%w_]+$") or base == "Enum" then name = base .. "." .. fn.k[c - 256] end
      elseif op == OP_SETGLOBAL then
        sets[fn.k[bx]] = true
      end
      -- whatever this instruction writes over no longer holds a global
      if op == OP_CALL or op == 37 or op == 3 then          -- CALL, VARARG, LOADNIL: A and up
        for k in pairs(reg) do if k >= a then reg[k] = nil end end
      elseif op == OP_SELF then
        reg[a], reg[a + 1] = nil, nil
      elseif not NO_WRITE[op] then
        reg[a] = nil
      end
      if name then
        reg[a] = name
        -- guarded: tested right away (`if X`, `X and`), or handed straight to pcall
        local guarded = viaG or false
        local nop, na, nb = Decode(fn.code[pc + 1] or 0)
        if (nop == OP_TEST and na == a) or (nop == OP_TESTSET and nb == a) then guarded = true end
        if a > 0 and reg[a - 1] == "pcall" then guarded = true end
        uses[#uses + 1] = { name = name, line = fn.lines[pc] or 0, guarded = guarded }
      end
    end
  end
  return uses, sets
end

---------------------------------------------------------------------------------------------
-- The check
---------------------------------------------------------------------------------------------
local function TocFiles()
  local list = {}
  for line in io.lines(ROOT .. "OneMoreThing.toc") do
    local file = line:match("^([^#].-%.lua)%s*$")
    if file then list[#list + 1] = (file:gsub("\\", "/")) end
  end
  return list
end

local function ReadFile(path)
  local fh = assert(io.open(ROOT .. path, "rb"))
  local s = fh:read("*a")
  fh:close()
  return s
end

-- Is `name` something Forever has? Returns "ok", "guarded" or nil (a problem).
function M.Known(api, name, ownGlobals, guardedNames)
  local ns, field = name:match("^([%w_]+)%.([%w_]+)$")
  if ns == "Enum" then
    if api.enums[field] then return "ok" end
  elseif ns then
    if api.funcs[name] then return "ok" end
    -- constants and tables in a namespace aren't functions; only a namespace we know of counts
  else
    if name == "Enum" or LUA[name] or FRAMEXML[name] or api.funcs[name] or api.namespaces[name] or ownGlobals[name] then return "ok" end
    if name:match("^SLASH_") or name:match("^BINDING_") then return "ok" end
  end
  if guardedNames[name] then return "guarded" end
  return nil
end

-- Check a set of files (path -> source). Returns problems, guarded names, and how many it checked.
function M.CheckSources(api, sources, ownGlobals)
  ownGlobals = ownGlobals or {}
  local all = {}
  for path, src in pairs(sources) do
    local uses, sets = M.Uses(src, "@" .. path)
    for k in pairs(sets) do ownGlobals[k] = true end
    all[path] = uses
  end
  local problems, guarded, checked, seenGuard = {}, {}, {}, {}
  for _, uses in pairs(all) do
    for _, u in ipairs(uses) do if u.guarded then seenGuard[u.name] = true end end
  end
  for path, uses in pairs(all) do
    for _, u in ipairs(uses) do
      checked[u.name] = true
      local verdict = M.Known(api, u.name, ownGlobals, seenGuard)
      if verdict == "guarded" then
        guarded[u.name] = true
      elseif not verdict then
        problems[#problems + 1] = string.format("%s:%d %s", path, u.line, u.name)
      end
    end
  end
  table.sort(problems)
  local n = 0
  for _ in pairs(checked) do n = n + 1 end
  return problems, guarded, n, checked
end

function M.Run()
  local api = M.LoadDocs()
  assert(api.files > 500 and api.funcs["C_Timer.After"] and api.events["MERCHANT_SHOW"],
    "API documentation didn't load as expected")

  -- 1. A made-up call fails; the same call behind an existence check is "guarded"
  local own = {}
  local p = M.CheckSources(api, { ["fake.lua"] = "local x = GetForeverRecipeMagic(1)\nC_Timer.Nope(1)" }, own)
  local both = table.concat(p, " ")
  assert(#p == 2 and both:find("C_Timer.Nope", 1, true) and both:find("GetForeverRecipeMagic", 1, true),
    "a call Forever doesn't have should fail the check: " .. table.concat(p, ", "))
  local p2, g2 = M.CheckSources(api, { ["fake.lua"] =
    "if GetForeverRecipeMagic then GetForeverRecipeMagic(1) end\n" ..
    "local ok = pcall(C_Timer.Nope, 1)\nlocal t = C_Timer.After and C_Timer.After(1, print)" }, {})
  assert(#p2 == 0 and g2["GetForeverRecipeMagic"] and g2["C_Timer.Nope"],
    "a guarded call should be reported as guarded: " .. table.concat(p2, ", "))
  local p3 = M.CheckSources(api, { ["fake.lua"] = "local e = Enum.ItemQuality.Poor\nlocal z = Enum.NotAnEnum" }, {})
  assert(#p3 == 1 and p3[1]:find("Enum.NotAnEnum"), "an unknown Enum should fail: " .. table.concat(p3, ", "))

  -- 2. The addon itself: every file the TOC loads. The embedded libraries' globals are ours too.
  local sources, own2 = {}, {}
  for _, path in ipairs(TocFiles()) do
    if path:match("^Libs/") then
      local _, sets = M.Uses(ReadFile(path), "@" .. path)
      for k in pairs(sets) do own2[k] = true end
    else
      sources[path] = ReadFile(path)
    end
  end
  local problems, guarded, n, used = M.CheckSources(api, sources, own2)
  M.used = used
  assert(#problems == 0, "the addon calls game API that Forever's client doesn't document " ..
    "(guard it, or add it to FRAMEXML in tests/apicheck.lua if the real client has it):\n  " ..
    table.concat(problems, "\n  "))
  local gl = {}
  for k in pairs(guarded) do gl[#gl + 1] = k end
  table.sort(gl)
  M.api = api
  return n, gl
end

-- 3. Events: every event the addon registered while the suite ran, from every fake frame.
-- Returns the problems, how many events, and the legacy ones (guarded).
function M.CheckEvents(frameList)
  local api = M.api or M.LoadDocs()
  local registered, n = {}, 0
  for _, f in ipairs(frameList) do
    for e in pairs(rawget(f, "_events") or {}) do
      if not registered[e] then registered[e] = true; n = n + 1 end
    end
  end
  local bad, legacy = {}, {}
  for e in pairs(registered) do
    local instead = LEGACY_EVENTS[e]
    if api.events[e] or EVENTS[e] then
      -- fine
    elseif instead ~= nil then
      legacy[#legacy + 1] = e
      if instead and not registered[instead] then
        bad[#bad + 1] = e .. " (Forever has " .. instead .. " instead, and it isn't registered)"
      end
    else
      bad[#bad + 1] = e
    end
  end
  table.sort(bad); table.sort(legacy)
  return bad, n, legacy
end

-- 4. The fake game's own widget methods (NOOP and the special ones) must be real ones too:
-- the harness is only strict if it only fakes what the client has.
function M.CheckMethods(names)
  local api = M.api or M.LoadDocs()
  local bad, seen = {}, {}
  for _, name in ipairs(names) do
    if not api.methods[name] and not METHODS[name] and not seen[name] then bad[#bad + 1] = name end
    seen[name] = true
  end
  table.sort(bad)
  return bad
end

---------------------------------------------------------------------------------------------
-- The baseline (issue #71, Paula: "validate impacts to our own code at some interval"): every
-- documented game function and event the addon uses, with what Blizzard limits on it, kept in
-- tests/api-baseline.txt. A new client build that removes one or limits it differently fails
-- here, by name, before players see it. Rewrite it after reading what changed:
--   OMT_API_BASELINE=write lua tests/harness.lua
---------------------------------------------------------------------------------------------
M.BASELINE = ROOT .. "tests/api-baseline.txt"

-- name -> flags, for every documented function and registered event the addon uses
function M.Current(api, used, events)
  local now = {}
  for name in pairs(used or {}) do
    if api.flags[name] then now[name] = api.flags[name] end
  end
  for _, e in ipairs(events or {}) do
    now["event:" .. e] = api.flags["event:" .. e] or "gone"
  end
  return now
end

function M.ReadBaseline(path)
  local f = io.open(path or M.BASELINE)
  if not f then return nil end
  local base = {}
  for line in f:lines() do
    local name, flags = line:match("^([^#%s][^\t]*)\t(.+)$")
    if name then base[name] = flags end
  end
  f:close()
  return base
end

function M.WriteBaseline(now, build, path)
  local names = {}
  for name in pairs(now) do names[#names + 1] = name end
  table.sort(names)
  local f = assert(io.open(path or M.BASELINE, "w"))
  f:write("# Game API One More Thing uses, and what Blizzard limits on each (issue #71).\n")
  f:write("# Client build: " .. (build or "?") .. ". Written by OMT_API_BASELINE=write lua tests/harness.lua\n")
  for _, name in ipairs(names) do f:write(name, "\t", now[name], "\n") end
  f:close()
end

-- What changed between the baseline and now: removed by Blizzard, limited differently, or a
-- name the addon started or stopped using (the baseline needs a rewrite)
function M.Compare(base, now, api)
  local out = {}
  for name, was in pairs(base) do
    local fn = name:gsub("^event:", "")
    local documented = name:find("^event:") and api.events[fn] or api.funcs[fn]
    if not documented then
      out[#out + 1] = "REMOVED by Blizzard: " .. name
    elseif now[name] and now[name] ~= was then
      out[#out + 1] = "LIMITS CHANGED: " .. name .. ": was " .. was .. ", now " .. now[name]
    elseif not now[name] then
      out[#out + 1] = "no longer used: " .. name
    end
  end
  for name, flags in pairs(now) do
    if not base[name] then out[#out + 1] = "newly used: " .. name .. " (" .. flags .. ")" end
  end
  table.sort(out)
  return out
end

return M
