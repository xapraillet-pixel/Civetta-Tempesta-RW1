-- RW1 : retour au stand en electrique (Raceware), derniere solution quand le V10 est hors service. V10 coupe, embrayage ouvert, le MGU-K avant tire seul.
-- Reglement LMH art. 5.3.2 : poussee avant permise sous 120 km/h si la voiture y reste jusqu'aux stands. Vitesse maxi reglee ici : 50 a 110 km/h.
-- Panne critique (moteur casse, pression d'huile, fuite, panne d'essence, boite...) : l'ecran bipe et propose le mode electrique. OK = accepter, SCR = ignorer.
-- Rien ne se coupe sans le pilote (reglage ASK). Une alerte ignoree ne revient pas tant que la panne n'a pas disparu ; une autre panne repose la question.
-- Reglage (page SETUP du volant, ELECTRIC MODE) : OFF, ASK, AUTO (part seul si le V10 est mort, demande pour le reste). Alt+E le lance ou l'arrete a la main.
-- La poussee est dosee par rw1_artiglio.lua. Reglement 2027 : art. 5.3.2 (120 km/h) et 5.16 (anti-calage), relus le 24/12/2026.
local M = {}
M.type = "auxiliary"
M.defaultOrder = 1008                                     -- avant rw1_startSequence et apres rw1_artiglio

local max, abs = math.max, math.abs
local DEAD = {"engineLockedUp", "engineHydrolocked", "blockMelted", "catastrophicOverrevDamage", "catastrophicOverTorqueDamage", "cylinderWallsMelted"}
local engine, C = nil, {}
local mode, active, wait, speed = 1, false, 0, 80          -- mode : 0 OFF, 1 ASK, 2 AUTO
local ask                                                -- question affichee : {id, text, age}
local seen, dismissed, ran = {}, {}, false
local RESUME = 3                                         -- s : panne disparue, la question se retire
local dist, used, lastSoc, rangeKm, told = 0, 0, nil, nil, false

local function flag(n) return (electrics.values[n] or 0) > 0 end
local function say(t, d) guihooks.message(t, d or 4, "rw1_limp") end

local function dead()
  if engine.isDisabled or engine.isBroken or flag("rw1_rod_broken") then return true end
  for _, n in ipairs(DEAD) do
    local d = damageTracker.getDamage("engine", n)
    if d == true or type(d) == "number" and d > 0 then return true end
  end
  return false
end

local function can()
  return C.start ~= nil and C.start.standby ~= nil and C.art ~= nil and C.art.getState().fitted and flag("rw1_hv_ready")
end

local function stop(quiet)
  if not active then return end
  active = false
  electrics.values.rw1_limp = 0
  if not quiet then say("ELECTRIC MODE: OFF") end
end

-- pannes pour lesquelles le V10 ne doit plus (ou ne peut plus) ramener la voiture
local SYSTEM = {ENGINE = true, GEARBOX = true, FUEL = true}
local SKIP = {waterpump = true, shaftFL = true, shaftFR = true}      -- pompe a eau : un bouton suffit ; arbres AV : c'est la chaine electrique
local function critical()
  local e, r = electrics.values, {}
  if C.faults then
    for _, f in ipairs(C.faults.getList()) do
      if f.level >= 3 and SYSTEM[f.system] and not SKIP[f.id] then r[#r + 1] = f end
    end
  end
  local tank = C.tank
  if tank and (tank.remainingVolume or 1) < 0.05 then r[#r + 1] = {id = "nofuel", text = "OUT OF FUEL"} end
  if (e.watertemp or 0) > 125 then r[#r + 1] = {id = "overheat", text = "ENGINE OVERHEATING"} end
  if (e.oiltemp or 0) > 155 then r[#r + 1] = {id = "oilhot", text = "OIL OVERHEATING"} end
  if #r == 0 and dead() then r[1] = {id = "dead", text = "ENGINE FAILURE"} end
  return r
end

local function start()
  if active then return true end
  if not can() then say("ELECTRIC MODE: hybrid not available", 5) return false end
  active, dist, used, lastSoc, rangeKm = true, 0, 0, nil, nil
  ask = nil
  for _, f in ipairs(critical()) do dismissed[f.id] = true end      -- V rend la main au V10 : ne pas reposer la meme question
  electrics.values.rw1_limp = 1
  C.start.standby()                                       -- contact et essence coupes, batterie et pompe a eau en marche
  say(string.format("ELECTRIC MODE: V10 off, return to the pits, %d km/h max", speed), 8)
  return true
end

-- la question se pose apres 1 s de panne continue ; elle reste a l'ecran jusqu'a la reponse
local function watch(dt)
  local e = electrics.values
  ran = ran or (e.rpm or 0) > 900
  if mode == 0 or active or not ran or flag("rw1_electric") or flag("rw1_starter") then ask = nil return end
  local now = {}
  for _, f in ipairs(critical()) do
    now[f.id] = true
    local s = seen[f.id] or {on = 0}
    seen[f.id] = s
    s.on, s.off = s.on + dt, 0
    if not ask and s.on > 1 and not dismissed[f.id] and can() then ask = {id = f.id, text = f.text, age = 0} end
  end
  for id, s in pairs(seen) do
    if not now[id] then
      s.off = (s.off or 0) + dt
      if s.off > RESUME then
        -- panne d'essence, moteur arrete : la pression ne se lit plus, la question reste
        if ask and ask.id == id and (e.rpm or 0) > 900 then ask = nil end
        if not (ask and ask.id == id) then seen[id], dismissed[id] = nil, nil end
      end
    end
  end
  if ask then
    ask.age = ask.age + dt
    ask.say = (ask.say or 0) - dt
    if ask.say <= 0 then
      ask.say = 5
      guihooks.message(string.format("CRITICAL: %s.  Ctrl+Enter (OK) = electric mode, V10 off.  Y (SCR) = dismiss", ask.text), 5.5, "rw1_limp")
    end
  end
end

local function accept()
  if not ask then return false end
  if ask.age > 0.6 then start() end                         -- un OK deja en route pour une autre alarme ne coupe pas le V10
  return true
end

local function dismiss()
  if not ask then return false end
  if ask.age > 0.3 then
    for _, f in ipairs(critical()) do dismissed[f.id] = true end
    dismissed[ask.id] = true
    ask = nil
    say("ALERT DISMISSED: V10 stays on.  Alt+E = electric mode")
  end
  return true
end

local function updateGFX(dt)
  local e = electrics.values
  if mode == 2 and not active and not told and dead() then
    wait = wait + dt
    if wait > 1.5 then
      told = true                                         -- une seule tentative par panne
      if can() and not flag("rw1_fire_empty") then start() end
    end
  end
  watch(dt)
  if active then
    if not flag("rw1_hv_ready") then stop(true) say("ELECTRIC MODE: battery empty", 8) return end
    -- autonomie : consommation mesuree depuis le depart
    local soc = e.rw1_soc or 0
    dist = dist + abs(e.airspeed or 0) * dt
    if lastSoc then used = used + (lastSoc - soc) end
    lastSoc = soc
    rangeKm = dist > 200 and used > 0.005 and max(soc - 0.05, 0) * dist / used / 1000 or nil
  end
  e.rw1_limp = active and 1 or 0
  e.rw1_limp_kmh = speed
end

local function toggle() if active then stop() else start() end end

local function reset()
  ask, seen, dismissed, ran = nil, {}, {}, false
  active, wait, told, dist, used, lastSoc, rangeKm = false, 0, false, 0, 0, nil, nil
  electrics.values.rw1_limp = 0
end

local function init(jbeamData)
  engine = powertrain.getDevice("mainEngine")
  speed = jbeamData.speedKmh or speed
  if not engine then M.updateGFX, M.reset, M.toggle = nop, nop, nop return end
  reset()
end

local function initSecondStage()
  C.start, C.art, C.faults = controller.getController("rw1_startSequence"), controller.getController("rw1_artiglio"), controller.getController("rw1_faults")
  C.tank = energyStorage.getStorage("mainTank")
end

M.init, M.initSecondStage, M.reset, M.updateGFX = init, initSecondStage, reset, updateGFX
M.toggle, M.stop = toggle, stop
M.accept, M.dismiss = accept, dismiss
M.setMode = function(n) mode = n end
M.getAsk = function() return ask end
M.setSpeed = function(kmh) speed = kmh end
M.getState = function() return {mode = mode, active = active, speed = speed, rangeKm = rangeKm, engineDead = engine ~= nil and dead()} end
return M
