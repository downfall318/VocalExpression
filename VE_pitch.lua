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
-- Interpolate absolute F0 at a connected note onset, using immediately
-- neighboring accepted voiced frames. Never bridge silence or a large jump.
function M.boundary(t,prevEnd,prevTime,prevPitch,nextTime,nextPitch)
  if not (M.valid(prevEnd) and M.valid(prevTime) and M.valid(prevPitch)
    and M.valid(nextTime) and M.valid(nextPitch)) then return nil end
  if math.abs(t-prevEnd)>.001 or prevTime>t or nextTime<t
    or t-prevTime>.021 or nextTime-t>.021 or nextTime-prevTime>.021
    or math.abs(nextPitch-prevPitch)>1.5 then return nil end
  if nextTime==prevTime then return nextPitch end
  return prevPitch+(nextPitch-prevPitch)*(t-prevTime)/(nextTime-prevTime)
end
return M
