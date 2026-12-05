-- @description Vocal Expression: Compose from a saved expression report
-- @version 0.5
local R=reaper
local dir=debug.getinfo(1,'S').source:sub(2):match('^(.*[/\\])')
local M=dofile(dir..'VE_composition.lua')
-- The inspector supplies its open report when launched as a module.
local initial=...
local project=R.EnumProjects(-1,'')
local path,notes,index,edits,tail
local bendMode,profileSlot
local slots={'Track mapping','Library A','Library B','Library C','Library D'}
local section='VocalExpressionComposer'
local labels={'auto','sustain',table.unpack(M.labels)}
local function report(key)
  return path..'|'..key
end
local function get(key)
  local _,value=R.GetProjExtState(project,section,report(key))
  return value
end
local function set(key,value)
  R.SetProjExtState(project,section,report(key),value)
end
local function load(p)
  local ok,result=pcall(M.load,p)
  if not ok then R.MB(tostring(result),'Could not load expression',0); return end
  path,notes,index,edits=p,result,1,{}
  bendMode=get('bendMode')
  if bendMode~='Raw' and bendMode~='Off' then bendMode='Centered' end
  profileSlot=get('profileSlot')
  if profileSlot=='' then profileSlot=slots[1] end
  tail=math.max(0,math.min(2,tonumber(get('tail')) or 0))
  for i=1,#notes do
    local v,b,a,p,vel=get(i):match('^([%d%.]+),([%d%.]+),(%a+),([%-]?%d+),(%d+)$')
    notes[i].headCents,notes[i].tailCents=M.gesture(notes[i])
    edits[i]={vibrato=tonumber(v) or 1,bend=tonumber(b) or 1,art=a or 'auto',transpose=tonumber(p) or 0,velocity=tonumber(vel) or notes[i].baseline_velocity}
  end
end
local function choose()
  local ok,p=R.GetUserFileNameForRead(path or '','Choose VE frame report','.csv')
  if ok then load(p) end
end
if type(initial)=='string' and initial~='' then load(initial)
else
  local recent=R.GetExtState('VocalExpression','last_frames')
  if recent~='' then load(recent) end
end
if not notes then choose() end
if not notes then return end
local function destination()
  return R.GetSelectedTrack(project,0)
end
local function profile(track)
  if not track then return end
  local ok,name=R.TrackFX_GetFXName(track,0,'')
  if ok then return name end
  return select(2,R.GetTrackName(track))
end
-- Use a project-local mapping per destination track (different patches can use the same FX).
local function mapKey(track,art)
  return 'map|'..R.GetTrackGUID(track)..'|'..art
end
local function mapped(track,art)
  if not track then return end
  if profileSlot~=slots[1] then return tonumber(R.GetExtState(section,profileSlot..'|'..art)) end
  local _,v=R.GetProjExtState(project,section,mapKey(track,art))
  return tonumber(v)
end
local function menu(values,current)
  local labels={}
  for i,v in ipairs(values) do labels[i]=(v==current and '!' or '')..tostring(v) end
  gfx.x,gfx.y=gfx.mouse_x,gfx.mouse_y
  return values[gfx.showmenu(table.concat(labels,'|'))]
end
local function save()
  local e=edits[index]
  set(index,table.concat({e.vibrato,e.bend,e.art,e.transpose,e.velocity},','))
end
local function pitchName(p)
  return ({'C','C#','D','Eb','E','F','F#','G','Ab','A','Bb','B'})[p%12+1]..(p//12-1)
end
local function articulation(n,edit)
  if edit.art=='auto' then return M.articulation(n) or 'sustain' end
  return edit.art
end
local function render()
  local dest=destination()
  local plan=M.plan(notes,edits,function(q) return R.TimeMap2_QNToTime(project,q) end,tail,function(n,edit)
    return mapped(dest,articulation(n,edit))
  end)
  local start,finish=plan[1].setup,plan[1].finish
  for _,p in ipairs(plan) do
    p.bendMode=bendMode
    finish=math.max(finish,p.finish)
    local key=p.key
    if key then assert(key~=p.n.midi_pitch+p.edit.transpose,'Keyswitch collides with a played pitch.') end
  end
  local track
  R.Undo_BeginBlock2(project)
  local ok,err=xpcall(function()
    local idx=R.CountTracks(project)
    R.InsertTrackAtIndex(idx,true)
    track=assert(R.GetTrack(project,idx))
    R.GetSetMediaTrackInfo_String(track,'P_NAME','VE composition',true)
    if dest then
      local send=R.CreateTrackSend(track,dest)
      assert(send>=0,'Could not route to destination')
      R.SetTrackSendInfo_Value(track,0,send,'I_SRCCHAN',-1)
    end
    local item=assert(R.CreateNewMIDIItemInProj(track,start,finish+.01,false))
    R.SetMediaItemInfo_Value(item,'C_BEATATTACHMODE',1)
    local take=assert(R.GetActiveTake(item))
    local function ppq(t) return R.MIDI_GetPPQPosFromProjTime(take,t) end
    local function note(s,e,ch,p,v)
      assert(R.MIDI_InsertNote(take,false,false,ppq(s),ppq(e),ch,p,v,true))
    end
    R.MIDI_DisableSort(take)
    for _,p in ipairs(plan) do
      local key=p.key
      if key then note(p.setup,math.min(p.e,p.s+.025),p.ch,key,64) end
      M.expression(p,function(t,k,v)
        local bend=k=='bend'
        assert(R.MIDI_InsertCC(take,false,false,ppq(t),bend and 0xE0 or 0xB0,p.ch,bend and v%128 or k,bend and v//128 or v))
      end)
      note(p.s,p.finish,p.ch,p.n.midi_pitch+p.edit.transpose,p.edit.velocity)
    end
    R.MIDI_Sort(take)
    R.UpdateItemInProject(item)
    R.UpdateArrange()
  end,debug.traceback)
  if not ok and track then R.DeleteTrack(track) end
  R.Undo_EndBlock2(project,ok and 'VE: render cached composition' or 'VE: cancel composition',-1)
  assert(ok,err)
end
local function open()
  local hit,previous={},false
  local function text(x,y,s) gfx.set(.9,.93,.95); gfx.x,gfx.y=x,y; gfx.drawstr(s) end
  local function button(x,y,w,s,fn)
    gfx.set(.16,.23,.28); gfx.rect(x,y,w,30,1); text(x+8,y+6,s)
    hit[#hit+1]={x=x,y=y,w=w,fn=fn}
  end
  local mapArt='sustain'
  local function draw()
    hit={}
    gfx.set(.07,.09,.11); gfx.rect(0,0,gfx.w,gfx.h,1)
    gfx.setfont(1,'Arial',15)
    local n,e=notes[index],edits[index]
    local dest=destination()
    button(12,10,120,'Open report',choose)
    text(144,16,path:match('[^/\\]+$') or path)
    button(12,55,55,'Prev',function() index=math.max(1,index-1) end)
    button(72,55,55,'Next',function() index=math.min(#notes,index+1) end)
    text(144,62,string.format('Note %d / %d    %s    %.3f s',index,#notes,pitchName(n.midi_pitch+e.transpose),n.start_sec))
    text(12,105,'Pitch gesture')
    button(140,98,100,math.floor(e.bend*100)..'%',function() e.bend=menu({0,.5,1,1.5,2},e.bend) or e.bend; save() end)
    text(265,105,n.vibrato_cos_cents and string.format('Vibrato %.1f Hz',n.vibrato_hz) or 'No fitted vibrato')
    if n.vibrato_cos_cents then
      button(428,98,85,math.floor(e.vibrato*100)..'%',function() e.vibrato=menu({0,.5,1,1.5,2},e.vibrato) or e.vibrato; save() end)
    end
    text(12,149,'Articulation')
    button(140,141,180,e.art=='auto' and ('Auto: '..(M.articulation(n) or 'sustain')) or e.art,function() e.art=menu(labels,e.art) or e.art; save() end)
    text(12,192,'Extra gate')
    button(140,184,100,math.floor(tail*1000+.5)..' ms',function()
      tail=(menu({0,50,100,250,500,1000,2000},tail*1000) or tail*1000)/1000; set('tail',tostring(tail))
    end)
    text(12,235,'Destination: '..(profile(dest) or 'unrouted MIDI track'))
    if dest then
      button(12,261,165,mapArt,function() mapArt=menu({'sustain',table.unpack(M.labels)},mapArt) or mapArt end)
      local key=mapped(dest,mapArt)
      button(188,261,185,key and ('Switch: '..pitchName(key)..' ('..key..')') or 'Keyswitch: off',function()
        local octave=menu({'Off',-1,0,1,2,3,4,5,6,7,8,9})
        if octave==nil then return end
        local value=''
        if octave~='Off' then
          local choices={}
          for p=(octave+1)*12,math.min(127,(octave+2)*12-1) do choices[#choices+1]=pitchName(p)..' ('..p..')' end
          local selection=menu(choices)
          if not selection then return end
          value=selection:match('%((%d+)%)')
        end
        if profileSlot==slots[1] then R.SetProjExtState(project,section,mapKey(dest,mapArt),value)
        else R.SetExtState(section,profileSlot..'|'..mapArt,value,true) end
      end)
    end
    if dest then button(382,261,157,profileSlot,function()
      profileSlot=menu(slots,profileSlot) or profileSlot; set('profileSlot',profileSlot)
    end) end
    button(330,396,178,'Bend: '..bendMode,function()
      bendMode=menu({'Centered','Raw','Off'},bendMode) or bendMode; set('bendMode',bendMode)
    end)
    text(12,310,'Uses current project tempo. Set the instrument bend range to +/-2 semitones.')
    text(12,334,'Overlapping gates use separate MIDI channels. Choose an omni-channel patch.')
    local function edgeLabel(v,lo,hi)
      if not v then return 'unresolved' end
      return string.format('%s (%+.0f c)',v< -25 and lo or v>25 and hi or 'level',v)
    end
    text(12,364,'Entry: '..edgeLabel(n.headCents,'scoop','high entry')..'    Ending: '..edgeLabel(n.tailCents,'fall','lift'))
    button(12,396,150,'Transpose: '..e.transpose,function()
      local choices={}
      for p=math.max(-12,-n.midi_pitch),math.min(12,127-n.midi_pitch) do choices[#choices+1]=p end
      e.transpose=menu(choices,e.transpose) or e.transpose; save()
    end)
    button(174,396,145,'Velocity: '..e.velocity,function()
      local choices={n.baseline_velocity}
      for _,v in ipairs({16,32,48,64,80,96,112,127}) do if v~=n.baseline_velocity then choices[#choices+1]=v end end
      e.velocity=menu(choices,e.velocity) or e.velocity; save()
    end)
    button(12,440,210,'Render new MIDI take',render)
  end
  gfx.init('Vocal Expression Composer',650,492)
  local function loop()
    if R.EnumProjects(-1,'')~=project or gfx.getchar()<0 then gfx.quit(); return end
    draw()
    local down=gfx.mouse_cap&1==1
    if down and not previous then
      for _,b in ipairs(hit) do
        if gfx.mouse_x>=b.x and gfx.mouse_x<=b.x+b.w and gfx.mouse_y>=b.y and gfx.mouse_y<=b.y+30 then
          local ok,err=pcall(b.fn); if not ok then R.MB(tostring(err),'Composer',0) end
          break
        end
      end
    end
    previous=down; gfx.update(); R.defer(loop)
  end
  loop()
end
open()
