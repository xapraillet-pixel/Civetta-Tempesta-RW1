-- RW1 : les zones cliquables du volant tournent avec lui (Raceware).
-- Le jeu pose les "triggers" une fois au chargement (common/jbeam/sections/events.lua) et ne les bouge plus. On rappelle donc la meme fonction, update(),
-- avec un deplacement calcule comme celui des pieces du volant. rw1_wheel.lua envoie l'angle, seulement quand il change.
local M = {}
local cars = {}

local function apply(car, veh)
  local cs, sn, m, k = math.cos(car.steer), math.sin(car.steer), car.m, car.k
  for _, z in ipairs(car.zones) do
    local t = veh:getTrigger(z.id)
    if t then
      local wx, wz = cs * z.x + sn * z.z - z.x, cs * z.z - sn * z.x - z.z
      t:update(vec3(k[1] * (m[1] * wx + m[3] * wz), k[2] * (m[4] * wx + m[6] * wz), k[3] * (m[7] * wx + m[9] * wz)), z.rot, true, 0)
    end
  end
end

-- L'unite du deplacement n'est pas documentee (metres, ou part de l'ecart entre les noeuds). On la mesure : une unite sur chaque axe, de combien la zone bouge-t-elle ?
local function calibrate(car, veh, len)
  local z = car.zones[1]
  local t = z and veh:getTrigger(z.id)
  if not t then return "pas de zone" end
  local function at(x, y, zz) t:update(vec3(x, y, zz), z.rot, true, 0) return vec3(t:getCenter()) end
  local o, seen = at(0, 0, 0), {}
  for i = 1, 3 do
    local d = (at(i == 1 and 1 or 0, i == 2 and 1 or 0, i == 3 and 1 or 0) - o):length()
    if d > 0.001 and d < 100 then car.k[i] = len[i] / d end
    seen[i] = string.format("%.3f/%.3f", d, len[i])
  end
  at(0, 0, 0)
  return table.concat(seen, " ")
end

-- d = {len = longueur des axes des noeuds, m = metres -> axes des noeuds, zones = {nom = {x, y, z} depuis le centre du volant}}
local function setup(vehId, d)
  local data = core_vehicle_manager.getVehicleData(vehId)
  local triggers = data and data.vdata and data.vdata.triggers
  if not triggers then return end
  local car = {m = d.m, k = {1, 1, 1}, zones = {}, steer = 0}
  for k, t in pairs(triggers) do
    local p = type(t) == "table" and t.abid and d.zones[t.id or t.name or k]
    if p then car.zones[#car.zones + 1] = {id = t.abid, x = p[1], y = p[2], z = p[3], rot = vec3(t.rotation or vec3(0, 0, 0))} end
  end
  cars[vehId] = car
  local veh = be:getObjectByID(vehId)
  local ok, res = pcall(calibrate, car, veh, d.len)
  if not ok then car.k = {1, 1, 1} end
  log("I", "rw1WheelZones", #car.zones .. " zones suivent le volant, axes mesures/attendus " .. tostring(res))
end

local function turn(vehId, steer)
  local car, veh = cars[vehId], be:getObjectByID(vehId)
  if not car or not veh then return end
  car.steer = steer
  apply(car, veh)
end

M.setup, M.turn = setup, turn
M.onVehicleDestroyed = function(id) cars[id] = nil end
return M
