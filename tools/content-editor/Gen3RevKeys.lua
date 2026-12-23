-- Ruby / Sapphire come in three builds each (1.0, 1.1, 1.2), and the game
-- names every script, text and movement by where it sits in the ROM
-- ("g3:081560f7"). The code moves between builds, so the same script has a
-- different name in each: Slateport's ferry script is g3:081560f7 in Sapphire
-- 1.0 and g3:08156117 in 1.1 and 1.2. A project made on one build, or a mod
-- built on it, then names scripts the next person's game does not have.
--
-- The game itself carries, for every build, the list of what is where
-- (src/import/gba/syms/<build>.lua: each label, its address, its size). So a
-- name can be carried over: find the label the address is in, in the build it
-- came from, and take the same label (and the same distance into it) in the
-- other. Nothing has to be sent between people for that, and no game data is
-- stored in a project or a mod: only the name of the build it was made on.
--
--   * Opening a project made on another build: its names are turned into this
--     machine's (M.adopt).
--   * Saving: the mod is written so that it turns its own names into the
--     player's build when the game starts (M.portable).
--
-- Emerald's addresses (keys beginning "em:", and the gen3EmSigns /
-- gen3EmTalk lists, which the editor rebuilds) are never touched.
local M = {}

M.GAMES = { ruby = true, sapphire = true }
M.BASE = 0x08000000
-- lists that hold Emerald's addresses without the "em:" mark
M.SKIP = { gen3EmSigns = true, gen3EmTalk = true }

--- The builds of a game, as the game's own lists are named.
function M.builds(game)
  if not M.GAMES[game] then return {} end
  return { game, game .. "11", game .. "12" }
end

-- The part that also travels inside a built mod: reads a build's list and
-- makes the function that carries an address over. Plain Lua, no editor or
-- game code, so the very same text runs in both places.
M.CORE = [==[
local function parse(sym)
  local rows, byName = {}, {}
  for name, addr, size in ("\n" .. tostring(type(sym) == "table" and sym.data or "")):gmatch("\n([^ \n]+) (%x+) ~(%x+)") do
    local a, s = tonumber(addr, 16), tonumber(size, 16)
    rows[#rows + 1] = { a, s, name }
    if byName[name] == nil then byName[name] = a end
  end
  table.sort(rows, function(x, y) if x[1] ~= y[1] then return x[1] < y[1] end return x[2] > y[2] end)
  local starts = {}
  for i, r in ipairs(rows) do starts[r[1]] = true end
  return { rows = rows, byName = byName, starts = starts }
end
-- the row an address falls in (the last one starting at or before it)
local function rowOf(list, a)
  local rows, lo, hi = list.rows, 1, #list.rows
  if hi == 0 or a < rows[1][1] then return nil end
  while lo < hi do
    local mid = math.floor((lo + hi + 1) / 2)
    if rows[mid][1] <= a then lo = mid else hi = mid - 1 end
  end
  -- (several labels can share an address; take the first that holds it)
  while lo > 1 and rows[lo - 1][1] == rows[lo][1] do lo = lo - 1 end
  local r = rows[lo]
  if a >= r[1] + math.max(r[2], 1) then return nil end
  return r
end
local function same(a, b)
  if #a.rows ~= #b.rows then return false end
  for i, r in ipairs(a.rows) do
    local o = b.rows[i]
    if r[1] ~= o[1] or r[3] ~= o[3] then return false end
  end
  return true
end
-- address in `from` -> address in `to` (nil: not in any label, or the label
-- is not in the other build)
local function carrier(from, to)
  return function(a)
    local r = rowOf(from, a)
    if not r then return nil end
    local t = to.byName[r[3]]
    if t == nil then return nil end
    return t + (a - r[1])
  end
end
return { parse = parse, rowOf = rowOf, same = same, carrier = carrier }
]==]

local core
local function Core()
  if not core then core = assert((loadstring or load)(M.CORE, "=Gen3RevKeys.core"))() end
  return core
end

local lists = {}
--- A build's list, read from the game's own files (nil when not there).
function M.list(build)
  if lists[build] == nil then
    local ok, sym = pcall(require, "src.import.gba.syms." .. build)
    local list = ok and type(sym) == "table" and Core().parse(sym) or nil
    lists[build] = (list and #list.rows > 0) and list or false
  end
  return lists[build] or nil
end

--- Do two builds name everything alike? (1.1 and 1.2 do.)
function M.alike(a, b)
  if a == b then return true end
  local la, lb = M.list(a), M.list(b)
  if not (la and lb) then return false end
  M._alike = M._alike or {}
  local key = a < b and (a .. "|" .. b) or (b .. "|" .. a)
  if M._alike[key] == nil then M._alike[key] = Core().same(la, lb) end
  return M._alike[key]
end

local function addressOf(key)
  if type(key) ~= "string" then return nil end
  local hex = key:match("^g3:(%x%x%x%x%x%x%x%x)$")
  return hex and (tonumber(hex, 16) - M.BASE) or nil
end
M.addressOf = addressOf

--- Which build a set of names belongs to: the one in which most of them are
-- the start of a label. `keys` is a set or list of "g3:........" names.
-- Returns build, how many fit it, how many fit the runner-up, how many names.
function M.buildOf(game, keys)
  local counts, total = {}, 0
  local builds = M.builds(game)
  local seen = {}
  local function take(key)
    local a = addressOf(key)
    if a and not seen[key] then
      seen[key] = true
      total = total + 1
      for _, b in ipairs(builds) do
        local list = M.list(b)
        if list and list.starts[a] then counts[b] = (counts[b] or 0) + 1 end
      end
    end
  end
  for k, v in pairs(keys or {}) do
    take(k)
    take(v)
  end
  local best, second
  for _, b in ipairs(builds) do
    local n = counts[b] or 0
    if not best or n > (counts[best] or 0) then best = b end
  end
  for _, b in ipairs(builds) do
    if b ~= best and not M.alike(b, best) then
      local n = counts[b] or 0
      if not second or n > second then second = n end
    end
  end
  return best, best and (counts[best] or 0) or 0, second or 0, total
end

--- Every "g3:" name in a project (keys and values), not Emerald's.
function M.projectKeys(project)
  local out, seen = {}, {}
  local function walk(t)
    if seen[t] then return end
    seen[t] = true
    for k, v in pairs(t) do
      if addressOf(k) then out[k] = true end
      if type(v) == "table" then walk(v)
      elseif addressOf(v) then out[v] = true end
    end
  end
  for k, v in pairs(project or {}) do
    if not M.SKIP[k] then
      if type(v) == "table" then walk(v) elseif addressOf(v) then out[v] = true end
    end
  end
  return out
end

--- Turn every name in a project from one build's into another's, in place.
-- Numbers that are the address of one of those names (a script row's pointer,
-- scriptPtr) go with them. Returns names changed, numbers changed, and the
-- names that could not be carried over (left as they were).
function M.convert(project, from, to)
  local lf, lt = M.list(from), M.list(to)
  assert(lf and lt, "the game's lists for " .. tostring(from) .. " / " .. tostring(to) .. " are not there")
  local carry = Core().carrier(lf, lt)
  local names = M.projectKeys(project)
  local map, lost, addresses = {}, {}, {}
  for key in pairs(names) do
    local a = addressOf(key)
    local t = carry(a)
    if t then
      map[key] = string.format("g3:%08x", M.BASE + t)
      addresses[M.BASE + a] = M.BASE + t
    else
      lost[#lost + 1] = key
    end
  end
  table.sort(lost)
  local changed, numbers, seen = 0, 0, {}
  local function walk(t)
    if seen[t] then return end
    seen[t] = true
    local rename
    for k, v in pairs(t) do
      if type(v) == "table" then walk(v)
      elseif type(v) == "string" then
        local to2 = map[v]
        if to2 and to2 ~= v then t[k] = to2; changed = changed + 1 end
      elseif type(v) == "number" then
        local to2 = addresses[v]
        if to2 and to2 ~= v then t[k] = to2; numbers = numbers + 1 end
      end
      if type(k) == "string" and map[k] and map[k] ~= k then
        rename = rename or {}
        rename[k] = map[k]
      end
    end
    for k, to2 in pairs(rename or {}) do
      local v = t[k]
      t[k] = nil
      -- (two names never land on one: the lists are one-to-one)
      if t[to2] == nil then t[to2] = v end
      changed = changed + 1
    end
  end
  for k, v in pairs(project) do
    if not M.SKIP[k] then
      if type(v) == "table" then walk(v)
      elseif type(v) == "string" and map[v] and map[v] ~= v then project[k] = map[v]; changed = changed + 1 end
    end
  end
  return changed, numbers, lost
end

local LABEL = { [""] = "1.0", ["11"] = "1.1", ["12"] = "1.2" }
function M.label(build)
  if type(build) ~= "string" then return "?" end
  local game, rev = build:match("^(%a+)(%d*)$")
  if not game then return build end
  -- builds that name everything alike cannot be told apart: say both
  local revs = {}
  for _, b in ipairs(M.builds(game)) do
    if b == build or M.alike(b, build) then revs[#revs + 1] = LABEL[b:sub(#game + 1)] or b end
  end
  if #revs == 0 then revs[1] = LABEL[rev] or rev end
  return game:sub(1, 1):upper() .. game:sub(2) .. " " .. table.concat(revs, " / ")
end

--- The build of the game the editor has loaded (from the names of its own
-- scripts), or nil.
function M.localBuild(S)
  local game = S and (S.version or (S.project or {}).game)
  if not M.GAMES[game] then return nil end
  local ok, scripts = pcall(function() return require("Gen3").catalog(S.data, "map_scripts") end)
  if not ok or type(scripts) ~= "table" then return nil end
  local own = {}
  -- (the game's own, not what the open project adds or renames)
  local mine = M.projectKeys(S.project)
  for key in pairs(scripts) do
    if not mine[key] then own[key] = true end
  end
  local build, fit, other, total = M.buildOf(game, own)
  if not build or total < 50 or fit < total * 0.5 or fit <= other then return nil end
  return build
end

--- Called when a project is opened: if its names are another build's, turn
-- them into this machine's. Returns a line for the editor to show, or nil.
function M.adopt(S)
  local p = S and S.project
  local game = S and (S.version or (p or {}).game)
  if not (p and M.GAMES[game]) then return nil end
  local here = M.localBuild(S)
  if not here then return nil end
  local names = M.projectKeys(p)
  local build, fit, other, total = M.buildOf(game, names)
  -- the project says where it was made; its names say it more surely
  local from = type(p.gen3RomBuild) == "string" and M.list(p.gen3RomBuild) and p.gen3RomBuild or nil
  if total >= 10 and build and fit >= total * 0.5 and fit > other * 2 then from = build end
  p.gen3RomBuild = here
  if not from or M.alike(from, here) then return nil end
  local changed, numbers, lost = M.convert(p, from, here)
  if changed == 0 and numbers == 0 then return nil end
  S.dirty = true
  local line = ("This project was made on %s; this machine has %s. %d script and text references were carried over%s. Save to keep it.")
    :format(M.label(from), M.label(here), changed + numbers,
      #lost > 0 and (" (" .. #lost .. " could not be: " .. table.concat(lost, ", ", 1, math.min(#lost, 5)) .. ")") or "")
  return line
end

-- ------- a built mod that finds the player's build

-- The span of the Emerald's Hoenn part of main.lua (its runtime and its
-- settings, which hold Emerald's addresses): left as written.
local function emeraldSpan(src)
  local a = src:find("local emLink=(function()", 1, true)
  if not a then return nil end
  local b = src:find("emLink.install(mod,", a, true)
  if not b then return nil end
  local i, depth, n = b + #"emLink.install(mod", 1, #src
  i = i + 1
  while i <= n do
    local c = src:sub(i, i)
    if c == '"' then
      i = i + 1
      while i <= n do
        local d = src:sub(i, i)
        if d == "\\" then i = i + 1 elseif d == '"' then break end
        i = i + 1
      end
    elseif c == "(" or c == "{" or c == "[" then depth = depth + 1
    elseif c == ")" or c == "}" or c == "]" then
      depth = depth - 1
      if depth == 0 then return a, i end
    end
    i = i + 1
  end
  return nil
end

M.emeraldSpan = emeraldSpan

--- The few lines put at the top of a built mod.
function M.preamble(game, from)
  return table.concat({
    "-- Ruby / Sapphire builds name scripts differently; this mod was written on " .. M.label(from) .. ".",
    "-- __g3k / __g3n turn its script names and addresses into the player's build's,",
    "-- from the lists the game ships (nothing of the game is in this file).",
    "local __g3k,__g3n=(function()",
    "  local same=function(v) return v end",
    "  local ok,k,n=pcall(function()",
    ("    local FROM,GAME=%q,%q"):format(from, game),
    "    local okD,Dataset=pcall(require,\"src.core.game3.dataset\")",
    "    local bytes=okD and Dataset and Dataset.cache and Dataset.cache():read(\"data/generated/gba/pokemon/battle/manifest.lua\")",
    "    local chunk=type(bytes)==\"string\" and load(bytes,\"=build\",\"t\",{})",
    "    local okM,man=pcall(chunk or error)",
    "    local here=okM and type(man)==\"table\" and man.build",
    "    if type(here)~=\"string\" or here==FROM or here:sub(1,#GAME)~=GAME then return same,same end",
    "    local core=load(" .. string.format("%q", M.CORE) .. ",\"=g3keys\",\"t\",{tostring=tostring,tonumber=tonumber,type=type,ipairs=ipairs,table=table,math=math})()",
    "    local a,b=core.parse(require(\"src.import.gba.syms.\"..FROM)),core.parse(require(\"src.import.gba.syms.\"..here))",
    "    if #a.rows==0 or #b.rows==0 or core.same(a,b) then return same,same end",
    "    local carry,memo=core.carrier(a,b),{}",
    "    local BASE=" .. tostring(M.BASE),
    "    local function num(v)",
    "      local t=carry(v-BASE)",
    "      return t and (BASE+t) or v",
    "    end",
    "    return function(key)",
    "      local to=memo[key]",
    "      if to==nil then",
    "        local hex=type(key)==\"string\" and key:match(\"^g3:(%x%x%x%x%x%x%x%x)$\")",
    "        to=hex and string.format(\"g3:%08x\",num(tonumber(hex,16))) or key",
    "        memo[key]=to",
    "      end",
    "      return to",
    "    end,num",
    "  end)",
    "  if ok and type(k)==\"function\" and type(n)==\"function\" then return k,n end",
    "  return same,same",
    "end)()",
    "",
  }, "\n")
end

--- main.lua as the editor wrote it -> the same, finding the player's build.
-- Every "g3:........" name becomes __g3k"g3:........" and every number that
-- is the address of one of them becomes __g3n(number). Returns the new text
-- and a count, or the text unchanged (and why) when it cannot be done safely.
function M.portable(src, project)
  local p = project or {}
  local game = p.game
  local from = p.gen3RomBuild
  if type(src) ~= "string" or not M.GAMES[game] or type(from) ~= "string" or not M.list(from) then
    return src, 0, "not a Ruby / Sapphire project with a known build"
  end
  if src:find("local __g3k,__g3n=", 1, true) then return src, 0, "already done" end
  local skipA, skipB = emeraldSpan(src)
  local function kept(pos) return skipA and pos >= skipA and pos <= skipB end
  -- the names used, and their addresses
  local addresses = {}
  local pos = 1
  while true do
    local a, b, hex = src:find('"g3:(%x%x%x%x%x%x%x%x)"', pos)
    if not a then break end
    if not kept(a) and src:sub(a - 1, a - 1) ~= "\\" then addresses[tostring(tonumber(hex, 16))] = true end
    pos = b + 1
  end
  if next(addresses) == nil then return src, 0, "no script names in it" end
  local parts, last, count = {}, 1, 0
  local function flush(upto) parts[#parts + 1] = src:sub(last, upto) end
  -- one pass over the text for both kinds, in order
  pos = 1
  while true do
    local ka, kb = src:find('"g3:%x%x%x%x%x%x%x%x"', pos)
    local na, nb, digits = src:find("%f[%w_.](%d%d%d%d%d%d%d%d%d)%f[^%w_.]", pos)
    if not ka and not na then break end
    if ka and (not na or ka < na) then
      if not kept(ka) and src:sub(ka - 1, ka - 1) ~= "\\" then
        flush(ka - 1)
        parts[#parts + 1] = "__g3k" .. src:sub(ka, kb)
        last = kb + 1
        count = count + 1
      end
      pos = kb + 1
    else
      if not kept(na) and addresses[digits] and src:sub(na - 1, na - 1) ~= '"' and src:sub(nb + 1, nb + 1) ~= '"' then
        flush(na - 1)
        parts[#parts + 1] = "__g3n(" .. digits .. ")"
        last = nb + 1
        count = count + 1
      end
      pos = nb + 1
    end
  end
  parts[#parts + 1] = src:sub(last)
  -- (the file's first comment lines stay first: the editor tells its own
  -- main.lua from a hand-written one by them)
  local body = table.concat(parts)
  local head = 0
  while body:sub(head + 1, head + 2) == "--" do
    local nl = body:find("\n", head + 1, true)
    if not nl then break end
    head = nl
  end
  local out = body:sub(1, head) .. M.preamble(game, from) .. body:sub(head + 1)
  local okC, why = (loadstring or load)(out, "=main.lua")
  if not okC then return src, 0, "the result would not compile: " .. tostring(why) end
  return out, count
end

return M
