/**
 * FlowRegistry Client - Interface for managing workflow definitions and runs
 */

import { AOClient } from './ao-client';
import { 
  FlowDefinition, 
  FlowId, 
  FlowRegistryResponse, 
  StartRunResponse,
  AOAIAClientError,
  AOAIAClientConfig 
} from './types';

export interface FlowListItem {
  flowId: FlowId;
  latestVersion: number;
  hash?: string;
  createdAt?: number;
}

export interface StartRunParams {
  flowId: FlowId;
  version?: number;
  inputs: Record<string, any>;
}

export class FlowRegistryClient extends AOClient {
  constructor(config: AOAIAClientConfig) {
    super(config);
  }

  /**
   * Register a new flow definition
   */
  async putFlow(flowDef: FlowDefinition): Promise<FlowRegistryResponse> {
    // Validate flow definition
    this.validateFlowDefinition(flowDef);

    const message = {
      Target: this.config.processId,
      Action: 'Put-Flow',
      Data: JSON.stringify(flowDef)
    };

    const result = await this.sendAndWaitForResult(message);
    const response = this.parseResponseMessage(result);
    
    this.checkForError(response);

    if (response.Action !== 'Flow-Stored') {
      throw new AOAIAClientError(
        'UNEXPECTED_RESPONSE',
        'Expected Flow-Stored response',
        response
      );
    }

    return {
      flowTxId: response.FlowTxId || response['Flow-TxId'],
      flowHash: response.FlowHash || response['Flow-Hash']
    };
  }

  /**
   * Retrieve a flow definition by ID and version
   */
  async getFlow(flowId: FlowId, version?: number): Promise<FlowDefinition> {
    const message = {
      Target: this.config.processId,
      Action: 'Get-Flow',
      Tags: [
        { name: 'FlowId', value: flowId },
        ...(version ? [{ name: 'Version', value: version.toString() }] : [])
      ]
    };

    const result = await this.sendAndWaitForResult(message);
    const response = this.parseResponseMessage(result);
    
    this.checkForError(response);

    if (response.Action !== 'Flow-Definition') {
      throw new AOAIAClientError(
        'UNEXPECTED_RESPONSE',
        'Expected Flow-Definition response',
        response
      );
    }

    if (!response.Data) {
      throw new AOAIAClientError(
        'NO_DATA',
        'Flow definition data missing from response'
      );
    }

    return typeof response.Data === 'string' 
      ? JSON.parse(response.Data) 
      : response.Data;
  }

  /**
   * List all registered flows
   */
  async listFlows(): Promise<FlowListItem[]> {
    const message = {
      Target: this.config.processId,
      Action: 'List-Flows'
    };

    const result = await this.sendAndWaitForResult(message);
    const response = this.parseResponseMessage(result);
    
    this.checkForError(response);

    if (response.Action !== 'Flow-List') {
      throw new AOAIAClientError(
        'UNEXPECTED_RESPONSE',
        'Expected Flow-List response',
        response
      );
    }

    if (!response.Data) {
      return [];
    }

    const flowList = typeof response.Data === 'string' 
      ? JSON.parse(response.Data) 
      : response.Data;

    return Array.isArray(flowList) ? flowList : [];
  }

  /**
   * Start a new workflow run
   */
  async startRun(params: StartRunParams): Promise<StartRunResponse> {
    // Validate inputs
    if (!params.flowId) {
      throw new AOAIAClientError(
        'INVALID_PARAMS',
        'flowId is required'
      );
    }

    const message = {
      Target: this.config.processId,
      Action: 'Start-Run',
      Data: JSON.stringify(params)
    };

    const result = await this.sendAndWaitForResult(message);
    const response = this.parseResponseMessage(result);
    
    this.checkForError(response);

    if (response.Action !== 'Run-Started') {
      throw new AOAIAClientError(
        'UNEXPECTED_RESPONSE',
        'Expected Run-Started response',
        response
      );
    }

    return {
      runId: response.RunId || response['Run-Id'],
      runProcessId: response.RunProcessId || response['Run-Process-Id'],
      runAnchorTxId: response.RunAnchorTxId || response['Run-Anchor-TxId']
    };
  }

  /**
   * Get health status of the FlowRegistry process
   */
  async getHealth(): Promise<any> {
    const message = {
      Target: this.config.processId,
      Action: 'Health'
    };

    const result = await this.sendAndWaitForResult(message);
    const response = this.parseResponseMessage(result);
    
    this.checkForError(response);

    return {
      status: response.Status,
      flowCount: parseInt(response.FlowCount || '0'),
      runCount: parseInt(response.RunCount || '0'),
      timestamp: response.Timestamp
    };
  }

  /**
   * Test data redaction functionality
   */
  async testRedaction(): Promise<{ original: any; redacted: any }> {
    const message = {
      Target: this.config.processId,
      Action: 'Test-Redaction'
    };

    const result = await this.sendAndWaitForResult(message);
    const response = this.parseResponseMessage(result);
    
    this.checkForError(response);

    return {
      original: response.Original ? JSON.parse(response.Original) : {},
      redacted: response.Redacted ? JSON.parse(response.Redacted) : {}
    };
  }

  /**
   * Validate flow definition structure
   */
  private validateFlowDefinition(flowDef: FlowDefinition): void {
    if (!flowDef.flowId || typeof flowDef.flowId !== 'string') {
      throw new AOAIAClientError(
        'INVALID_FLOW',
        'flowId is required and must be a string'
      );
    }

    if (!flowDef.version || typeof flowDef.version !== 'number') {
      throw new AOAIAClientError(
        'INVALID_FLOW',
        'version is required and must be a number'
      );
    }

    if (!flowDef.nodes || !Array.isArray(flowDef.nodes)) {
      throw new AOAIAClientError(
        'INVALID_FLOW',
        'nodes is required and must be an array'
      );
    }

    if (!flowDef.edges || !Array.isArray(flowDef.edges)) {
      throw new AOAIAClientError(
        'INVALID_FLOW',
        'edges is required and must be an array'
      );
    }

    // Validate nodes
    const nodeIds = new Set<string>();
    for (let i = 0; i < flowDef.nodes.length; i++) {
      const node = flowDef.nodes[i];
      
      if (!node.id || typeof node.id !== 'string') {
        throw new AOAIAClientError(
          'INVALID_FLOW',
          `nodes[${i}].id is required and must be a string`
        );
      }

      if (nodeIds.has(node.id)) {
        throw new AOAIAClientError(
          'INVALID_FLOW',
          `Duplicate node ID: ${node.id}`
        );
      }
      nodeIds.add(node.id);

      if (node.type !== 'llm' && node.type !== 'http') {
        throw new AOAIAClientError(
          'INVALID_FLOW',
          `nodes[${i}].type must be 'llm' or 'http'`
        );
      }

      if (!node.config || typeof node.config !== 'object') {
        throw new AOAIAClientError(
          'INVALID_FLOW',
          `nodes[${i}].config is required and must be an object`
        );
      }

      // Type-specific validation
      if (node.type === 'llm') {
        const config = node.config as any;
        if (!config.provider || !config.model || !config.prompt) {
          throw new AOAIAClientError(
            'INVALID_FLOW',
            `LLM nodes require provider, model, and prompt in config`
          );
        }
      } else if (node.type === 'http') {
        const config = node.config as any;
        if (!config.url || !config.method) {
          throw new AOAIAClientError(
            'INVALID_FLOW',
            `HTTP nodes require url and method in config`
          );
        }
      }
    }

    // Validate edges
    for (let i = 0; i < flowDef.edges.length; i++) {
      const edge = flowDef.edges[i];
      
      if (!edge.from || !nodeIds.has(edge.from)) {
        throw new AOAIAClientError(
          'INVALID_FLOW',
          `edges[${i}].from references unknown node: ${edge.from}`
        );
      }

      if (!edge.to || !nodeIds.has(edge.to)) {
        throw new AOAIAClientError(
          'INVALID_FLOW',
          `edges[${i}].to references unknown node: ${edge.to}`
        );
      }
    }

    // Validate policy if present
    if (flowDef.policy) {
      if (flowDef.policy.httpAllowlist && !Array.isArray(flowDef.policy.httpAllowlist)) {
        throw new AOAIAClientError(
          'INVALID_FLOW',
          'policy.httpAllowlist must be an array'
        );
      }

      if (flowDef.policy.redact && !Array.isArray(flowDef.policy.redact)) {
        throw new AOAIAClientError(
          'INVALID_FLOW',
          'policy.redact must be an array'
        );
      }

      if (flowDef.policy.maxConcurrency && typeof flowDef.policy.maxConcurrency !== 'number') {
        throw new AOAIAClientError(
          'INVALID_FLOW',
          'policy.maxConcurrency must be a number'
        );
      }
    }
  }
}