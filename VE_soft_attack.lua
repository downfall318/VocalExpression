-- Cycle-scale amplitude envelope; 5 ms sampling, not 5 ms RMS windows.
-- A window covering one estimated period avoids mistaking carrier cycles
-- for syllable attacks. Peak and RMS are combined in dB.
local M={}
local min,max,abs=math.min,math.max,math.abs
function M.measure(x,sr,hz)
  local half=math.floor(sr*max(.006,min(.020,1/(hz or 100)))/2+.5)
  local mid=(#x+1)/2
  local function sample(offset)
    local c=math.floor(mid+offset*sr+.5)
    local sum,peak,count=0,0,0
    for i=max(1,c-half),min(#x,c+half) do
      local v=x[i]; sum=sum+v*v; peak=max(peak,abs(v)); count=count+1
    end
    return 10*math.log(max(1e-12,peak),10)+5*math.log(max(1e-12,sum/max(1,count)),10)
  end
  return sample(0),sample(.005)
end
local function median3(a,b,c) return a+b+c-min(a,b,c)-max(a,b,c) end
function M.detect(frames,hop,gate,sensitivity,hard)
  local sens=max(0,min(1,sensitivity or .5))
  local a={}
  for i,f in ipairs(frames) do
    if f.soft_db and f.soft_db_next then
      a[#a+1]={t=f.t,v=f.soft_db,index=i}
      a[#a+1]={t=f.t+.005,v=f.soft_db_next,index=i}
    end
  end
  local out={}; if #a<35 then return out end
  for i=2,#a-1 do a[i].y=median3(a[i-1].v,a[i].v,a[i+1].v) end
  a[1].y=a[1].v; a[#a].y=a[#a].v
  local threshold=5.5-4.5*sens
  local function voiced(i,j)
    local count=0; for k=max(1,i),min(#frames,j) do
      local f=frames[k]; if f.pitch and f.db>=gate and not f.interpolated then count=count+1 end
    end
    return count>=3
  end
  local candidates={}
  for i=17,#a-17 do
    local v=a[i].y
    if v<=a[i-1].y and v<a[i+1].y then
      local left,right=-math.huge,-math.huge
      for j=i-16,i-4 do left=max(left,a[j].y) end
      for j=i+4,i+16 do right=max(right,a[j].y) end
      local depth=min(left,right)-v
      if depth>=threshold and depth<=12 and v>=gate+6 and abs(left-right)<=7 then
        local onset
        for j=i+1,i+10 do
          if a[j].y>=v+.45*depth then onset=j; break end
        end
        local k=a[i].index
        if onset and voiced(k-8,k-1) and voiced(k+1,k+9) then
          local t=a[onset].t; local idx=a[onset].index
          -- Snap to the analysis grid so reports and note timing agree.
          if t-frames[idx].t>=.004 and frames[idx+1] then idx=idx+1 end
          t=frames[idx].t
          local ok=true
          for _,h in ipairs(hard or {}) do if abs(t-h.t)<.085 then ok=false; break end end
          if ok then candidates[#candidates+1]={t=t,index=idx,score=depth,soft=true} end
        end
      end
    end
  end
  table.sort(candidates,function(x,y) if x.score==y.score then return x.t<y.t end; return x.score>y.score end)
  for _,c in ipairs(candidates) do
    local ok=true; for _,d in ipairs(out) do if abs(c.t-d.t)<.10-.04*sens-1e-8 then ok=false; break end end
    if ok then out[#out+1]=c; frames[c.index].soft_attack_candidate=true end
  end
  table.sort(out,function(x,y) return x.t<y.t end)
  return out
end
return M
