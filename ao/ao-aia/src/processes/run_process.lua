---
-- Run Process for AO-AIA system
-- Orchestrates individual workflow runs
---

local json = require('json')
local hasher = require('lib.hasher')
local redactor = require('lib.redactor')
local policyGuard = require('lib.policy_guard')

-- Constants
local APP_NAME = 'ao-aia'
local SPEC_VERSION = 'v1'

-- Process state
RunProcess = RunProcess or {}
RunProcess.runId = RunProcess.runId or nil
RunProcess.flowId = RunProcess.flowId or nil
RunProcess.flowDefinition = RunProcess.flowDefinition or nil
RunProcess.currentStep = RunProcess.currentStep or 0
RunProcess.cursorNodeId = RunProcess.cursorNodeId or nil
RunProcess.slots = RunProcess.slots or {}
RunProcess.slotsHash = RunProcess.slotsHash or {}
RunProcess.stepHistory = RunProcess.stepHistory or {}
RunProcess.runDigest = RunProcess.runDigest or ""
RunProcess.status = RunProcess.status or "initialized"
RunProcess.startedAt = RunProcess.startedAt or nil
RunProcess.endedAt = RunProcess.endedAt or nil

---
-- Initialize the run process
-- @param msg table - Initialization message
---
local function initializeRun(msg)
    RunProcess.runId = msg.Tags.RunId
    RunProcess.flowId = msg.Tags.FlowId
    RunProcess.startedAt = os.date("!%Y-%m-%dT%H:%M:%SZ")
    RunProcess.status = "running"
    
    -- Parse flow definition from message data
    local success, flowDef = pcall(json.decode, msg.Data or "{}")
    if not success then
        RunProcess.status = "failed"
        ao.send({
            Target = msg.From,
            Action = "Error",
            Error = "Invalid flow definition JSON"
        })
        return
    end
    
    RunProcess.flowDefinition = flowDef
    
    -- Parse inputs if provided
    local inputs = {}
    if msg.Tags.Inputs then
        local inputSuccess, inputData = pcall(json.decode, msg.Tags.Inputs)
        if inputSuccess then
            inputs = inputData
        end
    end
    
    -- Initialize slots with inputs
    for key, value in pairs(inputs) do
        RunProcess.slots[key] = value
        RunProcess.slotsHash[key] = hasher.sha256Hex(hasher.canonicalize(value))
    end
    
    -- Find starting node (node with no incoming edges)
    local incomingEdges = {}
    for _, edge in ipairs(flowDef.edges) do
        incomingEdges[edge.to] = true
    end
    
    local startingNode = nil
    for _, node in ipairs(flowDef.nodes) do
        if not incomingEdges[node.id] then
            startingNode = node
            break
        end
    end
    
    if not startingNode then
        RunProcess.status = "failed"
        ao.send({
            Target = msg.From,
            Action = "Error",
            Error = "No starting node found in flow"
        })
        return
    end
    
    RunProcess.cursorNodeId = startingNode.id
    
    -- Store initial RunState
    storeRunState()
    
    ao.send({
        Target = msg.From,
        Action = "Run-Initialized",
        RunId = RunProcess.runId,
        StartingNode = startingNode.id
    })
    
    -- Start execution
    tick()
end

---
-- Store current run state as Data-Item
---
function storeRunState()
    local runState = {
        runId = RunProcess.runId,
        cursorNodeId = RunProcess.cursorNodeId,
        stepIdx = RunProcess.currentStep,
        slotsHash = RunProcess.slotsHash,
        updatedAt = os.date("!%Y-%m-%dT%H:%M:%SZ")
    }
    
    local tags = {
        {name = "App-Name", value = APP_NAME},
        {name = "Spec-Version", value = SPEC_VERSION},
        {name = "Registry-PID", value = ao.id},
        {name = "Entity", value = "RunState"},
        {name = "Flow-Id", value = RunProcess.flowId},
        {name = "Run-PID", value = ao.id},
        {name = "Step-Idx", value = tostring(RunProcess.currentStep)},
        {name = "Created-At", value = runState.updatedAt},
        {name = "Author", value = Owner}
    }
    
    -- Simulate storing to Arweave
    local stateTxId = hasher.generateId()
    
    return stateTxId
end

---
-- Store run step as Data-Item
-- @param stepData table - The step data to store
-- @return string - The step TxID
---
local function storeRunStep(stepData)
    local tags = {
        {name = "App-Name", value = APP_NAME},
        {name = "Spec-Version", value = SPEC_VERSION},
        {name = "Registry-PID", value = ao.id},
        {name = "Entity", value = "RunStep"},
        {name = "Flow-Id", value = RunProcess.flowId},
        {name = "Run-PID", value = ao.id},
        {name = "Step-Idx", value = tostring(stepData.stepIdx)},
        {name = "Node-Id", value = stepData.node.id},
        {name = "Node-Type", value = stepData.node.type},
        {name = "Created-At", value = os.date("!%Y-%m-%dT%H:%M:%SZ")},
        {name = "Author", value = Owner}
    }
    
    if stepData.prevStepTxId then
        table.insert(tags, {name = "Prev-Step-TxId", value = stepData.prevStepTxId})
    end
    
    local stepTxId = hasher.generateId()
    stepData.stepTxId = stepTxId
    
    -- Store in step history
    RunProcess.stepHistory[stepData.stepIdx] = stepData
    
    return stepTxId
end

---
-- Find node by ID
-- @param nodeId string - The node ID to find
-- @return table - The node definition or nil
---
local function findNode(nodeId)
    if not RunProcess.flowDefinition or not RunProcess.flowDefinition.nodes then
        return nil
    end
    
    for _, node in ipairs(RunProcess.flowDefinition.nodes) do
        if node.id == nodeId then
            return node
        end
    end
    
    return nil
end

---
-- Find next nodes to execute
-- @param currentNodeId string - The current node ID
-- @return table - Array of next node IDs
---
local function findNextNodes(currentNodeId)
    local nextNodes = {}
    
    if not RunProcess.flowDefinition or not RunProcess.flowDefinition.edges then
        return nextNodes
    end
    
    for _, edge in ipairs(RunProcess.flowDefinition.edges) do
        if edge.from == currentNodeId then
            table.insert(nextNodes, edge.to)
        end
    end
    
    return nextNodes
end

---
-- Process template variables in a string
-- @param template string - The template string with {{ variable }} placeholders
-- @return string - The processed string
---
local function processTemplate(template)
    if not template or type(template) ~= "string" then
        return template
    end
    
    local result = template
    
    -- Replace {{ variable }} with values from slots
    for varName in string.gmatch(template, "{{%s*([%w_]+)%s*}}") do
        local value = RunProcess.slots[varName]
        if value then
            local valueStr = type(value) == "string" and value or json.encode(value)
            local pattern = "{{%s*" .. varName .. "%s*}}"
            result = string.gsub(result, pattern, valueStr)
        end
    end
    
    return result
end

---
-- Execute a node
-- @param node table - The node to execute
---
local function executeNode(node)
    RunProcess.currentStep = RunProcess.currentStep + 1
    local stepIdx = RunProcess.currentStep
    
    -- Create step data
    local stepData = {
        runId = RunProcess.runId,
        stepIdx = stepIdx,
        node = {id = node.id, type = node.type},
        status = "queued",
        timings = {startedAt = os.date("!%Y-%m-%dT%H:%M:%SZ")},
        prevDigest = RunProcess.runDigest,
        prevStepTxId = RunProcess.stepHistory[stepIdx - 1] and RunProcess.stepHistory[stepIdx - 1].stepTxId or nil
    }
    
    -- Prepare input for the node
    local nodeInput = {}
    for key, value in pairs(RunProcess.slots) do
        nodeInput[key] = value
    end
    
    stepData.inputCanonicalSha256 = hasher.sha256Hex(hasher.canonicalize(nodeInput))
    stepData.status = "executing"
    
    -- Store initial step
    storeRunStep(stepData)
    
    -- Execute based on node type
    if node.type == "llm" then
        executeLlmNode(node, stepData, nodeInput)
    elseif node.type == "http" then
        executeHttpNode(node, stepData, nodeInput)
    else
        -- Unknown node type
        stepData.status = "error"
        stepData.error = {code = "UNKNOWN_NODE_TYPE", message = "Unknown node type: " .. node.type}
        stepData.timings.endedAt = os.date("!%Y-%m-%dT%H:%M:%SZ")
        
        completeStep(stepData)
    end
end

---
-- Execute LLM node
-- @param node table - The LLM node
-- @param stepData table - The step data
-- @param nodeInput table - The input data
---
function executeLlmNode(node, stepData, nodeInput)
    local config = node.config
    local prompt = processTemplate(config.prompt)
    
    local llmTask = {
        action = "Exec-LLM",
        runProcessId = ao.id,
        runId = RunProcess.runId,
        stepIdx = stepData.stepIdx,
        nodeId = node.id,
        request = {
            provider = config.provider,
            model = config.model,
            system = config.system,
            temperature = config.temperature or 0,
            seed = config.seed,
            maxTokens = config.maxTokens,
            prompt = prompt
        },
        snapshot = true,
        inputCanonicalSha256 = stepData.inputCanonicalSha256
    }
    
    -- Send to LLM Adapter (in real implementation)
    ao.send({
        Target = "LLM_ADAPTER_ID", -- Should be configurable
        Action = "Enqueue-LLM-Task",
        Data = json.encode(llmTask)
    })
end

---
-- Execute HTTP node
-- @param node table - The HTTP node
-- @param stepData table - The step data  
-- @param nodeInput table - The input data
---
function executeHttpNode(node, stepData, nodeInput)
    local config = node.config
    local url = processTemplate(config.url)
    local body = config.bodyTemplate and processTemplate(config.bodyTemplate) or nil
    
    -- Check policy
    local policy = RunProcess.flowDefinition.policy
    local allowlist = policy and policy.httpAllowlist or nil
    
    local success, errorMsg = pcall(function()
        policyGuard.assertHttpAllowed(url, allowlist)
    end)
    
    if not success then
        stepData.status = "error"
        stepData.error = {code = "POLICY_VIOLATION", message = errorMsg}
        stepData.timings.endedAt = os.date("!%Y-%m-%dT%H:%M:%SZ")
        completeStep(stepData)
        return
    end
    
    local httpTask = {
        action = "Exec-HTTP",
        runProcessId = ao.id,
        runId = RunProcess.runId,
        stepIdx = stepData.stepIdx,
        nodeId = node.id,
        request = {
            url = url,
            method = config.method,
            headers = config.headers,
            body = body,
            timeoutMs = config.timeoutMs
        },
        snapshot = config.snapshot ~= false, -- Default to true
        policy = {httpAllowlist = allowlist},
        inputCanonicalSha256 = stepData.inputCanonicalSha256
    }
    
    -- Send to HTTP Adapter (in real implementation)
    ao.send({
        Target = "HTTP_ADAPTER_ID", -- Should be configurable
        Action = "Enqueue-HTTP-Task",
        Data = json.encode(httpTask)
    })
end

---
-- Complete a step with results
-- @param stepData table - The step data
---
function completeStep(stepData)
    stepData.timings.endedAt = stepData.timings.endedAt or os.date("!%Y-%m-%dT%H:%M:%SZ")
    
    -- Compute step digest
    stepData.stepDigest = hasher.computeStepDigest({
        inputSha256 = stepData.inputCanonicalSha256,
        outputSha256 = stepData.outputSha256,
        nodeMeta = stepData.node,
        snapshotTxId = stepData.snapshotTxId,
        prevDigest = stepData.prevDigest
    })
    
    -- Update run digest
    RunProcess.runDigest = stepData.stepDigest
    
    -- Store updated step
    storeRunStep(stepData)
    
    -- Store updated run state
    storeRunState()
    
    -- Continue execution if step succeeded
    if stepData.status == "ok" then
        -- Find next nodes
        local nextNodes = findNextNodes(RunProcess.cursorNodeId)
        
        if #nextNodes == 0 then
            -- Workflow completed
            completeRun("succeeded")
        else
            -- Execute next node (simple sequential execution for now)
            local nextNodeId = nextNodes[1]
            RunProcess.cursorNodeId = nextNodeId
            local nextNode = findNode(nextNodeId)
            
            if nextNode then
                executeNode(nextNode)
            else
                completeRun("failed", "Next node not found: " .. nextNodeId)
            end
        end
    else
        -- Step failed, complete run with failure
        completeRun("failed", stepData.error and stepData.error.message or "Step execution failed")
    end
end

---
-- Complete the run
-- @param status string - The final status
-- @param errorMsg string - Optional error message
---
function completeRun(status, errorMsg)
    RunProcess.status = status
    RunProcess.endedAt = os.date("!%Y-%m-%dT%H:%M:%SZ")
    
    -- Create run summary
    local runSummary = {
        runId = RunProcess.runId,
        status = status,
        steps = RunProcess.currentStep,
        runDigestFinal = RunProcess.runDigest,
        snapshotTxIds = {},
        startedAt = RunProcess.startedAt,
        endedAt = RunProcess.endedAt
    }
    
    -- Collect snapshot TxIds and compute usage stats
    local totalPromptTokens = 0
    local totalCompletionTokens = 0
    local httpCount = 0
    
    for _, stepData in pairs(RunProcess.stepHistory) do
        if stepData.snapshotTxId then
            table.insert(runSummary.snapshotTxIds, stepData.snapshotTxId)
        end
        
        if stepData.node.type == "llm" and stepData.usage then
            totalPromptTokens = totalPromptTokens + (stepData.usage.promptTokens or 0)
            totalCompletionTokens = totalCompletionTokens + (stepData.usage.completionTokens or 0)
        elseif stepData.node.type == "http" then
            httpCount = httpCount + 1
        end
    end
    
    if totalPromptTokens > 0 or totalCompletionTokens > 0 then
        runSummary.tokenUsage = {
            prompt = totalPromptTokens,
            completion = totalCompletionTokens
        }
    end
    
    if httpCount > 0 then
        runSummary.httpCount = httpCount
    end
    
    -- Store run summary
    local tags = {
        {name = "App-Name", value = APP_NAME},
        {name = "Spec-Version", value = SPEC_VERSION},
        {name = "Registry-PID", value = ao.id},
        {name = "Entity", value = "RunSummary"},
        {name = "Flow-Id", value = RunProcess.flowId},
        {name = "Run-PID", value = ao.id},
        {name = "Created-At", value = runSummary.endedAt},
        {name = "Author", value = Owner}
    }
    
    local summaryTxId = hasher.generateId()
    
    -- Notify completion
    ao.send({
        Target = Owner,
        Action = "Run-Completed",
        RunId = RunProcess.runId,
        Status = status,
        RunDigestFinal = RunProcess.runDigest,
        SummaryTxId = summaryTxId,
        Error = errorMsg
    })
end

---
-- Process tick - continue execution
---
function tick()
    if RunProcess.status ~= "running" then
        return
    end
    
    if RunProcess.cursorNodeId then
        local currentNode = findNode(RunProcess.cursorNodeId)
        if currentNode then
            executeNode(currentNode)
        else
            completeRun("failed", "Current node not found: " .. RunProcess.cursorNodeId)
        end
    end
end

---
-- Handle HTTP result from adapter
-- @param msg table - Message containing HTTP result
---
local function onHttpResultHandler(msg)
    local success, result = pcall(json.decode, msg.Data or "{}")
    if not success then
        ao.send({
            Target = msg.From,
            Action = "Error",
            Error = "Invalid JSON in HTTP result"
        })
        return
    end
    
    local stepIdx = tonumber(result.stepIdx)
    if not stepIdx or not RunProcess.stepHistory[stepIdx] then
        ao.send({
            Target = msg.From,
            Action = "Error",
            Error = "Invalid step index or step not found"
        })
        return
    end
    
    local stepData = RunProcess.stepHistory[stepIdx]
    
    -- Update step with result
    stepData.status = "ok"
    stepData.snapshotTxId = result.snapshotTxId
    stepData.timings.endedAt = os.date("!%Y-%m-%dT%H:%M:%SZ")
    
    -- Extract and store output
    local httpResult = result.http
    if httpResult then
        -- Apply redaction policy
        local policy = RunProcess.flowDefinition.policy
        local redactedResult = redactor.redact(httpResult, policy and policy.redact or nil)
        
        -- Store output in slots (simplified - in real implementation, apply extraction rules)
        RunProcess.slots["http_result"] = redactedResult
        RunProcess.slotsHash["http_result"] = hasher.sha256Hex(hasher.canonicalize(redactedResult))
        
        stepData.outputSha256 = RunProcess.slotsHash["http_result"]
    end
    
    completeStep(stepData)
    
    ao.send({
        Target = msg.From,
        Action = "HTTP-Result-Processed",
        StepIdx = tostring(stepIdx),
        RunStepTxId = stepData.stepTxId
    })
end

---
-- Handle LLM result from adapter
-- @param msg table - Message containing LLM result
---
local function onLlmResultHandler(msg)
    local success, result = pcall(json.decode, msg.Data or "{}")
    if not success then
        ao.send({
            Target = msg.From,
            Action = "Error",
            Error = "Invalid JSON in LLM result"
        })
        return
    end
    
    local stepIdx = tonumber(result.stepIdx)
    if not stepIdx or not RunProcess.stepHistory[stepIdx] then
        ao.send({
            Target = msg.From,
            Action = "Error",
            Error = "Invalid step index or step not found"
        })
        return
    end
    
    local stepData = RunProcess.stepHistory[stepIdx]
    
    -- Update step with result
    stepData.status = "ok"
    stepData.snapshotTxId = result.snapshotTxId
    stepData.timings.endedAt = os.date("!%Y-%m-%dT%H:%M:%SZ")
    
    -- Extract and store output
    local llmResult = result.llm
    if llmResult then
        -- Store output in slots
        RunProcess.slots["llm_result"] = llmResult.text
        RunProcess.slotsHash["llm_result"] = hasher.sha256Hex(hasher.canonicalize(llmResult.text))
        
        stepData.outputSha256 = RunProcess.slotsHash["llm_result"]
        stepData.usage = llmResult.usage
    end
    
    completeStep(stepData)
    
    ao.send({
        Target = msg.From,
        Action = "LLM-Result-Processed",
        StepIdx = tostring(stepIdx),
        RunStepTxId = stepData.stepTxId
    })
end

---
-- Get current status
-- @param msg table - Status request message
---
local function getStatusHandler(msg)
    local stateTxId = storeRunState()
    
    ao.send({
        Target = msg.From,
        Action = "Run-Status",
        RunId = RunProcess.runId,
        CursorNodeId = RunProcess.cursorNodeId,
        StepIdx = tostring(RunProcess.currentStep),
        Status = RunProcess.status,
        StateTxId = stateTxId
    })
end

-- Register handlers
Handlers = Handlers or {}
if Handlers.add then
    Handlers.add("initialize-run", Handlers.utils.hasMatchingTag("Action", "Initialize-Run"), initializeRun)
    Handlers.add("tick", Handlers.utils.hasMatchingTag("Action", "Tick"), tick)
    Handlers.add("http-result", Handlers.utils.hasMatchingTag("Action", "HTTP-Result"), onHttpResultHandler)
    Handlers.add("llm-result", Handlers.utils.hasMatchingTag("Action", "LLM-Result"), onLlmResultHandler)
    Handlers.add("get-status", Handlers.utils.hasMatchingTag("Action", "Get-Status"), getStatusHandler)
end

return RunProcess