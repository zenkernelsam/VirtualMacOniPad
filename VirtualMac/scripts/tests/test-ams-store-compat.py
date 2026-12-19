#!/usr/bin/env python3
"""Actual adapter + loopback provider fixtures, never real Apple HTTP/accounts."""
import contextlib
import os
from pathlib import Path
import plistlib
import socket
import struct
import subprocess
import sys
import tempfile
import threading
import unittest

CLIENT = b"client-data-fixture"
CHALLENGE = b"server-challenge-fixture"
TRUST = b"0123456789abcdef"
SETTING = b"verified-setting-fixture"
HANDLE = 0x43218765
GUID = "A1B2C3D4E5F6"


@contextlib.contextmanager
def provider(mode):
    token = os.urandom(32)
    operations, requests, errors = [], [], []
    stop = threading.Event()
    with socket.socket() as listener:
        listener.bind(("127.0.0.1", 0))
        listener.listen(8)
        listener.settimeout(.1)
        finished_once = False
        def read(connection, size):
            body = bytearray()
            while len(body) < size:
                part = connection.recv(size - len(body))
                if not part:
                    raise OSError("incomplete fixture request")
                body.extend(part)
            return bytes(body)
        def serve():
            nonlocal finished_once
            while not stop.is_set():
                try: connection, _ = listener.accept()
                except socket.timeout: continue
                except OSError: return
                try:
                    with connection:
                        connection.settimeout(2)
                        hello = read(connection, 33)
                        if hello[:32] != token:
                            errors.append("provider token mismatch"); continue
                        operation = chr(hello[32]); operations.append(operation)
                        parameters = None
                        if operation in "JFC":
                            size = struct.unpack(">I", read(connection, 4))[0]
                            parameters = plistlib.loads(read(connection, size))
                            requests.append((operation, parameters))
                        if operation == "J":
                            if parameters != {"challenge": CHALLENGE}:
                                errors.append("challenge bytes were changed")
                            reply = {"sessionID": HANDLE, "clientData": CLIENT, "guid": GUID}
                            if mode == "bad-start": reply["clientData"] = "wrong-type"
                            if mode == "oversized-handle": reply["sessionID"] = 2**32 + HANDLE
                            if mode == "boolean-handle": reply["sessionID"] = True
                            if mode == "fractional-handle": reply["sessionID"] = 3.5
                            if mode == "bad-guid": reply["guid"] = "!!!!!!!!!!!!"
                        elif operation == "F":
                            if parameters != {"sessionID": HANDLE, "transportKey": TRUST, "settingInfo": SETTING}:
                                errors.append("finish material or session handle changed")
                            if mode == "finish-disconnect": continue
                            valid = mode != "finish-reject" and not (mode == "replay" and finished_once)
                            reply = {"finished": valid}
                            finished_once = True
                            if mode == "finish-wrong-type": reply = {"finished": "true"}
                        elif operation == "C":
                            reply = {"cancelled": True}
                        elif operation == "S":
                            reply = {"storeEnabled": True, "storeHeaders": {
                                "X-Apple-AMD-M": "M" * 80, "X-Apple-AMD": "O" * 32}}
                            if mode == "bad-headers": reply["storeHeaders"]["X-Apple-AMD"] = "O" * 31
                        else: errors.append("unexpected operation"); continue
                        frame = plistlib.dumps(reply, fmt=plistlib.FMT_BINARY)
                        connection.sendall(struct.pack(">I", len(frame)) + frame)
                except Exception:
                    errors.append("fixture provider I/O failed")
        thread = threading.Thread(target=serve, daemon=True)
        thread.start()
        yield {"VM_INDEPENDENT_IDENTITY_PORT": str(listener.getsockname()[1]),
               "VM_INDEPENDENT_IDENTITY_TOKEN": token.hex()}, operations, requests, errors
        stop.set(); thread.join(3)
        if thread.is_alive(): errors.append("provider did not stop")


@unittest.skipUnless(sys.platform == "darwin", "requires Darwin Foundation/ObjC ABI")
class StoreAdapterTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.temporary = tempfile.TemporaryDirectory(prefix="virtualmac-store-adapter-")
        cls.binary = Path(cls.temporary.name) / "test"
        command = ["/usr/bin/xcrun", "clang", "-fobjc-arc", "-fblocks",
            "-Wall", "-Wextra", "-Werror", "-framework", "Foundation",
            str(Path(__file__).with_name("ams-store-compat-test.m")), "-o", str(cls.binary)]
        sanitizers = os.environ.get("VM_STORE_TEST_SANITIZERS")
        if sanitizers:
            if sanitizers != "address,undefined": raise ValueError("unsupported test sanitizers")
            command.extend(["-fsanitize=address,undefined", "-fno-omit-frame-pointer"])
        result = subprocess.run(command, capture_output=True, text=True)
        if result.returncode: raise RuntimeError("actual-source fixture compile failed: " + result.stderr[:2500])

    @classmethod
    def tearDownClass(cls): cls.temporary.cleanup()

    def run_case(self, mode, expected_ops=None):
        with provider(mode) as (settings, operations, requests, errors):
            environment = {key: value for key, value in os.environ.items() if not key.startswith("DYLD_")}
            environment.update(settings)
            result = subprocess.run([str(self.binary), mode], env=environment,
                                    capture_output=True, text=True, timeout=6)
            self.assertEqual(result.returncode, 0, result.stderr + result.stdout)
        self.assertFalse(errors, "; ".join(errors))
        if expected_ops is not None: self.assertEqual(operations, expected_ops)
        return operations, requests

    def test_plist_request_preserves_native_metadata_and_client_data(self): self.run_case("plist-request", [])
    def test_form_request_preserves_encoded_fields_repetitions_and_empty_values(self): self.run_case("form-request", [])
    def test_invalid_native_request_shapes_do_not_raise_or_mutate(self): self.run_case("invalid-request", [])
    def test_native_plist_xml_and_binary_formats_are_preserved(self): self.run_case("plist-formats", [])
    def test_percent_encoded_guid_keys_preserve_all_other_form_bytes(self): self.run_case("encoded-form", [])
    def test_disabled_and_non2_operations_stay_native(self): self.run_case("gates", [])
    def test_concurrent_image_notifications_do_not_capture_adapter_as_original(self): self.run_case("install-race", [])
    def test_valid_store_headers_are_separate_from_native_fallback(self): self.run_case("headers", ["S"])
    def test_bad_store_headers_fail_closed(self): self.run_case("bad-headers", ["S"])
    def test_success_requires_framed_provider_finish_ack(self): self.run_case("success", ["J", "F"])
    def test_native_form_request_completes_full_fixture_exchange(self): self.run_case("form-success", ["J", "F"])
    def test_provider_finish_rejection_cannot_report_success(self): self.run_case("finish-reject", ["J", "F", "C"])
    def test_provider_finish_wrong_type_cannot_report_success(self): self.run_case("finish-wrong-type", ["J", "F", "C"])
    def test_finish_disconnect_fails_and_cancels_handle(self): self.run_case("finish-disconnect", ["J", "F", "C"])
    def test_native_request_creation_failure_cancels_without_http(self): self.run_case("native-create-error", ["J", "C"])
    def test_network_failure_cancels_without_finish(self): self.run_case("network-error", ["J", "C"])
    def test_network_cancel_cancels_provider_handle(self): self.run_case("network-cancel", ["J", "C"])
    def test_caller_cancel_cannot_finish_or_publish_provider_profile(self): self.run_case("caller-cancel", ["J", "C"])
    def test_network_wait_is_bounded_and_expired_operation_fails(self): self.run_case("network-timeout", ["J", "C"])
    def test_missing_finish_fields_cancel_without_provider_finish(self): self.run_case("missing-finish-field", ["J", "C"])
    def test_response_wrong_type_cancel_without_provider_finish(self): self.run_case("invalid-response", ["J", "C"])
    def test_invalid_challenge_never_starts_provider(self): self.run_case("invalid-challenge", [])
    def test_bad_start_material_cancels_without_native_http(self): self.run_case("bad-start", ["J", "C"])
    def test_oversized_session_handle_is_rejected_without_aliasing(self): self.run_case("oversized-handle", ["J"])
    def test_boolean_is_not_a_real_provider_session_handle(self): self.run_case("boolean-handle", ["J"])
    def test_fractional_is_not_a_real_provider_session_handle(self): self.run_case("fractional-handle", ["J"])
    def test_nonhex_guid_is_rejected_before_network(self): self.run_case("bad-guid", ["J", "C"])
    def test_replayed_provider_handle_rejection_is_propagated(self): self.run_case("replay", ["J", "F", "J", "F", "C"])


if __name__ == "__main__": unittest.main()
