-- RW1 : Artiglio - Sistema Frenata Integrata (Raceware). Seul chef du dosage recuperation / friction a l'avant.
--   1. lever de pied : le MGU-K freine legerement l'avant, selon la vitesse et l'angle de volant ;
--   2. frein avant pilote (art. 11.7) : la recuperation prend sa part, la friction complete, la pedale ne change pas ;
--   3. repartition dynamique : l'avant se relache quand la voiture ralentit, et encore un peu quand le pilote braque ;
--   4. deploiement du MGU-K au-dessus de la vitesse autorisee ;
--   Les points 1 et 3 ont un seul reglage, la molette ARTIGLIO : 0 = OFF (repartition fixe = BIAS, pas de frein electrique au lever de pied), 1 a 4 = de plus en plus.
--   La recuperation au freinage (point 2) reste toujours active : elle ne change pas la repartition.
--   5. repartition de base AV / AR (molette BIAS) : seul ce fichier ecrit rw1_brake_F et rw1_brake_R.
-- Jamais le glissement des roues comme entree (art. 11.7 c et 11.5.1) : seulement vitesse voiture, volant, pedales, charge batterie.
-- Hybride coupe, casse ou batterie pleine : la friction fait tout. Reglages : bloc "rw1_artiglio" de rw1_hybrid.jbeam (genere par Outils/gen_hybrid.py).
local M = {}
M.type = "auxiliary"
M.defaultOrder = 1005

local min, max, abs = math.min, math.max, math.abs

local motor, battery
local front = {}
local bias = {base = 0.58, value = 0.58, front = 1, rear = 1}   -- part de couple a l'avant
local hv = true                                                 -- interrupteur haute tension (page SYSTEMS)
local auto = {}                                                 -- consignes du tour de formation (rw1_prep.lua), vide = reglages du pilote
local cfg = {}
local lift = 0
local wasOn, lastFull

-- BEGIN CORE (teste hors du jeu par Outils/check_artiglio.py : garder une instruction par ligne)
local function ramp(x, a, b)
  local t = min(max((x - a) / (b - a), 0), 1)
  return t * t * (3 - 2 * t)
end

local function axleLimit(c, v)
  local w = max(v, 1) / c.wheelRadius
  return min(c.motorTorque * c.ratio, c.maxPower / w)
end

local function mix(c, v, brake, throttle, steer, soc, liftState, cap)
  local kmh = v * 3.6
  local avail = axleLimit(c, v) * ramp(kmh, 10, 30) * (1 - ramp(soc, 0.94, 0.99))
  local migration = 1 - c.migration * (1 - ramp(kmh, 80, 220)) - c.corner * ramp(abs(steer), 0.05, 0.5)
  local demand = brake * cap * migration
  local liftTorque = c.liftTorque * liftState * ramp(kmh, 60, 140) * (1 - 0.6 * min(abs(steer), 1))
  local regen = min(avail, demand + liftTorque)
  local friction = 0
  if cap > 0 then
    friction = min(max(demand - regen, 0) / cap, 1)
  end
  local deploy = 0
  if brake <= 0.01 and soc > 0.06 then
    deploy = c.deployLevel * ramp(throttle, c.deployFrom or 0.6, 0.95) * (c.deploySpeed <= 0 and 1 or ramp(kmh, c.deploySpeed, c.deploySpeed + 10))
  end
  return regen, friction, deploy, migration
end
-- END CORE

local function release()
  electrics.values.rw1_mgu_throttle = 0
  electrics.values.rw1_mgu_regen = 0
end

local limpPush = 0
local function updateGFX(dt)
  if not motor then return end
  local e = electrics.values
  local brake = e.brake or 0
  local soc = battery and battery.remainingRatio or 0
  local ready = hv and not motor.isBroken and not motor.isDisabled and battery ~= nil
  e.rw1_hv_ready = ready and soc > 0.05 and 1 or 0             -- lu par rw1_startSequence.lua (depart electrique)
  local on = ready and ((e.ignitionLevel or 0) > 1 or (e.rw1_electric or 0) > 0)
  e.rw1_hv_on = on and 1 or 0
  e.rw1_soc = soc

  if on ~= wasOn then
    wasOn = on
    if not on then lift = 0 end
  end
  if not on then
    -- hybride coupe : la pedale commande directement les freins avant
    release()
    e.rw1_brake_F = min(brake * bias.front, 1)
    e.rw1_brake_R = min(brake * bias.rear, 1)
    e.rw1_mgu_kw = 0
    e.rw1_bias_now = bias.now or bias.value
    return
  end

  local throttle = e.throttle or 0
  local forward = (e.gearIndex or 0) >= 0
  local v = forward and abs(e.wheelspeed or 0) or 0
  if e.airspeed then v = forward and e.airspeed or 0 end       -- vitesse de la voiture, pas des roues

  local target = (throttle < 0.03 and (e.gearIndex or 0) > 0) and 1 or 0
  local rate = target > lift and 7 or 14                       -- arrive en 0,15 s, lache en 0,07 s
  lift = lift + min(max(target - lift, -rate * dt), rate * dt)

  local cap = 0
  for _, wd in ipairs(front) do
    if not wd.isBroken then cap = cap + (wd.brakeTorque or 0) end
  end

  -- formation, disques froids : freinage par les disques seuls (batterie annoncee pleine au calcul). Le lever de pied recharge toujours.
  local steer = e.steering_input or 0
  local regen, friction, deploy, release_ = mix(cfg, v, brake * bias.front, throttle, steer, auto.discs and brake > 0.01 and 1 or soc, lift, cap)
  if auto.noDeploy or (e.gearIndex or 0) < 1 then deploy = 0 end          -- jamais au point mort ni en marche arriere
  -- recharge en roulant (STRAT 1 CHARGE ou tour de formation) : le MGU-K freine un peu l'avant pendant que le V10 tire. Rien a fond, ni volant braque, ni au stand.
  local charge, chargeTo = auto.charge or cfg.charge, auto.chargeTo or 0.9
  if charge > 0 and brake <= 0.01 and throttle > 0.05 and regen <= 0 and (e.rw1_pit or 0) < 1 then
    local power = min(charge, cfg.maxPower) * ramp(v * 3.6, 40, 80) * (1 - ramp(soc, chargeTo - 0.01, chargeTo + 0.01)) * (1 - ramp(throttle, 0.85, 0.98)) * (1 - ramp(abs(steer), 0.1, 0.5))
    regen = min(axleLimit(cfg, v), power / (max(v, 1) / cfg.wheelRadius))
  end
  if cfg.socFloor > 0 then deploy = deploy * ramp(soc, cfg.socFloor, cfg.socFloor + 0.04) end   -- reserve gardee par la strategie
  if (e.rw1_fcy or 0) > 0 then deploy = 0 end                                                   -- neutralisation : pas de poussee electrique
  -- voie des stands (art. 5.3.2.3) : le moteur electrique peut faire partir la voiture, roues AV limitees a 60 km/h meme en l'air
  if (e.rw1_pit or 0) > 0 and brake <= 0.01 and soc > 0.03 and (e.gearIndex or 0) >= 0 then
    local wheelKmh = abs(motor.outputAV1 or 0) / cfg.ratio * cfg.wheelRadius * 3.6
    if (e.rw1_airjack or 0) > 0 then
      deploy = 0.4 * throttle * (1 - ramp(wheelKmh, 50, 60))           -- roues en l'air : poussee douce, sinon elles oscillent autour de la limite
    else
      deploy = cfg.pitDeploy * throttle * (1 - ramp(wheelKmh, 54, 60)) -- v83 : plein couple (0,4 avant : 9 s pour atteindre 50 km/h)
    end
  end
  -- V10 hors service (art. 5.3.2) : le moteur electrique ramene la voiture au stand, vitesse limitee
  if (e.rw1_limp or 0) > 0 and (e.rw1_electric or 0) > 0 then
    local top = e.rw1_limp_kmh or 80
    deploy = brake <= 0.01 and soc > 0.03 and (e.gearIndex or 0) >= 0 and cfg.limpDeploy * throttle * (1 - ramp(v * 3.6, top - 2, top + 1)) or 0
    limpPush = limpPush + min(max(deploy - limpPush, -4 * dt), 1.2 * dt)        -- montee douce, pleine poussee jusqu'a la vitesse choisie
    deploy = min(deploy, limpPush)
    if deploy > 0 then regen = 0 end
  end
  local limit = motor.instantMaxRegenTorque or 0
  local motorTorque = regen / cfg.ratio
  e.rw1_mgu_regen = limit > 1 and min(motorTorque / limit, 1) or 0
  e.rw1_mgu_throttle = regen > 0 and 0 or deploy
  e.rw1_brake_F = friction
  e.rw1_brake_R = min(brake * bias.rear, 1)
  local frontPart = (bias.now or bias.value) * release_
  e.rw1_bias_now = frontPart / (frontPart + 1 - (bias.now or bias.value))          -- part avant reelle, pour l'ecran
  e.rw1_mgu_kw = (motor.outputTorque1 or 0) * (motor.outputAV1 or 0) * 0.001

  local full = soc > 0.98
  if full ~= lastFull then
    if full and lastFull ~= nil then guihooks.message("Hybrid battery full: friction brakes only", 3, "rw1_artiglio") end
    lastFull = full
  end
end

-- ------------------------------------------------------------------ commandes du volant (rw1_wheel.lua)
local function setLevel(n)                       -- molette ARTIGLIO, 0 (OFF) a 4
  cfg.level = min(max(n, 0), 4)
  cfg.liftTorque = cfg.liftMax * cfg.level / 4
  cfg.migration = cfg.migrationMax * cfg.level / 4
  cfg.corner = cfg.cornerMax * cfg.level / 4
end

local function setBattery(level, floor, charge)  -- molette STRAT : poussee, reserve, recharge en roulant (W)
  cfg.charge = charge or 0
  cfg.deployLevel = min(max(level, 0), 1)
  cfg.socFloor = floor or 0
end

local function setBias(b)
  bias.value = min(max(b, 0.4), 0.8)
  local now = min(max(bias.value + (auto.offset or 0), 0.4), 0.8)
  bias.now = now
  bias.front = now / bias.base
  bias.rear = (1 - now) / (1 - bias.base)
end

local function setAuto(t)
  auto = t or {}
  setBias(bias.value)
end

local function setHV(state) hv = state end

local function getState()
  return {level = cfg.level, charge = cfg.charge, deploy = cfg.deployLevel, socFloor = cfg.socFloor, bias = bias.value, biasNow = bias.now or bias.value, hv = hv, maxPower = cfg.maxPower, fitted = motor ~= nil}
end

local function reset()
  lift = 0
  wasOn, lastFull = nil, nil
  setAuto()
  release()
  hv = true
  electrics.values.rw1_brake_F = min((electrics.values.brake or 0) * bias.front, 1)
  electrics.values.rw1_brake_R = min((electrics.values.brake or 0) * bias.rear, 1)
end

local function init(jbeamData)
  cfg.wheelRadius = jbeamData.wheelRadius or 0.355
  cfg.motorTorque = jbeamData.motorTorque or 191
  cfg.ratio = jbeamData.ratio or 9.4
  cfg.maxPower = jbeamData.maxPower or 200000
  cfg.liftMax = 800
  cfg.migrationMax = jbeamData.migrationMax or 0.2           -- part de frein avant rendue entre 220 et 80 km/h, au niveau 4
  cfg.cornerMax = jbeamData.cornerMax or 0.1                 -- part rendue en plus volant braque, au niveau 4
  cfg.charge = 0
  setLevel(jbeamData.level or 2)
  cfg.deploySpeed = jbeamData.deploySpeed or 190
  cfg.deployFrom = jbeamData.deployFrom or 0.6              -- part de gaz a partir de laquelle le MGU-K pousse
  cfg.pitDeploy = jbeamData.pitDeploy or 1
  cfg.limpDeploy = jbeamData.limpDeploy or 0.5             -- part du couple moteur pour rentrer au stand
  cfg.deployLevel = jbeamData.deployLevel or 1
  cfg.socFloor = 0
end

local function initSecondStage()
  motor = powertrain.getDevice("rw1_mguF")
  battery = energyStorage.getStorage("rw1_hvBattery")
  front = {}
  if not motor then return end
  local torqueF, torqueR = 0, 0
  for _, wd in pairs(wheels.wheels) do
    if wd.name == "FL" or wd.name == "FR" then
      wd.brakeElectricsName = "rw1_brake_F"     -- sans ce controleur, le jeu garde "brake" : la pedale freine toujours
      wd.isPropulsed = false                    -- l'antipatinage garde les roues AV comme reference de vitesse
      table.insert(front, wd)
      torqueF = torqueF + (wd.brakeTorque or 0)
    else
      wd.brakeElectricsName = "rw1_brake_R"
      torqueR = torqueR + (wd.brakeTorque or 0)
    end
  end
  if torqueF > 0 and torqueR > 0 then bias.base = torqueF / (torqueF + torqueR) end
  setBias(bias.base)
  reset()
end

M.init = init
M.initSecondStage = initSecondStage
M.reset = reset
M.updateGFX = updateGFX
M.setLevel = setLevel
M.setBattery = setBattery
M.setBias = setBias
M.setHV = setHV
M.setAuto = setAuto
M.getState = getState

return M
