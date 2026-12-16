"""Offline tests of the RPC retry and range-splitting logic of `rate_limit_keys.py`.

Run with `python3 -m unittest discover -s script`.
"""

import io
import json
import os
import sys
import unittest
import urllib.error
from unittest import mock

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import rate_limit_keys as rlk  # noqa: E402


def response(body):
    """A stand-in for `urlopen`'s context manager returning `body` as JSON."""
    stream = io.BytesIO(json.dumps(body).encode())
    stream.__enter__ = lambda: stream
    stream.__exit__ = lambda *args: False
    manager = mock.MagicMock()
    manager.__enter__.return_value = stream
    manager.__exit__.return_value = False
    return manager


def http_error(code, body=""):
    return urllib.error.HTTPError("http://rpc", code, "error", {}, io.BytesIO(body.encode()))


def rpc_error(message, code=-32000):
    return response({"jsonrpc": "2.0", "id": 1, "error": {"code": code, "message": message}})


def ok(result):
    return response({"jsonrpc": "2.0", "id": 1, "result": result})


class RpcRetryTest(unittest.TestCase):

    def setUp(self):
        patcher = mock.patch.object(rlk, "sleep")
        self.sleep = patcher.start()
        self.addCleanup(patcher.stop)

    def urlopen(self, *outcomes):
        """Patch `urlopen` to raise or return each outcome in turn."""
        def side_effect(*args, **kwargs):
            outcome = outcomes[self.calls]
            self.calls += 1
            if isinstance(outcome, Exception):
                raise outcome
            return outcome
        self.calls = 0
        patcher = mock.patch.object(rlk.urllib.request, "urlopen", side_effect=side_effect)
        patcher.start()
        self.addCleanup(patcher.stop)

    def test_retries_transient_http_errors(self):
        self.urlopen(http_error(429), http_error(503), ok("0x1"))
        self.assertEqual(rlk.rpc("http://rpc", "eth_blockNumber", []), ("0x1", None))
        self.assertEqual(self.calls, 3)
        self.assertEqual(self.sleep.call_count, 2)

    def test_retries_network_errors(self):
        self.urlopen(urllib.error.URLError("reset"), TimeoutError("slow"), ConnectionResetError(), ok("0x2"))
        self.assertEqual(rlk.rpc("http://rpc", "eth_blockNumber", []), ("0x2", None))

    def test_retries_rate_limit_rpc_errors(self):
        self.urlopen(rpc_error("Your app has exceeded its compute units per second capacity", 429), ok("0x3"))
        self.assertEqual(rlk.rpc("http://rpc", "eth_blockNumber", []), ("0x3", None))

    def test_backoff_grows_and_is_capped(self):
        self.urlopen(*([http_error(429)] * (rlk.RPC_ATTEMPTS - 1)), ok("0x4"))
        with mock.patch.object(rlk.random, "uniform", return_value=0):
            rlk.rpc("http://rpc", "eth_blockNumber", [])
        delays = [call.args[0] for call in self.sleep.call_args_list]
        self.assertEqual(delays, [min(2 ** i, 30) for i in range(rlk.RPC_ATTEMPTS - 1)])

    def test_gives_up_after_every_attempt(self):
        self.urlopen(*([http_error(502)] * rlk.RPC_ATTEMPTS))
        result, error = rlk.rpc("http://rpc", "eth_blockNumber", [])
        self.assertIsNone(result)
        self.assertIn("HTTP 502", error)
        self.assertEqual(self.calls, rlk.RPC_ATTEMPTS)

    def test_does_not_retry_other_errors(self):
        self.urlopen(rpc_error("execution reverted"))
        result, error = rlk.rpc("http://rpc", "eth_call", [])
        self.assertIsNone(result)
        self.assertIn("execution reverted", error)
        self.assertEqual(self.calls, 1)
        self.sleep.assert_not_called()

    def test_does_not_retry_client_http_errors(self):
        self.urlopen(http_error(401, "unauthorized"))
        self.assertEqual(rlk.rpc("http://rpc", "eth_blockNumber", [])[1], "HTTP 401 unauthorized")
        self.assertEqual(self.calls, 1)


class GetLogsTest(unittest.TestCase):

    def setUp(self):
        patcher = mock.patch.object(rlk, "sleep")
        patcher.start()
        self.addCleanup(patcher.stop)

    def fake_rpc(self, max_range, error=None):
        """An `rpc` that refuses ranges wider than `max_range` blocks and returns one log per block otherwise."""
        self.ranges = []

        def rpc(url, method, params):
            from_block, to_block = int(params[0]["fromBlock"], 16), int(params[0]["toBlock"], 16)
            self.ranges.append((from_block, to_block))
            if error is not None:
                return None, error
            if to_block - from_block + 1 > max_range:
                return None, (
                    "-32602 Log response size exceeded. You can make eth_getLogs requests with up to a 2K block "
                    "range and no limit on the response size"
                )
            return [{"blockNumber": hex(block)} for block in range(from_block, to_block + 1)], None

        patcher = mock.patch.object(rlk, "rpc", side_effect=rpc)
        patcher.start()
        self.addCleanup(patcher.stop)

    def test_splits_refused_ranges(self):
        self.fake_rpc(max_range=3)
        logs = rlk.get_logs("http://rpc", "0xabc", 0, 9)
        self.assertEqual([int(log["blockNumber"], 16) for log in logs], list(range(10)))
        self.assertGreater(len(self.ranges), 1)

    def test_does_not_split_on_other_errors(self):
        self.fake_rpc(max_range=100, error="-32000 internal error")
        with self.assertRaises(SystemExit):
            rlk.get_logs("http://rpc", "0xabc", 0, 9)
        self.assertEqual(self.ranges, [(0, 9)])

    def test_does_not_split_after_exhausted_transient_errors(self):
        self.fake_rpc(max_range=100, error="HTTP 503")
        with self.assertRaises(SystemExit):
            rlk.get_logs("http://rpc", "0xabc", 0, 9)
        self.assertEqual(len(self.ranges), 1)

    def test_recognises_common_range_refusals(self):
        for message in (
            "query returned more than 10000 results",
            "eth_getLogs block range too large",
            "block range is too wide",
            "exceeds max block range of 10000",
            "Log response size exceeded.",
        ):
            self.assertTrue(rlk.is_range_refusal(message), message)
        self.assertFalse(rlk.is_range_refusal("execution reverted"))


class BlockAtTimeTest(unittest.TestCase):

    def test_first_block_at_or_after(self):
        # Several blocks per second, and a gap: blocks 0..9 at 100,100,100,101,101,105,105,105,106,110.
        timestamps = [100, 100, 100, 101, 101, 105, 105, 105, 106, 110]
        at = lambda time: rlk.first_block_at(timestamps.__getitem__, len(timestamps) - 1, time)
        self.assertEqual(at(0), 0)
        self.assertEqual(at(100), 0)
        self.assertEqual(at(101), 3)
        self.assertEqual(at(102), 5)   # In the gap: the next block.
        self.assertEqual(at(105), 5)
        self.assertEqual(at(110), 9)
        self.assertIsNone(at(111))     # After the head.

    def test_skew(self):
        stamps = {"1": 1000, "10": 1012}
        with mock.patch.object(rlk, "block_header", side_effect=lambda chain_id, block: (stamps[chain_id], block)):
            self.assertEqual(rlk.skew_errors({"1": 1, "10": 2}), [])
            stamps["10"] = 1013
            self.assertEqual(len(rlk.skew_errors({"1": 1, "10": 2})), 1)


class UnexecutedBaseSpellTest(unittest.TestCase):

    BASE = {"1": {"block": 100, "rateLimits": {"0xRL": {
        "pre":  {"0xkept": [], "0xremoved": []},
        "post": {"0xkept": [], "0xadded": []},
    }}}}

    def warning(self, block, keys):
        err = io.StringIO()
        with mock.patch.object(sys, "stderr", err):
            rlk.warn_unexecuted_base_spell("1", "0xrl", block, set(keys), self.BASE)
        return err.getvalue()

    def test_silent_when_base_spell_executed(self):
        self.assertEqual(self.warning(200, ["0xkept", "0xadded"]), "")

    def test_warns_when_base_spell_has_not_executed(self):
        out = self.warning(200, ["0xkept", "0xremoved"])
        self.assertIn("2 key(s)", out)
        self.assertIn("0xadded", out)
        self.assertIn("0xremoved", out)

    def test_silent_when_block_not_moved(self):
        self.assertEqual(self.warning(100, ["0xkept", "0xremoved"]), "")

    def test_silent_for_new_rate_limits(self):
        err = io.StringIO()
        with mock.patch.object(sys, "stderr", err):
            rlk.warn_unexecuted_base_spell("1", "0xother", 200, set(), self.BASE)
        self.assertEqual(err.getvalue(), "")


class CheckpointStructureTest(unittest.TestCase):

    BASE = {"1": {"block": 100, "rateLimits": {"0xRL": {"controllers": {"PAU": "0xP"}, "pre": {}, "post": {}}}}}

    def data(self, controllers):
        return {"1": {"block": 200, "rateLimits": {"0xrl": {"controllers": controllers, "pre": {}, "post": {}}}}}

    def test_base_controllers_must_stay(self):
        self.assertEqual(rlk.base_structure_errors(self.data({"PAU": "0xp"}), self.BASE), [])
        self.assertEqual(len(rlk.base_structure_errors(self.data({"ALM": "0xp"}), self.BASE)), 1)

    def test_base_rate_limits_may_leave_only_without_live_keys(self):
        data = {"1": {"block": 200, "rateLimits": {}}}
        with mock.patch.object(rlk, "live_keys", return_value=set()):
            self.assertEqual(rlk.base_structure_errors(data, self.BASE), [])
        with mock.patch.object(rlk, "live_keys", return_value={"0xkey"}):
            self.assertEqual(len(rlk.base_structure_errors(data, self.BASE)), 1)

    def kind_errors(self, name, is_pau):
        with mock.patch.object(rlk, "rpc_url", return_value="url"), \
             mock.patch.object(rlk, "has_code", return_value=True), \
             mock.patch.object(rlk, "is_pau_controller", return_value=is_pau):
            return rlk.controller_kind_errors(self.data({name: "0xc"}))

    def test_only_non_pau_controllers_are_legacy(self):
        self.assertEqual(self.kind_errors("PAU", True), [])
        self.assertEqual(self.kind_errors("ALM", False), [])
        self.assertEqual(len(self.kind_errors("ALM", True)), 1)
        self.assertEqual(len(self.kind_errors("PAU", False)), 1)


if __name__ == "__main__":
    unittest.main()
