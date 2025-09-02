#!/usr/bin/env ts-node

/**
 * AOS Integration Demo
 * Demonstrates the TypeScript client working with the actual AO-AIA process running in AOS
 */

import { readFileSync } from 'fs';
import { homedir } from 'os';
import { join } from 'path';
import { AOAIAClient, AOAIAUtils, FlowDefinition } from '../src/index';

// Configuration
const CONFIG = {
  // Your FlowRegistry process ID (from AOS)
  processId: process.env.AO_AIA_PROCESS_ID || 'your-process-id-here',
  
  // Wallet location (default AOS wallet)
  walletPath: process.env.AOS_WALLET || join(homedir(), '.aos.json'),
  
  // Network URLs (AO testnet by default)
  gatewayUrl: process.env.GATEWAY_URL || 'https://arweave.net',
  cuUrl: process.env.CU_URL || 'https://cu.ao-testnet.xyz',
  muUrl: process.env.MU_URL || 'https://mu.ao-testnet.xyz'
};

async function loadWallet() {
  try {
    const walletData = readFileSync(CONFIG.walletPath, 'utf8');
    return JSON.parse(walletData);
  } catch (error) {
    console.error('❌ Failed to load wallet from', CONFIG.walletPath);
    console.error('Make sure you have a wallet at ~/.aos.json or set AOS_WALLET env var');
    throw error;
  }
}

async function demonstrateBasicFeatures(client: AOAIAClient) {
  console.log('\n🔧 Basic Features Demo');
  console.log('=====================');

  try {
    // 1. Test system health
    console.log('\n1️⃣ Testing system health...');
    const health = await client.getHealth();
    console.log('✅ System Health:', health);

    // 2. Test data redaction
    console.log('\n2️⃣ Testing data redaction...');
    const redactionTest = await client.testRedaction();
    console.log('Original data:', redactionTest.original);
    console.log('Redacted data:', redactionTest.redacted);

    // 3. List existing flows
    console.log('\n3️⃣ Listing existing flows...');
    const flows = await client.listFlows();
    console.log(`Found ${flows.length} flows:`, flows);

    return true;
  } catch (error) {
    console.error('❌ Basic features demo failed:', error);
    return false;
  }
}

async function demonstrateFlowManagement(client: AOAIAClient) {
  console.log('\n📋 Flow Management Demo');
  console.log('======================');

  try {
    // Create a simple analysis flow
    console.log('\n1️⃣ Creating a simple LLM analysis flow...');
    
    const analysisFlow = AOAIAUtils.createSimpleLLMFlow(
      'ts-client-demo',
      'Please analyze the following text and provide 3 key insights: {{input}}',
      'openai',
      'gpt-4'
    );

    console.log('Flow definition:', JSON.stringify(analysisFlow, null, 2));

    const flowResult = await client.putFlow(analysisFlow);
    console.log('✅ Flow created successfully:', flowResult);

    // Retrieve the flow to verify it was stored
    console.log('\n2️⃣ Retrieving the created flow...');
    const retrievedFlow = await client.getFlow('ts-client-demo');
    console.log('✅ Flow retrieved:', retrievedFlow.flowId, 'v' + retrievedFlow.version);

    // Create a more complex flow
    console.log('\n3️⃣ Creating a complex HTTP + LLM flow...');
    
    const complexFlow: FlowDefinition = {
      flowId: 'ts-client-complex-demo',
      version: 1,
      nodes: [
        {
          id: 'fetch-data',
          type: 'http',
          config: {
            url: 'https://api.github.com/repos/{{owner}}/{{repo}}',
            method: 'GET',
            snapshot: true
          }
        },
        {
          id: 'analyze-repo',
          type: 'llm',
          config: {
            provider: 'openai',
            model: 'gpt-4',
            system: 'You are a code analyst. Provide brief, structured analysis.',
            prompt: 'Analyze this GitHub repository data and provide insights about the project: {{http_result}}',
            temperature: 0.1,
            maxTokens: 300
          }
        }
      ],
      edges: [
        { from: 'fetch-data', to: 'analyze-repo' }
      ],
      policy: {
        httpAllowlist: ['api.github.com'],
        redact: [
          { path: '$.token', strategy: 'mask' }
        ],
        maxConcurrency: 1
      },
      metadata: {
        description: 'Fetches GitHub repo data and provides AI analysis',
        author: 'TypeScript Client Demo',
        tags: ['github', 'analysis', 'demo']
      }
    };

    const complexFlowResult = await client.putFlow(complexFlow);
    console.log('✅ Complex flow created:', complexFlowResult);

    return { analysisFlow, complexFlow };
  } catch (error) {
    console.error('❌ Flow management demo failed:', error);
    throw error;
  }
}

async function demonstrateWorkflowExecution(client: AOAIAClient) {
  console.log('\n🚀 Workflow Execution Demo');
  console.log('==========================');

  try {
    // Start a simple run
    console.log('\n1️⃣ Starting a simple analysis run...');
    
    const runResult = await client.startRun({
      flowId: 'ts-client-demo',
      inputs: {
        input: 'Artificial Intelligence is transforming industries through automation, predictive analytics, and intelligent decision-making systems. Companies are investing heavily in AI technologies to gain competitive advantages.'
      }
    });

    console.log('✅ Run started:', runResult);

    // Create run client for monitoring
    console.log('\n2️⃣ Monitoring run progress...');
    const runClient = client.createRunClient(runResult.runProcessId);

    // Get initial status
    const initialStatus = await runClient.getStatus();
    console.log('Initial status:', initialStatus);

    // Monitor progress with timeout
    console.log('Watching for progress updates...');
    let updateCount = 0;
    const maxUpdates = 10; // Prevent infinite loop
    
    for await (const update of runClient.monitorRun()) {
      console.log(`📊 Update ${++updateCount}:`, {
        stepIdx: update.stepIdx,
        cursorNodeId: update.cursorNodeId,
        status: update.status
      });

      if (update.status && ['succeeded', 'failed', 'canceled'].includes(update.status)) {
        console.log(`✅ Run completed with status: ${update.status}`);
        break;
      }

      if (updateCount >= maxUpdates) {
        console.log('⏰ Reached maximum update count, stopping monitoring');
        break;
      }
    }

    return runResult;
  } catch (error) {
    console.error('❌ Workflow execution demo failed:', error);
    throw error;
  }
}

async function demonstrateConvenienceMethods(client: AOAIAClient) {
  console.log('\n⚡ Convenience Methods Demo');
  console.log('===========================');

  try {
    // Create and run in one call
    console.log('\n1️⃣ Create and run flow in one call...');
    
    const quickFlow = AOAIAUtils.createSimpleLLMFlow(
      'ts-client-quick',
      'Summarize this in one sentence: {{input}}'
    );

    const { flow, run, runClient } = await client.createAndRunFlow(
      quickFlow,
      { input: 'The TypeScript client for AO-AIA provides comprehensive APIs for workflow management, real-time monitoring, and seamless integration with the AO network.' }
    );

    console.log('✅ Quick flow created and started:', { 
      flowHash: flow.flowHash,
      runId: run.runId 
    });

    // Get run status
    const status = await runClient.getStatus();
    console.log('Run status:', status);

    // Try run and wait (with short timeout for demo)
    console.log('\n2️⃣ Testing run and wait with timeout...');
    
    try {
      const waitResult = await client.runFlowAndWait(
        'ts-client-quick',
        { input: 'Short test for quick completion.' },
        1,
        30000 // 30 second timeout
      );
      console.log('✅ Run completed:', waitResult);
    } catch (error) {
      console.log('⏰ Run timeout (expected for demo):', error.message);
    }

    // Get system overview
    console.log('\n3️⃣ Getting system overview...');
    const overview = await client.getSystemOverview();
    console.log('System overview:', {
      processId: overview.registry.processId,
      flowCount: overview.health.flowCount,
      runCount: overview.health.runCount,
      availableFlows: overview.flows.length
    });

    return true;
  } catch (error) {
    console.error('❌ Convenience methods demo failed:', error);
    return false;
  }
}

async function main() {
  console.log('🚀 AO-AIA TypeScript Client - AOS Integration Demo');
  console.log('================================================');

  // Validate configuration
  if (CONFIG.processId === 'your-process-id-here') {
    console.error('❌ Please set AO_AIA_PROCESS_ID environment variable or update CONFIG.processId');
    console.error('   You can get this by running the AOS test process and noting the process ID');
    process.exit(1);
  }

  try {
    // Load wallet
    console.log('📁 Loading wallet from:', CONFIG.walletPath);
    const wallet = await loadWallet();
    console.log('✅ Wallet loaded successfully');

    // Initialize client
    console.log('\n🔧 Initializing AO-AIA client...');
    const client = new AOAIAClient({
      processId: CONFIG.processId,
      wallet,
      gatewayUrl: CONFIG.gatewayUrl,
      cuUrl: CONFIG.cuUrl,
      muUrl: CONFIG.muUrl
    });
    console.log('✅ Client initialized');

    // Run demonstrations
    const success1 = await demonstrateBasicFeatures(client);
    if (!success1) return;

    const flows = await demonstrateFlowManagement(client);
    await demonstrateWorkflowExecution(client);
    const success4 = await demonstrateConvenienceMethods(client);

    console.log('\n🎉 Demo completed successfully!');
    console.log('=====================================');
    console.log('The TypeScript client successfully:');
    console.log('✅ Connected to the AO-AIA process');
    console.log('✅ Created and managed workflows');
    console.log('✅ Started and monitored runs');
    console.log('✅ Demonstrated all major features');
    console.log('\nYou can now integrate this client into your applications!');

  } catch (error) {
    console.error('\n❌ Demo failed with error:', error);
    console.error('\nTroubleshooting tips:');
    console.error('1. Make sure the AO-AIA process is running in AOS');
    console.error('2. Verify the process ID is correct');
    console.error('3. Check your wallet file exists and is valid');
    console.error('4. Ensure network connectivity to AO services');
    process.exit(1);
  }
}

// Run the demo
if (require.main === module) {
  main().catch(console.error);
}

export { main as runAOSIntegrationDemo };