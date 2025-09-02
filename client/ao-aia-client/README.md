# AO-AIA TypeScript Client

A comprehensive TypeScript client library for interacting with the AO-AIA (AO AI Agent) workflow orchestration system.

## Features

- 🔗 **Full AO Integration** - Built on `@permaweb/aoconnect`
- 🛡️ **Type Safety** - Complete TypeScript definitions
- 🔄 **Real-time Monitoring** - Monitor workflow runs in real-time
- 🧩 **Modular Design** - Use individual clients or the combined client
- 📝 **Comprehensive Examples** - Ready-to-use code examples
- ✅ **Built-in Validation** - Client-side validation of workflows

## Installation

```bash
npm install ao-aia-client
```

## Quick Start

```typescript
import { AOAIAClient, AOAIAUtils } from 'ao-aia-client';

// Initialize client
const client = new AOAIAClient({
  processId: 'your-flow-registry-process-id',
  wallet: yourWallet // JWK wallet object
});

// Create a simple LLM workflow
const flow = AOAIAUtils.createSimpleLLMFlow(
  'text-analysis',
  'Analyze: {{input}}'
);

// Register and run the workflow
const { flow: flowResult, run, runClient } = await client.createAndRunFlow(
  flow,
  { input: 'Hello, AI world!' }
);

// Monitor progress
for await (const update of runClient.monitorRun()) {
  console.log('Progress:', update);
  if (['succeeded', 'failed'].includes(update.status)) break;
}
```

## API Reference

### AOAIAClient

Main client that combines all functionality:

```typescript
const client = new AOAIAClient({
  processId: 'flow-registry-process-id',
  wallet: walletObject,
  // Optional settings:
  gatewayUrl: 'https://arweave.net',
  cuUrl: 'https://cu.ao-testnet.xyz',
  muUrl: 'https://mu.ao-testnet.xyz'
});
```

#### Flow Management

```typescript
// Register a workflow
const result = await client.putFlow(flowDefinition);

// List all workflows
const flows = await client.listFlows();

// Get specific workflow
const flow = await client.getFlow('flow-id', 1);

// Start a run
const run = await client.startRun({
  flowId: 'flow-id',
  inputs: { key: 'value' }
});
```

#### System Monitoring

```typescript
// Check system health
const health = await client.getHealth();

// Test data redaction
const test = await client.testRedaction();

// Get overview
const overview = await client.getSystemOverview();
```

#### Convenience Methods

```typescript
// Create and run in one call
const { flow, run, runClient } = await client.createAndRunFlow(
  flowDefinition,
  inputs
);

// Run and wait for completion
const result = await client.runFlowAndWait('flow-id', inputs);
```

### RunProcessClient

For monitoring individual workflow runs:

```typescript
const runClient = client.createRunClient('run-process-id');

// Get current status
const status = await runClient.getStatus();

// Monitor progress
for await (const update of runClient.monitorRun()) {
  console.log(update);
}

// Wait for completion
const final = await runClient.waitForCompletion();

// Manual control
await runClient.tick(); // Trigger step
await runClient.cancel(); // Cancel run
```

### FlowRegistryClient

Direct FlowRegistry interaction:

```typescript
const registry = new FlowRegistryClient({ processId, wallet });

// All flow management methods available
const flows = await registry.listFlows();
```

### AOClient

Low-level AO communication:

```typescript
const ao = new AOClient({ processId, wallet });

// Send raw messages
const messageId = await ao.sendMessage({
  Target: 'process-id',
  Action: 'Custom-Action',
  Data: JSON.stringify(data)
});

// Monitor process
for await (const message of ao.monitorProcess('process-id')) {
  console.log(message);
}
```

## Flow Definition Format

```typescript
const flowDefinition: FlowDefinition = {
  flowId: 'my-workflow',
  version: 1,
  nodes: [
    {
      id: 'llm1',
      type: 'llm',
      config: {
        provider: 'openai',
        model: 'gpt-4',
        prompt: 'Analyze: {{input}}',
        temperature: 0,
        maxTokens: 500
      }
    },
    {
      id: 'http1',
      type: 'http',
      config: {
        url: 'https://api.example.com/data',
        method: 'POST',
        bodyTemplate: '{"query": "{{llm_result}}"}',
        snapshot: true
      }
    }
  ],
  edges: [
    { from: 'llm1', to: 'http1' }
  ],
  policy: {
    httpAllowlist: ['api.example.com'],
    redact: [
      { path: '$.api_key', strategy: 'mask' }
    ],
    maxConcurrency: 1
  }
};
```

## Utility Functions

```typescript
// Create simple workflows
const llmFlow = AOAIAUtils.createSimpleLLMFlow(
  'id', 'prompt', 'openai', 'gpt-4'
);

const httpFlow = AOAIAUtils.createSimpleHTTPFlow(
  'id', 'https://api.example.com', 'GET', ['api.example.com']
);

const combinedFlow = AOAIAUtils.createLLMHttpFlow(
  'id', 'https://api.example.com', 'Analyze: {{http_result}}'
);

// Validate wallet
const isValid = AOAIAUtils.isValidWallet(wallet);
```

## Error Handling

```typescript
import { AOAIAClientError } from 'ao-aia-client';

try {
  await client.putFlow(invalidFlow);
} catch (error) {
  if (error instanceof AOAIAClientError) {
    console.log('Error code:', error.code);
    console.log('Message:', error.message);
    console.log('Details:', error.details);
  }
}
```

Error codes include:
- `NO_WALLET` - Wallet required for operation
- `INVALID_FLOW` - Flow definition validation failed
- `PROCESS_ERROR` - AO process returned error
- `TIMEOUT` - Operation timed out
- `SEND_MESSAGE_FAILED` - Message sending failed

## Real-time Monitoring

```typescript
// Monitor run progress
const runClient = client.createRunClient(runProcessId);

for await (const status of runClient.monitorRun()) {
  console.log(`Step ${status.stepIdx}: ${status.status}`);
  
  if (status.status === 'succeeded') {
    console.log('✅ Workflow completed successfully!');
    break;
  } else if (status.status === 'failed') {
    console.log('❌ Workflow failed');
    break;
  }
}

// Monitor all messages
for await (const message of runClient.monitorMessages()) {
  console.log('New message:', message);
}
```

## Testing

The client includes comprehensive testing utilities:

```typescript
import { AOAIAClient } from 'ao-aia-client';

// Mock client for testing
const mockClient = new AOAIAClient({
  processId: 'test-process',
  wallet: testWallet
});

// Test flow validation
await mockClient.testRedaction();
```

## Examples

See the `examples/` directory for comprehensive usage examples:

- `basic-usage.ts` - Basic operations and monitoring
- Advanced workflows and error handling
- Real-time monitoring patterns
- Integration examples

## Architecture

The client library mirrors the AO-AIA architecture:

- **FlowRegistryClient** - Manages workflow definitions
- **RunProcessClient** - Monitors individual runs  
- **AOClient** - Low-level AO communication
- **Types** - Complete TypeScript definitions

All communication uses the AO messaging system with proper signing and verification.

## Development

```bash
# Install dependencies
npm install

# Build
npm run build

# Development with watch
npm run dev

# Run tests
npm test

# Lint
npm run lint
```

## License

MIT - See LICENSE file for details.

## Contributing

1. Fork the repository
2. Create a feature branch
3. Add tests for new functionality
4. Submit a pull request

## Support

- Documentation: See examples and API reference above
- Issues: Open GitHub issues for bugs and feature requests
- Community: Join the AO developer community