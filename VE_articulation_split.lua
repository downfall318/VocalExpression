-- Conservative subdivision of existing MIDI notes. Never invent a pitch
-- or split because F0 changed/disappeared. Acoustic evidence controls gates.
local M={}
local min,max,abs=math.min,math.max,math.abs
local function median(values)
  if #values==0 then return nil end
  table.sort(values)
  return (values[(#values+1)//2]+values[(#values+2)//2])/2
end
function M.split(notes,frames,hop,gate,sensitivity)
  local sens=max(0,min(1,sensitivity or .5))
  local minGate=.10-.04*sens
  local out,stats={}, {attacks=0,silences=0,parents=0}
  local cursor=1
  for index,n in ipairs(notes) do
    while frames[cursor] and frames[cursor].t<n.s do cursor=cursor+1 end
    local first,last=cursor,cursor-1
    while frames[last+1] and frames[last+1].t<n.e do last=last+1 end
    local function voiced(a,b)
      local count=0
      for i=max(first,a),min(last,b) do
        local v=frames[i]
        if v.pitch and not v.interpolated and v.db>=gate then count=count+1 end
      end
      return count>=3
    end
    local function level(a,b)
      local values={}
      for i=max(first,a),min(last,b) do values[#values+1]=frames[i].db end
      return median(values)
    end
    local function window(seconds) return max(1,math.floor(seconds/hop+.5)) end
    local candidates={}
    local i=first
    -- Only genuine quiet intervals qualify as a gap. An unvoiced or
    -- uncertain pitch on an audible vowel is never sufficient.
    while i<=last do
      if frames[i].db<gate and not frames[i].pitch then
        local a=i
        while i<=last and frames[i].db<gate and not frames[i].pitch do i=i+1 end
        if i<=last and (i-a)*hop>=.045
          and voiced(a-window(.12),a-1) and voiced(i,i+window(.12)) then
          candidates[#candidates+1]={s=frames[a].t,e=frames[i].t,kind=2,score=100,at=i}
        end
      else i=i+1 end
    end
    -- Find a new onset inside a held source note. Accept a pronounced
    -- consonant attack or a sharp energy recovery from an actual valley,
    -- with measured pitch evidence on both sides of the event.
    for k=first,last do
      local v=frames[k]
      if (v.reAttack or v.onset) and v.t-n.s>=minGate and n.e-v.t>=minGate
        and voiced(k-window(.13),k-window(.035))
        and voiced(k,k+window(.10)) then
        local before=level(k-window(.12),k-window(.06))
        local after=level(k+window(.015),k+window(.055))
        local valley=level(k-window(.045),k-1)
        local consonant=0
        for j=max(first,k-window(.02)),min(last,k+window(.02)) do
          consonant=max(consonant,frames[j].consonant or 0)
        end
        if before and after and valley then
          local dip=min(before,after)-valley
          local rise=after-valley
          local strongConsonant=v.reAttack and consonant>=.50-.20*sens
          local dipAttack=dip>=6-2*sens and rise>=8-3*sens
          local supportedConsonant=v.reAttack and consonant>=.22-.08*sens and dip>=3-1*sens and rise>=4-1.5*sens
          if strongConsonant or dipAttack or supportedConsonant then
            candidates[#candidates+1]={s=v.t,e=v.t,kind=1,score=10*consonant+max(0,dip)+.5*max(0,rise),at=k}
          end
        end
      end
    end
    -- Select strongest non-conflicting events. Silence has priority over
    -- nearby onset flags; no child gate shorter than the minimum is made.
    table.sort(candidates,function(a,b) return a.score==b.score and a.s<b.s or a.score>b.score end)
    local chosen={}
    for _,c in ipairs(candidates) do
      local ok=c.s-n.s>=minGate-1e-8 and n.e-c.e>=minGate-1e-8
      for _,d in ipairs(chosen) do
        if not (c.e<=d.s-minGate+1e-8 or c.s>=d.e+minGate-1e-8) then ok=false; break end
      end
      if ok then chosen[#chosen+1]=c end
    end
    table.sort(chosen,function(a,b) return a.s<b.s end)
    if #chosen==0 then
      local copy={}; for key,value in pairs(n) do copy[key]=value end
      copy.source_note_index=index
      out[#out+1]=copy
    else
      stats.parents=stats.parents+1
      -- Keep one centering reference for all children. Retuning each
      -- fragment separately would flatten or distort an existing slide.
      local pitches={}
      for k=first,last do if frames[k].pitch then pitches[#pitches+1]=frames[k].pitch end end
      local center=median(pitches)
      local start,kind=n.s,0
      local function add(finish)
        out[#out+1]={s=start,e=finish,pitch=n.pitch,vel=n.vel,ch=n.ch,
          source_note_index=index,tuning_center=center,split_kind=kind}
      end
      for _,c in ipairs(chosen) do
        add(c.s); start,kind=c.e,c.kind
        frames[c.at].split_attack=true
        if c.kind==1 then stats.attacks=stats.attacks+1 else stats.silences=stats.silences+1 end
      end
      add(n.e)
    end
    cursor=last+1
  end
  return out,stats
end
return M
