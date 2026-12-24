-- RW1 : console a droite du volant (Raceware). Donne les ordres, ne regle rien elle-meme :
--   mise en route -> rw1_startSequence ; haute tension, chauffe, pages et luminosite de l'ecran, antiroulis, N, radio -> rw1_wheel ; feux -> electrics (jeu) ;
--   limiteurs de secours -> rw1_pit ; crics -> rw1_airJacks ; chargeur -> rw1_power ; tour de formation -> rw1_prep ; ligne de chrono -> rw1_lap.
-- Les leviers et boutons montrent l'etat REEL : ils bougent aussi quand la commande vient d'une touche (V, clignotants, feux...).
-- Valeurs publiees : rw1_c_* = position d'une piece (animee par rw1_wheel.lua), rw1_k_* = touche ou bouton enfonce, rw1_cl_* = voyant (0 eteint, 0.4 veille, 1 allume),
--   rw1_wiper 0 a 3 et rw1_fan 0 a 3 : pour l'essuie-glace et la ventilation.
-- Pieces, zones et commandes : rw1_console.jbeam et rw1_console.interaction.json, ecrits par Outils/console_model.py. Textes visibles en anglais (mod public).
local M = {}
M.type = "auxiliary"
M.defaultOrder = 1021

local min, max, abs = math.min, math.max, math.abs
local C = {}
local held = {}                                 -- boutons enfonces
local wiper, fan = 0, 0
local night, wipeOnce, clock = false, 0, 0
local nightAsked                                        -- choix du pilote ; nil = automatique (allume quand il fait nuit)
local guard = {ign = {left = 0}, hv = {left = 0}}      -- capuchons
local KEYS = {"tl", "haz", "tr", "rain", "wipe", "night", "jack", "chg", "p1", "p3", "p4", "p5", "p6", "p7", "p8", "p9", "lim", "fcy", "neu", "rad",
  "pitm", "warm", "form", "log", "lap", "dash"}      -- 20 touches du clavier, puis 6 boutons ronds
local PAGE = {p1 = 1, p3 = 3, p4 = 4, p5 = 5, p6 = 6, p7 = 7, p8 = 8, p9 = 9}
local pitMode, savedHV = false, true
local clickNode
local PIT_ON, PIT_OFF = 5, 25                   -- m/s : vitesse maxi pour l'armer, vitesse qui l'annule (90 km/h)
local TEXT = {lights = {"OFF", "LOW BEAM", "HIGH BEAM"}, wiper = {"OFF", "INTERMITTENT", "SLOW", "FAST"}, fan = {"OFF", "1", "2", "3"}}

local function art() return C.art and C.art.getState().fitted and C.art or nil end
local function flag(n) local x = electrics.values[n] return x == true or (type(x) == "number" and x > 0) end
local function say(a, b) guihooks.message(a .. ": " .. b, 2, "rw1_console") end
local function click()
  if clickNode then obj:playSFXOnceCT("file:>art>sound>rw1>rw1_clic.wav", clickNode, 0.5, 1, 0, 0) end
end

-- interrupteur general, LMH 14.3.1 : P0 tout coupe, P1 courant mis sans pouvoir avancer, P2 pret a rouler
local function masterPos()
  if not flag("rw1_sw_battery") then return 0 end
  return flag("rw1_sw_ign") and 2 or 1
end

local function master(d)
  if not C.start then return end
  local p = masterPos()
  if d > 0 and p < 2 then
    if p == 0 then C.start.toggleBattery() else C.start.toggleIgnition() end
  elseif d < 0 and p > 0 then
    if p == 2 then C.start.toggleIgnition() else C.start.toggleBattery() end
  else
    return
  end
  click()
  say("MASTER", "P" .. p + (d > 0 and 1 or -1))
end

local function setPitMode(on)
  if on == pitMode then return end
  if on and abs(electrics.values.airspeed or 0) > PIT_ON then say("PIT MODE", "TOO FAST") return end
  pitMode = on
  local a = art()
  if a then
    if on then
      savedHV = a.getState().hv
      a.setHV(false)
    elseif savedHV then
      a.setHV(true)
    end
  end
  if on and C.wheel and C.wheel.openPage then C.wheel.openPage(7) end
  say("PIT MODE", on and "ON" or "OFF")
end

local function turnSignal(side)
  if side == "L" then electrics.toggle_left_signal() else electrics.toggle_right_signal() end
  click()
end

local function rain()
  local before = flag("fog")
  electrics.toggle_fog_lights()
  say("RAIN LIGHT", before and "OFF" or "ON")
end

-- touches et boutons : l'action part a l'appui. Les commandes du volant doublees ici (PIT, FCY, N, RAD) servent de secours.
local DOWN = {
  tl = function() turnSignal("L") end,
  tr = function() turnSignal("R") end,
  haz = function() electrics.toggle_warn_signal() end,
  rain = rain,
  wipe = function() wipeOnce = 0.2 end,                 -- le balai finit toujours son aller-retour (rw1_lights.lua)
  night = function() nightAsked = not night say("CONSOLE BACKLIGHT", nightAsked and "ON" or "OFF") end,
  jack = function() if C.jacks then C.jacks.toggle() else say("AIR JACKS", "NOT FITTED") end end,
  chg = function()
    if not C.power then return end
    if flag("rw1_charger") then C.power.setCharger(false) say("CHARGER", "OFF")
    elseif abs(electrics.values.airspeed or 0) < 0.5 then C.power.setCharger(true) say("CHARGER", "ON")
    else say("CHARGER", "STOP THE CAR") end
  end,
  lim = function() if C.pit then C.pit.toggle() end end,
  fcy = function() if C.pit then C.pit.toggleFCY() end end,
  neu = function() if C.wheel then C.wheel.action("n") end end,
  rad = function() if C.wheel then C.wheel.action("rad") end end,
  pitm = function() setPitMode(not pitMode) end,
  warm = function() if C.wheel then C.wheel.warmup() end end,
  form = function() if C.prep then C.prep.toggleFormation() end end,
  log = function() if C.wheel then C.wheel.action("log") end end,
  lap = function() if C.lap and C.lap.setBeacon() then say("TIMING LINE", "SET HERE") end end,
  dash = function() if C.wheel then C.wheel.restartScreen() end end
}
for k, n in pairs(PAGE) do DOWN[k] = function() if C.wheel then C.wheel.openPage(n) end end end

local function hold(name, down)
  if (held[name] or false) == down then return end
  held[name] = down or nil
  if not down or not DOWN[name] then return end
  if name ~= "tl" and name ~= "tr" then click() end      -- turnSignal fait deja son clic
  DOWN[name]()
end

local function press(name)
  click()
  if name == "batt" then
    if C.start then C.start.toggleBattery() end
  elseif name == "rain" then
    rain()
  end
end

local function turn(name, d)
  if name == "lights" then
    local s = min(max((electrics.values.lights_state or 0) + d, 0), 2)
    electrics.setLightsState(s)
    say("LIGHTS", TEXT.lights[s + 1])
  elseif name == "wiper" then
    wiper = min(max(wiper + d, 0), 3)
    say("WIPER", TEXT.wiper[wiper + 1])
  elseif name == "fan" then
    fan = min(max(fan + d, 0), 3)
    say("FAN", TEXT.fan[fan + 1])
  elseif name == "bright" then
    if C.wheel then C.wheel.turn("bright", d) end      -- le volant fait le clic et le message
    return
  else
    return
  end
  click()
end

local function arb(name, d) if C.wheel then C.wheel.turn(name, d) end end

local function updateGFX(dt)
  clock = clock + (dt or 0)
  wipeOnce = max(wipeOnce - (dt or 0), 0)
  local e = electrics.values
  if pitMode then
    if abs(e.airspeed or 0) > PIT_OFF then setPitMode(false)
    elseif art() and art().getState().hv then pitMode = false end        -- haute tension remise a la main : le mode est fini
  end
  local power = flag("rw1_sw_battery") and (e.ignitionLevel or 0) > 0
  local running = (e.rpm or 0) > 900
  local starter = flag("rw1_starter")

  -- positions
  e.rw1_c_master = masterPos() - 1
  e.rw1_c_batt = flag("rw1_sw_battery") and 1 or -1
  e.rw1_c_water = flag("rw1_sw_water") and 1 or -1
  e.rw1_c_fuel = flag("rw1_sw_fuel") and 1 or -1
  e.rw1_c_ign = flag("rw1_sw_ign") and 1 or -1
  e.rw1_c_hv = art() and art().getState().hv and 1 or -1
  e.rw1_c_rain = flag("fog") and 1 or -1
  e.rw1_c_lights = (e.lights_state or 0) - 1
  e.rw1_c_wiper, e.rw1_c_fan = wiper - 1.5, fan - 1.5
  local hazard = flag("hazard_enabled")
  e.rw1_c_turn = hazard and 0 or flag("signal_left_input") and -1 or flag("signal_right_input") and 1 or 0
  e.rw1_c_start = starter and 1 or 0
  -- capuchons rouges : releves le temps de basculer l'interrupteur, puis rabattus (releves en permanence, ils cacheraient MASTER et FUEL)
  for k, g in pairs(guard) do
    local s = e["rw1_c_" .. k]
    if g.state and g.state ~= s then g.left = 1.2 end
    g.state, g.left = s, max(g.left - (dt or 0), 0)
    e["rw1_c_" .. k .. "c"] = g.left > 0 and 1 or 0
  end
  for _, k in ipairs(KEYS) do e["rw1_k_" .. k] = held[k] and 1 or 0 end
  local page = 0
  if C.wheel then
    local s, p = C.wheel.getSettings()
    page = p
    e.rw1_c_arbF, e.rw1_c_arbR, e.rw1_c_bright = s.arbF - 3.5, s.arbR - 3.5, s.bright - 3
  end

  -- voyants
  -- NIGHT (v61) : retro-eclaire toutes les touches et les etiquettes, comme le volant. Automatique la nuit, la touche force allume ou eteint.
  if nightAsked == nil then night = flag("rw1_env_night") else night = nightAsked end
  local rest = night and 0.4 or 0
  e.rw1_con_backlight = power and night and 1 or 0
  local blink = clock % 0.5 < 0.25
  local function lamp(name, on, idle) e["rw1_cl_" .. name] = not power and 0 or on and 1 or idle or 0 end
  lamp("batt", true)
  lamp("water", flag("rw1_sw_water"))
  lamp("fuel", flag("rw1_sw_fuel"))
  lamp("ign", flag("rw1_sw_ign"))
  lamp("hv", flag("rw1_hv_on"))
  lamp("rain", flag("fog"), rest)
  lamp("start", flag("rw1_sw_ign") and not running, 0.4)
  lamp("warm", flag("rw1_garage"), rest)
  lamp("form", flag("rw1_formation"), rest)
  lamp("pitm", pitMode, rest)
  lamp("haz", flag("hazard"), rest)
  lamp("tl", flag("signal_L") or flag("hazard"), rest)
  lamp("tr", flag("signal_R") or flag("hazard"), rest)
  lamp("wipe", held.wipe, rest)
  lamp("night", night, rest)
  lamp("jack", flag("rw1_airjack"), rest)
  lamp("chg", flag("rw1_charger"), rest)
  for k, n in pairs(PAGE) do lamp(k, page == n, rest) end
  if flag("rw1_faults") and page ~= 9 then lamp("p9", blink, rest) end
  lamp("lim", flag("rw1_pit"), rest)
  lamp("fcy", flag("rw1_fcy") and blink, rest)
  lamp("neu", (e.gearIndex or 0) == 0 and running, rest)
  for _, k in ipairs({"rad", "log", "lap", "dash"}) do lamp(k, held[k], rest) end
  local m = masterPos()
  for i = 0, 2 do lamp("m" .. i, m == i) end
  e.rw1_cl_m0 = m == 0 and 0.4 or 0                       -- P0 : temoin seul, alimente en permanence
  e.rw1_wiper, e.rw1_fan = power and ((held.wipe or wipeOnce > 0) and max(wiper, 2) or wiper) or 0, power and fan or 0
  e.rw1_pitmode = pitMode and 1 or 0
end

local function reset()
  held, wiper, fan, pitMode, savedHV = {}, 0, 0, false, true
  night, wipeOnce, clock = false, 0, 0
  nightAsked = nil
  guard = {ign = {left = 0}, hv = {left = 0}}
end

local function initSecondStage()
  local c = controller.getController
  C = {start = c("rw1_startSequence"), art = c("rw1_artiglio"), wheel = c("rw1_wheel"),
    pit = c("rw1_pit"), jacks = c("rw1_airJacks"), power = c("rw1_power"), prep = c("rw1_prep"), lap = c("rw1_lap")}
  for _, n in pairs(v.data.nodes) do if n.name == "bhL" then clickNode = n.cid end end
  reset()
end

M.init, M.initSecondStage, M.reset, M.updateGFX = nop, initSecondStage, reset, updateGFX
M.master, M.hold, M.press, M.turn, M.turnSignal, M.arb = master, hold, press, turn, turnSignal, arb
return M
