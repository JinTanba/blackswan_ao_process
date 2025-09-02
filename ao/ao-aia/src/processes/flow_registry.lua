---
-- FlowRegistry Process for AO-AIA system
-- Manages flow definitions, versions, and run orchestration
---

local json = require('json')
local hasher = require('lib.hasher')
local policyGuard = require('lib.policy_guard')

-- Constants
local APP_NAME = 'ao-aia'
local SPEC_VERSION = 'v1'

-- Process state
FlowRegistry = FlowRegistry or {}
FlowRegistry.flows = FlowRegistry.flows or {}
FlowRegistry.flowIndex = FlowRegistry.flowIndex or {}
FlowRegistry.runAnchors = FlowRegistry.runAnchors or {}

---
-- Validate flow definition structure
-- @param def table - The flow definition to validate
-- @return boolean, string - True if valid, error message if not
---
local function validateFlowDefinition(def)
    if not def or type(def) ~= "table" then
        return false, "Flow definition must be a table"
    end
    
    -- Required fields
    if not def.flowId or type(def.flowId) ~= "string" then
        return false, "flowId is required and must be a string"
    end
    
    if not def.version or type(def.version) ~= "number" then
        return false, "version is required and must be a number"
    end
    
    if not def.nodes or type(def.nodes) ~= "table" then
        return false, "nodes is required and must be an array"
    end
    
    if not def.edges or type(def.edges) ~= "table" then
        return false, "edges is required and must be an array"
    end
    
    -- Validate nodes
    local nodeIds = {}
    for i, node in ipairs(def.nodes) do
        if not node.id or type(node.id) ~= "string" then
            return false, "nodes[" .. i .. "].id is required and must be a string"
        end
        
        if nodeIds[node.id] then
            return false, "Duplicate node ID: " .. node.id
        end
        nodeIds[node.id] = true
        
        if not node.type or (node.type ~= "llm" and node.type ~= "http") then
            return false, "nodes[" .. i .. "].type must be 'llm' or 'http'"
        end
        
        if not node.config or type(node.config) ~= "table" then
            return false, "nodes[" .. i .. "].config is required and must be a table"
        end
        
        -- Validate node-specific config
        if node.type == "llm" then
            if not node.config.provider or not node.config.model or not node.config.prompt then
                return false, "LLM nodes require provider, model, and prompt in config"
            end
        elseif node.type == "http" then
            if not node.config.url or not node.config.method then
                return false, "HTTP nodes require url and method in config"
            end
        end
    end
    
    -- Validate edges
    for i, edge in ipairs(def.edges) do
        if not edge.from or not nodeIds[edge.from] then
            return false, "edges[" .. i .. "].from references unknown node: " .. tostring(edge.from)
        end
        
        if not edge.to or not nodeIds[edge.to] then
            return false, "edges[" .. i .. "].to references unknown node: " .. tostring(edge.to)
        end
    end
    
    -- Validate policy if present
    if def.policy then
        local valid, errorMsg = policyGuard.validateFlowPolicy(def.policy)
        if not valid then
            return false, errorMsg
        end
    end
    
    return true
end

---
-- Store flow definition as Data-Item
-- @param def table - The flow definition
-- @return string, string - flowTxId, flowHash
---
local function storeFlowAsDataItem(def)
    local canonicalDef = hasher.canonicalize(def)
    local flowHash = hasher.sha256Hex(canonicalDef)
    
    -- Create Data-Item tags
    local tags = {
        {name = "App-Name", value = APP_NAME},
        {name = "Spec-Version", value = SPEC_VERSION},
        {name = "Registry-PID", value = ao.id},
        {name = "Entity", value = "Flow"},
        {name = "Flow-Id", value = def.flowId},
        {name = "Flow-Version", value = tostring(def.version)},
        {name = "Flow-Hash", value = flowHash},
        {name = "Created-At", value = os.date("!%Y-%m-%dT%H:%M:%SZ")},
        {name = "Author", value = Owner}
    }
    
    -- Send to Arweave (in real AO environment)
    local flowTxId
    if ao and ao.send then
        local result = ao.send({
            Target = ao.id,
            Action = "Store-Data-Item",
            Data = canonicalDef,
            Tags = tags
        })
        flowTxId = result and result.id or hasher.generateId()
    else
        -- Simulate for testing
        flowTxId = hasher.generateId()
    end
    
    return flowTxId, flowHash
end

---
-- Store FlowIndex entry as Data-Item
-- @param entry table - The flow index entry
-- @return string - indexTxId
---
local function storeFlowIndexAsDataItem(entry)
    local canonicalEntry = hasher.canonicalize(entry)
    
    local tags = {
        {name = "App-Name", value = APP_NAME},
        {name = "Spec-Version", value = SPEC_VERSION},
        {name = "Registry-PID", value = ao.id},
        {name = "Entity", value = "FlowIndex"},
        {name = "Flow-Id", value = entry.flowId},
        {name = "Flow-Version", value = tostring(entry.version)},
        {name = "Created-At", value = entry.createdAt},
        {name = "Author", value = Owner}
    }
    
    if entry.prevTxId then
        table.insert(tags, {name = "Prev-TxId", value = entry.prevTxId})
    end
    
    local indexTxId
    if ao and ao.send then
        local result = ao.send({
            Target = ao.id,
            Action = "Store-Data-Item",
            Data = canonicalEntry,
            Tags = tags
        })
        indexTxId = result and result.id or hasher.generateId()
    else
        indexTxId = hasher.generateId()
    end
    
    return indexTxId
end

---
-- Put flow definition
-- @param msg table - The message containing flow definition
---
local function putFlowHandler(msg)
    local success, def = pcall(json.decode, msg.Data or "{}")
    if not success then
        ao.send({
            Target = msg.From,
            Action = "Error",
            Error = "Invalid JSON in flow definition"
        })
        return
    end
    
    -- Validate flow definition
    local valid, errorMsg = validateFlowDefinition(def)
    if not valid then
        ao.send({
            Target = msg.From,
            Action = "Error",
            Error = errorMsg
        })
        return
    end
    
    -- Check if flow version already exists
    local flowKey = def.flowId .. "_" .. def.version
    if FlowRegistry.flows[flowKey] then
        ao.send({
            Target = msg.From,
            Action = "Error",
            Error = "Flow version already exists: " .. flowKey
        })
        return
    end
    
    -- Store flow as Data-Item
    local flowTxId, flowHash = storeFlowAsDataItem(def)
    
    -- Create FlowIndex entry
    local prevTxId = nil
    if FlowRegistry.flowIndex[def.flowId] then
        prevTxId = FlowRegistry.flowIndex[def.flowId].txId
    end
    
    local indexEntry = {
        flowId = def.flowId,
        version = def.version,
        flowTxId = flowTxId,
        flowHash = flowHash,
        prevTxId = prevTxId,
        createdAt = os.date("!%Y-%m-%dT%H:%M:%SZ")
    }
    
    local indexTxId = storeFlowIndexAsDataItem(indexEntry)
    
    -- Update in-memory state
    FlowRegistry.flows[flowKey] = {
        definition = def,
        flowTxId = flowTxId,
        flowHash = flowHash,
        createdAt = indexEntry.createdAt
    }
    
    FlowRegistry.flowIndex[def.flowId] = {
        latestVersion = def.version,
        txId = indexTxId,
        prevTxId = prevTxId
    }
    
    ao.send({
        Target = msg.From,
        Action = "Flow-Stored",
        FlowId = def.flowId,
        Version = tostring(def.version),
        FlowTxId = flowTxId,
        FlowHash = flowHash,
        IndexTxId = indexTxId
    })
end

---
-- Get flow definition
-- @param msg table - The message containing flow query
---
local function getFlowHandler(msg)
    local flowId = msg.Tags.FlowId or msg.Tags["Flow-Id"]
    local version = tonumber(msg.Tags.Version or msg.Tags["Flow-Version"])
    
    if not flowId then
        ao.send({
            Target = msg.From,
            Action = "Error",
            Error = "FlowId is required"
        })
        return
    end
    
    -- Use latest version if not specified
    if not version then
        local indexInfo = FlowRegistry.flowIndex[flowId]
        if not indexInfo then
            ao.send({
                Target = msg.From,
                Action = "Error",
                Error = "Flow not found: " .. flowId
            })
            return
        end
        version = indexInfo.latestVersion
    end
    
    local flowKey = flowId .. "_" .. version
    local flowInfo = FlowRegistry.flows[flowKey]
    
    if not flowInfo then
        ao.send({
            Target = msg.From,
            Action = "Error",
            Error = "Flow version not found: " .. flowKey
        })
        return
    end
    
    ao.send({
        Target = msg.From,
        Action = "Flow-Definition",
        FlowId = flowId,
        Version = tostring(version),
        Data = json.encode(flowInfo.definition),
        FlowTxId = flowInfo.flowTxId,
        FlowHash = flowInfo.flowHash
    })
end

---
-- List flows
-- @param msg table - The message requesting flow list
---
local function listFlowsHandler(msg)
    local flowList = {}
    
    for flowId, indexInfo in pairs(FlowRegistry.flowIndex) do
        table.insert(flowList, {
            flowId = flowId,
            latestVersion = indexInfo.latestVersion
        })
    end
    
    ao.send({
        Target = msg.From,
        Action = "Flow-List",
        Data = json.encode(flowList)
    })
end

---
-- Start a run
-- @param msg table - The message containing run parameters
---
local function startRunHandler(msg)
    local success, params = pcall(json.decode, msg.Data or "{}")
    if not success then
        ao.send({
            Target = msg.From,
            Action = "Error",
            Error = "Invalid JSON in run parameters"
        })
        return
    end
    
    if not params.flowId then
        ao.send({
            Target = msg.From,
            Action = "Error",
            Error = "flowId is required"
        })
        return
    end
    
    -- Use latest version if not specified
    local version = params.version
    if not version then
        local indexInfo = FlowRegistry.flowIndex[params.flowId]
        if not indexInfo then
            ao.send({
                Target = msg.From,
                Action = "Error",
                Error = "Flow not found: " .. params.flowId
            })
            return
        end
        version = indexInfo.latestVersion
    end
    
    -- Check if flow exists
    local flowKey = params.flowId .. "_" .. version
    if not FlowRegistry.flows[flowKey] then
        ao.send({
            Target = msg.From,
            Action = "Error",
            Error = "Flow version not found: " .. flowKey
        })
        return
    end
    
    -- Generate IDs
    local runId = hasher.generateId()
    local runProcessId = hasher.generateId() -- In real AO, this would spawn a process
    
    -- Create RunAnchor
    local inputsHash = hasher.sha256Hex(hasher.canonicalize(params.inputs or {}))
    local prevRunTxId = FlowRegistry.runAnchors[params.flowId] and FlowRegistry.runAnchors[params.flowId].txId or nil
    
    local runAnchor = {
        flowId = params.flowId,
        version = version,
        runId = runId,
        runProcessId = runProcessId,
        inputsHash = inputsHash,
        prevTxId = prevRunTxId,
        createdAt = os.date("!%Y-%m-%dT%H:%M:%SZ")
    }
    
    -- Store RunAnchor as Data-Item
    local runAnchorTxId = hasher.generateId() -- In real implementation, store to Arweave
    
    -- Update in-memory state
    FlowRegistry.runAnchors[params.flowId] = {
        txId = runAnchorTxId,
        prevTxId = prevRunTxId,
        runId = runId,
        runProcessId = runProcessId
    }
    
    -- In real implementation, spawn Run Process here
    -- ao.spawn(runProcessId, {...})
    
    ao.send({
        Target = msg.From,
        Action = "Run-Started",
        RunId = runId,
        RunProcessId = runProcessId,
        RunAnchorTxId = runAnchorTxId,
        FlowId = params.flowId,
        Version = tostring(version)
    })
end

-- Register handlers
Handlers = Handlers or {}
if Handlers.add then
    Handlers.add("put-flow", Handlers.utils.hasMatchingTag("Action", "Put-Flow"), putFlowHandler)
    Handlers.add("get-flow", Handlers.utils.hasMatchingTag("Action", "Get-Flow"), getFlowHandler)
    Handlers.add("list-flows", Handlers.utils.hasMatchingTag("Action", "List-Flows"), listFlowsHandler)
    Handlers.add("start-run", Handlers.utils.hasMatchingTag("Action", "Start-Run"), startRunHandler)
end

return FlowRegistry