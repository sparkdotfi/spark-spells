// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.34;

import { VmSafe } from "../../../lib/forge-std/src/Vm.sol";

import { IERC20 }   from "../../../lib/openzeppelin-contracts/contracts/token/ERC20/IERC20.sol";
import { IERC4626 } from "../../../lib/openzeppelin-contracts/contracts/interfaces/IERC4626.sol";

import { ILayerZeroController }     from "../../../lib/diamond-pau/src/facets/layer-zero/ILayerZeroController.sol";
import { ILayerZeroFacet }          from "../../../lib/diamond-pau/src/facets/layer-zero/ILayerZeroFacet.sol";
import { ISparkVaultController }    from "../../../lib/diamond-pau/src/facets/spark-vault/ISparkVaultController.sol";
import { ISparkVaultFacet }         from "../../../lib/diamond-pau/src/facets/spark-vault/ISparkVaultFacet.sol";
import { ITransferAssetController } from "../../../lib/diamond-pau/src/facets/transfer-asset/ITransferAssetController.sol";
import { ITransferAssetFacet }      from "../../../lib/diamond-pau/src/facets/transfer-asset/ITransferAssetFacet.sol";

import { Arbitrum } from "../../../lib/spark-address-registry/src/Arbitrum.sol";
import { Ethereum } from "../../../lib/spark-address-registry/src/Ethereum.sol";

import { IRateLimits } from "../../../lib/spark-alm-controller/src/interfaces/IRateLimits.sol";

import { ChainIdUtils } from "../../libraries/ChainIdUtils.sol";

import { IStarGuardLike } from "../../interfaces/Interfaces.sol";

import { SparkPayloadEthereum } from "../../SparkPayloadEthereum.sol";

import { SparkEthereum_20261217_SLLTests } from "./Spell_20261217.t.sol";

interface IPauWiringLike {
    function accessControls() external view returns (address);
    function beacon() external view returns (address);
    function proxy() external view returns (address);
    function rateLimits() external view returns (address);
}

interface IHasRoleLike {
    function hasRole(bytes32 role, address account) external view returns (bool);
}

interface IAgentLike {
    function actorCount() external view returns (uint256);
    function call(address target, bytes memory data) external payable returns (bytes memory result);
    function getIsActor(address account) external view returns (bool);
}

contract Proto_20261217 is SparkEthereum_20261217_SLLTests {

    bytes32 internal constant CONTROLLER_ROLE = keccak256("CONTROLLER");

    bytes32 internal constant ROLE_GRANTED = keccak256("RoleGranted(bytes32,address,address)");
    bytes32 internal constant ROLE_REVOKED = keccak256("RoleRevoked(bytes32,address,address)");

    /**********************************************************************************************/
    /*** Gap 1: spUSDC PAU deployment config                                                    ***/
    /**********************************************************************************************/

    // RESULT: PASS. The v1.14.0 ALMProxy and RateLimits are not AccessControlEnumerable (getRoleMemberCount reverts),
    //         so exhaustiveness has to come from replaying RoleGranted/RoleRevoked events.
    function test_proto_ETHEREUM_spUsdcPau_deploymentConfig() external onChain(ChainIdUtils.Ethereum()) {
        // Non-enumerable: this is why `_assertOnlyRoleMember` cannot be used on these two contracts.
        vm.expectRevert();
        IAccessControlEnumerableLike(eth_spUSDCPAU_almProxy).getRoleMemberCount(DEFAULT_ADMIN_ROLE);

        vm.expectRevert();
        IAccessControlEnumerableLike(address(eth_spUSDCPAU_rateLimits)).getRoleMemberCount(DEFAULT_ADMIN_ROLE);

        // Net role members from the full event history: admin and CONTROLLER only.
        _assertNetRoleMembers(eth_spUSDCPAU_almProxy,            2);
        _assertNetRoleMembers(address(eth_spUSDCPAU_rateLimits), 2);

        // Every rate limit key ever set on the spUSDC PAU is an expected one.
        bytes32[] memory expectedKeys = new bytes32[](4);
        expectedKeys[0] = eth_spUSDCPAU_controller.cctp_toCCTPRateLimitKey();
        expectedKeys[1] = eth_spUSDCPAU_controller.cctp_getToDomainRateLimitKey(CCTP_DOMAIN_ID_XLAYER);
        expectedKeys[2] = _ethSpUsdc_susdc_depositKey();
        expectedKeys[3] = _ethSpUsdc_susdc_withdrawKey();

        VmSafe.EthGetLogs[] memory keyLogs = _getEvents(block.chainid, address(eth_spUSDCPAU_rateLimits), IRateLimits.RateLimitDataSet.selector);

        assertEq(keyLogs.length, 4);

        for (uint256 i; i < keyLogs.length; ++i) {
            assertTrue(_contains(expectedKeys, keyLogs[i].topics[1]), "unexpected rate limit key");
        }

        _assertSpUsdcPauWiring();
        _assertAgents();

        assertEq(IHasRoleLike(eth_spUSDCPAU_accessControls).hasRole(ALLOCATOR_ROLE, Ethereum.SPUSDC_PAU_ADMINISTERED_AGENT), true);

        _executeAllPayloadsAndBridges();

        _assertSpUsdcPauWiring();
        _assertAgents();

        // The old dedicated agent holds nothing on the PAU or the vault after the spell.
        assertEq(IHasRoleLike(eth_spUSDCPAU_accessControls).hasRole(ALLOCATOR_ROLE,           Ethereum.SPUSDC_PAU_ADMINISTERED_AGENT), false);
        assertEq(IHasRoleLike(eth_spUSDCPAU_accessControls).hasRole(DEFAULT_ADMIN_ROLE,       Ethereum.SPUSDC_PAU_ADMINISTERED_AGENT), false);
        assertEq(IHasRoleLike(address(eth_spUsdc)).hasRole(eth_spUsdc.TAKER_ROLE(),           Ethereum.SPUSDC_PAU_ADMINISTERED_AGENT), false);
        assertEq(IHasRoleLike(address(eth_spUsdc)).hasRole(eth_spUsdc.SETTER_ROLE(),          Ethereum.SPUSDC_PAU_ADMINISTERED_AGENT), false);
    }

    function _assertSpUsdcPauWiring() internal view {
        IPauWiringLike controller = IPauWiringLike(address(eth_spUSDCPAU_controller));

        assertEq(controller.beacon(),         Ethereum.SPARK_BEACON);
        assertEq(controller.proxy(),          eth_spUSDCPAU_almProxy);
        assertEq(controller.rateLimits(),     address(eth_spUSDCPAU_rateLimits));
        assertEq(controller.accessControls(), eth_spUSDCPAU_accessControls);

        assertEq(IHasRoleLike(eth_spUSDCPAU_almProxy).hasRole(DEFAULT_ADMIN_ROLE, Ethereum.SPARK_PROXY),               true);
        assertEq(IHasRoleLike(eth_spUSDCPAU_almProxy).hasRole(CONTROLLER_ROLE,    address(eth_spUSDCPAU_controller)), true);
        assertEq(IHasRoleLike(eth_spUSDCPAU_almProxy).hasRole(CONTROLLER_ROLE,    Ethereum.SPARK_PROXY),               false);
        assertEq(IHasRoleLike(eth_spUSDCPAU_almProxy).hasRole(CONTROLLER_ROLE,    Ethereum.ALM_CONTROLLER),            false);

        assertEq(IHasRoleLike(address(eth_spUSDCPAU_rateLimits)).hasRole(DEFAULT_ADMIN_ROLE, Ethereum.SPARK_PROXY),               true);
        assertEq(IHasRoleLike(address(eth_spUSDCPAU_rateLimits)).hasRole(CONTROLLER_ROLE,    address(eth_spUSDCPAU_controller)), true);
    }

    function _assertAgents() internal view {
        assertEq(IAgentLike(Ethereum.PLANNER_ADMINISTERED_AGENT).actorCount(),                              2);
        assertEq(IAgentLike(Ethereum.PLANNER_ADMINISTERED_AGENT).getIsActor(Ethereum.PLANNER_WALLET),       true);
        assertEq(IAgentLike(Ethereum.PLANNER_ADMINISTERED_AGENT).getIsActor(Ethereum.ALM_RELAYER_MULTISIG), true);

        assertEq(IAgentLike(Ethereum.SPARK_ADMINISTERED_AGENT).actorCount(),                                    1);
        assertEq(IAgentLike(Ethereum.SPARK_ADMINISTERED_AGENT).getIsActor(Ethereum.PLANNER_ADMINISTERED_AGENT), true);
    }

    function _assertNetRoleMembers(address target, uint256 expected) internal {
        VmSafe.EthGetLogs[] memory granted = _getEvents(block.chainid, target, ROLE_GRANTED);
        VmSafe.EthGetLogs[] memory revoked = _getEvents(block.chainid, target, ROLE_REVOKED);

        assertEq(granted.length - revoked.length, expected);
    }

    /**********************************************************************************************/
    /*** Gap 3: Ethereum spUSDT PAU limits at the boundary                                      ***/
    /**********************************************************************************************/

    // RESULT: see e2e-prototypes.sol header.
    function test_proto_ETHEREUM_spUsdtPau_rateLimitsEnforced() external onChain(ChainIdUtils.Ethereum()) {
        _executeDecember3Spell();

        _executeAllPayloadsAndBridges();

        bytes32 takeKey     = ISparkVaultFacet(Ethereum.SPARK_VAULT_FACET).getTakeRateLimitKey(Ethereum.SPARK_VAULT_V2_SPUSDT);
        bytes32 transferKey = ITransferAssetFacet(Ethereum.TRANSFER_ASSET_FACET).getTransferRateLimitKey(Ethereum.USDT, Ethereum.SPARK_VAULT_V2_SPUSDT);
        bytes32 arbitrumKey = _ethSpUsdt_layerZero_transferKey(LZ_EID_ARBITRUM);
        bytes32 xlayerKey   = _ethSpUsdt_layerZero_transferKey(LZ_EID_XLAYER);

        address controller = Ethereum.SPUSDT_PAU_CONTROLLER;
        address proxy      = Ethereum.SPUSDT_PAU_ALM_PROXY;
        address vault      = Ethereum.SPARK_VAULT_V2_SPUSDT;

        deal(Ethereum.USDT, vault, 30_000_000e6);
        deal(Ethereum.USDT, proxy, 0);

        // Take above the old 10,000,000 maximum in one call.
        _asPlanner(controller, abi.encodeCall(ISparkVaultController.sparkVault_take, (vault, 30_000_000e6)), 0);

        assertEq(eth_usdt.balanceOf(vault), 0);
        assertEq(eth_usdt.balanceOf(proxy), 30_000_000e6);

        assertEq(eth_spUSDTPAU_rateLimits.getCurrentRateLimit(takeKey), type(uint256).max);

        // Transfer back: max + 1 reverts, max succeeds.
        assertEq(eth_spUSDTPAU_rateLimits.getCurrentRateLimit(transferKey), 25_000_000e6);

        vm.expectRevert("RateLimits/rate-limit-exceeded");
        _asPlanner(controller, abi.encodeCall(ITransferAssetController.transferAsset_transfer, (Ethereum.USDT, vault, 25_000_000e6 + 1)), 0);

        _asPlanner(controller, abi.encodeCall(ITransferAssetController.transferAsset_transfer, (Ethereum.USDT, vault, 25_000_000e6)), 0);

        assertEq(eth_usdt.balanceOf(vault), 25_000_000e6);
        assertEq(eth_usdt.balanceOf(proxy), 5_000_000e6);

        assertEq(eth_spUSDTPAU_rateLimits.getCurrentRateLimit(transferKey), 0);

        // LayerZero to Arbitrum: 5,000,000 maximum.
        deal(Ethereum.USDT, proxy, 30_000_000e6 + 2);

        uint256 adapterBalance = eth_usdt.balanceOf(Ethereum.USDT_OFT);

        ( , ILayerZeroFacet.MessagingFee memory fee ) = ILayerZeroController(controller).layerZero_quoteTransfer(Ethereum.USDT_OFT, 5_000_000e6, LZ_EID_ARBITRUM);

        assertEq(eth_spUSDTPAU_rateLimits.getCurrentRateLimit(arbitrumKey), 5_000_000e6);

        vm.expectRevert("RateLimits/rate-limit-exceeded");
        _asPlanner(controller, abi.encodeCall(ILayerZeroController.layerZero_transfer, (Ethereum.USDT_OFT, 5_000_000e6 + 1, LZ_EID_ARBITRUM)), fee.nativeFee);

        _asPlanner(controller, abi.encodeCall(ILayerZeroController.layerZero_transfer, (Ethereum.USDT_OFT, 5_000_000e6, LZ_EID_ARBITRUM)), fee.nativeFee);

        assertEq(eth_spUSDTPAU_rateLimits.getCurrentRateLimit(arbitrumKey), 0);
        assertEq(eth_usdt.balanceOf(proxy),                                 25_000_000e6 + 2);
        assertEq(eth_usdt.balanceOf(Ethereum.USDT_OFT),                     adapterBalance + 5_000_000e6);

        // LayerZero to X Layer: 25,000,000 maximum.
        ( , fee ) = ILayerZeroController(controller).layerZero_quoteTransfer(Ethereum.USDT_OFT, 25_000_000e6, LZ_EID_XLAYER);

        assertEq(eth_spUSDTPAU_rateLimits.getCurrentRateLimit(xlayerKey), 25_000_000e6);

        vm.expectRevert("RateLimits/rate-limit-exceeded");
        _asPlanner(controller, abi.encodeCall(ILayerZeroController.layerZero_transfer, (Ethereum.USDT_OFT, 25_000_000e6 + 1, LZ_EID_XLAYER)), fee.nativeFee);

        _asPlanner(controller, abi.encodeCall(ILayerZeroController.layerZero_transfer, (Ethereum.USDT_OFT, 25_000_000e6, LZ_EID_XLAYER)), fee.nativeFee);

        assertEq(eth_spUSDTPAU_rateLimits.getCurrentRateLimit(xlayerKey), 0);
        assertEq(eth_usdt.balanceOf(proxy),                               2);
        assertEq(eth_usdt.balanceOf(Ethereum.USDT_OFT),                   adapterBalance + 30_000_000e6);
    }

    // Planner hot wallet -> Planner agent -> Spark Vaults agent -> target.
    function _asPlanner(address target, bytes memory data, uint256 value) internal returns (bytes memory) {
        return _callAsAgent(Ethereum.PLANNER_WALLET, Ethereum.PLANNER_ADMINISTERED_AGENT, Ethereum.SPARK_ADMINISTERED_AGENT, target, data, value);
    }

    /**********************************************************************************************/
    /*** Gap 4: Planner wallet origin and wrong-origin reverts                                  ***/
    /**********************************************************************************************/

    function test_proto_ETHEREUM_spUsdcPau_plannerWalletActorChain() external onChain(ChainIdUtils.Ethereum()) {
        _executeDecember3Spell();

        _executeAllPayloadsAndBridges();

        address controller = address(eth_spUSDCPAU_controller);
        bytes memory take  = abi.encodeCall(ISparkVaultController.sparkVault_take, (Ethereum.SPARK_VAULT_V2_SPUSDC, 1_000_000e6));

        uint256 vaultBalance = eth_usdc.balanceOf(Ethereum.SPARK_VAULT_V2_SPUSDC);
        uint256 proxyBalance = eth_usdc.balanceOf(eth_spUSDCPAU_almProxy);

        // A random EOA is not an actor on the Planner agent.
        vm.expectRevert();
        _callAsAgent(makeAddr("random"), Ethereum.PLANNER_ADMINISTERED_AGENT, Ethereum.SPARK_ADMINISTERED_AGENT, controller, take, 0);

        // The Planner wallet and the relayer are not actors on the Spark Vaults agent itself.
        vm.expectRevert();
        vm.prank(Ethereum.PLANNER_WALLET);
        IAgentLike(Ethereum.SPARK_ADMINISTERED_AGENT).call(controller, take);

        vm.expectRevert();
        vm.prank(Ethereum.ALM_RELAYER_MULTISIG);
        IAgentLike(Ethereum.SPARK_ADMINISTERED_AGENT).call(controller, take);

        // The SLL agent is not an allocator on the spUSDC PAU.
        vm.expectRevert(abi.encodeWithSignature("AccessControlUnauthorizedAccount(address,bytes32)", Ethereum.SLL_ADMINISTERED_AGENT, ALLOCATOR_ROLE));
        _callAsAgent(Ethereum.PLANNER_WALLET, Ethereum.PLANNER_ADMINISTERED_AGENT, Ethereum.SLL_ADMINISTERED_AGENT, controller, take, 0);

        // The old dedicated agent no longer reaches the controller from the Planner wallet either.
        vm.expectRevert(abi.encodeWithSignature("AccessControlUnauthorizedAccount(address,bytes32)", Ethereum.SPUSDC_PAU_ADMINISTERED_AGENT, ALLOCATOR_ROLE));
        vm.prank(Ethereum.PLANNER_WALLET);
        IAgentLike(Ethereum.SPUSDC_PAU_ADMINISTERED_AGENT).call(controller, take);

        // Nobody can call the controller directly.
        vm.expectRevert(abi.encodeWithSignature("AccessControlUnauthorizedAccount(address,bytes32)", Ethereum.PLANNER_WALLET, ALLOCATOR_ROLE));
        vm.prank(Ethereum.PLANNER_WALLET);
        ISparkVaultController(controller).sparkVault_take(Ethereum.SPARK_VAULT_V2_SPUSDC, 1_000_000e6);

        assertEq(eth_usdc.balanceOf(Ethereum.SPARK_VAULT_V2_SPUSDC), vaultBalance);

        // The real production origin works.
        _asPlanner(controller, take, 0);

        assertEq(eth_usdc.balanceOf(Ethereum.SPARK_VAULT_V2_SPUSDC), vaultBalance - 1_000_000e6);
        assertEq(eth_usdc.balanceOf(eth_spUSDCPAU_almProxy),         proxyBalance + 1_000_000e6);

        _asPlanner(controller, abi.encodeCall(ITransferAssetController.transferAsset_transfer, (Ethereum.USDC, Ethereum.SPARK_VAULT_V2_SPUSDC, 1_000_000e6)), 0);

        assertEq(eth_usdc.balanceOf(Ethereum.SPARK_VAULT_V2_SPUSDC), vaultBalance);
        assertEq(eth_usdc.balanceOf(eth_spUSDCPAU_almProxy),         proxyBalance);
    }

    function test_proto_ARBITRUM_pau_plannerWalletActorChain() external onChain(ChainIdUtils.ArbitrumOne()) {
        _executeDecember3Spell();

        _executeAllPayloadsAndBridges();

        IERC20 usdt0 = IERC20(Arbitrum.USDT0);

        deal(Arbitrum.USDT0, Arbitrum.SPARK_VAULT_V2_SPUSDT, 1_000_000e6);

        uint256 proxyBalance = usdt0.balanceOf(Arbitrum.SPUSDT_PAU_ALM_PROXY);

        bytes memory take = abi.encodeCall(ISparkVaultController.sparkVault_take, (Arbitrum.SPARK_VAULT_V2_SPUSDT, 1_000_000e6));

        // After the December 3 spell the relayer and the Planner wallet are no longer actors on the SLL PAU agent.
        bytes memory cctp = abi.encodeWithSignature("cctp_transfer(uint256,uint32,uint256)", 1e6, uint32(0), 0);

        vm.expectRevert();
        vm.prank(Arbitrum.ALM_RELAYER_MULTISIG);
        IAgentLike(Arbitrum.PAU_ADMINISTERED_AGENT).call(Arbitrum.PAU_CONTROLLER, cctp);

        vm.expectRevert();
        vm.prank(Arbitrum.PLANNER_WALLET);
        IAgentLike(Arbitrum.PAU_ADMINISTERED_AGENT).call(Arbitrum.PAU_CONTROLLER, cctp);

        // Planner wallet -> Planner agent -> Spark Vaults agent -> spUSDT PAU.
        _callAsAgent(Arbitrum.PLANNER_WALLET, Arbitrum.PLANNER_ADMINISTERED_AGENT, Arbitrum.SPARK_ADMINISTERED_AGENT, Arbitrum.SPUSDT_PAU_CONTROLLER, take, 0);

        assertEq(usdt0.balanceOf(Arbitrum.SPUSDT_PAU_ALM_PROXY), proxyBalance + 1_000_000e6);
    }

    /**********************************************************************************************/
    /*** Gap 5: Item 1.6 hygiene and swap limit short                                           ***/
    /**********************************************************************************************/

    function test_proto_ETHEREUM_spUsdcPau_susdcBackingHygiene() external onChain(ChainIdUtils.Ethereum()) {
        _executeDecember3Spell();

        _warpToForkBlock(ChainIdUtils.Ethereum());

        uint256 usdsBefore  = eth_usds.balanceOf(Ethereum.ALM_PROXY);
        uint256 usdcBefore  = eth_usdc.balanceOf(Ethereum.ALM_PROXY);
        uint256 susdcBefore = eth_susdc.balanceOf(Ethereum.ALM_PROXY);

        assertEq(eth_usdc.allowance(Ethereum.ALM_PROXY, Ethereum.SUSDC), 0);

        vm.recordLogs();

        _executeMainnetPayload();

        VmSafe.Log[] memory logs = vm.getRecordedLogs();

        // No allowance is left behind and idle balances are untouched.
        assertEq(eth_usdc.allowance(Ethereum.ALM_PROXY, Ethereum.SUSDC), 0);

        assertEq(eth_usds.balanceOf(Ethereum.ALM_PROXY),  usdsBefore);
        assertEq(eth_usdc.balanceOf(Ethereum.ALM_PROXY),  usdcBefore);
        assertEq(eth_susdc.balanceOf(Ethereum.ALM_PROXY), susdcBefore);

        // Exactly five grants and five revokes: spUSDC (2 + 2), spUSDC PAU AccessControls (1 + 1), legacy controller
        // RELAYER (1 + 1) and legacy ALM Proxy CONTROLLER (1 + 1).
        uint256[4] memory granted;
        uint256[4] memory revoked;

        uint256 totalGranted;
        uint256 totalRevoked;
        uint256 spkBurns;

        for (uint256 i; i < logs.length; ++i) {
            if (logs[i].topics.length == 0) continue;

            if (
                logs[i].emitter   == Ethereum.SPK &&
                logs[i].topics[0] == keccak256("Transfer(address,address,uint256)") &&
                logs[i].topics[1] == _toBytes32(Ethereum.SPARK_PROXY) &&
                logs[i].topics[2] == bytes32(0)
            ) {
                assertEq(abi.decode(logs[i].data, (uint256)), 203_814_464.427426847666843817e18);
                ++spkBurns;
            }

            bool isGrant  = logs[i].topics[0] == ROLE_GRANTED;
            bool isRevoke = logs[i].topics[0] == ROLE_REVOKED;

            if (!isGrant && !isRevoke) continue;

            uint256 index =
                logs[i].emitter == Ethereum.SPARK_VAULT_V2_SPUSDC ? 0 :
                logs[i].emitter == eth_spUSDCPAU_accessControls   ? 1 :
                logs[i].emitter == Ethereum.ALM_CONTROLLER        ? 2 :
                logs[i].emitter == Ethereum.ALM_PROXY             ? 3 : 4;

            assertLt(index, 4, "role event from unexpected emitter");

            if (isGrant) { ++granted[index]; ++totalGranted; }
            else         { ++revoked[index]; ++totalRevoked; }
        }

        assertEq(totalGranted, 5);
        assertEq(totalRevoked, 5);

        assertEq(granted[0], 2);  assertEq(revoked[0], 2);
        assertEq(granted[1], 1);  assertEq(revoked[1], 1);
        assertEq(granted[2], 1);  assertEq(revoked[2], 1);
        assertEq(granted[3], 1);  assertEq(revoked[3], 1);

        assertEq(spkBurns, 1);
    }

    function test_proto_ETHEREUM_payloadExecution_swapLimitInsufficient() external onChain(ChainIdUtils.Ethereum()) {
        _executeDecember3Spell();

        _warpToForkBlock(ChainIdUtils.Ethereum());

        uint256 assetsOutstanding = eth_spUsdc.assetsOutstanding();
        uint256 pauSusdcShares    = eth_susdc.balanceOf(eth_spUSDCPAU_almProxy);

        bytes32 swapKey = eth_legacy_controller.LIMIT_USDS_TO_USDC();

        IRateLimits.RateLimitData memory data = eth_legacy_rateLimits.getRateLimitData(swapKey);

        // Model the relayer having used the USDS to USDC limit down to 100,000,000 just before the spell.
        vm.prank(Ethereum.SPARK_PROXY);
        eth_legacy_rateLimits.setRateLimitData(swapKey, data.maxAmount, data.slope, 100_000_000e6, block.timestamp);

        assertLt(eth_legacy_rateLimits.getCurrentRateLimit(swapKey), assetsOutstanding);

        address payloadAddress = chainData[ChainIdUtils.Ethereum()].payload;

        vm.prank(Ethereum.PAUSE_PROXY);
        IStarGuardLike(Ethereum.SPARK_STAR_GUARD).plot({ addr_ : payloadAddress, tag_ : payloadAddress.codehash });

        vm.mockCall(payloadAddress, abi.encodeWithSelector(SparkPayloadEthereum.isExecutable.selector), abi.encode(true));

        // The whole spell reverts, nothing is partially applied.
        vm.expectRevert(abi.encode("SubProxy/delegatecall-error"));
        IStarGuardLike(Ethereum.SPARK_STAR_GUARD).exec();

        assertEq(eth_susdc.balanceOf(eth_spUSDCPAU_almProxy), pauSusdcShares);

        assertEq(eth_spUSDCPAU_controller.integrations().length, 2);

        // Time for the missing amount to recharge.
        uint256 missing = assetsOutstanding - 100_000_000e6;

        skip(missing / data.slope + 1 hours);

        assertGe(eth_legacy_rateLimits.getCurrentRateLimit(swapKey), eth_spUsdc.assetsOutstanding());

        address payload = IStarGuardLike(Ethereum.SPARK_STAR_GUARD).exec();

        assertEq(payload, payloadAddress);

        assertGt(eth_susdc.balanceOf(eth_spUSDCPAU_almProxy), pauSusdcShares);

        assertEq(eth_spUSDCPAU_controller.integrations().length, 4);
    }

}

interface IAccessControlEnumerableLike {
    function getRoleMemberCount(bytes32 role) external view returns (uint256);
}
