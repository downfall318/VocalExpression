-- v0.2 MIDI-guided sequence selection. All costs are heuristic, not probabilities.
local M={}
local function abs(x) return math.abs(x) end
local function clamp(x,a,b) return math.max(a,math.min(b,x)) end
function M.candidates(d,sr,lo,hi)
  local out={}
  for k=lo,hi do
    if d[k]<=d[k-1] and d[k]<=d[k+1] and d[k]<=0.22 then
      local a,b,c=d[k-1],d[k],d[k+1]; local den=a-2*b+c
      local delta=abs(den)>1e-12 and clamp(0.5*(a-c)/den,-0.5,0.5) or 0
      local hz=sr/(k+delta)
      out[#out+1]={hz=hz,pitch=69+12*math.log(hz/440,2),q=1-b}
    end
  end
  return out
end
-- Raw estimates remain intact. An unvoiced state is always available.
function M.track(frames,notes,gate,softGuide)
  local ni=1; local prev; local back={}
  for i,f in ipairs(frames) do
    while notes[ni] and notes[ni].e<=f.t do ni=ni+1 end
    local active=notes[ni]; if active and f.t<active.s then active=nil end
    local nearby={}
    for j=math.max(1,ni-1),math.min(#notes,ni+1) do
      local n=notes[j]; if f.t>=n.s-0.045 and f.t<=n.e+0.045 then nearby[#nearby+1]=n.pitch end
    end
    local states={{cost=0.0}}
    if f.db>=gate then
      for _,c in ipairs(f.candidates or {}) do
        local distance=math.huge
        for _,p in ipairs(nearby) do distance=math.min(distance,abs(c.pitch-p)) end
        local prior=#nearby>0 and math.min(softGuide and .75 or 3.0,(softGuide and .10 or .22)*math.max(0,distance-0.65)^1.35) or 0
        -- Penalize longer-period aliases only if a shorter-period candidate is at least as periodic.
        local alias=0
        for _,other in ipairs(f.candidates) do
          local ratio=other.hz/c.hz; local k=math.floor(ratio+0.5)
          if k>=2 and abs(ratio-k)<0.035*k and other.q>=c.q-0.018 then alias=0.20; break end
        end
        states[#states+1]={pitch=c.pitch,hz=c.hz,q=c.q,cost=4*(1-c.q)+prior+alias-1.05}
      end
    end
    for _,s in ipairs(states) do
      local best,bi=math.huge,1
      if prev then
        for j,p in ipairs(prev) do
          local trans
          if s.pitch and p.pitch then trans=math.min(1.5,0.10*abs(s.pitch-p.pitch)^1.45)
          elseif s.pitch or p.pitch then trans=0.27 else trans=0 end
          local cost=p.total+trans
          if cost<best then best,bi=cost,j end
        end
      else best=0 end
      s.total=s.cost+best; s.back=bi
    end
    back[i]=states; prev=states
  end
  if not prev then return end
  local idx=1; for j=2,#prev do if prev[j].total<prev[idx].total then idx=j end end
  for i=#frames,1,-1 do
    local f,s=frames[i],back[i][idx]; idx=s.back
    f.pitch=s.pitch; f.voiced=s.pitch~=nil; f.guided_hz=s.hz; f.guided_confidence=s.q
    f.tracker_changed=(f.rawmidi~=nil)~=(s.pitch~=nil) or (f.rawmidi and s.pitch and abs(f.rawmidi-s.pitch)>0.1) or false
  end
  -- A strong continuous candidate sequence can leave the MIDI note's prior.
  -- Recover only missing voiced frames attached to an accepted anchor;
  -- never replace accepted candidates or revive an isolated remote estimate.
  local function recover(first,last,step)
    local i=first
    while (step==1 and i<=last) or (step==-1 and i>=last) do
      local anchor=frames[i-step]
      if not frames[i].pitch and anchor and anchor.pitch then
        local pending={}; local prev=anchor; local pitch=anchor.pitch; local j=i
        while frames[j] and not frames[j].pitch do
          local f=frames[j]; local dt=abs(f.t-prev.t)
          if f.db<gate or dt<=0 or dt>.025 then break end
          local best,dist=nil,math.huge
          for _,c in ipairs(f.candidates or {}) do
            local d=abs(c.pitch-pitch)
            if c.q>=.90 and d<=.85*dt/.01 and d<dist then best,dist=c,d end
          end
          if not best then break end
          pending[#pending+1]={f=f,c=best}; prev=f; pitch=best.pitch; j=j+step
        end
        local other=frames[j]
        local compatible=not other or not other.pitch or abs(other.t-prev.t)>.025
          or abs(other.pitch-pitch)<=.85*abs(other.t-prev.t)/.01
        if #pending>=3 and compatible then
          for _,v in ipairs(pending) do
            local f,c=v.f,v.c
            f.pitch=c.pitch; f.voiced=true; f.guided_hz=c.hz; f.guided_confidence=c.q
            f.tracker_changed=not f.rawmidi or abs(f.rawmidi-c.pitch)>.1
          end
          i=j-step
        end
      end
      i=i+step
    end
  end
  recover(2,#frames,1)
  recover(#frames-1,1,-1)
end
return M
