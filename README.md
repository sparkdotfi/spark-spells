# Spark Spells

Governance spells for SparkDAO.

## Spell caster

Spells are automatically casted on a shareable forked network on each PR.

Do it manually by following [spell-caster readme](https://github.com/marsfoundation/spell-caster).

## PAU integration tests and rate limit key coverage

Every rate limit key that is live on a PAU's RateLimits contract must be exercised by an end-to-end test, before and
after the spell. Three pieces make that hold without any test depending on another:

- `src/proposals/<spell>/rate-limit-keys.json` lists, per chain and RateLimits contract, the controllers that use it and
  the keys that are live before (`pre`) and after (`post`) the spell, each with the labels
  (`<CONTROLLER>/<FACET>/<INSTANCE>`) of the tests that own it.
- `src/test-harness/PAUIntegrationTests.sol` has one test per label and phase, named
  `test_<CHAIN>_<CONTROLLER>_<pre|post>_<FACET>_<INSTANCE>`. Each calls a helper from `PAUE2EHelpers.sol` that takes the
  controller and the integration's parameters, and asserts that the keys it exercised are exactly its label's keys.
  `test_PAU_rateLimitKeyFile_*` check that `post` follows from `pre` and the spell's rate limit changes, that every
  enabled integration has a label, and that every listed controller uses its RateLimits contract.
- `script/rate_limit_keys.py` keeps the file in step with the chain at the spell's pinned fork blocks:

```bash
python3 script/rate_limit_keys.py update   src/proposals/<spell>  # rebuild `pre` from on-chain logs, keeping labels
python3 script/rate_limit_keys.py check    src/proposals/<spell>  # `pre` matches the chain and every key is labelled
python3 script/rate_limit_keys.py coverage src/proposals/<spell>  # every label has its test, and vice versa
```

For a new spell: pin its fork blocks, copy the previous spell's file, run `update`, label any new keys, and run the
suite. `test_PAU_rateLimitKeyFile_postKeysFollowFromSpell` prints any `post` key the spell adds or removes. Add a `post`
test for each integration the spell onboards and remove the tests of those it offboards. Keys that are live before
their integration can be used get a staged test that asserts why.

