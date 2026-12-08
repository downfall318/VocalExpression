-- Detect repeated syllables on the continuous amplitude envelope, independent
-- of the MIDI grid and of whether F0 exists during the consonant.
local M={}
local min,max,abs=math.min,math.max,math.abs
local function med(a)
  if #a==0 then return nil end
  table.sort(a); return (a[(#a+1)//2]+a[(#a+2)//2])/2
end
function M.detect(frames,hop,gate,sensitivity)
  local sens=max(0,min(1,sensitivity or .5))
  local function w(t) return max(1,math.floor(t/hop+.5)) end
  local function level(a,b)
    local x={}; for i=max(1,a),min(#frames,b) do x[#x+1]=frames[i].db end
    return med(x)
  end
  local function voiced(a,b)
    local count=0
    for i=max(1,a),min(#frames,b) do
      local f=frames[i]
      if f.db>=gate and not f.interpolated and (f.pitch or (f.rawmidi and (f.confidence or 0)>=.78)) then count=count+1 end
    end
    return count>=3
  end
  local candidates={}
  for i=w(.30)+1,#frames-w(.17) do
    local f=frames[i]; local edge=f.db-frames[i-1].db
    if edge>=4-2*sens then
      local after=level(i+w(.02),i+w(.07))
      local valley=level(i-w(.04),i-1)
      if after and valley and after-valley>=11-2*sens and after>=gate+10 and f.db>=after-13 then
        local before=-math.huge
        for j=i-w(.30),i-w(.07) do before=max(before,level(j,j+w(.04))) end
        local dip=min(before,after)-valley
        if dip>=9-2*sens and after>=before-12 and voiced(i-w(.30),i-w(.04)) and voiced(i,i+w(.16)) then
          candidates[#candidates+1]={t=f.t,index=i,score=dip+after-valley+edge*.5}
        end
      end
    end
  end
  table.sort(candidates,function(a,b) if a.score==b.score then return a.t<b.t end; return a.score>b.score end)
  local out={}
  for _,c in ipairs(candidates) do
    local ok=true; for _,d in ipairs(out) do if abs(c.t-d.t)<.10-.04*sens-1e-8 then ok=false; break end end
    if ok then out[#out+1]=c; frames[c.index].reattack_candidate=true end
  end
  table.sort(out,function(a,b) return a.t<b.t end)
  return out
end
-- Match strong acoustic attacks to nearby already-existing MIDI boundaries.
-- Only adjust adjacent note pairs; never delete or change a pitch or move
-- a phrase edge. Each acoustic event is used at most once.
function M.align(notes,events,frames,sensitivity)
  local out={}; for i,n in ipairs(notes) do local c={}; for k,v in pairs(n) do c[k]=v end; out[i]=c end
  local minGate=.10-.04*(sensitivity or .5)
  local pairsList={}
  for i=2,#out do
    local a,b=out[i-1],out[i]
    if abs(b.s-a.e)<=.035 then
      for j,e in ipairs(events) do
        local dt=abs(b.s-e.t)
        if dt<=.22 and e.t-.006-a.s>=minGate and b.e-e.t>=minGate then
          pairsList[#pairsList+1]={i=i,j=j,dt=dt}
        end
      end
    end
  end
  table.sort(pairsList,function(a,b) if a.dt==b.dt then return a.i<b.i end; return a.dt<b.dt end)
  local used,matched,moved={}, {},0
  for _,p in ipairs(pairsList) do
    local a,b=out[p.i-1],out[p.i]; local e=events[p.j]
    if not used[p.j] and not matched[p.i] and e.t-.006-a.s>=minGate and b.e-e.t>=minGate then
      used[p.j]=true; matched[p.i]=true
      if abs(e.t-b.s)>.011 then moved=moved+1 end
      a.e=e.t-.006; b.s=e.t; b.split_kind=3
      frames[e.index].split_attack=true
    end
  end
  local remaining={}; for j,e in ipairs(events) do if not used[j] then remaining[#remaining+1]=e end end
  return out,remaining,moved
end
return M
