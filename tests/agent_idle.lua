-- Exercise the service with a fake clock and no real power or Herdr commands.
local now, suspends = 0, 0
local idle, reply
os.clock = function() return now end
noctalia = {
  idle = { watch = function(seconds, cb)
    assert(seconds == 3600)
    idle = cb
  end },
  setUpdateInterval = function(ms) assert(ms == 30000) end,
  log = function() end,
  getSetting = function(key)
    assert(key == "idle.behavior.suspend.timeout")
    return 3600
  end,
  json = { decode = function(s)
    local ok, value = pcall(vim.json.decode, s)
    if ok then return value end
  end },
  runAsync = function(argv, cb)
    if argv[1] == "herdr" then
      assert(table.concat(argv, " ") == "herdr agent list" and not reply)
      reply = cb
    else
      assert(table.concat(argv, " ") == "noctalia msg session suspend")
      suspends = suspends + 1
    end
    return true
  end,
}

local function sample(at, statuses)
  now = at
  if not reply then update() end
  local cb = reply
  reply = nil
  if type(statuses) == "string" then
    cb({ exitCode = 1, stderr = statuses })
  else
    local agents = {}
    for _, status in ipairs(statuses) do
      table.insert(agents, { agent_status = status })
    end
    cb({ exitCode = 0, stdout = vim.json.encode({ result = { agents = agents } }) })
  end
end

dofile("config/noctalia/agent_idle/service.luau")
local quiet = { "blocked", "done", "idle", "unknown" }
sample(0, quiet)
now = 3600
idle(true)
sample(now, { "idle", "working" })
sample(3630, quiet)
sample(7229, quiet)
assert(suspends == 0, "last agent must get a full quiet hour")
sample(7230, quiet)
sample(7260, quiet)
assert(suspends == 1, "only one request per idle period")

idle(false)
now = 10860
idle(true)
if not reply then update() end
idle(false) -- input or inhibitor arrives while Herdr is answering
sample(now, quiet)
assert(suspends == 1, "cannot suspend after input")

now = 14460
idle(true)
sample(now, "bad response")
assert(suspends == 1, "cannot confirm agent state")
local stopped = '{"error":{"code":"server_not_running"}}'
sample(14490, stopped)
sample(18090, stopped)
assert(suspends == 2, "a stopped Herdr server must allow normal sleep")
