import { describe, expect, it, vi } from "vitest";
import { readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import {
  buildPermissionHandler,
  runSdkSession,
} from "../orchestrator/sdk-worker.mjs";
import { CONFIG_SCHEMA } from "../capabilities/schemas.mjs";
import {
  HUB_EVENT_TYPES,
  PERMISSION_DECISION_EVENT,
} from "../enums.mjs";

const TEST_DIR = dirname(fileURLToPath(import.meta.url));
const RUN_PLAN_SRC = readFileSync(
  join(TEST_DIR, "..", "orchestrator", "run-plan.mjs"),
  "utf8",
);
const WORKER_SPAWN_SRC = readFileSync(
  join(TEST_DIR, "..", "orchestrator", "worker-spawn.mjs"),
  "utf8",
);
const SDK_WORKER_SRC = readFileSync(
  join(TEST_DIR, "..", "orchestrator", "sdk-worker.mjs"),
  "utf8",
);
const EVENTS_DOC = readFileSync(join(TEST_DIR, "..", "EVENTS.md"), "utf8");

function eventBus() {
  const emit = vi.fn();
  return { bus: { emit }, emit };
}

describe("SDK permission policy", () => {
  it.each([
    [{ kind: "shell", fullCommandText: "npx vitest run" }, "approve-once"],
    [{ kind: "read", path: "/project/secret.txt" }, "approve-once"],
    [{ kind: "write", fileName: "/project/src/index.mjs" }, "approve-once"],
  ])("approves safe $kind requests", (request, verdict) => {
    const handler = buildPermissionHandler({ cwd: "/project" });
    expect(handler(request).kind).toBe(verdict);
  });

  it.each([
    { kind: "shell", fullCommandText: "rm -rf /tmp/example" },
    { kind: "shell", fullCommandText: "powershell Remove-Item -Recurse" },
  ])("rejects destructive shell requests", (request) => {
    const { bus, emit } = eventBus();
    const handler = buildPermissionHandler({ eventBus: bus });
    expect(handler(request).kind).toBe("reject");
    expect(emit).toHaveBeenCalledTimes(1);
  });

  it("rejects forbidden writes with a bounded rejection event", () => {
    const { bus, emit } = eventBus();
    const handler = buildPermissionHandler({
      cwd: "/project",
      forbiddenPaths: ["secret.txt"],
      eventBus: bus,
    });
    expect(handler({
      kind: "write",
      fileName: "/project/secret.txt",
      content: "token=canary",
    }).kind).toBe("reject");

    const [type, event] = emit.mock.calls[0];
    expect(type).toBe(PERMISSION_DECISION_EVENT);
    expect(event).toMatchObject({
      kind: "write",
      verdict: "reject",
    });
    expect(JSON.stringify(event)).not.toContain("canary");
    expect(JSON.stringify(event).length).toBeLessThan(1_024);
  });

  it.each([
    {
      name: "log-only mode",
      options: { networkAllowed: ["api.example.com"], networkEnforce: false },
      request: { kind: "url", url: "https://blocked.example.com/token?key=secret" },
      verdict: "approve-once",
    },
    {
      name: "allowed exact host",
      options: { networkAllowed: ["api.example.com"], networkEnforce: true },
      request: { kind: "url", url: "https://api.example.com/v1" },
      verdict: "approve-once",
    },
    {
      name: "allowed wildcard host",
      options: { networkAllowed: ["*.example.com"], networkEnforce: true },
      request: { kind: "url", url: "https://cdn.example.com/file" },
      verdict: "approve-once",
    },
    {
      name: "disallowed host",
      options: { networkAllowed: ["api.example.com"], networkEnforce: true },
      request: { kind: "url", url: "https://blocked.example.com/path?token=secret" },
      verdict: "reject",
    },
    {
      name: "enforcement without an allowlist",
      options: { networkAllowed: [], networkEnforce: true },
      request: { kind: "url", url: "https://any.example.com" },
      verdict: "approve-once",
    },
  ])("$name records only the URL host", ({ options, request, verdict }) => {
    const { bus, emit } = eventBus();
    const handler = buildPermissionHandler({ ...options, eventBus: bus });

    expect(handler(request).kind).toBe(verdict);
    expect(emit).toHaveBeenCalledTimes(1);
    const event = emit.mock.calls[0][1];
    expect(event.host).toBe(new URL(request.url).hostname);
    expect(event.verdict).toBe(verdict === "reject" ? "reject" : "approve");
    expect(JSON.stringify(event)).not.toContain("secret");
    expect(JSON.stringify(event).length).toBeLessThan(1_024);
  });

  it.each([
    {
      denied: [],
      request: { kind: "mcp", serverName: "memory", toolName: "search" },
      verdict: "approve-once",
    },
    {
      denied: ["search"],
      request: { kind: "mcp", serverName: "memory", toolName: "search" },
      verdict: "reject",
    },
    {
      denied: ["memory/search"],
      request: { kind: "mcp", serverName: "memory", toolName: "search" },
      verdict: "reject",
    },
  ])("applies tools.deny to MCP requests", ({ denied, request, verdict }) => {
    const { bus, emit } = eventBus();
    const handler = buildPermissionHandler({ toolsDeny: denied, eventBus: bus });

    expect(handler(request).kind).toBe(verdict);
    expect(emit).toHaveBeenCalledTimes(1);
    expect(emit.mock.calls[0][1]).toMatchObject({
      kind: "mcp",
      tool: "memory/search",
      verdict: verdict === "reject" ? "reject" : "approve",
    });
  });

  it("rejects unknown request kinds by default", () => {
    const { bus, emit } = eventBus();
    const handler = buildPermissionHandler({ eventBus: bus });
    expect(handler({ kind: "workflow", request: { token: "canary" } }).kind).toBe("reject");
    expect(emit).toHaveBeenCalledTimes(1);
    expect(JSON.stringify(emit.mock.calls[0][1])).not.toContain("canary");
  });

  it("allows unknown request kinds only when explicitly configured", () => {
    const { bus, emit } = eventBus();
    const handler = buildPermissionHandler({ unknownKinds: "approve", eventBus: bus });
    expect(handler({ kind: "workflow" }).kind).toBe("approve-once");
    expect(emit).not.toHaveBeenCalled();
  });
});

describe("runSdkSession permission wiring", () => {
  it("passes policy inputs to the session permission handler", async () => {
    let permission;
    const { bus } = eventBus();
    const createSession = vi.fn(async (options) => {
      permission = options.onPermissionRequest;
      return {
        session: {
          sendAndWait: vi.fn(async () => {
            options.onEvent({ type: "assistant.message", data: { content: "done" } });
          }),
          disconnect: vi.fn(async () => {}),
        },
        client: { stop: vi.fn(async () => {}) },
      };
    });

    await runSdkSession({
      prompt: "do work",
      model: "gpt-6-luna",
      cwd: "/project",
      toolsDeny: ["danger"],
      networkAllowed: ["api.example.com"],
      networkEnforce: true,
      unknownKinds: "reject",
      eventBus: bus,
      createSession,
    });

    expect(createSession).toHaveBeenCalledTimes(1);
    expect(permission({
      kind: "mcp",
      serverName: "ops",
      toolName: "danger",
    }).kind).toBe("reject");
  });
});

describe("permission policy contracts", () => {
  it("registers the event and documents its default configuration", () => {
    expect(HUB_EVENT_TYPES).toContain(PERMISSION_DECISION_EVENT);
    expect(PERMISSION_DECISION_EVENT).toBe("permission-decision");
    expect(EVENTS_DOC).toContain("### `permission-decision`");
    expect(CONFIG_SCHEMA.properties.permissions.properties.unknownKinds).toMatchObject({
      enum: ["reject", "approve"],
      default: "reject",
    });
  });

  it("forwards plan security fields to the SDK through worker-spawn", () => {
    for (const field of [
      "toolsDeny",
      "networkAllowed",
      "networkEnforce",
      "unknownKinds",
      "forbiddenPaths",
    ]) {
      expect(RUN_PLAN_SRC).toContain(field);
      expect(WORKER_SPAWN_SRC).toContain(field);
      expect(SDK_WORKER_SRC).toContain(field);
    }
  });

  it("does not retain a blanket approval helper", () => {
    expect(SDK_WORKER_SRC).not.toMatch(/\bapproveAll\b/);
  });
});
