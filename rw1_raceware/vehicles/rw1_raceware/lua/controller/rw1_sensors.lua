-- RW1 : capteurs (Raceware). Un capteur de vitesse par roue, pression d'huile, vibrations du moteur, vitesse d'air contre vitesse des roues.
-- Roue : le capteur est perdu si la roue part ou si le moyeu s'ecarte de plus de 8 cm de sa place (triangle casse : le fil est arrache).
--        1 perdu = antipatinage degrade, 2 et plus = coupe (rw1_wheel.lua). Message sur l'ecran par rw1_faults.lua.
-- Moteur : coussinets de bielle uses par le manque de pression d'huile, l'huile trop chaude, ou abimes par le jeu (surchauffe, surregime). Ensuite la pression baisse,
--        les vibrations montent, puis la bielle casse si on continue a rouler. Durees et seuils CHOISIS, aucune donnee constructeur.
-- Boite : supports moteur casses = ligne hydraulique ; cloche cassee = huile et capteur de rapport (affichage seulement).
-- Valeurs publiees : rw1_ws_FL... (km/h, -1 = perdu), rw1_ws_fail_*, rw1_ws_lost, rw1_vib (mm/s), rw1_oil_factor, rw1_oilpress_low, rw1_rod_broken, rw1_air_mismatch.
local M = {}
M.type = "auxiliary"
M.defaultOrder = 1010                          -- avant rw1_faults.lua

local min, max, abs = math.min, math.max, math.abs
local TORN = 0.08
local OUTER = {FL = "fl_lbj", FR = "fr_lbj", RL = "rl_lbj", RR = "rr_lbj"}          -- rotule du bas du porte-moyeu : ne bouge pas au braquage, 4 cm au plus en debattement
local INNER = {FL = "fl_uwf", FR = "fr_uwf", RL = "rl_uwf", RR = "rr_uwf"}
local hubs = {}
local engine, limitRPM
local bearing, rod, vib, running, lowTime, airTime = 0, 0, 0, 0, 0, 0

local function hit(name)
  local d = damageTracker.getDamage("engine", name)
  return d == true or (type(d) == "number" and d > 0)
end
local function group(n) return beamstate.brokenBreakGroups ~= nil and beamstate.brokenBreakGroups[n] == true end

local function updateWheels(e)
  local lost = 0
  for _, h in ipairs(hubs) do
    if not h.fail then
      h.fail = h.wd.isBroken == true
      if h.a then
        local gap = (obj:getNodePosition(h.a) - obj:getNodePosition(h.b)):length() - h.rest
        h.count = abs(gap) > TORN and h.count + 1 or 0
        if h.count > 3 then h.fail = true end
      end
    end
    e["rw1_ws_" .. h.name] = h.fail and -1 or abs(h.wd.wheelSpeed or 0) * 3.6
    e["rw1_ws_fail_" .. h.name] = h.fail and 1 or 0
    if h.fail then lost = lost + 1 end
  end
  e.rw1_ws_lost = lost
end

local function updateEngine(e, dt)
  local rpm = max(e.rpm or 0, 0)
  local oilT = e.oiltemp or 80
  local pressure = e.rw1_oilPressure or 5
  running = rpm > 900 and running + dt or 0
  local load = min(rpm / limitRPM, 1.2)
  if rpm > 2500 and running > 3 then
    if pressure < 1.5 then bearing = bearing + dt / 20 * load end
    if oilT > 150 then bearing = bearing + dt / 60 * load end
  end
  local worn = bearing >= 1 or hit("rodBearingsDamaged")
  if worn and bearing < 1 then bearing = 1 end
  if worn and not hit("rodBearingsDamaged") then damageTracker.setDamage("engine", "rodBearingsDamaged", true, true) end
  if worn and rpm > 1500 and rod < 1 then
    rod = rod + dt / 90 * load * load * (0.3 + 0.7 * min(max(e.throttle or 0, 0), 1))
    if rod >= 1 then
      rod = 1
      e.rw1_rod_broken = 1
      if engine and engine.lockUp then engine:lockUp() end
      guihooks.message("CONNECTING ROD FAILURE: engine destroyed", 8, "rw1_sensors")
    end
  end
  local f = 1
  if hit("starvedOfOil") or hit("oilLevelCritical") then f = 0.2 elseif hit("oilpanLeak") or hit("oilRadiatorLeak") then f = 0.6 end
  if worn then f = f * (0.5 - 0.2 * rod) end
  f = f * min(max(1 - (oilT - 120) * 0.006, 0.6), 1)
  e.rw1_oil_factor = f
  lowTime = (rpm > 2500 and running > 3 and pressure < 3) and lowTime + dt or 0
  e.rw1_oilpress_low = lowTime > 0.5 and 1 or 0
  local target = rpm > 500 and 1.2 + 2.6 * load + (worn and (6 + 12 * rod) * load or 0) or 0
  vib = vib + (target - vib) * min(dt / 0.4, 1)
  e.rw1_vib = vib
end

-- vitesse d'air (Pitot) contre roues avant : seulement voiture stabilisee, sans freiner
local function updateAir(e, dt)
  local sum, n = 0, 0
  for _, h in ipairs(hubs) do if h.front and not h.fail then sum, n = sum + e["rw1_ws_" .. h.name], n + 1 end end
  local v = n > 0 and sum / n or 0
  local odd = n > 0 and (e.rw1_pitot_fail or 0) == 0 and v > 80 and (e.brake or 0) < 0.05 and abs((e.rw1_pitot_kmh or v) - v) > 25 + 0.1 * v
  airTime = odd and airTime + dt or 0
  e.rw1_air_mismatch = airTime > 3 and 1 or 0
end

local function updateGFX(dt)
  local e = electrics.values
  updateWheels(e)
  updateEngine(e, dt)
  updateAir(e, dt)
  local mount, bell = group("rw1_enginemount_L") or group("rw1_enginemount_R"), group("rw1_bellhousing_L") or group("rw1_bellhousing_R")
  e.rw1_shift_hyd_fail = (mount or bell) and 1 or 0
  e.rw1_gbx_oil_fail = (bell or group("rw1_crashbox_R")) and 1 or 0      -- le radiateur d'huile de boite est pose sur la structure de choc arriere
  e.rw1_gear_sensor_fail = bell and 1 or 0
end

local function reset()
  bearing, rod, vib, running, lowTime, airTime = 0, 0, 0, 0, 0, 0
  for _, h in ipairs(hubs) do h.fail, h.count = false, 0 end
  local e = electrics.values
  e.rw1_rod_broken, e.rw1_oil_factor, e.rw1_ws_lost = 0, 1, 0
end

local function init()
  hubs = {}
  local byName, pos = {}, {}
  for _, n in pairs(v.data.nodes) do
    pos[n.cid] = vec3(n.pos)
    if n.name then byName[n.name] = n.cid end
  end
  for _, wd in pairs(wheels.wheels) do
    local h = {name = wd.name, wd = wd, front = wd.name:sub(1, 1) == "F", fail = false, count = 0}
    local a, b = byName[OUTER[wd.name] or ""], byName[INNER[wd.name] or ""]
    if a and b then h.a, h.b, h.rest = a, b, (pos[a] - pos[b]):length() else log("W", "rw1_sensors", "rotules introuvables " .. tostring(wd.name)) end
    hubs[#hubs + 1] = h
  end
  reset()
end

local function initSecondStage()
  engine = powertrain.getDevice("mainEngine")
  limitRPM = engine and engine.revLimiterRPM or 9000
end

M.init, M.initSecondStage, M.reset, M.updateGFX = init, initSecondStage, reset, updateGFX
M.getState = function() return {bearing = bearing, rod = rod} end
return M
