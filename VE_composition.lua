-- Cached expression model. All times are seconds except explicitly named QN fields.
local dir=debug.getinfo(1,'S').source:sub(2):match('^(.*[/\\])') or './'
local newBend=dofile(dir..'VE_bend.lua')
local P=dofile(dir..'VE_pitch.lua')
local M={}
local function clamp(v,a,b) return math.max(a,math.min(b,v)) end
local function fields(s)
  local result={}
  for v in (s:gsub('\r$','')..','):gmatch('(.-),') do result[#result+1]=v end
  return result
end
local function csv(path,required)
  local file=assert(io.open(path,'r'))
  local ok,rows=pcall(function()
    local cols=fields(assert(file:read('*l'),'Empty report'))
    local result={}
    for line in file:lines() do
      local r={}
      for i,v in ipairs(fields(line)) do r[cols[i]]=tonumber(v) end
      for _,k in ipairs(required) do assert(r[k] and math.abs(r[k])<math.huge,'Invalid report field '..k) end
      result[#result+1]=r
    end
    assert(#result>0,'Empty report')
    return result
  end)
  file:close()
  assert(ok,rows)
  return rows
end
function M.load(path)
  assert(path:match('_frames%.csv$'),'Choose a VE frame report')
  local notes=csv(path:gsub('_frames%.csv$','_notes.csv'),{'start_sec','end_sec','start_qn','end_qn','midi_pitch','baseline_velocity'})
  for _,n in ipairs(notes) do
    assert(n.end_qn>n.start_qn and n.end_sec>n.start_sec,'Invalid note duration')
    n.frames={}
  end
  local settings={}
  local meta=io.open((path:gsub('_frames%.csv$','_metadata.txt')),'r')
  if meta then
    for line in meta:lines() do
      local cc=tonumber(line:match('^CC:%s*(%d+)'))
      if cc then settings.cc=cc end
      local mode,range=line:match('^Bend mode/range:%s*(%a+)%s*/%s*(%d+)')
      range=tonumber(range)
      if range and range>=1 and range<=24 then
        settings.bendRange=range
        settings.bendMode=({raw='Raw',centered='Centered',off='Off'})[mode:lower()]
      end
    end
    meta:close()
  end
  for _,n in ipairs(notes) do
    n.selected_cc=n.selected_cc or settings.cc
    n.bendRange=settings.bendRange
  end
  local frames=csv(path,{'project_sec'})
  for _,f in ipairs(frames) do
    local n=notes[f.note_index]
    if n then n.frames[#n.frames+1]=f end
  end
  return notes,settings
end
function M.vibrato(n,t)
  if not n.vibrato_cos_cents or t<n.vibrato_start_sec or t>n.vibrato_end_sec then return 0 end
  local phase=2*math.pi*n.vibrato_hz*(t-n.vibrato_origin_sec)
  return n.vibrato_cos_cents*math.cos(phase)+n.vibrato_sin_cents*math.sin(phase)
end
-- Reserve physical time for attack and release; stretch the sustain between them.
function M.sourceTime(elapsed,source,dest)
  local edge=math.min(.08,.25*source,.25*dest)
  if elapsed<=edge then return elapsed end
  if elapsed>=dest-edge then return source-(dest-elapsed) end
  return edge+(elapsed-edge)*(source-2*edge)/(dest-2*edge)
end
-- Direction of a resolved vocal inflection relative to the stable note body.
-- Use robust edge/body medians after subtracting fitted periodic motion.
function M.gesture(n)
  local duration=n.end_sec-n.start_sec
  local edge=math.min(.1,duration*.25)
  local head,body,tail={},{},{}
  for _,f in ipairs(n.frames) do
    if f.centered_cents then
      local t=f.project_sec-n.start_sec
      local bucket=t<edge and head or t>=duration-edge and tail or body
      bucket[#bucket+1]=f.centered_cents-M.vibrato(n,f.project_sec)
    end
  end
  local function median(values)
    if #values<3 then return end
    table.sort(values)
    return (values[(#values+1)//2]+values[(#values+2)//2])/2
  end
  local h,b,t=median(head),median(body),median(tail)
  return h and b and h-b or nil,t and b and t-b or nil
end
M.labels={'legato','staccato','marcato','portamento','rearticulation'}
function M.articulation(n)
  if (n.articulation_split or 0)>0 then return 'rearticulation' end
  local best,score=nil,.55
  for _,label in ipairs(M.labels) do
    local v=n[label..'_score'] or 0
    if v>score then best,score=label,v end
  end
  return best
end
-- Assign independent ordinary MIDI channels, including during extended gates.
function M.plan(notes,edits,time,tail,keyswitch)
  local plan,occupied={},{}
  for i,n in ipairs(notes) do
    local s,e=time(n.start_qn),time(n.end_qn)
    assert(e>s and (i==1 or s>=plan[i-1].s),'Invalid tempo mapping or note order')
    local edit=edits[i] or {}
    local key=keyswitch and keyswitch(n,edit)
    local setup=key and math.max(0,s-.012) or s
    setup=math.min(s,setup)
    local channel
    for ch=0,15 do
      if (occupied[ch] or -math.huge)<=setup then channel=ch; break end
    end
    assert(channel,'More than 16 simultaneous gates. Reduce resonance.')
    local finish=e+tail
    local following=notes[i+1]
    if following and (following.articulation_split or 0)>0 and time(following.start_qn)<=finish+.01 then finish=e end
    occupied[channel]=finish
    plan[i]={s=s,e=e,finish=finish,ch=channel,n=n,edit=edit,setup=setup,key=key,previous=plan[i-1]}
  end
  return plan
end
-- Integer horizontal positions give stable project-state round trips.
function M.points(values)
  local p={}
  for i,v in ipairs(values) do p[i]={x=math.floor(10000*(i-1)/(#values-1)+.5),y=v} end
  return p
end
function M.encodeCurve(points)
  local fields={}
  for i,p in ipairs(points or {}) do fields[i]=p.x..':'..p.y end
  return table.concat(fields,',')
end
function M.decodeCurve(data)
  if not data or data=='' then return end
  local points={}
  if not data:find(':',1,true) then
    for token in (data..','):gmatch('(.-),') do
      local v=tonumber(token)
      if not v or v%1~=0 or v<0 or v>127 then return end
      points[#points+1]=v
    end
    if #points==5 then return M.points(points) end
    return
  end
  for token in (data..','):gmatch('(.-),') do
    local x,y=token:match('^(%d+):(%d+%.?%d*)$')
    x,y=tonumber(x),tonumber(y)
    if not x or x>10000 or y%1~=0 or y>127 or (#points>0 and x<=points[#points].x) then return end
    points[#points+1]={x=x,y=y}
  end
  if #points>=2 and points[1].x==0 and points[#points].x==10000 then return points end
end
function M.curveValue(points,u)
  local x=clamp(u,0,1)*10000
  local a,b=1,#points
  while b-a>1 do
    local m=(a+b)//2
    if points[m].x<=x then a=m else b=m end
  end
  local l,r=points[a],points[b]
  return math.floor(l.y+(r.y-l.y)*(x-l.x)/(r.x-l.x)+.5)
end
function M.response(points,value,minimum)
  if not value or not points then return value end
  return math.max(minimum,M.curveValue(points,(value-minimum)/(127-minimum)))
end
function M.controller(n,f,cc,curve,u)
  if curve then return M.curveValue(curve,u) end
  if not f then return end
  if n.selected_cc==cc and f.render_selected_cc then return f.render_selected_cc end
  if cc==1 then return f.render_cc1 end
  if cc==11 then return f.render_cc11 end
  if cc==7 then return f.render_cc7 end
end
-- Raw mode always measures from the original MIDI note; deliberate transpose
-- edits transpose the entire reconstructed contour, not just its anchor.
local function frameCents(p,f)
  if not f then return nil end
  local v
  if p.bendMode=='Raw' then v=P.cents(f.accepted_midi,p.n.midi_pitch)
  else v=f.centered_render_cents or f.centered_cents end
  if P.valid(v) then return v end
end
local function initialCents(p)
  local n=p.n
  local f=n.frames[1]
  local prev=p.previous
  if (p.bendMode=='Raw' or p.bendMode=='Centered') and prev and f and not (n.articulation_split and n.articulation_split>0) and math.abs(p.s-prev.e)<=.001
    and (prev.edit.transpose or 0)==(p.edit.transpose or 0) then
    local a=prev.n.frames[#prev.n.frames]
    if a then
      local x,y=a.accepted_midi,f.accepted_midi
      if p.bendMode=='Centered' then
        local ac=a.centered_render_cents or a.centered_cents
        local fc=f.centered_render_cents or f.centered_cents
        x=ac and prev.n.midi_pitch+ac/100 or nil
        y=fc and n.midi_pitch+fc/100 or nil
      end
      local pitch=P.boundary(n.start_sec,prev.n.end_sec,a.project_sec,x,f.project_sec,y)
      if pitch then return P.cents(pitch,n.midi_pitch) end
    end
  end
  local cents=frameCents(p,f)
  if cents==nil and n.articulation_split and n.articulation_split>0 then
    for _,v in ipairs(n.frames) do
      if v.project_sec>n.start_sec+.08 then break end
      cents=frameCents(p,v); if cents~=nil then break end
    end
  end
  return cents
end
-- Preserve the actual analysis frame timing and pitch when pitch is unedited.
function M.originalBends(p,emit)
  local n,edit=p.n,p.edit
  local range=p.bendRange or n.bendRange
  if not range or math.abs((p.e-p.s)-(n.end_sec-n.start_sec))>0.000002
    or (edit.bend or 1)~=1 or (edit.vibrato or 1)~=1 then return false end
  if p.bendMode=='Off' then return true end
  local smooth=newBend(true)
  local function bend(t,cents)
    emit(t,'bend',P.encode(cents,range,p.pitchStats))
  end
  local last=smooth(p.s,initialCents(p))
  local lastTime=p.s
  bend(p.s,last)
  for _,f in ipairs(n.frames) do
    local t=p.s+(f.project_sec-n.start_sec)
    if t>p.s+.0001 and t<p.finish then
      local v=smooth(t,frameCents(p,f))
      if (v==0 and last~=0) or math.abs(v-last)>=3 or (math.abs(v-last)>.5 and t-lastTime>=.05) then
        bend(t,v)
        last,lastTime=v,t
      end
    end
  end
  return true
end
function M.expression(p,emit)
  local original=M.originalBends(p,emit)
  local smooth=newBend(true)
  local n,edit=p.n,p.edit
  local range=p.bendRange or n.bendRange or 2
  local src,dst=n.end_sec-n.start_sec,p.e-p.s
  local j,last=1,{}
  local entry=0
  if n.vibrato_start_sec then
    local a,b=0,dst
    for _=1,20 do
      local m=(a+b)/2
      if n.start_sec+M.sourceTime(m,src,dst)<n.vibrato_start_sec then a=m else b=m end
    end
    entry=b
  end
  for k=0,math.ceil(dst/.01)-1 do
    local elapsed=k*.01
    local t=n.start_sec+M.sourceTime(elapsed,src,dst)
    while n.frames[j+1] and (n.frames[j].project_sec+n.frames[j+1].project_sec)/2<=t do j=j+1 end
    local f=n.frames[j]
    local function send(key,v)
      if v and last[key]~=v then emit(p.s+elapsed,key,v); last[key]=v end
    end
    for _,cc in ipairs({1,11,7}) do
      local curve=edit.curves and edit.curves[cc]
      local value=M.controller(n,f,cc,curve,elapsed/dst)
      value=M.response(p.responses and p.responses[cc],value,0)
      -- Channel reset values are already in output MIDI units.
      if k==0 and value==nil and p.restore then value=p.restore[cc] end
      send(cc,value)
    end
    if f and n.selected_cc and n.selected_cc>0 and n.selected_cc~=1 and n.selected_cc~=7 and n.selected_cc~=11 then
      send(n.selected_cc,f.render_selected_cc)
    end
    local pitch=frameCents(p,f)
    if k==0 then pitch=initialCents(p) end
    local cents
    if not original and p.bendMode~='Off' and P.valid(pitch) then
      local fitted=M.vibrato(n,f.project_sec)
      local replacement=0
      if n.vibrato_start_sec and t>=n.vibrato_start_sec and t<=n.vibrato_end_sec then
        -- Anchor phase at entry to the stretched fitted region.
        local phase=2*math.pi*n.vibrato_hz*(n.vibrato_start_sec+elapsed-entry-n.vibrato_origin_sec)
        replacement=(n.vibrato_cos_cents*math.cos(phase)+n.vibrato_sin_cents*math.sin(phase))*(edit.vibrato or 1)
      end
      cents=(pitch-fitted+replacement)*(edit.bend or 1)
    end
    if not original and p.bendMode~='Off' then
      cents=smooth(p.s+elapsed,cents)
      send('bend',P.encode(cents,range,p.pitchStats))
    end
  end
end
return M
