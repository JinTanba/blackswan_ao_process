/**
 * AO Client - Core connection and messaging utilities
 * Handles communication with AO processes using aoconnect
 */

import { connect, createDataItemSigner } from '@permaweb/aoconnect';
import { ulid } from 'ulid';
import { AOAIAClientConfig, AOAIAClientError } from './types';

export interface AOMessage {
  Target: string;
  Action: string;
  Data?: string;
  Tags?: Array<{ name: string; value: string }>;
}

export interface AOResult {
  Messages: Array<{
    Target: string;
    Anchor: string;
    Tags: Array<{ name: string; value: string }>;
    Data: string;
  }>;
  Spawns?: Array<{
    Target: string;
    Anchor: string;
    Tags: Array<{ name: string; value: string }>;
  }>;
  Output?: Array<{
    data: string;
  }>;
  Error?: string;
}

export class AOClient {
  protected config: AOAIAClientConfig;
  private ao: any;
  private signer?: any;

  constructor(config: AOAIAClientConfig) {
    this.config = config;
    this.ao = connect({
      GATEWAY_URL: config.gatewayUrl || 'https://arweave.net',
      CU_URL: config.cuUrl || 'https://cu.ao-testnet.xyz',
      MU_URL: config.muUrl || 'https://mu.ao-testnet.xyz',
    });

    if (config.wallet) {
      this.signer = createDataItemSigner(config.wallet);
    }
  }

  /**
   * Send a message to an AO process
   */
  async sendMessage(message: AOMessage): Promise<string> {
    if (!this.signer) {
      throw new AOAIAClientError(
        'NO_WALLET',
        'Wallet is required to send messages'
      );
    }

    try {
      const messageId = await this.ao.message({
        process: message.Target,
        signer: this.signer,
        data: message.Data,
        tags: [
          { name: 'Action', value: message.Action },
          ...(message.Tags || [])
        ]
      });

      return messageId;
    } catch (error) {
      throw new AOAIAClientError(
        'SEND_MESSAGE_FAILED',
        `Failed to send message: ${error}`,
        error
      );
    }
  }

  /**
   * Send a message and wait for results
   */
  async sendAndWaitForResult(message: AOMessage, timeoutMs = 30000): Promise<AOResult> {
    const messageId = await this.sendMessage(message);
    
    // Wait for the result
    const startTime = Date.now();
    
    while (Date.now() - startTime < timeoutMs) {
      try {
        const result = await this.ao.result({
          message: messageId,
          process: message.Target
        });

        if (result) {
          return result as AOResult;
        }
      } catch (error) {
        // Continue polling if result not ready yet
      }

      // Wait before next poll
      await new Promise(resolve => setTimeout(resolve, 1000));
    }

    throw new AOAIAClientError(
      'TIMEOUT',
      `Message result timeout after ${timeoutMs}ms`,
      { messageId }
    );
  }

  /**
   * Read process state/variables
   */
  async readProcessState(processId: string, variables?: string[]): Promise<any> {
    try {
      const result = await this.ao.dryrun({
        process: processId,
        data: '',
        tags: [
          { name: 'Action', value: 'Eval' }
        ],
        anchor: ulid()
      });

      if (result.Error) {
        throw new Error(result.Error);
      }

      return result;
    } catch (error) {
      throw new AOAIAClientError(
        'READ_STATE_FAILED',
        `Failed to read process state: ${error}`,
        error
      );
    }
  }

  /**
   * Spawn a new process
   */
  async spawnProcess(module: string, scheduler: string, tags?: Array<{ name: string; value: string }>): Promise<string> {
    if (!this.signer) {
      throw new AOAIAClientError(
        'NO_WALLET',
        'Wallet is required to spawn processes'
      );
    }

    try {
      const processId = await this.ao.spawn({
        module,
        scheduler,
        signer: this.signer,
        tags: tags || []
      });

      return processId;
    } catch (error) {
      throw new AOAIAClientError(
        'SPAWN_PROCESS_FAILED',
        `Failed to spawn process: ${error}`,
        error
      );
    }
  }

  /**
   * Monitor a process for new messages
   */
  async *monitorProcess(processId: string, fromMessage?: string): AsyncGenerator<any> {
    let cursor = fromMessage;
    
    while (true) {
      try {
        const results = await this.ao.results({
          process: processId,
          from: cursor,
          limit: 10
        });

        if (results && results.edges && results.edges.length > 0) {
          for (const edge of results.edges) {
            yield edge.node;
            cursor = edge.cursor;
          }
        }

        // Wait before next poll
        await new Promise(resolve => setTimeout(resolve, 2000));
      } catch (error) {
        console.warn('Monitor error:', error);
        await new Promise(resolve => setTimeout(resolve, 5000));
      }
    }
  }

  /**
   * Get process info
   */
  async getProcessInfo(processId: string): Promise<any> {
    const message: AOMessage = {
      Target: processId,
      Action: 'Info'
    };

    const result = await this.sendAndWaitForResult(message);
    return this.parseResponseMessage(result);
  }

  /**
   * Parse response message from AO result
   */
  parseResponseMessage(result: AOResult): any {
    if (result.Error) {
      throw new AOAIAClientError(
        'PROCESS_ERROR',
        result.Error,
        result
      );
    }

    if (!result.Messages || result.Messages.length === 0) {
      throw new AOAIAClientError(
        'NO_RESPONSE',
        'No response message received from process'
      );
    }

    const message = result.Messages[0];
    const data: any = {};

    // Parse tags into object
    for (const tag of message.Tags) {
      data[tag.name] = tag.value;
    }

    // Parse JSON data if present
    if (message.Data) {
      try {
        const jsonData = JSON.parse(message.Data);
        data.Data = jsonData;
      } catch {
        data.Data = message.Data;
      }
    }

    return data;
  }

  /**
   * Check if there's an error in the response
   */
  checkForError(data: any): void {
    if (data.Action === 'Error' || data.Error) {
      throw new AOAIAClientError(
        'PROCESS_ERROR',
        data.Error || data.message || 'Process returned an error',
        data
      );
    }
  }

  /**
   * Generate a unique ID
   */
  generateId(): string {
    return ulid();
  }
}