# Spark Spells

Governance spells for SparkDAO.

## Spell caster

Spells are automatically casted on a shareable forked network on each PR.

Do it manually by following [spell-caster readme](https://github.com/marsfoundation/spell-caster).

## Chains

`config/chains.json` lists every chain the tests fork, in order: its ChainIdUtils name, chain id, forge alias, RPC URL
environment variable (with a public fallback where one serves archive state), test name prefix and address registry
file. `SpellRunner` and `script/rate_limit_keys.py` both read it. A chain added there also needs its fork block in the
checkpoint (`update`), its executor and bridges in `SpellRunner._setupDomains`, and its RPC secret in
`.github/workflows/test.yml`.

## PAU integration tests and rate limit key coverage

Every rate limit key that is live on a PAU's RateLimits contract must be exercised by an end-to-end test, before and
after the spell. Three pieces make that hold without any test depending on another:

- `checkpoints/rate-limit-keys.json` is project-wide. Per chain it gives the fork block every spell test runs at and,
  per RateLimits contract, the controllers that use it and the keys that are live at that block (`pre`) and after the
  spell under test (`post`), each with the labels (`<CONTROLLER>/<FACET>/<INSTANCE>`) of the tests that own it.
  RateLimits contracts of legacy ALM controllers are listed under the controller name `ALM` with unlabelled keys; the
  legacy batch E2E tests read their keys from here.
- `src/test-harness/PAUIntegrationTests.sol` has one test per label and phase, named
  `test_<CHAIN>_<CONTROLLER>_<pre|post>_<FACET>_<INSTANCE>`. Each calls a helper from `PAUE2EHelpers.sol` that takes the
  controller and the integration's parameters, and asserts that the keys it exercised are exactly its label's keys.
  `test_PAU_rateLimitKeyFile_*` check that `post` follows from `pre` and the spell's rate limit changes, that every
  enabled integration has a label, that every listed controller uses its RateLimits contract, and that only non-PAU
  controllers are listed as `ALM` (legacy entries skip the label checks).
- `script/rate_limit_keys.py` keeps the checkpoint in step with the chain. The checkpoint on `origin/master` (or
  `--base <ref>`) is trusted, so a `pre` set is derived from it plus only the `RateLimitDataSet` logs since its block,
  over RPC. No block explorer API is used.

The checkpoint on a PR's branch is not trusted. `test_PAU_rateLimitKeyFile_matchesChain` runs `check` through ffi, so
`forge test` alone verifies the branch's checkpoint against `origin/master` and the chain: fetch `master` first. `check`
rebuilds every `pre` set, and requires every RateLimits contract and controller on `master` to stay unchanged (a
RateLimits contract may leave once none of its keys is live). It also requires a controller to be named `ALM` exactly
when it is not a PAU controller. Reviewers still need to read any change to the script, the workflow or the harness;
a change to the checkpoint alone needs no review by eye.

```bash
python3 script/rate_limit_keys.py update --time <unix>          # every chain's first block at or after a time
python3 script/rate_limit_keys.py update --head                 # the same, for the latest time all chains reached
python3 script/rate_limit_keys.py add --chain <chain> --controller <NAME>=<controller>  # list a new PAU
python3 script/rate_limit_keys.py check                         # blocks and `pre` match, every PAU key is labelled
python3 script/rate_limit_keys.py coverage                      # every label has its test, and vice versa
```

Fork blocks are taken at one time on every chain (`check` allows 12s of difference), since cross-chain tests relay
messages between forks. For a new spell: move the checkpoint to the spell's fork time with `update`, label any new keys, and run the suite.
`update` keeps the spell's own `post` changes on top of the new `pre`. If the spell merged on `master` has not executed by the new fork time, `update` warns: its changes are not in `pre` and stay in `post`, which is right only if this spell's tests execute that spell first. `test_PAU_rateLimitKeyFile_postKeysFollowFromSpell`
prints any `post` key the spell adds or removes. Add a `post` test for each integration the spell onboards and remove the
tests of those it offboards. Keys that are live before their integration can be used get a staged test that asserts why.

To onboard a PAU (deployed and configured inside or outside this repo): `add` it, which reads its RateLimits contract
from the controller, then `update`. If it was configured before the fork block, its keys land in `pre` unlabelled: label
them and write their tests. If the spell configures it, `pre` is empty and the spell's keys go in `post`. A RateLimits
contract deployed after the fork block gets an empty `pre`, and its controller must exist once the spell has executed.
`check` fails while any `*PAU_CONTROLLER` of the address registry is missing from the checkpoint.

