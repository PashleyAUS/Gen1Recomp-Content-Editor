-- Other layouts of a game map: the layout a script swaps onto a map with
-- setmaplayoutindex (Route 130's Mirage Island). The game keeps each as
-- layouts/alt_<number>.mid, the same size as the map.
-- In the editor one is a map id of its own, "<map>__ALT<number>", that only has
-- terrain: MAPS > (the map) > its button opens it in the Terrain painter, and
-- what is painted is kept as single cells in project.gen3Terrain like any other
-- terrain edit. Gen3Map.emit puts those cells over the game's layout each time
-- the game swaps it in. No layout of the game's is shipped.
-- Events of its own: a character, sign or trigger of the map can be set to
-- "only with <this layout>" (Edit Event, or placed while the layout is shown
-- over the map). The row keeps the layout's number in `altLayout`; in the game
-- such rows are on the map only while that layout is swapped in.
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
--- The layout number an event belongs to, or nil when it is always on the map.
function M.eventAlt(S,mapId,event)
  local n=type(event)=="table" and tonumber(event.altLayout)
  if not n then return nil end
  for _,alt in ipairs(M.forMap(S,mapId)) do if alt.n==n then return n end end
end
--- The layout shown over a map in the Map Builder, or nil.
function M.shown(S,mapId)
  local n=S.g3ShowAlt and S.g3ShowAlt[mapId]
  if not n then return nil end
  for _,alt in ipairs(M.forMap(S,mapId)) do if alt.n==n then return n,alt end end
end
function M.show(S,mapId,n)
  S.g3ShowAlt=S.g3ShowAlt or {}
  S.g3ShowAlt[mapId]=n or nil
  S._g3AltOverlay=nil
end
--- The cells to draw over a Map Builder map while one of its layouts is shown:
-- { [cell index] = {source=,tile=} } for the cells that differ, or nil.
function M.overlay(S,source)
  local id=source and source.id
  local n=id and M.shown(S,id)
  if not n then return nil end
  local now=math.floor(love.timer.getTime()*2)
  local cache=S._g3AltOverlay
  if cache and cache.id==id and cache.n==n and cache.at==now then return cache.cells end
  local altId=M.id(id,n)
  local layout=M.layout(S.data,altId)
  local ground=source.layers and source.layers[1]
  if not layout or not ground or layout.width~=source.cellWidth or layout.height~=source.cellHeight then return nil end
  local cells={}
  local fallback=require("LayeredMap").runtimeSourceId(layout.pair)
  local Map=require("Gen3Map")
  for y=0,layout.height-1 do for x=0,layout.width-1 do
    local i=y*layout.width+x+1
    local c=Map.cell(S.project,altId,layout,x,y)
    local ref=ground.cells[i]
    if c and (not ref or ref.tile~=c.mid) then cells[i]={source=ref and ref.source or fallback,tile=c.mid} end
  end end
  S._g3AltOverlay={id=id,n=n,at=now,cells=cells}
  return cells
end
--- Before a build: an event that names a layout its map does not have (copied
-- from another map) is always on the map again.
function M.clean(S)
  for mapId,map in pairs(S.project.maps or {}) do
    if type(map)=="table" then
      for _,kind in ipairs({"objects","signs","bgEvents","coordEvents"}) do
        for _,row in ipairs(map[kind] or {}) do
          if type(row)=="table" and row.altLayout~=nil and not M.eventAlt(S,mapId,row) then row.altLayout=nil end
        end
      end
    end
  end
end
--- For the built mod: which events of which map belong to which layout.
-- { [map] = { [number] = { objects={[localId]=1}, signs={[y*1024+x]=1}, coordEvents={[y*1024+x]=1} } } }
function M.events(project)
  local out={}
  for mapId,map in pairs(project.maps or {}) do
    if type(map)=="table" and not M.parse(mapId) then
      local function spec(n)
        out[mapId]=out[mapId] or {}
        out[mapId][n]=out[mapId][n] or {objects={},signs={},coordEvents={}}
        return out[mapId][n]
      end
      local owners={}
      for index,row in ipairs(map.objects or {}) do
        local n=type(row)=="table" and tonumber(row.altLayout)
        local lid=n and tonumber(row.localId or row.index)
        if lid then spec(n).objects[lid]=1;owners["objects/"..tostring(row.localId or index)]=n end
      end
      for index,row in ipairs(map.signs or map.bgEvents or {}) do
        local n=type(row)=="table" and tonumber(row.altLayout)
        if n and tonumber(row.x) and tonumber(row.y) then
          spec(n).signs[row.y*1024+row.x]=1;owners["signs/"..tostring(row.localId or index)]=n
        end
      end
      for _,row in ipairs(map.coordEvents or {}) do
        if type(row)=="table" and tonumber(row.x) and tonumber(row.y) then
          -- a trigger made for a character or sign (walk-up tiles, touch) goes with its owner
          local n=tonumber(row.altLayout) or owners[row._editorSpotOwner or false] or owners[row._editorTriggerOwner or false]
          if n then spec(n).coordEvents[row.y*1024+row.x]=1 end
        end
      end
    end
  end
  return out
end
-- Game side: after the game swaps a layout in, the painted cells go over it.
M.RUNTIME=[[  if next(altLayouts) or next(altEvents) then
  mod.events:on("game.ready", function(ctx)
    local function current()
      local Field=require("src.core.game3.field")
      local okR,Runtime=pcall(require,"src.core.game3.runtime")
      local session=(okR and Runtime and Runtime.getSession and Runtime.getSession()) or Field._session
      local game=(okR and Runtime and Runtime._game) or (ctx and ctx.game)
      local mapId=session and session.map
      local def=mapId and game and game.data and game.data.maps and game.data.maps[mapId]
      return Field,game,mapId,def
    end
    local function apply(row)
      local Field,game,mapId,def=current()
      local set=mapId and altLayouts[mapId]
      local id=set and set[tonumber(type(row)=="table" and row[1])]
      local edits=id and terrain[id]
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
    -- Events that belong to another layout are taken off their map, and put
    -- back while that layout is in.
    local KINDS={objects="objects",objectEvents="objects",bgEvents="signs",coordEvents="coordEvents"}
    local held,ready,pending={},{},0
    for _ in pairs(altEvents) do pending=pending+1 end
    local function lists(mapId,def)
      local out,seen={},{}
      local okS,Space=pcall(require,"src.core.game3.scripting.space")
      local bundle=okS and type(Space)=="table" and Space.bundle
      local ev=type(bundle)=="table" and type(bundle.events)=="table" and bundle.events[mapId]
      for _,holder in ipairs({ev or false,def or false}) do
        if type(holder)=="table" then
          for key,kind in pairs(KINDS) do
            local list=holder[key]
            if type(list)=="table" and not seen[list] then seen[list]=true;out[#out+1]={list=list,kind=kind} end
          end
        end
      end
      return out
    end
    local function belongs(kind,row,spec)
      if kind=="objects" then return spec.objects[tonumber(row.localId or row.index) or false] end
      local x,y=tonumber(row.x),tonumber(row.y)
      return x and y and spec[kind][y*1024+x]
    end
    -- shown: the layout number that is in on this map now, or nil
    local function setEvents(mapId,def,shown)
      local byNumber=altEvents[mapId]
      if not byNumber then return false end
      local all=lists(mapId,def)
      if not all[1] then return false end
      for _,h in ipairs(held[mapId] or {}) do
        table.insert(h.list,math.min(h.at,#h.list+1),h.row)
      end
      local out={}
      for _,entry in ipairs(all) do
        local list=entry.list
        for i=#list,1,-1 do
          local row=list[i]
          if type(row)=="table" then
            for number,spec in pairs(byNumber) do
              if number~=shown and belongs(entry.kind,row,spec) then
                table.remove(list,i)
                table.insert(out,1,{list=list,row=row,at=i})
                break
              end
            end
          end
        end
      end
      held[mapId]=out
      ready[mapId]=true
      return true
    end
    local function settle()
      if pending<=0 then return end
      local _,game=current()
      local maps=game and game.data and game.data.maps
      for mapId in pairs(altEvents) do
        if not ready[mapId] and pcall(setEvents,mapId,maps and maps[mapId],nil) and ready[mapId] then pending=pending-1 end
      end
    end
    local function events(row)
      local Field,game,mapId,def=current()
      if not (mapId and altEvents[mapId]) then return end
      local number=tonumber(type(row)=="table" and row[1])
      local layout=def and def.midLayout
      local isIn=number and altEvents[mapId][number] and layout
        and Field._overrideLayouts and Field._overrideLayouts[mapId]==layout
      if not ready[mapId] then pending=pending-1 end
      setEvents(mapId,def,isIn and number or nil)
      local okO,Objects=pcall(require,"src.core.game3.objects")
      if okO and type(Objects)=="table" and Objects._mapId==mapId and Objects.loadMap then
        pcall(Objects.loadMap,game,mapId,def)
      end
    end
    pcall(settle)
    mod.hooks:wrap("script.command",function(proceed,c,name,row,...)
      if pending>0 then pcall(settle) end
      local r1,r2,r3=proceed(c,name,row,...)
      if name=="setmaplayoutindex" then pcall(apply,row);pcall(events,row) end
      return r1,r2,r3
    end)
  end)
  end]]
return M
