-- Shared physical-pitch reconstruction, independent of instrument dynamics.
local M={}
function M.valid(v)
  return type(v)=='number' and v==v and math.abs(v)<math.huge
end
function M.cents(pitch,base)
  if M.valid(pitch) and M.valid(base) then return 100*(pitch-base) end
end
-- Saturate only at the actual MIDI range, not an arbitrary tracking threshold.
function M.encode(cents,range,stats)
  assert(M.valid(cents) and M.valid(range) and range>0)
  if stats then
    stats.peak=math.max(stats.peak or 0,math.abs(cents))
    if math.abs(cents)>100*range+1e-6 then stats.clipped=(stats.clipped or 0)+1 end
  end
  return math.floor(math.max(0,math.min(16383,8192+8192*cents/(100*range)))+.5)
end
-- REAPER may inherit linear/Bezier shapes from user preferences. A bend
-- value must never interpolate toward the next note's different anchor.
-- Use explicit sampled (square) pitch events; leave expression CC untouched.
function M.sampledBends(R,take)
  if not (R.MIDI_GetCC and R.MIDI_SetCCShape and R.MIDI_CountEvts) then return end
  local _,_,count=R.MIDI_CountEvts(take)
  for i=0,count-1 do
    local ok,_,_,_,status=R.MIDI_GetCC(take,i)
    if ok and status==0xE0 then assert(R.MIDI_SetCCShape(take,i,0,0,true)) end
  end
  R.MIDI_Sort(take)
end
return M
