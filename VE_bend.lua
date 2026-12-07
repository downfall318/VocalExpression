-- One render-time filter per note. Keep continuous tracked gestures intact.
return function(hold)
  local lastTime,lastValue,previousOutput
  local firstTime,recoveryEnd
  return function(time,value)
    firstTime=firstTime or time
    if value==nil then
      if not lastTime then previousOutput=0; return 0 end
      if hold then previousOutput=lastValue; return lastValue end
      local age=time-lastTime
      previousOutput=lastValue*math.max(0,math.min(1,(.080-age)/.060))
      return previousOutput
    end
    if time-(lastTime or firstTime)>=.040 then recoveryEnd=time+.04 end
    if recoveryEnd and time<recoveryEnd then
      -- Crossfade back over successive 10 ms samples after a dropout.
      value=previousOutput+.35*(value-previousOutput)
    end
    local output=value
    lastTime,lastValue,previousOutput=time,output,output
    return output
  end
end
