#!/usr/bin/env python3
"""Run production logging helpers with burst/concurrency/filesystem failures.

Temporary files only; no injection, accounts, identity or service operations.
"""
from pathlib import Path
import subprocess
import tempfile

source = Path(__file__).with_name('account-diagnostic-log-test.m')
with tempfile.TemporaryDirectory(prefix='virtualmac-log-regression-') as temporary:
    root = Path(temporary)
    executable = root / 'test'
    subprocess.run(['xcrun', 'clang', '-fobjc-arc', '-fblocks', '-Wall', '-Wextra',
                    '-Werror', '-fsanitize=address,undefined', '-framework', 'Foundation',
                    str(source), '-o', str(executable)], check=True)
    subprocess.run([str(executable), str(root / 'events.log')], check=True, timeout=20)
