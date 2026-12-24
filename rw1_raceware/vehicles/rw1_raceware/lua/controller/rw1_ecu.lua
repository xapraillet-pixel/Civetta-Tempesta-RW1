-- RW1 : calculateur moteur (Raceware). Entre la pedale et le papillon du V10 :
--   1. courbe de pedale (molette PEDAL, 6 positions) ;
--   2. cartographie (molette ENGINE, 6 positions) : part de la puissance totale autorisee ;
--   3. plafond de puissance totale V10 + MGU-K (reglement LMH : 500 kW aux roues) : quand le MGU-K pousse, le V10 rend la meme chose ;
--   4. frein moteur (page SETUP du volant).
-- Methode : le moteur lit electrics "rw1_throttle" (electricsThrottleName) au lieu de "throttle". L'antipatinage garde son propre facteur.
-- Reglages : bloc "rw1_ecu" des pieces rw1_engine_ecu de rw1_engine.jbeam. Pilote par rw1_wheel.lua.
local M = {}
M.type = "auxiliary"
M.defaultOrder = 1010

local min, max, floor = math.min, math.max, math.floor
local rpmToAV = 0.104719755

-- power : part du total ; gain : douceur de la pedale (exposant multiplie) ; rate : montee maxi par seconde ; rpm : regime maxi conseille
local MAPS = {
  {name = "RACE", power = 0.97, gain = 1},
  {name = "QUALI", power = 1, gain = 1},
  {name = "ECO", power = 0.86, gain = 1},
  {name = "SAFETY CAR", power = 0.50, gain = 1, rpm = 7000},
  {name = "WET", power = 0.88, gain = 1.3, rate = 2.5},
  {name = "LIMP", power = 0.35, gain = 1, rpm = 6000}
}
local PEDAL = {1.8, 1.5, 1.25, 1, 0.8, 0.65}                  -- 1 = la plus douce, 4 = lineaire, 6 = la plus vive
local BRAKE = {0.6, 0.8, 1, 1.3, 1.6}                         -- frein moteur

local engine
local cfg = {}
local map, pedal, engineBrake = 1, 4, 3
local last = 0
local trace = 0

-- meme loi papillon -> couple que combustionEngine.lua (updateTorque)
local function response(x, k)
  return smoothmin(max(x + x * k * (1 - x), 0), 1, (1 - x) * 0.8)
end

-- ouverture maxi pour ne pas depasser kw (puissance nette au vilebrequin)
local function ceiling(kw)
  local av = engine.outputAV1 or 0
  if av < 200 then return 1 end
  local torque = (engine.torqueCurve[floor(av / rpmToAV)] or 0) * (engine.intakeAirDensityCoef or 1)
  if torque < 1 then return 1 end
  local friction = (engine.friction or 0) + (engine.dynamicFriction or 0) * av
  local wanted = (max(kw, 0) * 1000 / av + friction) / torque
  if wanted >= 1 then return 1 end
  local k = (engine.maxPowerThrottleMap or 0) / (torque * av)
  local lo, hi = 0, 1
  for _ = 1, 12 do
    local x = (lo + hi) * 0.5
    if response(x, k) < wanted then lo = x else hi = x end
  end
  return lo
end

local function updateGFX(dt)
  local e = electrics.values
  local throttle = min(max(e.throttle or 0, 0), 1)
  local m = MAPS[map]
  -- le controleur de boite ouvre parfois les gaz tout seul (talon-pointe, passage) : dans ce cas on ne deforme rien
  if throttle > 0 and throttle <= (e.throttle_input or throttle) + 0.01 then throttle = throttle ^ (PEDAL[pedal] * m.gain) end

  local cap = cfg.totalKW * m.power
  local v10 = cap - max(e.rw1_mgu_kw or 0, 0)
  throttle = throttle * ceiling(v10)
  -- regime conseille : en boite automatique du jeu on ne coupe pas, sinon elle ne passerait jamais le rapport
  local main = controller.mainController
  if m.rpm and not (main and main.gearboxBehavior == "arcade") then
    throttle = throttle * min(max((m.rpm - (engine.outputAV1 or 0) / rpmToAV) / 300 + 1, 0), 1)
  end
  if m.rate then throttle = min(throttle, last + m.rate * dt) end
  last = throttle
  e.rw1_throttle = throttle
  -- journal du jeu : une ligne toutes les 5 s a fond, pour comprendre une vitesse qui plafonne
  trace = (e.throttle or 0) > 0.95 and (e.rpm or 0) > 2000 and trace + dt or 0
  if trace > 5 then
    trace = 0
    local front, rear = 0, 0                              -- charge au sol par essieu : au-dessus du poids de la voiture, c est l appui aero
    for _, wd in pairs(wheels.wheels) do if (wd.name or ""):sub(1, 1) == "F" then front = front + (wd.downForce or 0) else rear = rear + (wd.downForce or 0) end end
    log("I", "rw1_ecu", string.format("FULL THROTTLE map %s  gear %s  rpm %.0f  %.0f km/h  V10 %.0f kW  MGU %.0f kW  throttle %.2f  engine throttle %.2f  factor %.2f  torque state %.2f  water %.0f C  oil %.0f C  load F %.0f kg R %.0f kg",
      m.name, tostring(e.gearIndex), e.rpm or 0, (e.airspeed or 0) * 3.6, (engine.combustionTorque or 0) * (engine.outputAV1 or 0) * 0.001, e.rw1_mgu_kw or 0, throttle, engine.throttle or 0, engine.throttleFactor or 1, engine.outputTorqueState or 1, e.watertemp or 0, e.oiltemp or 0, front / 9.81, rear / 9.81))
  end
  e.rw1_v10_kw = (engine.combustionTorque or 0) * (engine.outputAV1 or 0) * 0.001   -- outputTorque1 = couple a l embrayage, il compte l elan du vilebrequin au passage
end

local function setEngineBrake(i)
  engineBrake = min(max(i, 1), #BRAKE)
  if engine and cfg.brakeTorque then engine.engineBrakeTorque = cfg.brakeTorque * BRAKE[engineBrake] end
end

local function setMap(i) map = min(max(i, 1), #MAPS) end
local function setPedal(i) pedal = min(max(i, 1), #PEDAL) end

local function getState()
  local m = MAPS[map]
  return {map = map, mapName = m.name, maps = #MAPS, pedal = pedal, pedals = #PEDAL, engineBrake = engineBrake, engineBrakes = #BRAKE, capKW = cfg.totalKW * m.power}
end

local function reset()
  last = 0
  electrics.values.rw1_throttle = 0
  setEngineBrake(engineBrake)
end

local function init(jbeamData)
  engine = powertrain.getDevice(jbeamData.engineName or "mainEngine")
  cfg.totalKW = jbeamData.totalPowerKW or 500
  if not engine then
    log("E", "rw1_ecu", "moteur introuvable")
    M.updateGFX, M.reset = nop, nop
    return
  end
  cfg.brakeTorque = engine.engineBrakeTorque
  reset()
end

M.init = init
M.reset = reset
M.updateGFX = updateGFX
M.setMap = setMap
M.setPedal = setPedal
M.setEngineBrake = setEngineBrake
M.getState = getState

return M
