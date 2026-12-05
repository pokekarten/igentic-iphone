# Validation Summary Script

The dependency-free preflight at scripts/validation_summary.py checks required
paths, obvious sensitive-file names, empty Markdown and the workflow inventory.
It does **not** execute builds or tests. Run it alongside the canonical checks:

```bash
python3 scripts/validate_repo_structure.py
python3 scripts/validation_summary.py
cd ios && swift test
cd ios && swift build
```

In a Git checkout it reviews tracked and non-ignored files (including tracked
files inside ignored directories). In a source ZIP it excludes known local
build/cache/dependency directories. This is a conservative path-name preflight,
not a content leak scanner or proof of a clean Git index. It does not read
secrets, call services, invoke models or perform app/device actions.

The summary reports PASS/FAIL for each preflight check, prints the canonical
commands and an evidence template, and returns nonzero on any failed check.
Only separately observed Swift/CI results may be recorded as build/test passes.
