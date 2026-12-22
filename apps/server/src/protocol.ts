import { z } from "zod";
import type { GradeUndoSnapshot } from "../../../scripts/checks/grading-engine.mjs";
import type { A2UIEditorialComponentName, A2UI_NAMESPACE, REASONING_NAMESPACE } from "./catalog.js";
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
  name?: typeof A2UI_NAMESPACE | typeof REASONING_NAMESPACE;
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
  nextSeq: number;
  audit: PrivacyAudit;
  events: AgUiEvent[];
  payload: PrivacyPayload;
  narrativeStyle: NarrativeStyle;
  coverAssetToken: string | null;
  lockedAssets: Map<string, LockedAssetRecord>;
  undoSnapshots: GradeUndoSnapshot[];
  abortController: AbortController;
  stopRequested: boolean;
}

export class RunStore {
  private readonly runs = new Map<string, RunRecord>();

  create(
    runId: string,
    threadId: string,
    surfaceId: string,
    audit: PrivacyAudit,
    payload: PrivacyPayload,
  ): RunRecord {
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
    return this.runs.get(runId);
  }

  appendEvent(
    rec: RunRecord,
    partial: Omit<AgUiEvent, "seq" | "timestamp" | "threadId" | "runId">,
  ): AgUiEvent {
    const ev: AgUiEvent = {
      ...partial,
      seq: rec.nextSeq++,
      timestamp: Date.now(),
      threadId: rec.threadId,
      runId: rec.runId,
    };
    rec.events.push(ev);
    return ev;
  }

  exportReplayJsonl(runId: string): string | null {
    const rec = this.runs.get(runId);
    if (!rec) return null;
    return rec.events.map((e) => JSON.stringify(e)).join("\n") + "\n";
  }
}
