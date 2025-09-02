---
-- Main entry point for AO-AIA FlowRegistry Process
-- This is the primary process that manages flow definitions and orchestrates runs
---

-- Import required modules
local flowRegistry = require('processes.flow_registry')

-- Initialize version information
Version = "0.1.0"
Name = "AO-AIA FlowRegistry"

-- Process info
local function infoHandler(msg)
    ao.send({
        Target = msg.From,
        Action = "Info",
        Name = Name,
        Version = Version,
        ProcessType = "FlowRegistry",
        AppName = "ao-aia",
        SpecVersion = "v1"
    })
end

-- Health check handler
local function healthHandler(msg)
    local flowCount = 0
    local runCount = 0
    
    -- Count flows
    for _ in pairs(flowRegistry.flows or {}) do
        flowCount = flowCount + 1
    end
    
    -- Count runs
    for _ in pairs(flowRegistry.runAnchors or {}) do
        runCount = runCount + 1
    end
    
    ao.send({
        Target = msg.From,
        Action = "Health",
        Status = "healthy",
        FlowCount = tostring(flowCount),
        RunCount = tostring(runCount),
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
    flowRegistry = flowRegistry
}