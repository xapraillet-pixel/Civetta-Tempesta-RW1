-- RW1 : voix du V10 en marche (Raceware). Le son moteur et l'echappement
-- suivent le regime et la charge du moteur BeamNG. Les cartes ECU changent
-- ces grandeurs par le couple et le limiteur, pas par un filtre sonore ajoute.
-- Les valeurs de base sont celles de rw1_engine.jbeam.
local M = {}
M.type = "auxiliary"
M.defaultOrder = 1020

local abs = math.abs
local LIFT_DB = {3.1, 1.5, 0, -1, -2}  -- ecarts au lacher, mesures/calculs des tubes RW1

local engine, ecu
local layers = {}
local chop, chopTime = false, 0   -- v62 : rupteur entendu (12 a 20 fois par seconde) alors que le couple, lui, ne fait que baisser
local ready = false   -- drapeau plutot que changer M.updateGFX : le jeu garde la fonction vue au chargement

local function changed(a, b) return abs((a or 0) - b) > 0.001 end

local function limiterSound(dt)
  local limit = engine.revLimiterRPM
  if not (limit and engine.setExhaustGainMufflingOffsetRevLimiter) then return end
  local on = (engine.outputAV1 or 0) * 9.5492966 > limit + 3 and (electrics.values.throttle or 0) > 0.5
  if not on then
    if chop then chop = false engine:setExhaustGainMufflingOffsetRevLimiter(0, 0) end
    chopTime = 0
    return
  end
  chopTime = chopTime - (dt or 0)
  if chopTime <= 0 then
    chop, chopTime = not chop, 0.025 + 0.015 * math.random()
    engine:setExhaustGainMufflingOffsetRevLimiter(chop and 0.15 or 0, chop and -9 or 0)
  end
end

local function updateGFX(dt)
  if not ready or M.paused then return end   -- paused : banc d'essai (Outils/banc_son)
  limiterSound(dt)
  local level = ecu.getState().engineBrake
  local lift = 10 ^ ((LIFT_DB[level] or 0) / 20)
  -- Le frein moteur modifie uniquement le niveau en deceleration, pas la voix
  -- de l'echappement ni les coefficients de crepitement.
  for _, l in ipairs(layers) do
    local wanted = l.offLoadGain * lift
    if changed(l.config.params.offLoadGain, wanted) then
      engine:setEngineSoundParameter(l.id, "offLoadGain", wanted, l.name)
    end
  end
end

local function initSounds()
  layers = {}
  ready = false
  chop, chopTime = false, 0
  local sc = engine and engine.soundConfiguration
  if not (ecu and ecu.getState and sc) then return end
  for name, id in pairs({engine = engine.engineSoundID, exhaust = engine.engineSoundIDExhaust}) do
    local c = sc[name]
    if c and c.params and c.params.offLoadGain then
      table.insert(layers, {name = name, id = id, config = c, offLoadGain = c.params.offLoadGain})
    end
  end
  ready = true
end

local function init(jbeamData)
  engine = powertrain.getDevice(jbeamData.engineName or "mainEngine")
  ready = false
end

local function initSecondStage()
  ecu = controller.getController("rw1_ecu")
end

M.init = init
M.initSecondStage = initSecondStage
M.initSounds = initSounds
M.updateGFX = updateGFX

return M
