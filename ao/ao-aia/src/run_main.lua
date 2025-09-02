---
-- Main entry point for AO-AIA Run Process
-- Each workflow run gets its own dedicated process instance
---

-- Import required modules
local runProcess = require('processes.run_process')

-- Initialize version information
Version = "0.1.0"
Name = "AO-AIA Run Process"

-- Process info
local function infoHandler(msg)
    ao.send({
        Target = msg.From,
        Action = "Info",
        Name = Name,
        Version = Version,
        ProcessType = "RunProcess",
        AppName = "ao-aia",
        SpecVersion = "v1",
        RunId = runProcess.runId or "uninitialized",
        FlowId = runProcess.flowId or "uninitialized",
        Status = runProcess.status or "uninitialized"
    })
end

-- Health check handler
local function healthHandler(msg)
    local stepCount = 0
    for _ in pairs(runProcess.stepHistory or {}) do
        stepCount = stepCount + 1
    end
    
    ao.send({
        Target = msg.From,
        Action = "Health",
        Status = "healthy",
        RunId = runProcess.runId or "uninitialized",
        CurrentStep = tostring(runProcess.currentStep or 0),
        StepCount = tostring(stepCount),
        RunStatus = runProcess.status or "uninitialized",
        CursorNodeId = runProcess.cursorNodeId or "none",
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
    runProcess = runProcess
}