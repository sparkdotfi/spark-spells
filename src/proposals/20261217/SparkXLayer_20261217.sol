// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.34;

import { IRateLimits } from "../../../lib/diamond-pau/src/interfaces/IRateLimits.sol";

import { ICCTPController } from "../../../lib/diamond-pau/src/facets/cctp/ICCTPController.sol";

import { XLayer } from "../../../lib/spark-address-registry/src/XLayer.sol";

import { IRateLimits as ILegacyRateLimits } from "../../../lib/spark-alm-controller/src/interfaces/IRateLimits.sol";
import { ForeignController }                from "../../../lib/spark-alm-controller/src/ForeignController.sol";
import { RateLimitHelpers }                 from "../../../lib/spark-alm-controller/src/RateLimitHelpers.sol";

import { CCTPForwarder } from "../../../lib/xchain-helpers/src/forwarders/CCTPForwarder.sol";

/**
 * @title  December 17, 2026 Spark XLayer Proposal
 * @author Phoenix Labs
 * @notice Spark Savings:
 *         - Let X Layer spUSDT deposit into the Spark Blue Chip USDT0 Morpho vault.
 *         Spark Liquidity Layer:
 *         - Raise the spUSDC PAU CCTP V2 rate limit for USDC sent from X Layer to Ethereum.
 * Forum:  https://forum.skyeco.com/t/december-17-2026-proposed-changes-to-spark-for-upcoming-spell/28579
 * Vote:   https://snapshot.org/#/s:sparkfi.eth/proposal/0xc848da9724b9d9b50d45c19b4318a7ae3d93df11d98582a01816c1e941d4d110
 *         https://snapshot.org/#/s:sparkfi.eth/proposal/0x6cad20c4cc1a8fe87ed4515129b95052f6e182769ce7a7d1319d03ff24944d96
 */
contract SparkXLayer_20261217 {

    address internal constant SPARK_BLUE_CHIP_USDT0_VAULT = 0x30382798803c8911828c6c08d62b03267ED5Cfce;

    function execute() external {
        ForeignController legacyController = ForeignController(XLayer.SPUSDT_ALM_CONTROLLER);
        ILegacyRateLimits legacyRateLimits = ILegacyRateLimits(XLayer.SPUSDT_ALM_RATE_LIMITS);

        // 3. Let X Layer spUSDT deposit into the Spark Blue Chip USDT0 Morpho vault.
        legacyRateLimits.setRateLimitData(
            RateLimitHelpers.makeAddressKey(legacyController.LIMIT_4626_DEPOSIT(), SPARK_BLUE_CHIP_USDT0_VAULT),
            10_000_000e6,
            uint256(100_000_000e6) / 1 days
        );
        legacyRateLimits.setUnlimitedRateLimitData(
            RateLimitHelpers.makeAddressKey(legacyController.LIMIT_4626_WITHDRAW(), SPARK_BLUE_CHIP_USDT0_VAULT)
        );

        legacyController.setMaxExchangeRate(SPARK_BLUE_CHIP_USDT0_VAULT, 1e18, 3e6);

        // 4. Raise the spUSDC PAU CCTP V2 rate limit for USDC sent from X Layer to Ethereum.
        IRateLimits(XLayer.SPUSDC_PAU_RATE_LIMITS).setRateLimitData(
            ICCTPController(XLayer.SPUSDC_PAU_CONTROLLER).cctp_getToDomainRateLimitKey(CCTPForwarder.DOMAIN_ID_CIRCLE_ETHEREUM),
            50_000_000e6,
            uint256(500_000_000e6) / 1 days
        );
    }

}
