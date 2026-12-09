# Copilot SDK v2 Migration

> Verified 2026-12-08 against the Microsoft SDK migration guide and the npm
> registry. This is the evidence for Phase-63 Decision D8.

## Decision

Plan Forge keeps `@github/copilot-sdk` as its default dependency in this slice.
The compatibility seam prefers `@microsoft/copilot-sdk` only when that package is
installed, otherwise it preserves the v1 path. Replacing the default dependency
is a separate, owner-approved change.

The original Phase-63 assumption named v2.0.1 as current. Re-verification found
`@microsoft/copilot-sdk` v2.0.10 current and `@github/copilot-sdk` v1.0.34 still
published but explicitly deprecated.

## Current package evidence

| Evidence | Value on 2026-12-08 |
|---|---|
| New npm package | `@microsoft/copilot-sdk` 2.0.10 |
| Deprecated npm package | `@github/copilot-sdk` 1.0.34 |
| Node engine | `^20.19.0 || >=22.12.0` |
| Plan Forge engine | `>=22.12.0` |
| SDK protocol | 4 |
| Main v2 package unpacked | 5,317,961 bytes |
| Windows x64 runtime unpacked | 230,283,264 bytes (~219.6 MiB) |
| Linux x64 glibc runtime unpacked | 247,507,430 bytes (~236.0 MiB) |

Only the matching operating-system and CPU runtime package is installed through
optional dependencies. The v2 package's main JavaScript code is comparatively
small; the native runtime is the material install-size change. The 2026-12-08
engine remains compatible with Plan Forge's existing Node floor, so the
dependency swap does not require another Node-floor increase.

## Breaking changes relevant to Plan Forge

### Runtime ownership and client construction

V2 hosts the native runtime in process by default. Plan Forge deliberately opts
out because the orchestrator requires a separately owned runtime lifetime:

```js
new CopilotClient({
  mode: "coding-agent",
  runtime: RuntimeConnection.forSpawnedStdio({
    workingDirectory: cwd,
  }),
  github: { useLoggedInUser: true },
  clientInfo,
});
```

V2 requires an explicit client `mode`. The old `copilot-cli` mode is renamed to
`coding-agent`; the behavior is unchanged. `RuntimeConnection.forStdio` is
renamed to `forSpawnedStdio`, and process working-directory configuration moves
from the client root to the spawned connection. V2 and its bundled runtime must
be upgraded together because SDK protocol 4 is negotiated with the runtime.

### Session option migration

| Existing Plan Forge input | V2 SDK option |
|---|---|
| `onPermissionRequest` | `permissions.onRequest` |
| `onEvent` | `events.onEvent` |
| `useLoggedInUser` on the client | `github.useLoggedInUser` |
| Client `workingDirectory` | Spawned runtime `workingDirectory` |
| Session `model` | Session-root `model` |
| Session `workingDirectory` | Session-root `workingDirectory` |
| `autoTier` | Session-root `autoTier` |
| `sessionId` on create | Create-root `sessionId` |

The adapter preserves these v1 options exactly when it loads
`@github/copilot-sdk`. On v2 it creates the nested option groups and normalizes
v2 event or permission envelopes before invoking the worker's v1-shaped
callbacks. Ordinary v2 events still expose the same `{ type, data }` session
shape, so the worker's output and token extraction remain unchanged.

On v2 resume, callbacks and runtime-only configuration must be supplied again
after a runtime restart. The adapter rebuilds the option groups on every create
or resume call.

### Providers

V2 no longer accepts the singular session `provider` option. Providers and model
definitions move under `inference.providers` and `inference.models`, use named
connections, and select canonical `provider/id` model names. CAPI routing is
controlled independently by `github.capi.enabled`.

Plan Forge does not enable this path in the compatibility slice. Existing BYOK
worker behavior remains on the direct-API route: the default SDK session factory
declines a provider and lets `worker-spawn` fall back to the direct API.
Implementing named v2 provider connections is part of the separate default
dependency follow-up, not a transparent compatibility conversion.

### Events and permissions

The v2 permission callback remains a two-argument handler receiving the
permission request and invocation context, but it is installed at
`permissions.onRequest`. Omission leaves requests pending; the compatibility
seam therefore always installs Plan Forge's existing deliberate permission
handler for worker sessions.

The session events consumed by Plan Forge (`assistant.message`,
`assistant.message_delta`, and `assistant.usage`) retain their persisted event
format. V2 removes duplicated sub-agent `parentToolCallId` fields from several
events and replaces `tool.execution_partial_result` with
`tool.shell_output`; neither is consumed by the SDK worker's telemetry or output
reducers, so the adapter does not reinterpret those events.

## Compatibility seam delivered in this slice

1. Import `@microsoft/copilot-sdk` lazily. If it is genuinely absent, try
   `@github/copilot-sdk`.
2. Do not hide a broken v2 installation behind a v1 fallback. Only package-not-
   found errors trigger fallback.
3. Fail with `SDK_NOT_INSTALLED` and both package names when neither is
   available.
4. Build an explicit v2 `coding-agent` / spawned-stdio client and nested
   session options.
5. Preserve the old v1 client option, create option, resume argument, event
   callback, and permission callback shapes.
6. Normalize compatible v2 callback envelopes into the established worker
   shape.
7. Expose `describeSdkPackage()` with `{ package, version, deprecated }`.
   Diagnostics are informational; no behavior depends on that result.
8. Use the same adapter for slice sessions and live model discovery.

The package loader and `describeSdkPackage()` do not run at module startup.
`scripts/sync-copilot-pricing.mjs` is intentionally left on the currently
declared v1 dependency until the default package swap.

## Files in the default-dependency swap

### Updated by the compatibility slice

| File | Change |
|---|---|
| `pforge-mcp/orchestrator/copilot-sdk-adapter.mjs` | Lazy package selection, option normalization, diagnostics |
| `pforge-mcp/orchestrator/sdk-worker.mjs` | Uses the adapter behind `_defaultCreateSession` |
| `pforge-mcp/orchestrator/copilot-live-models.mjs` | Uses adapter-created clients |
| `pforge-mcp/tests/sdk-compat-seam.test.mjs` | V1/V2 fake-client and source guards |
| `docs/research/copilot-sdk-v2-migration.md` | Migration evidence and release checklist |

### Required when the owner approves the default swap

| File | Required work |
|---|---|
| `pforge-mcp/package.json` | Replace the dependency with `@microsoft/copilot-sdk` at an approved range |
| `pforge-mcp/package-lock.json` | Replace v1 packages and platform runtimes with the v2 set |
| `scripts/sync-copilot-pricing.mjs` | Resolve and load the v2 package through the adapter |
| `pforge-mcp/capabilities/schemas.mjs` | Rename the default dependency in `routing.copilotSdk` help |
| `scripts/release/release-checks.json` | Replace the release dependency assertion |
| `pforge-mcp/orchestrator/worker-spawn.mjs` | Update active dependency wording |
| `pforge-mcp/tests/sdk-default-routing.test.mjs` | Update active dependency wording and real-route checks |
| `pforge-mcp/tests/dependency-advisory-floors.test.mjs` | Reassess the v1-specific zod override evidence |
| `scripts/benchmark/sdk-parity.mjs` | Label the v2 package in benchmark evidence |
| `CHANGELOG.md` and release notes | Describe the dependency/runtime-size change and migration |

Historical plans and changelog entries that accurately describe the v1 release
remain historical and should not be rewritten.

## Go/no-go checklist for the default swap

- [ ] The project owner separately approves the `package.json` dependency swap.
- [ ] The selected v2 version and matching runtime support every CI platform.
- [ ] Install review accepts the matching native runtime package size and starts
      cleanly without a runtime download.
- [ ] Node and package engine checks continue to pass at Node 22.12.
- [ ] The real v2 SDK passes the Slice 15 fake-client and regression suites.
- [ ] A real signed-in session proves create, pinned create, resume, permission
      denial, timeout cleanup, token extraction, and output parity.
- [ ] `copilot-live-models.mjs` and the pricing sync return the same model and
      billing fields consumed by the routing registry.
- [ ] BYOK remains on the direct-API route and is never sent through the removed
      singular v2 `provider` option.
- [ ] `package-lock.json` contains no `@github/copilot-sdk` runtime package for
      the default installation.
- [ ] The release notes call out the v2 platform-runtime size and the
      intentionally separate-process hosting choice.
- [ ] A clean install, `server.mjs --check`, the focused SDK suites, and the
      full test sweep pass.

No-go conditions include a protocol/runtime mismatch, missing platform assets,
an install policy that rejects the native package footprint, changed permission
semantics, or non-byte-compatible v1 fallback behavior.

## Rollback

1. Keep `routing.copilotSdk: "off"` as the immediate operator rollback to use the
   existing Copilot CLI spawn route.
2. Revert the follow-up dependency and lockfile commit to `@github/copilot-sdk`.
3. Remove the v2 package from the environment. The compatibility seam then
   selects v1 with the original client and session option shapes.
4. If both v1 and v2 are present and v2 is broken, remove v2 rather than relying
   on fallback; broken installed v2 packages fail explicitly by design.
5. Re-run the SDK compatibility gate and a real session parity check before
   restoring `routing.copilotSdk: "prefer"`.

## Sources

- [SDK v2 breaking changes](https://github.com/microsoft/copilot-sdk/blob/main/docs/v2-breaking-changes.md)
- [Node.js SDK package engines and install behavior](https://github.com/microsoft/copilot-sdk/blob/main/nodejs/README.md)
- [`@microsoft/copilot-sdk` 2.0.10 registry metadata](https://registry.npmjs.org/@microsoft%2Fcopilot-sdk/2.0.10)
- [Windows x64 runtime package metadata](https://registry.npmjs.org/@microsoft%2Fcopilot-sdk-win32-x64/2.0.10)
- [Linux x64 runtime package metadata](https://registry.npmjs.org/@microsoft%2Fcopilot-sdk-linux-x64/2.0.10)
- [`@github/copilot-sdk` 1.0.34 registry metadata](https://registry.npmjs.org/@github%2Fcopilot-sdk/1.0.34)
