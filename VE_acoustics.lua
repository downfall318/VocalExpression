-- Instrument-independent frame measurements and transition evidence.
local A = {}
local function unit(x) return math.max(0, math.min(1, x)) end

-- 1024-sample periodic Hann, radix-2 FFT. Workspace belongs to one recording.
function A.analyzer(sr)
  local n = 1024
  local rev, window, cosine, sine, re, im, previous = {}, {}, {}, {}, {}, {}, {}
  for i = 0, n-1 do
    local j = i
    local r = 0
    for _ = 1, 10 do r = 2*r + j%2; j = j//2 end
    rev[i] = r
    window[i] = .5 - .5*math.cos(2*math.pi*i/n)
    cosine[i] = math.cos(2*math.pi*i/n)
    sine[i] = -math.sin(2*math.pi*i/n)
  end
  return function(x, f)
    local offset = (#x-n)//2
    for i = 0, n-1 do
      re[rev[i]] = (x[offset+i+1] or 0)*window[i]
      im[rev[i]] = 0
    end
    local width = 2
    while width <= n do
      local half, step = width//2, n//width
      for base = 0, n-1, width do
        for k = 0, half-1 do
          local a,b = base+k, base+k+half
          local c,s = cosine[k*step],sine[k*step]
          local u,v = re[b]*c-im[b]*s, re[b]*s+im[b]*c
          re[b],im[b] = re[a]-u,im[a]-v
          re[a],im[a] = re[a]+u,im[a]+v
        end
      end
      width = width*2
    end
    local power, weighted, magSum, flux, low, mid, high = 0,0,0,0,0,0,0
    local edges={250,500,750,1100,1600,2300,3300,4800,7000,math.huge}
    local bands={0,0,0,0,0,0,0,0,0,0}; local band=1
    for k = 1, n//2 do
      local hz = k*sr/n
      local p = (re[k]^2+im[k]^2)*(k==n//2 and 1 or 2)/(n*n*.375)
      while hz>=edges[band] do band=band+1 end
      bands[band]=bands[band]+p
      local m = math.sqrt(p)
      if previous[k] then flux = flux + math.max(0,m-previous[k]) end
      previous[k] = m
      power, weighted, magSum = power+p, weighted+hz*m, magSum+m
      if hz<500 then low=low+p elseif hz<3000 then mid=mid+p else high=high+p end
    end
    f.low_power,f.mid_power,f.high_power = low,mid,high
    if power>1e-12 then
      for j,v in ipairs(bands) do bands[j]=v/power end
      f.timbre_bands=bands
    end
    f.flux = flux
    if power>1e-12 then f.centroid=weighted/magSum end
    -- Periodicity HNR at the unguided YIN period, with fractional-delay interpolation.
    if f.hz and f.confidence>=.78 and power>1e-12 then
      local lag=sr/f.hz
      local d=math.floor(lag)
      local frac=lag-d
      local dot,aa,bb=0,0,0
      for i=offset+1,offset+n-d-1 do
        local a,b=x[i],x[i+d]*(1-frac)+x[i+d+1]*frac
        dot,aa,bb=dot+a*b,aa+a*a,bb+b*b
      end
      local corr=math.max(.000001,math.min(.999999,dot/math.sqrt(math.max(1e-30,aa*bb))))
      f.hnr=10*math.log(corr/(1-corr),10)
    end
  end
end

-- Timestamped flags are produced before associating events with corrected notes.
function A.events(frames, gate, sensitivity, hop)
  local active, previous, last = false,nil,-math.huge
  local slowLevel, slowHigh, slowConsonant
  local blend=1-math.exp(-hop/.05)
  local consonantLatched=false
  local lastOffset
  local threshold=1.35-.7*sensitivity
  for _,f in ipairs(frames) do
    local power=f.low_power+f.mid_power+f.high_power
    local db=10*math.log(math.max(1e-12,power),10)
    local bright=f.high_power/math.max(1e-12,power)
    local audible=db>=gate
    f.onset,f.offset,f.reAttack=false,false,false
    local highDb=10*math.log(math.max(1e-12,f.high_power),10)
    local rise=previous and db-previous or 0
    f.consonant=audible and unit(bright*2)*unit((f.centroid or 0)/3500)*unit((25-(f.hnr or 0))/20) or 0
    local novelty=f.flux/math.max(.00001,math.sqrt(power))
    slowLevel=slowLevel or db
    slowHigh=slowHigh or highDb
    slowConsonant=slowConsonant or f.consonant
    -- A bright tail can sustain novelty for seconds. Require a new rise against
    -- recent energy or a newly emerging consonant with increasing high-band power.
    local levelAttack=rise>2*threshold and db-slowLevel>3*threshold
    local consonantAttack=f.consonant-slowConsonant>.28*threshold and
                         highDb-slowHigh>5*threshold and db>=slowLevel-1
    if f.consonant<.25*threshold then consonantLatched=false end
    if active and db<gate-3 then
      f.offset=true
      lastOffset=f.t
      active=false
    elseif audible then
      if not active then
        f.reAttack=lastOffset and f.t-lastOffset<=.08 or false
        f.onset=true
      elseif f.t-last>=math.max(.045,3*hop) and novelty>threshold and
             not consonantLatched and (levelAttack or consonantAttack) then
        f.reAttack=true
        f.onset=true
      end
      if f.onset then
        last=f.t
        consonantLatched=f.consonant>.5*threshold
      end
      active=true
    end
    slowLevel=slowLevel+blend*(db-slowLevel)
    slowHigh=slowHigh+blend*(highDb-slowHigh)
    slowConsonant=slowConsonant+blend*(f.consonant-slowConsonant)
    previous=db
  end
end

function A.score(notes,frames,hop)
  local origin=frames[1].t
  for i,n in ipairs(notes) do
    local prev=notes[i-1]
    local function index(t) return math.floor((t-origin)/hop+.5)+1 end
    local lead=math.max(n.s-.065,prev and (prev.s+n.s)/2 or -math.huge)
    local nextNote=notes[i+1]
    local stop=math.min(n.e+.08,nextNote and (n.e+nextNote.s)/2 or math.huge)
    local consonant,repeatScore,attack=0,0,0
    local totalDelta,net,steps,largest=0,0,0,0
    local prior
    for j=math.max(1,index(lead)),math.min(#frames,index(stop)) do
      local f=frames[j]
      if f.t<math.min(n.e,n.s+.09) then
        consonant=math.max(consonant,f.consonant)
        if f.onset and (not n.acoustic_onset or math.abs(f.t-n.s)<math.abs(n.acoustic_onset-n.s)) then n.acoustic_onset=f.t end
        if f.onset then attack=1 end
        if f.reAttack then repeatScore=1 end
      end
      if f.reAttack and f.t>=n.s and f.t<n.e then repeatScore=1 end
      if f.offset and f.t>n.s and (not n.acoustic_offset or math.abs(f.t-n.e)<math.abs(n.acoustic_offset-n.e)) then n.acoustic_offset=f.t end
      if f.t<math.min(n.e,n.s+.09) then
        local pitch=f.voiced and f.rawmidi
        if pitch and prior then
          local delta=pitch-prior
          net=net+delta
          totalDelta=totalDelta+math.abs(delta)
          largest=math.max(largest,math.abs(delta))
          steps=steps+1
        elseif not pitch then
          totalDelta,net,steps,largest=0,0,0,0
        end
        prior=pitch
      end
    end
    n.consonant_score=consonant
    n.rearticulation_score=math.max(repeatScore,consonant*attack,(n.split_kind or 0)>0 and 1 or 0)
    local connected=prev and unit(n.boundary_voicing or 0)*unit(1-math.max(0,n.s-prev.e)/.09) or 0
    n.legato_score=connected*(1-n.rearticulation_score)
    local silence=n.acoustic_offset and ((nextNote and nextNote.s or n.e)-n.acoustic_offset) or 0
    n.staccato_score=unit(silence/math.max(.06,.35*(n.e-n.s)))*unit(n.active_fraction or 0)
    n.marcato_score=attack*unit((n.attack_slope or 0)/220)*unit((n.transient_peak or 0)/5)
    local smooth=unit(1-largest/math.max(.001,totalDelta))
    n.portamento_score=steps>=3 and connected*unit(math.abs(net)/1.5)*unit(math.abs(net)/math.max(.001,totalDelta))*smooth or 0
  end
end
return A
