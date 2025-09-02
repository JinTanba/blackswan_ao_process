# AO-AIA Testing with AOS

This guide shows how to test the AO-AIA system using the AOS environment.

## Prerequisites

- AOS installed (`npm install -g aos`)
- Wallet setup at `~/.aos.json` (AOS creates this automatically)

## Starting AOS

1. Start AOS with a named process:
```bash
aos ao-aia-test
```

2. Load the test process:
```lua
.load aos_test_process.lua
```

## Testing Commands

Once the process is loaded, you can test it using these commands in the AOS console:

### 1. Basic Info Test
```lua
Send({ Target = ao.id, Action = "Info" })
```
Expected response: Process information with name, version, and counts.

### 2. Health Check
```lua
Send({ Target = ao.id, Action = "Health" })
```
Expected response: Health status with flow and run counts.

### 3. Test Data Redaction
```lua
Send({ Target = ao.id, Action = "Test-Redaction" })
```
Expected response: Shows how sensitive data (api_key, password) gets redacted.

### 4. Create a Flow
```lua
Send({ 
  Target = ao.id, 
  Action = "Put-Flow",
  Data = require('json').encode({
    flowId = "demo-workflow",
    version = 1,
    nodes = {
      {
        id = "llm1",
        type = "llm", 
        config = {
          provider = "openai",
          model = "gpt-4",
          prompt = "Analyze: {{input}}"
        }
      }
    },
    edges = {},
    policy = {
      httpAllowlist = {"api.openai.com"}
    }
  })
})
```
Expected response: Flow-Stored confirmation with flowId and hash.

### 5. List Flows
```lua
Send({ Target = ao.id, Action = "List-Flows" })
```
Expected response: Array of all stored flows with metadata.

### 6. Get Specific Flow
```lua
Send({ 
  Target = ao.id, 
  Action = "Get-Flow",
  Tags = { FlowId = "demo-workflow" }
})
```
Expected response: Complete flow definition data.

### 7. Start a Run
```lua
Send({
  Target = ao.id,
  Action = "Start-Run", 
  Data = require('json').encode({
    flowId = "demo-workflow",
    inputs = {
      input = "Hello World",
      api_key = "secret-key-123"  -- This will be redacted in storage
    }
  })
})
```
Expected response: Run-Started with runId and inputsHash.

## Verification Steps

### Check Message Inbox
```lua
#Inbox
```
This shows all received messages (responses from your tests).

### View Latest Message
```lua
Inbox[#Inbox]
```
Shows the most recent response from the process.

### Check Process State
```lua
-- View stored flows
for k, v in pairs(FlowRegistry.flows) do
  print(k, v.definition.flowId)
end

-- View stored runs  
for i, run in ipairs(FlowRegistry.runs) do
  print(i, run.runId, run.status)
end
```

## Expected Workflow

1. **Process Loading**: The test process loads with all handlers registered
2. **Flow Registration**: Put-Flow creates and validates flow definitions
3. **Data Security**: Sensitive data gets redacted before storage
4. **Run Management**: Start-Run creates execution records
5. **State Persistence**: All data stored in process memory (would be Arweave in production)

## Key Features Demonstrated

- ✅ **Message Handling**: Proper AO message routing and responses
- ✅ **Data Validation**: Flow definition validation and error handling  
- ✅ **Security**: Sensitive data redaction (api_key, password, token)
- ✅ **State Management**: In-process storage with hash verification
- ✅ **JSON Processing**: Parsing and encoding flow definitions
- ✅ **Error Handling**: Graceful error responses for invalid inputs

## Production Differences

In a full production deployment:

1. **Data Storage**: Uses Arweave Data-Items instead of process memory
2. **Process Spawning**: Run-Start would spawn dedicated Run Processes
3. **Stateless Executors**: External workers would handle LLM/HTTP calls
4. **Digest Chains**: Complete cryptographic verification chains
5. **Policy Enforcement**: Full URL allowlist and security validation

## Troubleshooting

- **Process not responding**: Check if handlers loaded correctly
- **JSON errors**: Verify JSON encoding in Send() commands  
- **Missing responses**: Check Inbox with `#Inbox` and `Inbox[#Inbox]`
- **State issues**: Restart AOS and reload the process

This test demonstrates the core AO-AIA functionality working correctly in the AOS environment!