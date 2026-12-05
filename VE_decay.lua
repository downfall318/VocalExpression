-- Note-local decay evidence, and conservative optional note-off policies.
local M={}
function M.analyze(notes,hop,mode,tail_ms,gate)
  for i,n in ipairs(notes) do
    local fs=n.frames; local peak,pi=-math.huge,nil
    local reference=n.level
    for j,f in ipairs(fs) do
      -- Fast envelope only where measured above the gate; avoid macro cross-note bias.
      if f.fast_db and f.fast_db>peak then peak,pi=f.fast_db,j end
    end
    n.render_end=n.e; n.release_candidate=nil
    if pi and reference and #fs-pi>=3 then
      -- End level uses last three measured frames, including below-gate evidence.
      local sum=0; for j=#fs-2,#fs do sum=sum+math.max(gate-12,fs[j].db) end
      local finish=sum/3; local elapsed=fs[#fs].t-fs[pi].t
      n.decay_drop=peak-finish; n.decay_span=elapsed
      n.decay_rate=elapsed>0 and n.decay_drop/elapsed or nil
      -- Candidate = start of final uninterrupted low-level run, not a guessed instrument RT60.
      -- Require 12 dB below representative note level for >=60ms, and preserve >=60ms gate.
      local threshold=reference-12; local j=#fs
      while j>=pi and fs[j].db<=threshold do j=j-1 end
      local k=j+1
      if k<=#fs and (#fs-k+1)*hop>=.06-1e-8 and fs[k].t>=n.s+.06 and n.e-fs[k].t>=.05 then
        n.release_candidate=fs[k].t
        if mode=='infer' then n.render_end=n.release_candidate end
      end
    end
    -- Fixed extra gate, not a synthesized decay. Avoid overlapping identical pitches.
    if mode=='ring' then
      n.render_end=n.e+tail_ms/1000
      for j=i+1,#notes do
        if notes[j].s>=n.render_end then break end
        if notes[j].pitch==n.pitch and notes[j].ch==n.ch then n.render_end=notes[j].s; break end
      end
    end
  end
end
return M
