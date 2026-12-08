-- @description Vocal Expression: Analyze original vocal and render expressive MIDI (v0.4)
-- @version 0.4
-- @author OpenAI
-- Requires stock REAPER 7 recommended; no extensions. See README.
local R=reaper
local dir=debug.getinfo(1,'S').source:sub(2):match('^(.*[/\\])')
local D=dofile(dir..'VE_core.lua'); local E=dofile(dir..'VE_dynamics.lua'); local profiles=dofile(dir..'VE_profiles.lua'); local T=dofile(dir..'VE_decay.lua')
local acoustic=dofile(dir..'VE_acoustics.lua')
local newBend=dofile(dir..'VE_bend.lua')
local P=dofile(dir..'VE_pitch.lua')
local S=dofile(dir..'VE_articulation_split.lua')
local A=dofile(dir..'VE_reattack.lua')
local Soft=dofile(dir..'VE_soft_attack.lua')
local Timbre=dofile(dir..'VE_timbre.lua')
local function fail(s) R.MB(s,'Vocal Expression',0) end
local function check(ok,s) if not ok then error(s,0) end end
local function pos(i) return R.GetMediaItemInfo_Value(i,'D_POSITION') end
local function len(i) return R.GetMediaItemInfo_Value(i,'D_LENGTH') end
local function number(x) return x and string.format('%.6f',x) or '' end
local acc,output_track,undo_open
local function cleanup() if acc then R.DestroyAudioAccessor(acc); acc=nil end end
R.atexit(cleanup)
local settings=dofile(dir..'VE_Settings.lua')
local function run(config)
  check(R.GetPlayState()==0,'Stop playback before analysis.')
  check(R.CountSelectedMediaItems(0)==2,'Select exactly two items: an original vocal audio item and its aligned Melodyne MIDI item.')
  local audio,midi,at,mt
  for i=0,1 do
    local item=R.GetSelectedMediaItem(0,i); local t=R.GetActiveTake(item)
    check(t,'Both items must have active takes.')
    if R.TakeIsMIDI(t) then check(not midi,'Select one audio item and one MIDI item.'); midi,mt=item,t
    else check(not audio,'Select one audio item and one MIDI item.'); audio,at=item,t end
  end
  check(audio and midi,'Select one audio item and one MIDI item.')
  local tr=R.GetMediaItemTrack(audio)
  check(R.GetMediaItemInfo_Value(audio,'B_MUTE')==0 and R.GetMediaTrackInfo_Value(tr,'B_MUTE')==0,'Unmute the original vocal and its track for analysis.')
  check(math.abs(R.GetMediaItemTakeInfo_Value(at,'D_PLAYRATE')-1)<1e-6 and R.GetTakeNumStretchMarkers(at)==0 and math.abs(R.GetMediaItemTakeInfo_Value(at,'D_PITCH'))<1e-6,'Analyze the original vocal at 1x speed, zero pitch shift, and without stretch markers.')
  check(R.GetMediaItemInfo_Value(audio,'B_LOOPSRC')==0 or R.GetMediaItemTakeInfo_Value(at,'D_STARTOFFS')+len(audio)<=R.GetMediaSourceLength(R.GetMediaItemTake_Source(at))+0.001,'Looped audio is not supported.')
  local a0,a1=pos(audio),pos(audio)+len(audio); local m0,m1=pos(midi),pos(midi)+len(midi)
  check(a1-a0>=0.1 and a1-a0<=180,'Use one phrase between 0.1 and 180 seconds.')
  local src_len,is_qn=R.GetMediaSourceLength(R.GetMediaItemTake_Source(mt))
  if R.GetMediaItemInfo_Value(midi,'B_LOOPSRC')~=0 then
    local visible=is_qn and (R.TimeMap2_timeToQN(0,m1)-R.TimeMap2_timeToQN(0,m0)) or len(midi)
    check(visible<=src_len+0.001,'Looped MIDI is unsupported. Glue the item first.')
  end
  local _,nc=R.MIDI_CountEvts(mt); local notes={}
  for i=0,nc-1 do
    local ok,_,muted,s,e,ch,p,v=R.MIDI_GetNote(mt,i)
    if ok and not muted then
      local st,en=R.MIDI_GetProjTimeFromPPQPos(mt,s),R.MIDI_GetProjTimeFromPPQPos(mt,e)
      if en>m0 and st<m1 then
        check(st>=m0-0.001 and en<=m1+0.001,'Trim/glue the MIDI item to complete notes before analysis.')
        notes[#notes+1]={start_ppq=s,end_ppq=e,s=st,e=en,ch=ch,pitch=p,vel=v}
      end
    end
  end
  table.sort(notes,function(a,b) return a.s<b.s end)
  check(#notes>0,'No unmuted MIDI notes found.')
  for i,n in ipairs(notes) do
    check(n.e>n.s,'Invalid MIDI note duration.')
    check(n.s>=a0-0.025 and n.e<=a1+0.025,'MIDI notes must align with the original vocal and lie within its time span.')
    check(n.ch==notes[1].ch,'Use one MIDI channel per phrase.')
    if i>1 then check(n.s>=notes[i-1].e-1e-7,'Overlapping MIDI notes are unsupported. Resolve overlaps in a copy of the MIDI first.') end
  end
  local sourceNotes=notes
  if not config then
    local project=R.EnumProjects(-1,'')
    settings.open(R,gfx,profiles,string.format('%d notes  |  %.2f seconds  |  Original vocal + baseline MIDI',#notes,a1-a0),function(cfg)
      local ok,err=xpcall(function()
        check(R.EnumProjects(-1,'')==project,'Switched project tabs while settings were open.')
        check(R.CountSelectedMediaItems(0)==2,'Selection changed; run again.')
        local x,y=R.GetSelectedMediaItem(0,0),R.GetSelectedMediaItem(0,1)
        check((x==audio and y==midi) or (x==midi and y==audio),'Selection changed; run again.')
        run(cfg)
      end,debug.traceback)
      if not ok then cleanup(); fail(err) end
    end)
    return
  end
  local name,cc,mode,br,vb,dr,env,release,tail=config.name,config.cc,config.mode,config.br,config.vb,config.dr,config.env,config.release,config.tail
  local profile=profiles[name]
  if cc==-1 then cc=profile.cc end; if vb==-1 then vb=profile.velocity_blend end
  check(cc>=0 and cc<=119 and cc==math.floor(cc) and br>=1 and br<=24 and vb>=0 and vb<=1 and dr>=12 and dr<=72,'Settings outside supported ranges.')
  local multi=env=='dual' or env=='triple'
  check(not multi or (name~='percussion' and cc~=0),'Multi-controller mode requires an enabled sustained-instrument profile.')
  check(release~='ring' or (cc==0 and mode=='off' and not multi),'Ring requires CC off and pitch bend off.')
  local _,midi_snapshot=R.MIDI_GetAllEvts(mt,'')
  local project=R.EnumProjects(-1,'')
  acc=R.CreateTakeAudioAccessor(at); check(acc,'Could not create audio accessor.')
  local aa0,aa1=R.GetAudioAccessorStartTime(acc),R.GetAudioAccessorEndTime(acc)
  check(aa1-aa0>=a1-a0-0.01,'Audio accessor does not cover the selected recording.')
  local sr,hop,win=24000,0.01,1440
  local src=R.GetMediaItemTake_Source(at); local channels=R.GetMediaSourceNumChannels(src)
  check(channels==1 or channels==2,'Use a mono or stereo vocal recording.')
  local buf=R.new_array(win*channels); local frames={}; local total=math.ceil((a1-a0)/hop); local index=0
  local measure=acoustic.analyzer(sr)
  local function read_frame(t)
    local start=t-win/(2*sr); local first=math.max(0,math.ceil((a0-start)*sr-1e-7)); local last=math.min(win,math.floor((a1-start)*sr+1e-7))
    local x={}; for j=1,win do x[j]=0 end
    if last>first then
      buf.clear(); local count=last-first
      local ret=R.GetAudioAccessorSamples(acc,sr,channels,aa0+(start-a0)+first/sr,count,buf)
      check(ret>=0,'Audio read failed.')
      if ret==1 then for j=0,count-1 do local sum=0; for c=1,channels do sum=sum+buf[j*channels+c] end; x[first+j+1]=sum/channels end end
    end
    local f=D.frame(x,sr,60,1100); f.t=t; measure(x,f)
    f.soft_db,f.soft_db_next=Soft.measure(x,sr,f.hz)
    return f
  end
  local function tempo_signature()
    local parts={R.TimeMap2_timeToQN(project,a0),R.TimeMap2_timeToQN(project,a1)}
    for i=0,R.CountTempoTimeSigMarkers(project)-1 do
      local _,time,_,_,bpm,num,den,linear=R.GetTempoTimeSigMarker(project,i)
      parts[#parts+1]=table.concat({time,bpm,num,den,linear and 1 or 0},',')
    end
    return table.concat(parts,'|')
  end
  local tempo=tempo_signature()
  local function unchanged()
    check(R.EnumProjects(-1,'')==project,'Project changed during analysis.')
    check(R.ValidatePtr2(project,audio,'MediaItem*') and R.ValidatePtr2(project,midi,'MediaItem*') and R.ValidatePtr2(project,at,'MediaItem_Take*') and R.ValidatePtr2(project,mt,'MediaItem_Take*'),'Input items were removed during analysis.')
    check(pos(audio)==a0 and pos(audio)+len(audio)==a1 and pos(midi)==m0 and pos(midi)+len(midi)==m1,'Input item positions changed during analysis.')
    check(R.GetActiveTake(audio)==at and R.GetActiveTake(midi)==mt,'The active vocal or MIDI take changed. Run analysis again.')
    check(not R.AudioAccessorStateChanged(acc),'Audio changed during analysis. Run again.')
    local _,now=R.MIDI_GetAllEvts(mt,''); check(now==midi_snapshot,'MIDI changed during analysis. Run again.')
    check(tempo_signature()==tempo,'The tempo map changed. Run analysis again.')
    for _,n in ipairs(sourceNotes) do
      check(math.abs(R.MIDI_GetProjTimeFromPPQPos(mt,n.start_ppq)-n.s)<1e-7 and
            math.abs(R.MIDI_GetProjTimeFromPPQPos(mt,n.end_ppq)-n.e)<1e-7,
            'MIDI take timing changed. Run analysis again.')
    end
  end
  local state=R.GetProjectStateChangeCount(project)
  local function finish()
    unchanged()
    local ref,gate=D.prepare(frames,notes)
    acoustic.events(frames,gate,config.sensitivity or .5,hop)
    local splitStats={attacks=0,silences=0,parents=0,recoveries=0}
    local attackCount,matchedCount,retimedCount,softCount,timbreCount,corroborated=0,0,0,0,0,0
    if config.split~=0 and release~='ring' then
      local events=A.detect(frames,hop,gate,config.sensitivity or .5)
      local aligned,remaining,moved=A.align(sourceNotes,events,frames,config.sensitivity or .5)
      attackCount,matchedCount,retimedCount=#events,#events-#remaining,moved
      if config.soft_policy~='off' then
        local soft=Soft.detect(frames,hop,gate,config.soft_sensitivity or .75,events)
        local timbre=Timbre.detect(frames,hop,gate,config.soft_sensitivity or .75,events)
        local agreed=Timbre.corroborate(soft,timbre)
        softCount,timbreCount,corroborated=#soft,#timbre,#agreed
        for _,e in ipairs(agreed) do
          frames[e.index].soft_corroborated=true
          if config.soft_policy=='auto' then remaining[#remaining+1]=e end
        end
      end
      notes,splitStats=S.split(aligned,frames,hop,gate,config.sensitivity or .5,remaining)
    end
    local bridged=mode~='off' and P.bridge(frames,hop,gate,.10) or 0
    local voiced=0; for _,f in ipairs(frames) do if f.voiced then voiced=voiced+1 end end
    check(voiced>0,'No reliable voiced pitch found. Check the original vocal, solo/mute state and signal level.')
    D.analyze_notes(notes,frames,hop,gate)
    local segments=E.analyze(frames,hop,gate,ref); E.note_features(notes); T.analyze(notes,hop,release,tail,gate)
    acoustic.score(notes,frames,hop)
    P.centerConnected(notes)
    for _,f in ipairs(frames) do f.controls=E.controls(f,ref,dr,profile,cc,env) end
    local pitchStats={}
    if mode~='off' then
      for _,n in ipairs(notes) do
        for _,f in ipairs(n.frames) do
          local cents=mode=='raw' and P.cents(f.pitch,n.pitch) or (f.centered_render_cents or f.centered_cents)
          if P.valid(cents) then P.encode(cents,br,pitchStats) end
        end
      end
    end
    local splitSummary=string.format('\nArticulation: %d source notes -> %d output notes (%d added attacks, %d quiet gaps; %d existing onsets matched, %d retimed).',#sourceNotes,#notes,splitStats.attacks,splitStats.silences,matchedCount,retimedCount)
    local rangeWarning=(pitchStats.clipped or 0)>0 and string.format('\nWARNING: %d pitch frames exceed +/- %d semitones (peak %.2f semitones); bends will saturate. Increase the range in VE and the instrument.',pitchStats.clipped,br,pitchStats.peak/100) or ''
    -- Reports are independent of interpretation, and preserve raw pitch even when bend output is disabled.
    local report_dir=R.GetResourcePath()..'/VocalExpressionReports'; R.RecursiveCreateDirectory(report_dir,0)
    local stem=report_dir..'/VE_'..os.date('%Y%m%d_%H%M%S')..'_'..math.floor(R.time_precise()*1000)%1000000
    local framepath,notepath=stem..'_frames.csv',stem..'_notes.csv'
    local function write(path,fn)
      local f,err=io.open(path,'w'); check(f,'Cannot write report: '..tostring(err)); local success,msg=pcall(fn,f); f:close(); check(success,tostring(msg))
    end
    local function row(f,t) local s={}; for i=1,t.n do local v=t[i]; s[i]=type(v)=='number' and number(v) or (v or '') end; assert(f:write(table.concat(s,',')..'\n')) end
    local function pack(...) return table.pack(...) end
    write(framepath,function(f)
      f:write('project_sec,relative_sec,project_qn,rms,dbfs,peak,zero_cross_fraction,f0_hz,pitch_confidence,voiced,raw_midi,accepted_midi,isolated_outlier,note_index,raw_cents_vs_midi,centered_cents,relative_db,guided_f0_hz,guided_confidence,tracker_changed,accepted_cents_vs_midi,candidate_count,amplitude_active,dynamics_segment,fast_dbfs,macro_dbfs,micro_db,attack_slope_db_per_sec,transient_db,render_cc1,render_cc11,render_selected_cc,spectral_flux,centroid_hz,hnr_db,low_power,mid_power,high_power,acoustic_onset,acoustic_offset,consonant_score,rearticulation_event,render_cc7,interpolated_pitch,centered_render_cents,split_attack,reattack_candidate,soft_db,soft_db_next,soft_attack_candidate,timbre_change,timbre_candidate,soft_corroborated\n')
      for _,x in ipairs(frames) do row(f,pack(x.t,x.t-a0,R.TimeMap2_timeToQN(project,x.t),x.rms,x.db,x.peak,x.zcr,x.hz,x.confidence,x.voiced and 1 or 0,x.rawmidi,x.pitch,x.outlier and 1 or 0,x.note,x.raw_cents,x.centered_cents,x.db-ref,x.guided_hz,x.guided_confidence,x.tracker_changed and 1 or 0,x.pitch and x.note and 100*(x.pitch-notes[x.note].pitch) or nil,#(x.candidates or {}),x.active and 1 or 0,x.segment,x.fast_db,x.macro_db,x.micro_db,x.attack_slope,x.transient_db,x.controls[1],x.controls[11],not multi and x.controls[cc] or nil,x.flux,x.centroid,x.hnr,string.format("%.9g",x.low_power),string.format("%.9g",x.mid_power),string.format("%.9g",x.high_power),x.onset and 1 or 0,x.offset and 1 or 0,x.consonant,x.reAttack and 1 or 0,x.controls[7],x.interpolated and 1 or 0,x.centered_render_cents,x.split_attack and 1 or 0,x.reattack_candidate and 1 or 0,x.soft_db,x.soft_db_next,x.soft_attack_candidate and 1 or 0,x.timbre_change,x.timbre_candidate and 1 or 0,x.soft_corroborated and 1 or 0)) end
    end)
    write(notepath,function(f)
      f:write('note_index,start_sec,end_sec,start_qn,end_qn,midi_pitch,baseline_velocity,median_sung_midi,median_offset_cents,voiced_fraction,first_voiced_sec,last_voiced_sec,level_p75_dbfs,attack_peak_dbfs,attack_rise_ms,vibrato_hz,vibrato_half_depth_cents,vibrato_fit_score,vibrato_span_sec,gap_from_previous_sec,boundary_voiced_fraction,transition_candidate,amplitude_active_fraction,macro_mean_dbfs,micro_span_db,attack_slope_peak_db_per_sec,attack_transient_peak_db,observed_decay_drop_db,observed_decay_span_sec,observed_decay_rate_db_per_sec,release_candidate_sec,render_end_sec,acoustic_onset_sec,acoustic_offset_sec,consonant_score,legato_score,staccato_score,marcato_score,portamento_score,rearticulation_score,vibrato_cos_cents,vibrato_sin_cents,vibrato_origin_sec,vibrato_start_sec,vibrato_end_sec,source_channel,selected_cc,source_note_index,articulation_split,tuning_center_midi\n')
      for i,n in ipairs(notes) do local v=n.vibrato or {}; row(f,pack(i,n.s,n.e,R.TimeMap2_timeToQN(project,n.s),R.TimeMap2_timeToQN(project,n.e),n.pitch,n.vel,n.center,n.center and 100*(n.center-n.pitch),n.voiced_fraction,n.first_voiced,n.last_voiced,n.level,n.attack_peak,n.attack_ms,v.rate,v.depth,v.score,v.span,n.gap,n.boundary_voicing,n.transition,n.active_fraction,n.macro_mean,n.micro_span,n.attack_slope,n.transient_peak,n.decay_drop,n.decay_span,n.decay_rate,n.release_candidate,n.render_end,n.acoustic_onset,n.acoustic_offset,n.consonant_score,n.legato_score,n.staccato_score,n.marcato_score,n.portamento_score,n.rearticulation_score,v.cos_coeff,v.sin_coeff,v.origin,v.first,v.last,n.ch,cc,n.source_note_index or i,n.split_kind or 0,n.tuning_center or n.center)) end
    end)
    write(stem..'_metadata.txt',function(f)
      f:write('Articulation split enabled: ',tostring(config.split~=0 and release~='ring'),'\nSource notes: ',#sourceNotes,'\nOutput notes: ',#notes,'\nSoft policy: ',config.soft_policy or 'review','\nSoft sensitivity: ',config.soft_sensitivity or .75,'\nTimbre candidates: ',timbreCount,'\nCorroborated soft candidates: ',corroborated,'\nSoft attack candidates: ',softCount,'\nSoft attack splits: ',splitStats.soft or 0,'\nAcoustic reattack candidates: ',attackCount,'\nExisting onsets matched: ',matchedCount,'\nExisting onsets retimed: ',retimedCount,'\nSplit source notes: ',splitStats.parents,'\nAttack splits: ',splitStats.attacks,'\nEnvelope fallback splits: ',splitStats.recoveries,'\nQuiet gap splits: ',splitStats.silences,'\nInterpolated pitch frames: ',bridged,'\n')
      f:write('Pitch reconstruction: dev; peak absolute cents: ',pitchStats.peak or 0,'\nOut-of-range pitch frames: ',pitchStats.clipped or 0,'\n')
      f:write('FFT: 1024 Hann; power bands <500, 500-3000, >=3000 Hz; HNR: period correlation\nArticulation sensitivity: ',config.sensitivity or .5,'\n')
      f:write('Vocal Expression v0.4\nSource: ', R.GetMediaSourceFileName(src,''),'\nAudio item start/end sec: ',a0,' / ',a1,'\nSample rate: ',sr,'\nHop seconds: ',hop,'\nPitch window samples: ',win,'\nReference dBFS (voiced p95): ',ref,'\nGate dBFS: ',gate,'\nProfile: ',name,'\nCC: ',cc,'\nBend mode/range: ',mode,' / ',br,'\nVelocity blend: ',vb,'\nDynamic range dB: ',dr,'\nEnvelope mode: ',env,'\nEnvelope sigma fast/slow seconds: 0.025 / 0.150\nDynamics segments: ',segments,'\nDual CC11 neutral: 100; sensitivity: 2.5 units/dB; min/max 55/127\nRelease mode: ',release,'\nRing extra gate ms: ',tail,'\n')
    end)
    R.SetExtState('VocalExpression','last_frames',framepath,true)
    local ans=R.MB(string.format('Analyzed %d notes and %d frames.\nVoiced: %.1f%% of recording.\nReports saved in:\n%s\n\nCreate a new MIDI track? Original items remain unchanged.',#notes,#frames,100*voiced/#frames,report_dir)..splitSummary..rangeWarning,'Vocal Expression',4)
    if ans~=6 then cleanup(); return end
    unchanged()
    cleanup()
    R.Undo_BeginBlock2(project); undo_open=true
    local idx=R.CountTracks(project); R.InsertTrackAtIndex(idx,true); output_track=R.GetTrack(project,idx); check(output_track,'Could not create output track.')
    R.GetSetMediaTrackInfo_String(output_track,'P_NAME','VE | '..name..' | expressive MIDI',true)
    local o0=math.min(m0,notes[1].s); local o1=m1; for _,n in ipairs(notes) do o1=math.max(o1,n.render_end) end; o1=o1+0.02
    local item=R.CreateNewMIDIItemInProj(output_track,o0,o1,false); check(item,'Could not create MIDI item.')
    R.SetMediaItemInfo_Value(item,'C_BEATATTACHMODE',1); R.SetMediaItemInfo_Value(item,'B_LOOPSRC',0)
    local take=R.GetActiveTake(item); R.GetSetMediaItemTakeInfo_String(take,'P_NAME','VE v0.4 | '..mode,true)
    R.MIDI_DisableSort(take)
    local function ppq(t) return R.MIDI_GetPPQPosFromProjTime(take,t) end
    local function send(t,kind,ch,a,b) check(R.MIDI_InsertCC(take,false,false,ppq(t),kind,ch,a,b),'MIDI controller insert failed.') end
    local function bend(t,ch,cents)
      local v=P.encode(cents,br); send(t,0xE0,ch,v%128,math.floor(v/128))
    end
    for i,n in ipairs(notes) do
      local vel=n.vel
      if vb>0 and n.attack_peak then vel=math.floor(vel*(1-vb)+D.dynamic(n.attack_peak,ref,dr,profile.low,profile.high)*vb+0.5) end
      vel=D.clamp(vel,1,127)
      local lastcc,lastcc_t={},{}; local lastbend,lastbend_t=nil,-math.huge
      local init=n.frames[1]; local initdb=init and init.db or ref-dr
      local initial=init and init.controls or E.controls({db=initdb},ref,dr,profile,cc,env)
      for k,val in pairs(initial) do send(n.s,0xB0,n.ch,k,val); lastcc[k],lastcc_t[k]=val,n.s end
      local smooth=newBend(true)
      local function safe_cents(f)
        if not f or not P.valid(f.pitch) then return nil end
        local v=mode=='raw' and P.cents(f.pitch,n.pitch) or (f.centered_render_cents or f.centered_cents)
        if P.valid(v) then return v end
      end
      if mode~='off' then
        local cents=safe_cents(init)
        local prev=notes[i-1]
        local last=prev and prev.frames[#prev.frames]
        if last and init and not (n.split_kind and n.split_kind>0) then
          local a,b=last.pitch,init.pitch
          if mode=='centered' then
            local x=last.centered_render_cents or last.centered_cents
            local y=init.centered_render_cents or init.centered_cents
            a=x and prev.pitch+x/100 or nil
            b=y and n.pitch+y/100 or nil
          end
          local boundary=P.boundary(n.s,prev.render_end,last.t,a,init.t,b)
          cents=P.cents(boundary,n.pitch) or cents
        end
        if cents==nil and n.split_kind and n.split_kind>0 then
          for _,f in ipairs(n.frames) do
            if f.t>n.s+.08 then break end
            cents=safe_cents(f); if cents~=nil then break end
          end
        end
        local b=smooth(n.s,cents); bend(n.s,n.ch,b); lastbend=b; lastbend_t=n.s
      end
      for _,f in ipairs(n.frames) do
        if f.t>n.s+0.0001 and f.t<n.render_end then
          for k,val in pairs(f.controls) do if lastcc[k]==nil or math.abs(val-lastcc[k])>=2 or (val~=lastcc[k] and f.t-lastcc_t[k]>=0.05) then send(f.t,0xB0,n.ch,k,val); lastcc[k],lastcc_t[k]=val,f.t end end
          if mode~='off' then
            local b=smooth(f.t,safe_cents(f))
            if (b==0 and lastbend~=0 or math.abs(b-lastbend)>=3 or (math.abs(b-lastbend)>0.5 and f.t-lastbend_t>=0.05)) then bend(f.t,n.ch,b); lastbend,lastbend_t=b,f.t end
          end
        end
      end
      check(R.MIDI_InsertNote(take,false,false,ppq(n.s),ppq(n.render_end),n.ch,n.pitch,vel,true),'MIDI note insert failed.')
      if mode~='off' and (not notes[i+1] or notes[i+1].s>n.render_end+0.002) then bend(n.render_end+0.001,n.ch,0) end
    end
    R.MIDI_Sort(take); P.sampledBends(R,take); R.UpdateItemInProject(item); R.Undo_EndBlock2(project,'VE: create expressive MIDI',-1); undo_open=false; output_track=nil
    R.UpdateArrange(); R.MB('Created expressive MIDI on a new track.\n\nFrame report:\n'..framepath..'\n\nNote report:\n'..notepath..'\n\nOpen VE_Expression_Inspector.lua to inspect these reports.','Vocal Expression',0)
  end
  local function step()
    local success,err=xpcall(function()
      check(R.EnumProjects(-1,'')==project,'Switched project tabs during analysis.')
      local current=R.GetProjectStateChangeCount(project)
      if current~=state then unchanged(); state=current end
      check(R.GetPlayState()==0,'Playback started; analysis canceled.')
      local deadline=R.time_precise()+0.035
      repeat
        local t=a0+index*hop; frames[#frames+1]=read_frame(t); index=index+1
      until index>=total or R.time_precise()>=deadline
      if index<total then R.defer(step) else finish() end
    end,debug.traceback)
    if not success then cleanup(); if output_track and R.ValidatePtr2(project,output_track,'MediaTrack*') then R.DeleteTrack(output_track) end; if undo_open then R.Undo_EndBlock2(project,'VE: canceled render',-1); undo_open=false end; fail(err) end
  end
  step()
end
local ok,err=xpcall(run,debug.traceback); if not ok then cleanup(); fail(err) end
