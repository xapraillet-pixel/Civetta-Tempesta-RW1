-- RW1 : partie avant (Raceware). Bande lumineuse a segments + trappe de service.
-- Bande : blanche contact mis ou phares allumes. Clignotant : le cote qui tourne s'eteint, puis se remplit en orange du bec vers l'aile, et recommence.
-- Une valeur par segment (rw1_fl_L01...) : 0 eteint, 0.4 blanc, 1 orange. La glowMap de rw1_front.jbeam choisit la matiere.
local M = {}
M.type = "auxiliary"

local N, SWEEP, OPEN_TIME, VMAX = 14, 0.24, 0.7, 3
local names, sigName = {L = {}, R = {}}, {L = "rw1_fl_signal_L", R = "rw1_fl_signal_R"}
local t = {L = 0, R = 0}
local hatch, target = 0, 0

-- casse (v61) : la tole autour du phare se plie -> la vitre se fend, le phare clignote une seconde et meurt, la bande perd des segments. Chaque cote a part.
local broken = {}
local function breaking(s, dt)
  local g = beamstate and beamstate.deformGroupDamage and beamstate.deformGroupDamage["rw1_frontlight_" .. s .. "_break"]
  local b = broken[s]
  if not b and g and g.damage > 0 then
    b = {time = 0, dead = {}}
    local first = math.random(3, 8)                       -- le bout de la bande meurt, plus quelques segments au hasard
    for i = 1, N do b.dead[i] = i >= first and i <= first + 5 or math.random() < 0.25 end
    broken[s] = b
    local beam = beamstate.deformGroupsTriggerBeam["rw1_frontlight_" .. s .. "_break"]
    beam = beam and v.data.beams[beam]
    if beam then sounds.playSoundOnceFollowNode("event:>Destruction>Vehicle>Glass>extglassbreaksound2", beam.id1, 0.6) end
  end
  if not b then return 1 end
  b.time = b.time + dt
  if b.time > 1.1 then
    if not b.off then b.off = true props.disablePropsInDeformGroup("rw1_frontlight_" .. s .. "_break") end
    return 0
  end
  return math.random() < 0.55 and 1 or 0
end

local function on(v) return v == true or (type(v) == "number" and v > 0) end

local function side(s, asked, pulse, white, dt)
  local e, n, lit = electrics.values, names[s], 0
  local quick = e.rw1_l_fcy                     -- Full Course Yellow : tout l'orange a 4 Hz, des deux cotes (rw1_lights.lua, LMH 8.3.1)
  if (e.rw1_fcy or 0) > 0 and quick then
    for i = 1, N do e[n[i]] = quick end
    e[sigName[s]], t[s] = quick, 0
    return
  end
  if asked and pulse then
    t[s] = t[s] + dt
    lit = math.min(N, math.floor(t[s] / SWEEP * N) + 1)
  else
    t[s] = 0
  end
  local rest = (white and not asked) and 0.4 or 0
  for i = 1, N do e[n[i]] = i <= lit and 1 or rest end
  e[sigName[s]] = lit / N                       -- la lampe orange qui eclaire le sol suit le remplissage
end

local function updateGFX(dt)
  local e = electrics.values
  local white = on(e.lights_state) or on(e.running) or (e.ignitionLevel or 0) >= 2
  e.rw1_fl_drl = white and 1 or 0
  side("L", on(e.signal_left_input) or on(e.hazard_enabled), on(e.signal_L) or on(e.hazard), white, dt)
  side("R", on(e.signal_right_input) or on(e.hazard_enabled), on(e.signal_R) or on(e.hazard), white, dt)

  if target > 0 and math.abs(e.airspeed or 0) > VMAX then target = 0 end     -- la voiture part : la trappe se referme
  if hatch ~= target then
    local d = dt / OPEN_TIME
    hatch = hatch < target and math.min(target, hatch + d) or math.max(target, hatch - d)
  end
  for _, s in ipairs({"L", "R"}) do
    local live, b = breaking(s, dt), broken[s]
    e["rw1_fl_broken_" .. s] = b and 1 or 0
    e["rw1_fl_drl_" .. s] = e.rw1_fl_drl * live
    e["rw1_fl_low_" .. s] = (on(e.highbeam) and 1 or on(e.lowbeam) and 0.49 or 0) * live
    e["rw1_fl_high_" .. s] = (on(e.highbeam) and 1 or 0) * live
    if b then for i = 1, N do if b.dead[i] then e[names[s][i]] = 0 elseif live == 0 and b.time < 1.1 then e[names[s][i]] = 0 end end end
  end
  e.rw1_front_hatch = hatch * hatch * (3 - 2 * hatch)
end

local function toggleHatch()
  if target == 0 and math.abs(electrics.values.airspeed or 0) > VMAX then return end
  target = 1 - target
end

local function reset()
  t.L, t.R, hatch, target = 0, 0, 0, 0
  broken = {}
  electrics.values.rw1_front_hatch = 0
end

local function init(jbeamData)
  local c = v.data.rw1_front or jbeamData or {}
  N, SWEEP, OPEN_TIME, VMAX = c.segments or N, c.sweep or SWEEP, c.hatchTime or OPEN_TIME, c.hatchMaxSpeed or VMAX
  for _, s in ipairs({"L", "R"}) do
    for i = 1, N do names[s][i] = string.format("rw1_fl_%s%02d", s, i) end
  end
  reset()
end

M.init = init
M.reset = reset
M.updateGFX = updateGFX
M.toggleHatch = toggleHatch
return M
