-- RW1 : ecran de position des flancs (Raceware). 64 x 34 diodes, page panel_screen/panel.html, vues tournantes.
-- En course : la place, donnee une fois par seconde par lua/ge/extensions/rw1RacePosition.lua (missions et courses du jeu). Sinon : tour du chrono de bord, energie, essence, numero.
-- Allume des que la batterie est mise. L'ecran n'est cree que pour la voiture d'un joueur ou une voiture en course.
local M = {}
M.type = "auxiliary"
M.defaultOrder = 1050

local TAG = "@rw1_panel"
local PAGE_URL = "local://local/vehicles/rw1_raceware/panel_screen/panel.html"
local ASK, SEND = 1, 0.25                 -- s
local number = "9"
local screen, lap, tank, race
local askTimer, sendTimer, clock, raceAge = 0, 0, 0, 0
local floor, max = math.floor, math.max

local function suffix(n)
  local d, t = n % 10, n % 100
  if t >= 11 and t <= 13 then return "th" end
  return d == 1 and "st" or d == 2 and "nd" or d == 3 and "rd" or "th"
end

local function clockText(s)
  local m = floor(s / 60)
  return string.format("%d:%04.1f", m, s - m * 60)
end

-- vues : {contenu, duree en s}
local function views()
  local e, L = electrics.values, {}
  if e.rw1_pit == 1 then return {{{top = "PIT", low = "#" .. number, color = "amber"}, 3}} end
  if race then
    L[1] = {{big = tostring(race.place), small = suffix(race.place), color = "red"}, 6}
    if race.lap and race.laps and race.laps > 1 then L[2] = {{top = "LAP", low = race.lap .. "/" .. race.laps, color = "white"}, 2.5} end
  else
    local s = lap and lap.getState()
    if s and s.on then
      L[1] = {{top = "LAP", low = tostring(s.laps + 1), color = "white"}, 3}
      if s.last then L[2] = {{top = "LAST", low = clockText(s.last), color = s.best and s.last <= s.best and "green" or "white"}, 3} end
    else
      L[1] = {{top = "RW1", low = "#" .. number, color = "red"}, 4}
    end
  end
  if e.rw1_soc then L[#L + 1] = {{top = "ENERGY", low = floor(e.rw1_soc * 100 + 0.5) .. "%", color = "green"}, 2.5} end
  if tank and not race then L[#L + 1] = {{top = "FUEL", low = floor((tank.remainingRatio or 0) * 100 + 0.5) .. "%", color = "amber"}, 2.5} end
  return L
end

local function current()
  local L, total = views(), 0
  for _, v in ipairs(L) do total = total + v[2] end
  local t = clock % total
  for _, v in ipairs(L) do
    if t < v[2] then return v[1] end
    t = t - v[2]
  end
  return L[1][1]
end

-- appele par rw1RacePosition.lua ; sans place : pas de course
function M.setRace(place, cars, lapNow, laps)
  if not place then race = nil return end
  if not race then clock = 0 end
  race, raceAge = {place = place, cars = cars, lap = lapNow, laps = laps}, 0
end

local function updateGFX(dt)
  local e = electrics.values
  clock, askTimer, sendTimer, raceAge = clock + dt, askTimer + dt, sendTimer + dt, raceAge + dt
  if askTimer > ASK then
    askTimer = 0
    obj:queueGameEngineLua(string.format("if not extensions.rw1RacePosition then extensions.load('rw1RacePosition') end if extensions.rw1RacePosition then extensions.rw1RacePosition.ask(%d) end", objectId))
    if race and raceAge > 5 then race = nil end
  end
  local on = (e.ignitionLevel or 0) > 0 or (e.rw1_sw_battery or 0) == 1
  if on and not screen and (race or playerInfo.anyPlayerSeated) then screen = require("htmlTexture").new(TAG, PAGE_URL, 384, 204, 4) end
  e.rw1_panel_on = on and screen and 1 or 0
  if e.rw1_panel_on == 1 and sendTimer > SEND then
    sendTimer = 0
    screen:streamJS("rw1panel", "update", current())
  end
end

local function reset()
  clock, race = 0, nil
end

local function init(jbeamData)
  number = tostring(jbeamData.number or number)
  screen, race = nil, nil
  electrics.values.rw1_panel_on = 0
end

local function initSecondStage()
  lap = controller.getController("rw1_lap")
  for _, s in pairs(energyStorage.getStorages()) do if s.type == "fuelTank" then tank = s end end
end

M.init = init
M.initSecondStage = initSecondStage
M.reset = reset
M.updateGFX = updateGFX

return M
