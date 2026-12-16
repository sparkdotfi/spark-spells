#!/usr/bin/env python3
"""Maintain and check the project's checkpoint, `checkpoints/rate-limit-keys.json`.

The checkpoint gives, per chain, the fork block every spell test runs at and, for every RateLimits contract the tests
cover, the keys that are live at that block (`pre`) and after the spell under test executes (`post`), with the labels of
the tests that own each key:

    {
      "<chainId>": {
        "block": <fork block>,
        "rateLimits": {
          "<rateLimits>": {
            "controllers": { "<CONTROLLER_NAME>": "<controller>" },
            "pre":  { "<key>": ["<CONTROLLER_NAME>/<FACET>/<INSTANCE>", ...] },
            "post": { "<key>": ["<CONTROLLER_NAME>/<FACET>/<INSTANCE>", ...] }
          }
        }
      }
    }

A RateLimits contract used only by a legacy (spark-alm-controller) controller lists it as "ALM". Its keys have no
labels (`[]`): the legacy batch E2E tests cover them.

The checkpoint on the base ref (default `origin/master`) is trusted: it was reviewed and merged, and past logs cannot
change. A `pre` set is therefore that checkpoint's `pre` set with only the `RateLimitDataSet` logs between its block and
the new block applied, over plain RPC `eth_getLogs`. The whole history from the contract's deployment is fetched only for
a RateLimits contract the base checkpoint does not have. No block explorer API is used, and the Solidity tests make no
network calls for keys.

Commands (`--base <git ref>` overrides the base ref):

    add --chain <chain> --controller <NAME>=<controller>
              List a controller under the RateLimits contract it reads from `rateLimits()` (at the fork block, or the
              chain's latest block if the controller is deployed later), creating the entry if needed. Run `update`
              next to fill its keys. A RateLimits contract that has no code at the fork block gets an empty `pre`.
    update [--time <unix> | --head] [--block <chain>=<block> ...]
              Move the fork blocks and rebuild every `pre` set. `--time` takes each chain's first block at or after
              that time (binary search over RPC); `--head` does so for the latest time every chain has reached;
              `--block` sets a chain's block directly. Fork block timestamps may differ by at most 12s. Labels of keys that stay live are kept; new keys of PAU controllers are labelled "UNLABELED".
              `post` keeps the spell's own changes (keys it adds or removes relative to `pre`) on top of the new `pre`.
              The Solidity suite checks `post` against the spell's events and prints the expected set when it differs.
    check     Fail if a chain has no fork block, a fork block is behind the base checkpoint, the fork blocks'
              timestamps differ by more than 12s, a `*PAU_CONTROLLER` of the address registry
              (lib/spark-address-registry) is not listed, a `pre` set differs from the one derived as above, or a key
              of a PAU controller is unlabelled.
    coverage  Fail unless every (chain, controller, label, phase) in the checkpoint has exactly one test named
              `test_<CHAIN>_<CONTROLLER>_<phase>_<FACET>_<INSTANCE>`, and no such test lacks an entry.

`<chain>` is a chain id or a ChainIdUtils name (e.g. `ArbitrumOne`). RPC URLs come from the same environment variables
forge uses (MAINNET_RPC_URL, BASE_RPC_URL, ...).
"""

import http.client
import json
import os
import random
import re
import subprocess
import sys
import time
import urllib.error
import urllib.request

RATE_LIMIT_DATA_SET = "0x356822943b80f809508a684c67d901d5c13b6a22161bf07d510e50a6cb727028"
UNLABELED = "UNLABELED"
LEGACY_CONTROLLER = "ALM"
CHECKPOINT = "checkpoints/rate-limit-keys.json"
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

# Every chain the tests fork, shared with SpellRunner.sol.
CHAINS_PATH = "config/chains.json"
with open(os.path.join(ROOT, CHAINS_PATH)) as _f:
    _CHAIN_TABLE = json.load(_f)
# ChainIdUtils name -> (chain id, RPC URL environment variable, public RPC URL, test name prefix)
CHAINS = {c["name"]: (c["chainId"], c["rpcEnv"], c["publicRpc"] or None, c["testPrefix"]) for c in _CHAIN_TABLE}
# ChainIdUtils name -> file in lib/spark-address-registry/src
REGISTRY_FILES = {c["name"]: c["registry"] for c in _CHAIN_TABLE}
REGISTRY_DIR = "lib/spark-address-registry/src"
REGISTRY_PAU_CONTROLLER = re.compile(r"\b(\w*PAU_CONTROLLER)\s*=\s*(0x[0-9a-fA-F]{40})")
RATE_LIMITS_SELECTOR = "0xf0921594"  # rateLimits()
ACCESS_CONTROLS_SELECTOR = "0x748365ef"  # accessControls(), which only diamond-pau controllers have
CONTROLLER_NAME = re.compile(r"^[A-Z0-9_]+$")

CHAINS_BY_ID = {str(chain_id): (name, *rest) for name, (chain_id, *rest) in CHAINS.items()}

# Transient RPC failures are retried with capped exponential backoff and jitter; only a provider's refusal of an
# `eth_getLogs` block range splits the range. Any other error fails at once with the provider's message.
RPC_ATTEMPTS        = 6
RPC_TIMEOUT_SECONDS = 120
TRANSIENT_HTTP      = {408, 425, 429, 500, 502, 503, 504}
TRANSIENT_MESSAGES  = (
    "rate limit", "too many requests", "capacity", "timeout", "timed out", "temporarily", "try again",
    "overloaded", "unavailable",
)
RANGE_MESSAGES      = (
    "block range", "range too", "range is too", "response size", "too many results", "more than 10000",
    "query returned more than", "max results", "logs limit", "limit exceeded", "exceeds max",
)

# Fork blocks must be taken at (nearly) the same time on every chain: cross-chain tests relay messages between forks, and
# a fork whose clock is behind another's breaks time arithmetic (e.g. RateLimits' `block.timestamp - lastUpdated`). One
# Ethereum slot is the most `update --time` can produce, as it takes each chain's first block at or after the time.
MAX_FORK_SKEW_SECONDS = 12

TEST_NAME = re.compile(r"^test_[A-Z0-9]+_[A-Z0-9_]+_(pre|post)_[A-Z0-9_]+$")


def fail(message):
    print(f"error: {message}", file=sys.stderr)
    sys.exit(1)


def load_checkpoint():
    path = os.path.join(ROOT, CHECKPOINT)
    if not os.path.exists(path):
        fail(f"{path} does not exist")
    with open(path) as f:
        return json.load(f)


def write_checkpoint(data):
    ordered = {chain_id: data[chain_id] for chain_id in sorted(data, key=int)}
    with open(os.path.join(ROOT, CHECKPOINT), "w") as f:
        json.dump(ordered, f, indent=2)
        f.write("\n")


def git(*args):
    result = subprocess.run(["git", "-C", ROOT, *args], capture_output=True, text=True)
    return result.stdout if result.returncode == 0 else None


def load_base(base_ref):
    if git("rev-parse", "--verify", "--quiet", f"{base_ref}^{{commit}}") is None:
        fail(f"base ref {base_ref} not found (fetch it, or pass --base <ref>)")
    content = git("show", f"{base_ref}:{CHECKPOINT}")
    if content is None:
        print(f"warning: no {CHECKPOINT} on {base_ref}, fetching every key set from deployment", file=sys.stderr)
        return {}
    return json.loads(content)


def chain_id_of(name_or_id):
    if name_or_id in CHAINS_BY_ID:
        return name_or_id
    if name_or_id in CHAINS:
        return str(CHAINS[name_or_id][0])
    fail(f"unknown chain {name_or_id!r}")


def rpc_url(chain_id):
    name, env_var, default, _ = CHAINS_BY_ID[chain_id]
    url = os.environ.get(env_var) or default
    if not url:
        fail(f"set {env_var} to fetch {name} logs")
    return url


class RpcError(Exception):
    def __init__(self, message, transient):
        super().__init__(message)
        self.transient = transient


def error_text(error):
    if isinstance(error, dict):
        data = f" {json.dumps(error['data'])}" if error.get("data") not in (None, "") else ""
        return f"{error.get('code')} {error.get('message', '')}{data}"
    return str(error)


def is_transient(error):
    text = error_text(error).lower()
    return any(message in text for message in TRANSIENT_MESSAGES)


def is_range_refusal(error):
    text = error_text(error).lower()
    return any(message in text for message in RANGE_MESSAGES)


def rpc_once(url, method, params):
    """One JSON-RPC call. Raises `RpcError`, marked transient when retrying may succeed."""
    request = urllib.request.Request(
        url,
        json.dumps({"jsonrpc": "2.0", "id": 1, "method": method, "params": params}).encode(),
        {"content-type": "application/json"},
    )
    try:
        with urllib.request.urlopen(request, timeout=RPC_TIMEOUT_SECONDS) as response:
            body = json.load(response)
    except urllib.error.HTTPError as e:
        try:
            detail = e.read().decode(errors="replace")[:500]
        except Exception:
            detail = ""
        raise RpcError(f"HTTP {e.code} {detail}".strip(), e.code in TRANSIENT_HTTP) from e
    except (urllib.error.URLError, http.client.HTTPException, ConnectionError, TimeoutError, json.JSONDecodeError) as e:
        raise RpcError(f"{type(e).__name__}: {e}", True) from e
    if "error" in body:
        raise RpcError(error_text(body["error"]), is_transient(body["error"]))
    return body["result"]


def sleep(seconds):
    time.sleep(seconds)


def rpc(url, method, params):
    """`(result, None)`, or `(None, error)` once the error is not transient or every attempt has failed."""
    for attempt in range(RPC_ATTEMPTS):
        try:
            return rpc_once(url, method, params), None
        except RpcError as e:
            if not e.transient or attempt == RPC_ATTEMPTS - 1:
                return None, str(e)
            delay = min(2 ** attempt, 30) + random.uniform(0, 1)
            print(f"{method}: {e}; retrying in {delay:.1f}s", file=sys.stderr)
            sleep(delay)


def get_logs(url, address, from_block, to_block):
    """Fetch `RateLimitDataSet` logs, splitting the block range only when the provider refuses its size."""
    logs, error = rpc(url, "eth_getLogs", [{
        "fromBlock": hex(from_block),
        "toBlock":   hex(to_block),
        "address":   address,
        "topics":    [RATE_LIMIT_DATA_SET],
    }])
    if error is None:
        return logs
    if not is_range_refusal(error) or from_block == to_block:
        fail(f"eth_getLogs failed for {address} in blocks {from_block}..{to_block}: {error}")
    middle = (from_block + to_block) // 2
    return get_logs(url, address, from_block, middle) + get_logs(url, address, middle + 1, to_block)


def has_code(url, address, block):
    code, error = rpc(url, "eth_getCode", [address, hex(block)])
    if error is not None:
        fail(f"eth_getCode failed for {address} at block {block}: {error}")
    return code not in ("0x", "0x0")


def deployment_block(url, address, block):
    """First block at which `address` has code. No logs can predate it, and some providers refuse wide log ranges."""
    if not has_code(url, address, block):
        fail(f"{address} has no code at block {block}")
    low, high = 0, block
    while low < high:
        middle = (low + high) // 2
        if has_code(url, address, middle):
            high = middle
        else:
            low = middle + 1
    return low


def apply_logs(keys, logs):
    keys = set(keys)
    logs.sort(key=lambda log: (int(log["blockNumber"], 16), int(log["logIndex"], 16)))
    for log in logs:
        key = log["topics"][1].lower()
        if int(log["data"][2:66], 16) == 0:
            keys.discard(key)
        else:
            keys.add(key)
    return keys


def each_rate_limits(data):
    for chain_id, chain in data.items():
        if chain_id not in CHAINS_BY_ID:
            fail(f"unknown chain id {chain_id}")
        for rate_limits, entry in chain.get("rateLimits", {}).items():
            yield chain_id, rate_limits, entry


def is_legacy(entry):
    return set(entry.get("controllers", {})) == {LEGACY_CONTROLLER}


def live_keys(chain_id, rate_limits, block, base):
    """Keys whose most recent `RateLimitDataSet` up to `block` has a non-zero `maxAmount`."""
    url        = rpc_url(chain_id)
    base_chain = base.get(chain_id, {})
    base_entry = {k.lower(): v for k, v in base_chain.get("rateLimits", {}).items()}.get(rate_limits.lower())
    if base_entry is not None:
        start = base_chain["block"]
        if start > block:
            fail(f"chain {chain_id}: block {block} is behind the base checkpoint's {start}")
        keys = {key.lower() for key in base_entry.get("pre", {})}
        print(f"{chain_id} {rate_limits}: base checkpoint at {start}, logs {start + 1}..{block}")
        return keys if start == block else apply_logs(keys, get_logs(url, rate_limits, start + 1, block))
    if not has_code(url, rate_limits, block):
        # Deployed after the fork block: nothing is live before the spell, and `post` lists what the spell sets.
        print(f"{chain_id} {rate_limits}: not deployed at {block}, no keys")
        return set()
    print(f"{chain_id} {rate_limits}: not in the base checkpoint, logs from deployment to {block}")
    return apply_logs(set(), get_logs(url, rate_limits, deployment_block(url, rate_limits, block), block))


def registry_pau_controllers():
    """(chain id, registry constant name, controller) for every `*PAU_CONTROLLER` in the address registry."""
    controllers = []
    for name, (chain_id, *_) in CHAINS.items():
        path = os.path.join(ROOT, REGISTRY_DIR, REGISTRY_FILES[name])
        if not os.path.exists(path):
            continue
        with open(path) as f:
            for constant, address in REGISTRY_PAU_CONTROLLER.findall(f.read()):
                controllers.append((str(chain_id), constant, address))
    return controllers


def registry_errors(data):
    listed = {
        (chain_id, address.lower())
        for chain_id, _, entry in each_rate_limits(data)
        for address in entry.get("controllers", {}).values()
    }
    return [
        f"chain {chain_id}: registry {constant} {address} is not in the checkpoint "
        f"(run: rate_limit_keys.py add --chain {chain_id} --controller <NAME>={address})"
        for chain_id, constant, address in registry_pau_controllers()
        if (chain_id, address.lower()) not in listed
    ]


def is_pau_controller(url, address, block):
    """Whether `address` answers `accessControls()` at `block`, as diamond-pau controllers do and ALM controllers do not."""
    result, error = rpc(url, "eth_call", [{"to": address, "data": ACCESS_CONTROLS_SELECTOR}, block])
    if error is not None:
        if "revert" in str(error).lower():
            return False
        fail(f"{address}.accessControls() failed at {block}: {error}")
    return result is not None and len(result) == 66


def controller_kind_errors(data):
    """A controller is named ALM exactly when it is not a PAU controller, so no PAU can skip the label checks as legacy.
    A controller deployed after the fork block is checked by the forge tests once the spell has executed."""
    errors = []
    for chain_id, rate_limits, entry in each_rate_limits(data):
        url, block = rpc_url(chain_id), data[chain_id]["block"]
        for name, address in entry.get("controllers", {}).items():
            if not has_code(url, address, block):
                if name == LEGACY_CONTROLLER:
                    errors.append(f"{chain_id} {rate_limits}: {LEGACY_CONTROLLER} controller {address} has no code at block {block}")
                continue
            if (name == LEGACY_CONTROLLER) == is_pau_controller(url, address, hex(block)):
                kind = "a PAU controller" if name == LEGACY_CONTROLLER else f"not a PAU controller, so it must be named {LEGACY_CONTROLLER}"
                errors.append(f"{chain_id} {rate_limits}: controller {name} {address} is {kind}")
    return errors


def base_structure_errors(data, base):
    """Every RateLimits contract and controller on the base checkpoint stays, unchanged. New ones come only from `add`.
    A RateLimits contract may leave only once none of its keys is live."""
    errors = []
    for chain_id, base_chain in base.items():
        if chain_id not in CHAINS_BY_ID:
            continue
        listed = {k.lower(): v for k, v in data.get(chain_id, {}).get("rateLimits", {}).items()}
        for rate_limits, base_entry in base_chain.get("rateLimits", {}).items():
            entry = listed.get(rate_limits.lower())
            if entry is None:
                if live_keys(chain_id, rate_limits, data[chain_id]["block"], base):
                    errors.append(f"{chain_id} {rate_limits}: removed from the checkpoint while it has live keys")
                continue
            controllers = {name: address.lower() for name, address in entry.get("controllers", {}).items()}
            for name, address in base_entry.get("controllers", {}).items():
                if controllers.get(name) != address.lower():
                    errors.append(f"{chain_id} {rate_limits}: controller {name} {address} of the base checkpoint is missing or changed")
    return errors


def block_header(chain_id, block):
    """(timestamp, number) of `block` (a number, or "latest")."""
    tag = hex(block) if isinstance(block, int) else block
    result, error = rpc(rpc_url(chain_id), "eth_getBlockByNumber", [tag, False])
    if error is not None or not result:
        fail(f"chain {chain_id}: eth_getBlockByNumber({tag}) failed: {error or 'no such block'}")
    return int(result["timestamp"], 16), int(result["number"], 16)


def first_block_at(timestamp_of, head, time):
    """The first block in 0..`head` whose timestamp is at or after `time` (timestamps never decrease), or None."""
    if timestamp_of(head) < time:
        return None
    low, high = 0, head
    while low < high:
        middle = (low + high) // 2
        if timestamp_of(middle) >= time:
            high = middle
        else:
            low = middle + 1
    return low


def blocks_at_time(time, heads):
    blocks = {}
    for chain_id, (_, head) in heads.items():
        block = first_block_at(lambda number: block_header(chain_id, number)[0], head, time)
        if block is None:
            fail(f"chain {chain_id} has no block at or after {time} yet")
        blocks[chain_id] = block
    return blocks


def skew_errors(blocks):
    """Print each fork block's timestamp; errors if they differ by more than `MAX_FORK_SKEW_SECONDS`."""
    timestamps = {chain_id: block_header(chain_id, block)[0] for chain_id, block in blocks.items()}
    earliest   = min(timestamps.values())
    for chain_id in sorted(timestamps, key=int):
        print(f"chain {chain_id:>5}: block {blocks[chain_id]:>10}, timestamp {timestamps[chain_id]} "
              f"(+{timestamps[chain_id] - earliest}s)")
    skew = max(timestamps.values()) - earliest
    if skew <= MAX_FORK_SKEW_SECONDS:
        return []
    return [f"fork block timestamps differ by {skew}s, more than {MAX_FORK_SKEW_SECONDS}s (use update --time <unix>)"]


def lowered(phase_set):
    return {key.lower(): labels for key, labels in phase_set.items()}


def parse_options(args, allowed):
    options = {"base": "origin/master", "head": False, "time": None, "blocks": {}, "chain": None, "controller": None}
    while args:
        arg = args.pop(0)
        if arg == "--base" and "base" in allowed and args:
            options["base"] = args.pop(0)
        elif arg == "--head" and "head" in allowed:
            options["head"] = True
        elif arg == "--time" and "time" in allowed and args and args[0].isdigit():
            options["time"] = int(args.pop(0))
        elif arg == "--chain" and "chain" in allowed and args:
            options["chain"] = chain_id_of(args.pop(0))
        elif arg == "--controller" and "controller" in allowed and args and "=" in args[0]:
            options["controller"] = args.pop(0).split("=", 1)
        elif arg == "--block" and "block" in allowed and args and "=" in args[0]:
            chain, block = args.pop(0).split("=", 1)
            options["blocks"][chain_id_of(chain)] = int(block)
        else:
            fail(f"unexpected argument {arg!r}")
    return options


def cmd_update(args):
    options = parse_options(args, {"base", "head", "time", "block"})
    if options["head"] and options["time"] is not None:
        fail("pass --head or --time, not both")
    data = load_checkpoint()
    base = load_base(options["base"])
    time_blocks = {}
    if options["head"] or options["time"] is not None:
        heads = {chain_id: block_header(chain_id, "latest") for chain_id in CHAINS_BY_ID}
        # --head: the latest time every chain has reached.
        time  = options["time"] if options["time"] is not None else min(stamp for stamp, _ in heads.values())
        print(f"fork time {time}")
        time_blocks = blocks_at_time(time, heads)
    for chain_id in CHAINS_BY_ID:
        chain = data.setdefault(chain_id, {"block": 0, "rateLimits": {}})
        if chain_id in time_blocks:
            chain["block"] = time_blocks[chain_id]
        if chain_id in options["blocks"]:
            chain["block"] = options["blocks"][chain_id]
        if not chain["block"]:
            fail(f"chain {chain_id} has no fork block (pass --block {chain_id}=<block>)")
        data[chain_id] = {"block": chain["block"], "rateLimits": chain.get("rateLimits", {})}
    errors = skew_errors({chain_id: data[chain_id]["block"] for chain_id in CHAINS_BY_ID})
    if errors:
        fail(errors[0])
    for chain_id, rate_limits, entry in each_rate_limits(data):
        keys      = live_keys(chain_id, rate_limits, data[chain_id]["block"], base)
        old_pre   = lowered(entry.get("pre", {}))
        old_post  = lowered(entry.get("post", old_pre))
        default   = [] if is_legacy(entry) else [UNLABELED]
        for key in sorted(set(old_pre) - keys):
            print(f"{chain_id} {rate_limits}: dropped {key} {old_pre[key]} (no longer live)")
        for key in sorted(keys - set(old_pre)):
            print(f"{chain_id} {rate_limits}: added {key}" + ("" if is_legacy(entry) else " (label it)"))
        pre = {key: old_pre.get(key, old_post.get(key, default)) for key in sorted(keys)}
        # The spell's own changes, carried over to the new `pre`. Once the spell has executed on chain they are part of
        # `pre` already, and this is a no-op.
        added   = {key: labels for key, labels in old_post.items() if key not in old_pre}
        removed = set(old_pre) - set(old_post)
        post    = {key: labels for key, labels in {**pre, **added}.items() if key not in removed}
        entry["pre"]  = pre
        entry["post"] = {key: post[key] for key in sorted(post)}
        warn_unexecuted_base_spell(chain_id, rate_limits, data[chain_id]["block"], keys, base)
    write_checkpoint(data)


def warn_unexecuted_base_spell(chain_id, rate_limits, block, keys, base):
    """`post` on the base ref is the merged spell's effect. Moving past the base block normally means that spell has
    executed, so its changes are already in `pre`; if they are not, it has not executed yet and they are still carried
    in `post`, which is right only if this spell's tests execute it too."""
    base_chain = base.get(chain_id, {})
    entry      = {k.lower(): v for k, v in base_chain.get("rateLimits", {}).items()}.get(rate_limits.lower())
    if entry is None or block <= base_chain["block"]:
        return
    base_pre, base_post = set(lowered(entry.get("pre", {}))), set(lowered(entry.get("post", {})))
    pending = sorted((base_post - base_pre) - keys) + sorted((base_pre - base_post) & keys)
    if pending:
        print(
            f"warning: {chain_id} {rate_limits}: the spell merged on the base ref has not executed by block {block}; "
            f"its changes to {len(pending)} key(s) stay in post: {', '.join(pending)}",
            file=sys.stderr,
        )


def cmd_add(args):
    options = parse_options(args, {"chain", "controller"})
    if options["chain"] is None or options["controller"] is None:
        fail("usage: add --chain <chain> --controller <NAME>=<controller>")
    chain_id      = options["chain"]
    name, address = options["controller"]
    if not CONTROLLER_NAME.match(name) or name == LEGACY_CONTROLLER:
        fail(f"controller name {name!r} must match [A-Z0-9_]+ and not be {LEGACY_CONTROLLER}")
    if not re.fullmatch(r"0x[0-9a-fA-F]{40}", address):
        fail(f"{address!r} is not an address")
    data  = load_checkpoint()
    chain = data.get(chain_id)
    if not chain or not chain.get("block"):
        fail(f"chain {chain_id} has no fork block")
    for _, rate_limits, entry in each_rate_limits({chain_id: chain}):
        for other_name, other in entry.get("controllers", {}).items():
            if other_name == name or other.lower() == address.lower():
                fail(f"{other_name} {other} is already listed under {rate_limits}")
    # Read at the fork block if the controller exists there, else at the chain's latest block (deployed later).
    url   = rpc_url(chain_id)
    block = hex(chain["block"]) if has_code(url, address, chain["block"]) else "latest"
    result, error = rpc(url, "eth_call", [{"to": address, "data": RATE_LIMITS_SELECTOR}, block])
    if error is not None or not result or len(result) != 66:
        fail(f"{address}.rateLimits() failed at {block}: {error or result}")
    if not is_pau_controller(url, address, block):
        fail(f"{address} is not a PAU controller (no accessControls() at {block})")
    rate_limits = "0x" + result[-40:]
    existing    = {k.lower(): k for k in chain.setdefault("rateLimits", {})}
    key         = existing.get(rate_limits.lower(), rate_limits)  # A shared RateLimits keeps its listed spelling.
    entry    = chain["rateLimits"].setdefault(key, {"controllers": {}, "pre": {}, "post": {}})
    entry["controllers"][name] = address
    write_checkpoint(data)
    print(f"{chain_id}: {name} {address} uses RateLimits {key}; run update to fill its keys")


def cmd_check(args):
    options = parse_options(args, {"base"})
    data    = load_checkpoint()
    base    = load_base(options["base"])
    errors  = []
    for chain_id in CHAINS_BY_ID:
        block = data.get(chain_id, {}).get("block")
        if not block:
            errors.append(f"chain {chain_id} has no fork block")
        elif block < base.get(chain_id, {}).get("block", 0):
            errors.append(f"chain {chain_id}: block {block} is behind the base checkpoint's {base[chain_id]['block']}")
    if not errors:
        errors += skew_errors({chain_id: data[chain_id]["block"] for chain_id in CHAINS_BY_ID})
    errors += registry_errors(data)
    if not errors:
        errors += base_structure_errors(data, base) + controller_kind_errors(data)
    if errors:
        for error in errors:
            print(error, file=sys.stderr)
        sys.exit(1)
    for chain_id, rate_limits, entry in each_rate_limits(data):
        keys   = live_keys(chain_id, rate_limits, data[chain_id]["block"], base)
        listed = set(lowered(entry.get("pre", {})))
        for key in sorted(keys - listed):
            errors.append(f"{chain_id} {rate_limits}: live key {key} is missing from pre")
        for key in sorted(listed - keys):
            errors.append(f"{chain_id} {rate_limits}: pre key {key} is not live on chain")
        if is_legacy(entry):
            continue
        for phase in ("pre", "post"):
            for key, labels in entry.get(phase, {}).items():
                if not labels or UNLABELED in labels:
                    errors.append(f"{chain_id} {rate_limits}: {phase} key {key} is unlabelled")
    for error in errors:
        print(error, file=sys.stderr)
    if errors:
        sys.exit(1)
    print("checkpoint matches the chain")


def test_name(chain_id, label, phase):
    controller, facet, instance = label.split("/")
    prefix = CHAINS_BY_ID[chain_id][3]
    return re.sub(r"[^A-Za-z0-9]", "_", f"test_{prefix}_{controller}_{phase}_{facet}_{instance}")


def expected_tests(data):
    """Each label owns a test on the chain whose RateLimits entry lists the label's controller."""
    tests = {}
    for chain_id, rate_limits, entry in each_rate_limits(data):
        controllers = set(entry.get("controllers", {}))
        for phase in ("pre", "post"):
            for key, labels in entry.get(phase, {}).items():
                for label in labels:
                    if label == UNLABELED:
                        continue
                    if label.count("/") != 2:
                        fail(f"label {label!r} is not <CONTROLLER>/<FACET>/<INSTANCE>")
                    if label.split("/")[0] in controllers:
                        tests.setdefault(test_name(chain_id, label, phase), set()).add(label)
    return tests


def listed_tests():
    output = subprocess.run(
        ["forge", "test", "--list", "--json"], check=True, capture_output=True, text=True, cwd=ROOT
    ).stdout
    # Compilation warnings may precede the JSON document.
    listing = json.loads(output[output.index("{"):])
    names = []
    for contracts in listing.values():
        for tests in contracts.values():
            names.extend(tests)
    return names


def cmd_coverage(args):
    if args:
        fail("coverage takes no arguments")
    expected = expected_tests(load_checkpoint())
    listed   = [name for name in listed_tests() if TEST_NAME.match(name)]
    errors   = []
    for name, labels in sorted(expected.items()):
        if len(labels) > 1:
            errors.append(f"labels {sorted(labels)} map to the same test name {name}")
        count = listed.count(name)
        if count != 1:
            errors.append(f"expected one {name} for {sorted(labels)[0]}, found {count}")
    for name in sorted(set(listed) - set(expected)):
        errors.append(f"{name} has no entry in the rate limit key file")
    for error in errors:
        print(error, file=sys.stderr)
    if errors:
        sys.exit(1)
    print(f"{len(expected)} rate limit key file entries each have a test")


def main():
    commands = {"add": cmd_add, "update": cmd_update, "check": cmd_check, "coverage": cmd_coverage}
    if len(sys.argv) < 2 or sys.argv[1] not in commands:
        fail(f"usage: {sys.argv[0]} {{{'|'.join(commands)}}} [options]")
    commands[sys.argv[1]](sys.argv[2:])


if __name__ == "__main__":
    main()
