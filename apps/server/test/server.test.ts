import test from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { createApp } from "../src/app.js";
import { DeterministicFakeAnalyzer, OpenAICompatibleAnalyzer } from "../src/provider.js";
import { validateStreamEvents } from "../../../scripts/checks/validate-spec.mjs";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const REPO_ROOT = path.resolve(__dirname, "../../..");

function readFixture(relPath: string) {
  return JSON.parse(fs.readFileSync(path.join(REPO_ROOT, relPath), "utf8"));
}

function parseSseData(sseText: string): Array<Record<string, unknown>> {
  const events: Array<Record<string, unknown>> = [];
  for (const block of sseText.split("\n\n")) {
    const dataLine = block
      .split("\n")
      .find((line) => line.startsWith("data:"));
    if (!dataLine) continue;
    events.push(JSON.parse(dataLine.slice("data:".length).trim()));
  }
  return events;
}

test("GET /health & /v1/catalog return contract metadata", async () => {
  const { app } = createApp({ analyzer: new DeterministicFakeAnalyzer() });
  const health = await app.request("/health");
  assert.equal(health.status, 200);
  const hJson = await health.json();
  assert.equal(hJson.ok, true);
  assert.equal(hJson.rawImageUploadAllowed, false);

  const catalog = await app.request("/v1/catalog");
  assert.equal(catalog.status, 200);
  const cJson = await catalog.json();
  assert.equal(cJson.catalogId, "rollmorph.catalog.v1");
});

test("POST /v1/runs/stream emits spec-valid AG-UI + A2UI 1.0 stream for compare scenario and exports replay.jsonl", async () => {
  const { app } = createApp({ analyzer: new DeterministicFakeAnalyzer() });
  const input = readFixture("fixtures/golden/compare-hotels-input.json");

  const res = await app.request("/v1/runs/stream", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(input),
  });

  assert.equal(res.status, 200);
  assert.equal(res.headers.get("X-RollMorph-Raw-Image-Bytes"), "0");
  const runId = res.headers.get("X-RollMorph-Run-Id");
  assert.ok(runId && runId.startsWith("run_"));

  const events = parseSseData(await res.text());
  assert.ok(events.length >= 10);
  assert.equal(events[0].type, "RUN_STARTED");
  assert.equal(events.at(-1)?.type, "RUN_FINISHED");

  // Validate recorded stream against Day 1 spec gate
  const specErrors = validateStreamEvents(events);
  assert.deepEqual(specErrors, []);

  // Verify JSONL replay export matches
  const replayRes = await app.request(`/v1/runs/${runId}/replay.jsonl`);
  assert.equal(replayRes.status, 200);
  const replayLines = (await replayRes.text()).trim().split("\n");
  assert.equal(replayLines.length, events.length);
});

test("POST /v1/runs/stream reuses same A2UI catalog for burst photo culling scenario", async () => {
  const { app } = createApp({ analyzer: new DeterministicFakeAnalyzer() });
  const input = readFixture("fixtures/golden/cull-burst-input.json");

  const res = await app.request("/v1/runs/stream", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(input),
  });

  assert.equal(res.status, 200);
  const events = parseSseData(await res.text());
  const specErrors = validateStreamEvents(events);
  assert.deepEqual(specErrors, []);

  const surfaceEvent = events.find(
    (e) => e.type === "CUSTOM" && e.name === "rollmorph.a2ui.v1" && "surfaceUpdate" in (e.value as object),
  );
  assert.ok(surfaceEvent);
  const serialized = JSON.stringify(surfaceEvent);
  assert.ok(serialized.includes("LocalAssetGrid"));
  assert.ok(serialized.includes("WeightSliderGroup"));
  assert.ok(serialized.includes("RankedSwipeList"));
});

test("Privacy firewall rejects all 4 chaos privacy violations with HTTP 400", async () => {
  const { app } = createApp({ analyzer: new DeterministicFakeAnalyzer() });
  const chaos = readFixture("fixtures/chaos/malformed-and-privacy-violations.json");

  for (const item of chaos.privacyViolations) {
    const res = await app.request("/v1/runs/stream", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(item.payload),
    });
    assert.equal(res.status, 400, `Expected 400 for ${item.name}`);
    const body = await res.json();
    assert.equal(body.code, item.expectedError, `Wrong error code for ${item.name}`);
  }
});

test("Upstream POST /v1/runs/:runId/actions handles eliminate/restore, stop adjudication, and forbids sendDataModel", async () => {
  const { app } = createApp({ analyzer: new DeterministicFakeAnalyzer() });
  const input = readFixture("fixtures/golden/compare-hotels-input.json");

  const streamRes = await app.request("/v1/runs/stream", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(input),
  });
  const runId = streamRes.headers.get("X-RollMorph-Run-Id")!;
  await streamRes.text();

  // 1. Forbid full sendDataModel round-trip
  const badRes = await app.request(`/v1/runs/${runId}/actions`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({
      threadId: "thread_batch_hotels_01",
      surfaceId: "surf_batch_hotels_01",
      actionId: "eliminate_item",
      sendDataModel: { items: [] },
    }),
  });
  assert.equal(badRes.status, 400);
  assert.equal((await badRes.json()).code, "FULL_DATA_MODEL_ROUNDTRIP_FORBIDDEN");

  // 2. Eliminate then restore item
  const elimRes = await app.request(`/v1/runs/${runId}/actions`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({
      threadId: "thread_batch_hotels_01",
      surfaceId: "surf_batch_hotels_01",
      actionId: "eliminate_item",
      payload: { itemId: "opt_c" },
    }),
  });
  assert.equal(elimRes.status, 200);
  assert.deepEqual((await elimRes.json()).eliminatedIds, ["opt_c"]);

  const restoreRes = await app.request(`/v1/runs/${runId}/actions`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({
      threadId: "thread_batch_hotels_01",
      surfaceId: "surf_batch_hotels_01",
      actionId: "restore_item",
      payload: { itemId: "opt_c" },
    }),
  });
  assert.equal(restoreRes.status, 200);
  assert.deepEqual((await restoreRes.json()).eliminatedIds, []);

  // 3. Server-side stop adjudication: already finished run remains finished
  const stopRes = await app.request(`/v1/runs/${runId}/actions`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({
      threadId: "thread_batch_hotels_01",
      surfaceId: "surf_batch_hotels_01",
      actionId: "stop_run",
    }),
  });
  assert.equal(stopRes.status, 200);
  assert.equal((await stopRes.json()).status, "finished");
});

test("BYOK OpenAI-compatible provider fails loudly when config is incomplete (no silent fallback)", () => {
  assert.throws(
    () => new OpenAICompatibleAnalyzer({ mode: "openai-compatible", baseUrl: "https://api.example.com/v1" }),
    /BYOK_CONFIG_INCOMPLETE/,
  );
});
