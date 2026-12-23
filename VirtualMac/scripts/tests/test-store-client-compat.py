#!/usr/bin/env python3
"""Actual Store caller adapter with fake native tasks and loopback provider."""
import base64
import contextlib
import os
from pathlib import Path
import plistlib
import socket
import struct
import subprocess
import tempfile
import threading
import unittest


@contextlib.contextmanager
def provider(mode):
    token = os.urandom(32)
    calls, errors = [], []
    stop = threading.Event()
    with socket.socket() as listener:
        listener.bind(('127.0.0.1', 0)); listener.listen(4); listener.settimeout(.1)
        def read(peer, count):
            result = bytearray()
            while len(result) < count:
                part = peer.recv(count-len(result))
                if not part: raise OSError('incomplete request')
                result.extend(part)
            return bytes(result)
        def serve():
            while not stop.is_set():
                try: peer, _ = listener.accept()
                except socket.timeout: continue
                except OSError: return
                try:
                    with peer:
                        peer.settimeout(2)
                        request = read(peer, 33)
                        if request != token + b'S': errors.append('wrong authenticated operation'); continue
                        calls.append('S')
                        if mode == 'provider-error': continue
                        mid = base64.b64encode(bytes(range(60))).decode()
                        otp = base64.b64encode(bytes(range(24))).decode()
                        if mode == 'bad-base64': mid = '!'*80
                        if mode == 'bad-length': otp = otp[:-1]
                        if mode == 'bad-control': mid = mid[:-1]+'\n'
                        if mode == 'cancel-before': stop.wait(.1)
                        body = plistlib.dumps({'storeEnabled':True,'storeHeaders':{'X-Apple-AMD-M':mid,'X-Apple-AMD':otp}}, fmt=plistlib.FMT_BINARY)
                        peer.sendall(struct.pack('>I',len(body))+body)
                except OSError: pass
        worker=threading.Thread(target=serve,daemon=True);worker.start()
        yield {'VM_INDEPENDENT_IDENTITY_PORT':str(listener.getsockname()[1]),'VM_INDEPENDENT_IDENTITY_TOKEN':token.hex()},calls,errors
        stop.set();worker.join(3)
        if worker.is_alive(): errors.append('provider did not stop')


class StoreClientTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.root=Path(tempfile.mkdtemp(prefix='virtualmac-store-client-test-'));cls.binary=cls.root/'fixture'
        subprocess.run(['xcrun','clang','-fobjc-arc','-fblocks','-Wall','-Wextra','-Werror','-Wno-unused-function',
                        '-fsanitize=address,undefined','-framework','Foundation',str(Path(__file__).with_name('store-client-compat-test.m')),'-o',str(cls.binary)],check=True,capture_output=True)
        cls.bad_abi_binary=cls.root/'bad-abi-fixture'
        subprocess.run(['xcrun','clang','-fobjc-arc','-fblocks','-Wall','-Wextra','-Werror','-Wno-unused-function',
                        '-DVM_STORE_CLIENT_TEST_BAD_ABI=1','-fsanitize=address,undefined','-framework','Foundation',
                        str(Path(__file__).with_name('store-client-compat-test.m')),'-o',str(cls.bad_abi_binary)],check=True,capture_output=True)
    def run_case(self,mode,expected_calls):
        with provider(mode) as (configuration,calls,errors):
            environment={k:v for k,v in os.environ.items() if not k.startswith('DYLD_')};environment.update(configuration)
            result=subprocess.run([str(self.bad_abi_binary if mode=='bad-abi' else self.binary),mode],env=environment,capture_output=True,text=True,timeout=5)
            self.assertEqual(result.returncode,0,result.stdout+result.stderr)
        self.assertFalse(errors,errors)
        if mode=='cancel-before':self.assertLessEqual(len(calls),1)
        else:self.assertEqual(len(calls),expected_calls)
    def test_real_apple_promise_forwards_result_error_and_cancellation(self):
        binary=self.root/'native-promise-test'
        subprocess.run(['xcrun','clang','-fobjc-arc','-fblocks','-Wall','-Wextra','-Werror','-Wno-unused-function',
                        '-fsanitize=address,undefined','-framework','Foundation',str(Path(__file__).with_name('native-store-client-promise-test.m')),'-o',str(binary)],check=True,capture_output=True)
        result=subprocess.run([str(binary)],capture_output=True,text=True,timeout=5)
        self.assertEqual(result.returncode,0,result.stdout+result.stderr)
    def test_valid_headers_and_native_result(self):self.run_case('success',1)
    def test_reentrant_same_task_keeps_scoped_copy_and_one_provider_request(self):self.run_case('nested',1)
    def test_original_error_preserved(self):self.run_case('native-error',1)
    def test_original_exception_restores_scope(self):self.run_case('native-throw',1)
    def test_bad_base64_fails_closed(self):self.run_case('bad-base64',1)
    def test_bad_length_fails_closed(self):self.run_case('bad-length',1)
    def test_control_characters_fail_closed(self):self.run_case('bad-control',1)
    def test_provider_error_no_borrowed_identity(self):self.run_case('provider-error',1)
    def test_disabled_stays_native(self):self.run_case('disabled',0)
    def test_nil_account_stays_native(self):self.run_case('nil-account',0)
    def test_unknown_native_abi_is_rejected_before_provider_or_hooks(self):self.run_case('bad-abi',0)
    def test_non_store_account_stays_native(self):self.run_case('non-store',0)
    def test_cancel_before_does_not_authenticate(self):self.run_case('cancel-before',0)
    def test_cancel_after_cancels_native_promise(self):self.run_case('cancel-after',1)


if __name__=='__main__':unittest.main()
