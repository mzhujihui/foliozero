import { z } from "zod";
import type { A2UIComponentName } from "./catalog.js";
import type { PrivacyAudit } from "./privacy-firewall.js";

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

export interface AgUiEvent {
  type: AgUiEventType;
  seq: number;
  timestamp: string;
  threadId: string;
  runId: string;
  messageId?: string;
  role?: "assistant" | "system";
  delta?: string;
  name?: "rollmorph.a2ui.v1" | "rollmorph.reasoning.v1";
  value?: Record<string, unknown>;
  code?: string;
  message?: string;
}

export interface A2UIComponentNode {
  id: string;
  component: Partial<Record<A2UIComponentName, Record<string, unknown>>>;
}

export const UserActionRequestSchema = z
  .object({
    threadId: z.string().min(1),
    surfaceId: z.string().min(1),
    actionId: z.enum([
      "eliminate_item",
      "restore_item",
      "refine_prompt",
      "stop_run",
      "confirm_action",
    ]),
    payload: z.record(z.string(), z.unknown()).optional().default({}),
    timestamp: z.string().datetime().optional(),
  })
  .strict();

export type UserActionRequest = z.infer<typeof UserActionRequestSchema>;

export type RunStatus = "running" | "finished" | "stopped" | "error";

export interface RunRecord {
  runId: string;
  threadId: string;
  surfaceId: string;
  status: RunStatus;
  nextSeq: number;
  audit: PrivacyAudit;
  events: AgUiEvent[];
  eliminatedIds: Set<string>;
  stopRequested: boolean;
}

export class RunStore {
  private readonly runs = new Map<string, RunRecord>();

  create(runId: string, threadId: string, surfaceId: string, audit: PrivacyAudit): RunRecord {
    const rec: RunRecord = {
      runId,
      threadId,
      surfaceId,
      status: "running",
      nextSeq: 1,
      audit,
      events: [],
      eliminatedIds: new Set(),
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
      timestamp: new Date().toISOString(),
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
