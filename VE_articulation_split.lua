-- Conservative subdivision of existing MIDI notes. Never invent a pitch
-- or split because F0 changed/disappeared. Acoustic evidence controls gates.
local M={}
local min,max,abs=math.min,math.max,math.abs
local function median(values)
  if #values==0 then return nil end
  table.sort(values)
  return (values[(#values+1)//2]+values[(#values+2)//2])/2
end
function M.split(notes,frames,hop,gate,sensitivity,events)
  local sens=max(0,min(1,sensitivity or .5))
  local minGate=.10-.04*sens
  local out,stats={}, {attacks=0,silences=0,parents=0,recoveries=0,soft=0}
  local cursor=1
  for index,n in ipairs(notes) do
    while frames[cursor] and frames[cursor].t<n.s do cursor=cursor+1 end
    local first,last=cursor,cursor-1
    while frames[last+1] and frames[last+1].t<n.e do last=last+1 end
    local function voiced(a,b,minimum,lookBehind)
      local count=0
      for i=max(lookBehind and 1 or first,a),min(last,b) do
        local v=frames[i]
        if v.pitch and not v.interpolated and v.db>=gate then count=count+1 end
      end
      return count>=(minimum or 3)
    end
    local function level(a,b,lookBehind)
      local values={}
      for i=max(lookBehind and 1 or first,a),min(last,b) do values[#values+1]=frames[i].db end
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
    -- Detect reattacks independently of the spectral-onset latch. Vocal
    -- consonants can be largely aperiodic and the F0 estimate often returns
    -- 30-100 ms AFTER the actual attack. Use a broader evidence window,
    -- but still require measured voicing on both sides (never just F0 loss).
    for k=first,last do
      local v=frames[k]
      if v.t-n.s>=minGate and n.e-v.t>=minGate
        and voiced(k-window(.19),k-window(.035),3,true)
        and voiced(k-window(.15),k-1,1)
        and voiced(k,k+window(.15)) then
        local before=level(k-window(.15),k-window(.065),true)
        local after=level(k+window(.025),k+window(.075))
        local valley=level(k-window(.05),k-1)
        local consonant=0
        local flagged=v.reAttack or v.onset
        for j=max(first,k-window(.03)),min(last,k+window(.02)) do
          consonant=max(consonant,frames[j].consonant or 0)
        end
        if before and after and valley then
          local dip=min(before,after)-valley
          local rise=after-valley
          local prior=frames[k-1]
          local edge=prior and v.db-prior.db or 0
          local strongConsonant=v.reAttack and consonant>=.50-.20*sens
          local dipAttack=flagged and dip>=6-2*sens and rise>=8-3*sens
          local supportedConsonant=v.reAttack and consonant>=.22-.08*sens and dip>=3-1*sens and rise>=4-1.5*sens
          -- Independent fallback: actual envelope valley plus a sharp new
          -- rising edge, with aperiodicity or a substantial dip. No attack
          -- flag required; an unbroken vowel with ordinary vibrato is not
          -- enough. The timestamp is the attack, not the F0 recovery.
          local uncertain=0
          for j=max(first,k-window(.06)),min(last,k+window(.02)) do
            if not frames[j].pitch then uncertain=uncertain+1 end
          end
          local recovery=dip>=9-3*sens and rise>=10-3*sens
            and edge>=4-1.5*sens and (uncertain>=2 or dip>=14-3*sens)
          if strongConsonant or dipAttack or supportedConsonant or recovery then
            candidates[#candidates+1]={s=v.t-.006,e=v.t,kind=1,
              score=10*consonant+max(0,dip)+.5*max(0,rise)+max(0,edge)*.3+(flagged and 5 or 0),at=k,
              recovery=not flagged and recovery}
          end
        end
      end
    end
    for _,e in ipairs(events or {}) do
      if e.t-.006-n.s>=minGate and n.e-e.t>=minGate then
        candidates[#candidates+1]={s=e.t-.006,e=e.t,kind=1,score=e.soft and (20+e.score) or (80+math.min(15,e.score*.1)),at=e.index,recovery=not e.soft,soft=e.soft}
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
      local start,kind=n.s,n.split_kind or 0
      local function add(finish)
        out[#out+1]={s=start,e=finish,pitch=n.pitch,vel=n.vel,ch=n.ch,
          source_note_index=index,tuning_center=center,split_kind=kind}
      end
      for _,c in ipairs(chosen) do
        add(c.s); start,kind=c.e,c.kind
        frames[c.at].split_attack=true
        if c.recovery then stats.recoveries=stats.recoveries+1 end
        if c.soft then stats.soft=stats.soft+1 end
        if c.kind==1 then stats.attacks=stats.attacks+1 else stats.silences=stats.silences+1 end
      end
      add(n.e)
    end
    cursor=last+1
  end
  return out,stats
end
return M
