-- Audio-led monophonic reconstruction. Source MIDI and raw F0 are untouched.
local M={}
local abs,min,max=math.abs,math.min,math.max
function M.clean(notes)
  local out={}
  for _,n in ipairs(notes) do
    if n.e-n.s>=.025 then out[#out+1]={s=n.s,e=n.e,pitch=n.pitch,vel=n.vel,ch=n.ch} end
  end
  table.sort(out,function(a,b) return a.s<b.s end)
  for i=1,#out-1 do out[i].e=min(out[i].e,out[i+1].s) end
  local clean={}
  for _,n in ipairs(out) do if n.e-n.s>=.025 then clean[#clean+1]=n end end
  return clean
end
-- Global affine guide timing diagnostic from independent high-confidence F0.
function M.align(frames,guide,origin)
  local samples={}
  for i=1,#frames,3 do
    local f=frames[i]
    if f.rawmidi and (f.confidence or 0)>=.90 and f.db>=-65 then samples[#samples+1]=f end
  end
  local function score(scale,offset)
    local sum,covered,j=0,0,1
    for _,f in ipairs(samples) do
      local t=origin+(f.t-origin-offset)/scale
      while guide[j] and guide[j].e<=t do j=j+1 end
      local n=guide[j]
      if n and n.s<=t then sum=sum+min(8,abs(f.rawmidi-n.pitch)); covered=covered+1
      else sum=sum+4 end
    end
    return sum/max(1,#samples),covered/max(1,#samples)
  end
  local baseline,coverage=score(1,0)
  local best={scale=1,offset=0,score=baseline,coverage=coverage}
  local function try(scale,offset)
    local cost,cov=score(scale,offset)
    if cost+.08*abs(offset)+.5*abs(scale-1)<best.score+.08*abs(best.offset)+.5*abs(best.scale-1)-1e-9 then
      best={scale=scale,offset=offset,score=cost,coverage=cov}
    end
  end
  if #samples>=30 and #guide>=2 then
    for s=-5,5 do for o=-10,10 do try(1+s*.02,o*.1) end end
    local scale,offset=best.scale,best.offset
    for s=-3,3 do for o=-4,4 do try(max(.90,min(1.10,scale+s*.005)),max(-1,min(1,offset+o*.025))) end end
  end
  best.baseline=baseline; best.baselineCoverage=coverage; best.samples=#samples
  best.applied=#samples>=30 and best.coverage>=.55 and baseline-best.score>=.35
    and baseline-best.score>=.12*max(.01,baseline)
  local corrected={}
  for _,n in ipairs(guide) do
    local scale=best.applied and best.scale or 1
    local offset=best.applied and best.offset or 0
    corrected[#corrected+1]={s=origin+(n.s-origin)*scale+offset,e=origin+(n.e-origin)*scale+offset,
      pitch=n.pitch,vel=n.vel,ch=n.ch}
  end
  return corrected,best
end
-- Legato-first: interpolate bounded audible dropouts, not actual silence.
-- Interpolated frames are estimates, not newly measured pitch.
function M.bridge(frames,hop,gate,maxGap)
  local count,i=0,1
  while i<=#frames do
    if frames[i].pitch then i=i+1
    else
      local first=i
      while frames[i] and not frames[i].pitch do i=i+1 end
      local a,b=frames[first-1],frames[i]
      if a and b and a.pitch and b.pitch and (i-first)*hop<=(maxGap or .30)+.00001
        and (a.guided_confidence or a.confidence or 0)>=.78
        and (b.guided_confidence or b.confidence or 0)>=.78
        and abs(b.pitch-a.pitch)<=min(8,max(2.5,60*(b.t-a.t))) and not a.offset then
        local ok=true
        for j=first,i-1 do local f=frames[j]; if f.db<gate or f.offset then ok=false; break end end
        if ok then
          for j=first,i-1 do
            local f=frames[j]; f.pitch=a.pitch+(b.pitch-a.pitch)*(f.t-a.t)/(b.t-a.t)
            f.voiced=true; f.interpolated=true; count=count+1
          end
        end
      end
    end
  end
  return count
end
local function bounds(lo,hi,range)
  return max(0,math.ceil(hi-range-1e-8)),min(127,math.floor(lo+range+1e-8))
end
local function anchor(lo,hi,range,guidePitch)
  local l,h=bounds(lo,hi,range)
  local mid=(lo+hi)/2
  local p=max(l,min(h,math.floor(mid+.5)))
  if guidePitch and guidePitch>=l and guidePitch<=h and abs(guidePitch-mid)<=abs(p-mid)+1e-8 then p=guidePitch end
  return p
end
-- Separate a note decision from the availability of F0. A transcription
-- boundary is a hypothesis: accept corroborated attacks or a rapid transition
-- between measured, stable pitches; reject arbitrary points on smooth slides.
function M.boundaries(frames,guide,hop,sensitivity)
  local cuts={}
  local sens=max(0,min(1,sensitivity or .5))
  local function median(values)
    if #values==0 then return nil end
    table.sort(values)
    return (values[(#values+1)//2]+values[(#values+2)//2])/2
  end
  local function pitchWindow(i,a,b)
    local values={}
    for k=max(1,i+math.ceil(a/hop)),min(#frames,i+math.floor(b/hop)) do
      local f=frames[k]
      if f.pitch and not f.interpolated then values[#values+1]=f.pitch end
    end
    if #values<3 then return nil end
    local mid=median(values)
    local dev={}
    for _,v in ipairs(values) do dev[#dev+1]=abs(v-mid) end
    return mid,median(dev)
  end
  local function energy(i)
    local low,after=math.huge,{}
    for k=max(1,i-math.ceil(.05/hop)),i-1 do low=min(low,frames[k].db) end
    for k=i,min(#frames,i+math.floor(.04/hop)) do after[#after+1]=frames[k].db end
    return median(after)-low
  end
  local function attack(i)
    local f=frames[i]
    local rise=energy(i)
    local c=f.consonant or 0
    -- A strong independently detected attack may split even with no guide.
    local strong=f.reAttack and (c>=.8 or (c>=.28-.12*sens and rise>=3)
      or rise>=9-4*sens)
    -- A nearby MIDI onset corroborates a weaker acoustic event.
    local supported=(f.reAttack and (c>=.14 or rise>=3-1.5*sens))
      or (rise>=6-2*sens and (f.onset or f.reAttack))
    return strong,supported,max(0,rise)+4*c
  end
  for i=2,#frames do
    local strong=attack(i)
    if strong and frames[i].pitch then cuts[i]='attack' end
  end
  if #frames==0 then return cuts end
  for j=2,#guide do
    local prev,n=guide[j-1],guide[j]
    if n.e-n.s>=.055 and prev.e-prev.s>=.055 then
      local center=math.floor((n.s-frames[1].t)/hop+.5)+1
      local radius=math.ceil(.075/hop)
      local best,bestScore
      for i=max(2,center-radius),min(#frames,center+radius) do
        local f=frames[i]
        if f.pitch then
          local strong,supported,strength=attack(i)
          local before,spreadA=pitchWindow(i,-.085,-.035)
          local after,spreadB=pitchWindow(i,.035,.085)
          local nearA=pitchWindow(i,-.035,-.005)
          local nearB=pitchWindow(i,0,.03)
          local delta=abs(n.pitch-prev.pitch)
          local agrees=before and after and abs(before-prev.pitch)<=1.25
            and abs(after-n.pitch)<=1.25
          local stable=agrees and spreadA<=.48 and spreadB<=.48
          local distinct=stable and delta>=1 and abs(after-before)>=max(.8,.55*delta)
            and nearA and nearB and abs(nearB-nearA)>=max(.65,.45*abs(after-before))
          -- Repeated pitch needs actual attack evidence; a guide note by
          -- itself is never a reason to chop a continuously sung note.
          if strong or supported or distinct then
            local score=(strong and 12 or supported and 7 or 4)
              +(agrees and 2 or 0)+(distinct and 2 or 0)
              +min(4,strength*.15)-abs(i-center)*hop*30
            if not bestScore or score>bestScore then best,bestScore=i,score end
          end
        end
      end
      if best and not cuts[best] then cuts[best]='guide' end
    end
  end
  return cuts
end
-- A gate lasts through a connected contour until evidence of reattack,
-- or the selected bend range requires a new anchor. Pitch jumps alone
-- are not note-off evidence.
function M.segment(frames,guide,hop,range,a0,a1,channel,sensitivity)
  local cuts=M.boundaries(frames,guide,hop,sensitivity)
  local notes,stats={}, {rangeSplits=0,attackSplits=0,guideSplits=0,jumpSplits=0,dropped=0,unguided=0}
  local first,last,lo,hi
  local function finish()
    if not first then return end
    local s,e=max(a0,frames[first].t),min(a1,frames[last].t+hop,frames[last+1] and frames[last+1].t or math.huge)
    if e-s>=.01999 then
      local chosen,overlap=nil,0
      for _,n in ipairs(guide) do
        if n.s>=e then break end
        local length=min(e,n.e)-max(s,n.s)
        if length>overlap then chosen,overlap=n,length end
      end
      if not chosen then stats.unguided=stats.unguided+1 end
      notes[#notes+1]={s=s,e=e,pitch=anchor(lo,hi,range,chosen and chosen.pitch),vel=chosen and chosen.vel or 80,ch=channel}
    else stats.dropped=stats.dropped+last-first+1 end
    first,last,lo,hi=nil,nil,nil,nil
  end
  for i,f in ipairs(frames) do
    local p=f.pitch
    if p and p>=0 and p<=127 and f.t>=a0 and f.t<a1 then
      if first then
        local low,high=min(lo,p),max(hi,p)
        local l,h=bounds(low,high,range)
        local prior=frames[last]
        if f.t-prior.t>hop*1.5 then finish()
        elseif cuts[i] and f.t-frames[first].t>=.07999 then
          if cuts[i]=='guide' then stats.guideSplits=stats.guideSplits+1 else stats.attackSplits=stats.attackSplits+1 end
          finish()
        elseif l>h then stats.rangeSplits=stats.rangeSplits+1; finish() end
      end
      if not first then first,last,lo,hi=i,i,p,p
      else last,lo,hi=i,min(lo,p),max(hi,p) end
    else finish() end
  end
  finish()
  return notes,stats
end
return M
