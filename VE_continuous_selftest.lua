local dir=debug.getinfo(1,'S').source:sub(2):match('^(.*[/\\])') or './'
local C=dofile(dir..'VE_continuous.lua')
local function frame(t,p) return {t=t,pitch=p,rawmidi=p,confidence=.98,guided_confidence=.98,db=-20} end
local guide=C.clean({{s=0,e=.2,pitch=60,vel=81,ch=0},{s=.19,e=.4,pitch=62,vel=82,ch=0},
  {s=.4,e=.41,pitch=63,vel=80,ch=0},{s=.42,e=.6,pitch=64,vel=80,ch=0}})
assert(#guide==3 and guide[1].e==.19)
local fs={}
for i=0,99 do fs[#fs+1]=frame(i*.01,60+8*i/99) end
for i=40,43 do fs[i].pitch=nil end
assert(C.bridge(fs,.01,-60)==4)
local notes,stats=C.segment(fs,guide,.01,12,0,1,0)
assert(#notes==1 and notes[1].pitch==64 and math.abs(notes[1].e-1)<1e-8)
notes,stats=C.segment(fs,guide,.01,2,0,1,0)
assert(#notes>=2 and stats.rangeSplits>0)
for _,n in ipairs(notes) do
  for _,f in ipairs(fs) do
    if f.t>=n.s-1e-8 and f.t<n.e-1e-8 then assert(math.abs(f.pitch-n.pitch)<=2+1e-6) end
  end
end
fs[51].reAttack=true; fs[51].consonant=.9
notes,stats=C.segment(fs,guide,.01,12,0,1,0)
assert(#notes==2 and stats.attackSplits==1)
fs[30].pitch=nil; fs[30].db=-90
assert(C.bridge(fs,.01,-60)==0)
notes=C.segment(fs,guide,.01,12,0,1,0)
assert(#notes==3)
local g={}
for i=0,5 do g[#g+1]={s=i*.5,e=(i+1)*.5,pitch=60+(i%2)*5,vel=80,ch=0} end
local shifted={}
for i=0,299 do shifted[#shifted+1]=frame(i*.01+.2,60+(math.floor(i/50)%2)*5) end
local corrected,a=C.align(shifted,g,0)
assert(a.applied and math.abs(corrected[1].s-.2)<.06 and g[1].s==0)
print('Continuous: guide cleanup, alignment, short gap bridging, reattack, range-safe anchors and silence passed.')
