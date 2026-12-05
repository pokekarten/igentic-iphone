"""Offline regression tests for the current-tree acceptance entrypoint."""
import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path


RUNNER = Path(__file__).with_name('test-integrated-iphone-acceptance.sh')


class IntegratedAcceptanceRunnerTests(unittest.TestCase):
    def run_fixture(self, *, opt_in='0', outcome='reviewed', opt_out='skipped (explicit opt-in required)'):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / 'scripts').mkdir()
            (root / 'ios').mkdir()
            (root / 'bin').mkdir()
            shutil.copyfile(RUNNER, root / 'scripts' / RUNNER.name)
            for name in ('validate_repo_structure.py', 'validate_ios27_baseline.py', 'validation_summary.py'):
                (root / 'scripts' / name).write_text('pass\n')
            swift = root / 'bin' / 'swift'
            swift.write_text('''#!/bin/bash
set -eu
if [[ "$1" == test ]]; then exit 0; fi
[[ "$IGENTIC_RUN_LOCAL_REMINDER_DRAFT_PROBE" == 0 ]] || exit 91
if [[ "$IGENTIC_RUN_LOCAL_MODEL_PROBE" == 0 ]]; then
  printf '%s\\n' "LOCAL_MODEL_PROBE=$OPT_OUT"
else
  echo "LOCAL_MODEL_PROBE=$OUTCOME"
fi
''')
            swift.chmod(0o755)
            env = dict(os.environ, PATH=f'{root / "bin"}:{os.environ["PATH"]}',
                       IGENTIC_RUN_LOCAL_MODEL_PROBE=opt_in,
                       IGENTIC_RUN_LOCAL_REMINDER_DRAFT_PROBE='1',
                       IGENTIC_RUN_SIGNED_SIMULATOR_TEST='0', OUTCOME=outcome, OPT_OUT=opt_out)
            return subprocess.run(['bash', str(root / 'scripts' / RUNNER.name)],
                                  cwd=root, env=env, text=True, capture_output=True, timeout=30)

    def test_zip_default_does_not_infer_or_require_git(self):
        result = self.run_fixture()
        self.assertEqual(result.returncode, 0, result.stderr + result.stdout)
        self.assertIn('INTEGRATED_DEFAULT_MODEL_INFERENCE=skipped', result.stdout)
        self.assertIn('INTEGRATED_ACCEPTANCE=passed', result.stdout)
        self.assertNotIn('INTEGRATED_LOCAL_MODEL_PROBE=reviewed', result.stdout)

    def test_requested_unavailable_model_cannot_pass(self):
        for outcome in ('modelUnavailable', 'generationFailed', 'inputRejected'):
            with self.subTest(outcome=outcome):
                result = self.run_fixture(opt_in='1', outcome=outcome)
                self.assertNotEqual(result.returncode, 0)
                self.assertNotIn('INTEGRATED_ACCEPTANCE=passed', result.stdout)

    def test_duplicate_or_conflicting_opt_in_cannot_pass(self):
        for outcome in ('reviewed\nLOCAL_MODEL_PROBE=generationFailed',
                        'generationFailed\nLOCAL_MODEL_PROBE=reviewed',
                        'reviewed\nLOCAL_MODEL_PROBE=reviewed'):
            with self.subTest(outcome=outcome):
                result = self.run_fixture(opt_in='1', outcome=outcome)
                self.assertNotEqual(result.returncode, 0)
                self.assertNotIn('INTEGRATED_ACCEPTANCE=passed', result.stdout)

    def test_duplicate_or_conflicting_opt_out_cannot_pass(self):
        skipped = 'skipped (explicit opt-in required)'
        for outcome in (skipped + '\nLOCAL_MODEL_PROBE=reviewed',
                        'reviewed\nLOCAL_MODEL_PROBE=' + skipped,
                        skipped + '\nLOCAL_MODEL_PROBE=' + skipped):
            with self.subTest(outcome=outcome):
                result = self.run_fixture(opt_out=outcome)
                self.assertNotEqual(result.returncode, 0)
                self.assertNotIn('INTEGRATED_ACCEPTANCE=passed', result.stdout)

    def test_requested_reviewed_model_can_pass(self):
        result = self.run_fixture(opt_in='1')
        self.assertEqual(result.returncode, 0, result.stderr + result.stdout)
        self.assertIn('INTEGRATED_LOCAL_MODEL_PROBE=reviewed', result.stdout)


if __name__ == '__main__':
    unittest.main()
