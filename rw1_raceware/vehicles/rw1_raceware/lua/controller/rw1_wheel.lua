-- RW1 : cerveau du volant (Raceware). Tout ce que le pilote touche passe par ici :
--   12 boutons, 4 roulettes, 4 molettes, manette NAV, palettes ; ecran 9 pages (wheel_screen/screen.html) ; diodes ; alarmes.
-- Ce fichier ne dose rien lui-meme : il donne les ordres aux calculateurs
--   rw1_ecu (cartographie, pedale, frein moteur), rw1_artiglio (hybride, freins), rw1_pit (PIT, FCY), rw1_engineWarmup, rw1_startSequence,
--   rw1_airJacks, rw1_lap (chrono), et a l'antipatinage officiel du jeu.
-- Touches et zones cliquables : rw1_wheel.interaction.json et rw1_interior.jbeam, ecrits par Outils/volant_electronique.py.
-- Tous les textes visibles sont en anglais (mod public).
local M = {}
M.type = "auxiliary"
M.defaultOrder = 1020

local min, max, abs, floor, sin, cos, rad = math.min, math.max, math.abs, math.floor, math.sin, math.cos, math.rad

local S = {bias = 58, slip = 7, cut = 5, engine = 1, pedal = 4, strat = 2, art = 3,      -- positions des commandes
  ebrake = 3, launch = 5500, arbF = 4, arbR = 4, preload = 150, power = 20, coast = 10, bright = 4, pit = 60, fcy = 80, stall = 2, limp = 1, limpKmh = 80}
local STRAT = {{"CHARGE", 0, 0, 60000}, {"BALANCED", 0.6, 0.2}, {"ATTACK", 1, 0.1}, {"QUALI", 1, 0.02}, {"NO DEPLOY", 0, 0}}
local ARB = {0.3, 0.5, 0.75, 1, 1.4, 1.9}          -- v64 : crans plus ecartes, l'ancien 0,55 a 1,3 ne se sentait pas
local PAGES = {"RACE", "QUALI", "HYBRID", "TYRES & BRAKES", "ENGINE", "SETUP", "PIT", "SYSTEMS", "FAULTS"}

local C = {}                                    -- calculateurs

local page, row, editing = 1, 1, false
local pressed, toast = {}, nil
local alarms, acked = {}, {}
local box, boxSeen, markTime, neutral = false, false, nil, nil
local dirty, clock, screenTimer = true, 0, 0
local runTime, lastGear = 0, 0
local screen, clickNode
local lostApplied = 0
local PAGE_URL = "local://local/vehicles/rw1_raceware/wheel_screen/screen.html"
local alive, silent, restarts = false, 0, 0     -- l'ecran repond toutes les 3 s environ ; s'il se tait, son processus est mort (memoire pleine, vu le 22/12) : on le relance, 2 fois au plus
local bars, diff = {}, nil
local mapWarn = 0
local beeped, nextBeep, clock = {}, 0, 0         -- bip des alertes

local function ctl(name) return controller.getController(name) end
local function step(v, dir, lo, hi, inc) return min(max(v + dir * (inc or 1), lo), hi) end
local function round(x) return floor(x + 0.5) end

local function click()
  if clickNode then obj:playSFXOnceCT("file:>art>sound>rw1>rw1_clic.wav", clickNode, 0.5, 1.15, 0, 0) end
end

local function show(label, value)
  toast = {label = label, value = value, left = 1.8}
  guihooks.message(label .. ": " .. value, 2, "rw1_wheel")
end

-- ------------------------------------------------------------------ application des reglages
local function applyTC()
  local lost = electrics.values.rw1_ws_lost or 0          -- capteurs de vitesse de roue perdus : 1 = seuil elargi, 2 et plus = TC coupe
  local on = S.slip > 0 and not pressed.tcoff and lost < 2
  if C.tc then C.tc.setParameters({isEnabled = on}) end
  if C.torque then
    C.torque.setParameters({["tractionControl.isEnabled"] = on,
      ["tractionControl.wheelGroupSettings.mainEngine.slipThreshold"] = (0.27 - 0.02 * (max(S.slip, 1) - 1)) * (lost > 0 and 1.6 or 1),
      ["tractionControl.wheelGroupSettings.mainEngine.minimumThrottleLimit"] = 0.60 - 0.05 * (S.cut - 1)})
  end
  if C.brake then C.brake.setParameters({["tractionControl.isEnabled"] = false}) end
end

local function applyARB()
  for _, k in ipairs({"arbF", "arbR"}) do
    local b = bars[k]
    if b then obj:setTorsionbarSpringDamp(b.cid, b.spring * ARB[S[k]], b.damp) end
  end
end

local function applyDiff()
  if not diff then return end
  diff.lsdPreload, diff.lsdLockCoef, diff.lsdRevLockCoef = S.preload, S.power / 100, S.coast / 100
end

local function applyLaunch()
  local t = ctl("twoStepLaunch")
  if t and t.setState then t.setState({twoStepLaunch_enabled = true, twoStepLaunch_rpm = S.launch}) end
end

local function applyAll()
  if C.ecu then C.ecu.setMap(S.engine) C.ecu.setPedal(S.pedal) C.ecu.setEngineBrake(S.ebrake) end
  if C.art then
    C.art.setBias(S.bias / 100)
    C.art.setLevel(S.art - 1)
    C.art.setBattery(STRAT[S.strat][2], STRAT[S.strat][3], STRAT[S.strat][4])
  end
  if C.pit then C.pit.setSpeeds(S.pit, S.fcy) end
  if C.stall then C.stall.setLevel(S.stall) end
  if C.limp then C.limp.setMode(S.limp) C.limp.setSpeed(S.limpKmh) end
  applyTC() applyARB() applyDiff() applyLaunch()
end

-- ------------------------------------------------------------------ molettes et roulettes
local function tcText()
  local lost = electrics.values.rw1_ws_lost or 0
  return (S.slip == 0 or lost > 1) and "OFF" or lost > 0 and "DEG" or tostring(S.slip)
end

local function artText() return S.art == 1 and "OFF" or tostring(S.art - 1) end

local TURN = {
  bias = function(d) S.bias = step(S.bias, d, 50, 66, 0.5) return "BRAKE BIAS", string.format("%.1f %% FRONT", S.bias) end,
  ebrk = function(d) S.ebrake = step(S.ebrake, d, 1, 5) return "ENGINE BRAKING", S.ebrake .. " / 5" end,
  slip = function(d) S.slip = step(S.slip, d, 0, 12) return "TC SLIP", tcText() end,
  cut = function(d) S.cut = step(S.cut, d, 1, 12) return "TC CUT", tostring(S.cut) end,
  arbF = function(d) S.arbF = step(S.arbF, d, 1, 6) return "FRONT ANTI-ROLL BAR", S.arbF .. " / 6" end,      -- leviers de la console
  arbR = function(d) S.arbR = step(S.arbR, d, 1, 6) return "REAR ANTI-ROLL BAR", S.arbR .. " / 6" end,
  bright = function(d) S.bright = step(S.bright, d, 1, 5) return "DISPLAY BRIGHTNESS", S.bright .. " / 5" end,      -- molette de la console
  engine = function() return "ENGINE MAP", S.engine .. " " .. (C.ecu and C.ecu.getState().mapName or "") end,
  stall = function(d) S.stall = step(S.stall, d, 0, 3) return "ANTI-STALL", C.stall and C.stall.NAMES[S.stall] or "-" end,
  pedal = function() return "PEDAL MAP", tostring(S.pedal) end,
  strat = function() return "HYBRID STRATEGY", S.strat .. " " .. STRAT[S.strat][1] end,
  art = function() return "ARTIGLIO", artText() end
}
local DIAL = {engine = 6, pedal = 6, strat = 5, art = 5}
local spin = {bias = 0, ebrk = 0, slip = 0, cut = 0}     -- crans tournes par chaque roulette (animation)

local function turn(name, dir)
  if not TURN[name] then return end
  local n = DIAL[name]
  -- ENGINE s'arrete aux deux bouts : un cran en arriere depuis RACE tombait sur LIMP, 35 % de puissance (essai du 24/12/2026)
  if name == "engine" then S.engine = step(S.engine, dir, 1, n) elseif n then S[name] = (S[name] - 1 + dir) % n + 1 else spin[name] = (spin[name] or 0) + dir end
  if n and C.ecu then C.ecu.setMap(S.engine) end          -- avant de lire le nom de la cartographie
  local label, value = TURN[name](dir)
  applyAll()
  click()
  show(label, value)
end

-- ------------------------------------------------------------------ lignes reglables des pages
local function still() return abs(electrics.values.wheelspeed or 0) < 0.5 and abs(electrics.values.airspeed or 0) < 0.5 end
local function flag(name) return (electrics.values[name] or 0) > 0 end
local function onoff(b) return b and "ON" or "OFF" end

local function setting(label, key, lo, hi, inc, fmt, standstill)
  return {label = label, text = function() return type(fmt) == "function" and fmt(S[key]) or string.format(fmt or "%d", S[key]) end,
    change = function(d)
      if standstill and not still() then show(label, "STANDSTILL ONLY") return end
      S[key] = step(S[key], d, lo, hi, inc)
      applyAll()
    end}
end

local function switch(label, get, act) return {label = label, text = function() return onoff(get()) end, on = get, act = act} end

local ROWS = {
  [5] = {
    switch("GARAGE WARM-UP", function() return flag("rw1_garage") end, function() if C.prep then C.prep.toggleGarage() end end),
    switch("FORMATION LAP", function() return flag("rw1_formation") end, function() if C.prep then C.prep.toggleFormation() end end)
  },
  [6] = {
    setting("LAUNCH RPM", "launch", 4000, 7000, 250),
    setting("FRONT ANTI-ROLL BAR", "arbF", 1, 6), setting("REAR ANTI-ROLL BAR", "arbR", 1, 6),
    setting("DIFF PRELOAD", "preload", 50, 250, 10, "%d Nm", true), setting("DIFF POWER LOCK", "power", 0, 60, 5, "%d %%", true),
    setting("DIFF COAST LOCK", "coast", 0, 60, 5, "%d %%", true), setting("DISPLAY BRIGHTNESS", "bright", 1, 5),
    setting("ANTI-STALL", "stall", 0, 3, 1, function(x) return C.stall and C.stall.NAMES[x] or "-" end),
    setting("ELECTRIC MODE", "limp", 0, 2, 1, function(x) return C.limp and C.limp.getState().active and "ON" or x > 1 and "AUTO" or x > 0 and "ASK" or "OFF" end),
    setting("ELECTRIC MODE SPEED", "limpKmh", 50, 110, 10, "%d km/h")
  },
  [7] = {
    switch("PIT LIMITER", function() return flag("rw1_pit") end, function() C.pit.toggle() end),
    switch("AIR JACKS", function() return flag("rw1_airjack") end, function() if C.jacks then C.jacks.toggle() else show("AIR JACKS", "NOT FITTED") end end),
    switch("FULL COURSE YELLOW", function() return flag("rw1_fcy") end, function() C.pit.toggleFCY() end),
    setting("PIT LANE SPEED", "pit", 40, 80, 5, "%d km/h"), setting("FCY SPEED", "fcy", 60, 100, 5, "%d km/h")
  },
  [8] = {
    switch("12 V BATTERY", function() return flag("rw1_sw_battery") end, function() if C.start then C.start.toggleBattery() end end),
    switch("WATER PUMP", function() return flag("rw1_sw_water") end, function() if C.start then C.start.toggleWater() end end),
    switch("FUEL PUMP", function() return flag("rw1_sw_fuel") end, function() if C.start then C.start.toggleFuel() end end),
    switch("IGNITION", function() return flag("rw1_sw_ign") end, function() if C.start then C.start.toggleIgnition() end end),
    switch("HYBRID HIGH VOLTAGE", function() return C.art ~= nil and C.art.getState().hv end, function() M.toggleHV() end),
    switch("HEADLIGHTS", function() return flag("lights_state") end, function() electrics.toggle_lights() end)
  }
}

local function setPage(p)
  page, row, editing = (p - 1) % #PAGES + 1, 1, false
end

function M.toggleHV()
  if not C.art or not C.art.getState().fitted then show("HYBRID", "NOT FITTED") return end
  C.art.setHV(not C.art.getState().hv)
  show("HYBRID HIGH VOLTAGE", onoff(C.art.getState().hv))
end

local function confirm()
  if C.limp and C.limp.accept() then return end                   -- question "mode electrique ?" : OK = oui
  for _, a in ipairs(alarms) do
    if not acked[a.id] then acked[a.id] = true return end    -- OK acquitte d'abord l'alarme affichee
  end
  local r = ROWS[page] and ROWS[page][row]
  if not r then return end
  if r.act then r.act() else editing = not editing end
end

local function nav(dir)
  click()
  pressed.navdir = {dir = dir, left = 0.12}
  local rows = ROWS[page]
  if editing and rows then
    rows[row].change((dir == "up" or dir == "right") and 1 or -1)
  elseif dir == "left" or dir == "right" then
    setPage(page + (dir == "right" and 1 or -1))
  elseif rows then
    row = (row - 1 + (dir == "down" and 1 or -1)) % #rows + 1
  end
end

-- ------------------------------------------------------------------ boutons
local DOWN = {
  flash = function() electrics.light_flash_highbeams(true) end,
  rad = function() show("RADIO", "PIT WALL") end,
  scr = function()
    if C.limp and C.limp.dismiss() then                           -- SCR = ignorer ; les alarmes deja affichees sont acquittees avec
      for _, a in ipairs(alarms) do acked[a.id] = true end
      return
    end
    setPage(page + 1)
  end,
  nav = confirm,
  ok = confirm,
  box = function()
    box = not box
    boxSeen = false
    if box then setPage(7) end
    show("BOX", box and "THIS LAP" or "CANCELLED")
  end,
  n = function()
    if abs(electrics.values.wheelspeed or 0) > 5 then show("NEUTRAL", "TOO FAST") return end
    neutral = {left = 3, wait = 0}
  end,
  pit = function() C.pit.toggle() end,
  fcy = function() C.pit.toggleFCY() end,
  drk = function() show("DRINK", "PUMP ON") end,
  mark = function() markTime = 0 end,
  tcoff = function() applyTC() show("TRACTION CONTROL", "OFF WHILE HELD") end
}
local UP = {
  flash = function() electrics.light_flash_highbeams(false) end,
  tcoff = applyTC,
  mark = function()
    if markTime and markTime < 0.8 then
      local e = electrics.values
      log("I", "rw1_wheel", string.format("MARK  speed %.0f km/h  rpm %.0f  gear %s  soc %.0f%%  oil %.0f C  water %.0f C", (e.airspeed or 0) * 3.6, e.rpm or 0, tostring(e.gearIndex), (e.rw1_soc or 0) * 100, e.oiltemp or 0, e.watertemp or 0))
      show("MARK", "SAVED")
    end
    markTime = nil
  end
}

local function press(name, down)
  if not DOWN[name] or (pressed[name] or false) == down then return end
  pressed[name] = down or nil
  if down then click() DOWN[name]() elseif UP[name] then UP[name]() end
end

-- boutons de secours de la console : meme action, sans enfoncer celui du volant
function M.action(name)
  if name == "log" then
    markTime = 0
    UP.mark()
  elseif DOWN[name] then
    DOWN[name]()
  end
end

function M.restartScreen()
  if not screen then return end
  alive, silent = false, 0
  screen = require("htmlTexture").new("@rw1_wheel_screen", PAGE_URL, 1024, 600, 15)
  guihooks.message("WHEEL DISPLAY: RESTARTED", 2, "rw1_wheel")
end

local function updateNeutral(dt)
  if not neutral then return end
  neutral.left, neutral.wait = neutral.left - dt, neutral.wait - dt
  local g, main = electrics.values.gearIndex or 0, controller.mainController
  if g == 0 or neutral.left < 0 or not main then neutral = nil return end
  if neutral.wait > 0 then return end
  neutral.wait = 0.2
  if abs(g) > 1 then main.shiftDownOnDown() if main.shiftDownOnUp then main.shiftDownOnUp() end else main.shiftToGearIndex(0) end
end

-- ------------------------------------------------------------------ alarmes, par ordre de gravite
local function checkAlarms()
  local e = electrics.values
  alarms = {}
  local function add(id, on, text, level)
    if on then alarms[#alarms + 1] = {id = id, text = text, level = level or 2} else acked[id] = nil end
  end
  if C.faults then for _, f in ipairs(C.faults.getList()) do alarms[#alarms + 1] = f end end
  local seen = {}
  for _, a in ipairs(alarms) do seen[a.id] = true end
  for id in pairs(acked) do if C.fault[id] and not seen[id] then acked[id] = nil end end        -- panne reparee : elle pourra se reannoncer
  for _, a in ipairs(alarms) do C.fault[a.id] = true end
  add("oil", runTime > 4 and (e.rw1_oilPressure or 5) < 1.5, "OIL PRESSURE", 3)
  add("water", (e.watertemp or 0) > 115, "WATER TEMP", 3)
  add("oiltemp", (e.oiltemp or 0) > 135, "OIL TEMP", 3)
  add("fuel", C.tank ~= nil and C.tank.remainingVolume < 6, "FUEL LOW", 2)
  add("cold", (e.oiltemp or 90) < 60 and (e.rpm or 0) > 5500, "ENGINE COLD", 2)
  local ecu = C.ecu and C.ecu.getState()
  add("map", ecu ~= nil and (ecu.map == 4 or ecu.map == 6), ecu and string.format("ENGINE MAP %s: %d kW ONLY", ecu.mapName, round(ecu.capKW)) or "", 2)
  add("stall", flag("rw1_antistall"), "ANTI-STALL ACTIVE", 1)
  local limp = C.limp and C.limp.getState()
  add("limp", limp ~= nil and limp.active, string.format("ELECTRIC MODE  %d %%%s", round((e.rw1_soc or 0) * 100), limp and limp.rangeKm and string.format("  %.1f km", limp.rangeKm) or ""), 3)
  -- bip : question en attente (toutes les 1,5 s, puis 4 s), ou alarme rouge nouvelle (une fois)
  local ask, red = C.limp and C.limp.getAsk(), nil
  for _, a in ipairs(alarms) do if a.level >= 3 and a.id ~= "limp" then red = red or not beeped[a.id] beeped[a.id] = clock end end
  for id, t in pairs(beeped) do if clock - t > 5 then beeped[id] = nil end end
  if (red or ask) and clock >= nextBeep then
    nextBeep = clock + (ask and ask.age > 9 and 4 or 1.5)
    if clickNode then obj:playSFXOnceCT("file:>art>sound>rw1>rw1_alerte.wav", clickNode, 0.7, 1, 0, 0) end
  end
  add("soc", flag("rw1_hv_on") and (e.rw1_soc or 0) > 0.98, "BATTERY FULL", 1)
end

-- ------------------------------------------------------------------ diodes et retro-eclairage
local RINGS = {"flash", "rad", "scr", "box", "n", "pit", "fcy", "ok", "drk", "mark", "tcoff"}

local function updateLights()
  local e = electrics.values
  local power = (e.rw1_sw_battery or 1) > 0 and (e.ignitionLevel or 0) > 0
  local blink = clock % 0.5 < 0.25
  e.rw1_backlight = power and 1 or 0
  e.rw1_screen_on = power and 1 or 0
  local active = {pit = flag("rw1_pit"), fcy = flag("rw1_fcy") and blink, box = box and blink, n = (e.gearIndex or 0) == 0 and (e.rpm or 0) > 300}
  for _, n in ipairs(RINGS) do e["rw1_ring_" .. n] = not power and 0 or ((pressed[n] or active[n]) and 1 or 0.4) end

  -- passage de rapport : des bords vers le centre dans la couleur de chaque diode, puis tout bleu clignotant
  local limit = C.limitRPM
  local rpm = e.rpm or 0
  local flash = rpm > limit * 0.985 and not flag("rw1_pit") and not flag("rw1_fcy")
  for i = 1, 7 do
    local x = 0
    if power then
      if flag("rw1_pit") then x = (i % 2 == 0) == blink and 1 or 0
      elseif flash then x = clock % 0.12 < 0.06 and 1 or 0
      elseif flag("rw1_fcy") then x = (i == 4 or i == 5) and blink and 0.4 or 0
      elseif rpm > limit * (0.80 + 0.025 * i) then x = 0.4 end
    end
    e["rw1_led_s" .. i] = x
  end

  -- coins : bleu = antipatinage, violet = roue avant qui bloque, ambre = roue arriere qui bloque. Simple affichage, aucun calculateur ne s'en sert.
  local tc = e.tcsActive
  e.rw1_led_tc = power and (tc == true or tc == 1) and 1 or 0
  local v = abs(e.airspeed or 0)
  for _, wd in pairs(wheels.wheels) do
    local lock = power and v > 6 and (e.brake or 0) > 0.1 and not wd.isBroken and abs(wd.wheelSpeed or v) < 0.6 * v
    e["rw1_led_" .. wd.name] = lock and 1 or 0
  end
end

-- ------------------------------------------------------------------ ecran
local function clockText(t)
  if not t then return "--:--.---" end
  return string.format("%d:%06.3f", floor(t / 60), t % 60)
end

local function corners(fn)
  local r = {}
  for _, wd in pairs(wheels.wheels) do r[wd.name] = fn(wd) end
  return r
end

local function pageData(d)
  local e = electrics.values
  local art = C.art and C.art.getState()
  local lap = C.lap and C.lap.getState() or {}
  if page <= 2 then
    d.last, d.best, d.time = clockText(lap.last), clockText(lap.best), clockText(lap.on and lap.time or nil)
    d.delta = lap.delta
    d.laps, d.beacon = lap.laps, lap.on or false
    d.fuel, d.fuelLap = lap.fuel, lap.fuelLap
    if lap.fuelLap and lap.fuelLap > 0.05 then d.fuelLaps = lap.fuel / lap.fuelLap end
  elseif page == 3 then
    d.kw, d.v10 = e.rw1_mgu_kw or 0, e.rw1_v10_kw or 0
    d.deploy, d.floor, d.charge = art and art.deploy or 0, art and art.socFloor or 0, art and art.charge / 1000 or 0
    d.cap = C.ecu and C.ecu.getState().capKW
    d.out, d.inn, d.hv = lap.outLap, lap.inLap, flag("rw1_hv_on")
    d.fitted = art ~= nil and art.fitted
  elseif page == 4 then
    d.tyres = corners(function(wd)
      local group = wd.pressureGroup and v.data.pressureGroups and v.data.pressureGroups[wd.pressureGroup]
      local kpa = group and (obj:getGroupPressure(group) - obj:getEnvPressure()) * 0.001 or 0
      return {bar = max(kpa, 0) / 100, flat = wd.isTireDeflated or false, disc = round(wd.brakeSurfaceTemperature or 0), core = round(wd.brakeCoreTemperature or 0)}
    end)
    d.share = e.rw1_bias_now or S.bias / 100
    d.brake, d.fric, d.regen = e.brake or 0, e.rw1_brake_F or 0, e.rw1_mgu_regen or 0
  elseif page == 5 then
    d.oilT, d.waterT, d.oilP, d.fuelP = e.oiltemp or 0, e.watertemp or 0, e.rw1_oilPressure or 0, e.rw1_fuelPressure or 0
    d.mapName, d.pedal = C.ecu and C.ecu.getState().mapName or "-", S.pedal
    d.cap, d.wear = C.ecu and C.ecu.getState().capKW, e.rw1_coldWear or 0
    d.cold = (e.oiltemp or 90) < 60
  elseif page == 7 then
    d.jackBar, d.box = e.rw1_airjack_bar or 0, box
    d.fuel, d.limit = lap.fuel, e.rw1_speedLimit or 0
  end
  if page == 5 then
    local p = C.prep and C.prep.getState() or {}
    d.prep, d.ready, d.discF, d.discR, d.discTarget, d.soc = p.mode, p.ready, round(p.discF or 0), round(p.discR or 0), p.discTarget, e.rw1_soc or 0
    d.lv = e.rw1_lv_soc or 1
  elseif page == 8 then
    d.volts, d.lv, d.dcdc, d.charger = e.rw1_lv_volt or 13, e.rw1_lv_soc or 1, flag("rw1_dcdc"), flag("rw1_charger")
  elseif page == 9 then
    d.list, d.systems = {}, C.faults and C.faults.getSystems() or {}
    for i, a in ipairs(alarms) do d.list[i] = {a.text, a.level} end
    d.air, d.airOk = round(e.rw1_pitot_kmh or 0), not flag("rw1_pitot_fail")
  end
  local rows = ROWS[page]
  if rows then
    d.rows = {}
    for i, r in ipairs(rows) do d.rows[i] = {r.label, r.text(), r.on and (r.on() and 1 or 0) or 2} end
    d.row, d.edit = row, editing
  end
end

local function sendScreen()
  local e = electrics.values
  local g = e.gearIndex or 0
  local d = {page = page, name = PAGES[page], pages = #PAGES, bright = S.bright, gear = g == 0 and "N" or (g < 0 and "R" or tostring(g)), rpm = round(e.rpm or 0), max = C.limitRPM,
    kmh = round(abs(e.wheelspeed or 0) * 3.6), soc = e.rw1_soc or 0, kw = e.rw1_mgu_kw or 0, pit = flag("rw1_pit"), fcy = flag("rw1_fcy"), limit = round(e.rw1_speedLimit or 0),
    garage = flag("rw1_garage"), form = flag("rw1_formation"), faults = e.rw1_faults or 0, tc = pressed.tcoff and "OFF" or tcText(), cut = S.cut, bias = C.art and flag("rw1_formation") and C.art.getState().biasNow * 100 or S.bias, art = artText(), map = S.engine, ped = S.pedal, strat = S.strat, sname = STRAT[S.strat][1],
    radio = pressed.rad or false, drink = pressed.drk or false, boxcall = box,
    id = objectId, lamps = {l = flag("rw1_l_turn_L"), r = flag("rw1_l_turn_R"), beam = e.lights_state or 0, rain = flag("fog") or flag("rw1_fcy"), dead = flag("rw1_fire_empty")}}
  if toast then d.toast = {toast.label, toast.value} end
  for _, a in ipairs(alarms) do
    if not acked[a.id] then d.alarm = {a.text, a.level} break end
  end
  local ask = C.limp and C.limp.getAsk()
  if ask then d.ask = {ask.text, round((e.rw1_soc or 0) * 100)} end
  pageData(d)
  screen:streamJS("rw1", "update", d)
end

-- ------------------------------------------------------------------ animation des pieces du volant
-- Une piece = rotation du volant x mouvement propre autour de son pivot. Le jeu applique prop.rotation (rad) comme Ry(y).Rz(z).Rx(x) (mesure en jeu le 22/12/2026)
-- et prop.translation dans les axes des noeuds de reference (longueurs non ramenees a 1).
local parts = {}
local wheelProp
local axisLen                                   -- longueur des trois axes des noeuds de reference
local toProp                                    -- metres vehicule -> axes de la prop
local wrapped
local lastSignal = {L = false, R = false}

local function axisMatrix(a, t)
  local c, s = cos(t), sin(t)
  local k, x, y, z = 1 - c, a[1], a[2], a[3]
  return c + x * x * k, x * y * k - z * s, x * z * k + y * s, y * x * k + z * s, c + y * y * k, y * z * k - x * s, z * x * k - y * s, z * y * k + x * s, c + z * z * k
end

local AHEAD = {0, 1, 0}                          -- sens d'enfoncement par defaut ; "dir" pour les commandes posees sur les flancs
local function place(p, steer)
  local r, t = p.prop.rotation, p.prop.translation
  if p.angle == 0 and p.push == 0 then
    r.x, r.y, r.z, t.x, t.y, t.z = 0, steer, 0, 0, 0, 0
    return
  end
  local a, b, c, d, e, f, g, h, i = axisMatrix(p.axis, p.angle)
  local px, py, pz = p.pivot[1], p.pivot[2], p.pivot[3]
  local q = p.dir
  local x = px - (a * px + b * py + c * pz) + p.push * q[1]
  local y = py - (d * px + e * py + f * pz) + p.push * q[2]
  local z = pz - (g * px + h * py + i * pz) + p.push * q[3]
  local cs, sn = cos(steer), sin(steer)         -- S = Ry(steer)
  r.z = math.asin(min(max(d, -1), 1))
  r.x = math.atan2(-f, e)
  r.y = math.atan2(sn * a - cs * g, cs * a + sn * g)
  local wx, wz = cs * x + sn * z, cs * z - sn * x
  t.x = toProp[1] * wx + toProp[2] * y + toProp[3] * wz
  t.y = toProp[4] * wx + toProp[5] * y + toProp[6] * wz
  t.z = toProp[7] * wx + toProp[8] * y + toProp[9] * wz
end

local function animate()
  local steer = rad(electrics.values.steering or 0)
  for i = 1, #parts do
    local p = parts[i]
    if not wheelProp.pid and not p.fixed then p.prop.hidden = true end
    place(p, p.fixed and 0 or steer)                  -- fixed : piece de la console, elle ne tourne pas avec le volant
  end
end

-- zones cliquables : lua/ge/extensions/rw1WheelZones.lua les fait tourner. 20 envois par seconde au plus, rien volant immobile.
local zones, zoneSteer, zoneTimer = nil, 0, 0
local function sendZones(dt)
  if not zones then return end
  zoneTimer = zoneTimer + dt
  local steer = rad(electrics.values.steering or 0)
  if zoneTimer < 0.05 or abs(steer - zoneSteer) < 0.005 or not playerInfo.anyPlayerSeated then return end
  zoneTimer, zoneSteer = 0, steer
  obj:queueGameEngineLua(string.format("if extensions.rw1WheelZones then extensions.rw1WheelZones.turn(%d, %.4f) end", objectId, steer))
end

local function setupZones(list)
  zones, zoneSteer = list, 0
  if not zones or not toProp then zones = nil return end
  obj:queueGameEngineLua(string.format("extensions.load('rw1WheelZones') if extensions.rw1WheelZones then extensions.rw1WheelZones.setup(%d, %s) end", objectId, serialize({m = toProp, len = axisLen, zones = zones})))
end

local function approach(x, target, change) return x + min(max(target - x, -change), change) end

local function updateParts(dt)
  if props.updateGFX ~= wrapped and #parts > 0 then           -- juste avant l'affichage, apres la direction : sinon une image de retard
    local original = props.updateGFX
    wrapped = function() animate() original() end
    props.updateGFX = wrapped
  end
  local e = electrics.values
  e.rw1_one = 1
  local g = e.gearIndex or 0
  if g ~= lastGear then
    pressed[g > lastGear and "padUp" or "padDown"] = 0.13
    lastGear = g
  end
  if e.hazard_enabled ~= true and e.hazard_enabled ~= 1 then                 -- petits boutons de clignotants au dos du volant
    local function on(x) return x == true or x == 1 end
    local l, r = on(e.signal_left_input), on(e.signal_right_input)
    if l ~= lastSignal.L then pressed.turnL = 0.15 elseif r ~= lastSignal.R then pressed.turnR = 0.15 end
    lastSignal.L, lastSignal.R = l, r
  end
  for _, k in ipairs({"padUp", "padDown", "turnL", "turnR"}) do
    if pressed[k] then pressed[k] = pressed[k] > dt and pressed[k] - dt or nil end
  end
  local nd = pressed.navdir
  if nd then nd.left = nd.left - dt if nd.left <= 0 then pressed.navdir = nil nd = nil end end
  local clutch = min(max(e.clutch_input or 0, 0), 1)
  for i = 1, #parts do
    local p = parts[i]
    if p.kind == "button" then
      p.push = approach(p.push, pressed[p.id] and p.travel or 0, 0.04 * dt)
      if p.id == "nav" then
        local target = nd and 0.14 or 0
        if nd then p.axis = (nd.dir == "up" and {1, 0, 0}) or (nd.dir == "down" and {-1, 0, 0}) or (nd.dir == "left" and {0, 0, -1}) or {0, 0, 1} end
        p.angle = approach(p.angle, target, 3 * dt)
      end
    elseif p.kind == "dial" then
      p.angle = approach(p.angle, -(S[p.id] - 1 - p.baked) * p.notch, 14 * dt)   -- sens horaire vu du pilote
    elseif p.kind == "roller" then
      p.angle = approach(p.angle, spin[p.id] * p.notch, 8 * dt)
    elseif p.kind == "paddle" then
      p.angle = approach(p.angle, pressed[p.id] and p.throw or 0, 2.5 * dt)
    elseif p.kind == "clutch" then
      p.angle = clutch * p.throw
    elseif p.kind == "ext" then                        -- console : la position vient de rw1_console.lua
      local x = e[p.elec] or 0
      p.angle = approach(p.angle, x * p.notch, p.speed * dt)
      p.push = approach(p.push, x * p.travel, 0.06 * dt)
    elseif p.kind == "wiper" then                      -- essuie-glace : table {position, vecteur rotation}, calculee pour suivre le verre bombe (Outils/feux_model.py)
      local x, k, q = min(max(e[p.elec] or 0, -1), 1), 1, p.table
      while k < #q - 1 and q[k + 1][1] < x do k = k + 1 end
      local u, a, b = (x - q[k][1]) / (q[k + 1][1] - q[k][1]), q[k], q[k + 1]
      local wx, wy, wz = a[2] + u * (b[2] - a[2]), a[3] + u * (b[3] - a[3]), a[4] + u * (b[4] - a[4])
      p.angle = math.sqrt(wx * wx + wy * wy + wz * wz)
      if p.angle > 1e-6 then p.axis[1], p.axis[2], p.axis[3] = wx / p.angle, wy / p.angle, wz / p.angle else p.angle = 0 end
    end
  end
end

local function buildParts(jbeamData)
  parts, wheelProp, wrapped = {}, nil, nil
  local byMesh = {}
  for _, p in pairs(v.data.props or {}) do if type(p) == "table" and p.mesh then byMesh[p.originalMesh or p.mesh] = p end end
  wheelProp = byMesh.rw1_sw_body
  if not wheelProp then return end
  local list = {}
  for _, q in ipairs(jbeamData.parts or {}) do list[#list + 1] = q end
  for _, k in ipairs({"rw1_console", "rw1_cabin", "rw1_fire", "rw1_lights"}) do   -- pieces "ext" et essuie-glace
    for _, q in ipairs((v.data[k] or {}).parts or {}) do list[#list + 1] = q end
  end
  for _, q in ipairs(list) do
    local prop = byMesh[q.mesh]
    if prop and prop.pid then
      local ax = vec3(q.axis[1], q.axis[2], q.axis[3])
      ax:normalize()
      prop.rotation, prop.translation = {x = 0, y = 0, z = 0}, {x = 0, y = 0, z = 0}
      parts[#parts + 1] = {prop = prop, kind = q.kind, id = q.id, pivot = q.pivot, axis = {ax.x, ax.y, ax.z}, dir = q.dir or AHEAD, notch = rad(q.notch or 0), throw = rad(q.throw or 0), travel = q.travel or 0, baked = q.baked or 0, fixed = q.fixed, elec = q.elec, table = q.table, speed = q.speed or 10, angle = 0, push = 0}
    end
  end
  local pos = {}
  for _, n in pairs(v.data.nodes) do pos[n.cid] = vec3(n.pos) end
  local o = pos[wheelProp.idRef]
  local nx, ny = pos[wheelProp.idX] - o, pos[wheelProp.idY] - o
  local nz = ny:cross(nx) nz:normalize()
  local yz, zx, xy = ny:cross(nz), nz:cross(nx), nx:cross(ny)
  local k = 1 / nx:dot(yz)
  axisLen = {nx:length(), ny:length(), 1}
  toProp = {yz.x * k, yz.y * k, yz.z * k, zx.x * k, zx.y * k, zx.z * k, xy.x * k, xy.y * k, xy.z * k}
end

-- ------------------------------------------------------------------ boucle
local function updateGFX(dt)
  clock = clock + dt
  if (electrics.values.rw1_ws_lost or 0) ~= lostApplied then lostApplied = electrics.values.rw1_ws_lost or 0 applyTC() end
  if dirty then dirty = false applyAll() end
  local e = electrics.values
  runTime = (e.rpm or 0) > 900 and runTime + dt or 0
  if toast then toast.left = toast.left - dt if toast.left <= 0 then toast = nil end end
  if markTime then
    local before = markTime
    markTime = markTime + dt
    if before < 0.8 and markTime >= 0.8 then show("START / FINISH LINE", C.lap and C.lap.setBeacon() and "SET HERE" or "NOT SET") end
  end
  if box and flag("rw1_pit") then boxSeen = true elseif box and boxSeen then box, boxSeen = false, false end
  if C.lap and C.lap.onLap then
    local l = C.lap.onLap
    C.lap.onLap = nil
    show(l.best and "BEST LAP" or "LAP " .. l.count, clockText(l.time))
  end
  if C.prep and C.prep.event then
    local ev = C.prep.event
    C.prep.event = nil
    if flag("rw1_garage") or ev[1] == "GARAGE WARM-UP" and ev[2] == "ON" then neutral = neutral or {left = 3, wait = 0} setPage(5) end
    show(ev[1], ev[2])
  end
  -- pied au plancher avec une cartographie reduite : le dire clairement, sinon la voiture semble en panne
  local ecu = C.ecu and C.ecu.getState()
  mapWarn = ecu and (ecu.map == 4 or ecu.map == 6) and (e.throttle or 0) > 0.9 and mapWarn + dt or 0
  if mapWarn > 4 then
    mapWarn = -16
    guihooks.message(string.format("ENGINE MAP %s: power limited to %d kW. Alt+1 / Ctrl+1 to change", ecu.mapName, round(ecu.capKW)), 5, "rw1_map")
  end
  updateNeutral(dt)
  updateLights()
  updateParts(dt)
  sendZones(dt)
  screenTimer = screenTimer + dt
  if screenTimer > 0.065 then              -- 15 images par seconde : moins de memoire et de calcul pour le processus d'affichage
    local elapsed = screenTimer
    screenTimer = 0
    clock = clock + elapsed
    checkAlarms()
    if screen and playerInfo.anyPlayerSeated and e.rw1_screen_on == 1 then
      sendScreen()
      silent = silent + elapsed
      if alive and silent > 15 and restarts < 2 then
        alive, silent, restarts = false, 0, restarts + 1
        e.rw1_display_fail = 1
        screen = require("htmlTexture").new("@rw1_wheel_screen", PAGE_URL, 1024, 600, 15)
        guihooks.message("Wheel display restarted (computer memory full?)", 6, "rw1_wheel")
      end
    end
  end
end

local function reset()
  pressed, toast, neutral, markTime = {}, nil, nil, nil
  alarms, acked, box, boxSeen, editing = {}, {}, false, false, false
  beeped, nextBeep = {}, 0
  runTime, lastGear, dirty = 0, electrics.values.gearIndex or 0, true
  electrics.values.rw1_one = 1
  for _, p in ipairs(parts) do p.push = 0 end
end

local function init(jbeamData)
  electrics.values.rw1_one = 1
  S.launch = jbeamData.launchRPM or S.launch
  S.strat = jbeamData.strat or S.strat
  C = {limitRPM = 9000, fault = {}}
  screen = nil
  if jbeamData.screen ~= false then
    screen = require("htmlTexture").new("@rw1_wheel_screen", PAGE_URL, 1024, 600, 15)
    alive, silent, restarts = false, 0, 0
  end
end

local function initSecondStage(jbeamData)
  C.ecu, C.art, C.pit, C.warm = ctl("rw1_ecu"), ctl("rw1_artiglio"), ctl("rw1_pit"), ctl("rw1_engineWarmup")
  C.start, C.jacks, C.lap = ctl("rw1_startSequence"), ctl("rw1_airJacks"), ctl("rw1_lap")
  C.stall, C.limp = ctl("rw1_antistall"), ctl("rw1_limphome")
  C.prep, C.faults = ctl("rw1_prep"), ctl("rw1_faults")
  C.tc, C.torque, C.brake = ctl("tractionControl"), ctl("motorTorqueControl"), ctl("brakeControl")
  C.mgu, C.tank = powertrain.getDevice("rw1_mguF"), energyStorage.getStorage("mainTank")
  local engine = powertrain.getDevice("mainEngine")
  if engine and engine.revLimiterRPM then C.limitRPM = engine.revLimiterRPM end
  diff = powertrain.getDevice("differential_R")
  bars = {}
  for _, t in pairs(v.data.torsionbars or {}) do
    if t.name == "arb_F" then bars.arbF = t elseif t.name == "arb_R" then bars.arbR = t end
  end
  for _, n in pairs(v.data.nodes) do if n.name == "bhL" then clickNode = n.cid end end
  -- point de depart = reglages choisis dans le menu du vehicule
  if C.art then
    local a = C.art.getState()
    S.bias = min(max(round(a.bias * 200) / 2, 50), 66)
    S.art = round(a.level) + 1
  end
  if diff and diff.lsdPreload then S.preload, S.power, S.coast = round(diff.lsdPreload), round((diff.lsdLockCoef or 0) * 100), round((diff.lsdRevLockCoef or 0) * 100) end
  if C.pit then local p = C.pit.getState() S.pit, S.fcy = p.pitKmh, p.fcyKmh end
end

local function initLastStage(jbeamData)
  buildParts(jbeamData or v.data.rw1_wheel or {})
  setupZones((jbeamData or {}).zones or (v.data.rw1_wheel or {}).zones)
  reset()
end

M.init = init
M.initSecondStage = initSecondStage
M.initLastStage = initLastStage
M.reset = reset
M.updateGFX = updateGFX
M.press = press
M.screenAlive = function() alive, silent = true, 0 electrics.values.rw1_display_fail = 0 end
M.turn = turn
M.nav = nav
M.warmup = function() if C.prep then C.prep.toggle() end end
M.openPage = setPage
M.getSettings = function() return S, page, row, editing end

return M
