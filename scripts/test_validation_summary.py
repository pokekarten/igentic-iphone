"""Regression tests for the preflight's repository-file boundary."""
import subprocess
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import validation_summary as summary


class ValidationSummaryTests(unittest.TestCase):
    def test_zip_ignores_dependencies_but_flags_source(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            deps = root / 'plugins' / 'node_modules' / 'jose'
            deps.mkdir(parents=True)
            (deps / 'generate_secret.js').write_text('library')
            (deps / 'empty.md').write_text('')
            with patch.object(summary, 'ROOT', root):
                self.assertTrue(summary.check_forbidden_paths().ok)
                self.assertTrue(summary.check_markdown_nonempty().ok)
                (root / 'private_key.txt').write_text('synthetic')
                (root / 'empty.md').write_text('')
                self.assertFalse(summary.check_forbidden_paths().ok)
                self.assertFalse(summary.check_markdown_nonempty().ok)

    def test_git_includes_tracked_ignored_paths(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            subprocess.run(['git', 'init', '-q', str(root)], check=True)
            (root / '.gitignore').write_text('node_modules/\n')
            deps = root / 'node_modules'
            deps.mkdir()
            (deps / 'generate_secret.js').write_text('dependency')
            with patch.object(summary, 'ROOT', root):
                self.assertTrue(summary.check_forbidden_paths().ok)
                subprocess.run(['git', '-C', str(root), 'add', '-f', 'node_modules/generate_secret.js'], check=True)
                self.assertFalse(summary.check_forbidden_paths().ok)


if __name__ == '__main__':
    unittest.main()
