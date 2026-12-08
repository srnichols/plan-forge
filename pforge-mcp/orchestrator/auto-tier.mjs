/**
 * Plan Forge — SDK auto-routing tier per slice.
 *
 * When a slice runs on "auto" (no model chosen), the Copilot SDK picks the
 * model; its `autoTier` option says what to optimise for. Plan Forge maps the
 * slice's complexity score (1–10, scoreSliceComplexity) onto a tier, so simple
 * slices go to efficient models and complex ones to the most capable.
 *
 * Config: `.forge.json` → `routing.autoTier`:
 *   "complexity" (default) | "efficiency" | "balance" | "intelligence" | "off"
 */

import { existsSync, readFileSync } from "node:fs";
import { resolve } from "node:path";
import { SDK_AUTO_TIERS } from "./sdk-worker.mjs";
import { ROUTING_SOURCES } from "../enums.mjs";

const COMPLEXITY_MODE = "complexity";
const OFF = "off";
const FIXED_TIERS = SDK_AUTO_TIERS.filter((tier) => tier !== "fast");
const EFFICIENCY_MAX_SCORE = 3;
const BALANCE_MAX_SCORE = 6;
const MAX_CONSIDERED_MODELS = 8;
const MAX_ROUTING_BYTES = 1024;
const MAX_ROUTING_MODEL_LENGTH = 40;
const MAX_ROUTING_REASON_LENGTH = 240;
const ROUTING_SECRET_TEXT =
  /(?:authorization|bearer|credential|api[_-]?key|password|secret|token|ghp_|github_pat_|^sk-|^xai-|^oc-)/i;

/**
 * @param {string} cwd
 * @returns {"complexity"|"efficiency"|"balance"|"intelligence"|"off"}
 */
export function loadAutoTierConfig(cwd) {
  try {
    const path = resolve(cwd, ".forge.json");
    if (!existsSync(path)) return COMPLEXITY_MODE;
    const value = JSON.parse(readFileSync(path, "utf8"))?.routing?.autoTier;
    return value === OFF || FIXED_TIERS.includes(value) ? value : COMPLEXITY_MODE;
  } catch {
    return COMPLEXITY_MODE;
  }
}

/**
 * @param {{ complexityScore?: number, config: string }} opts
 * @returns {"efficiency"|"balance"|"intelligence"|null}
 */
export function autoTierForSlice({ complexityScore, config }) {
  if (config === OFF) return null;
  if (config !== COMPLEXITY_MODE) return config;
  if (!Number.isFinite(complexityScore)) return "balance";
  if (complexityScore <= EFFICIENCY_MAX_SCORE) return "efficiency";
  if (complexityScore <= BALANCE_MAX_SCORE) return "balance";
  return "intelligence";
}

function safeRoutingModel(value, fallback = "auto") {
  if (typeof value !== "string") return fallback;
  const trimmed = value.trim();
  if (!trimmed || !/^[A-Za-z0-9][A-Za-z0-9._:/-]*$/.test(trimmed)) return fallback;
  if (ROUTING_SECRET_TEXT.test(trimmed)) return "configured-model";
  return trimmed.slice(0, MAX_ROUTING_MODEL_LENGTH);
}

function modelFromCandidate(candidate) {
  if (typeof candidate === "string") return safeRoutingModel(candidate, "unknown");
  return safeRoutingModel(candidate?.model, "unknown");
}

function modelFromRequested(requested) {
  if (typeof requested === "string") return safeRoutingModel(requested);
  return safeRoutingModel(requested?.model ?? requested?.chosen ?? requested?.name);
}

function hasOwn(object, key) {
  return Boolean(object && Object.prototype.hasOwnProperty.call(object, key));
}

function chosenModel({ requested, overrides }) {
  for (const key of ["finalModel", "chosen", "model"]) {
    if (hasOwn(overrides, key)) {
      return overrides[key] == null ? "auto" : safeRoutingModel(overrides[key]);
    }
  }
  return modelFromRequested(requested);
}

function isRetryEscalation(overrides) {
  const initial = overrides?.initialModel;
  const final = overrides?.finalModel;
  return Boolean(overrides?.escalation) ||
    (Number.isInteger(overrides?.attempt) && overrides.attempt > 0 && initial !== final);
}

function sourceFromModelOrigin(modelSource) {
  const sources = {
    options: "override",
    override: "override",
    frontmatter: "plan-tag",
    plan: "plan-tag",
    "plan-tag": "plan-tag",
  };
  return sources[modelSource] || null;
}

function sourceFromOverrides(overrides) {
  if (ROUTING_SOURCES.includes(overrides?.source)) return overrides.source;
  if (isRetryEscalation(overrides)) return "escalation";
  const origin = sourceFromModelOrigin(overrides?.modelSource);
  if (origin) return origin;
  if (overrides?.planTag || overrides?.planModel) return "plan-tag";
  if (hasOwn(overrides, "model") || hasOwn(overrides, "chosen")) return "override";
  return null;
}

function resolveRoutingSource({ requested, overrides }) {
  const overrideSource = sourceFromOverrides(overrides);
  if (overrideSource) return overrideSource;
  if (ROUTING_SOURCES.includes(requested?.source)) return requested.source;
  const requestedModel = modelFromRequested(requested);
  if (requestedModel === "auto" || overrides?.autoTier) return "autoTier";
  return "default";
}

function historyEntry(history, model) {
  if (history instanceof Map) return history.get(model) || null;
  if (Array.isArray(history)) return history.find((entry) => modelFromCandidate(entry) === model) || null;
  return history?.[model] || null;
}

function availabilityEntry(availability, model) {
  if (availability instanceof Map) return availability.get(model);
  if (Array.isArray(availability)) {
    const entry = availability.find((item) => modelFromCandidate(item) === model);
    if (entry && typeof entry === "object") return entry.available;
    return availability.includes(model);
  }
  return availability?.[model];
}

function candidateAvailability(candidate, availability, model) {
  if (typeof candidate?.available === "boolean") return candidate.available;
  const configured = availabilityEntry(availability, model);
  if (typeof configured === "boolean") return configured;
  if (configured && typeof configured.available === "boolean") return configured.available;
  return null;
}

function finiteNumber(value) {
  return typeof value === "number" && Number.isFinite(value) ? value : null;
}

function candidateScore(candidate, history) {
  return finiteNumber(candidate?.score) ??
    finiteNumber(history?.score) ??
    finiteNumber(history?.success_rate);
}

function candidateSamples(candidate, history) {
  return finiteNumber(candidate?.samples) ??
    finiteNumber(candidate?.total_slices) ??
    finiteNumber(history?.samples) ??
    finiteNumber(history?.total_slices);
}

function rejectionReason(value) {
  const text = typeof value === "string" ? value.toLowerCase() : "";
  if (/unavailable|disabled|retired|missing|no api|credential/.test(text)) return "unavailable";
  if (/sample|history|insufficient/.test(text)) return "insufficient-history";
  if (/success|threshold|reliab/.test(text)) return "below-success-threshold";
  if (/cost|expensive|cheaper/.test(text)) return "higher-cost";
  return "not-selected";
}

function buildConsideredCandidate({ candidate, chosen, history, availability }) {
  const model = modelFromCandidate(candidate);
  const historyForModel = historyEntry(history, model);
  const score = candidateScore(typeof candidate === "object" ? candidate : {}, historyForModel);
  const samples = candidateSamples(typeof candidate === "object" ? candidate : {}, historyForModel);
  const isAvailable = candidateAvailability(
    typeof candidate === "object" ? candidate : {},
    availability,
    model,
  );
  const entry = { model };
  if (score !== null) entry.score = score;
  if (samples !== null) entry.samples = samples;
  if (model !== chosen && isAvailable === false) entry.rejectedBecause = "unavailable";
  else if (model !== chosen && typeof candidate === "object" && candidate.rejectedBecause) {
    entry.rejectedBecause = rejectionReason(candidate.rejectedBecause);
  }
  return entry;
}

function buildConsidered({ candidates, chosen, history, availability }) {
  const candidateEntries = (Array.isArray(candidates) ? candidates : [])
    .map((candidate) => buildConsideredCandidate({ candidate, chosen, history, availability }))
    .filter((entry) => entry.model && entry.model !== "unknown");
  const unique = [];
  for (const entry of candidateEntries) {
    if (!unique.some((existing) => existing.model === entry.model)) unique.push(entry);
  }
  const chosenEntry = unique.find((entry) => entry.model === chosen) || { model: chosen };
  if (!unique.some((entry) => entry.model === chosen)) unique.push(chosenEntry);
  if (unique.length <= MAX_CONSIDERED_MODELS) return unique;
  const bounded = unique.slice(0, MAX_CONSIDERED_MODELS);
  if (!bounded.some((entry) => entry.model === chosen)) {
    bounded[bounded.length - 1] = chosenEntry;
  }
  return bounded;
}

function routingReason({ source, chosen, sliceComplexity, overrides }) {
  switch (source) {
    case "override":
      return `Explicit model override selected '${chosen}'.`;
    case "plan-tag":
      return `Plan frontmatter model selected '${chosen}'.`;
    case "escalation": {
      const initial = safeRoutingModel(overrides?.initialModel, "previous");
      const attempt = finiteNumber(overrides?.attempt) ?? 1;
      return `Retry ${attempt + 1} escalated from '${initial}' to '${chosen}'.`;
    }
    case "autoTier": {
      const tier = safeRoutingModel(overrides?.autoTier, "complexity");
      const score = finiteNumber(sliceComplexity);
      return score === null
        ? `Auto-tier '${tier}' selected the worker model.`
        : `Auto-tier '${tier}' selected the worker model for complexity ${score}.`;
    }
    default:
      return `Default routing selected '${chosen}' from configuration and available history.`;
  }
}

function fitRoutingRecord(record) {
  const bounded = {
    ...record,
    reason: record.reason.slice(0, MAX_ROUTING_REASON_LENGTH),
  };
  while (
    bounded.considered.length > 1 &&
    Buffer.byteLength(JSON.stringify(bounded), "utf8") > MAX_ROUTING_BYTES
  ) {
    bounded.considered.pop();
  }
  return bounded;
}

/**
 * Build a deterministic, bounded explanation for one routing decision.
 *
 * Raw request bodies, rejection messages, credentials, and arbitrary override
 * fields are intentionally not copied into the result.
 */
export function explainRouting({
  sliceComplexity = null,
  requested = null,
  candidates = [],
  history = {},
  availability = {},
  overrides = {},
} = {}) {
  const chosen = chosenModel({ requested, overrides });
  const source = resolveRoutingSource({ requested, overrides });
  const considered = buildConsidered({ candidates, chosen, history, availability });
  return fitRoutingRecord({
    chosen,
    source,
    considered,
    reason: routingReason({ source, chosen, sliceComplexity, overrides }),
  });
}
