import { afterEach, beforeEach, describe, expect, it } from "vitest";
import { mkdirSync, readFileSync, readdirSync, writeFileSync } from "node:fs";
import { join } from "node:path";

import { TOOL_METADATA } from "../capabilities/tool-metadata.mjs";
import {
  HUB_EVENT_TYPES,
  ROUTING_DECISION_EVENT,
  ROUTING_SOURCES,
} from "../enums.mjs";
import { explainRouting } from "../orchestrator/auto-tier.mjs";
import { runPlan } from "../orchestrator/run-plan.mjs";
import { _callToolHandler_003_forge_plan_status } from "../server/tool-handlers/orch.mjs";
import { withSandboxRepo } from "./helpers/sandbox-repo.mjs";

const SOURCE_CASES = [
  {
    source: "override",
    input: {
      requested: "gpt-override",
      overrides: { modelSource: "options" },
    },
  },
  {
    source: "plan-tag",
    input: {
      requested: "gpt-plan",
      overrides: { modelSource: "frontmatter" },
    },
  },
  {
    source: "autoTier",
    input: {
      sliceComplexity: 8,
      requested: null,
      overrides: { autoTier: "intelligence" },
    },
  },
  {
    source: "escalation",
    input: {
      requested: "gpt-initial",
      candidates: ["gpt-initial", "gpt-escalated"],
      overrides: {
        attempt: 1,
        initialModel: "gpt-initial",
        finalModel: "gpt-escalated",
      },
    },
  },
  {
    source: "default",
    input: {
      requested: "gpt-default",
      overrides: { modelSource: "config" },
    },
  },
];

describe("explainRouting", () => {
  it.each(SOURCE_CASES)("returns the $source source with a deterministic record", ({ source, input }) => {
    const first = explainRouting({
      sliceComplexity: 5,
      candidates: ["gpt-a", "gpt-b"],
      ...input,
    });
    const second = explainRouting({
      sliceComplexity: 5,
      candidates: ["gpt-a", "gpt-b"],
      ...input,
    });

    expect(first.source).toBe(source);
    expect(second).toEqual(first);
    expect(ROUTING_SOURCES).toContain(first.source);
    expect(typeof first.chosen).toBe("string");
    expect(first.reason.length).toBeGreaterThan(10);
  });

  it("treats a direct model in overrides as an override when no source is repeated", () => {
    expect(explainRouting({
      requested: null,
      overrides: { model: "gpt-direct-override" },
    })).toMatchObject({
      chosen: "gpt-direct-override",
      source: "override",
    });
  });

  it("uses history and availability to explain bounded candidate consideration", () => {
    const record = explainRouting({
      sliceComplexity: 6,
      requested: "model-b",
      candidates: [
        { model: "model-a", score: 91 },
        { model: "model-b", score: 95 },
        "model-c",
      ],
      history: {
        "model-a": { score: 88, samples: 7 },
        "model-b": { success_rate: 0.95, total_slices: 12 },
      },
      availability: {
        "model-a": false,
        "model-b": true,
        "model-c": true,
      },
    });

    expect(record.considered).toEqual([
      { model: "model-a", score: 91, samples: 7, rejectedBecause: "unavailable" },
      { model: "model-b", score: 95, samples: 12 },
      { model: "model-c" },
    ]);
  });

  it("caps considered candidates at eight and serializes below 1 KiB", () => {
    const candidates = Array.from({ length: 50 }, (_, index) => ({
      model: `model-${index}-${"x".repeat(100)}`,
      score: index,
      samples: index,
      rejectedBecause: "a verbose reason ".repeat(20),
    }));

    const record = explainRouting({
      sliceComplexity: 9,
      requested: "model-49",
      candidates,
      availability: Object.fromEntries(
        candidates.map((candidate) => [candidate.model, false]),
      ),
    });

    expect(record.considered).toHaveLength(8);
    expect(Buffer.byteLength(JSON.stringify(record), "utf8")).toBeLessThanOrEqual(1024);
  });

  it("never copies arbitrary override, availability, or rejection details into the record", () => {
    const secret = "sk-routing-secret-canary";
    const record = explainRouting({
      requested: "model-safe",
      candidates: [
        {
          model: "model-safe",
          rejectedBecause: `provider rejected token=${secret}`,
        },
        {
          model: secret,
          rejectedBecause: `token=${secret}`,
        },
      ],
      availability: {
        "model-safe": { available: false, reason: `api_key=${secret}` },
      },
      overrides: {
        modelSource: "config",
        apiKey: secret,
        authorization: `Bearer ${secret}`,
      },
      history: {
        "model-safe": { note: secret },
      },
    });

    const serialized = JSON.stringify(record);
    expect(serialized).not.toContain(secret);
    expect(serialized).not.toMatch(/api[_-]?key|authorization|bearer/i);
  });
});

describe("routing-decision persistence and event contract", () => {
  let sandbox;

  beforeEach(() => {
    sandbox = withSandboxRepo("routing-decision-");
  });

  afterEach(() => {
    sandbox.cleanup();
  });

  function writeMinimalPlan() {
    return sandbox.writePlan("Phase-ROUTING-PLAN.md", [
      "---",
      "crucibleId: sandbox-test",
      "---",
      "# Routing Plan",
      "",
      "### Slice 1 — Route this slice [sequential]",
      "",
      "1. Route the model.",
      "",
      "**Files**: `Phase-ROUTING-PLAN.md`",
      "",
      "**Validation Gate**:",
      "```bash",
      "node -e \"process.exit(0)\"",
      "```",
      "",
    ].join("\n"));
  }

  it("persists the bounded record in the summary and slice artifact and emits the named event", async () => {
    const planPath = writeMinimalPlan();
    const events = [];
    const result = await runPlan(planPath, {
      cwd: sandbox.dir,
      model: "gpt-routing-test",
      quorum: false,
      manualImport: true,
      noTempering: true,
      dryRunWorker: true,
      eventHandler: { handle: (event) => events.push(event) },
    });

    const routing = result.sliceResults[0].routing;
    expect(routing).toMatchObject({
      chosen: "gpt-routing-test",
      source: "override",
    });
    expect(events.find((event) => event.type === ROUTING_DECISION_EVENT)?.data)
      .toMatchObject({
        sliceNumber: "1",
        chosen: "gpt-routing-test",
        source: "override",
      });

    const runsDir = join(sandbox.dir, ".forge", "runs");
    const runName = readdirSync(runsDir, { withFileTypes: true })
      .filter((entry) => entry.isDirectory())
      .map((entry) => entry.name)
      .sort()
      .at(-1);
    const summary = JSON.parse(
      readFileSync(join(runsDir, runName, "summary.json"), "utf8"),
    );
    const slice = JSON.parse(
      readFileSync(join(runsDir, runName, "slice-1.json"), "utf8"),
    );
    expect(summary.sliceResults[0].routing).toEqual(routing);
    expect(slice.routing).toEqual(routing);
  });

  it("persists routing on the normal executeSlice path used by assisted runs", async () => {
    const planPath = writeMinimalPlan();
    writeFileSync(join(sandbox.dir, ".gitignore"), ".forge/\n", "utf8");
    const result = await runPlan(planPath, {
      cwd: sandbox.dir,
      model: "gpt-assisted-route",
      mode: "assisted",
      quorum: false,
      manualImport: true,
      noTempering: true,
    });

    expect(result.sliceResults[0]).toMatchObject({
      model: "human",
      routing: {
        chosen: "gpt-assisted-route",
        source: "override",
      },
    });
  });
});

describe("forge_plan_status routing projection", () => {
  let sandbox;

  beforeEach(() => {
    sandbox = withSandboxRepo("routing-status-");
  });

  afterEach(() => {
    sandbox.cleanup();
  });

  it("returns only source and chosen on each slice row", async () => {
    const runsDir = join(sandbox.dir, ".forge", "runs");
    const runName = "2026-12-08-routing";
    const runDir = join(runsDir, runName);
    writeFileSync(join(sandbox.dir, ".gitignore"), ".forge/\n", "utf8");
    const summary = {
      status: "completed",
      sliceResults: [{
        number: "1",
        routing: {
          chosen: "gpt-routing-test",
          source: "override",
          considered: [{ model: "gpt-routing-test" }],
          reason: "Detailed internal evidence",
        },
      }],
    };
    mkdirSync(runDir, { recursive: true });
    writeFileSync(join(runDir, "summary.json"), JSON.stringify(summary), "utf8");

    const response = await _callToolHandler_003_forge_plan_status(
      { params: { name: "forge_plan_status" } },
      { path: sandbox.dir },
    );
    const projected = JSON.parse(response.content[0].text);
    expect(projected.sliceResults[0].routing).toEqual({
      source: "override",
      chosen: "gpt-routing-test",
    });
  });
});

describe("routing-decision metadata and event registration", () => {
  it("exports the event through the canonical event-name registry", () => {
    expect(ROUTING_DECISION_EVENT).toBe("routing-decision");
    expect(HUB_EVENT_TYPES).toContain(ROUTING_DECISION_EVENT);
  });

  it("documents routing on the plan-status example", () => {
    expect(TOOL_METADATA.forge_plan_status.example.output.sliceResults[0].routing)
      .toEqual({
        source: "default",
        chosen: "gpt-default",
      });
  });
});
