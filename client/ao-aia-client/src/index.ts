/**
 * AO-AIA Client Library
 * TypeScript client for interacting with AO-AIA workflow orchestration system
 */

// Core exports
export { AOClient } from './ao-client';
export { FlowRegistryClient } from './flow-registry-client';
export { RunProcessClient } from './run-process-client';

// Type exports
export * from './types';

// Re-export key interfaces for convenience
export type {
  StartRunParams,
  FlowListItem
} from './flow-registry-client';

export type {
  RunProcessClientConfig
} from './run-process-client';

// Main client class that combines all functionality
import { FlowRegistryClient } from './flow-registry-client';
import { RunProcessClient } from './run-process-client';
import { AOAIAClientConfig, FlowDefinition, StartRunResponse, AOAIAClientError } from './types';

export class AOAIAClient extends FlowRegistryClient {
  /**
   * Create a comprehensive client for the AO-AIA system
   */
  constructor(config: AOAIAClientConfig) {
    super(config);
  }

  /**
   * Create a run client for monitoring a specific run
   */
  createRunClient(runProcessId: string): RunProcessClient {
    return RunProcessClient.forRunProcess(runProcessId, this.config);
  }

  /**
   * Convenience method: Create a flow and start a run in one call
   */
  async createAndRunFlow(
    flowDef: FlowDefinition,
    inputs: Record<string, any>
  ): Promise<{ 
    flow: { flowTxId: string; flowHash: string };
    run: StartRunResponse;
    runClient: RunProcessClient;
  }> {
    try {
      // First, register the flow
      const flowResult = await this.putFlow(flowDef);
      
      // Then start a run
      const runResult = await this.startRun({
        flowId: flowDef.flowId,
        version: flowDef.version,
        inputs
      });

      // Create a run client for monitoring
      const runClient = this.createRunClient(runResult.runProcessId);

      return {
        flow: flowResult,
        run: runResult,
        runClient
      };
    } catch (error) {
      throw new AOAIAClientError(
        'CREATE_AND_RUN_FAILED',
        `Failed to create and run flow: ${error}`,
        error
      );
    }
  }

  /**
   * Convenience method: Wait for a run to complete and get the result
   */
  async runFlowAndWait(
    flowId: string,
    inputs: Record<string, any>,
    version?: number,
    timeoutMs = 300000
  ): Promise<any> {
    const runResult = await this.startRun({
      flowId,
      version,
      inputs
    });

    const runClient = this.createRunClient(runResult.runProcessId);
    const finalStatus = await runClient.waitForCompletion(timeoutMs);

    return {
      runId: runResult.runId,
      runProcessId: runResult.runProcessId,
      finalStatus,
      success: finalStatus.status === 'succeeded'
    };
  }

  /**
   * Get system overview
   */
  async getSystemOverview(): Promise<{
    registry: any;
    flows: any[];
    health: any;
  }> {
    const [health, flows] = await Promise.all([
      this.getHealth(),
      this.listFlows()
    ]);

    return {
      registry: {
        processId: this.config.processId,
        ...health
      },
      flows,
      health
    };
  }
}

// Utility functions
export const AOAIAUtils = {
  /**
   * Create a simple LLM-only flow
   */
  createSimpleLLMFlow(
    flowId: string,
    prompt: string,
    provider = 'openai',
    model = 'gpt-4'
  ): FlowDefinition {
    return {
      flowId,
      version: 1,
      nodes: [
        {
          id: 'llm1',
          type: 'llm',
          config: {
            provider,
            model,
            prompt,
            temperature: 0
          }
        }
      ],
      edges: []
    };
  },

  /**
   * Create a simple HTTP-only flow
   */
  createSimpleHTTPFlow(
    flowId: string,
    url: string,
    method: 'GET' | 'POST' | 'PUT' | 'PATCH' | 'DELETE' = 'GET',
    allowlist?: string[]
  ): FlowDefinition {
    return {
      flowId,
      version: 1,
      nodes: [
        {
          id: 'http1',
          type: 'http',
          config: {
            url,
            method,
            snapshot: true
          }
        }
      ],
      edges: [],
      policy: allowlist ? { httpAllowlist: allowlist } : undefined
    };
  },

  /**
   * Create a flow with LLM processing HTTP data
   */
  createLLMHttpFlow(
    flowId: string,
    httpUrl: string,
    llmPrompt: string,
    allowlist?: string[]
  ): FlowDefinition {
    return {
      flowId,
      version: 1,
      nodes: [
        {
          id: 'http1',
          type: 'http',
          config: {
            url: httpUrl,
            method: 'GET',
            snapshot: true
          }
        },
        {
          id: 'llm1',
          type: 'llm',
          config: {
            provider: 'openai',
            model: 'gpt-4',
            prompt: llmPrompt,
            temperature: 0
          }
        }
      ],
      edges: [
        { from: 'http1', to: 'llm1' }
      ],
      policy: allowlist ? { httpAllowlist: allowlist } : undefined
    };
  },

  /**
   * Validate a wallet format
   */
  isValidWallet(wallet: any): boolean {
    return wallet && typeof wallet === 'object' && 
           wallet.kty && wallet.n && wallet.e && wallet.d;
  }
};