import test from "node:test";
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { buildGeneratedOutputs } from "./build.mjs";
import { CATALOG_SPEC, SCENARIOS } from "./data/scenarios.js";
import { evaluatePrivacyPayload, replaySessionToFrame } from "./protocol-engine.js";
import { rankItems as inspectorRankItems } from "./scoring-engine.js";
import { rankItems as canonicalRankItems } from "../../scripts/checks/scoring-engine.mjs";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const REPO_ROOT = path.resolve(__dirname, "../..");

test("Inspector generated bundles are 100% synchronized with fixtures/ and spec/", () => {
  const outputs = buildGeneratedOutputs();
  for (const out of outputs) {
    const absPath = path.join(REPO_ROOT, out.relPath);
    assert.equal(fs.existsSync(absPath), true, `Missing generated file: ${out.relPath}`);
    const actual = fs.readFileSync(absPath, "utf8");
    assert.equal(
      actual,
      out.content,
      `${out.relPath} is out of sync with fixtures/ or spec/ — run pnpm run build:inspector`,
    );
  }
});

test("Inspector JS modules pass Node syntax check and have zero external CDN dependencies", () => {
  const jsFiles = [
    "apps/inspector/app.js",
    "apps/inspector/protocol-engine.js",
    "apps/inspector/scoring-engine.js",
    "apps/inspector/data/scenarios.js",
    "apps/inspector/build.mjs",
  ];
  for (const rel of jsFiles) {
    execFileSync(process.execPath, ["--check", path.join(REPO_ROOT, rel)], { stdio: "pipe" });
  }

  const html = fs.readFileSync(path.join(REPO_ROOT, "apps/inspector/index.html"), "utf8");
  const css = fs.readFileSync(path.join(REPO_ROOT, "apps/inspector/styles.css"), "utf8");
  assert.equal(/https?:\/\//i.test(html), false, "index.html must not depend on external CDNs");
  assert.equal(/https?:\/\//i.test(css), false, "styles.css must not depend on external CDNs");
});

test("Golden hotel and burst culling scenarios replay cleanly and match canonical scoring engine", () => {
  for (const key of ["compare_hotels", "cull_burst"]) {
    const scenario = SCENARIOS[key];
    const audit = evaluatePrivacyPayload(scenario.outboundPayload);
    assert.equal(audit.passed, true, `Expected golden payload ${key} to pass privacy audit`);
    assert.equal(audit.rawImageBytes, 0);

    const replay = replaySessionToFrame(
      scenario.events,
      scenario.events.length - 1,
      CATALOG_SPEC,
    );
    assert.equal(replay.status, "finished");
    assert.equal(replay.beginRendered, true);
    assert.deepEqual(replay.violations, []);
    assert.ok(replay.rootId && replay.components[replay.rootId]);

    const { items, scoring, weights } = replay.dataModel;
    const fromInspector = inspectorRankItems(items, scoring, weights);
    const fromCanonical = canonicalRankItems(items, scoring, weights);
    assert.deepEqual(fromInspector, fromCanonical);
  }

  // Verify local slider weight drag flips hotel winner to cheapest option
  const hotelReplay = replaySessionToFrame(
    SCENARIOS.compare_hotels.events,
    SCENARIOS.compare_hotels.events.length - 1,
    CATALOG_SPEC,
  );
  const priceOnly = inspectorRankItems(hotelReplay.dataModel.items, hotelReplay.dataModel.scoring, {
    price_cny: 1,
    quiet_score: 0,
    distance_km: 0,
    rating: 0,
  });
  assert.equal(priceOnly[0].id, "opt_b");
  assert.equal(priceOnly[0].score, 100);
});

test("Chaos stream scenarios deterministically trigger FallbackErrorCard with exact error codes", () => {
  for (const chaosCase of SCENARIOS.chaos_suite.cases) {
    const replay = replaySessionToFrame(
      chaosCase.events,
      chaosCase.events.length - 1,
      CATALOG_SPEC,
    );
    assert.equal(replay.status, "blocked", `Chaos case ${chaosCase.id} must be blocked`);
    assert.equal(replay.beginRendered, false);
    assert.ok(
      replay.violations.some((v) => v.code === chaosCase.expectedError),
      `Chaos case ${chaosCase.id} expected ${chaosCase.expectedError}, got ${replay.violations.map((v) => v.code).join(",")}`,
    );
  }
});

test("Chaos privacy violations are deterministically blocked by client privacy evaluator", () => {
  for (const pv of SCENARIOS.chaos_suite.privacyViolations) {
    const audit = evaluatePrivacyPayload(pv.payload);
    assert.equal(audit.passed, false, `Expected ${pv.name} to be blocked`);
    assert.equal(audit.code, pv.expectedError);
    assert.equal(audit.rawImageBytes, 0);
  }
});
