-- Run with texlua from the repository root.
local function scenario(change)
  local now,step,state,cleanup=0,nil,0,0
  local result,reads='',0
  local R={}
  local ccs={}
  function R.GetPlayState() return 0 end
  function R.CountSelectedMediaItems() return 2 end
  function R.GetSelectedMediaItem(_,i) return i==0 and 'vocal' or 'notes' end
  function R.GetActiveTake(item) return item..'Take' end
  function R.TakeIsMIDI(t) return t=='notesTake' end
  function R.GetMediaItemTrack() return 'folder with receives' end
  function R.GetMediaTrackInfo_Value() return 0 end
  function R.GetMediaItemInfo_Value(_,k)
    if k=='D_POSITION' then return 12 elseif k=='D_LENGTH' then return .3 end
    return 0
  end
  function R.GetMediaItemTakeInfo_Value(_,k) return k=='D_PLAYRATE' and 1 or 0 end
  function R.GetTakeNumStretchMarkers() return 0 end
  function R.GetMediaItemTake_Source(t) return t end
  function R.GetMediaSourceLength() return 20,false end
  function R.MIDI_CountEvts(t) return true,1,t=='outTake' and #ccs or 0 end
  function R.MIDI_GetNote() return true,false,false,0,1,0,60,80 end
  function R.MIDI_GetProjTimeFromPPQPos(_,p) return 12+p*.3 end
  function R.MIDI_GetAllEvts() return true,change=='midi' and state>0 and 'edited' or 'original' end
  function R.EnumProjects() return 42 end
  function R.GetProjectStateChangeCount() return state end
  function R.CreateTakeAudioAccessor(t) assert(t=='vocalTake'); return 1 end
  function R.GetAudioAccessorStartTime() return 0 end
  function R.GetAudioAccessorEndTime() return .3 end
  function R.GetMediaSourceNumChannels() return 1 end
  function R.new_array() return {clear=function() end} end
  function R.GetAudioAccessorSamples(_,sr,_,start,count,b)
    assert(start>=-1e-9 and start+count/sr<=.300001)
    for j=1,count do b[j]=.3*math.sin(2*math.pi*220*(start+j/sr)) end
    reads=reads+1
    return 1
  end
  function R.TimeMap2_timeToQN(_,t) return t*(change=='tempo' and state>0 and 3 or 2) end
  function R.CountTempoTimeSigMarkers() return 0 end
  function R.AudioAccessorStateChanged() return change=='audio' and state>0 end
  function R.ValidatePtr2() return true end
  function R.DestroyAudioAccessor() cleanup=cleanup+1 end
  function R.time_precise() now=now+.04; return now end
  function R.defer(fn) step=fn end
  function R.atexit() end
  function R.GetResourcePath() return '/mock' end
  function R.RecursiveCreateDirectory() end
  function R.GetMediaSourceFileName() return 'vocal.wav' end
  function R.SetExtState() end
  function R.MB(msg) result=msg; return change=='render' and 6 or 7 end
  function R.CountTracks() return 1 end
  function R.GetTrack() return 'out' end
  function R.CreateNewMIDIItemInProj() return 'out' end
  function R.MIDI_GetPPQPosFromProjTime(_,t) return t*960 end
  function R.MIDI_InsertCC(_,_,_,tick,status,ch,cc,v)
    ccs[#ccs+1]={tick,status,ch,cc,v}; return true
  end
  function R.MIDI_GetCC(_,i) return true,false,false,table.unpack(ccs[i+1]) end
  function R.MIDI_SetCCShape(_,i,shape) ccs[i+1].shape=shape; return true end
  for _,k in ipairs({'Undo_BeginBlock2','InsertTrackAtIndex','GetSetMediaTrackInfo_String','SetMediaItemInfo_Value','GetSetMediaItemTakeInfo_String','MIDI_DisableSort','MIDI_InsertNote','MIDI_Sort','UpdateItemInProject','Undo_EndBlock2','UpdateArrange'}) do R[k]=function() return true end end
  local env=setmetatable({reaper=R,io={open=function() return {write=function() return true end,close=function() end} end}}, {__index=_G})
  env.dofile=function(path)
    if path:match('VE_Settings.lua$') then
      return {open=function(_,_,_,_,accept) accept(dofile(path).defaults()) end}
    end
    return dofile(path)
  end
  assert(loadfile('./VE_Analyze_and_Render.lua','t',env))()
  while step do local fn=step; step=nil; state=state+1; fn() end
  assert(cleanup==1 and reads>0,result)
  if change=='render' then
    assert(result:match('Created expressive MIDI'),result)
    local linear,held=false,false
    for _,event in ipairs(ccs) do
      if event[2]==0xB0 then
        linear=linear or event.shape==1; held=held or event.shape==0
      elseif event[2]==0xE0 then assert(event.shape==0) end
    end
    assert(linear and held,'Expected fitted CC segments with held endpoint')
  end
  return result
end
scenario('render')
assert(scenario('unrelated'):match('Create a new MIDI track'))
assert(scenario('midi'):match('MIDI changed'))
assert(scenario('audio'):match('Audio changed'))
assert(scenario('tempo'):match('tempo map changed'))
print('Selected-take analysis, project-time offset, unrelated changes and input invalidation passed.')
