import asyncio
import importlib.util
import sys
from types import SimpleNamespace
from pathlib import Path
import unittest
import tempfile
from unittest.mock import AsyncMock, MagicMock, patch

spec = importlib.util.spec_from_file_location('system_shortcut_probe',
    Path(__file__).resolve().parents[1] / 'scripts' / 'system-shortcut-probe.py')
probe = importlib.util.module_from_spec(spec)
spec.loader.exec_module(probe)

def row(ref, label, role='button', action='tap'):
    return [ref, action, role, label, '']

class TestSystemShortcut(unittest.TestCase):
    def test_only_unique_app_group_in_apps_section(self):
        library = row('a', 'Mediathek', 'heading', 'read')
        apps = row('b', 'Apps', 'heading', 'read')
        igentic = row('c', 'iGentic')
        self.assertEqual(probe.app_group_target([library, apps, igentic], 'iGentic'), 'c')
        for wrong in [[library, igentic, apps], [library, apps, igentic, igentic],
                      [apps, igentic], [library, apps, row('d', 'Folder', 'heading','read'), igentic]]:
            self.assertIsNone(probe.app_group_target(wrong, 'iGentic'))

    def test_status_requires_group_and_registered_siblings(self):
        heading = row('a', 'iGentic', 'heading', 'read')
        status = row('b', probe.TITLE, 'generic')
        siblings = [row('c', 'Check Local AI', 'generic'), row('d', 'iPhone Status', 'generic')]
        self.assertEqual(probe.status_target([heading, status, *siblings], 'iGentic'), 'b')
        for wrong in [[status, *siblings], [heading,status], [heading,status,status,*siblings],
                      [heading,row('b',probe.TITLE,'generic','read'),*siblings]]:
            self.assertIsNone(probe.status_target(wrong, 'iGentic'))

    def test_journal_requires_exact_schema_and_fresh_distinct_completion(self):
        x = {'schema':1,'id':'11111111-1111-4111-8111-111111111111','createdAt':1000,'stage':'finished'}
        before = probe.valid_journal(x)
        after = probe.valid_journal({**x,'id':'22222222-2222-4222-8222-222222222222','createdAt':1005})
        start=probe.REFERENCE_DATE+1004
        end=start+5
        self.assertTrue(probe.fresh_completion(before,after,start,end))
        self.assertTrue(probe.fresh_completion(None,after,start,end))
        self.assertFalse(probe.fresh_completion(before,before,start,end))
        self.assertFalse(probe.fresh_completion(before,{**after,'stage':'awaitingFinish'},start,end))
        self.assertFalse(probe.fresh_completion(before,{**after,'createdAt':0},start,end))
        self.assertFalse(probe.fresh_completion(before,{**after,'createdAt':99999},start,end))
        for bad in [{**x,'schema':True},{**x,'id':'x'},{**x,'createdAt':float('nan')},
                    {**x,'stage':'unknown'},{**x,'extra':'private'}]:
            with self.assertRaises((ValueError,TypeError)):
                probe.valid_journal(bad)

    def test_freshness_rejects_pre_dispatch_and_clock_rollback(self):
        x = {'schema': 1, 'id': '11111111-1111-4111-8111-111111111111',
             'createdAt': 1000, 'stage': 'finished'}
        before = probe.valid_journal(x)
        after = probe.valid_journal({**x, 'id': '22222222-2222-4222-8222-222222222222',
                                     'createdAt': 1005})
        start = probe.REFERENCE_DATE + 1004
        end = start + 5
        self.assertTrue(probe.fresh_completion(before, after, start, end))
        for label, baseline, result, began, ended in (
            ('pre-dispatch', before, {**after, 'createdAt': 1003}, start, end),
            ('post-observation', before, {**after, 'createdAt': 1010}, start, end),
            ('older-than-baseline', {**before, 'createdAt': 1006}, after, start, end),
            ('unresolved-baseline', {**before, 'stage': 'readAttempted'}, after, start, end),
            ('clock-rollback', before, after, end, start),
        ):
            with self.subTest(case=label):
                self.assertFalse(probe.fresh_completion(baseline, result, began, ended))

    def test_pre_dispatch_baseline_must_still_match(self):
        before = {'id': '11111111-1111-4111-8111-111111111111',
                  'createdAt': 1000, 'stage': 'finished'}
        for changed in (None, {**before, 'stage': 'readAttempted'},
                        {**before, 'id': '22222222-2222-4222-8222-222222222222'},
                        {**before, 'createdAt': 1001}):
            with self.subTest(changed=changed), patch.object(probe, 'journal', return_value=changed):
                with self.assertRaisesRegex(ValueError, 'baselineChanged'):
                    probe.confirm_baseline('synthetic', 'private', before)
        with patch.object(probe, 'journal', return_value=before):
            self.assertEqual(probe.confirm_baseline('synthetic', 'private', before), before)
        with patch.object(probe, 'journal', return_value=None):
            self.assertIsNone(probe.confirm_baseline('synthetic', 'private', None))

    def test_navigation_drift_stops_before_status_tap(self):
        baseline = {'id': '11111111-1111-4111-8111-111111111111',
                    'createdAt': 1000, 'stage': 'finished'}
        library = [row('a', 'Mediathek', 'heading', 'read'),
                   row('b', 'Apps', 'heading', 'read'), row('group', 'iGentic')]
        group = [row('c', 'iGentic', 'heading', 'read'), row('status', probe.TITLE),
                 row('d', 'Check Local AI'), row('e', 'iPhone Status')]
        def observation(items):
            return {'ok': True, 'rows': '\n'.join('|'.join(item) for item in items)}
        ax = SimpleNamespace(refresh=AsyncMock(side_effect=[observation(library), observation(group)]),
                             observed=SimpleNamespace(root=(100,)), refs={'group': (100,), 'status': (100,)},
                             checked_point=AsyncMock(return_value=(1, 2)))
        connection = SimpleNamespace(transport='Wi-Fi', hid_available=True, accessibility=ax,
                                     touch_service=AsyncMock(), tap=AsyncMock())
        context = MagicMock()
        context.__aenter__ = AsyncMock(return_value=connection)
        context.__aexit__ = AsyncMock(return_value=False)
        adapter = SimpleNamespace(open_connection=lambda device: context, units=lambda value: value)
        state = dict(probe.STATE)
        with patch.dict(sys.modules, {'oiu.coredevice': adapter}), \
                patch.object(probe, 'STATE', state), \
                patch.object(probe, 'app', return_value={'name': 'iGentic'}), \
                patch.object(probe, 'system_pid', return_value=100), \
                patch.object(probe.subprocess, 'run', return_value=SimpleNamespace(returncode=0)), \
                patch.object(probe, 'journal', side_effect=[baseline, {**baseline, 'stage': 'readAttempted'}]), \
                patch.object(probe.asyncio, 'sleep', new=AsyncMock()):
            with self.assertRaisesRegex(ValueError, 'baselineChanged'):
                asyncio.run(probe.probe('synthetic', 'private'))
        self.assertEqual(connection.tap.await_count, 1)  # app group navigation only
        self.assertTrue(state['nativeShortcutVisible'])
        self.assertFalse(state['baselineKnown'])
        self.assertFalse(state['inputAttempted'])
        self.assertFalse(state['freshFinishedJournal'])

    def test_journal_rejects_duplicate_members_before_dispatch(self):
        wire = '{"schema":1,"id":"11111111-1111-4111-8111-111111111111","createdAt":1000,"stage":"finished"}'
        ambiguous = [
            wire.replace('"stage":"finished"', '"stage":"readAttempted","stage":"finished"'),
            wire.replace('"stage":"finished"', '"st\\u0061ge":"awaitingFinish","stage":"finished"'),
            wire.replace('"id":', '"id":"22222222-2222-4222-8222-222222222222","id":'),
            wire.replace('"createdAt":1000', '"createdAt":0,"createdAt":1000'),
        ]
        with tempfile.TemporaryDirectory() as folder:
            for payload in [*ambiguous, wire]:
                def fake_core(device, args, folder):
                    if args[0] == 'info':
                        return {'files': [{}]}
                    Path(args[args.index('--destination') + 1]).write_text(payload)
                    return {}
                with self.subTest(payload=payload), patch.object(probe, 'core', side_effect=fake_core):
                    if payload == wire:
                        self.assertEqual(probe.journal('synthetic', folder)['stage'], 'finished')
                    else:
                        with self.assertRaisesRegex(ValueError, 'invalidJournal'):
                            probe.journal('synthetic', folder)

if __name__ == '__main__':
    unittest.main()
