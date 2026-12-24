-- RW1 : les deux modes de mise en condition (Raceware). Une seule touche (T) : a l'arret = GARAGE, en roulant = FORMATION.
--   GARAGE WARM-UP : limiteur PIT, crics, point mort, chargeur de stand branche, moteur demarre, ralenti qui monte doucement avec la temperature
--     d'huile. Fini quand huile et eau sont chaudes et les deux batteries chargees. Le V10 se coupe alors, la voiture reste en l'air jusqu'au
--     second appui, puis part des stands en electrique ; le V10 repart tout seul quelques metres plus loin (rw1_startSequence.lua).
--   FORMATION LAP (tour de mise en grille) : repartition de frein deplacee vers l'essieu dont les disques sont les plus froids, freinage par les
--     disques seuls tant qu'ils sont froids, batterie rechargee par le MGU-K pendant que le V10 tire, aucune poussee electrique.
--     Fini quand les disques et la batterie sont prets, ou des que le pilote reste a fond (depart). Les reglages du pilote reviennent tout seuls.
-- Aucun dosage ici : rw1_artiglio.lua garde la main sur les freins et la recuperation (setAuto).
-- Le jeu n'a pas de temperature de pneu lisible par ce controleur : seuls les disques sont suivis.
local M = {}
M.type = "auxiliary"
M.defaultOrder = 1013

local min, max, abs = math.min, math.max, math.abs
local cfg, C = {}, {}
local mode, ready, ownPit, lowering, flat, asked, warmed, tries, jacked = nil, false, false, 0, 0, 0, false, 0, false
M.event = nil                                           -- {titre, texte} lu par le volant

local function say(a, b) M.event = {a, b} end
local function speed() return abs(electrics.values.airspeed or 0) end

local function discs()
  local f, r = 0, 0
  for _, wd in pairs(wheels.wheels) do
    local t = wd.brakeSurfaceTemperature or 0
    if wd.name == "FL" or wd.name == "FR" then f = f + t / 2 else r = r + t / 2 end
  end
  return f, r
end

-- hybride present et charge : la voiture peut partir en electrique
local function electricExit()
  return ready and C.start and C.start.standby and C.art and C.art.getState().fitted and (electrics.values.rw1_hv_ready or 0) > 0
end

local function stop(quiet)
  if mode == "garage" then
    if C.warm then C.warm.setManual(false, true) end
    if C.power then C.power.setCharger(false) end
    if C.jacks and (electrics.values.rw1_airjack or 0) > 0 then C.jacks.setPlugged(false) end
    local go = electricExit()                            -- le limiteur reste mis : il autorise la conduite electrique
    if ownPit and not go then lowering = 0.5 end                    -- le limiteur ne se coupe qu'une fois l'air debranche
    if not quiet then if go then say("ELECTRIC DRIVE", "THROTTLE TO LEAVE") else say("GARAGE WARM-UP", "OFF") end end
  elseif mode == "formation" then
    if C.art then C.art.setAuto() end
    if not quiet then say("FORMATION LAP", "OFF") end
  end
  mode, ready = nil, false
end

local function garage()
  if speed() > 0.5 then say("GARAGE WARM-UP", "STOP THE CAR") return end
  if mode then stop(true) end
  mode, ready, asked, warmed, lowering, tries, jacked = "garage", false, 0, false, 0, 0, false
  ownPit = (electrics.values.rw1_pit or 0) < 1
  if C.pit then C.pit.set(true) end
  if C.jacks then C.jacks.setPlugged(true) end
  if C.power then C.power.setCharger(true) end
  say("GARAGE WARM-UP", "ON")
end

local function formation()
  if not C.art or not C.art.getState().fitted then say("FORMATION LAP", "NO HYBRID") return end
  if mode then stop(true) end
  mode, ready, flat = "formation", false, 0
  say("FORMATION LAP", "ON")
end

local function updateGarage(dt)
  local e = electrics.values
  if speed() > 2 then stop(true) say("GARAGE WARM-UP", "CANCELLED") return end
  -- crics baisses a la main (touche K) : le mode s'arrete avec eux
  if (e.rw1_airjack or 0) > 0 then jacked = true elseif jacked then stop() return end
  if C.power and speed() < 0.5 and e.rw1_charger == 0 then C.power.setCharger(true) end
  if (e.rpm or 0) < 300 then
    asked = asked - dt
    if asked <= 0 and (e.rw1_lv_soc or 1) > 0.12 and not warmed and tries < 2 then asked, tries = 30, tries + 1 electrics.setIgnitionLevel(3) end      -- deux essais, pas plus : le pilote peut couper le moteur
  elseif not warmed and C.warm and (e.rpm or 0) > 900 then
    local s = C.warm.getState()
    if s.hot then
      warmed = true
      C.warm.setManual(false, true)
    elseif not s.on then
      C.warm.setManual(true, true)
    end
  end
  local p = C.power and C.power.getState()
  local charged = not p or (p.lvSoc > 0.9 and (not C.art or not C.art.getState().fitted or (e.rw1_soc or 0) >= p.chargeTo - 0.005))
  if warmed and charged and not ready then
    ready = true
    if electricExit() then C.start.standby() end
    say("CAR READY", "PRESS AGAIN TO DROP")
  end
end

local function updateFormation(dt)
  local e = electrics.values
  local f, r = discs()
  local hot = min(f, r) >= cfg.discTarget
  local full = (e.rw1_soc or 0) >= cfg.chargeTo - 0.005
  local offset = 0
  if not hot then offset = min(max((r - f) / 100 * 0.04, -cfg.maxShift), cfg.maxShift) end      -- avant plus froid : plus de frein avant
  C.art.setAuto({offset = offset, discs = not hot, charge = full and 0 or cfg.chargePower, noDeploy = true, chargeTo = cfg.chargeTo})
  flat = (e.throttle or 0) > 0.98 and speed() > 25 and flat + dt or 0
  if flat > 2.5 then stop(true) say("FORMATION LAP", "OFF: RACE")
  elseif hot and full then stop(true) say("BRAKES + BATTERY", "READY") end
end

local function updateGFX(dt)
  if lowering > 0 then
    lowering = lowering - dt
    if lowering <= 0 and ownPit and C.pit then C.pit.set(false) end
  end
  if mode == "garage" then updateGarage(dt) elseif mode == "formation" then updateFormation(dt) end
  electrics.values.rw1_garage = mode == "garage" and 1 or 0
  electrics.values.rw1_formation = mode == "formation" and 1 or 0
end

local function toggle()
  if mode then stop() elseif speed() > 0.5 then formation() else garage() end
end
local function toggleGarage() if mode == "garage" then stop() else garage() end end
local function toggleFormation() if mode == "formation" then stop() else formation() end end

local function getState()
  local f, r = discs()
  return {mode = mode, ready = ready, discF = f, discR = r, discTarget = cfg.discTarget, chargeTo = cfg.chargeTo}
end

local function reset()
  if C.art and C.art.setAuto then C.art.setAuto() end
  mode, ready, ownPit, lowering, flat = nil, false, false, 0, 0
  electrics.values.rw1_garage, electrics.values.rw1_formation = 0, 0
end

local function init(jbeamData)
  cfg.discTarget = jbeamData.discTarget or 350          -- degC, disques carbone
  cfg.maxShift = jbeamData.maxShift or 0.08             -- deplacement maxi de la repartition
  cfg.chargePower = jbeamData.chargePower or 60000      -- W pris aux roues avant pendant que le V10 tire
  cfg.chargeTo = jbeamData.chargeTo or 0.9
end

local function initSecondStage()
  local c = controller.getController
  C = {art = c("rw1_artiglio"), pit = c("rw1_pit"), jacks = c("rw1_airJacks"), warm = c("rw1_engineWarmup"), power = c("rw1_power"), start = c("rw1_startSequence")}
  reset()
end

M.init, M.initSecondStage, M.reset, M.updateGFX = init, initSecondStage, reset, updateGFX
M.toggle, M.toggleGarage, M.toggleFormation, M.getState = toggle, toggleGarage, toggleFormation, getState
return M
