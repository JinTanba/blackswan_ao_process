/**
 * Basic Usage Examples for AO-AIA Client
 */

import { AOAIAClient, AOAIAUtils, FlowDefinition } from '../src/index';

// Example wallet (in practice, load from file or environment)
const exampleWallet = {
  "kty": "RSA",
  "n": "example-n-value",
  "e": "AQAB", 
  "d": "example-d-value",
  // ... other JWK fields
};

// Initialize the client
const client = new AOAIAClient({
  processId: 'your-flow-registry-process-id',
  wallet: exampleWallet,
  // Optional: custom gateway URLs
  // gatewayUrl: 'https://arweave.net',
  // cuUrl: 'https://cu.ao-testnet.xyz',
  // muUrl: 'https://mu.ao-testnet.xyz'
});

async function basicExamples() {
  console.log('🚀 AO-AIA Client Basic Examples');

  try {
    // 1. Check system health
    console.log('\n1️⃣ Checking system health...');
    const health = await client.getHealth();
    console.log('System health:', health);

    // 2. Test redaction functionality
    console.log('\n2️⃣ Testing data redaction...');
    const redactionTest = await client.testRedaction();
    console.log('Original:', redactionTest.original);
    console.log('Redacted:', redactionTest.redacted);

    // 3. Create a simple LLM flow
    console.log('\n3️⃣ Creating a simple LLM flow...');
    const simpleLLMFlow = AOAIAUtils.createSimpleLLMFlow(
      'simple-analysis',
      'Analyze the following text and provide key insights: {{input}}'
    );

    const flowResult = await client.putFlow(simpleLLMFlow);
    console.log('Flow created:', flowResult);

    // 4. List all flows
    console.log('\n4️⃣ Listing all flows...');
    const flows = await client.listFlows();
    console.log('Available flows:', flows);

    // 5. Start a run
    console.log('\n5️⃣ Starting a workflow run...');
    const runResult = await client.startRun({
      flowId: 'simple-analysis',
      inputs: {
        input: 'The market is showing strong growth in AI technologies with significant investments in automation and machine learning platforms.'
      }
    });
    console.log('Run started:', runResult);

    // 6. Monitor the run
    console.log('\n6️⃣ Monitoring run progress...');
    const runClient = client.createRunClient(runResult.runProcessId);
    
    // Get initial status
    const status = await runClient.getStatus();
    console.log('Current status:', status);

    // Monitor progress (in a real app, you might want to limit this)
    console.log('Monitoring for changes...');
    let updateCount = 0;
    for await (const update of runClient.monitorRun()) {
      console.log(`Update ${++updateCount}:`, update);
      
      // Stop monitoring after a few updates or completion
      if (updateCount >= 5 || ['succeeded', 'failed', 'canceled'].includes(update.status || '')) {
        break;
      }
    }

    // 7. Get system overview
    console.log('\n7️⃣ Getting system overview...');
    const overview = await client.getSystemOverview();
    console.log('System overview:', overview);

  } catch (error) {
    console.error('❌ Error in basic examples:', error);
  }
}

async function advancedExamples() {
  console.log('\n🔧 Advanced Examples');

  try {
    // 1. Create a complex workflow with HTTP + LLM
    console.log('\n1️⃣ Creating HTTP + LLM workflow...');
    
    const complexFlow: FlowDefinition = {
      flowId: 'news-analysis',
      version: 1,
      nodes: [
        {
          id: 'fetch-news',
          type: 'http',
          config: {
            url: 'https://api.example.com/news?category={{category}}',
            method: 'GET',
            snapshot: true,
            headers: {
              'User-Agent': 'AO-AIA-Client/1.0'
            }
          }
        },
        {
          id: 'analyze-news',
          type: 'llm',
          config: {
            provider: 'openai',
            model: 'gpt-4',
            system: 'You are a news analyst. Provide concise, objective analysis.',
            prompt: 'Analyze this news data and provide key insights: {{http_result}}',
            temperature: 0.1,
            maxTokens: 500
          }
        }
      ],
      edges: [
        { from: 'fetch-news', to: 'analyze-news' }
      ],
      policy: {
        httpAllowlist: ['api.example.com'],
        redact: [
          { path: '$.api_key', strategy: 'mask' },
          { path: '$.authorization', strategy: 'drop' }
        ],
        maxConcurrency: 1
      },
      metadata: {
        description: 'Fetches news data and provides AI analysis',
        author: 'AO-AIA Demo',
        tags: ['news', 'analysis', 'ai']
      }
    };

    const complexFlowResult = await client.putFlow(complexFlow);
    console.log('Complex flow created:', complexFlowResult);

    // 2. Create and run flow in one call
    console.log('\n2️⃣ Create and run workflow in one call...');
    
    const simpleHTTPFlow = AOAIAUtils.createSimpleHTTPFlow(
      'quick-fetch',
      'https://api.github.com/repos/microsoft/typescript',
      'GET',
      ['api.github.com']
    );

    const { flow, run, runClient } = await client.createAndRunFlow(
      simpleHTTPFlow,
      { repo: 'typescript' }
    );

    console.log('Quick flow and run:', { flow, run });

    // 3. Wait for completion with timeout
    console.log('\n3️⃣ Waiting for completion...');
    
    try {
      const completionResult = await client.runFlowAndWait(
        'simple-analysis', 
        { input: 'Brief text for quick analysis' },
        1,
        60000  // 1 minute timeout
      );
      console.log('Completion result:', completionResult);
    } catch (error) {
      console.log('Run timeout or error:', error.message);
    }

    // 4. Retrieve specific flow
    console.log('\n4️⃣ Retrieving specific flow...');
    const retrievedFlow = await client.getFlow('news-analysis', 1);
    console.log('Retrieved flow:', retrievedFlow);

  } catch (error) {
    console.error('❌ Error in advanced examples:', error);
  }
}

async function monitoringExamples() {
  console.log('\n📊 Monitoring Examples');

  try {
    // Start a long-running flow for monitoring
    const runResult = await client.startRun({
      flowId: 'news-analysis',
      inputs: {
        category: 'technology',
        api_key: 'secret-key-123'  // This will be redacted
      }
    });

    const runClient = client.createRunClient(runResult.runProcessId);

    // 1. Basic status polling
    console.log('\n1️⃣ Basic status polling...');
    for (let i = 0; i < 3; i++) {
      const status = await runClient.getStatus();
      console.log(`Status check ${i + 1}:`, status);
      await new Promise(resolve => setTimeout(resolve, 2000));
    }

    // 2. Health monitoring
    console.log('\n2️⃣ Health monitoring...');
    const runHealth = await runClient.getHealth();
    console.log('Run process health:', runHealth);

    // 3. Message monitoring (non-blocking example)
    console.log('\n3️⃣ Message monitoring (first 3 messages)...');
    let messageCount = 0;
    for await (const message of runClient.monitorMessages()) {
      console.log(`Message ${++messageCount}:`, message);
      if (messageCount >= 3) break;
    }

  } catch (error) {
    console.error('❌ Error in monitoring examples:', error);
  }
}

// Run examples
async function runAllExamples() {
  await basicExamples();
  await advancedExamples();
  await monitoringExamples();
  
  console.log('\n✅ All examples completed!');
}

// Export for use in other files
export {
  basicExamples,
  advancedExamples,
  monitoringExamples,
  runAllExamples
};

// Run if this file is executed directly
if (require.main === module) {
  runAllExamples().catch(console.error);
}