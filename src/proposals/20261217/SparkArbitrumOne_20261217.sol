// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.34;

import { IRateLimits } from "../../../lib/diamond-pau/src/interfaces/IRateLimits.sol";

import { ICCTPController }          from "../../../lib/diamond-pau/src/facets/cctp/ICCTPController.sol";
import { ILayerZeroController }     from "../../../lib/diamond-pau/src/facets/layer-zero/ILayerZeroController.sol";
import { ISparkVaultController }    from "../../../lib/diamond-pau/src/facets/spark-vault/ISparkVaultController.sol";
import { ITransferAssetController } from "../../../lib/diamond-pau/src/facets/transfer-asset/ITransferAssetController.sol";

import { Arbitrum } from "../../../lib/spark-address-registry/src/Arbitrum.sol";
import { Ethereum } from "../../../lib/spark-address-registry/src/Ethereum.sol";

import { IRateLimits as ILegacyRateLimits } from "../../../lib/spark-alm-controller/src/interfaces/IRateLimits.sol";
import { ForeignController }                from "../../../lib/spark-alm-controller/src/ForeignController.sol";
import { RateLimitHelpers }                 from "../../../lib/spark-alm-controller/src/RateLimitHelpers.sol";

import { CCTPForwarder } from "../../../lib/xchain-helpers/src/forwarders/CCTPForwarder.sol";

import { SparkPayloadArbitrumOne } from "../../SparkPayloadArbitrumOne.sol";

/**
 * @title  December 17, 2026 Spark Arbitrum One Proposal
 * @author Phoenix Labs
 * @notice Spark Savings:
 *         - Raise the spUSDT rate limits set at deployment for the December 3, 2026 spell.
 *         Spark Liquidity Layer:
 *         - Remove the rate limit on PSM3 USDC withdrawals and raise the CCTP V2 route to Ethereum.
 * Forum:  https://forum.skyeco.com/t/december-17-2026-proposed-changes-to-spark-for-upcoming-spell/28579
 * Vote:   https://snapshot.org/#/s:sparkfi.eth/proposal/0x285a8884fc97fa298a737d9accad994251e755022cbf314a0668290a625ea99e
 *         https://snapshot.org/#/s:sparkfi.eth/proposal/0x6cad20c4cc1a8fe87ed4515129b95052f6e182769ce7a7d1319d03ff24944d96
 */
contract SparkArbitrumOne_20261217 is SparkPayloadArbitrumOne {

    uint32 internal constant LZ_EID_ETHEREUM = 30101;

    bytes32 internal constant LZ_PEER_ETHEREUM = bytes32(uint256(uint160(Ethereum.USDT_OFT)));

    function execute() external {
        IRateLimits spUsdtPauRateLimits = IRateLimits(Arbitrum.SPUSDT_PAU_RATE_LIMITS);

        // 2. Raise the spUSDT rate limits.
        spUsdtPauRateLimits.setUnlimitedRateLimitData(
            ISparkVaultController(Arbitrum.SPUSDT_PAU_CONTROLLER).sparkVault_getTakeRateLimitKey(Arbitrum.SPARK_VAULT_V2_SPUSDT)
        );
        spUsdtPauRateLimits.setRateLimitData(
            ITransferAssetController(Arbitrum.SPUSDT_PAU_CONTROLLER).transferAsset_getTransferRateLimitKey(
                Arbitrum.USDT0,
                Arbitrum.SPARK_VAULT_V2_SPUSDT
            ),
            25_000_000e6,
            uint256(300_000_000e6) / 1 days
        );
        spUsdtPauRateLimits.setRateLimitData(
            ILayerZeroController(Arbitrum.SPUSDT_PAU_CONTROLLER).layerZero_getTransferRateLimitKey(
                Arbitrum.USDT_OFT,
                LZ_PEER_ETHEREUM,
                LZ_EID_ETHEREUM,
                Arbitrum.USDT0
            ),
            5_000_000e6,
            uint256(50_000_000e6) / 1 days
        );

        // 4. Remove the rate limit on PSM3 USDC withdrawals and raise the CCTP V2 route to Ethereum.
        ILegacyRateLimits(Arbitrum.ALM_RATE_LIMITS).setUnlimitedRateLimitData(
            RateLimitHelpers.makeAddressKey(ForeignController(Arbitrum.ALM_CONTROLLER).LIMIT_PSM_WITHDRAW(), Arbitrum.USDC)
        );

        IRateLimits(Arbitrum.PAU_RATELIMITS).setRateLimitData(
            ICCTPController(Arbitrum.PAU_CONTROLLER).cctp_getToDomainRateLimitKey(CCTPForwarder.DOMAIN_ID_CIRCLE_ETHEREUM),
            50_000_000e6,
            uint256(500_000_000e6) / 1 days
        );
    }

}
