-- RW1 : place en course pour l'ecran des flancs (Raceware). Lit ce que le jeu calcule deja, ne change rien.
-- Deux sources : les courses des missions (gameplay/race/race.lua : states[id].placement), et les scenarios classiques (points de passage de scenario/waypoints.lua).
local M = {}
local cache, cacheTime = nil, -10

local function findRace(id)
  if not core_flowgraphManager then return end
  if cache and cache.started and cache.states and cache.states[id] then return cache end
  local now = os.clock()
  if now - cacheTime < 2 then return end                          -- recherche au plus toutes les deux secondes
  cacheTime, cache = now, nil
  for _, mgr in ipairs(core_flowgraphManager.getAllManagers() or {}) do
    for _, graph in pairs(mgr.graphs or {}) do
      for _, node in pairs(graph.nodes or {}) do
        local r = rawget(node, "race")
        if type(r) == "table" and r.started and r.states and r.states[id] then cache = r return r end
      end
    end
  end
end

local function fromRace(id)
  local r = findRace(id)
  if not r then return end
  local s, cars = r.states[id], 0
  for _ in pairs(r.states) do cars = cars + 1 end
  if cars < 2 or (s.placement or 0) < 1 then return end
  local n = r.lapCount or 1
  return s.placement, cars, math.min((s.currentLap or 0) + 1, n), n
end

local function fromScenario(id)
  local sc = scenario_scenarios and scenario_scenarios.getScenario()
  local data = sc and scenario_waypoints and scenario_waypoints.state and scenario_waypoints.state.vehicleWaypointsData
  if not data or not data[id] or sc.state ~= "running" then return end
  local function rank(vid, w)
    local d, veh = math.huge, getObjectByID(vid)
    for _, n in pairs(w.nextWps or {}) do
      local node = sc.nodes and sc.nodes[n.cpName]
      if veh and node and node.pos then d = math.min(d, (veh:getPosition() - vec3(node.pos)):length()) end
    end
    return w.lap or 0, w.cur or 0, d
  end
  local l, c, d = rank(id, data[id])
  local place, cars = 1, 0
  for vid, w in pairs(data) do
    cars = cars + 1
    if vid ~= id then
      local a, b, e = rank(vid, w)
      if a > l or (a == l and (b > c or (b == c and e < d))) then place = place + 1 end
    end
  end
  if cars < 2 then return end
  return place, cars, sc.lapCount and math.min(l + 1, sc.lapCount) or l + 1, sc.lapCount
end

function M.ask(id)
  local veh = getObjectByID(id)
  if not veh then return end
  local ok, place, cars, lap, laps = pcall(fromRace, id)
  if not ok or not place then ok, place, cars, lap, laps = pcall(fromScenario, id) end
  local a = ok and place and string.format("%d,%d,%s,%s", place, cars, tostring(tonumber(lap)), tostring(tonumber(laps))) or "nil"
  veh:queueLuaCommand("local c = controller.getController('rw1_panel') if c then c.setRace(" .. a .. ") end")
end

return M
