---
-- HTTP Adapter Process for AO-AIA system
-- Handles HTTP execution task queuing and outbox management
---

local json = require('json')
local hasher = require('lib.hasher')
local policyGuard = require('lib.policy_guard')

-- Constants
local APP_NAME = 'ao-aia'
local SPEC_VERSION = 'v1'

-- Process state
HttpAdapter = HttpAdapter or {}
HttpAdapter.outbox = HttpAdapter.outbox or {}
HttpAdapter.nextTaskId = HttpAdapter.nextTaskId or 1

---
-- Validate HTTP task structure
-- @param task table - The HTTP task to validate
-- @return boolean, string - True if valid, error message if not
---
local function validateHttpTask(task)
    if not task or type(task) ~= "table" then
        return false, "Task must be a table"
    end
    
    if task.action ~= "Exec-HTTP" then
        return false, "Task action must be 'Exec-HTTP'"
    end
    
    -- Required fields
    local requiredFields = {
        "runProcessId",
        "runId", 
        "stepIdx",
        "nodeId",
        "request",
        "inputCanonicalSha256"
    }
    
    for _, field in ipairs(requiredFields) do
        if not task[field] then
            return false, "Missing required field: " .. field
        end
    end
    
    -- Validate request structure
    local request = task.request
    if type(request) ~= "table" then
        return false, "Request must be a table"
    end
    
    if not request.url or type(request.url) ~= "string" then
        return false, "Request.url is required and must be a string"
    end
    
    if not request.method or type(request.method) ~= "string" then
        return false, "Request.method is required and must be a string"
    end
    
    -- Validate method
    local validMethods = {GET=true, POST=true, PUT=true, PATCH=true, DELETE=true}
    if not validMethods[request.method] then
        return false, "Request.method must be one of: GET, POST, PUT, PATCH, DELETE"
    end
    
    -- Validate headers if present
    if request.headers and type(request.headers) ~= "table" then
        return false, "Request.headers must be a table"
    end
    
    -- Validate timeoutMs if present
    if request.timeoutMs and type(request.timeoutMs) ~= "number" then
        return false, "Request.timeoutMs must be a number"
    end
    
    -- Validate policy
    if task.policy then
        local valid, errorMsg = policyGuard.validateFlowPolicy({httpAllowlist = task.policy.httpAllowlist})
        if not valid then
            return false, "Invalid policy: " .. errorMsg
        end
    end
    
    return true
end

---
-- Enqueue HTTP task to outbox
-- @param msg table - Message containing HTTP task
---
local function enqueueHttpTaskHandler(msg)
    local success, task = pcall(json.decode, msg.Data or "{}")
    if not success then
        ao.send({
            Target = msg.From,
            Action = "Error",
            Error = "Invalid JSON in HTTP task"
        })
        return
    end
    
    -- Validate task
    local valid, errorMsg = validateHttpTask(task)
    if not valid then
        ao.send({
            Target = msg.From,
            Action = "Error",
            Error = errorMsg
        })
        return
    end
    
    -- Validate URL against policy
    local policySuccess, policyError = pcall(function()
        policyGuard.assertHttpAllowed(task.request.url, task.policy and task.policy.httpAllowlist or nil)
    end)
    
    if not policySuccess then
        ao.send({
            Target = msg.From,
            Action = "Error",
            Error = policyError
        })
        return
    end
    
    -- Add metadata
    local taskId = HttpAdapter.nextTaskId
    HttpAdapter.nextTaskId = HttpAdapter.nextTaskId + 1
    
    local queuedTask = {
        id = taskId,
        task = task,
        status = "queued",
        queuedAt = os.date("!%Y-%m-%dT%H:%M:%SZ"),
        attempts = 0
    }
    
    -- Add to outbox
    HttpAdapter.outbox[taskId] = queuedTask
    
    -- Notify stateless executor (in real implementation, this would be a specific target)
    ao.send({
        Target = "STATELESS_EXECUTOR_ID", -- Should be configurable
        Action = "New-HTTP-Task",
        TaskId = tostring(taskId),
        RunProcessId = task.runProcessId,
        StepIdx = tostring(task.stepIdx),
        NodeId = task.nodeId,
        Data = json.encode(task)
    })
    
    ao.send({
        Target = msg.From,
        Action = "HTTP-Task-Queued",
        TaskId = tostring(taskId),
        Queued = "true"
    })
end

---
-- Get outbox status
-- @param msg table - Status request message
---
local function getOutboxStatusHandler(msg)
    local status = {
        totalTasks = 0,
        queuedTasks = 0,
        executingTasks = 0,
        completedTasks = 0,
        failedTasks = 0
    }
    
    for _, queuedTask in pairs(HttpAdapter.outbox) do
        status.totalTasks = status.totalTasks + 1
        
        if queuedTask.status == "queued" then
            status.queuedTasks = status.queuedTasks + 1
        elseif queuedTask.status == "executing" then
            status.executingTasks = status.executingTasks + 1
        elseif queuedTask.status == "completed" then
            status.completedTasks = status.completedTasks + 1
        elseif queuedTask.status == "failed" then
            status.failedTasks = status.failedTasks + 1
        end
    end
    
    ao.send({
        Target = msg.From,
        Action = "Outbox-Status",
        Data = json.encode(status)
    })
end

---
-- Mark task as executing
-- @param msg table - Message from executor indicating task start
---
local function markTaskExecutingHandler(msg)
    local taskId = tonumber(msg.Tags.TaskId)
    if not taskId or not HttpAdapter.outbox[taskId] then
        ao.send({
            Target = msg.From,
            Action = "Error",
            Error = "Task not found: " .. tostring(taskId)
        })
        return
    end
    
    local queuedTask = HttpAdapter.outbox[taskId]
    queuedTask.status = "executing"
    queuedTask.startedAt = os.date("!%Y-%m-%dT%H:%M:%SZ")
    queuedTask.attempts = queuedTask.attempts + 1
    
    ao.send({
        Target = msg.From,
        Action = "Task-Status-Updated",
        TaskId = tostring(taskId),
        Status = "executing"
    })
end

---
-- Handle task completion from executor
-- @param msg table - Message containing task result
---
local function taskCompletedHandler(msg)
    local taskId = tonumber(msg.Tags.TaskId)
    if not taskId or not HttpAdapter.outbox[taskId] then
        ao.send({
            Target = msg.From,
            Action = "Error",
            Error = "Task not found: " .. tostring(taskId)
        })
        return
    end
    
    local success, result = pcall(json.decode, msg.Data or "{}")
    if not success then
        ao.send({
            Target = msg.From,
            Action = "Error",
            Error = "Invalid JSON in task result"
        })
        return
    end
    
    local queuedTask = HttpAdapter.outbox[taskId]
    queuedTask.status = "completed"
    queuedTask.completedAt = os.date("!%Y-%m-%dT%H:%M:%SZ")
    queuedTask.result = result
    
    -- Forward result to Run Process
    ao.send({
        Target = queuedTask.task.runProcessId,
        Action = "HTTP-Result",
        TaskId = tostring(taskId),
        StepIdx = tostring(queuedTask.task.stepIdx),
        NodeId = queuedTask.task.nodeId,
        Data = json.encode({
            stepIdx = queuedTask.task.stepIdx,
            nodeId = queuedTask.task.nodeId,
            http = result.http,
            snapshotTxId = result.snapshotTxId
        })
    })
    
    ao.send({
        Target = msg.From,
        Action = "Task-Status-Updated",
        TaskId = tostring(taskId),
        Status = "completed"
    })
end

---
-- Handle task failure from executor
-- @param msg table - Message containing error information
---
local function taskFailedHandler(msg)
    local taskId = tonumber(msg.Tags.TaskId)
    if not taskId or not HttpAdapter.outbox[taskId] then
        ao.send({
            Target = msg.From,
            Action = "Error",
            Error = "Task not found: " .. tostring(taskId)
        })
        return
    end
    
    local queuedTask = HttpAdapter.outbox[taskId]
    queuedTask.status = "failed"
    queuedTask.failedAt = os.date("!%Y-%m-%dT%H:%M:%SZ")
    queuedTask.error = msg.Tags.Error or "Unknown error"
    
    -- Notify Run Process of failure
    ao.send({
        Target = queuedTask.task.runProcessId,
        Action = "HTTP-Result",
        TaskId = tostring(taskId),
        StepIdx = tostring(queuedTask.task.stepIdx),
        NodeId = queuedTask.task.nodeId,
        Data = json.encode({
            stepIdx = queuedTask.task.stepIdx,
            nodeId = queuedTask.task.nodeId,
            error = {
                code = "HTTP_EXECUTION_FAILED",
                message = queuedTask.error
            }
        })
    })
    
    ao.send({
        Target = msg.From,
        Action = "Task-Status-Updated",
        TaskId = tostring(taskId),
        Status = "failed"
    })
end

---
-- Get pending tasks (for executor polling)
-- @param msg table - Request for pending tasks
---
local function getPendingTasksHandler(msg)
    local pendingTasks = {}
    
    for taskId, queuedTask in pairs(HttpAdapter.outbox) do
        if queuedTask.status == "queued" then
            table.insert(pendingTasks, {
                id = taskId,
                task = queuedTask.task,
                queuedAt = queuedTask.queuedAt,
                attempts = queuedTask.attempts
            })
        end
    end
    
    -- Sort by queue time
    table.sort(pendingTasks, function(a, b)
        return a.queuedAt < b.queuedAt
    end)
    
    -- Limit to avoid large messages
    local maxTasks = tonumber(msg.Tags.MaxTasks) or 10
    if #pendingTasks > maxTasks then
        local limited = {}
        for i = 1, maxTasks do
            table.insert(limited, pendingTasks[i])
        end
        pendingTasks = limited
    end
    
    ao.send({
        Target = msg.From,
        Action = "Pending-Tasks",
        Count = tostring(#pendingTasks),
        Data = json.encode(pendingTasks)
    })
end

---
-- Clean up old completed/failed tasks
-- @param msg table - Cleanup request message
---
local function cleanupTasksHandler(msg)
    local maxAge = tonumber(msg.Tags.MaxAgeHours) or 24 -- Default 24 hours
    local cutoffTime = os.time() - (maxAge * 3600)
    
    local cleaned = 0
    local toRemove = {}
    
    for taskId, queuedTask in pairs(HttpAdapter.outbox) do
        if queuedTask.status == "completed" or queuedTask.status == "failed" then
            local completedTime = queuedTask.completedAt or queuedTask.failedAt
            if completedTime then
                -- Parse ISO date (simplified)
                local year, month, day, hour, min, sec = completedTime:match("(%d+)-(%d+)-(%d+)T(%d+):(%d+):(%d+)")
                if year then
                    local taskTime = os.time({
                        year = tonumber(year),
                        month = tonumber(month),
                        day = tonumber(day),
                        hour = tonumber(hour),
                        min = tonumber(min),
                        sec = tonumber(sec)
                    })
                    
                    if taskTime < cutoffTime then
                        table.insert(toRemove, taskId)
                        cleaned = cleaned + 1
                    end
                end
            end
        end
    end
    
    -- Remove old tasks
    for _, taskId in ipairs(toRemove) do
        HttpAdapter.outbox[taskId] = nil
    end
    
    ao.send({
        Target = msg.From,
        Action = "Tasks-Cleaned",
        Cleaned = tostring(cleaned)
    })
end

---
-- Get task details by ID
-- @param msg table - Request for specific task details
---
local function getTaskDetailsHandler(msg)
    local taskId = tonumber(msg.Tags.TaskId)
    if not taskId or not HttpAdapter.outbox[taskId] then
        ao.send({
            Target = msg.From,
            Action = "Error",
            Error = "Task not found: " .. tostring(taskId)
        })
        return
    end
    
    local queuedTask = HttpAdapter.outbox[taskId]
    ao.send({
        Target = msg.From,
        Action = "Task-Details",
        TaskId = tostring(taskId),
        Data = json.encode(queuedTask)
    })
end

-- Register handlers
Handlers = Handlers or {}
if Handlers.add then
    Handlers.add("enqueue-http-task", Handlers.utils.hasMatchingTag("Action", "Enqueue-HTTP-Task"), enqueueHttpTaskHandler)
    Handlers.add("get-outbox-status", Handlers.utils.hasMatchingTag("Action", "Get-Outbox-Status"), getOutboxStatusHandler)
    Handlers.add("mark-task-executing", Handlers.utils.hasMatchingTag("Action", "Mark-Task-Executing"), markTaskExecutingHandler)
    Handlers.add("task-completed", Handlers.utils.hasMatchingTag("Action", "Task-Completed"), taskCompletedHandler)
    Handlers.add("task-failed", Handlers.utils.hasMatchingTag("Action", "Task-Failed"), taskFailedHandler)
    Handlers.add("get-pending-tasks", Handlers.utils.hasMatchingTag("Action", "Get-Pending-Tasks"), getPendingTasksHandler)
    Handlers.add("cleanup-tasks", Handlers.utils.hasMatchingTag("Action", "Cleanup-Tasks"), cleanupTasksHandler)
    Handlers.add("get-task-details", Handlers.utils.hasMatchingTag("Action", "Get-Task-Details"), getTaskDetailsHandler)
end

return HttpAdapter