#!/usr/bin/env python3
"""Maintain and check a spell's committed rate limit key file (`rate-limit-keys.json`).

The file lists, for every PAU RateLimits contract on every chain, the keys that are live before (`pre`) and after
(`post`) the spell executes, and the labels of the tests that own each key:

    {
      "<chainId>": {
        "<rateLimits>": {
          "controllers": { "<CONTROLLER_NAME>": "<controller>" },
          "pre":  { "<key>": ["<CONTROLLER_NAME>/<FACET>/<INSTANCE>", ...] },
          "post": { "<key>": ["<CONTROLLER_NAME>/<FACET>/<INSTANCE>", ...] }
        }
      }
    }

Commands (each takes the spell's proposal directory, e.g. `src/proposals/20261203`):

    update    Rebuild every `pre` key set from on-chain `RateLimitDataSet` logs up to the spell's pinned fork block.
              Labels of keys that are still live are kept; new keys are labelled "UNLABELED"; a missing `post` is
              seeded from `pre`. The `post` set itself is checked by the Solidity suite, which prints the expected set
              when it differs.
    check     Fail if any `pre` key set differs from the chain, or if any key is still "UNLABELED".
    coverage  Fail unless every (chain, controller, label, phase) in the file has exactly one test named
              `test_<CHAIN>_<CONTROLLER>_<phase>_<FACET>_<INSTANCE>`, and no such test lacks a file entry.

RPC URLs come from the same environment variables forge uses (MAINNET_RPC_URL, BASE_RPC_URL, ...). Fork blocks are read
from the `forkBlocks[ChainIdUtils.<Chain>()] = <block>;` lines in the spell's test file.
"""

import glob
import json
import os
import re
import subprocess
import sys
import urllib.error
import urllib.request

RATE_LIMIT_DATA_SET = "0x356822943b80f809508a684c67d901d5c13b6a22161bf07d510e50a6cb727028"
MAX_UINT256 = 2**256 - 1
UNLABELED = "UNLABELED"

# ChainIdUtils name -> (chain id, RPC URL environment variable, default RPC URL, test name prefix)
CHAINS = {
    "Ethereum":    (1,     "MAINNET_RPC_URL",       None,                     "ETHEREUM"),
    "Base":        (8453,  "BASE_RPC_URL",          None,                     "BASE"),
    "Gnosis":      (100,   "GNOSIS_CHAIN_RPC_URL",  None,                     "GNOSIS"),
    "ArbitrumOne": (42161, "ARBITRUM_ONE_RPC_URL",  None,                     "ARBITRUM"),
    "Optimism":    (10,    "OPTIMISM_RPC_URL",      None,                     "OPTIMISM"),
    "Unichain":    (130,   "UNICHAIN_RPC_URL",      None,                     "UNICHAIN"),
    "Avalanche":   (43114, "AVALANCHE_RPC_URL",     None,                     "AVALANCHE"),
    "Robinhood":   (4663,  "RH_RPC_URL",            None,                     "ROBINHOOD"),
    "XLayer":      (196,   "XLAYER_RPC_URL",        "https://rpc.xlayer.tech", "XLAYER"),
}
CHAINS_BY_ID = {str(chain_id): (name, *rest) for name, (chain_id, *rest) in CHAINS.items()}

TEST_NAME = re.compile(r"^test_[A-Z0-9]+_[A-Z0-9_]+_(pre|post)_[A-Z0-9_]+$")


def fail(message):
    print(f"error: {message}", file=sys.stderr)
    sys.exit(1)


def key_file_path(spell_dir):
    return os.path.join(spell_dir, "rate-limit-keys.json")


def load_key_file(spell_dir):
    path = key_file_path(spell_dir)
    if not os.path.exists(path):
        fail(f"{path} does not exist")
    with open(path) as f:
        return json.load(f)


def write_key_file(spell_dir, data):
    with open(key_file_path(spell_dir), "w") as f:
        json.dump(data, f, indent=2)
        f.write("\n")


def fork_blocks(spell_dir):
    blocks = {}
    for path in glob.glob(os.path.join(spell_dir, "*.t.sol")):
        with open(path) as f:
            for name, block in re.findall(r"forkBlocks\[ChainIdUtils\.(\w+)\(\)\]\s*=\s*(\d+)\s*;", f.read()):
                blocks[str(CHAINS[name][0])] = int(block)
    return blocks


def rpc_url(chain_id):
    name, env_var, default, _ = CHAINS_BY_ID[chain_id]
    url = os.environ.get(env_var) or default
    if not url:
        fail(f"set {env_var} to fetch {name} logs")
    return url


def rpc(url, method, params):
    request = urllib.request.Request(
        url,
        json.dumps({"jsonrpc": "2.0", "id": 1, "method": method, "params": params}).encode(),
        {"content-type": "application/json"},
    )
    try:
        with urllib.request.urlopen(request, timeout=120) as response:
            body = json.load(response)
    except urllib.error.HTTPError as e:
        return None, f"HTTP {e.code}"
    if "error" in body:
        return None, body["error"]
    return body["result"], None


def get_logs(url, address, from_block, to_block):
    """Fetch `RateLimitDataSet` logs, splitting the block range whenever the provider refuses it."""
    logs, error = rpc(url, "eth_getLogs", [{
        "fromBlock": hex(from_block),
        "toBlock":   hex(to_block),
        "address":   address,
        "topics":    [RATE_LIMIT_DATA_SET],
    }])
    if error is None:
        return logs
    if from_block == to_block:
        fail(f"eth_getLogs failed for {address} at block {from_block}: {error}")
    middle = (from_block + to_block) // 2
    return get_logs(url, address, from_block, middle) + get_logs(url, address, middle + 1, to_block)


def deployment_block(url, address, block):
    """First block at which `address` has code. No logs can predate it, and some providers refuse wide log ranges."""
    def has_code(number):
        code, error = rpc(url, "eth_getCode", [address, hex(number)])
        if error is not None:
            fail(f"eth_getCode failed for {address} at block {number}: {error}")
        return code not in ("0x", "0x0")

    if not has_code(block):
        fail(f"{address} has no code at block {block}")
    low, high = 0, block
    while low < high:
        middle = (low + high) // 2
        if has_code(middle):
            high = middle
        else:
            low = middle + 1
    return low


def live_keys(chain_id, rate_limits, block):
    """Keys whose most recent `RateLimitDataSet` up to `block` has a non-zero `maxAmount`."""
    url  = rpc_url(chain_id)
    logs = get_logs(url, rate_limits, deployment_block(url, rate_limits, block), block)
    logs.sort(key=lambda log: (int(log["blockNumber"], 16), int(log["logIndex"], 16)))
    keys = {}
    for log in logs:
        key = log["topics"][1].lower()
        if int(log["data"][2:66], 16) == 0:
            keys.pop(key, None)
        else:
            keys[key] = True
    return set(keys)


def each_rate_limits(data):
    for chain_id, entries in data.items():
        if chain_id not in CHAINS_BY_ID:
            fail(f"unknown chain id {chain_id}")
        for rate_limits, entry in entries.items():
            yield chain_id, rate_limits, entry


def chain_keys(spell_dir, data):
    blocks = fork_blocks(spell_dir)
    for chain_id, rate_limits, entry in each_rate_limits(data):
        if chain_id not in blocks:
            fail(f"no pinned fork block for chain {chain_id} in {spell_dir}")
        yield chain_id, rate_limits, entry, live_keys(chain_id, rate_limits, blocks[chain_id])


def cmd_update(spell_dir):
    data = load_key_file(spell_dir)
    for chain_id, rate_limits, entry, keys in chain_keys(spell_dir, data):
        old = {key.lower(): labels for key, labels in entry.get("pre", {}).items()}
        for key in sorted(set(old) - keys):
            print(f"{chain_id} {rate_limits}: dropped {key} {old[key]} (no longer live)")
        for key in sorted(keys - set(old)):
            print(f"{chain_id} {rate_limits}: added {key} (label it)")
        entry["pre"] = {key: old.get(key, [UNLABELED]) for key in sorted(keys)}
        entry.setdefault("post", dict(entry["pre"]))
    write_key_file(spell_dir, data)


def cmd_check(spell_dir):
    data = load_key_file(spell_dir)
    errors = []
    for chain_id, rate_limits, entry, keys in chain_keys(spell_dir, data):
        listed = {key.lower() for key in entry.get("pre", {})}
        for key in sorted(keys - listed):
            errors.append(f"{chain_id} {rate_limits}: live key {key} is missing from pre")
        for key in sorted(listed - keys):
            errors.append(f"{chain_id} {rate_limits}: pre key {key} is not live on chain")
    for chain_id, rate_limits, entry in each_rate_limits(data):
        for phase in ("pre", "post"):
            for key, labels in entry.get(phase, {}).items():
                if not labels or UNLABELED in labels:
                    errors.append(f"{chain_id} {rate_limits}: {phase} key {key} is unlabelled")
    for error in errors:
        print(error, file=sys.stderr)
    if errors:
        sys.exit(1)
    print("rate limit key file matches the chain")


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
        ["forge", "test", "--list", "--json"], check=True, capture_output=True, text=True
    ).stdout
    # Compilation warnings may precede the JSON document.
    listing = json.loads(output[output.index("{"):])
    names = []
    for contracts in listing.values():
        for tests in contracts.values():
            names.extend(tests)
    return names


def cmd_coverage(spell_dir):
    expected = expected_tests(load_key_file(spell_dir))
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
    commands = {"update": cmd_update, "check": cmd_check, "coverage": cmd_coverage}
    if len(sys.argv) != 3 or sys.argv[1] not in commands:
        fail(f"usage: {sys.argv[0]} {{{'|'.join(commands)}}} <spell proposal dir>")
    commands[sys.argv[1]](sys.argv[2].rstrip("/"))


if __name__ == "__main__":
    main()
