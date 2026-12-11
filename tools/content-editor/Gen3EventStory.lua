-- A bounded, read-only expansion of control flow. Each text row retains its source.
local M={}
-- The project's own scripts. A project that has not changed a script yet has
-- no table for them (writing straight into it stopped the editor).
local function projectScripts(S)
  local p=S.project
  p.gen3=p.gen3 or {};p.gen3.map_scripts=p.gen3.map_scripts or {}
  return p.gen3.map_scripts
end
local A=require("Gen3EventActions")
local Inputs=require("Gen3ActionInputs")
local quiet={lock=true,lockall=true,release=true,releaseall=true,waitmessage=true,
  waitbuttonpress=true,closemessage=true,waitmovement=true}
local labels={faceplayer="Turn toward the player",playse="Play a sound",playfanfare="Play a fanfare",
  copyobjectxytoperm="Remember the character's new position"}
local relations={[0]="is less than",[1]="equals",[2]="is greater than",[3]="is at most",[4]="is at least",[5]="does not equal"}
local function speciesIdFor(S,index)
  for _,records in ipairs({(S.project or {}).pokemon or {},(S.data or {}).pokemon or {}}) do
    for id,record in pairs(records) do if type(record)=="table" and record.index==index then return id end end
  end
end
function M.itemAction(steps)
  if type(steps)~="table" then return end
  for i=1,#steps-2 do
    local a,b,c=steps[i],steps[i+1],steps[i+2]
    if a.op=="setorcopyvar" and (a[1] or a.var)==0x8000
      and b.op=="setorcopyvar" and (b[1] or b.var)==0x8001
      and c.op=="callstd" and ((c.std or c[1])==0 or (c.std or c[1])==1) then
      return {first=i,item=tonumber(a[2] or a.value),quantity=tonumber(b[2] or b.value) or 1,
        pickup=(c.std or c[1])==1}
    end
  end
end
function M.itemPickup(steps) local a=M.itemAction(steps);return a and a.pickup and a or nil end
function M.itemName(S,index)
  local id
  for _,bucket in ipairs({(S.project or {}).items or {},(S.data or {}).items or {}}) do
    for key,rec in pairs(bucket) do if type(rec)=="table" and rec.index==index then id=key;break end end
    if id then break end
  end
  if id then return id:gsub("^ITEM_",""):gsub("_"," "),id end
  return "Unknown item "..tostring(index),nil
end
function M.rows(S,id,catalog)
  local out,active={},{}
  if S.data._g3StoryMovements==nil then
    local bytes=S.data._gen3Read and S.data._gen3Read("data/generated/gba/scripts/movements.lua")
    S.data._g3StoryMovements=bytes and require("Gen3Decode").decode(bytes,{allowArray=true,allowComments=true,maxBytes=16777216,maxNodes=1000000}) or {}
  end
  local function add(label,depth,script,index,text,inputs)
    out[#out+1]={label=label,depth=depth,script=script,index=index,last=index,text=text,inputs=inputs}
  end
  local function walk(key,depth,state)
    if #out>=240 or depth>8 then state.vars={};state.pending=nil;add("More behavior is available in Advanced commands",depth);return end
    if active[key] then state.vars={};state.pending=nil;add("Repeat earlier behavior",depth);return end
    local steps=(((S.project.gen3 or {}).map_scripts or {})[key] or catalog[key])
    if not steps then state.vars={};state.pending=nil;add("Linked behavior is unavailable in this project",depth);return end
    active[key]=true
    local i=1
    while i<=#steps and #out<240 do
      local row,nextRow=steps[i],steps[i+1];local op=row.op
      local inputs=Inputs.observe(state,row,key,i)
      local pickup=M.itemAction({steps[i],steps[i+1],steps[i+2]})
      if pickup and pickup.first==1 then
        local name,itemId=M.itemName(S,pickup.item)
        out[#out+1]={label=(pickup.pickup and "Pick up " or "Give the player ")..(pickup.quantity>1 and pickup.quantity.." × " or "")..name,
          depth=depth,script=key,index=i,last=i+2,kind="item",item=pickup.item,itemId=itemId,quantity=pickup.quantity,pickup=pickup.pickup}
        i=i+3
      elseif (op=="compare_var_to_value" or op=="checkflag") and nextRow and (nextRow.op=="goto_if" or nextRow.op=="call_if") then
        local cond=nextRow.cond or nextRow[1]
        local condition
        if op=="checkflag" and (cond==1 or cond==5) then
          condition="saved switch "..tostring(row.flag or row[1])..(cond==1 and " is ON" or " is OFF")
        elseif op=="compare_var_to_value" and relations[cond] then
          condition="saved value "..tostring(row.var or row[1]).." "..relations[cond].." "..tostring(row.value or row[2])
        else condition="an unnamed game condition is met" end
        local clock=op=="compare_var_to_value" and nextRow.op=="goto_if"
          and require("Gen3ClockEvents").describe(row.var or row[1],cond,row.value or row[2])
        add("If "..(clock or condition),depth,key,i)
        out[#out].conditionIndex=i+1;out[#out].last=i+1;out[#out].branch=nextRow.target or nextRow[2]
        if clock then
          out[#out].kind="clock_check"
          out[#out].clockCheck=require("Gen3ClockEvents").checkId(tonumber(row.var or row[1]),tonumber(cond),tonumber(row.value or row[2]))
        end
        walk(nextRow.target or nextRow[2],depth+1,Inputs.clone(state))
        if nextRow.op=="call_if" then state.vars={};state.pending=nil end
        add(nextRow.op=="goto_if" and "Otherwise, continue below" or "Then continue below",depth)
        out[#out].afterScript=key;out[#out].afterIndex=i+1
        i=i+2
      elseif op=="loadword" and (row.dest or row[1])==0 and nextRow and (nextRow.op=="callstd" or nextRow.op=="gotostd")
        and (nextRow.std or nextRow[1] or -1)>=2 and (nextRow.std or nextRow[1] or 99)<=6 and A.text(S,row) then
        -- text() also returns its pointer. Keep that second result out of inputs.
        add((nextRow.std or nextRow[1])==5 and "Ask the player: Yes / No" or "Show dialogue",depth,key,i,(A.text(S,row)))
        out[#out].last=i+1
        i=i+2;if nextRow.op=="gotostd" then break end
      elseif require("Gen3ClockEvents").isRead(row) then
        out[#out+1]={label="Read the clock (day, date and time)",depth=depth,script=key,index=i,kind="clock_read"};i=i+1
      elseif op=="message" and A.text(S,row) then
        add("Show dialogue",depth,key,i,(A.text(S,row)));i=i+1
      elseif op=="setwildbattle" then
        local species=tonumber(row.species or row[1]);local speciesId=speciesIdFor(S,species)
        out[#out+1]={label="Start a wild battle: "..tostring(speciesId or "Pokémon "..species).." Lv. "..tostring(row.level or row[2] or 1),
          depth=depth,script=key,index=i,last=(nextRow and nextRow.op=="dowildbattle") and i+1 or i,
          kind="wild_battle",species=species,speciesId=speciesId,level=tonumber(row.level or row[2]) or 1,inputs=inputs}
        if nextRow and nextRow.op=="dowildbattle" then state.pending=nil end
        i=i+((nextRow and nextRow.op=="dowildbattle") and 2 or 1)
      elseif op=="goto" or op=="call" then
        walk(row.target or row[1],depth,state);i=i+1;if op=="goto" then break end
      elseif op=="end" or op=="return" then break
      else
        if op=="applymovement" then
          local actor=row.localId or row[1]
          local who=actor==255 and "Player" or "Character "..tostring(actor)
          local route=row.movement or row[2]
          local bytes=type(route)=="table" and route or (S.data._g3StoryMovements or {})[route]
          local parts={}
          if bytes then
            local previous,count
            local function flush() if previous then parts[#parts+1]=previous..(count>1 and " x"..count or "") end end
            for _,byte in ipairs(bytes) do
              if byte==254 or byte==255 then break end
              local label=require("Gen3MovementLanguage").label(byte)
              if label==previous then count=count+1 else flush();previous=label;count=1 end
            end
            flush()
          end
          add(who..": "..(#parts>0 and table.concat(parts,", ") or "follow a movement route"),depth,key,i)
        elseif op=="delay" then add("Wait "..tostring((row.frames or row[1] or 0)/60).." seconds",depth,key,i)
        elseif op=="setflag" or op=="clearflag" then
          out[#out+1]={label="Remember: switch "..tostring(row.flag or row[1])..(op=="setflag" and " is ON" or " is OFF"),
            depth=depth,script=key,index=i,kind="switch",flag=row.flag or row[1],enabled=op=="setflag"}
        elseif op=="trainerbattle" then
          local trainer=row.trainer or row[1];local rec=(S.project.trainers or {})[tostring(trainer)] or (S.data.trainers or {})[tostring(trainer)] or {}
          out[#out+1]={label="Battle "..tostring(rec.name or rec.trainerName or "trainer "..trainer),depth=depth,
            script=key,index=i,kind="trainer_battle",trainer=trainer}
        elseif op=="pokemart" then add("Open the shop",depth,key,i)
        elseif op=="yesnobox" then add("Ask the player: Yes / No",depth,key,i)
        elseif op=="multichoice" or op=="multichoicedefault" or op=="multichoicegrid" then add("Let the player choose from a list",depth,key,i)
        elseif op=="warp" then add("Move the player to another map",depth,key,i)
        elseif op=="additem" then add("Give an item to the player",depth,key,i)
        elseif op=="removeitem" then add("Take an item from the player",depth,key,i)
        elseif op=="removeobject" then add("Hide a map object",depth,key,i)
        elseif op=="addobject" then add("Show a map object",depth,key,i)
        elseif op=="fadescreen" then add("Fade the screen",depth,key,i)
        elseif op=="playbgm" then add("Change the background music",depth,key,i)
        elseif op=="setvar" then add("Remember saved value "..tostring(row.var or row[1]).." as "..tostring(row.value or row[2]),depth,key,i)
        elseif op=="addvar" then add("Increase saved value "..tostring(row.var or row[1]).." by "..tostring(row.value or row[2]),depth,key,i)
        elseif not quiet[op] then
          local label=require("Gen3ActionLanguage").label(row) or labels[op] or require("Gen3EventCommands").label(op)
          if inputs and inputs[1].choices=="species" and inputs[2] and inputs[2].label=="Level" then
            local name=speciesIdFor(S,inputs[1].value)
            label=label..": "..tostring(name or inputs[1].value or "chosen while playing").." Lv. "..tostring(inputs[2].value or "?")
          end
          add(label,depth,key,i,nil,inputs)
        end
        i=i+1
      end
    end
    active[key]=nil
  end
  walk(id,0,Inputs.new());return out
end
local function stepsOf(S,key,catalog)
  return key and (((S.project.gen3 or {}).map_scripts or {})[key] or catalog[key])
end
-- Commands that finish the action before them, and ones nothing runs after.
local trailing={waitmessage=true,waitbuttonpress=true,closemessage=true,waitmovement=true,waitfanfare=true}
local final={["end"]=true,["return"]=true,["goto"]=true,gotostd=true}
--- The commands one line of the list stands for: script key, first, last.
function M.span(S,row,catalog)
  if type(row)~="table" or not (row.script and row.index) then return end
  local steps=stepsOf(S,row.script,catalog)
  if type(steps)~="table" or not steps[row.index] then return end
  local last=math.min(row.last or row.index,#steps)
  if steps[last].op=="loadword" and steps[last+1] and (steps[last+1].op=="callstd" or steps[last+1].op=="gotostd") then last=last+1 end
  if not final[steps[last].op] then
    while steps[last+1] and trailing[steps[last+1].op] do last=last+1 end
  end
  return row.script,row.index,last
end
--- Where a new action goes for the selected line: script key, position, and
-- "inside" (first thing an If does) or "above" (the line ends the event).
function M.place(S,row,catalog)
  if type(row)~="table" then return end
  if row.afterScript and type(stepsOf(S,row.afterScript,catalog))=="table" then return row.afterScript,row.afterIndex+1 end
  if row.branch and type(stepsOf(S,row.branch,catalog))=="table" then return row.branch,1,"inside" end
  local script,first,last=M.span(S,row,catalog)
  if not script then return end
  if final[stepsOf(S,script,catalog)[last].op] then return script,first,"above" end
  return script,last+1
end
--- Take the selected line's action out of the event. Returns true if it did.
function M.remove(S,row,catalog)
  if type(row)~="table" or row.branch or row.kind=="clock_check" then return false end
  local script,first,last=M.span(S,row,catalog)
  if not script then return false end
  local result=require("src.mods.Merge").deepCopy(stepsOf(S,script,catalog))
  for _=first,last do table.remove(result,first) end
  if #result==0 then result[1]={op="end"} end
  projectScripts(S)[script]=result;S._g3ScriptSource=nil
  return true
end
--- `where` (optional): {row=the selected line, index=its place in the list}.
function M.openAddMenu(S,id,catalog,App,where)
  local choices={"text","face","move","wait","give_item","trainer_battle","wild_battle","switch_on","switch_off","clock_read","clock_check","end"}
  local names={text="Show dialogue",face="Face the player",move="Move a character",wait="Wait",
    give_item="Give the player an item",trainer_battle="Battle a trainer",wild_battle="Battle a wild Pokémon",
    switch_on="Turn a switch ON",switch_off="Turn a switch OFF",clock_read="Read the clock (day, date and time)",
    clock_check="Check the time or day...",["end"]="End the event"}
  require("ChoicePicker").open(S,{ids=choices,labels=names,title="EVENT COMMAND",onPick=function(action)
    local CE=require("Gen3ClockEvents")
    if action=="clock_read" then
      CE.addReadTo(S,id);S._g3ScriptSource=nil;App.markDirty()
      S.status="Read the clock is at the top of the event. "..CE.HINT
      return
    elseif action=="clock_check" then
      require("ChoicePicker").open(S,{ids=CE.IDS,labels=CE.LABELS,title="CHECK THE CLOCK",onPick=function(check)
        CE.addCheck(S,id,check);S._g3ScriptSource=nil;App.markDirty()
        S.status="Added: If "..CE.LABELS[check]:gsub("^It","it")..". Edit the line under it to change what's said."
      end})
      return
    end
    local sequence
    if action=="give_item" then
      local index=require("ItemPicker").indexForId(S,"POTION") or 13
      sequence={{op="setorcopyvar",[1]=0x8000,[2]=index},{op="setorcopyvar",[1]=0x8001,[2]=1},{op="callstd",std=0}}
    elseif action=="wild_battle" then
      local species=require("SpeciesPicker").indexForId(S,"RATTATA") or 19
      sequence={{op="setwildbattle",[1]=species,[2]=5,[3]=0,species=species,level=5,item=0},{op="dowildbattle"}}
    elseif action=="trainer_battle" then
      local trainer=1
      for _,rec in pairs(S.data.trainers or {}) do if type(rec)=="table" and type(rec.index)=="number" then trainer=rec.index;break end end
      local base="EditorBattle_"..tostring(S.project.id):gsub("[^%w_]","_").."_";local n=1
      S.project.text=S.project.text or {}
      while S.project.text[base..n.."_Intro"] do n=n+1 end
      local intro,defeat=base..n.."_Intro",base..n.."_Defeat"
      S.project.text[intro]=require("Gen3Dialog").encode("Let's battle!")
      S.project.text[defeat]=require("Gen3Dialog").encode("You won!")
      sequence={{op="trainerbattle",[1]=trainer,[2]=0,trainer=trainer,type=0,localId=0,introText=intro,defeatText=defeat}}
    elseif action=="switch_on" or action=="switch_off" then
      local used=require("Gen3Quests").usedFlags(S);local flag
      for candidate=0x900,0xFFF do if not used[candidate] then flag=candidate;break end end
      if not flag then S.status="No unused event switch is available";return end
      sequence={{op=action=="switch_on" and "setflag" or "clearflag",flag=flag}}
    else sequence=require("Gen3EventActions").create(S,action) end
    -- Below the line the user picked, in that line's own part of the event;
    -- with no line picked, at the end of the event.
    local script,at,how
    if where and where.row then script,at,how=M.place(S,where.row,catalog) end
    local result
    if script then
      result=require("src.mods.Merge").deepCopy(stepsOf(S,script,catalog))
      at=math.max(1,math.min(at,#result+1))
    else
      script,how=id,"end"
      result=require("src.mods.Merge").deepCopy(stepsOf(S,id,catalog) or {{op="end"}})
      at=require("Gen3ClockEvents").insertIndex(result)
    end
    for n=#sequence,1,-1 do table.insert(result,at,sequence[n]) end
    projectScripts(S)[script]=result;S._g3ScriptSource=nil;App.markDirty()
    -- Show the new line: pick it in the event window's list and scroll to it.
    local found
    for n,row in ipairs(M.rows(S,id,catalog)) do
      if row.script==script and row.index==at
        and (not found or math.abs(n-(where and where.index or n))<math.abs(found-(where and where.index or found))) then found=n end
    end
    if found then S._g3RpgRow=found;S._g3RpgRowFor=id;S.rpgEventScroll=math.max(0,found-3);S._g3MessageDraft=nil end
    local name=names[action] or "Action"
    if how=="end" then
      S.status="Added at the end of the event: "..name..". To put one somewhere else, click a line first; it goes below that line."
    elseif how=="inside" then S.status="Added as the first thing that If does: "..name.."."
    elseif how=="above" then S.status="Added above the selected line (nothing after that line runs): "..name.."."
    else S.status="Added below the selected line: "..name.."." end
  end})
end
--- The check's picker and Remove button (story view and event window).
function M.drawClockCheck(S,row,x,y,w,App)
  local K=require("Kit");local s=K.scale;local CE=require("Gen3ClockEvents")
  K.caption(x,y,"CHECK");y=y+24*s
  require("ChoicePicker").field(S,{x=x,y=y,w=w,h=28*s,ids=CE.IDS,labels=CE.LABELS,current=row.clockCheck or "",
    emptyLabel=row.label,title="CHECK THE CLOCK",onPick=function(check)
      if CE.change(S,row.script,row.index,check) then S._g3ScriptSource=nil;App.markDirty() end
    end})
  y=y+36*s
  local font=K.fonts.small
  local _,lines=font:getWrap(CE.CHECK_HINT,math.max(80,w))
  for _,line in ipairs(lines) do K.text("small",line,x,y,require("Theme").PAL.faint);y=y+22*s end
  y=y+6*s
  if K.button(x,y,150*s,27*s,"Remove this check",{}) then
    if CE.remove(S,row.script,row.index) then S._g3ScriptSource=nil;S._g3StoryEdit=nil;App.markDirty();S.status="Check removed" end
  end
  return y+37*s
end
function M.draw(S,id,catalog,x,y,w,h,App)
  local K=require("Kit");local P=require("FormPane");local s=K.scale;local color=require("Theme").PAL.text
  K.caption(x,y,"WHAT HAPPENS")
  K.text("small","Read from top to bottom. Indented actions happen only inside that condition.",x,y+26*s,color)
  K.text("small","Saved values and switches have no story names in the imported game.",x,y+49*s,color)
  local rows=M.rows(S,id,catalog);local pane="g3Story/"..id
  local top,view=P.begin(S,pane,x,y+82*s,w,h-82*s);local yy=top
  local selected=S._g3StoryEdit
  for n,row in ipairs(rows) do
    local xx=x+math.min(row.depth,4)*18*s;local width=view.contentW-(xx-x)
    K.text("small",K.ellipsize("small",row.label,width),xx,yy,color);K.offerTooltip(xx,yy,width,24*s,row.label);yy=yy+28*s
    if row.kind=="switch" then
      K.text("small","Use the same switch in a condition to remember that something happened.",xx+8*s,yy,color);yy=yy+29*s
      K.caption(xx,yy,"SWITCH NUMBER");yy=yy+25*s
      local value=K.textfield(pane.."/switch/"..n,xx,yy,math.min(width,180*s),29*s,tostring(row.flag),"")
      local flag=tonumber(value)
      if flag and flag==math.floor(flag) and flag>=32 and flag<=4095 and flag~=row.flag then
        local source=((S.project.gen3 or {}).map_scripts or {})[row.script] or catalog[row.script]
        local copy=require("src.mods.Merge").deepCopy(source);local step=copy[row.index]
        if step.flag~=nil or step[1]==nil then step.flag=flag else step[1]=flag end
        projectScripts(S)[row.script]=copy;S._g3ScriptSource=nil;App.markDirty()
      end
      yy=yy+42*s
    elseif row.kind=="item" then
      K.text("small",row.pickup and "The Poké Ball disappears after a successful pickup. If the Bag is full, it stays here."
        or "The item is added if the player has enough room in the Bag.",xx+8*s,yy,color);yy=yy+29*s
      K.caption(xx,yy,"ITEM");yy=yy+25*s
      require("ItemPicker").field(S,{x=xx,y=yy,w=width,h=29*s,current=row.itemId or "",emptyLabel="Unknown item "..tostring(row.item),title="CHOOSE PICKUP ITEM",onPick=function(itemId)
        local index=require("ItemPicker").indexForId(S,itemId);if not index then return end
        local source=((S.project.gen3 or {}).map_scripts or {})[row.script] or catalog[row.script]
        local copy=require("src.mods.Merge").deepCopy(source);local step=copy[row.index];step[2]=index;if step.value~=nil then step.value=index end
        projectScripts(S)[row.script]=copy;S._g3ScriptSource=nil;App.markDirty()
      end});yy=yy+40*s
      K.caption(xx,yy,"QUANTITY");yy=yy+25*s
      local value=K.textfield(pane.."/item/"..n,xx,yy,math.min(width,180*s),29*s,tostring(row.quantity),"")
      local quantity=tonumber(value)
      if quantity and quantity==math.floor(quantity) and quantity>=1 and quantity<=999 and quantity~=row.quantity then
        local source=((S.project.gen3 or {}).map_scripts or {})[row.script] or catalog[row.script]
        local copy=require("src.mods.Merge").deepCopy(source);local step=copy[row.index+1];step[2]=quantity;if step.value~=nil then step.value=quantity end
        projectScripts(S)[row.script]=copy;S._g3ScriptSource=nil;App.markDirty()
      end
      yy=yy+42*s
    elseif row.kind=="clock_read" then
      local font=K.fonts.small
      local _,lines=font:getWrap(require("Gen3ClockEvents").HINT,math.max(80,width-12*s))
      for _,line in ipairs(lines) do K.text("small",line,xx+8*s,yy,color);yy=yy+23*s end
      yy=yy+8*s
    elseif row.kind=="clock_check" then
      yy=M.drawClockCheck(S,row,xx,yy,math.min(width,420*s),App)
    elseif row.text then
      local text=row.text:gsub("\n","  ")
      local font=K.fonts.small
      local _,lines=font:getWrap(text,math.max(80,width-12*s))
      for _,line in ipairs(lines) do K.text("small",line,xx+8*s,yy,color);yy=yy+23*s end
      if K.button(xx,yy,120*s,27*s,"Edit dialogue",{}) then
        S._g3MessageDraft=nil
        S._g3StoryEdit={root=id,script=row.script,index=row.index}
      end
      yy=yy+37*s
      if selected and selected.root==id and selected.script==row.script and selected.index==row.index then
        local source=projectScripts(S)[row.script] or catalog[row.script]
        if S._g3ScriptSource~=source or S._g3ScriptId~=row.script then
          S._g3ScriptSource=source;S._g3ScriptId=row.script;S._g3ScriptDraft=require("src.mods.Merge").deepCopy(source)
        end
        local _,bottom=require("Gen3EventCommands").drawText(S,pane.."/"..n,S._g3ScriptDraft[row.index],xx,yy,width,function()
          projectScripts(S)[row.script]=require("src.mods.Merge").deepCopy(S._g3ScriptDraft)
          S._g3ScriptSource=projectScripts(S)[row.script];App.markDirty()
        end)
        yy=bottom or yy
      end
    end
    yy=yy+10*s
  end
  if #rows==0 then K.caption(x,yy,"This event has no visible actions yet.");yy=yy+30*s end
  P.finish(S,pane,top,yy,view)
  if K.button(x+w-190*s,y,190*s,28*s,"+ Add something",{kind="good"}) then
    M.openAddMenu(S,id,catalog,App)
  end
end
return M
