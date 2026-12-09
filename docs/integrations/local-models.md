# Local OpenAI-Compatible Models

Plan Forge can use an existing OpenAI-compatible local server for bounded
review, analysis, and quorum dry-run work. Select the provider by prefixing the
model name with `local/`, for example `local/qwen2.5-coder:7b`.

Local models are never slice-execution workers. The direct API path has no tool
loop or filesystem access, and Plan Forge rejects `local/*` for code-writing
roles before making a request. Quorum members may use local models only for
reviewer or `quorum-dry-run` roles.

## Configuration

| Environment variable | Default | Purpose |
|---|---:|---|
| `PFORGE_LOCAL_BASE_URL` | `http://127.0.0.1:11434/v1` | OpenAI-compatible API base URL |
| `PFORGE_LOCAL_API_KEY` | unset | Optional bearer key |
| `PFORGE_LOCAL_TIMEOUT_MS` | `300000` | Per-request timeout, allowing for first-load latency |

The base URL must use `http:` or `https:` and must not embed credentials.
Plan Forge posts to `<base>/chat/completions` with non-streaming chat
completions. It omits `Authorization` when no key is configured.

Provider-reported token usage is retained when present. Unreported usage is
recorded as `null`, not zero. Plan Forge records local provider cost as zero
because no metered model API is involved; this does not include the operator's
hardware, power, hosting, or infrastructure costs.

Do not put the API key in a plan or tracked configuration. Keep it in the
environment or `.forge/secrets.json`. Plan Forge does not log request bodies or
credentials.

## Ollama

Ollama's OpenAI-compatible endpoint commonly uses the Plan Forge default base
URL. After starting Ollama and installing the desired model locally, choose
the installed model through the `local/<model>` prefix.

If Ollama is bound to another interface or port, set `PFORGE_LOCAL_BASE_URL` to
that server's `/v1` endpoint. Plan Forge does not install or start Ollama.

## Microsoft Foundry Local

Foundry Local is supported through the same generic endpoint; Plan Forge does
not depend on the Foundry Local SDK.

The Foundry Local endpoint may use a dynamically assigned port. Resolve that
port for the current local service and set `PFORGE_LOCAL_BASE_URL` before
running Plan Forge. Foundry Local is intended as a single-user local service,
not as a shared multi-user inference server.

## Failure behavior

Invalid base URLs, connection failures, and timeouts are reported as
failures/unavailability rather than successful zero-cost work. A local provider
does not change the default model route and is used only when a model is
explicitly named with the `local/` prefix.
