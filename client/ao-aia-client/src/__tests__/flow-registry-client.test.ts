/**
 * Tests for FlowRegistryClient
 */

import { FlowRegistryClient } from '../flow-registry-client';
import { AOAIAClientError, FlowDefinition } from '../types';

// Mock the ao-client
jest.mock('../ao-client');

// Create a testable version of FlowRegistryClient
class TestFlowRegistryClient extends FlowRegistryClient {
  public sendAndWaitForResult: jest.Mock = jest.fn();
  public parseResponseMessage: jest.Mock = jest.fn();
  public checkForError: jest.Mock = jest.fn();

  constructor(processId: string) {
    // Pass a mock config to the parent
    super({ processId, wallet: null });
    // Ensure config is set
    (this as any).config = { processId, wallet: null };
  }
}

describe('FlowRegistryClient', () => {
  let client: TestFlowRegistryClient;

  beforeEach(() => {
    client = new TestFlowRegistryClient('test-process-id');
    client.parseResponseMessage.mockImplementation((result) => result.mockResponse);
  });

  describe('putFlow', () => {
    const validFlow: FlowDefinition = {
      flowId: 'test-flow',
      version: 1,
      nodes: [{
        id: 'llm1',
        type: 'llm',
        config: {
          provider: 'openai',
          model: 'gpt-4',
          prompt: 'Test prompt'
        }
      }],
      edges: []
    };

    it('should successfully put a valid flow', async () => {
      client.sendAndWaitForResult.mockResolvedValue({
        mockResponse: {
          Action: 'Flow-Stored',
          FlowTxId: 'tx123',
          FlowHash: 'hash456'
        }
      });

      const result = await client.putFlow(validFlow);

      expect(result).toEqual({
        flowTxId: 'tx123',
        flowHash: 'hash456'
      });

      expect(client.sendAndWaitForResult).toHaveBeenCalledWith({
        Target: 'test-process-id',
        Action: 'Put-Flow',
        Data: JSON.stringify(validFlow)
      });
    });

    it('should validate flow definition', async () => {
      const invalidFlow = {
        flowId: 'test',
        // missing version, nodes, edges
      } as any;

      await expect(client.putFlow(invalidFlow)).rejects.toThrow(AOAIAClientError);
    });

    it('should validate node types', async () => {
      const invalidFlow: FlowDefinition = {
        flowId: 'test',
        version: 1,
        nodes: [{
          id: 'invalid',
          type: 'invalid' as any,
          config: {
            provider: 'test',
            model: 'test', 
            prompt: 'test'
          }
        }],
        edges: []
      };

      await expect(client.putFlow(invalidFlow)).rejects.toThrow('must be \'llm\' or \'http\'');
    });

    it('should validate LLM node config', async () => {
      const invalidFlow: FlowDefinition = {
        flowId: 'test',
        version: 1,
        nodes: [{
          id: 'llm1',
          type: 'llm',
          config: {
            provider: 'openai'
            // missing model and prompt
          } as any
        }],
        edges: []
      };

      await expect(client.putFlow(invalidFlow)).rejects.toThrow('LLM nodes require provider, model, and prompt');
    });

    it('should validate HTTP node config', async () => {
      const invalidFlow: FlowDefinition = {
        flowId: 'test',
        version: 1,
        nodes: [{
          id: 'http1',
          type: 'http',
          config: {
            url: 'https://example.com'
            // missing method
          } as any
        }],
        edges: []
      };

      await expect(client.putFlow(invalidFlow)).rejects.toThrow('HTTP nodes require url and method');
    });

    it('should validate edges reference existing nodes', async () => {
      const invalidFlow: FlowDefinition = {
        flowId: 'test',
        version: 1,
        nodes: [{
          id: 'llm1',
          type: 'llm',
          config: {
            provider: 'openai',
            model: 'gpt-4',
            prompt: 'test'
          }
        }],
        edges: [{
          from: 'llm1',
          to: 'nonexistent'
        }]
      };

      await expect(client.putFlow(invalidFlow)).rejects.toThrow('references unknown node: nonexistent');
    });
  });

  describe('getFlow', () => {
    it('should get flow by ID', async () => {
      const flowDef = { flowId: 'test', version: 1 };
      client.sendAndWaitForResult.mockResolvedValue({
        mockResponse: {
          Action: 'Flow-Definition',
          Data: JSON.stringify(flowDef)
        }
      });

      const result = await client.getFlow('test');

      expect(result).toEqual(flowDef);
      expect(client.sendAndWaitForResult).toHaveBeenCalledWith({
        Target: 'test-process-id',
        Action: 'Get-Flow',
        Tags: [{ name: 'FlowId', value: 'test' }]
      });
    });

    it('should get flow by ID and version', async () => {
      const flowDef = { flowId: 'test', version: 2 };
      client.sendAndWaitForResult.mockResolvedValue({
        mockResponse: {
          Action: 'Flow-Definition',
          Data: flowDef // Already parsed object
        }
      });

      const result = await client.getFlow('test', 2);

      expect(result).toEqual(flowDef);
      expect(client.sendAndWaitForResult).toHaveBeenCalledWith({
        Target: 'test-process-id',
        Action: 'Get-Flow',
        Tags: [
          { name: 'FlowId', value: 'test' },
          { name: 'Version', value: '2' }
        ]
      });
    });
  });

  describe('listFlows', () => {
    it('should list all flows', async () => {
      const flowList = [
        { flowId: 'flow1', latestVersion: 1 },
        { flowId: 'flow2', latestVersion: 2 }
      ];

      client.sendAndWaitForResult.mockResolvedValue({
        mockResponse: {
          Action: 'Flow-List',
          Data: JSON.stringify(flowList)
        }
      });

      const result = await client.listFlows();

      expect(result).toEqual(flowList);
    });

    it('should return empty array when no data', async () => {
      client.sendAndWaitForResult.mockResolvedValue({
        mockResponse: {
          Action: 'Flow-List',
          Data: null
        }
      });

      const result = await client.listFlows();

      expect(result).toEqual([]);
    });
  });

  describe('startRun', () => {
    it('should start a run', async () => {
      const params = {
        flowId: 'test-flow',
        inputs: { key: 'value' }
      };

      client.sendAndWaitForResult.mockResolvedValue({
        mockResponse: {
          Action: 'Run-Started',
          RunId: 'run123',
          RunProcessId: 'process456',
          RunAnchorTxId: 'anchor789'
        }
      });

      const result = await client.startRun(params);

      expect(result).toEqual({
        runId: 'run123',
        runProcessId: 'process456',
        runAnchorTxId: 'anchor789'
      });
    });

    it('should require flowId', async () => {
      const invalidParams = { inputs: {} } as any;

      await expect(client.startRun(invalidParams)).rejects.toThrow('flowId is required');
    });
  });

  describe('getHealth', () => {
    it('should get health status', async () => {
      client.sendAndWaitForResult.mockResolvedValue({
        mockResponse: {
          Status: 'healthy',
          FlowCount: '5',
          RunCount: '10',
          Timestamp: '2023-01-01T00:00:00Z'
        }
      });

      const result = await client.getHealth();

      expect(result).toEqual({
        status: 'healthy',
        flowCount: 5,
        runCount: 10,
        timestamp: '2023-01-01T00:00:00Z'
      });
    });
  });
});