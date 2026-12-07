// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.34;

import { BeaconConfig } from "../../../lib/diamond-pau/src/libraries/BeaconConfig.sol";

import { IController } from "../../../lib/diamond-pau/src/interfaces/IController.sol";
import { IRateLimits } from "../../../lib/diamond-pau/src/interfaces/IRateLimits.sol";

import { ILayerZeroFacet } from "../../../lib/diamond-pau/src/facets/layer-zero/ILayerZeroFacet.sol";

import { ILayerZeroController } from "../../../lib/diamond-pau/src/facets/layer-zero/ILayerZeroController.sol";

import { IERC20 }   from "../../../lib/openzeppelin-contracts/contracts/token/ERC20/IERC20.sol";
import { IERC4626 } from "../../../lib/openzeppelin-contracts/contracts/interfaces/IERC4626.sol";

import { Arbitrum } from "../../../lib/spark-address-registry/src/Arbitrum.sol";
import { Ethereum } from "../../../lib/spark-address-registry/src/Ethereum.sol";
import { XLayer }   from "../../../lib/spark-address-registry/src/XLayer.sol";

import { IALMProxy as ILegacyALMProxy }     from "../../../lib/spark-alm-controller/src/interfaces/IALMProxy.sol";
import { IRateLimits as ILegacyRateLimits } from "../../../lib/spark-alm-controller/src/interfaces/IRateLimits.sol";
import { MainnetController }                from "../../../lib/spark-alm-controller/src/MainnetController.sol";
import { RateLimitHelpers }                 from "../../../lib/spark-alm-controller/src/RateLimitHelpers.sol";

import { SparkPayloadEthereum } from "../../SparkPayloadEthereum.sol";

interface IAccessControlsLike {

    function grantRole(bytes32 role, address account) external;

}

interface IPAUControllerLike is IController, ILayerZeroController {}

interface ISparkVaultLike {

    function assetsOutstanding() external view returns (uint256);

    function grantRole(bytes32 role, address account) external;

    function revokeRole(bytes32 role, address account) external;

    function SETTER_ROLE() external view returns (bytes32);

    function TAKER_ROLE() external view returns (bytes32);

}

/**
 * @title  December 3, 2026 Spark Ethereum Proposal
 * @author Phoenix Labs
 * @notice Spark Savings:
 *         - Move spUSDT onto its own Diamond PAU and back it with sUSDS from the Spark Liquidity Layer.
 *         SparkLend:
 *         - Claim accrued SparkLend reserves and route them to the Spark Liquidity Layer and the Spark Operations Multisig.
 *         Spark Treasury:
 *         - Transfer USDS to the buyback executor to fund SPK buybacks.
 *         - Transfer USDS to SPARK_LONG_TERM_TREASURY_MULTISIG.
 *         Spark Liquidity Layer:
 *         - Add a Diamond PAU controller to the Spark Liquidity Layer ALM Proxy, carrying SwapAssetFacet.
 * Forum:  https://forum.skyeco.com/t/december-3-2026-proposed-changes-to-spark-for-upcoming-spell/28472
 * Vote:   https://snapshot.org/#/s:sparkfi.eth/proposal/0x3cbcaa49797502d27203d7c9c07091a20949a50ec98413440cd40a2de9e8eaf2
 *         https://snapshot.org/#/s:sparkfi.eth/proposal/0xe06fa91d24ed8062f5295073697c01613020b4d4eeb36c0f6c995530a94c5206
 *         https://snapshot.box/#/s:sparkfi.eth/proposal/0x54da1c4607e67aac0b74bc8b1f9f510d832e14a56c50a0432cb755151f790dec
 *         https://snapshot.box/#/s:sparkfi.eth/proposal/0xe5ce326652237b01330131d3b5ef2dd682c5be506a59a63474a3af053969c2df
 */
contract SparkEthereum_20261203 is SparkPayloadEthereum {

    bytes32 internal constant DEFAULT_ADMIN_ROLE = 0x00;

    uint32 internal constant LZ_EID_ARBITRUM = 30110;
    uint32 internal constant LZ_EID_XLAYER   = 30274;

    address internal constant SKY_PAS_CONFIGURATOR = 0xb7E61Df6CAb0A51E9A5dab1A7DD3f942dDe5b929;

    uint256 internal constant USDS_SPK_BUYBACK_AMOUNT = 2_681_519e18;
    uint256 internal constant USDS_TRANSFER_AMOUNT    = 5_000_000e18;

    bytes32 internal constant LZ_PEER_XLAYER = bytes32(uint256(uint160(XLayer.USDT0_OFT)));

    constructor() {
        PAYLOAD_ARBITRUM = 0x33D8C994d2639CA297c62e628D9e771E5f3Ea7a0;
        PAYLOAD_BASE     = 0xCf18aA67274a8eB2F573D89992D11d1270601f5f;
        PAYLOAD_XLAYER   = 0x3b574F17DCf1BbEFA5387D40e70113B96f076B22;
    }

    function _postExecute() internal override {
        MainnetController legacyController = MainnetController(Ethereum.ALM_CONTROLLER);
        ILegacyRateLimits legacyRateLimits = ILegacyRateLimits(Ethereum.ALM_RATE_LIMITS);

        IPAUControllerLike spUsdtPauController = IPAUControllerLike(Ethereum.SPUSDT_PAU_CONTROLLER);
        IRateLimits        spUsdtPauRateLimits = IRateLimits(Ethereum.SPUSDT_PAU_RATE_LIMITS);

        IPAUControllerLike sllPAUController = IPAUControllerLike(Ethereum.SLL_PAU_CONTROLLER);

        ISparkVaultLike spUsdt = ISparkVaultLike(Ethereum.SPARK_VAULT_V2_SPUSDT);

        // 1. Move spUSDT onto its own Diamond PAU and back it with sUSDS.

        // 1.1 Register the SwapAsset and LayerZero facets on the Spark Beacon.
        BeaconConfig.setSwapAssetIntegration(Ethereum.SPARK_BEACON, Ethereum.SWAP_ASSET_FACET);
        BeaconConfig.setLayerZeroIntegration(Ethereum.SPARK_BEACON, Ethereum.LAYERZERO_FACET);

        // 1.2 Enable the LayerZero and SwapAsset integrations on the spUSDT PAU.
        bytes32[] memory spUsdtPauIntegrationIds = new bytes32[](2);
        spUsdtPauIntegrationIds[0] = BeaconConfig.LAYER_ZERO_INTEGRATION;
        spUsdtPauIntegrationIds[1] = BeaconConfig.SWAP_ASSET_INTEGRATION;

        spUsdtPauController.updateIntegrations(spUsdtPauIntegrationIds);

        // 1.3 Move TAKER and SETTER on spUSDT.
        spUsdt.grantRole(spUsdt.TAKER_ROLE(),  Ethereum.SPUSDT_PAU_ALM_PROXY);
        spUsdt.revokeRole(spUsdt.TAKER_ROLE(), Ethereum.ALM_PROXY);

        spUsdt.grantRole(spUsdt.SETTER_ROLE(),  Ethereum.SPARK_ADMINISTERED_AGENT);
        spUsdt.revokeRole(spUsdt.SETTER_ROLE(), Ethereum.ALM_PROXY_FREEZABLE);

        // 1.4 spUSDT PAU LayerZero recipients.
        spUsdtPauController.layerZero_setRecipient(LZ_EID_ARBITRUM, bytes32(uint256(uint160(Arbitrum.SPUSDT_PAU_ALM_PROXY))));
        spUsdtPauController.layerZero_setRecipient(LZ_EID_XLAYER,   bytes32(uint256(uint160(XLayer.ALM_PROXY))));

        // 1.5 Zero the moved Spark Liquidity Layer keys.
        legacyRateLimits.setRateLimitData(
            RateLimitHelpers.makeAddressKey(legacyController.LIMIT_SPARK_VAULT_TAKE(), Ethereum.SPARK_VAULT_V2_SPUSDT),
            0,
            0
        );
        legacyRateLimits.setRateLimitData(
            RateLimitHelpers.makeAddressAddressKey(legacyController.LIMIT_ASSET_TRANSFER(), Ethereum.USDT, Ethereum.SPARK_VAULT_V2_SPUSDT),
            0,
            0
        );
        legacyRateLimits.setRateLimitData(
            keccak256(abi.encode(legacyController.LIMIT_LAYERZERO_TRANSFER(), Ethereum.USDT_OFT, LZ_EID_ARBITRUM)),
            0,
            0
        );
        legacyRateLimits.setRateLimitData(
            keccak256(abi.encode(legacyController.LIMIT_LAYERZERO_TRANSFER(), Ethereum.USDT_OFT, LZ_EID_XLAYER)),
            0,
            0
        );

        // 1.6 Transfer sUSDS backing to the spUSDT PAU.
        _transferAssetFromAlmProxy(
            Ethereum.SUSDS,
            Ethereum.SPUSDT_PAU_ALM_PROXY,
            IERC4626(Ethereum.SUSDS).convertToShares(spUsdt.assetsOutstanding() * 1e12)
        );

        // 1.7 Set LayerZero route Ethereum → X Layer ratelimit.
        spUsdtPauRateLimits.setRateLimitData(
            ILayerZeroFacet(Ethereum.LAYERZERO_FACET).getTransferRateLimitKey(
                Ethereum.USDT_OFT,
                LZ_PEER_XLAYER,
                LZ_EID_XLAYER,
                Ethereum.USDT
            ),
            10_000_000e6,
            uint256(100_000_000e6) / 1 days
        );

        // 5. Transfer USDS to the buyback executor to fund SPK buybacks.
        IERC20(Ethereum.USDS).transfer(Ethereum.ALM_OPS_MULTISIG, USDS_SPK_BUYBACK_AMOUNT);

        // 7. Add a Diamond PAU controller to the Spark Liquidity Layer ALM Proxy.

        // 7.1 Enable the SwapAsset integration on the SLL PAU controller, from the Sky Beacon.
        bytes32[] memory sllPauIntegrationIds = new bytes32[](1);
        sllPauIntegrationIds[0] = BeaconConfig.SWAP_ASSET_INTEGRATION;

        sllPAUController.updateIntegrations(sllPauIntegrationIds);

        // 7.2 Grant the SLL PAU controller CONTROLLER on the Spark Liquidity Layer ALM Proxy.
        ILegacyALMProxy(Ethereum.ALM_PROXY).grantRole(ILegacyALMProxy(Ethereum.ALM_PROXY).CONTROLLER(), Ethereum.SLL_PAU_CONTROLLER);

        // 7.3 Authorize the Sky PAS Configurator on the SLL PAU.
        IAccessControlsLike(Ethereum.SLL_PAU_ACCESS_CONTROLS).grantRole(DEFAULT_ADMIN_ROLE, SKY_PAS_CONFIGURATOR);
        IAccessControlsLike(Ethereum.SLL_PAU_RATE_LIMITS).grantRole(DEFAULT_ADMIN_ROLE,     SKY_PAS_CONFIGURATOR);

        // Transfer USDS to SPARK_LONG_TERM_TREASURY_MULTISIG
        IERC20(Ethereum.USDS).transfer(Ethereum.SPARK_LONG_TERM_TREASURY_MULTISIG, USDS_TRANSFER_AMOUNT);
    }

}
