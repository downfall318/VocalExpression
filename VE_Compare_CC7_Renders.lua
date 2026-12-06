-- @description Vocal Expression: Compare two MIDI items ignoring CC7 volume
-- Read-only diagnostic: compare effective channel messages at relative project times.
local R=reaper
local function fail(s) R.MB(s,'VE MIDI comparison',0) end
if R.CountSelectedMediaItems(0)~=2 then
  return fail('Select exactly two MIDI items (baseline and CC7-edited).')
end
local function read(item)
  local take=R.GetActiveTake(item)
  assert(take and R.TakeIsMIDI(take),'Both selected items must have active MIDI takes.')
  local ok,buf=R.MIDI_GetAllEvts(take,'')
  assert(ok,'Could not read MIDI events.')
  local origin=R.GetMediaItemInfo_Value(item,'D_POSITION')
  local pos,ppq=1,0
  local events,volume,bends={},0,0
  while pos<=#buf do
    local delta,flags,msg
    delta,flags,msg,pos=string.unpack('i4Bs4',buf,pos)
    ppq=ppq+delta
    local status=msg:byte(1)
    if status and status>=0x80 and status<0xF0 then
      local kind=status & 0xF0
      if kind==0xB0 and msg:byte(2)==7 then
        volume=volume+1
      else
        local t=R.MIDI_GetProjTimeFromPPQPos(take,ppq)-origin
        local hex=msg:gsub('.',function(c) return string.format('%02X ',c:byte()) end)
        events[#events+1]={t=t,msg=msg,muted=flags&2,hex=hex}
        if kind==0xE0 then bends=bends+1 end
      end
    end
  end
  return {events=events,volume=volume,bends=bends}
end
local ok,result=pcall(function()
  local a,b=read(R.GetSelectedMediaItem(0,0)),read(R.GetSelectedMediaItem(0,1))
  local out={string.format('A: %d non-CC7 events, %d bends, %d CC7 events',#a.events,a.bends,a.volume),
    string.format('B: %d non-CC7 events, %d bends, %d CC7 events',#b.events,b.bends,b.volume)}
  local function describe(e)
    return e and string.format('%.6f s: %s%s',e.t,e.hex,e.muted~=0 and '(muted)' or '') or '(missing)'
  end
  local mismatch
  for i=1,math.max(#a.events,#b.events) do
    local x,y=a.events[i],b.events[i]
    if not x or not y or x.msg~=y.msg or x.muted~=y.muted or math.abs(x.t-y.t)>.0001 then
      mismatch=i
      out[#out+1]=string.format('First non-CC7 difference at event %d:\nA: %s\nB: %s',i,describe(x),describe(y))
      break
    end
  end
  if not mismatch then
    out[#out+1]='PASS: all non-CC7 channel messages, their order and relative timing match (0.1 ms tolerance).'
    out[#out+1]='If pitch still differs, test each item alone with identical instrument settings, routing, and MIDI FX.'
  else
    out[#out+1]='FAIL: the MIDI differs beyond CC7. Check the first differing event before changing the curve algorithm.'
  end
  return table.concat(out,'\n\n')
end)
if not ok then return fail(tostring(result)) end
R.ShowConsoleMsg(result..'\n')
R.MB(result,'VE MIDI comparison',0)
