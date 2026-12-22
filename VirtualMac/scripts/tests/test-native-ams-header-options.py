#!/usr/bin/env python3
"""Test Apple-native AMS option/request handling without accounts or network.

This fixture validates request construction and secure serialization only.
It does not claim AuthKit results can deliver these options to accountsd.
"""
from pathlib import Path
import json
import subprocess
import sys
import tempfile
import unittest


@unittest.skipUnless(sys.platform == 'darwin', 'requires macOS native AMS plugin')
class NativeAMSHeaderTests(unittest.TestCase):
    def test_legacy_option_reaches_native_request_without_authentication(self):
        root = Path(tempfile.mkdtemp(prefix='virtualmac-native-ams-options-'))
        binary = root / 'native-options-test'
        source = Path(__file__).with_name('native-ams-header-options-test.m')
        build = subprocess.run(['xcrun', 'clang', '-arch', 'arm64e', '-fobjc-arc', '-fblocks',
            '-Wall', '-Wextra', '-Werror', '-framework', 'Foundation', str(source), '-o', str(binary)],
            capture_output=True, text=True)
        self.assertEqual(build.returncode, 0, build.stderr)
        result = subprocess.run([str(binary)], capture_output=True, text=True, timeout=15)
        (root / 'result.json').write_text(result.stdout)
        (root / 'errors.txt').write_text(result.stderr)
        self.assertEqual(result.returncode, 0, result.stderr)
        evidence = json.loads(result.stdout)
        for key in ['nativeRequestConstructorExecuted', 'legacyOptionsAndRequestPreserved',
                    'secureArchivePreservedHeaders', 'invalidHeaderRejected', 'nativeAccountStoreOptionsPreserved']:
            self.assertTrue(evidence[key], key)
        for key in ['networkRequests', 'accountObjectsCreated', 'credentialsRead', 'systemProcessesModified']:
            self.assertEqual(evidence[key], 0, key)
        self.assertFalse(evidence['nativeAuthenticationResultBridgeProven'])


if __name__ == '__main__':
    unittest.main()
