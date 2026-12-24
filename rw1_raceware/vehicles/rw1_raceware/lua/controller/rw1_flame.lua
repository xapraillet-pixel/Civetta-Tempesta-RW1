-- RW1 : flammes d'echappement (Raceware). Le melange non brule s'allume a la sortie : lever de pied, passage de rapport sous charge, rupteur, frein moteur a haut regime.
-- v63 : vraies particules de feu du jeu (celles de ses propres voitures), relancees pendant toute la detonation : la flamme bouge, garde sa couleur orange et s'eteint toute seule.
--       Chacune vit 20 a 40 ms ; le jeu n'en lance qu'une par detonation, trop bref pour y voir une flamme. Les anciens modeles plats sont supprimes. Une lampe orange suit.
-- v65 : au clavier le jeu relache la pedale en 0,28 s, et la charge etait oubliee en 0,05 s : la flamme ne partait jamais. La charge est maintenant gardee 0,6 s, et la flamme dure plus longtemps.
-- v62 : pas en burn (roues qui patinent), rupteur beaucoup plus calme.
-- v61 : jamais a l'arret ni au point mort (rapport engage et plus de 30 km/h), et moins souvent.
-- Branche dans rw1_exhaust.jbeam par Outils/flammes_model.py. Rien ici ne touche au moteur ni au son.
local M = {}
M.type = "auxiliary"
M.defaultOrder = 1026

local max, random = math.max, math.random
local engine
local side = {L = {left = 0}, R = {left = 0}}            -- left : temps restant ; size : 1 a 4 ; swap : prochain changement d'image
local queue = {}
local clock, lastThrottle, load, lastGear, lift, limiter = 0, 0, 0, 0, 0, 0
local hold = 0                                          -- s pendant lesquelles la derniere charge compte encore
local limitRPM = 9000
-- particules du jeu : 61, 62, 63 langues de feu orange, 65 halo ; {type, vitesse de sortie en m/s}. La 64 (bleue) est blanche et violette de pres : pas utilisee.
local FIRE = {
  {{65, 5}, {61, 9}},
  {{65, 6}, {61, 9}, {62, 15}},
  {{65, 7}, {61, 9}, {62, 15}, {63, 21}, {61, 24}},
}
local TICK = 0.012                                      -- s entre deux salves
local VMIN = 8.3                                        -- m/s

local function pop(delay, size, only) queue[#queue + 1] = {t = clock + delay, size = size, side = only} end

local function light(s, size)
  s.left, s.size, s.swap = 0.08 + 0.06 * size + 0.05 * random(), size, 0
end

-- sortie arrachee : plus de flamme (distance a la boite comparee a l'origine)
local function attached(s)
  if not s.ref then return true end
  local d = obj:nodeLength(s.node, s.ref)
  s.len = s.len or d                                    -- premiere flamme : la voiture est entiere
  return d < s.len + 0.12
end

local function draw(name, s, dt)
  local e = electrics.values
  if s.left <= 0 then
    e["rw1_flame_" .. name] = 0
    return
  end
  s.left, s.swap = s.left - dt, s.swap - dt
  if s.swap <= 0 then
    s.swap = TICK
    if not s.node or not s.from or not attached(s) or obj:inWater(s.node) then s.left = 0 return end
    local list = FIRE[s.left < 0.03 and 1 or math.min(s.size, 3)]       -- la flamme se retracte avant de s'eteindre
    for _, q in ipairs(list) do obj:addParticleByNodesRelative(s.node, s.from, -q[2] * (0.75 + 0.5 * random()), q[1], 0, 1) end
    s.glow = 0.3 * #list / 5 + 0.7 * (0.6 + 0.4 * random()) * math.min(s.size, 3) / 3
  end
  e["rw1_flame_" .. name] = s.glow or 0
end

local function updateGFX(dt)
  local e = electrics.values
  clock = clock + dt
  local rpm = (engine.outputAV1 or 0) * 9.549
  local throttle = e.throttle or 0
  local on = rpm > 2500 and (engine.ignitionCoef or 1) > 0 and not engine.isDisabled and (engine.remainingFuelRatio or 1) > 0
  local gear = e.gearIndex or 0
  local v = e.airspeed or 0
  on = on and gear > 0 and v > VMIN and (e.wheelspeed or v) < v * 1.6 and (e.rw1_electric or 0) <= 0
  if on then
    -- passage de rapport sous charge : une detonation franche des deux cotes
    if gear ~= lastGear and gear > 1 and lastGear > 0 and rpm > 5000 then
      if gear > lastGear and load > 0.7 and random() < 0.6 then pop(0.02, 2) elseif gear < lastGear and random() < 0.6 then pop(0.03, 2) end
    end
    -- lever de pied : une grande flamme puis quelques claquements
    if throttle < 0.15 and load > 0.6 and rpm > 5500 and lift <= 0 then
      lift = 1.5
      pop(0.05, rpm > 7500 and 3 or 2)
      for i = 1, random(0, 2) do pop(0.12 + 0.17 * i + 0.1 * random(), random(1, 2), random() < 0.5 and "L" or "R") end
    end
    -- rupteur : petites flammes serrees
    if rpm > limitRPM * 0.992 and throttle > 0.5 then
      limiter = limiter - dt
      if limiter <= 0 then limiter = 0.22 + 0.25 * random() pop(0, random(1, 2), random() < 0.5 and "L" or "R") end
    end
    -- frein moteur a haut regime : un claquement de temps en temps
    if throttle < 0.05 and rpm > 5500 and random() < 0.4 * dt then pop(0, random(1, 2), random() < 0.5 and "L" or "R") end
  end
  lift = max(lift - dt, 0)
  if throttle >= load then load, hold = throttle, 0.6 else hold = hold - dt if hold <= 0 then load = max(load - dt / 0.25, throttle) end end
  lastThrottle, lastGear = throttle, gear
  for i = #queue, 1, -1 do
    local q = queue[i]
    if clock >= q.t then
      table.remove(queue, i)
      if on then
        if q.side then light(side[q.side], q.size) else light(side.L, q.size) light(side.R, q.size) end
      end
    end
  end
  draw("L", side.L, dt)
  draw("R", side.R, dt)
end

local function reset()
  hold = 0
  queue, clock, lastThrottle, load, lastGear, lift, limiter = {}, 0, 0, 0, 0, 0, 0
  for n, s in pairs(side) do
    s.left, s.size, s.swap, s.glow, s.len = 0, 1, 0, 0, nil
    electrics.values["rw1_flame_" .. n] = 0
  end
  electrics.values.rw1_one = 1
end

local function init()
  engine = powertrain.getDevice("mainEngine")
  local by = {}
  for _, n in pairs(v.data.nodes or {}) do if n.name then by[n.name] = n end end
  for c, s in pairs(side) do
    c = c:lower()
    local a, b, g = by["exb4" .. c], by["exb3" .. c], by["gb_c2" .. c]
    s.node, s.from = a and a.cid, b and b.cid
    s.ref = a and g and g.cid
  end
  if not engine then M.updateGFX = nop end
  if engine and engine.revLimiterRPM then limitRPM = engine.revLimiterRPM end
  reset()
end

M.init, M.reset, M.updateGFX, M.initLastStage = init, reset, updateGFX, reset
M.pop = function(size) pop(0, size or 3) end
return M
