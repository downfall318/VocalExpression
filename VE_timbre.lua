-- Level-invariant spectral shape evidence. A change is a candidate for
-- voiced articulation, NOT proof of a new note. Review by default.
local M={}
local min,max,abs=math.min,math.max,math.abs
local function median(a)
  if #a==0 then return 0 end
  table.sort(a); return (a[(#a+1)//2]+a[(#a+2)//2])/2
end
function M.detect(frames,hop,gate,sensitivity,hard)
  local sens=max(0,min(1,sensitivity or .75))
  local w=max(2,math.floor(.025/hop+.5))
  local function mean(a,b)
    local bands,count,pitch={},0,0
    for i=a,b do
      local f=frames[i]
      if f and f.timbre_bands and f.pitch and not f.interpolated and f.db>=gate+6 then
        count=count+1; pitch=pitch+f.pitch
        for j,v in ipairs(f.timbre_bands) do bands[j]=(bands[j] or 0)+v end
      end
    end
    if count<2 then return end
    for j,v in ipairs(bands) do bands[j]=v/count end
    return bands,pitch/count
  end
  for i=w+1,#frames-w do
    local a,p=mean(i-w,i-1)
    local b,q=mean(i+1,i+w)
    if a and b then
      local sum=0
      for j,v in ipairs(a) do sum=sum+(math.sqrt(v)-math.sqrt(b[j] or 0))^2 end
      -- Hellinger distance 0..1, independent of overall level. Reject
      -- evidence dominated by large pitch movement between windows.
      frames[i].timbre_change=math.sqrt(sum/2)
      frames[i].timbre_pitch_change=abs(p-q)
    end
  end
  local radius=max(4,math.floor(.15/hop+.5))
  local candidates={}
  for i=radius+2,#frames-radius-1 do
    local f=frames[i]; local v=f.timbre_change
    if v and v>(frames[i-1].timbre_change or 0) and v>=(frames[i+1].timbre_change or 0)
      and (f.timbre_pitch_change or math.huge)<=.75 and f.pitch and f.db>=gate+8 then
      local near={}
      for j=i-radius,i+radius do
        if abs(j-i)>2 and frames[j].timbre_change then near[#near+1]=frames[j].timbre_change end
      end
      local localBase=median(near)
      if #near>=8 and v>=.105-.065*sens and v-localBase>=.055-.035*sens then
        local ok=true
        for _,h in ipairs(hard or {}) do if abs(f.t-h.t)<.055 then ok=false; break end end
        if ok then candidates[#candidates+1]={t=f.t,index=i,score=v-localBase} end
      end
    end
  end
  table.sort(candidates,function(a,b) if a.score==b.score then return a.t<b.t end; return a.score>b.score end)
  local out={}
  for _,c in ipairs(candidates) do
    local ok=true; for _,d in ipairs(out) do if abs(c.t-d.t)<.06 then ok=false; break end end
    if ok then out[#out+1]=c; frames[c.index].timbre_candidate=true end
  end
  table.sort(out,function(a,b) return a.t<b.t end)
  return out
end
-- Automatic soft splits need both independent envelope and spectral
-- evidence. Spectral-only suggestions remain reviewable, never auto-cut.
function M.corroborate(soft,timbre)
  local out={}
  for _,s in ipairs(soft) do
    for _,t in ipairs(timbre) do
      if abs(s.t-t.t)<=.045 then out[#out+1]=s; break end
    end
  end
  return out
end
return M
