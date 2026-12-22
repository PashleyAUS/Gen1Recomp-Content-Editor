-- Other layouts of a game map: the layout a script swaps onto a map with
-- setmaplayoutindex (Route 130's Mirage Island). The game keeps each as
-- layouts/alt_<number>.mid, the same size as the map.
-- In the editor one is a map id of its own, "<map>__ALT<number>", that only has
-- terrain: MAPS > (the map) > its button opens it in the Terrain painter, and
-- what is painted is kept as single cells in project.gen3Terrain like any other
-- terrain edit. Gen3Map.emit puts those cells over the game's layout each time
-- the game swaps it in. No layout of the game's is shipped.
local M={}
local ROOT="data/generated/gba/native/"
local NAMES={ROUTE130="Mirage Island"}
function M.parse(id)
  local host,n=tostring(id):match("^(.+)__ALT(%d+)$")
  if host then return host,tonumber(n) end
end
function M.id(host,n) return tostring(host).."__ALT"..tostring(n) end
--- The game's layout for an "<map>__ALT<n>" id, or nil.
function M.layout(data,id)
  local host,n=M.parse(id)
  if not host or type(data)~="table" then return nil end
  data._gen3AltLayouts=data._gen3AltLayouts or {}
  local known=data._gen3AltLayouts[id]
  if known~=nil then return known or nil end
  local layout=false
  local info=((data.gen3Native or {}).layouts or {})[host]
  local blob=info and data._gen3Read and data._gen3Read(ROOT.."layouts/alt_"..n..".mid")
  if blob then
    local ok,decoded=pcall(require("src.import.gba.native_pack").decodeMidLayout,blob)
    -- the game only swaps in a layout of the map's own size
    if ok and decoded and decoded.width==info.width and decoded.height==info.height then
      layout=require("src.core.game3.layout_native").fromDecoded(decoded,id,info.pair)
    end
  end
  data._gen3AltLayouts[id]=layout
  return layout or nil
end
local function name(host,n)
  local map=require("Gen3Labels").map((tostring(host):gsub("^%u%u_","")))
  for key,label in pairs(NAMES) do
    if tostring(host):sub(-#key)==key then return map..": "..label,label end
  end
  return map..": other layout "..n,"Other layout"
end
-- Which map swaps in which layout: read from the maps' own scripts.
local function discover(S)
  local data=S.data
  if type(data)~="table" then return {} end
  if data._gen3AltByMap then return data._gen3AltByMap end
  local out={}
  local ok,catalog=pcall(require("Gen3").catalog,data,"map_scripts")
  catalog=ok and type(catalog)=="table" and catalog or {}
  for mapId,def in pairs(data.maps or {}) do
    if type(def)=="table" and def.mapScripts and not M.parse(mapId) then
      local found,seen={},{}
      local function walk(key,depth)
        if type(key)~="string" or seen[key] or depth>5 then return end
        seen[key]=true
        local rows=catalog[key]
        if type(rows)~="table" then return end
        for _,row in ipairs(rows) do
          if type(row)=="table" then
            if row.op=="setmaplayoutindex" then
              local n=tonumber(row[1])
              if n and n>=0 and n<0x4000 and n%1==0 then found[n]=true end
            elseif row.op=="goto" or row.op=="call" or row.op=="goto_if" or row.op=="call_if" then
              walk(row.target,depth+1)
            end
          end
        end
      end
      local function each(v,depth)
        if type(v)=="string" then walk(v,0)
        elseif type(v)=="table" and depth<4 then for _,c in pairs(v) do each(c,depth+1) end end
      end
      each(def.mapScripts,0)
      local list={}
      for n in pairs(found) do
        local id=M.id(mapId,n)
        if M.layout(data,id) then
          local label,short=name(mapId,n)
          list[#list+1]={id=id,host=mapId,n=n,label=label,short=short}
        end
      end
      if list[1] then table.sort(list,function(a,b) return a.n<b.n end);out[mapId]=list end
    end
  end
  data._gen3AltByMap=out
  return out
end
--- The other layouts of one map: { {id=,host=,n=,label=,short=}, ... }
function M.forMap(S,host)
  local ok,all=pcall(discover,S)
  return ok and all[host] or {}
end
--- Every other layout in the game, by host map.
function M.all(S)
  local ok,all=pcall(discover,S)
  local list={}
  for _,alts in pairs(ok and all or {}) do for _,a in ipairs(alts) do list[#list+1]=a end end
  table.sort(list,function(a,b) return a.id<b.id end)
  return list
end
function M.label(S,id)
  local host,n=M.parse(id)
  if not host then return nil end
  return (name(host,n))
end
--- For the built mod: { [map] = { [number] = "<map>__ALT<number>" } } of the
-- layouts that have painted cells.
function M.edited(project)
  local out={}
  for id,edits in pairs(project.gen3Terrain or {}) do
    local host,n=M.parse(id)
    if host and type(edits)=="table" and next(edits) then
      out[host]=out[host] or {};out[host][n]=id
    end
  end
  return out
end
-- Game side: after the game swaps a layout in, the painted cells go over it.
M.RUNTIME=[[  if next(altLayouts) then
  mod.events:on("game.ready", function(ctx)
    local function apply(row)
      local Field=require("src.core.game3.field")
      local okR,Runtime=pcall(require,"src.core.game3.runtime")
      local session=(okR and Runtime and Runtime.getSession and Runtime.getSession()) or Field._session
      local game=(okR and Runtime and Runtime._game) or (ctx and ctx.game)
      local mapId=session and session.map
      local set=mapId and altLayouts[mapId]
      local id=set and set[tonumber(type(row)=="table" and row[1])]
      local edits=id and terrain[id]
      local def=game and game.data and game.data.maps and game.data.maps[mapId]
      local layout=def and def.midLayout
      if not (edits and layout and layout.applyOverride) then return end
      -- only when the game did put the other layout in
      if not (Field._overrideLayouts and Field._overrideLayouts[mapId]==layout) then return end
      for key,cell in pairs(edits) do
        local x,y=key%1024,math.floor(key/1024)
        if x<layout.width and y<layout.height then layout:applyOverride(x,y,cell.mid,cell.coll,cell.elev) end
      end
      local okC,Collision=pcall(require,"src.core.game3.collision")
      if okC and Collision and Collision.bindMap then pcall(Collision.bindMap,game,mapId,def) end
      local okV,FieldView=pcall(require,"src.core.game3.field_view")
      if okV and FieldView then FieldView._nativeDirty=true end
    end
    mod.hooks:wrap("script.command",function(proceed,c,name,row,...)
      local r1,r2,r3=proceed(c,name,row,...)
      if name=="setmaplayoutindex" then pcall(apply,row) end
      return r1,r2,r3
    end)
  end)
  end]]
return M
