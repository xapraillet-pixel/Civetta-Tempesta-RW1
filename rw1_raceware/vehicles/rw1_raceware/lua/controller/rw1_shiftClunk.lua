-- RW1 : "clac" de boite sequentielle a crabots (Raceware)
-- Ce que fait une vraie boite a crabots quand on engage la 1re (ou la R) a l'arret, moteur au ralenti :
--   l'arbre primaire tourne encore (trainee d'embrayage), les crabots frappent le pignon immobile -> clac sec,
--   la transmission se tend d'un coup et la voiture tressaute. Plus le ralenti est haut, plus ca tape.
--   Dans l'habitacle, on entend surtout le petit clic de l'actionneur ; dehors, le clac de la boite.
-- Ce controleur :
--   1. joue un clac fort sur la boite et un clic discret pres du pilote a chaque changement de rapport ;
--   2. a l'arret (point mort -> 1re / R, ou 1re <-> R), donne une courte impulsion a la boite :
--      poussee dans le sens du rapport + couple de roulis (reaction de la transmission), pour faire bouger la voiture.
-- Reglages dans le bloc "rw1_shiftClunk" de rw1_gearbox.jbeam.
local M = {}
M.type = "auxiliary"

local abs = math.abs

local gearbox
local cfg = {}
local nodeL, nodeR, nodeClick
local lastGear = 0
local pulseTime, pulseLeft, pulseScale, pulseSign = 0.05, 0, 0, 1

local function cidOf(name)
  for _, n in pairs(v.data.nodes) do
    if n.name == name then return n.cid end
  end
end

local function play(event, node, volume, pitch)
  if event and node and volume > 0 then obj:playSFXOnceCT(event, node, volume, pitch or 1, 0, 0) end
end

local function updateGFX(dt)
  if not gearbox then return end
  local g = gearbox.gearIndex or 0
  if g == lastGear then return end

  local rpm = electrics.values.rpm or 0
  local running = rpm > 300                                                -- (electrics.running vaut 0 au depart : vrai en Lua)
  local still = abs(electrics.values.wheelspeed or 0) < cfg.stillSpeed
  local load = running and clamp(rpm / cfg.idleRPM, 0.6, 1.6) or 0.4      -- ralenti haut = clac plus fort
  local engage = still and g ~= 0 and (lastGear == 0 or lastGear * g < 0)  -- N -> 1/R, ou 1 <-> R a l'arret

  -- en roulant : le choc des crabots grandit avec le regime et le couple transmis ; jamais deux passages tout a fait pareils
  local gas = clamp(electrics.values.throttle or 0, 0, 1)
  local force = engage and load or (0.4 + 0.35 * clamp(rpm / cfg.fullRPM, 0, 1) + 0.25 * gas)
  local vary = 0.98 + 0.04 * math.random()

  if engage then
    play(cfg.engageEvent, nodeR, cfg.engageVolume * load, cfg.clunkPitch * (0.94 + 0.06 * load))
  else
    play(cfg.shiftEvent, nodeR, cfg.shiftVolume * force, cfg.clunkPitch * vary)
  end
  play(cfg.clickEvent, nodeClick, cfg.clickVolume * force, cfg.clickPitch * vary)
  if cfg.debug then
    log("I", "rw1_shiftClunk", string.format("rapport %d -> %d  %s  rpm %.0f  charge %.2f", lastGear, g, engage and "ENGAGEMENT" or "passage", rpm, load))
  end

  if engage and running then
    pulseLeft, pulseScale, pulseSign = pulseTime, load, (g > 0) and 1 or -1
  end
  lastGear = g
end

local function update(dt)
  if pulseLeft <= 0 or not nodeL then return end
  local ref = v.data.refNodes[0]
  local pRef = obj:getNodePosition(ref.ref)
  local fwd = (pRef - obj:getNodePosition(ref.back)):normalized()
  local up = (obj:getNodePosition(ref.up) - pRef):normalized()
  local s = math.sin(math.pi * pulseLeft / pulseTime) * pulseScale        -- demi-sinus : choc franc mais sans pic numerique
  local push = fwd * (pulseSign * cfg.pushForce * 0.5 * s)
  local roll = up * (cfg.rollTorque / cfg.rollArm * s)
  obj:applyForceVector(nodeL, push + roll)
  obj:applyForceVector(nodeR, push - roll)
  pulseLeft = pulseLeft - dt
end

local function reset()
  lastGear = gearbox and gearbox.gearIndex or 0
  pulseLeft = 0
end

local function init(jbeamData)
  gearbox = powertrain.getDevice(jbeamData.gearboxName or "gearbox")
  cfg.stillSpeed = jbeamData.stillSpeed or 1.0                 -- m/s
  cfg.idleRPM = jbeamData.idleRPM or 1270
  cfg.fullRPM = jbeamData.fullRPM or 8500                      -- regime ou le passage claque a pleine force
  cfg.engageVolume = jbeamData.engageVolume or 4
  cfg.shiftVolume = jbeamData.shiftVolume or 2
  cfg.clunkPitch = jbeamData.clunkPitch or 1.0
  -- v11f : sons propres a la RW1 (Outils/clac_synth.py) ; les evenements du jeu etaient couverts par le moteur au ralenti
  cfg.engageEvent = jbeamData.engageEvent or "file:>art>sound>rw1>rw1_clac_engage.wav"
  cfg.shiftEvent = jbeamData.shiftEvent or "file:>art>sound>rw1>rw1_clac_shift.wav"
  cfg.clickEvent = jbeamData.clickEvent or "file:>art>sound>rw1>rw1_clic.wav"
  cfg.clickVolume = jbeamData.clickVolume or 0.6
  cfg.clickPitch = jbeamData.clickPitch or 1.0
  cfg.debug = jbeamData.debug ~= false
  cfg.pushForce = jbeamData.pushForce or 3000                  -- N au pic (impulsion ~0,1 m/s sur 1110 kg)
  cfg.rollTorque = jbeamData.rollTorque or 700                 -- N.m au pic
  cfg.rollArm = jbeamData.rollArm or 0.26                      -- m entre les 2 noeuds
  pulseTime = jbeamData.pulseTime or 0.05                      -- s
  nodeL = cidOf(jbeamData.nodeLeft or "tra1l")
  nodeR = cidOf(jbeamData.nodeRight or "tra1r")
  nodeClick = cidOf(jbeamData.clickNode or "drv2l") or nodeR
  if not (gearbox and nodeL and nodeR) then
    log("W", "rw1_shiftClunk", "boite ou noeuds introuvables : clac desactive")
    gearbox = nil
    return
  end
  reset()
  log("I", "rw1_shiftClunk", "clac de boite actif (noeuds " .. tostring(nodeL) .. "/" .. tostring(nodeR) .. ")")
end

M.init = init
M.reset = reset
M.updateGFX = updateGFX
M.update = update

return M
