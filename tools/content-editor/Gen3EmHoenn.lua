-- Emerald's Hoenn (Ruby / Sapphire projects, GAME PATCHES > Emerald's Hoenn):
-- Ruby or Sapphire, its own story, played on Emerald's maps.
--
-- Each of the game's maps that Emerald also has takes Emerald's layout and
-- tiles (a map layout naming the Emerald map, gen3MapLayouts[id].source =
-- "em:<map>", on the tileset "em__<Emerald tileset>"). The map keeps its own
-- people, signs, triggers, doors and scripts. Where Emerald moved the ground
-- under them they are moved too: to where Emerald has the same person, door
-- or sign, or failing that to the nearest free tile. Those moves are saved as
-- the map's own event lists, like any other edit in the editor.
--
-- The mod carries names only. The layouts and tiles are read from an Emerald
-- import: the editor's here, the player's in the game (Gen3EmLinkRuntime,
-- which a Ruby / Sapphire game uses with host = "rse"). Without one the mod
-- stops loading with M.MESSAGE.
local M = {}
M.MESSAGE = "This mod plays on Emerald's maps. Import Emerald (USA) in the launcher, then turn the mod on again."
M.NAME = "Emerald's Hoenn"

local function Em() return require("Gen3EmLink") end
local function copy(v) return require("src.mods.Merge").deepCopy(v) end

--- GAME PATCHES > Emerald's Hoenn (Ruby / Sapphire).
function M.host(project)
  local g = (project or {}).game or (project or {}).version
  return g == "ruby" or g == "sapphire"
end
function M.enabled(project)
  project = project or {}
  return project.gen3EmHoenn == true and M.host(project)
end

-- Which maps are swapped: every map Emerald also has. Towns, cities and routes
-- always; a building or cave only when Emerald's version can take this game's
-- events as they are (M.compatible).
function M.outdoor(name)
  if name:match("^UNDERWATER") then return false end
  return name:match("^ROUTE%d+$") ~= nil or name:match("_CITY$") ~= nil or name:match("_TOWN$") ~= nil
end
function M.wanted(name) return type(name) == "string" and name ~= "" end

-- Rooms whose puzzle is in the game's own data, laid out for its own map
M.PUZZLES = { "^FORTREE_CITY_GYM$", "^ROUTE110_TRICK_HOUSE_PUZZLE%d+$" }

--- "RU_ROUTE103" / "SA_ROUTE103" / "EM_ROUTE103" -> "ROUTE103"
function M.nameOf(id) return type(id) == "string" and id:match("^%u%u_(.+)$") or nil end

-- The same place under another name in Emerald (same size, same doors)
M.ALIASES = {
  EVER_GRANDE_CITY_CORRIDOR1 = "EVER_GRANDE_CITY_HALL1", EVER_GRANDE_CITY_CORRIDOR2 = "EVER_GRANDE_CITY_HALL2",
  EVER_GRANDE_CITY_CORRIDOR3 = "EVER_GRANDE_CITY_HALL3", EVER_GRANDE_CITY_CORRIDOR4 = "EVER_GRANDE_CITY_HALL4",
  EVER_GRANDE_CITY_CORRIDOR5 = "EVER_GRANDE_CITY_HALL5",
  EVER_GRANDE_CITY_POKEMON_LEAGUE = "EVER_GRANDE_CITY_POKEMON_LEAGUE_1F",
  FALLARBOR_TOWN_HOUSE1 = "FALLARBOR_TOWN_COZMOS_HOUSE", FALLARBOR_TOWN_HOUSE2 = "FALLARBOR_TOWN_MOVE_RELEARNERS_HOUSE",
  SLATEPORT_CITY_HOUSE1 = "SLATEPORT_CITY_NAME_RATERS_HOUSE", SLATEPORT_CITY_HOUSE2 = "SLATEPORT_CITY_HOUSE",
  SOOTOPOLIS_CITY_HOUSE8 = "SOOTOPOLIS_CITY_LOTAD_AND_SEEDOT_HOUSE",
  UNDERWATER1 = "UNDERWATER_ROUTE124", UNDERWATER2 = "UNDERWATER_ROUTE126",
  UNDERWATER3 = "UNDERWATER_ROUTE127", UNDERWATER4 = "UNDERWATER_ROUTE128",
}
-- The same name, another place: Emerald's is added beside the game's own
-- (Ruby / Sapphire's Magma Hideout is in Lilycove, Emerald's under Jagged Pass)
M.DIFFERENT = { MAGMA_HIDEOUT_1F = true }
-- The towns where Emerald put a Battle Tent in the contest hall's building:
-- { town = Emerald's lobby }. The contest hall stays unless the tent is chosen
-- (M.setTent); project.gen3EmHoennTents[town] = true.
M.TENTS = { SLATEPORT_CITY = "SLATEPORT_CITY_BATTLE_TENT_LOBBY", VERDANTURF_TOWN = "VERDANTURF_TOWN_BATTLE_TENT_LOBBY",
  FALLARBOR_TOWN = "FALLARBOR_TOWN_BATTLE_TENT_LOBBY" }
M.TENT_TOWNS = { "SLATEPORT_CITY", "VERDANTURF_TOWN", "FALLARBOR_TOWN" }
local TENT_TOWN = {}
for town, lobby in pairs(M.TENTS) do TENT_TOWN[lobby] = town end
function M.tentOn(project, town) return ((project or {}).gen3EmHoennTents or {})[town] == true end
local HOST_NAME = {}
for host, em in pairs(M.ALIASES) do HOST_NAME[em] = host end
--- A map's name in Emerald, and an Emerald map's name in this game
function M.emName(name) return M.ALIASES[name] or name end
function M.hostName(name) return HOST_NAME[name] or name end

-- The Emerald import ------------------------------------------------------------
local function luaFile(rel)
  local bytes = Em().read(rel)
  local chunk = bytes and load(bytes, "=" .. rel, "t", {})
  local ok, value = pcall(chunk or error)
  return ok and type(value) == "table" and value or nil
end
local function emEvents()
  if M._events == nil then M._events = luaFile("data/generated/gba/scripts/events.lua") or false end
  return M._events or nil
end
local function emWarps()
  if M._warps == nil then M._warps = luaFile("data/generated/gba/warps.lua") or false end
  return M._warps or nil
end
function M.reset() M._events, M._warps = nil, nil end

--- The maps the switch swaps: a sorted list of { id =, eid =, name = }.
function M.maps(S)
  local out = {}
  local layouts = (Em().manifest() or {}).layouts or {}
  local p = S.project or {}
  for id in pairs(require("Generation").dataMaps(S) or {}) do
    local name = M.nameOf(id)
    if name and M.wanted(name) and not M.DIFFERENT[name] and layouts["EM_" .. M.emName(name)] and not (p.gen3EmHoennNew or {})[id] then
      out[#out + 1] = { id = id, eid = "EM_" .. M.emName(name), name = name }
    end
  end
  table.sort(out, function(a, b) return a.id < b.id end)
  return out
end

-- Can a building or cave take Emerald's layout? ---------------------------------
-- The tiles the map's scripts change, and whether any swaps the whole layout:
-- every script its people, signs, triggers and map scripts can reach.
local function tileChanges(S, def)
  local ok, catalog = pcall(function() return require("Gen3").catalog(S.data, "map_scripts") end)
  if not ok or type(catalog) ~= "table" then return nil end
  local own = ((S.project or {}).gen3 or {}).map_scripts or {}
  local seen, queue, cells, swaps = {}, {}, {}, false
  local function push(key)
    if type(key) == "string" and not seen[key] and (own[key] or catalog[key]) then seen[key] = true; queue[#queue + 1] = key end
  end
  local function scan(v, depth)
    if type(v) == "string" then push(v)
    elseif type(v) == "table" and depth < 4 then for _, child in pairs(v) do scan(child, depth + 1) end end
  end
  for _, kind in ipairs({ "objects", "bgEvents", "coordEvents" }) do
    for _, row in ipairs(def[kind] or {}) do push(row.scriptKey) end
  end
  scan(def.mapScripts, 0)
  local n = 1
  while n <= #queue and n <= 800 do
    local steps = own[queue[n]] or catalog[queue[n]]; n = n + 1
    for _, step in ipairs(type(steps) == "table" and steps or {}) do
      if type(step) == "table" then
        if step.op == "setmetatile" then cells[#cells + 1] = { tonumber(step.x or step[1]), tonumber(step.y or step[2]) }
        elseif step.op == "setmaplayoutindex" then swaps = true end
        for k, v in pairs(step) do if k ~= "op" and type(v) == "string" then push(v) end end
      end
    end
  end
  return cells, swaps
end

-- this game's door `a` and Emerald's door `b` lead to the same place
local function sameDest(a, b)
  if not (a and b) or a.destWarp ~= b.destWarp then return false end
  local an, bn = M.nameOf(a.destMap), M.nameOf(b.destMap)
  -- a door set by a script (a Secret Base, a link room) names no map in either game
  if an == nil or bn == nil then return an == nil and bn == nil and tostring(a.destMap) == tostring(b.destMap) end
  return an == M.hostName(bn) and not M.DIFFERENT[bn]
end

--- nil when map `name` can take Emerald's layout with this game's events as
-- they are, or why not. `rows`: its doors; `warps`: Emerald's; `extra(name)`:
-- is this an Emerald-only place the mod can add (a new door may lead there)?
function M.compatible(S, name, def, own, theirs, rows, warps, extra)
  if M.outdoor(name) then return nil end
  for _, pattern in ipairs(M.PUZZLES) do
    if name:match(pattern) then return "its puzzle is laid out for the game's own map" end
  end
  if not own then return "the game's own layout could not be read" end
  if own.width ~= theirs.width or own.height ~= theirs.height then
    return ("Emerald rebuilt it (%dx%d, was %dx%d)"):format(theirs.width, theirs.height, own.width, own.height)
  end
  rows, warps = rows or {}, warps or {}
  -- every door of the game's has Emerald's door to the same place; Emerald's
  -- other doors all lead to Emerald-only places
  local used = {}
  for i, w in ipairs(rows) do
    local hit = sameDest(w, warps[i]) and not used[i] and i or nil
    if not hit then
      for j, e in ipairs(warps) do if not used[j] and sameDest(w, e) then hit = j; break end end
    end
    if not hit then
      local e = warps[i]
      if e then return ("door %d leads somewhere else in Emerald (%s)"):format(i, tostring(M.nameOf(e.destMap) or e.destMap)) end
      return ("Emerald has %d doors there, the game %d"):format(#warps, #rows)
    end
    used[hit] = true
  end
  for j, e in ipairs(warps) do
    if not used[j] and not (extra and extra(M.nameOf(e.destMap))) then
      return ("Emerald's door %d there leads to %s, which this game has differently"):format(j, tostring(M.nameOf(e.destMap) or e.destMap))
    end
  end
  local cells, swaps = tileChanges(S, def or {})
  if cells == nil then return "its scripts could not be read" end
  if swaps then return "a script swaps its whole layout" end
  for _, c in ipairs(cells) do
    local x, y = c[1], c[2]
    if not (x and y) or x < 0 or y < 0 or x >= own.width or y >= own.height then return "a script changes tiles at a place worked out in play" end
    if own:midAt(x, y) ~= theirs:midAt(x, y) then
      return ("a script changes the tile at %d,%d, which is different in Emerald"):format(x, y)
    end
  end
  return nil
end

-- Fitting a map's events to Emerald's ground --------------------------------------
-- How far (tiles) Emerald's version of a person, trigger or sign may be from this game's
M.REACH = 6
local KINDS = { "objects", "warps", "coordEvents", "bgEvents" }

local function collAt(layout, x, y)
  if not layout or x < 0 or y < 0 or x >= layout.width or y >= layout.height then return nil end
  return layout:collAt(x, y)
end

-- The free tile nearest x,y on Emerald's layout: walkable, nobody on it, at the
-- same height when one can be found.
local function nearest(layout, x, y, elevation, taken)
  local best, bestD, bestSame
  for r = 1, 8 do
    for dy = -r, r do for dx = -r, r do
      if math.max(math.abs(dx), math.abs(dy)) == r then
        local nx, ny = x + dx, y + dy
        if collAt(layout, nx, ny) == 0 and not taken[ny * 1024 + nx] then
          local same = layout.elevAt == nil or elevation == nil or layout:elevAt(nx, ny) == elevation
          local d = math.abs(dx) + math.abs(dy)
          if not best or (same and not bestSame) or (same == bestSame and d < bestD) then
            best, bestD, bestSame = { nx, ny }, d, same
          end
        end
      end
    end end
    if best and bestSame then break end
  end
  if best then return best[1], best[2] end
end


--- What has to move on map `id` for Emerald's layout: lists = { kind = rows }
-- (only the kinds that changed, whole lists) and notes = { text, ... }.
-- `rowsOf(kind)` gives the map's current rows; `own` / `theirs` are the game's
-- and Emerald's layouts.
-- `extra(name)` (optional): an Emerald-only place the mod adds; Emerald's
-- doors to those are added after the map's own (to `idOf(name)`). Also
-- returns emIndex: Emerald's door number -> this map's door number.
-- `gameObjects`: the game's own people, when the map's are your edited list --
-- a person you added or moved stays put (only stepping out of a new wall).
-- `settled[kind]`: a list this fitted before and you edited since -- nothing in
-- it moves again.
function M.fit(rowsOf, own, theirs, events, warps, extra, idOf, gameObjects, settled)
  local lists, notes, moved, check = {}, {}, 0, 0
  local emIndex, matched = {}, {}
  events = events or {}
  local function put(kind, rows, i, x, y, elevation, what)
    if settled and settled[kind] then return end
    if not lists[kind] then lists[kind] = copy(rows) end
    local row = lists[kind][i]
    notes[#notes + 1] = ("%s: %d,%d to %d,%d"):format(what, row.x, row.y, x, y)
    row.x, row.y = x, y
    if elevation ~= nil and row.elevation ~= nil then row.elevation = elevation end
    moved = moved + 1
  end
  local function differs(a, b)
    return a.x ~= b.x or a.y ~= b.y or (a.elevation ~= nil and b.elevation ~= nil and a.elevation ~= b.elevation)
  end
  -- Emerald's one is this one only if it is close by: the two games number
  -- and order some lists differently (swimmers, weather triggers), and a
  -- thing that moved across the map is another thing
  local function near(a, b)
    return math.max(math.abs(a.x - b.x), math.abs(a.y - b.y)) <= M.REACH
  end
  -- stands in a wall now, on what was open ground
  local function walled(o)
    local now, before = collAt(theirs, o.x, o.y), collAt(own, o.x, o.y)
    return now ~= 0 and before == 0
  end

  -- people and things: the same one in Emerald (same number, same look)
  local rows = rowsOf("objects") or {}
  local byId, taken, loose = {}, {}, {}
  for _, e in ipairs(events.objects or {}) do if e.localId ~= nil then byId[e.localId] = e end end
  local gameAt
  if gameObjects then
    gameAt = {}
    for _, g in ipairs(gameObjects) do if g.localId ~= nil then gameAt[g.localId] = g end end
  end
  for i, o in ipairs(rows) do
    local e = o.localId ~= nil and byId[o.localId]
    local g = gameAt and gameAt[o.localId]
    local placed = gameAt and not (g and g.x == o.x and g.y == o.y)
    if e and not placed and (e.graphicsId or e.graphics) == (o.graphicsId or o.graphics) and near(o, e) then
      if differs(o, e) then put("objects", rows, i, e.x, e.y, e.elevation, "person " .. tostring(o.localId)) end
      taken[e.y * 1024 + e.x] = true
    else
      loose[#loose + 1] = i
    end
  end
  for _, i in ipairs(loose) do
    local o = rows[i]
    if walled(o) then
      local x, y = nearest(theirs, o.x, o.y, o.elevation, taken)
      if x then
        put("objects", rows, i, x, y, nil, "person " .. tostring(o.localId) .. " (not in Emerald, nearest free tile)")
        taken[y * 1024 + x] = true
      else
        notes[#notes + 1] = ("CHECK person %s at %d,%d: in a wall, no free tile near"):format(tostring(o.localId), o.x, o.y)
        check = check + 1
      end
    else
      taken[o.y * 1024 + o.x] = true
    end
  end

  -- doors: Emerald's door to the same place
  rows = rowsOf("warps") or {}
  warps = warps or {}
  for i, w in ipairs(rows) do
    local at = sameDest(w, warps[i]) and not matched[i] and i or nil
    if not at then
      for j, cand in ipairs(warps) do if not matched[j] and sameDest(w, cand) then at = j; break end end
    end
    local e = at and warps[at] or nil
    if at then matched[at] = true; emIndex[at] = i end
    local swappedFor, tent
    local there = not e and warps[i] and not matched[i] and M.nameOf(warps[i].destMap) or nil
    if there and TENT_TOWN[there] and extra and extra(there) then
      -- the Battle Tent was chosen: this door (the contest hall's) leads to it now
      e, tent = warps[i], there
      matched[i] = true; emIndex[i] = i
    elseif not e and warps[i] and not matched[i] and not (extra and extra(there)) then
      -- the same door number leads somewhere else in Emerald (a contest hall
      -- that became a Battle Tent): the building's door, if no other door of
      -- this map is Emerald's one
      local free = true
      for _, other in ipairs(rows) do if sameDest(other, warps[i]) then free = false; break end end
      if free then e, swappedFor = warps[i], M.nameOf(warps[i].destMap); matched[i] = true; emIndex[i] = i end
    end
    if e then
      if differs(w, e) then
        put("warps", rows, i, e.x, e.y, e.elevation, "door " .. i .. " (to " .. tostring(M.nameOf(w.destMap)) .. ")"
          .. (swappedFor and (", at Emerald's door to " .. tostring(swappedFor)) or ""))
      end
      if tent then
        if not lists.warps then lists.warps = copy(rows) end
        lists.warps[i].emHoennWas = { w.destMap, w.destWarp }
        lists.warps[i].destMap, lists.warps[i].destWarp = idOf(tent), e.destWarp
        notes[#notes + 1] = ("door %d leads to the Battle Tent now (was %s)"):format(i, tostring(M.nameOf(w.destMap)))
      end
    else
      local now, before = collAt(theirs, w.x, w.y), collAt(own, w.x, w.y)
      if now ~= before then
        notes[#notes + 1] = ("CHECK door %d at %d,%d (to %s): Emerald has no door there"):format(i, w.x, w.y, tostring(M.nameOf(w.destMap) or w.destMap))
        check = check + 1
      end
    end
  end

  -- Emerald's doors to its own places, after the map's own doors
  if extra then
    for j, e in ipairs(warps) do
      local name = M.nameOf(e.destMap)
      if not matched[j] and name and extra(name) then
        if not lists.warps then lists.warps = copy(rows) end
        local row = { x = e.x, y = e.y, destMap = idOf(name), destWarp = e.destWarp, emHoenn = true }
        if e.elevation ~= nil then row.elevation = e.elevation end
        lists.warps[#lists.warps + 1] = row
        emIndex[j] = #lists.warps
        notes[#notes + 1] = ("new door at %d,%d to %s (Emerald only)"):format(e.x, e.y, name)
      end
    end
  end

  -- step triggers: the same one in Emerald's list
  rows = rowsOf("coordEvents") or {}
  local none = {}
  for i, c in ipairs(rows) do
    local e = (events.coordEvents or {})[i]
    if e and e.var == c.var and e.value == c.value and near(c, e) then
      if differs(c, e) then put("coordEvents", rows, i, e.x, e.y, e.elevation, "trigger " .. i) end
    elseif walled(c) then
      local x, y = nearest(theirs, c.x, c.y, c.elevation, none)
      if x then put("coordEvents", rows, i, x, y, nil, "trigger " .. i .. " (nearest free tile)")
      else notes[#notes + 1] = ("CHECK trigger %d at %d,%d: blocked"):format(i, c.x, c.y); check = check + 1 end
    end
  end

  -- signs and hidden items: the same one in Emerald's list
  rows = rowsOf("bgEvents") or {}
  for i, b in ipairs(rows) do
    local e = (events.bgEvents or {})[i]
    if e and e.type == b.type and e.hiddenItemId == b.hiddenItemId and e.secretBaseId == b.secretBaseId and near(b, e) then
      if differs(b, e) then put("bgEvents", rows, i, e.x, e.y, e.elevation, (b.type == "hidden_item" and "hidden item " or "sign ") .. i) end
    end
  end
  return lists, notes, moved, check, emIndex
end

-- Emerald-only places ---------------------------------------------------------------
-- Not places to walk into: link rooms and leftovers
-- (the League's upstairs is a link-room floor)
M.NOT_PLACES = { "^UNION_ROOM$", "^BATTLE_COLOSSEUM", "UNUSED", "^CONTEST_HALL", "POKEMON_LEAGUE_2F$", "POKEMON_CENTER_2F$" }

--- The id an Emerald-only place gets in this game.
function M.newId(S, name) return M.prefix(S) .. (M.DIFFERENT[name] and "EMERALD_" or "") .. name end

--- Is `name` a place only Emerald has, that the mod can add?
function M.emeraldOnly(S, name)
  if type(name) ~= "string" then return false end
  local layouts = (Em().manifest() or {}).layouts or {}
  if not layouts["EM_" .. name] or HOST_NAME[name] then return false end
  for _, pattern in ipairs(M.NOT_PLACES) do if name:match(pattern) then return false end end
  -- a Battle Tent: only where the editor's user chose it over the contest hall
  if TENT_TOWN[name] and not M.tentOn(S.project, TENT_TOWN[name]) then return false end
  if M.DIFFERENT[name] then return true end
  local data = require("Generation").dataMaps(S) or {}
  local id = M.newId(S, name)
  return data[id] == nil or ((S.project or {}).gen3EmHoennNew or {})[id] == true
end

--- The game's map prefix ("RU_" / "SA_").
function M.prefix(S)
  if S._emHoennPrefix == nil then
    local found
    for id in pairs(require("Generation").dataMaps(S) or {}) do
      found = type(id) == "string" and id:match("^(%u%u_)LITTLEROOT_TOWN$") or found
      if found then break end
    end
    S._emHoennPrefix = found or ((S.project or {}).game == "ruby" and "RU_" or "SA_")
  end
  return S._emHoennPrefix
end

-- A song for an Emerald-only place: Emerald's own if this game has it too (the
-- two number their songs alike), else what this game plays on that kind of map.
local function musicFor(S, header)
  local data = require("Generation").dataMaps(S) or {}
  local has, byType = {}, {}
  for _, def in pairs(data) do
    if def.music then
      has[def.music] = true
      local t = tostring(def.mapType)
      byType[t] = byType[t] or {}
      byType[t][def.music] = (byType[t][def.music] or 0) + 1
    end
  end
  if header.music and has[header.music] then return header.music end
  local best, n
  for song, count in pairs(byType[tostring(header.mapType)] or {}) do
    if not n or count > n or (count == n and song < best) then best, n = song, count end
  end
  return best
end

-- Emerald's everyday people on an Emerald-only place (Gen3EmLink.peopleFor), in
-- this game's own numbering: the sprite and movement numbers are the same family's
local function peopleFor(p, eid, events)
  local list = Em().peopleFor(p, eid)
  local byId = {}
  for _, o in ipairs(((events or {})[eid] or {}).objects or {}) do byId[o.localId] = o end
  for _, o in ipairs(list) do
    local e = byId[o.localId] or {}
    o.graphicsId, o.graphics = o.emGfx, o.emGfx
    o.movementType = e.movementType or o.movementType
  end
  return list
end

-- A list of events as one number, to tell whether it was edited since this wrote it
local function sum(rows)
  local h, n = 7, 0
  local function add(v)
    local t = type(v)
    if t == "table" then
      local keys = {}
      for k in pairs(v) do keys[#keys + 1] = tostring(k) end
      table.sort(keys)
      for _, k in ipairs(keys) do
        add(k)
        local x = v[k]
        if x == nil then x = v[tonumber(k)] end
        add(x)
      end
    else
      local str = t .. ":" .. tostring(v)
      for i = 1, #str do h = (h * 31 + str:byte(i)) % 2147483647 end
    end
    n = n + 1
  end
  add(rows or {})
  return h .. ":" .. n
end

-- Was a list this wrote edited since? By its number; a swap made before those
-- were kept is compared with the game's list instead: anything but a place
-- differing (a script, a look, one more person) is an edit of yours.
local function editedSince(rows, rec, kind, game)
  if rec.sums then return rec.sums[kind] ~= nil and sum(rows) ~= rec.sums[kind] end
  game = game or {}
  local mine = {}
  for _, row in ipairs(rows) do if not (type(row) == "table" and row.emHoenn) then mine[#mine + 1] = row end end
  if #mine ~= #game then return true end
  local function differs(a, b)
    for k, v in pairs(a) do
      if k ~= "x" and k ~= "y" and k ~= "elevation" and k ~= "emHoennWas" and k ~= "destMap" and k ~= "destWarp" and sum(v) ~= sum(b[k]) then return true end
    end
    return false
  end
  for i, row in ipairs(mine) do
    if differs(row, game[i]) or differs(game[i], row) then return true end
  end
  return false
end

-- A list this wrote and you edited afterwards, as your own list: without the
-- doors this added, and with a door it sent to a Battle Tent leading back
local function asYours(rows)
  local out = {}
  for _, row in ipairs(rows or {}) do
    if not (type(row) == "table" and row.emHoenn) then
      local r = copy(row)
      if type(r) == "table" and r.emHoennWas then
        r.destMap, r.destWarp, r.emHoennWas = r.emHoennWas[1], r.emHoennWas[2], nil
      end
      out[#out + 1] = r
    end
  end
  return out
end

-- What the map's events go back to when a swap is undone: your own list from
-- before (or as you edited it since), else the game's (the edit is dropped).
local function restore(patch, rec, game)
  for kind in pairs(rec.kinds or {}) do
    if patch[kind] and editedSince(patch[kind], rec, kind, (game or {})[kind]) then
      patch[kind] = asYours(patch[kind])
    else
      patch[kind] = rec.own and rec.own[kind] or nil
    end
  end
end

--- Swap the maps (the switch going on, or again after an update: maps already
-- swapped are done again from the game's own events). Returns swapped, skipped
-- (maps you have edited, left alone), moved, check, kept (buildings and caves
-- that stay on the game's own layout), added (Emerald-only places), or nil and why.
function M.apply(S)
  local p = S.project
  if not M.host(p) then return nil, "Emerald's Hoenn is for Ruby and Sapphire projects" end
  if not Em().editor() then return nil, "Import Emerald first (PROJECT)" end
  local maps = M.maps(S)
  if #maps == 0 then return nil, "The Emerald import has no maps this game shares" end
  local data = require("Generation").dataMaps(S)
  local events, warps = emEvents() or {}, emWarps() or {}
  local layouts = (Em().manifest() or {}).layouts or {}
  local prefix = M.prefix(S)
  p.gen3MapLayouts = p.gen3MapLayouts or {}
  p.gen3 = p.gen3 or {}; p.gen3.maps = p.gen3.maps or {}
  p.gen3EmHoennMaps = p.gen3EmHoennMaps or {}
  local swapped, skipped, moved, check, kept, report = 0, 0, 0, 0, 0, {}
  local function undo(id, done)
    -- a map this swapped before and no longer does
    if not done then return end
    local spec, patch = p.gen3MapLayouts[id], p.gen3.maps[id]
    if spec and spec.emHoenn then p.gen3MapLayouts[id] = nil end
    if patch then
      restore(patch, done, data[id])
      if next(patch) == nil then p.gen3.maps[id] = nil end
    end
    p.gen3EmHoennMaps[id] = nil
  end
  -- the Emerald-only places added before are made again below
  M.removeNew(p)
  local extraMemo = {}
  local function extra(name)
    if name == nil then return false end
    if extraMemo[name] == nil then extraMemo[name] = M.emeraldOnly(S, name) end
    return extraMemo[name]
  end
  local doorOf, swappedNames = {}, {} -- per Emerald map name: Emerald's door number -> the map's
  for _, m in ipairs(maps) do
    local id, done = m.id, p.gen3EmHoennMaps[m.id]
    local spec = p.gen3MapLayouts[id]
    local edited = (p.layeredMaps or {})[id] or (p.maps or {})[id] or (spec and not spec.emHoenn)
      or next((p.gen3Terrain or {})[id] or {}) ~= nil
    local theirs = not edited and Em().layout(Em().mapSource(m.eid)) or nil
    -- from your own events where you edited them (before the swap, or since:
    -- people you changed keep their scripts, looks and places), else the game's
    local patch = p.gen3.maps[id]
    local base, yours, settled = {}, {}, {}
    for _, kind in ipairs(KINDS) do
      local mine = patch and patch[kind]
      if mine and done and done.settled and done.settled[kind] then settled[kind] = true end
      if mine and done and done.kinds[kind] then
        if editedSince(mine, done, kind, (data[id] or {})[kind]) then mine, settled[kind] = asYours(mine), true
        else mine = done.own and done.own[kind] or nil end
      end
      base[kind], yours[kind] = mine or (data[id] or {})[kind], mine
    end
    local function rowsOf(kind) return base[kind] end
    local own = theirs and require("Gen3Map").layout(S.data, id, nil) or nil
    local why = theirs and M.compatible(S, m.name, data[id], own, theirs, rowsOf("warps"), warps[m.eid], extra) or nil
    if edited or not theirs then
      skipped = skipped + 1
      report[#report + 1] = m.name .. ": left alone (" .. (edited and "you have edited it" or "missing from the Emerald import") .. ")"
    elseif why then
      undo(id, done)
      kept = kept + 1
      report[#report + 1] = m.name .. ": KEPT the game's own map (" .. why .. ")"
    else
      local lists, notes, n, c, emIndex = M.fit(rowsOf, own, theirs, events[m.eid], warps[m.eid], extra, function(name) return M.newId(S, name) end,
        yours.objects and (data[id] or {}).objects or nil, settled)
      local info = layouts[m.eid]
      p.gen3MapLayouts[id] = { source = Em().mapSource(m.eid), width = info.width, height = info.height, blank = false, emHoenn = true }
      local rec = { kinds = {}, sums = {}, own = {}, made = done and done.made or patch == nil }
      for _, kind in ipairs(KINDS) do
        if lists[kind] then
          patch = patch or {}
          patch[kind] = lists[kind]
          rec.kinds[kind], rec.sums[kind] = true, sum(lists[kind])
          -- your own list, kept for the switch going off
          if yours[kind] then rec.own[kind] = copy(yours[kind]) end
        elseif patch and done and done.kinds[kind] then
          patch[kind] = yours[kind]
        end
      end
      if next(rec.own) == nil then rec.own = nil end
      if next(settled) ~= nil then rec.settled = settled end
      if patch and next(patch) == nil then patch = nil end
      p.gen3.maps[id] = patch
      p.gen3EmHoennMaps[id] = rec
      swapped, moved, check = swapped + 1, moved + n, check + c
      doorOf[M.nameOf(m.eid)] = emIndex
      swappedNames[M.nameOf(m.eid)] = id
      for _, line in ipairs(notes) do report[#report + 1] = m.name .. ": " .. line end
    end
  end

  -- Emerald-only places: the ones a door of a swapped map (or of another such
  -- place) leads to. Layout, tiles, doors, signs, everyday people, wild Pokemon.
  local queue, found = {}, {}
  local function reach(name)
    if name and extra(name) and not found[name] then found[name] = true; queue[#queue + 1] = name end
  end
  for name in pairs(swappedNames) do
    for _, w in ipairs(warps["EM_" .. name] or {}) do reach(M.nameOf(w.destMap)) end
  end
  local connections = luaFile("data/generated/gba/connections.lua") or {}
  local n = 1
  while n <= #queue do
    local eid = "EM_" .. queue[n]; n = n + 1
    for _, w in ipairs(warps[eid] or {}) do reach(M.nameOf(w.destMap)) end
    for _, c in ipairs(connections[eid] or {}) do reach(M.nameOf(c.map)) end
  end
  table.sort(queue)
  local added = 0
  p.gen3Modes = p.gen3Modes or {}; p.gen3Modes.maps = p.gen3Modes.maps or {}
  p.gen3EmHoennNew = {}
  for _, name in ipairs(queue) do
    local eid, id = "EM_" .. name, M.newId(S, name)
    local info = layouts[eid]
    local header = Em().header(eid) or {}
    local def = { id = id, name = id, width = info.width, height = info.height, pair = Em().pairName(info.pair),
      objects = {}, bgEvents = {}, coordEvents = {}, mapScripts = {}, warps = {}, connections = {} }
    for _, key in ipairs({ "mapType", "weather", "showMapName", "allowEscaping",
        "allowRunning", "bikingAllowed", "floorNum", "battleType" }) do
      if header[key] ~= nil then def[key] = header[key] end
    end
    -- the name shown on arrival: Emerald's, read from the import in the game
    if header.regionMapSectionId ~= nil then def.regionMapSectionId = require("Gen3EmLinkRuntime").SECTION + header.regionMapSectionId end
    def.music = musicFor(S, header)
    for _, w in ipairs(warps[eid] or {}) do
      local dest = M.nameOf(w.destMap)
      local row = { x = w.x, y = w.y, destMap = w.destMap, destWarp = w.destWarp }
      if dest and found[dest] then
        row.destMap = M.newId(S, dest)
      elseif dest then
        -- back into the game's own world: the door Emerald's door became
        local hostId = prefix .. M.hostName(dest)
        row.destMap = hostId
        local index = (doorOf[dest] or {})[w.destWarp]
        if index then row.destWarp = index
        elseif data[hostId] then
          row.destWarp = 1
          report[#report + 1] = name .. ": CHECK door at " .. w.x .. "," .. w.y .. " leads to " .. M.hostName(dest) .. ", which kept the game's own map (its first door is used)"
          check = check + 1
        end
      end
      def.warps[#def.warps + 1] = row
    end
    local rows = {}
    for _, c in ipairs(connections[eid] or {}) do
      local dest = M.nameOf(c.map)
      if dest and found[dest] then rows[#rows + 1] = { dir = c.dir, map = M.newId(S, dest), offset = c.offset } end
    end
    def.connections = require("Gen3Connections").normalize(rows)
    def.bgEvents = (Em().signsFor(p, eid))
    def.objects = peopleFor(p, eid, events)
    p.gen3MapLayouts[id] = { source = Em().mapSource(eid), width = info.width, height = info.height, blank = false, emHoenn = true }
    p.gen3.maps[id] = def
    p.gen3Modes.maps[id] = "register"
    p.gen3EmHoennNew[id] = true
    added = added + 1
    report[#report + 1] = name .. ": ADDED (Emerald only): " .. #def.warps .. " doors, " .. #def.bgEvents .. " signs, " .. #def.objects .. " people"
  end
  p.gen3EmHoenn = true
  p.gen3EmHoennReport = report
  if S.data then S.data._gen3DerivedLayouts = nil end
  pcall(function() Em().addTalk(S) end)
  Em().refresh(S)
  return swapped, skipped, moved, check, kept, added
end

--- A town's contest hall building: Emerald's Battle Tent (on) or the game's
-- own contest hall (off). Swaps again when Emerald's Hoenn is on.
function M.setTent(S, town, on)
  local p = S.project
  if not M.TENTS[town] then return false end
  p.gen3EmHoennTents = p.gen3EmHoennTents or {}
  p.gen3EmHoennTents[town] = on and true or nil
  if next(p.gen3EmHoennTents) == nil then p.gen3EmHoennTents = nil end
  if M.enabled(p) then
    local swapped, why = M.apply(S)
    if not swapped then return false, why end
  end
  return true
end

--- Take the Emerald-only places this added back out.
function M.removeNew(p)
  local n = 0
  for id in pairs(p.gen3EmHoennNew or {}) do
    if ((p.gen3MapLayouts or {})[id] or {}).emHoenn then p.gen3MapLayouts[id] = nil end
    if p.gen3 and p.gen3.maps then p.gen3.maps[id] = nil end
    if p.gen3Modes and p.gen3Modes.maps then p.gen3Modes.maps[id] = nil end
    n = n + 1
  end
  p.gen3EmHoennNew = nil
  return n
end

--- The switch going off: the maps go back to the game's own layouts, and the
-- event lists this set go back to the game's.
function M.remove(S)
  local p = S.project
  local n = 0
  for id, rec in pairs(p.gen3EmHoennMaps or {}) do
    local spec = (p.gen3MapLayouts or {})[id]
    if spec and spec.emHoenn then p.gen3MapLayouts[id] = nil; n = n + 1 end
    local patch = ((p.gen3 or {}).maps or {})[id]
    if patch then
      restore(patch, rec, (require("Generation").dataMaps(S) or {})[id])
      if next(patch) == nil then p.gen3.maps[id] = nil end
    end
  end
  M.removeNew(p)
  -- the signs and people of those places (the names of Emerald's words)
  p.gen3EmSigns, p.gen3EmTalk = nil, nil
  p.gen3EmHoenn, p.gen3EmHoennMaps, p.gen3EmHoennReport = nil, nil, nil
  if S.data then S.data._gen3DerivedLayouts = nil end
  Em().refresh(S)
  return n
end

function M.setEnabled(S, on)
  if (S.project.gen3EmHoenn == true) == (on == true) then return false end
  if on then
    local swapped, skipped, moved, check, kept, added = M.apply(S)
    if not swapped then return false, skipped end
    return true, ("Emerald's Hoenn on: %d maps now use Emerald's layout, %d Emerald-only places added%s%s; %d people, doors, triggers and signs moved to fit%s"):format(
      swapped, added, kept > 0 and (", " .. kept .. " buildings and caves keep the game's own (Description)") or "",
      skipped > 0 and (", " .. skipped .. " you edited left alone") or "", moved,
      check > 0 and ("; " .. check .. " to check by hand (Description)") or "")
  end
  local n = M.remove(S)
  return true, ("Emerald's Hoenn off: %d maps are back on the game's own layouts"):format(n)
end

--- The game side: Emerald's tiles, layouts, doors and tile behaviours, read
-- from the player's Emerald import (called by Gen3EmLink.emit for a Ruby /
-- Sapphire project that uses any).
function M.emit(project, encode, out)
  -- the Emerald-only places: their wild Pokemon (named by Emerald's list), and
  -- the steps of their signs and everyday people
  local wild, any = {}, false
  for id in pairs(project.gen3EmHoennNew or {}) do
    local spec = (project.gen3MapLayouts or {})[id]
    local key = spec and Em().editor() and Em().wildKey(spec.source:sub(#Em().MAP + 1))
    if key then wild[id] = key end
    any = true
  end
  local prefix = project.game == "ruby" and "RU_" or "SA_"
  out[#out + 1] = "local emLink=(function()\n" .. assert(love.filesystem.read("tools/content-editor/Gen3EmLinkRuntime.lua"),
    "Gen3EmLinkRuntime.lua missing") .. "\nend)()\nemLink.install(mod," .. encode({ message = M.MESSAGE, host = "rse",
    wild = any and wild or nil, signs = any and project.gen3EmSigns or nil, people = any and project.gen3EmTalk or nil,
    nurseMap = prefix .. "OLDALE_TOWN_POKEMON_CENTER_1F" }) .. ")"
end

return M
