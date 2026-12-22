-- Seasons: the rules shared by the editor and the game

local Core = {}

Core.SEASONS = { "spring", "summer", "autumn", "winter" }
Core.LABELS = { spring = "Spring", summer = "Summer", autumn = "Autumn", winter = "Winter" }
Core.IS = { spring = true, summer = true, autumn = true, winter = true }

-- Season clock modes
Core.MODES = { months = true, monthly = true, days = true }

Core.DEFAULTS = {
  mode = "monthly", hemisphere = "north", days = 7,
  weather = true, -- seasonal weather odds
  snow = true, -- winter brings snow where it rains
  heat = true,
  recolour = true,
  footprints = true,
}

-- Real seasons by month
local NORTH = { "winter", "winter", "spring", "spring", "spring", "summer", "summer", "summer",
  "autumn", "autumn", "autumn", "winter" }
local FLIP = { spring = "autumn", summer = "winter", autumn = "spring", winter = "summer" }

-- Days since 1 January 2000
local function dayNumber(y, m, d)
  if m <= 2 then y, m = y - 1, m + 12 end
  local era = math.floor(y / 400)
  local yoe = y - era * 400
  local doy = math.floor((153 * (m - 3) + 2) / 5) + d - 1
  local doe = yoe * 365 + math.floor(yoe / 4) - math.floor(yoe / 100) + doy
  return era * 146097 + doe - 730425 -- 730425 = 1 Jan 2000
end
Core.dayNumber = dayNumber

-- The season at a time
function Core.season(cfg, t)
  cfg = cfg or {}
  local mode = Core.MODES[cfg.mode] and cfg.mode or Core.DEFAULTS.mode
  if mode == "monthly" then
    return Core.SEASONS[(t.month - 1) % 4 + 1]
  elseif mode == "days" then
    local n = math.max(1, math.floor(tonumber(cfg.days) or Core.DEFAULTS.days))
    return Core.SEASONS[math.floor(dayNumber(t.year, t.month, t.day) / n) % 4 + 1]
  end
  local s = NORTH[t.month]
  if cfg.hemisphere == "south" then s = FLIP[s] end
  return s
end

-- The look -----------------------------------------------------------------------
-- Which colours change: grass and leaves

local function clamp(v) return math.max(0, math.min(1, v)) end

local function hsv(r, g, b)
  local mx, mn = math.max(r, g, b), math.min(r, g, b)
  local d = mx - mn
  local h = 0
  if d > 0 then
    if mx == r then h = ((g - b) / d) % 6
    elseif mx == g then h = (b - r) / d + 2
    else h = (r - g) / d + 4 end
    h = h * 60
  end
  return h, mx > 0 and d / mx or 0, mx
end

local function rgb(h, s, v)
  s, v = math.max(0, math.min(1, s)), math.max(0, math.min(1, v))
  h = (h % 360) / 60
  local c = v * s
  local x = c * (1 - math.abs(h % 2 - 1))
  local r, g, b
  if h < 1 then r, g, b = c, x, 0
  elseif h < 2 then r, g, b = x, c, 0
  elseif h < 3 then r, g, b = 0, c, x
  elseif h < 4 then r, g, b = 0, x, c
  elseif h < 5 then r, g, b = x, 0, c
  else r, g, b = c, 0, x end
  local m = v - c
  return r + m, g + m, b + m
end

-- Is a colour grass or leaves?
function Core.isGreen(r, g, b)
  local h, s, v = hsv(r, g, b)
  return h >= 65 and h <= 170 and s >= 0.18 and v >= 0.12
end

-- Grass or leaves, by hue
local function grassShare(h) return clamp((h - 125) / 20) end

local function mix(a, b, t) return a + (b - a) * t end

-- The season looks
local AUTUMN_LEAVES = function(h, s, v) return 20 + 24 * v, math.min(1, s * 1.1 + 0.05), v * 0.95 end
local AUTUMN_GRASS = function(h, s, v) return 95, s * 0.55, v * 0.9 end -- dull, olive green
Core.LOOKS = {
  spring = {
    leaves = function(h, s, v) return h - 6, s * 0.9, v + (1 - v) * 0.12 end, -- fresh and light
    grass = function(h, s, v) return 132, math.min(1, s * 1.15 + 0.04), math.min(1, v * 1.02) end, -- vibrant green
  },
  autumn = { leaves = AUTUMN_LEAVES, grass = AUTUMN_GRASS },
  -- Winter
  winter = { snow = true, leaves = AUTUMN_LEAVES, grass = AUTUMN_GRASS },
}
Core.SNOW = { 0.93, 0.96, 1.0 } -- snow white, a touch of blue

-- How much snow a green gets in winter
function Core.snowAmount(v) return clamp(0.12 + 0.88 * v ^ 2.6) end

-- A colour under snow
function Core.snowOver(r, g, b, k)
  return mix(r, Core.SNOW[1], k), mix(g, Core.SNOW[2], k), mix(b, Core.SNOW[3], k)
end

-- Bare rock in winter: how much snow lies on a 5-bit colour, or nil when it is not rock.
-- Three families, measured on the games' cliffs: the pink-brown ramp (Hoenn's and Kanto's
-- mountains, the ash ground), Kanto's tan mountain tops, and Hoenn's olive cliffs.
-- Strong colours (roofs, Mt. Chimney's red faces) and greys are left alone.
function Core.rockSnow(r, g, b)
  local h, s, v = hsv(r / 31, g / 31, b / 31)
  local rock
  if h <= 20 or h >= 325 then
    rock = s <= 0.5 and v >= 0.35 and (s >= 0.2 or (s >= 0.12 and v >= 0.85))
  elseif h < 40 then
    rock = s >= 0.15 and s <= 0.3 and v >= 0.8
  elseif h <= 66 then
    rock = s >= 0.15 and s <= 0.42 and v >= 0.3
  end
  if not rock then return nil end
  return Core.snowAmount(v)
end

-- Strong-coloured rock: Mt. Chimney's red faces, Fallarbor's orange cliffs. Roofs share these
-- colours, so this snow only goes on cliff cells (Core.cliffCells), never by colour alone.
-- Returns the snow amount and whether it is one of the dark shades, or nil.
function Core.cliffSnow(r, g, b)
  if Core.isSandColour(r, g, b) or Core.rockSnow(r, g, b) then return nil end
  local h, s, v = hsv(r / 31, g / 31, b / 31)
  if h < 5 or h > 35 or s <= 0.5 or v < 0.2 then return nil end
  -- a little more than plain rock gets: these shades are dark, and would hardly show it
  return clamp(Core.snowAmount(v) + Core.CLIFF_EXTRA), v < 0.45
end
Core.CLIFF_EXTRA = 0.15
Core.CLIFF_PIXELS = 24 -- a cliff tile has at least this many strong pixels...
Core.CLIFF_DARK = 0.15 -- ...and this share of them dark (measured: cliffs 0.24-0.57, roofs and walls 0)

-- The cells of a map that are strong-coloured cliff. Same callbacks as Core.floorMask.
function Core.cliffCells(w, h, midAt, isFloor, pixel)
  local cells = {}
  if not pixel then return cells end
  local kinds, tiles = {}, {}
  local function cliffTile(mid)
    local v = tiles[mid]
    if v == nil then
      local strong, dark = 0, 0
      for i = 0, 255 do
        local _, top, c = pixel(mid, i % 16, math.floor(i / 16))
        if c and not top then
          local k = kinds[c]
          if k == nil then
            local amount, isDark = Core.cliffSnow(math.floor(c / 1024), math.floor(c / 32) % 32, c % 32)
            k = amount and (isDark and 2 or 1) or 0
            kinds[c] = k
          end
          if k > 0 then strong = strong + 1 end
          if k == 2 then dark = dark + 1 end
        end
      end
      v = strong >= Core.CLIFF_PIXELS and dark >= strong * Core.CLIFF_DARK
      tiles[mid] = v
    end
    return v
  end
  for y = 0, h - 1 do
    for x = 0, w - 1 do
      local mid = midAt(x, y)
      if mid then
        local walk, _, water, door = isFloor(x, y, mid)
        if not walk and not water and not door and cliffTile(mid) then cells[y * w + x] = true end
      end
    end
  end
  return cells
end

-- Winter's parts for a 5-bit colour
function Core.winterParts(r, g, b)
  local fr, fg, fb = r / 31, g / 31, b / 31
  if not Core.isGreen(fr, fg, fb) then
    -- rock keeps its colour under the snow (ground colours are dusted through the floor mask)
    local k = Core.rockSnow(r, g, b)
    if k and not Core.isSandColour(r, g, b) then return fr, fg, fb, k end
    return nil
  end
  local h, s, v = hsv(fr, fg, fb)
  local lr, lg, lb = rgb(AUTUMN_LEAVES(h, s, v))
  local gr, gg, gb = rgb(AUTUMN_GRASS(h, s, v))
  local t = grassShare(h)
  return mix(lr, gr, t), mix(lg, gg, t), mix(lb, gb, t), Core.snowAmount(v)
end

-- Winter on the ground
function Core.isSandColour(r, g, b)
  local h, s, v = hsv(r / 31, g / 31, b / 31)
  return h >= 25 and h <= 62 and s >= 0.15 and s <= 0.8 and v >= 0.6
end
Core.DUST = { light = 0.80, dark = 0.75 }
-- A ground colour dusted with snow, or nil
function Core.dust(r, g, b)
  if not Core.isSandColour(r, g, b) then return nil end
  local _, _, v = hsv(r / 31, g / 31, b / 31)
  local t = v >= 0.88 and Core.DUST.light or Core.DUST.dark
  return mix(r / 31, Core.SNOW[1], t), mix(g / 31, Core.SNOW[2], t), mix(b / 31, Core.SNOW[3], t)
end

-- Put the weather's change back on a season colour
function Core.reapply(s, b, w)
  if w >= b then return math.floor(s + (w - b) * (31 - s) / math.max(31 - b, 1) + 0.5) end
  return math.floor(s * w / math.max(b, 1) + 0.5)
end
-- Harsh sun strength on FireRed / LeafGreen
Core.KANTO_SUN = 0.45

-- Footprints in the snow
Core.PRINT_FRAMES = {
  down = { 0, false, true }, up = { 0, false, false }, left = { 1, false, false }, right = { 1, true, false },
}
-- Bike tyre tracks: the picture's frame by the last step's direction and this one's
Core.TIRE_TRANSITIONS = {
  down = { down = 1, up = 2, left = 7, right = 8 },
  up = { down = 1, up = 2, left = 6, right = 5 },
  left = { down = 5, up = 8, left = 3, right = 4 },
  right = { down = 6, up = 7, left = 3, right = 4 },
}
Core.TIRE_FRAMES = {
  { 2, false, false }, { 2, false, false }, { 1, false, false }, { 1, false, false },
  { 0, false, false }, { 0, true, false }, { 3, true, false }, { 3, false, false },
}
-- frame, hflip, vflip of a tyre track
function Core.tireFrame(last, facing)
  local row = Core.TIRE_TRANSITIONS[last] or Core.TIRE_TRANSITIONS[facing] or Core.TIRE_TRANSITIONS.down
  local f = Core.TIRE_FRAMES[row[facing] or 1]
  return f[1], f[2], f[3]
end
Core.PRINT_DARK = { 0.58, 0.66, 0.82 }
Core.PRINT_LIGHT = { 0.76, 0.82, 0.92 }
-- A footprint's colour in the snow
function Core.printColour(t)
  t = clamp(t)
  return mix(Core.PRINT_DARK[1], Core.PRINT_LIGHT[1], t), mix(Core.PRINT_DARK[2], Core.PRINT_LIGHT[2], t),
    mix(Core.PRINT_DARK[3], Core.PRINT_LIGHT[3], t)
end
-- Is a colour snow-covered in winter?
function Core.snowsOver(r, g, b)
  return Core.isGreen(r / 31, g / 31, b / 31) or Core.isSandColour(r, g, b)
    or (Core.rockSnow(r, g, b) or 0) >= 0.5
end

-- How far past the walkable ground (in cells) its sand may run on
Core.FLOOR_RINGS = 8
-- The smallest shut-in pocket of sand (pixels) that is dusted
Core.SAND_POCKET = 2
-- Water, by colour (r, g, b 0..31)
function Core.isWaterColour(r, g, b)
  local h, s, v = hsv(r, g, b)
  return h >= 185 and h <= 250 and s >= 0.3 and v >= 0.35
end

-- Where the ground gets dusted, per map
function Core.floorMask(w, h, midAt, isFloor, pixel, uses)
  local RINGS, POCKET = Core.FLOOR_RINGS, Core.SAND_POCKET
  local mids, count = {}, {}
  for y = 0, h - 1 do for x = 0, w - 1 do
    local mid = midAt(x, y)
    mids[y * w + x] = mid
    if mid then
      -- how often each metatile is used
      if uses then count[mid] = count[mid] or uses(mid) or 0
      else count[mid] = (count[mid] or 0) + 1 end
    end
  end end
  -- per metatile
  local info = {}
  local function infoOf(mid)
    local t = info[mid]
    if t then return t end
    t = { sandy = {}, cover = {}, colour = {}, covered = false }
    if pixel then
      for py = 0, 15 do for px = 0, 15 do
        local s, cv, key = pixel(mid, px, py)
        t.sandy[py * 16 + px] = s == true
        t.cover[py * 16 + px] = cv == true
        t.colour[py * 16 + px] = key
        if cv then t.covered = true end
      end end
    end
    info[mid] = t
    return t
  end
  local W = w * 16
  -- ground colours: sand, or grass
  local greens = {}
  local function isGround(t, i)
    if t.sandy[i] then return true end
    local c = t.colour[i]
    if not c then return false end
    local g = greens[c]
    if g == nil then
      g = Core.isGreen(math.floor(c / 1024), math.floor(c / 32) % 32, c % 32) == true
      greens[c] = g
    end
    return g
  end
  local tiles, pixels, floor = {}, {}, {}
  local beach = {}
  for cell, mid in pairs(mids) do
    if count[mid] >= 3 then
      local yes, sand = isFloor(cell % w, math.floor(cell / w), mid)
      if yes then floor[cell] = true; beach[cell] = sand == true end
    end
  end
  local seeds = {} -- ground found in walkable tiles that are not floor (below)
  local function floorPixel(gx, gy)
    if gx < 0 or gy < 0 or gx >= W or gy >= h * 16 then return false end
    if seeds[gy * W + gx] then return true end
    local cell = math.floor(gy / 16) * w + math.floor(gx / 16)
    if not floor[cell] then return false end
    local t, i = infoOf(mids[cell]), (gy % 16) * 16 + gx % 16
    -- the flood starts from ground only: not from a door or a roof that happens to be walkable
    return not t.cover[i] and isGround(t, i)
  end
  for cell in pairs(floor) do
    local t = infoOf(mids[cell])
    if not t.covered then tiles[cell] = true
    else
      local bx, by = (cell % w) * 16, math.floor(cell / w) * 16
      for i = 0, 255 do
        if t.sandy[i] and not t.cover[i] then
          pixels[(by + math.floor(i / 16)) * W + bx + i % 16] = true
        end
      end
    end
  end
  if not pixel then return tiles, pixels end
  -- A walkable tile used only once or twice on the map is not taken as floor: it
  -- may be a thing standing on the ground (a pot, a door's awning, a pillar's
  -- foot). A sand-coloured patch in one is ground all the same when
  --   it runs on into sand-coloured ground across the tile's edge (the end of a
  --   path, the next plank), or
  --   it has water beside it, or past its outline, and the tile is next to water
  --   (a plank of a jetty or a bridge), or
  --   it has grass above it and does not run on into something solid (a flower's
  --   centre, a sand patch in the grass; not the foot of a wall), or
  --   it runs on into a patch of another such tile that is ground.
  -- `isFloor`'s third result says a cell is water, its fourth that it is a doorway.
  do
    local D4 = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }
    local rare, waters = {}, {}
    for cell, mid in pairs(mids) do
      if not floor[cell] and count[mid] < 3 and isFloor(cell % w, math.floor(cell / w), mid) then rare[cell] = true end
    end
    local function water(t, i)
      local c = t.colour[i]
      if not c or t.cover[i] then return false end
      local wtr = waters[c]
      if wtr == nil then
        wtr = Core.isWaterColour(math.floor(c / 1024), math.floor(c / 32) % 32, c % 32) == true
        waters[c] = wtr
      end
      return wtr
    end
    -- is the cell, or one of the eight round it, water?
    local wet, doors = {}, {}
    local function waterCell(cell)
      local v = wet[cell]
      if v == nil then
        local _, _, wtr, door = isFloor(cell % w, math.floor(cell / w), mids[cell])
        v = wtr == true; wet[cell] = v; doors[cell] = door == true
      end
      return v
    end
    local function walked(cell)
      if floor[cell] or rare[cell] then return true end
      if doors[cell] == nil then waterCell(cell) end
      return doors[cell]
    end
    local function green(t, i)
      return not t.cover[i] and not t.sandy[i] and isGround(t, i)
    end
    local function byWater(x, y)
      for dy = -1, 1 do for dx = -1, 1 do
        local xx, yy = x + dx, y + dy
        if xx >= 0 and xx < w and yy >= 0 and yy < h and mids[yy * w + xx] and waterCell(yy * w + xx) then return true end
      end end
      return false
    end
    -- water at a pixel of the map
    local function waterAt(gx, gy)
      if gx < 0 or gy < 0 or gx >= W or gy >= h * 16 then return false end
      local cell = math.floor(gy / 16) * w + math.floor(gx / 16)
      if not mids[cell] then return false end
      return water(infoOf(mids[cell]), (gy % 16) * 16 + gx % 16)
    end
    -- every patch, what anchors it, and which patches of other such tiles it runs on into
    local patches, patchAt = {}, {}
    for cell in pairs(rare) do
      local t = infoOf(mids[cell])
      local x, y = cell % w, math.floor(cell / w)
      local seen = {}
      local shore = byWater(x, y)
      patchAt[cell] = {}
      for i = 0, 255 do
        if not seen[i] and t.sandy[i] and not t.cover[i] then
          local part, q = { i }, 1
          local p = { cell = cell, part = part, links = {} }
          local grassy, solid = false, false
          seen[i] = true
          while q <= #part do
            local j = part[q]; q = q + 1
            local jx, jy = j % 16, math.floor(j / 16)
            for _, d in ipairs(D4) do
              local nx, ny = jx + d[1], jy + d[2]
              if nx >= 0 and nx < 16 and ny >= 0 and ny < 16 then
                local nj = ny * 16 + nx
                if not seen[nj] and t.sandy[nj] and not t.cover[nj] then seen[nj] = true; part[#part + 1] = nj
                elseif green(t, nj) then
                  -- grass above it: it lies in the grass (the foot of a wall has the wall above)
                  if d[2] == -1 then grassy = true end
                elseif shore and not t.sandy[nj] then
                  -- water right beside it, or one pixel on, past an outline
                  if water(t, nj) or waterAt(x * 16 + nx + d[1], y * 16 + ny + d[2]) then p.ok = true end
                end
              else
                local xx, yy = x + d[1], y + d[2]
                local nc = yy * w + xx
                if xx >= 0 and xx < w and yy >= 0 and yy < h and mids[nc] then
                  local ni = (ny % 16) * 16 + nx % 16
                  local nt = infoOf(mids[nc])
                  if not nt.cover[ni] then
                    if nt.sandy[ni] then
                      if rare[nc] then p.links[#p.links + 1] = { nc, ni }
                      elseif walked(nc) then p.ok = true
                      else solid = true end
                    elseif shore and (water(nt, ni) or waterAt(x * 16 + nx + d[1], y * 16 + ny + d[2])) then p.ok = true
                    elseif d[2] == -1 and green(nt, ni) and floor[nc] then grassy = true end
                  end
                end
              end
            end
          end
          if grassy and not solid then p.ok = true end
          patches[#patches + 1] = p
          for _, j in ipairs(part) do patchAt[cell][j] = p end
        end
      end
    end
    -- a patch that runs on into an anchored one is ground too
    local queue = {}
    for _, p in ipairs(patches) do
      local to = {}
      for _, l in ipairs(p.links) do
        local o = patchAt[l[1]] and patchAt[l[1]][l[2]]
        if o then to[#to + 1] = o; o.back = o.back or {}; o.back[#o.back + 1] = p end
      end
      p.to = to
      if p.ok then queue[#queue + 1] = p end
    end
    local n = 1
    while n <= #queue do
      local p = queue[n]; n = n + 1
      for _, list in ipairs({ p.to, p.back or {} }) do
        for _, o in ipairs(list) do
          if not o.ok then o.ok = true; queue[#queue + 1] = o end
        end
      end
    end
    -- one more of the same thing: a patch in exactly the colours of an anchored
    -- patch of the same size in the tile beside it (the last board of a jetty, where it meets the bank)
    local function tint(p)
      if not p.tint then
        local t, set, list = infoOf(mids[p.cell]), {}, {}
        for _, j in ipairs(p.part) do
          local c = t.colour[j]
          if not set[c] then set[c] = true; list[#list + 1] = c end
        end
        table.sort(list)
        p.tint = table.concat(list, ",")
      end
      return p.tint
    end
    local byCell = {}
    for _, p in ipairs(patches) do
      byCell[p.cell] = byCell[p.cell] or {}
      table.insert(byCell[p.cell], p)
    end
    local again = true
    while again do
      again = false
      for _, p in ipairs(patches) do
        if not p.ok and #p.part >= 24 then
          local x, y = p.cell % w, math.floor(p.cell / w)
          for _, d in ipairs(D4) do
            local xx, yy = x + d[1], y + d[2]
            local near = xx >= 0 and xx < w and yy >= 0 and yy < h and byCell[yy * w + xx]
            for _, o in ipairs(near or {}) do
              if o.ok and #o.part == #p.part and tint(o) == tint(p) then p.ok = true; again = true; break end
            end
            if p.ok then break end
          end
        end
      end
    end
    for _, p in ipairs(patches) do
      if p.ok then
        local x, y = p.cell % w, math.floor(p.cell / w)
        for _, j in ipairs(p.part) do
          local k = (y * 16 + math.floor(j / 16)) * W + x * 16 + j % 16
          pixels[k] = true; seeds[k] = true
        end
      end
    end
  end
  -- next to the floor
  -- (cells up to RINGS away, so ground that runs on past the first ring of
  -- rock or shore -- a strip of beach beside a big rock -- is reached too)
  local cand, ring = {}, {}
  for cell in pairs(floor) do ring[#ring + 1] = cell end
  for n = 1, RINGS do
    local nextRing = {}
    for _, c in ipairs(ring) do
      local x, y = c % w, math.floor(c / w)
      for dy = -1, 1 do for dx = -1, 1 do
        local xx, yy = x + dx, y + dy
        local cell = yy * w + xx
        if xx >= 0 and xx < w and yy >= 0 and yy < h and mids[cell] and not floor[cell] and not cand[cell] then
          cand[cell] = n; nextRing[#nextRing + 1] = cell
        end
      end end
    end
    ring = nextRing
  end
  -- past the first ring, only the colours of the sand underfoot (a beach
  -- running on beside a big rock), never a path's: cliffs share those
  local floorColour, tally = {}, {}
  for cell in pairs(floor) do
    local t = beach[cell] and infoOf(mids[cell])
    if t then
      for i = 0, 255 do
        local c = t.colour[i]
        if t.sandy[i] and not t.cover[i] and c then floorColour[c] = true; tally[c] = (tally[c] or 0) + 1 end
      end
    end
  end
  -- the sand's own colour (its most common)
  local main, most = nil, 0
  for c, n in pairs(tally) do if n > most or (n == most and c < main) then main, most = c, n end end
  -- that colour, or a darker shade of it (the shadow under a beach tree);
  -- walls and pillars are a redder sand, so a different hue
  local function hueOf(c)
    local r, g, b = math.floor(c / 1024) / 31, math.floor(c / 32) % 32 / 31, c % 32 / 31
    local mx, mn = math.max(r, g, b), math.min(r, g, b)
    if mx - mn < 0.01 then return nil, mx end
    local hh
    if mx == r then hh = ((g - b) / (mx - mn)) % 6 elseif mx == g then hh = (b - r) / (mx - mn) + 2 else hh = (r - g) / (mx - mn) + 4 end
    return hh * 60, mx
  end
  local mainHue, mainV = nil, 0
  if main then mainHue, mainV = hueOf(main) end
  local function nearMain(c)
    if not (c and main and mainHue) then return false end
    if c == main then return true end
    local hh, v = hueOf(c)
    return hh ~= nil and math.abs(hh - mainHue) <= 5 and v <= mainV + 0.01
  end
  local function ground(gx, gy)
    if gx < 0 or gy < 0 or gx >= W or gy >= h * 16 then return false end
    local cell = math.floor(gy / 16) * w + math.floor(gx / 16)
    local n = cand[cell]
    if not n then return false end
    local t, i = infoOf(mids[cell]), (gy % 16) * 16 + gx % 16
    if not t.sandy[i] or t.cover[i] then return false end
    local c = t.colour[i]
    return n == 1 or (c ~= nil and (floorColour[c] == true or nearMain(c)))
  end
  local done, fill = {}, {}
  local D4 = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }
  for cell in pairs(cand) do
    local bx, by = (cell % w) * 16, math.floor(cell / w) * 16
    for i = 0, 255 do
      local gx, gy = bx + i % 16, by + math.floor(i / 16)
      local k = gy * W + gx
      if not done[k] and ground(gx, gy) then
        for _, d in ipairs(D4) do
          if floorPixel(gx + d[1], gy + d[2]) then done[k] = true; fill[#fill + 1] = k; break end
        end
      end
    end
  end
  local n = 1
  while n <= #fill do
    local k = fill[n]; n = n + 1
    pixels[k] = true
    local gx, gy = k % W, math.floor(k / W)
    for _, d in ipairs(D4) do
      local nx, ny = gx + d[1], gy + d[2]
      local nk = ny * W + nx
      if not done[nk] and ground(nx, ny) then done[nk] = true; fill[#fill + 1] = nk end
    end
  end
  -- a pocket of sand shut in by rock (a corner between a big rock and a
  -- cliff, or between trees), near the walkable ground: all of it in the colours of the sand
  -- underfoot, and mostly its main colour, so it is sand too (a wall or a door
  -- pillar in a lighter shade is not). A pocket may run on over several cells.
  if next(floorColour) then
    local function pocketPixel(gx, gy)
      if gx < 0 or gy < 0 or gx >= W or gy >= h * 16 then return nil end
      local cell = math.floor(gy / 16) * w + math.floor(gx / 16)
      if not cand[cell] then return nil end
      local t, i = infoOf(mids[cell]), (gy % 16) * 16 + gx % 16
      if not t.sandy[i] or t.cover[i] then return nil end
      return t.colour[i], cand[cell]
    end
    for cell in pairs(cand) do
      do
        local bx, by = (cell % w) * 16, math.floor(cell / w) * 16
        for i = 0, 255 do
          local k = (by + math.floor(i / 16)) * W + bx + i % 16
          if not done[k] and pocketPixel(k % W, math.floor(k / W)) then
            local part, all, plain, q = { k }, true, 0, 1
            done[k] = true
            while q <= #part do
              local kk = part[q]; q = q + 1
              local gx, gy = kk % W, math.floor(kk / W)
              local c = pocketPixel(gx, gy)
              if not (floorColour[c or false] or nearMain(c)) then all = false end
              if c == main then plain = plain + 1 end
              for _, d in ipairs(D4) do
                local nx, ny = gx + d[1], gy + d[2]
                local nk = ny * W + nx
                if nx >= 0 and nx < W and not done[nk] and pocketPixel(nx, ny) then done[nk] = true; part[#part + 1] = nk end
              end
            end
            -- mostly the sand's main colour; a big patch (a beach tree's shadow:
            -- plain sand round a darker middle) may be half of it
            if all and #part >= POCKET and (plain * 10 >= #part * 6 or (#part >= 64 and plain * 2 >= #part)) then
              for _, kk in ipairs(part) do pixels[kk] = true end
            end
          end
        end
      end
    end
  end
  return tiles, pixels
end

-- A colour as it looks in a season
function Core.recolour(season, r, g, b)
  local look = Core.LOOKS[season]
  if not look then return nil end
  local fr, fg, fb = r / 31, g / 31, b / 31
  if not Core.isGreen(fr, fg, fb) then
    local k = look.snow and Core.rockSnow(r, g, b)
    if not k or Core.isSandColour(r, g, b) then return nil end
    local nr, ng, nb = Core.snowOver(fr, fg, fb, k)
    return math.floor(clamp(nr) * 31 + 0.5), math.floor(clamp(ng) * 31 + 0.5), math.floor(clamp(nb) * 31 + 0.5)
  end
  local h, s, v = hsv(fr, fg, fb)
  local lr, lg, lb = rgb(look.leaves(h, s, v))
  local gr, gg, gb = rgb(look.grass(h, s, v))
  local t = grassShare(h)
  local nr, ng, nb = mix(lr, gr, t), mix(lg, gg, t), mix(lb, gb, t)
  if look.snow then
    nr, ng, nb = Core.snowOver(nr, ng, nb, Core.snowAmount(v))
  end
  nr, ng, nb = math.floor(clamp(nr) * 31 + 0.5), math.floor(clamp(ng) * 31 + 0.5), math.floor(clamp(nb) * 31 + 0.5)
  if nr == r and ng == g and nb == b then return nil end
  return nr, ng, nb
end

-- Seasonal weather ----------------------------------------------------------------
-- Odds multipliers per season (0 = never)
Core.WEATHER = {
  spring = { rain = 1.4, clouds = 1.2, storm = 0.8, downpour = 0.5, snow = 0, drought = 0 },
  summer = { clear = 1.3, storm = 1.5, rain = 0.8, mist = 0.5, fog = 0.5, snow = 0 },
  autumn = { overcast = 1.4, fog = 1.5, mist = 1.5, rain = 1.1, storm = 0.6, downpour = 0.8, snow = 0, drought = 0 },
  winter = { clear = 0.9, overcast = 1.3, rain = 0.5, storm = 0, downpour = 0, drought = 0 },
}
-- What falls in winter, when it snows there
Core.WINTER_FALLS = { "rain", "storm", "downpour" }

-- Can a weather happen in a season?
function Core.weatherAllowed(kind, season, snow)
  if season == "winter" and snow and kind == "rain" then return false end
  return ((Core.WEATHER[season] or {})[kind] or 1) > 0
end

-- A group's odds in a season
function Core.weatherOdds(base, season, snow, period)
  local nudge = Core.WEATHER[season]
  if not nudge then return base end
  local out = {}
  for k, w in pairs(base or {}) do
    w = math.max(0, tonumber(w) or 0)
    local by = nudge[k] or 1
    out[k] = math.floor(w * by + 0.5)
    if w > 0 and by > 0 and out[k] == 0 then out[k] = 1 end -- turned down, not off
  end
  if season == "winter" and snow then
    local falls = 0
    for _, k in ipairs(Core.WINTER_FALLS) do falls = falls + math.max(0, tonumber((base or {})[k]) or 0) end
    if falls > 0 then
      out.snow = (out.snow or 0) + math.floor(falls + 0.5)
      out.rain = 0
    end
  end
  if period == "night" then out.drought = 0 end
  return out
end

-- Heatwaves
Core.HEAT_DAYS, Core.HEAT_ONE_IN = 2, 5
local function heatHash(n)
  local h = n % 2147483647
  for _ = 1, 4 do
    h = (h * 48271 + 11) % 2147483647
    h = (h % 65536) * 32749 + math.floor(h / 65536) -- swap the halves, so near numbers part ways
  end
  return h
end

-- Is a date in a heatwave?
function Core.heatwaveDay(t)
  local spell = math.floor(dayNumber(t.year, t.month, t.day) / Core.HEAT_DAYS)
  return heatHash(spell + 977) % Core.HEAT_ONE_IN == 0
end

-- A pick, with heatwaves applied
function Core.heatwave(kind, season, period, t)
  if kind == "clear" and season == "summer" and period == "day" and Core.heatwaveDay(t) then return "drought" end
  return kind
end

return Core
