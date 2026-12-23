-- Other layouts of a game map: the layout a script swaps onto a map with
-- setmaplayoutindex (Route 130's Mirage Island). The game keeps each as
-- layouts/alt_<number>.mid, the same size as the map.
-- In the editor one is a map of its own, "<map>__ALT<number>": MAPS > (the
-- map) > its button opens it in the Map Builder like any other map (tiles,
-- collision, characters, signs, triggers, exits).
-- It is not a map in the game, so it is never built as one:
--   * while it is open it sits in project.maps / project.layeredMaps; a build
--     first moves it to project.gen3AltMaps (checkIn), and the Map Builder
--     takes it back when it is looked at again (open);
--   * build() turns its tiles into single cells in project.gen3Terrain (put
--     over the game's layout each time the game swaps it in) and lists its
--     events in project.gen3AltBuild;
--   * Gen3.emit adds those events to the host map's own lists (mergedMaps),
--     and in the game they are on the map only while the layout is in.
-- No layout of the game's is shipped.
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
local function copy(v) return require("src.mods.Merge").deepCopy(v) end
-- Characters of such a map get local ids from here up, clear of the host map's.
M.LOCAL_BASE=100
--- The Map Builder's records for these maps (called from Gen3Workspace.prepare).
function M.register(S)
  local data=S.data
  if type(data)~="table" or not data._editorMaps or data._gen3AltRegistered then return end
  data._gen3AltRegistered=true
  for _,alt in ipairs(M.all(S)) do
    local layout=M.layout(data,alt.id)
    if layout and not data._editorMaps[alt.id] then
      data._editorMaps[alt.id]={id=alt.id,name=alt.label,label=alt.label,
        _gen3Width=layout.width,_gen3Height=layout.height,width=layout.width/2,height=layout.height/2,
        tileset=layout.pair,pair=layout.pair,blocks={},signs={},bgEvents={},objects={},warps={},coordEvents={},connections={},
        trueColor=true,_gen3Native=true,_gen3Alt=true}
    end
  end
end
--- Bring a kept map back among the project's maps. True when it did.
function M.open(S,id)
  local p=S.project
  if not (p and M.parse(id)) then return false end
  local kept=p.gen3AltMaps and p.gen3AltMaps[id]
  if not kept or (p.maps and p.maps[id]) then return false end
  p.maps=p.maps or {};p.layeredMaps=p.layeredMaps or {}
  p.maps[id]=kept.map;p.layeredMaps[id]=kept.source
  p.gen3AltMaps[id]=nil
  return true
end
--- Before a build: these are not maps of the game, so they leave the project's maps.
function M.checkIn(S)
  local p=S.project
  local ids={}
  for id in pairs(p.maps or {}) do if M.parse(id) then ids[id]=true end end
  for id in pairs(p.layeredMaps or {}) do if M.parse(id) then ids[id]=true end end
  for id in pairs(ids) do
    p.gen3AltMaps=p.gen3AltMaps or {}
    p.gen3AltMaps[id]={map=(p.maps or {})[id],source=(p.layeredMaps or {})[id]}
    -- the Map Builder also shows the open map through the game data
    local live=S.data and S.data.maps
    if live and p.maps and live[id]~=nil and live[id]==p.maps[id] then live[id]=nil end
    if p.maps then p.maps[id]=nil end
    if p.layeredMaps then p.layeredMaps[id]=nil end
    for _,bag in ipairs({(p.gen3 or {}).maps or false,(p.gen3Exact or {}).maps or false,(p.gen3Modes or {}).maps or false,p.gen3WorkspaceMaps or false}) do
      if bag then bag[id]=nil end
    end
  end
end
--- While one is open: its characters keep local ids clear of the host map's.
function M.tend(S,id)
  local map=S.project and S.project.maps and S.project.maps[id]
  if type(map)~="table" or not M.parse(id) then return end
  local top=M.LOCAL_BASE
  for _,row in ipairs(map.objects or {}) do
    local lid=type(row)=="table" and tonumber(row.localId or row.index)
    if lid and lid>top then top=lid end
  end
  for _,row in ipairs(map.objects or {}) do
    if type(row)=="table" and (tonumber(row.localId or row.index) or 0)<=M.LOCAL_BASE then
      top=top+1;row.localId=top;row.index=top
    end
  end
end
local EVENT_KEYS={"objects","bgEvents","coordEvents","warps"}
local function cleanRow(row)
  local c=copy(row)
  for k in pairs(c) do if type(k)=="string" and k:sub(1,1)=="_" then c[k]=nil end end
  c.touchScriptKey=nil
  if c.trigger=="player_touch" then c.trigger=nil end
  return c
end
--- During a build (Gen3Workspace.compile, after the exits are numbered):
-- tiles -> project.gen3Terrain, events -> project.gen3AltBuild.
-- index: exit id -> its number on its own map; byMap: map -> its exits.
-- Returns a note for the status line when something could not be built.
function M.build(S,index,byMap)
  local p=S.project
  p.gen3AltBuild=nil
  if not next(p.gen3AltMaps or {}) then return nil end
  local L=require("LayeredMap")
  local Coll=require("Gen3Collision")
  local editorMaps=require("Generation").dataMaps(S)
  local ids={}
  for id in pairs(p.gen3AltMaps) do ids[#ids+1]=id end
  table.sort(ids)
  local out,notes={},{}
  local function hostEntry(host)
    local entry=out[host]
    if not entry then
      local rec=((p.gen3 or {}).maps or {})[host]
      local native=editorMaps[host] or {}
      entry={base={},add={objects={},bgEvents={},coordEvents={},warps={}},spec={},count={},ids={}}
      for _,key in ipairs(EVENT_KEYS) do
        local list=rec and rec[key]
        if list==nil then
          list=native[key] or (key=="bgEvents" and native.signs) or {}
          entry.base[key]=copy(list)
        end
        entry.count[key]=#list
        if key=="objects" then
          for i,row in ipairs(list) do if type(row)=="table" then entry.ids[tonumber(row.localId or row.index) or i]=true end end
        end
      end
      out[host]=entry
    end
    return entry
  end
  -- the number each of their exits gets on the host map
  local exitNumber,exitHost={},{}
  for _,id in ipairs(ids) do
    local host=M.parse(id)
    if M.layout(S.data,id) then
      local entry=hostEntry(host)
      entry.exits=entry.exits or 0
      for _,node in ipairs(L.nodesForMap(p,id)) do
        entry.exits=entry.exits+1
        exitNumber[node.id]=entry.count.warps+entry.exits;exitHost[node.id]=host
      end
    end
  end
  for _,id in ipairs(ids) do
    local host,n=M.parse(id)
    local layout=M.layout(S.data,id)
    local kept=p.gen3AltMaps[id]
    local map,source=kept.map,kept.source
    if layout and type(map)=="table" then
      local label=M.label(S,id) or id
      -- tiles, collision and height: what differs from the game's layout
      if type(source)=="table" then
        if source.cellWidth==layout.width and source.cellHeight==layout.height then
          local own=L.runtimeSourceId(layout.pair)
          local edits,foreign={},0
          for i=1,layout.width*layout.height do
            local x,y=(i-1)%layout.width,math.floor((i-1)/layout.width)
            local base=layout:cellAt(x,y)
            local mid,top=base.mid,nil
            for _,layer in ipairs(source.layers or {}) do
              local ref=layer.export~=false and (layer.cells or {})[i]
              if ref then top=ref end
            end
            if top then
              if top.source==own and tonumber(top.tile) then mid=top.tile else foreign=foreign+1 end
            end
            local mode=(source.collision or {})[i] or "solid"
            local coll=Coll.resolve(mode,(source.gen3Collision or {})[i],0)
            local elev=(source.gen3Elevation or {})[i] or (mode=="water" and 0 or 3)
            if mid~=base.mid or coll~=base.coll or elev~=base.elev then edits[y*1024+x]={mid=mid,coll=coll,elev=elev} end
          end
          p.gen3Terrain=p.gen3Terrain or {}
          p.gen3Terrain[id]=next(edits) and edits or nil
          if foreign>0 then notes[#notes+1]=label..": "..foreign.." tiles from another tileset were left as the game has them" end
        else
          notes[#notes+1]=label.." must stay the size of its map; its tiles were not built"
        end
      end
      -- events
      local entry=hostEntry(host)
      local spec=entry.spec[n] or {objects={},signs={},coordEvents={},warps={}}
      entry.spec[n]=spec
      for _,row in ipairs(map.objects or {}) do
        if type(row)=="table" then
          local c=cleanRow(row)
          local lid=tonumber(c.localId or c.index)
          if not lid or entry.ids[lid] then
            lid=M.LOCAL_BASE
            repeat lid=lid+1 until not entry.ids[lid]
            notes[#notes+1]=label..": a character's number was already taken on the map and was changed to "..lid
            c.localId=lid;c.index=lid
          end
          entry.ids[lid]=true
          entry.add.objects[#entry.add.objects+1]=c;spec.objects[lid]=1
        end
      end
      for _,row in ipairs(map.signs or map.bgEvents or {}) do
        if type(row)=="table" and tonumber(row.x) and tonumber(row.y) then
          entry.add.bgEvents[#entry.add.bgEvents+1]=cleanRow(row);spec.signs[row.y*1024+row.x]=1
        end
      end
      for _,row in ipairs(map.coordEvents or {}) do
        if type(row)=="table" and tonumber(row.x) and tonumber(row.y) then
          entry.add.coordEvents[#entry.add.coordEvents+1]=cleanRow(row);spec.coordEvents[row.y*1024+row.x]=1
        end
      end
      for _,node in ipairs(L.nodesForMap(p,id)) do
        local target=node.targetNode and p.mapWarpNodes and p.mapWarpNodes[node.targetNode]
        local destMap=target and target.map or node.targetMap
        local destWarp=target and index[node.targetNode] or node.targetIndex
        if target and exitNumber[node.targetNode] then destMap,destWarp=exitHost[node.targetNode],exitNumber[node.targetNode] end
        entry.add.warps[#entry.add.warps+1]={x=node.x,y=node.y,destMap=destMap,destWarp=destWarp,disabled=node.active==false}
        if tonumber(node.x) and tonumber(node.y) then spec.warps[node.y*1024+node.x]=1 end
      end
    end
  end
  -- exits of ordinary maps that lead onto one of these
  for mapId,rows in pairs(byMap or {}) do
    local built=((p.gen3 or {}).maps or {})[mapId]
    for i,node in ipairs(rows) do
      local number=node.targetNode and exitNumber[node.targetNode]
      if number and built and built.warps and built.warps[i] then
        built.warps[i].destMap=exitHost[node.targetNode];built.warps[i].destWarp=number
      end
    end
  end
  local build={}
  for host,entry in pairs(out) do
    local any=false
    for _,key in ipairs(EVENT_KEYS) do if entry.add[key][1] then any=true end end
    if any then build[host]={base=entry.base,add=entry.add,spec=entry.spec} end
  end
  p.gen3AltBuild=next(build) and build or nil
  return notes[1] and table.concat(notes,"; ") or nil
end
--- For Gen3.emit: the map records with those events added to their host maps.
-- Returns the records to write and the ids that must replace their lists whole.
function M.mergedMaps(project,records)
  local build=project.gen3AltBuild
  if type(build)~="table" or not next(build) then return records,{} end
  local out,exact={},{}
  for id,rec in pairs(records) do out[id]=rec end
  for host,entry in pairs(build) do
    local rec={}
    for k,v in pairs(records[host] or {}) do rec[k]=v end
    for _,key in ipairs(EVENT_KEYS) do
      local add=entry.add[key] or {}
      if add[1] then
        local list={}
        for _,row in ipairs(rec[key] or entry.base[key] or {}) do list[#list+1]=row end
        for _,row in ipairs(add) do list[#list+1]=row end
        rec[key]=list
      end
    end
    out[host]=rec;exact[host]=true
  end
  return out,exact
end
--- For the built mod: which events of which map are only there with which layout.
-- { [map] = { [number] = { objects={[localId]=1}, signs={[y*1024+x]=1}, coordEvents={...}, warps={...} } } }
function M.events(project)
  local out={}
  for host,entry in pairs(project.gen3AltBuild or {}) do
    for n,spec in pairs(entry.spec or {}) do
      if next(spec.objects) or next(spec.signs) or next(spec.coordEvents) or next(spec.warps or {}) then
        out[host]=out[host] or {};out[host][n]=spec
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
    local KINDS={objects="objects",objectEvents="objects",bgEvents="signs",coordEvents="coordEvents",warps="warps",warpEvents="warps"}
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
      return x and y and spec[kind] and spec[kind][y*1024+x]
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
      local okC,Collision=pcall(require,"src.core.game3.collision")
      if okC and type(Collision)=="table" and Collision.bindMap then pcall(Collision.bindMap,game,mapId,def) end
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
