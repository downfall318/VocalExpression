local dir=debug.getinfo(1,'S').source:sub(2):match('^(.*[/\\])') or './'
local P=dofile(dir..'VE_pitch.lua')
local a={s=0,e=.5,pitch=60,center=60.4,frames={}}
local b={s=.5,e=1,pitch=64,center=63.6,frames={}}
for i=0,99 do
  local n=i<50 and a or b
  n.frames[#n.frames+1]={t=i*.01,pitch=60+4*i/100}
end
local j=P.centerConnected({a,b})
assert(j[2] and math.abs(j[2].correction)<1e-8)
local x,y=a.frames[#a.frames],b.frames[1]
assert(math.abs((a.pitch+x.centered_render_cents/100)-(b.pitch+y.centered_render_cents/100))<.1)
assert(math.abs(a.frames[1].centered_render_cents+40)<1e-7)
assert(math.abs(b.frames[#b.frames].centered_render_cents-(63.96-63.6)*100)<1e-7)
local hold=dofile(dir..'VE_bend.lua')(true)
assert(hold(0,150)==150 and hold(.2,nil)==150)
local shapes={}
local R={MIDI_CountEvts=function() return true,2,3 end,
 MIDI_GetCC=function(_,i) return true,false,false,0,i==1 and 0xB0 or 0xE0 end,
 MIDI_SetCCShape=function(_,i,shape) shapes[i]=shape; return true end,MIDI_Sort=function() end}
P.sampledBends(R,1)
assert(shapes[0]==0 and shapes[1]==nil and shapes[2]==0)
print('Connected centering, dropout hold and sampled bend shapes passed.')
