-- RW1 : mise en temperature d'un moteur d'endurance (Raceware)
-- Un moteur de course tient des heures a chaud, mais il deteste etre pousse a froid : jeux de fonctionnement
-- non etablis, huile epaisse, coussinets de bielle qui souffrent.
-- Ce controleur :
--   1. CHAUFFE AU RALENTI : tant que l'huile est froide, le ralenti est releve (warmIdleRPM), puis il redescend
--      progressivement vers le ralenti normal entre coldOilTemp et warmOilTemp.
--      Methode officielle : champ idleAVOverwrite du moteur (comme hydraulicsCombustionEngineControl.lua).
--   2. FRAGILITE A FROID : au-dessus de coldRPM avec l'huile sous coldOilTemp, une usure s'accumule
--      (plus vite si l'huile est tres froide et le regime tres haut). Elle ne se resorbe pas.
--      - knockLimit : coussinets de bielle abimes (cliquetis officiel du jeu, message dans l'interface) ;
--      - seizeLimit : moteur serre (lockUp officiel).
-- Si le jeu demarre les moteurs prechauffes (option "start thermals pre-heated"), l'huile part a
-- thermostat - 10 = 80 degC : la voiture sort "prechauffee au stand" et rien de tout ca ne se declenche.
--   3. MODE DE CHAUFFE (WARM-UP, page ENGINE du volant ou touche) : tient warmIdleRPM jusqu'a ce que l'huile ET l'eau soient a
--      temperature, puis se coupe tout seul. Coupe aussi des qu'on roule. Utile meme moteur sorti prechauffe du stand.
-- Reglages : bloc "rw1_engineWarmup" de rw1_engine.jbeam.
local M = {}
M.type = "auxiliary"

local rpmToAV = 0.104719755

local engine
local cfg = {}
local wear = 0
local knocked = false
local warned = false
local logTimer = 0
local gentle = false            -- chauffe douce du GARAGE WARM-UP : part du ralenti a froid (2500) et monte avec la temperature d'huile
local manual = false            -- mode de chauffe demande au volant (WARM-UP)

local function say(txt) guihooks.message(txt, 5, "rw1_warmup") end

local function oilTemp()
  local th = engine.thermals
  if th and th.oilTemperature and th.oilTemperature > 0 then return th.oilTemperature end
  return electrics.values.oiltemp or 90
end

local function updateGFX(dt)
  if not engine or engine.isBroken then return end
  local oil = oilTemp()
  local rpm = electrics.values.rpm or 0

  -- 1. ralenti de chauffe
  local k = clamp((cfg.warmOilTemp - oil) / (cfg.warmOilTemp - cfg.coldOilTemp), 0, 1)
  if manual then
    if oil >= cfg.warmOilTemp and (electrics.values.watertemp or 90) >= cfg.warmWaterTemp then
      manual = false
      if not gentle then say("WARM-UP COMPLETE: engine at temperature") end
    elseif math.abs(electrics.values.airspeed or 0) > 3 then
      manual = false
      say("WARM-UP CANCELLED: car is moving")
    elseif rpm < 300 then
      manual = false
    else
      k = 1
    end
  end
  electrics.values.rw1_warmup = manual and 1 or 0
  if manual and gentle and rpm > 300 and not engine.isDisabled then
    engine.idleAVOverwrite = (cfg.gentleLow + (cfg.gentleHigh - cfg.gentleLow) * clamp((oil - 30) / 40, 0, 1)) * rpmToAV
  elseif k > 0 and not engine.isDisabled and rpm > 300 then   -- seulement moteur tournant (pas au demarreur)
    engine.idleAVOverwrite = (cfg.baseIdle + (cfg.warmIdleRPM - cfg.baseIdle) * k) * rpmToAV
  else
    engine.idleAVOverwrite = 0
  end

  -- 2. usure a froid
  if oil < cfg.coldOilTemp and rpm > cfg.coldRPM then
    local over = (rpm - cfg.coldRPM) / 1000          -- par tranche de 1000 tr/min au-dessus du seuil
    local cold = (cfg.coldOilTemp - oil) / 20        -- par tranche de 20 degC sous le seuil
    wear = wear + dt * over * cold * cfg.wearRate
    if not warned and wear > 0.5 then
      warned = true
      say(string.format("COLD ENGINE: keep below %d rpm until oil reaches %d C", cfg.coldRPM, cfg.coldOilTemp))
    end
    if not knocked and wear >= cfg.knockLimit then
      knocked = true
      if engine.thermals then engine.thermals.connectingRodBearingsDamaged = true end
      damageTracker.setDamage("engine", "rodBearingsDamaged", true, true)
      guihooks.message("ENGINE DAMAGE: rod bearings, revved cold (oil " .. math.floor(oil) .. " C)", 6, "rw1_warmup")
      log("W", "rw1_engineWarmup", "coussinets abimes, usure " .. string.format("%.1f", wear))
    end
    if wear >= cfg.seizeLimit then
      guihooks.message("ENGINE SEIZED: revved cold", 6, "rw1_warmup")
      log("W", "rw1_engineWarmup", "moteur serre, usure " .. string.format("%.1f", wear))
      engine.idleAVOverwrite = 0
      engine:lockUp()
    end
  end

  electrics.values.rw1_coldWear = wear
  if cfg.debug then
    logTimer = logTimer + dt
    if logTimer > 2 then
      logTimer = 0
      log("I", "rw1_engineWarmup", string.format("huile %.1f C  regime %d  ralenti force %d  usure %.1f", oil, rpm, engine.idleAVOverwrite / rpmToAV, wear))
    end
  end
end

local function setManual(state, soft)
  gentle = soft or false
  if soft then manual = state return end
  if not state then
    if manual then say("WARM-UP OFF") end
    manual = false
  elseif (electrics.values.rpm or 0) < 300 then
    say("WARM-UP: start the engine first")
  elseif math.abs(electrics.values.airspeed or 0) > 3 then
    say("WARM-UP: stop the car first")
  elseif oilTemp() >= cfg.warmOilTemp and (electrics.values.watertemp or 90) >= cfg.warmWaterTemp then
    say(string.format("WARM-UP: engine already at temperature (oil %d C)", oilTemp()))
  else
    manual = true
    say(string.format("WARM-UP ON: %d rpm until oil reaches %d C", cfg.warmIdleRPM, cfg.warmOilTemp))
  end
end

local function toggle() setManual(not manual) end
local function getState() return {on = manual, oil = oilTemp(), target = cfg.warmOilTemp, cold = cfg.coldOilTemp, hot = oilTemp() >= cfg.warmOilTemp and (electrics.values.watertemp or 90) >= cfg.warmWaterTemp} end

local function reset()
  wear, knocked, logTimer, manual, warned = 0, false, 0, false, false
  if engine then engine.idleAVOverwrite = 0 end
end

local function init(jbeamData)
  engine = powertrain.getDevice(jbeamData.engineName or "mainEngine")
  if not engine then
    log("E", "rw1_engineWarmup", "moteur introuvable")
    M.updateGFX = nop
    return
  end
  cfg.baseIdle = engine.idleRPM or 1270
  cfg.warmIdleRPM = jbeamData.warmIdleRPM or 2500
  cfg.coldOilTemp = jbeamData.coldOilTemp or 60
  cfg.warmOilTemp = jbeamData.warmOilTemp or 85
  cfg.warmWaterTemp = jbeamData.warmWaterTemp or 70
  cfg.gentleLow, cfg.gentleHigh = jbeamData.gentleLowRPM or 2500, jbeamData.gentleHighRPM or 3200
  cfg.coldRPM = jbeamData.coldRPM or 6000
  cfg.wearRate = jbeamData.wearRate or 1
  cfg.knockLimit = jbeamData.knockLimit or 30
  cfg.seizeLimit = jbeamData.seizeLimit or 90
  cfg.debug = jbeamData.debug or false
  reset()
  log("I", "rw1_engineWarmup", "chauffe moteur active (ralenti " .. cfg.baseIdle .. " -> " .. cfg.warmIdleRPM .. " a froid)")
end

M.init = init
M.reset = reset
M.updateGFX = updateGFX
M.setManual = setManual
M.toggle = toggle
M.getState = getState
return M
