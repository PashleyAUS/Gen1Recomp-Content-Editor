-- EDIT EVENT > "Notices the player": a character that walks up to the player
-- and then runs its own actions (a trainer battle, usually).
--   line  : the games' own trainer sight (trainerType + sight on the object).
--   tiles : tiles the modder picks. Each becomes a step-on event whose script
--           walks the character from its spot to the player and continues
--           with the character's own script. Only game script commands are
--           used, so nothing is added to the mod's runtime.
local M={}
local DIRS={{0,1,0},{0,-1,1},{-1,0,2},{1,0,3}} -- dx, dy, direction (down, up, left, right)
local OPPOSITE={[0]=1,[1]=0,[2]=3,[3]=2}
-- Movement steps as the runtime reads them in all five games (scripting/movement.lua).
local FACE,WALK,EXCLAIM,STOP=0x00,0x10,0x62,0xFE
local PLAYER,LAST_TALKED=0xFF,0x800F
local REACH=30 -- how far from its spot a character may walk
M.MAX_RANGE=15

local function scripts(S)
  S.project.gen3=S.project.gen3 or {};S.project.gen3.map_scripts=S.project.gen3.map_scripts or {}
  return S.project.gen3.map_scripts
end
function M.mapOf(S,mapId)
  return (S.project.maps or {})[mapId] or require("Generation").dataMaps(S)[mapId]
end
function M.owner(event,index) return "objects/"..tostring(event.localId or index) end
function M.base(mapId,event,index)
  return "EDITOR_SPOT_"..tostring(mapId):gsub("[^%w_]","_").."_"..tostring(event.localId or index)
end
function M.mode(event)
  local spot=event._editorSpot
  if type(spot)=="table" and spot.mode=="tiles" then return "tiles" end
  local kind=tonumber(event.trainerType) or 0
  if (kind==1 or kind==3) and (tonumber(event.sight or event.trainerRange) or 0)>0 then return "line" end
  return "off"
end
function M.range(event) return tonumber(event.sight or event.trainerRange) or 0 end
function M.tiles(event)
  local spot=event._editorSpot
  return type(spot)=="table" and type(spot.tiles)=="table" and spot.tiles or {}
end

--- Where characters can walk on a map. nil when the map's layout can't be read.
function M.grid(S,mapId)
  local Map=require("Gen3Map")
  local ok,layout=pcall(Map.layout,S.data,mapId,S.project)
  if not ok or not layout then return nil end
  local Coll=require("Gen3Collision");local known={}
  local g={width=layout.width,height=layout.height}
  function g.open(x,y)
    if x<0 or y<0 or x>=g.width or y>=g.height then return false end
    local key=y*4096+x;local value=known[key]
    if value==nil then
      local mode=Coll.mode(Map.cell(S.project,mapId,layout,x,y).coll)
      value=mode=="walk" or mode=="grass";known[key]=value
    end
    return value
  end
  function g.elevation(x,y)
    local cell=Map.cell(S.project,mapId,layout,x,y)
    return tonumber(cell and cell.elev) or 0
  end
  return g
end

--- The shortest walk from the character's spot to a tile beside (tx,ty).
-- Returns {steps={direction,...},face=direction,x=,y=} or nil when there is none.
function M.path(g,map,index,tx,ty)
  local event=map.objects[index]
  local sx,sy=event.x,event.y
  if not (sx and sy) or (tx==sx and ty==sy) or not g.open(tx,ty) then return nil end
  local taken={}
  for i,other in ipairs(map.objects or {}) do
    if i~=index and other.x and other.y then taken[other.y*4096+other.x]=true end
  end
  if taken[ty*4096+tx] then return nil end
  taken[ty*4096+tx]=true -- the player stands here
  local from,queue,head={[sy*4096+sx]=false},{{sx,sy}},1
  while queue[head] do
    local x,y=queue[head][1],queue[head][2];head=head+1
    if math.abs(x-tx)+math.abs(y-ty)==1 then
      local steps={};local key=y*4096+x
      while from[key] do table.insert(steps,1,from[key][2]);key=from[key][1] end
      local face
      for _,d in ipairs(DIRS) do if x+d[1]==tx and y+d[2]==ty then face=d[3] end end
      return {steps=steps,face=face,x=x,y=y}
    end
    -- Try the way toward the player first, so open ground gives a straight walk.
    local order={}
    for _,d in ipairs(DIRS) do order[#order+1]=d end
    table.sort(order,function(a,b)
      local da=math.abs(x+a[1]-tx)+math.abs(y+a[2]-ty);local db=math.abs(x+b[1]-tx)+math.abs(y+b[2]-ty)
      if da~=db then return da<db end
      return a[3]<b[3]
    end)
    for _,d in ipairs(order) do
      local nx,ny=x+d[1],y+d[2];local key=ny*4096+nx
      if from[key]==nil and math.abs(nx-sx)<=REACH and math.abs(ny-sy)<=REACH
        and g.open(nx,ny) and not taken[key] then
        from[key]={y*4096+x,d[3]};queue[#queue+1]={nx,ny}
      end
    end
  end
  return nil
end

-- The trainer a script battles, looking into the parts it jumps to as well.
local function trainerIn(all,catalog,key,seen,depth)
  if type(key)~="string" or seen[key] or depth>4 then return nil end
  seen[key]=true
  local rows=all[key] or catalog[key]
  if type(rows)~="table" then return nil end
  for _,row in ipairs(rows) do
    if type(row)=="table" and (row.op=="trainerbattle" or row.op=="dotrainerbattle") then
      local id=tonumber(row.trainer or row[1]);if id then return id end
    end
  end
  for _,row in ipairs(rows) do
    if type(row)=="table" and (row.op=="goto" or row.op=="call" or row.op=="goto_if" or row.op=="call_if") then
      local id=trainerIn(all,catalog,row.target or row[2] or row[1],seen,depth+1)
      if id then return id end
    end
  end
  return nil
end
function M.trainer(S,event)
  local key=event.scriptKey or event.touchScriptKey
  local ok,catalog=pcall(require("Gen3").catalog,S.data,"map_scripts")
  return trainerIn(((S.project.gen3 or {}).map_scripts or {}),ok and catalog or {},key,{},0)
end

local function clear(S,map,owner,base)
  local coords=map.coordEvents
  if type(coords)=="table" then
    for i=#coords,1,-1 do if coords[i]._editorSpotOwner==owner then table.remove(coords,i) end end
  end
  local all=(S.project.gen3 or {}).map_scripts
  local modes=(S.project.gen3Modes or {}).map_scripts
  if type(all)=="table" then
    local drop={}
    for key in pairs(all) do
      if type(key)=="string" and (key==base or key:sub(1,#base+1)==base.."_") then drop[#drop+1]=key end
    end
    for _,key in ipairs(drop) do all[key]=nil;if type(modes)=="table" then modes[key]=nil end end
  end
end

--- Rebuild one character's step-on events and their scripts from its chosen
-- tiles. Returns the number of tiles that work and the number that can't be reached.
function M.sync(S,mapId,index)
  local map=(S.project.maps or {})[mapId]
  local event=map and (map.objects or {})[index]
  if not event then return 0,0 end
  local owner,base=M.owner(event,index),M.base(mapId,event,index)
  local spot=event._editorSpot
  if type(spot)~="table" or spot.mode~="tiles" then clear(S,map,owner,base);return 0,0 end
  local g=M.grid(S,mapId)
  if not g then return 0,0 end -- no layout to walk on: leave what's there alone
  clear(S,map,owner,base)
  local npcScript=event.scriptKey or event.touchScriptKey
  local tiles={}
  for _,t in ipairs(spot.tiles or {}) do tiles[#tiles+1]=t end
  table.sort(tiles,function(a,b) if a.y~=b.y then return a.y<b.y end return a.x<b.x end)
  spot.tiles=tiles
  if #tiles==0 or not npcScript then return 0,#tiles end
  local all=scripts(S)
  S.project.gen3Modes=S.project.gen3Modes or {};S.project.gen3Modes.map_scripts=S.project.gen3Modes.map_scripts or {}
  local modes=S.project.gen3Modes.map_scripts
  local id=tonumber(event.localId or index)
  local trainer=M.trainer(S,event)
  local head
  if trainer then
    spot.flag=nil
    head={{op="checktrainerflag",[1]=trainer,trainer=trainer},{op="goto_if",cond=1,target=base.."_done"}}
  else
    -- No battle to remember it by: a saved switch makes it happen once.
    if not spot.flag then
      local used=require("Gen3Quests").usedFlags(S)
      for candidate=0x900,0xFFF do if not used[candidate] then spot.flag=candidate;break end end
    end
    head={}
    if spot.flag then
      head={{op="checkflag",flag=spot.flag},{op="goto_if",cond=1,target=base.."_done"},{op="setflag",flag=spot.flag}}
    end
  end
  map.coordEvents=map.coordEvents or {}
  local good,bad=0,0
  for n,t in ipairs(tiles) do
    local route=M.path(g,map,index,t.x,t.y)
    if route then
      good=good+1
      local rows={}
      for _,row in ipairs(head) do
        local c={};for k,v in pairs(row) do c[k]=v end;rows[#rows+1]=c
      end
      rows[#rows+1]={op="lockall"}
      rows[#rows+1]={op="applymovement",localId=id,movement={EXCLAIM,STOP}}
      rows[#rows+1]={op="waitmovement",localId=id}
      local walk={}
      for _,d in ipairs(route.steps) do walk[#walk+1]=WALK+d end
      walk[#walk+1]=FACE+route.face;walk[#walk+1]=STOP
      rows[#rows+1]={op="applymovement",localId=id,movement=walk}
      rows[#rows+1]={op="waitmovement",localId=id}
      rows[#rows+1]={op="applymovement",localId=PLAYER,movement={FACE+OPPOSITE[route.face],STOP}}
      rows[#rows+1]={op="waitmovement",localId=PLAYER}
      -- From here it is the same as talking to the character.
      rows[#rows+1]={op="setvar",var=LAST_TALKED,value=id}
      rows[#rows+1]={op="releaseall"}
      rows[#rows+1]={op="goto",target=npcScript}
      local key=base.."_"..n
      all[key]=rows;modes[key]="register"
      map.coordEvents[#map.coordEvents+1]={x=t.x,y=t.y,elevation=g.elevation(t.x,t.y),value=0,scriptKey=key,
        editorName="Notices: "..tostring(event.editorName or ("Character "..index)),_editorSpotOwner=owner}
    else bad=bad+1 end
  end
  if good>0 then all[base.."_done"]={{op="end"}};modes[base.."_done"]="register" end
  return good,bad
end

local function owned(S,mapId,index)
  assert(require("Gen3Workspace").convert(S,mapId))
  return S.project.maps[mapId],S.project.maps[mapId].objects[index]
end
local function sightOff(event) event.trainerType=0;event.sight=0;event.trainerRange=0 end
function M.setMode(S,mapId,index,mode,App)
  local _,event=owned(S,mapId,index)
  local spot=type(event._editorSpot)=="table" and event._editorSpot or nil
  if mode=="line" then
    local range=M.range(event);if range<1 then range=3 end
    event.trainerType=1;event.sight=range;event.trainerRange=range
    if spot then spot.mode="off" end
  elseif mode=="tiles" then
    sightOff(event)
    spot=spot or {tiles={}};spot.mode="tiles";event._editorSpot=spot
  else
    sightOff(event)
    if spot then spot.mode="off" end
  end
  M.sync(S,mapId,index)
  if App then App.markDirty() end
end
function M.setRange(S,mapId,index,range,App)
  local _,event=owned(S,mapId,index)
  range=math.max(1,math.min(M.MAX_RANGE,math.floor(range)))
  event.trainerType=1;event.sight=range;event.trainerRange=range
  if App then App.markDirty() end
end
--- Switch a tile on or off. Returns true, or false and why not.
function M.toggle(S,mapId,index,x,y,App)
  local map,event=owned(S,mapId,index)
  local spot=event._editorSpot
  if type(spot)~="table" or spot.mode~="tiles" then return false,"Set Notices the player to On chosen tiles first." end
  spot.tiles=spot.tiles or {}
  local found
  for i,t in ipairs(spot.tiles) do if t.x==x and t.y==y then found=i;break end end
  if found then table.remove(spot.tiles,found)
  else
    if x==event.x and y==event.y then return false,"That is where the character stands." end
    local g=M.grid(S,mapId)
    if g and not g.open(x,y) then return false,"The player can't walk onto that tile." end
    if g and not M.path(g,map,index,x,y) then return false,"The character can't walk to that tile from its spot." end
    spot.tiles[#spot.tiles+1]={x=x,y=y}
  end
  M.sync(S,mapId,index)
  if App then App.markDirty() end
  return true
end
function M.clearTiles(S,mapId,index,App)
  local _,event=owned(S,mapId,index)
  if type(event._editorSpot)=="table" then event._editorSpot.tiles={} end
  M.sync(S,mapId,index)
  if App then App.markDirty() end
end
--- A character was deleted: take its step-on events and their scripts with it.
function M.drop(S,mapId,event,index)
  local map=(S.project.maps or {})[mapId]
  if map and event then clear(S,map,M.owner(event,index),M.base(mapId,event,index)) end
end
--- Before the mod is built: walks follow the map as it is now (a character
-- moved, a wall painted, a battle added to its actions).
function M.refreshAll(S)
  for mapId,map in pairs(S.project.maps or {}) do
    if type(map)=="table" then
      for index,event in ipairs(map.objects or {}) do
        if type(event)=="table" and type(event._editorSpot)=="table" and event._editorSpot.mode=="tiles" then
          M.sync(S,mapId,index)
        end
      end
    end
  end
end

-- The picture of the map in the event window ---------------------------------
local function drawCell(S,mapId,layout,layered,resolve,x,y,px,py,tile)
  if layered then
    local L=require("LayeredMap")
    for _,layer in ipairs(layered.layers or {}) do
      if layer.visible~=false and layer.export~=false then
        local ref=(layer.cells or {})[y*layered.cellWidth+x+1]
        local desc=ref and resolve(ref.source)
        if desc then L.drawSourceTile(S,desc,ref.tile,px,py,tile,layer.opacity or 1,mapId) end
      end
    end
    return
  end
  local Map=require("Gen3Map")
  local mid=Map.cell(S.project,mapId,layout,x,y).mid
  local okW,drew=pcall(require("Gen3Workspace").drawTile,S,{nativePair=layout.pair},mid,px,py,tile,1)
  if okW and drew then return end
  local ts,T=Map.tileset(S.data,layout.pair)
  if not ts then return end
  local slot=T.slotFor(ts,mid)
  love.graphics.setColor(1,1,1,1)
  love.graphics.draw(ts.image,T.quad(ts,slot),px,py,0,tile/16,tile/16)
  if ts.overImage then love.graphics.draw(ts.overImage,T.overQuad(ts,slot),px,py,0,tile/16,tile/16) end
end
local function drawRoute(route,event,ox,oy,x,y,tile)
  local cx,cy=event.x,event.y
  local pts={x+(cx-ox+.5)*tile,y+(cy-oy+.5)*tile}
  for _,d in ipairs(route.steps) do
    cx,cy=cx+DIRS[d+1][1],cy+DIRS[d+1][2]
    pts[#pts+1]=x+(cx-ox+.5)*tile;pts[#pts+1]=y+(cy-oy+.5)*tile
  end
  if #pts>=4 then love.graphics.line(pts) end
  love.graphics.circle("fill",pts[#pts-1],pts[#pts],tile*.14)
end
function M.drawPicker(S,target,x,y,w,h,App)
  local K=require("Kit");local PAL=require("Theme").PAL;local s=K.scale
  local mapId,index=target.mapId,target.index
  local map=M.mapOf(S,mapId);local event=map.objects[index]
  K.card(x,y,w,h,5);K.caption(x+10*s,y+8*s,"Tiles that set it off")
  if K.button(x+w-150*s,y+5*s,138*s,27*s,"Back to actions",{kind="good"}) then S._g3RpgSpot=nil;return end
  local count=#M.tiles(event)
  if K.button(x+w-262*s,y+5*s,104*s,27*s,"Clear all",{enabled=count>0}) then M.clearTiles(S,mapId,index,App);S._g3SpotPaths=nil end
  local zoom=S._g3SpotZoom or 2
  if K.button(x+w-306*s,y+5*s,36*s,27*s,"+",{enabled=zoom<3}) then S._g3SpotZoom=zoom+1;S._g3SpotPan=nil end
  if K.button(x+w-348*s,y+5*s,36*s,27*s,"-",{enabled=zoom>1}) then S._g3SpotZoom=zoom-1;S._g3SpotPan=nil end
  zoom=S._g3SpotZoom or 2
  local hint="Click a tile to switch it on or off. When the player steps on one, this character walks over and its actions start."
  K.text("small",K.ellipsize("small",hint,w-24*s),x+12*s,y+40*s,PAL.text)
  local g=S._g3SpotGrid
  if not g or S._g3SpotGridMap~=mapId then g=M.grid(S,mapId);S._g3SpotGrid=g;S._g3SpotGridMap=mapId end
  if not g then K.text("small","This map has no picture to show here.",x+12*s,y+70*s,PAL.faint);return end
  local layout=require("Gen3Map").layout(S.data,mapId,S.project)
  local tile=math.max(8,math.floor(16*zoom*s+.5))
  local vx,vy=x+12*s,y+68*s
  local navH=34*s
  local cols=math.max(5,math.floor((w-24*s)/tile));local rows=math.max(5,math.floor((h-68*s-navH-30*s)/tile))
  local pan=S._g3SpotPan
  if not pan then pan={x=event.x-math.floor(cols/2),y=event.y-math.floor(rows/2)};S._g3SpotPan=pan end
  local function clamp(v,size,view)
    if size<=view then return -math.floor((view-size)/2) end
    return math.max(-1,math.min(size-view+1,v))
  end
  pan.x=clamp(pan.x,g.width,cols);pan.y=clamp(pan.y,g.height,rows)
  local ox,oy=pan.x,pan.y
  local vw,vh=cols*tile,rows*tile
  -- The walks, worked out again only when the tiles or the character's spot change.
  local parts={tostring(event.x),tostring(event.y)}
  for _,t in ipairs(M.tiles(event)) do parts[#parts+1]=t.x..","..t.y end
  local sig=table.concat(parts,"/")
  local paths=S._g3SpotPaths
  if not paths or paths.sig~=sig then
    paths={sig=sig}
    for _,t in ipairs(M.tiles(event)) do paths[t.y*4096+t.x]=M.path(g,map,index,t.x,t.y) or false end
    S._g3SpotPaths=paths
  end
  local layered=(S.project.layeredMaps or {})[mapId]
  local resolve=layered and require("LayeredMap").sourceResolver(S)
  local lg=love.graphics
  K.pushClip(vx,vy,vw,vh)
  lg.setColor(0,0,0,1);lg.rectangle("fill",vx,vy,vw,vh)
  local okDraw=pcall(function()
    for cy=math.max(0,oy),math.min(g.height-1,oy+rows-1) do
      for cx=math.max(0,ox),math.min(g.width-1,ox+cols-1) do
        drawCell(S,mapId,layout,layered,resolve,cx,cy,vx+(cx-ox)*tile,vy+(cy-oy)*tile,tile)
      end
    end
  end)
  lg.setColor(1,1,1,1)
  for i,other in ipairs(map.objects or {}) do
    if other.x and other.y then
      local px,py=vx+(other.x-ox)*tile,vy+(other.y-oy)*tile
      local okS,drew=pcall(require("Gen3MapSprites").draw,S,other,px,py,{scale=tile/16})
      if not (okS and drew) then lg.setColor(0.9,0.5,0.1,0.8);lg.rectangle("fill",px+2,py+2,tile-4,tile-4) end
      if i==index then
        lg.setColor(0.35,0.75,1,1);lg.setLineWidth(2);lg.rectangle("line",px+1,py+1,tile-2,tile-2);lg.setLineWidth(1)
      end
      lg.setColor(1,1,1,1)
    end
  end
  local unreachable=0
  for _,t in ipairs(M.tiles(event)) do
    local px,py=vx+(t.x-ox)*tile,vy+(t.y-oy)*tile
    local route=paths[t.y*4096+t.x]
    if route then lg.setColor(1,0.85,0.2,0.45) else lg.setColor(0.95,0.2,0.2,0.55);unreachable=unreachable+1 end
    lg.rectangle("fill",px,py,tile,tile)
    if route then lg.setColor(1,0.9,0.3,1) else lg.setColor(1,0.3,0.3,1) end
    lg.setLineWidth(2);lg.rectangle("line",px+1,py+1,tile-2,tile-2);lg.setLineWidth(1)
  end
  -- Under the mouse: the walk the character would take to that tile.
  local hover=not K.blockClicks and K.hit(vx,vy,vw,vh)
  local hx,hy
  if hover then
    hx=ox+math.floor((K.mouseX-vx)/tile);hy=oy+math.floor((K.mouseY-vy)/tile)
    local route=paths[hy*4096+hx]
    if route==nil then route=M.path(g,map,index,hx,hy) end
    local px,py=vx+(hx-ox)*tile,vy+(hy-oy)*tile
    if route then
      lg.setColor(1,1,1,0.9);lg.setLineWidth(2);drawRoute(route,event,ox,oy,vx,vy,tile);lg.setLineWidth(1)
      lg.setColor(1,1,1,0.9)
    else lg.setColor(1,0.3,0.3,0.9) end
    lg.rectangle("line",px,py,tile,tile)
  end
  lg.setColor(1,1,1,1)
  K.popClip()
  if hover and hx and K.press(vx,vy,vw,vh) then
    local ok,why=M.toggle(S,mapId,index,hx,hy,App)
    S._g3SpotPaths=nil
    S.status=ok and "Tiles that set it off: "..#M.tiles((S.project.maps[mapId].objects or {})[index]) or why
  end
  local ny=vy+vh+7*s
  for i,nav in ipairs({{"<",-4,0},{">",4,0},{"Up",0,-4},{"Down",0,4}}) do
    if K.button(vx+(i-1)*58*s,ny,53*s,26*s,nav[1],{}) then pan.x=pan.x+nav[2];pan.y=pan.y+nav[3] end
  end
  local note
  if not okDraw then note="The map picture could not be drawn; tiles can still be picked."
  elseif unreachable>0 then note=unreachable.." red tile"..(unreachable==1 and "" or "s").." can't be reached from the character's spot and won't do anything."
  elseif not M.trainer(S,event) then note="No trainer battle in its actions: it walks over once, then never again."
  else note="Yellow: set off the walk. Blue: this character. Once beaten, it stays put." end
  K.text("small",K.ellipsize("small",note,w-270*s),vx+240*s,ny+4*s,unreachable>0 and PAL.heading or PAL.faint)
end
return M
