local dir=debug.getinfo(1,'S').source:sub(2):match('^(.*[/\\])') or './'
local S=dofile(dir..'VE_articulation_split.lua')
local P=dofile(dir..'VE_pitch.lua')
local function frames(fn)
  local fs={}
  for i=0,99 do fs[#fs+1]={t=i*.01,pitch=fn(i),db=-20,confidence=.98,guided_confidence=.98} end
  return fs
end
local parent={s=0,e=1,pitch=60,ch=0,vel=83}
local function split(fs,sens) return S.split({parent},fs,.01,-60,sens or .5) end
local glide=frames(function(i) return 60+5*i/99 end)
assert(#split(glide)==1)
for i=31,40 do glide[i].pitch=nil end
assert(#split(glide)==1,'pitch dropout is not note-off evidence')
assert(P.bridge(glide,.01,-60,.1)==10)
local vibrato=frames(function(i) return 60+.45*math.sin(2*math.pi*5*i*.01) end)
assert(#split(vibrato)==1)
local repeatnote=frames(function(i) return 60+(i<50 and -.3 or .3) end)
repeatnote[51].reAttack=true; repeatnote[51].consonant=.65
local ns,stats=split(repeatnote)
assert(#ns==2 and stats.attacks==1 and math.abs(ns[1].e-.494)<1e-8 and ns[2].s==.5)
assert(ns[1].pitch==60 and ns[2].pitch==60 and ns[2].vel==83 and ns[2].split_kind==1)
assert(math.abs(ns[1].tuning_center-ns[2].tuning_center)<1e-9)
assert(parent.e==1 and parent.tuning_center==nil)
local gap=frames(function() return 60 end)
for i=41,46 do gap[i].db=-90; gap[i].pitch=nil end
ns,stats=split(gap)
assert(#ns==2 and stats.silences==1 and math.abs(ns[1].e-.4)<1e-9 and math.abs(ns[2].s-.46)<1e-9)
assert(ns[2].split_kind==2 and P.bridge(gap,.01,-60,.1)==0)
local breath=frames(function() return 60 end)
breath[51].onset=true; for i=47,50 do breath[i].db=-35 end
ns,stats=split(breath)
assert(#ns==2 and stats.attacks==1)
local edge=frames(function() return 60 end)
edge[5].reAttack=true; edge[5].consonant=1
assert(#split(edge)==1)
local multi=frames(function() return 60 end)
multi[41].reAttack=true; multi[41].consonant=.8
multi[45].reAttack=true; multi[45].consonant=.9
multi[76].reAttack=true; multi[76].consonant=.8
assert(#split(multi)==3)
local pair={{s=0,e=.5,pitch=60,ch=0,vel=80},{s=.5,e=1,pitch=64,ch=0,vel=80}}
local nochange=S.split(pair,frames(function(i) return i<50 and 60 or 64 end),.01,-60,.5)
assert(#nochange==2 and nochange[1].e==.5 and nochange[2].s==.5)
print('Articulation splits: same pitch, consonant, energy recovery, quiet gap, glide, vibrato, dropouts, source boundaries and deduplication passed.')

-- Regression: spectral novelty latch missed an actual envelope attack.
-- F0 returns late; audible 20 dB dip, not silence.
local late=frames(function() return 60 end)
for i=42,55 do late[i].pitch=nil end
for i=44,50 do late[i].db=-40 end
late[51].db=-23; late[52].db=-19
local a,s=split(late)
assert(#a==2 and s.recoveries==1 and math.abs(a[2].s-.5)<=.02)
-- A pure pitch dropout at constant amplitude must still never split.
local hole=frames(function() return 60 end)
for i=35,48 do hole[i].pitch=nil end
assert(#split(hole)==1)
-- Reattack very near the original guide onset: earlier vocal evidence may
-- straddle the parent boundary; require some real pitch in this parent.
local early=frames(function() return 60 end)
for i=36,49 do early[i].pitch=nil end
for i=38,44 do early[i].db=-40 end
early[45].reAttack=true; early[45].consonant=.85
local pair2={{s=0,e=.34,pitch=59,ch=0,vel=80},{s=.34,e=1,pitch=60,ch=0,vel=80}}
local out2=S.split(pair2,early,.01,-60,.5)
assert(#out2==3 and math.abs(out2[3].s-.44)<=.02)
print('Delayed F0, missed spectral onset, guide-edge attacks and constant-level dropout passed.')
