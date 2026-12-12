-- @description Vocal Expression: Compose from a saved expression report
-- @version 0.5
local R=reaper
local dir=debug.getinfo(1,'S').source:sub(2):match('^(.*[/\\])')
local P=dofile(dir..'VE_pitch.lua')
local M=dofile(dir..'VE_composition.lua')
-- The inspector supplies its open report when launched as a module.
local slide=dofile(dir..'VE_reattack.lua')
local initial=...
local project=R.EnumProjects(-1,'')
local path,notes,index,edits,tail
local bendMode,profileSlot,responses,bendRange
local drumMode,drumMap
local spreads,anchors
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
local function drumKeys(input)
  local keys,seen={},{}
  for token in input:gmatch('%S+') do
    local key=tonumber(token)
    if not key or key%1~=0 or key<0 or key>127 then return nil,'Enter MIDI keys 0 to 127 separated by spaces.' end
    if not seen[key] then keys[#keys+1]=key; seen[key]=true end
  end
  if #keys>0 then return keys end
end
local function load(p)
  local ok,result,analysis=pcall(M.load,p)
  if not ok then R.MB(tostring(result),'Could not load expression',0); return end
  path,notes,index,edits=p,result,1,{}
  drumMode=get('drumMode')=='1'
  drumMap={}
  for pitch=0,127 do drumMap[pitch]=drumKeys(get('drum/'..pitch)) end
  bendMode=get('bendMode')
  if bendMode~='Raw' and bendMode~='Off' and bendMode~='Centered' then bendMode=analysis.bendMode or 'Centered' end
  bendRange=tonumber(get('bendRange')) or analysis.bendRange or 2
  bendRange=math.max(1,math.min(24,math.floor(bendRange+.5)))
  profileSlot=get('profileSlot')
  if profileSlot=='' then profileSlot=slots[1] end
  tail=math.max(0,math.min(2,tonumber(get('tail')) or 0))
  responses,spreads,anchors={},{},{}
  for _,key in ipairs({'velocity',1,11,7}) do
    spreads[key]=math.max(0,math.min(16,tonumber(get('spread/'..key)) or 1))
  end
  for _,key in ipairs({'velocity',1,11,7}) do responses[key]=M.decodeCurve(get('response/'..key)) end
  for i=1,#notes do
    local v,b,a,p,vel=get(i):match('^([%d%.]+),([%d%.]+),(%a+),([%-]?%d+),(%d+)$')
    notes[i].headCents,notes[i].tailCents=M.gesture(notes[i])
    edits[i]={vibrato=tonumber(v) or 1,bend=tonumber(b) or 1,art=a or 'auto',transpose=tonumber(p) or 0,velocity=tonumber(vel) or notes[i].baseline_velocity}
    edits[i].command=tonumber(get(i..'/command'))
    edits[i].drum=drumKeys(get(i..'/drum'))
    edits[i].curves={}
    local e,n=edits[i],notes[i]
    for _,f in ipairs(n.frames) do
      local pitch=f.accepted_midi
      if pitch and pitch>=0 and pitch<=127 and f.project_sec>=n.start_sec and f.project_sec<=n.end_sec then
        n.pitchLow=math.min(n.pitchLow or pitch,pitch)
        n.pitchHigh=math.max(n.pitchHigh or pitch,pitch)
      end
    end
    e.defaultFit=analysis.bestFit
    e.fitted={}
    e.slide=get(i..'/slide')
    e.margin=tonumber(get(i..'/margin')) or 15
    e.manual=get(i..'/boundaries')
    local lanes={1,11,7}
    local custom=n.selected_cc
    if custom and custom>0 and custom~=1 and custom~=7 and custom~=11 then lanes[#lanes+1]=custom end
    for _,cc in ipairs(lanes) do
      local stored=get(i..'/cc'..cc)
      edits[i].curves[cc]=M.decodeCurve(stored)
      if analysis.bestFit and stored=='' then
        edits[i].curves[cc]=M.recordedFit(n.frames,n.start_sec,n.end_sec,function(f) return f.project_sec end,
          function(f) return M.controller(n,f,cc) end)
        e.fitted[cc]=e.curves[cc]~=nil
      end
    end
  end
  for _,key in ipairs({'velocity',1,11,7}) do
    anchors[key]=M.spreadAnchor(notes,edits,key,responses[key])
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
  return ({'C','C#','D','Eb','E','F','F#','G','Ab','A','Bb','B'})[p%12+1]..math.floor(p/12-1)
end
local function articulation(n,edit)
  if edit.art=='auto' then return M.articulation(n) or 'sustain' end
  return edit.art
end
local function outputKeys(n,e,source)
  source=math.max(0,math.min(127,source or n.midi_pitch))
  if drumMode then
    local mapped=e.drum or drumMap[source]
    if mapped then return mapped end
  end
  return {math.max(0,math.min(127,source+e.transpose))}
end
local function chooseKeys(title,current,apply)
  local ok,input=R.GetUserInputs(title,1,'MIDI keys separated by spaces (blank clears)',table.concat(current or {},' '))
  if not ok then return end
  local keys,err=drumKeys(input)
  if err then R.MB(err,title,0); return end
  apply(keys)
end
local function choosePitch(title,current,apply)
  local ok,value=R.GetUserInputs(title,1,'MIDI pitch 0-127 (blank clears)',tostring(current or ''))
  if not ok then return end
  if value=='' then apply(nil); return end
  local pitch=tonumber(value)
  if pitch and pitch%1==0 and pitch>=0 and pitch<=127 then apply(pitch)
  else R.MB('Enter a whole MIDI pitch from 0 to 127.',title,0) end
end
local function boundaries(n,e)
  if e.slide=='Manual' then
    if e.cachedManual~=e.manual then
      local offsets={}
      for ms in e.manual:gmatch('%S+') do offsets[#offsets+1]=tonumber(ms)/1000 end
      e.manualOffsets,e.manualTargets=offsets,slide.manualPitches(n,offsets,M.vibrato)
      e.cachedManual=e.manual
    end
    return e.manualOffsets,e.manualTargets
  elseif e.slide=='First' or e.slide=='Threshold' then
    if e.cachedMode~=e.slide or e.cachedMargin~=e.margin then
      e.detected,e.targets=slide.detect(n,e.slide,e.margin,M.vibrato)
      e.cachedMode,e.cachedMargin=e.slide,e.margin
    end
    return e.detected,e.targets
  end
  return {}
end
local function segments(n,e)
  local offsets,targets=boundaries(n,e)
  local first=n.midi_pitch
  if #offsets>0 then
    if e.firstBoundary~=offsets[1] then
      e.firstPitch=slide.manualPitches(n,{0,offsets[1]},M.vibrato)[1]
      e.firstBoundary=offsets[1]
    end
    first=e.firstPitch
  end
  local result={{offset=0,source=first,keys=outputKeys(n,e,first)}}
  for i,t in ipairs(offsets) do
    result[#result+1]={offset=t,source=targets[i],keys=outputKeys(n,e,targets[i])}
  end
  return result
end
local function splits(n,e,duration)
  return slide.times(boundaries(n,e),n.end_sec-n.start_sec,duration,M.sourceTime)
end
local preview
local function stopPreview()
  if not preview then return end
  if preview.id then
    R.Xen_StopSourcePreview(preview.id)
    os.remove(preview.file)
  else
    os.remove(preview.file..'.play')
  end
  preview=nil
end
local function playPreview(filename)
  stopPreview()
  if R.Xen_StartSourcePreview and R.Xen_StopSourcePreview then
    local source=assert(R.PCM_Source_CreateFromFile(filename),'Could not open the rhythm preview.')
    local id=R.Xen_StartSourcePreview(source,1,false)
    assert(id and id>=0,'Could not start the rhythm preview.')
    preview={id=id,file=filename}
  else
    local function arg(s) return '"'..s:gsub('"','\\"')..'"' end
    local command
    if R.GetOS():match('Win') then
      -- SoundPlayer uses the Windows desktop output and plays the WAV once.
      local wave="'"..filename:gsub("'","''").."'"
      local script=[[
        $marker=$wave+'.play'
        $player=New-Object System.Media.SoundPlayer $wave
        try {
          if ([IO.File]::Exists($marker)) {
            $player.Load()
            $seconds=([IO.FileInfo]$wave).Length/22050.0
            if ([IO.File]::Exists($marker)) {
              $player.Play()
              $clock=[Diagnostics.Stopwatch]::StartNew()
              while ($clock.Elapsed.TotalSeconds -lt $seconds -and [IO.File]::Exists($marker)) { Start-Sleep -Milliseconds 15 }
            }
          }
        } finally { $player.Stop(); $player.Dispose(); [IO.File]::Delete($marker); [IO.File]::Delete($wave) }
      ]]
      command='powershell.exe -NoProfile -NonInteractive -WindowStyle Hidden -Command '..arg('$wave='..wave..'; '..script)
    else
      command='/bin/sh '..arg(dir..'VE_preview.sh')..' '..arg(filename)
    end
    assert(io.open(filename..'.play','wb')):close()
    preview={file=filename}
    assert(R.ExecProcess(command,-2),'Could not launch the rhythm preview.')
  end
end
if R.atexit then R.atexit(stopPreview) end
local function render()
  local dest=destination()
  local plan=M.plan(notes,edits,function(q) return R.TimeMap2_QNToTime(project,q) end,tail,function(n,edit)
    return mapped(dest,articulation(n,edit))
  end)
  local pitchStats={}
  local start,finish=plan[1].setup,plan[1].finish
  for _,p in ipairs(plan) do
    p.responses,p.spreads,p.anchors=responses,spreads,anchors
    p.bendMode=bendMode; p.bendRange=bendRange; p.pitchStats=pitchStats
    finish=math.max(finish,p.finish)
    p.pitch=p.n.midi_pitch+p.edit.transpose
    assert(not p.edit.command or p.edit.command~=p.key,'Command note collides with keyswitch.')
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
    local restore={}
    for _,p in ipairs(plan) do
      p.restore=restore[p.ch]
      local key=p.key
      if key then note(p.setup,math.min(p.e,p.s+.025),p.ch,key,64) end
      local parts=segments(p.n,p.edit)
      local offsets={}
      for i=2,#parts do offsets[#offsets+1]=parts[i].offset end
      local times=slide.times(offsets,p.n.end_sec-p.n.start_sec,p.e-p.s,M.sourceTime)
      local function gate(time,part)
        local shift=drumMode and part.source-p.n.midi_pitch or part.keys[1]-p.pitch
        return {time=time,tick=math.floor(ppq(time)+.5),keys=part.keys,shift=shift}
      end
      local gates={gate(p.s,parts[1])}
      local endTick=math.floor(ppq(p.e)+.5)
      for i,elapsed in ipairs(times) do
        local g=gate(p.s+elapsed,parts[i+1])
        if g.tick>=gates[1].tick and g.tick<endTick then
          if gates[#gates].tick==g.tick then
            g.time=gates[#gates].time; gates[#gates]=g
          else gates[#gates+1]=g end
        end
      end
      -- Rebase the unclipped vocal bend whenever a new MIDI key takes over.
      local gateIndex,lastCents=1,0
      local function bendAt(t,cents,shift)
        local v=P.encode(cents-100*shift,bendRange,pitchStats)
        assert(R.MIDI_InsertCC(take,false,false,ppq(t),0xE0,p.ch,v%128,v//128))
      end
      local function advance(tick,incoming)
        while gates[gateIndex+1] and gates[gateIndex+1].tick<=tick do
          local old=gates[gateIndex]
          gateIndex=gateIndex+1
          local g=gates[gateIndex]
          if g.shift~=old.shift and (g.tick<tick or not incoming) then bendAt(g.time,lastCents,g.shift) end
        end
      end
      M.expression(p,function(t,k,v)
        assert(R.MIDI_InsertCC(take,false,false,ppq(t),0xB0,p.ch,k,v))
      end,function(t,cents)
        advance(math.floor(ppq(t)+.5),true)
        lastCents=cents
        bendAt(t,cents,gates[gateIndex].shift)
      end)
      if bendMode~='Off' then advance(endTick,false) end
      restore[p.ch]={}
      for cc in pairs(p.edit.curves) do restore[p.ch][cc]=({[1]=0,[11]=127,[7]=100})[cc] end
      if p.edit.command then note(p.s,math.min(p.e,p.s+.025),p.ch,p.edit.command,64) end
      local velocity=M.response(responses.velocity,p.edit.velocity,1,spreads.velocity,anchors.velocity)
      for i,g in ipairs(gates) do
        local stop=gates[i+1] and gates[i+1].time or p.finish
        for _,pitch in ipairs(g.keys) do
          assert(pitch~=p.key and pitch~=p.edit.command,'Played pitch collides with a command note or keyswitch.')
          note(g.time,stop,p.ch,pitch,velocity)
        end
      end
    end
    R.MIDI_Sort(take)
    P.sampledBends(R,take)
    R.UpdateItemInProject(item)
    R.UpdateArrange()
  end,debug.traceback)
  if not ok and track then R.DeleteTrack(track) end
  R.Undo_EndBlock2(project,ok and 'VE: render cached composition' or 'VE: cancel composition',-1)
  assert(ok,err)
  if (pitchStats.clipped or 0)>0 then
    R.MB(string.format('%d bend samples exceeded +/- %d semitones (peak %.2f semitones) and were saturated. Increase the range in both VE and the instrument.',pitchStats.clipped,bendRange,pitchStats.peak/100),'Vocal Expression: pitch range',0)
  end
end
local function open()
  local hit,previous={},false
  local mapArt='sustain'
  local pageSize=8
  local tab='Note'
  local showPitch=true
  local cc,drag=11,nil
  local globalKey='velocity'
  local laneNames={[1]='CC1 Dynamics',[11]='CC11 Expression',[7]='CC7 Volume'}
  local bg={.065,.085,.10}
  local surface={.105,.14,.16}
  local control={.16,.21,.23}
  local mint={.46,.88,.76}
  local ink={.90,.94,.94}
  local soft={.65,.73,.74}
  local function box(x,y,w,h,c)
    gfx.set(table.unpack(c)); gfx.rect(x,y,w,h,1)
  end
  local function text(x,y,s,c,size)
    gfx.setfont(1,'Arial',size or 15); gfx.set(table.unpack(c or ink))
    gfx.x,gfx.y=x,y; gfx.drawstr(s)
  end
  local function target(x,y,w,h,fn)
    hit[#hit+1]={x=x,y=y,w=w,h=h,fn=fn}
  end
  local function button(x,y,w,s,fn,accent)
    box(x,y,w,30,accent and mint or control)
    text(x+8,y+6,s,accent and bg or ink)
    target(x,y,w,30,fn)
  end
  local function roll(y,h,w)
    local first=((index-1)//pageSize)*pageSize+1
    local last=math.min(#notes,first+pageSize-1)
    local left,right=65,w-16
    local t0,t1=notes[first].start_sec,notes[last].end_sec
    local function X(t) return left+(right-left)*(t-t0)/(t1-t0) end
    local low,high=127,0
    local used,visible={},{}
    local hasContour=false
    for i=first,last do
      local n=notes[i]
      if showPitch and n.pitchLow then
        local transpose=edits[i].transpose
        low=math.min(low,math.floor(n.pitchLow+transpose))
        high=math.max(high,math.ceil(n.pitchHigh+transpose))
        hasContour=true
      end
      visible[i]=segments(n,edits[i])
      for _,part in ipairs(visible[i]) do
        for _,p in ipairs(part.keys) do
          low,high=math.min(low,p),math.max(high,p); used[p]=true
        end
      end
    end
    low=math.max(0,low-1); high=math.min(127,high+1)
    local rows={}
    for p=high,low,-1 do
      if hasContour or high-low<=15 or used[p] then rows[#rows+1]=p end
    end
    local rh=h/#rows
    local ypos={}
    local black={[1]=true,[3]=true,[6]=true,[8]=true,[10]=true}
    for j,p in ipairs(rows) do
      local yy=y+(j-1)*rh
      ypos[p]=yy
      box(16,yy,left-17,rh-1,black[p%12] and control or {.72,.78,.78})
      if rh>=12 or (used[p] and rh>=9) then text(21,yy+math.max(0,(rh-14)/2),pitchName(p),black[p%12] and ink or bg,math.max(9,math.min(14,rh-1))) end
      box(left,yy,right-left,math.max(1,rh-1),black[p%12] and {.085,.112,.13} or surface)
    end
    for j=0,3 do
      local t=t0+(t1-t0)*j/4
      box(X(t),y,1,h,control); text(X(t)+2,y+h+2,string.format('%.2fs',t),soft,12)
    end
    for i=first,last do
      local n=notes[i]
      for j,part in ipairs(visible[i]) do
        local x=X(n.start_sec+part.offset)
        local nextPart=visible[i][j+1]
        local width=math.max(1,X(nextPart and n.start_sec+nextPart.offset or n.end_sec)-x)
        for _,p in ipairs(part.keys) do
          local yy=ypos[p]
          box(x,yy+1,math.max(1,width-1),math.max(1,rh-2),i==index and mint or {.31,.52,.57})
          if width>35 and rh>=15 then text(x+4,yy+(rh-14)/2,pitchName(p),i==index and bg or ink,13) end
          target(x,yy,width,rh,function() index=i; if tab=='Instrument' then tab='Note' end end)
        end
      end
    end
    if hasContour then
      gfx.set(1,.77,.21)
      for i=first,last do
        local n=notes[i]
        local lastX,lastY,lastTime
        for _,f in ipairs(n.frames) do
          local pitch=f.accepted_midi
          local t=f.project_sec
          if pitch and pitch>=0 and pitch<=127 and t>=n.start_sec and t<=n.end_sec then
            local x=X(t)
            local displayed=math.max(0,math.min(127,pitch+edits[i].transpose))
            local yy=y+(high-displayed+.5)*rh
            if lastTime and t>lastTime and t-lastTime<=.100001 then
              gfx.line(lastX,lastY,x,yy,1)
            else
              gfx.rect(x,yy,1,1,1)
            end
            lastX,lastY,lastTime=x,yy,t
          else lastTime=nil end
        end
      end
    end
  end
  local function draw()
    hit={}
    local w,h=gfx.w,gfx.h
    box(0,0,w,h,bg)
    if w<610 or h<480 then text(16,16,'Resize the composer to at least 610 x 480.'); return end
    local n,e=notes[index],edits[index]
    local dest=destination()
    text(16,12,'Expression Composer',ink,22)
    button(w-136,10,120,'Open report...',choose)
    text(16,48,'Melody',mint,18)
    button(98,44,140,showPitch and 'Pitch line: on' or 'Pitch line: off',function() showPitch=not showPitch end)
    button(w-292,44,52,'Prev',function() index=math.max(1,index-1) end)
    button(w-234,44,52,'Next',function() index=math.min(#notes,index+1) end)
    button(w-176,44,160,pageSize..' notes per page',function() pageSize=menu({4,8,16},pageSize) or pageSize end)
    local rollHeight=math.min(270,h-330)
    roll(83,rollHeight,w)
    local y=83+rollHeight+24
    button(16,y,78,'Note',function() tab='Note' end,tab=='Note')
    button(100,y,198,'Instrument setup',function() tab='Instrument' end,tab=='Instrument')
    button(304,y,90,'Curves',function() tab='Curves' end,tab=='Curves')
    button(400,y,105,'Global curves',function() tab='Global' end,tab=='Global')
    button(511,y,87,'Routing',function() tab='Routing' end,tab=='Routing')
    box(16,y+36,w-32,126,surface)
    if tab=='Note' then
      text(26,y+42,string.format('%s    |    Note %d of %d    |    %.2f to %.2f s',pitchName(n.midi_pitch+e.transpose),index,#notes,n.start_sec,n.end_sec),ink,17)
      local width=(w-74)/4
      local function field(i,label,value,fn)
        local x=26+(i-1)*(width+8)
        text(x,y+73,label,soft,13); button(x,y+90,width,value,fn)
      end
      field(1,'Output pitch',pitchName(n.midi_pitch+e.transpose),function()
        local choices={}
        for p=math.max(0,n.midi_pitch-12),math.min(127,n.midi_pitch+12) do choices[#choices+1]=pitchName(p) end
        local v=menu(choices,pitchName(n.midi_pitch+e.transpose))
        for j,name in ipairs(choices) do if name==v then e.transpose=math.max(0,n.midi_pitch-12)+j-1-n.midi_pitch; save(); break end end
      end)
      field(2,'Velocity',tostring(e.velocity),function()
        local choices={n.baseline_velocity}
        for _,v in ipairs({16,32,48,64,80,96,112,127}) do if v~=n.baseline_velocity then choices[#choices+1]=v end end
        e.velocity=menu(choices,e.velocity) or e.velocity
        anchors.velocity=M.spreadAnchor(notes,edits,'velocity',responses.velocity)
        save()
      end)
      field(3,'Pitch movement',math.floor(e.bend*100)..'%',function() e.bend=menu({0,.5,1,1.5,2},e.bend) or e.bend; save() end)
      if n.vibrato_cos_cents then
        field(4,'Vibrato depth',math.floor(e.vibrato*100)..'%',function() e.vibrato=menu({0,.5,1,1.5,2},e.vibrato) or e.vibrato; save() end)
      else text(26+3*(width+8),y+94,'No fitted vibrato',soft) end
      button(26,y+126,205,'Articulation: '..(e.art=='auto' and ('Auto / '..(M.articulation(n) or 'sustain')) or e.art),function() e.art=menu(labels,e.art) or e.art; save() end)
      local function edge(v) return v and string.format('%+.0fc',v) or '--' end
      text(244,y+133,'Entry '..edge(n.headCents)..'    Ending '..edge(n.tailCents)..(n.vibrato_hz and string.format('    Vibrato %.1f Hz',n.vibrato_hz) or ''),soft)
    elseif tab=='Slide' then
      local mode=e.slide~='' and e.slide or 'Off'
      button(26,y+44,144,'Split: '..mode,function()
        local choice=menu({'Off','First','Threshold','Manual'},mode)
        if choice then e.slide=choice; set(index..'/slide',choice) end
      end)
      button(178,y+44,148,'Threshold: '..e.margin..' cents',function()
        local ok,v=R.GetUserInputs('Slide threshold',1,'Cents past semitone boundary (0-49)',tostring(e.margin))
        if not ok then return end
        v=tonumber(v)
        if not v or not(v>=0 and v<=49) then R.MB('Enter 0 to 49 cents.','Slide threshold',0); return end
        e.margin=v; set(index..'/margin',tostring(v))
      end)
      button(334,y+44,195,'Preview noise rhythm',function()
        local duration=R.TimeMap2_QNToTime(project,n.end_qn)-R.TimeMap2_QNToTime(project,n.start_qn)
        local folder=R.GetResourcePath()..'/VocalExpressionReports'
        R.RecursiveCreateDirectory(folder,0)
        local filename=folder..'/preview-'..R.genGuid()..'.wav'
        local f=assert(io.open(filename,'wb'))
        local ok,err=pcall(slide.writePreview,f,splits(n,e,duration),duration)
        local closed,msg=f:close()
        if not ok or not closed then os.remove(filename); error(err or msg) end
        local played,message=pcall(playPreview,filename)
        if not played then os.remove(filename..'.play'); os.remove(filename); error(message) end
      end)
      local offsets=boundaries(n,e)
      local positions={}
      for _,t in ipairs(offsets) do positions[#positions+1]=string.format('%.3f',1000*t) end
      box(26,y+105,w-52,6,control)
      for _,t in ipairs(offsets) do box(26+(w-52)*t/(n.end_sec-n.start_sec),y+102,2,12,mint) end
      text(26,y+86,string.format('Note %d    %d splits    Source offsets in ms',index,#positions),ink)
      button(26,y+116,220,'Edit boundaries...',function()
        local ok,input=R.GetUserInputs('Manual slide boundaries',1,'Source ms separated by spaces',table.concat(positions,' '))
        if not ok then return end
        local prev=0
        for token in input:gmatch('%S+') do
          local ms=tonumber(token)
          if not ms or not(ms>prev and ms<(n.end_sec-n.start_sec)*1000) then
            R.MB('Use increasing offsets strictly inside the note.','Manual slide boundaries',0); return
          end
          prev=ms
        end
        e.slide,e.manual='Manual',input
        set(index..'/slide',e.slide); set(index..'/boundaries',input)
      end)
      button(255,y+116,120,'Back to routing',function() tab='Routing' end)
    elseif tab=='Routing' then
      button(282,y+114,240,'Pitch-slide reattack...',function() tab='Slide' end)
      local pitch=n.midi_pitch
      text(26,y+42,string.format('Note %d    Input %s (%d)    Output keys %s',index,pitchName(pitch),pitch,table.concat(outputKeys(n,e),' ')),ink)
      button(26,y+70,148,drumMode and 'Drum kit: on' or 'Drum kit: off',function()
        drumMode=not drumMode; set('drumMode',drumMode and '1' or '0')
      end)
      button(182,y+70,170,'Map input: '..(drumMap[pitch] and table.concat(drumMap[pitch],' ') or 'pass through'),function()
        chooseKeys('All occurrences of '..pitchName(pitch),drumMap[pitch],function(v)
          drumMap[pitch]=v; set('drum/'..pitch,table.concat(v or {},' '))
        end)
      end)
      button(360,y+70,200,'Note override: '..(e.drum and table.concat(e.drum,' ') or 'use map'),function()
        chooseKeys('Drum keys for selected note',e.drum,function(v)
          e.drum=v; set(index..'/drum',table.concat(v or {},' '))
        end)
      end)
      button(26,y+114,245,'Command at onset: '..(e.command or 'off'),function()
        choosePitch('Command pitch for selected note',e.command,function(v)
          e.command=v; set(index..'/command',tostring(v or ''))
        end)
      end)
    elseif tab=='Curves' or tab=='Global' then
      local x,gy,gw,gh=58,y+84,w-91,62
      local global=tab=='Global'
      local key=global and globalKey or cc
      local bank=global and responses or e.curves
      local minimum=key=='velocity' and 1 or 0
      local function persist()
        if not global then e.fitted[key]=false end
        set(global and ('response/'..key) or (index..'/cc'..key),(e.defaultFit and not global and not bank[key]) and 'recorded' or M.encodeCurve(bank[key]))
        anchors[key]=M.spreadAnchor(notes,edits,key,responses[key])
      end
      local dst=R.TimeMap2_QNToTime(project,n.end_qn)-R.TimeMap2_QNToTime(project,n.start_qn)
      local function sample(u,elapsed)
        if global then return math.floor(minimum+(127-minimum)*u+.5) end
        local t=n.start_sec+M.sourceTime(elapsed or dst*u,n.end_sec-n.start_sec,dst)
        local a,b=1,#n.frames
        while a<b do local m=(a+b)//2
          if (n.frames[m].project_sec+n.frames[m+1].project_sec)/2<=t then a=m+1 else b=m end
        end
        return M.controller(n,n.frames[a],cc,nil,u)
      end
      local function captureCurve(valueAt)
        -- Preserve the recorded lane at the same times used by the MIDI renderer.
        local points={}
        local function capture(x,u,elapsed)
          points[#points+1]={x=x,y=math.floor(valueAt(u,elapsed)+.5)}
        end
        local hop=n.hop or .01
        if dst<=10000*hop then
          for k=0,math.ceil(dst/hop)-1 do
            local elapsed=k*hop
            local u=elapsed/dst
            local x=math.floor(10000*u+.5)
            if x<10000 then capture(x,u,elapsed) end
          end
        else
          -- The saved curve format has 10,001 distinct horizontal positions.
          for x=0,9999 do capture(x,x/10000) end
        end
        capture(10000,1)
        return points
      end
      button(26,y+44,162,laneNames[key] or 'Note velocity',function()
        local choices={laneNames[1],laneNames[11],laneNames[7]}
        if global then table.insert(choices,1,'Note velocity') end
        local name=menu(choices,laneNames[key] or 'Note velocity')
        if name=='Note velocity' then globalKey='velocity' end
        for k,v in pairs(laneNames) do
          if v==name then if global then globalKey=k else cc=k end end
        end
      end)
      button(194,y+44,128,'Shape...',function()
        local shapes=global and {Lift={minimum,56,88,110,127},Compress={32,48,64,80,96}} or
          {Accent={124,82,72,68,58},['Fade out']={116,96,66,36,4}}
        local shape=menu(global and {'Lift','Compress'} or {'Swell','Accent','Fade out','Best fit from recording'})
        if shape=='Best fit from recording' then
          local missing=false
          local points=captureCurve(function(u,elapsed)
            local v=sample(u,elapsed)
            if v==nil then missing=true end
            return v or 0
          end)
          if missing then R.MB('This lane has missing recorded values.','Best fit',0); return end
          bank[key]=M.fitCurve(points,2)
          persist()
        elseif shape=='Swell' then
          local original=bank[key]
          bank[key]=captureCurve(function(u,elapsed)
            local value=original and M.curveValue(original,u) or sample(u,elapsed) or 100
            local lift=math.min(value*.15,(127-value)*.5)
            return value+lift*math.sin(math.pi*u)^2
          end)
          persist()
        elseif shape then bank[key]=M.points(shapes[shape]); persist() end
      end)
      button(328,y+44,96,global and 'Identity' or 'Restore',function() bank[key]=nil; persist() end)
      local status=not global and e.fitted[key] and 'Best fit' or bank[key] and 'Edited' or sample(.5) and 'Recorded' or 'No recorded CC'
      if global then
        button(430,y+44,132,string.format('Spread: %gx',spreads[key]),function()
          local ok,input=R.GetUserInputs('Global spread',1,'Factor (0 to 16)',tostring(spreads[key]))
          if not ok then return end
          local factor=tonumber(input)
          if not (factor and factor>=0 and factor<=16) then
            R.MB('Enter a number from 0 to 16.','Global spread',0)
            return
          end
          spreads[key]=factor
          set('spread/'..key,tostring(factor))
        end)
        local u=math.max(0,math.min(1,(gfx.mouse_x-x)/gw))
        local input=math.floor(minimum+u*(127-minimum)+.5)
        status=string.format('In %d / Out %d',input,M.response(bank[key],input,minimum,spreads[key],anchors[key]))
      end
      local response=not global and responses[key]
      if not global and (response or spreads[key]~=1) then status='Gold: after global curve' end
      text(global and 572 or 435,y+51,status,soft,13)
      box(x,gy,gw,gh,bg); text(23,gy,'127',soft,12); text(35,gy+gh-13,tostring(minimum),soft,12)
      local points=bank[key]
      local function Y(v) return gy+gh*(1-(v-minimum)/(127-minimum)) end
      local function trace(edited,color,remap,spread)
        local last
        gfx.set(table.unpack(color))
        for i=0,100 do
          local u=i/100
          local v=edited and M.curveValue(edited,u) or sample(u)
          v=M.response(remap,v,minimum,spread,anchors[key])
          if v and last then gfx.line(x+gw*(i-1)/100,Y(last),x+gw*u,Y(v),1) end
          last=v
        end
      end
      text(x,gy+gh+1,global and tostring(minimum) or 'Start',soft,11)
      text(x+gw-22,gy+gh+1,global and '127' or 'End',soft,11)
      trace(nil,points and soft or mint)
      if points then
        trace(points,mint)
        for _,p in ipairs(points) do box(x+gw*p.x/10000-3,Y(p.y)-3,6,6,mint) end
      end
      if response or spreads[key]~=1 then trace(points,{1,.79,.35},response,spreads[key]) end
      target(x,gy,gw,gh,function()
        if not bank[key] then
          if global then bank[key]=M.points({minimum,127})
          elseif #n.frames==0 then
            bank[key]=M.points({100,100,100,100,100})
          else
            bank[key]=captureCurve(function(u,elapsed) return sample(u,elapsed) or 100 end)
          end
        end
        local pts=bank[key]
        local function pos() return math.max(0,math.min(10000,math.floor(10000*(gfx.mouse_x-x)/gw+.5))) end
        local at=pos()
        local i=1
        while i<#pts and pts[i+1].x<=at do i=i+1 end
        if pts[i+1] and pts[i+1].x-at<at-pts[i].x then i=i+1 end
        if math.abs(pts[i].x-at)*gw/10000>5 then
          if pts[i].x<at then i=i+1 end
          table.insert(pts,i,{x=at,y=minimum})
        end
        drag=function(finish)
          if i>1 and i<#pts then pts[i].x=math.max(pts[i-1].x+1,math.min(pts[i+1].x-1,pos())) end
          pts[i].y=math.max(minimum,math.min(127,math.floor(minimum+(1-(gfx.mouse_y-gy)/gh)*(127-minimum)+.5)))
          if finish then persist() end
        end
        drag(false)
      end)
    else
      text(26,y+42,'Destination: '..(profile(dest) or 'unrouted MIDI track'),ink,17)
      button(26,y+70,163,'Bend: '..bendMode,function() bendMode=menu({'Centered','Raw','Off'},bendMode) or bendMode; set('bendMode',bendMode) end)
      button(197,y+70,170,'Extra gate: '..math.floor(tail*1000+.5)..' ms',function()
        tail=(menu({0,50,100,250,500,1000,2000},tail*1000) or tail*1000)/1000; set('tail',tostring(tail))
      end)
      button(375,y+70,150,'Range: +/- '..bendRange,function()
        local ranges={}; for i=1,24 do ranges[i]=i end
        bendRange=menu(ranges,bendRange) or bendRange; set('bendRange',tostring(bendRange))
      end)
      if dest then
        button(26,y+122,145,mapArt,function() mapArt=menu({'sustain',table.unpack(M.labels)},mapArt) or mapArt end)
      local key=mapped(dest,mapArt)
      button(178,y+122,180,key and ('Switch: '..pitchName(key)..' ('..key..')') or 'Keyswitch: off',function()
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
      if dest then
        button(365,y+122,160,profileSlot,function() profileSlot=menu(slots,profileSlot) or profileSlot; set('profileSlot',profileSlot) end)
        text(26,y+103,'Keyswitch mapping',soft,13)
      else text(26,y+122,'Select an instrument track in REAPER to configure keyswitches.',soft) end
    end
    text(16,h-42,tab=='Global' and 'All notes: click to add a point, drag to reshape.' or tab=='Curves' and 'Note time: click to add a point, drag to reshape.' or tab=='Note' and 'Click a note to edit its expression.' or ('Match instrument bend range to +/- '..bendRange..' semitones.'),soft,14)
    button(w-199,h-49,183,'Render new MIDI take',render,true)
  end
  gfx.init('Vocal Expression Composer',840,590)
  local function loop()
    if R.EnumProjects(-1,'')~=project or gfx.getchar()<0 then gfx.quit(); return end
    draw()
    local down=gfx.mouse_cap&1==1
    if down and not previous then
      for _,b in ipairs(hit) do
        if gfx.mouse_x>=b.x and gfx.mouse_x<=b.x+b.w and gfx.mouse_y>=b.y and gfx.mouse_y<=b.y+b.h then
          local ok,err=pcall(b.fn); if not ok then R.MB(tostring(err),'Composer',0) end
          break
        end
      end
    end
    if drag then drag(not down); if not down then drag=nil end end
    previous=down; gfx.update(); R.defer(loop)
  end
  loop()
end
open()
