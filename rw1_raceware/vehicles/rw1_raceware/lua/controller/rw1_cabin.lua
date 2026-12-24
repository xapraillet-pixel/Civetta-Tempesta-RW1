-- RW1 : habitacle (Raceware). Pedales, bouches d'air du pilote, bruit du ventilateur (bouton FAN de la console), voyants hybrides de la planche.
-- Le debit d'air et la temperature de l'habitacle ne sont PAS simules : les bouches bougent et le ventilateur s'entend, rien de plus.
-- Valeurs publiees : rw1_p_brake, rw1_p_throttle (0 a 1) ; rw1_v_aimL/R (-1 a 1), rw1_v_flapL/R (degres) ; rw1_hvlamp_green, rw1_hvlamp_red (LMH 14.29).
-- Pieces : rw1_cabin.jbeam, ecrit par Outils/cabine_model.py ; animees par rw1_wheel.lua.
local M = {}
M.type = "auxiliary"
M.defaultOrder = 1022

local min, max = math.min, math.max
local OPEN = {80, 40, 0}                        -- angle du volet : ouvert, a moitie, ferme
local AIM = {0, 1, -1}                          -- droit, vers le haut, vers le bas
local OPEN_TEXT, AIM_TEXT = {"OPEN", "HALF OPEN", "CLOSED"}, {"STRAIGHT", "UP", "DOWN"}
local NAME = {L = "LEFT AIR VENT", R = "RIGHT AIR VENT"}
local vent = {L = {flow = 1, aim = 1}, R = {flow = 1, aim = 1}}
local faults, clickNode
local fan = {speed = 0, playing = false}
local clock = 0

local function click()
  if clickNode then obj:playSFXOnceCT("file:>art>sound>rw1>rw1_clic.wav", clickNode, 0.3, 0.8, 0, 0) end
end

local function flow(s)
  vent[s].flow = vent[s].flow % 3 + 1
  click()
  guihooks.message(NAME[s] .. ": " .. OPEN_TEXT[vent[s].flow], 2, "rw1_cabin")
end

local function aim(s)
  vent[s].aim = vent[s].aim % 3 + 1
  click()
  guihooks.message(NAME[s] .. ": " .. AIM_TEXT[vent[s].aim], 2, "rw1_cabin")
end

local function updateFan(dt)
  if not fan.id then return end
  local target = (electrics.values.rw1_fan or 0) / 3
  fan.speed = target > fan.speed and min(fan.speed + dt * 0.8, target) or max(fan.speed - dt * 0.5, target)
  if fan.speed > 0 and not fan.playing then
    obj:cutSFX(fan.id) obj:playSFX(fan.id) fan.playing = true
  elseif fan.speed <= 0 and fan.playing then
    obj:stopSFX(fan.id) fan.playing = false
  end
  if fan.playing then obj:setVolumePitch(fan.id, 0.10 * fan.speed, 0.55 + 0.45 * fan.speed) end
end

local function updateGFX(dt)
  local e = electrics.values
  clock = clock + dt
  e.rw1_p_brake = min(max(e.brake or 0, 0), 1)
  e.rw1_p_throttle = min(max(e.throttle or 0, 0), 1)
  for s, q in pairs(vent) do
    e["rw1_v_aim" .. s] = AIM[q.aim]
    e["rw1_v_flap" .. s] = AIM[q.aim] * 14 + OPEN[q.flow]      -- le volet est dans la bouche : il suit son orientation
  end
  updateFan(dt)
  -- vert : circuit haute tension sain ; rouge clignotant : defaut. Alimentes par la 12 V.
  local power = (e.rw1_sw_battery or 0) > 0
  local bad = false
  if faults then for _, f in ipairs(faults.getList()) do bad = bad or f.system == "HYBRID" end end
  e.rw1_hvlamp_green = power and not bad and 1 or 0
  e.rw1_hvlamp_red = power and bad and clock % 0.5 < 0.25 and 1 or 0
end

local function reset()
  vent = {L = {flow = 1, aim = 1}, R = {flow = 1, aim = 1}}
end

local function initSecondStage()
  faults = controller.getController("rw1_faults")
  for _, n in pairs(v.data.nodes) do if n.name == "bhL" then clickNode = n.cid end end
end

local function initSounds()
  if not clickNode then for _, n in pairs(v.data.nodes) do if n.name == "bhL" then clickNode = n.cid end end end
  if clickNode then fan.id = obj:createSFXSource2("art/sound/rw1/rw1_ventilateur.wav", "AudioDefaultLoop3D", "", clickNode, 0) end
end

local function resetSounds()
  if fan.playing then obj:stopSFX(fan.id) end
  fan.speed, fan.playing = 0, false
end

M.init, M.initSecondStage, M.reset, M.updateGFX = nop, initSecondStage, reset, updateGFX
M.initSounds, M.resetSounds = initSounds, resetSounds
M.flow, M.aim = flow, aim
return M
