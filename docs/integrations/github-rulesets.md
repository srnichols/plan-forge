# GitHub Rulesets for Plan Forge

> Verified against GitHub documentation on 2026-12-07.

Plan Forge's own action verifies a PR's changed paths and hardened plan at the
repository boundary. GitHub rulesets provide complementary governance: they
control who can push, which checks must pass, and which reviewers must approve.
Use the action and a ruleset together; neither is a replacement for the other.

## 1. Restrict file paths

GitHub's **Restrict file paths** rule is part of a **push ruleset**. It blocks
direct pushes whose commits include matching paths. The current documentation
does not label this rule as Preview, so it is treated as generally available.
Push rulesets can be created for private or internal repositories and also apply
to the repository's fork network. The path rule accepts up to 200 `fnmatch`
patterns, each up to 200 characters, and supports allowed exceptions.

This distinction matters: restrict-file-paths is not a per-branch rule and is
not available as the same control on a public or user-owned repository. For a
public repository, use the required-check recipe below and protect the branch
with review requirements instead of trying to recreate a push rule.

Suggested restricted patterns for a governed Plan Forge installation:

```text
.github/hooks/**/*
docs/plans/**/*
```

Add narrow allowed exceptions only for roles or generated files that are
supposed to be updated. If teams need ordinary feature branches for changes
under `docs/plans/`, do not use a push ruleset for that path: the rule is
repository-wide, not target-branch-specific. Use required reviewers and the
Plan Forge action for that workflow.

Keep bypass permissions as narrow as practical. Bypass on a push ruleset is
inherited across the repository's fork network; use repository administrators
and dedicated release/service identities rather than a broad team.

## 2. Require reviewers by path

For organization-owned repositories, a branch ruleset can add **Required
reviewers**. The rule selects one or more teams, an approval count from 0 to 10,
and `.gitignore`-style path patterns. Teams must have write access for their
approval to count. The current docs do not label this rule as Preview; it is
unavailable on user-owned repositories because there are no organization
teams.

Example policy:

| Team | Patterns | Approvals |
|------|----------|-----------|
| Platform maintainers | `.github/hooks/**` | 1 |
| Plan owners | `docs/plans/**` | 1 |

Patterns are evaluated in order, and a leading `!` negates an earlier match.
Prefer a small number of broad owner patterns over many overlapping entries.
Pair this with `CODEOWNERS` when you also want review requests and ownership
visibility; the required-reviewers ruleset is what makes the approval a merge
gate.

## 3. Require the Plan Forge action

In the branch ruleset, enable **Require status checks to pass before merging**
and select the exact workflow check name emitted by the repository. The check
must have reported recently before GitHub offers it in the selector. For a
strict gate, also enable **Require branches to be up to date before merging**.

Example workflow:

```yaml
name: Plan Forge

on:
  pull_request:

jobs:
  validate:
    name: Plan Forge Validate
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
        with:
          fetch-depth: 0

      - uses: srnichols/plan-forge-validate@v1
        with:
          scope-check: true
          base-ref: origin/${{ github.base_ref }}
```

The default action behavior remains unchanged unless `scope-check: true` is
set. When enabled, the action:

1. reads the plan from `plan` or `.forge/active-plan`;
2. diffs `base-ref...HEAD`;
3. checks changed paths against the plan's Scope Contract and Forbidden list;
4. enforces `scope.enforce`, including `scope.allowExtra`;
5. verifies the stored `lockHash`; and
6. writes a Markdown job summary.

For `fail-on-warnings: true`, a `warn` scope result fails the overall action.

## 4. Require pull requests and signed commits

For protected development branches, enable:

- **Require a pull request before merging**;
- **Require signed commits**;
- the required-reviewers rule for governed paths;
- the Plan Forge status check.

Required signed commits is currently documented without a Preview label.
Remember that GitHub checks all commits introduced by the pull request's test
merge. Unsigned commits on the head branch can block a squash merge even if the
final squash commit would be signed by GitHub. Contributors must sign or
rewrite their head commits before merge.

The action check and required reviewers do not authorize bypass. Grant bypass
to the smallest practical set, and prefer a pull-request-only bypass for actors
that need emergency recovery.

## 5. Optional Copilot pull-request approval

GitHub currently marks **additional approval for unattributed Copilot pull
requests** as a public preview. When enabled, a pull request opened by Copilot
without a person attribution requires one extra approval beyond the configured
count. Review the maturity label before making it a mandatory enterprise
policy.

## Sources

- [Available rules for rulesets](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/managing-rulesets/available-rules-for-rulesets)
- [Creating rulesets for a repository](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/managing-rulesets/creating-rulesets-for-a-repository)
- [Status checks](https://docs.github.com/en/pull-requests/reference/status-checks)
