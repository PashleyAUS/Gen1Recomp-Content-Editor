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
  -- (always the Emerald import itself, also where the game's own art is
  -- otherwise read first)
  local function read(rel)
    local was=CacheFs._editorEmRaw
    CacheFs._editorEmRaw=true
    local ok,bytes=pcall(CacheFs.readAt,prefix..rel)
    CacheFs._editorEmRaw=was
    return ok and bytes or nil
  end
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
    local EM_ONLY_GFX={[41]=true,[70]=true,[71]=true,[73]=true} -- (207 is Rayquaza in both: the game's own)
    mod.hooks:wrap("editor.gen3.emlink.gfx",function(proceed,obj,...)
      local em=type(obj)=="table" and tonumber(obj.emGfx)
      if em then return EMGFX+em end
      -- the Battle Frontier's challenges: Emerald's people, Emerald's sprites
      local scoped=Space._editorEmScope
      if scoped and scoped.active and scoped.active() then
        local id=proceed(obj,...)
        if scoped.log and type(obj)=="table" then
          scoped.seen=scoped.seen or {}
          local key=tostring(Space.mapId)..":"..tostring(obj.localId)..":"..tostring(id)
          if not scoped.seen[key] then
            scoped.seen[key]=true
            scoped.log(("person %s on %s: sprite %s (Emerald's number %s)"):format(tostring(obj.localId),tostring(Space.mapId),tostring(id),tostring(obj.graphics or obj.graphicsId)))
          end
        end
        -- The game's own sprite where it has one under that number (so
        -- people look as they do everywhere else in this game); Emerald's
        -- only past the game's own count, and for the five numbers under
        -- which the two games keep different people.
        if type(id)=="number" and id>0 and id<EMGFX then
          local count=M._gameSprites and M._gameSprites()
          if not count or id>=count or EM_ONLY_GFX[id] then return EMGFX+id end
        end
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
      if (missing[n] or 0)>=3 then return nil end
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
      missing[n]=(missing[n] or 0)+1
      local scoped=Space._editorEmScope
      if scoped and scoped.log and missing[n]==3 then scoped.log("sprite "..tostring(n-EMGFX).." could not be read from the Emerald import: "..tostring(spr)) end
      return nil
    end
    -- How many sprites the game itself has (its own import's count). Past
    -- that, a number is Emerald's alone -- or one a mod gave to a sprite of
    -- its own, which is not who Emerald's scripts mean.
    local ownCount
    local function gameSprites()
      if ownCount==nil then
        ownCount=false
        pcall(function()
          local GV2=require("src.core.GameVersion")
          local bytes=CacheFs.readAt(GV2.cachePrefix(GV2.get()).."data/generated/gba/ow/manifest.lua")
          local chunk=bytes and load(bytes,"=ow","t",{})
          local t=chunk and chunk()
          ownCount=type(t)=="table" and tonumber(t.count) or false
        end)
      end
      return ownCount or nil
    end
    M._gameSprites=gameSprites
    mod.hooks:wrap("editor.gen3.emlink.sprite",function(proceed,gid,...)
      local n=tonumber(gid)
      -- the Battle Frontier's challenges: a sprite number the game does not
      -- have itself (the player in the other games' clothes, say) is
      -- Emerald's, even where a mod has added a sprite under that number
      local scoped=Space._editorEmScope
      if n and n<EMGFX and scoped and scoped.active and scoped.active() then
        local count=gameSprites()
        if count and n>=count and n<240 then
          if scoped.log and not (scoped.seenRaw or {})[n] then
            scoped.seenRaw=scoped.seenRaw or {}
            scoped.seenRaw[n]=true
            scoped.log("sprite "..n.." is past the game's own "..count..": Emerald's is drawn")
          end
          return OwSprites.get(EMGFX+n)
        end
      end
      if not (n and n>=EMGFX) then return proceed(gid,...) end
      -- An Emerald sprite: straight from the import, whatever state the
      -- game's own sprite list is in. (It is emptied and loaded again when
      -- the session's game changes, as at the Frontier's door; asking the
      -- game first then drew nothing, and the map fell back to its
      -- stand-in sprites -- a clipboard, an old man lying down.)
      return OwSprites._loaded[n] or fromImport(n)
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

  -- The island's name where the game shows it (arriving, the map): its own
  -- "BATTLE TOWER" place name reads "BATTLE FRONTIER".
  if rse and cfg.fly and next(cfg.fly) then
    local Mapsec=engine("src.ui.game3.rse.mapsec")
    if Mapsec and type(Mapsec.name)=="function" and not Mapsec._editorEmLink then
      Mapsec._editorEmLink=true
      local name=Mapsec.name
      Mapsec.name=function(...)
        local n=name(...)
        if type(n)=="string" and n:find("BATTLE TOWER",1,true) then
          local SpaceM=engine("src.core.game3.scripting.space")
          local scoped=SpaceM and SpaceM._editorEmScope
          if not (scoped and scoped.active and scoped.active()) then return (n:gsub("BATTLE TOWER","BATTLE FRONTIER")) end
        end
        return n
      end
    end
  end
  -- The ferry's menu (Emerald's Hoenn): the island is the Battle Frontier now,
  -- so the game's own "BATTLE TOWER" choice reads "BATTLE FRONTIER".
  if rse and cfg.fly and next(cfg.fly) then
    local Multi=engine("src.core.game3.scripting.multichoice")
    if Multi and type(Multi.resolve)=="function" then
      if not Multi._editorEmLink then
        Multi._editorEmLink=true
        local resolve=Multi.resolve
        Multi.resolve=function(...) return Runtime.call("editor.gen3.emlink.menu",resolve,...) end
      end
      mod.hooks:wrap("editor.gen3.emlink.menu",function(proceed,...)
        local labels,opts=proceed(...)
        local SpaceM=engine("src.core.game3.scripting.space")
        local scoped=SpaceM and SpaceM._editorEmScope
        if type(labels)~="table" or (scoped and scoped.active and scoped.active()) then return labels,opts end
        local out,changed={},false
        for i,label in ipairs(labels) do
          out[i]=label
          if type(label)=="string" and label:find("BATTLE TOWER",1,true) then
            out[i]=label:gsub("BATTLE TOWER","BATTLE FRONTIER");changed=true
          elseif type(label)=="table" and type(label.text)=="string" and label.text:find("BATTLE TOWER",1,true) then
            local copy={}
            for k,v in pairs(label) do copy[k]=v end
            copy.text=label.text:gsub("BATTLE TOWER","BATTLE FRONTIER")
            out[i]=copy;changed=true
          end
        end
        if not changed then return labels,opts end
        return out,opts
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
        -- kept in the mod's own storage (a mod may not write files itself)
        St.notes=St.notes or {}
        if lines<=600 then
          St.notes[#St.notes+1]=msg
          if St.game and mod.storage and mod.storage.write then
            pcall(mod.storage.write,mod.storage,St.game,"frontier-log",{lines=St.notes})
          end
        end
      end
      St.log=log
      local function session()
        local R=engine("src.core.game3.runtime")
        return R and R.getSession and R.getSession() or nil
      end
      -- Emerald is on, for the session being played (not at the title screen,
      -- nor for a save loaded since)
      -- (St.asHost: one of the game's own screens that must see the game as
      -- itself is running; for that long nothing here acts)
      local function inside() return St.on and St.session~=nil and session()==St.session end
      local function active() return inside() and not St.asHost end
      St.active=active
      St.inside=inside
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
        -- The game's own menus ask for the game's own text by name; a name
        -- Emerald does not have is answered from the game's own text.
        if getmetatable(text)==nil then
          setmetatable(text,{__index=function(_,k)
            local hb=St.host and St.host.bundle
            local ht=type(hb)=="table" and hb~=b and hb.text
            if type(ht)=="table" then return ht[k] end
            return nil
          end})
        end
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
          -- screens that load their art once, from whichever game was on
          -- then (the battle screen's backgrounds and boxes): load again
          local BattleChrome=engine("src.ui.game3.battle_chrome")
          if BattleChrome and type(BattleChrome.install)=="function" then
            local okB,whyB=pcall(BattleChrome.install,nil)
            if not okB then log("battle screen art: "..tostring(whyB)) end
          end
          -- Every menu keeps the art it last loaded. Left alone, the bag,
          -- party, summary, shop and message boxes would draw one game's
          -- pictures laid out by the other game's rules, on the way in and
          -- on the way out. Only screens already loaded are touched.
          local Dataset=engine("src.core.game3.dataset")
          local function art(what,name,fn)
            -- (a mod has no package table to look in: ask for the module)
            local m=engine(name)
            if type(m)~="table" then return end
            local okA,whyA=pcall(fn,m)
            if not okA then log(what..": "..tostring(whyA)) end
          end
          local function reinstall(m) if type(m.install)=="function" then m.install(Dataset and Dataset.cache and Dataset.cache() or nil) end end
          -- (The bag, party, summary, shop and Pokedex art and the Pokemon
          -- data are the game's own on both sides of the door, so they are
          -- left as they are. Loading the Pokemon data again here dropped
          -- what a mod had added to it -- its own Pokemon -- for as long as
          -- the reload took to put it back, and a party holding one could
          -- then stop the map from loading.)
          art("battle intro art","src.ui.game3.battle_transition_chrome",reinstall)
          -- (message boxes and fonts follow the session's game by themselves)
          art("scene art","src.ui.game3.rse.scene_kit",function(m) if m.resetCaches then m.resetCaches() end end)
          art("scene art","src.ui.game3.rse.gc_kit",function(m) if m.resetCaches then m.resetCaches() end end)
          -- Trainers: the list (which picture and class name a Frontier
          -- trainer's class has) and the pictures are kept once loaded, by
          -- number, and the two games number them differently.
          art("trainer list","src.core.game3.scripting.trainers",function(m) m._pack=nil end)
          art("trainer pictures","src.core.game3.trainer_pic",function(m) if m.install then m.install(nil) end end)
          -- The Frontier Pass is handed over in the Reception Gate, which a
          -- player who flies in never walks through: entering any other
          -- building of the Frontier without it, it is theirs (the scene in
          -- the gate still plays on a first visit there).
          if want and not tostring(mapId):find("RECEPTION_GATE",1,true) then
            pcall(function()
              local id=Flags.forVersion(EM).IDS.FLAG_SYS_FRONTIER_PASS
              local sNow=session()
              if id and sNow and type(sNow.flags)=="table" and not (sNow.flags[id] or sNow.flags[tostring(id)]) then
                sNow.flags[tostring(id)]=true
                log("the Frontier Pass was handed over on entering "..tostring(mapId))
              end
            end)
          end
          if St.audio then
            local okA,whyA=pcall(St.audio,want and true or false)
            if not okA then log("sound pack: "..tostring(whyA)) end
          end
          if want and St.pureWrap then
            local okW,whyW=pcall(St.pureWrap)
            if not okW then log("Emerald's own screens: "..tostring(whyW)) end
          end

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
        St.game=St.game or (select(1,...))
        -- (nothing here may stop a map from loading)
        local okW,whyW=pcall(switch,mod2,mapId)
        if not okW then log("the switch at "..tostring(mapId).." stopped: "..tostring(whyW)) end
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
          -- While this file reads the Emerald import itself, the running
          -- game's folder is named as the game's own. The editor's own
          -- art (a mod's added sprites, numbered after the game's) answers
          -- any read under the running game's folder by its number: with
          -- Emerald's folder named, a mod's sprite 219 answered for
          -- Emerald's 219, and Scott was drawn as the mod's Deoxys.
          if id==nil then
            local C=engine("src.import.CacheFs")
            if C and C._editorEmRaw then return cachePrefix(GV.get()) end
          end
          if id==nil and St.active and St.active() then return cachePrefix(EM) end
          return cachePrefix(id,...)
        end
      end
      -- (the screens' own art -- message boxes, the prompt arrow, fonts -- is
      -- read through CacheFs with a prefix of its own, and is loaded again
      -- for Emerald's look when the session reads as Emerald)
      local CacheFs=require("src.import.CacheFs")
      if not CacheFs._editorEmScope and type(CacheFs.read)=="function" and type(CacheFs.readAt)=="function" then
        CacheFs._editorEmScope=true
        local cread,cexists=CacheFs.read,CacheFs.exists
        local function emerald(rel)
          if type(rel)~="string" or not (St.active and St.active()) then return nil end
          -- only the game's own prefix is swapped (not a read that names its folder itself)
          local own=GV.cachePrefix(GV.get())
          if CacheFs.prefix~=own then return nil end
          return GV.cachePrefix(EM)..rel
        end
        CacheFs.read=function(rel,...)
          local at=emerald(rel)
          if at then return CacheFs.readAt(at) end
          return cread(rel,...)
        end
        if type(cexists)=="function" and type(CacheFs.existsAt)=="function" then
          CacheFs.exists=function(rel,...)
            local at=emerald(rel)
            if at then return CacheFs.existsAt(at) end
            return cexists(rel,...)
          end
        end
      end
      -- Menus stay the game's own. While Emerald is on, the profile handed
      -- out is Emerald's with the game's own menus, fonts, frames and bag in
      -- it; Emerald's are kept only where the game has none (Frontier Pass,
      -- Factory, Pyramid bag, Dome tree...) or where more is needed (the
      -- start menu's Frontier entries, the battle screen's layout). The art
      -- those menus read comes from the game's own import in the same way.
      local OWN_ART={chrome=true,rs=true,rse=true,naming=true,items=true,pokemon=true,ow=true}
      -- Emerald's moving Pokemon pictures: the game has none, and its own
      -- still pictures are the ones to show
      local NOT_HERE={["pokemon/front_anims.lua"]=true,["pokemon/back_anims.lua"]=true}
      local NOT_HERE_DIR={front_anim=true,front_anim_shiny=true,front_still=true,front_still_shiny=true}
      -- The battle screen's art list: the game's own, plus what only Emerald
      -- has (the Frontier's backgrounds). Written out again as one list.
      local function listed(v,ind)
        local t=type(v)
        if t=="number" or t=="boolean" then return tostring(v) end
        if t=="string" then return string.format("%q",v) end
        if t~="table" then return "nil" end
        local out={}
        for k,x in pairs(v) do
          local key=type(k)=="number" and "["..tostring(k).."]" or "["..string.format("%q",tostring(k)).."]"
          out[#out+1]=key.."="..listed(x)
        end
        return "{"..table.concat(out,",").."}"
      end
      local battleLists={}
      local function battleManifest(hostSrc,emSrc,which)
        local battleList=battleLists[which]
        if battleList and battleList.h==hostSrc and battleList.e==emSrc then return battleList.out end
        local function tbl(src)
          local f=src and load(src,"=battle","t",{})
          if not f then return nil end
          local okT,t=pcall(f)
          return okT and type(t)=="table" and t or nil
        end
        local H,E=tbl(hostSrc),tbl(emSrc)
        local out=hostSrc
        if H and E then
          for k,v in pairs(E) do
            if H[k]==nil then H[k]=v
            elseif type(v)=="table" and type(H[k])=="table" then
              for kk,vv in pairs(v) do if H[k][kk]==nil then H[k][kk]=vv end end
            end
          end
          out="return "..listed(H)
        end
        battleLists[which]={h=hostSrc,e=emSrc,out=out}
        return out
      end
      if not CacheFs._editorEmOwnArt and type(CacheFs.readAt)=="function" and type(CacheFs.existsAt)=="function" then
        CacheFs._editorEmOwnArt=true
        local readAt,existsAt=CacheFs.readAt,CacheFs.existsAt
        local ROOT="data/generated/gba/"
        local function own(path)
          if type(path)~="string" or St.pure or CacheFs._editorEmRaw or not (St.active and St.active()) then return nil end
          local em=GV.cachePrefix(EM)..ROOT
          if path:sub(1,#em)~=em then return nil end
          local rest=path:sub(#em+1)
          local dir=rest:match("^([^/]+)/")
          if not OWN_ART[dir] then return nil end
          if NOT_HERE[rest] or (dir=="pokemon" and NOT_HERE_DIR[rest:match("^pokemon/([^/]+)/") or ""]) then return false end
          -- the battle intro (the screen wipe before a battle) is numbered
          -- and drawn Emerald's way by Emerald's battles: all Emerald's
          if rest:sub(1,26)=="pokemon/battle_transition/" then return nil end
          local at=GV.cachePrefix(GV.get())..ROOT..rest
          if at~=path and existsAt(at) then return at,rest end
          return nil
        end
        CacheFs.readAt=function(path,...)
          local at,rest=own(path)
          if at==false then return nil end
          -- (the battle screen's and the battle intro's art lists)
          if at and rest=="pokemon/battle/manifest.lua" then
            local h,e=readAt(at,...),readAt(path,...)
            if type(h)=="string" and type(e)=="string" then
              local okB,out=pcall(battleManifest,h,e,rest)
              if okB and type(out)=="string" then return out end
              log("battle art list: "..tostring(out))
            end
            return h
          end
          return readAt(at or path,...)
        end
        CacheFs.existsAt=function(path,...)
          local at=own(path)
          if at==false then return false end
          return existsAt(at or path,...)
        end
        -- The player's own pictures stay this game's: Emerald keeps a copy
        -- of the Ruby / Sapphire player (front 91 / 92, back 4 / 5) beside
        -- its own (front 71 / 72, back 0 / 1).
        local Pic=engine("src.core.game3.trainer_pic")
        if Pic and not Pic._editorEmScope then
          Pic._editorEmScope=true
          local FRONT,BACK={[71]=91,[72]=92},{[0]=4,[1]=5}
          local function on() return St.active and St.active() end
          for _,name in ipairs({"back","backAnims","backIdleFrame"}) do
            local fn=Pic[name]
            if type(fn)=="function" then
              Pic[name]=function(gender,...)
                if on() then gender=BACK[tonumber(gender) or -1] or gender end
                return fn(gender,...)
              end
            end
          end
          local front=Pic.front
          if type(front)=="function" then
            Pic.front=function(id,...)
              if on() and type(id)~="string" then id=FRONT[tonumber(id) or -1] or id end
              return front(id,...)
            end
          end
        end
      end
      local Profile=engine("src.core.game3.profile")
      if Profile and type(Profile.of)=="function" and not Profile._editorEmScope then
        Profile._editorEmScope=true
        local of=Profile.of
        local BATTLE={startMenu=true}
        local mixed
        local function mix(em)
          local okH,host=pcall(of,GV.get())
          if not okH or type(host)~="table" or host==em or type(host.ui)~="table" or type(em.ui)~="table" then return em end
          local ui={}
          for k,v in pairs(em.ui) do ui[k]=v end
          ui.skins,ui.party,ui.trainerCard,ui.saveMenu=nil,nil,nil,nil
          for k,v in pairs(host.ui) do if not BATTLE[k] then ui[k]=v end end
          local screens={}
          for k,v in pairs(type(em.ui.screens)=="table" and em.ui.screens or {}) do screens[k]=v end
          for k,v in pairs(type(host.ui.screens)=="table" and host.ui.screens or {}) do screens[k]=v end
          ui.screens=screens
          local row=setmetatable({ui=ui,font=host.font,bag=host.bag,optionsBlock=host.optionsBlock},{__index=em})
          -- the same, as one of Emerald's own screens sees it: which menu
          -- opens stays the game's own, the letters and frames are Emerald's
          local uiE={}
          for k,v in pairs(ui) do uiE[k]=v end
          uiE.fonts,uiE.frames=em.ui.fonts,em.ui.frames
          local rowE=setmetatable({ui=uiE,font=em.font,bag=host.bag,optionsBlock=host.optionsBlock},{__index=em})
          return row,rowE
        end
        -- Emerald's own screens (the ones the game has none of) keep
        -- Emerald's fonts, frames and art: while one of them is running,
        -- everything is Emerald's. The fonts and frames each view has loaded
        -- are set aside and brought back, so nothing is loaded twice.
        local banks={}
        local function bank(name,mode)
          local m=engine(name)
          if type(m)~="table" then return end
          local b=banks[name]
          if not b then b={cur="own",saved={}};banks[name]=b end
          if b.cur==mode then return end
          local now={}
          for k,v in pairs(m) do
            if type(k)=="string" and k:sub(1,1)=="_" and type(v)~="function" then now[k]=v end
          end
          -- (the font's colours are kept in tables of its own)
          local extra
          if type(m.STDPAL)=="table" and type(m.COLOR)=="table" then
            extra={pal={},col={},ids={}}
            for i,c in pairs(m.STDPAL) do if type(c)=="table" then extra.pal[i]={c[1],c[2],c[3],c[4]} end end
            for name,c in pairs(m.COLOR) do if type(c)=="table" then extra.col[name]={c.fg,c.shadow,c.bg} end end
            for k,v in pairs(type(m.COLOR_IDS)=="table" and m.COLOR_IDS or {}) do extra.ids[k]=v end
          end
          b.saved[b.cur]={fields=now,extra=extra}
          local back=b.saved[mode]
          if back then
            for k in pairs(now) do m[k]=nil end
            for k,v in pairs(back.fields) do m[k]=v end
            local e=back.extra
            if e then
              for i,c in pairs(e.pal) do
                local to=m.STDPAL[i]
                if type(to)=="table" then to[1],to[2],to[3],to[4]=c[1],c[2],c[3],c[4] end
              end
              for name,c in pairs(e.col) do
                local to=m.COLOR[name]
                if type(to)=="table" then to.fg,to.shadow,to.bg=c[1],c[2],c[3] end
              end
              if type(m.COLOR_IDS)=="table" then
                for k in pairs(m.COLOR_IDS) do m.COLOR_IDS[k]=nil end
                for k,v in pairs(e.ids) do m.COLOR_IDS[k]=v end
              end
            end
          else
            if type(m.invalidate)=="function" then pcall(m.invalidate) end
            m._syncVersion,m._spec,m._specKey,m._frames,m._rev,m._widths=nil,nil,nil,nil,nil,nil
          end
          b.cur=mode
        end
        -- Emerald's own screens also read their art by its bare path, which
        -- the game answers from the running game's import: Emerald's import
        -- is put in front for as long as one of them runs, and taken off
        -- again for everything else.
        local function mount(on)
          if (St.mounted or false)==on then return end
          St.mounted=on
          if type(CacheFs.mountVersion)~="function" or type(CacheFs.unmountVersion)~="function" then return end
          local okM,whyM=pcall(on and CacheFs.mountVersion or CacheFs.unmountVersion,EM)
          if not okM and not St.mountLogged then
            St.mountLogged=true
            log("Emerald's import could not be "..(on and "put in front: " or "taken off: ")..tostring(whyM))
          end
        end
        local function view(mode)
          mount(mode=="pure")
          bank("src.ui.game3.frlg_font",mode)
          bank("src.ui.game3.chrome",mode)
        end
        -- A list the scene kit looked for while Emerald's import was not in
        -- front is remembered as missing: answer those from the import.
        local Kit=engine("src.ui.game3.rse.scene_kit")
        if Kit and type(Kit.loadLua)=="function" and not Kit._editorEmScope then
          Kit._editorEmScope=true
          local loadLua,kept=Kit.loadLua,{}
          Kit.loadLua=function(path,...)
            local t=loadLua(path,...)
            if t==nil and type(path)=="string" and St.active and St.active() then
              if kept[path]==nil then kept[path]=lua(path) or false end
              return kept[path] or nil
            end
            return t
          end
        end
        -- Three ways a screen can see the game while Emerald is on:
        --   own   the game's own menus on Emerald's rules (the usual)
        --   pure  one of Emerald's own screens: all Emerald's
        --   host  a screen of the game's own that only works on the game
        --         itself (its Trainer Card checks which game it is): for
        --         that long the session, its flags, its text are the
        --         game's own, exactly as outside the Frontier
        local held
        local function setMode(mode)
          local cur=St.mode or "own"
          if cur==mode then return end
          local sess=St.session
          if cur=="host" and held and sess then
            sess.version,sess.flags,sess.vars=held.version,held.flags,held.vars
            Space.bundle=held.bundle
            Space.getStore=held.getStore
            held=nil
          end
          if mode=="host" and sess and St.host then
            held={version=sess.version,flags=sess.flags,vars=sess.vars,bundle=Space.bundle,getStore=Space.getStore}
            local host=St.host
            sess.version,sess.flags,sess.vars=host.version,host.flags,host.vars
            if host.bundle then Space.bundle=host.bundle end
            local view2={flags=host.flags,vars=host.vars}
            Space.getStore=function() return view2 end
          end
          St.mode=mode
          St.pure=(mode=="pure")
          St.asHost=(mode=="host")
          pcall(view,mode)
        end
        local faults={}
        local function done(was,ok,...)
          pcall(setMode,was)
          if not ok then
            local why=tostring((...))
            if not faults[why] then
              faults[why]=true
              log("a screen stopped: "..why)
            end
            error((...),0)
          end
          return ...
        end
        local function as(want,fn)
          if want==true then want="pure" elseif want==false then want="own" end
          return function(...)
            local was=St.mode or "own"
            if not inside() then return fn(...) end
            -- (also when nothing changes: a screen that stops is noted)
            if was~=want then pcall(setMode,want) end
            return done(was,pcall(fn,...))
          end
        end
        local function pure(fn) return as(true,fn) end
        local function wrapAll(m,want,deep)
          local fns={}
          for k,v in pairs(m) do
            if type(v)=="function" then fns[k]=v
            elseif deep and type(v)=="table" and type(k)=="string" and k:sub(1,1)~="_" and getmetatable(v)==nil then
              local any=false
              for _,x in pairs(v) do if type(x)=="function" then any=true break end end
              if any then wrapAll(v,want,false) end
            end
          end
          for k,v in pairs(fns) do m[k]=as(want,v) end
        end
        local wrapped={}
        St.pureWrapOne=function(m,k) m[k]=pure(m[k]) end
        St.asOwn=function(fn) return as(false,fn) end
        St.pureWrap=function()
          local okH,host=pcall(of,GV.get())
          local okE,em=pcall(of,EM)
          if not (okH and okE and type(em)=="table" and type(em.ui)=="table") then return end
          local hostScreens=type(host)=="table" and type(host.ui)=="table" and host.ui.screens or {}
          local names={"src.ui.game3.rse.frontier_records"}
          for k,path in pairs(em.ui.screens or {}) do
            if hostScreens[k]==nil and type(path)=="string" then names[#names+1]=path end
          end
          for _,name in ipairs(names) do
            if not wrapped[name] then
              wrapped[name]=true
              local m=engine(name)
              if type(m)=="table" then wrapAll(m,true,true)
              else log("Emerald's own screen "..name.." did not load") end
            end
          end
          -- the game's own menus stay the game's own when one of Emerald's
          -- screens opens them (the Factory's SUMMARY)
          local own={}
          local Screens=engine("src.ui.game3.screens")
          for _,path in pairs(Screens and type(Screens.DEFAULT)=="table" and Screens.DEFAULT or {}) do own[#own+1]=path end
          for _,path in pairs(hostScreens) do own[#own+1]=path end
          for _,path in pairs(type(host)=="table" and type(host.ui)=="table" and type(host.ui.skins)=="table" and host.ui.skins or {}) do own[#own+1]=path end
          -- its Trainer Card works only on the game itself
          local card=hostScreens.trainer_card
          if type(card)=="string" and not wrapped[card] then
            wrapped[card]=true
            local m=engine(card)
            if type(m)=="table" then wrapAll(m,"host",false) end
          end
          for _,name in ipairs(own) do
            if type(name)=="string" and not wrapped[name] then
              wrapped[name]=true
              local m=engine(name)
              if type(m)=="table" then wrapAll(m,false,false) end
            end
          end
        end
        Profile.of=function(id,...)
          local row=of(id,...)
          if id==EM and type(row)=="table" and St.active and St.active() then
            if not mixed or mixed.base~=row then
              local okM,m,mE=pcall(mix,row)
              mixed={base=row,row=okM and m or row,rowE=okM and mE or row}
              if not okM then log("menus: "..tostring(m)) end
            end
            return St.pure and mixed.rowE or mixed.row
          end
          return row
        end
      end
      -- Pokemon a mod has added, in the Frontier. Emerald's facilities do not
      -- pick a species: they pick one of 882 ready-made sets (moves, item,
      -- nature, effort), and each trainer and each Factory round draws from
      -- the sets of a certain strength. So each added Pokemon gets one set
      -- made for it, and is offered wherever Pokemon of about its base stats
      -- are:
      --   * a trainer whose list has such Pokemon gets it in the list;
      --   * a Factory round whose range has such Pokemon may hand it out,
      --     as often as if it were one more set in that range.
      -- The sets are numbered below zero (-1, -2...) so Emerald's own
      -- numbers, which saves and rules refer to, do not move; a set as
      -- strong as Emerald's top tier (legendaries) is numbered past the end
      -- instead, which is what keeps that tier out of Level 50.
      local FD=engine("src.core.game3.rse.frontier.trainers")
      local Factory=engine("src.core.game3.rse.frontier.factory")
      local Mon=engine("src.core.game3.pokemon")
      if cfg.modMons~=false and FD and Mon and type(FD.pack)=="function" and not FD._editorEmMods then
        FD._editorEmMods=true
        local STATS={"hp","atk","def","spe","spa","spd"}
        local function total(sp)
          local okS,st=pcall(Mon.stats,sp)
          if not okS or type(st)~="table" then return nil end
          local n=0
          for _,k in ipairs(STATS) do n=n+(tonumber(st[k]) or 0) end
          return n>0 and n or nil,st
        end
        -- one set for an added Pokemon
        local function setFor(sp,nth,items)
          local bst,st=total(sp)
          if not bst then return nil end
          local okT,types=pcall(Mon.types,sp)
          types=okT and type(types)=="table" and types or {}
          local okL,learn=pcall(Mon.learnset,sp)
          if not okL or type(learn)~="table" then return nil end
          local physical=(tonumber(st.atk) or 0)>=(tonumber(st.spa) or 0)
          local seen,hits,other={},{},{}
          for _,row in ipairs(learn) do
            local id=type(row)=="table" and tonumber(row[2] or row.move) or tonumber(row)
            if id and id>0 and not seen[id] then
              seen[id]=true
              local okB,mv=pcall(Mon.battleMove,id)
              if okB and type(mv)=="table" then
                local power=tonumber(mv.power) or 0
                if power>1 then
                  local score=power*((tonumber(mv.accuracy) or 100)>0 and (tonumber(mv.accuracy) or 100) or 100)/100
                  if mv.type==types[1] or mv.type==types[2] then score=score*1.5 end
                  -- (types 0-8 strike with Attack, the rest with Sp. Atk)
                  if ((tonumber(mv.type) or 0)<9)==physical then score=score*1.2 end
                  hits[#hits+1]={id=id,score=score,type=mv.type}
                else
                  other[#other+1]=id
                end
              end
            end
          end
          table.sort(hits,function(a,b) if a.score~=b.score then return a.score>b.score end return a.id<b.id end)
          local moves,byType={},{}
          -- the three best hits of different types, then the last move
          -- learned that does no damage, then whatever hits are left
          for _,h in ipairs(hits) do
            if #moves<3 and not byType[h.type] then byType[h.type]=true;h.used=true;moves[#moves+1]=h.id end
          end
          if #other>0 then moves[#moves+1]=other[#other] end
          for _,h in ipairs(hits) do if #moves<4 and not h.used then moves[#moves+1]=h.id end end
          for i=#other-1,1,-1 do if #moves<4 then moves[#moves+1]=other[i] end end
          if #moves==0 then return nil end
          for i=#moves+1,4 do moves[i]=0 end
          -- effort in its better attacking stat and in HP or Speed
          local spread=(physical and 2 or 16)+(((tonumber(st.spe) or 0)>=(tonumber(st.hp) or 0)) and 8 or 1)
          -- natures: Adamant 3 / Modest 15 (the other attacking stat is let go)
          local count=#items
          return {species=sp,moves=moves,nature=physical and 3 or 15,evSpread=spread,
            itemTableId=count>1 and (1+(nth*7)%(count-1)) or 0,_editorEmMod=true},bst
        end
        local fpack=FD.pack
        local added,builtFor
        local function build()
          local okP,pack=pcall(fpack,"mons")
          if not (okP and type(pack)=="table" and type(pack.mons)=="table") then return nil end
          -- (once for each time the game loads the lists)
          if builtFor==pack.mons then return added or nil end
          builtFor,added=pack.mons,false
          local okH,held=pcall(fpack,"held_items")
          local mons=pack.mons
          local own=tonumber(pack.count) or 882
          -- a set number a save remembers but this build no longer has (a
          -- Pokemon taken out of the mod) reads as Emerald's first set
          if getmetatable(mons)==nil then
            setmetatable(mons,{__index=function(t,k)
              if type(k)=="number" and (k<0 or k>=own) then return rawget(t,0) end
              return nil
            end})
          end
          local hostRow=Profile and select(2,pcall(Profile.of,GV.get()))
          local last=type(hostRow)=="table" and type(hostRow.species)=="table" and tonumber(hostRow.species.num) or 412
          if not Mon._stats and Mon.install then pcall(Mon.install,Mon._cache) end
          local ids={}
          for sp in pairs(type(Mon._stats)=="table" and Mon._stats or {}) do
            if type(sp)=="number" and sp>last then ids[#ids+1]=sp end
          end
          table.sort(ids)
          if #ids==0 then return nil end
          -- how strong each of Emerald's sets is
          local strength,top={},nil
          for id=0,own-1 do
            local row=mons[id]
            strength[id]=row and total(row.species) or nil
            if id>(FD.FRONTIER_MONS_HIGH_TIER or 849) and strength[id] and (not top or strength[id]<top) then top=strength[id] end
          end
          local list,low,high={},0,own-1
          for n,sp in ipairs(ids) do
            local okS,row,bst=pcall(setFor,sp,n,okH and type(held)=="table" and type(held.items)=="table" and held.items or {})
            if okS and row then
              local id
              if top and bst>=top then high=high+1;id=high else low=low-1;id=low end
              -- Emerald's sets of about the same strength
              local near,margin={},15
              while margin<=120 and not next(near) do
                for oid=0,own-1 do
                  if strength[oid] and math.abs(strength[oid]-bst)<=margin then near[oid]=true end
                end
                margin=margin*2
              end
              mons[id]=row
              list[#list+1]={id=id,species=sp,bst=bst,near=near}
            elseif not okS then
              log("added Pokemon "..tostring(sp)..": "..tostring(row))
            end
          end
          if #list==0 then return nil end
          local okT,tpack=pcall(fpack,"trainers")
          local given=0
          local turn
          if okT and type(tpack)=="table" and type(tpack.trainers)=="table" then
            for _,tr in pairs(tpack.trainers) do
              local set=type(tr)=="table" and tr.monSet
              if type(set)=="table" then
                local has={}
                for _,mid in ipairs(set) do has[mid]=true end
                local mine={}
                for _,m in ipairs(list) do
                  if not has[m.id] then
                    for oid in pairs(m.near) do
                      if has[oid] then mine[#mine+1]=m.id;has[m.id]=true;given=given+1 break end
                    end
                  end
                end
                -- A trainer picks from the list at random, so one more
                -- entry among sixty would hardly ever come up: the added
                -- ones are entered often enough to be about one pick in six.
                -- A mod with hundreds of Pokemon would swamp the list the
                -- other way: then each trainer takes only as many of them as
                -- keeps it at one in six, a different stretch for each
                -- trainer so that all of them turn up somewhere.
                if #mine>0 then
                  local room=math.max(1,math.floor(#set/5+0.5))
                  if #mine>room then
                    turn=(turn or 0)+1
                    local from=(turn*room)%#mine
                    for k=1,room do set[#set+1]=mine[(from+k-1)%#mine+1] end
                  else
                    local times=math.max(1,math.floor(room/#mine+0.5))
                    for _=1,times do
                      for _,mid in ipairs(mine) do set[#set+1]=mid end
                    end
                  end
                end
              end
            end
          end
          added=list
          list.strength=strength
          St.addedMons=list
          log(#list.." added Pokemon have a Battle Frontier set ("..given.." places in trainers' lists)")
          return list
        end
        FD.pack=function(name,...)
          if (name=="mons" or name=="trainers") and St.active and St.active() then
            local okB,why=pcall(build)
            if not okB then log("added Pokemon: "..tostring(why)) end
          end
          return fpack(name,...)
        end
        if Factory and type(Factory.monId)=="function" and type(Factory.manifest)=="function" then
          local monId=Factory.monId
          Factory.monId=function(lvlMode,challengeNum,useBetterRange,...)
            local id=monId(lvlMode,challengeNum,useBetterRange,...)
            if not (St.active and St.active()) then return id end
            local okA,list=pcall(build)
            if not okA or type(list)~="table" then return id end
            local okR,ranges=pcall(function() return Factory.manifest().rentalRanges end)
            if not okR or type(ranges)~="table" then return id end
            local adder=(lvlMode==(FD.LVL and FD.LVL.L50 or 0)) and 0 or 8
            local row=challengeNum<7 and ranges[adder+challengeNum+(useBetterRange and 1 or 0)+1] or ranges[adder+7+1]
            if type(row)~="table" then return id end
            -- which rounds each added Pokemon belongs to: those whose range
            -- has Pokemon of its strength; one that fits no round of a level
            -- mode (weaker than anything the Factory rents out, say) goes to
            -- the round nearest to it, so every added Pokemon can be rented
            if list.rows==nil or list.rowsFor~=ranges then
              list.rows,list.rowsFor={},ranges
              local avg={}
              for r,rg in ipairs(ranges) do
                local sum,n=0,0
                for oid=rg[1],rg[2] do
                  local v=list.strength and list.strength[oid]
                  if v then sum,n=sum+v,n+1 end
                end
                avg[r]=n>0 and sum/n or nil
              end
              for _,m in ipairs(list) do
                for group=0,8,8 do
                  local any=false
                  for r=group+1,group+8 do
                    local rg=ranges[r]
                    if rg then
                      for oid in pairs(m.near) do
                        if oid>=rg[1] and oid<=rg[2] then
                          list.rows[r]=list.rows[r] or {}
                          table.insert(list.rows[r],m.id);any=true
                          break
                        end
                      end
                    end
                  end
                  if not any then
                    local best,bestGap
                    for r=group+1,group+8 do
                      if avg[r] then
                        local gap=math.abs(avg[r]-m.bst)
                        if not bestGap or gap<bestGap then best,bestGap=r,gap end
                      end
                    end
                    if best then
                      list.rows[best]=list.rows[best] or {}
                      table.insert(list.rows[best],m.id)
                    end
                  end
                end
              end
            end
            local index=challengeNum<7 and (adder+challengeNum+(useBetterRange and 1 or 0)+1) or (adder+7+1)
            local fit=list.rows[index]
            if not fit or #fit==0 then return id end
            local Rng=engine("src.core.game3.rng")
            if not (Rng and type(Rng.Random)=="function") then return id end
            -- about one pick in six is an added Pokemon, however many there are
            local size=row[2]-row[1]+1
            local weight=math.max(1,math.floor(size/5+0.5))
            local roll=Rng.Random()%(size+weight)
            if roll<size then return id end
            return fit[(roll-size)%#fit+1]
          end
        end
        -- The game's own Battle Tower (Ruby / Sapphire's, behind the tower
        -- door or with the Frontier off) builds a trainer's three Pokemon
        -- from a stretch of its own list, by how far the challenge is. Each
        -- of the three is, about one time in six, an added Pokemon of about
        -- the strength of that stretch instead.
        local Tower=engine("src.core.game3.rse.battle_tower_rs")
        if Tower and type(Tower.fillParty)=="function" and type(Tower.state)=="function" and not Tower._editorEmMods then
          Tower._editorEmMods=true
          local fill=Tower.fillParty
          local towerSets
          local function addedForTower()
            if towerSets~=nil then return towerSets or nil end
            towerSets=false
            local hostRow=Profile and select(2,pcall(Profile.of,GV.get()))
            local last=type(hostRow)=="table" and type(hostRow.species)=="table" and tonumber(hostRow.species.num) or 412
            if not Mon._stats and Mon.install then pcall(Mon.install,Mon._cache) end
            local ids={}
            for sp in pairs(type(Mon._stats)=="table" and Mon._stats or {}) do
              if type(sp)=="number" and sp>last then ids[#ids+1]=sp end
            end
            table.sort(ids)
            local list={}
            for n,sp in ipairs(ids) do
              local okS,row,bst=pcall(setFor,sp,n,{})
              if okS and row then row.bst=bst;row.nth=n;list[#list+1]=row end
            end
            if #list>0 then towerSets=list end
            return towerSets or nil
          end
          local function mixIn(sess,override,party)
              local scoped=St.inside and St.inside()
              if scoped or type(party)~="table" then return end
              local b,i=Tower.state(sess)
              local id=math.floor(tonumber(override or b.battleTowerTrainerId) or 0)
              if id>=100 then return end
              local list=addedForTower()
              if not list then return end
              local Rng=engine("src.core.game3.rng")
              local data=Tower.pack()
              local mons=i==1 and data.mons50 or data.mons100
              if not (Rng and type(mons)=="table") then return end
              local offsets,ivs={0,30,60,90,120,150,180,200},{6,9,12,15,18,21,31,31}
              local tier=id<20 and 1 or math.min(8,math.floor(id/10))
              local pool=id>=80 and 100 or 60
              local sum,count=0,0
              for index=offsets[tier],offsets[tier]+pool-1 do
                local v=mons[index] and total(mons[index].species)
                if v then sum,count=sum+v,count+1 end
              end
              if count==0 then return end
              local avg=sum/count
              local fit={}
              for _,row in ipairs(list) do if math.abs(row.bst-avg)<=60 then fit[#fit+1]=row end end
              if #fit==0 then return end
              for slot=1,#party do
                if Rng.Random()%6==0 then
                  local row=fit[Rng.Random()%#fit+1]
                  local taken=false
                  for k,mon in ipairs(party) do if k~=slot and mon.species==row.species then taken=true end end
                  if not taken then
                    local old=party[slot]
                    local Link=engine("src.core.game3.link.rs")
                    local mon=FD.createMon(row.species,i==1 and 50 or 100,ivs[tier],Rng.Random32(),
                      Link and Link.trainerId and Link.trainerId(sess) or 0,{otName=sess.name or sess.playerName,otGender=sess.gender})
                    local n2=0
                    for k=0,5 do if bit.band(row.evSpread,2^k)~=0 then n2=n2+1 end end
                    local ev={}
                    for k=0,5 do ev[k+1]=n2>0 and bit.band(row.evSpread,2^k)~=0 and math.floor(510/n2)%256 or 0 end
                    FD.setEvs(mon,ev);FD.setMoves(mon,row.moves)
                    -- (it carries what the Pokemon it stands in for carried)
                    FD.setHeldItem(mon,tonumber(old and old.heldItem) or 0)
                    mon.friendship,mon.happiness=255,255
                    party[slot]=mon
                  end
                end
              end
          end
          St.towerMix=mixIn
          Tower.fillParty=function(sess,override,...)
            local party=fill(sess,override,...)
            local okT,why=pcall(mixIn,sess,override,party)
            if not okT then log("added Pokemon in the game's own Battle Tower: "..tostring(why)) end
            return party
          end
        end
      end
      -- The Frontier's battle backgrounds, whenever they are asked for. The
      -- battle screen's art list is the game's own with Emerald's extra
      -- entries added as it is read (above); but the screen keeps a list it
      -- has already loaded, and on some set-ups it was loaded before the
      -- door (a mod with art of its own reloads the game's art lists when
      -- it starts). So a background the list does not have is looked up in
      -- Emerald's list there and then, instead of stopping the game.
      do
        local BC=engine("src.ui.game3.battle_chrome")
        if BC and type(BC.entry)=="function" and not BC._editorEmScope then
          BC._editorEmScope=true
          local entry=BC.entry
          local emList
          local function fill()
            if emList==nil then emList=lua("data/generated/gba/pokemon/battle/manifest.lua") or false end
            if not emList then return false end
            if type(BC._manifest)~="table" then
              if type(BC.install)=="function" then pcall(BC.install,nil) end
              if type(BC._manifest)~="table" then BC._manifest={} end
            end
            local added=false
            for k,v in pairs(emList) do
              local mine=BC._manifest[k]
              if mine==nil then BC._manifest[k]=v;added=true
              elseif type(v)=="table" and type(mine)=="table" then
                for kk,vv in pairs(v) do if mine[kk]==nil then mine[kk]=vv;added=true end end
              end
            end
            return added
          end
          -- (the battle intro's art list the same way: all Emerald's inside;
          -- one loaded before the door is loaded again when it is asked for)
          local BT=engine("src.ui.game3.battle_transition_chrome")
          if BT and type(BT.manifest)=="function" and type(BT.install)=="function" then
            local manifest=BT.manifest
            BT.manifest=function(...)
              if St.active and St.active() then
                local m=BT._manifest
                if type(m)~="table" or (type(m.assets)=="table" and m.assets.frontier_squares_filled==nil) then
                  -- (once for each list: Emerald's own always has the entry)
                  local seen=BT._editorEmSeen
                  if not seen then seen=setmetatable({},{__mode="k"});BT._editorEmSeen=seen end
                  if not BT._editorEmBusy and not (m and seen[m]) then
                    if m then seen[m]=true end
                    BT._editorEmBusy=true
                    pcall(BT.install,nil)
                    BT._editorEmBusy=nil
                    if type(BT._manifest)=="table" then seen[BT._manifest]=true end
                    log("battle intro art loaded again for Emerald's battles")
                  end
                end
              end
              return manifest(...)
            end
          end
          BC.entry=function(key,...)
            if not (St.inside and St.inside()) then return entry(key,...) end
            local function has()
              local m=BC._manifest
              return type(m)=="table" and type(m.entries)=="table" and m.entries[key]~=nil
            end
            if not has() then
              local okF,did=pcall(fill)
              if okF and did and has() then
                if type(BC._entries)=="table" then BC._entries[key]=nil end
                log("battle background "..tostring(key).." taken from Emerald's list")
              end
            end
            -- Still none (an Emerald import made by an older version of the
            -- game has no such entry): the game's own Battle Tower arena,
            -- which is what the Frontier's is, or failing that any indoor
            -- one. A battle is never stopped for want of a backdrop.
            if not has() then
              local m=BC._manifest
              if type(m)~="table" then m={};BC._manifest=m end
              if type(m.entries)~="table" then m.entries={} end
              local stand=m.entries.tower or m.entries.building or m.entries.gym or select(2,next(m.entries))
              if stand then
                m.entries[key]=stand
                if type(BC._entries)=="table" then BC._entries[key]=nil end
                log("battle background "..tostring(key).." is in neither list: "..tostring(stand.file).." stands in (re-importing Emerald should bring it)")
              end
            end
            return entry(key,...)
          end
        end
      end
      -- Sounds. The game plays from its own sound pack all the time, also in
      -- here, but Emerald's scripts and battles name songs by Emerald's
      -- numbers, and from the battle themes on the two games number them
      -- differently (Emerald's 476, the trainer battle theme, is nothing in
      -- this game; its 457, the Frontier's theme, is this game's wild battle
      -- theme). So while Emerald is on, a song is found by its name in the
      -- game's own list. Songs only Emerald has get the nearest of the
      -- game's own (the Battle Tower theme for the facilities), and sound
      -- effects only Emerald has stay silent rather than play another.
      do
        local Audio=engine("src.core.game3.audio")
        local Song=engine("src.core.game3.song_ids")
        if Audio and Song and type(Song.forVersion)=="function" and not Audio._editorEmScope then
          Audio._editorEmScope=true
          local STAND={
            MUS_B_FRONTIER="MUS_B_TOWER",MUS_B_TOWER_RS="MUS_B_TOWER",MUS_B_DOME="MUS_B_TOWER",MUS_B_DOME_LOBBY="MUS_B_TOWER",
            MUS_B_FACTORY="MUS_B_TOWER",MUS_B_PALACE="MUS_B_TOWER",MUS_B_PIKE="MUS_B_TOWER",MUS_B_PYRAMID="MUS_B_TOWER",
            MUS_B_PYRAMID_TOP="MUS_B_TOWER",MUS_B_ARENA="MUS_B_TOWER",MUS_VS_FRONTIER_BRAIN="MUS_VS_ELITE_FOUR",
            MUS_OBTAIN_B_POINTS="MUS_OBTAIN_ITEM",MUS_OBTAIN_SYMBOL="MUS_OBTAIN_BADGE",MUS_VS_RAYQUAZA="MUS_VS_KYOGRE_GROUDON",
          }
          local lists
          local function tables()
            if lists~=nil then return lists or nil end
            lists=false
            local okE,E=pcall(Song.forVersion,EM)
            local okH,H=pcall(Song.forVersion,GV.get())
            if not (okE and okH and type(E)=="table" and type(H)=="table") then return nil end
            local byNum,names={},{}
            for k,v in pairs(H) do names[k]=v end
            for k,v in pairs(E) do
              if type(k)=="string" and type(v)=="number" then
                byNum[v]=k
                if names[k]==nil then
                  local stand=STAND[k] and H[STAND[k]]
                  -- (a name the game does not have: its stand-in, else no song)
                  names[k]=stand or false
                end
              end
            end
            lists={byNum=byNum,names=names,host=H}
            return lists
          end
          -- the game's own number for what Emerald calls `id`; false: none
          local function own(id)
            local t=tables()
            if not t then return id end
            local name
            if type(id)=="string" and not tonumber(id) then
              -- (names the game has are left to the game, as always)
              if t.host[id]~=nil or t.names[id]==nil then return id end
              name=id
            else
              local n=tonumber(id)
              name=n and t.byNum[n]
              if not name then return id end
            end
            local to=t.names[name]
            if to==nil then return id end
            return to
          end
          St.ownSong=own
          -- Emerald's sound pack in place of the game's own, for as long as
          -- Emerald is on: what the game lacks (the Frontier's music, its
          -- jingles, 22 sound effects) is then simply there, under Emerald's
          -- numbers. The pack is read from the Emerald import by its full
          -- path; the music player's own thread is told the same path. If the
          -- import's pack cannot be read that way, nothing is swapped and
          -- the stand-ins below are used instead.
          local EMROOT=GV.cachePrefix(EM).."data/generated/gba/audio"
          local emCache={read=function(_,rel)
            local C=engine("src.import.CacheFs")
            if not C then return nil end
            local was=C._editorEmRaw
            C._editorEmRaw=true
            local okR,bytes=pcall(C.readAt,rel)
            C._editorEmRaw=was
            return okR and bytes or nil
          end,exists=function(self,rel) return self:read(rel)~=nil end,write=function() return false end}
          local emPack,hostAudio
          local function tell(root)
            local ch=Audio._cmdCh
            local Mix=engine("src.core.game3.m4a_mix")
            if ch and type(ch.push)=="function" then
              ch:push({cmd="install",root=root,prefix=nil,sampleRate=Mix and Mix.SAMPLE_RATE or nil})
            end
          end
          local function fresh2(root)
            if type(Audio._seRawClear)=="function" then pcall(Audio._seRawClear) end
            if Audio._fanfareRoot~=root then
              Audio._fanfareSd,Audio._fanfareSrc,Audio._fanfareRoot={},{},root
            end
          end
          St.audioAgain=function() emPack=nil end
          St.audio=function(on)
            if (St.emAudio or false)==on then return end
            if on then
              if emPack==nil then
                emPack=false
                local Player=engine("src.core.game3.m4a_player")
                local Worker=engine("src.core.WorkerFs")
                -- (can the music player's thread read it by this path?)
                local okW,seen=false,nil
                if Worker and type(Worker.read)=="function" then okW,seen=pcall(Worker.read,nil,EMROOT.."/index.lua") end
                if not okW or type(seen)~="string" or seen=="" then
                  log("Emerald's sound pack cannot be read by its path: the game's own sounds stand in")
                elseif Player and type(Player.loadPack)=="function" then
                  local okP,pack=pcall(Player.loadPack,emCache,EMROOT)
                  if okP and type(pack)=="table" then emPack=pack
                  else log("Emerald's sound pack did not load: "..tostring(pack)) end
                end
              end
              if not emPack or not Audio._pack then return end
              hostAudio={pack=Audio._pack,meta=Audio._meta,cache=Audio._cache,root=Audio._root}
              Audio._pack,Audio._meta,Audio._cache,Audio._root=emPack,emPack.index,emCache,EMROOT
              fresh2(EMROOT)
              tell(EMROOT)
              St.emAudio=true
              log("Emerald's sound pack is in use")
            else
              if hostAudio then
                Audio._pack,Audio._meta,Audio._cache,Audio._root=hostAudio.pack,hostAudio.meta,hostAudio.cache,hostAudio.root
                fresh2(hostAudio.root)
                tell(hostAudio.root)
                hostAudio=nil
              end
              St.emAudio=false
            end
          end
          local songs=Audio.songs
          if type(songs)=="function" then
            Audio.songs=function(...)
              if not St.emAudio and St.active and St.active() then
                local t=tables()
                if t then
                  if not t.view then
                    t.view={}
                    for k,v in pairs(t.names) do if v~=false then t.view[k]=v end end
                  end
                  return t.view
                end
              end
              return songs(...)
            end
          end
          for _,name in ipairs({"playSe","playSong","playFanfare","playMapSong","setMapSong","fadeOutAndPlay","changeMusicTo","fadeInBgm","setSavedSong","resolveSong"}) do
            local fn=rawget(Audio,name)
            if type(fn)=="function" then
              Audio[name]=function(id,...)
                if id~=nil and not St.emAudio and St.active and St.active() then
                  local to=own(id)
                  if to==false then
                    if not (St.mute or {})[tostring(id)] then
                      St.mute=St.mute or {}
                      St.mute[tostring(id)]=true
                      log("sound "..tostring(id).." is Emerald's only: not played")
                    end
                    if name=="resolveSong" then return nil end
                    return false
                  end
                  id=to
                end
                return fn(id,...)
              end
            end
          end
        end
      end
      -- A note played before its track has named an instrument. On the
      -- console such a note makes no sound; here it plays the sound effects'
      -- first instrument, a bicycle bell (heard at the start of Hydro Pump).
      -- A sound effect whose notes cannot be read at all plays that same
      -- bell alone. Both are kept quiet. This is the game's own sound code,
      -- so it holds everywhere in the game while this mod is loaded.
      do
        local Seq=engine("src.core.game3.m4a_seq")
        local Player=engine("src.core.game3.m4a_player")
        local Audio=engine("src.core.game3.audio")
        if Seq and type(Seq.newPlayer)=="function" and not Seq._editorNoVoice then
          Seq._editorNoVoice=true
          local newPlayer=Seq.newPlayer
          Seq.newPlayer=function(song,opts,...)
            if type(opts)=="table" and type(opts.voiceResolver)=="function" then
              local resolve=opts.voiceResolver
              local copy={}
              for k,v in pairs(opts) do copy[k]=v end
              copy.voiceResolver=function(voiceId,...)
                if voiceId==-1 then return nil end
                return resolve(voiceId,...)
              end
              opts=copy
            end
            local player=newPlayer(song,opts,...)
            if type(player)=="table" and type(player.tracks)=="table" and player.voiceResolver then
              for _,tr in pairs(player.tracks) do
                if type(tr)=="table" and tr.voice==0 then tr.voice=-1 end
              end
            end
            return player
          end
          if Player and type(Player.start)=="function" then
            local start=Player.start
            Player.start=function(pack,cache,slot,songId,opts,...)
              local okS,err=start(pack,cache,slot,songId,opts,...)
              if okS and type(slot)=="table" and slot.sampleOnly and not (type(opts)=="table" and opts.sampleOnly)
                and type(slot.info)=="table" and slot.info.kind=="se" then
                slot.voices={}
                St.noNotes=St.noNotes or {}
                if not St.noNotes[tostring(songId)] then
                  St.noNotes[tostring(songId)]=true
                  log("sound "..tostring(songId).." could not be read from the sound pack in use: not played")
                end
              end
              return okS,err
            end
          end
          if Audio and type(Audio._seRawClear)=="function" then pcall(Audio._seRawClear) end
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
      -- ...and Emerald's menus (a script names a menu by number; the game
      -- loaded its own lists once, at the start)
      local Multi=engine("src.core.game3.scripting.multichoice")
      local emLists
      hook(Multi,"resolve","editor.gen3.emscope.menu",function(proceed,...)
        if not active() then return proceed(...) end
        if emLists==nil then
          emLists=false
          local t=lua(Multi.CACHE_REL or "data/generated/gba/scripts/multichoice.lua")
          if type(t)=="table" then
            local own=Multi.LISTS
            Multi.LISTS={}
            pcall(Multi.loadExtract,t)
            emLists,Multi.LISTS=Multi.LISTS,own
          else log("the Emerald import has no menus list") end
        end
        if not emLists then return proceed(...) end
        local own=Multi.LISTS
        Multi.LISTS=emLists
        local res={pcall(proceed,...)}
        Multi.LISTS=own
        if not res[1] then error(res[2],0) end
        return res[2],res[3]
      end)
      -- ...and Emerald's numbers for how a person moves (the engine reads a
      -- map's people by the game it was started as; Emerald's "walk slowly
      -- in place" numbers mean something else in Ruby / Sapphire)
      hook(engine("src.core.game3.movement_types"),"canon","editor.gen3.emscope.movement",function(proceed,game,raw,...)
        if active() and game==GV.get() then return proceed(EM,raw,...) end
        return proceed(game,raw,...)
      end)
      -- the player's own sprite, noted when it changes (for the log)
      local lastAvatar
      hook(engine("src.core.game3.ow_sprites"),"playerGraphicsId","editor.gen3.emscope.avatar",function(proceed,...)
        local id=proceed(...)
        if active() and id~=lastAvatar then
          lastAvatar=id
          log("the player's sprite is "..tostring(id).." on "..tostring(Space.mapId))
        end
        return id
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
        St.game=ev.game
        local MoveTypes=engine("src.core.game3.movement_types")
        local n=0
        for id,eid in pairs(St.maps) do
          local def,e=maps[id],rawget(b.events,eid)
          -- (the place's own song, by Emerald's number: see "Sounds")
          local song=type(cfg.scope.music)=="table" and tonumber(cfg.scope.music[id])
          if def and song then def.music=song end
          if def and type(e)=="table" then
            local objs={}
            for i,row in ipairs(e.objects or {}) do
              local copy={}
              for k,v in pairs(row) do copy[k]=v end
              -- How a person moves is worked out ahead of the map, by the
              -- game's own numbers; Emerald's that differ (walk slowly in
              -- place) are given by their engine-wide number instead.
              if MoveTypes and tonumber(copy.movementType) then
                local okM,canon=pcall(MoveTypes.canon,EM,tonumber(copy.movementType))
                if okM and tonumber(canon) and canon>=(MoveTypes.RSE_BASE or 256) then copy.movementType=canon end
              end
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
