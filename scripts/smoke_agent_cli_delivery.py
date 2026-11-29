#!/usr/bin/env python3
"""Exercise actual CLI output failure on Linux /dev/full, using synthetic data.

Usage: python3 scripts/smoke_agent_cli_delivery.py /path/to/iGenticAgentCLI
"""
import argparse
import json
from pathlib import Path
import subprocess
import tempfile
import unittest
import uuid


@unittest.skipUnless(Path('/dev/full').exists(), 'requires /dev/full')
class AgentCLIDeliverySmoke(unittest.TestCase):
    binary: Path
    note = b'Budget 42\nRaum Zeder\n'

    def setUp(self):
        temp = tempfile.TemporaryDirectory(prefix='igentic-delivery-')
        self.addCleanup(temp.cleanup)
        root = Path(temp.name)
        self.workspace = root / 'notes'
        self.state = root / 'state'
        self.workspace.mkdir(mode=0o700)
        self.state.mkdir(mode=0o700)
        (self.workspace / 'a.txt').write_bytes(self.note)

    def tearDown(self):
        self.assertEqual(list(self.workspace.iterdir()), [self.workspace / 'a.txt'])
        self.assertEqual((self.workspace / 'a.txt').read_bytes(), self.note)

    def invoke(self, *args, data='', fail_delivery=False):
        command = [str(self.binary), *map(str, args)]
        if fail_delivery:
            with open('/dev/full', 'wb') as sink:
                return subprocess.run(command, input=data, text=True, stdout=sink,
                                      stderr=subprocess.PIPE, timeout=20)
        return subprocess.run(command, input=data, text=True, capture_output=True, timeout=20)

    def jobs(self):
        return json.loads((self.state / 'evidence-queue.json').read_text())['jobs']

    def test_single_report_detects_failed_delivery(self):
        result = self.invoke('report', self.workspace, 'literal', 'Budget', fail_delivery=True)
        self.assertEqual(result.returncode, 5)
        self.assertIn('delivery failed', result.stderr)
        self.assertNotIn('completed=authorize', result.stderr)
        self.assertNotIn('Budget 42', result.stderr)
        success = self.invoke('report', self.workspace, 'literal', 'Budget')
        self.assertEqual(success.returncode, 0)
        self.assertIn('[a:1] Budget 42', success.stdout)

    def test_queue_delivery_failure_retains_completion_and_blocks_replay(self):
        a = self.invoke('queue-add', self.state)
        b = self.invoke('queue-add', self.state)
        self.assertEqual((a.returncode, b.returncode), (0, 0))
        first, second = [line.stdout.split()[0].removeprefix('id=') for line in (a, b)]
        uuid.UUID(first); uuid.UUID(second)
        result = self.invoke('queue-run', self.state, first, self.workspace, 'literal', 'Budget', fail_delivery=True)
        self.assertEqual(result.returncode, 5)
        self.assertIn('delivery failed', result.stderr)
        before = self.jobs()
        self.assertEqual([j['status'] for j in before], ['completed', 'pending'])
        replay = self.invoke('queue-run', self.state, first, self.workspace, 'literal', 'Budget')
        self.assertEqual(replay.returncode, 4)
        self.assertEqual(replay.stdout, '')
        self.assertEqual(self.jobs(), before)
        next_result = self.invoke('queue-run', self.state, second, self.workspace, 'literal', 'Raum')
        self.assertEqual(next_result.returncode, 0)
        self.assertIn('[a:2] Raum Zeder', next_result.stdout)

    def test_batch_delivery_failure_stops_before_second_job(self):
        payload = json.dumps([{'mode': 'literal', 'query': 'Budget'}, {'mode': 'literal', 'query': 'Raum'}])
        result = self.invoke('queue-submit', self.state, self.workspace, data=payload, fail_delivery=True)
        self.assertEqual(result.returncode, 4)
        self.assertIn('Batch stopped', result.stderr)
        self.assertEqual([job['status'] for job in self.jobs()], ['completed', 'pending'])


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('binary', type=Path)
    args = parser.parse_args()
    AgentCLIDeliverySmoke.binary = args.binary.resolve(strict=True)
    unittest.main(argv=[__file__], verbosity=2)
