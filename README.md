# Spark Spells

Governance spells for SparkDAO.

A spell is a set of payload contracts, one per chain, that the Spark executors run by `delegatecall`. This repository
holds the spell of the current cycle, the base contracts it builds on, and the tests that every spell must pass. Spells
that have been executed are not kept in the tree; they are in git history.

## Layout

| Path                         | What it is                                                              | Changes in a spell cycle |
| ---------------------------- | ----------------------------------------------------------------------- | ------------------------ |
| `src/proposals/<YYYYMMDD>/`  | The spell: one `Spark<Chain>_<YYYYMMDD>.sol` per chain and one test file | Yes, this is the spell   |
| `src/SparkPayload*.sol`      | Base contracts the payloads inherit                                     | Only if the spell needs it |
| `src/AaveV3PayloadBase.sol`  | SparkLend config engine wrapper inherited by the Ethereum payload       | Only if the spell needs it |
| `src/libraries/`             | Helpers used by payloads (`SLLHelpers`) and by tests                    | Only if the spell needs it |
| `src/test-harness/`          | Tests that run against every spell                                      | Only if the spell needs it |
| `lib/`                       | Dependencies, pinned as git submodules                                  | Only address registry and protocol bumps |
| `diffs/`                     | SparkLend configuration diff written by the tests for the current spell | Regenerated              |

A change outside `src/proposals/<YYYYMMDD>/` changes what every later spell is built on and tested with, so it deserves
its own review. Keep it in a separate commit from the spell.

## What a payload does

Read the spell file together with its base contract. The base contract runs code that the spell file does not show.

`SparkPayloadEthereum.execute()` runs, in this order:

1. The SparkLend config engine updates the spell declares (`newListings`, `capsUpdates`, `collateralsUpdates`, ...).
2. `_postExecute()`, which is where the spell's own actions are written.
3. One cross-chain message per `PAYLOAD_<CHAIN>` address set in the spell's constructor. Each message queues that
   payload on the chain's Spark executor.
4. A sweep of all accrued SparkLend reserves: stablecoin spTokens go to the ALM proxy, the rest go to the ALM
   operations multisig.

It also exposes `isExecutable()`, which limits execution to Monday to Friday, 14:00 to 21:00 UTC.

`SparkPayloadGnosis.execute()` runs steps 1 and 2 only. Payloads on the other chains have a plain `execute()` with
nothing around it.

## Tests

Each spell has one test file, `src/proposals/<YYYYMMDD>/Spell_<YYYYMMDD>.t.sol`. Its inputs are declared once, in
`spell_<YYYYMMDD>()`:

```solidity
function spell_20261217() pure returns (SpellConfig memory config) {
    config.id       = 20261217;
    config.forkDate = 1796985000;

    config.deployedPayloads = new DeployedPayload[](1);

    config.deployedPayloads[0] = DeployedPayload(ChainIdUtils.Ethereum(), 0x...);
}
```

- `id` selects `Spark<Chain>_<id>` as the payload source on each chain. A chain with no such contract has no payload.
- `forkDate` is the timestamp at which every chain is forked.
- `deployedPayloads` lists the payloads that are already deployed. Leave it empty while the spell is in development:
  the tests then deploy the local source. Once an address is listed, the tests execute the deployed contract.

Every test contract in the file passes this config to the harness with `constructor() SpellRunner(spell_<YYYYMMDD>()) {}`
and inherits one of the harness suites:

| Suite                      | Checks                                                                                      |
| -------------------------- | ------------------------------------------------------------------------------------------- |
| `SpellTests`               | Deployed bytecode matches the local source on every chain; the Ethereum payload points at the listed payloads of the other chains; reserves are swept; the Spark proxy's storage is untouched; office hours |
| `SparklendTests`           | SparkLend still works end to end after the spell; oracles, token implementations, freezer and cap automator are intact; writes the configuration diff to `diffs/` |
| `SparkLiquidityLayerTests` | Every Spark Liquidity Layer integration still works end to end after the spell, on every chain, including the cross-chain routes |

The spell's own tests, one or more per item of the forum post, go in the same contracts.

### Running

```bash
cp .env.example .env
```

Fill in the RPC URLs and the Etherscan key, then:

```bash
forge test
```

The tests resolve `forkDate` to a block on each chain through the Etherscan API and write the SparkLend diff with
`npx @marsfoundation/aave-cli`, both through `ffi`. They need network access, `curl` and Node.

## Reviewing a spell

1. Compare each payload with the forum post, item by item. Every address, amount and rate limit in the post should map
   to a line in a payload, and every line in a payload to an item in the post.
2. Check that each item has a test asserting the state before and after execution.
3. Review any change outside `src/proposals/<YYYYMMDD>/` on its own, including submodule bumps. `foundry.lock` must
   agree with the submodule commits.
4. After deployment, check that `spell_<YYYYMMDD>()` lists every deployed payload, that the Ethereum payload's
   constructor sets the same addresses for the other chains, and that CI passes. `SpellTests` then proves that the
   code at those addresses is the reviewed source and that it executes through the Star Guard.

The checklist for deployment, handoff and merge is in the pull request template.

## Spell caster

Spells are automatically cast on a shareable forked network on each PR.

Do it manually by following the [spell-caster readme](https://github.com/marsfoundation/spell-caster).
