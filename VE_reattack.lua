-- Source-time offsets stay attached to the vocal when the project tempo changes.
local M={}
function M.detect(n,method,margin,vibrato)
  local cuts,targets={},{}
  local previous,t0,anchor,pending
  for _,f in ipairs(n.frames) do
    local t=f.project_sec-n.start_sec
    local pitch=f.accepted_midi
    if pitch and pitch>=0 and pitch<=127 and t>=0 and f.project_sec<=n.end_sec then
      pitch=pitch-vibrato(n,f.project_sec)/100
      if not previous or t<=t0 or t-t0>.100001 then
        anchor,pending=math.floor(pitch+.5),nil
      elseif pitch~=previous then
        local direction=pitch>previous and 1 or -1
        -- Keep a pending crossing through small reversals beyond the midpoint.
        if pending and (pitch-pending.level)*pending.direction<0 then pending=nil end
        while true do
          local level=anchor+direction*.5
          if (pitch-level)*direction<0 then break end
          local function crossing(edge)
            return t0+(t-t0)*(edge-previous)/(pitch-previous)
          end
          if not pending or pending.level~=level or pending.direction~=direction then
            pending={level=level,direction=direction,time=math.max(t0,crossing(level))}
          end
          local edge=level+direction*margin/100
          if (pitch-edge)*direction<0 then break end
          local at=method=='First' and pending.time or crossing(edge)
          if at>0 and at<n.end_sec-n.start_sec and (#cuts==0 or at>cuts[#cuts]) then
            cuts[#cuts+1]=at
            targets[#cuts]=anchor+direction
          end
          anchor,pending=anchor+direction,nil
        end
      end
      previous,t0=pitch,t
    else previous,t0,pending=nil,nil,nil end
  end
  return cuts,targets
end

-- A manually positioned gate takes the first voiced pitch inside that gate.
function M.manualPitches(n,offsets,vibrato)
  local result={}
  local frame=1
  for i,offset in ipairs(offsets) do
    local stop=n.start_sec+(offsets[i+1] or n.end_sec-n.start_sec)
    while n.frames[frame] and n.frames[frame].project_sec<n.start_sec+offset do frame=frame+1 end
    local j=frame
    while n.frames[j] and n.frames[j].project_sec<stop do
      local f=n.frames[j]
      if f.accepted_midi and f.accepted_midi>=0 and f.accepted_midi<=127 then
        result[i]=math.floor(f.accepted_midi-vibrato(n,f.project_sec)/100+.5)
        break
      end
      j=j+1
    end
    result[i]=result[i] or result[i-1] or n.midi_pitch
  end
  return result
end

function M.times(offsets,source,dest,sourceTime)
  local result={}
  for _,offset in ipairs(offsets) do
    local a,b=0,dest
    for _=1,32 do
      local mid=(a+b)/2
      if sourceTime(mid,source,dest)<offset then a=mid else b=mid end
    end
    result[#result+1]=(a+b)/2
  end
  return result
end

-- Mono PCM with short deterministic noise bursts at the onset and each split.
function M.writePreview(file,cuts,duration)
  local rate=22050
  local size=math.ceil((duration+.04)*rate)
  assert(size<0xffffffff-36,'Preview exceeds WAV size limit')
  assert(file:write(string.pack('<c4I4c4c4I4I2I2I4I4I2I2c4I4','RIFF',36+size,'WAVE','fmt ',16,1,1,rate,rate,1,8,'data',size)))
  local cursor,seed=0,47
  for i=0,#cuts do
    local start=math.floor((cuts[i] or 0)*rate)
    while cursor<start do
      local count=math.min(start-cursor,32768)
      assert(file:write(string.rep(string.char(128),count))); cursor=cursor+count
    end
    local stop=math.min(start+660,math.floor((cuts[i+1] or duration)*rate))
    local burst={}
    for j=start,stop-1 do
      seed=(48271*seed)%2147483647
      burst[#burst+1]=string.char(128+math.floor((seed/2147483647-.5)*150*(1-(j-start)/660)))
    end
    assert(file:write(table.concat(burst))); cursor=stop
  end
  while cursor<size do
    local count=math.min(size-cursor,32768)
    assert(file:write(string.rep(string.char(128),count))); cursor=cursor+count
  end
end
return M
