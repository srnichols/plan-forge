#!/usr/bin/env node

import { resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { redactText, redactValue } from "../redaction.mjs";
import {
  FOUNDRY_API_VERSION,
  FOUNDRY_EXTERNAL_AGENT_FEATURE,
  FoundryAdapterError,
  createFoundryClient,
  foundryUnavailable,
  foundryUrl,
  loadFoundryConfig,
  validateFoundryAgentName,
} from "./client.mjs";

const CWD_EQUALS_PREFIX_LENGTH = 6;

function parseRegisterArgs(args) {
  const options = {
    cwd: process.cwd(),
    dryRun: true,
    apply: false,
  };
  for (let index = 0; index < args.length; index++) {
    const argument = args[index];
    if (argument === "--dry-run") {
      options.dryRun = true;
      options.apply = false;
    } else if (argument === "--apply") {
      options.apply = true;
      options.dryRun = false;
    } else if (argument === "--cwd") {
      if (!args[index + 1]) throw new Error("--cwd requires a value");
      options.cwd = args[++index];
    } else if (argument.startsWith("--cwd=")) {
      options.cwd = argument.slice(CWD_EQUALS_PREFIX_LENGTH);
    } else {
      throw new Error(`Unknown foundry register option '${argument}'`);
    }
  }
  return options;
}

function requireConfiguration(config) {
  if (!config.enabled) {
    throw new FoundryAdapterError(
      "Foundry is disabled. Set foundry.enabled to true before registering.",
      { code: "FOUNDRY_DISABLED" },
    );
  }
  if (!config.projectEndpoint) {
    throw new FoundryAdapterError(
      "foundry.projectEndpoint is required.",
      { code: "FOUNDRY_ENDPOINT_MISSING" },
    );
  }
}

export function buildExternalAgentRequest(config) {
  const encodedName = encodeURIComponent(validateFoundryAgentName(config.agentName));
  const path = `/agents/${encodedName}/versions?api-version=${FOUNDRY_API_VERSION}`;
  return {
    method: "POST",
    path,
    url: foundryUrl(config.projectEndpoint, path),
    headers: {
      Accept: "application/json",
      "Content-Type": "application/json",
      "Foundry-Features": FOUNDRY_EXTERNAL_AGENT_FEATURE,
      Authorization: "Bearer [REDACTED]",
    },
    body: {
      description: config.agentDescription,
      definition: {
        kind: "external",
        otel_agent_id: config.otelAgentId,
      },
    },
  };
}

export async function registerExternalAgent({
  cwd = process.cwd(),
  apply = false,
  dryRun = !apply,
  client = null,
} = {}) {
  try {
    const config = loadFoundryConfig({ cwd });
    requireConfiguration(config);
    const request = buildExternalAgentRequest(config);
    if (dryRun || !apply) {
      return redactValue({
        ok: true,
        status: "DryRun",
        dryRun: true,
        request,
        message: "Registration preview only; no Foundry request was sent.",
      });
    }

    const activeClient = client ?? createFoundryClient({
      projectEndpoint: config.projectEndpoint,
      requestTimeoutMs: config.requestTimeoutMs,
    });
    const agent = await activeClient.request(request.method, request.path, {
      headers: {
        "Foundry-Features": FOUNDRY_EXTERNAL_AGENT_FEATURE,
      },
      body: request.body,
    });
    return redactValue({
      ok: true,
      status: "Registered",
      dryRun: false,
      agent,
      message: `Registered external agent '${config.agentName}'.`,
    });
  } catch (error) {
    return foundryUnavailable(error);
  }
}

export async function runRegisterExternalAgentCli(
  args = process.argv.slice(2),
  { stdout = process.stdout, stderr = process.stderr } = {},
) {
  let options;
  try {
    options = parseRegisterArgs(args);
  } catch (error) {
    stderr.write(`ERROR: ${redactText(error.message)}\n`);
    return { ...options, ok: false, status: "Unavailable", exitCode: 1 };
  }
  const result = await registerExternalAgent(options);
  stdout.write(`${JSON.stringify(redactValue(result))}\n`);
  result.exitCode = result.ok ? 0 : 1;
  return result;
}

const isMain = process.argv[1]
  && resolve(process.argv[1]) === fileURLToPath(import.meta.url);
if (isMain) {
  runRegisterExternalAgentCli().then((result) => {
    process.exitCode = result.exitCode;
  });
}
