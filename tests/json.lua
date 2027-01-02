-- A small JSON reader for the tests (design v1, issue #223: the tokens test reads
-- docs/design-system/tokens.json). Objects become tables, arrays become lists, null becomes nil.
-- Our own code; enough for the files we keep, with an error that says where it stopped.
local J = {}

local function Fail(s, i, what) error(string.format("json: %s at character %d: %q", what, i, s:sub(i, i + 20)), 0) end
local function Skip(s, i) return (s:find("[^ \t\r\n]", i)) or (#s + 1) end

local Value
local ESC = { ['"'] = '"', ["\\"] = "\\", ["/"] = "/", b = "\b", f = "\f", n = "\n", r = "\r", t = "\t" }

local function String(s, i)
  local out, j = {}, i + 1
  while true do
    local c = s:sub(j, j)
    if c == "" then Fail(s, i, "unfinished string") end
    if c == '"' then return table.concat(out), j + 1 end
    if c == "\\" then
      local e = s:sub(j + 1, j + 1)
      if e == "u" then
        local code = tonumber(s:sub(j + 2, j + 5), 16) or Fail(s, j, "bad \\u escape")
        if code < 128 then out[#out + 1] = string.char(code)
        elseif code < 2048 then out[#out + 1] = string.char(192 + math.floor(code / 64), 128 + code % 64)
        else out[#out + 1] = string.char(224 + math.floor(code / 4096), 128 + math.floor(code / 64) % 64, 128 + code % 64) end
        j = j + 6
      else
        out[#out + 1] = ESC[e] or Fail(s, j, "bad escape")
        j = j + 2
      end
    else
      out[#out + 1] = c
      j = j + 1
    end
  end
end

function Value(s, i)
  i = Skip(s, i)
  local c = s:sub(i, i)
  if c == "{" then
    local t = {}
    i = Skip(s, i + 1)
    if s:sub(i, i) == "}" then return t, i + 1 end
    while true do
      if s:sub(i, i) ~= '"' then Fail(s, i, "expected a key") end
      local key
      key, i = String(s, i)
      i = Skip(s, i)
      if s:sub(i, i) ~= ":" then Fail(s, i, "expected ':'") end
      t[key], i = Value(s, i + 1)
      i = Skip(s, i)
      local d = s:sub(i, i)
      if d == "}" then return t, i + 1 end
      if d ~= "," then Fail(s, i, "expected ',' or '}'") end
      i = Skip(s, i + 1)
    end
  elseif c == "[" then
    local t = {}
    i = Skip(s, i + 1)
    if s:sub(i, i) == "]" then return t, i + 1 end
    while true do
      t[#t + 1], i = Value(s, i)
      i = Skip(s, i)
      local d = s:sub(i, i)
      if d == "]" then return t, i + 1 end
      if d ~= "," then Fail(s, i, "expected ',' or ']'") end
      i = i + 1
    end
  elseif c == '"' then
    return String(s, i)
  elseif s:sub(i, i + 3) == "true" then return true, i + 4
  elseif s:sub(i, i + 4) == "false" then return false, i + 5
  elseif s:sub(i, i + 3) == "null" then return nil, i + 4
  else
    local num = s:match("^-?%d+%.?%d*[eE]?[-+]?%d*", i)
    if not num or num == "" then Fail(s, i, "unexpected character") end
    return tonumber(num), i + #num
  end
end

function J.Decode(s)
  local v, i = Value(s, 1)
  i = Skip(s, i)
  if i <= #s then Fail(s, i, "extra text after the value") end
  return v
end

return J
