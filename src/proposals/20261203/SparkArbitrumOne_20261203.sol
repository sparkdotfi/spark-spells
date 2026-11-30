// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.34;

import { Arbitrum } from "../../../lib/spark-address-registry/src/Arbitrum.sol";

import { IRateLimits }       from "../../../lib/spark-alm-controller/src/interfaces/IRateLimits.sol";
import { ForeignController } from "../../../lib/spark-alm-controller/src/ForeignController.sol";
import { RateLimitHelpers }  from "../../../lib/spark-alm-controller/src/RateLimitHelpers.sol";

import { SparkPayloadArbitrumOne } from "../../SparkPayloadArbitrumOne.sol";

interface IAdministeredAgent {

    function addActor(address account) external;

    function removeActor(address account) external;

}

interface ISparkVaultLike {

    function grantRole(bytes32 role, address account) external;

    function revokeRole(bytes32 role, address account) external;

    function SETTER_ROLE() external view returns (bytes32);

    function TAKER_ROLE() external view returns (bytes32);

}

/**
 * @title  December 3, 2026 Spark Arbitrum One Proposal
 * @author Phoenix Labs
 * @notice Spark Savings - Move spUSDT onto its own Diamond PAU.
 * Forum:  https://forum.skyeco.com/t/december-3-2026-proposed-changes-to-spark-for-upcoming-spell/28472
 * Vote:   https://snapshot.org/#/s:sparkfi.eth/proposal/0x288d28415e2528df44c1fe7fecc4df6a44c839b0f62045a62aaee35281495f20
 */
contract SparkArbitrumOne_20261203 is SparkPayloadArbitrumOne {

    uint32 internal constant LZ_EID_ETHEREUM = 30101;

    function execute() external {
        ForeignController legacyController = ForeignController(Arbitrum.ALM_CONTROLLER);
        IRateLimits       legacyRateLimits = IRateLimits(Arbitrum.ALM_RATE_LIMITS);

        ISparkVaultLike spUsdt = ISparkVaultLike(Arbitrum.SPARK_VAULT_V2_SPUSDT);

        // 2. Move spUSDT onto its own Diamond PAU.

        // 2.1 Move TAKER and SETTER on spUSDT.
        spUsdt.grantRole(spUsdt.TAKER_ROLE(),  Arbitrum.SPUSDT_PAU_ALM_PROXY);
        spUsdt.revokeRole(spUsdt.TAKER_ROLE(), Arbitrum.ALM_PROXY);

        spUsdt.grantRole(spUsdt.SETTER_ROLE(),  Arbitrum.SPARK_ADMINISTERED_AGENT);
        spUsdt.revokeRole(spUsdt.SETTER_ROLE(), Arbitrum.ALM_PROXY_FREEZABLE);

        // 2.2 Zero the moved legacy keys.
        legacyRateLimits.setRateLimitData(
            RateLimitHelpers.makeAddressKey(legacyController.LIMIT_SPARK_VAULT_TAKE(), Arbitrum.SPARK_VAULT_V2_SPUSDT),
            0,
            0
        );
        legacyRateLimits.setRateLimitData(
            RateLimitHelpers.makeAddressAddressKey(legacyController.LIMIT_ASSET_TRANSFER(), Arbitrum.USDT0, Arbitrum.SPARK_VAULT_V2_SPUSDT),
            0,
            0
        );
        legacyRateLimits.setRateLimitData(
            keccak256(abi.encode(legacyController.LIMIT_LAYERZERO_TRANSFER(), Arbitrum.USDT_OFT, LZ_EID_ETHEREUM)),
            0,
            0
        );

        // 2.3 Make the Arbitrum Spark Planner Administered Agent the only actor on the existing Arbitrum PAU Administered Agent.

        IAdministeredAgent pauAdministeredAgent = IAdministeredAgent(Arbitrum.PAU_ADMINISTERED_AGENT);

        pauAdministeredAgent.addActor(Arbitrum.PLANNER_ADMINISTERED_AGENT);

        pauAdministeredAgent.removeActor(Arbitrum.ALM_RELAYER_MULTISIG);
        pauAdministeredAgent.removeActor(Arbitrum.PLANNER_WALLET);
    }

}
