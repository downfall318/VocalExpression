-- v0.2 MIDI-guided sequence selection. All costs are heuristic, not probabilities.
local M={}
local function abs(x) return math.abs(x) end
local function clamp(x,a,b) return math.max(a,math.min(b,x)) end
function M.candidates(d,sr,lo,hi,confidence)
  local out={}
  for k=lo,hi do
    if d[k]<=d[k-1] and d[k]<=d[k+1] and d[k]<=(100-(confidence or 78))/100 then
      local a,b,c=d[k-1],d[k],d[k+1]; local den=a-2*b+c
      local delta=abs(den)>1e-12 and clamp(0.5*(a-c)/den,-0.5,0.5) or 0
      local hz=sr/(k+delta)
      out[#out+1]={hz=hz,pitch=69+12*math.log(hz/440,2),q=1-b}
    end
  end
  return out
end
-- Raw estimates remain intact. An unvoiced state is always available.
function M.track(frames,notes,gate,cfg)
  cfg=cfg or {}
  local guidance=(cfg.guidance or 100)/100
  local continuity=(cfg.continuity or 100)/100
  -- Keep weak candidates competitive with silence when the user lowers the cutoff.
  local weight=4*22/math.max(22,100-(cfg.confidence or 78))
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
        local prior=#nearby>0 and math.min(3.0,0.22*math.max(0,distance-0.65)^1.35) or 0
        -- Penalize longer-period aliases only if a shorter-period candidate is at least as periodic.
        local alias=0
        for _,other in ipairs(f.candidates) do
          local ratio=other.hz/c.hz; local k=math.floor(ratio+0.5)
          if k>=2 and abs(ratio-k)<0.035*k and other.q>=c.q-0.018 then alias=0.20; break end
        end
        states[#states+1]={pitch=c.pitch,hz=c.hz,q=c.q,cost=weight*(1-c.q)+guidance*prior+alias-1.05}
      end
    end
    for _,s in ipairs(states) do
      local best,bi=math.huge,1
      if prev then
        for j,p in ipairs(prev) do
          local trans
          if s.pitch and p.pitch then trans=math.min(1.5,0.10*abs(s.pitch-p.pitch)^1.45)
          elseif s.pitch or p.pitch then trans=0.27 else trans=0 end
          local cost=p.total+continuity*trans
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
    -- Apply after backtracking so local overrides cannot steer adjacent frames.
    if (cfg.force_raw==1 or f.force_raw) and f.rawmidi then
      s={pitch=f.rawmidi,hz=f.hz,q=f.confidence}
    end
    f.pitch=s.pitch; f.voiced=s.pitch~=nil; f.guided_hz=s.hz; f.guided_confidence=s.q
    f.tracker_changed=(f.rawmidi~=nil)~=(s.pitch~=nil) or (f.rawmidi and s.pitch and abs(f.rawmidi-s.pitch)>0.1) or false
  end
end
return M
