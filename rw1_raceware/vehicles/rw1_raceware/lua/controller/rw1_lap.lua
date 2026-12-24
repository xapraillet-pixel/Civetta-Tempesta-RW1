-- RW1 : chronometre de bord (Raceware). Appui long sur MARK : pose la ligne la ou on se trouve, dans le sens de la marche.
-- Ensuite, chaque passage sur cette ligne donne le tour. Ecart au meilleur tour compare a la MEME distance parcourue.
-- Donne aussi l'essence et l'energie electrique par tour.
local M = {}
M.type = "auxiliary"
M.defaultOrder = 1015

local min, max, abs, floor = math.min, math.max, math.abs, math.floor
local STEP = 10                         -- m entre deux points de reference
local HALF_WIDTH = 20                   -- m : largeur de ligne prise en compte, de chaque cote
local MIN_LAP = 10                      -- s

local beacon                            -- {pos, dir}
local tank
local time, dist, count = 0, 0, 0
local trace, best = {}, nil             -- temps a chaque point : tour en cours, meilleur tour
local lastTime, bestTime
local side                              -- distance signee a la ligne, image precedente
local fuelStart, lastFuel, energyOut, energyIn, lastOut, lastIn = 0, nil, 0, 0, nil, nil
local delta

local function fuel() return tank and tank.remainingVolume or 0 end

local function newLap(carry)
  time, dist, trace, delta = carry or 0, 0, {}, nil
  fuelStart, energyOut, energyIn = fuel(), 0, 0
end

local function setBeacon()
  local p, d = vec3(obj:getPosition()), vec3(obj:getDirectionVector())
  d.z = 0
  if d:length() < 0.1 then return false end
  d:normalize()
  beacon = {pos = p, dir = d}
  best, bestTime, lastTime, count, side = nil, nil, nil, 0, 0
  lastFuel, lastOut, lastIn = nil, nil, nil
  newLap()
  return true
end

local function finish(carry)
  local t = time - carry
  lastTime, count = t, count + 1
  lastFuel, lastOut, lastIn = max(fuelStart - fuel(), 0), energyOut, energyIn
  local record = not bestTime or t < bestTime
  if record then bestTime, best = t, trace end
  newLap(carry)
  M.onLap = {time = t, best = record, count = count}
end

local function updateGFX(dt)
  if not beacon then return end
  local e = electrics.values
  time = time + dt
  dist = dist + abs(e.airspeed or 0) * dt
  local kw = e.rw1_mgu_kw or 0
  if kw > 0 then energyOut = energyOut + kw * dt / 3600 else energyIn = energyIn - kw * dt / 3600 end

  local i = floor(dist / STEP)
  if i > #trace then for k = #trace + 1, i do trace[k] = time end end
  if best then
    local a, b = best[i], best[i + 1]
    if i == 0 then a = 0 end
    delta = a and b and time - (a + (b - a) * (dist / STEP - i)) or delta
  end

  local r = vec3(obj:getPosition()) - beacon.pos
  local s = r:dot(beacon.dir)
  local lateral = (r - beacon.dir * s):length()
  if side and side < 0 and s >= 0 and lateral < HALF_WIDTH and time > MIN_LAP then
    local v = (s - side) / max(dt, 1e-4)
    finish(v > 0.1 and min(s / v, dt) or 0)      -- instant exact du passage entre deux images
  end
  side = s
end

local function getState()
  return {on = beacon ~= nil, time = time, last = lastTime, best = bestTime, delta = delta, laps = count, fuelLap = lastFuel, outLap = lastOut, inLap = lastIn, fuel = fuel()}
end

local function reset()
  if beacon then side = nil newLap() end          -- la ligne et le meilleur tour restent
end

local function init() end
local function initSecondStage() tank = energyStorage.getStorage("mainTank") end

M.init = init
M.initSecondStage = initSecondStage
M.reset = reset
M.updateGFX = updateGFX
M.setBeacon = setBeacon
M.getState = getState

return M
