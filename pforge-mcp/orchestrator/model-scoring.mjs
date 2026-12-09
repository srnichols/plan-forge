/**
 * Plan Forge — Phase-53 (ORCHESTRATOR-SPLIT) S8: model-scoring sub-module
 *
 * Groups all model-recommendation and slice-complexity helpers in one place
 * so that cost-service.mjs can import them without going through the full
 * orchestrator.mjs surface and creating a circular dependency.
 *
 * Re-exports from peer sub-modules (no import from orchestrator.mjs):
 *   scoreSliceComplexity  ← orchestrator/review-watcher.mjs
 *   loadModelPerformance  ← orchestrator/forge-io.mjs
 *   aggregateModelStats   ← orchestrator/forge-io.mjs
 *   isApiOnlyModel        ← orchestrator/worker-spawn.mjs
 *   assessQuorumViability ← orchestrator/worker-spawn.mjs
 *   QUORUM_PRESETS        ← orchestrator/constants.mjs
 *
 * Owns:
 *   inferSliceType        (moved from orchestrator.mjs Phase-53 S8)
 *   recommendModel        (moved from orchestrator.mjs Phase-53 S8)
 */

import { loadModelPerformance, aggregateModelStats } from "./forge-io.mjs";
import { taskHeadline } from "./plan-parser.mjs";
import { isApiOnlyModel, assessQuorumViability } from "./worker-spawn.mjs";
import { isRecommendableModel } from "../copilot-models.mjs";

export { scoreSliceComplexity } from "./review-watcher.mjs";
export { loadModelPerformance, aggregateModelStats } from "./forge-io.mjs";
export { isApiOnlyModel, assessQuorumViability } from "./worker-spawn.mjs";
export { QUORUM_PRESETS } from "./constants.mjs";
export { explainRouting } from "./auto-tier.mjs";

/** Fewest slices of history before a model can be recommended. */
const MIN_SAMPLE = 3;
/** A recommended model must have passed more than this share of its slices. */
const MIN_SUCCESS_RATE = 0.8;
/** History needed before the escalation chain is tuned from it. */
const MIN_ESCALATION_HISTORY = 5;
/** Tuned models placed after "auto" in the escalation chain. */
const ESCALATION_TUNED_MODELS = 3;
/** Escalation score: points per unit of success rate, and penalty per USD of average cost. */
const ESCALATION_SUCCESS_WEIGHT = 100;
const ESCALATION_COST_PENALTY = 1000;

/** Models Plan Forge may pick from run history without the user naming them. */
function isAutoPickableModel(model) {
  return !isApiOnlyModel(model) && isRecommendableModel(model);
}

/**
 * Infer the slice type from its title and tasks for model routing purposes.
 * Returns one of: "test" | "review" | "migration" | "execute"
 * @param {object} slice - Parsed slice object
 * @returns {string}
 */
export function inferSliceType(slice) {
  const text = [slice.title || "", ...(slice.tasks || []).map(taskHeadline)].join(" ").toLowerCase();
  if (/\b(test|spec|unit test|integration test|e2e|coverage)\b/.test(text)) return "test";
  if (/\b(review|audit|lint|analyze|analyse|check|inspect)\b/.test(text)) return "review";
  if (/\b(migration|migrate|schema|seed|alter table|create table|drop table|dbcontext|ef core)\b/.test(text)) return "migration";
  return "execute";
}

/**
 * Recommend the best model for a given slice type based on historical performance.
 *
 * Selection criteria:
 *   1. Minimum 3 slices of data (MIN_SAMPLE)
 *   2. Success rate > 80%
 *   3. Not API-only, and in GitHub Copilot's current catalog and not retiring
 *      (run history outlives models; see copilot-models.mjs)
 *   4. Cheapest qualifying model wins
 *
 * Records are filtered by sliceType when type info is present in history.
 * Falls back to all records when no type-specific data is available.
 *
 * @param {string} cwd - Project working directory
 * @param {string|null} sliceType - Slice type from inferSliceType(), or null for global stats
 * @returns {{ model: string, success_rate: number, avg_cost_usd: number, total_slices: number } | null}
 */
export function recommendModel(cwd, sliceType = null) {
  try {
    const records = loadModelPerformance(cwd);
    if (records.length === 0) return null;

    // Prefer type-specific records; fall back to all records
    const typed = sliceType ? records.filter((r) => r.sliceType === sliceType) : records;
    const relevant = typed.length >= MIN_SAMPLE ? typed : records;

    const stats = aggregateModelStats(relevant);
    const qualified = Object.entries(stats)
      .filter(([m, s]) => isAutoPickableModel(m) && s.total_slices >= MIN_SAMPLE && s.success_rate > MIN_SUCCESS_RATE)
      .map(([m, s]) => ({
        model: m,
        success_rate: s.success_rate,
        avg_cost_usd: s.avg_cost_usd,
        total_slices: s.total_slices,
      }))
      .sort((a, b) => a.avg_cost_usd - b.avg_cost_usd);

    return qualified.length > 0 ? qualified[0] : null;
  } catch {
    return null;
  }
}

/**
 * Escalation chain tuned from run history, for projects with no
 * escalationChain in .forge.json: "auto" first, then the best current models
 * by success rate with a cost penalty. Only models Plan Forge may pick on its
 * own are ranked, so history rows with no model or a retired model never
 * become a retry's --model.
 *
 * @param {string} cwd - Project working directory
 * @returns {string[]|null} null when history is too thin; callers use the static default.
 */
export function autoTuneEscalationChain(cwd) {
  try {
    const records = loadModelPerformance(cwd);
    if (records.length < MIN_ESCALATION_HISTORY) return null;
    const stats = {};
    for (const { model, status, cost_usd: cost } of records) {
      if (!isAutoPickableModel(model)) continue;
      const s = (stats[model] ??= { passed: 0, total: 0, cost: 0 });
      s.total++;
      if (status === "passed") s.passed++;
      s.cost += cost || 0;
    }
    const ranked = Object.entries(stats)
      .filter(([, s]) => s.total >= MIN_SAMPLE)
      .map(([model, s]) => ({
        model,
        score: (s.passed / s.total) * ESCALATION_SUCCESS_WEIGHT - (s.cost / s.total) * ESCALATION_COST_PENALTY,
      }))
      .sort((a, b) => b.score - a.score);
    return ranked.length >= 2 ? ["auto", ...ranked.slice(0, ESCALATION_TUNED_MODELS).map((r) => r.model)] : null;
  } catch {
    return null;
  }
}
