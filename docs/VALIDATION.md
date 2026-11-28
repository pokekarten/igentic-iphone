# Validation

This document defines what counts as a verified repository state for `pokekarten/igentic-iphone`.

The goal is to make validation reproducible for contributors, ChatGPT GitHub-Connector work, Codex Draft PRs and real-device testers.

## Required validation commands

Run these commands from the repository root unless noted otherwise:

```bash
python3 scripts/validate_repo_structure.py
python3 scripts/validation_summary.py
cd ios && swift test
cd ios && swift build
```

`python3 scripts/validation_summary.py` is a read-only preflight helper. It does not replace the canonical checks; it only makes the validation path easier to copy into PRs and comments.

A task that claims to complete Issue #1 or any validation-gated milestone must record the exact result of all four commands.

## GitHub Actions validation

The canonical CI workflow is:

- `.github/workflows/ci-phase-0-validation.yml`

It must run on:

- pull requests,
- pushes to `main`.

Manual dispatch is disabled for this workflow; rerun the existing exact-ref CI run instead.

For a PR to be treated as merge-ready, the equivalent CI checks must be green on the PR head or PR merge ref. For `main` to be treated as clean, the same workflow must have a successful run on the current `main` commit.

## Offline source acquisition

A successful Repo Audit run on a same-repository pull request exports
`igentic-offline-source-<run ID>` for seven days. The archive manifest identifies
the exact PR head SHA. Manual dispatch is disabled so this artifact cannot be
created from an arbitrary selected branch.
The inner `source.zip` contains only the tracked tree of the exact PR head
(not the synthetic PR merge ref), local build products, untracked data or Git
history. It is not a content/privacy scanner:
tracked files must already satisfy the public repository policy. The exporter checks
all archived paths, blob hashes and executable modes against Git before upload;
unsupported symlinks, submodules and export-filtered files fail closed.
`source-manifest.json` records the source commit, Git tree, file count and
archive SHA-256. Verify the artifact digest from the reviewed GitHub run,
then compare the manifest's commit/tree against GitHub and check the inner
archive digest before extracting. The standard-library restore helper performs
these checks and reconstructs the Git tree before writing any file:

```bash
python3 scripts/restore_offline_source.py /path/to/artifact.zip \
  --sha256 <artifact-digest> --source <commit-sha> --tree <tree-sha> \
  --output /path/to/new-source-directory
```

Use the helper from a previously reviewed source checkout, and obtain the
expected identities independently from GitHub. An exported source archive is not a signed
app, nor does it mean all CI checks for its source head passed. The separate
npm artifact remains bound to its lockfile and platform.

## CI case coverage

The case-classification workflow is:

- `.github/workflows/pr-change-scope.yml`

It classifies pull requests so reviewers can tell which checks are expected for the exact change type. Documentation changes are still allowed to trigger CI. That is intentional: docs can define validation contracts, contributor rules and project state.

| Change case | Required evidence before merge or closure |
| --- | --- |
| Any pull request | PR Change Scope, Pull Request Quality, Repo Audit and Phase 0 CI Validation are green. |
| Documentation-only change | Docs Consistency is green when docs, README, templates or project-state files are touched. Phase 0 CI remains the baseline confidence check. |
| Workflow change | Workflow Lint is green and PR Change Scope confirms workflow files were intentionally changed. |
| Swift / iOS code change | Phase 0 CI Validation is green, including repo structure, Swift build and Swift tests. |
| Script / automation change | Repo Audit and Phase 0 CI Validation are green. The change must not introduce destructive automation unless explicitly scoped. |
| Forbidden local artifact | PR Change Scope must fail until the artifact is removed. |
| Latest `main` validation | Phase 0 CI Validation must succeed on the current `main` commit before Issue #1 is closed. |

## What counts as passing

A validation report is complete only when it records:

| Check | Required evidence |
| --- | --- |
| Repo structure | The repo-structure validation command exits 0 |
| Validation summary | The summary helper runs successfully |
| Swift tests | The Swift test command exits 0 |
| Swift build | The Swift build command exits 0 |
| CI | GitHub Actions workflow conclusion is `success` for the relevant commit |
| Change-scope classification | PR Change Scope identifies the expected change buckets and does not report forbidden artifacts |

The exact command list remains the fenced command block above.

## What does not count as passing

Do not mark validation complete when:

- commands were only proposed but not executed,
- checks passed on an older commit,
- checks passed only before a merge but not on the current `main` commit when `main` validation is the task,
- the environment could not run Swift and no CI evidence exists,
- a docs-only PR skipped review of docs consistency,
- a workflow PR skipped workflow lint,
- failure output is hidden or summarized as "probably fine".

## Documentation rules

When validation is run, update `PROJECT_STATE.md` with:

- date,
- commit or branch checked,
- exact command list,
- pass/fail result for each command,
- CI run IDs or links when available,
- any remaining blockers.

Update `docs/CHATGPT_NEXT_TASK.md` with the next safe task after validation.

## Issue #1 closure rule

Issue #1 may be closed only after all required validation commands are executed and documented, either locally or by GitHub Actions, for the relevant current repository state.

If any required check fails, keep Issue #1 open and document the smallest safe next fix.

## Safety boundary

Validation work must remain documentation and verification focused. It must not introduce runtime capabilities, external integrations or real user data.

Validation should only prove that the existing safety-first repository is structurally sound and buildable.
