import { readdirSync, readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { describe, expect, it } from "vitest";
import { buildCapabilitySurface } from "../capabilities/surface.mjs";
import { TOOL_METADATA } from "../capabilities/tool-metadata.mjs";
import { TOOLS } from "../server/tool-definitions.mjs";

const TOOL_ANNOTATION_KEYS = [
  "destructiveHint",
  "openWorldHint",
  "readOnlyHint",
  "title",
];

function collectProductionModules(directory) {
  const modules = [];
  for (const entry of readdirSync(directory, { withFileTypes: true })) {
    if (["coverage", "node_modules", "tests"].includes(entry.name)) continue;
    const entryPath = join(directory, entry.name);
    if (entry.isDirectory()) {
      modules.push(...collectProductionModules(entryPath));
    } else if (entry.name.endsWith(".mjs")) {
      modules.push(entryPath);
    }
  }
  return modules;
}

function expectedReadOnlyHint(metadata) {
  return metadata.writesFiles === false && metadata.sideEffects?.length === 0;
}

function expectedDestructiveHint(metadata) {
  const destructiveSideEffect = /\b(?:clear(?:s)?|delete(?:s)?|destroy(?:s)?|drain|purge|remove(?:s)?)\b/i;
  return metadata.writesFiles === true && (
    metadata.risk === "high"
    || metadata.sideEffects.some((effect) => destructiveSideEffect.test(effect))
  );
}

describe("MCP tool annotations", () => {
  it("preserves the 107-tool surface", () => {
    expect(TOOLS).toHaveLength(107);
  });

  it("keeps tools/list and the capability fallback annotations in sync", () => {
    const capabilityAnnotations = new Map(
      buildCapabilitySurface(null).tools.map((tool) => [tool.name, tool.annotations]),
    );
    expect(capabilityAnnotations.size).toBe(TOOLS.length);
    for (const tool of TOOLS) {
      expect(capabilityAnnotations.get(tool.name)).toEqual(tool.annotations);
    }
  });

  it.each(TOOLS.map((tool) => [tool.name, tool]))(
    "%s exposes metadata-consistent annotations",
    (_name, tool) => {
      const metadata = TOOL_METADATA[tool.name];
      expect(metadata).toBeDefined();
      expect(tool.annotations).toBeDefined();
      expect(tool.annotations).toEqual(expect.objectContaining(
        Object.fromEntries(TOOL_ANNOTATION_KEYS.map((key) => [
          key,
          expect.any(key === "title" ? String : Boolean),
        ])),
      ));
      expect(tool.annotations.title.length).toBeGreaterThan(0);
      expect(tool.annotations.readOnlyHint).toBe(expectedReadOnlyHint(metadata));
      expect(tool.annotations.destructiveHint).toBe(expectedDestructiveHint(metadata));
      expect(tool.annotations.openWorldHint).toBe(metadata.network === true);

      if (typeof metadata.idempotent === "boolean") {
        expect(tool.annotations.idempotentHint).toBe(metadata.idempotent);
      } else {
        expect(tool.annotations).not.toHaveProperty("idempotentHint");
      }
    },
  );

  it("keeps unknown access and side-effect metadata conservative", () => {
    const metadataIncomplete = TOOLS.find(({ name }) => (
      TOOL_METADATA[name].writesFiles === undefined
      && TOOL_METADATA[name].network === undefined
      && TOOL_METADATA[name].sideEffects.length === 0
    ));
    expect(metadataIncomplete).toBeDefined();
    expect(metadataIncomplete.annotations.readOnlyHint).toBe(false);
    expect(metadataIncomplete.annotations.openWorldHint).toBe(false);
  });

  it("marks write tools with explicit destructive side effects", () => {
    const tool = TOOLS.find(({ name }) => name === "forge_anvil_clear");
    expect(tool.annotations.destructiveHint).toBe(true);
  });
});

describe("Guard: MCP annotations never authorize tool use", () => {
  it("only the deterministic snapshot copies annotations, and no module branches on them", () => {
    const testDirectory = dirname(fileURLToPath(import.meta.url));
    const packageRoot = join(testDirectory, "..");
    const productionModules = collectProductionModules(packageRoot);
    const readers = productionModules.filter((filePath) => {
      const source = readFileSync(filePath, "utf8");
      return /(?:\.\s*annotations|\[\s*["']annotations["']\s*\])/.test(source);
    });
    const branchers = productionModules.filter((filePath) => {
      const source = readFileSync(filePath, "utf8");
      return /\b(?:if|while|switch)\s*\([^)]*(?:\.\s*annotations|\[\s*["']annotations["']\s*\])/.test(source)
        || /(?:\.\s*annotations|\[\s*["']annotations["']\s*\])[^\n;{}]*\?(?![?.])/.test(source);
    });
    const snapshotSource = readFileSync(join(packageRoot, "server", "surface.mjs"), "utf8");

    expect(readers).toEqual([join(packageRoot, "server", "surface.mjs")]);
    expect(snapshotSource).toContain("annotations: t.annotations");
    expect(snapshotSource.match(/(?:\.\s*annotations|\[\s*["']annotations["']\s*\])/g)).toHaveLength(1);
    expect(branchers).toEqual([]);
  });
});
