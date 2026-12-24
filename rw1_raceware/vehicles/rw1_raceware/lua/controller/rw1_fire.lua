-- RW1 : circuit d'extinction et coupe-circuit exterieurs (Raceware). LMH 14.2 et 14.16.1, dessin 10.
-- Une bouteille, 3 buses (1 habitacle, 2 moteur), un seul tir : il coupe la voiture. Elle peut redemarrer des que la bouteille est vide (10 s, essai du 23/12/2026) ; la bouteille reste vide jusqu'a la remise a zero.
-- Le produit sort des noeuds des buses (rw1_fire.jbeam). Il refroidit et eteint l'habitacle et le compartiment moteur ; les roues, hors de portee, continuent de bruler.
-- Coupe-circuit : point mort, embrayage ouvert, tout le courant coupe. On peut ensuite remettre le contact.
-- Valeurs publiees : rw1_ksw_L/R/in, rw1_ext_L/R/in (positions), rw1_fire_press (1 plein, 0 vide), rw1_fire_armed, rw1_fire_empty (voyants, pile propre), rw1_fire_flow (debit 0 a 1).
local M = {}
M.type = "auxiliary"
M.defaultOrder = 1023

local max, exp = math.max, math.exp
local DURATION, REACH = 10, 1.7                 -- duree de decharge (s, choisie) ; portee autour d'une buse (m)
local PARTICLE = 48                             -- celle de l'extincteur du jeu (lua/vehicle/fire.lua)
local game = fire                               -- module feu du jeu (notre fonction de tir s'appelle discharge)
local nozzles, targets = {}, {}
local start, soundNode
local hiss = {playing = false}
local fired, timer, puff, clutchOpen = false, 0, 0, false

local function click(vol)
  if soundNode then obj:playSFXOnceCT("file:>art>sound>rw1>rw1_clic.wav", soundNode, vol or 0.6, 0.8, 0, 0) end
end

local function neutral()
  local m = controller.mainController
  if m and m.shiftToGearIndex then m.shiftToGearIndex(0) end
  electrics.values.clutchOverride, clutchOpen = 1, true
end

local function kill(side, on)
  electrics.values["rw1_ksw_" .. side] = on and 1 or 0
  if not on then return end
  click()
  neutral()
  electrics.setIgnitionLevel(0)                 -- le bouton est enfonce : rw1_startSequence.lua coupe tout, batterie comprise
end

local function discharge(side)
  electrics.values["rw1_ext_" .. side] = 1      -- les anneaux exterieurs restent tires
  click()
  if fired then
    guihooks.message("Fire extinguisher: bottle already empty", 4, "rw1_fire")
    return
  end
  fired, timer, puff = true, 0, 0
  neutral()
  if start and start.lockout then start.lockout() else electrics.setIgnitionLevel(0) end
  guihooks.message("FIRE EXTINGUISHER DISCHARGED: engine cut, restart possible in 10 seconds", 8, "rw1_fire")
end

local function release()
  electrics.values.rw1_ext_in = 0
end

local function sound(flow)
  if not hiss.id then return end
  if flow > 0 and not hiss.playing then
    obj:cutSFX(hiss.id) obj:playSFX(hiss.id) hiss.playing = true
  elseif flow <= 0 and hiss.playing then
    obj:stopSFX(hiss.id) hiss.playing = false
  end
  if hiss.playing then obj:setVolumePitch(hiss.id, 0.55 * flow, 0.7 + 0.3 * flow) end
end

local function updateGFX(dt)
  local e = electrics.values
  local flow = 0
  if fired and timer < DURATION then
    timer = timer + dt
    flow = max(1 - timer / DURATION, 0)
    if timer >= DURATION then
      if start and start.unlock then start.unlock() end
      guihooks.message("Fire extinguisher empty: the car can be restarted", 5, "rw1_fire")
    end
    puff = puff - dt
    if puff <= 0 then
      puff = 0.04
      for _, n in ipairs(nozzles) do
        obj:addParticleByNodesRelative(n.cid, n.from, -(1 + 5 * flow), PARTICLE, 0.35, flow > 0.4 and 2 or 1)
      end
    end
    local env = obj:getEnvTemperature() - 273.15
    local k = exp(-dt / 0.6)
    for _, cid in ipairs(targets) do
      local node = game.flammableNodes[cid]
      if node then
        node.intensity = 0
        if node.temperature > env then node.temperature = env + (node.temperature - env) * k end
      end
    end
  end
  sound(flow)
  if clutchOpen and (e.ignitionLevel or 0) > 0 and (e.rw1_ksw_L or 0) + (e.rw1_ksw_R or 0) + (e.rw1_ksw_in or 0) == 0 then
    e.clutchOverride, clutchOpen = nil, false   -- contact remis : l'embrayage est rendu au pilote
  end
  e.rw1_fire_flow = flow
  e.rw1_fire_press = fired and max(1 - timer / DURATION, 0) or 1
  e.rw1_fire_armed, e.rw1_fire_empty = fired and 0 or 1, fired and 1 or 0
end

local function reset()
  fired, timer, puff = false, 0, 0
  local e = electrics.values
  if clutchOpen then e.clutchOverride, clutchOpen = nil, false end
  for _, k in ipairs({"rw1_ksw_L", "rw1_ksw_R", "rw1_ksw_in", "rw1_ext_L", "rw1_ext_R", "rw1_ext_in"}) do e[k] = 0 end
end

local function init(jbeamData)
  local byName, pos = {}, {}
  for _, n in pairs(v.data.nodes) do
    pos[n.cid] = n.pos
    if n.name then byName[n.name] = n.cid end
  end
  nozzles, targets = {}, {}
  for _, q in ipairs(jbeamData.nozzles or {}) do
    if byName[q.node] and byName[q.from] then nozzles[#nozzles + 1] = {cid = byName[q.node], from = byName[q.from]} end
  end
  if #nozzles == 0 then log("E", "rw1_fire", "buses introuvables") end
  soundNode = nozzles[1] and nozzles[1].cid
  local wheel = {}
  for _, n in pairs(v.data.nodes) do if n.wheelID then wheel[n.cid] = true end end
  for _, w in pairs(wheels and wheels.wheels or {}) do
    if w.node1 and w.node2 then wheel[w.node1], wheel[w.node2] = true, true end
  end
  for _, n in pairs(v.data.nodes) do
    if n.flashPoint and not wheel[n.cid] then
      for _, z in ipairs(nozzles) do
        local a, b = n.pos, pos[z.cid]
        if (a.x - b.x) ^ 2 + (a.y - b.y) ^ 2 + (a.z - b.z) ^ 2 < REACH * REACH then targets[#targets + 1] = n.cid break end
      end
    end
  end
  reset()
end

local function initSecondStage()
  start = controller.getController("rw1_startSequence")
end

local function initSounds()
  if soundNode then hiss.id = obj:createSFXSource2("art/sound/rw1/rw1_extincteur.wav", "AudioDefaultLoop3D", "", soundNode, 0) end
end

local function resetSounds()
  if hiss.playing then obj:stopSFX(hiss.id) end
  hiss.playing = false
end

M.init, M.initSecondStage, M.reset, M.updateGFX = init, initSecondStage, reset, updateGFX
M.initSounds, M.resetSounds = initSounds, resetSounds
M.kill, M.fire, M.release = kill, discharge, release
return M
