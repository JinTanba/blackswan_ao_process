---
-- Main entry point for AO-AIA HTTP Adapter Process
-- Manages HTTP execution task queuing and coordination
---

-- Import required modules
local httpAdapter = require('processes.http_adapter')

-- Initialize version information
Version = "0.1.0"
Name = "AO-AIA HTTP Adapter"

-- Process info
local function infoHandler(msg)
    ao.send({
        Target = msg.From,
        Action = "Info",
        Name = Name,
        Version = Version,
        ProcessType = "HTTPAdapter",
        AppName = "ao-aia", 
        SpecVersion = "v1"
    })
end

-- Health check handler
local function healthHandler(msg)
    local totalTasks = 0
    local queuedTasks = 0
    local executingTasks = 0
    
    for _, queuedTask in pairs(httpAdapter.outbox or {}) do
        totalTasks = totalTasks + 1
        if queuedTask.status == "queued" then
            queuedTasks = queuedTasks + 1
        elseif queuedTask.status == "executing" then
            executingTasks = executingTasks + 1
        end
    end
    
    ao.send({
        Target = msg.From,
        Action = "Health",
        Status = "healthy",
        TotalTasks = tostring(totalTasks),
        QueuedTasks = tostring(queuedTasks),
        ExecutingTasks = tostring(executingTasks),
        NextTaskId = tostring(httpAdapter.nextTaskId or 1),
        Timestamp = os.date("!%Y-%m-%dT%H:%M:%SZ")
    })
end

-- Register basic handlers
Handlers = Handlers or {}
if Handlers.add then
    Handlers.add("info", Handlers.utils.hasMatchingTag("Action", "Info"), infoHandler)
    Handlers.add("health", Handlers.utils.hasMatchingTag("Action", "Health"), healthHandler)
end

-- Export the main process
return {
    version = Version,
    name = Name,
    httpAdapter = httpAdapter
}