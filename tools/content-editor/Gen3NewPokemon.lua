-- New Pokemon (FireRed / LeafGreen): evolutions into the mod's own species.
--
-- The editor numbers new species from 440 up (after the game's own list).
-- Two things stop evolutions into them in the game, fixed from main.lua (the
-- engine isn't changed):
--  * FireRed only lets a Pokemon evolve into a species above #151 once the
--    National Pokedex is on (pokefirered party_menu.c / evolution_scene.c).
--    The mod's new species skip that rule; the game's own keep it.
--  * The game fills in each species' evolutions one species at a time, so an
--    evolution into a new species that isn't filled in yet ends up with no
--    target (nothing happens). The right species numbers are put back.

local M = {}

--- What the game needs, or nil when the mod adds no species:
-- new = { [index] = true }, fixes = { [species id] = { [row] = target index } }.
function M.compile(project)
  local records = ((project.gen3 or {}).pokemon) or {}
  local modes = ((project.gen3Modes or {}).pokemon) or {}
  local new, byId, entries, national = {}, {}, {}, {}
  for id, rec in pairs(records) do
    if modes[id] == "register" and type(rec) == "table" and tonumber(rec.index) then
      new[tonumber(rec.index)] = true
      byId[id] = tonumber(rec.index)
      national[tonumber(rec.index)] = tonumber(rec.dex)
      local dex = rec.dexEntry or {}
      -- (the entry's text: this row replaces the game's whole row for the
      -- species, so it has to carry the text too, or the entry reads blank)
      local text = (project.gen3DexText or {})[tonumber(rec.index)]
      if type(text) ~= "string" then text = "" end
      entries[tonumber(rec.index)] = {
        category = dex.kind or "???", height = dex.height or 0,
        weight = dex.weight or 0, description = text, description2 = text,
        pokemonScale = 256, pokemonOffset = 0,
        trainerScale = 256, trainerOffset = 0,
      }
    end
  end
  if not next(new) then return nil end
  -- Forms (a family's rows after the first) share their parent's National
  -- number. They never become "the" Pokemon for that number (the Pokedex
  -- would show the form), and their Pokedex text is their parent's.
  local forms = {}
  for parent, family in pairs(project.gen3Forms or {}) do
    local base = records[parent]
    local baseIndex = type(base) == "table" and tonumber(base.index) or nil
    if not baseIndex then
      -- (a Pokemon the mod hasn't changed: the editor's own record of it)
      local wide = type(project.pokemon) == "table" and project.pokemon[parent] or nil
      baseIndex = type(wide) == "table" and tonumber(wide.index) or nil
    end
    for i, row in ipairs(type(family) == "table" and family.forms or {}) do
      local rec = i > 1 and records[row.species]
      if type(rec) == "table" and tonumber(rec.index) then
        forms[tonumber(rec.index)] = baseIndex or parent
      end
    end
  end
  local fixes, indices = {}, {}
  for id, rec in pairs(records) do
    for i, row in ipairs(type(rec) == "table" and rec.evolutions or {}) do
      local target = type(row) == "table" and byId[row.species]
      if target then
        fixes[id] = fixes[id] or {}
        fixes[id][i] = target
      end
    end
    if fixes[id] and byId[id] then indices[id] = byId[id] end
  end
  return { new = new, fixes = fixes, indices = indices, entries = entries, national = national, forms = forms }
end

function M.emit(project, encode, out)
  local data = M.compile(project)
  if not data then return end
  out[#out + 1] = "  local newPokemon=" .. encode(data) .. "\n" .. [=[
  -- New Pokemon evolve without the National Pokedex, and evolutions into
  -- them keep their target (Gen3NewPokemon.lua).
  local dexInstalled=false
  local nationalInstalled=false
  local homeInstalled=false
  local Pokemon0
  local function parentIndex(p)
    if type(p)=="number" then return p end
    if not Pokemon0 then
      -- (a mod's code has no package.loaded: the game's module comes by require)
      local ok,P=pcall(require,"src.core.game3.pokemon")
      if ok and type(P)=="table" then Pokemon0=P end
    end
    local P=Pokemon0
    if not (P and type(P.speciesFromName)=="function") then return nil end
    local ok,n=pcall(P.speciesFromName,p)
    return ok and tonumber(n) or nil
  end
  -- The Pokemon a National number belongs to, never one of its forms: the
  -- form's own Pokemon, or failing that the lowest-numbered Pokemon the game
  -- gives that number.
  local homes={}
  local function home(nat)
    nat=tonumber(nat)
    if not nat then return nil end
    if homes[nat]~=nil then return homes[nat] or nil end
    local forms=newPokemon.forms or {}
    local found
    for form,parent in pairs(forms) do
      if newPokemon.national[form]==nat then
        local p=parentIndex(parent)
        if p and p>0 and not forms[p] then found=p;break end
      end
    end
    if not found then
      local pack=Pokemon0 and Pokemon0._national
      for sp,n in pairs(type(pack)=="table" and type(pack.toNational)=="table" and pack.toNational or {}) do
        if n==nat and type(sp)=="number" and sp>0 and not forms[sp] and (not found or sp<found) then found=sp end
      end
    end
    homes[nat]=found or false
    return found
  end
  -- A form with no Pokedex text of its own reads its parent's.
  local function formText(entries)
    for species,parent in pairs(newPokemon.forms or {}) do
      local own,from=entries[species],entries[parentIndex(parent) or -1]
      if type(own)=="table" and type(from)=="table" and (own.description or "")=="" then
        own.description=from.description;own.description2=from.description2
      end
    end
  end
  mod.events:on("game.ready",function()
    -- The catch screen reads a separate species-keyed Pokédex pack, not
    -- Pokemon._dex (which the content registry updates by national number).
    if not dexInstalled then
    local okD,DexData=pcall(require,"src.core.game3.pokedex_data")
    if okD and type(DexData)=="table" and type(DexData.init)=="function" then
      local init=DexData.init
      DexData.init=function(...)
        local result=init(...)
        for species,entry in pairs(newPokemon.entries) do DexData._entries[species]=entry end
        formText(DexData._entries)
        return result
      end
    end
    -- Emerald and Ruby/Sapphire read that pack through Mapsec instead.
    local okM,Mapsec=pcall(require,"src.ui.game3.rse.mapsec")
    if okM and type(Mapsec)=="table" and type(Mapsec.readLua)=="function" then
      local read=Mapsec.readLua
      Mapsec.readLua=function(path,...)
        local pack=read(path,...)
        if path=="pokemon/pokedex/entries.lua" and type(pack)=="table" then
          for species,entry in pairs(newPokemon.entries) do pack[species]=entry end
          formText(pack)
        end
        return pack
      end
    end
    dexInstalled=true
    end
    local okE,Evolution=pcall(require,"src.core.game3.evolution")
    if okE and type(Evolution)=="table" and type(Evolution.nationalAllows)=="function" and not Evolution._newPokemonPatched then
      local allows=Evolution.nationalAllows
      Evolution.nationalAllows=function(target,session)
        if newPokemon.new[tonumber(target) or -1] then return true end
        return allows(target,session)
      end
      Evolution._newPokemonPatched=true
    end
    local okP,Pokemon=pcall(require,"src.core.game3.pokemon")
    if not okP or type(Pokemon)~="table" then return end
    Pokemon0=Pokemon
    local function mendNational()
      homes={}
      local pack=Pokemon._national
      if not pack then return end
      pack.toNational=pack.toNational or {};pack.toSpecies=pack.toSpecies or {}
      local forms=newPokemon.forms or {}
      for species,nat in pairs(newPokemon.national) do
        pack.toNational[species]=nat
        -- Forms keep their parent's reverse mapping. Kanto and Johto numbers
        -- (1-251) are their own species without an entry in the pack.
        -- A form found holding the number hands it back to its Pokemon: a
        -- number past 251 left with nobody shows as an unknown Pokemon.
        local old=pack.toSpecies[nat]
        if old and forms[old] then old=home(nat);pack.toSpecies[nat]=old end
        if forms[species] and (not old or old==0) and nat>251 then old=home(nat);pack.toSpecies[nat]=old end
        if not old and nat<=251 then old=nat end
        if not forms[species] and (not old or old==0 or (nat>386 and (not newPokemon.new[old] or species<old))) then
          pack.toSpecies[nat]=species
        end
      end
    end
    mendNational()
    if not nationalInstalled and type(Pokemon.onReload)=="function" then
      Pokemon.onReload(mendNational)
      nationalInstalled=true
    end
    -- Whatever else moves a number afterwards: asked which Pokemon a number
    -- is, the answer is never nobody and never a form while it has an owner.
    if not homeInstalled and type(Pokemon.speciesFromNational)=="function" then
      local from=Pokemon.speciesFromNational
      Pokemon.speciesFromNational=function(nat,...)
        local sp=from(nat,...)
        local forms=newPokemon.forms or {}
        if sp and sp~=0 and not forms[sp] then return sp end
        local n=tonumber(nat)
        local owner
        for form in pairs(forms) do
          if newPokemon.national[form]==n then owner=home(n);break end
        end
        if owner then return owner end
        return sp
      end
      homeInstalled=true
    end
    if type(Pokemon.evolutions)~="function" then return end
    local byNum
    local function fixesFor(num)
      if not byNum then
        byNum={}
        for id,rows in pairs(newPokemon.fixes) do
          local n=newPokemon.indices[id] or (Pokemon.speciesFromName and Pokemon.speciesFromName(id))
          if tonumber(n) then byNum[tonumber(n)]=rows end
        end
      end
      return byNum[num]
    end
    local function mend(num,rows)
      local fix=type(rows)=="table" and fixesFor(num)
      if not fix then return end
      for i,target in pairs(fix) do
        local row=rows[i]
        if type(row)=="table" and (tonumber(row.target or row[3]) or 0)~=target then
          if row.target~=nil or row[3]==nil then row.target=target else row[3]=target end
        end
      end
    end
    if not Pokemon._newPokemonPatched then
      local evolutions=Pokemon.evolutions
      Pokemon.evolutions=function(species)
        local rows=evolutions(species)
        local num=species
        if type(num)=="table" then num=Pokemon.speciesOf(num) end
        if type(num)=="string" then num=(Pokemon.speciesFromName and Pokemon.speciesFromName(num)) or tonumber(num) end
        if tonumber(num) then mend(tonumber(num),rows) end
        return rows
      end
      Pokemon._newPokemonPatched=true
    end
    -- breeding reads the table directly
    for id in pairs(newPokemon.fixes) do
      local n=newPokemon.indices[id] or (Pokemon.speciesFromName and Pokemon.speciesFromName(id))
      if tonumber(n) then pcall(Pokemon.evolutions,tonumber(n)) end
    end
  end)
]=]
end

return M
