--!nonstrict
-- Noctalia owns desktop activity and inhibitors. Only suspend also waits for Herdr.
local timeout = noctalia.getSetting("idle.behavior.suspend.timeout")
local desktopIdle = false
local quietSince = nil
local pending = false
local lastState = nil

local function agentState(result)
  if result.timedOut or result.stdoutTruncated then return "unavailable" end
  if result.exitCode ~= 0 then
    local err = noctalia.json.decode(result.stderr or "")
    if err and err.error and err.error.code == "server_not_running" then return "quiet" end
    return "unavailable"
  end
  local data = noctalia.json.decode(result.stdout)
  local agents = data and data.result and data.result.agents
  if type(agents) ~= "table" then return "unavailable" end
  for _, agent in ipairs(agents) do
    if agent.agent_status == "working" then return "working" end
  end
  return "quiet"
end

local function observe(state)
  if state ~= lastState then
    noctalia.log("Herdr: " .. state)
    lastState = state
  end
  if state ~= "quiet" then
    quietSince = nil
    return
  end

  -- Start at the first quiet sample, not the last busy one.
  local now = os.clock()
  quietSince = quietSince or now
  if desktopIdle and now - quietSince >= timeout then
    if noctalia.runAsync({ "noctalia", "msg", "session", "suspend" }) then
      desktopIdle = false -- one request until the next compositor idle event
    end
  end
end

function update()
  if pending then return end
  pending = true
  if not noctalia.runAsync({ "herdr", "agent", "list" }, function(result)
    pending = false
    observe(agentState(result))
  end, 5000) then
    pending = false
    observe("unavailable")
  end
end

noctalia.idle.watch(timeout, function(idle)
  desktopIdle = idle
  if idle then update() end
end)
noctalia.setUpdateInterval(30000)
update()
