#!/usr/bin/env python3
"""Compile the actual exit adapters with harmless fixture originals.

Does not call real exit/clean-exit, inject a process, or operate on accounts.
"""
from pathlib import Path
import re
import subprocess
import tempfile
import unittest

SOURCE = Path(__file__).resolve().parents[2] / 'vz/guest/SEPBridgeCompat.m'


def function(name):
    source = SOURCE.read_text()
    start = re.search(r'static (?:BOOL|void) ' + name + r'\([^\n]*\) \{', source)
    if not start:
        raise AssertionError('missing production function ' + name)
    depth = 1
    index = start.end()
    while depth:
        depth += (source[index] == '{') - (source[index] == '}')
        index += 1
    return source[start.start():index]


class ExitScopeTests(unittest.TestCase):
    def test_only_enabled_akd_pins_clean_and_zero_exit(self):
        prefix = r'''
#import <Foundation/Foundation.h>
#include <string.h>
#include <stdio.h>
static BOOL sepAkdPinActive;
static const char *processName;
static int normalCleanCalls, normalExitCalls, normalRawExitCalls, pinnedEvents, lastStatus;
static const char *fixtureName(void) { return processName; }
#define getprogname fixtureName
static void xpc_transaction_exit_clean(void) { normalCleanCalls++; }
static void fixtureExit(int status) { normalExitCalls++; lastStatus=status; }
static void fixtureRawExit(int status) { normalRawExitCalls++; lastStatus=status; }
static void sepLog(NSString *event, NSDictionary *fields) {
    (void)event; (void)fields; pinnedEvents++;
}
#define exit(status) do { fixtureExit(status); return; } while (0)
#define _exit(status) do { fixtureRawExit(status); return; } while (0)
'''
        suffix = r'''
#undef exit
#undef _exit
#define CHECK(x) do { if (!(x)) { fprintf(stderr,"FAIL line %d\n",__LINE__); return 1; } } while (0)
int main(void) { @autoreleasepool {
    const char *other[] = {"App Store","AMPLibraryAgent","gamecontrolleragentd","accountsd","git",NULL};
    for (unsigned i=0; i<sizeof(other)/sizeof(other[0]); i++) {
        processName=other[i]; sepAkdPinActive=YES;
        int before=normalCleanCalls; sepExitCleanNoop(); CHECK(normalCleanCalls==before+1);
        before=normalExitCalls; sepExitBlock0(0); CHECK(normalExitCalls==before+1 && lastStatus==0);
        before=normalRawExitCalls; sepRawExitBlock0(0); CHECK(normalRawExitCalls==before+1 && lastStatus==0);
    }
    CHECK(pinnedEvents==0);
    processName="akd"; sepAkdPinActive=NO;
    int clean=normalCleanCalls, exited=normalExitCalls, rawExited=normalRawExitCalls;
    sepExitCleanNoop(); sepExitBlock0(0); sepRawExitBlock0(0);
    CHECK(normalCleanCalls==clean+1 && normalExitCalls==exited+1 && normalRawExitCalls==rawExited+1);
    sepAkdPinActive=YES; clean=normalCleanCalls; exited=normalExitCalls; rawExited=normalRawExitCalls;
    sepExitCleanNoop(); sepExitBlock0(0); sepRawExitBlock0(0);
    CHECK(normalCleanCalls==clean && normalExitCalls==exited && normalRawExitCalls==rawExited && pinnedEvents==3);
    sepExitBlock0(17); CHECK(normalExitCalls==exited+1 && lastStatus==17);
    sepRawExitBlock0(19); CHECK(normalRawExitCalls==rawExited+1 && lastStatus==19);
    puts("PASS unrelated processes and disabled akd retain normal exit; enabled akd idle pin only");
    return 0;
} }
'''
        source = prefix + '\n'.join(function(name) for name in
                                     ('sepIsAkd','sepExitCleanNoop','sepExitBlock0','sepRawExitBlock0')) + suffix
        with tempfile.TemporaryDirectory(prefix='virtualmac-exit-scope-') as temporary:
            path = Path(temporary)
            (path/'test.m').write_text(source)
            subprocess.run(['xcrun','clang','-fobjc-arc','-fblocks','-Wall','-Wextra','-Werror',
                            '-fsanitize=address,undefined','-framework','Foundation',
                            str(path/'test.m'),'-o',str(path/'test')],check=True)
            result = subprocess.run([str(path/'test')],capture_output=True,text=True,timeout=10)
            self.assertEqual(result.returncode,0,result.stderr)
            self.assertIn('PASS unrelated processes',result.stdout)

    def test_real_sepbridge_dylib_flushes_piped_stdout_on_exit(self):
        with tempfile.TemporaryDirectory(prefix='virtualmac-sep-pipe-') as temporary:
            path = Path(temporary)
            dylib = path / 'SEPBridgeCompat.dylib'
            subprocess.run([
                'xcrun', 'clang', '-dynamiclib', '-fobjc-arc', '-arch', 'arm64',
                '-mmacosx-version-min=14.0', '-framework', 'Foundation',
                '-framework', 'Security', '-framework', 'CoreFoundation',
                '-lobjc', str(SOURCE), '-o', str(dylib)
            ], check=True)
            helper_src = r'''
#include <stdio.h>
#include <stdlib.h>
static void on_exit_cb(void) { printf("atexit-flushed\n"); }
int main(void) {
    atexit(on_exit_cb);
    printf("piped-stdout-flushed\n");
    exit(0);
}
'''
            (path / 'helper.c').write_text(helper_src)
            helper = path / 'helper'
            subprocess.run(['xcrun', 'clang', '-arch', 'arm64', str(path / 'helper.c'), '-o', str(helper)], check=True)
            env = {'PATH': '/usr/bin:/bin', 'DYLD_INSERT_LIBRARIES': str(dylib)}
            res = subprocess.run([str(helper)], capture_output=True, text=True, env=env, timeout=10)
            self.assertEqual(res.returncode, 0, res.stderr)
            self.assertEqual(res.stdout, 'piped-stdout-flushed\natexit-flushed\n')


if __name__ == '__main__':
    unittest.main()
