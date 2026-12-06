-- One render-time filter per note. Keep continuous tracked gestures intact.
return function(centered)
  local lastTime,lastValue,previousOutput
  local previousFrame
  local firstTime,recoveryEnd
  return function(time,value)
    local elapsed=previousFrame and time-previousFrame
    previousFrame=time
    firstTime=firstTime or time
    if value==nil then
      if not lastTime then previousOutput=0; return 0 end
      local age=time-lastTime
      previousOutput=lastValue*math.max(0,math.min(1,(.080-age)/.060))
      return previousOutput
    end
    if time-(lastTime or firstTime)>=.040 then recoveryEnd=time+.04 end
    if recoveryEnd and time<recoveryEnd then
      -- Crossfade back over successive 10 ms samples after a dropout.
      value=previousOutput+.35*(value-previousOutput)
    end
    -- Limit abrupt changes in the centered contour to 30 cents per 10 ms.
    if centered and elapsed then
      local step=3000*math.max(0,elapsed)
      value=math.max(previousOutput-step,math.min(previousOutput+step,value))
    end
    local output=value
    lastTime,lastValue,previousOutput=time,output,output
    return output
  end
end
