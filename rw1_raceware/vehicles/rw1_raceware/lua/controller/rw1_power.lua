-- RW1 : les deux batteries de la voiture (Raceware).
--   12 V (auxiliaire) : demarreur, pompes, calculateurs, ecran, feux. Rechargee par le convertisseur DC/DC quand la haute tension est en marche.
--   Hybride (haute tension, rw1_hvBattery) : MGU-K. Elle alimente le DC/DC, jamais l'inverse (LMH art. 8.2.3).
--   Chargeur de stand : seulement voiture arretee, branchee par rw1_prep.lua (mode GARAGE WARM-UP). Il recharge les deux.
-- 12 V vide : tout s'eteint, le moteur s'arrete. Presque vide : le demarreur ne tourne plus (rw1_startSequence.lua).
local M = {}
M.type = "auxiliary"
M.defaultOrder = 1011

local min, max, abs = math.min, math.max, math.abs
local cfg = {}
local soc, amps, charger, dead, dcdc = 1, 0, false, false, false
local hv, start

local function flag(n) return (electrics.values[n] or 0) > 0 end

local function updateGFX(dt)
  local e = electrics.values
  local load = 0                                                     -- W
  if flag("rw1_sw_battery") then
    load = cfg.baseLoad
    if flag("rw1_sw_water") then load = load + cfg.waterLoad end
    if flag("rw1_sw_fuel") then load = load + cfg.fuelLoad end
    if flag("lights_state") then load = load + cfg.lightLoad end
    if flag("rw1_starter") then load = load + cfg.starterLoad end
  end
  if charger and abs(e.airspeed or 0) > 1 then charger = false end    -- cable retire des que la voiture bouge

  local hvEnergy = hv and hv.storedEnergy or 0
  dcdc = flag("rw1_hv_on") and hvEnergy > 0 and (e.rw1_soc or 0) > 0.02
  local supply = charger and cfg.chargerLV or (dcdc and cfg.dcdcPower or 0)
  -- la 12 V prend ce qui reste, de moins en moins quand elle est pleine
  local net = min(supply - load, cfg.maxCharge * min((1 - soc) * 20, 1))
  soc = min(max(soc + net * dt / cfg.capacity, 0), 1)
  amps = net / 13

  if hv and hv.setStoredEnergy then
    local d = 0
    if dcdc and not charger then d = -(load + max(net, 0)) end
    if charger and (e.rw1_soc or 0) < cfg.chargeTo then d = cfg.chargerHV end
    if d ~= 0 then hv:setStoredEnergy(min(max(hvEnergy + d * dt, 0), hv.energyCapacity or 1e12)) end
  end

  local volts = 11.4 + 1.8 * soc - (net < 0 and min(-net, 4000) * 0.0005 or 0) + (net >= 0 and supply > 0 and 0.8 or 0)
  if soc < 0.05 then volts = min(volts, 9 + soc * 40) end
  e.rw1_lv_volt, e.rw1_lv_soc = volts, soc
  e.rw1_dcdc, e.rw1_charger = dcdc and 1 or 0, charger and 1 or 0

  if soc <= 0.01 and not dead then
    dead = true
    if start and start.blackout then start.blackout() end
    guihooks.message("12 V BATTERY EMPTY: electrical system down", 6, "rw1_power")
  elseif soc > 0.05 then
    dead = false
  end
end

local function setCharger(on) charger = on and abs(electrics.values.airspeed or 0) < 1 end
local function getState() return {lvSoc = soc, volts = electrics.values.rw1_lv_volt or 13, amps = amps, dcdc = dcdc, charger = charger, chargeTo = cfg.chargeTo} end

local function reset()
  soc, charger, dead = cfg.startCharge, false, false
  electrics.values.rw1_lv_soc, electrics.values.rw1_lv_volt = soc, 13
end

local function init(jbeamData)
  cfg.capacity = (jbeamData.capacityWh or 500) * 3600                 -- batterie lithium 12 V de course, environ 40 Ah
  cfg.startCharge = jbeamData.startCharge or 0.95
  cfg.baseLoad, cfg.waterLoad, cfg.fuelLoad = jbeamData.baseLoad or 180, jbeamData.waterLoad or 250, jbeamData.fuelLoad or 150
  cfg.lightLoad, cfg.starterLoad = jbeamData.lightLoad or 200, jbeamData.starterLoad or 3000
  cfg.dcdcPower, cfg.maxCharge = jbeamData.dcdcPower or 2000, jbeamData.maxCharge or 1200
  cfg.chargerLV, cfg.chargerHV = jbeamData.chargerLV or 1500, jbeamData.chargerHV or 20000
  cfg.chargeTo = jbeamData.chargeTo or 0.9
  reset()
end

local function initSecondStage()
  hv, start = energyStorage.getStorage("rw1_hvBattery"), controller.getController("rw1_startSequence")
end

M.init, M.initSecondStage, M.reset, M.updateGFX = init, initSecondStage, reset, updateGFX
M.setCharger, M.getState = setCharger, getState
return M
