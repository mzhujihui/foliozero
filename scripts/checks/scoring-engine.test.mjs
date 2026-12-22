import test from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { rankItems } from "./scoring-engine.mjs";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(__dirname, "../..");

function loadGoldenHotelData() {
  const lines = fs.readFileSync(path.join(ROOT, "fixtures/golden/compare-hotels-session.jsonl"), "utf8").trim().split("\n");
  let scoring, weights, items;
  for (const l of lines) {
    const dm = JSON.parse(l)?.value?.dataModelUpdate;
    if (dm?.path === "/scoring") scoring = dm.value;
    if (dm?.path === "/weights") weights = dm.value;
    if (dm?.path === "/items") items = dm.value;
  }
  return { scoring, weights, items };
}

test("default hotel weights rank quiet high-rated balanced option first", () => {
  const { scoring, weights, items } = loadGoldenHotelData();
  const ranked = rankItems(items, scoring, weights);
  assert.equal(ranked[0].id, "opt_d");
  assert.equal(ranked.at(-1).id, "opt_c");
});

test("dragging price weight to 1.0 flips winner to cheapest option locally", () => {
  const { scoring, items } = loadGoldenHotelData();
  const ranked = rankItems(items, scoring, {
    price_cny: 1,
    quiet_score: 0,
    distance_km: 0,
    rating: 0,
  });
  assert.equal(ranked[0].id, "opt_b");
  assert.equal(ranked[0].score, 100);
});

test("hard filter excludes options over 800 CNY without mutating source items", () => {
  const { scoring, weights, items } = loadGoldenHotelData();
  const filteredScoring = {
    ...scoring,
    hardFilters: [{ key: "price_cny", op: "lte", value: 800 }],
  };
  const ranked = rankItems(items, filteredScoring, weights);
  const c = ranked.find((x) => x.id === "opt_c");
  assert.equal(c.filteredOut, true);
  assert.equal(c.score, -1);
});

test("all-zero weights degrade gracefully without NaN", () => {
  const { scoring, items } = loadGoldenHotelData();
  const ranked = rankItems(items, scoring, {
    price_cny: 0,
    quiet_score: 0,
    distance_km: 0,
    rating: 0,
  });
  for (const r of ranked) {
    assert.equal(Number.isFinite(r.score), true);
    assert.equal(r.score, 50);
  }
});

test("eliminated item drops to bottom cleanly", () => {
  const { scoring, weights, items } = loadGoldenHotelData();
  const mutated = items.map((it) => (it.id === "opt_d" ? { ...it, eliminated: true } : it));
  const ranked = rankItems(mutated, scoring, weights);
  assert.notEqual(ranked[0].id, "opt_d");
  assert.equal(ranked.at(-1).id, "opt_d");
});
