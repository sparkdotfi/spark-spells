// SPDX-License-Identifier: AGPL-3.0

pragma solidity ^0.8.0;

import { IERC4626 } from "forge-std/interfaces/IERC4626.sol";
import { VmSafe }   from "forge-std/Vm.sol";
import { console2 } from "forge-std/console2.sol";

import { IAccessControlEnumerable } from "openzeppelin-contracts/contracts/access/extensions/IAccessControlEnumerable.sol";
import { IERC20 }                   from "openzeppelin-contracts/contracts/token/ERC20/IERC20.sol";
import { IERC20Metadata }           from "openzeppelin-contracts/contracts/token/ERC20/extensions/IERC20Metadata.sol";

import { IController } from "diamond-pau/src/interfaces/IController.sol";
import { IRateLimits } from "diamond-pau/src/interfaces/IRateLimits.sol";

import { ICCTPController }          from "diamond-pau/src/facets/cctp/ICCTPController.sol";
import { IERC4626Controller }       from "diamond-pau/src/facets/erc4626/IERC4626Controller.sol";
import { ILayerZeroController }     from "diamond-pau/src/facets/layer-zero/ILayerZeroController.sol";
import { ILayerZeroFacet }          from "diamond-pau/src/facets/layer-zero/ILayerZeroFacet.sol";
import { ISparkVaultController }    from "diamond-pau/src/facets/spark-vault/ISparkVaultController.sol";
import { ISwapAssetController }     from "diamond-pau/src/facets/swap-asset/ISwapAssetController.sol";
import { ITransferAssetController } from "diamond-pau/src/facets/transfer-asset/ITransferAssetController.sol";

import { Domain, DomainHelpers } from "xchain-helpers/testing/Domain.sol";
import { RecordedLogs }          from "xchain-helpers/testing/utils/RecordedLogs.sol";

import { ISparkVaultV2Like } from "../interfaces/Interfaces.sol";

import { SpellRunner } from "./SpellRunner.sol";

/// @dev pau-administered-agent: its actors may make it call any target.
interface IPAUAgentLike {

    function actorCount() external view returns (uint256);

    function getActor(uint256 index) external view returns (address);

    function getIsActor(address account) external view returns (bool);

    function call(address target, bytes memory data) external payable returns (bytes memory result);

}

interface IPAUOFTLike {

    function peers(uint32 endpointId) external view returns (bytes32);

    function token() external view returns (address);

}

/**
 * @notice Helpers for end-to-end tests of PAU controller integrations, and checks of the spell's rate limit key file.
 *
 *         Every helper takes the controller it tests: the ALM proxy and RateLimits contract are read from it, so any
 *         number of PAUs per chain, and any sharing of RateLimits contracts between controllers, needs no extra setup.
 *
 *         `src/proposals/<spellId>/rate-limit-keys.json` lists, per chain and RateLimits contract, the controllers that
 *         use it and the rate limit keys that are live before (`pre`) and after (`post`) the spell, each with the
 *         labels (`<CONTROLLER>/<FACET>/<INSTANCE>`) of the tests that exercise it. Each E2E helper asserts that the
 *         keys it exercised are exactly the keys the file gives its label in the current phase. Together with
 *         `script/rate_limit_keys.py` (the file matches the chain, and every label has a test) this proves that every
 *         live key is tested, without any test depending on another.
 */
abstract contract PAUE2EHelpers is SpellRunner {

    using DomainHelpers for Domain;

    struct RateLimitKey {
        uint256 chainId;
        address rateLimits;
        bytes32 key;
    }

    struct KeyFileEntry {
        uint256  chainId;
        address  rateLimits;
        bytes32  key;
        string[] labels;
    }

    struct KeyFileRateLimits {
        uint256   chainId;
        address   rateLimits;
        string[]  controllerNames;
        address[] controllers;
    }

    struct SwapAssetE2EVars {
        address proxy;
        address rateLimits;
        address counterpartyProxy;
        address counterpartyRateLimits;
        bytes32 initiateOutKey;
        bytes32 initiateInKey;
        bytes32 completeInKey;
        bytes32 completeOutKey;
        uint256 initiateOutBefore;
        uint256 initiateInBefore;
        uint256 completeInBefore;
        uint256 completeOutBefore;
        uint256 amountIn;
    }

    bytes32 internal constant PAU_ALLOCATOR_ROLE = keccak256("ALLOCATOR_ROLE");

    bytes32 internal constant RATE_LIMIT_DATA_SET = IRateLimits.RateLimitDataSet.selector;

    string internal constant PRE  = "pre";
    string internal constant POST = "post";

    // Key file controller name of a legacy (spark-alm-controller) controller. Its keys are covered by the legacy batch
    // E2E tests, so they carry no labels.
    string internal constant LEGACY_CONTROLLER = "ALM";

    string internal _pauPhase;

    /**********************************************************************************************/
    /*** Phases                                                                                 ***/
    /**********************************************************************************************/

    /// @dev Runs the test on `chainId` against the state before the spell.
    modifier preExecution(uint256 chainId) {
        _pauPhase = PRE;

        chainData[chainId].domain.selectFork();

        _;
    }

    /// @dev Executes the spell on every chain, then runs the test on `chainId`.
    modifier postExecution(uint256 chainId) {
        _pauPhase = POST;

        _executeAllPayloadsAndBridges();

        chainData[chainId].domain.selectFork();

        _;
    }

    /**********************************************************************************************/
    /*** Rate limit key file checks                                                             ***/
    /**********************************************************************************************/

    /// @dev No contract lists its rate limit keys, so `pre` can only be checked against the chain's event history. The
    ///      script does that trusting nothing on this branch: only the checkpoint on origin/master and the chain. It also
    ///      checks fork block alignment, labels and the checkpoint's structure against origin/master.
    function test_PAU_rateLimitKeyFile_matchesChain() external {
        string[] memory command = new string[](3);
        command[0] = "python3";
        command[1] = "script/rate_limit_keys.py";
        command[2] = "check";

        VmSafe.FfiResult memory result = vm.tryFfi(command);

        if (result.exitCode != 0) console2.log(string(result.stderr));

        assertEq(result.exitCode, 0, "PAUE2E/checkpoint-does-not-match-chain (see python3 script/rate_limit_keys.py check)");
    }

    /// @dev Every controller in the key file uses the RateLimits contract it is listed under, before and after the spell.
    function test_PAU_rateLimitKeyFile_controllersUseTheirRateLimits() external {
        _assertControllersUseTheirRateLimits(PRE);

        _executeAllPayloadsAndBridges();

        _assertControllersUseTheirRateLimits(POST);
    }

    /// @dev The `post` key sets are the `pre` key sets with the spell's `RateLimitDataSet` events applied.
    function test_PAU_rateLimitKeyFile_postKeysFollowFromSpell() external {
        KeyFileRateLimits[] memory entries = _keyFileRateLimits();

        RecordedLogs.init();

        _executeAllPayloadsAndBridges();

        VmSafe.Log[] memory logs = RecordedLogs.getLogs();

        bool matches = true;

        for (uint256 i; i < entries.length; ++i) {
            bytes32[] memory expected = _keys(_keyFileEntries(PRE), entries[i].chainId, entries[i].rateLimits);

            for (uint256 j; j < logs.length; ++j) {
                if (logs[j].emitter != entries[i].rateLimits || logs[j].topics[0] != RATE_LIMIT_DATA_SET) continue;

                ( uint256 maxAmount, , , ) = abi.decode(logs[j].data, (uint256, uint256, uint256, uint256));

                expected = maxAmount == 0
                    ? _without(expected, logs[j].topics[1])
                    : _with(expected, logs[j].topics[1]);
            }

            bytes32[] memory listed = _keys(_keyFileEntries(POST), entries[i].chainId, entries[i].rateLimits);

            if (_sameKeys(expected, listed)) continue;

            matches = false;

            console2.log("post keys differ for chain", entries[i].chainId, "RateLimits", entries[i].rateLimits);

            for (uint256 j; j < expected.length; ++j) {
                if (!_contains(listed, expected[j])) console2.log("  missing from post:", vm.toString(expected[j]));
            }

            for (uint256 j; j < listed.length; ++j) {
                if (!_contains(expected, listed[j])) console2.log("  not live after the spell:", vm.toString(listed[j]));
            }
        }

        assertTrue(matches, "PAUE2E/post-keys-differ-from-spell");
    }

    /// @dev Every integration enabled on a controller has a label in the key file for a key in its RateLimits.
    function test_PAU_rateLimitKeyFile_integrationsHaveLabels() external {
        _assertIntegrationsHaveLabels(PRE);

        _executeAllPayloadsAndBridges();

        _assertIntegrationsHaveLabels(POST);
    }

    function _assertControllersUseTheirRateLimits(string memory phase) internal {
        KeyFileRateLimits[] memory entries = _keyFileRateLimits();

        for (uint256 i; i < entries.length; ++i) {
            chainData[entries[i].chainId].domain.selectFork();

            for (uint256 j; j < entries[i].controllers.length; ++j) {
                if (_notDeployedYet(entries[i].controllers[j], entries[i].controllerNames[j], phase)) continue;

                assertEq(
                    IController(entries[i].controllers[j]).rateLimits(),
                    entries[i].rateLimits,
                    string.concat("PAUE2E/controller-rate-limits-mismatch: ", entries[i].controllerNames[j])
                );

                // Only a controller that is not a PAU may be listed as legacy, which skips the label checks.
                assertEq(
                    _isPAUController(entries[i].controllers[j]),
                    !_eq(entries[i].controllerNames[j], LEGACY_CONTROLLER),
                    string.concat("PAUE2E/controller-kind-mismatch: ", entries[i].controllerNames[j])
                );
            }
        }
    }

    function _assertIntegrationsHaveLabels(string memory phase) internal {
        KeyFileRateLimits[] memory entries     = _keyFileRateLimits();
        KeyFileEntry[]      memory fileEntries = _keyFileEntries(phase);

        for (uint256 i; i < entries.length; ++i) {
            chainData[entries[i].chainId].domain.selectFork();

            for (uint256 j; j < entries[i].controllers.length; ++j) {
                if (_eq(entries[i].controllerNames[j], LEGACY_CONTROLLER)) continue;  // Not a PAU: no integrations.

                if (_notDeployedYet(entries[i].controllers[j], entries[i].controllerNames[j], phase)) continue;

                IController.Integration[] memory integrations = IController(entries[i].controllers[j]).integrations();

                for (uint256 k; k < integrations.length; ++k) {
                    string memory facet = vm.replace(_toString(integrations[k].id), "_FACET", "");

                    assertTrue(
                        _hasFacetLabel(fileEntries, entries[i].chainId, entries[i].rateLimits, facet),
                        string.concat(
                            "PAUE2E/integration-without-label: ",
                            entries[i].controllerNames[j], " ", facet, " (", phase, ")"
                        )
                    );
                }
            }
        }
    }

    /// @dev A controller listed in the checkpoint may be deployed after the fork block, by the spell or before it
    ///      executes; it must exist once the spell has executed.
    function _notDeployedYet(address controller, string memory name, string memory phase) internal view returns (bool) {
        if (controller.code.length != 0) return false;

        require(_eq(phase, PRE), string.concat("PAUE2E/controller-not-deployed-after-spell: ", name));

        return true;
    }

    function _hasFacetLabel(
        KeyFileEntry[] memory entries,
        uint256               chainId,
        address               rateLimits,
        string memory         facet
    )
        internal pure returns (bool)
    {
        for (uint256 i; i < entries.length; ++i) {
            if (entries[i].chainId != chainId || entries[i].rateLimits != rateLimits) continue;

            for (uint256 j; j < entries[i].labels.length; ++j) {
                if (_eq(vm.split(entries[i].labels[j], "/")[1], facet)) return true;
            }
        }

        return false;
    }

    /**********************************************************************************************/
    /*** Rate limit key file                                                                    ***/
    /**********************************************************************************************/

    function _keyFile() internal view returns (string memory) {
        return _checkpoint();
    }

    /// @dev The RateLimits contracts the checkpoint covers on a chain (none if it only gives the chain's fork block).
    function _keyFileRateLimitsOf(string memory json, string memory chainId) internal view returns (string[] memory) {
        string memory path = string.concat("$['", chainId, "'].rateLimits");

        if (!vm.keyExistsJson(json, path)) return new string[](0);

        return vm.parseJsonKeys(json, path);
    }

    function _keyFileRateLimits() internal view returns (KeyFileRateLimits[] memory entries) {
        string memory json = _keyFile();

        string[] memory chainIds = vm.parseJsonKeys(json, "$");

        uint256 count;

        for (uint256 i; i < chainIds.length; ++i) {
            count += _keyFileRateLimitsOf(json, chainIds[i]).length;
        }

        entries = new KeyFileRateLimits[](count);

        uint256 index;

        for (uint256 i; i < chainIds.length; ++i) {
            string[] memory rateLimits = _keyFileRateLimitsOf(json, chainIds[i]);

            for (uint256 j; j < rateLimits.length; ++j) {
                string memory path = string.concat("$['", chainIds[i], "'].rateLimits['", rateLimits[j], "'].controllers");

                string[]  memory names       = vm.parseJsonKeys(json, path);
                address[] memory controllers = new address[](names.length);

                for (uint256 k; k < names.length; ++k) {
                    controllers[k] = vm.parseJsonAddress(json, string.concat(path, "['", names[k], "']"));
                }

                entries[index++] = KeyFileRateLimits({
                    chainId         : vm.parseUint(chainIds[i]),
                    rateLimits      : vm.parseAddress(rateLimits[j]),
                    controllerNames : names,
                    controllers     : controllers
                });
            }
        }
    }

    function _keyFileListsRateLimits(uint256 chainId, address rateLimits) internal view returns (bool) {
        KeyFileRateLimits[] memory entries = _keyFileRateLimits();

        for (uint256 i; i < entries.length; ++i) {
            if (entries[i].chainId == chainId && entries[i].rateLimits == rateLimits) return true;
        }

        return false;
    }

    function _keyFileEntries(string memory phase) internal view returns (KeyFileEntry[] memory entries) {
        string memory json = _keyFile();

        string[] memory chainIds = vm.parseJsonKeys(json, "$");

        uint256 count;

        for (uint256 i; i < chainIds.length; ++i) {
            string[] memory rateLimits = _keyFileRateLimitsOf(json, chainIds[i]);

            for (uint256 j; j < rateLimits.length; ++j) {
                string memory path = string.concat("$['", chainIds[i], "'].rateLimits['", rateLimits[j], "'].", phase);

                if (vm.keyExistsJson(json, path)) count += vm.parseJsonKeys(json, path).length;
            }
        }

        entries = new KeyFileEntry[](count);

        uint256 index;

        for (uint256 i; i < chainIds.length; ++i) {
            string[] memory rateLimits = _keyFileRateLimitsOf(json, chainIds[i]);

            for (uint256 j; j < rateLimits.length; ++j) {
                string memory path = string.concat("$['", chainIds[i], "'].rateLimits['", rateLimits[j], "'].", phase);

                if (!vm.keyExistsJson(json, path)) continue;

                string[] memory keys = vm.parseJsonKeys(json, path);

                for (uint256 k; k < keys.length; ++k) {
                    entries[index++] = KeyFileEntry({
                        chainId    : vm.parseUint(chainIds[i]),
                        rateLimits : vm.parseAddress(rateLimits[j]),
                        key        : vm.parseBytes32(keys[k]),
                        labels     : vm.parseJsonStringArray(json, string.concat(path, "['", keys[k], "']"))
                    });
                }
            }
        }
    }

    /// @dev The keys a test exercised must be exactly the keys the key file gives its label in the current phase, on
    ///      the chain the test runs on. A label names one integration of one controller on one chain, so the same
    ///      label can appear on several chains (e.g. `SLL_PAU/CCTP/ETHEREUM` on every L2).
    function _assertLabelKeys(string memory label, RateLimitKey[] memory exercised) internal view {
        require(bytes(_pauPhase).length != 0, "PAUE2E/no-phase");

        KeyFileEntry[] memory entries = _keyFileEntries(_pauPhase);

        for (uint256 i; i < exercised.length; ++i) {
            bool owned;

            for (uint256 j; j < entries.length; ++j) {
                if (
                    entries[j].chainId    == exercised[i].chainId    &&
                    entries[j].rateLimits == exercised[i].rateLimits &&
                    entries[j].key        == exercised[i].key
                ) {
                    owned = _hasLabel(entries[j].labels, label);
                    break;
                }
            }

            assertTrue(
                owned,
                string.concat(
                    "PAUE2E/key-not-owned-by-label: ", label, " ", vm.toString(exercised[i].key), " (", _pauPhase, ")"
                )
            );
        }

        for (uint256 j; j < entries.length; ++j) {
            if (entries[j].chainId != block.chainid || !_hasLabel(entries[j].labels, label)) continue;

            bool found;

            for (uint256 i; i < exercised.length; ++i) {
                if (
                    entries[j].chainId    == exercised[i].chainId    &&
                    entries[j].rateLimits == exercised[i].rateLimits &&
                    entries[j].key        == exercised[i].key
                ) {
                    found = true;
                    break;
                }
            }

            assertTrue(
                found,
                string.concat(
                    "PAUE2E/label-key-not-exercised: ", label, " ", vm.toString(entries[j].key), " (", _pauPhase, ")"
                )
            );
        }
    }

    /**********************************************************************************************/
    /*** Integration E2E helpers                                                                ***/
    /**********************************************************************************************/

    /// @dev For keys set ahead of their use: the label's keys on this chain are live. Pair with an assertion of why
    ///      the integration cannot be used yet, e.g. `_assertIntegrationNotEnabled`.
    function _assertStagedKeys(string memory label) internal view {
        KeyFileEntry[] memory entries = _keyFileEntries(_pauPhase);

        uint256 count;

        for (uint256 i; i < entries.length; ++i) {
            if (entries[i].chainId == block.chainid && _hasLabel(entries[i].labels, label)) ++count;
        }

        assertGt(count, 0, "PAUE2E/staged-label-without-keys");

        RateLimitKey[] memory staged = new RateLimitKey[](count);

        uint256 index;

        for (uint256 i; i < entries.length; ++i) {
            if (entries[i].chainId != block.chainid || !_hasLabel(entries[i].labels, label)) continue;

            assertGt(
                IRateLimits(entries[i].rateLimits).getRateLimitData(entries[i].key).maxAmount,
                0,
                string.concat("PAUE2E/staged-key-not-live: ", vm.toString(entries[i].key))
            );

            staged[index++] = RateLimitKey({ chainId: entries[i].chainId, rateLimits: entries[i].rateLimits, key: entries[i].key });
        }

        _assertLabelKeys(label, staged);
    }

    function _assertIntegrationNotEnabled(address controller, bytes32 integrationId) internal view {
        IController.Integration[] memory integrations = IController(controller).integrations();

        for (uint256 i; i < integrations.length; ++i) {
            assertTrue(integrations[i].id != integrationId, "PAUE2E/integration-already-enabled");
        }
    }

    function _assertSparkVaultTakerNotGranted(address controller, address sparkVault) internal view {
        assertFalse(
            ISparkVaultV2Like(sparkVault).hasRole(ISparkVaultV2Like(sparkVault).TAKER_ROLE(), IController(controller).proxy()),
            "PAUE2E/spark-vault-taker-already-granted"
        );
    }

    /// @dev Transfers USDC through CCTP from `controller` to `destinationDomain`.
    function _e2eCCTP(string memory label, address controller, uint32 destinationDomain, uint256 amount) internal {
        address proxy      = IController(controller).proxy();
        address rateLimits = IController(controller).rateLimits();
        address usdc       = ICCTPController(controller).cctp_usdc();

        bytes32 cctpKey   = ICCTPController(controller).cctp_toCCTPRateLimitKey();
        bytes32 domainKey = ICCTPController(controller).cctp_getToDomainRateLimitKey(destinationDomain);

        ( bytes32 mintRecipient, uint32 feeCapRate, ) = ICCTPController(controller).cctp_getDomainParameters(destinationDomain);

        assertTrue(mintRecipient != bytes32(0), "PAUE2E/cctp-domain-not-configured");

        _assertRateLimitEnforced(
            controller,
            rateLimits,
            domainKey,
            abi.encodeCall(ICCTPController.cctp_transfer, (_limitPlusOne(rateLimits, domainKey), destinationDomain, feeCapRate))
        );

        uint256 cctpLimit   = IRateLimits(rateLimits).getCurrentRateLimit(cctpKey);
        uint256 domainLimit = IRateLimits(rateLimits).getCurrentRateLimit(domainKey);

        _pauDeal(usdc, proxy, amount);

        uint256 balance = IERC20(usdc).balanceOf(proxy);

        _callAsAllocator(controller, abi.encodeCall(ICCTPController.cctp_transfer, (amount, destinationDomain, feeCapRate)));

        assertEq(IERC20(usdc).balanceOf(proxy), balance - amount, "PAUE2E/cctp-usdc-not-sent");

        _assertDecreased(rateLimits, cctpKey,   cctpLimit,   amount);
        _assertDecreased(rateLimits, domainKey, domainLimit, amount);

        _assertRefills(rateLimits, cctpKey);
        _assertRefills(rateLimits, domainKey);

        RateLimitKey[] memory exercised = new RateLimitKey[](2);
        exercised[0] = RateLimitKey({ chainId: block.chainid, rateLimits: rateLimits, key: cctpKey });
        exercised[1] = RateLimitKey({ chainId: block.chainid, rateLimits: rateLimits, key: domainKey });

        _assertLabelKeys(label, exercised);
    }

    /// @dev Deposits `amount` of the vault's asset into `token`, then withdraws what the shares are worth.
    function _e2eERC4626(string memory label, address controller, address token, uint256 amount) internal {
        address rateLimits = IController(controller).rateLimits();

        bytes32 depositKey  = IERC4626Controller(controller).erc4626_getDepositRateLimitKey(token, IERC4626(token).asset());
        bytes32 withdrawKey = IERC4626Controller(controller).erc4626_getWithdrawRateLimitKey(token);

        _assertRateLimitEnforced(
            controller,
            rateLimits,
            depositKey,
            abi.encodeCall(IERC4626Controller.erc4626_deposit, (token, _limitPlusOne(rateLimits, depositKey), 0))
        );

        uint256 shares = _erc4626Deposit(controller, token, depositKey, amount);

        _erc4626Withdraw(controller, token, depositKey, withdrawKey, shares);

        _assertRefills(rateLimits, depositKey);
        _assertRefills(rateLimits, withdrawKey);

        RateLimitKey[] memory exercised = new RateLimitKey[](2);
        exercised[0] = RateLimitKey({ chainId: block.chainid, rateLimits: rateLimits, key: depositKey });
        exercised[1] = RateLimitKey({ chainId: block.chainid, rateLimits: rateLimits, key: withdrawKey });

        _assertLabelKeys(label, exercised);
    }

    function _erc4626Deposit(address controller, address token, bytes32 depositKey, uint256 amount)
        internal returns (uint256 shares)
    {
        address proxy      = IController(controller).proxy();
        address rateLimits = IController(controller).rateLimits();
        address asset      = IERC4626(token).asset();

        uint256 depositLimit = IRateLimits(rateLimits).getCurrentRateLimit(depositKey);

        _pauDeal(asset, proxy, amount);

        uint256 assetBalance = IERC20(asset).balanceOf(proxy);
        uint256 shareBalance = IERC20(token).balanceOf(proxy);

        _callAsAllocator(controller, abi.encodeCall(IERC4626Controller.erc4626_deposit, (token, amount, 0)));

        shares = IERC20(token).balanceOf(proxy) - shareBalance;

        assertGt(shares, 0, "PAUE2E/erc4626-no-shares");
        assertEq(IERC20(asset).balanceOf(proxy), assetBalance - amount, "PAUE2E/erc4626-asset-not-deposited");

        _assertDecreased(rateLimits, depositKey, depositLimit, amount);
    }

    function _erc4626Withdraw(address controller, address token, bytes32 depositKey, bytes32 withdrawKey, uint256 shares)
        internal
    {
        address proxy      = IController(controller).proxy();
        address rateLimits = IController(controller).rateLimits();
        address asset      = IERC4626(token).asset();

        uint256 assets        = IERC4626(token).previewRedeem(shares);
        uint256 assetBalance  = IERC20(asset).balanceOf(proxy);
        uint256 depositLimit  = IRateLimits(rateLimits).getCurrentRateLimit(depositKey);
        uint256 withdrawLimit = IRateLimits(rateLimits).getCurrentRateLimit(withdrawKey);

        _callAsAllocator(controller, abi.encodeCall(IERC4626Controller.erc4626_withdraw, (token, assets, shares)));

        assertEq(IERC20(asset).balanceOf(proxy), assetBalance + assets, "PAUE2E/erc4626-asset-not-withdrawn");

        _assertDecreased(rateLimits, withdrawKey, withdrawLimit, assets);
        _assertIncreased(rateLimits, depositKey,  depositLimit,  assets);
    }

    /// @dev Bridges `amount` of the OFT's token to `destinationEndpointId` through LayerZero.
    function _e2eLayerZero(
        string memory label,
        address       controller,
        address       oft,
        uint32        destinationEndpointId,
        uint256       amount
    )
        internal
    {
        address proxy      = IController(controller).proxy();
        address rateLimits = IController(controller).rateLimits();
        address token      = IPAUOFTLike(oft).token();

        assertTrue(
            ILayerZeroController(controller).layerZero_getRecipient(destinationEndpointId) != bytes32(0),
            "PAUE2E/layer-zero-recipient-not-set"
        );

        bytes32 key = ILayerZeroController(controller).layerZero_getTransferRateLimitKey(
            oft,
            IPAUOFTLike(oft).peers(destinationEndpointId),
            destinationEndpointId,
            token
        );

        _assertRateLimitEnforced(
            controller,
            rateLimits,
            key,
            abi.encodeCall(ILayerZeroController.layerZero_transfer, (oft, _limitPlusOne(rateLimits, key), destinationEndpointId))
        );

        uint256 limit = IRateLimits(rateLimits).getCurrentRateLimit(key);

        _pauDeal(token, proxy, amount);

        uint256 balance = IERC20(token).balanceOf(proxy);

        ( , ILayerZeroFacet.MessagingFee memory fee )
            = ILayerZeroController(controller).layerZero_quoteTransfer(oft, amount, destinationEndpointId);

        _callAsAllocator(
            controller,
            abi.encodeCall(ILayerZeroController.layerZero_transfer, (oft, amount, destinationEndpointId)),
            fee.nativeFee
        );

        assertEq(IERC20(token).balanceOf(proxy), balance - amount, "PAUE2E/layer-zero-token-not-sent");

        _assertDecreased(rateLimits, key, limit, amount);
        _assertRefills(rateLimits, key);

        RateLimitKey[] memory exercised = new RateLimitKey[](1);
        exercised[0] = RateLimitKey({ chainId: block.chainid, rateLimits: rateLimits, key: key });

        _assertLabelKeys(label, exercised);
    }

    /// @dev Takes `amount` of a Spark Vault's asset into the controller's proxy.
    function _e2eSparkVaultTake(string memory label, address controller, address sparkVault, uint256 amount) internal {
        address proxy      = IController(controller).proxy();
        address rateLimits = IController(controller).rateLimits();
        address asset      = IERC4626(sparkVault).asset();

        bytes32 key = ISparkVaultController(controller).sparkVault_getTakeRateLimitKey(sparkVault);

        _assertRateLimitEnforced(
            controller,
            rateLimits,
            key,
            abi.encodeCall(ISparkVaultController.sparkVault_take, (sparkVault, _limitPlusOne(rateLimits, key)))
        );

        uint256 limit = IRateLimits(rateLimits).getCurrentRateLimit(key);

        _pauDeal(asset, sparkVault, amount);

        uint256 vaultBalance = IERC20(asset).balanceOf(sparkVault);
        uint256 proxyBalance = IERC20(asset).balanceOf(proxy);

        _callAsAllocator(controller, abi.encodeCall(ISparkVaultController.sparkVault_take, (sparkVault, amount)));

        assertEq(IERC20(asset).balanceOf(sparkVault), vaultBalance - amount, "PAUE2E/spark-vault-asset-not-taken");
        assertEq(IERC20(asset).balanceOf(proxy),      proxyBalance + amount, "PAUE2E/spark-vault-asset-not-received");

        _assertDecreased(rateLimits, key, limit, amount);
        _assertRefills(rateLimits, key);

        RateLimitKey[] memory exercised = new RateLimitKey[](1);
        exercised[0] = RateLimitKey({ chainId: block.chainid, rateLimits: rateLimits, key: key });

        _assertLabelKeys(label, exercised);
    }

    /// @dev Swaps `amountOut` of `assetOut` for `assetIn` with `counterpartyController`, then swaps the proceeds back.
    function _e2eSwapAsset(
        string memory label,
        address       controller,
        address       counterpartyController,
        address       assetOut,
        address       assetIn,
        uint256       amountOut
    )
        internal
    {
        RateLimitKey[] memory exercised = new RateLimitKey[](4);

        uint256 amountIn = _swapAssetE2E(exercised, controller, counterpartyController, assetOut, assetIn, amountOut);

        _swapAssetE2E(exercised, controller, counterpartyController, assetIn, assetOut, amountIn);

        _assertLabelKeys(label, exercised);
    }

    /// @dev One direction of `_e2eSwapAsset`. Both directions use the same four keys, so `exercised` is overwritten.
    function _swapAssetE2E(
        RateLimitKey[] memory exercised,
        address               controller,
        address               counterpartyController,
        address               assetOut,
        address               assetIn,
        uint256               amountOut
    )
        internal returns (uint256 amountIn)
    {
        SwapAssetE2EVars memory v;

        v.proxy                  = IController(controller).proxy();
        v.rateLimits             = IController(controller).rateLimits();
        v.counterpartyProxy      = IController(counterpartyController).proxy();
        v.counterpartyRateLimits = IController(counterpartyController).rateLimits();

        ISwapAssetController swap             = ISwapAssetController(controller);
        ISwapAssetController counterpartySwap = ISwapAssetController(counterpartyController);

        v.initiateOutKey = swap.swapAsset_getInitiateSwapRateLimitKey(assetOut, v.counterpartyProxy, counterpartyController, assetIn);
        v.initiateInKey  = swap.swapAsset_getInitiateSwapRateLimitKey(assetIn,  v.counterpartyProxy, counterpartyController, assetOut);
        v.completeInKey  = counterpartySwap.swapAsset_getCompleteSwapRateLimitKey(assetIn,  v.proxy, assetOut);
        v.completeOutKey = counterpartySwap.swapAsset_getCompleteSwapRateLimitKey(assetOut, v.proxy, assetIn);

        _assertRateLimitEnforced(
            controller,
            v.rateLimits,
            v.initiateOutKey,
            abi.encodeCall(
                ISwapAssetController.swapAsset_initiateSwap,
                (counterpartyController, assetOut, assetIn, _limitPlusOne(v.rateLimits, v.initiateOutKey))
            )
        );

        v.initiateOutBefore = IRateLimits(v.rateLimits).getCurrentRateLimit(v.initiateOutKey);
        v.initiateInBefore  = IRateLimits(v.rateLimits).getCurrentRateLimit(v.initiateInKey);
        v.completeInBefore  = IRateLimits(v.counterpartyRateLimits).getCurrentRateLimit(v.completeInKey);
        v.completeOutBefore = IRateLimits(v.counterpartyRateLimits).getCurrentRateLimit(v.completeOutKey);

        _pauDeal(assetOut, v.proxy, amountOut);

        uint256 assetOutBalance = IERC20(assetOut).balanceOf(v.proxy);
        uint256 assetInBalance  = IERC20(assetIn).balanceOf(v.proxy);

        // The counterparty pays `assetIn` out of its own proxy.
        _pauDeal(
            assetIn,
            v.counterpartyProxy,
            amountOut * 10 ** IERC20Metadata(assetIn).decimals() / 10 ** IERC20Metadata(assetOut).decimals()
        );

        _callAsAllocator(
            controller,
            abi.encodeCall(ISwapAssetController.swapAsset_initiateSwap, (counterpartyController, assetOut, assetIn, amountOut))
        );

        amountIn = IERC20(assetIn).balanceOf(v.proxy) - assetInBalance;

        assertGt(amountIn, 0, "PAUE2E/swap-asset-nothing-received");
        assertEq(IERC20(assetOut).balanceOf(v.proxy), assetOutBalance - amountOut, "PAUE2E/swap-asset-not-sent");

        _assertDecreased(v.rateLimits,             v.initiateOutKey, v.initiateOutBefore, amountOut);
        _assertIncreased(v.rateLimits,             v.initiateInKey,  v.initiateInBefore,  amountIn);
        _assertDecreased(v.counterpartyRateLimits, v.completeInKey,  v.completeInBefore,  amountIn);
        _assertIncreased(v.counterpartyRateLimits, v.completeOutKey, v.completeOutBefore, amountOut);

        exercised[0] = RateLimitKey({ chainId: block.chainid, rateLimits: v.rateLimits, key: v.initiateOutKey });
        exercised[1] = RateLimitKey({ chainId: block.chainid, rateLimits: v.rateLimits, key: v.initiateInKey });
        exercised[2] = RateLimitKey({ chainId: block.chainid, rateLimits: v.counterpartyRateLimits, key: v.completeInKey });
        exercised[3] = RateLimitKey({ chainId: block.chainid, rateLimits: v.counterpartyRateLimits, key: v.completeOutKey });
    }

    /// @dev Transfers `amount` of `asset` from the controller's proxy to `destination`.
    function _e2eTransferAsset(
        string memory label,
        address       controller,
        address       asset,
        address       destination,
        uint256       amount
    )
        internal
    {
        address proxy      = IController(controller).proxy();
        address rateLimits = IController(controller).rateLimits();

        bytes32 key = ITransferAssetController(controller).transferAsset_getTransferRateLimitKey(asset, destination);

        _assertRateLimitEnforced(
            controller,
            rateLimits,
            key,
            abi.encodeCall(ITransferAssetController.transferAsset_transfer, (asset, destination, _limitPlusOne(rateLimits, key)))
        );

        uint256 limit = IRateLimits(rateLimits).getCurrentRateLimit(key);

        _pauDeal(asset, proxy, amount);

        uint256 proxyBalance       = IERC20(asset).balanceOf(proxy);
        uint256 destinationBalance = IERC20(asset).balanceOf(destination);

        _callAsAllocator(controller, abi.encodeCall(ITransferAssetController.transferAsset_transfer, (asset, destination, amount)));

        assertEq(IERC20(asset).balanceOf(proxy),       proxyBalance - amount,       "PAUE2E/transfer-asset-not-sent");
        assertEq(IERC20(asset).balanceOf(destination), destinationBalance + amount, "PAUE2E/transfer-asset-not-received");

        _assertDecreased(rateLimits, key, limit, amount);
        _assertRefills(rateLimits, key);

        RateLimitKey[] memory exercised = new RateLimitKey[](1);
        exercised[0] = RateLimitKey({ chainId: block.chainid, rateLimits: rateLimits, key: key });

        _assertLabelKeys(label, exercised);
    }

    /**********************************************************************************************/
    /*** Rate limit assertions                                                                  ***/
    /**********************************************************************************************/

    function _assertDecreased(address rateLimits, bytes32 key, uint256 before, uint256 amount) internal view {
        uint256 current = IRateLimits(rateLimits).getCurrentRateLimit(key);

        if (before == type(uint256).max) {
            assertEq(current, type(uint256).max, "PAUE2E/unlimited-rate-limit-changed");
        } else {
            assertEq(current, before - amount, "PAUE2E/rate-limit-not-decreased");
        }
    }

    function _assertIncreased(address rateLimits, bytes32 key, uint256 before, uint256 amount) internal view {
        uint256 current   = IRateLimits(rateLimits).getCurrentRateLimit(key);
        uint256 maxAmount = IRateLimits(rateLimits).getRateLimitData(key).maxAmount;

        if (before == type(uint256).max) {
            assertEq(current, type(uint256).max, "PAUE2E/unlimited-rate-limit-changed");
        } else {
            assertEq(current, _min(before + amount, maxAmount), "PAUE2E/rate-limit-not-increased");
        }
    }

    /// @dev A limited key with a non-zero slope recovers to its maximum.
    function _assertRefills(address rateLimits, bytes32 key) internal {
        IRateLimits.RateLimitData memory data = IRateLimits(rateLimits).getRateLimitData(key);

        if (data.maxAmount == type(uint256).max || data.slope == 0) return;

        uint256 current = IRateLimits(rateLimits).getCurrentRateLimit(key);

        skip((data.maxAmount - current) / data.slope + 1);

        assertEq(IRateLimits(rateLimits).getCurrentRateLimit(key), data.maxAmount, "PAUE2E/rate-limit-not-refilled");
    }

    /// @dev Calling the controller with one more than the key's current limit reverts. Unlimited keys are skipped.
    function _assertRateLimitEnforced(address controller, address rateLimits, bytes32 key, bytes memory data) internal {
        if (IRateLimits(rateLimits).getCurrentRateLimit(key) == type(uint256).max) return;

        ( address caller, address to, bytes memory payload, ) = _agentCall(_allocator(controller), controller, data);

        vm.prank(caller);
        vm.expectRevert("RateLimits/rate-limit-exceeded");
        ( bool success, ) = to.call(payload);

        success;
    }

    function _limitPlusOne(address rateLimits, bytes32 key) internal view returns (uint256) {
        uint256 limit = IRateLimits(rateLimits).getCurrentRateLimit(key);

        return limit == type(uint256).max ? limit : limit + 1;
    }

    /**********************************************************************************************/
    /*** Calls                                                                                  ***/
    /**********************************************************************************************/

    /// @dev The single holder of the allocator role on the controller's access controls. A PAU has one allocator (its
    ///      administered agent); a second one is a change the tests should not pick between silently.
    function _allocator(address controller) internal view returns (address) {
        IAccessControlEnumerable accessControls = IAccessControlEnumerable(IController(controller).accessControls());

        require(accessControls.getRoleMemberCount(PAU_ALLOCATOR_ROLE) == 1, "PAUE2E/not-one-allocator");

        return accessControls.getRoleMember(PAU_ALLOCATOR_ROLE, 0);
    }

    function _callAsAllocator(address controller, bytes memory data) internal returns (bytes memory) {
        return _callAsAllocator(controller, data, 0);
    }

    function _callAsAllocator(address controller, bytes memory data, uint256 value) internal returns (bytes memory) {
        return _callAs(_allocator(controller), controller, data, value);
    }

    /// @dev Makes `account` call `target`, the way it happens on chain: if `account` is an administered agent, its
    ///      first actor calls it (recursively, if that actor is an agent too). Read from the current fork's state, so
    ///      it is right before and after a spell that changes who acts for whom.
    function _callAs(address account, address target, bytes memory data, uint256 value)
        internal returns (bytes memory result)
    {
        ( address caller, address to, bytes memory payload, uint256 depth ) = _agentCall(account, target, data);

        vm.deal(caller, caller.balance + value);

        vm.prank(caller);
        bool success;
        ( success, result ) = to.call{ value: value }(payload);

        if (!success) {
            assembly ("memory-safe") {
                revert(add(result, 32), mload(result))
            }
        }

        // Each agent returns its target's return data as `bytes`.
        for (uint256 i = 0; i < depth; ++i) {
            result = abi.decode(result, (bytes));
        }
    }

    /// @dev The externally driven `caller`, and the call (`to`, `payload`) it makes so that `account` calls `target`
    ///      with `data`, through `depth` agents. Each agent's first actor is used: an agent gives all of its actors the
    ///      same power, so which one acts does not change what is tested.
    function _agentCall(address account, address target, bytes memory data)
        internal view returns (address caller, address to, bytes memory payload, uint256 depth)
    {
        ( caller, to, payload ) = ( account, target, data );

        while (_isAgent(caller)) {
            require(depth < 8, "PAUE2E/agent-path-too-deep");
            require(IPAUAgentLike(caller).actorCount() > 0, "PAUE2E/agent-without-actor");

            payload = abi.encodeCall(IPAUAgentLike.call, (to, payload));
            to      = caller;
            caller  = IPAUAgentLike(caller).getActor(0);

            ++depth;
        }
    }

    /// @dev An administered agent answers `actorCount()` and, if it has actors, `getIsActor(getActor(0)) == true`. Multisigs
    ///      and other contracts revert on these (a Safe reverts on all three), or do not return a word for them.
    /// @dev A diamond-pau controller has access controls; a legacy ALM controller does not.
    function _isPAUController(address controller) internal view returns (bool) {
        ( bool success, bytes memory result ) = controller.staticcall(abi.encodeCall(IController.accessControls, ()));

        return success && result.length == 32;
    }

    function _isAgent(address account) internal view returns (bool) {
        if (account.code.length == 0) return false;

        ( bool success, bytes memory result ) = account.staticcall(abi.encodeCall(IPAUAgentLike.actorCount, ()));

        if (!success || result.length != 32) return false;

        // An agent without actors is still an agent: `_agentCall` rejects it rather than acting as the agent itself.
        if (abi.decode(result, (uint256)) == 0) return true;

        ( success, result ) = account.staticcall(abi.encodeCall(IPAUAgentLike.getActor, (0)));

        if (!success || result.length != 32) return false;

        address actor = abi.decode(result, (address));

        ( success, result ) = account.staticcall(abi.encodeCall(IPAUAgentLike.getIsActor, (actor)));

        return success && result.length == 32 && abi.decode(result, (bool));
    }

    /// @dev Adds `amount` to `account`'s balance of `asset`.
    function _pauDeal(address asset, address account, uint256 amount) internal {
        deal(asset, account, IERC20(asset).balanceOf(account) + amount);
    }

    /**********************************************************************************************/
    /*** Utilities                                                                              ***/
    /**********************************************************************************************/

    function _keys(KeyFileEntry[] memory entries, uint256 chainId, address rateLimits)
        internal pure returns (bytes32[] memory keys)
    {
        keys = new bytes32[](0);

        for (uint256 i; i < entries.length; ++i) {
            if (entries[i].chainId == chainId && entries[i].rateLimits == rateLimits) keys = _with(keys, entries[i].key);
        }
    }

    function _with(bytes32[] memory keys, bytes32 key) internal pure returns (bytes32[] memory result) {
        if (_contains(keys, key)) return keys;

        result = new bytes32[](keys.length + 1);

        for (uint256 i; i < keys.length; ++i) {
            result[i] = keys[i];
        }

        result[keys.length] = key;
    }

    function _without(bytes32[] memory keys, bytes32 key) internal pure returns (bytes32[] memory result) {
        if (!_contains(keys, key)) return keys;

        result = new bytes32[](keys.length - 1);

        uint256 index;

        for (uint256 i; i < keys.length; ++i) {
            if (keys[i] != key) result[index++] = keys[i];
        }
    }

    function _contains(bytes32[] memory keys, bytes32 key) internal pure returns (bool) {
        for (uint256 i; i < keys.length; ++i) {
            if (keys[i] == key) return true;
        }

        return false;
    }

    function _sameKeys(bytes32[] memory a, bytes32[] memory b) internal pure returns (bool) {
        if (a.length != b.length) return false;

        for (uint256 i; i < a.length; ++i) {
            if (!_contains(b, a[i])) return false;
        }

        return true;
    }

    function _hasLabel(string[] memory labels, string memory label) internal pure returns (bool) {
        for (uint256 i; i < labels.length; ++i) {
            if (_eq(labels[i], label)) return true;
        }

        return false;
    }

    function _eq(string memory a, string memory b) internal pure returns (bool) {
        return keccak256(bytes(a)) == keccak256(bytes(b));
    }

    function _min(uint256 a, uint256 b) internal pure returns (uint256) {
        return a < b ? a : b;
    }

    /// @dev An integration id is its name as a right-padded bytes32, e.g. "CCTP_FACET".
    function _toString(bytes32 id) internal pure returns (string memory) {
        uint256 length;

        while (length < 32 && id[length] != 0) ++length;

        bytes memory name = new bytes(length);

        for (uint256 i; i < length; ++i) {
            name[i] = id[i];
        }

        return string(name);
    }

}
