local dir=debug.getinfo(1,'S').source:sub(2):match('^(.*[/\\])') or './'
local M=dofile(dir..'VE_timbre.lua')
local fs={}
for i=0,149 do
  local b=i<50 and {.8,.2} or {.2,.8}
  fs[#fs+1]={t=i*.01,db=-20,pitch=60,timbre_bands=b}
end
local ev=M.detect(fs,.01,-60,.75,{})
assert(#ev==1 and math.abs(ev[1].t-.5)<.04)
assert(#M.corroborate({{t=.52},{t=.8}},ev)==1)
for i,f in ipairs(fs) do f.timbre_bands={.8,.2}; f.db=-20+3*math.sin(i*.1) end
assert(#M.detect(fs,.01,-60,1,{})==0)
print('Timbre change, amplitude-only rejection and candidate corroboration passed.')
