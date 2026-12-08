// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.34;

import { IRateLimits } from "../../../lib/diamond-pau/src/interfaces/IRateLimits.sol";

import { ICCTPController } from "../../../lib/diamond-pau/src/facets/cctp/ICCTPController.sol";

import { Base } from "../../../lib/spark-address-registry/src/Base.sol";

import { IRateLimits as ILegacyRateLimits } from "../../../lib/spark-alm-controller/src/interfaces/IRateLimits.sol";
import { ForeignController }                from "../../../lib/spark-alm-controller/src/ForeignController.sol";
import { RateLimitHelpers }                 from "../../../lib/spark-alm-controller/src/RateLimitHelpers.sol";

import { CCTPForwarder } from "../../../lib/xchain-helpers/src/forwarders/CCTPForwarder.sol";

import { SparkPayloadBase } from "../../SparkPayloadBase.sol";

/**
 * @title  December 17, 2026 Spark Base Proposal
 * @author Phoenix Labs
 * @notice Spark Liquidity Layer:
 *         - Remove the rate limit on PSM3 USDC withdrawals.
 *         - Raise the CCTP V2 rate limit for USDC sent from Base to Ethereum.
 * Forum:  https://forum.skyeco.com/t/december-17-2026-proposed-changes-to-spark-for-upcoming-spell/28579
 * Vote:   https://snapshot.org/#/s:sparkfi.eth/proposal/0x6cad20c4cc1a8fe87ed4515129b95052f6e182769ce7a7d1319d03ff24944d96
 *         https://snapshot.org/#/s:sparkfi.eth/proposal/0x085d490f49773f84aea89b20e8842670989b6e8a47abc7a4ec1054c860b46b78
 */
contract SparkBase_20261217 is SparkPayloadBase {

    function execute() external {
        // 4. Remove the rate limit on PSM3 USDC withdrawals.
        ILegacyRateLimits(Base.ALM_RATE_LIMITS).setUnlimitedRateLimitData(
            RateLimitHelpers.makeAddressKey(ForeignController(Base.ALM_CONTROLLER).LIMIT_PSM_WITHDRAW(), Base.USDC)
        );

        // 5. Raise the CCTP V2 rate limit for USDC sent from Base to Ethereum.
        IRateLimits(Base.PAU_RATE_LIMITS).setRateLimitData(
            ICCTPController(Base.PAU_CONTROLLER).cctp_getToDomainRateLimitKey(CCTPForwarder.DOMAIN_ID_CIRCLE_ETHEREUM),
            50_000_000e6,
            uint256(500_000_000e6) / 1 days
        );
    }

}
