/**
 * AO-AIA TypeScript Client Types
 * Based on the specification in CLAUDE.md
 */

// Core Types
export type FlowId = string;      // e.g., ulid
export type RunId = string;       // e.g., ulid  
export type NodeId = string;
export type TxId = string;        // Arweave TxID
export type Hash = string;        // sha256 hex

export type NodeType = 'llm' | 'http';

// Flow Definition Types
export interface FlowDefinition {
  flowId: FlowId;
  version: number;
  nodes: NodeDefinition[];
  edges: Array<{ from: NodeId; to: NodeId }>;
  policy?: FlowPolicy;
  metadata?: Record<string, any>;
}

export type NodeDefinition =
  | {
      id: NodeId;
      type: 'llm';
      config: {
        provider: string;           // 'openai' etc.
        model: string;
        system?: string;
        temperature?: number;       // default 0
        seed?: number;              // for reproducibility
        maxTokens?: number;
        prompt: string;             // {{ }} template supported
      };
    }
  | {
      id: NodeId;
      type: 'http';
      config: {
        url: string;                // template supported
        method: 'GET'|'POST'|'PUT'|'PATCH'|'DELETE';
        headers?: Record<string, string>;   // sensitive values injected by executor
        bodyTemplate?: string;      // JSON/text
        snapshot: boolean;          // true recommended
        timeoutMs?: number;
      };
    };

export interface FlowPolicy {
  httpAllowlist?: string[];        // e.g., ["api.example.com"]
  redact?: Array<{ path: string; strategy: 'mask' | 'drop' }>; // JSONPath
  maxConcurrency?: number;         // default 1
}

// Index Chain Records
export interface FlowIndexEntry {
  flowId: FlowId;
  version: number;
  flowTxId: TxId;        // FlowDefinition source TxID
  flowHash: Hash;        // JCS SHA-256 for verification
  prevTxId?: TxId;       // previous FlowIndex TxID (chain)
  createdAt: string;     // ISO 8601
}

export interface RunAnchor {
  flowId: FlowId;
  version: number;
  runId: RunId;
  runProcessId: string;  // dedicated AO process ID for this run
  inputsHash: Hash;      // JCS-SHA256 of startup inputs
  prevTxId?: TxId;       // previous RunAnchor TxID (chain)
  createdAt: string;
}

// Run Execution Types
export interface RunStep {
  runId: RunId;
  stepIdx: number;
  node: { id: NodeId; type: NodeType };
  inputCanonicalSha256: Hash;       // canonical JSON hash of inputs
  outputSha256?: Hash;              // extracted/formatted output hash
  snapshotTxId?: TxId;              // raw response TxID
  status: 'queued'|'executing'|'ok'|'error'|'skipped';
  timings?: { startedAt: string; endedAt?: string };
  decision?: { extractedPaths?: string[]; notes?: string };
  prevDigest?: Hash;                // cumulative digest up to previous step
  stepDigest?: Hash;                // H(stepCore || prevDigest)
  prevStepTxId?: TxId;              // chain
  error?: { code: string; message: string };
}

export interface RunState {
  runId: RunId;
  cursorNodeId: NodeId | null;
  stepIdx: number;
  slotsHash: Record<string, Hash>;  // key->hash, source data in Snapshot/RunStep
  updatedAt: string;
}

export interface RunSummary {
  runId: RunId;
  status: 'succeeded'|'failed'|'canceled';
  steps: number;
  runDigestFinal: Hash;             // final stepDigest
  snapshotTxIds: TxId[];            // reference aggregation
  tokenUsage?: { prompt: number; completion: number };
  httpCount?: number;
  startedAt: string;
  endedAt: string;
}

// Snapshot Types
export interface SnapshotRecord {
  kind: 'llm' | 'http';
  provider?: string;                 // llm: openai etc / http: hostname etc
  model?: string;                    // llm only
  contentType: string;               // e.g., application/json
  body: any;                         // raw JSON or base64 etc
  fetchedAt: string;                 // execution timestamp
  sizeBytes: number;
  bodySha256: Hash;                  // for verification
}

// Client Response Types
export interface FlowRegistryResponse {
  flowTxId: TxId;
  flowHash: Hash;
}

export interface StartRunResponse {
  runId: RunId;
  runProcessId: string;
  runAnchorTxId: TxId;
}

export interface RunStatusResponse {
  runId: RunId;
  cursorNodeId: NodeId | null;
  stepIdx: number;
  stateTxId: TxId;
  status?: string;
}

// Client Configuration
export interface AOAIAClientConfig {
  processId: string;          // FlowRegistry process ID
  wallet?: any;               // Wallet for signing messages
  gatewayUrl?: string;        // Arweave gateway URL
  cuUrl?: string;             // Compute Unit URL
  muUrl?: string;             // Messenger Unit URL
}

// Error Types
export interface AOAIAError {
  code: string;
  message: string;
  details?: any;
}

export class AOAIAClientError extends Error {
  public code: string;
  public details?: any;

  constructor(code: string, message: string, details?: any) {
    super(message);
    this.name = 'AOAIAClientError';
    this.code = code;
    this.details = details;
  }
}