-- RW1 : liste des pannes, pour l'ecran du volant (page FAULTS et bandeau d'alarme). Ce fichier ne casse rien : il lit les degats du jeu
-- (damageTracker, pieces cassees) et ceux de nos controleurs (crics, 12 V, chauffe).
-- Niveau 3 = s'arreter ou rentrer tout de suite, 2 = rentrer au stand, 1 = information.
-- Pannes de boite prevues dans la TODO (durite d'huile, ligne hydraulique, capteur de rapport) : le jour ou les durites casseront, il suffira de
-- mettre a 1 les electrics rw1_gbx_oil_fail, rw1_shift_hyd_fail, rw1_gear_sensor_fail.
local M = {}
M.type = "auxiliary"
M.defaultOrder = 1012

local abs = math.abs
local list, bad = {}, {}
local timer, offline = 0, 0
local dev = {}
local SYSTEMS = {"ENGINE", "GEARBOX", "HYBRID", "12 V", "BRAKES", "TYRES", "FUEL", "AIR JACKS", "SENSORS"}

local function flag(n) return (electrics.values[n] or 0) > 0 end
local function hit(group, name)
  local d = damageTracker.getDamage(group, name)
  return d == true or (type(d) == "number" and d > 0)
end
local function broken(d) return d ~= nil and d.isBroken == true end

local ENGINE = {
  {"engineLockedUp", "ENGINE SEIZED", 3}, {"engineHydrolocked", "ENGINE HYDROLOCKED", 3}, {"blockMelted", "ENGINE BLOCK FAILURE", 3},
  {"catastrophicOverrevDamage", "ENGINE OVERREV FAILURE", 3}, {"catastrophicOverTorqueDamage", "ENGINE OVERLOAD FAILURE", 3},
  {"oilpanLeak", "ENGINE OIL LEAK", 3}, {"oilRadiatorLeak", "OIL COOLER LEAK", 3}, {"oilLevelCritical", "ENGINE OIL LEVEL", 3}, {"starvedOfOil", "OIL STARVATION", 3},
  {"radiatorLeak", "COOLANT LEAK", 3}, {"headGasketDamaged", "HEAD GASKET FAILURE", 3}, {"rodBearingsDamaged", "ROD BEARING WEAR", 3},
  {"pistonRingsDamaged", "PISTON RING DAMAGE", 2}, {"cylinderWallsMelted", "CYLINDER DAMAGE", 3},
  {"mildOverrevDamage", "ENGINE OVERREV DAMAGE", 2}, {"mildOverTorqueDamage", "ENGINE OVERLOAD DAMAGE", 2}, {"impactDamage", "ENGINE IMPACT DAMAGE", 2},
  {"inductionSystemDamaged", "AIR INTAKE DAMAGE", 2}, {"exhaustBroken", "EXHAUST BROKEN", 2}
}

local function check()
  local e = electrics.values
  list, bad = {}, {}
  local function add(system, id, on, text, level)
    if not on then return end
    list[#list + 1] = {id = id, text = text, level = level, system = system}
    bad[system] = math.max(bad[system] or 0, level)
  end
  for _, q in ipairs(ENGINE) do add("ENGINE", q[1], hit("engine", q[1]), q[2], q[3]) end
  add("GEARBOX", "gearbox", broken(dev.gearbox), "GEARBOX FAILURE", 3)
  add("GEARBOX", "clutch", broken(dev.clutch), "CLUTCH FAILURE", 3)
  add("GEARBOX", "diffR", broken(dev.diffR), "REAR DIFFERENTIAL FAILURE", 3)
  add("GEARBOX", "gbxoil", flag("rw1_gbx_oil_fail"), "GEARBOX OIL PRESSURE LOW", 3)
  add("GEARBOX", "gbxhyd", flag("rw1_shift_hyd_fail"), "SHIFT HYDRAULIC FAULT", 3)
  add("GEARBOX", "gbxpos", flag("rw1_gear_sensor_fail"), "GEAR SENSOR FAULT", 2)
  for _, n in ipairs({"FL", "FR", "RL", "RR"}) do add("GEARBOX", "shaft" .. n, broken(dev["shaft" .. n]), "DRIVESHAFT " .. n, 3) end
  add("HYBRID", "mgu", dev.mgu ~= nil and (dev.mgu.isBroken or dev.mgu.isDisabled) == true, "MGU-K FAULT", 3)
  add("HYBRID", "diffF", broken(dev.diffF), "FRONT DIFFERENTIAL FAILURE", 3)
  local lv = e.rw1_lv_soc or 1
  add("12 V", "lvlow", lv < 0.25, "12 V BATTERY LOW", lv < 0.1 and 3 or 2)
  add("12 V", "dcdc", offline > 8, "12 V NOT CHARGING", 2)
  for _, wd in pairs(wheels.wheels) do
    add("BRAKES", "brake" .. wd.name, hit("wheels", "brake" .. wd.name), "BRAKE FAILURE " .. wd.name, 3)
    add("BRAKES", "hot" .. wd.name, hit("wheels", "brakeOverHeat" .. wd.name), "BRAKE OVERHEAT " .. wd.name, 2)
    add("TYRES", "wheel" .. wd.name, wd.isBroken == true, "WHEEL LOST " .. wd.name, 3)
    add("TYRES", "tyre" .. wd.name, wd.isTireDeflated == true and not wd.isBroken, "PUNCTURE " .. wd.name, 3)
  end
  add("ENGINE", "waterpump", e.rw1_sw_water == 0 and (e.rpm or 0) > 900, "WATER PUMP OFF", 3)
  add("FUEL", "fuelleak", dev.tank ~= nil and (dev.tank.currentLeakRate or 0) > 0, "FUEL LEAK", 3)
  add("FUEL", "fuelpress", flag("rw1_sw_fuel") and (e.rpm or 0) > 900 and (e.rw1_fuelPressure or 5) < 2.5, "FUEL PRESSURE LOW", 3)
  for i = 1, 4 do add("AIR JACKS", "jack" .. i, flag("rw1_jack" .. i .. "_fail"), "AIR JACK " .. i .. " FAILURE", 2) end
  add("AIR JACKS", "jackline", flag("rw1_jackline_fail"), "AIR JACK LINE BROKEN", 2)
  add("SENSORS", "pitot", flag("rw1_pitot_fail"), "PITOT SENSOR FAULT", 2)
  add("SENSORS", "airdiff", flag("rw1_air_mismatch"), "AIR SPEED / WHEEL SPEED MISMATCH", 1)
  for _, n in ipairs({"FL", "FR", "RL", "RR"}) do add("SENSORS", "ws" .. n, flag("rw1_ws_fail_" .. n), "WHEEL SPEED SENSOR " .. n, 2) end
  local lost = e.rw1_ws_lost or 0
  add("SENSORS", "tcdeg", lost == 1, "TRACTION CONTROL DEGRADED", 2)
  add("SENSORS", "tcoff", lost > 1, "TRACTION CONTROL OFFLINE", 3)
  add("SENSORS", "display", flag("rw1_display_fail"), "WHEEL DISPLAY RESTARTED", 1)
  -- capteurs du moteur : ils parlent avant la casse
  add("ENGINE", "rod", flag("rw1_rod_broken"), "CONNECTING ROD FAILURE", 3)
  add("ENGINE", "oilpress", flag("rw1_oilpress_low"), "OIL PRESSURE LOW", 3)
  add("ENGINE", "vibration", (e.rw1_vib or 0) > 7, "ENGINE VIBRATION", 3)
  add("ENGINE", "oiltemp", (e.oiltemp or 0) > 140, "OIL TEMPERATURE HIGH", 2)
  add("ENGINE", "watertemp", (e.watertemp or 0) > 112, "WATER TEMPERATURE HIGH", 2)
  table.sort(list, function(a, b) if a.level ~= b.level then return a.level > b.level end return a.id < b.id end)
  e.rw1_faults = #list
end

local function updateGFX(dt)
  local e = electrics.values
  -- tube de Pitot sur le nez (LMH art. 3.1.1) : il part avec la structure de choc avant
  local gone = beamstate.brokenBreakGroups ~= nil and beamstate.brokenBreakGroups["rw1_crashbox_F"] == true
  e.rw1_pitot_fail = gone and 1 or 0
  e.rw1_pitot_kmh = gone and 0 or abs(e.airflowspeed or 0) * 3.6
  offline = (e.rpm or 0) > 900 and (e.rw1_pitmode or 0) == 0 and e.rw1_dcdc == 0 and e.rw1_charger == 0 and offline + dt or 0
  timer = timer + dt
  if timer > 0.2 then timer = 0 check() end
end

local function getList() return list end
local function getSystems()
  local r = {}
  for i, n in ipairs(SYSTEMS) do r[i] = {n, bad[n] or 0} end
  return r
end

local function reset() list, bad, timer, offline = {}, {}, 0, 0 electrics.values.rw1_faults = 0 end
local function init() reset() end
local function initSecondStage()
  dev = {gearbox = powertrain.getDevice("gearbox"), clutch = powertrain.getDevice("clutch"), diffR = powertrain.getDevice("differential_R"), diffF = powertrain.getDevice("differential_F"),
    mgu = powertrain.getDevice("rw1_mguF"), tank = energyStorage.getStorage("mainTank")}
  for _, n in ipairs({"FL", "FR", "RL", "RR"}) do dev["shaft" .. n] = powertrain.getDevice("wheelaxle" .. n) end
end

M.init, M.initSecondStage, M.reset, M.updateGFX = init, initSecondStage, reset, updateGFX
M.getList, M.getSystems = getList, getSystems
return M
