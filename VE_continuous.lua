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
-- Interpolate only bounded, short, audible, pitch-compatible holes.
function M.bridge(frames,hop,gate)
  local count,i=0,1
  while i<=#frames do
    if frames[i].pitch then i=i+1
    else
      local first=i
      while frames[i] and not frames[i].pitch do i=i+1 end
      local a,b=frames[first-1],frames[i]
      if a and b and a.pitch and b.pitch and (i-first)*hop<=.05001
        and (a.guided_confidence or a.confidence or 0)>=.82
        and (b.guided_confidence or b.confidence or 0)>=.82
        and abs(b.pitch-a.pitch)<=max(.8,.35*(i-first+1)) and not b.reAttack and not a.offset then
        local ok=true
        for j=first,i-1 do local f=frames[j]; if f.db<gate or f.offset or f.reAttack then ok=false; break end end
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
-- A gate lasts through a connected contour until evidence of reattack,
-- an abrupt discontinuity, or the selected bend range requires a new anchor.
function M.segment(frames,guide,hop,range,a0,a1,channel)
  local notes,stats={}, {rangeSplits=0,attackSplits=0,jumpSplits=0,dropped=0,unguided=0}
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
        elseif f.reAttack and f.t-frames[first].t>=.08 and ((f.consonant or 0)>.25 or f.db-prior.db>=2) then
          stats.attackSplits=stats.attackSplits+1; finish()
        elseif abs(p-prior.pitch)>2.5 then stats.jumpSplits=stats.jumpSplits+1; finish()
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
