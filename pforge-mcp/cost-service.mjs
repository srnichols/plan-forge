// ─── Cost Service ─────────────────────────────────────────────────────
// Phase-27 (v2.60.0): Canonical pricing + estimation module.
// Consolidates MODEL_PRICING, per-slice costing, per-run breakdowns,
// plan cost estimation, and multi-mode quorum estimation.
// Orchestrator and scanners re-export / import from here; this is the
// single source of truth for every $-denominated value in pforge.

import { existsSync, readFileSync, readdirSync } from "node:fs";
import { join, resolve } from "node:path";
import {
  scoreSliceComplexity,
  loadModelPerformance,
  inferSliceType,
  recommendModel,
  assessQuorumViability,
  aggregateModelStats,
  isApiOnlyModel,
  QUORUM_PRESETS,
} from "./orchestrator/model-scoring.mjs";
import { COST_SOURCES } from "./enums.mjs";
import { DEFAULT_ESTIMATE_MODEL } from "./orchestrator/constants.mjs";
import { quotaCacheGet, compareSliceEstimate } from "./foundry-quota.mjs";

const VALID_COST_SOURCE_LABELS = new Set(COST_SOURCES);
const COPILOT_PRICING_PATH = new URL("./copilot-pricing.json", import.meta.url);
const TOKENS_PER_MILLION = 1_000_000;
export const DEFAULT_RUN_SCORECARD_RUNS = 20;
export const MAX_RUN_SCORECARD_RUNS = 100;
const SCORECARD_MAX_ROWS = 10;
const SCORECARD_RATE_PRECISION = 1_000_000;
const MODEL_VERSION_SUFFIX = /-\d{4}-\d{2}-\d{2}$/;
const DEFAULT_AZURE_ROUTER_PRICING = Object.freeze({
  inputFeePerMTokens: null,
  asOf: "2026-12-07",
});
/** Share of estimated gh-copilot input assumed to be cache reads (history totals include them). */
export const COPILOT_ESTIMATE_CACHE_READ_SHARE = 0.30;

function warnOnUnknownCostSourceLabel(source, context) {
  if (typeof source !== "string" || source.length === 0) return;
  if (!VALID_COST_SOURCE_LABELS.has(source)) {
    console.warn(`[cost-service] Unknown cost source '${source}' at ${context}; expected one of ${COST_SOURCES.join(", ")}. Keeping record for backward compatibility.`);
  }
}

function loadCopilotPricingSnapshot() {
  try {
    const parsed = JSON.parse(readFileSync(COPILOT_PRICING_PATH, "utf8"));
    return parsed && typeof parsed === "object" && parsed.models && typeof parsed.models === "object"
      ? parsed
      : { models: {} };
  } catch {
    return { models: {} };
  }
}

export const COPILOT_PRICING = Object.freeze(loadCopilotPricingSnapshot());

// ─── Foundry Quota Preflight Helper ──────────────────────────────────
// When PFORGE_FOUNDRY_QUOTA_PREFLIGHT=1 and provider is microsoft-foundry,
// attach a compareSliceEstimate result to estimation return shapes.
// Uses cache-only lookup (synchronous) — the orchestrator pre-fetches at
// slice-start via getDeploymentQuota (Slice 3). Returns null when the env
// var is unset, provider is not foundry, or env vars are missing.
function _computeFoundryQuota({ estimatedTokensIn, estimatedTokensOut, provider, env = process.env, cwd = null }) {
  if (env.PFORGE_FOUNDRY_QUOTA_PREFLIGHT !== "1") return null;
  if (provider !== "microsoft-foundry") return null;

  const subscriptionId = env.AZURE_SUBSCRIPTION_ID;
  const resourceGroup  = env.AZURE_RESOURCE_GROUP;
  const accountName    = env.AZURE_OPENAI_ACCOUNT_NAME || env.AZURE_OPENAI_RESOURCE_NAME || "";
  const deploymentName = env.AZURE_OPENAI_DEPLOYMENT || "default";

  if (!subscriptionId || !resourceGroup) {
    return compareSliceEstimate(
      { ok: false, reason: "missing AZURE_SUBSCRIPTION_ID or AZURE_RESOURCE_GROUP" },
      { tokens_in: estimatedTokensIn, tokens_out: estimatedTokensOut }
    );
  }

  const cacheKey = `${subscriptionId}/${resourceGroup}/${accountName}/${deploymentName}`;
  const cachedQuota = quotaCacheGet(cacheKey);

  return compareSliceEstimate(
    cachedQuota ?? { ok: false, reason: "quota not prefetched; orchestrator will fetch at slice-start" },
    { tokens_in: estimatedTokensIn, tokens_out: estimatedTokensOut }
  );
}

// ─── Pricing Table ────────────────────────────────────────────────────
/**
 * Per-token costs in USD.
 *
 * Entry shape:
 *   {
 *     input: number,
 *     output: number,
 *     cache_read_multiplier?: number,
 *     cache_write_5m_multiplier?: number,
 *     cache_write_1h_multiplier?: number,
 *     flex_input_multiplier?: number,
 *     flex_output_multiplier?: number,
 *     priority_input_multiplier?: number,
 *     priority_output_multiplier?: number,
 *     _retiredAfter?: string,
 *     _source?: string,
 *   }
 *
 * Rates are stored per 1 token. getPricing() spreads default multiplier values
 * so callers never receive an undefined multiplier.
 *
 * IMPORTANT — Vendor convention asymmetry:
 *   - Anthropic input_tokens EXCLUDES cache_read_input_tokens + cache_creation_*
 *     (bill all three independently per priceSlice() math).
 *   - OpenAI / xAI prompt_tokens INCLUDES cached_tokens
 *     (subtract cached_tokens before billing the uncached portion).
 * See Phase-COST-TOKEN-COVERAGE-PLAN.md Forbidden Actions #4 and #5.
 *
 * _retiredAfter marks xAI's May 15, 2026 model retirements and is informational
 * only; entries are retained for historical cost-history.json compatibility.
 */
export const MODEL_PRICING = {
  // ─── Anthropic Claude ──────────────────────────────────────────────
  // Cache: read 0.10×, 5m write 1.25×, 1h write 2.0× (uniform across all tiers).
  // Opus 4.5 through Opus 5 bill at $5/$25; Opus 5.5 drops to $4/$20 with a
  // 0.05× cache read, and Fable 5.1 reads cache at 0.025×. Fable is the tier
  // above Opus at $10/$50. Claude 4.6+ has no long-context premium.
  // Source: https://platform.claude.com/docs/en/docs/about-claude/models/overview
  "claude-fable-5.1":       { input: 10 / 1_000_000,   output: 50 / 1_000_000,
    cache_read_multiplier: 0.025, cache_write_5m_multiplier: 1.25, cache_write_1h_multiplier: 2.0,
    _source: "https://platform.claude.com/docs/en/about-claude/pricing — API ID claude-fable-5-1, 1M ctx (2026-09-30)" },
  "claude-opus-5.5":        { input: 4 / 1_000_000,    output: 20 / 1_000_000,
    cache_read_multiplier: 0.05, cache_write_5m_multiplier: 1.25, cache_write_1h_multiplier: 2.0,
    _source: "https://platform.claude.com/docs/en/about-claude/pricing — API ID claude-opus-5-5, 1M ctx (2026-09-30)" },
  "claude-sonnet-5.5":      { input: 2 / 1_000_000,    output: 10 / 1_000_000,
    cache_read_multiplier: 0.10, cache_write_5m_multiplier: 1.25, cache_write_1h_multiplier: 2.0,
    _source: "https://platform.claude.com/docs/en/about-claude/pricing — API ID claude-sonnet-5-5, 1M ctx (2026-09-30)" },
  "claude-fable-5":         { input: 10 / 1_000_000,   output: 50 / 1_000_000,
    cache_read_multiplier: 0.10, cache_write_5m_multiplier: 1.25, cache_write_1h_multiplier: 2.0,
    _source: "https://platform.claude.com/docs/en/docs/about-claude/models/overview — 1M ctx (2026-08-10)" },
  "claude-opus-5":          { input: 5 / 1_000_000,    output: 25 / 1_000_000,
    cache_read_multiplier: 0.10, cache_write_5m_multiplier: 1.25, cache_write_1h_multiplier: 2.0,
    _source: "https://platform.claude.com/docs/en/docs/about-claude/models/overview — 1M ctx (2026-08-10)" },
  "claude-opus-4.8":        { input: 5 / 1_000_000,    output: 25 / 1_000_000,
    cache_read_multiplier: 0.10, cache_write_5m_multiplier: 1.25, cache_write_1h_multiplier: 2.0,
    _source: "https://platform.claude.com/docs/en/docs/about-claude/models/overview (2026-08-10)" },
  "claude-opus-4.7":        { input: 5 / 1_000_000,    output: 25 / 1_000_000,
    cache_read_multiplier: 0.10, cache_write_5m_multiplier: 1.25, cache_write_1h_multiplier: 2.0,
    _source: "https://www.anthropic.com/pricing (2026-05-06)" },
  "claude-opus-4.7-1m-internal": { input: 5 / 1_000_000, output: 25 / 1_000_000,
    cache_read_multiplier: 0.10, cache_write_5m_multiplier: 1.25, cache_write_1h_multiplier: 2.0,
    _source: "https://www.anthropic.com/pricing (2026-05-06)" },
  "claude-opus-4.7-high":   { input: 5 / 1_000_000,    output: 25 / 1_000_000,
    cache_read_multiplier: 0.10, cache_write_5m_multiplier: 1.25, cache_write_1h_multiplier: 2.0,
    _source: "https://www.anthropic.com/pricing (2026-05-06)" },
  "claude-opus-4.7-xhigh":  { input: 5 / 1_000_000,    output: 25 / 1_000_000,
    cache_read_multiplier: 0.10, cache_write_5m_multiplier: 1.25, cache_write_1h_multiplier: 2.0,
    _source: "https://www.anthropic.com/pricing (2026-05-06)" },
  "claude-opus-4.6":        { input: 5 / 1_000_000,    output: 25 / 1_000_000,
    cache_read_multiplier: 0.10, cache_write_5m_multiplier: 1.25, cache_write_1h_multiplier: 2.0,
    _source: "https://platform.claude.com/docs/en/docs/build-with-claude/prompt-caching (2026-05-06)" },
  "claude-opus-4.6-fast":   { input: 5 / 1_000_000,    output: 25 / 1_000_000,
    cache_read_multiplier: 0.10, cache_write_5m_multiplier: 1.25, cache_write_1h_multiplier: 2.0,
    _source: "https://platform.claude.com/docs/en/docs/build-with-claude/prompt-caching (2026-05-06)" },
  "claude-opus-4.5":        { input: 5 / 1_000_000,    output: 25 / 1_000_000,
    cache_read_multiplier: 0.10, cache_write_5m_multiplier: 1.25, cache_write_1h_multiplier: 2.0,
    _source: "https://platform.claude.com/docs/en/docs/build-with-claude/prompt-caching (2026-05-06)" },
  "claude-sonnet-5":        { input: 2 / 1_000_000,    output: 10 / 1_000_000,
    cache_read_multiplier: 0.10, cache_write_5m_multiplier: 1.25, cache_write_1h_multiplier: 2.0,
    _source: "https://platform.claude.com/docs/en/about-claude/pricing — launch price made permanent; the planned $3/$15 increase was cancelled (2026-09-30)" },
  "claude-sonnet-4.6":      { input: 3 / 1_000_000,    output: 15 / 1_000_000,
    cache_read_multiplier: 0.10, cache_write_5m_multiplier: 1.25, cache_write_1h_multiplier: 2.0,
    _source: "https://platform.claude.com/docs/en/docs/build-with-claude/prompt-caching (2026-05-06)" },
  "claude-sonnet-4.5":      { input: 3 / 1_000_000,    output: 15 / 1_000_000,
    cache_read_multiplier: 0.10, cache_write_5m_multiplier: 1.25, cache_write_1h_multiplier: 2.0,
    _source: "https://platform.claude.com/docs/en/docs/build-with-claude/prompt-caching (2026-05-06)" },
  "claude-sonnet-4":        { input: 3 / 1_000_000,    output: 15 / 1_000_000,
    cache_read_multiplier: 0.10, cache_write_5m_multiplier: 1.25, cache_write_1h_multiplier: 2.0,
    _source: "https://platform.claude.com/docs/en/docs/build-with-claude/prompt-caching (2026-05-06)" },
  "claude-haiku-4.5":       { input: 1 / 1_000_000,    output: 5 / 1_000_000,
    cache_read_multiplier: 0.10, cache_write_5m_multiplier: 1.25, cache_write_1h_multiplier: 2.0,
    _source: "https://platform.claude.com/docs/en/docs/build-with-claude/prompt-caching (2026-05-06)" },

  // ─── OpenAI GPT (6.x and 5.x families) ─────────────────────────────
  // GPT-6 bills cache writes at 1.25× input (not modelled, as for GPT-5.6) and
  // bills a whole request at 2× input / 1.5× output above 272k prompt tokens.
  // Cache: 0.10× read for GPT-5.x. Writes are free through gpt-5.5; GPT-5.6
  //   bills cache writes at 1.25× input, which priceSlice() does NOT model —
  //   its cache-write math lives in the Anthropic branch only.
  // Flex: 0.5× input AND 0.5× output (symmetric).
  // Priority (renamed "Fast mode" 2026-07-30): 2.0× input / 1.5× output on
  //   gpt-5.4 + gpt-5.5; 2.0× on both for GPT-5.6.
  // Long context: GPT-5.6 bills a higher rate above 272k prompt tokens; entries
  //   carry the ≤272k rate and record the long-context rate in _source.
  // Source: https://developers.openai.com/api/docs/pricing
  "gpt-6-astra":            { input: 10 / 1_000_000,   output: 50 / 1_000_000,
    cache_read_multiplier: 0.10,
    flex_input_multiplier: 0.5, flex_output_multiplier: 0.5,
    priority_input_multiplier: 2.0, priority_output_multiplier: 2.0,
    _source: "https://developers.openai.com/api/docs/pricing — ≤272k prompt; >272k bills $20/$75 (2026-09-30)" },
  "gpt-6.1-sol":            { input: 2 / 1_000_000,    output: 10 / 1_000_000,
    cache_read_multiplier: 0.05,
    flex_input_multiplier: 0.5, flex_output_multiplier: 0.5,
    priority_input_multiplier: 2.0, priority_output_multiplier: 2.0,
    _source: "https://developers.openai.com/api/docs/pricing — ≤272k prompt; >272k bills $4/$15 (2026-09-30)" },
  "gpt-6-sol":              { input: 2 / 1_000_000,    output: 10 / 1_000_000,
    cache_read_multiplier: 0.10,
    flex_input_multiplier: 0.5, flex_output_multiplier: 0.5,
    priority_input_multiplier: 2.0, priority_output_multiplier: 2.0,
    _source: "https://developers.openai.com/api/docs/pricing — ≤272k prompt; >272k bills $4/$15 (2026-09-30)" },
  "gpt-6-luna":             { input: 0.10 / 1_000_000, output: 0.50 / 1_000_000,
    cache_read_multiplier: 0.10,
    flex_input_multiplier: 0.5, flex_output_multiplier: 0.5,
    priority_input_multiplier: 2.0, priority_output_multiplier: 2.0,
    _source: "https://developers.openai.com/api/docs/pricing — ≤272k prompt; >272k bills $0.20/$0.75 (2026-09-30)" },
  "gpt-5.6-sol":            { input: 5 / 1_000_000,    output: 30 / 1_000_000,
    cache_read_multiplier: 0.10,
    flex_input_multiplier: 0.5, flex_output_multiplier: 0.5,
    priority_input_multiplier: 2.0, priority_output_multiplier: 2.0,
    _source: "https://developers.openai.com/api/docs/pricing — ≤272k prompt; >272k bills $10/$45 (2026-08-10)" },
  "gpt-5.6-terra":          { input: 2 / 1_000_000,    output: 12 / 1_000_000,
    cache_read_multiplier: 0.10,
    flex_input_multiplier: 0.5, flex_output_multiplier: 0.5,
    priority_input_multiplier: 2.0, priority_output_multiplier: 2.0,
    _source: "https://developers.openai.com/api/docs/pricing — ≤272k prompt; >272k bills $4/$18 (2026-08-10)" },
  "gpt-5.6-luna":           { input: 0.20 / 1_000_000, output: 1.20 / 1_000_000,
    cache_read_multiplier: 0.10,
    flex_input_multiplier: 0.5, flex_output_multiplier: 0.5,
    priority_input_multiplier: 2.0, priority_output_multiplier: 2.0,
    _source: "https://developers.openai.com/api/docs/pricing — ≤272k prompt; >272k bills $0.40/$1.80 (2026-08-10)" },
  "gpt-5.5":                { input: 5 / 1_000_000,    output: 30 / 1_000_000,
    cache_read_multiplier: 0.10,
    flex_input_multiplier: 0.5, flex_output_multiplier: 0.5,
    priority_input_multiplier: 2.0, priority_output_multiplier: 1.5,
    _source: "https://developers.openai.com/api/docs/pricing (2026-05-06)" },
  "gpt-5.4":                { input: 2.5 / 1_000_000,  output: 15 / 1_000_000,
    cache_read_multiplier: 0.10,
    flex_input_multiplier: 0.5, flex_output_multiplier: 0.5,
    priority_input_multiplier: 2.0, priority_output_multiplier: 1.5,
    _source: "https://developers.openai.com/api/docs/pricing (2026-05-06)" },
  "gpt-5.4-mini":           { input: 0.75 / 1_000_000, output: 4.5 / 1_000_000,
    cache_read_multiplier: 0.10,
    _source: "https://developers.openai.com/api/docs/pricing (2026-05-06)" },
  "gpt-5.4-nano":           { input: 0.20 / 1_000_000, output: 1.25 / 1_000_000,
    cache_read_multiplier: 0.10,
    _source: "https://developers.openai.com/api/docs/pricing (2026-05-06)" },
  "gpt-5.3-codex":          { input: 1.75 / 1_000_000, output: 14 / 1_000_000,
    cache_read_multiplier: 0.10,
    _source: "https://developers.openai.com/api/docs/pricing (2026-05-06)" },
  "gpt-5.2-codex":          { input: 1.75 / 1_000_000, output: 14 / 1_000_000,
    cache_read_multiplier: 0.10,
    _source: "https://developers.openai.com/api/docs/pricing (2026-05-06)" },
  "gpt-5.2":                { input: 1.75 / 1_000_000, output: 14 / 1_000_000,
    cache_read_multiplier: 0.10,
    _source: "https://developers.openai.com/api/docs/pricing (2026-05-06)" },
  "gpt-5.1":                { input: 1.25 / 1_000_000, output: 10 / 1_000_000,
    cache_read_multiplier: 0.10,
    aoai_deployment_type_multiplier: { global: 1.0, "data-zone": 1.1, regional: 1.1, provisioned: 1.0 },
    _source: "https://developers.openai.com/api/docs/pricing (2026-05-06)" },
  "gpt-5":                  { input: 1.25 / 1_000_000, output: 10 / 1_000_000,
    cache_read_multiplier: 0.10,
    _source: "https://developers.openai.com/api/docs/pricing (2026-05-06)" },
  "gpt-5-mini":             { input: 0.25 / 1_000_000, output: 2 / 1_000_000,
    cache_read_multiplier: 0.10,
    _source: "https://developers.openai.com/api/docs/pricing (2026-05-06)" },
  "gpt-5-nano":             { input: 0.05 / 1_000_000, output: 0.40 / 1_000_000,
    cache_read_multiplier: 0.10,
    _source: "https://developers.openai.com/api/docs/pricing (2026-05-06)" },

  // ─── OpenAI GPT 4.x family ────────────────────────────────────────
  // Cache: 0.25× read for GPT-4.1/4.1-mini; 0.50× for GPT-4o/4o-mini.
  // aoai_deployment_type_multiplier: AOAI uplift for Data Zone / Regional
  // deployments (1.1×); Global and Provisioned remain 1.0× (no uplift).
  // Source: https://learn.microsoft.com/azure/ai-services/openai/concepts/pricing-versions
  "gpt-4.1":                { input: 2 / 1_000_000,    output: 8 / 1_000_000,
    cache_read_multiplier: 0.25,
    aoai_deployment_type_multiplier: { global: 1.0, "data-zone": 1.1, regional: 1.1, provisioned: 1.0 },
    _source: "https://developers.openai.com/api/docs/pricing (2026-05-06)" },
  "gpt-4.1-mini":           { input: 0.40 / 1_000_000, output: 1.60 / 1_000_000,
    cache_read_multiplier: 0.25,
    aoai_deployment_type_multiplier: { global: 1.0, "data-zone": 1.1, regional: 1.1, provisioned: 1.0 },
    _source: "https://developers.openai.com/api/docs/pricing (2026-05-06)" },
  "gpt-4o":                 { input: 2.5 / 1_000_000,  output: 10 / 1_000_000,
    cache_read_multiplier: 0.50,
    aoai_deployment_type_multiplier: { global: 1.0, "data-zone": 1.1, regional: 1.1, provisioned: 1.0 },
    _source: "https://developers.openai.com/api/docs/pricing (2026-05-06)" },
  "gpt-4o-mini":            { input: 0.15 / 1_000_000, output: 0.60 / 1_000_000,
    cache_read_multiplier: 0.50,
    _source: "https://developers.openai.com/api/docs/pricing (2026-05-06)" },

  // ─── OpenAI o-series (reasoning models) ───────────────────────────
  // Cache: 0.50× read for o1 / o1-mini, 0.25× for o3 / o3-mini, and 0.275× for o4-mini.
  // reasoning_tokens are billed at output rate AND already counted in output_tokens
  // — DO NOT add reasoning_tokens separately to billable output (Forbidden Action #3).
  "o1":                     { input: 15 / 1_000_000,   output: 60 / 1_000_000,
    cache_read_multiplier: 0.50,
    _source: "https://developers.openai.com/api/docs/pricing (2026-05-06)" },
  "o1-mini":                { input: 1.10 / 1_000_000, output: 4.40 / 1_000_000,
    cache_read_multiplier: 0.50,
    _source: "https://developers.openai.com/api/docs/pricing (2026-05-06)" },
  "o3":                     { input: 2 / 1_000_000,    output: 8 / 1_000_000,
    cache_read_multiplier: 0.25,
    _source: "https://developers.openai.com/api/docs/pricing (2026-05-06)" },
  "o3-mini":                { input: 1.10 / 1_000_000, output: 4.40 / 1_000_000,
    cache_read_multiplier: 0.50,
    aoai_deployment_type_multiplier: { global: 1.0, "data-zone": 1.1, regional: 1.1, provisioned: 1.0 },
    _source: "https://developers.openai.com/api/docs/pricing — cached input $0.55 (2026-08-10)" },
  "o4-mini":                { input: 1.10 / 1_000_000, output: 4.40 / 1_000_000,
    cache_read_multiplier: 0.25,
    _source: "https://developers.openai.com/api/docs/pricing — cached input $0.275 (2026-08-10)" },

  // ─── Google Gemini ────────────────────────────────────────────────
  // Cache: read 0.10× across Gemini 3.x (context-caching price ÷ input price).
  // Pro tiers bill a higher rate above 200k prompt tokens; entries carry the
  // ≤200k rate and record the long-context rate in _source.
  // Source: https://ai.google.dev/gemini-api/docs/pricing
  "gemini-3.8-flash":       { input: 0.75 / 1_000_000, output: 3.75 / 1_000_000,
    cache_read_multiplier: 0.10,
    _source: "https://ai.google.dev/gemini-api/docs/pricing — promotional rate through 2026-12-31, then $1.50/$7.50 (2026-09-30)" },
  "gemini-3.7-flash":       { input: 0.75 / 1_000_000, output: 3.75 / 1_000_000,
    cache_read_multiplier: 0.10,
    _source: "https://ai.google.dev/gemini-api/docs/pricing — promotional rate through 2026-12-31, then $1.50/$7.50 (2026-09-30)" },
  "gemini-3.6-flash":       { input: 1.50 / 1_000_000, output: 7.50 / 1_000_000,
    cache_read_multiplier: 0.10,
    _source: "https://ai.google.dev/gemini-api/docs/pricing (2026-08-10)" },
  "gemini-3.5-flash":       { input: 1.50 / 1_000_000, output: 9.00 / 1_000_000,
    cache_read_multiplier: 0.10,
    _source: "https://ai.google.dev/gemini-api/docs/pricing (2026-08-10)" },
  "gemini-3.5-flash-lite":  { input: 0.30 / 1_000_000, output: 2.50 / 1_000_000,
    cache_read_multiplier: 0.10,
    _source: "https://ai.google.dev/gemini-api/docs/pricing (2026-08-10)" },
  "gemini-3.1-pro-preview": { input: 2.00 / 1_000_000, output: 12.00 / 1_000_000,
    cache_read_multiplier: 0.10,
    _source: "https://ai.google.dev/gemini-api/docs/pricing — ≤200k prompt; >200k bills $4/$18 (2026-08-10)" },
  "gemini-3-pro-preview":   { input: 1.25 / 1_000_000, output: 5 / 1_000_000,
    _source: "https://ai.google.dev/gemini-api/docs/pricing (2026-05-06)" },

  // ─── Microsoft MAI ────────────────────────────────────────────────
  // Copilot-only (no public vendor API); rate is the Copilot AI-credit price.
  "mai-code-1.1-flash":     { input: 0.20 / 1_000_000, output: 1.20 / 1_000_000,
    cache_read_multiplier: 0.10,
    _source: "https://docs.github.com/en/copilot/reference/copilot-billing/models-and-pricing (2026-09-30)" },

  // ─── Moonshot Kimi ────────────────────────────────────────────────
  // Vendor publishes cache-hit and cache-miss input rates directly; input is
  // the cache-miss rate and cache_read_multiplier is cache-hit ÷ cache-miss.
  // Source: https://platform.kimi.ai/docs/pricing
  "kimi-k3":                { input: 3.00 / 1_000_000, output: 15.00 / 1_000_000,
    cache_read_multiplier: 0.10,
    _source: "https://platform.kimi.ai/docs/pricing/chat-k3 — 1M ctx (2026-08-10)" },
  "kimi-k2.7-code":         { input: 0.95 / 1_000_000, output: 4.00 / 1_000_000,
    cache_read_multiplier: 0.20,
    _source: "https://platform.kimi.ai/docs/pricing/chat-k27-code — 256k ctx (2026-08-10)" },
  "kimi-k2.7-code-highspeed": { input: 1.90 / 1_000_000, output: 8.00 / 1_000_000,
    cache_read_multiplier: 0.20,
    _source: "https://platform.kimi.ai/docs/pricing/chat-k27-code — 256k ctx, ~180 tok/s (2026-08-10)" },

  // ─── xAI Grok ─────────────────────────────────────────────────────
  // Cache: ~0.25× approximation. Authoritative cost comes from response
  // usage.cost_in_usd_ticks (1 tick = 1e-10 USD); priceSlice() uses ticks
  // when present and falls back to multiplier math otherwise.
  // Source: https://docs.x.ai/developers/models, https://docs.x.ai/developers/cost-tracking
  // _retiredAfter: marks xAI May 15, 2026 retirements (kept for historical compat).
  "grok-4.7":                          { input: 2.00 / 1_000_000, output: 6.00 / 1_000_000,
    cache_read_multiplier: 0.25,
    _source: "https://docs.x.ai/developers/models/grok-4.7 — 500k ctx; prompts ≥200k bill $4/$12 (2026-09-30)" },
  "grok-4.6":                          { input: 2.00 / 1_000_000, output: 6.00 / 1_000_000,
    cache_read_multiplier: 0.25,
    _source: "https://docs.x.ai/developers/models/grok-4.6 — 500k ctx; prompts ≥200k bill $4/$12 (2026-09-30)" },
  "grok-4.5":                          { input: 2.00 / 1_000_000, output: 6.00 / 1_000_000,
    cache_read_multiplier: 0.25,
    _source: "https://docs.x.ai/docs/models Chat API — 500k ctx (2026-07-14)" },
  "grok-build-0.1":                    { input: 1.00 / 1_000_000, output: 2.00 / 1_000_000,
    cache_read_multiplier: 0.25,
    _source: "https://docs.x.ai/docs/models Code API — 256k ctx, agentic coding (2026-07-14)" },
  "grok-4.3":                          { input: 1.25 / 1_000_000, output: 2.50 / 1_000_000,
    cache_read_multiplier: 0.25,
    _source: "https://docs.x.ai/developers/models (2026-05-06)" },
  "grok-4.20":                         { input: 1.25 / 1_000_000, output: 2.50 / 1_000_000,
    cache_read_multiplier: 0.25,
    _source: "https://docs.x.ai/developers/models (2026-05-06)" },
  "grok-4.20-0309-reasoning":          { input: 1.25 / 1_000_000, output: 2.50 / 1_000_000,
    cache_read_multiplier: 0.25,
    _source: "https://docs.x.ai/developers/models (2026-05-06)" },
  "grok-4.20-0309-non-reasoning":      { input: 1.25 / 1_000_000, output: 2.50 / 1_000_000,
    cache_read_multiplier: 0.25,
    _source: "https://docs.x.ai/developers/models (2026-05-06)" },
  "grok-4.20-multi-agent-0309":        { input: 1.25 / 1_000_000, output: 2.50 / 1_000_000,
    cache_read_multiplier: 0.25,
    _source: "https://docs.x.ai/developers/advanced-api-usage/prompt-caching (2026-05-06)" },
  "grok-4-fast-reasoning":             { input: 0.20 / 1_000_000, output: 0.50 / 1_000_000,
    cache_read_multiplier: 0.25, _retiredAfter: "2026-05-15",
    _source: "https://docs.x.ai/developers/migration/may-15-retirement (2026-05-06)" },
  "grok-4-fast-non-reasoning":         { input: 0.20 / 1_000_000, output: 0.50 / 1_000_000,
    cache_read_multiplier: 0.25, _retiredAfter: "2026-05-15",
    _source: "https://docs.x.ai/developers/migration/may-15-retirement (2026-05-06)" },
  "grok-code-fast-1":                  { input: 0.20 / 1_000_000, output: 1.50 / 1_000_000,
    cache_read_multiplier: 0.25, _retiredAfter: "2026-05-15",
    _source: "https://docs.x.ai/developers/migration/may-15-retirement (2026-05-06)" },
  "grok-4-1-fast-reasoning":           { input: 0.20 / 1_000_000, output: 0.50 / 1_000_000,
    cache_read_multiplier: 0.25, _retiredAfter: "2026-05-15",
    _source: "https://docs.x.ai/developers/migration/may-15-retirement (2026-05-06)" },
  "grok-4-1-fast-non-reasoning":       { input: 0.20 / 1_000_000, output: 0.50 / 1_000_000,
    cache_read_multiplier: 0.25, _retiredAfter: "2026-05-15",
    _source: "https://docs.x.ai/developers/migration/may-15-retirement (2026-05-06)" },
  "grok-4":                            { input: 1.25 / 1_000_000, output: 2.50 / 1_000_000,
    cache_read_multiplier: 0.25,
    _source: "https://docs.x.ai/developers/models (2026-05-06)" },
  "grok-4-0709":                       { input: 1.25 / 1_000_000, output: 2.50 / 1_000_000,
    cache_read_multiplier: 0.25, _retiredAfter: "2026-05-15",
    _source: "https://docs.x.ai/developers/migration/may-15-retirement (2026-05-06)" },
  "grok-3":                            { input: 3 / 1_000_000,    output: 15 / 1_000_000,
    cache_read_multiplier: 0.25, _retiredAfter: "2026-05-15",
    _source: "https://docs.x.ai/developers/migration/may-15-retirement (2026-05-06)" },
  "grok-3-mini":                       { input: 0.30 / 1_000_000, output: 0.50 / 1_000_000,
    cache_read_multiplier: 0.25,
    _source: "https://docs.x.ai/developers/advanced-api-usage/prompt-caching (2026-05-06)" },

  // ─── Fallback ─────────────────────────────────────────────────────
  // Conservative default: kept at $3/$15 (Sonnet-class) so unknown models
  // don't dramatically under-estimate cost. No cache multipliers applied
  // (defaults to 1.0 — no benefit assumed for unrecognised models).
  default:                  { input: 3 / 1_000_000,    output: 15 / 1_000_000,
    _source: "https://www.anthropic.com/pricing (2026-05-06)" },
};

/**
 * Default multiplier values applied to every pricing entry that doesn't override them.
 * Phase-COST-TOKEN-COVERAGE Slice 1: enables additive vendor-aware math in priceSlice()
 * without breaking entries that only carry { input, output }. Anthropic-only fields
 * (cache_write_5m_multiplier, cache_write_1h_multiplier) and OpenAI-only fields
 * (flex_*, priority_*) all default to 1.0 so unknown/legacy entries cost as before.
 */
const PRICING_MULTIPLIER_DEFAULTS = Object.freeze({
  cache_read_multiplier: 1.0,
  cache_write_5m_multiplier: 1.0,
  cache_write_1h_multiplier: 1.0,
  flex_input_multiplier: 1.0,
  flex_output_multiplier: 1.0,
  priority_input_multiplier: 1.0,
  priority_output_multiplier: 1.0,
});

/**
 * Look up per-token pricing for a model. Unknown models fall through to the
 * default rate so callers never hit an undefined.
 *
 * Returns the full pricing object with all multiplier defaults applied (1.0 for any
 * cache_read / cache_write / flex / priority multiplier the entry doesn't override).
 * Callers can rely on every multiplier field being a number — no need to handle
 * missing keys downstream.
 *
 * @param {string} model
 * @returns {{
 *   input: number, output: number,
 *   cache_read_multiplier: number,
 *   cache_write_5m_multiplier: number, cache_write_1h_multiplier: number,
 *   flex_input_multiplier: number, flex_output_multiplier: number,
 *   priority_input_multiplier: number, priority_output_multiplier: number,
 *   _retiredAfter?: string, _source?: string,
 * }}
 */
export function getPricing(model) {
  const entry = MODEL_PRICING[model] || MODEL_PRICING.default;
  return { ...PRICING_MULTIPLIER_DEFAULTS, ...entry };
}

function getCopilotSnapshotPricing(model) {
  const entry = COPILOT_PRICING.models?.[model];
  if (!entry) return null;
  return {
    input: entry.input,
    output: entry.output,
    cacheRead: entry.cacheRead ?? entry.input,
    cacheWrite: entry.cacheWrite ?? entry.input,
    contextMax: entry.contextMax ?? null,
    longContext: entry.longContext || null,
    source: "copilot-pricing.json",
  };
}

function getFallbackCopilotPricing(model) {
  const pricing = getPricing(model);
  return {
    input: pricing.input,
    output: pricing.output,
    cacheRead: pricing.input * pricing.cache_read_multiplier,
    cacheWrite: pricing.input * pricing.cache_write_5m_multiplier,
    contextMax: null,
    longContext: null,
    source: "MODEL_PRICING",
  };
}

export function getCopilotPricing(model) {
  return getCopilotSnapshotPricing(model) || getFallbackCopilotPricing(model);
}

function resolveTokenPricingForProvider(model, provider) {
  if (provider === "gh-copilot") {
    return getCopilotPricing(model);
  }
  const pricing = getPricing(model);
  return {
    input: pricing.input,
    output: pricing.output,
    cacheRead: pricing.input * pricing.cache_read_multiplier,
    cacheWrite: pricing.input * pricing.cache_write_5m_multiplier,
    contextMax: null,
    longContext: null,
    source: "MODEL_PRICING",
  };
}

// ─── Provider Awareness ───────────────────────────────────────────────
// Flat subscription CLI providers bill by request/session, not per token.
// gh-copilot is intentionally excluded: Copilot now bills AI credits per token.
export const SUBSCRIPTION_PROVIDERS = new Set(["claude-cli", "codex-cli", "grok-cli"]);

// ─── Microsoft Foundry: deployment-name → model-key resolution ────────
// Reads `.forge/foundry-deployments.json` (operator-editable) once per cwd;
// falls back to the raw deployment name when the map is absent or the
// deployment is not listed.  Shape: `{ "my-deployment": "gpt-5.4-mini" }`.
let _foundryDeploymentMap = null;
let _foundryMapCwd = null;

function loadFoundryDeployments() {
  const cwd = process.cwd();
  if (_foundryDeploymentMap !== null && _foundryMapCwd === cwd) {
    return _foundryDeploymentMap;
  }
  const mapPath = resolve(cwd, ".forge", "foundry-deployments.json");
  try {
    _foundryDeploymentMap = existsSync(mapPath)
      ? JSON.parse(readFileSync(mapPath, "utf-8"))
      : {};
  } catch {
    _foundryDeploymentMap = {};
  }
  _foundryMapCwd = cwd;
  return _foundryDeploymentMap;
}

/**
 * Resolve a Microsoft Foundry deployment name to a canonical MODEL_PRICING key.
 * Reads `.forge/foundry-deployments.json`; falls back to the deployment name itself.
 * @param {string} deployment
 * @returns {string}
 */
function resolveFoundryModel(deployment) {
  const map = loadFoundryDeployments();
  return (deployment && map[deployment]) || deployment || "unknown";
}

function resolveFoundryPricingModel(model) {
  const mapped = resolveFoundryModel(model);
  if (MODEL_PRICING[mapped]) return mapped;
  const withoutVersion = mapped.replace(MODEL_VERSION_SUFFIX, "");
  return MODEL_PRICING[withoutVersion] ? withoutVersion : mapped;
}

function loadAzureRouterPricing() {
  try {
    const configPath = resolve(process.cwd(), ".forge.json");
    const config = existsSync(configPath)
      ? JSON.parse(readFileSync(configPath, "utf8"))
      : {};
    const configured = config?.pricing?.azureRouter;
    const configuredFee = configured?.inputFeePerMTokens;
    return {
      inputFeePerMTokens:
        typeof configuredFee === "number" &&
        Number.isFinite(configuredFee) &&
        configuredFee >= 0
          ? configuredFee
          : DEFAULT_AZURE_ROUTER_PRICING.inputFeePerMTokens,
      asOf:
        typeof configured?.asOf === "string" && configured.asOf
          ? configured.asOf
          : DEFAULT_AZURE_ROUTER_PRICING.asOf,
    };
  } catch {
    return { ...DEFAULT_AZURE_ROUTER_PRICING };
  }
}

const CLI_PER_REQUEST_USD = 0.01;
const WORKER_COST_PROVIDERS = Object.freeze({
  "gh-copilot": "gh-copilot",
  claude: "claude-cli",
  "claude-cli": "claude-cli",
  codex: "codex-cli",
  "codex-cli": "codex-cli",
  grok: "grok-cli",
  "grok-cli": "grok-cli",
  // Copilot SDK sessions (routing.copilotSdk) spend the same AI credits as gh-copilot.
  sdk: "gh-copilot",
});

function costProviderForWorker(worker) {
  return WORKER_COST_PROVIDERS[worker] || worker || "unknown";
}

export function tokenCostForProvider({ model, provider, tokensIn, tokensOut, cacheRead = 0, cacheWrite = 0 }) {
  const pricing = resolveTokenPricingForProvider(model, provider, tokensIn);
  const uncachedIn = Math.max(0, tokensIn - cacheRead);
  return {
    pricing,
    inputUncachedCost: uncachedIn * pricing.input,
    inputCacheReadCost: cacheRead * pricing.cacheRead,
    inputCacheWriteCost: cacheWrite * pricing.cacheWrite,
    outputCost: tokensOut * pricing.output,
  };
}

/**
 * Expected wall-clock minutes for one Copilot Coding Agent slice.
 * Based on DEFAULT_TIMEOUT_MS (30 min) in copilot-coding-agent.mjs.
 * Used by estimatePlan to project elapsed time for --estimate output.
 */
export const COPILOT_AGENT_MINUTES_PER_SLICE = 30;

/**
 * Determine cost model for the active execution environment.
 *
 * Precedence (highest to lowest):
 *   1. env.PFORGE_COST_MODEL — explicit override
 *   2. forgeConfig.cost?.model — project-level config in .forge.json
 *   3. Model-name heuristic:
 *      - gpt-*       → openai-api
 *      - grok-4.6/4.7 without XAI_API_KEY → gh-copilot token pricing
 *      - other grok-* → xai-api with key, else grok-cli
 *      - claude-* + ANTHROPIC_API_KEY → anthropic-api
 *      - claude-* (no key)            → claude-cli
 *      - gemini-* / kimi-* / mai-*    → gh-copilot (Copilot AI-credit token pricing)
 *      - "gh-copilot" / *copilot*     → gh-copilot
 *      - else                         → unknown
 *   4. default → unknown
 *
 * @param {{ env?: Record<string,string>, forgeConfig?: object, model?: string }} opts
 * @returns {{ provider: string, perRequestUsd: number|null, source: string }}
 */
// Model-prefix rules, first match wins. Keyed rules bill the metered API when
// the env key is set and the flat subscription worker otherwise.
const MODEL_PREFIX_PROVIDER_RULES = Object.freeze([
  { pattern: /^(gpt|chatgpt)-/, envKey: "OPENAI_API_KEY", api: "openai-api", subscription: "gh-copilot" },
  { pattern: /^grok-4\.(6|7)$/, envKey: "XAI_API_KEY", api: "xai-api", subscription: "gh-copilot" },
  // Phase GROK-BUILD-WORKER (#120): without XAI_API_KEY the only way to run
  // grok-* is the Grok Build CLI subscription (flat).
  { pattern: /^grok-/, envKey: "XAI_API_KEY", api: "xai-api", subscription: "grok-cli" },
  { pattern: /^claude-/, envKey: "ANTHROPIC_API_KEY", api: "anthropic-api", subscription: "claude-cli" },
  // No direct-API route exists for these families; the gh-copilot worker serves them.
  { pattern: /^(gemini|kimi|mai)-|copilot/, subscription: "gh-copilot" },
  { pattern: /^codex-/, subscription: "codex-cli" },
]);

function _detectProviderFromModelPrefix(m, env) {
  const rule = MODEL_PREFIX_PROVIDER_RULES.find((r) => r.pattern.test(m));
  if (!rule) return null;
  const provider = rule.envKey && env[rule.envKey] ? rule.api : rule.subscription;
  return { provider, source: "model-prefix" };
}

/** How each CLI worker bills. Direct-API routes ("api:<name>") fall through to the model rules. */
const WORKER_COST_PROVIDER = Object.freeze({ "gh-copilot": "gh-copilot", claude: "claude-cli", codex: "codex-cli", grok: "grok-cli" });

const KNOWN_COST_PROVIDERS = new Set([
  "gh-copilot", "claude-cli", "codex-cli", "grok-cli",
  "anthropic-api", "openai-api", "xai-api", "unknown",
]);

function _costModelResult(provider, source) {
  let perRequestUsd = null; // gh-copilot and API providers use token pricing
  if (SUBSCRIPTION_PROVIDERS.has(provider)) perRequestUsd = CLI_PER_REQUEST_USD;
  else if (provider === "unknown") perRequestUsd = 0;
  return { provider, perRequestUsd, source };
}

/** 1. env PFORGE_COST_MODEL, 2. .forge.json cost.model. */
function _explicitCostProvider(env, forgeConfig) {
  if (KNOWN_COST_PROVIDERS.has(env.PFORGE_COST_MODEL)) return _costModelResult(env.PFORGE_COST_MODEL, "env:PFORGE_COST_MODEL");
  const cfgModel = forgeConfig?.cost?.model;
  if (KNOWN_COST_PROVIDERS.has(cfgModel)) return _costModelResult(cfgModel, "forge.json:cost.model");
  return null;
}

export function detectCostModel({ env = {}, forgeConfig = {}, model = "", worker = null } = {}) {
  const explicit = _explicitCostProvider(env, forgeConfig);
  if (explicit) return explicit;

  // 3. The worker execution will use (predictWorkerForModel). A claude-* model
  // run by the Copilot CLI bills Copilot tokens, not the Claude Code
  // subscription the model name alone suggests: estimates were 38x low.
  if (worker && Object.hasOwn(WORKER_COST_PROVIDER, worker)) {
    return _costModelResult(WORKER_COST_PROVIDER[worker], `worker:${worker}`);
  }

  // 4. Model-name heuristic
  // Issue #120: previously gpt-* always routed to openai-api (token pricing),
  // which produced ~250x overestimates for users running gh-copilot. Align
  // with probeQuorumModelAvailability's host detection: when no API key is
  // present, prefer the local CLI (gh-copilot for gpt-*, claude-cli for
  // claude-*). gh-copilot is token-priced from the Copilot snapshot.
  const m = typeof model === "string" ? model : "";
  const prefixResult = _detectProviderFromModelPrefix(m, env);
  if (prefixResult) {
    return _costModelResult(prefixResult.provider, prefixResult.source);
  }

  // 5. Default
  return _costModelResult("unknown", "default");
}

/**
 * Round a USD cost to 6 decimal places (matches existing convention; ~$0.000001 precision).
 */
function roundUsd(n) {
  return Math.round(n * 1_000_000) / 1_000_000;
}

/**
 * Build a zero-filled `cost_breakdown` object. Every priceSlice() return populates
 * the same shape so downstream consumers can rely on the keys existing.
 */
function emptyBreakdown() {
  return {
    input_uncached: 0,
    input_cache_read: 0,
    input_cache_write_5m: 0,
    input_cache_write_1h: 0,
    output_total: 0,
    reasoning_tokens: 0,
    tier_adjustment: 0,
    subscription_cost: 0,
  };
}

/**
 * Resolve OpenAI / xAI service-tier multipliers from a pricing entry.
 * Returns `{ input: 1.0, output: 1.0 }` for unknown/missing tiers (no adjustment).
 */
function resolveTierMultipliers(pricing, serviceTier) {
  switch (serviceTier) {
    case "flex":
      return { input: pricing.flex_input_multiplier, output: pricing.flex_output_multiplier };
    case "priority":
      return { input: pricing.priority_input_multiplier, output: pricing.priority_output_multiplier };
    case "standard":
    case "default":
    case null:
    case undefined:
    default:
      return { input: 1.0, output: 1.0 };
  }
}

function debugCostLog(message) {
  if (process.env.PFORGE_LOG_LEVEL === "debug") {
    console.error(`[cost-service] ${message}`);
  }
}

/**
 * Calculate cost for a single slice from its token data.
 *
 * Phase-COST-TOKEN-COVERAGE Slice 3: vendor-aware billing math with per-class
 * `cost_breakdown`. Five execution paths, picked from `tokens.vendor`:
 *
 *  - **Flat subscription CLI** (`claude`, `codex`, `grok` workers):
 *    `premiumRequests × $0.01`. gh-copilot is excluded and billed per token.
 *  - **GitHub Copilot CLI** (`gh-copilot`): token-priced AI credits using
 *    copilot-pricing.json first, then MODEL_PRICING fallback.
 *  - **Anthropic** (`vendor === 'anthropic'`): `tokens_in` is uncached input
 *    (after last cache breakpoint). Bill `tokens_in`, cache_read, 5m write,
 *    1h write each independently with their multipliers.
 *  - **OpenAI** (`vendor === 'openai'`): `tokens_in` INCLUDES `cache_read_tokens`.
 *    Subtract cached from input before billing uncached portion. Apply tier
 *    multipliers (flex/priority).
 *  - **xAI** (`vendor === 'xai'`): if `cost_in_usd_ticks` present, use it directly
 *    (1 tick = 1e-10 USD); skip computed math. Otherwise mirror OpenAI math.
 *  - **Unknown / legacy** (`vendor` absent or unrecognized): backward-compatible
 *    math. `tokens_in × input + tokens_out × output`. Existing callers that
 *    construct `{ tokens_in, tokens_out, model }` see identical cost as before.
 *
 * @param {{
 *   tokens_in?: number|null, tokens_out?: number|null, model?: string,
 *   premiumRequests?: number,
 *   cache_read_tokens?: number,
 *   cache_creation_5m_tokens?: number, cache_creation_1h_tokens?: number,
 *   cache_creation_input_tokens?: number,
 *   reasoning_tokens?: number,
 *   service_tier?: 'standard'|'flex'|'priority'|'default'|null,
 *   cost_in_usd_ticks?: number,
 *   vendor?: 'anthropic'|'openai'|'xai'|'azure-openai'|'microsoft-foundry'|'local'|'unknown',
 *   provider?: string,
 *   deployment?: string,
 * }} tokens
 * @param {string} [worker] - Worker type: "gh-copilot", "claude", "codex", "api-xai", etc.
 * @returns {{
 *   cost_usd: number, model: string, tokens_in: number|null, tokens_out: number|null,
 *   cost_breakdown: object, source?: string,
 * }}
 */
function _priceSliceLocal({ model, tokensIn, tokensOut, breakdown }) {
  breakdown.authoritative_source = "local";
  return {
    cost_usd: 0,
    source: "local",
    model,
    tokens_in: tokensIn,
    tokens_out: tokensOut,
    cost_breakdown: breakdown,
  };
}

function _priceSliceSubscription({ tokens, model, tokensIn, tokensOut, breakdown }) {
  const premiumRequests = tokens?.premiumRequests || 0;
  const cost = premiumRequests * CLI_PER_REQUEST_USD;
  breakdown.subscription_cost = roundUsd(cost);
  return {
    cost_usd: roundUsd(cost),
    model,
    tokens_in: tokensIn,
    tokens_out: tokensOut,
    cost_breakdown: breakdown,
  };
}

function _priceSliceGhCopilot({ tokens, model, tokensIn, tokensOut, breakdown }) {
  const cacheRead = tokens?.cache_read_tokens || 0;
  const cacheWrite = (tokens?.cache_creation_input_tokens || 0) +
    (tokens?.cache_creation_5m_tokens || 0) +
    (tokens?.cache_creation_1h_tokens || 0);
  const costs = tokenCostForProvider({
    model,
    provider: "gh-copilot",
    tokensIn,
    tokensOut,
    cacheRead,
    cacheWrite,
  });
  breakdown.input_uncached = roundUsd(costs.inputUncachedCost);
  breakdown.input_cache_read = roundUsd(costs.inputCacheReadCost);
  breakdown.input_cache_write_5m = roundUsd(costs.inputCacheWriteCost);
  breakdown.output_total = roundUsd(costs.outputCost);
  breakdown.reasoning_tokens = tokens?.reasoning_tokens || 0;
  breakdown.authoritative_source = costs.pricing.source;
  const cost = costs.inputUncachedCost + costs.inputCacheReadCost + costs.inputCacheWriteCost + costs.outputCost;
  return {
    cost_usd: roundUsd(cost),
    model,
    tokens_in: tokensIn,
    tokens_out: tokensOut,
    cost_breakdown: breakdown,
  };
}

function _priceSliceXaiTicks({ tokens, model, tokensIn, tokensOut, breakdown }) {
  const costFromTicks = tokens.cost_in_usd_ticks * 1e-10;
  const reasoning = tokens?.reasoning_tokens || 0;
  breakdown.input_uncached = roundUsd(costFromTicks);
  breakdown.reasoning_tokens = reasoning;
  breakdown.authoritative_source = "cost_in_usd_ticks";
  return {
    cost_usd: roundUsd(costFromTicks),
    model,
    tokens_in: tokensIn,
    tokens_out: tokensOut,
    cost_breakdown: breakdown,
  };
}

function _priceSliceAnthropic({ tokens, model, tokensIn, tokensOut, pricing, breakdown }) {
  const cacheRead = tokens?.cache_read_tokens || 0;
  let cache5m = tokens?.cache_creation_5m_tokens || 0;
  let cache1h = tokens?.cache_creation_1h_tokens || 0;
  const cacheCombined = tokens?.cache_creation_input_tokens || 0;

  if (cacheCombined > 0 && cache5m === 0 && cache1h === 0) {
    cache5m = cacheCombined;
    debugCostLog(`Anthropic cache_creation_input_tokens lacked 5m/1h split for ${model}; defaulted ${cacheCombined} tokens to 5m pricing.`);
  }

  breakdown.input_uncached = roundUsd(tokensIn * pricing.input);
  breakdown.input_cache_read = roundUsd(cacheRead * pricing.input * pricing.cache_read_multiplier);
  breakdown.input_cache_write_5m = roundUsd(cache5m * pricing.input * pricing.cache_write_5m_multiplier);
  breakdown.input_cache_write_1h = roundUsd(cache1h * pricing.input * pricing.cache_write_1h_multiplier);
  breakdown.output_total = roundUsd(tokensOut * pricing.output);
  breakdown.tier_adjustment = 0;

  const cost = breakdown.input_uncached + breakdown.input_cache_read +
               breakdown.input_cache_write_5m + breakdown.input_cache_write_1h +
               breakdown.output_total;
  return {
    cost_usd: roundUsd(cost),
    model,
    tokens_in: tokensIn,
    tokens_out: tokensOut,
    cost_breakdown: breakdown,
  };
}

function _priceSliceOpenAiXai({ tokens, model, tokensIn, tokensOut, pricing, breakdown }) {
  const cacheRead = tokens?.cache_read_tokens || 0;
  const uncachedIn = Math.max(0, tokensIn - cacheRead);
  const tier = resolveTierMultipliers(pricing, tokens?.service_tier);
  const inputUncachedCost = uncachedIn * pricing.input * tier.input;
  const inputCacheReadCost = cacheRead * pricing.input * pricing.cache_read_multiplier * tier.input;
  const outputCost = tokensOut * pricing.output * tier.output;
  const standardCost = (uncachedIn * pricing.input) +
                       (cacheRead * pricing.input * pricing.cache_read_multiplier) +
                       (tokensOut * pricing.output);
  const activeCost = inputUncachedCost + inputCacheReadCost + outputCost;
  breakdown.input_uncached = roundUsd(inputUncachedCost);
  breakdown.input_cache_read = roundUsd(inputCacheReadCost);
  breakdown.output_total = roundUsd(outputCost);
  breakdown.tier_adjustment = roundUsd(activeCost - standardCost);
  return {
    cost_usd: roundUsd(activeCost),
    model,
    tokens_in: tokensIn,
    tokens_out: tokensOut,
    cost_breakdown: breakdown,
  };
}

function _priceSliceDefault({ tokensIn, tokensOut, model, pricing, breakdown, isFoundry }) {
  const baseCost = (tokensIn * pricing.input) + (tokensOut * pricing.output);
  let foundryMultiplier = 1.0;
  if (isFoundry && pricing.aoai_deployment_type_multiplier) {
    const deploymentType = process.env.AZURE_OPENAI_DEPLOYMENT_TYPE || "global";
    foundryMultiplier = pricing.aoai_deployment_type_multiplier[deploymentType] ?? 1.0;
  }
  const cost = baseCost * foundryMultiplier;
  breakdown.input_uncached = roundUsd(tokensIn * pricing.input * foundryMultiplier);
  breakdown.output_total = roundUsd(tokensOut * pricing.output * foundryMultiplier);
  if (isFoundry && foundryMultiplier !== 1.0) {
    breakdown.tier_adjustment = roundUsd(cost - baseCost);
  }
  return {
    cost_usd: roundUsd(cost),
    model,
    tokens_in: tokensIn,
    tokens_out: tokensOut,
    cost_breakdown: breakdown,
  };
}

function _priceSliceIsFoundry(tokens, worker) {
  return tokens?.provider === "microsoft-foundry" || worker === "api-microsoft-foundry";
}

function _priceSliceIsLocal(tokens, worker) {
  return tokens?.provider === "local" || worker === "api-local";
}

function _priceSliceNumber(value) {
  return typeof value === "number" ? value : 0;
}

function _priceSliceLocalNumber(value) {
  return typeof value === "number" ? value : null;
}

function _priceSliceFoundryContext(tokens) {
  const deployment = typeof tokens?.deployment === "string"
    ? tokens.deployment
    : null;
  const reportedModel = typeof tokens?.model === "string" && tokens.model !== "unknown"
    ? tokens.model
    : null;
  const requestedModel = resolveFoundryPricingModel(deployment || reportedModel);
  const servedModel = resolveFoundryPricingModel(reportedModel || deployment);
  return {
    model: servedModel,
    deployment,
    isRouted: Boolean(
      deployment &&
      reportedModel &&
      requestedModel !== servedModel
    ),
  };
}

function _priceSliceTokenContext(tokens, isLocal) {
  if (isLocal) {
    return {
      tokensIn: _priceSliceLocalNumber(tokens?.tokens_in),
      tokensOut: _priceSliceLocalNumber(tokens?.tokens_out),
    };
  }
  return {
    tokensIn: _priceSliceNumber(tokens?.tokens_in),
    tokensOut: _priceSliceNumber(tokens?.tokens_out),
  };
}

function _priceSliceAttributionContext(tokens, worker, rawModel) {
  if (_priceSliceIsFoundry(tokens, worker)) {
    return {
      isFoundry: true,
      ..._priceSliceFoundryContext(tokens),
    };
  }
  return {
    isFoundry: false,
    model: rawModel,
    deployment: null,
    isRouted: false,
  };
}

function _priceSliceContext(tokens, worker) {
  const rawModel = tokens?.model || "unknown";
  const isLocal = _priceSliceIsLocal(tokens, worker);
  const attribution = _priceSliceAttributionContext(tokens, worker, rawModel);
  const tokenContext = _priceSliceTokenContext(tokens, isLocal);
  return {
    model: attribution.model,
    tokensIn: tokenContext.tokensIn,
    tokensOut: tokenContext.tokensOut,
    breakdown: emptyBreakdown(),
    isFoundry: attribution.isFoundry,
    isLocal,
    isAzureRouted: attribution.isRouted,
    deployment: attribution.deployment,
  };
}

function _priceSliceUsesFlatSubscriptionPricing(worker) {
  return SUBSCRIPTION_PROVIDERS.has(costProviderForWorker(worker));
}

function _priceSliceUsesGhCopilotPricing(worker) {
  return costProviderForWorker(worker) === "gh-copilot";
}

function _priceSliceUsesXaiTicks(tokens) {
  return tokens?.vendor === "xai" && typeof tokens?.cost_in_usd_ticks === "number";
}

function _priceSliceUsesComputedVendorPricing(tokens) {
  return tokens?.vendor === "openai" || tokens?.vendor === "xai";
}

function _priceSliceByBillingPath({
  tokens, worker, model, tokensIn, tokensOut, breakdown, isLocal,
}) {
  if (isLocal) {
    return _priceSliceLocal({ model, tokensIn, tokensOut, breakdown });
  }
  if (_priceSliceUsesFlatSubscriptionPricing(worker)) {
    return _priceSliceSubscription({ tokens: tokens, model: model, tokensIn: tokensIn, tokensOut: tokensOut, breakdown: breakdown });
  }
  if (_priceSliceUsesGhCopilotPricing(worker)) {
    return _priceSliceGhCopilot({ tokens: tokens, model: model, tokensIn: tokensIn, tokensOut: tokensOut, breakdown: breakdown });
  }
  if (_priceSliceUsesXaiTicks(tokens)) {
    return _priceSliceXaiTicks({ tokens: tokens, model: model, tokensIn: tokensIn, tokensOut: tokensOut, breakdown: breakdown });
  }
  return null;
}

function _withAzureRouterCost(cost, { tokensIn, isAzureRouted, deployment }) {
  if (!isAzureRouted) return cost;
  const routerPricing = loadAzureRouterPricing();
  const routerFeePerMTokens = routerPricing.inputFeePerMTokens;
  const costBreakdown = { ...cost.cost_breakdown };
  if (routerFeePerMTokens === null) {
    costBreakdown.azure_router_fee = null;
    return {
      ...cost,
      cost_breakdown: costBreakdown,
      deployment,
      routerFee: "unknown",
      routerFeeAsOf: routerPricing.asOf,
    };
  }
  const routerFee = roundUsd(
    tokensIn * (routerFeePerMTokens / TOKENS_PER_MILLION)
  );
  costBreakdown.azure_router_fee = routerFee;
  return {
    ...cost,
    cost_usd: roundUsd(cost.cost_usd + routerFee),
    cost_breakdown: costBreakdown,
    deployment,
    routerFee,
    routerFeePerMTokens,
    routerFeeAsOf: routerPricing.asOf,
  };
}

export function priceSlice(tokens, worker) {
  const effectiveWorker = worker || tokens?.worker || tokens?.billing_provider || null;
  const context = _priceSliceContext(tokens, effectiveWorker);
  const specialized = _priceSliceByBillingPath({
    tokens,
    worker: effectiveWorker,
    ...context,
  });
  if (specialized) {
    return _withAzureRouterCost(specialized, {
      tokensIn: context.tokensIn,
      isAzureRouted: context.isAzureRouted,
      deployment: context.deployment,
    });
  }

  const { model, tokensIn, tokensOut, breakdown, isFoundry } = context;

  const pricing = getPricing(model);
  breakdown.reasoning_tokens = tokens?.reasoning_tokens || 0;

  let result;
  if (tokens?.vendor === "anthropic") {
    result = _priceSliceAnthropic({ tokens: tokens, model: model, tokensIn: tokensIn, tokensOut: tokensOut, pricing: pricing, breakdown: breakdown });
  } else if (_priceSliceUsesComputedVendorPricing(tokens)) {
    result = _priceSliceOpenAiXai({ tokens: tokens, model: model, tokensIn: tokensIn, tokensOut: tokensOut, pricing: pricing, breakdown: breakdown });
  } else {
    result = _priceSliceDefault({ tokensIn: tokensIn, tokensOut: tokensOut, model: model, pricing: pricing, breakdown: breakdown, isFoundry: isFoundry });
  }

  return _withAzureRouterCost(result, {
    tokensIn,
    isAzureRouted: context.isAzureRouted,
    deployment: context.deployment,
  });
}

/**
 * Build cost breakdown from all slice results.
 * Drop-in replacement for orchestrator.buildCostBreakdown.
 * @param {Array} sliceResults
 * @returns {{ total_cost_usd, by_model, by_slice }}
 */
function _apportionReviewerCostToModels({ byModel, reviewerModels, reviewerCost, reviewerTokensIn, reviewerTokensOut }) {
  if (reviewerModels.length === 0) return;
  if (reviewerCost <= 0 && reviewerTokensIn <= 0 && reviewerTokensOut <= 0) return;

  const share = 1 / reviewerModels.length;
  for (const rm of reviewerModels) {
    if (!byModel[rm]) {
      byModel[rm] = { tokens_in: 0, tokens_out: 0, cost_usd: 0, slices: 0, role: "reviewer" };
    } else if (!byModel[rm].role) {
      byModel[rm].role = byModel[rm].cost_usd > 0 ? "mixed" : "reviewer";
    }
    byModel[rm].tokens_in += reviewerTokensIn * share;
    byModel[rm].tokens_out += reviewerTokensOut * share;
    byModel[rm].cost_usd += reviewerCost * share;
    byModel[rm].slices += 1;
  }
}

function _priceRunContextLabel(sliceResult) {
  return `slice ${sliceResult?.number || sliceResult?.sliceId || "?"}`;
}

function _priceRunReviewerTelemetry(sliceResult) {
  return {
    reviewerCost: Number(sliceResult.quorum?.reviewerCost) || 0,
    reviewerModels: Array.isArray(sliceResult.quorum?.models) ? sliceResult.quorum.models : [],
    reviewerTokensIn: Number(sliceResult.quorum?.dryRunTokens?.tokens_in) || 0,
    reviewerTokensOut: Number(sliceResult.quorum?.dryRunTokens?.tokens_out) || 0,
  };
}

function _priceRunAccumulateModel(byModel, cost) {
  if (!byModel[cost.model]) {
    byModel[cost.model] = { tokens_in: 0, tokens_out: 0, cost_usd: 0, slices: 0 };
  }
  byModel[cost.model].tokens_in += cost.tokens_in;
  byModel[cost.model].tokens_out += cost.tokens_out;
  byModel[cost.model].cost_usd += cost.cost_usd;
  byModel[cost.model].slices += 1;
}

export function priceRun(sliceResults) {
  const byModel = {};
  const bySlice = [];
  let totalCost = 0;
  let totalReviewerCost = 0;
  let totalIn = 0;
  let totalOut = 0;

  for (const sr of sliceResults) {
    warnOnUnknownCostSourceLabel(sr?.source ?? null, _priceRunContextLabel(sr));
    if (!sr.tokens || sr.status === "skipped") continue;

    const cost = priceSlice(sr.tokens, sr.worker);
    const { reviewerCost, reviewerModels, reviewerTokensIn, reviewerTokensOut } = _priceRunReviewerTelemetry(sr);
    totalCost += cost.cost_usd;
    totalReviewerCost += reviewerCost;
    totalIn += cost.tokens_in + reviewerTokensIn;
    totalOut += cost.tokens_out + reviewerTokensOut;

    bySlice.push({
      slice: sr.number || sr.sliceId,
      ...cost,
      reviewer_cost_usd: Math.round(reviewerCost * 1_000_000) / 1_000_000,
      reviewer_models: reviewerModels,
    });

    _priceRunAccumulateModel(byModel, cost);
    _apportionReviewerCostToModels({ byModel: byModel, reviewerModels: reviewerModels, reviewerCost: reviewerCost, reviewerTokensIn: reviewerTokensIn, reviewerTokensOut: reviewerTokensOut });
  }

  for (const m of Object.values(byModel)) {
    m.cost_usd = Math.round(m.cost_usd * 1_000_000) / 1_000_000;
    m.tokens_in = Math.round(m.tokens_in);
    m.tokens_out = Math.round(m.tokens_out);
  }

  return {
    total_cost_usd: Math.round((totalCost + totalReviewerCost) * 100) / 100,
    total_executor_cost_usd: Math.round(totalCost * 100) / 100,
    total_reviewer_cost_usd: Math.round(totalReviewerCost * 100) / 100,
    total_tokens_in: totalIn,
    total_tokens_out: totalOut,
    by_model: byModel,
    by_slice: bySlice,
  };
}

function _scorecardRunLimit(value) {
  const parsed = Number(value);
  if (!Number.isFinite(parsed) || parsed <= 0) return DEFAULT_RUN_SCORECARD_RUNS;
  return Math.min(Math.floor(parsed), MAX_RUN_SCORECARD_RUNS);
}

function _scorecardReadJson(path) {
  try {
    return { value: JSON.parse(readFileSync(path, "utf8")), failed: false };
  } catch {
    return { value: null, failed: true };
  }
}

function _scorecardSliceKey(slice, fallback) {
  return String(slice?.number ?? slice?.sliceId ?? slice?.id ?? fallback);
}

function _scorecardSliceIsValid(slice) {
  return Boolean(slice && typeof slice === "object" && ["passed", "failed", "skipped"].includes(slice.status));
}

function _scorecardSliceArtifactNames(entries) {
  return entries.filter(
    (entry) => entry.startsWith("slice-") &&
      entry.endsWith(".json") &&
      !entry.endsWith("-quorum.json"),
  );
}

function _scorecardReadSliceArtifacts(runDir, entries, bySlice) {
  let failed = false;
  for (const name of _scorecardSliceArtifactNames(entries)) {
    const read = _scorecardReadJson(join(runDir, name));
    if (read.failed) {
      failed = true;
      continue;
    }
    if (!_scorecardSliceIsValid(read.value)) continue;
    bySlice.set(_scorecardSliceKey(read.value, name), read.value);
  }
  return failed;
}

function _scorecardMergeSummarySlices(runDir, bySlice) {
  const summary = _scorecardReadJson(join(runDir, "summary.json"));
  if (summary.failed) return bySlice.size === 0;
  if (!Array.isArray(summary.value?.sliceResults)) return false;
  for (const slice of summary.value.sliceResults) {
    if (!_scorecardSliceIsValid(slice)) continue;
    const key = _scorecardSliceKey(slice, `summary-${bySlice.size}`);
    if (!bySlice.has(key)) bySlice.set(key, slice);
  }
  return false;
}

function _scorecardReadRunSlices(runDir) {
  try {
    const entries = readdirSync(runDir);
    const bySlice = new Map();
    const artifactsFailed = _scorecardReadSliceArtifacts(runDir, entries, bySlice);
    const summaryFailed = _scorecardMergeSummarySlices(runDir, bySlice);
    return { slices: [...bySlice.values()], failed: artifactsFailed || summaryFailed };
  } catch {
    return { slices: [], failed: true };
  }
}

function _scorecardRunDirs(cwd, maxRuns) {
  const runsDir = resolve(cwd, ".forge", "runs");
  if (!existsSync(runsDir)) return [];
  try {
    return readdirSync(runsDir, { withFileTypes: true })
      .filter((entry) => entry.isDirectory())
      .map((entry) => entry.name)
      .sort((left, right) => left < right ? 1 : left > right ? -1 : 0)
      .slice(0, maxRuns)
      .map((name) => join(runsDir, name));
  } catch {
    return [];
  }
}

function _scorecardFiniteNumber(value, fallback = 0) {
  return typeof value === "number" && Number.isFinite(value) ? value : fallback;
}

function _scorecardAttempts(slice) {
  return Math.max(1, Math.floor(_scorecardFiniteNumber(slice?.attempts, 1)));
}

function _scorecardEscalated(slice) {
  return Boolean(
    slice?.escalatedModel ||
    slice?.routing?.source === "escalation",
  );
}

function _scorecardFinalGateFailed(slice) {
  return slice?.gateStatus === "failed" ||
    Boolean(slice?.failedCommand) ||
    /validation gate failed/i.test(String(slice?.statusReason || ""));
}

function _scorecardGateFailures(slice, attempts) {
  const explicit = _scorecardFiniteNumber(slice?.gateFailures, -1);
  if (explicit >= 0) return Math.max(0, Math.floor(explicit));
  if (_scorecardFinalGateFailed(slice)) return 1;
  return slice?.status === "passed" && attempts > 1 ? attempts - 1 : 0;
}

function _scorecardModel(slice) {
  return String(slice?.model || slice?.tokens?.model || "unknown");
}

function _scorecardWorker(slice) {
  return String(slice?.worker || slice?.tokens?.worker || "unknown");
}

function _scorecardCost(slice) {
  return _scorecardFiniteNumber(
    slice?.cost_usd,
    _scorecardFiniteNumber(slice?.cost?.cost_usd, 0),
  );
}

function _newScorecardGroup(model, worker) {
  return {
    model,
    worker,
    slicesAttempted: 0,
    accepted: 0,
    firstPassAccepted: 0,
    retriesForAccepted: 0,
    gateFailures: 0,
    attempts: 0,
    acceptedCost: 0,
    acceptedDurations: [],
  };
}

function _accumulateScorecardSlice(group, slice) {
  if (slice.status === "skipped") return;
  const attempts = _scorecardAttempts(slice);
  const accepted = slice.status === "passed";
  group.slicesAttempted += 1;
  group.attempts += attempts;
  group.gateFailures += _scorecardGateFailures(slice, attempts);
  if (!accepted) return;
  group.accepted += 1;
  if (attempts === 1 && !_scorecardEscalated(slice)) group.firstPassAccepted += 1;
  group.retriesForAccepted += attempts - 1;
  group.acceptedCost += _scorecardCost(slice);
  const duration = _scorecardFiniteNumber(
    slice?.duration,
    _scorecardFiniteNumber(slice?.duration_ms, -1),
  );
  if (duration >= 0) group.acceptedDurations.push(duration);
}

function _scorecardMedian(values) {
  if (values.length === 0) return null;
  const sorted = [...values].sort((left, right) => left - right);
  const middle = Math.floor(sorted.length / 2);
  if (sorted.length % 2 === 1) return sorted[middle];
  return (sorted[middle - 1] + sorted[middle]) / 2;
}

function _scorecardRatio(numerator, denominator) {
  return denominator > 0
    ? Math.round((numerator / denominator) * SCORECARD_RATE_PRECISION) / SCORECARD_RATE_PRECISION
    : null;
}

function _scorecardRow(group) {
  return {
    model: group.model,
    worker: group.worker,
    slicesAttempted: group.slicesAttempted,
    accepted: group.accepted,
    firstPass: _scorecardRatio(group.firstPassAccepted, group.accepted),
    retriesPerAccepted: _scorecardRatio(group.retriesForAccepted, group.accepted),
    gateFailRate: _scorecardRatio(group.gateFailures, group.attempts),
    costPerAccepted: group.accepted > 0 ? roundUsd(group.acceptedCost / group.accepted) : null,
    medianDurationMs: _scorecardMedian(group.acceptedDurations),
  };
}

function _scorecardRowOrder(left, right) {
  if (left.model !== right.model) return left.model < right.model ? -1 : 1;
  if (left.worker === right.worker) return 0;
  return left.worker < right.worker ? -1 : 1;
}

function _scorecardMessage({ runsScanned, rows, totalRows, failedRuns, totalSlices }) {
  if (runsScanned === 0 || totalSlices === 0) {
    return "No run slice data found in .forge/runs. Run a plan to populate the scorecard.";
  }
  const base = `Scorecard covers ${totalSlices} attempted slice(s) across ${runsScanned} recent run(s).`;
  if (totalRows > SCORECARD_MAX_ROWS) {
    return `${base} Showing ${rows.length} of ${totalRows} model/worker rows; additional rows truncated.`;
  }
  if (failedRuns > 0) {
    return `${base} Skipped ${failedRuns} run(s) with unreadable slice artifacts.`;
  }
  return base;
}

/**
 * Build bounded outcome economics from recent run artifacts.
 * Accepted slices are passed slices; all reported cost is sourced from the
 * persisted slice cost rather than recalculated here.
 */
export function buildRunScorecard({ cwd = process.cwd(), maxRuns = DEFAULT_RUN_SCORECARD_RUNS } = {}) {
  const runLimit = _scorecardRunLimit(maxRuns);
  const runDirs = _scorecardRunDirs(cwd, runLimit);
  const groups = new Map();
  let failedRuns = 0;
  let totalSlices = 0;
  for (const runDir of runDirs) {
    const { slices, failed } = _scorecardReadRunSlices(runDir);
    if (failed && slices.length === 0) failedRuns += 1;
    for (const slice of slices) {
      if (slice.status === "skipped") continue;
      totalSlices += 1;
      const model = _scorecardModel(slice);
      const worker = _scorecardWorker(slice);
      const key = `${model}\u0000${worker}`;
      if (!groups.has(key)) groups.set(key, _newScorecardGroup(model, worker));
      _accumulateScorecardSlice(groups.get(key), slice);
    }
  }
  const allRows = [...groups.values()].map(_scorecardRow).sort(_scorecardRowOrder);
  const rows = allRows.slice(0, SCORECARD_MAX_ROWS);
  return {
    runsScanned: runDirs.length,
    rows,
    totalRows: allRows.length,
    truncated: allRows.length > rows.length,
    message: _scorecardMessage({
      runsScanned: runDirs.length,
      rows,
      totalRows: allRows.length,
      failedRuns,
      totalSlices,
    }),
  };
}

/**
 * Build a cost estimate for an entire plan.
 * Drop-in replacement for orchestrator.buildEstimate — same signature, same output shape.
 *
 * Historical calibration: reads .forge/cost-history.json when available; clamps
 * correction factor to [0.5, 3.0]. Quorum overhead computed when quorumConfig.enabled.
 * Per-plan model recommendation from .forge/model-performance.json.
 */
function _readJsonIfExists(path, fallback = null) {
  try {
    if (path && existsSync(path)) {
      return JSON.parse(readFileSync(path, "utf-8"));
    }
  } catch {
    return fallback;
  }
  return fallback;
}

function _loadForgeConfig(cwd) {
  const forgeConfig = _readJsonIfExists(cwd ? resolve(cwd, ".forge.json") : null, {});
  return forgeConfig && typeof forgeConfig === "object" ? forgeConfig : {};
}

function _loadCostHistory(cwd) {
  const history = _readJsonIfExists(cwd ? resolve(cwd, ".forge", "cost-history.json") : null, []);
  return Array.isArray(history) ? history : [];
}

function _computeAverageTokensPerSlice(history, source = null) {
  if (!Array.isArray(history) || history.length === 0) return null;

  const totalIn = history.reduce((sum, entry) => sum + (entry.total_tokens_in || 0), 0);
  const totalOut = history.reduce((sum, entry) => sum + (entry.total_tokens_out || 0), 0);
  const totalSlices = history.reduce((sum, entry) => sum + (entry.sliceCount || 1), 0);
  if (totalSlices <= 0) return null;

  return {
    input: Math.round(totalIn / totalSlices),
    output: Math.round(totalOut / totalSlices),
    ...(source && { source }),
  };
}

function _computeAveragePremiumPerSlice(history) {
  if (!Array.isArray(history) || history.length === 0) return null;

  const valid = history.filter(
    (entry) => typeof entry.total_premium_requests === "number" && (entry.sliceCount || 1) > 0
  );
  if (valid.length === 0) return null;

  const sum = valid.reduce(
    (total, entry) => total + entry.total_premium_requests / (entry.sliceCount || 1),
    0
  );
  return Math.max(0.5, Math.min(5.0, sum / valid.length));
}

function _resolveEffectiveSlices(plan, resumeFrom) {
  let effectiveSlices = plan.slices;
  let effectiveOrder = plan.dag.order;
  if (resumeFrom !== null && resumeFrom !== undefined) {
    const target = String(resumeFrom);
    const startIdx = plan.dag.order.findIndex((id) => id === target);
    if (startIdx >= 0) {
      effectiveOrder = plan.dag.order.slice(startIdx);
      const includeIds = new Set(effectiveOrder);
      effectiveSlices = plan.slices.filter((slice) => includeIds.has(String(slice.number)));
    }
  }
  return { effectiveSlices, effectiveOrder };
}

function _calibrateCorrectionFactor(modelKey, cwd) {
  const history = _loadCostHistory(cwd);
  const withEstimates = history.filter((entry) => entry.estimated_cost_usd > 0 && entry.total_cost_usd > 0);
  if (withEstimates.length < 3) return null;

  const ratios = withEstimates.slice(-10).map((entry) => entry.total_cost_usd / entry.estimated_cost_usd);
  const avgRatio = ratios.reduce((sum, ratio) => sum + ratio, 0) / ratios.length;
  const correctionFactor = Math.max(0.5, Math.min(3.0, avgRatio));
  return {
    correctionFactor,
    samplesUsed: withEstimates.length,
    source: "historical",
    model: modelKey,
  };
}

function _computeQuorumOverhead(quorumConfig, _modelKey, sliceEstimates) {
  if (!(quorumConfig && quorumConfig.enabled)) return null;

  const { effectiveSlices, sliceCount, tokensPerSlice, cwd, costForLeg } = sliceEstimates;
  const quorumSlices = quorumConfig.auto
    ? effectiveSlices.filter((slice) => scoreSliceComplexity(slice, cwd).score >= quorumConfig.threshold)
    : effectiveSlices;
  const modelCount = quorumConfig.models.length;
  const dryRunInputPerLeg = tokensPerSlice.input * 1.5;
  const dryRunOutputPerLeg = tokensPerSlice.output * 0.8;
  const reviewerInput = dryRunOutputPerLeg * modelCount + tokensPerSlice.input;
  const reviewerOutput = tokensPerSlice.output * 0.6;
  const dryRunCostPerSlice = quorumConfig.models.reduce(
    (sum, legModel) => sum + costForLeg(legModel, dryRunInputPerLeg, dryRunOutputPerLeg),
    0
  );
  const reviewerCostPerSlice = costForLeg(quorumConfig.reviewerModel, reviewerInput, reviewerOutput);

  return {
    quorumSliceCount: quorumSlices.length,
    totalSliceCount: sliceCount,
    dryRunCostPerSlice: Math.round(dryRunCostPerSlice * 100) / 100,
    reviewerCostPerSlice: Math.round(reviewerCostPerSlice * 100) / 100,
    totalOverheadUSD: Math.round((dryRunCostPerSlice + reviewerCostPerSlice) * quorumSlices.length * 100) / 100,
    models: quorumConfig.models,
    reviewerModel: quorumConfig.reviewerModel,
    slices: quorumSlices.map((slice) => ({
      number: slice.number,
      title: slice.title,
      complexityScore: scoreSliceComplexity(slice, cwd).score,
    })),
  };
}

function _loadModelRecommendation(modelKey, cwd) {
  if (!cwd) return null;

  try {
    const perfRecords = loadModelPerformance(cwd);
    if (perfRecords.length === 0) return null;

    const stats = aggregateModelStats(perfRecords);
    const MIN_SAMPLE = 3;
    const qualified = Object.entries(stats)
      .filter(([candidate, stat]) => !isApiOnlyModel(candidate) && stat.total_slices >= MIN_SAMPLE && stat.success_rate > 0.8)
      .map(([candidate, stat]) => ({
        model: candidate,
        success_rate: stat.success_rate,
        total_slices: stat.total_slices,
        avg_cost_usd: stat.avg_cost_usd,
      }))
      .sort((a, b) => a.avg_cost_usd - b.avg_cost_usd);
    if (qualified.length === 0) return null;

    const best = qualified[0];
    return {
      model: best.model,
      reason: `Cheapest model with >${(0.8 * 100).toFixed(0)}% success rate`,
      success_rate: best.success_rate,
      avg_cost_usd_per_slice: best.avg_cost_usd,
      based_on_slices: best.total_slices,
      all_qualified: qualified,
    };
  } catch {
    return null;
  }
}

function _loadSplitAdvisories(effectiveSlices, cwd) {
  try {
    const perfRecords = loadModelPerformance(cwd);
    return effectiveSlices.reduce((items, slice) => {
      const priorFailures = perfRecords.filter((record) =>
        record.sliceTitle && slice.title && record.sliceTitle.toLowerCase() === slice.title.toLowerCase() && record.status !== "passed"
      );
      const taskCount = slice.tasks?.length || 0;
      const scopeCount = slice.scope?.length || 0;
      if (priorFailures.length >= 2 || (taskCount > 6 && scopeCount > 4)) {
        items.push({
          sliceNumber: slice.number,
          sliceTitle: slice.title,
          reason: priorFailures.length >= 2
            ? `Failed ${priorFailures.length} time(s) historically — consider splitting`
            : `${taskCount} tasks + ${scopeCount} scope files — may be too large`,
          tasks: taskCount,
          scope: scopeCount,
          priorFailures: priorFailures.length,
        });
      }
      return items;
    }, []);
  } catch {
    return [];
  }
}

function _estimatePlanResumeFields(plan, resumeFrom) {
  return resumeFrom !== null && resumeFrom !== undefined
    ? { resumeFrom: String(resumeFrom), fullSliceCount: plan.slices.length }
    : {};
}

function _buildCopilotCodingAgentEstimate({ plan, effectiveSlices, effectiveOrder, resumeFrom, model, tokensPerSlice }) {
  const sliceCount = effectiveSlices.length;
  const totalInputTokens = sliceCount * tokensPerSlice.input;
  const totalOutputTokens = sliceCount * tokensPerSlice.output;
  const effectiveModel = model || DEFAULT_ESTIMATE_MODEL;
  const estimatedCost = estimateTokenCost({ model: effectiveModel, provider: "gh-copilot", inputTokens: totalInputTokens, outputTokens: totalOutputTokens });
  return {
    status: "estimate",
    sliceCount,
    executionOrder: effectiveOrder,
    ..._estimatePlanResumeFields(plan, resumeFrom),
    worker: "copilot-coding-agent",
    model: effectiveModel,
    tokens: {
      estimatedInput: totalInputTokens,
      estimatedOutput: totalOutputTokens,
      source: tokensPerSlice.source,
    },
    estimatedCostUSD: Math.round(estimatedCost * 100) / 100,
    estimated_cost_usd: Math.round(estimatedCost * 100) / 100,
    provider: "copilot-coding-agent",
    pricingMode: "token",
    pricingSource: "gh-copilot token pricing",
    wallClockEstimateMinutes: sliceCount * COPILOT_AGENT_MINUTES_PER_SLICE,
    confidence: "heuristic",
    slices: effectiveSlices.map((slice) => ({
      number: slice.number,
      title: slice.title,
      depends: slice.depends,
      parallel: slice.parallel,
      scope: slice.scope,
    })),
  };
}

function _buildEstimatePlanSlices(effectiveSlices, cwd, quorumConfig) {
  return effectiveSlices.map((slice) => {
    const sliceType = inferSliceType(slice);
    const recommendation = cwd ? recommendModel(cwd, sliceType) : null;
    const complexityScore = quorumConfig && quorumConfig.enabled
      ? scoreSliceComplexity(slice, cwd).score
      : null;
    return {
      number: slice.number,
      title: slice.title,
      depends: slice.depends,
      parallel: slice.parallel,
      scope: slice.scope,
      sliceType,
      ...(recommendation && {
        recommendedModel: {
          model: recommendation.model,
          success_rate: recommendation.success_rate,
          based_on_slices: recommendation.total_slices,
        },
      }),
      ...(quorumConfig && quorumConfig.enabled && {
        complexityScore,
        quorumEligible: quorumConfig.auto
          ? complexityScore >= quorumConfig.threshold
          : true,
      }),
    };
  });
}

/**
 * Share of input that past runs read from and wrote to the prompt cache, from
 * cost-history entries that recorded it (3.31.2+). Copilot CLI slices read
 * ~85% of a 400k-token context from cache, so pricing all of it as fresh input
 * doubled estimates. Null when no run recorded cache tokens.
 *
 * @param {object[]} history
 * @returns {{ read: number, write: number, runs: number }|null}
 */
export function cacheSharesFromHistory(history) {
  const recorded = history.filter((e) => Number.isFinite(e.total_cache_read_tokens) && e.total_tokens_in > 0);
  if (recorded.length === 0) return null;
  const sum = (key) => recorded.reduce((total, e) => total + (Number(e[key]) || 0), 0);
  const input = sum("total_tokens_in");
  return { read: sum("total_cache_read_tokens") / input, write: sum("total_cache_write_tokens") / input, runs: recorded.length };
}

function _estimatePlanHistoryContext(cwd, pricingMode) {
  const history = _loadCostHistory(cwd);
  return {
    cacheShares: cacheSharesFromHistory(history),
    avgTokensPerSlice: _computeAverageTokensPerSlice(
      history,
      history.length > 0 ? `${history.length} prior run(s)` : null
    ),
    avgPremiumPerSlice: pricingMode === "subscription"
      ? _computeAveragePremiumPerSlice(history)
      : null,
  };
}

function estimateTokenCost({ model, provider, inputTokens, outputTokens, cacheShares = null }) {
  // Cost history totals from gh-copilot include cached reads in the aggregate
  // input count, but estimates do not know each future request's exact cache
  // split. Apply a conservative cache-read share so estimates do not price all
  // historical input as uncached. Long-context rates are deliberately not
  // applied here: contextMax is per request, while plan/slice estimates are
  // aggregate totals across many subprocess calls.
  // Measured shares from this project's runs win over the default.
  const defaultReadShare = provider === "gh-copilot" ? COPILOT_ESTIMATE_CACHE_READ_SHARE : 0;
  const costs = tokenCostForProvider({
    model,
    provider,
    tokensIn: inputTokens,
    tokensOut: outputTokens,
    cacheRead: Math.round(inputTokens * (cacheShares?.read ?? defaultReadShare)),
    cacheWrite: Math.round(inputTokens * (cacheShares?.write ?? 0)),
  });
  return costs.inputUncachedCost + costs.inputCacheReadCost + costs.inputCacheWriteCost + costs.outputCost;
}

function _estimatePlanBaseCost({ pricingMode, sliceCount, avgPremiumPerSlice, costModel, model, totalInputTokens, totalOutputTokens, cacheShares = null }) {
  if (pricingMode === "subscription") {
    const reqPerSlice = avgPremiumPerSlice !== null ? avgPremiumPerSlice : 1.5;
    return sliceCount * reqPerSlice * costModel.perRequestUsd;
  }
  return estimateTokenCost({ model, provider: costModel.provider, inputTokens: totalInputTokens, outputTokens: totalOutputTokens, cacheShares });
}

function _estimatePlanCostCalibration(pricingMode, model, cwd) {
  if (pricingMode !== "token") return null;

  const correction = _calibrateCorrectionFactor(model, cwd);
  if (!correction) return null;

  return {
    appliedFactor: correction.correctionFactor,
    output: {
      correctionFactor: Math.round(correction.correctionFactor * 100) / 100,
      samplesUsed: correction.samplesUsed,
      source: correction.source,
    },
  };
}

function _estimatePlanQuorumViability(quorumConfig) {
  if (!(quorumConfig && quorumConfig.enabled)) return null;

  const presetName = quorumConfig.preset || null;
  if (!(presetName && QUORUM_PRESETS[presetName])) return null;
  return assessQuorumViability(presetName);
}

function _estimatePlanFoundryQuota(totalInputTokens, totalOutputTokens, provider, cwd) {
  return _computeFoundryQuota({
    estimatedTokensIn: totalInputTokens,
    estimatedTokensOut: totalOutputTokens,
    provider,
    cwd,
  });
}

function _buildEstimatePlanResult({
  plan,
  resumeFrom,
  model,
  costModel,
  pricingMode,
  avgTokensPerSlice,
  splitAdvisories,
  modelRecommendation,
  estimatedCost,
  totalInputTokens,
  totalOutputTokens,
  tokensPerSlice,
  effectiveOrder,
  effectiveSlices,
  sliceCount,
  quorumOverhead,
  quorumViability,
  costCalibration,
  cwd,
  quorumConfig,
}) {
  const foundryQuota = _estimatePlanFoundryQuota(totalInputTokens, totalOutputTokens, costModel.provider, cwd);
  return {
    status: "estimate",
    sliceCount,
    executionOrder: effectiveOrder,
    ..._estimatePlanResumeFields(plan, resumeFrom),
    model: model || "auto",
    ...(modelRecommendation && { modelRecommendation }),
    ...(splitAdvisories.length > 0 && { splitAdvisories }),
    tokens: {
      estimatedInput: totalInputTokens,
      estimatedOutput: totalOutputTokens,
      source: tokensPerSlice.source,
    },
    estimatedCostUSD: Math.round(estimatedCost * 100) / 100,
    estimated_cost_usd: Math.round(estimatedCost * 100) / 100,
    provider: costModel.provider,
    pricingMode,
    ...(costCalibration && { costCalibration }),
    ...(quorumOverhead && {
      quorumOverhead,
      totalCostWithQuorumUSD: Math.round((estimatedCost + quorumOverhead.totalOverheadUSD) * 100) / 100,
    }),
    ...(quorumViability && { quorumViability }),
    confidence: avgTokensPerSlice ? "historical" : "heuristic",
    ...(foundryQuota && { foundryQuota }),
    slices: _buildEstimatePlanSlices(effectiveSlices, cwd, quorumConfig),
  };
}

export function estimatePlan({ plan, model, cwd, quorumConfig = null, resumeFrom = null, worker = null, executionWorker = null }) {
  const { effectiveSlices, effectiveOrder } = _resolveEffectiveSlices(plan, resumeFrom);
  const forgeConfig = _loadForgeConfig(cwd);
  const costModel = detectCostModel({ env: process.env, forgeConfig, model, worker: executionWorker ?? worker });
  const pricingMode = SUBSCRIPTION_PROVIDERS.has(costModel.provider) ? "subscription" : "token";
  const { avgTokensPerSlice, avgPremiumPerSlice, cacheShares } = _estimatePlanHistoryContext(cwd, pricingMode);
  const tokensPerSlice = avgTokensPerSlice || { input: 2000, output: 5000, source: "heuristic" };
  const sliceCount = effectiveSlices.length;
  const totalInputTokens = sliceCount * tokensPerSlice.input;
  const totalOutputTokens = sliceCount * tokensPerSlice.output;

  if (worker === "copilot-coding-agent") {
    return _buildCopilotCodingAgentEstimate({ plan: plan, effectiveSlices: effectiveSlices, effectiveOrder: effectiveOrder, resumeFrom: resumeFrom, model: model, tokensPerSlice: tokensPerSlice });
  }

  let estimatedCost = _estimatePlanBaseCost({
    pricingMode,
    sliceCount,
    avgPremiumPerSlice,
    costModel,
    model,
    totalInputTokens,
    totalOutputTokens,
    cacheShares,
  });
  const calibration = _estimatePlanCostCalibration(pricingMode, model, cwd);
  const costCalibration = calibration?.output || null;
  if (calibration) {
    estimatedCost *= calibration.appliedFactor;
  }

  const costForLeg = (legModel, inTokens, outTokens) => {
    const legCost = detectCostModel({ env: process.env, forgeConfig, model: legModel });
    if (SUBSCRIPTION_PROVIDERS.has(legCost.provider)) {
      // Flat subscription provider — per-request charge regardless of token volume.
      return legCost.perRequestUsd;
    }
    return estimateTokenCost({ model: legModel, provider: legCost.provider, inputTokens: inTokens, outputTokens: outTokens });
  };

  return _buildEstimatePlanResult({
    plan,
    resumeFrom,
    model,
    costModel,
    pricingMode,
    avgTokensPerSlice,
    splitAdvisories: _loadSplitAdvisories(effectiveSlices, cwd),
    modelRecommendation: _loadModelRecommendation(model, cwd),
    estimatedCost,
    totalInputTokens,
    totalOutputTokens,
    tokensPerSlice,
    effectiveOrder,
    effectiveSlices,
    sliceCount,
    quorumOverhead: _computeQuorumOverhead(quorumConfig, model, {
      effectiveSlices,
      sliceCount,
      tokensPerSlice,
      cwd,
      costForLeg,
    }),
    quorumViability: _estimatePlanQuorumViability(quorumConfig),
    costCalibration,
    cwd,
    quorumConfig,
  });
}

/**
 * Build a quorum configuration object for a given mode name.
 * Shared by estimateQuorum and estimateSlice so the two always agree
 * on which models, thresholds, and auto flags each mode implies.
 *
 * @param {"auto"|"power"|"speed"|"false"} mode
 * @returns {object|null} quorumConfig for estimatePlan, or null for mode "false".
 */
function _buildQuorumAutoConfig() {
  const speed = QUORUM_PRESETS.speed;
  return {
    enabled: true,
    auto: true,
    threshold: 5,
    models: [...speed.models],
    reviewerModel: speed.reviewerModel,
    preset: "speed",
  };
}

function _buildQuorumPresetConfig(presetName) {
  const preset = QUORUM_PRESETS[presetName];
  return {
    enabled: true,
    auto: false,
    threshold: preset.threshold,
    models: [...preset.models],
    reviewerModel: preset.reviewerModel,
    preset: presetName,
  };
}

export function buildQuorumConfigForMode(mode) {
  if (mode === "false" || mode === false) return null;

  const builders = {
    auto: _buildQuorumAutoConfig,
    power: () => _buildQuorumPresetConfig("power"),
    speed: () => _buildQuorumPresetConfig("speed"),
  };
  const builder = builders[mode];
  if (builder) {
    return builder();
  }
  throw new Error(`buildQuorumConfigForMode: unknown mode "${mode}" — expected auto | power | speed | false`);
}

/**
 * Project cost for a single slice under a given quorum mode.
 *
 * Per-slice projections are un-calibrated base × rate numbers. Run-level
 * historical calibration (correction factor from cost-history.json) is
 * applied only in `estimatePlan` / `estimateQuorum`. This is intentional:
 * a single slice does not provide enough context to re-derive the factor.
 *
 * @param {object} options
 * @param {object} options.plan - Parsed plan object with slices and dag
 * @param {string|number} options.sliceNumber - Slice identifier (may be alphanumeric, e.g. "2A")
 * @param {"auto"|"power"|"speed"|"false"} [options.mode="auto"] - Quorum mode
 * @param {string} [options.model=DEFAULT_ESTIMATE_MODEL] - Base model for pricing
 * @param {string} [options.cwd] - Project root for history + complexity scoring
 * @returns {{
 *   estimatedCostUSD: number,
 *   baseCostUSD: number,
 *   overheadUSD: number,
 *   complexityScore: number,
 *   model: string,
 *   quorumEligible: boolean,
 *   rationale: string,
 *   generatedAt: string
 * }}
 */
const VALID_ESTIMATE_SLICE_MODES = new Set(["auto", "power", "speed", "false"]);

function _estimateSliceTokensPerSlice(resolvedCwd) {
  return _computeAverageTokensPerSlice(_loadCostHistory(resolvedCwd)) || { input: 2000, output: 5000 };
}

function _estimateSliceQuorumDecision(quorumConfig, complexityScore, mode) {
  if (!quorumConfig) {
    return { quorumEligible: false, rationale: "mode false: quorum disabled" };
  }
  if (quorumConfig.auto) {
    const quorumEligible = complexityScore >= quorumConfig.threshold;
    return {
      quorumEligible,
      rationale: quorumEligible
        ? `threshold ${quorumConfig.threshold} met: complexity ${complexityScore}`
        : `threshold ${quorumConfig.threshold} not met: complexity ${complexityScore}`,
    };
  }
  return {
    quorumEligible: true,
    rationale: `mode ${mode}: all slices quorum-eligible`,
  };
}

function _estimateSliceOverhead(quorumEligible, quorumConfig, tokensPerSlice, costForLeg) {
  if (!(quorumEligible && quorumConfig)) return 0;

  const dryRunInput = tokensPerSlice.input * 1.5;
  const dryRunOutput = tokensPerSlice.output * 0.8;
  const dryRunCost = quorumConfig.models.reduce(
    (sum, legModel) => sum + costForLeg(legModel, dryRunInput, dryRunOutput),
    0
  );
  const reviewerInput = dryRunOutput * quorumConfig.models.length + tokensPerSlice.input;
  const reviewerOutput = tokensPerSlice.output * 0.6;
  const reviewerCost = costForLeg(quorumConfig.reviewerModel, reviewerInput, reviewerOutput);
  return dryRunCost + reviewerCost;
}

export function estimateSlice({ plan, sliceNumber, mode = "auto", model = DEFAULT_ESTIMATE_MODEL, cwd, env = process.env } = {}) {
  if (!plan || !plan.slices) {
    throw new Error("estimateSlice: plan object with slices is required");
  }
  const target = String(sliceNumber);
  const slice = plan.slices.find((s) => String(s.number) === target);
  if (!slice) {
    throw new Error(`estimateSlice: sliceNumber "${target}" not found in plan (available: ${plan.slices.map((s) => s.number).join(", ")})`);
  }
  if (!VALID_ESTIMATE_SLICE_MODES.has(mode)) {
    throw new Error(`estimateSlice: unknown mode "${mode}" — expected auto | power | speed | false`);
  }

  const resolvedCwd = cwd === null ? null : (cwd || process.cwd());
  const tokensPerSlice = _estimateSliceTokensPerSlice(resolvedCwd);
  const forgeConfig = _loadForgeConfig(resolvedCwd);
  const costForLeg = (legModel, inTokens, outTokens) => {
    const legCost = detectCostModel({ env, forgeConfig, model: legModel });
    if (SUBSCRIPTION_PROVIDERS.has(legCost.provider)) {
      return legCost.perRequestUsd;
    }
    return estimateTokenCost({ model: legModel, provider: legCost.provider, inputTokens: inTokens, outputTokens: outTokens });
  };

  const baseCostUSD = costForLeg(model, tokensPerSlice.input, tokensPerSlice.output);
  const { score: complexityScore } = scoreSliceComplexity(slice, resolvedCwd);
  const quorumConfig = buildQuorumConfigForMode(mode);
  const { quorumEligible, rationale } = _estimateSliceQuorumDecision(quorumConfig, complexityScore, mode);
  const overheadUSD = _estimateSliceOverhead(quorumEligible, quorumConfig, tokensPerSlice, costForLeg);
  const estimatedCostUSD = baseCostUSD + overheadUSD;
  const _sliceProvider = detectCostModel({ env, forgeConfig, model }).provider;
  const _sliceFq = _computeFoundryQuota({
    estimatedTokensIn: tokensPerSlice.input,
    estimatedTokensOut: tokensPerSlice.output,
    provider: _sliceProvider,
    env,
    cwd: resolvedCwd,
  });

  return {
    estimatedCostUSD: Math.round(estimatedCostUSD * 1_000_000) / 1_000_000,
    baseCostUSD: Math.round(baseCostUSD * 1_000_000) / 1_000_000,
    overheadUSD: Math.round(overheadUSD * 1_000_000) / 1_000_000,
    complexityScore,
    model,
    quorumEligible,
    rationale,
    generatedAt: new Date().toISOString(),
    ...(_sliceFq && { foundryQuota: _sliceFq }),
  };
}

/**
 * Build a cost estimate for all four quorum modes in a single call.
 * This is the canonical "show me the picker" entry point — agents must call
 * this tool instead of hand-computing quorum costs in chat.
 *
 * @param {object} options
 * @param {object} options.plan - Parsed plan object (same shape estimatePlan expects)
 * @param {string} [options.cwd] - Project root for history lookup
 * @param {string|number} [options.resumeFrom] - Optional resume point
 * @param {string} [options.defaultModel] - Base model when quorum disabled (default: DEFAULT_ESTIMATE_MODEL)
 * @returns {{
 *   auto: object, power: object, speed: object, "false": object,
 *   recommended: "auto"|"power"|"speed"|"false",
 *   generatedAt: string
 * }}
 *   Each mode summary contains: mode, estimatedCostUSD, baseCostUSD,
 *   overheadUSD, quorumSliceCount, totalSliceCount, confidence, and
 *   slices[] — an additive per-slice breakdown with sliceNumber,
 *   projectedCostUSD, complexityScore, quorumEligible.
 */
export function estimateQuorum({ plan, cwd, resumeFrom = null, defaultModel = DEFAULT_ESTIMATE_MODEL } = {}) {
  if (!plan || !plan.slices || !plan.dag) {
    throw new Error("estimateQuorum: plan object with slices and dag is required");
  }

  // Meta-bug #97: distinguish `cwd === null` (caller opts out of history lookup —
  // fresh heuristic estimate) from `cwd === undefined` (fall back to process.cwd()).
  // Previously both collapsed to process.cwd(), which on a pforge checkout silently
  // pulled the plan-forge repo's own .forge/cost-history.json and produced
  // "historical" confidence + inflated cost (calibration factor × large-run token
  // averages) on caller-supplied heuristic plans.
  const resolvedCwd = cwd === null ? null : (cwd || process.cwd());

  const autoConfig = buildQuorumConfigForMode("auto");
  const powerConfig = buildQuorumConfigForMode("power");
  const speedConfig = buildQuorumConfigForMode("speed");

  const estAuto = estimatePlan({ plan, model: defaultModel, cwd: resolvedCwd, quorumConfig: autoConfig, resumeFrom });
  const estPower = estimatePlan({ plan, model: defaultModel, cwd: resolvedCwd, quorumConfig: powerConfig, resumeFrom });
  const estSpeed = estimatePlan({ plan, model: defaultModel, cwd: resolvedCwd, quorumConfig: speedConfig, resumeFrom });
  const estNone = estimatePlan({ plan, model: defaultModel, cwd: resolvedCwd, resumeFrom });

  // Per-mode, per-slice breakdown (additive — does not alter existing keys).
  // Uses estimateSlice for parity with the single-slice MCP tool. Un-calibrated
  // (no run-level historical correction factor); summed values may differ from
  // the run-level estimate's calibrated totalCostWithQuorumUSD.
  const buildSliceBreakdown = (mode) =>
    plan.slices.map((s) => {
      const sliceEst = estimateSlice({ plan, sliceNumber: s.number, mode, model: defaultModel, cwd: resolvedCwd });
      return {
        sliceNumber: s.number,
        projectedCostUSD: sliceEst.estimatedCostUSD,
        complexityScore: sliceEst.complexityScore,
        quorumEligible: sliceEst.quorumEligible,
      };
    });

  const toSummary = (est, mode) => ({
    mode,
    estimatedCostUSD: est.totalCostWithQuorumUSD ?? est.estimatedCostUSD,
    baseCostUSD: est.estimatedCostUSD,
    overheadUSD: est.quorumOverhead?.totalOverheadUSD ?? 0,
    quorumSliceCount: est.quorumOverhead?.quorumSliceCount ?? 0,
    totalSliceCount: est.sliceCount,
    confidence: est.confidence,
    slices: buildSliceBreakdown(mode),
  });

  const summaries = {
    auto: toSummary(estAuto, "auto"),
    power: toSummary(estPower, "power"),
    speed: toSummary(estSpeed, "speed"),
    "false": toSummary(estNone, "false"),
  };

  // Recommendation: cheapest mode under optional runtime.cost.budget, else auto.
  let budgetCap = null;
  if (cwd) {
    try {
      const cfgPath = resolve(cwd, ".forge.json");
      if (existsSync(cfgPath)) {
        const cfg = JSON.parse(readFileSync(cfgPath, "utf-8"));
        if (cfg?.runtime?.cost?.budget && Number.isFinite(cfg.runtime.cost.budget)) {
          budgetCap = cfg.runtime.cost.budget;
        }
      }
    } catch { /* budget cap optional */ }
  }

  let recommended = "auto";
  if (budgetCap !== null) {
    const affordable = Object.entries(summaries)
      .filter(([, s]) => s.estimatedCostUSD <= budgetCap)
      .sort((a, b) => a[1].estimatedCostUSD - b[1].estimatedCostUSD);
    if (affordable.length > 0) recommended = affordable[0][0];
  }

  return {
    ...summaries,
    recommended,
    ...(budgetCap !== null && { budgetCapUSD: budgetCap }),
    generatedAt: new Date().toISOString(),
    ...(() => {
      const _qFq = _computeFoundryQuota({
        estimatedTokensIn: estAuto.tokens?.estimatedInput ?? 0,
        estimatedTokensOut: estAuto.tokens?.estimatedOutput ?? 0,
        provider: estAuto.provider ?? "unknown",
        cwd: resolvedCwd,
      });
      return _qFq ? { foundryQuota: _qFq } : {};
    })(),
  };
}
