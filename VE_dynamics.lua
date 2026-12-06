-- v0.3: envelope decomposition. Pure Lua; no dependency on pitch acceptance.
local M={}
local function clamp(x,a,b) return math.max(a,math.min(b,x)) end
local function round(x) return math.floor(x+.5) end
-- Smooth dB with Gaussian kernels, only using above-gate samples within a phrase.
-- A short gap can be bridged for context, but its own frames stay inactive.
function M.analyze(frames,hop,gate,ref,opts)
  opts=opts or {}; local fast=opts.fast or .025; local slow=opts.slow or .150
  local bridge=opts.bridge or .040
  local last,segment= nil,0
  for i,f in ipairs(frames) do
    f.active=f.db>=gate; f.segment=nil
    if f.active then
      if not last or f.t-frames[last].t>bridge+hop+1e-8 then segment=segment+1 end
      f.segment=segment; last=i
    end
  end
  local function smooth(i,sigma)
    local f=frames[i]; local radius=math.ceil(3*sigma/hop); local sum,w=0,0
    for j=math.max(1,i-radius),math.min(#frames,i+radius) do
      local q=frames[j]
      if q.segment==f.segment then
        local weight=math.exp(-.5*((q.t-f.t)/sigma)^2)
        sum=sum+weight*q.db; w=w+weight
      end
    end
    return w>0 and sum/w or f.db
  end
  for i,f in ipairs(frames) do
    if f.active then
      f.fast_db=smooth(i,fast); f.macro_db=smooth(i,slow)
      f.micro_db=f.fast_db-f.macro_db
      local p=frames[i-1]
      -- Positive envelope slope only; not an independent onset detector.
      f.attack_slope=p and p.segment==f.segment and p.fast_db and math.max(0,(f.fast_db-p.fast_db)/(f.t-p.t)) or 0
      f.transient_db=f.db-f.fast_db
    else
      f.fast_db,f.macro_db,f.micro_db,f.attack_slope,f.transient_db=nil,nil,nil,nil,nil
    end
  end
  return segment
end
-- Existing CC override used for legacy/fast/macro. Dual always uses CC1 + CC11.
-- Micro is relative, not a duplicate absolute dynamic envelope. CC11 neutral=100.
function M.controls(f,ref,range,profile,cc,mode)
  local function absolute(db) return round(profile.low+(profile.high-profile.low)*clamp(1+(db-ref)/range,0,1)) end
  local v={}
  if mode=='dual' or mode=='triple' then
    if mode=='triple' then v[7]=absolute(f.fast_db or f.db) end
    v[1]=absolute(f.macro_db or f.db)
    v[11]=f.active and round(clamp(100+2.5*f.micro_db,55,127)) or 55
  elseif cc>0 then
    local db=mode=='macro' and f.macro_db or mode=='fast' and f.fast_db or f.db
    v[cc]=absolute(db or f.db)
  end
  return v
end
function M.note_features(notes)
  for _,n in ipairs(notes) do
    local count,active,sum,slope,transient,lo,hi=0,0,0,0,0,nil,nil
    for _,f in ipairs(n.frames) do
      count=count+1
      if f.active then
        active=active+1; sum=sum+f.macro_db
        lo=math.min(lo or f.micro_db,f.micro_db); hi=math.max(hi or f.micro_db,f.micro_db)
        if f.t<n.s+.12 then slope=math.max(slope,f.attack_slope or 0); transient=math.max(transient,f.transient_db or 0) end
      end
    end
    n.active_fraction=active/math.max(1,count); n.macro_mean=active>0 and sum/active or nil
    n.micro_span=lo and hi-lo or nil; n.attack_slope=active>0 and slope or nil; n.transient_peak=active>0 and transient or nil
  end
end
return M
