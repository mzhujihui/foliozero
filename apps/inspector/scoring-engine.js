// AUTO-SYNCED from scripts/checks/scoring-engine.mjs by apps/inspector/build.mjs.
// Do not hand-edit; run `pnpm run build:inspector` to re-sync.

/**
 * RollMorph Deterministic On-Device Scoring Reference Engine
 * Mirrors spec/scoring-expression.schema.json for zero-latency 60fps local ranking.
 */

export function passesHardFilters(item, hardFilters = []) {
  const attrs = item?.attributes ?? {};
  for (const f of hardFilters) {
    const val = attrs[f.key];
    if (val === undefined || val === null) return false;
    if (f.op === "lte" && !(Number(val) <= Number(f.value))) return false;
    if (f.op === "gte" && !(Number(val) >= Number(f.value))) return false;
    if (f.op === "eq" && val !== f.value) return false;
  }
  return true;
}

export function rankItems(items, scoring, weightsOverride = null) {
  if (!scoring || scoring.formula !== "weighted_sum" || !Array.isArray(scoring.dimensions)) {
    throw new Error("Invalid scoring expression: expected weighted_sum with dimensions");
  }

  const activeItems = items.filter((it) => !it.eliminated && passesHardFilters(it, scoring.hardFilters));
  const ranges = new Map();

  for (const dim of scoring.dimensions) {
    const vals = activeItems
      .map((it) => it.attributes?.[dim.key])
      .filter((v) => typeof v === "number" && Number.isFinite(v));
    const min = vals.length ? Math.min(...vals) : 0;
    const max = vals.length ? Math.max(...vals) : 0;
    ranges.set(dim.key, { min, max });
  }

  let totalWeight = 0;
  const effectiveWeights = new Map();
  for (const dim of scoring.dimensions) {
    const raw = weightsOverride && Object.prototype.hasOwnProperty.call(weightsOverride, dim.key)
      ? Number(weightsOverride[dim.key])
      : Number(dim.defaultWeight);
    const clamped = Number.isFinite(raw) ? Math.max(0, Math.min(1, raw)) : 0;
    effectiveWeights.set(dim.key, clamped);
    totalWeight += clamped;
  }

  const scored = items.map((item) => {
    if (item.eliminated || !passesHardFilters(item, scoring.hardFilters)) {
      return { id: item.id, label: item.label, eliminated: Boolean(item.eliminated), filteredOut: !passesHardFilters(item, scoring.hardFilters), score: -1 };
    }

    if (totalWeight <= 0) {
      return { id: item.id, label: item.label, eliminated: false, filteredOut: false, score: 50 };
    }

    let acc = 0;
    for (const dim of scoring.dimensions) {
      const w = effectiveWeights.get(dim.key) / totalWeight;
      const val = item.attributes?.[dim.key];
      const { min, max } = ranges.get(dim.key);
      let norm = 0.5;
      if (typeof val === "number" && Number.isFinite(val)) {
        if (max === min) {
          norm = 1;
        } else {
          const ratio = (val - min) / (max - min);
          norm = dim.direction === "lower_is_better" ? 1 - ratio : ratio;
        }
      }
      acc += w * norm;
    }

    return {
      id: item.id,
      label: item.label,
      eliminated: false,
      filteredOut: false,
      score: Math.round(acc * 1000) / 10,
    };
  });

  return scored.sort((a, b) => {
    if (a.score !== b.score) return b.score - a.score;
    return String(a.id).localeCompare(String(b.id));
  });
}
