#!/usr/bin/env python3
"""Tests AMSAppStoreAgentCompat.h redirector over real anonymous NSXPCListener."""
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest


@unittest.skipUnless(sys.platform == "darwin", "requires macOS Foundation/NSXPC")
class AppStoreAgentRedirectTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.root = Path(tempfile.mkdtemp(prefix="virtualmac-appstoreagent-test-"))
        cls.clean_env = {
            k: v for k, v in os.environ.items()
            if not k.startswith("DYLD_") and not k.startswith("VM_")
        }
        cls.binary = cls.root / "fixture"
        subprocess.run(
            ["xcrun", "clang", "-fobjc-arc", "-fblocks", "-Wall", "-Wextra", "-Werror",
             "-Wno-unused-function", "-fsanitize=address,undefined",
             "-framework", "Foundation",
             str(Path(__file__).with_name("appstoreagent-redirect-test.m")),
             "-o", str(cls.binary)],
            check=True, capture_output=True, text=True,
        )
        cls.bad_abi = cls.root / "bad-abi"
        subprocess.run(
            ["xcrun", "clang", "-fobjc-arc", "-fblocks", "-Wall", "-Wextra", "-Werror",
             "-Wno-unused-function", "-DVM_APPSTOREAGENT_TEST_BAD_ABI=1",
             "-fsanitize=address,undefined", "-framework", "Foundation",
             str(Path(__file__).with_name("appstoreagent-redirect-test.m")),
             "-o", str(cls.bad_abi)],
            check=True, capture_output=True, text=True,
        )
        cls.native_binary = cls.root / "native-xpc"
        subprocess.run(
            ["xcrun", "clang", "-fobjc-arc", "-fblocks", "-Wall", "-Wextra", "-Werror",
             "-Wno-unused-function", "-fsanitize=address,undefined",
             "-framework", "Foundation",
             str(Path(__file__).with_name("native-appstoreagent-xpc-test.m")),
             "-o", str(cls.native_binary)],
            check=True, capture_output=True, text=True,
        )

    def run_case(self, mode):
        log_path = self.root / f"{mode}.log"
        if log_path.exists():
            log_path.unlink()
        exe = self.bad_abi if mode == "bad-abi" else self.binary
        result = subprocess.run(
            [str(exe), mode, str(log_path)],
            env=self.clean_env, capture_output=True, text=True, timeout=10,
        )
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("PASS ", result.stdout)

    def test_deliver_authenticate_redirects_to_storeuid(self):
        self.run_case("deliver-ok")

    def test_present_authenticate_redirects_to_storeuid(self):
        self.run_case("present-ok")

    def test_remote_error_is_propagated_once(self):
        self.run_case("remote-error")

    def test_connection_invalidation_finishes_once_with_error(self):
        self.run_case("invalidate")

    def test_disable_env_keeps_original_path(self):
        self.run_case("disabled")

    def test_store_identity_off_keeps_original_path(self):
        self.run_case("store-off")

    def test_non_request_or_nil_falls_through(self):
        self.run_case("non-request")

    def test_bad_abi_rejected_before_hooking(self):
        self.run_case("bad-abi")

    def test_native_apple_ams_request_and_result_over_isuiservice(self):
        result = subprocess.run(
            [str(self.native_binary)],
            env=self.clean_env, capture_output=True, text=True, timeout=10,
        )
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("PASS native Apple", result.stdout)


if __name__ == "__main__":
    unittest.main()
