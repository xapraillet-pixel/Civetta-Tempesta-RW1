-- RW1 - crics pneumatiques embarques (4 verins). Air comprime reel : pressions, debits et volumes calcules a 2000 Hz.
-- Pistolet branche : l'air traverse la ligne prise au flanc droit, pres de la prise d essence -> verin AR gauche -> AR droit -> AV droit -> AV gauche.
-- Pistolet retire : la ligne se vide, la soupape d'echappement rapide de chaque verin s'ouvre, les quatre retombent ensemble.
-- La force vient de la pression sur le piston (poutres |PRESSURED du jeu). Reserve d'air infinie (bouteilles du stand).
-- Cotes et circuit : Outils/airjacks_layout.py. Le simulateur Outils/sim_airjacks.py execute la partie CORE ci-dessous.
local M = {}
M.type = "auxiliary"
M.defaultOrder = 1000

local min, max, abs, sqrt = math.min, math.max, math.abs, math.sqrt

-- BEGIN CORE
local ATM = 101325
local RT = 287 * 293

-- debit massique (kg/s) d'un orifice ; bloque a la vitesse du son quand la pression chute de plus de 47 %
local function flow(cda, p1, p2)
  local r = p2 / p1
  if r >= 1 then
    return 0
  end
  local psi = 0.6847
  if r > 0.98 then
    psi = 0.2617 * (1 - r) / 0.02
  elseif r > 0.528 then
    psi = sqrt(7 * (r ^ 1.42857 - r ^ 1.71429))
  end
  return cda * p1 * psi / sqrt(RT)
end

-- masse echangee pendant dt entre deux volumes, sans jamais depasser l'equilibre
local function exchange(cda, p1, v1, p2, v2, dt)
  if p1 >= p2 then
    return min(flow(cda, p1, p2) * dt, 0.5 * (p1 - p2) / (RT * (1 / v1 + 1 / v2)))
  end
  return -min(flow(cda, p2, p1) * dt, 0.5 * (p2 - p1) / (RT * (1 / v1 + 1 / v2)))
end

-- un pas de calcul. ext : sortie de chaque tige (m) ; mass : air dans chaque verin (kg)
local function step(s, c, mass, ext, plugged, dt)
  local dm = 0
  if plugged then
    dm = exchange(c.seg[1], c.supply, 1, s.node[1], c.vol[1], dt)
  else
    dm = exchange(c.open, ATM, 1, s.node[1], c.vol[1], dt)
  end
  s.node[1] = s.node[1] + dm * RT / c.vol[1]
  s.into = max(dm, 0) / dt
  s.back = max(-dm, 0) / dt
  s.used = s.used + max(dm, 0)
  s.dumped = s.dumped + max(-dm, 0)
  for i = 1, 4 do
    if i > 1 then
      dm = exchange(c.seg[i], s.node[i - 1], c.vol[i - 1], s.node[i], c.vol[i], dt)
      s.node[i - 1] = s.node[i - 1] - dm * RT / c.vol[i - 1]
      s.node[i] = s.node[i] + dm * RT / c.vol[i]
    end
    local v = c.dead + c.area[i] * max(ext[i], 0)
    local p = mass[i] * RT / v
    -- soupape d'echappement rapide : s'ouvre quand la ligne tombe sous la moitie de la pression du verin (pas avant : une secousse qui ecrase la tige la vidait en pleine montee), se referme quand l'air revient par la ligne ; pistolet retire, elle finit de vider le verin
    if (s.node[i] < 0.5 * p or (not plugged and s.node[i] < 0.985 * p)) and p > 1.01 * ATM then
      s.vent[i] = true
    elseif plugged and s.node[i] > 1.02 * p then
      s.vent[i] = false
    end
    s.out[i] = 0
    if s.vent[i] then
      dm = -min(flow(c.vent, p, ATM) * dt, max(0, 0.5 * (p - ATM) * v / RT))
      s.out[i] = -dm / dt
      s.dumped = s.dumped - dm
      mass[i] = mass[i] + dm
    elseif s.node[i] > p then
      dm = exchange(c.port[i], s.node[i], c.vol[i], p, v, dt)
      s.node[i] = s.node[i] - dm * RT / c.vol[i]
      mass[i] = mass[i] + dm
    end
    s.jack[i] = mass[i] * RT / v
  end
end

-- poussee du verin (N). Fin de course amortie, comme sur un vrai verin : dans les derniers centimetres la tige ralentit,
-- se pose doucement sur la butee mecanique, puis la poussee remonte et plaque les quatre tiges dessus
local function push(s, c, i, e, v, dt)
  local f = (s.jack[i] - ATM) * c.area[i]
  -- vitesse filtree une seule fois : avec deux filtres, le retard changeait le freinage en poussee vers 25 Hz et l'arriere tremblait en jeu
  s.slow[i] = s.slow[i] + (v - s.slow[i]) * min(dt / c.lag, 1)
  if e < c.stroke - c.cushion and s.lock[i] == 0 or e < c.stroke - c.cushion - 0.02 then
    s.lock[i] = 0
    s.base[i] = min(max(f, 2500), c.load)     -- charge portee a l'entree de l'amorti : la poussee ne saute pas
  end
  if e > c.stroke - c.cushion or s.lock[i] > 0 then
    s.lock[i] = min(s.lock[i] + c.rise * dt, c.preload)
    f = min(f, max(s.base[i] + c.gain * (c.creep - s.slow[i]), 1500) + s.lock[i])
  end
  -- secours si la butee mecanique ne tient pas
  if e > c.stroke + c.margin then
    f = f - c.stopSpring * (e - c.stroke - c.margin) - c.stopDamp * v
  end
  return max(f, 0)
end
-- END CORE

local cfg, state, mass, ext, jacks
local speed, inside, burst = {0, 0, 0, 0}, {0, 0, 0, 0}, nil
local plugged, asleep = false, true
local failed, basePort, since, watch, dragged = {}, {}, 0, 0, 0     -- pannes
local lineFailed = false
local acc = {time = 0, into = 0, back = 0, out = {0, 0, 0, 0}}
local atStop = {false, false, false, false}
local snd = {}
local rec = {left = 0, wait = 0}

local function fresh()
  state = {node = {ATM, ATM, ATM, ATM}, jack = {ATM, ATM, ATM, ATM}, vent = {false, false, false, false}, out = {0, 0, 0, 0}, slow = {0, 0, 0, 0}, lock = {0, 0, 0, 0}, base = {3000, 3000, 3000, 3000}, into = 0, back = 0, used = 0, dumped = 0}
  mass, ext = {}, {0, 0, 0, 0}
  for i = 1, 4 do mass[i] = ATM * cfg.dead / RT end
end

local function update(dt)
  if asleep then return end
  for i = 1, 4 do
    local e = obj:getBeamLength(jacks[i].cid) - jacks[i].rest
    speed[i], ext[i] = (e - ext[i]) / dt, e
    inside[i] = min(e, cfg.stroke + 0.02)
    if e > cfg.stroke + 0.08 and plugged then burst = i end
  end
  step(state, cfg, mass, inside, plugged, dt)
  for i = 1, 4 do
    if failed[i] then mass[i], state.jack[i] = ATM * (cfg.dead + cfg.area[i] * max(inside[i], 0)) / RT, ATM end     -- verin perce : ouvert a l'air libre
  end
  acc.time, acc.into, acc.back = acc.time + dt, acc.into + state.into * dt, acc.back + state.back * dt
  local still = not plugged
  for i = 1, 4 do
    acc.out[i] = acc.out[i] + state.out[i] * dt
    obj:setBeamPressureRel(jacks[i].cid, push(state, cfg, i, ext[i], speed[i], dt) / cfg.area[i], math.huge, -1, -1)
    if state.jack[i] > 1.02 * ATM or (ext[i] > 0.004 and since < 5) then still = false end
  end
  if still then                                 -- tout est rentre et vide : plus aucun calcul
    asleep = true
    for i = 1, 4 do obj:setBeamPressureRel(jacks[i].cid, 0, math.huge, -1, -1) end
  end
end

local function say(txt)
  guihooks.message(txt, 4, "vehicle.rw1.airjacks")
end

local function once(event, node, volume)
  if event and node then obj:playSFXOnceCT(event, node, volume, 1, 0, 0) end
end

-- pannes : un verin casse perd son air et ne leve plus ; les autres continuent
local function num(i) return jacks[i].num .. " (" .. jacks[i].side .. ")" end

local function report()
  local t = {}
  for i = 1, 4 do if failed[i] then t[#t + 1] = "JACK " .. num(i) .. " FAILURE" end end
  if lineFailed then table.insert(t, 1, "AIR LINE FAILURE") end
  if #t > 0 then guihooks.message(table.concat(t, " - "), 8, "vehicle.rw1.airjacks.fail") end
  return #t
end

local function breakJack(i, why)
  if failed[i] then return end
  failed[i] = why
  if state.jack[i] > 2 * ATM then once(snd.burst, jacks[i].foot, snd.ventVolume or 0.8) end
  cfg.port[i] = 0
  mass[i] = ATM * (cfg.dead + cfg.area[i] * max(inside[i], 0)) / RT
  state.jack[i] = ATM
  electrics.values["rw1_jack" .. jacks[i].num .. "_fail"] = 1
  log("I", "rw1_airJacks", "PANNE jack " .. num(i) .. " : " .. why)
  report()
end

local function distance(a, b) return (obj:getNodePosition(a) - obj:getNodePosition(b)):length() end

local function setPlugged(on)
  if on == plugged then return end
  if on and lineFailed then report() return end
  if on and (electrics.values.rw1_pit or 0) < 1 then
    say("AIR JACKS LOCKED: turn the pit limiter on first (PIT button)")
    return
  end
  if on and abs(electrics.values.airspeed or 0) > 0.5 then
    say("AIR JACKS LOCKED: car is moving")
    return
  end
  -- un seul grand pschit quand on retire le pistolet, d'autant plus fort qu'il y a d'air dans les verins
  if not on and state then
    local air = 0
    for i = 1, 4 do air = air + max(0, mass[i] - ATM * (cfg.dead + cfg.area[i] * max(inside[i], 0)) / RT) end
    local vol = min(sqrt(air / cfg.fullAir), 1.2)
    if vol > 0.05 then for i = 1, 3, 2 do once(snd.burst, jacks[i].foot, snd.ventVolume * vol) end end
  end
  plugged = on
  if on then state.used, state.dumped = 0, 0 end
  asleep, since = false, 0
  if on then report() end
  rec.left, rec.wait = 15, 0
  once(snd.coupler, snd.inletNode, 0.7)
  say(on and "AIR JACKS: air connected, 30 bar" or "AIR JACKS: air disconnected")
end

local function toggle() setPlugged(not plugged) end

-- souffle d'un jet d'air : puissance sonore proportionnelle au debit massique, donc volume en racine du debit
local function jet(s, rate, volume)
  if not s then return end
  local x = min(sqrt(max(rate, 0) / 0.12), 1.3)
  if x > 0.12 and not s.playing then
    obj:cutSFX(s.id); obj:playSFX(s.id); s.playing = true
  elseif x <= 0.12 and s.playing then
    obj:stopSFX(s.id); s.playing = false
  end
  if s.playing then obj:setVolumePitch(s.id, volume * x, 0.85 + 0.2 * x) end
end

-- surveillance des degats, 5 fois par seconde
local function checkDamage(dt)
  watch, since = watch + dt, plugged and 0 or since + dt
  if watch < 0.2 then return end
  local fast = abs(electrics.values.airspeed or 0) > 4
  dragged = fast and dragged + watch or 0
  watch = 0
  for i = 1, 4 do
    local j = jacks[i]
    if not failed[i] then
      for k, d in ipairs(j.mountLength) do
        if abs(distance(j.mounts[2 * k - 1], j.mounts[2 * k]) - d) > 0.02 then breakJack(i, "fixation deformee") break end
      end
    end
    if not failed[i] and not asleep then
      local t, b, f = obj:getNodePosition(j.top), obj:getNodePosition(j.low), obj:getNodePosition(j.foot)
      local ax, rod = b - t, f - t
      local along = rod:dot(ax) / max(ax:dot(ax), 1e-6)
      if (rod - ax * along):length() > 0.045 then breakJack(i, "tige tordue")
      elseif dragged > 0.4 and ext[i] > 0.05 then breakJack(i, "tige trainee au sol")
      elseif not plugged and since > 2.5 and ext[i] > 0.03 then breakJack(i, "tige bloquee dehors") end
    end
  end
  if not lineFailed and abs(distance(snd.inletNode, jacks.inletRef) - jacks.inletLength) > 0.08 then
    lineFailed = true
    electrics.values.rw1_jackline_fail = 1
    log("I", "rw1_airJacks", "PANNE ligne d'air arrachee a la prise")
    if plugged then setPlugged(false) end
    report()
  end
end

local function updateGFX(dt)
  checkDamage(dt)
  local n = acc.time > 0 and 1 / acc.time or 0
  jet(snd.fill, acc.into * n, snd.fillVolume)
  if burst then
    log("E", "rw1_airJacks", "verin sorti trop loin, air coupe : " .. jacks[burst].id)
    burst = nil
    setPlugged(false)
    say("AIR JACKS: over-extension, air cut off")
  end
  for i = 1, 4 do
    acc.out[i] = 0
    local stop = ext[i] > cfg.stroke - 0.002    -- claquement en butee haute
    if stop and not atStop[i] and not asleep then once(snd.stop, jacks[i].foot, 0.5) end
    if not stop and atStop[i] and ext[i] < cfg.stroke - 0.01 then atStop[i] = false elseif stop then atStop[i] = true end
  end
  -- enregistreur pour les essais : etat des 4 verins dans beamng.log, 10 fois par seconde, 15 s apres chaque action
  if rec.left > 0 and not asleep then
    rec.left, rec.wait = rec.left - dt, rec.wait - dt
    if rec.wait <= 0 then
      rec.wait = 0.1
      local s = string.format("t=%.1f v=%.2f rapport=%s frein=%.1f", 15 - rec.left, electrics.values.airspeed or 0, tostring(electrics.values.gear), electrics.values.parkingbrake or 0)
      local o, r = obj:getPosition(), obj:getNodePosition(jacks[1].foot)
      s = s .. string.format(" patinRL=%.0f,%.0f tr/min=%.0f stands=%d", (o.x + r.x) * 1000, (o.y + r.y) * 1000, electrics.values.rpm or 0, electrics.values.rw1_pit or 0)
      for i = 1, 4 do
        local a, b, f = obj:getNodePosition(jacks[i].top), obj:getNodePosition(jacks[i].low), obj:getNodePosition(jacks[i].foot)
        s = s .. string.format(" | %s sortie=%.0fmm p=%.1fbar ecart=%.0f,%.0f,%.0f", jacks[i].id, ext[i] * 1000, (state.jack[i] - ATM) / 1e5, (f.x - b.x) * 1000, (f.y - b.y) * 1000, (f.z - b.z) * 1000)
        s = s .. string.format(" butee=%+.0f ressort=%+.0f", (obj:getBeamRestLength(jacks[i].stop) - jacks[i].stopRest) * 1000, (obj:getBeamRestLength(jacks[i].spring) - jacks[i].springRest) * 1000)
      if a.z < b.z then s = s .. " RENVERSE" end
      end
      log("I", "rw1_airJacks", s)
    end
  end
  acc.time, acc.into, acc.back = 0, 0, 0
  electrics.values.rw1_airjack = plugged and 1 or 0
  electrics.values.rw1_airjack_bar = (state.node[1] - ATM) / 1e5
end

local hasPie = false
local function buildPie()                       -- menu radial : Vehicule > Fonctions du vehicule
  if hasPie or not core_quickAccess then return end
  hasPie = true
  core_quickAccess.addEntry({
    level = "/root/playerVehicle/vehicleFeatures/",
    generator = function(entries)
      table.insert(entries, {title = plugged and "Air Jacks: Disconnect" or "Air Jacks: Connect", priority = 41, icon = "axleLift", uniqueID = "rw1_airjacks", color = plugged and "#33ff33" or nil,
        onSelect = function() controller.getControllerSafe("rw1_airJacks").toggle() return {"reload"} end})
    end
  })
end

local function reset()
  plugged, asleep = false, true
  fresh()
  lineFailed, since, watch, dragged, burst = false, 0, 0, 0, nil
  electrics.values.rw1_jackline_fail = 0
  for i = 1, 4 do
    failed[i], cfg.port[i], speed[i] = nil, basePort[i], 0
    electrics.values["rw1_jack" .. jacks[i].num .. "_fail"] = 0
  end
  for i = 1, 4 do
    atStop[i] = false
    obj:setBeamPressureRel(jacks[i].cid, 0, math.huge, -1, -1)
  end
end

local function init(jbeamData)
  cfg = {seg = jbeamData.seg, vol = jbeamData.vol, port = jbeamData.port, area = jbeamData.area, open = jbeamData.open, vent = jbeamData.vent, fullAir = jbeamData.fullAir, dead = jbeamData.dead, supply = jbeamData.supply, stroke = jbeamData.stroke, stopSpring = jbeamData.stopSpring, stopDamp = jbeamData.stopDamp, load = jbeamData.load, cushion = jbeamData.cushion, creep = jbeamData.creep, gain = jbeamData.gain, lag = jbeamData.lag, rise = jbeamData.rise, preload = jbeamData.preload, margin = jbeamData.margin}
  local cids, beams = {}, {}
  for _, n in pairs(v.data.nodes) do if n.name then cids[n.name] = n.cid end end
  for _, b in pairs(v.data.beams) do if b.name then beams[b.name] = b.cid end end
  jacks = {}
  for i = 1, 4 do
    local id = jbeamData.names[i]
    jacks[i] = {cid = beams["airjack_" .. id], foot = cids["aj" .. id .. "f"], top = cids["aj" .. id .. "t"], low = cids["aj" .. id .. "b"], id = id, rest = jbeamData.restLength}
    if not jacks[i].cid then
      log("E", "rw1_airJacks", "verin introuvable : " .. tostring(id))
      M.update, M.updateGFX, M.reset, M.initSounds = nop, nop, nop, nop
      M.toggle, M.setPlugged = nop, nop
      return
    end
  end
  local label = {RL = {3, "rear left"}, RR = {4, "rear right"}, FR = {2, "front right"}, FL = {1, "front left"}}
  local start = {}
  for _, n in pairs(v.data.nodes) do start[n.cid] = n.pos end
  local function initial(a, b) return (vec3(start[a]) - vec3(start[b])):length() end
  for i = 1, 4 do
    local j = jacks[i]
    j.num, j.side = label[j.id][1], label[j.id][2]
    j.stop, j.spring = beams["airstop_" .. j.id], beams["airspring_" .. j.id]
    j.stopRest, j.springRest = obj:getBeamRestLength(j.stop), obj:getBeamRestLength(j.spring)
    j.mounts, j.mountLength = {}, {}
    local list = jbeamData.mounts[i]
    for k = 1, #list, 2 do
      local a, b = cids[list[k]], cids[list[k + 1]]
      if a and b then
        table.insert(j.mounts, a) table.insert(j.mounts, b)
        table.insert(j.mountLength, initial(a, b))
      end
    end
    basePort[i] = cfg.port[i]
  end
  buildPie()
  fresh()
  snd.inletNode = cids[jbeamData.inletNode]
  jacks.inletRef = cids[jbeamData.inletRef]
  jacks.inletLength = initial(snd.inletNode, jacks.inletRef)
end

local function initSounds(jbeamData)
  local dir = "file:>art>sound>rw1>"            -- sons uniques ; une boucle veut un chemin de fichier normal
  local function loop(file, node)
    return node and {id = obj:createSFXSource2("art/sound/rw1/" .. file, "AudioDefaultLoop3D", "", node, 0), playing = false}
  end
  snd.fillVolume, snd.ventVolume = jbeamData.fillVolume or 0.35, jbeamData.ventVolume or 0.8
  snd.coupler, snd.stop = dir .. "rw1_air_raccord.wav", dir .. "rw1_cric_butee.wav"
  snd.fill, snd.burst = loop("rw1_air_remplissage.wav", snd.inletNode), dir .. "rw1_air_pchit.wav"
end

M.init = init
M.initSounds = initSounds
M.reset = reset
M.update = update
M.updateGFX = updateGFX
M.toggle = toggle
M.setPlugged = setPlugged

return M
