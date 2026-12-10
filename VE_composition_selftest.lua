local dir=debug.getinfo(1,'S').source:sub(2):match('^(.*[/\\])') or './'
local M=dofile(dir..'VE_composition.lua')
local D=dofile(dir..'VE_core.lua')
local temp=os.tmpname()
os.remove(temp)
local framePath=temp..'_frames.csv'
local notePath=temp..'_notes.csv'
local function write(path,s)
  local f=assert(io.open(path,'w')); assert(f:write(s)); assert(f:close())
end
local function test()
  local fs={}
  local lines={'project_sec,note_index,centered_cents,render_cc1,render_cc11'}
  for k=0,99 do
    local t=k/100
    local cents=35*math.cos(2*math.pi*5*t)
    fs[#fs+1]={t=t,pitch=60+cents/100}
    lines[#lines+1]=table.concat({t,1,cents,75,k==82 and '42.000000' or '100.000000'},',')
  end
  local fit=assert(D.vibrato(fs,.01))
  assert(math.abs(fit.rate-5)<.2)
  write(framePath,table.concat(lines,'\n'))
  local hdr='start_sec,end_sec,start_qn,end_qn,midi_pitch,baseline_velocity,vibrato_hz,vibrato_cos_cents,vibrato_sin_cents,vibrato_origin_sec,vibrato_start_sec,vibrato_end_sec'
  write(notePath,hdr..'\n'..table.concat({0,1,0,2,60,80,fit.rate,fit.cos_coeff,fit.sin_coeff,fit.origin,fit.first,fit.last},',')..'\n1,2,2,4,64,85,,,,,,')
  local notes=M.load(framePath)
  local plan=M.plan(notes,{},function(q) return q end,.25)
  assert(plan[1].ch~=plan[2].ch and plan[1].finish==2.25)
  assert(M.sourceTime(.05,1,2)==.05 and math.abs(M.sourceTime(1.95,1,2)-.95)<1e-8)
  local bends={}
  M.expression(plan[1],function(t,k,v) if k=='bend' then bends[#bends+1]={t=t,v=v} end end)
  local crossings=0
  for i=2,#bends do
    if bends[i].t<1.8 and bends[i].v>8192 and bends[i-1].v<=8192 then crossings=crossings+1 end
  end
  assert(crossings==9,'Vibrato rate changed on a doubled-duration note')
  plan[1].edit.vibrato=0
  M.expression(plan[1],function(_,k,v) if k=='bend' then assert(math.abs(v-8192)<65) end end)
  -- Preserve recorded timestamps and use the analysis range rather than 2 semitones.
  do
    local p={s=2,e=2.1,finish=2.1,bendMode='Centered',edit={},n={
      start_sec=1,end_sec=1.1,midi_pitch=60,bendRange=12,
      frames={{project_sec=1.004,accepted_midi=60.6,centered_cents=60,render_cc7=40},
        {project_sec=1.014,accepted_midi=60.9,centered_cents=90,render_cc7=70}}}}
    local function collect()
      local events={}
      M.expression(p,function(t,k,v)
        if k=='bend' then events[#events+1]={t=t,v=v} end
      end)
      return events
    end
    local bends=collect()
    assert(#bends==2 and bends[1].v==8602 and bends[2].v==8806)
    assert(math.abs(bends[1].t-2)<1e-8 and math.abs(bends[2].t-2.014)<1e-8)
    p.responses={[7]=M.points({0,10,127})}
    local edited=collect()
    for i,v in ipairs(bends) do assert(edited[i].t==v.t and edited[i].v==v.v) end
    p.bendMode='Off'
    assert(#collect()==0)
  end
  -- Wide bends saturate, rather than disappearing, and Raw mode maintains
  -- absolute pitch when a new base note begins. Cover cached and edited paths.
  do
    local P=dofile(dir..'VE_pitch.lua')
    local stats={}
    assert(P.encode(600,12,stats)==12288 and P.encode(-600,12,stats)==4096)
    assert(P.encode(600,2,stats)==16383 and P.encode(-600,2,stats)==0 and stats.clipped==2)
    assert(P.encode(0,12)==8192)
    local a={start_sec=0,end_sec=1,start_qn=0,end_qn=1,midi_pitch=60,bendRange=12,
      frames={{project_sec=.98,accepted_midi=65},{project_sec=.99,accepted_midi=65.5}}}
    local b={start_sec=1,end_sec=2,start_qn=1,end_qn=2,midi_pitch=72,bendRange=12,
      frames={{project_sec=1.01,accepted_midi=66.5},{project_sec=1.02,accepted_midi=67}}}
    local plans=M.plan({a,b},{},function(q) return q end,0)
    for _,q in ipairs(plans) do q.bendMode='Raw' end
    local function first(q)
      local v
      M.expression(q,function(_,k,value) if k=='bend' and not v then v=value end end)
      return v
    end
    assert(first(plans[1])==P.encode(500,12))
    assert(first(plans[2])==P.encode(-550,12))
    plans[2].edit.bend=.5
    assert(first(plans[2])==P.encode(-275,12))
    plans[2].edit.bend=1; plans[2].bendRange=2; plans[2].pitchStats={}
    assert(first(plans[2])==0 and plans[2].pitchStats.clipped>0)
  end
  -- A reused channel needs a literal reset even with a global response.
  local empty=plan[2]
  empty.responses={[7]=M.points({32,96})}
  empty.restore={[7]=100}
  local reset
  M.expression(empty,function(_,cc,v) if cc==7 then reset=v end end)
  assert(reset==100)
  local flat=M.plan(notes,{},function(q) return q end,0)
  assert(flat[1].ch==flat[2].ch)
  local switched=M.plan(notes,{},function(q) return q end,0,function() return 24 end)
  assert(switched[2].setup<switched[2].s and switched[2].ch~=switched[1].ch)
  -- Exercise the graphical action, project edit persistence and REAPER event calls.
  local calls,store={},{}
  local queue
  local function record(k,...) calls[k]=calls[k] or {}; table.insert(calls[k],{...}); return true end
  local R={
    EnumProjects=function() return 1 end,GetProjExtState=function(_,_,k) return 1,store[k] or '' end,
    SetProjExtState=function(_,_,k,v) store[k]=v end,GetSelectedTrack=function() return 3 end,
    TrackFX_GetFXName=function() return true,'Test patch' end,GetTrackGUID=function() return 'track' end,
    TimeMap2_QNToTime=function(_,q) return q end,CountTracks=function() return 1 end,
    GetTrack=function() return 2 end,CreateTrackSend=function() return 0 end,
    CreateNewMIDIItemInProj=function() return 4 end,GetActiveTake=function() return 5 end,
    MIDI_GetPPQPosFromProjTime=function(_,t) return 960*t end,defer=function(fn) queue=fn end,
    MB=function(message) error(message) end
  }
  for _,k in ipairs({'Undo_BeginBlock2','InsertTrackAtIndex','GetSetMediaTrackInfo_String','SetTrackSendInfo_Value','SetMediaItemInfo_Value','MIDI_DisableSort','MIDI_InsertNote','MIDI_InsertCC','MIDI_Sort','UpdateItemInProject','UpdateArrange','Undo_EndBlock2'}) do
    R[k]=function(...) return record(k,...) end
  end
  local G={mouse_cap=0,getchar=function() return 0 end,w=650,h=492,showmenu=function() return 14 end}
  for _,k in ipairs({'init','rect','drawstr','setfont','set','update','quit'}) do G[k]=function() end end
  reaper,gfx=R,G
  assert(loadfile(dir..'VE_Composer.lua'))(framePath)
  local function click(x,y)
    G.mouse_x,G.mouse_y,G.mouse_cap=x,y,1; queue(); G.mouse_cap=0; queue()
  end
  G.line=function() end
  click(358,282) -- first note, default CC11 lane
  click(59,413) -- edit the attack without touching the short dip late in the note
  assert(M.decodeCurve('0:100.0,10000:42.0')[2].y==42)
  local preserved=assert(M.decodeCurve(store[framePath..'|1/cc11']))
  local expected={}
  local recorded=plan[1]
  M.expression(recorded,function(t,k,v) if k==11 then expected[math.floor(t*100+.5)]=v end end)
  local current
  for k=0,199 do
    current=expected[k] or current
    if k>2 then assert(M.curveValue(preserved,k/200)==current,'First edit changed a distant frame') end
  end
  G.showmenu=function() return 1 end
  click(225,321) -- swell over the manually edited attack
  local swell=assert(M.decodeCurve(store[framePath..'|1/cc11']))
  assert(swell[1].y==preserved[1].y and swell[#swell].y==preserved[#preserved].y)
  assert(M.curveValue(swell,.5)>M.curveValue(preserved,.5))
  G.showmenu=function() return 14 end
  click(355,321) -- restore
  click(60,282) -- note tab
  click(500,117) -- second note in the piano roll
  click(52,374) -- output pitch, choose one semitone up
  click(530,450)
  assert(#calls.MIDI_InsertNote==2 and calls.MIDI_InsertNote[1][7]==60 and calls.MIDI_InsertNote[2][7]==65 and #calls.MIDI_InsertCC>10)
  assert(calls.SetTrackSendInfo_Value and next(store))
  G.line=function() end
  click(358,282) -- curves for selected note
  G.showmenu=function() return 3 end
  click(50,321) -- CC7 volume
  G.showmenu=function() return 1 end
  click(225,321) -- swell on a lane without recorded CC
  local swell=M.decodeCurve(store[framePath..'|2/cc7'])
  assert(swell[1].y==100 and swell[#swell].y==100 and M.curveValue(swell,.5)==114)
  G.showmenu=function() return 2 end
  click(225,321) -- accent supplies five editable points
  click(59,413) -- drag the first point near zero
  local saved=M.decodeCurve(store[framePath..'|2/cc7'])
  assert(#saved==5 and saved[2].y==82)
  click(126,400) -- insert between the first two points
  saved=M.decodeCurve(store[framePath..'|2/cc7'])
  assert(#saved==6 and saved[2].x>0 and saved[2].x<2500)
  assert(M.curveValue(M.decodeCurve('16,42,78,106,124'),.25)==42)
  local first=#calls.MIDI_InsertCC+1
  click(530,450)
  local values={}
  for i=first,#calls.MIDI_InsertCC do
    local event=calls.MIDI_InsertCC[i]
    if event[5]==0xB0 and event[7]==7 then
      assert(event[4]>=1920)
      values[#values+1]=event[8]
    end
  end
  assert(#values>20 and values[1]<20 and values[#values]==58)
  click(480,282) -- global velocity response
  local expectedPresets={{1,56,88,110,127},{32,48,64,80,96}}
  for choice=1,2 do
    G.showmenu=function() return choice end
    click(225,321)
    local curve=assert(M.decodeCurve(store[framePath..'|response/velocity']))
    assert(#curve==5)
    for i,p in ipairs(curve) do
      assert(p.y==expectedPresets[choice][i])
    end
  end
  click(355,321) -- identity
  click(335,365) -- add response point
  local response=M.decodeCurve(store[framePath..'|response/velocity'])
  assert(#response==3)
  click(530,450)
  local events=calls.MIDI_InsertNote
  assert(events[#events-1][8]==M.response(response,notes[1].baseline_velocity,1))
  assert(events[#events][8]==M.response(response,notes[2].baseline_velocity,1))
  assert(events[#events][8]~=notes[2].baseline_velocity)
  click(358,282)
  click(355,321) -- restore the recorded lane
  assert(store[framePath..'|2/cc7']=='')
  click(550,282) -- routing for second note
  local function input(value) R.GetUserInputs=function() return true,value end end
  click(60,349) -- enable drum kit
  input('36'); click(230,349)
  input('40'); click(420,349)
  input('12'); click(90,393)
  click(530,450)
  local command,played=events[#events-1],events[#events]
  assert(command[7]==12 and played[7]==40 and command[4]==played[4] and command[6]==played[6])
  input(''); click(420,349)
  click(530,450)
  assert(events[#events][7]==36)
  click(350,393) -- slide editor
  input('100 250'); click(70,392)
  local before=#events
  click(530,450)
  assert(#events==before+5) -- first note, command, three gates
  for i=before+3,before+4 do
    assert(events[i][5]==events[i+1][4] and events[i][7]==36)
  end
  click(310,391) -- back to routing
  input('36 42 36'); click(230,349)
  click(530,450)
  local kick,hat=events[#events-1],events[#events]
  assert(kick[7]==36 and hat[7]==42 and kick[4]==hat[4] and kick[5]==hat[5])
  assert(store[framePath..'|drum/64']=='36 42')
  input('38 46'); click(420,349)
  click(530,450)
  assert(events[#events-1][7]==38 and events[#events][7]==46)

  -- Reopen with a rising and falling vocal. MIDI key plus residual bend must
  -- reconstruct the same contour even where the unsplit bend would saturate.
  local rows={'project_sec,note_index,accepted_midi,centered_cents'}
  for k=0,99 do
    local semis=math.min(k/10,(99-k)/10,3)
    rows[#rows+1]=table.concat({1+k/100,2,64+semis,100*semis},',')
  end
  write(framePath,table.concat(rows,'\n'))
  store[framePath..'|drumMode']='0'
  store[framePath..'|bendMode']='Raw'
  store[framePath..'|2/slide']='First'
  R.GetUserFileNameForRead=function() return true,framePath end
  click(550,25)
  local firstNote,firstCC=#events+1,#calls.MIDI_InsertCC+1
  click(530,450)
  local expectedKeys={65,66,67,68,67,66,65}
  for i,pitch in ipairs(expectedKeys) do assert(events[firstNote+1+i][7]==pitch) end
  local wheel
  for i=firstCC,#calls.MIDI_InsertCC do
    local ev=calls.MIDI_InsertCC[i]
    if ev[5]==0xE0 and ev[4]>=1920 and ev[4]<=2880 then wheel=ev[7]+128*ev[8] end
  end
  assert(wheel==8192,'Vocal plateau should have a centered bend on its new key')

  -- Two button presses start two one-shots and stop the previous handle.
  click(500,117); click(550,282); click(350,393)
  local started,stopped,unique=0,nil,0
  R.GetResourcePath=function() return temp end
  R.RecursiveCreateDirectory=function() end
  R.genGuid=function() unique=unique+1; return tostring(unique) end
  R.PCM_Source_CreateFromFile=function(source) return source end
  R.Xen_StartSourcePreview=function(_,_,loop) assert(loop==false); started=started+1; return started end
  R.Xen_StopSourcePreview=function(id) stopped=id end
  local realOpen=io.open
  io.open=function(path,mode)
    if mode=='wb' and path:find('/preview-',1,true) then return io.tmpfile() end
    return realOpen(path,mode)
  end
  click(430,321); click(430,321)
  io.open=realOpen
  assert(started==2 and stopped==1)
  local slide=dofile(dir..'VE_reattack.lua')
  local vocal={start_sec=0,end_sec=.4,frames={}}
  for i,pitch in ipairs({60,60.55,60.58,60.7,61.2,61.48,61.3}) do
    vocal.frames[i]={project_sec=(i-1)*.04,accepted_midi=pitch}
  end
  local early=slide.detect(vocal,'First',15,M.vibrato)
  local late=slide.detect(vocal,'Threshold',15,M.vibrato)
  assert(#early==1 and #late==1 and early[1]<.04 and late[1]>.08)
  for _,f in ipairs(vocal.frames) do f.accepted_midi=121-f.accepted_midi end
  assert(math.abs(slide.detect(vocal,'First',15,M.vibrato)[1]-early[1])<1e-9)
  vocal.frames[3].accepted_midi=nil
  assert(#slide.detect(vocal,'First',15,M.vibrato)==0)
  local times=slide.times(early,.4,1.2,M.sourceTime)
  assert(math.abs(M.sourceTime(times[1],.4,1.2)-early[1])<1e-8)
  local wav=assert(io.tmpfile())
  slide.writePreview(wav,{.1,.25},.4)
  wav:seek('set')
  local data=wav:read('*a'); wav:close()
  assert(data:sub(1,4)=='RIFF' and string.unpack('<I4',data,41)==#data-44)
  assert(data:byte(45+2204)==128 and data:byte(45+2205)~=128)
  local points=M.points({5,20,35,80,35})
  local fit=M.fitCurve(points,2)
  assert(#fit==4)
  for _,pt in ipairs(points) do assert(math.abs(M.curveValue(fit,pt.x/10000)-pt.y)<=2) end
end
local ok,err=xpcall(test,debug.traceback)
os.remove(framePath); os.remove(notePath)
assert(ok,err)
local frames={}
for _,value in ipairs({10,95,102,102,102,108}) do
  frames[#frames+1]={render_cc1=value}
end
local phrase={{frames=frames}}
local edits={{curves={}}}
for _,curve in ipairs({false,M.points({32,48,64,80,96})}) do
  local anchor=M.spreadAnchor(phrase,edits,1,curve)
  assert(anchor==M.response(curve,102,0))
  assert(M.response(curve,102,0,3,anchor)==anchor)
end
local center=M.spreadAnchor(phrase,edits,1)
assert(M.response(nil,95,0,3,center)==81)
assert(M.response(nil,108,0,3,center)==120)
for i,value in ipairs({10,12,15}) do
  assert(M.response(nil,value,0,2,10)==({10,14,20})[i])
end
assert(M.response(nil,100,0,2,10)==127)
assert(M.response(nil,1,1,2,10)==1)
assert(M.response(nil,nil,0,2,10)==nil)
print('Cached reports, fitted vibrato, tempo scaling, channel allocation, persisted edits and graphical render passed.')
local filter=dofile(dir..'VE_bend.lua')()
assert(filter(0,35)==35 and filter(.01,120)==120)
assert(filter(.02,nil)==120 and math.abs(filter(.06,nil)-60)<.001)
assert(filter(.10,nil)==0)
assert(filter(.11,150)<60)
assert(filter(.16,150)<150) -- another gap starts recovery again
for k=17,22 do filter(k/100,150) end
assert(filter(.23,-35)==-35)

local P=dofile(dir..'VE_pitch.lua')
local shapes={}
local R={MIDI_CountEvts=function() return true,2,3 end,
 MIDI_GetCC=function(_,i) return true,false,false,0,i==1 and 0xB0 or 0xE0 end,
 MIDI_SetCCShape=function(_,i,shape) shapes[i]=shape; return true end,MIDI_Sort=function() end}
P.sampledBends(R,1)
assert(shapes[0]==0 and shapes[1]==nil and shapes[2]==0)
