-- Report what the filter chain actually publishes, and the level, while a tone
-- plays.
--
-- The terminal status line is not usable here: on a runner there is no terminal,
-- and mpv's status message never reaches the log, which made the first version
-- of this probe report "nothing" for everything including the case that is
-- supposed to be nothing. A script's print() always reaches the log.
local dumped = false

local function tick()
  if not dumped then
    local meta = mp.get_property_native('af-metadata')
    if meta ~= nil then
      local any = false
      for label, kv in pairs(meta) do
        if type(kv) == 'table' then
          for k, v in pairs(kv) do
            print('META\t' .. tostring(label) .. '\t' .. tostring(k) .. '\t' .. tostring(v))
            any = true
          end
        end
      end
      if not any then print('META\tnone') end
      dumped = true
    end
  end
  for _, key in ipairs({
    'af-metadata/gxlevel/lavfi.astats.Overall.RMS_level',
    'af-metadata/gxlevel/Overall/RMS_level',
  }) do
    local v = mp.get_property(key)
    if v ~= nil then print('LEVEL\t' .. key .. '\t' .. tostring(v)) end
  end
end

mp.add_periodic_timer(0.1, tick)
mp.register_event('end-file', function() mp.commandv('quit') end)
