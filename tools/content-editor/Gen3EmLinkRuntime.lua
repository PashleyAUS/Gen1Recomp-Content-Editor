-- Export source (not bytecode) for Emerald Maps (Gen3EmLink): the game side
-- of a FireRed / LeafGreen mod that uses Emerald tilesets, maps and wild
-- Pokemon -- Hoenn in a Kanto game.
--
-- The mod carries names only: tilesets "em__<Emerald tileset>" and map
-- layouts "em:<Emerald map>". Everything they point at is read here, on the
-- player's machine, from the player's own Emerald import (the runtime's
-- emerald/ cache). Without one the mod stops loading with a message, so
-- nothing Emerald-made ever shows up half there.
--
-- A Ruby / Sapphire mod on Emerald's maps (Gen3EmHoenn) uses the same file with
-- cfg.host = "rse": the tiles, layouts, doors, behaviours and encounter types
-- below, and none of the FireRed-only parts.
--
-- Nothing in the engine is changed. The tileset caches get a proxy that sends
-- native/em__<pair>/ reads to that import, Emerald's tile animations run on
-- Emerald's clock next to FireRed's, the behaviour and wild encounter tables
-- get the import's rows for those tilesets (the games share the engine's
-- numbering), door animations, people's pictures, shop lists and the names of
-- places come from the import too, and Gen3Map asks
-- `LayoutNative._editorEmLink.layout(source)` for Emerald layouts.
local M={}
M.PAIR="em__"
M.MAP="em:"
M.REGION="FR_HOENN_"
M.SECTION=1000 -- region map section ids from Emerald are carried as 1000+id

-- The player's Emerald import: "emerald/", or nil. Only a finished import of
-- a known dump counts.
function M.find(readAt)
  local GV=require("src.core.GameVersion")
  local formats=require("src.import.CacheContract").VERSION_FORMAT
  local prefix=GV.cachePrefix("emerald")
  local okR,marker=pcall(readAt,prefix.."rom-cache.complete")
  local sha=okR and type(marker)=="string" and formats.emerald and marker:sub(1,#formats.emerald)==formats.emerald and marker:sub(#formats.emerald+1):match("^(%x+)")
  if sha then
    for _,rev in ipairs(GV.revisions("emerald")) do
      if rev.sha1==sha:lower() then return prefix,"emerald" end
    end
  end
end

--- "…/native/em__X/…" -> "…/native/X/…", or nil for other paths.
function M.redirect(path)
  if type(path)~="string" then return nil end
  local out,n=path:gsub("/native/"..M.PAIR.."([^/]+)/","/native/%1/",1)
  return n>0 and out or nil
end

--- A sign's steps (Gen3EmLink.signSteps) as a script of the game's own.
function M.signOps(steps)
  local ops={{op="lockall",opcode=105}}
  for _,st in ipairs(steps) do
    local key=st[2] and (M.MAP..st[2])
    if st[1]=="text" then
      ops[#ops+1]={op="loadword",opcode=15,[1]=0,[2]=key,dest=0,value=key}
      ops[#ops+1]={op="callstd",opcode=9,[1]=4,std=4}
    elseif st[1]=="pic" then
      ops[#ops+1]={op="showmonpic",opcode=117,[1]=st[2],[2]=st[3],[3]=st[4]}
    elseif st[1]=="unpic" then
      ops[#ops+1]={op="hidemonpic",opcode=118}
    end
  end
  ops[#ops+1]={op="releaseall",opcode=107}
  ops[#ops+1]={op="end",opcode=2}
  return ops
end

--- A person's steps (Gen3EmLink.personSteps) as a script; `nurse` is the
-- game's own Pokemon Center nurse script (for { "nurse", localId }).
function M.personOps(steps,nurse)
  if steps[1] and steps[1][1]=="nurse" then
    local target=nurse
    if not target then return nil end
    -- pokefirered data/maps/ViridianCity_PokemonCenter_1F/scripts.inc
    return {{op="setvar",opcode=22,[1]=0x800B,[2]=steps[1][2] or 1,var=0x800B,value=steps[1][2] or 1},
      {op="call",opcode=4,[1]=target,target=target},{op="waitmessage",opcode=102},
      {op="waitbuttonpress",opcode=109},{op="release",opcode=108},{op="end",opcode=2}}
  end
  local ops={{op="lock",opcode=106},{op="faceplayer",opcode=90}}
  for _,st in ipairs(steps) do
    local key=st[2] and (M.MAP..st[2])
    if st[1]=="text" then
      ops[#ops+1]={op="loadword",opcode=15,[1]=0,[2]=key,dest=0,value=key}
      ops[#ops+1]={op="callstd",opcode=9,[1]=4,std=4}
    elseif st[1]=="say" then
      ops[#ops+1]={op="message",opcode=103,[1]=key,ptr=key}
      ops[#ops+1]={op="waitmessage",opcode=102}
    elseif st[1]=="mart" then
      ops[#ops+1]={op="pokemart",opcode=134,[1]=key,items=key,ptr=key}
    end
  end
  if ops[#ops].op=="waitmessage" then ops[#ops+1]={op="waitbuttonpress",opcode=109} end
  ops[#ops+1]={op="release",opcode=108}
  ops[#ops+1]={op="end",opcode=2}
  return ops
end

function M.install(mod,cfg)
  local CacheFs=require("src.import.CacheFs")
  local prefix=M.find(CacheFs.readAt)
  if not prefix then error(cfg.message,0) end
  local function read(rel) return CacheFs.readAt(prefix..rel) end
  local function lua(rel)
    local bytes=read(rel)
    local chunk=bytes and load(bytes,"="..rel,"t",{})
    if not chunk then return nil end
    local ok,value=pcall(chunk)
    return ok and type(value)=="table" and value or nil
  end
  local Runtime=require("src.mods.Runtime")
  local T=require("src.core.game3.tileset_native")
  local Layout=require("src.core.game3.layout_native")
  local NativePack=require("src.import.gba.native_pack")
  local Interactions=require("src.core.game3.scripting.interaction_scripts")
  local Encounters=require("src.core.game3.encounters")
  local NATIVE="data/generated/gba/native"
  -- (package.loaded isn't a mod's to read; these are loaded by now anyway)
  local function engine(name) local ok,m=pcall(require,name) return ok and m or nil end
  -- A Ruby / Sapphire game (Emerald's Hoenn, Gen3EmHoenn): the same family as
  -- Emerald, so its own tile animation clock, healing machine, deep sand and
  -- long grass already fit Emerald's tiles.
  local rse=cfg.host=="rse"

  -- Tiles and tile animations: em__ tileset folders read from the import.
  -- Atlases baked from them are not written anywhere.
  local function proxy(cache)
    if type(cache)~="table" or rawget(cache,"_editorEmLink") then return cache end
    return setmetatable({_editorEmLink=true},{__index=function(self,k)
      local v=cache[k]
      if type(v)~="function" then return v end
      return function(me,p,...)
        if me==self then me=cache end
        local em=M.redirect(p)
        if em then
          if k=="read" then return read(em) end
          if k=="exists" then return read(em)~=nil end
          if k=="write" then return false end
        end
        return v(me,p,...)
      end
    end})
  end
  local okA,Anim=pcall(require,"src.core.game3.tileset_anim")
  local function proxyAll()
    T._cache=proxy(T._cache)
    if okA and Anim then Anim._cache=proxy(Anim._cache) end
  end
  if not T._editorEmLinkDispatch then
    T._editorEmLinkDispatch=true
    local install=T.install
    T.install=function(...) return Runtime.call("editor.gen3.emlink.tiles",install,...) end
  end
  -- (the proxy goes in before install builds the engine's texture stream;
  -- see Gen3FrLinkRuntime)
  mod.hooks:wrap("editor.gen3.emlink.tiles",function(proceed,cache,...)
    local a,b=proceed(proxy(cache),...);proxyAll();return a,b
  end)
  proxyAll()
  if T._cache and T._stream and T.invalidate then pcall(T.invalidate) end

  -- Tile animations. The first Emerald tileset on screen starts Emerald's own
  -- animation clock, and while it runs the stock step only moves Emerald's
  -- tilesets -- so FireRed's (water, sand edges, flowers) are stepped here on
  -- FireRed's clock (pokefirered tileset_anims.c:223), the same frames and
  -- timing as before.
  if not rse and okA and Anim and Anim.step and Anim._applyKind then
    if not Anim._editorEmLinkAnim then
      Anim._editorEmLinkAnim=true
      local step=Anim.step
      Anim.step=function(...) return Runtime.call("editor.gen3.emlink.anim",step,...) end
    end
    local okV,Versions=pcall(require,"src.import.gba.versions")
    local counter=0
    mod.hooks:wrap("editor.gen3.emlink.anim",function(proceed,...)
      local a,b=proceed(...)
      if not Anim._rse or Anim._enabled==false or (okV and Versions and Versions.TILESET_ANIM==false) then return a,b end
      counter=(counter+1)%640
      if counter%8==0 then Anim._sandFrame=math.floor(counter/8)%8 end
      if counter%16==1 then Anim._waterFrame=math.floor(counter/16)%8 end
      if counter%16==2 then Anim._flowerFrame=math.floor(counter/16)%5 end
      for pair in pairs(Anim._visible or {}) do
        local entry=Anim._pairs[pair]
        if entry and not entry.rse then
          Anim._applyKind(entry,"sand",Anim._sandFrame)
          Anim._applyKind(entry,"water",Anim._waterFrame)
          Anim._applyKind(entry,"flower",Anim._flowerFrame)
        end
      end
      return a,b
    end)
  end

  -- Pokemon Center healing machine. The screen above it (its picture, where it sits and how it blinks)
  -- is each game's own, and a room from Emerald has Emerald's machine on the wall. In those rooms the
  -- machine is given Emerald's screen (pokeemerald field_effect.c:413), read from the import; this game's
  -- own rooms keep this game's.
  do
    local okHeal,Heal=pcall(require,"src.core.game3.pokecenter_heal")
    local okProf,Profile=pcall(require,"src.core.game3.profile")
    local okMap,Map=pcall(require,"src.core.game3.map")
    if not rse and okHeal and okProf and type(Heal)=="table" and type(Profile)=="table"
        and type(Heal.start)=="function" and type(Profile.forSession)=="function" then
      local THEIRS={monitorCenter={124,24},monitor={sheet="pokecenter_monitor",w=24,h=16,corner={-12,-8},
        seq={0,1,0,1,0,1,0,1},durs={16,16,16,16,16,16,16,16},loops=0}}
      local function hookFn(tbl,name,key,fn)
        if type(tbl[name])~="function" then return end
        if not tbl[key] then
          tbl[key]=true
          local original=tbl[name]
          tbl[name]=function(...) return Runtime.call(key,original,...) end
        end
        mod.hooks:wrap(key,fn)
      end
      local function inTheirRoom()
        local def=okMap and type(Map)=="table" and Map.currentDef and Map.currentDef()
        local pair=type(def)=="table" and (def.pair or (type(def.midLayout)=="table" and def.midLayout.pair))
        return type(pair)=="string" and pair:sub(1,#M.PAIR)==M.PAIR
      end
      local scoped,rows=0,setmetatable({},{__mode="k"})
      hookFn(Profile,"forSession","editor.gen3.emlink.healprofile",function(proceed,...)
        local row=proceed(...)
        if scoped<1 or type(row)~="table" then return row end
        local theirs=rows[row]
        if not theirs then
          theirs=setmetatable({heal=THEIRS},{__index=row})
          rows[row]=theirs
        end
        return theirs
      end)
      local function finish(ok,...)
        scoped=scoped-1
        if not ok then error((...),0) end
        return ...
      end
      for _,name in ipairs({"start","step","drawBalls","drawMonitor","draw"}) do
        hookFn(Heal,name,"editor.gen3.emlink.heal."..name,function(proceed,...)
          if not inTheirRoom() then return proceed(...) end
          scoped=scoped+1
          return finish(pcall(proceed,...))
        end)
      end
      -- the screen's picture is not in this game's files
      local function healCache(cache)
        if type(cache)~="table" or rawget(cache,"_editorEmLinkHeal") then return cache end
        return setmetatable({_editorEmLinkHeal=true,read=function(_,rel)
          local bytes=cache:read(rel)
          if bytes==nil and type(rel)=="string" and rel:find("field_effects/"..THEIRS.monitor.sheet..".",1,true) then
            bytes=read("data/generated/gba/field_effects/"..rel:match("([^/]+)$"))
          end
          return bytes
        end},{__index=cache})
      end
      hookFn(Heal,"install","editor.gen3.emlink.healcache",function(proceed,cache,...)
        return proceed(healCache(cache),...)
      end)
      if Heal._cache then Heal._cache=healCache(Heal._cache) end
    end
  end

  -- Doors. FireRed looks its door animations up by block, in its own table; a
  -- door on an Emerald tileset had none. Emerald's door table and door
  -- pictures (from the import) are used for those, the way Emerald does it
  -- (pokeemerald field_door.c): the tileset pair's door for the block, on a
  -- door tile.
  local okDoors,Doors=pcall(require,"src.core.game3.doors")
  if okDoors and type(Doors)=="table" and Doors.getDoorEntryAt then
    local emDoors
    local function doorTable()
      if emDoors==nil then emDoors=lua("data/generated/gba/doors/manifest.lua") or false end
      return emDoors or nil
    end
    local function isEm(pair) return type(pair)=="string" and pair:sub(1,#M.PAIR)==M.PAIR end
    local function norm(name) return (tostring(name or ""):gsub("^gTileset_",""):gsub("_",""):lower()) end
    local pairIndex
    local function pairDoors(man,pair)
      if not pairIndex then
        pairIndex={}
        for _,row in pairs(man.pairs or {}) do
          if type(row)=="table" then pairIndex[norm(row.primary).."|"..norm(row.secondary)]=row.doors end
        end
      end
      local a,b=pair:match("^(.-)__(.+)$")
      return a and pairIndex[norm(a).."|"..norm(b)] or nil
    end
    local function layoutFor(mapId)
      if mapId==nil then return nil end
      local Map=engine("src.core.game3.map")
      local Collision=engine("src.core.game3.collision")
      local cur=Collision and Collision._mapDef
      if cur and cur.midLayout and Map and Map.current==mapId then return cur.midLayout,cur.pair end
      if Map and Map._def and Map._def.midLayout and Map.current==mapId then return Map._def.midLayout,Map._def.pair end
      for _,n in ipairs(Map and Map.neighborList or {}) do
        if (n.map or n.mapId)==mapId and n.def and n.def.midLayout then return n.def.midLayout,n.def.pair end
      end
      local R=engine("src.core.game3.runtime")
      local maps=R and R._game and R._game.data and R._game.data.maps
      local def=maps and maps[mapId]
      if def and def.midLayout then return def.midLayout,def.pair end
    end
    -- the door's picture, ready for Doors.draw (it keeps pictures by file)
    local function sheet(file,info)
      Doors._sheets=Doors._sheets or {}
      if Doors._sheets[file]~=nil then return end
      local bytes=read("data/generated/gba/doors/"..info.file)
      local ok,img=false,nil
      if bytes and #bytes>=info.width*info.height*4 and love and love.image and love.graphics then
        ok,img=pcall(function()
          local data=love.image.newImageData(info.width,info.height,"rgba8",bytes:sub(1,info.width*info.height*4))
          local image=love.graphics.newImage(data);image:setFilter("nearest","nearest");return image
        end)
      end
      if not ok or not img then Doors._sheets[file]=false;return end
      local quads={}
      for f=0,info.frames-1 do
        quads[f]=love.graphics.newQuad(0,f*info.frame_height,info.frame_width,info.frame_height,info.width,info.height)
      end
      Doors._sheets[file]={image=img,quads=quads,width=info.width,height=info.height,
        frame_width=info.frame_width,frame_height=info.frame_height,frames=info.frames}
    end
    local function doorAt(mapId,x,y)
      local layout,pair=layoutFor(mapId)
      pair=pair or (layout and layout.pair)
      if not (layout and layout.midAt and isEm(pair) and x and y) then return nil end
      local man=doorTable()
      local mid=layout:midAt(x,y)
      local doors=man and mid and pairDoors(man,pair:sub(#M.PAIR+1))
      local row=doors and doors[mid]
      local info=row and man.doors and man.doors[row.tile]
      if not info then return nil end
      local Collision=engine("src.core.game3.collision")
      local beh=Collision and Collision.behaviorOn and Collision.behaviorOn({midLayout=layout,pair=pair},x,y)
      -- MB_ANIMATED_DOOR, MB_PETALBURG_GYM_DOOR
      if beh~=nil and beh~=0x69 and beh~=0x8D then return nil end
      local file="em_doors/"..row.file
      sheet(file,{file=row.file,width=info.width,height=info.height,frames=info.frames,
        frame_width=info.frame_width,frame_height=info.frame_height})
      local entry={mid=mid,index=row.index,tile=M.PAIR..row.tile,file=file,sound=row.sound,
        size=tonumber(row.size_type)==2 and "2x2" or "1x2",size_type=row.size_type}
      return entry,info
    end
    if not Doors._editorEmLinkDispatch then
      Doors._editorEmLinkDispatch=true
      local lookup=Doors.getDoorEntryAt
      Doors.getDoorEntryAt=function(...) return Runtime.call("editor.gen3.emlink.doors",lookup,...) end
    end
    mod.hooks:wrap("editor.gen3.emlink.doors",function(proceed,mapId,x,y)
      local R=engine("src.core.game3.runtime")
      local session=R and R.getSession and R.getSession()
      local Map=engine("src.core.game3.map")
      local live=(session and session.map) or (Map and Map.current)
      local e,i
      if live then e,i=doorAt(live,x,y) end
      if not e and live~=mapId then e,i=doorAt(mapId,x,y) end
      if e then return e,i end
      return proceed(mapId,x,y)
    end)
  end

  -- Behaviours and wild encounter types of the import's tilesets.
  local pack
  local function objects()
    if pack==nil then pack=lua("data/generated/gba/objects/pack.lua") or false end
    return pack or nil
  end
  -- Emerald-only behaviours FireRed has an equal of: deep sand acts as sand
  -- (footprints) and long grass as tall grass (the wild grass effect). The
  -- tiles' collision is already baked into the layouts.
  local alias
  local function aliases()
    if alias==nil then
      alias=false
      if rse then return nil end
      local MB=engine("src.core.game3.mb")
      if type(MB)=="table" and MB.id then
        alias={}
        for from,to in pairs({DEEP_SAND="SAND",LONG_GRASS="TALL_GRASS",LONG_GRASS_SOUTH_EDGE="TALL_GRASS"}) do
          local a,b=MB.id(from),MB.id(to)
          if a and b and a~=b then alias[a]=b end
        end
      end
    end
    return alias or nil
  end
  local function rows(all,kind)
    local p=objects()
    if type(all)~="table" or not p then return end
    local map=kind=="behaviors" and aliases() or nil
    for base,row in pairs(p[kind] or {}) do
      if map then
        local copy={}
        for k,v in pairs(row) do copy[k]=map[v] or v end
        row=copy
      end
      all[M.PAIR..base]=row
    end
  end
  if not Interactions._editorEmLinkDispatch then
    Interactions._editorEmLinkDispatch=true
    local install=Interactions.install
    Interactions.install=function(...) return Runtime.call("editor.gen3.emlink.behaviors",install,...) end
  end
  mod.hooks:wrap("editor.gen3.emlink.behaviors",function(proceed,...)
    local a,b=proceed(...);rows(Interactions.behaviors,"behaviors");return a,b
  end)
  if not Encounters._editorEmLinkDispatch then
    Encounters._editorEmLinkDispatch=true
    local install=Encounters.installEncounterTypes
    Encounters.installEncounterTypes=function(...) return Runtime.call("editor.gen3.emlink.encounters",install,...) end
  end
  mod.hooks:wrap("editor.gen3.emlink.encounters",function(proceed,...)
    local a,b=proceed(...);rows(Encounters._encounterTypes,"encounterTypes");return a,b
  end)
  rows(Interactions.behaviors,"behaviors")
  rows(Encounters._encounterTypes,"encounterTypes")

  -- Emerald's shelves, vases, trash cans and the like: FireRed has no
  -- interaction for these tiles. cfg.furniture gives each behaviour's id (as
  -- text) its script key ("em:furn:<id>"), built from the cfg.signs steps.
  if cfg.furniture and next(cfg.furniture) then
    if not Interactions._editorEmLinkScript then
      Interactions._editorEmLinkScript=true
      local base=Interactions.scriptFor
      Interactions.scriptFor=function(...) return Runtime.call("editor.gen3.emlink.furniture",base,...) end
    end
    mod.hooks:wrap("editor.gen3.emlink.furniture",function(proceed,behavior,...)
      local key=proceed(behavior,...)
      if key then return key end
      return behavior and cfg.furniture[tostring(behavior)] or nil
    end)
  end

  -- Import region: Emerald's wild Pokemon on the FR_HOENN_ maps (the species
  -- numbers are the same in both games). cfg.wild names each map's list in the
  -- import ("group:number"). The mod's own lists win.
  if cfg.wild and next(cfg.wild) then
    local wild
    local function fillWild()
      local all=Encounters._tables
      if type(all)~="table" then return end
      if wild==nil then wild=lua("data/generated/gba/encounters.lua") or false end
      for id,key in pairs(cfg.wild) do
        if all[id]==nil and wild and wild[key] then all[id]=wild[key] end
      end
    end
    if not Encounters._editorEmLinkWild then
      Encounters._editorEmLinkWild=true
      local base=Encounters.loadFromMod
      Encounters.loadFromMod=function(...) return Runtime.call("editor.gen3.emlink.wild",base,...) end
    end
    mod.hooks:wrap("editor.gen3.emlink.wild",function(proceed,...)
      local a,b=proceed(...);fillWild();return a,b
    end)
    fillWild()
  end

  -- Signs and people (Import region): each is rebuilt from its steps
  -- (Gen3EmLink signSteps / personSteps) as a script "em:g3:…", made the
  -- first time it's read; its words come from the import's texts, loaded on
  -- first use.
  local people=cfg.people and next(cfg.people) and cfg.people or nil
  if (cfg.signs and next(cfg.signs)) or people then
    local signs=cfg.signs or {}
    local emText
    local function texts()
      if emText==nil then emText=lua("data/generated/gba/scripts/text.lua") or false end
      return emText or nil
    end
    -- the game's own nurse script, the one its Pokemon Center nurses call
    local nurseKey
    local function gameNurse(Space)
      if nurseKey==nil then
        nurseKey=false
        local R=engine("src.core.game3.runtime")
        local game=type(R)=="table" and R._game
        local maps=type(game)=="table" and game.data and game.data.maps or {}
        -- cfg.nurseMap (Ruby / Sapphire): a Pokemon Center of the game's own;
        -- its nurse is the one whose script sets VAR_0x800B before the call
        local def=maps[cfg.nurseMap or "FR_VIRIDIAN_CITY_POKEMON_CENTER_1F"]
        for _,o in ipairs(def and def.objects or {}) do
          local isNurse=o.sprite=="SPRITE_NURSE" or tonumber(o.graphicsId or o.graphics)==64
          if cfg.nurseMap then
            isNurse=false
            for _,op in ipairs(Space.bundle.scripts[o.scriptKey] or {}) do
              if op.op=="setvar" and tonumber(op.var or op[1])==0x800B then isNurse=true end
            end
          end
          -- OBJ_EVENT_GFX_NURSE: the nurse's script calls the shared one
          if isNurse then
            for _,op in ipairs(Space.bundle.scripts[o.scriptKey] or {}) do
              if op.op=="call" and op.target and not nurseKey then nurseKey=op.target end
            end
          end
        end
      end
      return nurseKey or nil
    end
    local function chain(t,look)
      local mt=getmetatable(t) or {}
      local before=mt.__index
      mt.__index=function(tbl,k)
        if type(k)=="string" and k:sub(1,#M.MAP)==M.MAP then
          local v=look(k:sub(#M.MAP+1),k)
          if v~=nil then rawset(tbl,k,v);return v end
        end
        if type(before)=="function" then return before(tbl,k) end
        if type(before)=="table" then return before[k] end
      end
      setmetatable(t,mt)
    end
    mod.events:on("game.ready",function()
      local Space=engine("src.core.game3.scripting.space")
      local bundle=Space and (Space.bundle or Space.ensureBundle(nil))
      if not (bundle and type(bundle.scripts)=="table" and type(bundle.text)=="table") or bundle._editorEmSigns then return end
      bundle._editorEmSigns=true
      chain(bundle.scripts,function(_,full)
        local steps=signs[full]
        if steps then return M.signOps(steps) end
        steps=people and people[full]
        return steps and M.personOps(steps,gameNurse(Space))
      end)
      chain(bundle.text,function(key) local t=texts() return t and t[key] end)
    end)
  end

  -- People: Emerald's own sprites from the import, as graphics ids
  -- EMGFX+<Emerald id> (objects carry emGfx; their graphicsId is a FireRed
  -- look-alike the editor shows), and Emerald's shop lists.
  if people then
    local EMGFX=1000
    local Space=require("src.core.game3.scripting.space")
    local OwSprites=require("src.core.game3.ow_sprites")
    local Objects=require("src.core.game3.objects")
    local Marts=require("src.core.game3.marts")
    if not Space._editorEmLink then
      Space._editorEmLink=true
      local resolve=Space.resolveObjectGraphicsId
      Space.resolveObjectGraphicsId=function(...) return Runtime.call("editor.gen3.emlink.gfx",resolve,...) end
      local get=OwSprites.get
      OwSprites.get=function(...) return Runtime.call("editor.gen3.emlink.sprite",get,...) end
      local spawn=Objects.spawnFromDefs
      Objects.spawnFromDefs=function(...) return Runtime.call("editor.gen3.emlink.spawn",spawn,...) end
      local items=Marts.itemsFor
      Marts.itemsFor=function(...) return Runtime.call("editor.gen3.emlink.mart",items,...) end
    end
    mod.hooks:wrap("editor.gen3.emlink.gfx",function(proceed,obj,...)
      local em=type(obj)=="table" and tonumber(obj.emGfx)
      if em then return EMGFX+em end
      -- the Battle Frontier's challenges: Emerald's people, Emerald's sprites
      local scoped=Space._editorEmScope
      if scoped and scoped.active and scoped.active() then
        local id=proceed(obj,...)
        if type(id)=="number" and id>0 and id<EMGFX then return EMGFX+id end
        return id
      end
      return proceed(obj,...)
    end)
    local emCache={read=function(_,path)
      local n=type(path)=="string" and tonumber(path:match("/ow/(%d+)%.")) or nil
      if not (n and n>=EMGFX) then return nil end
      return read(path:gsub("/ow/%d+%.","/ow/"..(n-EMGFX)..".",1))
    end}
    -- Newer engines load sprites through a stream that keeps the cache it was made with,
    -- so the import's sheet is decoded here and handed to the game ready-made.
    local missing={}
    local function fromImport(n)
      if missing[n] then return nil end
      local ok,spr=pcall(function()
        local Decode=require("src.core.game3.asset_decode")
        local meta=Decode.sprite(emCache,"data/generated/gba/ow",n)
        if not meta then return nil end
        local image=love.graphics.newImage(meta.imageData)
        image:setFilter("nearest","nearest")
        local w,h,count=meta.width,meta.height,meta.frameCount
        local quads={}
        for fi=0,count-1 do quads[fi]=love.graphics.newQuad(0,fi*h,w,h,w,h*count) end
        meta.image,meta.quads,meta.bytes=image,quads,nil
        return meta
      end)
      if ok and spr then OwSprites._loaded[n]=spr;return spr end
      missing[n]=true
      return nil
    end
    mod.hooks:wrap("editor.gen3.emlink.sprite",function(proceed,gid,...)
      local n=tonumber(gid)
      if not (n and n>=EMGFX) or OwSprites._loaded[n] or not OwSprites._manifest then return proceed(gid,...) end
      local cache=OwSprites._cache
      OwSprites._cache=emCache
      local ok,spr=pcall(proceed,gid,...)
      OwSprites._cache=cache
      if ok and spr then return spr end
      return fromImport(n)
    end)
    -- people on a neighbouring map: ids past the game's own are hidden there
    -- as "variable" sprites; Emerald's aren't
    mod.hooks:wrap("editor.gen3.emlink.spawn",function(proceed,...)
      local pool=proceed(...)
      for _,eo in pairs(type(pool)=="table" and pool.byId or {}) do
        if type(eo)=="table" and eo.def and eo.def.emGfx then eo.invisible=false end
      end
      return pool
    end)
    local marts
    mod.hooks:wrap("editor.gen3.emlink.mart",function(proceed,key,...)
      local scoped=Space._editorEmScope
      local own=scoped and scoped.marts and scoped.marts(key)
      if own then return own.items,own end
      if type(key)=="string" and key:sub(1,#M.MAP)==M.MAP then
        if marts==nil then
          marts={}
          for _,e in pairs(((lua("data/generated/gba/scripts/marts.lua") or {}).marts) or {}) do
            if type(e)=="table" and e.key and type(e.items)=="table" then marts[e.key]=e end
          end
        end
        local e=marts[key:sub(#M.MAP+1)]
        if e then return e.items,e end
        return nil
      end
      return proceed(key,...)
    end)
  end

  -- Respawns (People, marts & nurses): walking into a Hoenn Pokemon Center
  -- makes it the place a blackout (or Teleport) returns to, the way
  -- FireRed's own centers do -- the player wakes in front of its nurse.
  -- cfg.respawn names each center and where its nurse stands.
  if cfg.respawn and next(cfg.respawn) then
    local Field=require("src.core.game3.field")
    mod.events:on("map.entered",function(e)
      local spot=type(e)=="table" and cfg.respawn[e.mapId]
      local session=spot and Field._session
      if not session then return end
      session.healMap,session.healX,session.healY,session.healHealerLocalId=e.mapId,spot.x,spot.y,spot.healer
    end)
  end

  -- Fly (Emerald's Hoenn): a map rebuilt on Emerald's ground (the Battle
  -- Tower's island, now the Battle Frontier) has the game's own landing spot
  -- inside a building. cfg.fly gives each such map Emerald's spot instead:
  -- { [map] = { map =, x =, y = } }.
  if cfg.fly and next(cfg.fly) then
    local okH,Heal=pcall(require,"src.core.game3.heal_locations")
    if okH and type(Heal)=="table" and type(Heal.get)=="function" then
      if not Heal._editorEmLink then
        Heal._editorEmLink=true
        local get=Heal.get
        Heal.get=function(...) return Runtime.call("editor.gen3.emlink.fly",get,...) end
      end
      mod.hooks:wrap("editor.gen3.emlink.fly",function(proceed,...)
        local row=proceed(...)
        local to=type(row)=="table" and cfg.fly[row.map]
        if type(to)~="table" then return row end
        local out={}
        for k,v in pairs(row) do out[k]=v end
        out.map,out.x,out.y=to.map,to.x,to.y
        return out
      end)
    end
  end

  -- Places: the name a map shows when you walk in comes from its region map
  -- section. Emerald's are carried as 1000+id and named from the import.
  local okS,Sections=pcall(require,"src.import.gba.map_sections_extract")
  if okS and type(Sections)=="table" and Sections.getInfo then
    if not Sections._editorEmLink then
      Sections._editorEmLink=true
      local get=Sections.getInfo
      Sections.getInfo=function(...) return Runtime.call("editor.gen3.emlink.places",get,...) end
    end
    local names
    local THEMES={wood=true,marble=true,stone=true,brick=true}
    mod.hooks:wrap("editor.gen3.emlink.places",function(proceed,secId,mapId,floorNum)
      local n=tonumber(secId)
      if n and n>=M.SECTION then
        if names==nil then names=(lua("data/generated/gba/region_map/map_sections.lua") or {}).sections or false end
        local sec=names and names[n-M.SECTION]
        if sec and sec.name then
          local name,floor=sec.name,tonumber(floorNum) or 0
          if floor==127 then name=name.." ROOFTOP"
          elseif floor<0 then name=string.format("%s B%dF",name,-floor)
          elseif floor>0 then name=string.format("%s %dF",name,floor) end
          return {secId=n,id=sec.id,name=name,rawName=sec.name,theme=THEMES[sec.theme] and sec.theme or "stone",
            floorNum=floor,resolved=true}
        end
      end
      return proceed(secId,mapId,floorNum)
    end)
  end

  -- The Battle Frontier's challenges (Emerald's Hoenn, cfg.scope): on the
  -- Frontier's indoor maps the game runs Emerald's own scripts. Those need the
  -- engine to be Emerald there -- its script commands, specials, flags and
  -- variables, texts, trainers and Battle Frontier data -- so while the player
  -- is on one of cfg.scope.maps ({ [map] = Emerald's map }):
  --   * the session reads as Emerald (session.version), and the script bundle
  --     and the cache folder are the Emerald import's;
  --   * flags and variables are a set of the Frontier's own, numbered
  --     Emerald's way, kept in the mod's save data. The game's own are put
  --     aside untouched and come back at the door. A few the engine itself
  --     looks at (badges, Pokedex, running shoes, game clear) are copied in.
  --   * Battle Frontier progress (streaks, Battle Points, symbols) lives in
  --     the mod's save data too.
  -- A save always writes the game's own version, flags and variables: the
  -- save file is Ruby / Sapphire's whatever map it was made on.
  if rse and type(cfg.scope)=="table" and type(cfg.scope.maps)=="table" and next(cfg.scope.maps) then
    local scope=cfg.scope
    local okAll,err=pcall(function()
      local GV=require("src.core.GameVersion")
      local Space=require("src.core.game3.scripting.space")
      local Flags=require("src.core.game3.scripting.flags")
      local Schema=require("src.core.game3.save_schema_firered")
      local MapCatalog=require("src.import.gba.map_catalog")
      local Constants=require("src.core.game3.constants")
      local EM="emerald"
      -- one state for the engine, whichever mod installs this
      local St=Space._editorEmScope
      if not St then St={on=false};Space._editorEmScope=St end
      St.maps,St.modId=scope.maps,mod.id
      local lines=0
      local function log(msg)
        msg="[emhoenn] "..tostring(msg)
        print(msg)
        lines=lines+1
        if lines<=300 and love and love.filesystem and love.filesystem.append then
          pcall(love.filesystem.append,"emhoenn-frontier.log",msg.."\n")
        end
      end
      St.log=log
      local function session()
        local R=engine("src.core.game3.runtime")
        return R and R.getSession and R.getSession() or nil
      end
      -- Emerald is on, for the session being played (not at the title screen,
      -- nor for a save loaded since)
      local function active() return St.on and St.session~=nil and session()==St.session end
      St.active=active
      local function saved(s)
        s.modData=type(s.modData)=="table" and s.modData or {}
        local d=s.modData[St.modId]
        if type(d)~="table" then d={};s.modData[St.modId]=d end
        if type(d.emScope)~="table" then d.emScope={} end
        return d.emScope
      end

      -- Emerald's script bundle, from the import (as the game builds its own,
      -- without installing anything). Its events also answer to this mod's ids.
      local function bundle()
        if St.bundle~=nil then return St.bundle or nil end
        St.bundle=false
        local base="data/generated/gba/scripts/"
        local scripts,events=lua(base.."scripts.lua"),lua(base.."events.lua")
        if not (scripts and events) then log("the Emerald import has no scripts");return nil end
        local text,movements=lua(base.."text.lua") or {},lua(base.."movements.lua") or {}
        local pack=objects()
        for k,v in pairs(pack and pack.scripts or {}) do scripts[k]=v end
        for k,v in pairs(pack and pack.text or {}) do text[k]=v end
        for k,v in pairs(pack and pack.movements or {}) do movements[k]=v end
        local b={scripts=scripts,text=text,movements=movements,events=events,
          textTables=lua(base.."text_tables.lua"),fromCache=true,_editorEmScope=true}
        Space.installLabels(b,{read=function(_,rel) return read(rel) end},"data/generated/gba")
        setmetatable(events,{__index=function(t,k)
          local eid=St.maps[k]
          return eid and rawget(t,eid) or nil
        end})
        St.bundle=b
        return b
      end

      -- Emerald's map ids -> this mod's maps
      St.byName={}
      for id,eid in pairs(St.maps) do St.byName[eid]=id end
      for eid,id in pairs(scope.also or {}) do St.byName[eid]=id end
      -- (group, number) of Emerald's maps -> this mod's maps
      local slots
      local function mapFor(group,num)
        if not slots then
          slots={}
          local byName=St.byName
          for name,row in pairs(Constants.of(EM).map_groups.byName) do
            local id=byName["EM_"..tostring(name):gsub("^MAP_","")]
            if id and type(row)=="table" then slots[row.group..":"..row.num]=id end
          end
        end
        return slots[(tonumber(group) or -1)..":"..(tonumber(num) or -1)]
      end

      -- Flags the engine itself reads, copied in from the game's own
      local MIRROR={"FLAG_SYS_POKEMON_GET","FLAG_SYS_POKEDEX_GET","FLAG_SYS_POKENAV_GET","FLAG_SYS_GAME_CLEAR",
        "FLAG_SYS_B_DASH","FLAG_SYS_NATIONAL_DEX","FLAG_BADGE01_GET","FLAG_BADGE02_GET","FLAG_BADGE03_GET",
        "FLAG_BADGE04_GET","FLAG_BADGE05_GET","FLAG_BADGE06_GET","FLAG_BADGE07_GET","FLAG_BADGE08_GET"}
      local MIRROR_VARS={"VAR_NATIONAL_DEX"}
      local function has(t,id) return type(t)=="table" and (t[id]==true or t[tostring(id)]==true) end
      local function mirror(s)
        local H,E=Flags.forVersion(St.host.version),Flags.forVersion(EM)
        for _,name in ipairs(MIRROR) do
          local h,e=H.IDS[name],E.IDS[name]
          if h and e then
            s.flags[e]=nil
            s.flags[tostring(e)]=has(St.host.flags,h) and true or nil
          end
        end
        for _,name in ipairs(MIRROR_VARS) do
          local h,e=H.VAR_IDS[name],E.VAR_IDS[name]
          local hv=type(St.host.vars)=="table" and (St.host.vars[h] or St.host.vars[tostring(h)])
          if h and e and hv~=nil then s.vars[e]=nil;s.vars[tostring(e)]=hv end
        end
      end
      -- The Frontier's own flags and variables start as an Emerald new game's
      -- (what Emerald hides at the start is hidden)
      local function fresh(b)
        -- (read, not run: only its flags and variables, so nothing of it can
        -- reach the game being played)
        local store=Flags.newStore()
        local key=require("src.core.game3.profile").of(EM).save.resetScript
        local seen,n={},0
        local function walk(k,depth)
          local rows=type(k)=="string" and not seen[k] and depth<8 and b.scripts[k]
          if type(rows)~="table" then return end
          seen[k]=true
          for _,row in ipairs(rows) do
            local op=type(row)=="table" and row.op
            if op=="setflag" or op=="clearflag" then
              local id=tonumber(row.flag or row[1])
              if id then Flags.setFlag(store,nil,id,op=="setflag");n=n+1 end
            elseif op=="setvar" then
              local id,v=tonumber(row.var or row[1]),tonumber(row.value or row[2])
              if id and v and id>=0x4000 and id<0x8000 then Flags.setVar(store,nil,id,v) end
            elseif op=="call" then walk(row.target,depth+1)
            elseif op=="goto" then walk(row.target,depth+1);return
            elseif op=="end" or op=="return" then return end
          end
        end
        walk(key,0)
        if n==0 then log("no "..tostring(key).." in the Emerald import") end
        return Flags.serialize(store)
      end
      -- Battle Frontier progress: session fields the game's own save does not carry
      local function fields()
        local out={}
        for _,name in ipairs({"src.core.game3.rse.frontier.util","src.core.game3.rse.frontier.apprentice"}) do
          local ok,m=pcall(require,name)
          local list=ok and type(m)=="table" and m.SAVE_FIELDS
          if type(list)=="function" then list=list() end
          for _,f in ipairs(type(list)=="table" and list or {}) do out[#out+1]=f end
        end
        return out
      end
      -- Map ids Emerald's own code names: this mod's ids for the same maps
      local named=false
      local function names()
        if named then return end
        named=true
        local byName={}
        for id,eid in pairs(St.maps) do byName[eid]=id end
        local function swap(t,key)
          if type(t)=="table" and type(t[key])=="string" and byName[t[key]] then t[key]=byName[t[key]] end
        end
        local function add(t)
          if type(t)~="table" then return end
          local more={}
          for k,v in pairs(t) do if byName[k] then more[byName[k]]=v end end
          for k,v in pairs(more) do t[k]=v end
        end
        local function mod3(name) local ok,m=pcall(require,name) return ok and type(m)=="table" and m or nil end
        local Pike=mod3("src.core.game3.rse.frontier.pike")
        if Pike then add(Pike.MAPS);swap(Pike,"WILD_ROOM") end
        local Pyramid=mod3("src.core.game3.rse.frontier.pyramid")
        if Pyramid then swap(Pyramid,"FLOOR_MAP");swap(Pyramid,"TOP_MAP") end
        local Menu=mod3("src.ui.game3.rse.start_menu_data")
        if Menu then add(Menu.PIKE_MAPS);add(Menu.PYRAMID_MAPS);swap(Menu,"MULTI_PARTNER_ROOM") end
        local Factory=mod3("src.core.game3.rse.frontier.factory")
        if Factory and type(Factory.inBattleFactory)=="function" then
          local inFactory=Factory.inBattleFactory
          Factory.inBattleFactory=function(sess,...)
            local m=sess and St.maps[sess.map]
            if m then return inFactory({map=m},...) end
            return inFactory(sess,...)
          end
        end
      end

      local loaded=setmetatable({},{__mode="k"})
      local function enter(s)
        local b=bundle()
        if not b then return false end
        St.host={version=s.version,flags=s.flags,vars=s.vars,bundle=Space.bundle}
        St.session=s
        local d=saved(s)
        if type(d.flags)~="table" or type(d.vars)~="table" then
          local first=fresh(b)
          d.flags,d.vars=first.flags,first.vars
        end
        s.flags,s.vars=d.flags,d.vars
        s.version=EM
        mirror(s)
        -- (what an Emerald game always has: pokeemerald/src/battle_setup.c:1787)
        if s.trainerRematches==nil then s.trainerRematches={} end
        if s.trainerRematchStepCounter==nil then s.trainerRematchStepCounter=0 end
        if not loaded[s] then
          loaded[s]=true
          d.fields=type(d.fields)=="table" and d.fields or {}
          for _,f in ipairs(fields()) do if d.fields[f]~=nil then s[f]=d.fields[f] end end
        end
        Space.bundle=b
        St.on=true
        names()
        return true
      end
      local function leave(s)
        local d=saved(s)
        d.flags,d.vars=s.flags,s.vars
        d.fields=type(d.fields)=="table" and d.fields or {}
        for _,f in ipairs(fields()) do d.fields[f]=s[f] end
        s.flags,s.vars,s.version=St.host.flags,St.host.vars,St.host.version
        if Space.bundle==St.bundle then Space.bundle=St.host.bundle end
        St.on,St.host,St.session=false,nil,nil
      end
      -- Another save was loaded (or a new game begun) while the Frontier's set
      -- was in use: that session is gone, and this one is the game's own.
      local function settle(s)
        if St.on and St.session~=s then
          if Space.bundle==St.bundle and St.host then Space.bundle=St.host.bundle end
          St.on,St.host,St.session=false,nil,nil
          log("another session: back to the game's own")
        end
      end
      local function switch(mod2,mapId)
        local s=session()
        if not s then return end
        settle(s)
        local want=St.maps[mapId]~=nil
        if want==St.on then return end
        -- the map being left writes its flags back first
        if Space.active then Space.deactivate(mod2) end
        local ok,why
        if want then ok,why=pcall(enter,s) else ok,why=pcall(leave,s) end
        if not ok or (want and why==false) then
          log((want and "could not enter " or "could not leave ")..tostring(mapId)..": "..tostring(why))
          -- never stay half way: the game's own view
          if St.host then
            s.flags,s.vars,s.version=St.host.flags,St.host.vars,St.host.version
            if Space.bundle==St.bundle then Space.bundle=St.host.bundle end
          end
          St.on,St.host,St.session=false,nil,nil
        else
          log((want and "Emerald on " or "the game's own on ")..tostring(mapId))
        end
      end
      local function hook(tbl,name,key,fn)
        if type(tbl)~="table" or type(tbl[name])~="function" then log("engine has no "..key);return end
        local mark="_editorEmScope_"..name
        if not rawget(tbl,mark) then
          tbl[mark]=true
          local original=tbl[name]
          tbl[name]=function(...) return Runtime.call(key,original,...) end
        end
        mod.hooks:wrap(key,fn)
      end
      hook(Space,"activate","editor.gen3.emscope.activate",function(proceed,mod2,mapId,...)
        switch(mod2,mapId)
        return proceed(mod2,mapId,...)
      end)
      -- a script that carries on across a warp: only inside one view
      hook(Space,"retarget","editor.gen3.emscope.retarget",function(proceed,mod2,mapId,...)
        local s=session()
        if s then settle(s) end
        if s and (St.maps[mapId]~=nil)~=St.on then
          switch(mod2,mapId)
          local vm=Space.activate(mod2,mapId,...)
          -- the script that warped here ended with the map it was on
          local Field=engine("src.core.game3.field")
          if Field and Field.unlock then pcall(Field.unlock) end
          log("a script's warp crossed the Frontier's door at "..tostring(mapId))
          return vm
        end
        return proceed(mod2,mapId,...)
      end)
      -- Saving: the game's own version, flags and variables, whatever is in use
      hook(Schema,"toSaveTable","editor.gen3.emscope.save",function(proceed,s,...)
        if not (St.on and St.host and s==St.session and type(s)=="table") then return proceed(s,...) end
        local d=saved(s)
        d.flags,d.vars=s.flags,s.vars
        d.fields=type(d.fields)=="table" and d.fields or {}
        for _,f in ipairs(fields()) do d.fields[f]=s[f] end
        local flags,vars,version=s.flags,s.vars,s.version
        s.flags,s.vars,s.version=St.host.flags,St.host.vars,St.host.version
        local ok,out=pcall(proceed,s,...)
        s.flags,s.vars,s.version=flags,vars,version
        if not ok then error(out,0) end
        return out
      end)
      -- Emerald's files while Emerald is on
      if not GV._editorEmScope then
        GV._editorEmScope=true
        local cachePrefix=GV.cachePrefix
        GV.cachePrefix=function(id,...)
          if id==nil and St.active and St.active() then return cachePrefix(EM) end
          return cachePrefix(id,...)
        end
      end
      -- Emerald's map numbers while Emerald is on
      hook(MapCatalog,"mapIdFor","editor.gen3.emscope.mapid",function(proceed,group,num,...)
        if active() then
          local id=mapFor(group,num)
          if id then return id end
          log("a script names map "..tostring(group)..":"..tostring(num)..", which this mod does not have")
        end
        return proceed(group,num,...)
      end)
      -- ...and Emerald's shop lists
      St.marts=function(key)
        if not active() or type(key)~="string" then return nil end
        if St.martList==nil then
          St.martList={}
          for _,e in pairs(((lua("data/generated/gba/scripts/marts.lua") or {}).marts) or {}) do
            if type(e)=="table" and e.key and type(e.items)=="table" then St.martList[e.key]=e end
          end
        end
        return St.martList[key]
      end
      -- ...and Emerald's heal locations (a Pokemon Center in there sets where a
      -- blackout returns to by Emerald's number): Emerald's place, on this
      -- mod's map, or none when the mod has no such map
      local healRows
      hook(engine("src.core.game3.heal_locations"),"get","editor.gen3.emscope.heal",function(proceed,id,...)
        if not active() then return proceed(id,...) end
        if healRows==nil then
          local t=lua("data/generated/gba/region_map/heal_locations.lua") or {}
          healRows=t.whiteout or t.heal_locations or {}
        end
        local row=healRows[tonumber(id) or -1]
        if type(row)~="table" then return nil end
        local to=St.byName and St.byName[row.map]
        if not to then return nil end
        return {map=to,x=tonumber(row.x) or 0,y=tonumber(row.y) or 0,healerLocalId=tonumber(row.healerLocalId)}
      end)
      -- specials Emerald's scripts call that the engine does not have: noted once each
      local Natives=require("src.core.game3.scripting.natives")
      local told={}
      hook(Natives,"special","editor.gen3.emscope.special",function(proceed,ctx,id,...)
        local a,b,known=proceed(ctx,id,...)
        if active() and known==false and not told[id] then
          told[id]=true
          log("special "..tostring(id).." ("..tostring(Natives.specialName and Natives.specialName(id,EM))..") is not in the engine")
        end
        return a,b,known
      end)
      -- The maps: Emerald's own people, signs, triggers and map scripts
      mod.events:on("game.ready",function(ev)
        local maps=ev and ev.game and ev.game.data and ev.game.data.maps
        local b=maps and bundle()
        if not b then return end
        local n=0
        for id,eid in pairs(St.maps) do
          local def,e=maps[id],rawget(b.events,eid)
          if def and type(e)=="table" then
            local objs={}
            for i,row in ipairs(e.objects or {}) do
              local copy={}
              for k,v in pairs(row) do copy[k]=v end
              objs[i]=copy
            end
            def.objects=objs
            def.bgEvents=e.bgEvents or {}
            def.coordEvents=e.coordEvents or {}
            def.mapScripts=e.mapScripts or {}
            n=n+1
          end
        end
        log(n.." Battle Frontier maps run Emerald's scripts")
      end,-200)
      St.ready=true
    end)
    if not okAll then print("[emhoenn] the Battle Frontier's challenges are off: "..tostring(err)) end
  end

  -- Emerald map layouts, for Gen3Map's map layouts ("em:EM_…" sources).
  local manifest,layouts
  Layout._editorEmLink={
    layout=function(source)
      if type(source)~="string" or source:sub(1,#M.MAP)~=M.MAP then return nil end
      local id=source:sub(#M.MAP+1)
      layouts=layouts or {}
      if layouts[id]==nil then
        manifest=manifest or lua(NATIVE.."/manifest.lua") or {}
        local info=(manifest.layouts or {})[id]
        local blob=info and read(NATIVE.."/"..(info.file or ("layouts/"..id..".mid")))
        local decoded=blob and NativePack.decodeMidLayout(blob)
        layouts[id]=decoded and Layout.fromDecoded(decoded,id,M.PAIR..info.pair) or false
      end
      return layouts[id] or nil
    end,
  }
end

return M
