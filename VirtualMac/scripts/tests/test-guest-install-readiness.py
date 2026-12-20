#!/usr/bin/env python3
"""Exercise actual host-generated desktop guard and ACK policy in fixtures."""
from pathlib import Path
import json
import os
import re
import subprocess
import tempfile
import unittest

SOURCE = Path(__file__).resolve().parents[2] / 'vz/host/VZGuestTools.m'


def function(name):
    text = SOURCE.read_text()
    match = re.search(r'static (?:NSString \*|BOOL )' + name + r'\([^\n]*\)\n\{\n(.*?)\n\}', text, re.S)
    if not match:
        raise AssertionError('missing production function: ' + name)
    return match.group(0)


class ReadinessTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.root = Path(tempfile.mkdtemp(prefix='virtualmac-readiness-test-'))
        source = cls.root / 'production-policy.m'
        source.write_text('#import <Foundation/Foundation.h>\n#include <stdio.h>\n' +
                          function('VZGuestToolsDesktopGuard') + '\n' +
                          function('VZGuestToolsAcknowledgementMatches') + '\n' + r'''
int main(int argc, const char **argv) { @autoreleasepool {
    if (argc == 1) { puts(VZGuestToolsDesktopGuard().UTF8String); return 0; }
    if (argc != 4) return 64;
    return VZGuestToolsAcknowledgementMatches(@(argv[1]), @(argv[2]), @(argv[3])) ? 0 : 1;
} }
''')
        cls.binary = cls.root / 'policy'
        subprocess.run(['xcrun', 'clang', '-fno-objc-arc', '-Wall', '-Wextra', '-Werror',
                        '-framework', 'Foundation', str(source), '-o', str(cls.binary)], check=True)
        cls.guard = subprocess.check_output([str(cls.binary)], text=True)
        for name, body in {
            'stat': 'printf "%s\\n" "$FIXTURE_UID"',
            'id': 'printf "%s\\n" "$FIXTURE_USER"',
            'launchctl': 'test "$FIXTURE_GUI" = 1',
        }.items():
            path = cls.root / name
            path.write_text('#!/bin/sh\n' + body + '\n')
            path.chmod(0o755)
        cls.guard = cls.guard.replace('/usr/bin/stat', str(cls.root / 'stat')).replace(
            '/usr/bin/id', str(cls.root / 'id')).replace('/bin/launchctl', str(cls.root / 'launchctl')).replace(
            '/var/db/.AppleSetupDone', str(cls.root / 'setup'))

    def guarded(self, uid, user='testuser', gui=True, setup=True):
        setup_path = self.root / 'setup'
        if setup:
            setup_path.touch()
        elif setup_path.exists():
            setup_path.rename(self.root / 'setup-kept')
        result = subprocess.run(['/bin/sh', '-c', self.guard + 'echo CODE_INSTALL_REACHED'],
                                env=dict(os.environ, FIXTURE_UID=str(uid), FIXTURE_USER=user,
                                         FIXTURE_GUI='1' if gui else '0'), capture_output=True, text=True)
        return result

    def test_system_console_users_cannot_install(self):
        for uid in ('', 'invalid', 0, 88, 248):
            result = self.guarded(uid)
            self.assertEqual(result.returncode, 75)
            self.assertNotIn('CODE_INSTALL_REACHED', result.stdout)

    def test_gui_and_setup_required_for_real_user(self):
        for gui, setup in ((False, True), (True, False)):
            self.assertEqual(self.guarded(501, gui=gui, setup=setup).returncode, 75)
        self.assertEqual(self.guarded(501).returncode, 0)

    def test_system_named_user_rejected(self):
        for user in ('root', '_mbsetupuser', 'loginwindow'):
            self.assertEqual(self.guarded(501, user=user).returncode, 75)

    def test_old_code_cannot_ack_new_configuration(self):
        cases = [('new-token\n281-old', 'new-token', '285-new', 1),
                 ('new-token', 'new-token', '285-new', 1),
                 ('old-token\n285-new', 'new-token', '285-new', 1),
                 ('new-token\n285-new', 'new-token', '285-new', 0)]
        for text, token, build, expected in cases:
            result = subprocess.run([str(self.binary), text, token, build])
            self.assertEqual(result.returncode, expected)

    def test_all_three_paths_use_guard_and_failure_keeps_old_config(self):
        text = SOURCE.read_text()
        self.assertGreaterEqual(text.count('VZGuestToolsDesktopGuard()'), 3)
        failed = text.split('if (!installed) {', 1)[1].split('installed guest payload build', 1)[0]
        self.assertNotIn('@[@"-c", update]', failed)
        self.assertIn('completion(NO)', failed)
        self.assertIn('gGuestPayloadRepairAttempts++;', text)
        self.assertNotIn('if (attempt >= kGuestToolsMaxRepairAttempts)', text)


if __name__ == '__main__':
    unittest.main()
