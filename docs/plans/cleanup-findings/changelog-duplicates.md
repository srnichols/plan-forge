# CHANGELOG Duplicate Version Audit

> **Policy:** Phase-63 D10 (`D10@r1`)
> **Audited:** 2026-12-08
> **Guard:** `node scripts/audit/changelog-duplicate-versions.mjs`

## Baseline

The audit currently recognizes 17 historical duplicate release headings. The
release manager owns the later decision about which copy is canonical; this
report-only guard must not rewrite or delete those historical entries.

| Version | Occurrences | Copies byte-identical | Disposition |
|---|---:|---:|---|
| 3.24.1 | 2 | yes | Baseline |
| 3.24.0 | 2 | yes | Baseline |
| 3.23.0 | 2 | yes | Baseline |
| 3.22.4 | 2 | yes | Baseline |
| 3.22.3 | 2 | yes | Baseline |
| 3.22.2 | 2 | yes | Baseline |
| 3.22.1 | 2 | yes | Baseline |
| 3.22.0 | 2 | yes | Baseline |
| 3.21.0 | 2 | yes | Baseline |
| 3.20.0 | 2 | yes | Baseline |
| 3.19.0 | 2 | yes | Baseline |
| 3.18.1 | 2 | no | Baseline; release-manager review required |
| 3.18.0 | 2 | yes | Baseline |
| 3.17.0 | 2 | no | Baseline; release-manager review required |
| 3.13.0 | 2 | no | Baseline; release-manager review required |
| 2.65.0 | 2 | no | Baseline; release-manager review required |
| 2.29.0 | 2 | no | Baseline; the latter heading is marked planned |

## Gate behavior

- Exit `0` when every duplicate has at most the occurrence count committed in
  `BASELINE_DUPLICATE_COUNTS`.
- Exit `1` when a new version is duplicated or an existing duplicate gains an
  additional heading.
- Never modifies `CHANGELOG.md`.
- Removing or consolidating a historical duplicate is allowed, but release
  history cleanup is a separate release-manager task, not Phase-63.
