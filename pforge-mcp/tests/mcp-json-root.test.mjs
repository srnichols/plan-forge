import { afterEach, describe, expect, it } from "vitest";
import { spawnSync } from "node:child_process";
import {
  existsSync,
  mkdirSync,
  mkdtempSync,
  readFileSync,
  rmSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join, resolve } from "node:path";
import {
  migrateRootMcpConfig,
  planRootMcpMigration,
} from "../migrate-forge-config.mjs";
import { buildPlan } from "../update-plan.mjs";

const REPO_ROOT = resolve(import.meta.dirname, "..", "..");
const MIGRATOR = join(REPO_ROOT, "pforge-mcp", "migrate-forge-config.mjs");
const SETUP_PS1 = join(REPO_ROOT, "setup.ps1");
const SETUP_SH = join(REPO_ROOT, "setup.sh");
const isWin = process.platform === "win32";
const BASH = isWin
  ? ["C:\\Program Files\\Git\\bin\\bash.exe", "C:\\Program Files (x86)\\Git\\bin\\bash.exe"]
    .find((path) => existsSync(path))
  : "bash";
const PWSH = ["pwsh", "pwsh.exe"].find((command) =>
  spawnSync(command, ["-NoLogo", "-NoProfile", "-Command", "exit 0"], {
    stdio: "ignore",
  }).status === 0);
const dirs = [];

afterEach(() => {
  for (const dir of dirs.splice(0)) rmSync(dir, { recursive: true, force: true });
});

function writeJson(path, value) {
  mkdirSync(dirname(path), { recursive: true });
  writeFileSync(path, `${JSON.stringify(value, null, 2)}\n`);
}

function seedProject({ rootMcp = undefined, vscodeMcp = undefined } = {}) {
  const dir = mkdtempSync(join(tmpdir(), "pf-root-mcp-"));
  dirs.push(dir);
  mkdirSync(join(dir, "pforge-mcp"), { recursive: true });
  mkdirSync(join(dir, "pforge-master"), { recursive: true });
  mkdirSync(join(dir, ".vscode"), { recursive: true });
  writeFileSync(join(dir, "pforge-mcp", "server.mjs"), "export {};\n");
  writeFileSync(join(dir, "pforge-master", "server.mjs"), "export {};\n");
  writeJson(join(dir, ".vscode", "mcp.json"), vscodeMcp ?? {
    servers: {
      "plan-forge": {
        type: "stdio",
        command: "node",
        args: ["pforge-mcp/server.mjs"],
        cwd: "${workspaceFolder}",
      },
      "forge-master-chat": {
        type: "stdio",
        command: "node",
        args: ["pforge-master/server.mjs"],
        cwd: "${workspaceFolder}",
      },
    },
  });
  if (rootMcp !== undefined) writeJson(join(dir, ".mcp.json"), rootMcp);
  return dir;
}

function readRoot(project) {
  return JSON.parse(readFileSync(join(project, ".mcp.json"), "utf8"));
}

describe("root .mcp.json migration", () => {
  it("merges Plan Forge servers, preserves user servers, and is idempotent", () => {
    const dir = seedProject({
      rootMcp: {
        inputs: [{ id: "existing", type: "promptString" }],
        servers: {
          user: { type: "stdio", command: "user-server" },
        },
      },
    });

    const first = migrateRootMcpConfig({ projectRoot: dir });
    const root = readRoot(dir);
    expect(first.changed).toBe(true);
    expect(first.added).toEqual(["plan-forge", "forge-master-chat"]);
    expect(root.inputs).toEqual([{ id: "existing", type: "promptString" }]);
    expect(root.servers.user).toEqual({ type: "stdio", command: "user-server" });
    expect(root.servers["plan-forge"].tools).toEqual(["*"]);
    expect(root.servers["forge-master-chat"].tools).toEqual(["*"]);

    const before = readFileSync(join(dir, ".mcp.json"), "utf8");
    expect(migrateRootMcpConfig({ projectRoot: dir })).toMatchObject({
      changed: false,
      added: [],
    });
    expect(readFileSync(join(dir, ".mcp.json"), "utf8")).toBe(before);
  });

  it("never overwrites an existing Plan Forge server in the root file", () => {
    const userPlanForge = {
      type: "stdio",
      command: "custom",
      args: ["server.mjs"],
      tools: ["safe-tool"],
    };
    const dir = seedProject({
      rootMcp: {
        servers: {
          "plan-forge": userPlanForge,
          user: { command: "user" },
        },
      },
    });

    migrateRootMcpConfig({ projectRoot: dir });
    const root = readRoot(dir);
    expect(root.servers["plan-forge"]).toEqual(userPlanForge);
    expect(root.servers.user).toEqual({ command: "user" });
  });

  it("plans and applies the missing root config without another file store", () => {
    const dir = seedProject();
    writeJson(join(dir, ".forge.json"), { templateVersion: "9.9.9", preset: "custom" });

    const planned = buildPlan({
      sourceRoot: REPO_ROOT,
      projectRoot: dir,
      presetsOverride: ["custom"],
    });
    expect(planned.configMigrations).toContainEqual({
      key: ".mcp.json",
      value: "add missing Plan Forge server entries with tools: ['*']",
    });
    expect(existsSync(join(dir, ".mcp.json"))).toBe(false);

    migrateRootMcpConfig({ projectRoot: dir });
    const after = buildPlan({
      sourceRoot: REPO_ROOT,
      projectRoot: dir,
      presetsOverride: ["custom"],
    });
    expect(after.configMigrations.find((entry) => entry.key === ".mcp.json")).toBeUndefined();
  });

  it("refuses to replace malformed root JSON", () => {
    const dir = seedProject();
    const path = join(dir, ".mcp.json");
    writeFileSync(path, "{ malformed");
    const result = migrateRootMcpConfig({ projectRoot: dir });
    expect(result.changed).toBe(false);
    expect(result.warnings).toHaveLength(1);
    expect(readFileSync(path, "utf8")).toBe("{ malformed");
  });

  it("plans the same tools-enabled entries from .vscode config", () => {
    const result = planRootMcpMigration({
      config: { servers: { user: { command: "user" } } },
      vscodeConfig: {
        servers: {
          "plan-forge": { command: "custom-node", args: ["custom.mjs"] },
          "forge-master-chat": { command: "node", args: ["master.mjs"] },
        },
      },
      hasPlanForge: true,
      hasForgeMaster: true,
    });
    expect(result.added).toEqual(["plan-forge", "forge-master-chat"]);
    expect(result.config.servers["plan-forge"]).toEqual({
      command: "custom-node",
      args: ["custom.mjs"],
      tools: ["*"],
    });
  });
});

function psFunction(name) {
  const source = readFileSync(SETUP_PS1, "utf8");
  const start = source.indexOf(`function ${name}(`);
  expect(start, `setup.ps1 defines ${name}`).toBeGreaterThan(-1);
  return source.slice(start, source.indexOf("\n}\n", start) + 3);
}

function shFunction(name) {
  const source = readFileSync(SETUP_SH, "utf8");
  const match = new RegExp(`^${name}\\(\\) \\{\\n[\\s\\S]*?\\n\\}\\n`, "m").exec(source);
  expect(match, `setup.sh defines ${name}`).not.toBeNull();
  return match[0];
}

function runSetupHelper(shell, dir) {
  if (shell === "ps1") {
    const script = [
      "$ErrorActionPreference = 'Stop'",
      psFunction("Initialize-RootMcpJson"),
      `Initialize-RootMcpJson '${dir}' '${MIGRATOR}'`,
    ].join("\n");
    return spawnSync(PWSH, ["-NoLogo", "-NoProfile", "-Command", script], {
      encoding: "utf8",
      timeout: 30_000,
    });
  }
  const script = [
    "set -euo pipefail",
    shFunction("pf_initialize_root_mcp"),
    `pf_initialize_root_mcp '${dir.replace(/\\/g, "/")}' '${MIGRATOR.replace(/\\/g, "/")}'`,
  ].join("\n");
  return spawnSync(BASH, ["-c", script], {
    encoding: "utf8",
    timeout: 30_000,
  });
}

describe.skipIf(!PWSH || !BASH)("installer root MCP parity", () => {
  it("setup.ps1 and setup.sh produce identical .mcp.json bytes", () => {
    const psProject = seedProject();
    const shProject = seedProject();
    const ps = runSetupHelper("ps1", psProject);
    const sh = runSetupHelper("sh", shProject);
    expect(ps.status, `${ps.stdout}${ps.stderr}`).toBe(0);
    expect(sh.status, `${sh.stdout}${sh.stderr}`).toBe(0);
    expect(readFileSync(join(psProject, ".mcp.json"), "utf8")).toBe(
      readFileSync(join(shProject, ".mcp.json"), "utf8"),
    );
  });
});
