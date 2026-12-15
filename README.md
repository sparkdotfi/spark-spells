# Spark Spells

Governance spells for SparkDAO.

## Tests

```bash
forge test
```

Foundry 1.9.0 or later is required (`foundryup`). Earlier versions share each fork's `block.timestamp` between tests
that run in parallel, which makes the multi-chain tests fail intermittently.

Every chain is forked at its block at the spell's `_blockDate`. The blocks are resolved on the first run and kept in
`cache/fork-blocks`, and the state fetched from the RPCs is kept in `~/.foundry/cache/rpc`, so later runs with the same
`_blockDate` make almost no network requests.

## Spell caster

Spells are automatically casted on a shareable forked network on each PR.

Do it manually by following [spell-caster readme](https://github.com/marsfoundation/spell-caster).
