const REDACTION_TOKEN = "[REDACTED]";

const SECRET_PATTERNS = Object.freeze([
  {
    pattern: /-----BEGIN(?: [A-Z0-9]+)? PRIVATE KEY-----[\s\S]*?-----END(?: [A-Z0-9]+)? PRIVATE KEY-----/gi,
  },
  {
    pattern: /\bghp_[A-Za-z0-9]{36,}\b/g,
  },
  {
    pattern: /\bgho_[A-Za-z0-9]{36,}\b/g,
  },
  {
    pattern: /\bsk-[A-Za-z0-9_-]{20,}\b/g,
  },
  {
    pattern: /\bBearer\s+[A-Za-z0-9._-]{20,}\b/gi,
  },
  {
    pattern: /\bxai-[A-Za-z0-9_-]{20,}\b/g,
  },
  {
    pattern: /\bAKIA[A-Z0-9]{16}\b/g,
  },
  {
    pattern:
      /\b(password|passwd|pwd|api[_-]?key|client[_-]?secret|access[_-]?token|refresh[_-]?token|token|secret)\b(\s*[:=]\s*)(?:"[^"]*"|'[^']*'|`[^`]*`|[^\s,;}\]]+)/gi,
    replace: (match, key, separator) => `${key}${separator}"${REDACTION_TOKEN}"`,
  },
]);

/**
 * Redact known credentials, private keys, bearer tokens, and secret-style
 * assignments from one text value.
 */
export function redactText(value) {
  if (typeof value !== "string") return value;
  return SECRET_PATTERNS.reduce((output, entry) => {
    if (entry.replace) return output.replace(entry.pattern, entry.replace);
    return output.replace(entry.pattern, REDACTION_TOKEN);
  }, value);
}

function redactValueInternal(value, seen) {
  if (typeof value === "string") return redactText(value);
  if (!value || typeof value !== "object") return value;
  if (seen.has(value)) return seen.get(value);
  if (value instanceof Date) return new Date(value.getTime());

  const output = Array.isArray(value)
    ? []
    : Object.create(Object.getPrototypeOf(value));
  seen.set(value, output);
  for (const [key, entry] of Object.entries(value)) {
    output[key] = redactValueInternal(entry, seen);
  }
  return output;
}

/**
 * Deeply redact strings in arrays and objects while preserving cycles and
 * leaving primitive values unchanged.
 */
export function redactValue(value) {
  return redactValueInternal(value, new WeakMap());
}
