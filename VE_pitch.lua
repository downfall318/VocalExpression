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
-- Centering is a tuning correction in absolute pitch space, not a new
-- coordinate system at every MIDI boundary. Blend correction offsets only
-- where neighboring accepted F0 supports a connected transition.
function M.centerConnected(notes)
  local joins={}
  for i=2,#notes do
    local a,b=notes[i-1],notes[i]
    local x,y=a.frames[#a.frames],b.frames[1]
    if x and y and M.valid(a.center) and M.valid(b.center)
      and M.boundary(b.s,a.e,x.t,x.pitch,y.t,y.pitch) then
      joins[i]={correction=((a.pitch-a.center)+(b.pitch-b.center))/2,
        left=math.min(.08,(a.e-a.s)*.45),right=math.min(.08,(b.e-b.s)*.45)}
    end
  end
  local function smooth(u) u=math.max(0,math.min(1,u)); return u*u*(3-2*u) end
  for i,n in ipairs(notes) do
    if M.valid(n.center) then
      local correction=n.pitch-n.center
      for _,v in ipairs(n.frames) do
        if M.valid(v.pitch) then
          local c=correction
          local a,b=joins[i],joins[i+1]
          if a and v.t<n.s+a.right then
            c=a.correction+(correction-a.correction)*smooth((v.t-n.s)/a.right)
          elseif b and v.t>n.e-b.left then
            c=correction+(b.correction-correction)*smooth((v.t-(n.e-b.left))/b.left)
          end
          v.centered_render_cents=M.cents(v.pitch+c,n.pitch)
        end
      end
    end
  end
  return joins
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
