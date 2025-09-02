/**
 * Run Process Client - Interface for monitoring and interacting with individual workflow runs
 */

import { AOClient } from './ao-client';
import { 
  RunId, 
  RunStatusResponse,
  RunState,
  RunSummary,
  AOAIAClientError,
  AOAIAClientConfig 
} from './types';

export interface RunProcessClientConfig extends AOAIAClientConfig {
  runProcessId: string;  // The specific Run Process ID to interact with
}

export class RunProcessClient extends AOClient {
  private runProcessId: string;

  constructor(config: RunProcessClientConfig) {
    super(config);
    this.runProcessId = config.runProcessId;
  }

  /**
   * Get current run status
   */
  async getStatus(): Promise<RunStatusResponse> {
    const message = {
      Target: this.runProcessId,
      Action: 'Get-Status'
    };

    const result = await this.sendAndWaitForResult(message);
    const response = this.parseResponseMessage(result);
    
    this.checkForError(response);

    if (response.Action !== 'Run-Status') {
      throw new AOAIAClientError(
        'UNEXPECTED_RESPONSE',
        'Expected Run-Status response',
        response
      );
    }

    return {
      runId: response.RunId || response['Run-Id'],
      cursorNodeId: response.CursorNodeId || response['Cursor-Node-Id'] || null,
      stepIdx: parseInt(response.StepIdx || response['Step-Idx'] || '0'),
      stateTxId: response.StateTxId || response['State-TxId'],
      status: response.Status || response.RunStatus
    };
  }

  /**
   * Get process health information
   */
  async getHealth(): Promise<any> {
    const message = {
      Target: this.runProcessId,
      Action: 'Health'
    };

    const result = await this.sendAndWaitForResult(message);
    const response = this.parseResponseMessage(result);
    
    this.checkForError(response);

    return {
      status: response.Status,
      runId: response.RunId || response['Run-Id'],
      currentStep: parseInt(response.CurrentStep || response['Current-Step'] || '0'),
      stepCount: parseInt(response.StepCount || response['Step-Count'] || '0'),
      runStatus: response.RunStatus || response['Run-Status'],
      cursorNodeId: response.CursorNodeId || response['Cursor-Node-Id'],
      timestamp: response.Timestamp
    };
  }

  /**
   * Get process information
   */
  async getInfo(): Promise<any> {
    const message = {
      Target: this.runProcessId,
      Action: 'Info'
    };

    const result = await this.sendAndWaitForResult(message);
    const response = this.parseResponseMessage(result);
    
    this.checkForError(response);

    return {
      name: response.Name,
      version: response.Version,
      processType: response.ProcessType || response['Process-Type'],
      runId: response.RunId || response['Run-Id'],
      flowId: response.FlowId || response['Flow-Id'],
      status: response.Status
    };
  }

  /**
   * Monitor run progress with real-time updates
   */
  async *monitorRun(): AsyncGenerator<RunStatusResponse> {
    let lastStepIdx = -1;

    while (true) {
      try {
        const status = await this.getStatus();
        
        // Only yield if there's a change
        if (status.stepIdx > lastStepIdx || status.status) {
          lastStepIdx = status.stepIdx;
          yield status;
          
          // Stop monitoring if run is completed
          if (status.status && ['succeeded', 'failed', 'canceled'].includes(status.status)) {
            break;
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
   * Monitor all messages from the run process
   */
  async *monitorMessages(fromMessage?: string): AsyncGenerator<any> {
    yield* this.monitorProcess(this.runProcessId, fromMessage);
  }

  /**
   * Wait for run completion
   */
  async waitForCompletion(timeoutMs = 300000): Promise<RunStatusResponse> {
    const startTime = Date.now();

    while (Date.now() - startTime < timeoutMs) {
      const status = await this.getStatus();
      
      if (status.status && ['succeeded', 'failed', 'canceled'].includes(status.status)) {
        return status;
      }

      // Wait before next check
      await new Promise(resolve => setTimeout(resolve, 3000));
    }

    throw new AOAIAClientError(
      'TIMEOUT',
      `Run did not complete within ${timeoutMs}ms`,
      { runProcessId: this.runProcessId }
    );
  }

  /**
   * Attempt to cancel a running process (if supported)
   */
  async cancel(): Promise<void> {
    const message = {
      Target: this.runProcessId,
      Action: 'Cancel'
    };

    try {
      const result = await this.sendAndWaitForResult(message);
      const response = this.parseResponseMessage(result);
      this.checkForError(response);
    } catch (error) {
      // Cancel might not be implemented, that's ok
      console.warn('Cancel not supported or failed:', error);
    }
  }

  /**
   * Trigger a tick (manual step advancement) if supported
   */
  async tick(): Promise<void> {
    const message = {
      Target: this.runProcessId,
      Action: 'Tick'
    };

    try {
      await this.sendMessage(message);
    } catch (error) {
      throw new AOAIAClientError(
        'TICK_FAILED',
        `Failed to trigger tick: ${error}`,
        error
      );
    }
  }

  /**
   * Get detailed run state (if available)
   */
  async getRunState(): Promise<any> {
    try {
      const result = await this.readProcessState(this.runProcessId);
      
      // Try to extract run state from process variables
      if (result.Output && result.Output.length > 0) {
        const output = result.Output[0].data;
        try {
          return JSON.parse(output);
        } catch {
          return { raw: output };
        }
      }

      return { available: false };
    } catch (error) {
      throw new AOAIAClientError(
        'READ_STATE_FAILED',
        `Failed to read run state: ${error}`,
        error
      );
    }
  }

  /**
   * Create a new RunProcessClient for a different run process
   */
  static forRunProcess(processId: string, baseConfig: AOAIAClientConfig): RunProcessClient {
    return new RunProcessClient({
      ...baseConfig,
      runProcessId: processId
    });
  }
}