-- @description Vocal Expression: Expression inspector (v0.4)
-- @version 0.4
-- Stock REAPER gfx. Reports remain read-only; region edits have a live pitch preview.
local R=reaper
local function split(s)
  local a={}; for v in (s..','):gmatch('(.-),') do a[#a+1]=v end; return a
end
local function loadcsv(path)
  local f=assert(io.open(path,'r')); local h=split(assert(f:read('*l')):gsub('\r$','')); local rows={}
  for line in f:lines() do
    local vals=split(line:gsub('\r$','')); local row={}
    for i,k in ipairs(h) do local v=vals[i]; if v and v~='' then row[k]=tonumber(v) or v end end
    rows[#rows+1]=row
  end
  f:close(); return rows
end
local function clamp(x,a,b) return math.max(a,math.min(b,x)) end
local F,N,path,lo,hi,start,span,pmin,pmax,selected
local key,anchor,selecting,project
local reportRegions,reportForce,pending,status='',false,false,''
local previewMin,previewMax
local function parseRegions(value)
  local ranges={}
  for a,b in (value or ''):gmatch('([%d.]+),([%d.]+)') do
    ranges[#ranges+1]={tonumber(a),tonumber(b)}
  end
  table.sort(ranges,function(a,b) return a[1]<b[1] end)
  local merged={}
  for _,r in ipairs(ranges) do
    local last=merged[#merged]
    if last and r[1]<=last[2]+.000002 then last[2]=math.max(last[2],r[2])
    else merged[#merged+1]=r end
  end
  return merged
end
local function refreshPreview(value)
  local saved,original=parseRegions(value),parseRegions(reportRegions)
  local si,oi=1,1
  local function contains(ranges,i,t)
    while ranges[i] and ranges[i][2]<t-.000001 do i=i+1 end
    return ranges[i]~=nil and ranges[i][1]<=t+.000001,i
  end
  local accepted,added,removed=0,0,0
  pending=false
  previewMin,previewMax=pmin,pmax
  for _,f in ipairs(F) do
    local active,was=false,false
    if type(f.relative_sec)=='number' then
      active,si=contains(saved,si,f.relative_sec)
      was,oi=contains(original,oi,f.relative_sec)
    end
    local raw=type(f.raw_midi)=='number'
    f.preview_forced=active and raw
    f.preview_clear=was and not active and raw and not reportForce
    f.preview_midi=f.accepted_midi
    f.preview_confidence=f.guided_confidence
    if f.preview_forced then
      f.preview_midi=f.raw_midi
      f.preview_confidence=f.pitch_confidence
      previewMin=math.min(previewMin,f.preview_midi-1)
      previewMax=math.max(previewMax,f.preview_midi+1)
      accepted=accepted+1
      if not was and not reportForce then added=added+1 end
    end
    if f.preview_clear then removed=removed+1 end
  end
  pending=added>0 or removed>0
  status=string.format('Manual pitch frames: %d',accepted)
  if added>0 then status=status..string.format(' | New: %d',added) end
  if removed>0 then status=status..string.format(' | Clear pending: %d',removed) end
  if pending then status=status..' | Reanalyze before Compose' end
end
local function load(p)
  local f=loadcsv(p); assert(#f>1 and f[1].project_sec and f[1].dbfs,'Choose a native VE *_frames.csv report.')
  local n=loadcsv(p:gsub('_frames%.csv$','_notes.csv')); assert(#n>0 and n[1].midi_pitch,'Matching note report missing or invalid.')
  local min,max=127,0
  for _,a in ipairs(n) do min=math.min(min,a.midi_pitch); max=math.max(max,a.midi_pitch) end
  anchor,selecting,key=nil,false,nil
  reportRegions,reportForce='',false
  project=R.EnumProjects(-1,'')
  local meta=io.open(p:gsub('_frames%.csv$','_metadata.txt'),'r')
  if meta then
    local contents=meta:read('*a')
    key=contents:match('Raw pitch key: (%b{}_[%d%.%-]+_[%d%.]+)')
    reportRegions=contents:match('Raw pitch regions: ([^\r\n]*)') or ''
    local force=contents:match('Pitch settings %([^\r\n]*%): [^,\r\n]+,[^,\r\n]+,[^,\r\n]+,[^,\r\n]+,([^\r\n]+)')
    reportForce=tonumber(force)==1
    meta:close()
  end
  F,N,path=f,n,p; lo,hi=f[1].project_sec,f[#f].project_sec; start=lo; span=math.max(.01,hi-lo); pmin,pmax=min-3,max+3; selected=nil
  local value=''
  if key then local _,saved=R.GetProjExtState(project,'VE_RawPitch',key); value=saved or '' end
  refreshPreview(value)
end
local function choose()
  local ok,p=R.GetUserFileNameForRead(path or R.GetResourcePath()..'/VocalExpressionReports/','Open VE frame report','.csv')
  if ok then local good,err=pcall(load,p); if not good then R.MB(tostring(err),'VE Inspector',0) end end
end
local recent=R.GetExtState('VocalExpression','last_frames')
if recent~='' then pcall(load,recent) end
if not F then choose() end
if not F then return end
local colors={text={.88,.91,.94},muted={.59,.65,.72},grid={.22,.26,.31},raw={.94,.60,.25},guided={.32,.87,.70},macro={.40,.70,1},fast={.34,.88,.65},micro={.77,.56,1},cc1={.40,.70,1},cc11={.77,.56,1},white={.90,.92,.94}}
local function col(c,a) gfx.set(c[1],c[2],c[3],a or 1) end
local function text(x,y,s,c) col(c or colors.text); gfx.x=x; gfx.y=y; gfx.drawstr(tostring(s)) end
local function line(x,y,x2,y2,c,a) col(c,a); gfx.line(x,y,x2,y2,1) end
local function rect(x,y,w,h,c,a) col(c,a); gfx.rect(x,y,w,h,1) end
local function fmt(v,pattern) return type(v)=='number' and string.format(pattern or '%.2f',v) or '--' end
local function nearest(t) local a,b=1,#F; while a<b do local m=math.floor((a+b)/2); if F[m].project_sec<t then a=m+1 else b=m end end; if a>1 and math.abs(F[a-1].project_sec-t)<math.abs(F[a].project_sec-t) then a=a-1 end; return a end
local function zoom(factor,anchor)
  local old=span; span=clamp(span*factor,math.min(.15,hi-lo),hi-lo); start=clamp(start+anchor*(old-span),lo,hi-span)
end
local composerRequested=false
local buttons={}; local mouseprev=false; local drag=nil
local function button(x,y,w,label,fn)
  rect(x,y,w,25,{.19,.24,.30}); text(x+8,y+4,label); buttons[#buttons+1]={x=x,y=y,w=w,h=25,fn=fn}
end
local acousticView=false
local showraw=true; local autofit=false
local function saveRegion(clear)
  local function warn(msg) R.MB(msg,'Pitch acceptance',0) end
  if not key then return warn('Reanalyze with the pitch acceptance version and open its new report first.') end
  if project~=R.EnumProjects(-1,'') then return warn('Return to the project where you opened the report.') end
  local found=false
  for i=0,R.CountMediaItems(project)-1 do
    local item=R.GetMediaItem(project,i)
    local take=R.GetActiveTake(item)
    if take then
      local _,id=R.GetSetMediaItemTakeInfo_String(take,'GUID','',false)
      local takeKey=id..string.format('_%.9f_%.9f',R.GetMediaItemTakeInfo_Value(take,'D_STARTOFFS'),R.GetMediaItemTakeInfo_Value(take,'D_PLAYRATE'))
      if takeKey==key then found=true; break end
    end
  end
  if not found then return warn('The original vocal take must be active in this project.') end
  local value=''
  if clear then
    if R.MB('Clear all raw pitch regions for this take and offset?','Pitch acceptance',4)~=6 then return end
  else
    if not anchor then return warn('Click or drag over the frames to accept first.') end
    local a,b=math.min(anchor,selected),math.max(anchor,selected)
    local count=0
    for i=a,b do if F[i].raw_midi then count=count+1 end end
    if count==0 then return warn('No raw pitch in this selection. Lower minimum confidence and analyze again.') end
    local _,old=R.GetProjExtState(project,'VE_RawPitch',key)
    value=old..string.format('%.9f,%.9f;',F[a].relative_sec,F[b].relative_sec)
  end
  R.SetProjExtState(project,'VE_RawPitch',key,value)
  R.MarkProjectDirty(project)
  refreshPreview(value)
  anchor,selecting=nil,false
  -- draw() runs every defer cycle; no modal dialog or report reload is necessary.
  acousticView=false
end
local function draw()
  local W,H=gfx.w,gfx.h; rect(0,0,W,H,{.075,.09,.115}); gfx.setfont(1,'Arial',14)
  buttons={}; if W<710 or H<530 then text(12,12,'Resize the inspector to at least 710 x 530.'); return end
  buttons={}; button(10,8,70,'Open...',choose); button(86,8,52,'Fit',function() start=lo; span=hi-lo end); button(144,8,38,'+',function() zoom(.5,.5) end); button(188,8,38,'-',function() zoom(2,.5) end)
  button(232,8,104,showraw and 'Raw pitch: on' or 'Raw pitch: off',function() showraw=not showraw end)
  button(342,8,112,autofit and 'Pitch: local' or 'Pitch: global',function() autofit=not autofit end)
  if F[1].low_power then
    button(460,8,150,acousticView and 'Show expression' or 'Show acoustics',function() acousticView=not acousticView end)
  else acousticView=false end
  button(615,8,82,'Compose',function()
    if pending and R.MB('Pitch preview differs from this report. Reanalyze to apply it. Open Compose using the old report anyway?','Pitch acceptance',4)~=6 then return end
    composerRequested=true
  end)
  text(12,40,'Wheel: zoom | Right drag: pan | Left drag: select',colors.muted)
  button(W-285,36,131,'Accept raw',function() saveRegion(false) end)
  button(W-148,36,130,'Clear all regions',function() saveRegion(true) end)
  local x0,x1=104,W-18; local top=65; local bottom=H-90; local available=bottom-top; local weights={.11,.29,.20,.13,.14,.13}; local panels={}; local y=top
  for i,w in ipairs(weights) do local h=available*w; panels[i]={y=y,h=h-4}; y=y+h end
  local function X(t) return x0+(t-start)/span*(x1-x0) end
  local function Y(p,v,a,b) return p.y+p.h-5-clamp((v-a)/(b-a),0,1)*(p.h-10) end
  local a,b=math.max(1,nearest(start)-1),math.min(#F,nearest(start+span)+1)
  local function trace(p,k,min,max,c)
    local prevx,prevy
    for i=a,b do local f=F[i]; local v=f[k]; local x=X(f.project_sec)
      if type(v)=='number' and x>=x0 and x<=x1 then local yy=Y(p,v,min,max); if prevx then line(prevx,prevy,x,yy,c) else rect(x,yy,1,1,c) end; prevx,prevy=x,yy
      else prevx,prevy=nil,nil end
    end
  end
  for i,p in ipairs(panels) do rect(x0,p.y,x1-x0,p.h,{.115,.14,.175}); text(8,p.y+2,(acousticView and {'Flux','Centroid (Hz)','HNR (dB)','Band power','Events','Consonant'} or {'Peak env.','Pitch (MIDI)','Dynamics dB','Micro / trans.','CC preview','Confidence'})[i],colors.muted) end
  for j=0,8 do local t=start+span*j/8; local x=X(t); line(x,top,x,bottom,colors.grid); if j<8 then text(x+2,bottom+2,fmt(t,'%.2fs'),colors.muted) end end
  if acousticView then
    local peakFlux,peakBand=.001,.00001
    for i=a,b do
      peakFlux=math.max(peakFlux,F[i].spectral_flux or 0)
      peakBand=math.max(peakBand,F[i].low_power,F[i].mid_power,F[i].high_power)
    end
    trace(panels[1],'spectral_flux',0,peakFlux,colors.white)
    trace(panels[2],'centroid_hz',0,12000,colors.fast)
    trace(panels[3],'hnr_db',-20,60,colors.raw)
    for i,key in ipairs({'low_power','mid_power','high_power'}) do
      trace(panels[4],key,0,peakBand,({colors.macro,colors.fast,colors.raw})[i])
    end
    for i=a,b do
      local f=F[i]; local x=X(f.project_sec)
      if x>=x0 and x<=x1 and (f.acoustic_onset==1 or f.acoustic_offset==1) then
        local c=f.acoustic_offset==1 and colors.raw or f.rearticulation_event==1 and colors.micro or colors.fast
        line(x,panels[5].y,x,panels[5].y+panels[5].h,c)
      end
    end
    trace(panels[6],'consonant_score',0,1,colors.micro)
  else
  local peakmax=.001; for i=a,b do peakmax=math.max(peakmax,F[i].peak or 0) end
  local p=panels[1]; local mid=p.y+p.h/2
  -- Peak envelope, not a sample waveform. Bars show measured peak, symmetric only for display.
  for i=a,b do local f=F[i]; local x=X(f.project_sec); if x>=x0 and x<=x1 then local v=(f.peak or 0)/peakmax*(p.h/2-3); line(x,mid-v,x,mid+v,colors.muted,.65) end end
  p=panels[2]; local mn,mx=pmin,pmax
  if autofit then local l,h=127,0; for _,n in ipairs(N) do if n.end_sec>=start and n.start_sec<=start+span then l=math.min(l,n.midi_pitch); h=math.max(h,n.midi_pitch) end end; if h>=l then mn,mx=l-2,h+2 end end
  -- Keep manually accepted notes visible even outside the MIDI-derived pitch bounds.
  if autofit then
    for i=a,b do
      local f=F[i]
      if f.preview_forced then mn=math.min(mn,f.preview_midi-1); mx=math.max(mx,f.preview_midi+1) end
    end
  else mn,mx=previewMin,previewMax end
  local names={'C','C#','D','D#','E','F','F#','G','G#','A','A#','B'}
  for k=math.ceil(mn),math.floor(mx) do if mx-mn<19 or k%12==0 then local yy=Y(p,k,mn,mx); line(x0,yy,x1,yy,colors.grid,.7); text(70,yy-7,names[k%12+1]..(math.floor(k/12)-1),colors.muted) end end
  for _,n in ipairs(N) do if n.end_sec>=start and n.start_sec<=start+span then local l,r=clamp(X(n.start_sec),x0,x1),clamp(X(n.end_sec),x0,x1); local yy=Y(p,n.midi_pitch,mn,mx); if n.midi_pitch>=mn and n.midi_pitch<=mx then rect(l,yy-3,math.max(1,r-l),6,{.49,.57,.66},.8); if n.render_end_sec and math.abs(n.render_end_sec-n.end_sec)>.001 then local rr=clamp(X(n.render_end_sec),x0,x1); line(rr,yy-7,rr,yy+7,colors.micro); line(math.min(r,rr),yy+5,math.max(r,rr),yy+5,colors.micro) end end end end
  if showraw then trace(p,'raw_midi',mn,mx,colors.raw) end
  trace(p,'preview_midi',mn,mx,colors.guided)
  -- A solid marker strip distinguishes saved manual regions from normal guided pitch.
  for i=a,b do
    local f=F[i]
    if f.preview_forced or f.preview_clear then
      local prev,nextf=F[i-1],F[i+1]
      local left=prev and (prev.project_sec+f.project_sec)/2 or f.project_sec
      local right=nextf and (nextf.project_sec+f.project_sec)/2 or f.project_sec
      if right>=start and left<=start+span then
        local l,r=clamp(X(left),x0,x1),clamp(X(right),x0,x1)
        rect(l,p.y,math.max(2,r-l),4,f.preview_clear and colors.raw or colors.guided)
      end
    end
  end
  p=panels[3]; trace(p,'dbfs',-75,0,colors.raw); trace(p,'fast_dbfs',-75,0,colors.fast); trace(p,'macro_dbfs',-75,0,colors.macro); text(68,p.y+2,'0',colors.muted); text(55,p.y+p.h-17,'-75',colors.muted)
  p=panels[4]; line(x0,Y(p,0,-18,18),x1,Y(p,0,-18,18),colors.grid); trace(p,'micro_db',-18,18,colors.micro); trace(p,'transient_db',-18,18,colors.raw); text(65,p.y+2,'+18',colors.muted); text(65,p.y+p.h-16,'-18',colors.muted)
  p=panels[5]; trace(p,'render_cc1',0,127,colors.cc1); trace(p,'render_cc11',0,127,colors.cc11); trace(p,'render_cc7',0,127,colors.raw); if not F[a].render_cc1 and not F[a].render_cc11 and not F[a].render_cc7 then trace(p,'render_selected_cc',0,127,colors.white) end
  p=panels[6]; trace(p,'pitch_confidence',0,1,colors.raw); trace(p,'preview_confidence',0,1,colors.guided)
  end
  if anchor then
    local function px(i) return clamp(X(F[i].project_sec),x0,x1) end
    local l,r=px(math.min(anchor,selected)),px(math.max(anchor,selected))
    rect(l,top,math.max(2,r-l),bottom-top,colors.raw,.18)
  end
  local f=F[selected or (gfx.mouse_x>=x0 and gfx.mouse_x<=x1 and nearest(start+(gfx.mouse_x-x0)/(x1-x0)*span) or a)]
  if f then local x=X(f.project_sec); if x>=x0 and x<=x1 then line(x,top,x,bottom,colors.white,.65) end
    if acousticView then
      text(10,H-59,'Flux '..fmt(f.spectral_flux,'%.4f')..'   Centroid '..fmt(f.centroid_hz,'%.0f Hz')..'   HNR '..fmt(f.hnr_db,'%.1f dB')..'   Consonant '..fmt(f.consonant_score))
      text(10,H-40,'Bands: blue low / green mid / orange high     Events: green onset / orange offset / purple reattack',colors.muted)
      local n=N[f.note_index]
      if n then text(10,H-20,'Legato '..fmt(n.legato_score)..'   Staccato '..fmt(n.staccato_score)..'   Marcato '..fmt(n.marcato_score)..'   Slide '..fmt(n.portamento_score)..'   Reattack '..fmt(n.rearticulation_score)) end
    else
    text(10,H-59,'Time '..fmt(f.project_sec,'%.3fs')..'   Note '..fmt(f.note_index,'%d')..'   Raw '..fmt(f.raw_midi)..'   Accepted '..fmt(f.preview_midi)..(pending and '   Report-centered ' or '   Centered ')..fmt(f.centered_cents,'%.1f c'),colors.text)
    text(10,H-40,'RMS '..fmt(f.dbfs,'%.1f')..' dB   Macro '..fmt(f.macro_dbfs,'%.1f')..'   Micro '..fmt(f.micro_db,'%.1f')..' dB   CC1 '..fmt(f.render_cc1,'%d')..'   CC11 '..fmt(f.render_cc11,'%d')..'   CC7 '..fmt(f.render_cc7,'%d'),colors.text)
  end
  end
  if not acousticView and key and (pending or status~='Manual pitch frames: 0') then
    text(10,H-20,status,pending and colors.raw or colors.guided)
  elseif not acousticView then
  local n=f and f.note_index and N[f.note_index]; if n and n.observed_decay_drop_db then text(10,H-20,'Decay drop '..fmt(n.observed_decay_drop_db,'%.1f')..' dB   Rate '..fmt(n.observed_decay_rate_db_per_sec,'%.1f')..' dB/s   Release candidate '..fmt(n.release_candidate_sec,'%.3fs')..'   Render end '..fmt(n.render_end_sec,'%.3fs'),colors.muted) else text(10,H-20,'Orange: raw | Green: guided / fast | Blue: macro / CC1 | Purple: micro / CC11 / changed note end',colors.muted) end
  end
  local left=(gfx.mouse_cap&1)==1; local right=(gfx.mouse_cap&2)==2
  if left and not mouseprev then
    local clicked=false; for _,b in ipairs(buttons) do if gfx.mouse_x>=b.x and gfx.mouse_x<=b.x+b.w and gfx.mouse_y>=b.y and gfx.mouse_y<=b.y+b.h then b.fn(); clicked=true; break end end
    if not clicked and gfx.mouse_y>=top and gfx.mouse_y<=bottom and gfx.mouse_x>=x0 and gfx.mouse_x<=x1 then
      selected=nearest(start+(gfx.mouse_x-x0)/(x1-x0)*span)
      anchor=selected; selecting=true
    end
  end
  if selecting then
    selected=nearest(start+clamp((gfx.mouse_x-x0)/(x1-x0),0,1)*span)
    if not left then selecting=false end
  end
  mouseprev=left
  if right then if drag then start=clamp(drag.start-(gfx.mouse_x-drag.x)/(x1-x0)*span,lo,hi-span) else drag={x=gfx.mouse_x,start=start} end else drag=nil end
  if gfx.mouse_wheel~=0 then zoom(2^(-gfx.mouse_wheel/240),clamp((gfx.mouse_x-x0)/(x1-x0),0,1)); gfx.mouse_wheel=0 end
end
gfx.init('Vocal Expression Inspector v0.4',1020,680)
local function loop()
  local ch=gfx.getchar(); if ch<0 or ch==27 then gfx.quit(); return end
  local ok,err=xpcall(draw,debug.traceback); if not ok then gfx.quit(); R.MB(err,'VE Inspector',0); return end
  if composerRequested then
    gfx.quit()
    local dir=debug.getinfo(1,'S').source:sub(2):match('^(.*[/\\])')
    local launch=assert(loadfile(dir..'VE_Composer.lua'))
    launch(path)
    return
  end
  gfx.update(); R.defer(loop)
end
loop()
