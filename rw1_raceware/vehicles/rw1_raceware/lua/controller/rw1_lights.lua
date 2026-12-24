-- RW1 : logique des feux et de l'essuie-glace (Raceware). LMH 8.3.1, 8.3.2, 14.29, 14.33 ; WEC 6.4.1.
-- Arriere : position des que le contact est mis ; stop ; stop clignotant si la voiture ralentit de plus de 0,4 g sans frein ; clignotants a remplissage comme a l'avant ;
--           pluie a 4 Hz (fort le jour, reduit phares allumes) ; recul blanc.
-- Full Course Yellow : clignotants a 4 Hz des deux cotes, en opposition avec le feu de pluie ; drapeau jaune dans l'habitacle, vert 4 s a la relance.
-- Voyants exterieurs de securite, alimentes 15 min apres la coupure : vert = haute tension saine, rouge clignotant = defaut hybride, bleu = choc de plus de 15 g (seuil choisi).
-- Appel de phares : 2 s et 4 eclats au plus. Batterie coupee : tout s'eteint, sauf les voyants de securite ; l'essuie-glace s'arrete ou il est.
-- Valeurs publiees : rw1_l_* (0 a 1), rw1_wipe (-1 a 1, 0 = repos). Pieces : rw1_lights.jbeam, ecrit par Outils/feux_model.py.
local M = {}
M.type = "auxiliary"
M.defaultOrder = 1024

local min, max, abs, floor = math.min, math.max, math.abs, math.floor
local G = 9.81
local N, SWEEP = 6, 0.24
local WIPE = {{1.0, 3.5}, {1.5, 0}, {0.95, 0}}      -- INT, 1, 2 : duree d'un aller-retour, pause (s)
local clock, faults
local fill = {L = 0, R = 0}
local decel, lastSpeed, flashLeft = 0, 0, 0
local powered, savedLights = true, nil
local autoLit = false
local offTime, shock, hits = 0, false, 0
local green, wasYellow = 0, false
local wiper = {phase = 0, pause = 0, moving = false, mode = 0}
local flash = {on = false, time = 0, count = 0, window = 0, orig = nil}

-- phares toujours allumes : la nuit se lit sur l'horloge du jeu (rw1_env_night, envoye par ge toutes les 10 s) ; inconnu = jour
local nightTimer = 0
local function night() return (electrics.values.rw1_env_night or 0) > 0 end
local function askNight(dt)
  nightTimer = nightTimer - dt
  if nightTimer > 0 then return end
  nightTimer = 10
  obj:queueGameEngineLua(string.format("local s = core_environment and core_environment.getLightState and core_environment.getLightState() local o = be:getObjectByID(%d) if s and o then o:queueLuaCommand('electrics.values.rw1_env_night = ' .. (s.isNight and 1 or 0)) end", obj:getId()))
end

local function on(v) return v == true or (type(v) == "number" and v > 0) end

local function signals(e, dt, live)
  local fcy = live and on(e.rw1_fcy)
  local quick = clock % 0.25 < 0.125 and 1 or 0
  e.rw1_l_fcy = fcy and quick or 0
  for s, input in pairs({L = "signal_left_input", R = "signal_right_input"}) do
    local hazard = on(e.hazard_enabled)
    local asked = live and (hazard or on(e[input]))
    local pulse = asked and (on(e["signal_" .. s]) or on(e.hazard))
    fill[s] = pulse and fill[s] + dt or 0
    local lit = pulse and min(N, floor(fill[s] / SWEEP * N) + 1) or 0
    local rest = e.rw1_l_tail > 0 and not asked and 0.4 or 0
    for i = 1, N do e["rw1_l_sig_" .. s .. i] = fcy and quick or (i <= lit and 1 or rest) end
    e["rw1_l_turn_" .. s] = fcy and quick or (pulse and 1 or 0)
  end
  -- pluie : bouton RAIN, ou FCY en opposition avec les clignotants
  local bright = (e.lights_state or 0) > 0 and night() and 0.4 or 1
  local rain = live and (fcy or on(e.fog))
  e.rw1_l_rain = rain and quick == 0 and bright or 0
  return fcy
end

local function stop(e, dt, live)
  local v = e.wheelspeed or 0
  local a = dt > 0 and (lastSpeed - v) / dt or 0
  lastSpeed = v
  decel = decel + (a - decel) * min(dt / 0.15, 1)
  local braking = (e.brake or 0) > 0.01 or on(e.brakelights)
  if braking or not live then
    flashLeft = 0
  elseif decel > 0.4 * G and v > 5 then
    flashLeft = max(flashLeft, 2)
  end
  flashLeft = max(flashLeft - dt, 0)
  local lit = live and (braking or (flashLeft > 0 and flashLeft % 0.5 > 0.25))
  e.rw1_l_stop = lit and 1 or (e.rw1_l_tail > 0 and 0.4 or 0)
end

local function safety(e, dt, live)
  local s = sensors
  local hit = s and clock > 1 and (s.gx or 0) ^ 2 + (s.gy or 0) ^ 2 + (s.gz or 0) ^ 2 > (15 * G) ^ 2
  hits = hit and hits + 1 or 0                  -- 2 images de suite : une secousse isolee du capteur ne compte pas
  if hits > 1 then shock = true end
  offTime = live and 0 or offTime + dt
  local fed = offTime < 900
  local bad = false
  if faults then for _, f in ipairs(faults.getList()) do bad = bad or f.system == "HYBRID" end end
  e.rw1_l_safe_green = fed and not bad and 1 or 0
  e.rw1_l_safe_red = fed and bad and clock % 0.5 < 0.25 and 1 or 0
  e.rw1_l_safe_blue = fed and shock and 1 or 0
end

local function wipe(e, dt, live)
  local mode = live and floor(e.rw1_wiper or 0) or 0
  if live then
    if mode ~= wiper.mode then wiper.mode, wiper.pause = mode, 0 end
    if mode > 0 and not wiper.moving then
      wiper.pause = wiper.pause - dt
      if wiper.pause <= 0 then wiper.moving = true end
    end
    if wiper.moving then
      local q = WIPE[mode > 0 and mode or 1]
      wiper.phase = wiper.phase + dt / q[1]
      if wiper.phase >= 1 then
        wiper.phase = mode > 0 and q[2] == 0 and wiper.phase - 1 or 0          -- arret : le balai finit son aller-retour et revient au repos
        wiper.moving, wiper.pause = mode > 0 and q[2] == 0, q[2]
      end
    end
  end
  e.rw1_wipe = math.sin(wiper.phase * 2 * math.pi)
end

-- appel de phares : 2 s et 4 eclats au plus (WEC 6.4.1)
local function setFlash(state)
  if state then
    if flash.on or not powered then return end
    if flash.window <= 0 then flash.window, flash.count = 2, 0 end
    if flash.count >= 4 then return end
    flash.count, flash.time, flash.on, flash.base = flash.count + 1, 0, true, electrics.values.lights_state or 0
    flash.orig(true)
  elseif flash.on then
    flash.on = false
    flash.orig(false)
  end
end

local function updateGFX(dt)
  local e = electrics.values
  clock = clock + dt
  askNight(dt)
  local live = e.rw1_sw_battery == nil or e.rw1_sw_battery > 0
  local wasFlashing = flash.on
  if flash.on then
    flash.time = flash.time + dt
    if flash.time > 2 or not live then setFlash(false) end
  end
  flash.window = max(flash.window - dt, 0)
  if live ~= powered then                         -- les phares du jeu suivent la batterie
    powered = live
    if not live then
      savedLights = wasFlashing and flash.base or e.lights_state or 0
      if savedLights > 0 then electrics.setLightsState(0) end
    elseif savedLights and savedLights > 0 then
      electrics.setLightsState(savedLights)
    end
  end
  e.rw1_l_tail = live and (on(e.rw1_fl_drl) or on(e.lights_state)) and 1 or 0
  local fcy = signals(e, dt, live)
  stop(e, dt, live)
  e.rw1_l_rev_lamp = live and on(e.reverse) and 1 or 0
  e.rw1_l_cabin = live and on(e.lights_state) and 1 or 0          -- lumiere bleue d'habitacle, avec les phares
  -- course : phares toujours allumes des que le V10 tourne (une seule fois par depart ; N les commande ensuite)
  if live and not autoLit and (e.rpm or 0) > 900 then
    autoLit = true
    if not on(e.lights_state) then electrics.setLightsState(1) end
  end
  e.rw1_l_rev = live and on(e.reverse) and 1 or (e.rw1_l_tail > 0 and 0.4 or 0)
  safety(e, dt, live)
  wipe(e, dt, live)
  if fcy then wasYellow = true elseif wasYellow then wasYellow, green = false, 4 end
  green = max(green - dt, 0)
  e.rw1_l_flag = live and (fcy and (clock % 0.6 < 0.4 and 1 or 0) or (green > 0 and 0.4 or 0)) or 0
end

local function reset()
  clock, decel, lastSpeed, flashLeft = 0, 0, 0, 0
  powered, savedLights, offTime, shock, hits, green, wasYellow = true, nil, 0, false, 0, 0, false
  fill.L, fill.R = 0, 0
  wiper = {phase = 0, pause = 0, moving = false, mode = 0}
  flash.on, flash.time, flash.count, flash.window = false, 0, 0, 0
  autoLit = false
end

local function init(jbeamData)
  N = jbeamData.segments or N
  reset()
end

local function initSecondStage() faults = controller.getController("rw1_faults") end

local function initLastStage()
  if not flash.orig and electrics.light_flash_highbeams then
    flash.orig = electrics.light_flash_highbeams
    electrics.light_flash_highbeams = setFlash
  end
end

M.init, M.initSecondStage, M.initLastStage, M.reset, M.updateGFX = init, initSecondStage, initLastStage, reset, updateGFX
return M
