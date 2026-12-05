local dir=debug.getinfo(1,'S').source:sub(2):match('^(.*[/\\])') or './'
local A=dofile(dir..'VE_acoustics.lua')
local S=dofile(dir..'VE_Settings.lua')
local sr,hop=24000,.01
local function phrase(signal)
  local measure=A.analyzer(sr)
  local frames={}
  for j=0,60 do
    local t=j*hop
    local x={}
    for i=1,1440 do x[i]=signal(t+(i-721)/sr) end
    local f={t=t,hz=375,confidence=1}
    measure(x,f)
    frames[#frames+1]=f
  end
  A.events(frames,-45,.5,hop)
  return frames
end
local function tone(t) return .4*math.sin(2*math.pi*375*t) end
local frames=phrase(function(t)
  if t>=.1 and t<.4 then return tone(t) end
  return 0
end)
local f=frames[23]
assert(math.abs(f.centroid-375)<1 and f.hnr>45)
assert(math.abs(f.low_power-.08)<.00001 and f.high_power<1e-12)
assert(f.flux<.00001 and not frames[1].hnr and not frames[1].centroid)
local on,off={},{}
for _,frame in ipairs(frames) do
  if frame.onset then on[#on+1]=frame.t end
  if frame.offset then off[#off+1]=frame.t end
end
assert(#on==1 and math.abs(on[1]-.1)<=.021)
assert(#off==1 and math.abs(off[1]-.4)<=.021)
local notes={{s=.11,e=.55,active_fraction=.65,attack_slope=240,transient_peak=6}}
A.score(notes,frames,hop)
assert(notes[1].acoustic_onset==on[1] and notes[1].acoustic_offset==off[1])
assert(notes[1].staccato_score>.4 and notes[1].marcato_score==1)
-- Deterministic high-frequency noise burst over a vowel.
math.randomseed(123)
local noise={}
for i=1,1200 do noise[i]=math.random()*2-1 end
local burst=phrase(function(t)
  local i=math.floor((t-.3)*sr)+1
  return tone(t)+(noise[i] or 0)-(noise[i-1] or 0)
end)
local consonant,reattack=0,false
for _,b in ipairs(burst) do
  if b.t>.27 and b.t<.36 then
    consonant=math.max(consonant,b.consonant)
    reattack=reattack or b.reAttack
  end
end
assert(consonant>.6 and reattack)
-- A sustained, bright decaying fricative has positive spectral flux even as
-- its envelope fades. Two separate bursts should produce exactly two attacks.
local tail=phrase(function(t)
  local function hiss(start)
    local age=t-start
    if age<0 or age>=.145 then return 0 end
    local i=math.floor(age*sr)%1199+2
    return (noise[i]-noise[i-1])*math.exp(-age/.075)
  end
  return tone(t)*.4+hiss(.12)+hiss(.39)
end)
local attacks={}
for _,b in ipairs(tail) do
  if b.reAttack then attacks[#attacks+1]=b.t end
end
assert(#attacks==2 and math.abs(attacks[1]-.12)<.025 and math.abs(attacks[2]-.39)<.025)
local pair={{s=.1,e=.3},{s=.3,e=.5,boundary_voicing=1}}
local clean=phrase(tone)
for _,b in ipairs(clean) do
  b.voiced=true
  b.rawmidi=60+2*math.max(0,math.min(1,(b.t-.25)/.09))
end
A.score(pair,clean,hop)
assert(pair[2].legato_score==1 and pair[2].portamento_score>.7)
for _,b in ipairs(clean) do b.rawmidi=b.t<.3 and 60 or 62 end
A.score(pair,clean,hop)
assert(pair[2].portamento_score==0)
assert(S.decode('generic,-1,raw,2,-1,36,legacy,natural,250,2,0.5').sensitivity==.5)
print('Acoustic measurements, boundaries, burst, articulation scores and legacy settings passed.')
