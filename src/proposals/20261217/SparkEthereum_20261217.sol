// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.34;

import { BeaconConfig } from "../../../lib/diamond-pau/src/libraries/BeaconConfig.sol";

import { IController } from "../../../lib/diamond-pau/src/interfaces/IController.sol";
import { IRateLimits } from "../../../lib/diamond-pau/src/interfaces/IRateLimits.sol";

import { IAaveController }     from "../../../lib/diamond-pau/src/facets/aave/IAaveController.sol";
import { IAaveFacet }          from "../../../lib/diamond-pau/src/facets/aave/IAaveFacet.sol";
import { ICCTPFacet }          from "../../../lib/diamond-pau/src/facets/cctp/ICCTPFacet.sol";
import { ILayerZeroFacet }     from "../../../lib/diamond-pau/src/facets/layer-zero/ILayerZeroFacet.sol";
import { ISparkVaultFacet }    from "../../../lib/diamond-pau/src/facets/spark-vault/ISparkVaultFacet.sol";
import { ISwapAssetFacet }     from "../../../lib/diamond-pau/src/facets/swap-asset/ISwapAssetFacet.sol";
import { ITransferAssetFacet } from "../../../lib/diamond-pau/src/facets/transfer-asset/ITransferAssetFacet.sol";

import { IERC20 }   from "../../../lib/openzeppelin-contracts/contracts/token/ERC20/IERC20.sol";
import { IERC4626 } from "../../../lib/openzeppelin-contracts/contracts/interfaces/IERC4626.sol";

import { Arbitrum }  from "../../../lib/spark-address-registry/src/Arbitrum.sol";
import { Ethereum }  from "../../../lib/spark-address-registry/src/Ethereum.sol";
import { SparkLend } from "../../../lib/spark-address-registry/src/SparkLend.sol";
import { XLayer }    from "../../../lib/spark-address-registry/src/XLayer.sol";

import { IALMProxy as ILegacyALMProxy }     from "../../../lib/spark-alm-controller/src/interfaces/IALMProxy.sol";
import { IRateLimits as ILegacyRateLimits } from "../../../lib/spark-alm-controller/src/interfaces/IRateLimits.sol";
import { MainnetController }                from "../../../lib/spark-alm-controller/src/MainnetController.sol";
import { RateLimitHelpers }                 from "../../../lib/spark-alm-controller/src/RateLimitHelpers.sol";

import { ICapAutomator } from "../../../lib/sparklend-cap-automator/src/interfaces/ICapAutomator.sol";

import { ReserveConfiguration } from "../../../lib/sparklend-v1-core/contracts/protocol/libraries/configuration/ReserveConfiguration.sol";

import { CCTPForwarder } from "../../../lib/xchain-helpers/src/forwarders/CCTPForwarder.sol";

import { SparkPayloadEthereum } from "../../SparkPayloadEthereum.sol";

interface IAccessControlsLike {

    function grantRole(bytes32 role, address account) external;

    function revokeRole(bytes32 role, address account) external;

}

interface IATokenLike {

    function POOL() external view returns (address);

}

interface ISparkVaultLike {

    function assetsOutstanding() external view returns (uint256);

    function grantRole(bytes32 role, address account) external;

    function revokeRole(bytes32 role, address account) external;

    function SETTER_ROLE() external view returns (bytes32);

    function TAKER_ROLE() external view returns (bytes32);

}

interface ISPKLike {

    function burn(address from, uint256 value) external;

}

/**
 * @title  December 17, 2026 Spark Ethereum Proposal
 * @author Phoenix Labs
 * @notice Spark Savings:
 *         - Move spUSDC onto the spUSDC Diamond PAU and back it with sUSDC converted from Spark Liquidity Layer sUSDS.
 *         - Raise the spUSDT rate limits set at deployment for the December 3, 2026 spell.
 *         - Onboard Aave v3 Core USDT to the spUSDT PAU.
 *         Spark Liquidity Layer:
 *         - Remove the rate limits on Uniswap v4 withdrawals and raise the CCTP routes to Arbitrum and X Layer.
 *         - Onboard the Sentora x Spark PYUSD Morpho vault.
 *         SparkLend:
 *         - Add stablecoin borrow cap automator configurations and update the non-stablecoin configurations.
 *         - Claim accrued SparkLend reserves and route them to the Spark Liquidity Layer and the Spark Operations Multisig.
 *         Spark Treasury:
 *         - Transfer the January 2027 grants to the Spark Foundation and the Spark Assets Foundation.
 *         - Burn the SPK bought back with Spark revenue.
 * Forum:  https://forum.skyeco.com/t/december-17-2026-proposed-changes-to-spark-for-upcoming-spell/28579
 * Vote:   https://snapshot.org/#/s:sparkfi.eth/proposal/0x7e407135aaa052e3dfcc7118c2143e8b3213d7a3573f771fe25ff0a2f440ef2d
 *         https://snapshot.org/#/s:sparkfi.eth/proposal/0x285a8884fc97fa298a737d9accad994251e755022cbf314a0668290a625ea99e
 *         https://snapshot.org/#/s:sparkfi.eth/proposal/0x6cad20c4cc1a8fe87ed4515129b95052f6e182769ce7a7d1319d03ff24944d96
 *         https://snapshot.org/#/s:sparkfi.eth/proposal/0xd06c7059144dce1581c88d825c25c31f27f3f797885014eee10fa85e7330b36e
 *         https://snapshot.org/#/s:sparkfi.eth/proposal/0xf3ab62d405c6dd910e89f6b30d8c863ca2a3974d0c6b44326a4e1992a47a34f7
 */
contract SparkEthereum_20261217 is SparkPayloadEthereum {

    bytes32 internal constant ALLOCATOR_ROLE = keccak256("ALLOCATOR_ROLE");

    uint32 internal constant CCTP_DOMAIN_ID_XLAYER = 37;

    uint32 internal constant LZ_EID_ARBITRUM = 30110;
    uint32 internal constant LZ_EID_XLAYER   = 30274;

    bytes32 internal constant LZ_PEER_ARBITRUM = bytes32(uint256(uint160(Arbitrum.USDT_OFT)));
    bytes32 internal constant LZ_PEER_XLAYER   = bytes32(uint256(uint160(XLayer.USDT0_OFT)));

    bytes32 internal constant PYUSD_USDS_POOL_ID = 0xe63e32b2ae40601662f760d6bf5d771057324fbd97784fe1d3717069f7b75d45;
    bytes32 internal constant USDT_USDS_POOL_ID  = 0x3b1b1f2e775a6db1664f8e7d59ad568605ea2406312c11aef03146c0cf89d5b9;

    address internal constant SENTORA_PYUSD_VAULT = 0x5c0896de1d85AeEb77731f16f2cAfB3133947316;

    uint256 internal constant SPARK_FOUNDATION_GRANT_AMOUNT       = 865_000e18;
    uint256 internal constant SPARK_ASSET_FOUNDATION_GRANT_AMOUNT = 45_000e18;

    uint256 internal constant SPK_BURN_AMOUNT = 203_814_464.427426847666843817e18;

    function _postExecute() internal override {
        MainnetController legacyController = MainnetController(Ethereum.ALM_CONTROLLER);
        ILegacyRateLimits legacyRateLimits = ILegacyRateLimits(Ethereum.ALM_RATE_LIMITS);

        IRateLimits spUsdcPauRateLimits = IRateLimits(Ethereum.SPUSDC_PAU_RATE_LIMITS);
        IRateLimits spUsdtPauRateLimits = IRateLimits(Ethereum.SPUSDT_PAU_RATE_LIMITS);
        IRateLimits sllPauRateLimits    = IRateLimits(Ethereum.SLL_PAU_RATE_LIMITS);

        ISparkVaultLike spUsdc = ISparkVaultLike(Ethereum.SPARK_VAULT_V2_SPUSDC);

        // 1. Move spUSDC onto the spUSDC PAU and back it with sUSDC.

        // 1.1 Enable the SparkVault and TransferAsset integrations on the spUSDC PAU.
        bytes32[] memory spUsdcPauIntegrationIds = new bytes32[](2);
        spUsdcPauIntegrationIds[0] = BeaconConfig.SPARK_VAULT_INTEGRATION;
        spUsdcPauIntegrationIds[1] = BeaconConfig.TRANSFER_ASSET_INTEGRATION;

        IController(Ethereum.SPUSDC_PAU_CONTROLLER).updateIntegrations(spUsdcPauIntegrationIds);

        // 1.2 Move TAKER and SETTER on spUSDC.
        spUsdc.grantRole(spUsdc.TAKER_ROLE(),  Ethereum.SPUSDC_PAU_ALM_PROXY);
        spUsdc.revokeRole(spUsdc.TAKER_ROLE(), Ethereum.ALM_PROXY);

        spUsdc.grantRole(spUsdc.SETTER_ROLE(),  Ethereum.SPARK_ADMINISTERED_AGENT);
        spUsdc.revokeRole(spUsdc.SETTER_ROLE(), Ethereum.ALM_PROXY_FREEZABLE);

        // 1.3 Move ALLOCATOR_ROLE on the spUSDC PAU to the Spark Vaults Administered Agent.
        IAccessControlsLike(Ethereum.SPUSDC_PAU_ACCESS_CONTROLS).grantRole(ALLOCATOR_ROLE,  Ethereum.SPARK_ADMINISTERED_AGENT);
        IAccessControlsLike(Ethereum.SPUSDC_PAU_ACCESS_CONTROLS).revokeRole(ALLOCATOR_ROLE, Ethereum.SPUSDC_PAU_ADMINISTERED_AGENT);

        // 1.4 Set the spUSDC PAU take and transfer limits to unlimited.
        spUsdcPauRateLimits.setUnlimitedRateLimitData(
            ISparkVaultFacet(Ethereum.SPARK_VAULT_FACET).getTakeRateLimitKey(Ethereum.SPARK_VAULT_V2_SPUSDC)
        );
        spUsdcPauRateLimits.setUnlimitedRateLimitData(
            ITransferAssetFacet(Ethereum.TRANSFER_ASSET_FACET).getTransferRateLimitKey(Ethereum.USDC, Ethereum.SPARK_VAULT_V2_SPUSDC)
        );

        // 1.5 Zero the moved Spark Liquidity Layer keys.
        legacyRateLimits.setRateLimitData(
            RateLimitHelpers.makeAddressKey(legacyController.LIMIT_SPARK_VAULT_TAKE(), Ethereum.SPARK_VAULT_V2_SPUSDC),
            0,
            0
        );
        legacyRateLimits.setRateLimitData(
            RateLimitHelpers.makeAddressAddressKey(legacyController.LIMIT_ASSET_TRANSFER(), Ethereum.USDC, Ethereum.SPARK_VAULT_V2_SPUSDC),
            0,
            0
        );

        // 1.6 Convert Spark Liquidity Layer sUSDS to sUSDC for the spUSDC PAU.
        _backSpUsdcPauWithSusdc(spUsdc.assetsOutstanding());

        // 2.1 Raise the spUSDT rate limits on Ethereum.

        // Swap initiate limits on the Spark Liquidity Layer Diamond PAU.
        sllPauRateLimits.setRateLimitData(
            ISwapAssetFacet(Ethereum.SWAP_ASSET_FACET).getInitiateSwapRateLimitKey(
                Ethereum.USDS,
                Ethereum.SPUSDT_PAU_ALM_PROXY,
                Ethereum.SPUSDT_PAU_CONTROLLER,
                Ethereum.USDT
            ),
            25_000_000e18,
            uint256(500_000_000e18) / 1 days
        );
        sllPauRateLimits.setRateLimitData(
            ISwapAssetFacet(Ethereum.SWAP_ASSET_FACET).getInitiateSwapRateLimitKey(
                Ethereum.USDT,
                Ethereum.SPUSDT_PAU_ALM_PROXY,
                Ethereum.SPUSDT_PAU_CONTROLLER,
                Ethereum.USDS
            ),
            25_000_000e6,
            uint256(500_000_000e6) / 1 days
        );

        // Swap complete, take, transfer and LayerZero limits on the spUSDT PAU.
        spUsdtPauRateLimits.setRateLimitData(
            ISwapAssetFacet(Ethereum.SWAP_ASSET_FACET).getCompleteSwapRateLimitKey(Ethereum.USDT, Ethereum.ALM_PROXY, Ethereum.USDS),
            25_000_000e6,
            uint256(500_000_000e6) / 1 days
        );
        spUsdtPauRateLimits.setRateLimitData(
            ISwapAssetFacet(Ethereum.SWAP_ASSET_FACET).getCompleteSwapRateLimitKey(Ethereum.USDS, Ethereum.ALM_PROXY, Ethereum.USDT),
            25_000_000e18,
            uint256(500_000_000e18) / 1 days
        );
        spUsdtPauRateLimits.setUnlimitedRateLimitData(
            ISparkVaultFacet(Ethereum.SPARK_VAULT_FACET).getTakeRateLimitKey(Ethereum.SPARK_VAULT_V2_SPUSDT)
        );
        spUsdtPauRateLimits.setRateLimitData(
            ITransferAssetFacet(Ethereum.TRANSFER_ASSET_FACET).getTransferRateLimitKey(Ethereum.USDT, Ethereum.SPARK_VAULT_V2_SPUSDT),
            25_000_000e6,
            uint256(500_000_000e6) / 1 days
        );
        spUsdtPauRateLimits.setRateLimitData(
            ILayerZeroFacet(Ethereum.LAYERZERO_FACET).getTransferRateLimitKey(
                Ethereum.USDT_OFT,
                LZ_PEER_ARBITRUM,
                LZ_EID_ARBITRUM,
                Ethereum.USDT
            ),
            5_000_000e6,
            uint256(50_000_000e6) / 1 days
        );
        spUsdtPauRateLimits.setRateLimitData(
            ILayerZeroFacet(Ethereum.LAYERZERO_FACET).getTransferRateLimitKey(
                Ethereum.USDT_OFT,
                LZ_PEER_XLAYER,
                LZ_EID_XLAYER,
                Ethereum.USDT
            ),
            25_000_000e6,
            uint256(200_000_000e6) / 1 days
        );

        // 4.1 Remove the rate limits on risk-reducing exits and raise the routes that fund Spark Savings withdrawals
        //     on Ethereum.

        // Unlimited Uniswap v4 withdrawals.
        legacyRateLimits.setUnlimitedRateLimitData(
            RateLimitHelpers.makeBytes32Key(legacyController.LIMIT_UNISWAP_V4_WITHDRAW(), PYUSD_USDS_POOL_ID)
        );
        legacyRateLimits.setUnlimitedRateLimitData(
            RateLimitHelpers.makeBytes32Key(legacyController.LIMIT_UNISWAP_V4_WITHDRAW(), USDT_USDS_POOL_ID)
        );

        // Raise the USDC route to Arbitrum (CCTP V2).
        legacyRateLimits.setRateLimitData(
            RateLimitHelpers.makeUint32Key(legacyController.LIMIT_USDC_TO_DOMAIN(), CCTPForwarder.DOMAIN_ID_CIRCLE_ARBITRUM_ONE),
            50_000_000e6,
            uint256(50_000_000e6) / 1 days
        );

        // Raise the spUSDC PAU USDC route to X Layer (CCTP V2).
        spUsdcPauRateLimits.setRateLimitData(
            ICCTPFacet(Ethereum.CCTP_FACET).getToDomainRateLimitKey(CCTP_DOMAIN_ID_XLAYER),
            50_000_000e6,
            uint256(500_000_000e6) / 1 days
        );

        // 6. Onboard the Sentora x Spark PYUSD Morpho vault.
        _configureERC4626Vault({
            controller      : Ethereum.ALM_CONTROLLER,
            vault           : SENTORA_PYUSD_VAULT,
            depositMax      : 10_000_000e6,
            depositSlope    : uint256(100_000_000e6) / 1 days,
            maxExchangeRate : 3
        });

        // 7. Cap automator configurations.
        ICapAutomator capAutomator = ICapAutomator(SparkLend.CAP_AUTOMATOR);

        // 7.1 Stablecoin borrow configurations.
        capAutomator.setBorrowCapConfig({
            asset            : Ethereum.USDC,
            max              : ReserveConfiguration.MAX_VALID_BORROW_CAP,
            gap              : 5_000_000,
            increaseCooldown : 15 minutes
        });
        capAutomator.setBorrowCapConfig({
            asset            : Ethereum.DAI,
            max              : ReserveConfiguration.MAX_VALID_BORROW_CAP,
            gap              : 5_000_000,
            increaseCooldown : 15 minutes
        });
        capAutomator.setBorrowCapConfig({
            asset            : Ethereum.RLUSD,
            max              : ReserveConfiguration.MAX_VALID_BORROW_CAP,
            gap              : 5_000_000,
            increaseCooldown : 15 minutes
        });
        capAutomator.setBorrowCapConfig({
            asset            : Ethereum.PYUSD,
            max              : ReserveConfiguration.MAX_VALID_BORROW_CAP,
            gap              : 5_000_000,
            increaseCooldown : 15 minutes
        });
        capAutomator.setBorrowCapConfig({
            asset            : Ethereum.USDT,
            max              : ReserveConfiguration.MAX_VALID_BORROW_CAP,
            gap              : 25_000_000,
            increaseCooldown : 15 minutes
        });
        capAutomator.setBorrowCapConfig({
            asset            : Ethereum.USDS,
            max              : ReserveConfiguration.MAX_VALID_BORROW_CAP,
            gap              : 25_000_000,
            increaseCooldown : 15 minutes
        });

        // 7.2 Non-stablecoin configurations.
        capAutomator.setSupplyCapConfig({
            asset            : Ethereum.WETH,
            max              : ReserveConfiguration.MAX_VALID_SUPPLY_CAP,
            gap              : 25_000,
            increaseCooldown : 1 hours
        });
        capAutomator.setBorrowCapConfig({
            asset            : Ethereum.WETH,
            max              : ReserveConfiguration.MAX_VALID_BORROW_CAP,
            gap              : 10_000,
            increaseCooldown : 1 hours
        });

        capAutomator.setSupplyCapConfig({
            asset            : Ethereum.WSTETH,
            max              : ReserveConfiguration.MAX_VALID_SUPPLY_CAP,
            gap              : 20_000,
            increaseCooldown : 1 hours
        });

        capAutomator.setSupplyCapConfig({
            asset            : Ethereum.WEETH,
            max              : ReserveConfiguration.MAX_VALID_SUPPLY_CAP,
            gap              : 2_500,
            increaseCooldown : 1 hours
        });

        capAutomator.setSupplyCapConfig({
            asset            : Ethereum.CBBTC,
            max              : ReserveConfiguration.MAX_VALID_SUPPLY_CAP,
            gap              : 250,
            increaseCooldown : 1 hours
        });
        capAutomator.setBorrowCapConfig({
            asset            : Ethereum.CBBTC,
            max              : ReserveConfiguration.MAX_VALID_BORROW_CAP,
            gap              : 50,
            increaseCooldown : 1 hours
        });

        capAutomator.setSupplyCapConfig({
            asset            : Ethereum.WBTC,
            max              : ReserveConfiguration.MAX_VALID_SUPPLY_CAP,
            gap              : 250,
            increaseCooldown : 1 hours
        });

        // 9. Transfer the January 2027 grants to the Spark Foundation and the Spark Assets Foundation.
        IERC20(Ethereum.USDS).transfer(Ethereum.SPARK_FOUNDATION_MULTISIG,       SPARK_FOUNDATION_GRANT_AMOUNT);
        IERC20(Ethereum.USDS).transfer(Ethereum.SPARK_ASSET_FOUNDATION_MULTISIG, SPARK_ASSET_FOUNDATION_GRANT_AMOUNT);

        // 10. Burn the SPK bought back with Spark revenue.
        ISPKLike(Ethereum.SPK).burn(Ethereum.SPARK_PROXY, SPK_BURN_AMOUNT);

        // 11. Onboard Aave v3 Core USDT to the spUSDT PAU.

        // 11.1 Register the Aave facet on the Spark Beacon and enable it on the spUSDT PAU.
        BeaconConfig.setAaveIntegration(Ethereum.SPARK_BEACON, Ethereum.AAVE_FACET);

        bytes32[] memory spUsdtPauIntegrationIds = new bytes32[](1);
        spUsdtPauIntegrationIds[0] = BeaconConfig.AAVE_INTEGRATION;

        IController(Ethereum.SPUSDT_PAU_CONTROLLER).updateIntegrations(spUsdtPauIntegrationIds);

        // 11.2 Max slippage on aUSDT deposits, as on the Spark Liquidity Layer.
        IAaveController(Ethereum.SPUSDT_PAU_CONTROLLER).aave_setMaxSlippage(Ethereum.ATOKEN_CORE_USDT, 0.99999e18);

        // 11.3 Deposit and withdrawal limits.
        address aaveCorePool = IATokenLike(Ethereum.ATOKEN_CORE_USDT).POOL();

        spUsdtPauRateLimits.setRateLimitData(
            IAaveFacet(Ethereum.AAVE_FACET).getDepositRateLimitKey(Ethereum.ATOKEN_CORE_USDT, aaveCorePool, Ethereum.USDT),
            100_000_000e6,
            uint256(500_000_000e6) / 1 days
        );
        spUsdtPauRateLimits.setUnlimitedRateLimitData(
            IAaveFacet(Ethereum.AAVE_FACET).getWithdrawRateLimitKey(Ethereum.ATOKEN_CORE_USDT, aaveCorePool)
        );
    }

    function _backSpUsdcPauWithSusdc(uint256 usdcAmount) internal {
        MainnetController legacyController = MainnetController(Ethereum.ALM_CONTROLLER);
        ILegacyALMProxy   legacyAlmProxy   = ILegacyALMProxy(Ethereum.ALM_PROXY);

        legacyController.grantRole(legacyController.RELAYER(), Ethereum.SPARK_PROXY);

        legacyController.withdrawERC4626(Ethereum.SUSDS, usdcAmount * 1e12, type(uint256).max);
        legacyController.swapUSDSToUSDC(usdcAmount);

        legacyController.revokeRole(legacyController.RELAYER(), Ethereum.SPARK_PROXY);

        legacyAlmProxy.grantRole(legacyAlmProxy.CONTROLLER(), Ethereum.SPARK_PROXY);

        legacyAlmProxy.doCall(
            Ethereum.USDC,
            abi.encodeCall(IERC20.approve, (Ethereum.SUSDC, usdcAmount))
        );
        legacyAlmProxy.doCall(
            Ethereum.SUSDC,
            abi.encodeCall(IERC4626.deposit, (usdcAmount, Ethereum.SPUSDC_PAU_ALM_PROXY))
        );

        legacyAlmProxy.revokeRole(legacyAlmProxy.CONTROLLER(), Ethereum.SPARK_PROXY);
    }

}
