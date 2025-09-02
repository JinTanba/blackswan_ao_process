-- AO-AIA Test Process for AOS
-- This is a simplified version that can be loaded directly into AOS for testing

print("🚀 Loading AO-AIA Test Process...")

-- Version info
Version = "0.1.0"
Name = "AO-AIA Test Process"

-- Simple state storage
FlowRegistry = FlowRegistry or {}
FlowRegistry.flows = FlowRegistry.flows or {}
FlowRegistry.runs = FlowRegistry.runs or {}

-- Simple hasher
local function simpleHash(data)
    local hash = 0
    local str = tostring(data)
    for i = 1, #str do
        hash = (hash * 31 + string.byte(str, i)) % (2^32)
    end
    return string.format("%08x", hash)
end

-- Simple canonicalize
local function canonicalize(obj)
    if type(obj) == "table" then
        local keys = {}
        for k in pairs(obj) do table.insert(keys, k) end
        table.sort(keys)
        
        local result = {}
        for _, k in ipairs(keys) do
            local v = obj[k]
            if type(v) == "table" then
                v = canonicalize(v)
            end
            table.insert(result, '"' .. k .. '":' .. (type(v) == "string" and '"' .. v .. '"' or tostring(v)))
        end
        return '{' .. table.concat(result, ',') .. '}'
    end
    return tostring(obj)
end

-- Redactor for sensitive data
local function redactSensitive(data)
    if type(data) ~= "table" then return data end
    
    local result = {}
    for k, v in pairs(data) do
        local key = string.lower(k)
        if string.match(key, "key") or string.match(key, "password") or string.match(key, "token") then
            result[k] = "***REDACTED***"
        elseif type(v) == "table" then
            result[k] = redactSensitive(v)
        else
            result[k] = v
        end
    end
    return result
end

-- Info handler
Handlers.add(
    "info",
    Handlers.utils.hasMatchingTag("Action", "Info"),
    function(msg)
        ao.send({
            Target = msg.From,
            Action = "Info-Response",
            Name = Name,
            Version = Version,
            ProcessType = "AO-AIA-Test",
            FlowCount = tostring(#FlowRegistry.flows),
            RunCount = tostring(#FlowRegistry.runs)
        })
        print("📋 Info request handled for " .. msg.From)
    end
)

-- Put Flow handler
Handlers.add(
    "put-flow",
    Handlers.utils.hasMatchingTag("Action", "Put-Flow"),
    function(msg)
        print("📥 Received Put-Flow request from " .. msg.From)
        
        local success, flowDef = pcall(function()
            return require('json').decode(msg.Data)
        end)
        
        if not success then
            ao.send({
                Target = msg.From,
                Action = "Error",
                Error = "Invalid JSON in flow definition"
            })
            return
        end
        
        -- Basic validation
        if not flowDef.flowId or not flowDef.version or not flowDef.nodes then
            ao.send({
                Target = msg.From,
                Action = "Error", 
                Error = "Flow definition missing required fields"
            })
            return
        end
        
        -- Store flow
        local flowKey = flowDef.flowId .. "_" .. flowDef.version
        local flowHash = simpleHash(canonicalize(flowDef))
        
        FlowRegistry.flows[flowKey] = {
            definition = flowDef,
            hash = flowHash,
            createdAt = os.time()
        }
        
        ao.send({
            Target = msg.From,
            Action = "Flow-Stored",
            FlowId = flowDef.flowId,
            Version = tostring(flowDef.version),
            FlowHash = flowHash
        })
        
        print("✅ Stored flow: " .. flowDef.flowId .. " v" .. flowDef.version)
    end
)

-- Get Flow handler
Handlers.add(
    "get-flow",
    Handlers.utils.hasMatchingTag("Action", "Get-Flow"),
    function(msg)
        local flowId = msg.Tags.FlowId or msg.Tags["Flow-Id"]
        local version = msg.Tags.Version or msg.Tags["Flow-Version"]
        
        if not flowId then
            ao.send({
                Target = msg.From,
                Action = "Error",
                Error = "FlowId is required"
            })
            return
        end
        
        local flowKey = flowId .. "_" .. (version or "1")
        local flowData = FlowRegistry.flows[flowKey]
        
        if not flowData then
            ao.send({
                Target = msg.From,
                Action = "Error",
                Error = "Flow not found: " .. flowKey
            })
            return
        end
        
        ao.send({
            Target = msg.From,
            Action = "Flow-Definition",
            FlowId = flowId,
            Version = version or "1",
            Data = require('json').encode(flowData.definition),
            FlowHash = flowData.hash
        })
        
        print("📤 Sent flow definition: " .. flowKey)
    end
)

-- List Flows handler
Handlers.add(
    "list-flows",
    Handlers.utils.hasMatchingTag("Action", "List-Flows"),
    function(msg)
        local flowList = {}
        for key, flowData in pairs(FlowRegistry.flows) do
            local flowId = flowData.definition.flowId
            local version = flowData.definition.version
            table.insert(flowList, {
                flowId = flowId,
                version = version,
                hash = flowData.hash,
                createdAt = flowData.createdAt
            })
        end
        
        ao.send({
            Target = msg.From,
            Action = "Flow-List",
            Data = require('json').encode(flowList)
        })
        
        print("📤 Sent flow list with " .. #flowList .. " flows")
    end
)

-- Start Run handler
Handlers.add(
    "start-run",
    Handlers.utils.hasMatchingTag("Action", "Start-Run"),
    function(msg)
        print("🏃 Received Start-Run request from " .. msg.From)
        
        local success, params = pcall(function()
            return require('json').decode(msg.Data)
        end)
        
        if not success or not params.flowId then
            ao.send({
                Target = msg.From,
                Action = "Error",
                Error = "Invalid run parameters"
            })
            return
        end
        
        local flowKey = params.flowId .. "_" .. (params.version or "1")
        local flowData = FlowRegistry.flows[flowKey]
        
        if not flowData then
            ao.send({
                Target = msg.From,
                Action = "Error",
                Error = "Flow not found: " .. flowKey
            })
            return
        end
        
        -- Create run record
        local runId = "run-" .. os.time() .. "-" .. math.random(1000, 9999)
        local inputsHash = simpleHash(canonicalize(params.inputs or {}))
        
        local runRecord = {
            runId = runId,
            flowId = params.flowId,
            version = params.version or 1,
            inputs = redactSensitive(params.inputs or {}),
            inputsHash = inputsHash,
            status = "started",
            createdAt = os.time()
        }
        
        table.insert(FlowRegistry.runs, runRecord)
        
        ao.send({
            Target = msg.From,
            Action = "Run-Started",
            RunId = runId,
            FlowId = params.flowId,
            InputsHash = inputsHash
        })
        
        print("✅ Started run: " .. runId)
    end
)

-- Test redaction handler
Handlers.add(
    "test-redaction",
    Handlers.utils.hasMatchingTag("Action", "Test-Redaction"),
    function(msg)
        local testData = {
            username = "john",
            api_key = "secret-123",
            password = "secret-password",
            public_data = "this is safe"
        }
        
        local redacted = redactSensitive(testData)
        
        ao.send({
            Target = msg.From,
            Action = "Redaction-Test-Result",
            Original = require('json').encode(testData),
            Redacted = require('json').encode(redacted)
        })
        
        print("🔒 Redaction test completed for " .. msg.From)
    end
)

-- Health check handler
Handlers.add(
    "health",
    Handlers.utils.hasMatchingTag("Action", "Health"),
    function(msg)
        ao.send({
            Target = msg.From,
            Action = "Health-Response",
            Status = "healthy",
            FlowCount = tostring(#FlowRegistry.flows),
            RunCount = tostring(#FlowRegistry.runs),
            Timestamp = tostring(os.time())
        })
        print("💚 Health check completed for " .. msg.From)
    end
)

print("✅ AO-AIA Test Process loaded successfully!")
print("📋 Available actions: Info, Put-Flow, Get-Flow, List-Flows, Start-Run, Test-Redaction, Health")
print("🔧 Use aos command line to send messages to this process")

-- Show usage examples
print("")
print("📖 Usage Examples:")
print("Send({ Target = ao.id, Action = 'Info' })")
print("Send({ Target = ao.id, Action = 'Health' })")
print("Send({ Target = ao.id, Action = 'Test-Redaction' })")
print("")