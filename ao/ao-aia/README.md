# AO-AIA (AO AI Agent) System

A comprehensive AI workflow orchestration system built on the AO (Arweave Orbit) platform. AO-AIA provides a fully on-chain, verifiable, and decentralized system for defining and executing AI-powered workflows with LLM and HTTP interactions.

## Overview

AO-AIA implements a complete workflow engine that stores all data on Arweave and uses AO processes for orchestration. Key features:

- **Fully On-Chain**: All workflow definitions, execution logs, and results stored as Arweave Data-Items
- **Verifiable**: Complete audit trail with cryptographic hashes and digest chains
- **Stateless Executors**: External services perform actual LLM/HTTP calls without maintaining state
- **Privacy-First**: Built-in redaction of sensitive information before storage
- **Policy Enforcement**: URL allowlists and security policies

## Architecture

### Core Components

1. **FlowRegistry Process** - Main coordinator for workflow definitions and versions
2. **Run Process** - Dedicated orchestrator for each workflow execution (spawned per run)
3. **LLM Adapter Process** - Manages LLM execution task queuing
4. **HTTP Adapter Process** - Manages HTTP execution task queuing
5. **Stateless Executors** - Off-chain workers that execute actual LLM/HTTP calls

### Data Storage

All persistent data is stored as Arweave Data-Items with consistent tagging:

- **Flow**: Workflow definitions with JCS canonicalization
- **FlowIndex**: Version index chains (append-only)
- **RunAnchor**: Run startup records
- **RunStep**: Step execution logs with digest chains
- **RunState**: Minimal state snapshots
- **RunSummary**: Final run results and statistics
- **Snapshot**: Raw LLM/HTTP response data (redacted)

## Flow Definition Format

```lua
{
  flowId = "my-workflow",
  version = 1,
  nodes = {
    {
      id = "llm1",
      type = "llm",
      config = {
        provider = "openai",
        model = "gpt-4",
        prompt = "Analyze: {{input}}",
        temperature = 0
      }
    },
    {
      id = "http1", 
      type = "http",
      config = {
        url = "https://api.example.com/data",
        method = "POST",
        bodyTemplate = '{"query": "{{llm_result}}"}'
      }
    }
  },
  edges = {
    {from = "llm1", to = "http1"}
  },
  policy = {
    httpAllowlist = {"api.example.com", "*.trusted.com"},
    redact = {
      {path = "$.api_key", strategy = "mask"}
    }
  }
}
```

## API Reference

### FlowRegistry Process

- `Put-Flow` - Store new flow definition
- `Get-Flow` - Retrieve flow definition
- `List-Flows` - List all flows with latest versions
- `Start-Run` - Begin workflow execution

### Run Process

- `Initialize-Run` - Set up new run instance
- `HTTP-Result` - Receive HTTP execution results
- `LLM-Result` - Receive LLM execution results
- `Get-Status` - Get current run status

### Adapter Processes

- `Enqueue-HTTP-Task` / `Enqueue-LLM-Task` - Queue execution tasks
- `Get-Outbox-Status` - Check task queue status
- `Get-Pending-Tasks` - Retrieve queued tasks for execution

## Building

The project uses amalg.lua to combine Lua modules into deployable processes:

```bash
# Install dependencies (if needed)
./scripts/install_deps.sh

# Build all processes
./scripts/build.sh
```

This creates four built files:
- `build/process.lua` - FlowRegistry Process
- `build/run_process.lua` - Run Process template  
- `build/llm_adapter.lua` - LLM Adapter Process
- `build/http_adapter.lua` - HTTP Adapter Process

## Testing

Run the test suite using Busted:

```bash
./scripts/test.sh
```

## Deployment

Deploy processes using AOForm:

```bash
# Set your wallet
export WALLET_JSON="$(cat ~/.aos.json)"

# Deploy all processes
aoform apply
```

## Security Features

- **Redaction**: Automatic removal/masking of API keys, tokens, and sensitive headers
- **Policy Guards**: URL allowlist enforcement with wildcard support
- **Audit Trail**: Complete execution history with cryptographic verification
- **Sandboxing**: Stateless executors prevent state leakage between runs

## Verification

The system enables complete verification without external databases:

1. Retrieve RunAnchor chain for a flow to find all runs
2. Follow RunStep chains for each run to get execution sequence
3. Verify each step's snapshot data matches recorded hashes
4. Recompute digest chain to validate run integrity

## Directory Structure

```
ao-aia/
├── src/
│   ├── lib/                    # Utility modules
│   │   ├── hasher.lua         # JCS canonicalization and hashing
│   │   ├── redactor.lua       # Sensitive data redaction
│   │   └── policy_guard.lua   # Security policy enforcement
│   ├── processes/             # Core process implementations
│   │   ├── flow_registry.lua  # Flow management
│   │   ├── run_process.lua    # Run orchestration
│   │   ├── llm_adapter.lua    # LLM task management
│   │   └── http_adapter.lua   # HTTP task management
│   ├── main.lua               # FlowRegistry entry point
│   ├── run_main.lua          # Run Process entry point
│   ├── llm_adapter_main.lua  # LLM Adapter entry point
│   ├── http_adapter_main.lua # HTTP Adapter entry point
│   └── test/                  # Test suite
├── scripts/                   # Build and deployment scripts
├── processes.yaml            # AOForm deployment configuration
└── README.md
```

## Examples

See the test files for usage examples, or check the CLAUDE.md file for detailed specifications and architectural decisions.

## License

This project follows the same license as the AO starter kit framework.