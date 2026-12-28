-- RW1 : mise en route d'une vraie voiture de course (Raceware)
-- Touche V : 1er appui = batterie seule (ecran, calculateurs). 2e appui = demarrage, tout s'enchaine :
--   batterie -> pompe a eau -> pompe a essence -> demarreur contact COUPE (pression d'huile) -> contact -> moteur
-- v18 : lancer d'abord a vide est l'usage des moteurs de course a carter sec : pas d'allumage tant que l'huile n'est pas montee.
-- Depart electrique (23/12/2026 ; LMH art. 5.3.2.3) : limiteur PIT mis, V = batterie, puis l'accelerateur fait
--   rouler la voiture sur le moteur electrique avant (rw1_artiglio.lua), V10 a l'arret et embrayage ouvert. V encore = demarrage du V10, meme en roulant.
-- v59 (comme les Hypercars) : apres quelques metres en electrique, le V10 part tout seul, voiture lancee : l'embrayage se ferme et les
--   roues arriere entrainent le moteur, sans demarreur. S'il ne prend pas (point mort, trop lent), le demarreur prend le relais.
-- V moteur tournant (ou pendant la sequence) = arret : contact, pompe a essence, puis pompe a eau apres
-- quelques secondes de post-circulation. Le coupe-circuit coupe tout d'un coup.
-- Chaque organe se commande aussi seul (rw1_start.interaction.json) : c'est ce que les interrupteurs du
-- panneau de cockpit appelleront. Sans pression d'essence, le moteur ne part pas ; pompe coupee en roulant,
-- il s'arrete quand la rampe est vide.
-- Methode : on intercale nos conditions devant setStarter / setEngineIgnition du controleur officiel, donc
-- toutes les commandes du jeu (V, menu radial, IA, missions) passent par la sequence.
-- Le moteur demarre deja tournant si le reglage du jeu "etat du vehicule a l'apparition" est sur "moteur tournant".
-- Reglages : bloc "rw1_startSequence" de rw1_engine.jbeam.
local M = {}
M.type = "auxiliary"

local max, min = math.max, math.min

local engine
local cfg = {}
local main                      -- controleur principal deja intercale
local origStarter, origIgnition
local sw = {battery = false, water = false, fuel = false, ign = false}
local pressure = 0              -- pression de rampe (bar)
local oilPressure = 0           -- pression d'huile (bar)
local seq                       -- etape en cours, nil = pas de sequence
local seqTime = 0
local coolDown = 0              -- post-circulation restante (s)
local starved = false
local pendingIgn = false         -- contact demande, applique a l'image suivante si le demarreur ne suit pas
local sounds = {}
local electric = false            -- depart electrique en cours
local clutch                      -- embrayage tenu ouvert (1), puis rendu en douceur au demarrage du V10
local wanted = false              -- V appuye : le pilote veut le V10
local rolled = 0                  -- metres parcourus en electrique
local push                        -- V10 lance par les roues : 0 a 1, fermeture de l'embrayage ; nil = demarreur
local locked = false              -- extincteur tire : plus de contact ni de demarreur tant que la bouteille se vide (rw1_fire.lua)

local function say(txt, time)
  guihooks.message(txt, time or 3, "rw1_start")
end

local function refuse()
  if locked then say("Fire system discharging: wait for the bottle to empty", 4) end
  return locked
end

local function click()
  if sounds.clickNode then obj:playSFXOnceCT(cfg.clickEvent, sounds.clickNode, cfg.clickVolume, 1, 0, 0) end
end

local function set(name, on, quiet)
  if sw[name] == on then return end
  sw[name] = on
  if not quiet then click() end
end

local function running()
  return engine.outputAV1 > engine.starterMaxAV * 1.1 and engine.ignitionCoef > 0 and not engine.isDisabled
end

local function goto_(step)
  seq, seqTime = step, 0
end

local function abort()
  if seq == "crank" or seq == "oil" then origStarter(false) end
  push = nil
  goto_(nil)
end

local function allOff()                       -- coupe-circuit
  abort()
  set("ign", false); set("fuel", false, true); set("water", false, true); set("battery", false, true)
  coolDown = 0
  origIgnition(false)
end

local function killSwitchPressed()
  local e = electrics.values
  return (e.rw1_ksw_L or 0) > 0 or (e.rw1_ksw_R or 0) > 0 or (e.rw1_ksw_in or 0) > 0
end

-- fin de chauffe au garage : V10 coupe, batterie mise et eau qui circule ; la voiture attend le depart electrique
local function standby()
  if refuse() then return end
  abort()
  coolDown, pendingIgn, wanted = 0, false, false
  set("ign", false)
  origIgnition(false)
  set("fuel", false, true); set("battery", true, true); set("water", true, true)
  electrics.values.ignitionLevel = 1
end

local function shutdown()                     -- arret normal
  abort()
  local wasOn = sw.water and running()
  set("ign", false)
  origIgnition(false)
  set("fuel", false)
  coolDown = wasOn and cfg.coolDownTime or 0
  if coolDown <= 0 then set("water", false, true); set("battery", false, true) end
end

-- ------------------------------------------------------------------ commandes officielles interceptees
local function setStarter(on)
  if on then
    if refuse() then electrics.values.ignitionLevel = 0 return end
    pendingIgn = false
    if electric and not wanted then return end   -- mode arcade : l'accelerateur ne lance pas le V10
    wanted = false
    if running() or seq then return end
    coolDown = 0
    goto_("battery")
  elseif not seq then
    origStarter(false)
  end                                         -- pendant la sequence : relacher V ne l'interrompt pas
end

local function setEngineIgnition(on)
  if on then
    if locked or (electric and not wanted) then return end
    -- le jeu appelle toujours setStarter juste apres : la sequence mettra alors le contact elle-meme
    pendingIgn = not seq and not sw.ign
    if sw.ign and not seq then origIgnition(true) end
  else
    pendingIgn = false
    if killSwitchPressed() then allOff() else shutdown() end
  end
end

local function hook()
  local m = controller.mainController
  if not m or m == main then return end
  main = m
  origStarter, origIgnition = m.setStarter, m.setEngineIgnition
  m.setStarter, m.setEngineIgnition = setStarter, setEngineIgnition
end

-- touche V : eteint -> batterie -> demarrage -> arret (22/12/2026)
local function onKeyDown()
  if refuse() then return end
  if (electrics.values.rw1_limp or 0) > 0 then              -- V pendant le retour en electrique : le pilote veut essayer le V10
    local l = controller.getController("rw1_limphome")
    if l then l.stop() end
    electrics.values.rw1_limp = 0
  end
  if seq or running() then
    electrics.setIgnitionLevel(0)
  elseif (electrics.values.ignitionLevel or 0) < 1 then
    coolDown = 0                                -- pas par setIgnitionLevel(1) : il appelle l'arret, qui recoupe la batterie
    set("water", false, true); set("battery", true)
    electrics.values.ignitionLevel = 1
    say((electrics.values.rw1_pit or 0) > 0 and "ELECTRIC DRIVE: throttle to move, press again to start the engine" or "Battery ON: press again to start the engine", 5)
  else
    wanted = true
    electrics.setIgnitionLevel(3)
  end
end

-- ------------------------------------------------------------------ interrupteurs separes (cockpit)
local function toggleBattery()
  if refuse() then return end
  if sw.battery then
    allOff()
    electrics.values.ignitionLevel = 0
  else
    set("battery", true)
    if (electrics.values.ignitionLevel or 0) < 1 then electrics.values.ignitionLevel = 1 end
  end
  say("Battery: " .. (sw.battery and "ON" or "OFF"))
end

local function toggleWater()
  if refuse() then return end
  coolDown = 0
  set("battery", true, true); set("water", not sw.water)
  say("Water pump: " .. (sw.water and "ON" or "OFF"))
end

local function toggleFuel()
  if refuse() then return end
  set("battery", true, true); set("fuel", not sw.fuel)
  say("Fuel pump: " .. (sw.fuel and "ON" or "OFF"))
end

local function toggleIgnition()
  if refuse() then return end
  abort()
  set("battery", true, true); set("ign", not sw.ign)
  origIgnition(sw.ign)
  electrics.values.ignitionLevel = sw.ign and 2 or 1
  say("Ignition: " .. (sw.ign and "ON" or "OFF"))
end

local function starterButton(on)              -- bouton maintenu
  if not on then
    if not seq then origStarter(false) end
    return
  end
  if refuse() or running() or seq then return end
  if not sw.ign then say("Starter: turn the ignition on first"); return end
  origStarter(true)
end

-- V10 lance par les roues : si ca ne prend pas, on passe au demarreur
local function starterInstead(limit)
  if push and (seqTime > limit or (electrics.values.airspeed or 0) < 2.5) then
    push = nil
    origStarter(true)
  end
end

-- ------------------------------------------------------------------ boucle
local steps = {
  battery = function()
    if (electrics.values.rw1_lv_soc or 1) < 0.1 then abort() electrics.setIgnitionLevel(0) say("12 V battery too low to crank: use GARAGE WARM-UP", 5) return end
    if push and pressure >= cfg.startPressure then goto_("oil") return end      -- voiture lancee, pompes deja en pression
    if seqTime == 0 then set("battery", true); say("Battery ON") end
    if seqTime > cfg.stepTime then goto_("water") end
  end,
  water = function()
    if seqTime == 0 then set("water", true); say("Water pump ON") end
    if seqTime > cfg.stepTime then goto_("fuel") end
  end,
  fuel = function()
    if seqTime == 0 then set("fuel", true); say("Fuel pump ON: building pressure") end
    if pressure >= cfg.startPressure and seqTime > cfg.stepTime then
      goto_("oil")
    elseif seqTime > cfg.crankTimeout then
      abort()
      electrics.setIgnitionLevel(0)
      say("No fuel pressure: empty tank?", 5)
    end
  end,
  oil = function()                            -- demarreur, contact coupe : le moteur tourne a vide jusqu'a la pression d'huile
    if seqTime == 0 then
      say(push and "Rolling start: rear wheels turning the engine" or "Cranking, ignition off: building oil pressure")
      if not push then origStarter(true) end
    end
    starterInstead(4)
    engine.ignitionCoef = 0
    if oilPressure >= cfg.oilStartPressure and seqTime > cfg.stepTime then
      goto_("ign")
    elseif seqTime > cfg.crankTimeout then
      abort()
      electrics.setIgnitionLevel(0)
      say("No oil pressure", 5)
    end
  end,
  ign = function()
    if seqTime == 0 then
      set("ign", true); origIgnition(true)
      say(string.format("Ignition ON: oil %.1f bar, fuel %.1f bar", oilPressure, pressure))
    end
    goto_("crank")
  end,
  crank = function()
    if seqTime == 0 then
      if push then engine.starterThrottleKillCoef = 1 else origStarter(true) end
    end
    starterInstead(1.5)
    if running() and engine.starterEngagedCoef == 0 then
      if push then clutch, push = 0.4, nil end
      goto_(nil)
      say("Engine started")
    elseif seqTime > cfg.crankTimeout then
      abort()
      electrics.values.ignitionLevel = 2
      say("Engine failed to start", 5)
    end
  end
}

local function pumpSound(s, on, dt, quiet)
  if not s then return end
  s.speed = on and min(s.speed + dt / s.spool, 1) or max(s.speed - dt / (s.spool * 1.5), 0)
  if s.speed > 0 and not s.playing then
    obj:cutSFX(s.id); obj:playSFX(s.id); s.playing = true
  elseif s.speed == 0 and s.playing then
    obj:stopSFX(s.id); s.playing = false
  end
  if s.playing then obj:setVolumePitch(s.id, s.volume * s.speed * quiet, s.pitch * (0.45 + 0.55 * s.speed)) end
end

-- depart electrique : batterie mise, limiteur PIT mis, V10 arrete
local function updateElectric(dt)
  local e = electrics.values
  local was = electric
  local limp = (e.rw1_limp or 0) > 0             -- retour au stand en electrique (rw1_limphome.lua)
  electric = sw.battery and not sw.ign and not seq and not wanted and not locked and coolDown <= 0 and not running()
    and ((e.rw1_pit or 0) > 0 or limp) and (e.rw1_hv_ready or 0) > 0 and (e.rw1_airjack or 0) <= 0      -- roues au sol
  if electric then
    clutch = 1
    engine.starterDisabled = true             -- le jeu (mode arcade) n'essaie plus de relancer le V10 a l'accelerateur
  elseif was then
    engine.starterDisabled = false
  end
  -- quelques metres plus loin (ou limiteur PIT enleve en roulant) : le V10 part tout seul
  local v = max(e.airspeed or 0, 0)
  if electric then rolled = rolled + v * dt end
  if electric and not limp and v > 1 then set("water", true, true); set("fuel", true, true) end      -- v83 : pompes lancees en roulant, le V10 part sans attendre (comme la Porsche 963)
  local leaving = not limp and (electric and rolled >= cfg.electricDistance and v >= cfg.pushSpeed or v > 1 and was and not electric and sw.battery and not sw.ign and not seq and not locked and (e.rw1_pit or 0) <= 0)
  if leaving and (e.gearIndex or 0) >= 0 and not engine.isDisabled and (engine.remainingFuelRatio or 1) > 0 and (e.rw1_lv_soc or 1) >= 0.1 then
    push = v >= cfg.pushSpeed and (e.gearIndex or 0) >= 1 and 0 or nil      -- trop lent : demarreur
    wanted = true
    electrics.setIgnitionLevel(3)
    electric = false
    engine.starterDisabled = false
  end
  if not electric then rolled = 0 end
  if clutch then
    if not electric and not seq then clutch = clutch - dt / 0.8 end
    if clutch <= 0 then clutch = nil end
    e.clutchOverride = clutch
  end
  e.rw1_electric = (electric or (seq and clutch)) and 1 or 0
end

local function updateGFX(dt)
  hook()
  updateElectric(dt)
  if pendingIgn then                          -- contact seul (menu radial, accelerateur en mode arcade)
    pendingIgn, coolDown = false, 0
    set("battery", true, true); set("water", true, true); set("fuel", true, true); set("ign", true)
    origIgnition(true)
  end
  if seq then
    local before = seq
    steps[seq]()
    if seq == before then seqTime = seqTime + max(dt, 1e-6) end
  end

  -- embrayage ferme en douceur. Le jeu le garde ouvert sous le ralenti : on ecrit apres lui (ce controleur passe apres le principal).
  if push and (seq == "oil" or seq == "ign" or seq == "crank") then
    push = min(push + dt / cfg.pushTime, 1)
    electrics.values.clutchRatio = push
    electrics.values.clutch = 1 - push
  end

  if coolDown > 0 then
    coolDown = coolDown - dt
    if coolDown <= 0 then set("water", false); set("battery", false, true) end
  end

  -- pression de rampe : monte vite pompe en marche, tenue par le clapet moteur arrete, bue par le moteur sinon
  local target = (sw.fuel and (engine.remainingFuelRatio or 1) > 0) and cfg.railPressure or 0
  local run = engine.outputAV1 > engine.starterMaxAV * 1.1
  local tau = target > pressure and cfg.pressureRise or (run and 0.5 or 60)
  pressure = pressure + (target - pressure) * min(dt / tau, 1)

  -- pression d'huile (pompe entrainee par le moteur) ; retombe lentement a l'arret
  local av = engine.outputAV1
  local oilTarget = av > 20 and min(3.5 + av / 200, 7) * (electrics.values.rw1_oil_factor or 1) or 0      -- usure, fuite, huile trop chaude : rw1_sensors.lua
  oilPressure = oilPressure + (oilTarget - oilPressure) * min(dt / (oilTarget > oilPressure and cfg.oilRise or 12), 1)

  -- moteur affame : on coupe la combustion sans toucher au contact
  if pressure < cfg.minPressure then
    engine.ignitionCoef = 0
    starved = true
  elseif seq == "oil" then
    engine.ignitionCoef = 0
  elseif starved then
    starved = false
    engine.ignitionCoef = sw.ign and 1 or 0
  end

  -- pompe a eau coupee, moteur tournant : l'eau ne passe plus dans les radiateurs. On rend au circuit la chaleur que
  -- le jeu vient d'evacuer par le radiateur (sauf un reste de circulation naturelle) : l'eau monte et le moteur chauffe.
  local th = engine.thermals
  local td = th and th.debugData and th.debugData.engineThermalData
  if run and not sw.water and td and th.additionalCoolantEnergyPerStep then
    th.additionalCoolantEnergyPerStep = th.additionalCoolantEnergyPerStep + max(td.energyCoolantToAir or 0, 0) * (1 - cfg.noPumpFlow)
  end

  local quiet = run and cfg.runningVolumeCoef or 1
  pumpSound(sounds.water, sw.water, dt, quiet)
  pumpSound(sounds.fuel, sw.fuel, dt, quiet)

  local e = electrics.values                  -- pour les voyants et interrupteurs du cockpit
  e.rw1_sw_battery = sw.battery and 1 or 0
  e.rw1_sw_water = sw.water and 1 or 0
  e.rw1_sw_fuel = sw.fuel and 1 or 0
  e.rw1_sw_ign = sw.ign and 1 or 0
  e.rw1_starter = (engine.starterEngagedCoef or 0) > 0 and 1 or 0
  e.rw1_fuelPressure = pressure
  e.rw1_oilPressure = oilPressure
end

-- etat de depart = reglage du jeu (0 eteint, 1 accessoires, 2 contact, 3 moteur tournant)
local function reset()
  locked, wanted = false, false
  if electric then engine.starterDisabled = false end
  if clutch then electrics.values.clutchOverride = nil end
  electric, clutch, push, rolled = false, nil, nil, 0
  goto_(nil)
  coolDown, starved, pendingIgn = 0, false, false
  local lvl = electrics.values.ignitionLevel or 3
  sw.battery, sw.water, sw.fuel, sw.ign = lvl > 0, lvl > 1, lvl > 1, lvl > 1
  pressure = lvl > 1 and cfg.railPressure or 0
  oilPressure = lvl > 2 and 4 or 0
end

local function cidOf(name)
  for _, n in pairs(v.data.nodes) do
    if n.name == name then return n.cid end
  end
end

local function init(jbeamData)
  engine = powertrain.getDevice(jbeamData.engineName or "mainEngine")
  if not engine then
    log("E", "rw1_startSequence", "moteur introuvable")
    M.updateGFX, M.reset, M.initSounds, M.initLastStage = nop, nop, nop, nop
    return
  end
  cfg.stepTime = jbeamData.stepTime or 0.45               -- s entre deux interrupteurs
  cfg.railPressure = jbeamData.railPressure or 5          -- bar
  cfg.startPressure = jbeamData.startPressure or 4.5      -- bar mini pour lancer
  cfg.oilStartPressure = jbeamData.oilStartPressure or 2  -- bar d'huile avant de mettre le contact
  cfg.oilRise = jbeamData.oilRise or 1.3                  -- s (constante de temps au demarreur)
  cfg.minPressure = jbeamData.minPressure or 2            -- bar : en dessous, plus d'injection
  cfg.pressureRise = jbeamData.pressureRise or 0.55       -- s (constante de temps)
  cfg.crankTimeout = jbeamData.crankTimeout or 8          -- s
  cfg.coolDownTime = jbeamData.coolDownTime or 4          -- s de pompe a eau apres l'arret
  cfg.electricDistance = jbeamData.electricDistance or 15  -- m en electrique avant que le V10 parte
  cfg.pushSpeed = (jbeamData.pushSpeedKmh or 22) / 3.6     -- vitesse mini pour le lancer par les roues
  cfg.pushTime = jbeamData.pushTime or 0.7                -- s pour fermer l'embrayage
  cfg.noPumpFlow = jbeamData.noPumpFlow or 0.08          -- part du refroidissement qui reste pompe a eau coupee
  cfg.runningVolumeCoef = jbeamData.runningVolumeCoef or 0.1
  cfg.clickEvent = jbeamData.clickEvent or "file:>art>sound>rw1>rw1_clic.wav"
  cfg.clickVolume = jbeamData.clickVolume or 0.8
  reset()
end

local function initSounds(jbeamData)
  sounds.clickNode = cidOf(jbeamData.clickNode or "bhL")
  local function pump(event, node, volume, pitch, spool)
    local cid = cidOf(node)
    if not cid then return end
    return {id = obj:createSFXSource2(event, "AudioDefaultLoop3D", "", cid, 0), volume = volume, pitch = pitch, spool = spool, speed = 0, playing = false}
  end
  -- v18 : sons synthetises (Outils/pompes_synth.py) ; l'ancien evenement hydraulique du jeu sonnait comme un aspirateur
  sounds.fuel = pump(jbeamData.fuelPumpEvent or "art/sound/rw1/rw1_pompe_essence.wav", jbeamData.fuelPumpNode or "ft5", jbeamData.fuelPumpVolume or 0.16, jbeamData.fuelPumpPitch or 1, 0.25)
  sounds.water = pump(jbeamData.waterPumpEvent or "art/sound/rw1/rw1_pompe_eau.wav", jbeamData.waterPumpNode or "e1l", jbeamData.waterPumpVolume or 0.12, jbeamData.waterPumpPitch or 1, 0.5)
end

local function resetSounds()
  for _, k in ipairs({"fuel", "water"}) do
    local s = sounds[k]
    if s then
      if s.playing then obj:stopSFX(s.id) end
      s.speed, s.playing = 0, false
    end
  end
end

local function initLastStage()
  hook()
  electrics.toggleIgnitionLevelOnDown = onKeyDown
  electrics.toggleIgnitionLevelOnUp = nop
end

M.init = init
M.reset = reset
M.initSounds = initSounds
M.resetSounds = resetSounds
M.initLastStage = initLastStage
M.updateGFX = updateGFX

M.blackout = function() allOff() electrics.values.ignitionLevel = 0 end      -- batterie 12 V vide
M.lockout = function() allOff() locked = true electrics.values.ignitionLevel = 0 end                                      -- extincteur tire
M.unlock = function() locked = false end                      -- bouteille vide : la voiture peut repartir
M.standby = standby
M.toggleBattery = toggleBattery
M.toggleWater = toggleWater
M.toggleFuel = toggleFuel
M.toggleIgnition = toggleIgnition
M.starterButton = starterButton

return M
