local dir=debug.getinfo(1,'S').source:sub(2):match('^(.*[/\\])') or './'
local A=dofile(dir..'VE_reattack.lua')
local S=dofile(dir..'VE_articulation_split.lua')
local fs={}
for i=0,199 do
  local t=i*.01
  local db=-15
  for _,at in ipairs({.50,.85,1.20,1.55}) do
    if t>=at-.07-1e-8 and t<at-1e-8 then db=-38 end
    if math.abs(t-at)<1e-8 then db=-22 end
  end
  fs[#fs+1]={t=t,db=db,pitch=db>=-20 and 60 or nil}
end
local ev=A.detect(fs,.01,-60,.5)
assert(#ev==4)
local source={{s=0,e=.39,pitch=60,vel=80,ch=0},{s=.39,e=1.09,pitch=62,vel=80,ch=0},{s=1.09,e=2,pitch=64,vel=80,ch=0}}
local aligned,remaining,moved=A.align(source,ev,fs,.5)
assert(moved==2 and #remaining==2)
assert(math.abs(aligned[2].s-.50)<=.01 and math.abs(aligned[3].s-1.20)<=.01)
assert(source[2].s==.39 and aligned[2].pitch==62)
local notes,stats=S.split(aligned,fs,.01,-60,.5,remaining)
assert(#notes==5 and stats.attacks==2)
for i=2,#notes do assert(notes[i].s-notes[i-1].e>=.0059) end
for _,v in ipairs(fs) do v.db=-15; v.pitch=60 end
assert(#A.detect(fs,.01,-60,.5)==0)
print('Repeated syllables, early guide boundaries, unmatched internal attacks, retrigger gaps and sustained vowels passed.')
