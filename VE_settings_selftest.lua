local dir=debug.getinfo(1,'S').source:sub(2):match('^(.*[/\\])') or './'
local M=dofile(dir..'VE_Settings.lua'); local P=dofile(dir..'VE_profiles.lua')
local d=M.defaults(); assert(M.encode(M.decode(M.encode(d)))==M.encode(d))
local s=M.defaults(); s.name='strings'; s.env='dual'; s.mode='centered'; s.release='ring'; local e=M.effective(s,P); assert(e.cc==0 and e.mode=='off' and e.env=='legacy'); assert(s.mode=='centered' and s.env=='dual'); s.release='natural'; e=M.effective(s,P); assert(e.mode=='centered' and e.env=='dual'); s.name='percussion'; assert(M.effective(s,P).env=='legacy')
assert(M.normalize({br=99,cc=-4,dr=1,tail=20000}).br==24); assert(M.normalize({}).vb==-1)
-- Mock stock gfx to exercise the actual mouse callbacks and deferred lifecycle.
local queue,stored,accepted={},'',nil
local R={GetExtState=function() return stored end,SetExtState=function(_,_,v) stored=v end,defer=function(fn) queue[#queue+1]=fn end}
local G={w=820,h=740,mouse_x=0,mouse_y=0,mouse_cap=0}; for _,k in ipairs({'set','rect','circle','setfont','drawstr','update','init','quit'}) do G[k]=function() end end; G.getchar=function() return 0 end
local function tick() assert(#queue>0); table.remove(queue,1)() end
local function click(x,y) G.mouse_x=x; G.mouse_y=y; G.mouse_cap=1; tick(); if #queue>0 then G.mouse_cap=0; tick() end end
M.open(R,G,P,'Test',function(v) accepted=v end)
click(290,110); click(610,220); click(290,337); click(543,525); click(700,715)
assert(accepted.name=='strings' and accepted.release=='ring' and accepted.cc==0 and accepted.mode=='off' and accepted.env=='legacy')
assert(M.decode(stored).mode=='centered' and M.decode(stored).env=='dual'); assert(#queue==0)
G.mouse_cap=0; accepted=nil; M.open(R,G,P,'Test',function(v) accepted=v end); click(40,525); click(700,715); assert(accepted.mode=='centered' and accepted.env=='dual' and accepted.release=='natural')
G.mouse_cap=0; accepted=nil; local before=stored; M.open(R,G,P,'Test',function(v) accepted=v end); click(35,715); click(590,715); assert(not accepted and stored==before)
print('Settings: round-trip, validation, ring/dual compatibility, mocked selection, persistence, reset and cancel passed.')

G.mouse_cap=0; accepted=nil
M.open(R,G,P,'Test',function(v) accepted=v end)
click(485,188); click(700,715)
assert(accepted.cc==7 and accepted.env=='macro' and M.decode(stored).cc==7)
print('CC7 Volume selection from dual mode passed.')

G.mouse_cap=0; accepted=nil
M.open(R,G,P,'Test',function(v) accepted=v end)
click(690,220); click(700,715)
assert(accepted.env=='triple' and M.decode(stored).env=='triple')
local dynamics=dofile(dir..'VE_dynamics.lua')
local compose=dofile(dir..'VE_composition.lua')
local frame={db=-24,macro_db=-26,fast_db=-22,micro_db=4,active=true}
local controls=dynamics.controls(frame,-12,36,P.strings,7,'triple')
local dual=dynamics.controls(frame,-12,36,P.strings,7,'dual')
assert(controls[1]==dual[1] and controls[11]==dual[11] and controls[7]>controls[1])
assert(not dual[7])
local note={start_sec=0,end_sec=.02,selected_cc=7,frames={{project_sec=0,
  render_cc1=controls[1],render_cc11=controls[11],render_cc7=controls[7]}}}
local emitted={}
compose.expression({n=note,edit={},s=0,e=.02},function(_,key,value) emitted[key]=value end)
for _,cc in ipairs({1,11,7}) do assert(emitted[cc]==controls[cc]) end
print('Three-controller settings, independent envelopes and Composer replay passed.')

assert(M.normalize({mode='continuous'}).mode=='raw')
assert(M.normalize({}).split==1 and M.decode(M.encode(M.normalize({split=0}))).split==0)
G.mouse_cap=0; accepted=nil
M.open(R,G,P,'Test',function(v) accepted=v end)
click(40,525); click(670,608); click(700,715)
assert(accepted.split==0 and M.decode(stored).split==0)
print('Split toggle, persistence and old continuous setting migration passed.')

assert(M.normalize({}).soft_policy=='review' and M.normalize({}).soft_sensitivity==.75)
G.mouse_cap=0; accepted=nil
M.open(R,G,P,'Test',function(v) accepted=v end)
-- Re-enable splits (previous test toggled them off), select Auto and lower soft sensitivity.
click(670,608); click(412,633); click(575,633); click(700,715)
assert(accepted.split==1 and accepted.soft_policy=='auto' and accepted.soft_sensitivity<.5)
assert(M.decode(stored).soft_policy=='auto')
print('Independent soft attack policy and sensitivity persistence passed.')
