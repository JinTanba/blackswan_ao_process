
## 1) ストレージ構造（最終決定、オンチェーン専用）

> **原則**
>
> * 永続原本はすべて **Arweave Data‑Item**。
> * 流れの制御と状態遷移は **AO プロセス**で行う。
> * インデックスも**AO プロセスの状態 + 逐次スナップショット Data‑Item の鎖**で持つ（外部DBは無し）。
> * 各ランは**専用の AO プロセス（Run Process）を spawn**し、そのプロセスの受信/送信メッセージ列とスナップショットで全履歴を再構成できる。

### 1.1 プロセス分割

* **FlowRegistry Process**
  フローの登録・更新・公開。`FlowDefinition` を Data‑Item 化して保存。`flowId -> latestVersion` の「**Index チェーン**」を自分で管理（append-only）。
* **RunFactory (FlowRegistry 内部 or 別プロセス)**
  `startRun(flowId, version, inputs)` を受けて **Run Process** を `spawn`。同時に「**RunAnchor**」Data‑Item を発行して `flowId -> runProcessId` を記録（これも append-only）。
* **Run Process（ランごとに 1 つ）**
  Orchestrator 本体。各ステップの**入出力ハッシュ**と**Snapshot TxID**を含む **StepLog** Data‑Item を発行。状態はプロセスメモリに保持し、各ステップ終了時に**State Snapshot**（最小）を Data‑Item へコミット。
* **Adapters（LLM/HTTP） as AO Process**
  受信した「実行タスク」を **outbox** に積むだけ。
* **Stateless Executor（オフチェーンの無状態ワーカー）**
  outbox を読んで LLM/HTTP を実行 → **生レスポンスを Data‑Item に保存** → その TxID を AO に返信。ここでも状態は一切持たない。もちろん DB/キャッシュ無し。

### 1.2 永続エンティティ（すべて Data‑Item）

共通タグ規約（最低限、全エンティティに付与）：

```
App-Name: ao-aia
Spec-Version: v1
Registry-PID: <FlowRegistryのProcessId>
Entity: Flow|FlowIndex|RunAnchor|RunStep|RunState|RunSummary|Snapshot
Flow-Id: <flowId>                (Flow/RunAnchor/Run*系)
Flow-Version: <n>                (Flow/RunAnchor/Run*系)
Run-PID: <runProcessId>          (Run*系)
Step-Idx: <int>                  (RunStep/Snapshot)
Node-Id: <nodeId>                (RunStep/Snapshot)
Node-Type: llm|http              (RunStep/Snapshot)
Created-At: <ISO8601 UTC>
Author: <signer-address>
```

* **Flow (Entity=Flow)**
  本文: `FlowDefinition` JSON（後述）。
  付帯タグ: `Flow-Hash`（JCS正規化のSHA-256）。
* **FlowIndex (Entity=FlowIndex)**
  役割: `flowId -> versions[] -> Flow TxID` の**索引断片**。append-only の**鎖**。各発行時に `Prev-TxId` をタグに付け、逆追いで再構成可能。
* **RunAnchor (Entity=RunAnchor)**
  役割: `flowId, version -> runProcessId, runId` の**起動記録**。Flow ごとのラン一覧はこの鎖を辿るだけで復元。
* **RunStep (Entity=RunStep)**
  本文（縮約）:

  ```json
  {
    "runId": "...",
    "stepIdx": 2,
    "node": {"id": "llm1", "type": "llm"},
    "inputCanonicalSha256": "...",
    "outputSha256": "...",
    "snapshotTxId": "....",
    "status": "ok",
    "timings": {"startedAt": "...", "endedAt": "..."},
    "decision": {"extractedPaths": ["$.api.api1.price"], "notes": "..." },
    "prevDigest": "...",           // 直前ステップまでの累積ダイジェスト
    "stepDigest": "..."            // = H(stepCore || prevDigest)
  }
  ```

  タグ: `Prev-Step-TxId`（単方向リンク）を付与。
* **RunState (Entity=RunState)**
  本文: ラン状態の**最小スナップショット**（カーソル位置、スロットのキーとハッシュ等）。結果の原本は Snapshot/RunStep 側で参照できる前提。
* **RunSummary (Entity=RunSummary)**
  本文: 成否、最終 `runDigestFinal`、全 Snapshot TxIDs、トークン/HTTP コスト集計など。
* **Snapshot (Entity=Snapshot)**
  本文:

  * LLM: プロバイダの**生レスポンス JSON**（requestId, model, usage, choices/contents）。機微は Redact 後。
  * HTTP: `status, headers, body, fetchedAt` の**生**。機微ヘッダは Redact 後。
    付帯タグ: `Kind: llm|http`, `Provider`, `Model`, `Content-Type`, `Body-Sha256`, `Size-Bytes`。

### 1.3 “鎖”とダイジェスト

* **StepDigest**:
  `stepCore = canonical({inputSha256, outputSha256, nodeMeta, snapshotTxId})`
  `stepDigest = sha256(stepCore || prevDigest)`
* **RunDigestFinal**: 最終ステップの `stepDigest` をそのまま採用。**単一ハッシュでラン全体を検証可能**。
* **Index の再構成**:

  * Flow 一覧: `FlowIndex` の **Prev-TxId** 鎖を逆走。
  * ラン一覧: `RunAnchor` の鎖を逆走。
  * いずれも**外部DB不要**、Arweave のタグ検索と逆鎖たどりだけで復元できる。

### 1.4 何を保存しないか

* API キー、Authorization ヘッダ、個人情報の生値は**絶対に書かない**。保存前に Redact。
* LLM/HTTP の「要約テキスト」は StepLog 側に**ハッシュのみ**、原本は Snapshot に一本化。
* RunState は「再現に必要な最小要素」（カーソル、依存関係のキーとハッシュ）だけ。

---

## 2) インターフェース（契約完成版、TS で定義）

> 実装言語が Lua でも問題なし。**契約**として TypeScript の `interface` と上部コメントに責務・不変条件・副作用を書いた。
> これに沿って AO ハンドラ（Lua）と無状態 Executor（Node/Go など）を作れば、DB/キャッシュ無しで回る。

```ts
/* ============================================================================
 * Constants & Shared Types
 * ============================================================================ */

/**
 * グローバル定数:
 * - AppName/SpecVersion は Data-Item タグへ必ず付与
 * - RegistryPID はデプロイ時に固定。全検索のスコープキーになる
 */
export const APP_NAME = 'ao-aia';
export const SPEC_VERSION = 'v1';

export type FlowId = string;      // 例: ulid
export type RunId = string;       // 例: ulid
export type NodeId = string;
export type TxId = string;        // Arweave TxID
export type Hash = string;        // sha256 hex

export type NodeType = 'llm' | 'http';

/* ============================================================================
 * Flow Definition (保存原本)
 *  - これ自体が Data-Item( Entity=Flow ) の本文
 *  - 保存時は JCS 正規化して Flow-Hash を計算し、タグに付与
 *  - edges は DAG 推奨。ループを許す場合、最大反復回数とTTLを必須指定
 * ============================================================================ */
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
        provider: string;           // 'openai' 等
        model: string;
        system?: string;
        temperature?: number;       // default 0
        seed?: number;              // 再現性向上用
        maxTokens?: number;
        prompt: string;             // {{ }} テンプレート可
      };
    }
  | {
      id: NodeId;
      type: 'http';
      config: {
        url: string;                // テンプレート可
        method: 'GET'|'POST'|'PUT'|'PATCH'|'DELETE';
        headers?: Record<string, string>;   // 機微値は含めない。Executor が注入
        bodyTemplate?: string;      // JSON/テキスト
        snapshot: boolean;          // true 推奨
        timeoutMs?: number;
      };
    };

export interface FlowPolicy {
  httpAllowlist?: string[];        // 例: ["api.example.com"]
  redact?: Array<{ path: string; strategy: 'mask' | 'drop' }>; // JSONPath
  maxConcurrency?: number;         // default 1
}

/* ============================================================================
 * Index Chain Records (FlowIndex / RunAnchor)
 *  - いずれも append-only。Prev-TxId で鎖を作る
 *  - 外部DBなしでも最新を復元できる
 * ============================================================================ */
export interface FlowIndexEntry {
  // Entity=FlowIndex の本文一件
  flowId: FlowId;
  version: number;
  flowTxId: TxId;        // FlowDefinition 原本の TxID
  flowHash: Hash;        // JCS SHA-256（検証に使用）
  prevTxId?: TxId;       // 直前の FlowIndex の TxID（鎖）
  createdAt: string;     // ISO 8601
}

export interface RunAnchor {
  // Entity=RunAnchor の本文一件
  flowId: FlowId;
  version: number;
  runId: RunId;
  runProcessId: string;  // このラン専用 AO プロセスID
  inputsHash: Hash;      // 起動入力の JCS-SHA256（原本は別スナップショット不要）
  prevTxId?: TxId;       // 直前の RunAnchor の TxID（鎖）
  createdAt: string;
}

/* ============================================================================
 * RunStep / RunState / RunSummary
 *  - すべて Data-Item (Entity=RunStep|RunState|RunSummary) で保存
 *  - RunStep は「意思決定の証跡」の中核。snapshotTxId で生原本へリンク
 *  - stepDigest を累積して runDigestFinal を作る
 * ============================================================================ */
export interface RunStep {
  runId: RunId;
  stepIdx: number;
  node: { id: NodeId; type: NodeType };
  inputCanonicalSha256: Hash;       // 入力 canonical JSON のハッシュ
  outputSha256?: Hash;              // 抽出/整形後の出力ハッシュ（原本は Snapshot）
  snapshotTxId?: TxId;              // 生レスポンスの TxID
  status: 'queued'|'executing'|'ok'|'error'|'skipped';
  timings?: { startedAt: string; endedAt?: string };
  decision?: { extractedPaths?: string[]; notes?: string };
  prevDigest?: Hash;                // 直前までの累積
  stepDigest?: Hash;                // H(stepCore || prevDigest)
  prevStepTxId?: TxId;              // 鎖
  error?: { code: string; message: string };
}

export interface RunState {
  // ラン状態の最小スナップショット（巨大データは持たない）
  runId: RunId;
  cursorNodeId: NodeId | null;
  stepIdx: number;
  // スロットは key->hash。原本は Snapshot/RunStep 参照で復元
  slotsHash: Record<string, Hash>;
  updatedAt: string;
}

export interface RunSummary {
  runId: RunId;
  status: 'succeeded'|'failed'|'canceled';
  steps: number;
  runDigestFinal: Hash;             // 最終 stepDigest
  snapshotTxIds: TxId[];            // 参照集約
  tokenUsage?: { prompt: number; completion: number };
  httpCount?: number;
  startedAt: string;
  endedAt: string;
}

/* ============================================================================
 * Snapshot（LLM/HTTP の生原本）
 *  - Stateless Executor が作る Data-Item の本文
 *  - プライバシ/鍵は Redactor を通した後のものだけを保存
 * ============================================================================ */
export interface SnapshotRecord {
  kind: 'llm' | 'http';
  provider?: string;                 // llm: openai 等 / http: ホスト名等
  model?: string;                    // llm のみ
  contentType: string;               // 例: application/json
  body: any;                         // 生JSON or base64等（巨大は別途チャンクでも可）
  fetchedAt: string;                 // 実行時刻
  sizeBytes: number;
  bodySha256: Hash;                  // 検証用
}

/* ============================================================================
 * AO-facing Ports（AO プロセス間の契約）
 *  - ここで定義する API は「AO プロセスのメッセージ」を抽象化したインターフェース
 *  - 返り値の TxID は常に Data-Item の TxID（ログ原本）
 * ============================================================================ */

/**
 * FlowRegistryApi:
 * - フロー定義の登録/取得、バージョン管理、ラン起動を司る唯一の窓口
 * - 副作用:
 *   - Entity=Flow を保存
 *   - Entity=FlowIndex を append（Prev-TxId で鎖）
 *   - startRun は Run Process を spawn し、Entity=RunAnchor を append
 * - 不変条件:
 *   - (flowId, version) は一意・不変。再登録は禁止
 */
export interface FlowRegistryApi {
  putFlow(def: FlowDefinition): Promise<{ flowTxId: TxId; flowHash: Hash }>;
  getFlow(flowId: FlowId, version?: number): Promise<FlowDefinition>;
  listFlows(): Promise<Array<{ flowId: FlowId; latestVersion: number }>>; // FlowIndex 鎖の先頭から復元
  startRun(params: { flowId: FlowId; version?: number; inputs: Record<string, any> }): Promise<{
    runId: RunId;
    runProcessId: string;
    runAnchorTxId: TxId;
  }>;
}

/**
 * RunProcessApi:
 * - 1 ラン専用の Orchestrator API（AO プロセス）
 * - 副作用:
 *   - ステップ開始/終了のたびに Entity=RunStep を発行し、prevDigest/stepDigest を更新
 *   - 逐次 Entity=RunState を発行（最小）
 *   - 完了時に Entity=RunSummary を発行
 * - 不変条件:
 *   - stepIdx は単調増加、(runId, stepIdx) は一意
 *   - prevStepTxId は前ステップの RunStep TxID を指す
 */
export interface RunProcessApi {
  // AO 側で呼ばれる内部駆動。必要なら公開メソッド化
  tick(): Promise<void>;

  // Executor からの結果取込（署名済みメッセージで到着する前提）
  onHttpResult(args: {
    stepIdx: number;
    nodeId: NodeId;
    http: { status: number; headers: Record<string, string>; body: Uint8Array; fetchedAt: string };
    snapshotTxId: TxId;
  }): Promise<{ runStepTxId: TxId }>;

  onLlmResult(args: {
    stepIdx: number;
    nodeId: NodeId;
    llm: { text: string; usage?: { promptTokens?: number; completionTokens?: number } };
    snapshotTxId: TxId;
  }): Promise<{ runStepTxId: TxId }>;

  // 状態参照（検証やUI用）。RunState は Data-Item への参照を返す
  getStatus(): Promise<{
    runId: RunId;
    cursorNodeId: NodeId | null;
    stepIdx: number;
    stateTxId: TxId;
  }>;
}

/**
 * AdapterApi (AO プロセス):
 * - 外部実行タスクを outbox に積むだけ。ここでは決して外部を叩かない
 * - 不変条件:
 *   - 受領入力の canonical JSON から inputSha256 を算出し、RunStep(queued) を先に確定させる
 *   - outbox タスクには Run-PID/Step-Idx/Node-Id を必ず付与
 */
export interface AdapterApi {
  enqueueHttpTask(task: OutboxHttpTask): Promise<{ queued: true }>;
  enqueueLlmTask(task: OutboxLlmTask): Promise<{ queued: true }>;
}

export interface OutboxHttpTask {
  action: 'Exec-HTTP';
  runProcessId: string;
  runId: RunId;
  stepIdx: number;
  nodeId: NodeId;
  request: {
    url: string;
    method: 'GET'|'POST'|'PUT'|'PATCH'|'DELETE';
    headers?: Record<string, string | undefined>;
    body?: string;
    timeoutMs?: number;
  };
  snapshot: boolean; // true 推奨
  policy: { httpAllowlist?: string[] };
  inputCanonicalSha256: Hash; // Adapter 側で計算
}

export interface OutboxLlmTask {
  action: 'Exec-LLM';
  runProcessId: string;
  runId: RunId;
  stepIdx: number;
  nodeId: NodeId;
  request: {
    provider: string;
    model: string;
    system?: string;
    temperature?: number;
    seed?: number;
    maxTokens?: number;
    prompt: string;
  };
  snapshot: boolean; // 常に true 推奨
  inputCanonicalSha256: Hash; // Adapter 側で計算
}

/**
 * StatelessExecutorApi（無状態ワーカー）:
 * - outbox を監視し、HTTP/LLM を実行→ Snapshot を Data-Item 保存→ RunProcess に返信
 * - 禁止事項:
 *   - DB/キャッシュ等に書かない（結果は Arweave のみ）
 * - 不変条件:
 *   - 返信には Snapshot TxID と Body-Sha256 を必ず付与
 */
export interface StatelessExecutorApi {
  start(): Promise<void>;
  stop(): Promise<void>;
}

/* ============================================================================
 * Utilities（オンチェーン検証のための共通契約）
 * ============================================================================ */

/**
 * Hasher:
 * - JCS 正規化と SHA-256 計算
 * - ダイジェスト鎖の計算（stepDigest, runDigestFinal）もここで定義
 */
export interface Hasher {
  canonicalize(input: any): string;
  sha256Hex(data: string | Uint8Array): Hash;
  computeStepDigest(args: {
    inputSha256: Hash;
    outputSha256?: Hash;
    nodeMeta: { id: NodeId; type: NodeType };
    snapshotTxId?: TxId;
    prevDigest?: Hash;
  }): Hash;
}

/**
 * Redactor:
 * - Snapshot 保存前に機微情報を除去/マスク
 * - 未適用なら例外。セキュリティ境界の最後の砦
 */
export interface Redactor {
  redact(body: any, rules?: FlowPolicy['redact']): any;
}

/**
 * PolicyGuard:
 * - HTTP の allowlist 検査。リダイレクト後の最終ホストも検査対象
 * - 違反時は実行しない
 */
export interface PolicyGuard {
  assertHttpAllowed(url: string, allowlist?: string[]): Promise<void>;
}

/**
 * VerifierApi（AO 上 or クライアントから AO 経由）:
 * - 外部DBなしで検証できることが存在意義。手順は以下。
 *   1) RunAnchor 鎖から runProcessId を取得
 *   2) RunProcess が発行した RunStep 鎖を順に取得
 *   3) 各 Step の snapshotTxId の本文を取得し、Body-Sha256 を照合
 *   4) stepDigest を再計算して runDigestFinal を検算
 */
export interface VerifierApi {
  verifyRun(args: { flowId: FlowId; runProcessId: string }): Promise<{
    ok: boolean;
    runDigestFinal: Hash;
    issues: Array<{ stepIdx: number; kind: 'hash-mismatch'|'snapshot-missing'|'chain-broken'|'policy-violation'; detail: string }>;
  }>;
  verifyStep(args: { runProcessId: string; stepIdx: number }): Promise<{ ok: boolean; detail: string }>;
}
```

---

## 運用ロジック（ざっくり手順、全部 AO 上）

1. **フロー登録**
   `FlowRegistry.putFlow(def)` → Entity=Flow を保存 → Entity=FlowIndex を append（`Prev-TxId` 鎖）。
2. **ラン起動**
   `FlowRegistry.startRun(...)` → Run Process を `spawn` → Entity=RunAnchor を append。
3. **ステップ実行**
   Run Process が最初のノードを解析 → **AdapterApi.enqueue**\* で outbox に投げる → 無状態 Executor が実行・Snapshot を保存して TxID 返信。
4. **ログ確定**
   Run Process が受領 → `Hasher.computeStepDigest` で `prevDigest -> stepDigest` → Entity=RunStep を発行 → `RunState` を発行 → 次ノードへ。
5. **完了**
   最終ノード後に Entity=RunSummary を発行（`runDigestFinal` を確定）。
6. **再検証**
   `Verifier.verifyRun` は `RunAnchor` と `RunStep` の鎖、`Snapshot` の原本を辿り、**外部DBなし**で合否判定。

---

## 境界条件と設計のツボ

* **完全オンチェーンでの探索性**
  列挙は「**鎖**」と「**タグ**」でやる。`Prev-TxId` で逆走し、必要なところだけ読む。高々数 KB のインデックス断片を繋ぐだけなので DB は不要。
* **決定性の限界**
  LLM は seed+temp=0 でもビット一致までは保証しない。だから**スナップショット原本**と**入出力ハッシュ**で「当時の意思決定」を固定化する。
* **冪等性**
  `(Run-PID, Step-Idx, Node-Id)` は一意。RunStep の重複採番は**拒否**。Executor 再送は署名+nonce で弾く。
* **セキュリティ**
  Redactor 未適用は**即エラー**。HTTP は最終到達ホストで allowlist チェック。
* **スケール**
  ランをプロセス単位に分割し**水平並列**。Index は鎖なので書き込み競合無し。

---

## これで満額回答

* ストレージは **Arweave の Data‑Item と AO プロセスの状態スナップショットのみ**。
* インデックスは \*\*append-only の“鎖”\*\*で持ち、復元可能。
* 実行は AO 内で完結、外界アクセスは**無状態 Executor**がやって Snapshot を戻すだけ。
* 再検証は **RunAnchor/RunStep/Snapshot** を辿るだけ。DB/キャッシュの影はどこにもない。

人類がまた「やっぱり一覧を高速に…」とか言い出しても、今回は**チェーンだけで読める**ように鎖を仕込んである。速度が欲しければその時に“別レイヤのビュー”を追加すればいい。今は清貧。しかも検証性は最大。悪くない選択だよ。
