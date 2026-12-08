import { describe, expect, it } from "vitest";
import { readFileSync, readdirSync } from "node:fs";
import { join, resolve } from "node:path";

const HOOKS_DIR = resolve(import.meta.dirname, "..", "..", "templates", ".github", "hooks");
const CONFIG_FILES = readdirSync(HOOKS_DIR)
  .filter((name) => name.endsWith(".json"))
  .sort();

describe("shipped Copilot hook configuration contract", () => {
  it.each(CONFIG_FILES)("%s is a Copilot-compatible hook file", (name) => {
    const config = JSON.parse(readFileSync(join(HOOKS_DIR, name), "utf8"));

    expect(config.version).toBe(1);
    expect(config.hooks).toBeTypeOf("object");
    expect(Array.isArray(config.hooks)).toBe(false);
    for (const [event, entries] of Object.entries(config.hooks)) {
      expect(Array.isArray(entries), `${event} must be an array`).toBe(true);
      for (const entry of entries) {
        expect(entry).toBeTypeOf("object");
        expect(entry.type === undefined || entry.type === "command", event).toBe(true);
        expect(
          entry.bash || entry.powershell || entry.command,
          `${event} command entry needs bash, powershell, or command`,
        ).toBeTruthy();
      }
    }
  });

  it("ships the PreCommit chain separately", () => {
    const config = JSON.parse(readFileSync(
      join(HOOKS_DIR, "plan-forge", "precommit.json"),
      "utf8",
    ));
    expect(Array.isArray(config.chain)).toBe(true);
    expect(config.chain.length).toBeGreaterThanOrEqual(1);
    expect(config.chain[0]).toMatchObject({ name: "master-reject", type: "builtin" });
  });
});
