-- Vocal Expression v0.1: pure Lua DSP and feature extraction. No REAPER dependency.
local M={}
local dir=debug.getinfo(1,"S").source:sub(2):match("^(.*[/\\])") or ""
local T=dofile(dir.."VE_tracker.lua")
local log10=function(x) return math.log(math.max(x,1e-12),10) end
local function clamp(x,a,b) return math.max(a,math.min(b,x)) end
M.clamp=clamp
function M.percentile(a,p)
  if #a==0 then return nil end
  local b={table.unpack(a)}; table.sort(b)
  local x=1+(#b-1)*p; local k=math.floor(x)
  return b[k]+(b[math.min(k+1,#b)]-b[k])*(x-k)
end
function M.midi(hz) return 69+12*math.log(hz/440,2) end
-- Fixed-comparison-length YIN, parabolic refinement. Confidence = 1-CMND, not a probability.
function M.yin(x,sr,minhz,maxhz,confidence)
  local lo=math.max(2,math.floor(sr/maxhz)); local hi=math.ceil(sr/minhz)
  local n=#x-hi-1; if n<hi then return nil,0 end
  local d={[0]=1}; local running=0
  for tau=1,hi+1 do
    local sum=0
    for j=1,n do local e=x[j]-x[j+tau]; sum=sum+e*e end
    running=running+sum; d[tau]=running>1e-15 and sum*tau/running or 1
  end
  local best=nil
  for tau=lo,hi do
    if d[tau]<0.15 and d[tau]<=d[tau-1] and d[tau]<=d[tau+1] then best=tau; break end
  end
  if not best then
    for tau=lo,hi do
      if d[tau]<=d[tau-1] and d[tau]<=d[tau+1] and (not best or d[tau]<d[best]) then best=tau end
    end
  end
  local candidates=T.candidates(d,sr,lo,hi,confidence)
  if not best then return nil,0,candidates end
  local q=clamp(1-d[best],0,1)
  if q<(confidence or 78)/100 then return nil,q,candidates end
  local a,b,c=d[best-1],d[best],d[best+1]; local denom=a-2*b+c
  local delta=math.abs(denom)>1e-12 and clamp(0.5*(a-c)/denom,-0.5,0.5) or 0
  return sr/(best+delta),q,candidates
end
-- 24 kHz waveform; centered 20 ms amplitude, 60 ms pitch window decimated to 12 kHz.
function M.frame(x,sr,minhz,maxhz,confidence)
  local mid=(#x+1)/2; local half=math.floor(sr*0.010)
  local lo=math.max(1,math.ceil(mid-half)); local hi=math.min(#x,math.floor(mid+half))
  local sum,peak,zcr=0,0,0
  for i=lo,hi do local v=x[i]; sum=sum+v*v; peak=math.max(peak,math.abs(v)); if i>lo and v*x[i-1]<0 then zcr=zcr+1 end end
  local rms=math.sqrt(sum/(hi-lo+1)); local db=20*log10(rms)
  local hz,q,candidates=nil,0,{}
  if db>-75 then
    local y={}; local mean=0
    for i=3,#x-2,2 do
      local v=(x[i-2]+4*x[i-1]+6*x[i]+4*x[i+1]+x[i+2])/16
      y[#y+1]=v; mean=mean+v
    end
    mean=mean/#y; for i=1,#y do y[i]=y[i]-mean end
    hz,q,candidates=M.yin(y,sr/2,minhz,maxhz,confidence)
  end
  return {rms=rms,db=db,peak=peak,zcr=zcr/math.max(1,hi-lo),hz=hz,confidence=q,candidates=candidates,rawmidi=hz and M.midi(hz) or nil}
end
-- Relative level, silence gate and isolated outlier detection; raw estimates are never overwritten.
function M.prepare(frames,notes,cfg)
  cfg=cfg or {}
  local threshold=(cfg.confidence or 78)/100
  local levels={}
  for _,f in ipairs(frames) do if f.hz and f.confidence>=threshold then levels[#levels+1]=f.db end end
  local ref=M.percentile(levels,0.95) or -30
  local gate=math.max(-75,ref-42)
  local pitchGate=math.max(-75,ref+(cfg.noise or -42))
  for i,f in ipairs(frames) do
    f.voiced=f.hz~=nil and f.confidence>=threshold and f.db>=gate
    f.pitch=f.voiced and f.rawmidi or nil
    local a,b=frames[i-1],frames[i+1]
    if f.pitch and a and b and a.rawmidi and b.rawmidi and a.db>=gate and b.db>=gate and math.abs(a.rawmidi-b.rawmidi)<0.6 and math.abs(f.pitch-(a.rawmidi+b.rawmidi)/2)>1.5 then
      f.pitch=nil; f.voiced=false; f.outlier=true
    end
  end
  if notes then T.track(frames,notes,pitchGate,cfg) end
  return ref,gate
end
-- Sinusoidal fit on longest uninterrupted steady voiced segment after linear detrending.
-- A descriptive candidate, not a guaranteed intentional vibrato classification.
function M.vibrato(fs,hop)
  if #fs<2 then return nil end
  local best,run={},{}
  for _,f in ipairs(fs) do
    if f.pitch and (not run[#run] or (f.t-run[#run].t<1.5*hop and math.abs(f.pitch-run[#run].pitch)<0.8)) then run[#run+1]=f
    else if #run>#best then best=run end; run={}; if f.pitch then run[1]=f end end
  end
  if #run>#best then best=run end
  local n=#best; if n*hop<0.55 then return nil end
  local mt,mp=0,0
  for _,f in ipairs(best) do mt=mt+f.t; mp=mp+100*f.pitch end; mt=mt/n; mp=mp/n
  local xx,xy=0,0
  for _,f in ipairs(best) do local t=f.t-mt; xx=xx+t*t; xy=xy+t*(100*f.pitch-mp) end
  local slope=xy/math.max(xx,1e-12); local y,energy={},0
  for i,f in ipairs(best) do y[i]=100*f.pitch-mp-slope*(f.t-mt); energy=energy+y[i]^2 end
  if energy/n<9 then return nil end
  local winner=nil
  for step=0,60 do
    local rate=3+0.1*step
    if n*hop*rate>=2.5 then
      local cc,ss,cs,yc,ys=0,0,0,0,0
      for i,f in ipairs(best) do local p=2*math.pi*rate*(f.t-mt); local c,s=math.cos(p),math.sin(p); cc=cc+c*c; ss=ss+s*s; cs=cs+c*s; yc=yc+y[i]*c; ys=ys+y[i]*s end
      local det=cc*ss-cs*cs
      if det>1e-9 then
        local a=(yc*ss-ys*cs)/det; local b=(ys*cc-yc*cs)/det
        local score=clamp((a*yc+b*ys)/energy,0,1)
        if not winner or score>winner.score then winner={rate=rate,depth=math.sqrt(a*a+b*b),score=score,span=n*hop,cos_coeff=a,sin_coeff=b,origin=mt,first=best[1].t,last=best[n].t} end
      end
    end
  end
  if winner and winner.score>=0.55 and winner.depth>=8 then return winner end
end
function M.analyze_notes(notes,frames,hop,gate)
  local cursor=1
  for i,n in ipairs(notes) do
    while frames[cursor] and frames[cursor].t<n.s do cursor=cursor+1 end
    local j=cursor; local fs,ps,levels={}, {}, {}; local voiced=0; local first,last
    while frames[j] and frames[j].t<n.e do
      local f=frames[j]; fs[#fs+1]=f; f.note=i
      if f.pitch then voiced=voiced+1; ps[#ps+1]=f.pitch; first=first or f.t; last=f.t end
      if f.db>=gate then levels[#levels+1]=f.db end
      j=j+1
    end
    n.frames=fs; n.center=M.percentile(ps,0.5); n.voiced_fraction=voiced/math.max(1,#fs)
    n.first_voiced=first; n.last_voiced=last; n.level=M.percentile(levels,0.75)
    n.attack_peak=nil; local peak=0
    for _,f in ipairs(fs) do if f.t<n.s+0.10 then peak=math.max(peak,f.rms) end end
    if peak>0 then n.attack_peak=20*log10(peak) end
    local t20,t80
    for _,f in ipairs(fs) do
      if f.t>=n.s+0.12 then break end
      if not t20 and f.rms>=peak*0.2 and peak>0 then t20=f.t end
      if t20 and f.rms>=peak*0.8 then t80=f.t; break end
    end
    n.attack_ms=t20 and t80 and 1000*(t80-t20) or nil
    n.vibrato=M.vibrato(fs,hop)
    for _,f in ipairs(fs) do
      f.raw_cents=f.rawmidi and 100*(f.rawmidi-n.pitch) or nil
      f.centered_cents=f.pitch and n.center and 100*(f.pitch-n.center) or nil
    end
    n.transition='phrase_start'
    if i>1 then
      local p=notes[i-1]; n.gap=n.s-p.e
      local start=p.e-0.035; local finish=n.s+0.035; local total,v=0,0
      -- Inspect a short boundary region, including the gap itself.
      local k=cursor-1; while k>1 and frames[k].t>=start do k=k-1 end
      while frames[k] and frames[k].t<=finish do if frames[k].t>=start then total=total+1; if frames[k].voiced then v=v+1 end end; k=k+1 end
      n.boundary_voicing=total>0 and v/total or nil
      if n.gap>0.12 then n.transition='separated_candidate'
      elseif n.boundary_voicing and n.boundary_voicing>=0.8 then n.transition='connected_candidate'
      else n.transition='rearticulated_or_uncertain' end
    end
  end
end
function M.dynamic(db,ref,range,floor,ceiling)
  return math.floor(floor+(ceiling-floor)*clamp(1+(db-ref)/range,0,1)+0.5)
end
return M
