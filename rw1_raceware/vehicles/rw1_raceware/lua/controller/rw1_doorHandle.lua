-- RW1 : poignees de porte (Raceware)
-- Dehors : volet affleurant ; dedans : palette. Chacun tire la meme tringle par un taquet a sens unique,
-- donc seule la poignee utilisee bouge. Le pene se retire, la gache lache, puis tout revient au ressort,
-- meme si la porte reste ouverte. A la fermeture, le pene recule un instant en passant la gache.
-- Un controleur par porte (bloc "door_L_handle" / "door_R_handle" de rw1_doors.jbeam).
local M = {}
M.type = "auxiliary"

local T_PULL, T_HOLD, T_BACK, T_BOLT = 0.10, 0.16, 0.14, 0.09   -- s
local couplerName, keyOut, keyIn, keyBolt
local active, t, released
local boltTime, wasAttached

local function coupler()
  return controller.getController(couplerName)
end

local function isAttached(c)
  local s = c and c.getGroupState()
  return s == "attached" or s == "desyncedAttached"
end

local function press(which)
  local c = coupler()
  if not c or active then return end
  if isAttached(c) then
    active, t, released = which, 0, false
  else
    c.toggleGroup()                       -- porte ouverte : on la referme, sans toucher a la poignee
  end
end

local function updateGFX(dt)
  local c = coupler()
  if not c then return end
  local pull = 0
  if active then
    t = t + dt
    if t >= T_PULL and not released then
      released = true
      if isAttached(c) then c.toggleGroup() end
    end
    if t < T_PULL then pull = t / T_PULL
    elseif t < T_PULL + T_HOLD then pull = 1
    else pull = math.max(0, 1 - (t - T_PULL - T_HOLD) / T_BACK) end
  end
  electrics.values[keyOut] = active == "out" and pull or 0
  electrics.values[keyIn] = active == "in" and pull or 0

  local attached = isAttached(c)
  if attached and not wasAttached then boltTime = T_BOLT end
  wasAttached = attached
  local bolt = pull
  if boltTime > 0 then
    boltTime = boltTime - dt
    bolt = math.max(bolt, math.max(0, boltTime / T_BOLT))
  end
  electrics.values[keyBolt] = bolt
  if active and t > T_PULL + T_HOLD + T_BACK then active = nil end
end

local function reset()
  active, t, released = nil, 0, false
  boltTime, wasAttached = 0, true
  electrics.values[keyOut], electrics.values[keyIn], electrics.values[keyBolt] = 0, 0, 0
end

local function init(jbeamData)
  local side = jbeamData.side or "L"
  couplerName = jbeamData.coupler or ("door_" .. side .. "_coupler")
  keyOut, keyIn, keyBolt = "rw1_door_" .. side .. "_out", "rw1_door_" .. side .. "_in", "rw1_door_" .. side .. "_bolt"
  reset()
end

M.init = init
M.reset = reset
M.updateGFX = updateGFX
M.press = press

return M
