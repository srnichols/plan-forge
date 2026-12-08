# Foundry Evaluation Datasets

Plan Forge can export completed slice outcomes as an offline JSONL dataset for
Microsoft Foundry Evaluations. The export makes no network call, starts no
Foundry client, and adds no Azure dependency.

## Export

Export the latest run without repository content:

```bash
pforge eval export --format foundry-jsonl --run latest \
  --out .forge/evals/latest.jsonl
```

Each line is one slice outcome:

```json
{
  "run_id": "2026-12-08T20-00-00-000Z_Phase-X",
  "slice": "3",
  "model": "gpt-6-luna",
  "gate_passed": true,
  "retries": 1,
  "cost_usd": 0.42,
  "duration_ms": 183450,
  "scope_violations": [],
  "files_changed": 4,
  "routing_source": "escalation"
}
```

The default export contains metadata only. It is useful for custom reporting
but **cannot feed a quality evaluator**, because it contains neither `query`
nor `response`.

To include evaluation input and completed output explicitly:

```bash
pforge eval export --run latest \
  --out .forge/evals/latest-with-content.jsonl \
  --include-content
```

The opt-in rows additionally contain:

- `query`: the slice title and tasks read from the plan named by `run.json`
- `query_source`: always `"plan"`
- `response`: the last attempt's `STDOUT` section from
  `slice-<n>-log.txt`

Plan Forge never exports the assembled worker prompt because that prompt is not
stored in run artifacts. `query` and `response` are independently redacted and
truncated before they reach disk or stdout. Omit `--include-content` when the
dataset should not contain repository-derived text.

Run `pforge eval export --run <id>` without `--out` to print JSONL to stdout.
Status text is written to stderr so stdout remains valid JSONL. `--out` must
resolve inside the workspace.

## Foundry row shape

Microsoft Foundry accepts stored separate input and output columns as `query`
and `response`. It evaluates completed responses already stored in a dataset;
if a run instead targets a model or agent, Foundry generates a new response and
ignores an existing stored `response`.

Rows from Plan Forge are therefore outcome records with optional standard
evaluation fields:

| Plan Forge field | Purpose |
|---|---|
| `run_id`, `slice` | Stable lineage to the local execution |
| `model`, `routing_source` | Model and routing attribution |
| `gate_passed`, `retries` | Verification outcome |
| `cost_usd`, `duration_ms` | Economics and latency |
| `scope_violations`, `files_changed` | Change evidence |
| `query` | Optional plan-sourced evaluation input |
| `response` | Optional completed worker output |
| `query_source` | Provenance for `query`; currently `"plan"` |

Select evaluators that match these fields and add supporting columns such as
`ground_truth`, `context`, or `tool_definitions` only when those evaluators
require them. Extra Plan Forge metadata can remain in the file, but the
Foundry evaluation mapping must connect evaluator inputs to the dataset fields.

## Manual upload and evaluation

The following JavaScript-shaped example follows Microsoft's current SDK
documentation. Run it only in an environment where you intentionally supply
Foundry project context; Plan Forge itself does not perform this upload.

```js
const dataset = await projectClient.datasets.uploadFile(
  "plan-forge-slices",
  "2026-12-08",
  ".forge/evals/latest-with-content.jsonl",
);

const evaluation = await openaiClient.evals.create({
  name: "plan-forge-slice-outcomes",
  data_source_config: {
    type: "custom",
    item_schema: {
      type: "object",
      properties: {
        query: { type: "string" },
        response: { type: "string" },
      },
      required: ["query", "response"],
    },
  },
  testing_criteria: [
    {
      type: "azure_ai_evaluator",
      name: "coherence",
      evaluator_name: "builtin.coherence",
      initialization_parameters: { model: "YOUR_EVALUATION_MODEL_DEPLOYMENT" },
      data_mapping: {
        query: "{{item.query}}",
        response: "{{item.response}}",
      },
    },
  ],
});

await openaiClient.evals.runs.create(evaluation.id, {
  name: "plan-forge-latest",
  data_source: {
    type: "jsonl",
    source: { type: "file_id", id: dataset.id },
  },
});
```

## Not an Agent Optimizer dataset

This file is an outcome dataset for Foundry Evaluations and your own analysis.
It is not an Agent Optimizer dataset. The optimizer operates on agents Foundry
runs and uses its own task/rubric workflow; `azd ai eval generate --from prompt`
can seed an optimizer dataset from a persona's instructions, but that is a
different source and contract.

Plan Forge intentionally does not orchestrate model training or tuning here.

## Verification references (2026-12-08)

- [Evaluation dataset schema](https://learn.microsoft.com/en-us/azure/foundry/observability/how-to/evaluation-dataset-schema)
  — `query` / `response` and `messages` formats; page updated 2026-11-30.
- [Evaluation datasets](https://learn.microsoft.com/en-us/azure/foundry/observability/how-to/evaluation-datasets)
  — JSONL reuse and stored-response behavior; page updated 2026-11-30.
- [Evaluate datasets with the Microsoft Foundry SDK](https://learn.microsoft.com/en-us/azure/foundry/observability/how-to/cloud-evaluation-datasets)
  — dataset upload, custom schema, data mapping, and evaluation-run examples;
  page updated 2026-11-30.
