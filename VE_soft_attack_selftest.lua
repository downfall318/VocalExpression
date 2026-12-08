local dir=debug.getinfo(1,'S').source:sub(2):match('^(.*[/\\])') or './'
local M=dofile(dir..'VE_soft_attack.lua')
local fs={}
local function amp(t)
  return -12-4.3*math.exp(-((t-.4)/.025)^2)-1.6*math.exp(-((t-.65)/.025)^2)
end
for i=0,99 do local t=i*.01; fs[#fs+1]={t=t,db=-12,pitch=46,soft_db=amp(t),soft_db_next=amp(t+.005)} end
local ev=M.detect(fs,.01,-60,.5,{})
assert(#ev==1 and math.abs(ev[1].t-.42)<=.03)
ev=M.detect(fs,.01,-60,.9,{})
assert(#ev==2)
local x={}
for i=1,1440 do x[i]=.2*math.sin(2*math.pi*110*i/24000) end
local a,b=M.measure(x,24000,110)
assert(math.abs(a-b)<.15)
for _,f in ipairs(fs) do f.soft_db=-12; f.soft_db_next=-12 end
assert(#M.detect(fs,.01,-60,1,{})==0)
print('Soft attack: depth sensitivity, sustained tone, pitch-cycle envelope passed.')
