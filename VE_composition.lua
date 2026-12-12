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
  local settings={hop=.01}
  local meta=io.open((path:gsub('_frames%.csv$','_metadata.txt')),'r')
  if meta then
    for line in meta:lines() do
      if tonumber(line:match('^Hop seconds:%s*(.+)'))==.001 then settings.hop=.001 end
      local cc=tonumber(line:match('^CC:%s*(%d+)'))
      if cc then settings.cc=cc end
      if line=='Controller curves: best fit' then settings.bestFit=true end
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
    n.hop=settings.hop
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
    occupied[channel]=e+tail
    plan[i]={s=s,e=e,finish=e+tail,ch=channel,n=n,edit=edit,setup=setup,key=key}
  end
  return plan
end
-- Integer horizontal positions give stable project-state round trips.
function M.points(values)
  local p={}
  for i,v in ipairs(values) do p[i]={x=math.floor(10000*(i-1)/(#values-1)+.5),y=v} end
  return p
end
-- Split at the largest vertical error until each segment follows the recorded CC.
function M.fitCurve(points,tolerance)
  local last=#points
  local keep={[1]=true,[last]=true}
  local pending={{1,last}}
  while #pending>0 do
    local range=table.remove(pending)
    local first,finish=range[1],range[2]
    local a,b=points[first],points[finish]
    local split,worst=nil,tolerance
    for i=first+1,finish-1 do
      local p=points[i]
      local estimate=a.y+(b.y-a.y)*(p.x-a.x)/(b.x-a.x)
      local err=math.abs(p.y-estimate)
      if err>worst then split,worst=i,err end
    end
    if split then
      keep[split]=true
      pending[#pending+1]={first,split}
      pending[#pending+1]={split,finish}
    end
  end
  local result={}
  for i,p in ipairs(points) do if keep[i] then result[#result+1]=p end end
  return result
end
-- Fit each measured lane independently, holding its first/last recorded value
-- at the note edges. Reports retain the original frame values.
function M.recordedFit(frames,start,finish,timeOf,valueOf)
  local points={}
  for _,f in ipairs(frames) do
    local value=valueOf(f)
    if value==nil then return end
    local x=clamp(math.floor(10000*(timeOf(f)-start)/(finish-start)+.5),0,10000)
    if #points>0 and points[#points].x==x then points[#points].y=value
    else points[#points+1]={x=x,y=value} end
  end
  if #points==0 then return end
  if points[1].x>0 then table.insert(points,1,{x=0,y=points[1].y}) end
  if points[#points].x<10000 then points[#points+1]={x=10000,y=points[#points].y} end
  return M.fitCurve(points,2)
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
function M.response(points,value,minimum,spread,anchor)
  if not value then return end
  if points then value=math.max(minimum,M.curveValue(points,(value-minimum)/(127-minimum))) end
  if spread and spread~=1 and anchor then
    value=clamp(math.floor(anchor+(value-anchor)*spread+.5),minimum,127)
  end
  return value
end
function M.controller(n,f,cc,curve,u)
  if curve then return M.curveValue(curve,u) end
  if not f then return end
  if n.selected_cc==cc and f.render_selected_cc then return f.render_selected_cc end
  if cc==1 then return f.render_cc1 end
  if cc==11 then return f.render_cc11 end
  if cc==7 then return f.render_cc7 end
end
-- Center spread on the typical mapped value of this lane across the phrase.
function M.spreadAnchor(notes,edits,key,response)
  local minimum=key=='velocity' and 1 or 0
  local counts,total={},0
  local function count(value)
    if value==nil then return end
    value=clamp(math.floor(M.response(response,value,minimum)+.5),minimum,127)
    counts[value]=(counts[value] or 0)+1
    total=total+1
  end
  for i,n in ipairs(notes) do
    local edit=edits[i]
    if key=='velocity' then
      count(edit.velocity)
    elseif edit.curves[key] then
      local samples=math.max(1,math.ceil((n.end_sec-n.start_sec)/(n.hop or .01)))
      for j=0,samples-1 do count(M.curveValue(edit.curves[key],j/samples)) end
    else
      for _,frame in ipairs(n.frames) do count(M.controller(n,frame,key)) end
    end
  end
  local cumulative,lower=0,nil
  for value=minimum,127 do
    cumulative=cumulative+(counts[value] or 0)
    if total>0 and cumulative*2>=total then
      lower=lower or value
      if cumulative*2>total then return (lower+value)/2 end
    end
  end
end
-- Raw mode always measures from the original MIDI note; deliberate transpose
-- edits transpose the entire reconstructed contour, not just its anchor.
local function frameCents(p,f)
  if not f then return nil end
  local v
  if p.bendMode=='Raw' then v=P.cents(f.accepted_midi,p.n.midi_pitch)
  else v=f.centered_cents end
  if P.valid(v) then return v end
end
-- Preserve the actual analysis frame timing and pitch when pitch is unedited.
function M.originalBends(p,emit,emitCents)
  local n,edit=p.n,p.edit
  local range=p.bendRange or n.bendRange
  if not range or math.abs((p.e-p.s)-(n.end_sec-n.start_sec))>0.000002
    or (edit.bend or 1)~=1 or (edit.vibrato or 1)~=1 then return false end
  if p.bendMode=='Off' then return true end
  local smooth=newBend(p.n.hop)
  local function bend(t,cents)
    if emitCents then emitCents(t,cents) else emit(t,'bend',P.encode(cents,range,p.pitchStats)) end
  end
  local last=smooth(p.s,frameCents(p,n.frames[1]))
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
function M.expression(p,emit,emitCents)
  local original=M.originalBends(p,emit,emitCents)
  local smooth=newBend(p.n.hop)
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
  local hop=n.hop or .01
  for k=0,math.ceil(dst/hop)-1 do
    local elapsed=k*hop
    local t=n.start_sec+M.sourceTime(elapsed,src,dst)
    while n.frames[j+1] and (n.frames[j].project_sec+n.frames[j+1].project_sec)/2<=t do j=j+1 end
    local f=n.frames[j]
    local function send(key,v)
      if v and last[key]~=v then emit(p.s+elapsed,key,v); last[key]=v end
    end
    for _,cc in ipairs({1,11,7}) do
      local curve=edit.curves and edit.curves[cc]
      local value=M.controller(n,f,cc,curve,elapsed/dst)
      value=M.response(p.responses and p.responses[cc],value,0,p.spreads and p.spreads[cc],p.anchors and p.anchors[cc])
      -- Channel reset values are already in output MIDI units.
      if k==0 and value==nil and p.restore then value=p.restore[cc] end
      send(cc,value)
    end
    if f and n.selected_cc and n.selected_cc>0 and n.selected_cc~=1 and n.selected_cc~=7 and n.selected_cc~=11 then
      send(n.selected_cc,M.controller(n,f,n.selected_cc,edit.curves and edit.curves[n.selected_cc],elapsed/dst))
    end
    local pitch=frameCents(p,f)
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
      if emitCents then
        if cents~=last.cents then emitCents(p.s+elapsed,cents); last.cents=cents end
      else send('bend',P.encode(cents,range,p.pitchStats)) end
    end
  end
end
return M
