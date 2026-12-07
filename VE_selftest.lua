-- Run using Lua 5.3+ or texlua. Not a REAPER action.
local dir=debug.getinfo(1,'S').source:sub(2):match('^(.*[/\\])') or './'
local D=dofile(dir..'VE_core.lua')
local sr=24000
local function wave(freq,amp,t,depth,rate)
  local x={}
  for i=1,1440 do
    local s=t+(i-720.5)/sr
    local phase=2*math.pi*freq*s
    if depth then -- small deviation in Hz approximates sinusoidal cents for synthetic test
      local delta=freq*(2^(depth/1200)-1)
      phase=phase-delta/rate*math.cos(2*math.pi*rate*s)
    end
    x[i]=amp*(math.sin(phase)+0.3*math.sin(2*phase)+0.15*math.sin(3*phase))
  end
  return x
end
for _,hz in ipairs({65.4,110,220,440,880,1046.5}) do
  local f=D.frame(wave(hz,0.25,0.5),sr,60,1100)
  local err=f.hz and math.abs(1200*math.log(f.hz/hz,2)) or math.huge
  print(string.format('Pitch %.1f Hz -> %.3f Hz; error %.2f cents',hz,f.hz or -1,err))
  assert(err<10,'pitch error')
end
local a=D.frame(wave(220,0.1,0.5),sr,60,1100)
local b=D.frame(wave(220,0.2,0.5),sr,60,1100)
assert(math.abs((b.db-a.db)-6.0206)<0.01); print('Amplitude doubling: +6.02 dB')
local zero={}; for i=1,1440 do zero[i]=0 end
assert(not D.frame(zero,sr,60,1100).hz); print('Silence: no F0')
math.randomseed(1234); local noise={}; for i=1,1440 do noise[i]=math.random()*0.4-0.2 end
assert(not D.frame(noise,sr,60,1100).hz); print('White noise: no F0')
local frames={}; for i=0,119 do local t=i*0.01; local f=D.frame(wave(220,0.25,t,35,5.5),sr,60,1100); f.t=t; frames[#frames+1]=f end
local ref,gate=D.prepare(frames); local notes={{s=0,e=1.2,pitch=57,vel=80}}; D.analyze_notes(notes,frames,0.01,gate)
local v=notes[1].vibrato; assert(v and math.abs(v.rate-5.5)<0.3 and math.abs(v.depth-35)<10,'vibrato error')
print(string.format('Vibrato 5.5 Hz / 35 cents: %.2f Hz / %.1f cents, fit %.3f',v.rate,v.depth,v.score))
assert(D.dynamic(ref,ref,36,15,115)==115 and D.dynamic(ref-36,ref,36,15,115)==15)
print('Dynamic mapping endpoints: passed')
-- Direct synthetic note boundary tests with measured features.
local fs={}; for i=0,199 do local t=i*.01; local p=t<1 and 60 or 62; fs[#fs+1]={t=t,pitch=p,rawmidi=p,voiced=true,db=-20,rms=.1} end
local ns={{s=0,e=1,pitch=60},{s=1,e=2,pitch=62}}; D.analyze_notes(ns,fs,.01,-60)
assert(ns[2].transition=='connected_candidate' and ns[1].center==60 and ns[2].center==62)
print('Note association and connected boundary: passed')
-- Sequence selection regressions: octave alias with competing fundamental, and reject unsupported pitch.
local function c(hz,q) return {hz=hz,pitch=D.midi(hz),q=q} end
local seq={}
for i=0,49 do
  local hz=220*2^(0.45*math.sin(2*math.pi*5*i*.01)/12)
  local a,b=c(hz,.89),c(hz/2,.96)
  seq[#seq+1]={t=i*.01,db=-20,hz=b.hz,rawmidi=b.pitch,confidence=b.q,candidates={a,b}}
end
D.prepare(seq,{{s=0,e=.5,pitch=57}})
for _,f in ipairs(seq) do assert(f.pitch and math.abs(f.pitch-57)<.46 and math.abs(f.pitch-f.candidates[1].pitch)<1e-8) end
print('Guided tracker: recovers octave alias and retains modulation')
local bad={{t=0,db=-20,hz=880,rawmidi=69+12,confidence=.96,candidates={c(880,.96)}}}
D.prepare(bad,{{s=0,e=.1,pitch=57}}); assert(not bad[1].pitch and bad[1].rawmidi)
print('Guided tracker: rejects unsupported remote candidate, retains raw pitch')
local glide={}; for i=0,39 do local a=c(220*2^(2*i/39/12),.96); glide[#glide+1]={t=i*.01,db=-20,hz=a.hz,rawmidi=a.pitch,confidence=a.q,candidates={a}} end
D.prepare(glide,{{s=0,e=.2,pitch=57},{s=.2,e=.4,pitch=59}})
for _,f in ipairs(glide) do assert(f.pitch and math.abs(f.pitch-f.rawmidi)<1e-8) end
print('Guided tracker: preserves evidence-backed two-semitone glide')
-- A continuous high-confidence excursion far beyond the MIDI anchor can be
-- recovered; isolated remote pitches remain rejected by the earlier test.
local wide={}
for i=0,59 do
  local a=c(220*2^(8*i/59/12),.99)
  wide[#wide+1]={t=i*.01,db=-20,hz=a.hz,rawmidi=a.pitch,confidence=a.q,candidates={a}}
end
D.prepare(wide,{{s=0,e=.6,pitch=57}})
for _,f in ipairs(wide) do assert(f.pitch and math.abs(f.pitch-f.rawmidi)<1e-8,'wide glide lost') end
print('Guided tracker: preserves continuous eight-semitone glide')
print('All DSP self-tests passed.')
local E=dofile(dir..'VE_dynamics.lua')
local env={}; for i=0,199 do local t=i*.01; env[#env+1]={t=t,db=-24+5*math.sin(2*math.pi*.5*t)+2*math.sin(2*math.pi*8*t)} end
assert(E.analyze(env,.01,-60,-18)==1)
local fast_err,macro_err=0,0
for i=30,170 do local f=env[i]; local slow=-24+5*math.sin(2*math.pi*.5*f.t); fast_err=fast_err+math.abs(f.fast_db-slow); macro_err=macro_err+math.abs(f.macro_db-slow); assert(math.abs(f.fast_db-f.macro_db-f.micro_db)<1e-9) end
assert(macro_err<fast_err); print('Multiscale dynamics: slow envelope suppresses rapid modulation')
local gap={}; for i=0,99 do gap[#gap+1]={t=i*.01,db=i<40 and -30 or i<60 and -100 or -15} end
assert(E.analyze(gap,.01,-60,-15)==2 and not gap[50].active and gap[50].macro_db==nil)
assert(math.abs(gap[40].macro_db+30)<1e-8 and math.abs(gap[61].macro_db+15)<1e-8)
print('Dynamics segments: no smoothing across long silence')
local pr={low=15,high=115}; local f={db=-30,active=true,fast_db=-25,macro_db=-28,micro_db=3}
assert(E.controls(f,-18,36,pr,11,'legacy')[11]==D.dynamic(-30,-18,36,15,115))
local c=E.controls(f,-18,36,pr,11,'dual'); assert(c[1]==D.dynamic(-28,-18,36,15,115) and c[11]==108)
f.micro_db=0; assert(E.controls(f,-18,36,pr,11,'dual')[11]==100)
assert(next(E.controls(f,-18,36,pr,0,'legacy'))==nil)
print('CC mapping: legacy parity, dual independence and neutral, disabled controller')
print('All v0.3 dynamics self-tests passed.')
local T=dofile(dir..'VE_decay.lua')
local ns={{s=0,e=.3,pitch=60,ch=0,level=-20,frames={}}, {s=.3,e=.5,pitch=62,ch=0,frames={}}, {s=.5,e=.7,pitch=60,ch=0,frames={}}}
for i=0,29 do local db=i<20 and -20 or -40; ns[1].frames[#ns[1].frames+1]={t=i*.01,db=db,fast_db=db} end
T.analyze(ns,.01,'natural',250,-60); assert(ns[1].render_end==.3 and math.abs(ns[1].release_candidate-.2)<1e-8 and ns[1].decay_drop==20)
T.analyze(ns,.01,'infer',250,-60); assert(math.abs(ns[1].render_end-.2)<1e-8 and ns[2].render_end==.5)
ns[1].frames[30].db=-20; T.analyze(ns,.01,'infer',250,-60); assert(ns[1].render_end==.3 and not ns[1].release_candidate)
T.analyze(ns,.01,'ring',250,-60); assert(ns[1].render_end==.5 and ns[2].render_end==.75)
print('Release policies: natural parity, sustained tail inference, recovery rejection, ring overlap / same-pitch cap passed')
