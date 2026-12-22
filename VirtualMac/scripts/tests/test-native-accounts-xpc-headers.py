#!/usr/bin/env python3
"""Validate native Accounts option types using a self-owned XPC fixture.

No account objects, native accountsd connections, authentication, or system
modifications occur. A fixed NSError is returned by the fake service.
"""
from pathlib import Path
import json
import subprocess
import sys
import tempfile
import unittest


@unittest.skipUnless(sys.platform == 'darwin', 'requires native macOS Accounts framework')
class NativeAccountsHeaderTests(unittest.TestCase):
    def test_native_interface_preserves_valid_headers_and_rejects_invalid_classes(self):
        root = Path(tempfile.mkdtemp(prefix='virtualmac-accounts-xpc-headers-'))
        binary = root / 'native-accounts-test'
        source = Path(__file__).with_name('native-accounts-xpc-header-test.m')
        built = subprocess.run(['xcrun', 'clang', '-fobjc-arc', '-fblocks', '-Wall', '-Wextra', '-Werror',
            '-fsanitize=address,undefined', '-framework', 'Foundation', str(source), '-o', str(binary)],
            capture_output=True, text=True)
        self.assertEqual(built.returncode, 0, built.stderr)
        tested = subprocess.run([str(binary)], capture_output=True, text=True, timeout=20)
        (root / 'result.json').write_text(tested.stdout)
        (root / 'errors.txt').write_text(tested.stderr)
        self.assertEqual(tested.returncode, 0, tested.stderr)
        result = json.loads(tested.stdout)
        for key in ['nativeMethodABIVerified', 'unsupportedClassNotAllowed', 'anonymousListenerRoundtrip',
                    'nestedSyntheticHeadersPreserved', 'nativeOptionsSanitizerPreservedHeaders',
                    'expectedFixtureErrorReturned', 'invalidInputRejected', 'invalidInputDidNotReachService']:
            self.assertTrue(result[key], key)
        self.assertEqual(result['nativeInterfaceProtocol'], 'ACRemoteAccountStoreProtocol')
        self.assertEqual(result['nativeAccountsdConnections'], 0)
        self.assertEqual(result['accountObjectsCreated'], 0)
        self.assertFalse(result['authenticationPerformed'])
        self.assertFalse(result['transportFailure'])


if __name__ == '__main__':
    unittest.main()
