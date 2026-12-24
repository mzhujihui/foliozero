import { z } from "zod";
import type { GradeUndoSnapshot } from "../../../scripts/checks/grading-engine.mjs";
import type {
  A2UIEditorialComponentName,
  A2UI_NAMESPACE,
  ARTBOARD_NAMESPACE,
  REASONING_NAMESPACE,
} from "./catalog.js";
import type {
  ManualGrade,
  NarrativeStyle,
  PrivacyAudit,
  PrivacyPayload,
} from "./privacy-firewall.js";

export type AgUiEventType =
  | "RUN_STARTED"
  | "RUN_FINISHED"
  | "RUN_ERROR"
  | "TEXT_MESSAGE_START"
  | "TEXT_MESSAGE_CONTENT"
  | "TEXT_MESSAGE_END"
  | "STATE_SNAPSHOT"
  | "STATE_DELTA"
  | "CUSTOM";

export interface JsonPatchOp {
  op: "add" | "replace" | "remove" | "move" | "copy" | "test";
  path: string;
  from?: string;
  value?: unknown;
}

export interface AgUiEvent {
  type: AgUiEventType;
  seq: number;
  timestamp?: number;
  threadId: string;
  runId: string;
  messageId?: string;
  role?: "assistant" | "system";
  delta?: string | JsonPatchOp[];
  snapshot?: Record<string, unknown>;
  name?: typeof A2UI_NAMESPACE | typeof ARTBOARD_NAMESPACE | typeof REASONING_NAMESPACE;
  value?: Record<string, unknown>;
  code?: string;
  message?: string;
}

export interface A2UIComponentNode {
  id: string;
  component: Partial<Record<A2UIEditorialComponentName, Record<string, unknown>>>;
}

export const UserActionRequestSchema = z
  .object({
    threadId: z.string().min(1),
    surfaceId: z.string().min(1),
    actionId: z.enum([
      "lock_cover",
      "unlock_cover",
      "apply_manual_grade",
      "relayout_narrative",
      "relayout_artboard",
      "relayout_artboard_deck",
      "grade_strategy",
      "cull_frame",
      "restore_frame",
      "stop_run",
      "undo_grade",
    ]),
    payload: z.record(z.string(), z.unknown()).optional().default({}),
    timestamp: z.number().int().nonnegative().optional(),
  })
  .strict();

export type UserActionRequest = z.infer<typeof UserActionRequestSchema>;

export type RunStatus = "running" | "finished" | "stopped" | "error";

export type ArtboardArchetype =
  | "thisMoment"
  | "diningReceipt"
  | "petJournal"
  | "outingTicket"
  | "fromStart"
  | "magazinePage";

export type ArtboardPaperTheme = "warmWashi" | "creamNewsprint" | "nightInk";

export interface LockedAssetRecord {
  locked: true;
  role: "cover" | "frame";
  manualGrade?: ManualGrade;
}

export interface RunRecord {
  runId: string;
  threadId: string;
  surfaceId: string;
  status: RunStatus;
  createdAt: number;
  lastAccessedAt: number;
  nextSeq: number;
  audit: PrivacyAudit;
  events: AgUiEvent[];
  payload: PrivacyPayload;
  narrativeStyle: NarrativeStyle;
  artboardLayoutConcept?: string;
  artboardPaletteConcept?: string;
  artboardDocument?: Record<string, unknown> | null;
  artboardDeckConcept?: string;
  artboardDeck?: Record<string, unknown> | null;
  coverAssetToken: string | null;
  lockedAssets: Map<string, LockedAssetRecord>;
  undoSnapshots: GradeUndoSnapshot[];
  abortController: AbortController;
  stopRequested: boolean;
}

export interface RunStoreOptions {
  maxRuns?: number;
  ttlMs?: number;
  now?: () => number;
}

export class RunStore {
  private readonly runs = new Map<string, RunRecord>();
  private readonly maxRuns: number;
  private readonly ttlMs: number;
  private readonly now: () => number;

  constructor(options: RunStoreOptions = {}) {
    this.maxRuns = Math.max(1, options.maxRuns ?? 200);
    this.ttlMs = Math.max(1_000, options.ttlMs ?? 30 * 60 * 1_000);
    this.now = options.now ?? (() => Date.now());
  }

  get size(): number {
    this.sweepExpired();
    return this.runs.size;
  }

  sweepExpired(): number {
    const nowTs = this.now();
    let evicted = 0;
    for (const [key, rec] of this.runs.entries()) {
      if (nowTs - rec.lastAccessedAt > this.ttlMs) {
        if (rec.status === "running" && !rec.abortController.signal.aborted) {
          rec.abortController.abort(new Error("RUN_EXPIRED_TTL"));
        }
        this.runs.delete(key);
        evicted += 1;
      }
    }
    return evicted;
  }

  private evictLruIfNeeded(): void {
    while (this.runs.size >= this.maxRuns) {
      let victimKey: string | undefined;
      for (const [key, rec] of this.runs.entries()) {
        if (rec.status !== "running") {
          victimKey = key;
          break;
        }
      }
      if (!victimKey) {
        victimKey = this.runs.keys().next().value;
      }
      if (!victimKey) break;
      const victim = this.runs.get(victimKey);
      if (victim && victim.status === "running" && !victim.abortController.signal.aborted) {
        victim.abortController.abort(new Error("RUN_EVICTED_LRU"));
      }
      this.runs.delete(victimKey);
    }
  }

  create(
    runId: string,
    threadId: string,
    surfaceId: string,
    audit: PrivacyAudit,
    payload: PrivacyPayload,
  ): RunRecord {
    this.sweepExpired();
    this.evictLruIfNeeded();

    const nowTs = this.now();
    const clonedPayload: PrivacyPayload = structuredClone(payload);
    const lockedAssets = new Map<string, LockedAssetRecord>();
    for (const frame of clonedPayload.frames) {
      if (frame.locked && !frame.isCulled) {
        lockedAssets.set(frame.assetToken, {
          locked: true,
          role: "cover",
          ...(frame.manualGrade ? { manualGrade: { ...frame.manualGrade } } : {}),
        });
      }
    }

    const rec: RunRecord = {
      runId,
      threadId,
      surfaceId,
      status: "running",
      createdAt: nowTs,
      lastAccessedAt: nowTs,
      nextSeq: 1,
      audit,
      events: [],
      payload: clonedPayload,
      narrativeStyle: clonedPayload.narrativeStyle ?? "editorial_classic",
      coverAssetToken: null,
      lockedAssets,
      undoSnapshots: [],
      abortController: new AbortController(),
      stopRequested: false,
    };
    this.runs.set(runId, rec);
    return rec;
  }

  get(runId: string): RunRecord | undefined {
    this.sweepExpired();
    const rec = this.runs.get(runId);
    if (!rec) return undefined;
    // O(1) LRU promotion via Map insertion order
    rec.lastAccessedAt = this.now();
    this.runs.delete(runId);
    this.runs.set(runId, rec);
    return rec;
  }

  appendEvent(
    rec: RunRecord,
    partial: Omit<AgUiEvent, "seq" | "timestamp" | "threadId" | "runId">,
  ): AgUiEvent {
    const nowTs = this.now();
    rec.lastAccessedAt = nowTs;
    const ev: AgUiEvent = {
      ...partial,
      seq: rec.nextSeq++,
      timestamp: nowTs,
      threadId: rec.threadId,
      runId: rec.runId,
    };
    rec.events.push(ev);
    return ev;
  }

  exportReplayJsonl(runId: string): string | null {
    const rec = this.get(runId);
    if (!rec) return null;
    return rec.events.map((e) => JSON.stringify(e)).join("\n") + "\n";
  }
}
