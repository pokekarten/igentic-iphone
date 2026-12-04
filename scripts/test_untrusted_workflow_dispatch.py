#!/usr/bin/env python3
"""Guard against dispatching repository code with ambient workflow privileges."""
from __future__ import annotations

import os
import subprocess
import tempfile
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]


class UntrustedWorkflowDispatchTests(unittest.TestCase):
    def test_privileged_or_artifact_workflows_are_not_dispatchable_on_arbitrary_refs(self) -> None:
        for relative in (
            ".github/workflows/repo-audit.yml",
            ".github/workflows/control-dashboard.yml",
            ".github/workflows/pr-change-scope.yml",
        ):
            with self.subTest(workflow=relative):
                text = (ROOT / relative).read_text(encoding="utf-8")
                self.assertNotRegex(text, r"(?m)^  workflow_dispatch:")

    def test_offline_source_export_workflow_runs_only_for_pull_requests(self) -> None:
        text = (ROOT / ".github/workflows/repo-audit.yml").read_text(encoding="utf-8")
        trigger_block = text.split("permissions:", 1)[0]
        self.assertIn("on:\n  pull_request:\n", trigger_block)
        self.assertNotRegex(trigger_block, r"(?m)^  (schedule|push|repository_dispatch):")

    def test_dashboard_reads_the_exact_event_sha_without_pr_ref_fallbacks(self) -> None:
        text = (ROOT / ".github/workflows/control-dashboard.yml").read_text(encoding="utf-8")
        self.assertIn('git fetch --no-tags --depth=1 origin "${GITHUB_SHA}"', text)
        self.assertIn('test "$(git rev-parse FETCH_HEAD)" = "${GITHUB_SHA}"', text)
        self.assertNotIn("github.event.pull_request.number", text)
        self.assertNotIn('pull/${PR_NUMBER}/merge', text)

    def run_checkout_fixture(self, relative: str, scenario: str, event: str) -> tuple[int, bool]:
        text = (ROOT / relative).read_text(encoding="utf-8")
        checkout = text.split("        run: |\n", 1)[1].split("\n      - name:", 1)[0]
        checkout = "\n".join(line[10:] for line in checkout.splitlines())
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            git = root / "git"
            git.write_text('''#!/bin/bash
set -eu
case "$1" in
  fetch)
    if [[ "$*" == *"$GITHUB_SHA"* && "$SCENARIO" == unavailable ]]; then exit 1; fi
    ;;
  rev-parse)
    if [[ "$SCENARIO" == wrong ]]; then printf '%040d\\n' 1; else echo "$GITHUB_SHA"; fi
    ;;
  checkout) touch "$CHECKOUT_MARKER" ;;
esac
''', encoding="utf-8")
            git.chmod(0o755)
            marker = root / "checkout"
            env = dict(os.environ, PATH=f"{root}:{os.environ['PATH']}",
                       GITHUB_SHA="a" * 40, GITHUB_REPOSITORY="example/repo",
                       GITHUB_EVENT_NAME=event, GITHUB_REF_NAME="main", PR_NUMBER="123",
                       GITHUB_WORKSPACE=tmp, SCENARIO=scenario, CHECKOUT_MARKER=str(marker))
            result = subprocess.run(["bash", "-c", checkout], cwd=tmp, env=env,
                                    capture_output=True, text=True, timeout=10)
            return result.returncode, marker.exists()

    def test_exact_checkout_rejects_missing_or_wrong_revision(self) -> None:
        for path, event in ((".github/workflows/swift.yml", "push"),
                            (".github/workflows/workflow-lint.yml", "pull_request")):
            for scenario in ("unavailable", "wrong"):
                with self.subTest(path=path, scenario=scenario):
                    code, checked_out = self.run_checkout_fixture(path, scenario, event)
                    self.assertNotEqual(code, 0)
                    self.assertFalse(checked_out)

    def test_exact_checkout_accepts_matching_revision(self) -> None:
        for path, event in ((".github/workflows/swift.yml", "push"),
                            (".github/workflows/workflow-lint.yml", "pull_request")):
            with self.subTest(path=path):
                self.assertEqual(self.run_checkout_fixture(path, "exact", event), (0, True))

    def test_offline_source_artifact_is_same_repository_pull_request_only(self) -> None:
        text = (ROOT / ".github/workflows/repo-audit.yml").read_text(encoding="utf-8")
        self.assertEqual(text.count("if: github.event_name == 'pull_request' && github.event.pull_request.head.repo.full_name == github.repository"), 2)
        self.assertIn("SOURCE_SHA: ${{ github.event.pull_request.head.sha }}", text)
        self.assertIn("name: igentic-offline-source-${{ github.run_id }}", text)
        self.assertNotIn("github.event.pull_request.head.sha || github.sha", text)


if __name__ == "__main__":
    unittest.main()
