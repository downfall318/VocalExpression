-- One render-time filter per note. Keep continuous tracked gestures intact.
return function(hop)
  local blend=1-.65^((hop or .01)/.01)
  local lastTime,lastValue,previousOutput
  local firstTime,recoveryEnd
  return function(time,value)
    firstTime=firstTime or time
    if value==nil then
      if not lastTime then previousOutput=0; return 0 end
      local age=time-lastTime
      previousOutput=lastValue*math.max(0,math.min(1,(.080-age)/.060))
      return previousOutput
    end
    if time-(lastTime or firstTime)>=.040 then recoveryEnd=time+.04 end
    if recoveryEnd and time<recoveryEnd then
      -- Crossfade back at the same rate at either interval after a dropout.
      value=previousOutput+blend*(value-previousOutput)
    end
    local output=value
    lastTime,lastValue,previousOutput=time,output,output
    return output
  end
end
