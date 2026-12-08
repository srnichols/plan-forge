import { describe, expect, it } from "vitest";

import { redactText, redactValue } from "../redaction.mjs";

const CANARIES = [
  `ghp_${"A".repeat(40)}`,
  `gho_${"B".repeat(40)}`,
  `sk-${"C".repeat(32)}`,
  `Bearer ${"D".repeat(40)}`,
  `xai-${"E".repeat(32)}`,
  `AKIA${"F".repeat(16)}`,
  `password=${"P".repeat(24)}`,
  `api_key: "${"K".repeat(24)}"`,
  [
    "-----BEGIN PRIVATE KEY-----",
    "MIIEvQIBADANBgkqhkiG9w0BAQEFAASCBKcw",
    "private-key-material-canary",
    "-----END PRIVATE KEY-----",
  ].join("\n"),
];

describe("redactText", () => {
  it.each(CANARIES)("redacts a planted secret canary in text", (canary) => {
    const output = redactText(`prefix ${canary} suffix`);
    expect(output).not.toContain(canary);
    expect(output).toContain("[REDACTED]");
  });

  it("is idempotent for already-redacted content", () => {
    expect(redactText("[REDACTED]")).toBe("[REDACTED]");
  });

  it("leaves non-string values unchanged", () => {
    expect(redactText(null)).toBeNull();
    expect(redactText(42)).toBe(42);
  });
});

describe("redactValue", () => {
  it("redacts nested strings in arrays and objects without mutating the source", () => {
    const source = {
      token: "not the only secret field",
      nested: [
        { credential: CANARIES[0] },
        `headers: ${CANARIES[3]}`,
        7,
        null,
      ],
    };

    const output = redactValue(source);
    const serialized = JSON.stringify(output);

    for (const canary of [CANARIES[0], CANARIES[3]]) {
      expect(serialized).not.toContain(canary);
      expect(JSON.stringify(source)).toContain(canary);
    }
    expect(serialized).toContain("[REDACTED]");
    expect(output).not.toBe(source);
    expect(output.nested).not.toBe(source.nested);
  });

  it("does not expose a secret through a circular object", () => {
    const source = { value: CANARIES[4] };
    source.self = source;

    const output = redactValue(source);
    expect(output.value).toBe("[REDACTED]");
    expect(output.self).toBe(output);
  });
});
