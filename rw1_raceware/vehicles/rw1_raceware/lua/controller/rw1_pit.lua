-- RW1 : limiteurs de vitesse par coupure d'allumage, comme sur une vraie voiture de course (boutons PIT et FCY du volant).
--   PIT : voie des stands, 60 km/h (reglable). Obligatoire pour brancher les crics (rw1_airJacks.lua) ; autorise le demarrage
--         electrique a l'avant (rw1_artiglio.lua, art. 5.3.2.3).
--   FCY : neutralisation de la course (Full Course Yellow), 80 km/h (reglable), feux de detresse, MGU-K coupe en poussee.
-- Le regime maxi suit le rapport engage : les roues ne depassent jamais la limite, meme voiture en l'air sur les crics.
-- Seul ce controleur pose le limiteur de regime en roulant.
local M = {}
M.type = "auxiliary"
M.defaultOrder = 900

local min, max, abs = math.min, math.max, math.abs
local engine, gearbox
local cfg = {}
local on, fcy, hazard, limited, hasPie = false, false, false, false, false

local function say(txt)
  guihooks.message(txt, 4, "vehicle.rw1.pit")
end

local function free()
  if limited and engine then engine:resetTempRevLimiter() end
  limited = false
end

local function kmh(speed) return math.floor(speed * 3.6 + 0.5) end

local function publish()
  local e = electrics.values
  e.rw1_pit = on and 1 or 0
  e.rw1_fcy = fcy and 1 or 0
  local limit = on and cfg.speed or (fcy and cfg.fcySpeed or 0)
  if on and fcy then limit = min(cfg.speed, cfg.fcySpeed) end
  e.rw1_speedLimit = limit * 3.6
  return limit
end

local function set(state)
  if state == on then return end
  if not state and (electrics.values.rw1_airjack or 0) > 0 then
    say("PIT LIMITER: disconnect the air jacks first")
    return
  end
  on = state
  publish()
  if not on and not fcy then free() end
  say(on and string.format("PIT LIMITER ON: %d km/h", kmh(cfg.speed)) or "PIT LIMITER OFF")
end

local function setFCY(state)
  if state == fcy then return end
  fcy = state
  publish()
  if not on and not fcy then free() end
  -- feux de detresse : on ne les eteint que si c'est nous qui les avons allumes
  if fcy then
    hazard = (electrics.values.hazard_enabled or 0) == 0
    if hazard and electrics.set_warn_signal then electrics.set_warn_signal(true) end
  elseif hazard then
    hazard = false
    if electrics.set_warn_signal then electrics.set_warn_signal(false) end
  end
  say(fcy and string.format("FULL COURSE YELLOW: %d km/h", kmh(cfg.fcySpeed)) or "FULL COURSE YELLOW OFF")
end

local function toggle() set(not on) end
local function toggleFCY() setFCY(not fcy) end

local function updateGFX(dt)
  local limit = publish()
  if limit <= 0 or not engine then return end
  local ratio = gearbox and abs(gearbox.cumulativeGearRatio or 0) or 0
  if ratio > 0.1 then
    engine:setTempRevLimiter(max(limit / cfg.wheelRadius * ratio, cfg.minAV))
    limited = true
  else
    free()                                      -- point mort : moteur libre
  end
end

local function setSpeeds(pitKmh, fcyKmh)
  if pitKmh then cfg.speed = min(max(pitKmh, 40), 80) / 3.6 end
  if fcyKmh then cfg.fcySpeed = min(max(fcyKmh, 60), 100) / 3.6 end
end

local function getState() return {pit = on, fcy = fcy, pitKmh = kmh(cfg.speed), fcyKmh = kmh(cfg.fcySpeed)} end

local function buildPie()
  if hasPie or not core_quickAccess then return end
  hasPie = true
  core_quickAccess.addEntry({
    level = "/root/playerVehicle/vehicleFeatures/",
    generator = function(entries)
      table.insert(entries, {title = "Pit Limiter", priority = 42, icon = "raceFlag", uniqueID = "rw1_pit", color = on and "#33ff33" or nil,
        onSelect = function() controller.getControllerSafe("rw1_pit").toggle() return {"reload"} end})
    end
  })
end

local function reset()
  free()
  on, fcy, hazard = false, false, false
  publish()
end

local function init(jbeamData)
  cfg.speed = (jbeamData.speedKmh or 60) / 3.6
  cfg.fcySpeed = (jbeamData.fcyKmh or 80) / 3.6
  cfg.wheelRadius = jbeamData.wheelRadius or 0.355
  cfg.minAV = (jbeamData.minRPM or 1800) * 0.104719755
  engine, gearbox = powertrain.getDevice("mainEngine"), powertrain.getDevice("gearbox")
  on, fcy, hazard, limited = false, false, false, false
  publish()
  buildPie()
end

M.init = init
M.reset = reset
M.updateGFX = updateGFX
M.toggle = toggle
M.set = set
M.toggleFCY = toggleFCY
M.setFCY = setFCY
M.setSpeeds = setSpeeds
M.getState = getState

return M
