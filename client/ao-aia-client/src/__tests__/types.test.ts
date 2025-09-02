/**
 * Tests for AO-AIA Client Types
 */

import { 
  AOAIAClientError, 
  FlowDefinition, 
  NodeDefinition 
} from '../types';

describe('AOAIAClientError', () => {
  it('should create error with code and message', () => {
    const error = new AOAIAClientError('TEST_ERROR', 'Test message');
    
    expect(error.name).toBe('AOAIAClientError');
    expect(error.code).toBe('TEST_ERROR');
    expect(error.message).toBe('Test message');
    expect(error.details).toBeUndefined();
  });

  it('should create error with details', () => {
    const details = { extra: 'info' };
    const error = new AOAIAClientError('TEST_ERROR', 'Test message', details);
    
    expect(error.details).toEqual(details);
  });

  it('should be instance of Error', () => {
    const error = new AOAIAClientError('TEST_ERROR', 'Test message');
    
    expect(error instanceof Error).toBe(true);
    expect(error instanceof AOAIAClientError).toBe(true);
  });
});

describe('Type Definitions', () => {
  it('should accept valid LLM node definition', () => {
    const llmNode: NodeDefinition = {
      id: 'llm1',
      type: 'llm',
      config: {
        provider: 'openai',
        model: 'gpt-4',
        prompt: 'Test prompt'
      }
    };

    expect(llmNode.type).toBe('llm');
    expect(llmNode.config.provider).toBe('openai');
  });

  it('should accept valid HTTP node definition', () => {
    const httpNode: NodeDefinition = {
      id: 'http1',
      type: 'http',
      config: {
        url: 'https://api.example.com',
        method: 'GET',
        snapshot: true
      }
    };

    expect(httpNode.type).toBe('http');
    expect(httpNode.config.method).toBe('GET');
  });

  it('should accept valid flow definition', () => {
    const flow: FlowDefinition = {
      flowId: 'test-flow',
      version: 1,
      nodes: [
        {
          id: 'llm1',
          type: 'llm',
          config: {
            provider: 'openai',
            model: 'gpt-4',
            prompt: 'Test'
          }
        }
      ],
      edges: [],
      policy: {
        httpAllowlist: ['api.example.com'],
        redact: [
          { path: '$.api_key', strategy: 'mask' }
        ],
        maxConcurrency: 2
      },
      metadata: {
        author: 'test',
        description: 'Test flow'
      }
    };

    expect(flow.flowId).toBe('test-flow');
    expect(flow.version).toBe(1);
    expect(flow.nodes).toHaveLength(1);
    expect(flow.policy?.httpAllowlist).toContain('api.example.com');
  });
});