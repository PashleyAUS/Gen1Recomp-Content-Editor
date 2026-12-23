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
-- The Battle Tower's island is the one place rebuilt whole (M.REBUILT): Emerald
-- made its Battle Frontier there, on the same map number, so the game's own
-- ferry lands on it. Every Frontier map comes along as a new map.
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
-- The Battle Frontier. Emerald built it on the Battle Tower's island and kept
-- the island's map number (pokeemerald MAP_BATTLE_FRONTIER_OUTSIDE_WEST is
-- pokeruby's MAP_BATTLE_TOWER_OUTSIDE, group 26 map 4), which the ferry's
-- scripts warp to. So the game's map is rebuilt as the west half of Emerald's
-- Frontier: Emerald's doors, signs and everyday people replace its own, and
-- the ferry (the lady and the ship, with the game's own scripts) moves to
-- Emerald's dock. Every other Frontier map is added as a new map.
--   keep:   the game's people that stay { its local id = Emerald's, whose place it takes }
--   arrive: where the game's scripts land the player there, and Emerald's spot
--   fly:    the Emerald map Fly lands on (its spot is read from the import)
--   music:  the game's maps whose song Frontier places play, outdoors and in
--   tower:  Emerald's Battle Tower lobby and the game's own, which stays
--           behind the tower's door unless Emerald's is chosen (M.setEmTower)
M.REBUILT = {
  BATTLE_TOWER_OUTSIDE = { em = "BATTLE_FRONTIER_OUTSIDE_WEST", keep = { [4] = 2, [5] = 3 },
    arrive = { group = 26, num = 4, from = { 19, 23 }, to = { 19, 67 } },
    fly = "BATTLE_FRONTIER_OUTSIDE_EAST",
    music = { outdoor = "BATTLE_TOWER_OUTSIDE", indoor = "BATTLE_TOWER_LOBBY" },
    tower = { em = "BATTLE_FRONTIER_BATTLE_TOWER_LOBBY", own = "BATTLE_TOWER_LOBBY" } },
}
-- Every map of these is added when the Frontier is on, reached by a door or not
M.FRONTIER = { "^BATTLE_FRONTIER_", "^ARTISAN_CAVE_" }
local REBUILT_HOST = {}
for host, re in pairs(M.REBUILT) do REBUILT_HOST[re.em] = host end
local function frontierName(name)
  for _, pattern in ipairs(M.FRONTIER) do if name:match(pattern) then return true end end
  return false
end
--- GAME PATCHES > Emerald's Hoenn > Battle Frontier: on unless turned off
-- (off: the Battle Tower's island stays the game's own).
function M.frontierOn(project) return (project or {}).gen3EmHoennFrontier ~= false end
--- ... > Emerald's Battle Tower: Emerald's lobby behind the tower's door,
-- instead of the game's own Battle Tower.
function M.emTowerOn(project) return (project or {}).gen3EmHoennTower == true end
--- ... > Battle Frontier challenges: on the Frontier's indoor maps the game
-- runs Emerald's own scripts (Gen3EmLinkRuntime, cfg.scope), so the
-- facilities take challenges. On unless turned off (off: everyday people only).
function M.challengesOn(project) return (project or {}).gen3EmHoennChallenges ~= false end
function M.setChallenges(S, on)
  local p = S.project
  if M.challengesOn(p) == (on == true) then return false end
  if on then p.gen3EmHoennChallenges = nil else p.gen3EmHoennChallenges = false end
  return true
end
--- ... > Added Pokemon in the Frontier: Pokemon a mod has added are given a
-- Battle Frontier set and offered by trainers and the Factory (and in the
-- game's own Battle Tower) where Pokemon of their strength are
-- (Gen3EmLinkRuntime, cfg.modMons). On unless turned off.
function M.modMonsOn(project) return (project or {}).gen3EmHoennModMons ~= false end
function M.setModMons(S, on)
  local p = S.project
  if M.modMonsOn(p) == (on == true) then return false end
  if on then p.gen3EmHoennModMons = nil else p.gen3EmHoennModMons = false end
  return true
end
--- The maps that run Emerald's scripts: the Frontier's buildings and rooms.
-- (not the Pokemon Center's upstairs: its link rooms are not in this game)
function M.scoped(name)
  return type(name) == "string" and name:match("^BATTLE_FRONTIER_") ~= nil and not name:match("OUTSIDE")
    and not name:match("POKEMON_CENTER_2F$")
end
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

--- Does the game itself have a map of this name? (true / false; nil when
-- the game's own list cannot be read.)
-- The editor's loaded maps are not a safe answer: they also hold whatever
-- other mods in the game's mods folder add, and earlier builds of this very
-- mod. With one of those loaded, every Emerald-only place (the Battle
-- Frontier's rooms, Mirage Tower...) looked like a map of the game's own, so
-- none was added to the mod and the doors of the swapped maps led nowhere.
function M.gameHas(S, name)
  if type(name) ~= "string" then return nil end
  local game = ((S or {}).project or {}).game
  if game ~= "ruby" and game ~= "sapphire" then game = M.prefix(S) == "RU_" and "ruby" or "sapphire" end
  local ok, names = pcall(function() return require("src.core.game3.constants").of(game).map_groups.byName end)
  if not ok or type(names) ~= "table" or next(names) == nil then return nil end
  return names["MAP_" .. name] ~= nil
end

--- The maps the switch swaps: a sorted list of { id =, eid =, name = }.
function M.maps(S)
  local out = {}
  local layouts = (Em().manifest() or {}).layouts or {}
  local p = S.project or {}
  for id in pairs(require("Generation").dataMaps(S) or {}) do
    local name = M.nameOf(id)
    local re = name and M.frontierOn(p) and M.REBUILT[name] or nil
    local em = name and (re and re.em or M.emName(name))
    if name and M.wanted(name) and not M.DIFFERENT[name] and layouts["EM_" .. em] and not (p.gen3EmHoennNew or {})[id]
        and M.gameHas(S, name) ~= false then
      out[#out + 1] = { id = id, eid = "EM_" .. em, name = name, rebuilt = re }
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
  -- the Battle Frontier: all of it or none; its west half is the game's own map
  local frontier = frontierName(name)
  if frontier and (not M.frontierOn(S.project) or REBUILT_HOST[name]) then return false end
  for _, pattern in ipairs(M.NOT_PLACES) do if not frontier and name:match(pattern) then return false end end
  -- a Battle Tent: only where the editor's user chose it over the contest hall
  if TENT_TOWN[name] and not M.tentOn(S.project, TENT_TOWN[name]) then return false end
  if M.DIFFERENT[name] then return true end
  -- Free unless the id is taken: by a map of the game's own, or by a map
  -- this project made itself. What the editor happens to have loaded under
  -- the id does not count (see M.gameHas).
  local id = M.newId(S, name)
  local p = S.project or {}
  if (p.gen3EmHoennNew or {})[id] == true then return true end
  if (p.maps or {})[id] ~= nil or (p.layeredMaps or {})[id] ~= nil then return false end
  local has = M.gameHas(S, name)
  if has == nil then return (require("Generation").dataMaps(S) or {})[id] == nil end
  return not has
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
local function musicFor(S, header, name)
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
  -- a Battle Frontier place (its songs are Emerald's alone): the song of the
  -- game's own Battle Tower, outside or in
  if name and name:match("^BATTLE_FRONTIER_") then
    for _, re in pairs(M.REBUILT) do
      local own = re.music and data[M.prefix(S) .. (name:match("OUTSIDE") and re.music.outdoor or re.music.indoor)]
      if own and own.music then return own.music end
    end
  end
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
    -- (a rebuilt map's lists are for Emerald's ground: they go back whole)
    if not rec.rebuilt and patch[kind] and editedSince(patch[kind], rec, kind, (game or {})[kind]) then
      patch[kind] = asYours(patch[kind])
    else
      patch[kind] = rec.own and rec.own[kind] or nil
    end
  end
  if rec.conn then patch.connections = rec.ownConn or nil end
end

-- Where the game's scripts land the player on a rebuilt map (the harbors'
-- ferry scripts warp to the Battle Tower's dock): Emerald's spot instead. The
-- scripts become scripts of the project's with that one step changed
-- (project.gen3EmHoennScripts remembers which, for M.unland).
local WARP_OPS = { warp = true, warpsilent = true, warpdoor = true, warpteleport = true }
local function land(S, re, report)
  local p, a = S.project, re.arrive
  local ok, catalog = pcall(function() return require("Gen3").catalog(S.data, "map_scripts") end)
  if not (a and ok and type(catalog) == "table") then return 0 end
  p.gen3 = p.gen3 or {}
  local own = p.gen3.map_scripts or {}
  local keys, n = {}, 0
  for key in pairs(catalog) do keys[#keys + 1] = key end
  for key in pairs(own) do if catalog[key] == nil then keys[#keys + 1] = key end end
  table.sort(keys, function(x, y) return tostring(x) < tostring(y) end)
  for _, key in ipairs(keys) do
    local steps = own[key] or catalog[key]
    local hits
    for i, step in ipairs(type(steps) == "table" and steps or {}) do
      if type(step) == "table" and WARP_OPS[step.op] and tonumber(step[1]) == a.group and tonumber(step[2]) == a.num
          and tonumber(step[4]) == a.from[1] and tonumber(step[5]) == a.from[2] then
        hits = hits or {}
        hits[#hits + 1] = i
      end
    end
    if hits then
      local made = own[key] == nil
      local list = made and copy(steps) or steps
      for _, i in ipairs(hits) do list[i][4], list[i][5] = a.to[1], a.to[2] end
      p.gen3.map_scripts = p.gen3.map_scripts or own
      p.gen3.map_scripts[key] = list
      own = p.gen3.map_scripts
      p.gen3EmHoennScripts = p.gen3EmHoennScripts or {}
      p.gen3EmHoennScripts[key] = { rows = hits, from = { a.from[1], a.from[2] }, to = { a.to[1], a.to[2] }, made = made }
      n = n + #hits
      report[#report + 1] = ("script %s: lands at %d,%d now (was %d,%d)"):format(tostring(key), a.to[1], a.to[2], a.from[1], a.from[2])
    end
  end
  return n
end

--- Put those landing spots back (a script only this changed is the game's own again).
function M.unland(S)
  local p = S.project
  local own = (p.gen3 or {}).map_scripts
  local catalog
  for key, rec in pairs(p.gen3EmHoennScripts or {}) do
    local list = own and own[key]
    if type(list) == "table" then
      for _, i in ipairs(rec.rows or {}) do
        local step = list[i]
        if type(step) == "table" and tonumber(step[4]) == rec.to[1] and tonumber(step[5]) == rec.to[2] then
          step[4], step[5] = rec.from[1], rec.from[2]
        end
      end
      if rec.made then
        if catalog == nil then
          local ok, value = pcall(function() return require("Gen3").catalog(S.data, "map_scripts") end)
          catalog = ok and type(value) == "table" and value or false
        end
        if catalog and catalog[key] and sum(list) == sum(catalog[key]) then own[key] = nil end
      end
    end
  end
  if own and next(own) == nil and next(p.gen3EmHoennScripts or {}) ~= nil then p.gen3.map_scripts = nil end
  p.gen3EmHoennScripts = nil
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
  -- what the last swap did that this one does not: maps no longer swapped (the
  -- Battle Frontier turned off), doors of the game's own maps that led onto a
  -- rebuilt one, and the scripts' landing spots. Done again below where due.
  local listed, gone = {}, {}
  for _, m in ipairs(maps) do listed[m.id] = true end
  for id, rec in pairs(p.gen3EmHoennMaps) do
    if rec.link or not listed[id] then gone[#gone + 1] = id end
  end
  for _, id in ipairs(gone) do undo(id, p.gen3EmHoennMaps[id]) end
  M.unland(S)
  p.gen3EmHoennFly = nil
  -- the Emerald-only places added before are made again below, and with them
  -- the steps of their signs and people
  M.removeNew(p)
  p.gen3EmSigns, p.gen3EmTalk = nil, nil
  local extraMemo = {}
  local function extra(name)
    if name == nil then return false end
    if extraMemo[name] == nil then extraMemo[name] = M.emeraldOnly(S, name) end
    return extraMemo[name]
  end
  local doorOf, swappedNames = {}, {} -- per Emerald map name: Emerald's door number -> the map's
  local rebuilds, rebuiltId = {}, {} -- the maps rebuilt whole (M.REBUILT); Emerald's name -> the map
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
    local re = m.rebuilt
    local why = theirs and not re and M.compatible(S, m.name, data[id], own, theirs, rowsOf("warps"), warps[m.eid], extra) or nil
    if edited or not theirs then
      skipped = skipped + 1
      report[#report + 1] = m.name .. ": left alone (" .. (edited and "you have edited it" or "missing from the Emerald import") .. ")"
    elseif re then
      -- rebuilt whole on Emerald's map: its lists are made below, once the
      -- places its doors lead to are known. Its doors keep Emerald's numbers.
      local info = layouts[m.eid]
      p.gen3MapLayouts[id] = { source = Em().mapSource(m.eid), width = info.width, height = info.height, blank = false, emHoenn = true }
      local same = {}
      for j in ipairs(warps[m.eid] or {}) do same[j] = j end
      doorOf[M.nameOf(m.eid)] = same
      swappedNames[M.nameOf(m.eid)] = id
      rebuiltId[M.nameOf(m.eid)] = id
      rebuilds[#rebuilds + 1] = { id = id, eid = m.eid, name = m.name, re = re, done = done, patch = patch,
        base = base, yours = yours, settled = settled, theirs = theirs }
      swapped = swapped + 1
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
  local connections = luaFile("data/generated/gba/connections.lua") or {}
  for name in pairs(swappedNames) do
    for _, w in ipairs(warps["EM_" .. name] or {}) do reach(M.nameOf(w.destMap)) end
  end
  -- the Battle Frontier whole (its rooms are reached by Emerald's scripts, not
  -- doors), once its island is this game's
  if #rebuilds > 0 then
    for name in pairs(rebuiltId) do
      for _, c in ipairs(connections["EM_" .. name] or {}) do reach(M.nameOf(c.map)) end
    end
    local names = {}
    for eid in pairs(layouts) do
      local name = M.nameOf(eid)
      if name and frontierName(name) then names[#names + 1] = name end
    end
    table.sort(names)
    for _, name in ipairs(names) do reach(name) end
  end
  local n = 1
  while n <= #queue do
    local eid = "EM_" .. queue[n]; n = n + 1
    for _, w in ipairs(warps[eid] or {}) do reach(M.nameOf(w.destMap)) end
    for _, c in ipairs(connections[eid] or {}) do reach(M.nameOf(c.map)) end
  end
  table.sort(queue)
  local added = 0
  -- The game's own Battle Tower behind the Frontier's tower door (unless
  -- Emerald's lobby was chosen): Emerald's lobby name -> { id, warp, from }
  local ownTower, island, outside = {}, {}, {}
  for _, r in ipairs(rebuilds) do
    -- the island's outdoor maps, by Emerald's names: where a building's front door is
    outside[M.nameOf(r.eid)] = true
    for _, c in ipairs(connections[r.eid] or {}) do
      if M.nameOf(c.map) then outside[M.nameOf(c.map)] = true end
    end
    local t = r.re.tower
    local ownId = t and prefix .. t.own
    if t and not M.emTowerOn(p) and data[ownId] and found[t.em] then
      local back
      for i, w in ipairs(data[ownId].warps or {}) do if not back and w.destMap == r.id then back = i end end
      if back then ownTower[t.em] = { id = ownId, warp = back, host = r.id, name = t.own } end
    end
    -- its places are on the game's own Town Map where the island is (Emerald
    -- kept the island's number there)
    local n = (Em().header(r.eid) or {}).regionMapSectionId
    local mine = (data[r.id] or {}).regionMapSectionId
    if n ~= nil and (mine == nil or mine == n) then island[n] = true end
  end
  -- Emerald's door `w` (number `index`) of the map `from` (Emerald's name
  -- `emFrom`, this game's id `fromId`) as this game's
  local function door(w, from, fromId, index, emFrom)
    local dest = M.nameOf(w.destMap)
    local row = { x = w.x, y = w.y, destMap = w.destMap, destWarp = w.destWarp }
    if w.elevation ~= nil then row.elevation = w.elevation end
    local own = dest and outside[emFrom] and ownTower[dest]
    if own then
      row.destMap, row.destWarp = own.id, own.warp
      own.from = own.from or { fromId, index }
    elseif dest and found[dest] then
      row.destMap = M.newId(S, dest)
    elseif dest then
      -- back into the game's own world: the door Emerald's door became
      local hostId = rebuiltId[dest] or (prefix .. M.hostName(dest))
      row.destMap = hostId
      local to = (doorOf[dest] or {})[w.destWarp]
      if to then row.destWarp = to
      elseif data[hostId] then
        row.destWarp = 1
        report[#report + 1] = from .. ": CHECK door at " .. w.x .. "," .. w.y .. " leads to " .. M.hostName(dest) .. ", which kept the game's own map (its first door is used)"
        check = check + 1
      else
        -- nowhere in this game (a link room): the door leads back to itself
        row.destMap, row.destWarp = fromId, index
        report[#report + 1] = from .. ": door at " .. w.x .. "," .. w.y .. " (to " .. dest .. ", not in this game) leads nowhere"
      end
    end
    return row
  end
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
    if header.regionMapSectionId ~= nil then
      local n = header.regionMapSectionId
      def.regionMapSectionId = island[n] and n or (require("Gen3EmLinkRuntime").SECTION + n)
    end
    def.music = musicFor(S, header, name)
    for i, w in ipairs(warps[eid] or {}) do def.warps[i] = door(w, name, id, i, name) end
    local rows = {}
    for _, c in ipairs(connections[eid] or {}) do
      local dest = M.nameOf(c.map)
      local to = dest and (found[dest] and M.newId(S, dest) or rebuiltId[dest])
      if to then rows[#rows + 1] = { dir = c.dir, map = to, offset = c.offset } end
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

  -- The maps rebuilt whole: Emerald's doors, signs and everyday people, and of
  -- the game's own people the ones M.REBUILT keeps (the ferry), on Emerald's
  -- spots with their own scripts. A list you edited since stays as you left it.
  for _, r in ipairs(rebuilds) do
    local id, eid, re = r.id, r.eid, r.re
    local lists = {}
    if not r.settled.objects then
      local game, emAt, rows, used = {}, {}, {}, {}
      for _, o in ipairs((data[id] or {}).objects or {}) do if o.localId ~= nil then game[o.localId] = true end end
      for _, e in ipairs((events[eid] or {}).objects or {}) do if e.localId ~= nil then emAt[e.localId] = e end end
      local taken = {}
      for _, o in ipairs(r.base.objects or {}) do
        local e = o.localId ~= nil and re.keep and emAt[re.keep[o.localId]] or nil
        local row
        if e then
          row = copy(o)
          row.x, row.y = e.x, e.y
          if e.elevation ~= nil and row.elevation ~= nil then row.elevation = e.elevation end
          report[#report + 1] = ("%s: person %s kept, at %d,%d"):format(r.name, tostring(o.localId), e.x, e.y)
        elseif o.localId == nil or not game[o.localId] then
          -- one you added: where you put it, or the nearest free tile
          row = copy(o)
          if collAt(r.theirs, row.x, row.y) ~= 0 then
            local x, y = nearest(r.theirs, row.x or 0, row.y or 0, row.elevation, taken)
            if x then row.x, row.y = x, y end
          end
        end
        if row then
          rows[#rows + 1] = row
          if row.localId ~= nil then used[row.localId] = true end
          taken[row.y * 1024 + row.x] = true
        end
      end
      local free = 1
      for _, o in ipairs(peopleFor(p, eid, events)) do
        if used[o.localId] then
          while used[free] do free = free + 1 end
          o.localId, o.index = free, free
        end
        used[o.localId] = true
        rows[#rows + 1] = o
      end
      lists.objects = rows
    end
    if not r.settled.bgEvents then lists.bgEvents = (Em().signsFor(p, eid)) end
    -- (Emerald's step triggers run Emerald's scripts; the game's own were for its own ground)
    if not r.settled.coordEvents and #(r.base.coordEvents or {}) > 0 then lists.coordEvents = {} end
    if not r.settled.warps then
      lists.warps = {}
      for i, w in ipairs(warps[eid] or {}) do lists.warps[i] = door(w, r.name, id, i, M.nameOf(eid)) end
    end
    local patch, done = r.patch, r.done
    local rec = { kinds = {}, sums = {}, own = {}, made = done and done.made or patch == nil, rebuilt = true }
    for _, kind in ipairs(KINDS) do
      if lists[kind] then
        patch = patch or {}
        patch[kind] = lists[kind]
        rec.kinds[kind], rec.sums[kind] = true, sum(lists[kind])
        if done and done.rebuilt then
          if done.own and done.own[kind] then rec.own[kind] = done.own[kind] end
        elseif r.yours[kind] then rec.own[kind] = copy(r.yours[kind]) end
      elseif done and done.kinds[kind] then
        -- your edited list: still this swap's to take back when it goes off
        rec.kinds[kind], rec.sums[kind] = true, (done.sums or {})[kind] or "edited"
        if done.own and done.own[kind] then rec.own[kind] = done.own[kind] end
      end
    end
    -- Emerald's neighbours there (the Frontier's east half)
    local rows = {}
    for _, c in ipairs(connections[eid] or {}) do
      local dest = M.nameOf(c.map)
      if dest and found[dest] then rows[#rows + 1] = { dir = c.dir, map = M.newId(S, dest), offset = c.offset } end
    end
    if #rows > 0 then
      patch = patch or {}
      if done and done.conn then rec.ownConn = done.ownConn
      else rec.ownConn = patch.connections ~= nil and copy(patch.connections) or nil end
      patch.connections = require("Gen3Connections").normalize(rows)
      rec.conn = true
    elseif done and done.conn and patch then
      patch.connections = done.ownConn
    end
    if next(rec.own) == nil then rec.own = nil end
    if next(r.settled) ~= nil then rec.settled = r.settled end
    p.gen3.maps[id] = patch
    p.gen3EmHoennMaps[id] = rec
    report[#report + 1] = ("%s: REBUILT as Emerald's %s: %d doors, %d signs, %d people"):format(r.name, M.nameOf(eid),
      #((patch or {}).warps or {}), #((patch or {}).bgEvents or {}), #((patch or {}).objects or {}))
    -- the game's scripts that warp the player there land on Emerald's spot
    moved = moved + land(S, re, report)
    -- Fly lands where Emerald lands
    local spot
    if re.fly and found[re.fly] then
      local heal = luaFile("data/generated/gba/region_map/heal_locations.lua") or {}
      for _, row in pairs(heal.heal_locations or heal.whiteout or {}) do
        if type(row) == "table" and row.map == "EM_" .. re.fly and tonumber(row.x) and tonumber(row.y) then
          spot = { map = M.newId(S, re.fly), x = tonumber(row.x), y = tonumber(row.y) }
        end
      end
    end
    if not spot and re.arrive then spot = { map = id, x = re.arrive.to[1], y = re.arrive.to[2] } end
    if spot then
      p.gen3EmHoennFly = p.gen3EmHoennFly or {}
      p.gen3EmHoennFly[id] = spot
    end
  end
  -- The game's own Battle Tower, behind the Frontier's tower door: its doors
  -- out lead to that door now
  for _, own in pairs(ownTower) do
    if own.from then
      local patch = p.gen3.maps[own.id]
      local yours = patch and patch.warps
      local rows = copy(yours or data[own.id].warps or {})
      for _, row in ipairs(rows) do
        if row.destMap == own.host then
          row.emHoennWas = { row.destMap, row.destWarp }
          row.destMap, row.destWarp = own.from[1], own.from[2]
        end
      end
      patch = patch or {}
      patch.warps = rows
      p.gen3.maps[own.id] = patch
      p.gen3EmHoennMaps[own.id] = { kinds = { warps = true }, sums = { warps = sum(rows) }, link = true,
        own = yours and { warps = copy(yours) } or nil, made = yours == nil }
      report[#report + 1] = own.name .. ": the game's own, behind the Battle Frontier's tower door (its doors out lead there)"
    end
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

local function setOption(S, key, value)
  local p = S.project
  if p[key] == value then return false end
  local before = p[key]
  p[key] = value
  if M.enabled(p) then
    local swapped, why = M.apply(S)
    if not swapped then p[key] = before; return false, why end
  end
  return true
end
--- The Battle Tower's island: Emerald's Battle Frontier (on, as it starts) or
-- the game's own island (off). Swaps again when Emerald's Hoenn is on.
function M.setFrontier(S, on)
  if on then return setOption(S, "gen3EmHoennFrontier", nil) end
  return setOption(S, "gen3EmHoennFrontier", false)
end
--- Behind the Frontier's tower door: Emerald's Battle Tower lobby (on) or the
-- game's own Battle Tower (off, as it starts).
function M.setEmTower(S, on) return setOption(S, "gen3EmHoennTower", on and true or nil) end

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
  M.unland(S)
  p.gen3EmHoennFly = nil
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
  -- the Battle Frontier's challenges: the maps that run Emerald's scripts
  -- ({ map = Emerald's map }), and the other maps Emerald's scripts may name
  local scope
  if M.challengesOn(project) then
    local maps, also, music = {}, {}, {}
    local function eidOf(id)
      local spec = (project.gen3MapLayouts or {})[id]
      local source = spec and spec.emHoenn and type(spec.source) == "string" and spec.source or nil
      return source and source:sub(1, #Em().MAP) == Em().MAP and source:sub(#Em().MAP + 1) or nil
    end
    for id in pairs(project.gen3EmHoennNew or {}) do
      local eid = eidOf(id)
      if eid and M.scoped(M.nameOf(eid)) then
        maps[id] = eid
        -- the place's own song, by Emerald's number (played from Emerald's
        -- sound pack, which is in use on these maps)
        music[id] = tonumber((Em().header(eid) or {}).music)
      elseif eid then also[eid] = id end
    end
    for id, rec in pairs(project.gen3EmHoennMaps or {}) do
      local eid = rec.rebuilt and eidOf(id)
      if eid then also[eid] = id end
    end
    if next(maps) ~= nil then scope = { maps = maps, also = also, music = music } end
  end
  out[#out + 1] = "local emLink=(function()\n" .. assert(love.filesystem.read("tools/content-editor/Gen3EmLinkRuntime.lua"),
    "Gen3EmLinkRuntime.lua missing") .. "\nend)()\nemLink.install(mod," .. encode({ message = M.MESSAGE, host = "rse",
    wild = any and wild or nil, signs = any and project.gen3EmSigns or nil, people = any and project.gen3EmTalk or nil,
    fly = project.gen3EmHoennFly, scope = scope, modMons = M.modMonsOn(project),
    nurseMap = prefix .. "OLDALE_TOWN_POKEMON_CENTER_1F" }) .. ")"
end

return M
