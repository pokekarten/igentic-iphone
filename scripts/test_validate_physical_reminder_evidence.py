import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

from validate_physical_reminder_evidence import METHODS, STAGES, validate

COMMIT = 'a' * 40
BUILD = 'b' * 64
TOKEN = 'c' * 64


def fixture():
    return {'schema': 'igentic.physical.reminder.review.v1', 'environment': 'physical-iphone',
            'synthetic_only': True, 'build_identity': {'source_commit': COMMIT,
            'build_sha256': BUILD, 'method': 'observed-signed-install-and-launch'},
            'stages': [{'stage': stage, 'status': 'PASS', 'source_commit': COMMIT,
                        'build_sha256': BUILD, 'task_token': TOKEN, 'method': method}
                       for stage, method in zip(STAGES, METHODS)],
            'matching_before': 0, 'matching_after': 1, 'write_attempts': 1}


class EvidenceTests(unittest.TestCase):
    def test_consistent_record_is_not_attestation(self):
        self.assertEqual(validate(fixture(), COMMIT, BUILD), {
            'record_consistency': 'PASS', 'physical_attestation': False, 'release_approval': False})

    def test_wrong_expected_source_or_build(self):
        for commit, build in [('d' * 40, BUILD), (COMMIT, 'd' * 64)]:
            with self.assertRaises(ValueError):
                validate(fixture(), commit, build)

    def test_mixed_stages_rejected(self):
        for field, value in [('source_commit', 'd' * 40), ('build_sha256', 'd' * 64),
                             ('task_token', 'd' * 64), ('method', 'native-save'),
                             ('status', 'BLOCKED'), ('status', 'FAIL'), ('status', 'NOT_TESTED')]:
            record = fixture()
            record['stages'][3][field] = value
            with self.subTest(field=field, value=value), self.assertRaises(ValueError):
                validate(record, COMMIT, BUILD)

    def test_missing_repeated_or_reordered_stage(self):
        for stages in (fixture()['stages'][:-1], list(reversed(fixture()['stages'])),
                       [fixture()['stages'][0]] * 4):
            record = fixture()
            record['stages'] = stages
            with self.assertRaises(ValueError):
                validate(record, COMMIT, BUILD)

    def test_no_write_duplicate_or_existing_match(self):
        for field, value in [('write_attempts', 0), ('write_attempts', 2), ('write_attempts', True),
                             ('matching_before', 1), ('matching_after', 0), ('matching_after', 2)]:
            record = fixture()
            record[field] = value
            with self.subTest(field=field, value=value), self.assertRaises(ValueError):
                validate(record, COMMIT, BUILD)

    def test_simulator_or_version_only_is_not_physical_evidence(self):
        for key, value in [('environment', 'simulator'), ('synthetic_only', False)]:
            record = fixture()
            record[key] = value
            with self.assertRaises(ValueError):
                validate(record, COMMIT, BUILD)
        record = fixture()
        record['build_identity']['method'] = 'version-only'
        with self.assertRaises(ValueError):
            validate(record, COMMIT, BUILD)

    def test_extra_fields_and_cli_duplicate_keys_do_not_leak(self):
        record = fixture()
        record['stages'][0]['raw_text'] = 'synthetic-unexported-marker'
        with self.assertRaises(ValueError):
            validate(record, COMMIT, BUILD)
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / 'record.json'
            path.write_text(json.dumps(fixture())[:-1] + ', "schema": "synthetic-unexported-marker"}')
            result = subprocess.run([sys.executable, str(Path(__file__).with_name('validate_physical_reminder_evidence.py')),
                                     str(path), '--expected-commit', COMMIT, '--expected-build-sha256', BUILD],
                                    capture_output=True, text=True, timeout=10)
            self.assertEqual(result.returncode, 1)
            self.assertNotIn('synthetic-unexported-marker', result.stdout + result.stderr)
            self.assertNotIn(TOKEN, result.stdout + result.stderr)


if __name__ == '__main__':
    unittest.main()
