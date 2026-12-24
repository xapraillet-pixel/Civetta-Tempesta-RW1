-- RW1 v64 : pneu creve (Raceware). Le jeu coupe la pression mais les flancs, raides en traction, laissent la jante suspendue : la voiture ne descendait pas et le pneu durait toujours.
-- Ici : 1) a la crevaison les flancs mollissent, la voiture s'affaisse sur ce coin et frotte ; 2) en roulant dessus le pneu se dechire, puis part en morceaux : il ne reste que la jante.
-- Rien ici ne creve un pneu : on attend que le jeu le declare a plat (wheels.lua, beamstate.lua). Branche dans rw1_dse.jbeam par Outils/souplesse_jbeam.py.
local M = {}
M.type = "auxiliary"
M.defaultOrder = 1030

local abs, min, max, floor = math.abs, math.min, math.max, math.floor
local LIFE = 2200                 -- m parcourus a plat a 80 km/h avant destruction ; bien moins a haute vitesse
local START = 0.35                -- part de cette vie avant les premieres dechirures
local SOFT = 0.003                -- raideur restante des flancs en traction : jante 8 cm plus bas sous 290 kg (0,12 en v64 : 2 mm, rien ne frottait)
local state = {}

local function soften(wheel)
  for _, cid in pairs(wheel.sideBeams or {}) do
    local b = v.data.beams[cid]
    local k = b and tonumber(b.springExpansion)
    if k then obj:setBeamSpringDamp(cid, 0, 10, k * SOFT, 20) end
  end
end

-- flancs d'abord, melanges : le pneu s'ouvre par plaques, pas d'un bloc
local function shuffled(wheel)
  local out = {}
  for _, name in ipairs({"sideBeams", "reinfBeams", "pressuredBeams"}) do
    local part = {}
    for _, cid in pairs(wheel[name] or {}) do part[#part + 1] = cid end
    for i = #part, 2, -1 do local j = math.random(i) part[i], part[j] = part[j], part[i] end
    for _, cid in ipairs(part) do out[#out + 1] = cid end
  end
  return out
end

local function updateGFX(dt)
  for i, wd in pairs(wheels.wheels) do
    if wd.isTireDeflated and not wd.isBroken then
      local wheel = v.data.wheels[i]
      local s = state[i]
      if not s then
        s = {wear = 0, done = 0, list = shuffled(wheel)}
        state[i] = s
        soften(wheel)
      end
      local speed = abs(wd.wheelSpeed or 0)
      if s.done < #s.list and speed > 1 then
        s.wear = s.wear + speed * dt / LIFE * max(speed / 22, 0.5)     -- deux fois plus vite = deux fois plus d'echauffement par metre
        local target = floor(min(max((s.wear - START) / (1 - START), 0), 1) * #s.list)
        local n = 0
        while s.done < target and n < 4 do                              -- 4 poutres par image au plus
          s.done, n = s.done + 1, n + 1
          obj:breakBeam(s.list[s.done])
        end
        if s.done >= #s.list then
          guihooks.message("TYRE DESTROYED " .. tostring(wd.name) .. " : running on the rim", 6, "rw1_tyre_" .. tostring(wd.name))
        end
      end
    end
  end
end

local function reset() state = {} end

M.init = reset
M.reset = reset
M.updateGFX = updateGFX
return M
