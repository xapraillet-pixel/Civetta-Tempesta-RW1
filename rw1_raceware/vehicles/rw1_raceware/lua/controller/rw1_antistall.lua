-- RW1 : anti-calage (Raceware). Reglement LMH art. 5.16 : autorise seulement pour eviter de caler quand le pilote perd le controle ;
-- il ouvre l'embrayage, peut redescendre jusqu'en 1re, et le moteur doit s'arreter 10 s apres si le pilote ne reprend pas la main.
-- Reglage : page SETUP du volant (ANTI-STALL) ou Alt+9 / Ctrl+9. OFF, LOW, MEDIUM, HIGH = regime sous lequel l'embrayage s'ouvre.
-- Le jeu ecrit clutchRatio avant ce controleur (vehicleController, ordre 500) : ici on ne fait que l'ouvrir davantage.
local M = {}
M.type = "auxiliary"
M.defaultOrder = 1015

local min, abs = math.min, math.abs
local LEVEL = {1700, 2300, 3000}                          -- tr/min ; ralenti 1270
local NAMES = {[0] = "OFF", "LOW", "MEDIUM", "HIGH"}
local engine, gearbox
local level = 2
local active, lost, time, shift, open = false, false, 0, 0, 0
local rear = {}

local function say(t, d) guihooks.message(t, d or 3, "rw1_antistall") end

local function release()
  if active then electrics.values.rw1_antistall = 0 end
  active, lost, time, shift = false, false, 0, 0
end

local function updateGFX(dt)
  local e = electrics.values
  local rpm = (engine.outputAV1 or 0) * 9.549
  local running = rpm > 500 and (engine.ignitionCoef or 0) > 0 and not engine.isDisabled
  local gear, v = e.gearIndex or 0, abs(e.airspeed or 0)
  if level == 0 or not running or (e.rw1_electric or 0) > 0 or (e.rw1_starter or 0) > 0 then
    release()
    open = 0
    return
  end
  local throttle, brake = e.throttle_input or e.throttle or 0, e.brake or 0
  local wheel, n = 0, 0                                   -- vitesse des roues motrices
  for _, wd in ipairs(rear) do if not wd.isBroken then wheel, n = wheel + abs(wd.wheelSpeed or 0), n + 1 end end
  wheel = n > 0 and wheel / n or v
  local blocked = v > 3 and wheel < 0.45 * v              -- roues AR bloquees ou tete-a-queue
  if not active then
    if gear ~= 0 and rpm < LEVEL[level] and (blocked or brake > 0.15 and gear > 1) and throttle < 0.3 then
      active, lost, time, shift = true, blocked, 0, 0.1
      e.rw1_antistall = 1
      if blocked then say("ANTI-STALL: clutch open") end
    end
  end
  if active then
    lost = lost or blocked
    time = time + dt
    local own = throttle > 0.12 and not blocked or gear == 0 or (e.clutch_input or 0) > 0.5     -- le pilote reprend la main
    if own then
      release()
    else
      -- retour vers la 1re, un rapport a la fois, quand la vitesse le permet
      shift = shift - dt
      local main = controller.mainController
      if gear > 1 and shift <= 0 and main and main.shiftDownOnDown and v < 4 + 5 * (gear - 1) then
        shift = 0.25
        main.shiftDownOnDown()
        if main.shiftDownOnUp then main.shiftDownOnUp() end
      end
      if lost and time > 10 then                          -- art. 5.16 : 10 s au plus
        release()
        electrics.setIgnitionLevel(0)
        say("ANTI-STALL: engine stopped after 10 s, press V to restart", 6)
        return
      end
    end
  end
  -- ouverture immediate, fermeture en 0,35 s
  open = active and 1 or math.max(open - dt / 0.35, 0)
  if open > 0 then
    e.clutchRatio = min(e.clutchRatio or 1, 1 - open)
    e.clutch = math.max(e.clutch or 0, open)
  end
end

local function reset()
  open = 0
  release()
  electrics.values.rw1_antistall = 0
end

local function init(jbeamData)
  engine = powertrain.getDevice("mainEngine")
  level = jbeamData.level or level
  if not engine then M.updateGFX, M.reset = nop, nop return end
  reset()
end

local function initSecondStage()
  rear = {}
  for _, wd in pairs(wheels.wheels) do if wd.name == "RL" or wd.name == "RR" then rear[#rear + 1] = wd end end
end

M.init, M.initSecondStage, M.reset, M.updateGFX = init, initSecondStage, reset, updateGFX
M.setLevel = function(n) level = min(math.max(n, 0), #LEVEL) end
M.getState = function() return {level = level, name = NAMES[level], active = active} end
M.NAMES = NAMES
return M
