-- v0.3.1: settings model and native gfx dialog. No extensions.
local M={}
local function clamp(x,a,b) return math.max(a,math.min(b,x)) end
local function enum(x,allowed,default) for _,v in ipairs(allowed) do if x==v then return x end end; return default end
local function num(x,a,b,d,step) x=tonumber(x); if not x or x~=x then return d end; return clamp(math.floor(x/step+.5)*step,a,b) end
function M.defaults() return {name='generic',cc=-1,mode='off',br=2,vb=-1,dr=36,env='legacy',release='natural',tail=250,custom=2,manual_vb=.5,sensitivity=.5,hop_ms=10,confidence=78,noise=-42,guidance=100,continuity=100,force_raw=0} end
function M.normalize(s)
  local d=M.defaults(); s=s or {}
  d.name=enum(s.name,{'generic','strings','percussion'},d.name)
  d.cc=num(s.cc,-1,119,d.cc,1); d.mode=enum(s.mode,{'off','centered','raw'},d.mode)
  d.br=num(s.br,1,24,d.br,1); d.vb=tonumber(s.vb)==-1 and -1 or num(s.vb,0,1,d.vb,.01)
  d.dr=num(s.dr,12,72,d.dr,1); d.env=enum(s.env,{'legacy','fast','macro','dual','triple'},d.env)
  d.release=enum(s.release,{'natural','infer','ring'},d.release); d.tail=num(s.tail,0,10000,d.tail,1)
  d.custom=num(s.custom,1,119,d.custom,1); d.manual_vb=num(s.manual_vb,0,1,d.manual_vb,.01)
  d.sensitivity=num(s.sensitivity,0,1,d.sensitivity,.01)
  d.hop_ms=enum(tonumber(s.hop_ms),{1,10},10)
  d.confidence=num(s.confidence,40,99,78,1)
  d.noise=num(s.noise,-75,-6,-42,1)
  d.guidance=num(s.guidance,0,200,100,1)
  d.continuity=num(s.continuity,0,200,100,1)
  d.force_raw=num(s.force_raw,0,1,0,1)
  return d
end
function M.effective(s,profiles)
  local d=M.normalize(s); local p=profiles[d.name]; local cc=d.cc==-1 and p.cc or d.cc
  if d.release=='ring' then d.cc=0; d.mode='off' end
  if (d.env=='dual' or d.env=='triple') and (d.release=='ring' or d.name=='percussion' or cc==0) then d.env='legacy' end
  return d
end
local keys={'name','cc','mode','br','vb','dr','env','release','tail','custom','manual_vb','sensitivity','hop_ms','confidence','noise','guidance','continuity','force_raw'}
function M.encode(s) local a={}; for _,k in ipairs(keys) do a[#a+1]=tostring(s[k]) end; return table.concat(a,',') end
function M.decode(str) local s={}; local i=0; for v in (str..','):gmatch('(.-),') do i=i+1; if keys[i] then s[keys[i]]=v end end; return M.normalize(s) end
function M.open(R,g,profiles,summary,on_accept)
  local s=M.decode(R.GetExtState('VocalExpression','settings_v031'))
  local W,H=820,690; local hits={}; local scale,ox,oy=1,0,0; local previous=false; local drag=nil; local done=false
  local palette={bg={.085,.10,.125},panel={.125,.15,.18},text={.92,.94,.96},muted={.65,.71,.77},dim={.39,.43,.49},edge={.26,.31,.37},accent={.31,.84,.72},btn={.19,.23,.28},dark={.06,.12,.13},warn={.95,.75,.42}}
  local function color(c) g.set(c[1],c[2],c[3],1) end
  local function box(x,y,w,h,c,fill) color(c); g.rect(ox+x*scale,oy+y*scale,w*scale,h*scale,fill~=false and 1 or 0) end
  local function text(x,y,str,c,size) color(c or palette.text); g.setfont(1,'Arial',math.max(10,math.floor((size or 14)*scale+.5))); g.x=ox+x*scale; g.y=oy+y*scale; g.drawstr(str) end
  local function dot(x,y,r,c,fill) color(c); g.circle(ox+x*scale,oy+y*scale,r*scale,fill and 1 or 0,1) end
  local function hit(x,y,w,h,fn,slider) hits[#hits+1]={x=x,y=y,w=w,h=h,fn=fn,slider=slider} end
  local function radio(x,y,w,label,selected,enabled,fn)
    local c=enabled and palette.text or palette.dim; dot(x+9,y+10,7,selected and enabled and palette.accent or c,false)
    if selected then dot(x+9,y+10,4,selected and enabled and palette.accent or c,true) end
    text(x+23,y+2,label,c); if enabled then hit(x,y-2,w,25,fn) end
  end
  local function button(x,y,w,h,label,fn,primary,enabled)
    enabled=enabled~=false; box(x,y,w,h,enabled and (primary and palette.accent or palette.btn) or palette.panel); text(x+12,y+(h-18)/2,label,enabled and (primary and palette.dark or palette.text) or palette.dim,14)
    if enabled then hit(x,y,w,h,fn) end
  end
  local function slider(x,y,w,value,a,b,step,enabled,fn)
    box(x,y+9,w,4,palette.edge); local p=(value-a)/(b-a); box(x,y+9,w*p,4,enabled and palette.accent or palette.dim); dot(x+w*p,y+11,7,enabled and palette.accent or palette.dim,true)
    if enabled then hit(x-7,y-4,w+14,30,function(mx) fn(clamp(math.floor((a+(b-a)*clamp((mx-x)/w,0,1))/step+.5)*step,a,b)) end,true) end
  end
  local function panel(y,h,title) box(18,y,784,h,palette.panel); text(32,y+9,title,palette.accent,15) end
  local function hint(y,t) text(32,y,t,palette.muted,12) end
  local function close(accept)
    if done then return end; done=true; g.quit(); if accept then R.SetExtState('VocalExpression','settings_v031',M.encode(s),true); on_accept(M.effective(s,profiles)) end
  end
  local advanced=false
  local function draw()
    hits={}; scale=math.min(g.w/W,g.h/H); ox=(g.w-W*scale)/2; oy=(g.h-H*scale)/2
    color(palette.bg); g.rect(0,0,g.w,g.h,1)
    text(22,13,'Vocal Expression  /  Render settings',palette.text,22); text(23,43,summary,palette.muted,13)
    text(411,16,'Expression interval'); radio(551,14,85,'10 ms',s.hop_ms==10,true,function() s.hop_ms=10 end)
    radio(640,14,155,'1 ms (slower)',s.hop_ms==1,true,function() s.hop_ms=1 end)
    if advanced then
      panel(68,440,'Pitch acceptance')
      local function control(y,label,key,a,b,unit)
        text(34,y,label)
        slider(235,y-2,420,s[key],a,b,1,true,function(v) s[key]=v end)
        text(680,y,s[key]..unit)
      end
      control(120,'Minimum confidence','confidence',40,99,'%')
      control(170,'Relative noise gate','noise',-75,-6,' dB')
      control(220,'MIDI guidance','guidance',0,200,'%')
      control(270,'Pitch continuity','continuity',0,200,'%')
      radio(34,320,280,'Force raw pitch acceptance',s.force_raw==1,true,function() s.force_raw=1-s.force_raw end)
      hint(365,'Force uses every available raw estimate above minimum confidence, bypassing the gate and guidance.')
      hint(390,'Lower confidence admits noisier pitches. A more negative gate includes quieter frames.')
      hint(415,'Set guidance or continuity to zero to remove that penalty. Inspector regions apply on reanalysis.')
      button(34,455,180,30,'Reset pitch defaults',function()
        local defaults=M.defaults()
        for _,k in ipairs({'confidence','noise','guidance','continuity','force_raw'}) do s[k]=defaults[k] end
      end)
      button(610,535,175,32,'Back to settings',function() advanced=false end,true)
      return
    end
    button(160,651,205,30,s.force_raw==1 and 'Pitch acceptance: RAW' or 'Pitch acceptance...',function() advanced=true end)
    panel(68,68,'1  Instrument profile')
    for i,p in ipairs({'generic','strings','percussion'}) do local label=({'Generic','Strings / sustained','Percussion / plucked'})[i]; radio(34+(i-1)*251,102,238,label,s.name==p,true,function() s.name=p end) end
    local ring=s.release=='ring'; local e=M.effective(s,profiles); local cc=s.cc==-1 and profiles[s.name].cc or s.cc; local dual=e.env=='dual' or e.env=='triple'; local active=not ring and cc>0; local custom=s.cc>0 and s.cc~=1 and s.cc~=7 and s.cc~=11
    panel(145,142,'2  Continuous dynamics')
    local ccs={{-1,'Profile default'},{0,'Off'},{1,'CC1'},{11,'CC11'},{7,'CC7 Volume'}}
    for i,p in ipairs(ccs) do
      local selected=not ring and not dual and s.cc==p[1] or ring and p[1]==0
      radio(34+(i-1)*110,178,108,p[2],selected,not ring,function()
        if dual then s.env='macro' end
        s.cc=p[1]
      end)
    end
    radio(586,178,90,'Custom',custom and not ring,not ring and not dual,function() s.cc=s.custom; if s.cc==1 or s.cc==7 or s.cc==11 then s.cc=2 end end)
    button(680,174,28,26,'-',function() local v=s.cc-1; if v==7 or v==11 then v=v-1 end; s.custom=math.max(2,v); s.cc=s.custom end,false,custom and not ring and not dual)
    text(713,179,custom and tostring(s.cc) or '--',custom and palette.text or palette.dim); button(753,174,28,26,'+',function() local v=s.cc+1; if v==7 or v==11 then v=v+1 end; s.custom=math.min(119,v); s.cc=s.custom end,false,custom and not ring and not dual)
    -- Dual's fixed mapping is shown explicitly; selecting another envelope unlocks the CC row.
    for i,p in ipairs({{'legacy','Raw RMS'},{'fast','Fast'},{'macro','Macro'},{'dual','CC1 + CC11'},{'triple','CC1 + CC11 + CC7'}}) do radio(34+(i-1)*155,211,152,p[2],e.env==p[1],active and ((p[1]~='dual' and p[1]~='triple') or s.name~='percussion'),function() s.env=p[1] end) end
    text(34,248,'Dynamic range',active and palette.text or palette.dim); slider(160,246,420,s.dr,12,72,1,active,function(v) s.dr=v end); text(600,248,s.dr..' dB',active and palette.text or palette.dim)
    hint(271,ring and 'Ring mode disables continuous CC and pitch bend.' or e.env=='triple' and 'CC1 broad intensity, CC11 relative detail, CC7 fast vocal level.' or dual and 'Dual mapping is fixed: CC1 broad intensity, CC11 relative detail.' or (cc==0 and 'Continuous controllers are off; note velocity can still be mapped.' or 'Larger range preserves more quiet detail. Confirm the library supports the selected CC.'))
    panel(296,89,'3  Pitch expression')
    for i,p in ipairs({{'off','Off'},{'centered','Centered (correct tuning)'},{'raw','Raw vocal pitch'}}) do radio(34+(i-1)*251,329,244,p[2],e.mode==p[1],not ring,function() s.mode=p[1] end) end
    local bend=e.mode~='off'; text(34,357,'Bend range',bend and palette.text or palette.dim); slider(160,355,420,s.br,1,24,1,bend,function(v) s.br=v end); text(600,357,'+/- '..s.br..' semitones',bend and palette.text or palette.dim)
    panel(394,82,'4  Note attack / velocity')
    radio(34,429,172,'Profile default',s.vb==-1,true,function() s.vb=-1 end); radio(209,429,155,'Custom blend',s.vb~=-1,true,function() s.vb=s.manual_vb end)
    local v=s.vb==-1 and profiles[s.name].velocity_blend or s.vb
    slider(376,427,285,v,0,1,.01,s.vb~=-1,function(x) s.vb=x; s.manual_vb=x end); text(680,429,math.floor(v*100+.5)..'%')
    hint(454,'0% keeps Melodyne velocity; 100% maps the measured vocal attack.')
    panel(485,106,'5  Note endings / resonance')
    for i,p in ipairs({{'natural','Natural release'},{'infer','Infer early release'},{'ring','Ring / overlap gates'}}) do radio(34+(i-1)*251,518,240,p[2],s.release==p[1],true,function() s.release=p[1] end) end
    text(34,550,'Extra gate',ring and palette.text or palette.dim); slider(160,548,420,s.tail,0,10000,25,ring,function(v) s.tail=v end); text(600,550,s.tail..' ms',ring and palette.text or palette.dim)
    hint(574,ring and 'Extends note lengths; does not synthesize decay. Same-pitch overlaps are capped.' or s.release=='infer' and 'Experimental: shorten quiet endings; may cut a deliberate diminuendo.' or 'Keep original note lengths; let the instrument determine the release.')
    local effective_cc=e.cc==-1 and profiles[e.name].cc or e.cc
    local desc=e.env=='triple' and 'CC1 + CC11 + CC7' or e.env=='dual' and 'CC1 + CC11' or effective_cc==0 and 'CC off' or 'CC'..effective_cc
    text(34,598,'Articulation sensitivity'); slider(210,596,365,s.sensitivity,0,1,.01,true,function(v) s.sensitivity=v end); text(600,598,math.floor(s.sensitivity*100+.5)..'%')
    text(24,624,'Output: '..desc..'  |  Bend: '..e.mode..'  |  Release: '..e.release,palette.accent,14)
    button(24,651,112,30,'Reset defaults',function() s=M.defaults() end); button(562,651,95,30,'Cancel',function() close(false) end); button(667,651,135,30,'Analyze',function() close(true) end,true)
  end
  g.init('Vocal Expression - Render settings',W,H,0)
  local function loop()
    if done then return end
    local ch=g.getchar(); if ch<0 or ch==27 then close(false); return end
    draw()
    local mx,my=(g.mouse_x-ox)/scale,(g.mouse_y-oy)/scale; local down=(g.mouse_cap&1)~=0
    if down and not previous then
      for _,h in ipairs(hits) do if mx>=h.x and mx<=h.x+h.w and my>=h.y and my<=h.y+h.h then h.fn(mx); if h.slider then drag=h end; break end end
    elseif down and drag then drag.fn(mx) elseif not down then drag=nil end
    previous=down; if done then return end; g.update(); R.defer(loop)
  end
  loop()
end
return M
