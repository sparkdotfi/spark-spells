// SPDX-License-Identifier: AGPL-3.0

pragma solidity ^0.8.0;

import { IERC4626 } from "forge-std/interfaces/IERC4626.sol";
import { VmSafe }   from "forge-std/Vm.sol";
import { console2 } from "forge-std/console2.sol";

import { IERC4626Controller }       from "diamond-pau/src/facets/erc4626/IERC4626Controller.sol";
import { ILayerZeroController }     from "diamond-pau/src/facets/layer-zero/ILayerZeroController.sol";
import { ILayerZeroFacet }          from "diamond-pau/src/facets/layer-zero/ILayerZeroFacet.sol";
import { ISparkVaultController }    from "diamond-pau/src/facets/spark-vault/ISparkVaultController.sol";
import { ISwapAssetController }     from "diamond-pau/src/facets/swap-asset/ISwapAssetController.sol";
import { ITransferAssetController } from "diamond-pau/src/facets/transfer-asset/ITransferAssetController.sol";

import { IMetaMorpho, MarketParams, Id } from "metamorpho/interfaces/IMetaMorpho.sol";

import { MarketParamsLib } from "morpho-blue/src/libraries/MarketParamsLib.sol";

import { IERC20Metadata }    from "openzeppelin-contracts/contracts/token/ERC20/extensions/IERC20Metadata.sol";
import { IERC20, SafeERC20 } from "openzeppelin-contracts/contracts/token/ERC20/utils/SafeERC20.sol";

import { Arbitrum }  from "spark-address-registry/Arbitrum.sol";
import { Avalanche } from "spark-address-registry/Avalanche.sol";
import { Base }      from "spark-address-registry/Base.sol";
import { Ethereum }  from "spark-address-registry/Ethereum.sol";
import { Optimism }  from "spark-address-registry/Optimism.sol";
import { Robinhood } from "spark-address-registry/Robinhood.sol";
import { SparkLend } from "spark-address-registry/SparkLend.sol";
import { Unichain }  from "spark-address-registry/Unichain.sol";
import { XLayer }    from "spark-address-registry/XLayer.sol";

import { IALMProxy }                           from "spark-alm-controller/src/interfaces/IALMProxy.sol";
import { IRateLimits }                         from "spark-alm-controller/src/interfaces/IRateLimits.sol";
import { ILayerZero, MessagingFee, SendParam } from "spark-alm-controller/src/interfaces/ILayerZero.sol";

import { ForeignController } from "spark-alm-controller/src/ForeignController.sol";
import { MainnetController } from "spark-alm-controller/src/MainnetController.sol";
import { RateLimitHelpers }  from "spark-alm-controller/src/RateLimitHelpers.sol";
import { UniswapV4Lib }      from "spark-alm-controller/src/libraries/UniswapV4Lib.sol";

import { OptionsBuilder } from "lib/xchain-helpers/lib/devtools/packages/oapp-evm/contracts/oapp/libs/OptionsBuilder.sol";

import { FullMath } from "spark-alm-controller/lib/uniswap-v4-core/src/libraries/FullMath.sol";
import { TickMath } from "spark-alm-controller/lib/uniswap-v4-core/src/libraries/TickMath.sol";
import { Currency } from "spark-alm-controller/lib/uniswap-v4-core/src/types/Currency.sol";
import { PoolId }   from "spark-alm-controller/lib/uniswap-v4-core/src/types/PoolId.sol";
import { PoolKey }  from "spark-alm-controller/lib/uniswap-v4-core/src/types/PoolKey.sol";

import { IAToken } from "sparklend-v1-core/interfaces/IAToken.sol";

import { CCTPForwarder }         from "xchain-helpers/forwarders/CCTPForwarder.sol";
import { Bridge, BridgeType }    from "xchain-helpers/testing/Bridge.sol";
import { Domain, DomainHelpers } from "xchain-helpers/testing/Domain.sol";
import { CCTPBridgeTesting }     from "xchain-helpers/testing/bridges/CCTPBridgeTesting.sol";
import { CCTPV2BridgeTesting }   from "xchain-helpers/testing/bridges/CCTPV2BridgeTesting.sol";
import { LZBridgeTesting }       from "xchain-helpers/testing/bridges/LZBridgeTesting.sol";
import { RecordedLogs }          from "xchain-helpers/testing/utils/RecordedLogs.sol";

import { ICurvePoolLike, ISparkVaultV2Like } from "../interfaces/Interfaces.sol";

import { ChainIdUtils }  from "../libraries/ChainIdUtils.sol";
import { DealUtils }     from "../libraries/DealUtils.sol";
import { MorphoHelpers } from "../libraries/MorphoHelpers.sol";
import { SLLHelpers }    from "../libraries/SLLHelpers.sol";

import {
    IALMProxyFreezableLike,
    IATokenLike,
    ICurvePoolLike,
    IERC20Like,
    IFarmLike,
    IMorphoVaultV2Like,
    IPositionManagerLike,
    IPSMLike,
    IPSM3Like,
    ISparkVaultV2Like,
    IStateViewLike,
    IV4QuoterLike
} from "../interfaces/Interfaces.sol";

import { SpellRunner } from "./SpellRunner.sol";

interface IAdministeredAgentLike {

    function call(address target, bytes memory data) external payable returns (bytes memory result);

}

interface ILZEndpointExtended {
    function inboundPayloadHash(address _receiver, uint32 _srcEid, bytes32 _sender, uint64 _nonce) external view returns (bytes32);
    function lazyInboundNonce(address _receiver, uint32 _srcEid, bytes32 _sender) external view returns (uint64);
    function outboundNonce(address _sender, uint32 _dstEid, bytes32 _receiver) external view returns (uint64);
    function skip(address _oapp, uint32 _srcEid, bytes32 _sender, uint64 _nonce) external;
}

interface IMainnetControllerLike {

    function depositERC4626(address vault, uint256 amount, uint256 minSharesOut) external returns (uint256 shares);

    function withdrawERC4626(address vault, uint256 amount, uint256 maxSharesIn) external returns (uint256 shares);

    function mintPositionUniswapV4(
        bytes32 poolId,
        int24   tickLower,
        int24   tickUpper,
        uint128 liquidity,
        uint128 amount0Max,
        uint128 amount1Max
    ) external;

    function increaseLiquidityUniswapV4(
        bytes32 poolId,
        uint256 tokenId,
        uint128 liquidityIncrease,
        uint128 amount0Max,
        uint128 amount1Max
    ) external;

    function decreaseLiquidityUniswapV4(
        bytes32 poolId,
        uint256 tokenId,
        uint128 liquidityDecrease,
        uint128 amount0Min,
        uint128 amount1Min
    ) external;

    function maxSlippages(address) external view returns (uint256);

}

interface IMainnetControllerV9Like {

    function depositERC4626(address vault, uint256 amount) external returns (uint256 shares);

    function withdrawERC4626(address vault, uint256 amount) external returns (uint256 shares);

    function maxSlippages(address) external view returns (uint256);

}

interface IPAUControllerLike {

    function cctp_getToDomainRateLimitKey(uint32 destinationDomain)
        external
        pure
        returns (bytes32 key);

    function cctp_toCCTPRateLimitKey() external pure returns (bytes32 key);

    function cctp_transfer(uint256 usdcAmount, uint32 destinationDomain, uint64 feeCapRate)
        external;

    function proxy() external returns (address);

    function rateLimits() external returns (address);

}

// TODO: expand on this on https://github.com/marsfoundation/spark-spells/issues/65
abstract contract SparkLiquidityLayerTests is SpellRunner {

    using SafeERC20 for IERC20;

    enum Category {
        AAVE,
        CCTP_GENERAL,
        CCTP,
        CORE,
        CURVE_SWAP,
        ERC4626,
        FARM,
        LAYERZERO_TRANSFER,
        OTC,
        PSM,
        SPARK_VAULT_V2,
        PSM3,
        TRANSFER_ASSET,
        UNISWAP_V4_LP,
        UNISWAP_V4_SWAP
    }

    struct CCTPE2ETestParams {
        SparkLiquidityLayerContext ctx;
        address                    cctp;
        uint256                    transferAmount;
        bytes32                    transferKey;
        uint32                     cctpId;
    }

    struct CoreE2ETestParams {
        SparkLiquidityLayerContext ctx;
        uint256                    mintAmount;
        uint256                    burnAmount;
        bytes32                    mintKey;
    }

    struct CurveSwapE2ETestParams {
        SparkLiquidityLayerContext ctx;
        address                    pool;
        address                    asset0;
        address                    asset1;
        uint256                    swapAmount;
        bytes32                    swapKey;
    }

    struct E2ETestParams {
        SparkLiquidityLayerContext ctx;
        address vault;
        uint256 depositAmount;
        bytes32 depositKey;
        bytes32 withdrawKey;
        uint256 tolerance;
    }

    struct FarmE2ETestParams {
        SparkLiquidityLayerContext ctx;
        address                    farm;
        uint256                    depositAmount;
        bytes32                    depositKey;
        bytes32                    withdrawKey;
    }

    struct LayerZeroTransferE2ETestParams {
        SparkLiquidityLayerContext ctx;
        address                    oftAddress;
        uint32                     destinationEndpointId;
        bytes32                    transferKey;
        uint256                    transferAmount;
        uint256                    destinationChainId;
        address                    destinationOftAddress;
        address                    destinationAsset;
        address                    destinationReceiver;
        uint256                    sourceChainId;
        uint32                     sourceEndpointId;
    }

    struct OTCE2ETestParams {
        SparkLiquidityLayerContext ctx;
        address                    exchange;
        bytes32                    transferKey;
        address                    asset0;
        address                    asset1;
        uint256                    amount;
    }

    struct PSMSwapE2ETestParams {
        SparkLiquidityLayerContext ctx;
        address                    psm;
        uint256                    swapAmount;
        bytes32                    swapKey;
    }

    struct PSM3E2ETestParams {
        SparkLiquidityLayerContext ctx;
        address                    psm3;
        address                    asset;
        uint256                    depositAmount;
        bytes32                    depositKey;
        bytes32                    withdrawKey;
        uint256                    tolerance;
    }

    struct RateLimitData {
        uint256 maxAmount;
        uint256 slope;
    }

    struct SLLIntegration {
        string   label;
        Category category;
        address  integration;
        bytes32  entryId;
        bytes32  entryId2;
        bytes32  exitId;
        bytes32  exitId2;
        bytes    extraData;
    }

    struct SLLPAUContext {
        address controller;
        address administeredAgent;
        address allocator;
        address revoker;
        address plannerAgent;
    }

    struct SparkLiquidityLayerContext {
        address     controller;
        address     prevController;  // Only if upgrading
        IALMProxy   proxy;
        IRateLimits rateLimits;
        address     relayer;
        address     freezer;
    }

    struct SparkVaultV2E2ETestParams {
        SparkLiquidityLayerContext ctx;
        address                    vault;
        bytes32                    takeKey;
        bytes32                    transferKey;
        uint256                    takeAmount;
        uint256                    transferAmount;
        uint256                    userVaultAmount;
        uint256                    tolerance;
    }

    struct SpUsdcContext {
        address     controller;
        address     proxy;
        IRateLimits rateLimits;
        address     plannerAgent;  // address(0) where the relayer is a direct actor on `agent`
        address     agent;
        address     relayer;
        address     vault;
        address     asset;
        address     yieldVault;    // ERC4626 the PAU deploys the backing into
        uint32      cctpDomain;
    }

    struct SpUsdcPauE2EVars {
        address user;
        uint256 depositAmount;
        uint256 xlayerMorphoAmount;
        uint256 xlayerBridgeAmount;
        uint256 ethShares;
        uint256 xlayerShares;
        uint256 ethOwed;
        uint256 xlayerOwed;
        uint256 ethPauUsdc;
        uint256 ethPauSusdc;
        uint256 xlayerPauUsdc;
        uint256 xlayerPauMorphoShares;
        uint256 susdcShares;
        uint256 usdcRedeemed;
        uint256 morphoShares;
        uint256 morphoRedeemed;
        uint256 morphoFeeShares;
        uint256 bridgedBack;
    }

    struct SpUsdtContext {
        bool        legacy;
        address     controller;
        address     proxy;
        IRateLimits rateLimits;
        address     plannerAgent;
        address     agent;
        address     relayer;
        address     vault;
        address     asset;
        address     oft;
        uint32      endpointId;
    }

    struct SpUsdtPauE2EVars {
        address user;
        uint256 depositAmount;
        uint256 swapAmount;
        uint256 ethShares;
        uint256 arbShares;
        uint256 xlayerShares;
        uint256 ethOwed;
        uint256 arbOwed;
        uint256 xlayerOwed;
        uint256 ethPauUsdt;
        uint256 ethPauUsds;
        uint256 arbPauUsdt0;
        uint256 xlayerProxyUsdt0;
        uint256 susdsShares;
        uint256 usdsRedeemed;
        uint256 usdtSwapped;
    }

    struct SpUsdtSwapRateLimits {
        bytes32 initiateKey;
        bytes32 reverseInitiateKey;
        bytes32 completeKey;
        bytes32 reverseCompleteKey;
        uint256 initiateLimit;
        uint256 reverseInitiateLimit;
        uint256 completeLimit;
        uint256 reverseCompleteLimit;
    }

    struct TransferAssetE2ETestParams {
        SparkLiquidityLayerContext ctx;
        address                    asset;
        address                    destination;
        bytes32                    transferKey;
        uint256                    transferAmount;
    }

    struct UniswapV4LPE2ETestParams {
        SparkLiquidityLayerContext ctx;
        bytes32                    poolId;
        address                    asset0;
        address                    asset1;
        uint256                    depositAmount; // Amount across both assets
        bytes32                    depositKey;
        bytes32                    withdrawKey;
    }

    struct UniswapV4E2ETestVars {
        uint256 depositAmount0;
        uint256 depositAmount1;
        int24   tickLower;
        int24   tickUpper;
        uint24  maxTickSpacing;
        uint256 depositLimit;
        uint256 withdrawLimit;
        uint256 totalDepositValue;
        uint128 liquidityAmount;
        uint256 tokenId;
        uint256 withdrawAmount0;
        uint256 withdrawAmount1;
        uint256 totalWithdrawnValue;
    }

    struct UniswapV4SwapE2ETestParams {
        SparkLiquidityLayerContext ctx;
        bytes32                    poolId;
        address                    asset0;
        address                    asset1;
        uint128                    seedLiquidity;
        uint256                    swapAmount;
        bytes32                    swapKey;
    }

    struct VaultTakeE2ETestParams {
        SparkLiquidityLayerContext ctx;
        address                    asset;
        address                    vault;
        bytes32                    takeKey;
        uint256                    takeAmount;
    }

    using DomainHelpers for Domain;
    using OptionsBuilder for bytes;

    // TODO: Put in registry
    address internal constant ANCHORAGE            = 0x49506C3Aa028693458d6eE816b2EC28522946872;
    address internal constant BASE_MORPHO_TOKEN    = 0xBAa5CC21fd487B8Fcc2F632f3F4E8D37262a0842;
    address internal constant BASE_SPARK_MULTISIG  = 0x2E1b01adABB8D4981863394bEa23a1263CBaeDfC;
    address internal constant BINANCE_EXCHANGE     = 0xd010b876696F345d9E0a1B70F573244FcC2e0A0e;
    address internal constant MORPHO_TOKEN         = 0x58D97B57BB95320F9a05dC918Aef65434969c2B2;
    address internal constant MORPHO_USDC_BC       = 0x56A76b428244a50513ec81e225a293d128fd581D;
    address internal constant MORPHO_VAULT_V2_USDT = 0xc7CDcFDEfC64631ED6799C95e3b110cd42F2bD22;
    address internal constant SPARK_MULTISIG       = 0x2E1b01adABB8D4981863394bEa23a1263CBaeDfC;
    address internal constant SYRUP                = 0x643C4E15d7d62Ad0aBeC4a9BD4b001aA3Ef52d66;
    address internal constant USDS_SPK_FARM        = 0x173e314C7635B45322cd8Cb14f44b312e079F3af;

    uint32  internal constant LZ_EID_ARBITRUM    = 30110;
    uint32  internal constant LZ_EID_ETHEREUM    = 30101;
    uint32  internal constant LZ_EID_XLAYER      = 30274;
    address internal constant LZ_ENDPOINT        = 0x1a44076050125825900e736c501f859c50fE728c;
    bytes32 internal constant PACKET_SENT_TOPIC  = keccak256("PacketSent(bytes,bytes,address)");
    address internal constant USDT_OFT           = 0x6C96dE32CEa08842dcc4058c14d3aaAD7Fa41dee;
    address internal constant USDT0_OFT_ARBITRUM = 0x14E4A1B13bf7F943c8ff7C51fb60FA964A298D92;
    address internal constant USDT0_ARBITRUM     = 0xFd086bC7CD5C481DCC9C85ebE478A1C0b69FCbb9;
    address internal constant USDT0_XLAYER       = 0x779Ded0c9e1022225f8E0630b35a9b54bE713736;  // Same as XLayer.USDT0
    address internal constant USDT0_OFT_XLAYER   = 0x94BCCa6bdfd6A61817Ab0E960bFedE4984505554;  // USDT_OFT's registered peer for LZ_EID_XLAYER

    bytes32 internal constant PYUSD_USDS_POOL_ID = 0xe63e32b2ae40601662f760d6bf5d771057324fbd97784fe1d3717069f7b75d45;
    bytes32 internal constant USDT_USDS_POOL_ID  = 0x3b1b1f2e775a6db1664f8e7d59ad568605ea2406312c11aef03146c0cf89d5b9;

    bytes32 internal constant USDS_USDG_POOL_ID  = 0x28adc7179a8a83c3379955d59563c0fec33eadfa83946b447af289190ff5fcff;
    bytes32 internal constant RLUSD_USDS_POOL_ID = 0x9035721b23481db3888fd201b9c2b26dbc3af60258bca65e669f2ed98dc8eb4f;

    address internal constant CURVE_USDC_RLUSD = 0xD001aE433f254283FeCE51d4ACcE8c53263aa186;

    bytes32 internal constant OUSD_USDS_POOL_ID = 0x710254704dfff19aee863a784a36823eb9c926cae8d3d425080d7c88c144a9c7;

    address internal constant USDG_SPTOKEN  = 0x6f335538257ef440F3c51e925a5C820f722a1F9F;
    address internal constant RLUSD_SPTOKEN = 0x59275Fb72c8004F44BA44432e25082932Fd677f1;

    address internal constant PAXOS_PYUSD_USDC     = 0x2f7BE67e11A4D621E36f1A8371b0a5Fe16dE6B20;
    address internal constant PAXOS_PYUSD_USDG     = 0x227B1912C2fFE1353EA3A603F1C05F030Cc262Ff;
    address internal constant PAXOS_USDC_PYUSD     = 0xFb1F749024b4544c425f5CAf6641959da31EdF37;
    address internal constant PAXOS_USDG_PYUSD     = 0x035b322D0e79de7c8733CdDA5a7EF8b51a6cfcfa;
    address internal constant PAXOS_USDG_ROBINHOOD = 0xf752cF318dfF2C01575c98741AA52e7a34d873Fd;  // Paxos deposit that mints USDG to the ALM Proxy on Robinhood Chain

    address internal constant UNISWAP_V4_STATE_VIEW = 0x7fFE42C4a5DEeA5b0feC41C94C136Cf115597227;
    address internal constant UNISWAP_V4_QUOTER     = 0x52F0E24D1c21C8A0cB1e5a5dD6198556BD9E1203;

    address internal constant NEW_MORPHO_VAULT_V2_USDT = 0xb0c424116172B55CbB6dD3136F5989F7959e5B91;

    address internal constant SENTORA_PYUSD_VAULT = 0x5c0896de1d85AeEb77731f16f2cAfB3133947316;
    address internal constant SENTORA_RLUSD_VAULT = 0xFC8C624B6080a0a780583799f2A862DE936F6E22;

    // > bc -l <<< 'scale=27; e( l(1.1)/(60 * 60 * 24 * 365) )'
    //   1.000000003022265980097387650
    uint256 internal constant TEN_PCT_APY   = 1.000000003022265980097387650e27;
    // > bc -l <<< 'scale=27; e( l(1.03)/(60 * 60 * 24 * 365) )'
    //   1.000000000937303470807876290
    uint256 internal constant THREE_PCT_VSR = 1.000000000937303470807876290e27;

    uint32 internal constant CCTP_DOMAIN_ID_CIRCLE_XLAYER = 37;

    // Index of the Ethereum <-> X Layer CCTP V2 bridge in `chainData[ChainIdUtils.XLayer()].bridges`.
    uint256 internal constant XLAYER_CCTP_V2_BRIDGE_INDEX = 2;

    // First block read for X Layer spUSDC PAU RateLimits events, the first one is at block 70,378,277.
    uint256 internal constant XLAYER_SPUSDC_PAU_FIRST_EVENT_BLOCK = 70_000_000;

    // Block span of one `eth_getLogs` call on X Layer, see `_getXLayerEvents`.
    uint256 internal constant XLAYER_GET_LOGS_MAX_RANGE = 5_000_000;

    // Latest mainnet timestamp seen by the cross-chain E2E steps. Switching forks can move the
    // mainnet clock backwards (#91), which underflows `block.timestamp - lastUpdated` in RateLimits.
    uint256 internal _lastMainnetTimestamp;

    // Latest timestamp seen per domain by the cross-chain E2E steps: parallel tests share each fork's clock, so a fork
    // switch can read a timestamp below a rate limit's `lastUpdated` set earlier in the same test (#91 on the domains).
    mapping(uint256 chainId => uint256 timestamp) internal _lastDomainTimestamp;

    mapping(uint256 chainId => uint256 timestamp) internal _spUsdtPauE2ETimestamp;

    mapping(uint256 chainId => uint256 timestamp) internal _spUsdcPauE2ETimestamp;

    // Rate limit keys the spUSDC PAU E2E flow exercised on each chain.
    mapping(uint256 chainId => bytes32[] keys) internal _spUsdcPauE2EUsedKeys;

    /**********************************************************************************************/
    /*** Tests                                                                                  ***/
    /**********************************************************************************************/

    function test_E2E_sparkLiquidityLayerCCTPCrossChainSetup() external virtual {
        _runE2ESLLCrossChainTestForAllDomains({ isPostExecution: false });

        _executeAllPayloadsAndBridges();

        _runE2ESLLCrossChainTestForAllDomains({ isPostExecution: true });
    }

    function test_E2E_spUsdtPau_ethereumArbitrumXLayerFullFlow() external virtual {
        _runSpUsdtPauE2E();
    }

    function test_E2E_spUsdcPau_ethereumXLayerFullFlow() external virtual {
        _runSpUsdcPauE2E();
    }

    function test_ETHEREUM_E2E_sparkLiquidityLayer() external onChain(ChainIdUtils.Ethereum()) {
        SparkLiquidityLayerContext memory ctx = _getSparkLiquidityLayerContext({ isPostExecution: false });

        bytes32[]        memory rateLimitKeys = _getRateLimitKeys({ isPostExecution: false });
        SLLIntegration[] memory integrations  = _getPreExecutionIntegrations();

        for (uint256 i = 0; i < integrations.length; ++i) {
            bytes32[] memory usedRateLimitKeys = _runSLLE2ETests(ctx, integrations[i]);

            rateLimitKeys = _removeAll(rateLimitKeys, usedRateLimitKeys);
        }

        assertEq(rateLimitKeys.length, 0, "Rate limit keys not fully covered");

        vm.recordLogs();  // Used to get events from rate limits after execution

        _executeMainnetPayload();

        rateLimitKeys = _getRateLimitKeys({ isPostExecution: true });
        integrations  = _getPostExecutionIntegrations(integrations);

        ctx = _getSparkLiquidityLayerContext({ isPostExecution: true });

        for (uint256 i = 0; i < integrations.length; ++i) {
            bytes32[] memory usedRateLimitKeys = _runSLLE2ETests(ctx, integrations[i]);

            rateLimitKeys = _removeAll(rateLimitKeys, usedRateLimitKeys);
        }

        assertEq(rateLimitKeys.length, 0, "Rate limit keys not fully covered");
    }

    // ----------------------------------------------------------------------------------------------
    // NOTE: These tests only work with legacy SLL currently.
    // ----------------------------------------------------------------------------------------------

    function test_ARBITRUM_E2E_sparkLiquidityLayer() external {
        _runSLLE2ETestsForDomain(ChainIdUtils.ArbitrumOne());
    }

    function test_BASE_E2E_sparkLiquidityLayer() external {
        _runSLLE2ETestsForDomain(ChainIdUtils.Base());
    }

    /**********************************************************************************************/
    /*** State-Modifying Functions                                                              ***/
    /**********************************************************************************************/

    function _testERC4626Onboarding(
        address vault,
        uint256 expectedDepositAmount,
        uint256 depositMax,
        uint256 depositSlope,
        uint256 maxSlippage
    ) internal {
        _testERC4626Onboarding(vault, expectedDepositAmount, depositMax, depositSlope, maxSlippage, 10, false);
    }

    function _testERC4626Onboarding(
        address vault,
        uint256 expectedDepositAmount,
        uint256 depositMax,
        uint256 depositSlope,
        uint256 maxSlippage,
        uint256 tolerance,
        bool    skipInitialCheck
    ) internal {
        SparkLiquidityLayerContext memory ctx = _getSparkLiquidityLayerContext();

        IERC20 asset = IERC20(IERC4626(vault).asset());

        // Note: ERC4626 signature is the same for mainnet and foreign
        deal(address(asset), address(ctx.proxy), expectedDepositAmount);

        bytes32 depositKey = RateLimitHelpers.makeAddressKey(
            MainnetController(ctx.controller).LIMIT_4626_DEPOSIT(),
            vault
        );

        bytes32 withdrawKey = RateLimitHelpers.makeAddressKey(
            MainnetController(ctx.controller).LIMIT_4626_WITHDRAW(),
            vault
        );

        if (!skipInitialCheck) {
            _assertRateLimit(address(ctx.rateLimits), depositKey,  0, 0);
            _assertRateLimit(address(ctx.rateLimits), withdrawKey, 0, 0);

            assertEq(IMainnetControllerLike(ctx.controller).maxSlippages(vault), 0);

            vm.prank(ctx.relayer);
            vm.expectRevert("RateLimits/zero-maxAmount");
            _depositERC4626(ctx.prevController, vault, expectedDepositAmount);

            _executeAllPayloadsAndBridges();
        }

        _assertRateLimit(address(ctx.rateLimits), depositKey,  depositMax,        depositSlope);
        _assertRateLimit(address(ctx.rateLimits), withdrawKey, type(uint256).max, 0);

        assertGe(depositMax / depositSlope, 1 hours);

        assertEq(IMainnetControllerLike(ctx.controller).maxSlippages(vault), maxSlippage);

        _testERC4626Integration(E2ETestParams(ctx, vault, expectedDepositAmount, depositKey, withdrawKey, tolerance));
    }

    function _handleMorphoFees(E2ETestParams memory p) internal {
        // If the vault accrues performance/management fees into the ALMProxy during e2e test
        // deposit, causing unexpected behavior. This is a workaround to avoid this.
        // Using 100 instead of 1 to avoid share validation issue.
        // Checks both fee() (MetaMorpho V1), performanceFee() and managementFee() (V2) interfaces.

        bool hasFees;

        try IMetaMorpho(p.vault).fee() returns (uint96 fee) {
            hasFees = fee > 0;
        } catch {
            try IMorphoVaultV2Like(p.vault).performanceFee() returns (uint96 performanceFee) {
                hasFees = performanceFee > 0;
                if (!hasFees) {
                    try IMorphoVaultV2Like(p.vault).managementFee() returns (uint96 managementFee) {
                        hasFees = managementFee > 0;
                    } catch {}
                }
            } catch {}
        }

        if (hasFees) {
            address asset = IERC4626(p.vault).asset();
            deal(asset, address(p.ctx.proxy), 100);
            vm.prank(p.ctx.relayer);
            _depositERC4626(p.ctx.controller, p.vault, 100);
        }
    }

    function _testERC4626Integration(E2ETestParams memory p) internal returns (bytes32[] memory usedRateLimitKeys) {
        usedRateLimitKeys = new bytes32[](2);
        usedRateLimitKeys[0] = p.depositKey;
        usedRateLimitKeys[1] = p.withdrawKey;

        _runERC4626E2E(p);
    }

    function _runERC4626E2E(E2ETestParams memory p) internal {
        _handleMorphoFees(p);

        IERC4626 vault = IERC4626(p.vault);
        IERC20   asset = IERC20(vault.asset());

        deal(address(asset), address(p.ctx.proxy), p.depositAmount);

        uint256 depositLimit  = p.ctx.rateLimits.getCurrentRateLimit(p.depositKey);
        uint256 withdrawLimit = p.ctx.rateLimits.getCurrentRateLimit(p.withdrawKey);

        bool unlimitedDeposit = depositLimit == type(uint256).max;

        // Assert all withdrawals are unlimited
        assertEq(withdrawLimit, type(uint256).max);

        /********************************/
        /*** Step 1: Check rate limit ***/
        /********************************/

        uint256 decimals = IERC20Metadata(address(asset)).decimals();

        _checkRateLimitValue(p.ctx, p.depositKey,  decimals);
        _checkRateLimitValue(p.ctx, p.withdrawKey, decimals);

        if (!unlimitedDeposit) {
            vm.prank(p.ctx.relayer);
            vm.expectRevert("RateLimits/rate-limit-exceeded");
            _depositERC4626(p.ctx.controller, p.vault, depositLimit + 1);
        }

        /****************************************************/
        /*** Step 2: Deposit and check resulting position ***/
        /****************************************************/

        assertEq(asset.balanceOf(address(p.ctx.proxy)), p.depositAmount);  // Set by deal

        uint256 startingShares = vault.balanceOf(address(p.ctx.proxy));
        uint256 startingAssets = vault.convertToAssets(startingShares);

        vm.prank(p.ctx.relayer);
        uint256 shares = _depositERC4626(p.ctx.controller, p.vault, p.depositAmount);

        if (!unlimitedDeposit) {
            assertEq(p.ctx.rateLimits.getCurrentRateLimit(p.depositKey), depositLimit - p.depositAmount);
        }

        assertEq(asset.balanceOf(address(p.ctx.proxy)), 0);

        assertApproxEqAbs(vault.balanceOf(address(p.ctx.proxy)), startingShares + shares, p.tolerance);

        // Assert assets deposited are reflected in position
        assertApproxEqAbs(
            vault.convertToAssets(vault.balanceOf(address(p.ctx.proxy))),
            startingAssets + p.depositAmount,
            p.tolerance
        );

        /*************************************************/
        /*** Step 3: Warp to check rate limit recharge ***/
        /*************************************************/

        vm.warp(block.timestamp + 30 days);

        // Assert rate limit recharge
        if (!unlimitedDeposit) {
            assertGt(p.ctx.rateLimits.getCurrentRateLimit(p.depositKey), depositLimit - p.depositAmount);
        }

        assertEq(p.ctx.rateLimits.getCurrentRateLimit(p.depositKey), p.ctx.rateLimits.getRateLimitData(p.depositKey).maxAmount);

        /********************************************************************************************************/
        /*** Step 4: Withdraw and check resulting position, ensuring value accrual and appropriate withdrawal ***/
        /********************************************************************************************************/

        vm.prank(p.ctx.relayer);
        _withdrawERC4626(p.ctx.controller, p.vault, p.depositAmount);

        assertEq(asset.balanceOf(address(p.ctx.proxy)), p.depositAmount);

        uint256 acceptableDust = 2;

        // TODO: Figure out how to make this more robust, this is from Fluid because of very small amounts
        if (startingAssets > acceptableDust && startingShares > acceptableDust) {
            // Assert value accrual
            assertGt(vault.convertToAssets(vault.balanceOf(address(p.ctx.proxy))), startingAssets - acceptableDust);
            assertGt(vault.balanceOf(address(p.ctx.proxy)),                        startingShares - acceptableDust);
        } else {
            assertGe(vault.convertToAssets(vault.balanceOf(address(p.ctx.proxy))), startingAssets);
            assertGe(vault.balanceOf(address(p.ctx.proxy)),                        startingShares);
        }
    }

    function _depositERC4626(address controller, address vault, uint256 amount) internal returns (uint256 shares) {
        if (controller == Base.ALM_CONTROLLER || controller == Arbitrum.ALM_CONTROLLER) {
            shares = IMainnetControllerV9Like(controller).depositERC4626(vault, amount);
        } else {
            shares = IMainnetControllerLike(controller).depositERC4626(vault, amount, 0);
        }
    }

    function _withdrawERC4626(address controller, address vault, uint256 amount) internal returns (uint256 shares) {
        if (controller == Base.ALM_CONTROLLER || controller == Arbitrum.ALM_CONTROLLER) {
            shares = IMainnetControllerV9Like(controller).withdrawERC4626(vault, amount);
        } else {
            shares = IMainnetControllerLike(controller).withdrawERC4626(vault, amount, type(uint256).max);
        }
    }

    function _testAaveOnboarding(
        address aToken,
        uint256 expectedDepositAmount,
        uint256 depositMax,
        uint256 depositSlope,
        uint256 maxSlippage
    ) internal {
        SparkLiquidityLayerContext memory ctx = _getSparkLiquidityLayerContext();

        MainnetController controller = MainnetController(ctx.controller);

        bytes32 depositKey  = RateLimitHelpers.makeAddressKey(controller.LIMIT_AAVE_DEPOSIT(),  aToken);
        bytes32 withdrawKey = RateLimitHelpers.makeAddressKey(controller.LIMIT_AAVE_WITHDRAW(), aToken);

        _assertRateLimit(address(ctx.rateLimits), depositKey,  0, 0);
        _assertRateLimit(address(ctx.rateLimits), withdrawKey, 0, 0);

        assertEq(controller.maxSlippages(aToken), 0);

        vm.prank(ctx.relayer);
        vm.expectRevert("RateLimits/zero-maxAmount");
        MainnetController(ctx.prevController).depositAave(aToken, expectedDepositAmount);

        _executeAllPayloadsAndBridges();

        _assertRateLimit(address(ctx.rateLimits), depositKey,  depositMax,        depositSlope);
        _assertRateLimit(address(ctx.rateLimits), withdrawKey, type(uint256).max, 0);

        assertGe(depositMax / depositSlope, 1 hours);

        assertEq(controller.maxSlippages(aToken), maxSlippage);

        assertEq(ctx.rateLimits.getCurrentRateLimit(depositKey),  depositMax);
        assertEq(ctx.rateLimits.getCurrentRateLimit(withdrawKey), type(uint256).max);

        _testAaveIntegration(E2ETestParams(ctx, aToken, expectedDepositAmount, depositKey, withdrawKey, 10));
    }

    function _testAaveIntegration(E2ETestParams memory p) internal returns (bytes32[] memory usedRateLimitKeys) {
        usedRateLimitKeys = new bytes32[](2);
        usedRateLimitKeys[0] = p.depositKey;
        usedRateLimitKeys[1] = p.withdrawKey;

        IERC20 asset = IERC20(IAToken(p.vault).UNDERLYING_ASSET_ADDRESS());

        address pool = IATokenLike(p.vault).POOL();

        // Withdraw funds to avoid supply caps getting hit
        uint256 maxWithdrawAmount =
            IAToken(p.vault).balanceOf(address(p.ctx.proxy)) > asset.balanceOf(p.vault)
                ? asset.balanceOf(p.vault)
                : IAToken(p.vault).balanceOf(address(p.ctx.proxy));

        // Subtract 10 to avoid rounding issues, skip if only dust is held
        if (maxWithdrawAmount > 10) {
            vm.prank(p.ctx.relayer);
            MainnetController(p.ctx.controller).withdrawAave(p.vault, maxWithdrawAmount - 10);
        }

        deal(address(asset), address(p.ctx.proxy), p.depositAmount);

        uint256 depositLimit  = p.ctx.rateLimits.getCurrentRateLimit(p.depositKey);
        uint256 withdrawLimit = p.ctx.rateLimits.getCurrentRateLimit(p.withdrawKey);

        // Assert all withdrawals are unlimited
        assertEq(withdrawLimit, type(uint256).max);

        /********************************/
        /*** Step 1: Check rate limit ***/
        /********************************/

        _checkRateLimitValue(p.ctx, p.depositKey,  IERC20Metadata(address(asset)).decimals());
        _checkRateLimitValue(p.ctx, p.withdrawKey, IERC20Metadata(address(asset)).decimals());

        vm.prank(p.ctx.relayer);
        vm.expectRevert("RateLimits/rate-limit-exceeded");
        MainnetController(p.ctx.controller).depositAave(p.vault, depositLimit + 1);

        /****************************************************/
        /*** Step 2: Deposit and check resulting position ***/
        /****************************************************/

        assertEq(asset.balanceOf(address(p.ctx.proxy)), p.depositAmount);  // Set by deal

        uint256 startingATokenBalance = IERC4626(p.vault).balanceOf(address(p.ctx.proxy));

        vm.prank(p.ctx.relayer);
        MainnetController(p.ctx.controller).depositAave(p.vault, p.depositAmount);

        assertEq(asset.allowance(address(p.ctx.proxy), pool), 0);

        assertEq(p.ctx.rateLimits.getCurrentRateLimit(p.depositKey),  depositLimit - p.depositAmount);
        assertEq(p.ctx.rateLimits.getCurrentRateLimit(p.withdrawKey), withdrawLimit);

        assertEq(asset.balanceOf(address(p.ctx.proxy)), 0);

        assertApproxEqAbs(
            IERC20(p.vault).balanceOf(address(p.ctx.proxy)),
            startingATokenBalance + p.depositAmount,
            p.tolerance
        );

        /*************************************************/
        /*** Step 3: Warp to check rate limit recharge ***/
        /*************************************************/

        vm.warp(block.timestamp + 30 days);

        // Assert rate limit recharge
        assertGt(p.ctx.rateLimits.getCurrentRateLimit(p.depositKey), depositLimit - p.depositAmount);
        assertEq(p.ctx.rateLimits.getCurrentRateLimit(p.depositKey), p.ctx.rateLimits.getRateLimitData(p.depositKey).maxAmount);

        /********************************************************************************************************/
        /*** Step 4: Withdraw and check resulting position, ensuring value accrual and appropriate withdrawal ***/
        /********************************************************************************************************/

        vm.prank(p.ctx.relayer);
        MainnetController(p.ctx.controller).withdrawAave(p.vault, p.depositAmount);

        assertEq(asset.balanceOf(address(p.ctx.proxy)),               p.depositAmount);
        assertEq(p.ctx.rateLimits.getCurrentRateLimit(p.withdrawKey), withdrawLimit);

        // A reserve only pays interest while it has outstanding debt (aToken supply above the
        // idle underlying). A reserve listed by the spell under test has no borrows yet, so its
        // position cannot grow over the warp above and is only checked for value loss.
        if (asset.balanceOf(p.vault) < IERC20(p.vault).totalSupply()) {
            assertGt(IERC20(p.vault).balanceOf(address(p.ctx.proxy)), startingATokenBalance);
        } else {
            assertGe(IERC20(p.vault).balanceOf(address(p.ctx.proxy)), startingATokenBalance);
        }
    }

    function _testOTCIntegration(OTCE2ETestParams memory p) internal returns (bytes32[] memory usedRateLimitKeys) {
        usedRateLimitKeys = new bytes32[](1);
        usedRateLimitKeys[0] = p.transferKey;

        IERC20 asset0 = IERC20(p.asset0);
        IERC20 asset1 = IERC20(p.asset1);

        ( address otcBuffer, uint256 rechargeRate, , , ) = MainnetController(p.ctx.controller).otcs(p.exchange);

        uint256 amount18    = p.amount * 1e18 / 10 ** IERC20Metadata(p.asset0).decimals();
        uint256 threshold18 = amount18 * MainnetController(p.ctx.controller).maxSlippages(p.exchange) / 1e18;

        IRateLimits.RateLimitData memory rateLimitData = p.ctx.rateLimits.getRateLimitData(p.transferKey);

        // Step 1: Send asset0 to exchange

        deal(p.asset0, address(p.ctx.proxy), p.amount);
        deal(p.asset0, p.exchange,           0);

        // The buffer can hold residual funds from swaps settled before the fork block, and a claim
        // sweeps its entire balance, so it is zeroed to keep the claimed amounts below attributable
        // to this test.
        deal(p.asset0, otcBuffer, 0);
        deal(p.asset1, otcBuffer, 0);

        assertEq(asset0.balanceOf(address(p.ctx.proxy)), p.amount);
        assertEq(asset0.balanceOf(p.exchange),           0);

        assertEq(p.ctx.rateLimits.getCurrentRateLimit(p.transferKey), amount18);

        // NOTE: The exchange may carry a settled swap from before the fork block, so the OTC
        //       state is not asserted to be empty here. What the send below requires is that the
        //       previous swap has settled, and it overwrites all three fields on success.
        assertEq(MainnetController(p.ctx.controller).isOtcSwapReady(p.exchange), true);

        vm.prank(p.ctx.relayer);
        MainnetController(p.ctx.controller).otcSend(p.exchange, p.asset0, p.amount);

        assertEq(asset0.balanceOf(address(p.ctx.proxy)), 0);
        assertEq(asset0.balanceOf(address(p.exchange)),  p.amount);

        assertEq(p.ctx.rateLimits.getCurrentRateLimit(p.transferKey), 0);

        _assertOtcState({
            ctx           : p.ctx,
            exchange      : p.exchange,
            sent18        : amount18,
            sentTimestamp : block.timestamp,
            claimed18     : 0
        });

        assertEq(MainnetController(p.ctx.controller).getOtcClaimWithRecharge(p.exchange), 0);
        assertEq(MainnetController(p.ctx.controller).isOtcSwapReady(p.exchange),          false);

        // Step 2: Exchange returns the full equivalent amount of asset1, claim in the same block

        uint256 returnAmountA = p.amount * 10 ** IERC20Metadata(p.asset1).decimals() / 10 ** IERC20Metadata(p.asset0).decimals();

        deal(p.asset1, address(p.ctx.proxy), 0);  // Deal zero asset1 to almProxy to ensure balance changes are from the test actions
        deal(p.asset1, p.exchange,           returnAmountA);

        vm.prank(p.exchange);
        asset1.safeTransfer(otcBuffer, returnAmountA);

        vm.prank(p.ctx.relayer);
        MainnetController(p.ctx.controller).otcClaim(p.exchange, p.asset1);

        assertEq(asset1.balanceOf(address(p.ctx.proxy)), returnAmountA);
        assertEq(asset1.balanceOf(address(otcBuffer)),   0);

        _assertOtcState(p.ctx, p.exchange, amount18, block.timestamp, amount18);

        // No time has passed since the send, so readiness is driven purely by the claim
        assertEq(MainnetController(p.ctx.controller).getOtcClaimWithRecharge(p.exchange), amount18);
        assertEq(MainnetController(p.ctx.controller).isOtcSwapReady(p.exchange),          true);

        // Step 3: Recharge the transfer rate limit and send again (resets OTC state)

        skip(1 days);

        deal(p.asset0, address(p.ctx.proxy), p.amount);
        deal(p.asset0, p.exchange,           0);

        vm.prank(p.ctx.relayer);
        MainnetController(p.ctx.controller).otcSend(p.exchange, p.asset0, p.amount);

        _assertOtcState({
            ctx           : p.ctx,
            exchange      : p.exchange,
            sent18        : amount18,
            sentTimestamp : block.timestamp,
            claimed18     : 0
        });

        // Step 4: Exchange returns one day of recharge under the sent amount, claim is not enough

        uint256 shortfall18     = (amount18 - threshold18) + rechargeRate * 1 days;
        uint256 returnAmountB   = (amount18 - shortfall18) * 10 ** IERC20Metadata(p.asset1).decimals() / 1e18;
        uint256 returnAmountB18 = returnAmountB * 1e18 / 10 ** IERC20Metadata(p.asset1).decimals();

        deal(p.asset1, address(p.ctx.proxy), 0);
        deal(p.asset1, p.exchange,           returnAmountB);

        vm.prank(p.exchange);
        asset1.safeTransfer(otcBuffer, returnAmountB);

        vm.prank(p.ctx.relayer);
        MainnetController(p.ctx.controller).otcClaim(p.exchange, p.asset1);

        assertEq(asset1.balanceOf(address(p.ctx.proxy)), returnAmountB);
        assertEq(asset1.balanceOf(address(otcBuffer)),   0);

        _assertOtcState({
            ctx           : p.ctx,
            exchange      : p.exchange,
            sent18        : amount18,
            sentTimestamp : block.timestamp,
            claimed18     : returnAmountB18
        });

        assertEq(MainnetController(p.ctx.controller).getOtcClaimWithRecharge(p.exchange), returnAmountB18);
        assertEq(MainnetController(p.ctx.controller).isOtcSwapReady(p.exchange),          false);

        // Step 5: Show the next swap is blocked by the unreturned slippage, not the rate limit

        skip(rateLimitData.maxAmount / rateLimitData.slope + 1); // Skip enough time to refill the rate limit but not enough to open the swap

        assertEq(p.ctx.rateLimits.getCurrentRateLimit(p.transferKey),            rateLimitData.maxAmount);
        assertEq(MainnetController(p.ctx.controller).isOtcSwapReady(p.exchange), false);

        vm.expectRevert("MC/last-swap-not-returned");
        vm.prank(p.ctx.relayer);
        MainnetController(p.ctx.controller).otcSend(p.exchange, p.asset1, returnAmountB);

        // Step 6: One day of recharge covers the shortfall, swap again without claiming

        skip(1 days);

        assertEq(MainnetController(p.ctx.controller).isOtcSwapReady(p.exchange), true);

        vm.prank(p.ctx.relayer);
        MainnetController(p.ctx.controller).otcSend(p.exchange, p.asset1, returnAmountB);

        assertEq(asset1.balanceOf(address(p.ctx.proxy)), 0);
        assertEq(asset1.balanceOf(p.exchange),           returnAmountB);

        assertEq(p.ctx.rateLimits.getCurrentRateLimit(p.transferKey), rateLimitData.maxAmount - returnAmountB18);

        _assertOtcState({
            ctx           : p.ctx,
            exchange      : p.exchange,
            sent18        : returnAmountB18,
            sentTimestamp : block.timestamp,
            claimed18     : 0
        });
    }

    function _testCurveSwapIntegration(CurveSwapE2ETestParams memory p) internal returns (bytes32[] memory usedRateLimitKeys) {
        usedRateLimitKeys = new bytes32[](1);
        usedRateLimitKeys[0] = p.swapKey;

        skip(10 days);  // Recharge rate limits

        // Check RateLimit
        _checkRateLimitValue(p.ctx, p.swapKey, 18);

        /******************************************************************/
        /*** Step 1: Test swap in one direction                         ***/
        /******************************************************************/

        bool startWithZeroForOne = _isCurveSwapPossible(p, p.asset0, p.asset1, 0, 1, p.swapAmount);

        bool startWithOneForZero = !startWithZeroForOne &&  _isCurveSwapPossible(p, p.asset1, p.asset0, 1, 0, p.swapAmount);

        if (startWithZeroForOne) {
            _testCurveSwap(p, p.asset0, p.asset1, 0, 1, p.swapAmount);
        } else if (startWithOneForZero) {
            _testCurveSwap(p, p.asset1, p.asset0, 1, 0, p.swapAmount);
        } else {
            revert("No swap possible");
        }

        /********************************************/
        /*** Step 2: Warp to recharge rate limits ***/
        /********************************************/

        skip(10 days);

        assertEq(p.ctx.rateLimits.getCurrentRateLimit(p.swapKey), p.ctx.rateLimits.getRateLimitData(p.swapKey).maxAmount);

        /**************************************************/
        /*** Step 3: Test swap in the other direction   ***/
        /**************************************************/

        bool isZeroToOnePossible = _isCurveSwapPossible(p, p.asset0, p.asset1, 0, 1, p.swapAmount);
        bool isOneToZeroPossible = _isCurveSwapPossible(p, p.asset1, p.asset0, 1, 0, p.swapAmount);

        // If the first swap was in the zero for one direction, try the one for zero direction.
        bool endWithOneForZero = startWithZeroForOne && isOneToZeroPossible;

        // If the first swap was in the one for zero direction, try the zero for one direction.
        bool endWithZeroForOne = startWithOneForZero && !endWithOneForZero && isZeroToOnePossible;

        if (endWithOneForZero) {
            _testCurveSwap(p, p.asset1, p.asset0, 1, 0, p.swapAmount);
        } else if (endWithZeroForOne) {
            _testCurveSwap(p, p.asset0, p.asset1, 0, 1, p.swapAmount);
        }
        else {
            if (isZeroToOnePossible) {
                _testCurveSwap(p, p.asset0, p.asset1, 0, 1, p.swapAmount);
            } else if (isOneToZeroPossible) {
                _testCurveSwap(p, p.asset1, p.asset0, 1, 0, p.swapAmount);
            } else {
                revert("No swap possible");
            }
        }

        /********************************************/
        /*** Step 4: Warp to recharge rate limits ***/
        /********************************************/

        skip(10 days);

        assertEq(p.ctx.rateLimits.getCurrentRateLimit(p.swapKey), p.ctx.rateLimits.getRateLimitData(p.swapKey).maxAmount);
    }

    function _testCurveSwap(
        CurveSwapE2ETestParams memory p,
        address                       tokenIn,
        address                       tokenOut,
        uint128                       inputIndex,
        uint128                       outputIndex,
        uint256                       swapAmount
    ) internal {
        uint256[] memory rates = ICurvePoolLike(p.pool).stored_rates();

        uint256 maxSlippage = MainnetController(p.ctx.controller).maxSlippages(p.pool);

        swapAmount = _fromNormalizedAmount(tokenIn, swapAmount);

        uint256 minAmountOut = swapAmount * rates[inputIndex] * maxSlippage / rates[outputIndex] / 1e18;
        uint256 swapLimit    = p.ctx.rateLimits.getCurrentRateLimit(p.swapKey);
        uint256 swapValue    = swapAmount * rates[inputIndex] / 1e18;

        deal(address(tokenIn),  address(p.ctx.proxy), swapAmount);
        deal(address(tokenOut), address(p.ctx.proxy), 0); // Make easier assertions

        vm.prank(p.ctx.relayer);
        uint256 amountOut = MainnetController(p.ctx.controller).swapCurve(p.pool, inputIndex, outputIndex, swapAmount, minAmountOut);

        assertEq(IERC20(tokenIn).balanceOf(address(p.ctx.proxy)),  0);
        assertGe(IERC20(tokenOut).balanceOf(address(p.ctx.proxy)), minAmountOut);
        assertEq(IERC20(tokenOut).balanceOf(address(p.ctx.proxy)), amountOut);

        assertEq(p.ctx.rateLimits.getCurrentRateLimit(p.swapKey), swapLimit - swapValue);
    }

    function _isCurveSwapPossible(
        CurveSwapE2ETestParams memory p,
        address                       tokenIn,
        address                       tokenOut,
        uint128                       inputIndex,
        uint128                       outputIndex,
        uint256                       swapAmount
    ) internal returns (bool) {
        uint256[] memory rates = ICurvePoolLike(p.pool).stored_rates();

        uint256 maxSlippage = MainnetController(p.ctx.controller).maxSlippages(p.pool);

        // Get quote for a swap.
        uint256 amountIn     = _fromNormalizedAmount(tokenIn, swapAmount);
        uint256 amountOut    = _getCurveSwapAmountOut(p.pool, inputIndex, outputIndex, amountIn);
        uint256 minAmountOut = amountIn * rates[inputIndex] * maxSlippage / rates[outputIndex] / 1e18;

        return amountOut >= minAmountOut;
    }

    function _getCurveSwapAmountOut(address pool, uint128 inputIndex, uint128 outputIndex, uint256 amountIn)
        internal returns (uint256)
    {
        return ICurvePoolLike(pool).get_dy(int128(inputIndex), int128(outputIndex), amountIn);
    }

    function _testUniswapV4LPIntegration(UniswapV4LPE2ETestParams memory p) internal returns (bytes32[] memory usedRateLimitKeys) {
        usedRateLimitKeys = new bytes32[](2);
        usedRateLimitKeys[0] = p.depositKey;
        usedRateLimitKeys[1] = p.withdrawKey;

        skip(10 days);  // Recharge rate limits

        UniswapV4E2ETestVars memory v;

        PoolKey memory poolKey = IPositionManagerLike(UniswapV4Lib._POSITION_MANAGER).poolKeys(bytes25(p.poolId));

        ( v.tickLower, v.tickUpper, v.maxTickSpacing ) = MainnetController(p.ctx.controller).uniswapV4TickLimits(p.poolId);

        int24 middleTick = (v.tickLower + v.tickUpper) / 2;

        v.tickLower = int24(middleTick - int32(uint32(v.maxTickSpacing)) / 2);
        v.tickUpper = int24(middleTick + int32(uint32(v.maxTickSpacing)) / 2);

        // Figure out how much of each asset is needed for some nominal liquidity amount of 1e18.
        ( uint256 amount0, uint256 amount1 ) = _quoteLiquidity(p.poolId, v.tickLower, v.tickUpper, 1e18);

        uint256 totalAmounts = _toNormalizedAmount(p.asset0, amount0) + _toNormalizedAmount(p.asset1, amount1);

        // Scale the actual liquidity amount given how much higher or lower the total amount is than `p.depositAmount`.
        v.liquidityAmount = uint128(1e18 * p.depositAmount / totalAmounts);

        // Scale the deposit amounts given how much higher or lower the total amount is than `p.depositAmount`.
        ( v.depositAmount0, v.depositAmount1 ) = _quoteLiquidity(p.poolId, v.tickLower, v.tickUpper, v.liquidityAmount);

        // TODO: Consider adding this buffer to `_quoteLiquidity`.
        v.depositAmount0 += 1;
        v.depositAmount1 += 1;

        v.totalDepositValue =
            _toNormalizedAmount(p.asset0, v.depositAmount0) +
            _toNormalizedAmount(p.asset1, v.depositAmount1);

        deal(address(p.asset0), address(p.ctx.proxy), v.depositAmount0);
        deal(address(p.asset1), address(p.ctx.proxy), v.depositAmount1);

        v.depositLimit  = p.ctx.rateLimits.getCurrentRateLimit(p.depositKey);
        v.withdrawLimit = p.ctx.rateLimits.getCurrentRateLimit(p.withdrawKey);

        // Uniswap V4 deposit rate limit should not be unlimited
        assertTrue(v.depositLimit  != type(uint256).max);

        _checkRateLimitValue(p.ctx, p.depositKey,  18);
        _checkRateLimitValue(p.ctx, p.withdrawKey, 18);

        /****************************************************/
        /*** Step 1: Deposit and check resulting position ***/
        /****************************************************/

        assertEq(IERC20(p.asset0).balanceOf(address(p.ctx.proxy)), v.depositAmount0);
        assertEq(IERC20(p.asset1).balanceOf(address(p.ctx.proxy)), v.depositAmount1);

        vm.prank(p.ctx.relayer);
        _mintUniswapV4Position({
             controller : p.ctx.controller,
             poolId     : p.poolId,
             tickLower  : v.tickLower,
             tickUpper  : v.tickUpper,
             liquidity  : v.liquidityAmount,
             amount0Max : v.depositAmount0,
             amount1Max : v.depositAmount1
        });

        v.tokenId = IPositionManagerLike(UniswapV4Lib._POSITION_MANAGER).nextTokenId() - 1;

        assertEq(IPositionManagerLike(UniswapV4Lib._POSITION_MANAGER).ownerOf(v.tokenId), address(p.ctx.proxy));

        assertEq(IPositionManagerLike(UniswapV4Lib._POSITION_MANAGER).getPositionLiquidity(v.tokenId), v.liquidityAmount);

        assertApproxEqAbs(
            p.ctx.rateLimits.getCurrentRateLimit(p.depositKey),
            v.depositLimit - v.totalDepositValue,
            _toNormalizedAmount(p.asset0, 1) + _toNormalizedAmount(p.asset1, 1)
        );

        assertApproxEqAbs(IERC20(p.asset0).balanceOf(address(p.ctx.proxy)), 0, 1);
        assertApproxEqAbs(IERC20(p.asset1).balanceOf(address(p.ctx.proxy)), 0, 1);

        /***************************************************************/
        /*** Step 2: Increase liquidity and check resulting position ***/
        /***************************************************************/

        deal(address(p.asset0), address(p.ctx.proxy), v.depositAmount0);
        deal(address(p.asset1), address(p.ctx.proxy), v.depositAmount1);

        assertEq(IERC20(p.asset0).balanceOf(address(p.ctx.proxy)), v.depositAmount0);
        assertEq(IERC20(p.asset1).balanceOf(address(p.ctx.proxy)), v.depositAmount1);

        vm.prank(p.ctx.relayer);
        _increaseLiquidityUniswapV4({
            controller        : p.ctx.controller,
            poolId            : p.poolId,
            tokenId           : v.tokenId,
            liquidityIncrease : v.liquidityAmount,
            amount0Max        : v.depositAmount0,
            amount1Max        : v.depositAmount1
        });

        assertEq(IPositionManagerLike(UniswapV4Lib._POSITION_MANAGER).getPositionLiquidity(v.tokenId), v.liquidityAmount * 2);

        assertApproxEqAbs(
            p.ctx.rateLimits.getCurrentRateLimit(p.depositKey),
            v.depositLimit - v.totalDepositValue * 2,
            _toNormalizedAmount(p.asset0, 2) + _toNormalizedAmount(p.asset1, 2)
        );

        assertApproxEqAbs(IERC20(p.asset0).balanceOf(address(p.ctx.proxy)), 0, 1);
        assertApproxEqAbs(IERC20(p.asset1).balanceOf(address(p.ctx.proxy)), 0, 1);

        /**************************************************************************************/
        /*** Step 3: Withdraw and check resulting position, ensuring appropriate withdrawal ***/
        /**************************************************************************************/

        v.withdrawAmount0 = v.depositAmount0 * 2;
        v.withdrawAmount1 = v.depositAmount1 * 2;

        vm.prank(p.ctx.relayer);
        _decreaseLiquidityUniswapV4({
            controller        : p.ctx.controller,
            poolId            : p.poolId,
            tokenId           : v.tokenId,
            liquidityDecrease : v.liquidityAmount * 2,
            amount0Min        : 0,
            amount1Min        : 0
        });

        assertApproxEqAbs(IERC20(p.asset0).balanceOf(address(p.ctx.proxy)), v.withdrawAmount0, 2);
        assertApproxEqAbs(IERC20(p.asset1).balanceOf(address(p.ctx.proxy)), v.withdrawAmount1, 2);

        v.totalWithdrawnValue = _toNormalizedAmount(p.asset0, v.withdrawAmount0) + _toNormalizedAmount(p.asset1, v.withdrawAmount1);

        uint256 totalError = _toNormalizedAmount(p.asset0, 2) + _toNormalizedAmount(p.asset1, 2);

        // Ensure that value withdrawn is of by 2 (1 for each amount's rounding error) when compared to the deposited value.
        assertApproxEqAbs(v.totalWithdrawnValue, v.totalDepositValue * 2, 2);

        assertEq(IPositionManagerLike(UniswapV4Lib._POSITION_MANAGER).getPositionLiquidity(v.tokenId), 0);

        if (v.withdrawLimit != type(uint256).max) {
            assertApproxEqAbs(p.ctx.rateLimits.getCurrentRateLimit(p.withdrawKey), v.withdrawLimit - v.totalWithdrawnValue, totalError);
        }

        /************************************/
        /*** Step 4: Recharge rate limits ***/
        /************************************/

        skip(10 days);

        assertGt(p.ctx.rateLimits.getCurrentRateLimit(p.withdrawKey), v.withdrawLimit - v.totalWithdrawnValue);
        assertEq(p.ctx.rateLimits.getCurrentRateLimit(p.withdrawKey), p.ctx.rateLimits.getRateLimitData(p.withdrawKey).maxAmount);

        assertGt(p.ctx.rateLimits.getCurrentRateLimit(p.depositKey), v.depositLimit - v.totalDepositValue * 2);
        assertEq(p.ctx.rateLimits.getCurrentRateLimit(p.depositKey), p.ctx.rateLimits.getRateLimitData(p.depositKey).maxAmount);
    }

    function _mintUniswapV4Position(
        address controller,
        bytes32 poolId,
        int24   tickLower,
        int24   tickUpper,
        uint128 liquidity,
        uint256 amount0Max,
        uint256 amount1Max
    ) internal {
        IMainnetControllerLike(controller).mintPositionUniswapV4({
            poolId     : poolId,
            tickLower  : tickLower,
            tickUpper  : tickUpper,
            liquidity  : liquidity,
            amount0Max : uint128(amount0Max),
            amount1Max : uint128(amount1Max)
        });
    }

    function _increaseLiquidityUniswapV4(
        address controller,
        bytes32 poolId,
        uint256 tokenId,
        uint128 liquidityIncrease,
        uint256 amount0Max,
        uint256 amount1Max
    ) internal {
        IMainnetControllerLike(controller).increaseLiquidityUniswapV4({
            poolId            : poolId,
            tokenId           : tokenId,
            liquidityIncrease : liquidityIncrease,
            amount0Max        : uint128(amount0Max),
            amount1Max        : uint128(amount1Max)
        });
    }

    function _decreaseLiquidityUniswapV4(
        address controller,
        bytes32 poolId,
        uint256 tokenId,
        uint128 liquidityDecrease,
        uint256 amount0Min,
        uint256 amount1Min
    ) internal {
        IMainnetControllerLike(controller).decreaseLiquidityUniswapV4({
            poolId            : poolId,
            tokenId           : tokenId,
            liquidityDecrease : liquidityDecrease,
            amount0Min        : uint128(amount0Min),
            amount1Min        : uint128(amount1Min)
        });
    }

    function _seedUniswapV4Liquidity(UniswapV4SwapE2ETestParams memory p) internal {
        (
            int24  tickLowerMin,
            int24  tickUpperMax,
            uint24 maxTickSpacing
        ) = MainnetController(p.ctx.controller).uniswapV4TickLimits(p.poolId);

        int24 middleTick = (tickLowerMin + tickUpperMax) / 2;
        int24 tickLower = int24(middleTick - int32(uint32(maxTickSpacing)) / 2);
        int24 tickUpper = int24(middleTick + int32(uint32(maxTickSpacing)) / 2);

        // Figure out how much of each asset is needed for some nominal liquidity amount of 1e18.
        ( uint256 amount0, uint256 amount1 ) = _quoteLiquidity(p.poolId, tickLower, tickUpper, 1e18);

        uint256 totalAmounts = _toNormalizedAmount(p.asset0, amount0) + _toNormalizedAmount(p.asset1, amount1);

        // Scale the actual liquidity amount given how much higher or lower the total amount is than `p.depositAmount`.
        uint128 liquidityAmount = uint128(uint256(1e18) * p.seedLiquidity / totalAmounts);

        // Scale the deposit amounts given how much higher or lower the total amount is than `p.depositAmount`.
        ( amount0, amount1 ) = _quoteLiquidity(p.poolId, tickLower, tickUpper, liquidityAmount);

        deal(address(p.asset0), address(p.ctx.proxy), amount0 + 1);
        deal(address(p.asset1), address(p.ctx.proxy), amount1 + 1);

        vm.prank(p.ctx.relayer);
        _mintUniswapV4Position({
            controller : p.ctx.controller,
            poolId     : p.poolId,
            tickLower  : tickLower,
            tickUpper  : tickUpper,
            liquidity  : liquidityAmount,
            amount0Max : uint128(amount0 + 1),
            amount1Max : uint128(amount1 + 1)
        });
    }

    function _testUniswapV4SwapIntegration(UniswapV4SwapE2ETestParams memory p) internal returns (bytes32[] memory usedRateLimitKeys) {
        usedRateLimitKeys = new bytes32[](1);
        usedRateLimitKeys[0] = p.swapKey;

        skip(10 days);  // Recharge rate limits

        /****************************************/
        /*** Step 1: Seed liquidity if needed ***/
        /****************************************/

        if (p.seedLiquidity > 0) {
            _seedUniswapV4Liquidity(p); // Add liquidity to the pool as it is considered illiquid (TODO: Remove)
        }

        /*********************************/
        /*** Step 2: Prepare for swaps ***/
        /*********************************/

        _checkRateLimitValue(p.ctx, p.swapKey, 18);

        /********************************************/
        /*** Step 3: Test a swap in one direction ***/
        /********************************************/

        bool startWithZeroForOne = _isUniswapV4SwapPossible(p, p.asset0, p.asset1, p.swapAmount);

        // If the swap is not possible in the zero for one direction, try the one for zero direction.
        bool startWithOneForZero = !startWithZeroForOne && _isUniswapV4SwapPossible(p, p.asset1, p.asset0, p.swapAmount);

        if (startWithZeroForOne) {
            _testUniswapV4Swap(p, p.asset0, p.asset1, p.swapAmount);
        } else if (startWithOneForZero) {
            _testUniswapV4Swap(p, p.asset1, p.asset0, p.swapAmount);
        } else {
            revert("No swap possible");
        }

        /**************************************************************/
        /*** Step 4: Test waiting enough for rate limit to recharge ***/
        /**************************************************************/

        skip(10 days);

        assertEq(p.ctx.rateLimits.getCurrentRateLimit(p.swapKey), p.ctx.rateLimits.getRateLimitData(p.swapKey).maxAmount);

        /**************************************************/
        /*** Step 5: Test a swap in the other direction ***/
        /**************************************************/

        // If the first swap was in the zero for one direction, try the one for zero direction.
        bool endWithOneForZero = startWithZeroForOne && _isUniswapV4SwapPossible(p, p.asset1, p.asset0, p.swapAmount);

        // If the first swap was in the one for zero direction, try the zero for one direction.
        bool endWithZeroForOne = startWithOneForZero && !endWithOneForZero && _isUniswapV4SwapPossible(p, p.asset0, p.asset1, p.swapAmount);

        if (endWithOneForZero) {
            _testUniswapV4Swap(p, p.asset1, p.asset0, p.swapAmount);
        } else if (endWithZeroForOne) {
            _testUniswapV4Swap(p, p.asset0, p.asset1, p.swapAmount);
        }

        /**************************************************************/
        /*** Step 6: Test waiting enough for rate limit to recharge ***/
        /**************************************************************/

        skip(10 days);

        assertEq(p.ctx.rateLimits.getCurrentRateLimit(p.swapKey), p.ctx.rateLimits.getRateLimitData(p.swapKey).maxAmount);
    }

    function _isUniswapV4SwapPossible(
        UniswapV4SwapE2ETestParams memory p,
        address                           tokenIn,
        address                           tokenOut,
        uint256                           swapAmount
    ) internal returns (bool possible) {
        uint256 maxSlippage = MainnetController(p.ctx.controller).maxSlippages(address(uint160(uint256(p.poolId))));

        // Get quote for a swap.
        uint256 amountIn  = _fromNormalizedAmount(tokenIn, swapAmount);
        uint128 amountOut = _getSwapAmountOut(p.poolId, tokenIn, uint128(amountIn));

        // If the price in this direction is greater than the "max slippage", then the swap is possible.
        return _toNormalizedAmount(tokenOut, uint256(amountOut)) * 1e18 > swapAmount * maxSlippage;
    }

    function _testUniswapV4Swap(
        UniswapV4SwapE2ETestParams memory p,
        address                           tokenIn,
        address                           tokenOut,
        uint256                           swapAmount
    ) internal returns (uint256 amountOut) {
        uint256 amountIn          = _fromNormalizedAmount(tokenIn, swapAmount);
        uint128 expectedAmountOut = _getSwapAmountOut(p.poolId, tokenIn, uint128(amountIn));

        deal(tokenIn,  address(p.ctx.proxy), amountIn);
        deal(tokenOut, address(p.ctx.proxy), 0);  // Make easier assertions

        uint256 swapLimit = p.ctx.rateLimits.getCurrentRateLimit(p.swapKey);

        vm.prank(p.ctx.relayer);
        MainnetController(p.ctx.controller).swapUniswapV4({
            poolId       : p.poolId,
            tokenIn      : tokenIn,
            amountIn     : uint128(amountIn),
            amountOutMin : uint128(expectedAmountOut)
        });

        amountOut = IERC20(tokenOut).balanceOf(address(p.ctx.proxy));

        assertEq(IERC20(tokenIn).balanceOf(address(p.ctx.proxy)), 0);
        assertGe(amountOut,                                       expectedAmountOut);

        assertEq(p.ctx.rateLimits.getCurrentRateLimit(p.swapKey), swapLimit - swapAmount);
    }

    function _testPSMIntegration(PSMSwapE2ETestParams memory p) internal returns (bytes32[] memory usedRateLimitKeys) {
        usedRateLimitKeys = new bytes32[](1);
        usedRateLimitKeys[0] = p.swapKey;

        skip(10 days);  // Recharge rate limits (TODO: Remove all of these uniformly)

        IERC20 usdc = IERC20(Ethereum.USDC);
        IERC20 usds = IERC20(Ethereum.USDS);

        address pocket = IPSMLike(p.psm).pocket();

        uint256 usdsSwapAmount = p.swapAmount * 1e12;  // Convert USDC to USDS

        deal(address(usds), address(p.ctx.proxy), usdsSwapAmount);  // 2 swaps will be done

        uint256 swapToUsdcLimit = p.ctx.rateLimits.getCurrentRateLimit(p.swapKey);

        assertNotEq(swapToUsdcLimit, type(uint256).max);

        /********************************/
        /*** Step 1: Check rate limit ***/
        /********************************/

        _checkRateLimitValue(p.ctx, p.swapKey, 6);

        vm.prank(p.ctx.relayer);
        vm.expectRevert("RateLimits/rate-limit-exceeded");
        MainnetController(p.ctx.controller).swapUSDSToUSDC(swapToUsdcLimit + 1);

        /**************************************************************/
        /*** Step 2: Swap USDS to USDC and check resulting position ***/
        /**************************************************************/

        uint256 psmUsdcBalance   = usdc.balanceOf(pocket);
        uint256 proxyUsdcBalance = usdc.balanceOf(address(p.ctx.proxy));
        uint256 usdsTotalSupply  = usds.totalSupply();

        assertEq(usdc.balanceOf(address(pocket)),      psmUsdcBalance);
        assertEq(usdc.balanceOf(address(p.ctx.proxy)), proxyUsdcBalance);

        assertEq(usds.totalSupply(),                   usdsTotalSupply);
        assertEq(usds.balanceOf(address(p.ctx.proxy)), usdsSwapAmount);  // Set by deal

        assertEq(p.ctx.rateLimits.getCurrentRateLimit(p.swapKey), swapToUsdcLimit);

        vm.prank(p.ctx.relayer);
        MainnetController(p.ctx.controller).swapUSDSToUSDC(p.swapAmount);  // Use USDC precision

        assertEq(usdc.balanceOf(address(pocket)),      psmUsdcBalance   - p.swapAmount);
        assertEq(usdc.balanceOf(address(p.ctx.proxy)), proxyUsdcBalance + p.swapAmount);

        assertEq(usds.totalSupply(),                   usdsTotalSupply - usdsSwapAmount);
        assertEq(usds.balanceOf(address(p.ctx.proxy)), 0);

        assertEq(p.ctx.rateLimits.getCurrentRateLimit(p.swapKey), swapToUsdcLimit - p.swapAmount);

        /********************************************************/
        /*** Step 3: Warp to recharge rate limits, not to max ***/
        /********************************************************/

        skip(10 minutes);

        uint256 newSwapToUsdcLimit = p.ctx.rateLimits.getCurrentRateLimit(p.swapKey);

        assertGt(newSwapToUsdcLimit, swapToUsdcLimit - p.swapAmount);

        /***************************************************************************************/
        /*** Step 4: Swap 10% of the USDC to USDS and check that the rate limit is increased ***/
        /***************************************************************************************/

        psmUsdcBalance   = usdc.balanceOf(pocket);
        proxyUsdcBalance = usdc.balanceOf(address(p.ctx.proxy));
        usdsTotalSupply  = usds.totalSupply();

        // Do a 10% swap to increase the rate limit without hitting the max
        p.swapAmount   = p.swapAmount / 10;
        usdsSwapAmount = usdsSwapAmount / 10;

        assertEq(usdc.balanceOf(address(pocket)),      psmUsdcBalance);
        assertEq(usdc.balanceOf(address(p.ctx.proxy)), proxyUsdcBalance);

        assertEq(usds.totalSupply(),                   usdsTotalSupply);
        assertEq(usds.balanceOf(address(p.ctx.proxy)), 0);

        assertEq(p.ctx.rateLimits.getCurrentRateLimit(p.swapKey), newSwapToUsdcLimit);

        vm.prank(p.ctx.relayer);
        MainnetController(p.ctx.controller).swapUSDCToUSDS(p.swapAmount);

        assertEq(usdc.balanceOf(address(pocket)),      psmUsdcBalance   + p.swapAmount);
        assertEq(usdc.balanceOf(address(p.ctx.proxy)), proxyUsdcBalance - p.swapAmount);

        assertEq(usds.totalSupply(),                   usdsTotalSupply + usdsSwapAmount);
        assertEq(usds.balanceOf(address(p.ctx.proxy)), usdsSwapAmount);

        assertEq(p.ctx.rateLimits.getCurrentRateLimit(p.swapKey), newSwapToUsdcLimit + p.swapAmount);

        /**************************************************/
        /*** Step 5: Warp to recharge rate limits fully ***/
        /**************************************************/

        skip(10 days);

        assertGt(p.ctx.rateLimits.getCurrentRateLimit(p.swapKey), newSwapToUsdcLimit + p.swapAmount);
        assertEq(p.ctx.rateLimits.getCurrentRateLimit(p.swapKey), p.ctx.rateLimits.getRateLimitData(p.swapKey).maxAmount);
    }

    function _testFarmIntegration(FarmE2ETestParams memory p) internal returns (bytes32[] memory usedRateLimitKeys) {
        usedRateLimitKeys = new bytes32[](2);
        usedRateLimitKeys[0] = p.depositKey;
        usedRateLimitKeys[1] = p.withdrawKey;

        IERC20 stakingToken = IERC20(IFarmLike(p.farm).stakingToken());
        IERC20 rewardsToken = IERC20(IFarmLike(p.farm).rewardsToken());

        deal(address(stakingToken), address(p.ctx.proxy), p.depositAmount);

        uint256 depositLimit  = p.ctx.rateLimits.getCurrentRateLimit(p.depositKey);
        uint256 withdrawLimit = p.ctx.rateLimits.getCurrentRateLimit(p.withdrawKey);

        // Assert all withdrawals are unlimited
        assertEq(withdrawLimit, type(uint256).max);

        /********************************/
        /*** Step 1: Check rate limit ***/
        /********************************/

        uint256 decimals = IERC20Metadata(address(stakingToken)).decimals();

        _checkRateLimitValue(p.ctx, p.depositKey,  decimals);
        _checkRateLimitValue(p.ctx, p.withdrawKey, decimals);

        vm.prank(p.ctx.relayer);
        vm.expectRevert("RateLimits/rate-limit-exceeded");
        MainnetController(p.ctx.controller).depositToFarm(p.farm, depositLimit + 1);

        /****************************************************/
        /*** Step 2: Deposit and check resulting position ***/
        /****************************************************/

        uint256 farmStakingTokenBalance  = stakingToken.balanceOf(p.farm);
        uint256 farmRewardsTokenBalance  = rewardsToken.balanceOf(p.farm);
        uint256 proxyRewardsTokenBalance = rewardsToken.balanceOf(address(p.ctx.proxy));

        assertEq(stakingToken.balanceOf(address(p.ctx.proxy)), p.depositAmount);  // Set by deal
        assertEq(stakingToken.balanceOf(p.farm),               farmStakingTokenBalance);

        assertEq(rewardsToken.balanceOf(p.farm),               farmRewardsTokenBalance);
        assertEq(rewardsToken.balanceOf(address(p.ctx.proxy)), proxyRewardsTokenBalance);

        assertEq(p.ctx.rateLimits.getCurrentRateLimit(p.depositKey), depositLimit);

        vm.prank(p.ctx.relayer);
        MainnetController(p.ctx.controller).depositToFarm(p.farm, p.depositAmount);

        assertEq(p.ctx.rateLimits.getCurrentRateLimit(p.depositKey), depositLimit - p.depositAmount);

        assertEq(stakingToken.balanceOf(address(p.ctx.proxy)), 0);
        assertEq(stakingToken.balanceOf(p.farm),               farmStakingTokenBalance + p.depositAmount);

        assertEq(rewardsToken.balanceOf(p.farm),               farmRewardsTokenBalance);
        assertEq(rewardsToken.balanceOf(address(p.ctx.proxy)), proxyRewardsTokenBalance);

        assertEq(p.ctx.rateLimits.getCurrentRateLimit(p.depositKey), depositLimit - p.depositAmount);

        /*************************************************/
        /*** Step 3: Warp to check rate limit recharge ***/
        /*************************************************/

        vm.warp(block.timestamp + 30 days);

        // Assert rate limit recharge
        assertGt(p.ctx.rateLimits.getCurrentRateLimit(p.depositKey), depositLimit - p.depositAmount);
        assertEq(p.ctx.rateLimits.getCurrentRateLimit(p.depositKey), p.ctx.rateLimits.getRateLimitData(p.depositKey).maxAmount);

        /********************************************************************************************************/
        /*** Step 4: Withdraw and check resulting position, ensuring value accrual and appropriate withdrawal ***/
        /********************************************************************************************************/

        farmStakingTokenBalance  = stakingToken.balanceOf(p.farm);
        farmRewardsTokenBalance  = rewardsToken.balanceOf(p.farm);
        proxyRewardsTokenBalance = rewardsToken.balanceOf(address(p.ctx.proxy));

        assertEq(stakingToken.balanceOf(address(p.ctx.proxy)), 0);
        assertEq(stakingToken.balanceOf(p.farm),               farmStakingTokenBalance);

        assertEq(rewardsToken.balanceOf(p.farm),               farmRewardsTokenBalance);
        assertEq(rewardsToken.balanceOf(address(p.ctx.proxy)), proxyRewardsTokenBalance);

        uint256 earned = IFarmLike(p.farm).earned(address(p.ctx.proxy));

        assertGe(earned, 0);

        vm.prank(p.ctx.relayer);
        MainnetController(p.ctx.controller).withdrawFromFarm(p.farm, p.depositAmount);

        assertEq(stakingToken.balanceOf(address(p.ctx.proxy)), p.depositAmount);
        assertEq(stakingToken.balanceOf(p.farm),               farmStakingTokenBalance - p.depositAmount);

        assertEq(rewardsToken.balanceOf(p.farm),               farmRewardsTokenBalance  - earned);
        assertEq(rewardsToken.balanceOf(address(p.ctx.proxy)), proxyRewardsTokenBalance + earned);
    }

    function _testCoreIntegration(CoreE2ETestParams memory p) internal returns (bytes32[] memory usedRateLimitKeys) {
        usedRateLimitKeys = new bytes32[](1);
        usedRateLimitKeys[0] = p.mintKey;

        IERC20 usds = IERC20(Ethereum.USDS);

        require(p.mintAmount > p.burnAmount, "Invalid burn amount");

        uint256 totalSupply      = usds.totalSupply();
        uint256 usdsProxyBalance = usds.balanceOf(address(p.ctx.proxy));

        uint256 mintLimit = p.ctx.rateLimits.getCurrentRateLimit(p.mintKey);

        /*************************************/
        /*** Step 1: Check mint rate limit ***/
        /*************************************/

        _checkRateLimitValue(p.ctx, p.mintKey, 18);

        vm.prank(p.ctx.relayer);
        vm.expectRevert("RateLimits/rate-limit-exceeded");
        MainnetController(p.ctx.controller).mintUSDS(mintLimit + 1);

        /*************************/
        /*** Step 2: Mint USDS ***/
        /*************************/

        assertEq(usds.totalSupply(),                   totalSupply);
        assertEq(usds.balanceOf(address(p.ctx.proxy)), usdsProxyBalance);

        assertEq(p.ctx.rateLimits.getCurrentRateLimit(p.mintKey), mintLimit);

        vm.prank(p.ctx.relayer);
        MainnetController(p.ctx.controller).mintUSDS(p.mintAmount);

        assertEq(usds.totalSupply(),                   totalSupply      + p.mintAmount);
        assertEq(usds.balanceOf(address(p.ctx.proxy)), usdsProxyBalance + p.mintAmount);

        assertEq(p.ctx.rateLimits.getCurrentRateLimit(p.mintKey), mintLimit - p.mintAmount);

        /*************************/
        /*** Step 3: Burn USDS ***/
        /*************************/

        vm.prank(p.ctx.relayer);
        MainnetController(p.ctx.controller).burnUSDS(p.burnAmount);

        assertEq(usds.totalSupply(),                   totalSupply      + p.mintAmount - p.burnAmount);
        assertEq(usds.balanceOf(address(p.ctx.proxy)), usdsProxyBalance + p.mintAmount - p.burnAmount);

        assertEq(p.ctx.rateLimits.getCurrentRateLimit(p.mintKey), mintLimit - p.mintAmount + p.burnAmount);

        /**************************************************/
        /*** Step 4: Warp and recharge all rate limits ***/
        /**************************************************/

        skip(10 days);

        assertGt(p.ctx.rateLimits.getCurrentRateLimit(p.mintKey), mintLimit - p.mintAmount + p.burnAmount);
        assertEq(p.ctx.rateLimits.getCurrentRateLimit(p.mintKey), p.ctx.rateLimits.getRateLimitData(p.mintKey).maxAmount);
    }

    function _testLayerZeroTransferIntegration(LayerZeroTransferE2ETestParams memory p) internal returns (bytes32[] memory usedRateLimitKeys) {
        usedRateLimitKeys = new bytes32[](1);
        usedRateLimitKeys[0] = p.transferKey;

        _runLayerZeroTransferE2E(p);
    }

    function _runLayerZeroTransferE2E(LayerZeroTransferE2ETestParams memory p) internal {
        chainData[p.sourceChainId].domain.selectFork();

        // `p.ctx` is the caller's context for the source chain: after a controller upgrade it holds the new
        // controller, which `_getSparkLiquidityLayerContext(p.sourceChainId)` (pre-execution) would not.
        MainnetController controller = MainnetController(p.ctx.controller);

        skip(10 days);  // Recharge rate limits

        uint256 sourceTimestamp = block.timestamp;

        IERC20 asset = IERC20(ILayerZero(p.oftAddress).token());

        uint256 transferLimit = p.ctx.rateLimits.getCurrentRateLimit(p.transferKey);

        // Drain stale PacketSent logs (e.g. from a previous run of this integration whose bridge
        // cursor was rolled back by the snapshot/revert in _runSLLE2ETests) so that only the
        // packet sent below gets relayed.
        _drainLZPendingPackets(p.destinationChainId);

        chainData[p.destinationChainId].domain.selectFork();

        // Snapshot the destination fork: state changes made there (delivered packets, helper
        // contract deployments) are not covered by the source-fork snapshot in _runSLLE2ETests
        // and would otherwise poison a second run of this integration (pre and post execution).
        uint256 destinationSnapshot = vm.snapshot();

        uint256 destinationBalanceBefore = IERC20(p.destinationAsset).balanceOf(p.destinationReceiver);

        chainData[p.sourceChainId].domain.selectFork();

        deal(address(asset), address(p.ctx.proxy), p.transferAmount);
        deal(p.ctx.relayer, 1 ether);  // For LayerZero fees

        /********************************/
        /*** Step 1: Check rate limit ***/
        /********************************/

        _checkRateLimitValue(p.ctx, p.transferKey, IERC20Metadata(address(asset)).decimals());

        /*****************************************************/
        /*** Step 2: Transfer and check source-chain state ***/
        /*****************************************************/

        bytes memory options = OptionsBuilder.newOptions().addExecutorLzReceiveOption(200_000, 0);
        SendParam memory sendParams = SendParam({
            dstEid       : p.destinationEndpointId,
            to           : controller.layerZeroRecipients(p.destinationEndpointId),
            amountLD     : p.transferAmount,
            minAmountLD  : p.transferAmount,
            extraOptions : options,
            composeMsg   : "",
            oftCmd       : ""
        });
        MessagingFee memory fee = ILayerZero(p.oftAddress).quoteSend(sendParams, false);

        assertEq(asset.balanceOf(address(p.ctx.proxy)),               p.transferAmount);
        assertEq(p.ctx.rateLimits.getCurrentRateLimit(p.transferKey), transferLimit);

        uint64 sentNonce = ILZEndpointExtended(LZ_ENDPOINT).outboundNonce(
            p.oftAddress,
            p.destinationEndpointId,
            bytes32(uint256(uint160(p.destinationOftAddress)))
        ) + 1;

        vm.prank(p.ctx.relayer);
        controller.transferTokenLayerZero{value: fee.nativeFee}(
            p.oftAddress,
            p.transferAmount,
            p.destinationEndpointId
        );

        assertEq(asset.balanceOf(address(p.ctx.proxy)), 0);

        if (transferLimit == type(uint256).max) {
            assertEq(p.ctx.rateLimits.getCurrentRateLimit(p.transferKey), transferLimit);
        } else {
            assertEq(p.ctx.rateLimits.getCurrentRateLimit(p.transferKey), transferLimit - p.transferAmount);
        }

        /****************************************************************/
        /*** Step 3: Relay message to destination and verify arrival  ***/
        /****************************************************************/

        chainData[p.destinationChainId].domain.selectFork();

        if (ILZEndpointExtended(LZ_ENDPOINT).lazyInboundNonce(p.destinationOftAddress, p.sourceEndpointId, bytes32(uint256(uint160(p.oftAddress)))) >= sentNonce) {
            // The destination fork is ahead of the source fork on this pathway (fork block
            // timestamp skew): the nonce just sent was already delivered on the destination
            // fork, so the packet cannot be verified there. Skip destination-side assertions.
            console2.log("Skipping LZ destination delivery (destination fork ahead of source) for", p.oftAddress);
        } else {
            // Skip any in-flight nonces from the fork state that haven't been relayed yet
            _skipLZPendingNonces(
                p.destinationOftAddress,
                p.sourceEndpointId,
                bytes32(uint256(uint160(p.oftAddress))),
                sentNonce
            );

            assertEq(IERC20(p.destinationAsset).balanceOf(p.destinationReceiver), destinationBalanceBefore);

            chainData[p.sourceChainId].domain.selectFork();

            Bridge storage bridge = _getLZBridge(p.destinationChainId);

            LZBridgeTesting.relayMessagesToDestination(bridge, true, p.oftAddress, p.destinationOftAddress);

            // `LZBridgeTesting.relayMessagesToDestination` ends on `destinationChain` selected as fork.
            assertEq(IERC20(p.destinationAsset).balanceOf(p.destinationReceiver), destinationBalanceBefore + p.transferAmount);
        }

        // Remove all destination-fork state changes made by this test (see snapshot above).
        vm.revertTo(destinationSnapshot);

        chainData[p.sourceChainId].domain.selectFork();

        vm.warp(sourceTimestamp);

        /********************************************/
        /*** Step 4: Warp to recharge rate limits ***/
        /********************************************/

        skip(1 days + 1 seconds);  // +1 second due to rounding

        assertEq(p.ctx.rateLimits.getCurrentRateLimit(p.transferKey), transferLimit);
        assertEq(p.ctx.rateLimits.getCurrentRateLimit(p.transferKey), p.ctx.rateLimits.getRateLimitData(p.transferKey).maxAmount);
    }

    function _getLZBridge(uint256 domainId) internal view returns (Bridge storage) {
        Bridge[] storage bridges = chainData[domainId].bridges;
        for (uint256 i = 0; i < bridges.length; i++) {
            if (bridges[i].bridgeType == BridgeType.LZ) {
                return bridges[i];
            }
        }
        revert("No LZ bridge found for domain");
    }

    /// @dev Advances the LZ bridge's log cursor past all pending PacketSent logs without
    ///      delivering them, discarding stale packets left over from previous runs.
    function _drainLZPendingPackets(uint256 destinationChainId) internal {
        Bridge storage bridge = _getLZBridge(destinationChainId);
        RecordedLogs.ingestAndFilterLogs(bridge, true, PACKET_SENT_TOPIC, bridge.sourceCrossChainMessenger);
    }

    function _drainLZPendingPacketsToSource(uint256 destinationChainId) internal {
        Bridge storage bridge = _getLZBridge(destinationChainId);
        RecordedLogs.ingestAndFilterLogs(bridge, false, PACKET_SENT_TOPIC, bridge.destinationCrossChainMessenger);
    }

    function _skipLZPendingNonces(
        address oapp,
        uint32  srcEid,
        bytes32 sender,
        uint64  targetNonce
    ) internal {
        ILZEndpointExtended endpoint = ILZEndpointExtended(LZ_ENDPOINT);

        uint64 currentNonce = endpoint.lazyInboundNonce(oapp, srcEid, sender);
        for (uint64 n = currentNonce + 1; n < targetNonce; n++) {
            // A nonce that a DVN has already verified on the destination fork (but the executor hasn't executed yet) cannot be skipped.
            if (endpoint.inboundPayloadHash(oapp, srcEid, sender, n) != bytes32(0)) continue;

            vm.prank(oapp);
            endpoint.skip(oapp, srcEid, sender, n);
        }
    }

    function _testTransferAssetIntegration(TransferAssetE2ETestParams memory p) internal returns (bytes32[] memory usedRateLimitKeys) {
        usedRateLimitKeys = new bytes32[](1);
        usedRateLimitKeys[0] = p.transferKey;

        MainnetController controller = MainnetController(p.ctx.controller);

        skip(10 days);  // Recharge rate limits

        IERC20 asset = IERC20(p.asset);

        uint256 transferLimit   = p.ctx.rateLimits.getCurrentRateLimit(p.transferKey);
        uint256 transferAmount1 = p.transferAmount / 4;
        uint256 transferAmount2 = p.transferAmount - transferAmount1;

        uint256 destinationBalance = asset.balanceOf(p.destination);

        if (!DealUtils.patchedDeal(address(asset), address(p.ctx.proxy), transferAmount1 + transferAmount2)) {
            deal(address(asset), address(p.ctx.proxy), transferAmount1 + transferAmount2);
        }

        bool unlimitedTransfer = transferLimit == type(uint256).max;

        /********************************/
        /*** Step 1: Check rate limit ***/
        /********************************/

        _checkRateLimitValue(p.ctx, p.transferKey, IERC20Metadata(address(asset)).decimals());

        if (!unlimitedTransfer) {
            vm.prank(p.ctx.relayer);
            vm.expectRevert("RateLimits/rate-limit-exceeded");
            controller.transferAsset(address(asset), p.destination, transferLimit + 1);
        }

        /*****************************************************/
        /*** Step 2: Transfer and check resulting position ***/
        /*****************************************************/

        assertEq(asset.balanceOf(address(p.ctx.proxy)), transferAmount1 + transferAmount2);
        assertEq(asset.balanceOf(p.destination),        destinationBalance);

        assertEq(p.ctx.rateLimits.getCurrentRateLimit(p.transferKey), transferLimit);

        vm.prank(p.ctx.relayer);
        controller.transferAsset(address(asset), p.destination, transferAmount1);

        assertEq(asset.balanceOf(p.destination), destinationBalance + transferAmount1);

        assertEq(asset.balanceOf(address(p.ctx.proxy)), transferAmount2);

        assertEq(
            p.ctx.rateLimits.getCurrentRateLimit(p.transferKey),
            unlimitedTransfer ? transferLimit : transferLimit - transferAmount1
        );

        /*****************************************/
        /*** Step 3: Transfer remaining amount ***/
        /*****************************************/

        vm.prank(p.ctx.relayer);
        controller.transferAsset(address(asset), p.destination, transferAmount2);

        assertEq(asset.balanceOf(address(p.ctx.proxy)), 0);

        assertEq(asset.balanceOf(p.destination), destinationBalance + transferAmount1 + transferAmount2);

        assertEq(
            p.ctx.rateLimits.getCurrentRateLimit(p.transferKey),
            unlimitedTransfer ? transferLimit : transferLimit - transferAmount1 - transferAmount2
        );

        /********************************************/
        /*** Step 4: Warp to recharge rate limits ***/
        /********************************************/

        skip(1 days + 1 seconds);  // +1 second due to rounding

        assertEq(p.ctx.rateLimits.getCurrentRateLimit(p.transferKey), transferLimit);  // Should be this for unlimited transfers as well
        assertEq(p.ctx.rateLimits.getCurrentRateLimit(p.transferKey), p.ctx.rateLimits.getRateLimitData(p.transferKey).maxAmount);
    }

    function _testVaultTakeIntegration(VaultTakeE2ETestParams memory p) internal {
        MainnetController controller = MainnetController(p.ctx.controller);

        deal(address(p.asset), address(p.vault), p.takeAmount);

        uint256 rateLimit = p.ctx.rateLimits.getCurrentRateLimit(p.takeKey);

        uint256 sparkBalance = IERC20(p.asset).balanceOf(address(p.ctx.proxy));
        uint256 vaultBalance = IERC20(p.asset).balanceOf(p.vault);

        assertEq(p.ctx.rateLimits.getCurrentRateLimit(p.takeKey), rateLimit);

        assertEq(IERC20(p.asset).balanceOf(p.vault),              vaultBalance);
        assertEq(IERC20(p.asset).balanceOf(address(p.ctx.proxy)), sparkBalance);

        vm.prank(p.ctx.relayer);
        controller.takeFromSparkVault(p.vault, p.takeAmount);

        assertEq(IERC20(p.asset).balanceOf(p.vault),              vaultBalance - p.takeAmount);
        assertEq(IERC20(p.asset).balanceOf(address(p.ctx.proxy)), sparkBalance + p.takeAmount);

        if (rateLimit != type(uint256).max) {
            assertEq(p.ctx.rateLimits.getCurrentRateLimit(p.takeKey), rateLimit - p.takeAmount);
        } else {
            assertEq(p.ctx.rateLimits.getCurrentRateLimit(p.takeKey), type(uint256).max);
        }
    }

    function _testSparkVaultV2Integration(SparkVaultV2E2ETestParams memory p) internal returns (bytes32[] memory usedRateLimitKeys) {
        usedRateLimitKeys = new bytes32[](2);
        usedRateLimitKeys[0] = p.takeKey;
        usedRateLimitKeys[1] = p.transferKey;

        ISparkVaultV2Like vault = ISparkVaultV2Like(p.vault);

        uint256 decimals = IERC20Metadata(vault.asset()).decimals();

        _checkRateLimitValue(p.ctx, p.takeKey,     decimals);
        _checkRateLimitValue(p.ctx, p.transferKey, decimals);

        // Step 1: Check seeding

        uint256 amount = vault.asset() == Ethereum.WETH ? 0.0001e18 : 1e6;

        assertGe(vault.totalSupply(), amount);
        assertGe(vault.totalAssets(), amount);

        assertEq(vault.balanceOf(address(1)), amount);

        // Step 2: Check SLL take and transfer integrations

        _testVaultTakeIntegration(VaultTakeE2ETestParams({
            ctx:        p.ctx,
            asset:      vault.asset(),
            vault:      p.vault,
            takeKey:    p.takeKey,
            takeAmount: p.takeAmount
        }));

        _testTransferAssetIntegration(TransferAssetE2ETestParams({
            ctx:            p.ctx,
            asset:          vault.asset(),
            destination:    p.vault,
            transferKey:    p.transferKey,
            transferAmount: p.transferAmount
        }));

        // Step 3: Check user vault integration

        address user = makeAddr("user");

        IERC20 asset = IERC20(vault.asset());

        deal(address(asset), user, p.userVaultAmount);

        uint256 assetBalanceVault = asset.balanceOf(address(vault));
        uint256 vaultTotalSupply  = vault.totalSupply();

        assertEq(asset.balanceOf(user),           p.userVaultAmount);
        assertEq(asset.balanceOf(address(vault)), assetBalanceVault);

        assertEq(vault.totalSupply(),   vaultTotalSupply);
        assertEq(vault.balanceOf(user), 0);
        assertEq(vault.assetsOf(user),  0);

        vm.startPrank(user);
        SafeERC20.safeIncreaseAllowance(IERC20(vault.asset()), p.vault, p.userVaultAmount);
        uint256 shares = vault.deposit(p.userVaultAmount, user);
        vm.stopPrank();

        assertEq(asset.balanceOf(user),           0);
        assertEq(asset.balanceOf(address(vault)), assetBalanceVault + p.userVaultAmount);

        assertEq(vault.totalSupply(),   vaultTotalSupply + shares);
        assertEq(vault.balanceOf(user), shares);

        assertApproxEqAbs(vault.assetsOf(user), p.userVaultAmount, p.tolerance);

        if (vault.vsr() == 1e27) {
            address setter = vault.getRoleMember(vault.SETTER_ROLE(), 0);

            uint256 maxVsr = vault.maxVsr();

            vm.prank(setter);
            vault.setVsr(maxVsr);
        }

        skip(1 days);

        assertEq(asset.balanceOf(user),           0);
        assertEq(asset.balanceOf(address(vault)), assetBalanceVault + p.userVaultAmount);

        assertEq(vault.totalSupply(),   vaultTotalSupply + shares);
        assertEq(vault.balanceOf(user), shares);
        assertGt(vault.assetsOf(user),  p.userVaultAmount);

        vm.prank(user);
        vault.redeem(shares, user, user);

        assertGt(asset.balanceOf(user),           p.userVaultAmount);
        assertLt(asset.balanceOf(address(vault)), assetBalanceVault);

        assertEq(vault.totalSupply(),   vaultTotalSupply);
        assertEq(vault.balanceOf(user), 0);
        assertEq(vault.assetsOf(user),  0);
    }

    function _testSparkVaultDepositCapBoundary(
        ISparkVaultV2Like vault,
        uint256           depositCap,
        uint256           expectedMaxDeposit
    ) internal {
        address asset = vault.asset();
        address user  = makeAddr("user");

        uint256 maxDeposit = depositCap - vault.totalAssets();

        assertEq(maxDeposit, expectedMaxDeposit);

        deal(asset, user, maxDeposit);

        vm.startPrank(user);

        SafeERC20.safeIncreaseAllowance(IERC20(asset), address(vault), maxDeposit);

        // Fails on depositing more than max
        vm.expectRevert("SparkVault/deposit-cap-exceeded");
        vault.deposit(maxDeposit + 1, user);

        vault.deposit(maxDeposit, user);

        vm.stopPrank();
    }

    function _testPSM3Integration(PSM3E2ETestParams memory p) internal returns (bytes32[] memory usedRateLimitKeys) {
        usedRateLimitKeys = new bytes32[](2);
        usedRateLimitKeys[0] = p.depositKey;
        usedRateLimitKeys[1] = p.withdrawKey;

        _runPSM3E2E(p);
    }

    function _runPSM3E2E(PSM3E2ETestParams memory p) internal {
        IPSM3Like psm   = IPSM3Like(p.psm3);
        IERC20    asset = IERC20(p.asset);

        skip(1 days);

        deal(address(asset), address(p.ctx.proxy), p.depositAmount);

        uint256 depositLimit  = p.ctx.rateLimits.getCurrentRateLimit(p.depositKey);
        uint256 withdrawLimit = p.ctx.rateLimits.getCurrentRateLimit(p.withdrawKey);

        bool unlimitedDeposit  = depositLimit == type(uint256).max;
        bool unlimitedWithdraw = withdrawLimit == type(uint256).max;

        /********************************/
        /*** Step 1: Check rate limit ***/
        /********************************/

        _checkRateLimitValue(p.ctx, p.depositKey,  IERC20Metadata(address(asset)).decimals());
        _checkRateLimitValue(p.ctx, p.withdrawKey, IERC20Metadata(address(asset)).decimals());

        if (!unlimitedDeposit) {
            vm.prank(p.ctx.relayer);
            vm.expectRevert("RateLimits/rate-limit-exceeded");
            ForeignController(p.ctx.controller).depositPSM(address(asset), depositLimit + 1);
        }

        /****************************************************/
        /*** Step 2: Deposit and check resulting position ***/
        /****************************************************/

        uint256 assetBalancePSM = asset.balanceOf(address(psm));
        uint256 startingShares  = psm.shares(address(p.ctx.proxy));
        uint256 startingAssets  = psm.convertToAssets(p.asset, startingShares);

        assertEq(asset.balanceOf(address(p.ctx.proxy)), p.depositAmount);  // Set by deal
        assertEq(asset.balanceOf(address(psm)),         assetBalancePSM);

        assertEq(psm.shares(address(p.ctx.proxy)),             startingShares);
        assertEq(psm.convertToAssets(p.asset, startingShares), startingAssets);

        assertEq(p.ctx.rateLimits.getCurrentRateLimit(p.depositKey), depositLimit);

        vm.prank(p.ctx.relayer);
        uint256 shares = ForeignController(p.ctx.controller).depositPSM(address(asset), p.depositAmount);

        if (!unlimitedDeposit) {
            assertEq(p.ctx.rateLimits.getCurrentRateLimit(p.depositKey), depositLimit - p.depositAmount);
        } else {
            assertEq(p.ctx.rateLimits.getCurrentRateLimit(p.depositKey), type(uint256).max);
        }

        assertEq(asset.balanceOf(address(p.ctx.proxy)), 0);
        assertEq(asset.balanceOf(address(psm)),         assetBalancePSM + p.depositAmount);

        assertEq(psm.shares(address(p.ctx.proxy)), startingShares + shares);

        assertApproxEqAbs(
            psm.convertToAssets(p.asset, startingShares + shares),
            startingAssets + p.depositAmount,
            p.tolerance
        );

        /*************************************************/
        /*** Step 3: Warp to check rate limit recharge ***/
        /*************************************************/

        skip(10 days);

        assertEq(p.ctx.rateLimits.getCurrentRateLimit(p.depositKey), depositLimit);
        assertEq(p.ctx.rateLimits.getCurrentRateLimit(p.depositKey), p.ctx.rateLimits.getRateLimitData(p.depositKey).maxAmount);

        /*****************************************************/
        /*** Step 4: Withdraw and check resulting position ***/
        /*****************************************************/

        assetBalancePSM = asset.balanceOf(address(psm));
        startingShares  = psm.shares(address(p.ctx.proxy));
        startingAssets  = psm.convertToAssets(p.asset, startingShares);

        assertEq(asset.balanceOf(address(p.ctx.proxy)), 0);
        assertEq(asset.balanceOf(address(psm)),         assetBalancePSM);

        assertEq(psm.shares(address(p.ctx.proxy)),             startingShares);
        assertEq(psm.convertToAssets(p.asset, startingShares), startingAssets);

        assertEq(p.ctx.rateLimits.getCurrentRateLimit(p.withdrawKey), withdrawLimit);

        vm.prank(p.ctx.relayer);
        shares = ForeignController(p.ctx.controller).withdrawPSM(address(asset), p.depositAmount);

        assertEq(asset.balanceOf(address(p.ctx.proxy)), p.depositAmount);
        assertEq(asset.balanceOf(address(psm)),         assetBalancePSM - p.depositAmount);

        uint256 sharesBurned = startingShares - psm.shares(address(p.ctx.proxy));

        assertApproxEqAbs(
            psm.convertToAssets(p.asset, sharesBurned),
            p.depositAmount,
            p.tolerance
        );

        if (!unlimitedWithdraw) {
            assertEq(p.ctx.rateLimits.getCurrentRateLimit(p.withdrawKey), withdrawLimit - p.depositAmount);
        } else {
            assertEq(p.ctx.rateLimits.getCurrentRateLimit(p.withdrawKey), type(uint256).max);
        }

        /**************************************************/
        /*** Step 5: Warp to check rate limit recharge ***/
        /**************************************************/

        skip(10 days);

        assertEq(p.ctx.rateLimits.getCurrentRateLimit(p.withdrawKey), withdrawLimit);
        assertEq(p.ctx.rateLimits.getCurrentRateLimit(p.withdrawKey), p.ctx.rateLimits.getRateLimitData(p.withdrawKey).maxAmount);
    }

    function _testCCTPIntegration(CCTPE2ETestParams memory p) internal returns (bytes32[] memory usedRateLimitKeys) {
        usedRateLimitKeys = new bytes32[](1);
        usedRateLimitKeys[0] = p.transferKey;

        // NOTE: MainnetController and ForeignController share the same CCTP interfaces
        ///      so this works for both.

        skip(10 days);  // Recharge ratelimits

        IERC20 usdc = IERC20(address(MainnetController(p.ctx.controller).usdc()));

        deal(address(usdc), address(p.ctx.proxy), p.transferAmount, true);

        uint256 transferLimit = p.ctx.rateLimits.getCurrentRateLimit(p.transferKey);

        /********************************/
        /*** Step 1: Check rate limit ***/
        /********************************/

        _checkRateLimitValue(p.ctx, p.transferKey, 6);

        vm.prank(p.ctx.relayer);
        vm.expectRevert("RateLimits/rate-limit-exceeded");
        MainnetController(p.ctx.controller).transferUSDCToCCTP(transferLimit + 1, p.cctpId);

        /**************************************************/
        /*** Step 2: Transfer and check resulting state ***/
        /**************************************************/

        uint256 totalSupply = usdc.totalSupply();

        assertEq(usdc.balanceOf(address(p.ctx.proxy)), p.transferAmount);
        assertEq(usdc.totalSupply(),                   totalSupply);

        assertEq(p.ctx.rateLimits.getCurrentRateLimit(p.transferKey), transferLimit);

        vm.prank(p.ctx.relayer);
        MainnetController(p.ctx.controller).transferUSDCToCCTP(p.transferAmount, p.cctpId);

        assertEq(usdc.balanceOf(address(p.ctx.proxy)), 0);
        assertEq(usdc.totalSupply(),                   totalSupply - p.transferAmount);

        assertEq(p.ctx.rateLimits.getCurrentRateLimit(p.transferKey), transferLimit - p.transferAmount);

        /**************************************************/
        /*** Step 3: Warp to check rate limit recharge ***/
        /**************************************************/

        skip(10 days);

        assertEq(p.ctx.rateLimits.getCurrentRateLimit(p.transferKey), transferLimit);
        assertEq(p.ctx.rateLimits.getCurrentRateLimit(p.transferKey), p.ctx.rateLimits.getRateLimitData(p.transferKey).maxAmount);

    }

    function _assertOtcState(
        SparkLiquidityLayerContext memory ctx,
        address                           exchange,
        uint256                           sent18,
        uint256                           sentTimestamp,
        uint256                           claimed18
    )
        internal view
    {
        ( ,, uint256 sent18_, uint256 sentTimestamp_, uint256 claimed18_ )
            = MainnetController(ctx.controller).otcs(exchange);

        assertEq(sent18_,        sent18);
        assertEq(sentTimestamp_, sentTimestamp);
        assertEq(claimed18_,     claimed18);
    }

    function _getEvents(uint256 chainId, address target, bytes32 topic0) internal returns (VmSafe.EthGetLogs[] memory logs) {
        return _getEvents(chainId, target, topic0, 0);
    }

    function _getEvents(uint256 chainId, address target, bytes32 topic0, uint256 retryCount) internal returns (VmSafe.EthGetLogs[] memory logs) {
        string memory apiKey = vm.envString("ETHERSCAN_API_KEY");

        require(retryCount < 4, "Etherscan API returned non-success status");

        string memory url = string(
            abi.encodePacked(
                "https://api.etherscan.io/v2/api?",
                "chainid=",
                vm.toString(chainId),
                "&module=logs&action=getLogs",
                "&fromBlock=0",
                "&toBlock=latest",
                "&address=",
                vm.toString(target),
                "&page=1",
                "&offset=1000",
                "&apikey=",
                apiKey
            )
        );

        if (topic0 != 0) {
            url = string(abi.encodePacked(url, "&topic0=", vm.toString(topic0)));
        }

        string[] memory inputs = new string[](8);
        inputs[0] = "curl";
        inputs[1] = "-s";
        inputs[2] = "--request";
        inputs[3] = "GET";
        inputs[4] = "--url";
        inputs[5] = url;
        inputs[6] = "--header";
        inputs[7] = "accept: application/json";

        string memory response;

        for (uint256 i; i < 10; i++) {
            response = string(vm.ffi(inputs));

            if (_isEqual(vm.parseJsonString(response, string(abi.encodePacked(".message"))), "NOTOK")) {
                vm.sleep(1000);  // Prevent rate limiting from Etherscan (5 calls/second)
                continue;
            }

            break;
        }

        // Get Result Array Length
        uint256 i = 0;
        for(; i < 1000; i++) {
            try vm.parseJsonAddress(response, string(abi.encodePacked(".result[", vm.toString(i), "].address"))) {
            } catch {
                logs = new VmSafe.EthGetLogs[](i);
                break;
            }
        }

        for(uint256 j; j < i; ++j) {
            // Set unused fields to 0 to save computation
            logs[j] = VmSafe.EthGetLogs({
                emitter:          vm.parseJsonAddress(response,      string(abi.encodePacked(".result[", vm.toString(j), "].address"))),
                topics:           vm.parseJsonBytes32Array(response, string(abi.encodePacked(".result[", vm.toString(j), "].topics"))),
                data:             vm.parseJsonBytes(response,        string(abi.encodePacked(".result[", vm.toString(j), "].data"))),
                blockNumber:      uint64(0),
                blockHash:        bytes32(0),
                transactionHash:  bytes32(0),
                transactionIndex: uint64(0),
                logIndex:         uint8(0),
                removed:          false
            });
        }
    }

    // Cross-chain E2E Steps

    function _syncMainnetTimestamp() internal {
        if (block.timestamp < _lastMainnetTimestamp) vm.warp(_lastMainnetTimestamp);

        _lastMainnetTimestamp = block.timestamp;
    }

    function _syncDomainTimestamp(uint256 chainId) internal {
        if (block.timestamp < _lastDomainTimestamp[chainId]) vm.warp(_lastDomainTimestamp[chainId]);

        _lastDomainTimestamp[chainId] = block.timestamp;
    }

    // The Etherscan V2 API that `_getEvents` uses does not serve X Layer, so X Layer events are read over RPC, from
    // `fromBlock` up to the fork block. The public X Layer RPC rejects `eth_getLogs` ranges above 100 blocks, so this
    // needs `XLAYER_RPC_URL` to point at a provider without that cap (e.g. Alchemy, read here in 5,000,000-block
    // spans).
    function _getXLayerEvents(address target, bytes32 topic0, uint256 fromBlock)
        internal onChain(ChainIdUtils.XLayer()) returns (VmSafe.EthGetLogs[] memory logs)
    {
        bytes32[] memory topics = new bytes32[](1);
        topics[0] = topic0;

        uint256 toBlock = block.number;

        while (fromBlock <= toBlock) {
            uint256 chunkEnd = fromBlock + XLAYER_GET_LOGS_MAX_RANGE - 1 > toBlock
                ? toBlock
                : fromBlock + XLAYER_GET_LOGS_MAX_RANGE - 1;

            VmSafe.EthGetLogs[] memory chunk;

            try vm.eth_getLogs(fromBlock, chunkEnd, target, topics) returns (VmSafe.EthGetLogs[] memory chunk_) {
                chunk = chunk_;
            } catch {
                revert("SLL/X Layer eth_getLogs failed: XLAYER_RPC_URL must allow wide block ranges");
            }

            VmSafe.EthGetLogs[] memory merged = new VmSafe.EthGetLogs[](logs.length + chunk.length);

            for (uint256 i = 0; i < logs.length;  ++i) merged[i]               = logs[i];
            for (uint256 i = 0; i < chunk.length; ++i) merged[logs.length + i] = chunk[i];

            logs = merged;

            fromBlock = chunkEnd + 1;
        }
    }

    function _increasedRateLimit(IRateLimits rateLimits, bytes32 key, uint256 limitBefore, uint256 amount)
        internal view returns (uint256)
    {
        if (limitBefore == type(uint256).max) return type(uint256).max;

        uint256 maxAmount = rateLimits.getRateLimitData(key).maxAmount;

        return limitBefore + amount > maxAmount ? maxAmount : limitBefore + amount;
    }

    function _decreasedRateLimit(uint256 limitBefore, uint256 amount) internal pure returns (uint256) {
        return limitBefore == type(uint256).max ? type(uint256).max : limitBefore - amount;
    }

    function _mintUSDSAndSwapToUSDC(uint256 usdcAmount, address controller)
        internal onChain(ChainIdUtils.Ethereum())
    {
        require(usdcAmount != 0, "SLL/_mintUSDSAndSwapToUSDC/usdcAmount must be greater than 0");

        _syncMainnetTimestamp();

        IERC20 usdc = IERC20(Ethereum.USDC);

        IRateLimits rateLimits = MainnetController(controller).rateLimits();

        bytes32 mintKey = MainnetController(controller).LIMIT_USDS_MINT();
        bytes32 swapKey = MainnetController(controller).LIMIT_USDS_TO_USDC();

        uint256 mintLimit = rateLimits.getCurrentRateLimit(mintKey);
        uint256 swapLimit = rateLimits.getCurrentRateLimit(swapKey);

        uint256 mainnetUsdcProxyBalance = usdc.balanceOf(Ethereum.ALM_PROXY);

        vm.startPrank(Ethereum.ALM_RELAYER_MULTISIG);
        MainnetController(controller).mintUSDS(usdcAmount * 1e12);
        MainnetController(controller).swapUSDSToUSDC(usdcAmount);
        vm.stopPrank();

        assertEq(usdc.balanceOf(Ethereum.ALM_PROXY), mainnetUsdcProxyBalance + usdcAmount);

        assertEq(
            rateLimits.getCurrentRateLimit(mintKey),
            mintLimit != type(uint256).max ? mintLimit - usdcAmount * 1e12 : type(uint256).max
        );
        assertEq(
            rateLimits.getCurrentRateLimit(swapKey),
            swapLimit != type(uint256).max ? swapLimit - usdcAmount : type(uint256).max
        );
    }

    function _bridgeUSDCToDomain(uint256 usdcAmount, uint256 domainId, address controller) internal {
        require(usdcAmount != 0, "SLL/_bridgeUSDCToDomain/usdcAmount must be greater than 0");

        IERC20 domainUsdc;
        uint32 domainCctpId;
        Bridge storage bridge;

        if (domainId == ChainIdUtils.ArbitrumOne()) {
            domainUsdc   = IERC20(Arbitrum.USDC);
            domainCctpId = CCTPForwarder.DOMAIN_ID_CIRCLE_ARBITRUM_ONE;
            bridge       = chainData[domainId].bridges[3];
        } else if (domainId == ChainIdUtils.Base()) {
            domainUsdc   = IERC20(Base.USDC);
            domainCctpId = CCTPForwarder.DOMAIN_ID_CIRCLE_BASE;
            bridge       = chainData[domainId].bridges[2];
        } else {
            revert("SLL/unknown domain");
        }

        IERC20 usdc = IERC20(Ethereum.USDC);

        IRateLimits rateLimits = MainnetController(controller).rateLimits();

        uint256 cctpLimit = rateLimits.getCurrentRateLimit(
            MainnetController(controller).LIMIT_USDC_TO_CCTP()
        );
        uint256 domainLimit = rateLimits.getCurrentRateLimit(
            RateLimitHelpers.makeUint32Key(
                MainnetController(controller).LIMIT_USDC_TO_DOMAIN(), domainCctpId
            )
        );

        uint256 mainnetUsdcProxyBalance = usdc.balanceOf(Ethereum.ALM_PROXY);

        vm.prank(Ethereum.ALM_RELAYER_MULTISIG);
        MainnetController(controller).transferUSDCToCCTP(usdcAmount, domainCctpId);

        assertEq(usdc.balanceOf(Ethereum.ALM_PROXY), mainnetUsdcProxyBalance - usdcAmount);

        assertEq(
            rateLimits.getCurrentRateLimit(MainnetController(controller).LIMIT_USDC_TO_CCTP()),
            cctpLimit != type(uint256).max ? cctpLimit - usdcAmount : type(uint256).max
        );
        assertEq(
            rateLimits.getCurrentRateLimit(
                RateLimitHelpers.makeUint32Key(
                    MainnetController(controller).LIMIT_USDC_TO_DOMAIN(), domainCctpId
                )
            ),
            domainLimit != type(uint256).max ? domainLimit - usdcAmount : type(uint256).max
        );

        chainData[domainId].domain.selectFork();

        _syncDomainTimestamp(domainId);

        SparkLiquidityLayerContext memory ctx = _getSparkLiquidityLayerContext();

        address domainAlmProxy = address(ctx.proxy);

        uint256 domainUsdcProxyBalance = domainUsdc.balanceOf(domainAlmProxy);

        assertEq(domainUsdc.balanceOf(domainAlmProxy), domainUsdcProxyBalance);

        // FIXME: this is a workaround for the storage/fork issue (https://github.com/foundry-rs/foundry/issues/10296), switch back to _relayMessageOverBridges() when fixed
        //_relayMessageOverBridges();
        CCTPV2BridgeTesting.relayMessagesToDestination(bridge, true);

        assertEq(domainUsdc.balanceOf(domainAlmProxy), domainUsdcProxyBalance + usdcAmount);
    }

    function _depositAndWithdrawFromPSM3(uint256 usdcAmount, uint256 domainId, address controller) internal {
        require(usdcAmount != 0, "SLL/_depositAndWithdrawFromPSM3/usdcAmount must be greater than 0");

        IERC20  domainUsdc;
        address domainPsm3;

        if (domainId == ChainIdUtils.ArbitrumOne()) {
            domainUsdc = IERC20(Arbitrum.USDC);
            domainPsm3 = Arbitrum.PSM3;
        } else if (domainId == ChainIdUtils.Base()) {
            domainUsdc = IERC20(Base.USDC);
            domainPsm3 = Base.PSM3;
        } else if (domainId == ChainIdUtils.Optimism()) {
            domainUsdc = IERC20(Optimism.USDC);
            domainPsm3 = Optimism.PSM3;
        } else if (domainId == ChainIdUtils.Unichain()) {
            domainUsdc = IERC20(Unichain.USDC);
            domainPsm3 = Unichain.PSM3;
        } else if (domainId == ChainIdUtils.Avalanche()) {
            domainUsdc = IERC20(Avalanche.USDC);
            domainPsm3 = address(0);
        } else {
            revert("SLL/unknown domain");
        }

        chainData[domainId].domain.selectFork();

        _syncDomainTimestamp(domainId);

        SparkLiquidityLayerContext memory ctx = _getSparkLiquidityLayerContext();

        address domainAlmProxy = address(ctx.proxy);

        uint256 domainUsdcProxyBalance = domainUsdc.balanceOf(domainAlmProxy);

        assertEq(domainUsdc.balanceOf(domainAlmProxy), domainUsdcProxyBalance);

        if (domainPsm3 == address(0)) return;

        uint256 domainUsdcPsmBalance = domainUsdc.balanceOf(domainPsm3);

        bytes32 depositKey  = RateLimitHelpers.makeAddressKey(
            ForeignController(controller).LIMIT_PSM_DEPOSIT(),
            address(domainUsdc)
        );
        bytes32 withdrawKey = RateLimitHelpers.makeAddressKey(
            ForeignController(controller).LIMIT_PSM_WITHDRAW(),
            address(domainUsdc)
        );

        uint256 depositLimit  = ctx.rateLimits.getCurrentRateLimit(depositKey);
        uint256 withdrawLimit = ctx.rateLimits.getCurrentRateLimit(withdrawKey);

        vm.prank(ctx.relayer);
        ForeignController(controller).depositPSM(address(domainUsdc), usdcAmount);

        assertEq(domainUsdc.balanceOf(domainAlmProxy), domainUsdcProxyBalance - usdcAmount);
        assertEq(domainUsdc.balanceOf(domainPsm3),     domainUsdcPsmBalance + usdcAmount);

        assertEq(
            ctx.rateLimits.getCurrentRateLimit(depositKey),
            depositLimit != type(uint256).max ? depositLimit - usdcAmount : type(uint256).max
        );
        assertEq(ctx.rateLimits.getCurrentRateLimit(withdrawKey), withdrawLimit);

        vm.prank(ctx.relayer);
        ForeignController(controller).withdrawPSM(address(domainUsdc), usdcAmount);

        assertEq(domainUsdc.balanceOf(domainAlmProxy), domainUsdcProxyBalance);
        assertEq(domainUsdc.balanceOf(domainPsm3),     domainUsdcPsmBalance);

        assertEq(
            ctx.rateLimits.getCurrentRateLimit(depositKey),
            depositLimit != type(uint256).max ? depositLimit - usdcAmount : type(uint256).max
        );
        assertEq(
            ctx.rateLimits.getCurrentRateLimit(withdrawKey),
            withdrawLimit != type(uint256).max ? withdrawLimit - usdcAmount : type(uint256).max
        );
    }

    function _bridgeUSDCToMainnet(uint256 usdcAmount, uint256 domainId, address controller) internal  {
        require(usdcAmount != 0, "SLL/_bridgeUSDCToMainnet/usdcAmount must be greater than 0");

        IERC20 domainUsdc;
        Bridge storage bridge = chainData[domainId].bridges[1];

        if (domainId == ChainIdUtils.ArbitrumOne()) {
            domainUsdc = IERC20(Arbitrum.USDC);
        } else if (domainId == ChainIdUtils.Base()) {
            domainUsdc = IERC20(Base.USDC);
        } else if (domainId == ChainIdUtils.Optimism()) {
            domainUsdc = IERC20(Optimism.USDC);
        } else if (domainId == ChainIdUtils.Unichain()) {
            domainUsdc = IERC20(Unichain.USDC);
        } else if (domainId == ChainIdUtils.Avalanche()) {
            domainUsdc = IERC20(Avalanche.USDC);
        } else {
            revert("SLL/unknown domain");
        }

        chainData[domainId].domain.selectFork();

        _syncDomainTimestamp(domainId);

        IERC20 usdc = IERC20(Ethereum.USDC);

        SparkLiquidityLayerContext memory ctx = _getSparkLiquidityLayerContext();

        address domainAlmProxy = address(ctx.proxy);

        uint256 domainUsdcProxyBalance = domainUsdc.balanceOf(domainAlmProxy);

        assertEq(domainUsdc.balanceOf(domainAlmProxy), domainUsdcProxyBalance);

        skip(1 days);  // Skip 1 day to allow for the rate limit to be refilled

        uint256 cctpLimit = ctx.rateLimits.getCurrentRateLimit(
            ForeignController(controller).LIMIT_USDC_TO_CCTP()
        );
        uint256 domainLimit = ctx.rateLimits.getCurrentRateLimit(
            RateLimitHelpers.makeUint32Key(
                ForeignController(controller).LIMIT_USDC_TO_DOMAIN(), CCTPForwarder.DOMAIN_ID_CIRCLE_ETHEREUM
            )
        );

        vm.prank(ctx.relayer);
        ForeignController(controller).transferUSDCToCCTP(usdcAmount, CCTPForwarder.DOMAIN_ID_CIRCLE_ETHEREUM);

        assertEq(domainUsdc.balanceOf(domainAlmProxy), domainUsdcProxyBalance - usdcAmount);

        assertEq(
            ctx.rateLimits.getCurrentRateLimit(ForeignController(controller).LIMIT_USDC_TO_CCTP()),
            cctpLimit != type(uint256).max ? cctpLimit - usdcAmount : type(uint256).max
        );
        assertEq(
            ctx.rateLimits.getCurrentRateLimit(
                RateLimitHelpers.makeUint32Key(
                    ForeignController(controller).LIMIT_USDC_TO_DOMAIN(), CCTPForwarder.DOMAIN_ID_CIRCLE_ETHEREUM
                )
            ),
            domainLimit != type(uint256).max ? domainLimit - usdcAmount : type(uint256).max
        );

        chainData[ChainIdUtils.Ethereum()].domain.selectFork();

        _syncMainnetTimestamp();

        uint256 mainnetUsdcProxyBalance = usdc.balanceOf(Ethereum.ALM_PROXY);

        assertEq(usdc.balanceOf(Ethereum.ALM_PROXY), mainnetUsdcProxyBalance);

        // FIXME: this is a workaround for the storage/fork issue (https://github.com/foundry-rs/foundry/issues/10296), switch back to _relayMessageOverBridges() when fixed
        //_relayMessageOverBridges();
        CCTPBridgeTesting.relayMessagesToSource(bridge, true);

        // Relaying switches forks, so mainnet can end up behind its pre-bridge timestamp (#91).
        _syncMainnetTimestamp();

        assertEq(usdc.balanceOf(Ethereum.ALM_PROXY), mainnetUsdcProxyBalance + usdcAmount);
    }

    function _bridgeUSDCToMainnet_pau(uint256 usdcAmount, uint256 domainId, address controller) internal {
        _bridgeUSDCToMainnet_pau(usdcAmount, domainId, controller, false);
    }

    function _bridgeUSDCToMainnet_pau(uint256 usdcAmount, uint256 domainId, address controller, bool isPostExecution) internal {
        require(usdcAmount != 0, "SLL/_bridgeUSDCToMainnet_pau/usdcAmount must be greater than 0");

        IERC20 domainUsdc;
        Bridge storage bridge;

        if (domainId == ChainIdUtils.ArbitrumOne()) {
            domainUsdc = IERC20(Arbitrum.USDC);
            bridge = chainData[domainId].bridges[3];
        } else if (domainId == ChainIdUtils.Base()) {
            domainUsdc = IERC20(Base.USDC);
            bridge = chainData[domainId].bridges[2];
        } else {
            revert("SLL/unknown domain");
        }

        chainData[domainId].domain.selectFork();

        _syncDomainTimestamp(domainId);

        IERC20 usdc = IERC20(Ethereum.USDC);

        SLLPAUContext memory ctx = _getSLLPAUContext(domainId, isPostExecution);

        address domainAlmProxy = IPAUControllerLike(controller).proxy();

        uint256 domainUsdcProxyBalance = domainUsdc.balanceOf(domainAlmProxy);

        assertEq(domainUsdc.balanceOf(domainAlmProxy), domainUsdcProxyBalance);

        skip(1 days);  // Skip 1 day to allow for the rate limit to be refilled

        _syncDomainTimestamp(domainId);

        IRateLimits rateLimits = IRateLimits(IPAUControllerLike(controller).rateLimits());

        uint256 cctpLimit = rateLimits.getCurrentRateLimit(
            IPAUControllerLike(controller).cctp_toCCTPRateLimitKey()
        );
        uint256 domainLimit = rateLimits.getCurrentRateLimit(
            IPAUControllerLike(controller).cctp_getToDomainRateLimitKey(CCTPForwarder.DOMAIN_ID_CIRCLE_ETHEREUM)
        );

        _callAsPAUAllocator(
            ctx,
            controller,
            abi.encodeCall(IPAUControllerLike.cctp_transfer, (usdcAmount, CCTPForwarder.DOMAIN_ID_CIRCLE_ETHEREUM, 0))
        );

        assertEq(domainUsdc.balanceOf(domainAlmProxy), domainUsdcProxyBalance - usdcAmount);

        assertEq(
            rateLimits.getCurrentRateLimit(IPAUControllerLike(controller).cctp_toCCTPRateLimitKey()),
            cctpLimit != type(uint256).max ? cctpLimit - usdcAmount : type(uint256).max
        );
        assertEq(
            rateLimits.getCurrentRateLimit(
                IPAUControllerLike(controller).cctp_getToDomainRateLimitKey(CCTPForwarder.DOMAIN_ID_CIRCLE_ETHEREUM)
            ),
            domainLimit != type(uint256).max ? domainLimit - usdcAmount : type(uint256).max
        );

        chainData[ChainIdUtils.Ethereum()].domain.selectFork();

        _syncMainnetTimestamp();

        uint256 mainnetUsdcProxyBalance = usdc.balanceOf(Ethereum.ALM_PROXY);

        assertEq(usdc.balanceOf(Ethereum.ALM_PROXY), mainnetUsdcProxyBalance);

        // FIXME: this is a workaround for the storage/fork issue (https://github.com/foundry-rs/foundry/issues/10296), switch back to _relayMessageOverBridges() when fixed
        //_relayMessageOverBridges();
        CCTPV2BridgeTesting.relayMessagesToSource(bridge, true);

        // Relaying switches forks, so mainnet can end up behind its pre-bridge timestamp (#91).
        _syncMainnetTimestamp();

        assertEq(usdc.balanceOf(Ethereum.ALM_PROXY), mainnetUsdcProxyBalance + usdcAmount);
    }

    function _swapUSDCToUSDSAndBurn(uint256 usdcAmount, address controller) internal {
        _syncMainnetTimestamp();

        IERC20 usdc = IERC20(Ethereum.USDC);

        IRateLimits rateLimits = MainnetController(controller).rateLimits();

        bytes32 mintKey = MainnetController(controller).LIMIT_USDS_MINT();
        bytes32 swapKey = MainnetController(controller).LIMIT_USDS_TO_USDC();

        uint256 mintLimit = rateLimits.getCurrentRateLimit(mintKey);
        uint256 swapLimit = rateLimits.getCurrentRateLimit(swapKey);

        uint256 mainnetUsdcProxyBalance = usdc.balanceOf(Ethereum.ALM_PROXY);

        assertEq(usdc.balanceOf(Ethereum.ALM_PROXY), mainnetUsdcProxyBalance);

        vm.startPrank(Ethereum.ALM_RELAYER_MULTISIG);
        MainnetController(controller).swapUSDCToUSDS(usdcAmount);
        MainnetController(controller).burnUSDS(usdcAmount * 1e12);
        vm.stopPrank();

        assertEq(usdc.balanceOf(Ethereum.ALM_PROXY), mainnetUsdcProxyBalance - usdcAmount);

        // Increases are capped at maxAmount.
        assertEq(rateLimits.getCurrentRateLimit(swapKey), _increasedRateLimit(rateLimits, swapKey, swapLimit, usdcAmount));
        assertEq(rateLimits.getCurrentRateLimit(mintKey), _increasedRateLimit(rateLimits, mintKey, mintLimit, usdcAmount * 1e12));
    }

    function _testMorphoVaultCreation(
        address               asset,
        string         memory name,
        string         memory symbol,
        MarketParams[] memory markets,
        uint256[]      memory caps,
        uint256               vaultFee,
        uint256               initialDeposit,
        uint256               sllDepositMax,
        uint256               sllDepositSlope,
        uint256               sllMaxSlippage
    )
        internal
    {
        require(markets.length == caps.length, "Markets and caps length mismatch");

        // TODO: make constant.
        bytes32 createMetaMorphoSig = keccak256("CreateMetaMorpho(address,address,address,uint256,address,string,string,bytes32)");

        // Start the recorder
        RecordedLogs.init();

        _executeAllPayloadsAndBridges();

        VmSafe.Log[] memory allLogs = RecordedLogs.getLogs();

        // TODO: make below loop a getter with a return to make this all cleaner. Possibly incorporating the zero check.
        address vault;

        for (uint256 i = 0; i < allLogs.length; ++i) {
            if (allLogs[i].topics[0] == createMetaMorphoSig) {
                vault = address(uint160(uint256(allLogs[i].topics[1])));
                break;
            }
        }

        require(vault != address(0), "Vault not found");

        assertEq(IMetaMorpho(vault).asset(),                                    asset);
        assertEq(IMetaMorpho(vault).name(),                                     name);
        assertEq(IMetaMorpho(vault).symbol(),                                   symbol);
        assertEq(IMetaMorpho(vault).timelock(),                                 1 days);
        assertEq(IMetaMorpho(vault).isAllocator(Ethereum.ALM_RELAYER_MULTISIG), true);
        assertEq(IMetaMorpho(vault).supplyQueueLength(),                        1);
        assertEq(IMetaMorpho(vault).owner(),                                    Ethereum.SPARK_PROXY);
        assertEq(IMetaMorpho(vault).feeRecipient(),                             Ethereum.ALM_PROXY);
        assertEq(IMetaMorpho(vault).fee(),                                      vaultFee);

        for (uint256 i = 0; i < markets.length; ++i) {
            MorphoHelpers.assertMorphoCap(vault, markets[i], caps[i]);
        }

        assertEq(
            Id.unwrap(IMetaMorpho(vault).supplyQueue(0)),
            Id.unwrap(MarketParamsLib.id(SLLHelpers.morphoIdleMarket(asset)))
        );

        MorphoHelpers.assertMorphoCap(vault, SLLHelpers.morphoIdleMarket(asset), type(uint184).max);

        assertEq(IMetaMorpho(vault).totalAssets(),    initialDeposit);
        assertEq(IERC20(vault).balanceOf(address(1)), initialDeposit * 1e18 / 10 ** IERC20Metadata(asset).decimals());

        if (sllDepositMax == 0 || sllDepositSlope == 0) return;

        _testERC4626Onboarding(vault, sllDepositMax / 10, sllDepositMax, sllDepositSlope, sllMaxSlippage, 10, true);
    }

    function _testVaultConfiguration(
        address asset,
        string  memory name,
        string  memory symbol,
        uint64  rho,
        address vault_,
        uint256 minVsr,
        uint256 maxVsr,
        uint256 depositCap,
        uint256 amount
    ) internal virtual {
        SparkLiquidityLayerContext memory ctx = _getSparkLiquidityLayerContext();

        ISparkVaultV2Like vault = ISparkVaultV2Like(vault_);

        bytes32 takeKey = RateLimitHelpers.makeAddressKey(
            MainnetController(ctx.controller).LIMIT_SPARK_VAULT_TAKE(),
            vault_
        );
        bytes32 transferKey = RateLimitHelpers.makeAddressAddressKey(
            MainnetController(ctx.controller).LIMIT_ASSET_TRANSFER(),
            vault.asset(),
            vault_
        );

        assertEq(vault.hasRole(vault.DEFAULT_ADMIN_ROLE(), Ethereum.SPARK_PROXY),         true);
        assertEq(vault.hasRole(vault.SETTER_ROLE(),        Ethereum.ALM_PROXY_FREEZABLE), false);
        assertEq(vault.hasRole(vault.TAKER_ROLE(),         Ethereum.ALM_PROXY),           false);

        assertEq(vault.getRoleMemberCount(vault.DEFAULT_ADMIN_ROLE()), 1);
        assertEq(vault.getRoleMemberCount(vault.SETTER_ROLE()),        0);
        assertEq(vault.getRoleMemberCount(vault.TAKER_ROLE()),         0);

        assertEq(vault.asset(),      asset);
        assertEq(vault.name(),       name);
        assertEq(vault.decimals(),   IERC20Metadata(vault.asset()).decimals());
        assertEq(vault.symbol(),     symbol);
        assertEq(vault.rho(),        rho);
        assertEq(vault.chi(),        uint192(1e27));
        assertEq(vault.vsr(),        1e27);
        assertEq(vault.minVsr(),     1e27);
        assertEq(vault.maxVsr(),     1e27);
        assertEq(vault.depositCap(), 0);
        assertLt(vault.rho(),        block.timestamp);

        assertEq(ctx.rateLimits.getCurrentRateLimit(takeKey),     0);
        assertEq(ctx.rateLimits.getCurrentRateLimit(transferKey), 0);

        _executeAllPayloadsAndBridges();

        assertEq(vault.hasRole(vault.DEFAULT_ADMIN_ROLE(), Ethereum.SPARK_PROXY),         true);
        assertEq(vault.hasRole(vault.SETTER_ROLE(),        Ethereum.ALM_PROXY_FREEZABLE), true);
        assertEq(vault.hasRole(vault.TAKER_ROLE(),         Ethereum.ALM_PROXY),           true);

        assertEq(vault.getRoleMemberCount(vault.DEFAULT_ADMIN_ROLE()), 1);
        assertEq(vault.getRoleMemberCount(vault.SETTER_ROLE()),        1);
        assertEq(vault.getRoleMemberCount(vault.TAKER_ROLE()),         1);

        assertEq(vault.minVsr(),     minVsr);
        assertEq(vault.maxVsr(),     maxVsr);
        assertEq(vault.depositCap(), depositCap);

        assertEq(ctx.rateLimits.getCurrentRateLimit(takeKey),     type(uint256).max);
        assertEq(ctx.rateLimits.getCurrentRateLimit(transferKey), type(uint256).max);

        vm.startPrank(Ethereum.ALM_PROXY_FREEZABLE);

        vm.expectRevert("SparkVault/vsr-too-low");
        vault.setVsr(minVsr - 1);

        vault.setVsr(minVsr);

        vm.expectRevert("SparkVault/vsr-too-high");
        vault.setVsr(maxVsr + 1);

        vault.setVsr(maxVsr);

        vm.stopPrank();

        uint256 initialChi = vault.nowChi();

        vm.prank(Ethereum.ALM_PROXY_FREEZABLE);
        vault.setVsr(TEN_PCT_APY);

        skip(1 days);

        assertGt(vault.nowChi(), initialChi);

        _testSparkVaultV2Integration(SparkVaultV2E2ETestParams({
            ctx:             ctx,
            vault:           vault_,
            takeKey:         takeKey,
            transferKey:     transferKey,
            takeAmount:      amount,
            transferAmount:  amount,
            userVaultAmount: amount,
            tolerance:       10
        }));
    }

    // spUSDT PAU E2E Steps

    function _runSpUsdtPauE2E() internal {
        SpUsdtPauE2EVars memory v;

        v.user          = makeAddr("user");
        v.depositAmount = 1_000_000e6;
        v.swapAmount    = 3_000_000e6;

        _spUsdtE2ESetUp(v);

        // Step 1: The Spark Vaults agents (planner agent) set the Ethereum and Arbitrum spUSDT VSR to 3% and the X Layer
        //         SLL relayer (ALM Relayer Multisig) sets the X Layer spUSDT VSR to 3% using the ALMProxyFreezable,
        //         below the sUSDS rate so the strategy covers what the users are owed.

        _spUsdtE2ESetVsr(ChainIdUtils.Ethereum());
        _spUsdtE2ESetVsr(ChainIdUtils.ArbitrumOne());
        _spUsdtE2ESetVsr(ChainIdUtils.XLayer());

        // Steps 2 to 4: The user deposits 1_000_000e6 USDT to the Ethereum spUSDT vault and 1_000_000e6 USDT0 to the
        //               Arbitrum and X Layer spUSDT vaults.

        v.ethShares    = _spUsdtE2EDeposit(ChainIdUtils.Ethereum(),    v);
        v.arbShares    = _spUsdtE2EDeposit(ChainIdUtils.ArbitrumOne(), v);
        v.xlayerShares = _spUsdtE2EDeposit(ChainIdUtils.XLayer(),      v);

        // Steps 5: The Ethereum Spark Vaults agents (planner agent) take 1_000_000e6 out of the
        //          spUSDT vaults using SparkVaultFacet.

        _spUsdtE2ETake(ChainIdUtils.Ethereum(),    v);

        // Steps 6 to 8: The Arbitrum Spark Vaults agent (planner agent) take 1_000_000e6 out of the spUSDT vault
        //               and bridges 1_000_000e6 USDT0 to the Ethereum spUSDT PAU using LayerZeroFacet and the
        //               message is relayed to Ethereum.

        _spUsdtE2ETake(ChainIdUtils.ArbitrumOne(), v);
        _spUsdtE2EBridgeToEthereum(ChainIdUtils.ArbitrumOne(), v);

        // Steps 9 to 11: The X Layer SLL relayer (ALM Relayer Multisig) takes 1_000_000e6 USDT0 out of the X Layer
        //                spUSDT vault and bridges it to the Ethereum spUSDT PAU using the ForeignController, and the
        //                message is relayed to Ethereum.

        _spUsdtE2ETake(ChainIdUtils.XLayer(), v);
        _spUsdtE2EBridgeToEthereum(ChainIdUtils.XLayer(), v);

        // Step 12: The SLL agent (planner agent) initiates a swap on the SLL PAU of 3_000_000e18 USDS for 3_000_000e6
        //          USDT, completed by the spUSDT PAU using SwapAssetFacet.

        _spUsdtE2ESwap(Ethereum.USDS, Ethereum.USDT, v.swapAmount * 1e12, v.swapAmount);

        // Step 13: The Ethereum Spark Vaults agent (planner agent) deposits 3_000_000e18 USDS to sUSDS using
        //          ERC4626Facet.

        _spUsdtE2EDepositSusds(v);

        // Step 14: Skip 1 day on Ethereum, Arbitrum and X Layer to let sUSDS and all spUSDT vaults accrue yield.

        v.ethOwed    = _spUsdtE2ESkipOneDay(ChainIdUtils.Ethereum(),    v.ethShares,    v.depositAmount);
        v.arbOwed    = _spUsdtE2ESkipOneDay(ChainIdUtils.ArbitrumOne(), v.arbShares,    v.depositAmount);
        v.xlayerOwed = _spUsdtE2ESkipOneDay(ChainIdUtils.XLayer(),      v.xlayerShares, v.depositAmount);

        _spUsdtE2ESelectFork(ChainIdUtils.Ethereum());

        _spUsdtE2EAssertSwapRateLimitsRecharged();

        // Step 15: The Ethereum Spark Vaults agent (planner agent) redeems the sUSDS for 3_000_000e18 USDS + interest
        //          using ERC4626Facet.

        _spUsdtE2ERedeemSusds(v);

        // Step 16: The SLL agent (planner agent) initiates a swap on the SLL PAU of USDT + interest for the USDS +
        //          interest, completed by the spUSDT PAU using SwapAssetFacet. The SLL sends USDT, so the spUSDT PAU
        //          sends amountOut * 1e12 USDS, the USDS dust below 1e12 stays in the spUSDT ALMProxy.

        v.usdtSwapped = v.usdsRedeemed / 1e12;

        _spUsdtE2ESwap(Ethereum.USDT, Ethereum.USDS, v.usdtSwapped, v.usdtSwapped * 1e12);

        // The sUSDS yield covers what the three vaults owe the user.
        assertGe(v.usdtSwapped, v.ethOwed + v.arbOwed + v.xlayerOwed);

        // Step 17: The Ethereum Spark Vaults agent (planner agent) transfers 1_000_000e6 USDT + interest to the
        //          Ethereum spUSDT vault using TransferAssetFacet.

        _spUsdtE2ETransferToVault(ChainIdUtils.Ethereum(), v.ethOwed);

        // Steps 18 and 19: The Ethereum Spark Vaults agent (planner agent) bridges 1_000_000e6 USDT + interest to the
        //                  Arbitrum spUSDT PAU using LayerZeroFacet and the message is relayed to Arbitrum.

        _spUsdtE2EBridgeFromEthereum(ChainIdUtils.ArbitrumOne(), v.arbOwed);

        // Step 20: The Arbitrum Spark Vaults agent (planner agent) transfers 1_000_000e6 USDT0 + interest to the
        //          Arbitrum spUSDT vault using TransferAssetFacet.

        _spUsdtE2ETransferToVault(ChainIdUtils.ArbitrumOne(), v.arbOwed);

        // Steps 21 and 22: The Ethereum Spark Vaults agent (planner agent) bridges 1_000_000e6 USDT + interest to the
        //                  X Layer SLL ALMProxy using LayerZeroFacet and the message is relayed to X Layer.

        _spUsdtE2EBridgeFromEthereum(ChainIdUtils.XLayer(), v.xlayerOwed);

        // Step 23: The X Layer SLL relayer (ALM Relayer Multisig) transfers 1_000_000e6 USDT0 + interest to the X Layer
        //          spUSDT vault using the ForeignController.

        _spUsdtE2ETransferToVault(ChainIdUtils.XLayer(), v.xlayerOwed);

        // Steps 24 to 26: The user redeems their spUSDT deposits and receives 1_000_000e6 USDT + interest on Ethereum
        //                 and 1_000_000e6 USDT0 + interest on Arbitrum and X Layer.

        _spUsdtE2ERedeem(ChainIdUtils.Ethereum(),    v.ethShares,    v.ethOwed,    v);
        _spUsdtE2ERedeem(ChainIdUtils.ArbitrumOne(), v.arbShares,    v.arbOwed,    v);
        _spUsdtE2ERedeem(ChainIdUtils.XLayer(),      v.xlayerShares, v.xlayerOwed, v);

        // The sUSDS yield above the spUSDT VSR and the USDS swap dust stay in the Ethereum spUSDT PAU, the Arbitrum
        // spUSDT PAU and the X Layer SLL ALMProxy are back to their pre-flow balances.

        assertEq(IERC20(XLayer.USDT0).balanceOf(XLayer.ALM_PROXY), v.xlayerProxyUsdt0);

        _spUsdtE2ESelectFork(ChainIdUtils.ArbitrumOne());

        assertEq(IERC20(Arbitrum.USDT0).balanceOf(Arbitrum.SPUSDT_PAU_ALM_PROXY), v.arbPauUsdt0);

        _spUsdtE2ESelectFork(ChainIdUtils.Ethereum());

        assertEq(IERC20(Ethereum.USDT).balanceOf(Ethereum.SPUSDT_PAU_ALM_PROXY), v.ethPauUsdt + v.usdtSwapped - v.ethOwed - v.arbOwed - v.xlayerOwed);
        assertEq(IERC20(Ethereum.USDS).balanceOf(Ethereum.SPUSDT_PAU_ALM_PROXY), v.ethPauUsds + v.usdsRedeemed - v.usdtSwapped * 1e12);
    }

    function _spUsdtE2ESetUp(SpUsdtPauE2EVars memory v) internal {
        // Each chain's clock is taken here and re-applied on every fork switch, see `_spUsdtE2ESelectFork`.

        chainData[ChainIdUtils.Ethereum()].domain.selectFork();

        _spUsdtPauE2ETimestamp[ChainIdUtils.Ethereum()] = block.timestamp;

        // The SLL ALMProxy needs idle USDS and USDT to complete the swaps.
        deal(Ethereum.USDS, Ethereum.ALM_PROXY, v.swapAmount * 1e12);
        deal(Ethereum.USDT, Ethereum.ALM_PROXY, v.swapAmount);

        deal(Ethereum.USDT, v.user, v.depositAmount);

        v.ethPauUsdt = IERC20(Ethereum.USDT).balanceOf(Ethereum.SPUSDT_PAU_ALM_PROXY);
        v.ethPauUsds = IERC20(Ethereum.USDS).balanceOf(Ethereum.SPUSDT_PAU_ALM_PROXY);

        chainData[ChainIdUtils.ArbitrumOne()].domain.selectFork();

        _spUsdtPauE2ETimestamp[ChainIdUtils.ArbitrumOne()] = block.timestamp;

        deal(Arbitrum.USDT0, v.user, v.depositAmount);

        v.arbPauUsdt0 = IERC20(Arbitrum.USDT0).balanceOf(Arbitrum.SPUSDT_PAU_ALM_PROXY);

        // Discard stale Ethereum -> Arbitrum packets so only this flow's messages are relayed.
        _drainLZPendingPackets(ChainIdUtils.ArbitrumOne());

        chainData[ChainIdUtils.XLayer()].domain.selectFork();

        _spUsdtPauE2ETimestamp[ChainIdUtils.XLayer()] = block.timestamp;

        deal(XLayer.USDT0, v.user, v.depositAmount);

        v.xlayerProxyUsdt0 = IERC20(XLayer.USDT0).balanceOf(XLayer.ALM_PROXY);

        // Discard stale Ethereum -> X Layer packets so only this flow's messages are relayed.
        _drainLZPendingPackets(ChainIdUtils.XLayer());
    }

    function _spUsdtE2ESelectFork(uint256 chainId) internal {
        chainData[chainId].domain.selectFork();

        vm.warp(_spUsdtPauE2ETimestamp[chainId]);
    }

    function _spUsdtE2ESetVsr(uint256 chainId) internal {
        _spUsdtE2ESelectFork(chainId);

        SpUsdtContext memory ctx = _getSpUsdtContext(chainId);

        bytes memory data = abi.encodeCall(ISparkVaultV2Like.setVsr, (THREE_PCT_VSR));

        if (chainId == ChainIdUtils.XLayer()) {
            // SETTER stays with the ALMProxyFreezable on X Layer.
            vm.prank(ctx.relayer);
            IALMProxyFreezableLike(XLayer.ALM_PROXY_FREEZABLE).doCall(ctx.vault, data);
        } else {
            _callAsAgent(ctx.relayer, ctx.plannerAgent, ctx.agent, ctx.vault, data, 0);
        }

        assertEq(ISparkVaultV2Like(ctx.vault).vsr(), THREE_PCT_VSR);
    }

    function _spUsdtE2EDeposit(uint256 chainId, SpUsdtPauE2EVars memory v) internal returns (uint256 shares) {
        _spUsdtE2ESelectFork(chainId);

        SpUsdtContext memory ctx = _getSpUsdtContext(chainId);

        ISparkVaultV2Like vault = ISparkVaultV2Like(ctx.vault);
        IERC20            asset = IERC20(ctx.asset);

        uint256 vaultBalance = asset.balanceOf(ctx.vault);
        uint256 totalAssets  = vault.totalAssets();
        uint256 totalSupply  = vault.totalSupply();

        assertEq(asset.balanceOf(v.user), v.depositAmount);
        assertEq(vault.balanceOf(v.user), 0);

        vm.startPrank(v.user);
        asset.forceApprove(ctx.vault, v.depositAmount);
        shares = vault.deposit(v.depositAmount, v.user);
        vm.stopPrank();

        assertEq(asset.balanceOf(v.user),    0);
        assertEq(asset.balanceOf(ctx.vault), vaultBalance + v.depositAmount);

        assertApproxEqAbs(vault.totalAssets(), totalAssets + v.depositAmount, 1);  // Rounding
        assertEq(vault.totalSupply(), totalSupply + shares);

        assertEq(vault.balanceOf(v.user), shares);

        assertApproxEqAbs(vault.convertToAssets(shares), v.depositAmount, 1);  // Rounding
    }

    function _spUsdtE2ETake(uint256 chainId, SpUsdtPauE2EVars memory v) internal {
        _spUsdtE2ESelectFork(chainId);

        SpUsdtContext memory ctx = _getSpUsdtContext(chainId);

        bytes32 takeKey = _getSpUsdtTakeRateLimitKey(ctx);

        uint256 takeLimit    = ctx.rateLimits.getCurrentRateLimit(takeKey);
        uint256 vaultBalance = IERC20(ctx.asset).balanceOf(ctx.vault);
        uint256 proxyBalance = IERC20(ctx.asset).balanceOf(ctx.proxy);
        uint256 totalAssets  = ISparkVaultV2Like(ctx.vault).totalAssets();
        uint256 totalSupply  = ISparkVaultV2Like(ctx.vault).totalSupply();

        if (ctx.legacy) {
            vm.prank(ctx.relayer);
            ForeignController(ctx.controller).takeFromSparkVault(ctx.vault, v.depositAmount);
        } else {
            _callAsAgent(
                ctx.relayer,
                ctx.plannerAgent,
                ctx.agent,
                ctx.controller,
                abi.encodeCall(ISparkVaultController.sparkVault_take, (ctx.vault, v.depositAmount)),
                0
            );
        }

        assertEq(ctx.rateLimits.getCurrentRateLimit(takeKey), _decreasedRateLimit(takeLimit, v.depositAmount));

        assertEq(IERC20(ctx.asset).balanceOf(ctx.vault), vaultBalance - v.depositAmount);
        assertEq(IERC20(ctx.asset).balanceOf(ctx.proxy), proxyBalance + v.depositAmount);

        // Taking moves idle liquidity out, it does not change the vault's accounting.
        assertEq(ISparkVaultV2Like(ctx.vault).totalAssets(), totalAssets);
        assertEq(ISparkVaultV2Like(ctx.vault).totalSupply(), totalSupply);
    }

    function _spUsdtE2EBridgeToEthereum(uint256 chainId, SpUsdtPauE2EVars memory v) internal {
        _spUsdtE2ESelectFork(chainId);

        SpUsdtContext memory ctx = _getSpUsdtContext(chainId);

        // Discard the packets to Ethereum sent before this step so only this flow's message is relayed.
        _drainLZPendingPacketsToSource(chainId);

        bytes32 transferKey = _getSpUsdtLayerZeroTransferRateLimitKey(ctx, Ethereum.USDT_OFT, LZ_EID_ETHEREUM);

        uint256 transferLimit = ctx.rateLimits.getCurrentRateLimit(transferKey);
        uint256 proxyBalance  = IERC20(ctx.asset).balanceOf(ctx.proxy);
        uint256 totalSupply   = IERC20(ctx.asset).totalSupply();

        uint64 sentNonce = ILZEndpointExtended(LZ_ENDPOINT).outboundNonce(ctx.oft, LZ_EID_ETHEREUM, _toBytes32(Ethereum.USDT_OFT)) + 1;

        _spUsdtE2ELayerZeroTransfer(ctx, LZ_EID_ETHEREUM, v.depositAmount);

        assertEq(ctx.rateLimits.getCurrentRateLimit(transferKey), _decreasedRateLimit(transferLimit, v.depositAmount));

        // USDT0 is burned on the source chain.
        assertEq(IERC20(ctx.asset).balanceOf(ctx.proxy), proxyBalance - v.depositAmount);
        assertEq(IERC20(ctx.asset).totalSupply(),        totalSupply  - v.depositAmount);

        _spUsdtE2ERelayToEthereum(ctx, chainId, sentNonce, v.depositAmount);
    }

    function _spUsdtE2ERelayToEthereum(SpUsdtContext memory ctx, uint256 chainId, uint64 sentNonce, uint256 amount) internal {
        _spUsdtE2ESelectFork(ChainIdUtils.Ethereum());

        IERC20 usdt = IERC20(Ethereum.USDT);

        uint256 proxyBalance   = usdt.balanceOf(Ethereum.SPUSDT_PAU_ALM_PROXY);
        uint256 adapterBalance = usdt.balanceOf(Ethereum.USDT_OFT);

        // The message can only be delivered if the Ethereum fork is not ahead of the source fork.
        assertLt(ILZEndpointExtended(LZ_ENDPOINT).lazyInboundNonce(Ethereum.USDT_OFT, ctx.endpointId, _toBytes32(ctx.oft)), sentNonce);

        _skipLZPendingNonces(Ethereum.USDT_OFT, ctx.endpointId, _toBytes32(ctx.oft), sentNonce);

        LZBridgeTesting.relayMessagesToSource(_getLZBridge(chainId), true, ctx.oft, Ethereum.USDT_OFT);

        _spUsdtE2ESelectFork(ChainIdUtils.Ethereum());

        // USDT is released from the OFT adapter on Ethereum.
        assertEq(usdt.balanceOf(Ethereum.SPUSDT_PAU_ALM_PROXY), proxyBalance   + amount);
        assertEq(usdt.balanceOf(Ethereum.USDT_OFT),             adapterBalance - amount);
    }

    function _spUsdtE2EBridgeFromEthereum(uint256 chainId, uint256 amount) internal {
        _spUsdtE2ESelectFork(ChainIdUtils.Ethereum());

        SpUsdtContext memory ctx         = _getSpUsdtContext(ChainIdUtils.Ethereum());
        SpUsdtContext memory destination = _getSpUsdtContext(chainId);

        bytes32 transferKey = _getSpUsdtLayerZeroTransferRateLimitKey(ctx, destination.oft, destination.endpointId);

        uint256 transferLimit  = ctx.rateLimits.getCurrentRateLimit(transferKey);
        uint256 proxyBalance   = IERC20(ctx.asset).balanceOf(ctx.proxy);
        uint256 adapterBalance = IERC20(ctx.asset).balanceOf(ctx.oft);

        uint64 sentNonce = ILZEndpointExtended(LZ_ENDPOINT).outboundNonce(ctx.oft, destination.endpointId, _toBytes32(destination.oft)) + 1;

        _spUsdtE2ELayerZeroTransfer(ctx, destination.endpointId, amount);

        assertEq(ctx.rateLimits.getCurrentRateLimit(transferKey), _decreasedRateLimit(transferLimit, amount));

        // USDT is locked in the OFT adapter on Ethereum.
        assertEq(IERC20(ctx.asset).balanceOf(ctx.proxy), proxyBalance   - amount);
        assertEq(IERC20(ctx.asset).balanceOf(ctx.oft),   adapterBalance + amount);

        _spUsdtE2ERelayFromEthereum(destination, chainId, sentNonce, amount);
    }

    function _spUsdtE2ERelayFromEthereum(SpUsdtContext memory ctx, uint256 chainId, uint64 sentNonce, uint256 amount) internal {
        _spUsdtE2ESelectFork(chainId);

        IERC20 usdt0 = IERC20(ctx.asset);

        uint256 proxyBalance = usdt0.balanceOf(ctx.proxy);
        uint256 totalSupply  = usdt0.totalSupply();

        // The message can only be delivered if the destination fork is not ahead of the Ethereum fork.
        assertLt(ILZEndpointExtended(LZ_ENDPOINT).lazyInboundNonce(ctx.oft, LZ_EID_ETHEREUM, _toBytes32(Ethereum.USDT_OFT)), sentNonce);

        _skipLZPendingNonces(ctx.oft, LZ_EID_ETHEREUM, _toBytes32(Ethereum.USDT_OFT), sentNonce);

        LZBridgeTesting.relayMessagesToDestination(_getLZBridge(chainId), true, Ethereum.USDT_OFT, ctx.oft);

        _spUsdtE2ESelectFork(chainId);

        // USDT0 is minted on the destination chain.
        assertEq(usdt0.balanceOf(ctx.proxy), proxyBalance + amount);
        assertEq(usdt0.totalSupply(),        totalSupply  + amount);
    }

    function _spUsdtE2ELayerZeroTransfer(SpUsdtContext memory ctx, uint32 destinationEndpointId, uint256 amount) internal {
        if (ctx.legacy) {
            uint256 nativeFee = _quoteLegacyLayerZeroTransfer(ctx.controller, ctx.oft, amount, destinationEndpointId);

            vm.deal(ctx.relayer, nativeFee);

            vm.prank(ctx.relayer);
            ForeignController(ctx.controller).transferTokenLayerZero{ value: nativeFee }(ctx.oft, amount, destinationEndpointId);

            return;
        }

        ( , ILayerZeroFacet.MessagingFee memory fee ) = ILayerZeroController(ctx.controller)
            .layerZero_quoteTransfer(ctx.oft, amount, destinationEndpointId);

        _callAsAgent(
            ctx.relayer,
            ctx.plannerAgent,
            ctx.agent,
            ctx.controller,
            abi.encodeCall(ILayerZeroController.layerZero_transfer, (ctx.oft, amount, destinationEndpointId)),
            fee.nativeFee
        );
    }

    function _spUsdtE2ESwap(address assetOut, address assetIn, uint256 amountOut, uint256 amountIn) internal {
        _spUsdtE2ESelectFork(ChainIdUtils.Ethereum());

        SpUsdtSwapRateLimits memory limits = _getSpUsdtSwapRateLimits(assetOut, assetIn);

        uint256 sllAssetOut = IERC20(assetOut).balanceOf(Ethereum.ALM_PROXY);
        uint256 sllAssetIn  = IERC20(assetIn).balanceOf(Ethereum.ALM_PROXY);
        uint256 pauAssetOut = IERC20(assetOut).balanceOf(Ethereum.SPUSDT_PAU_ALM_PROXY);
        uint256 pauAssetIn  = IERC20(assetIn).balanceOf(Ethereum.SPUSDT_PAU_ALM_PROXY);

        _callAsAgent(
            Ethereum.ALM_RELAYER_MULTISIG,
            Ethereum.PLANNER_ADMINISTERED_AGENT,
            Ethereum.SLL_ADMINISTERED_AGENT,
            Ethereum.SLL_PAU_CONTROLLER,
            abi.encodeCall(
                ISwapAssetController.swapAsset_initiateSwap,
                (Ethereum.SPUSDT_PAU_CONTROLLER, assetOut, assetIn, amountOut)
            ),
            0
        );

        _assertSpUsdtSwapRateLimits(limits, amountOut, amountIn);

        assertEq(IERC20(assetOut).balanceOf(Ethereum.ALM_PROXY),            sllAssetOut - amountOut);
        assertEq(IERC20(assetIn).balanceOf(Ethereum.ALM_PROXY),             sllAssetIn  + amountIn);
        assertEq(IERC20(assetOut).balanceOf(Ethereum.SPUSDT_PAU_ALM_PROXY), pauAssetOut + amountOut);
        assertEq(IERC20(assetIn).balanceOf(Ethereum.SPUSDT_PAU_ALM_PROXY),  pauAssetIn  - amountIn);
    }

    function _assertSpUsdtSwapRateLimits(SpUsdtSwapRateLimits memory limits, uint256 amountOut, uint256 amountIn) internal view {
        IRateLimits sllRateLimits = IRateLimits(Ethereum.SLL_PAU_RATE_LIMITS);
        IRateLimits pauRateLimits = IRateLimits(Ethereum.SPUSDT_PAU_RATE_LIMITS);

        assertEq(sllRateLimits.getCurrentRateLimit(limits.initiateKey),        _decreasedRateLimit(limits.initiateLimit, amountOut));
        assertEq(sllRateLimits.getCurrentRateLimit(limits.reverseInitiateKey), _increasedRateLimit(sllRateLimits, limits.reverseInitiateKey, limits.reverseInitiateLimit, amountIn));
        assertEq(pauRateLimits.getCurrentRateLimit(limits.completeKey),        _decreasedRateLimit(limits.completeLimit, amountIn));
        assertEq(pauRateLimits.getCurrentRateLimit(limits.reverseCompleteKey), _increasedRateLimit(pauRateLimits, limits.reverseCompleteKey, limits.reverseCompleteLimit, amountOut));
    }

    function _spUsdtE2EAssertSwapRateLimitsRecharged() internal view {
        SpUsdtSwapRateLimits memory limits = _getSpUsdtSwapRateLimits(Ethereum.USDS, Ethereum.USDT);

        assertEq(limits.initiateLimit, IRateLimits(Ethereum.SLL_PAU_RATE_LIMITS).getRateLimitData(limits.initiateKey).maxAmount);
        assertEq(limits.completeLimit, IRateLimits(Ethereum.SPUSDT_PAU_RATE_LIMITS).getRateLimitData(limits.completeKey).maxAmount);
    }

    function _spUsdtE2EDepositSusds(SpUsdtPauE2EVars memory v) internal {
        _spUsdtE2ESelectFork(ChainIdUtils.Ethereum());

        SpUsdtContext memory ctx = _getSpUsdtContext(ChainIdUtils.Ethereum());

        uint256 usdsAmount = v.swapAmount * 1e12;

        bytes32 depositKey = IERC4626Controller(ctx.controller).erc4626_getDepositRateLimitKey(Ethereum.SUSDS, Ethereum.USDS);

        uint256 depositLimit = ctx.rateLimits.getCurrentRateLimit(depositKey);
        uint256 usdsBalance  = IERC20(Ethereum.USDS).balanceOf(ctx.proxy);
        uint256 susdsBalance = IERC4626(Ethereum.SUSDS).balanceOf(ctx.proxy);  // The spUSDT PAU already holds the sUSDS backing.

        v.susdsShares = IERC4626(Ethereum.SUSDS).previewDeposit(usdsAmount);

        _callAsAgent(
            ctx.relayer,
            ctx.plannerAgent,
            ctx.agent,
            ctx.controller,
            abi.encodeCall(IERC4626Controller.erc4626_deposit, (Ethereum.SUSDS, usdsAmount, v.susdsShares)),
            0
        );

        assertEq(ctx.rateLimits.getCurrentRateLimit(depositKey), _decreasedRateLimit(depositLimit, usdsAmount));

        assertEq(IERC20(Ethereum.USDS).balanceOf(ctx.proxy),    usdsBalance  - usdsAmount);
        assertEq(IERC4626(Ethereum.SUSDS).balanceOf(ctx.proxy), susdsBalance + v.susdsShares);

        assertApproxEqAbs(IERC4626(Ethereum.SUSDS).convertToAssets(v.susdsShares), usdsAmount, 2);  // Rounding
    }

    function _spUsdtE2ESkipOneDay(uint256 chainId, uint256 shares, uint256 depositAmount) internal returns (uint256 owed) {
        _spUsdtE2ESelectFork(chainId);

        skip(1 days);

        _spUsdtPauE2ETimestamp[chainId] = block.timestamp;

        owed = ISparkVaultV2Like(_getSpUsdtContext(chainId).vault).convertToAssets(shares);

        assertGt(owed, depositAmount);  // Interest owed to the user
    }

    function _spUsdtE2ERedeemSusds(SpUsdtPauE2EVars memory v) internal {
        _spUsdtE2ESelectFork(ChainIdUtils.Ethereum());

        SpUsdtContext memory ctx = _getSpUsdtContext(ChainIdUtils.Ethereum());

        bytes32 depositKey  = IERC4626Controller(ctx.controller).erc4626_getDepositRateLimitKey(Ethereum.SUSDS, Ethereum.USDS);
        bytes32 withdrawKey = IERC4626Controller(ctx.controller).erc4626_getWithdrawRateLimitKey(Ethereum.SUSDS);

        uint256 depositLimit  = ctx.rateLimits.getCurrentRateLimit(depositKey);
        uint256 withdrawLimit = ctx.rateLimits.getCurrentRateLimit(withdrawKey);
        uint256 usdsBalance   = IERC20(Ethereum.USDS).balanceOf(ctx.proxy);
        uint256 susdsBalance  = IERC4626(Ethereum.SUSDS).balanceOf(ctx.proxy);

        v.usdsRedeemed = IERC4626(Ethereum.SUSDS).previewRedeem(v.susdsShares);

        assertGt(v.usdsRedeemed, v.swapAmount * 1e12);  // Interest accrued

        _callAsAgent(
            ctx.relayer,
            ctx.plannerAgent,
            ctx.agent,
            ctx.controller,
            abi.encodeCall(IERC4626Controller.erc4626_redeem, (Ethereum.SUSDS, v.susdsShares, v.usdsRedeemed)),
            0
        );

        assertEq(ctx.rateLimits.getCurrentRateLimit(withdrawKey), _decreasedRateLimit(withdrawLimit, v.usdsRedeemed));
        assertEq(ctx.rateLimits.getCurrentRateLimit(depositKey),  _increasedRateLimit(ctx.rateLimits, depositKey, depositLimit, v.usdsRedeemed));

        assertEq(IERC20(Ethereum.USDS).balanceOf(ctx.proxy),    usdsBalance  + v.usdsRedeemed);
        assertEq(IERC4626(Ethereum.SUSDS).balanceOf(ctx.proxy), susdsBalance - v.susdsShares);
    }

    function _spUsdtE2ETransferToVault(uint256 chainId, uint256 amount) internal {
        _spUsdtE2ESelectFork(chainId);

        SpUsdtContext memory ctx = _getSpUsdtContext(chainId);

        bytes32 transferKey = _getSpUsdtTransferRateLimitKey(ctx);

        uint256 transferLimit = ctx.rateLimits.getCurrentRateLimit(transferKey);
        uint256 proxyBalance  = IERC20(ctx.asset).balanceOf(ctx.proxy);
        uint256 vaultBalance  = IERC20(ctx.asset).balanceOf(ctx.vault);

        if (ctx.legacy) {
            vm.prank(ctx.relayer);
            ForeignController(ctx.controller).transferAsset(ctx.asset, ctx.vault, amount);
        } else {
            _callAsAgent(
                ctx.relayer,
                ctx.plannerAgent,
                ctx.agent,
                ctx.controller,
                abi.encodeCall(ITransferAssetController.transferAsset_transfer, (ctx.asset, ctx.vault, amount)),
                0
            );
        }

        assertEq(ctx.rateLimits.getCurrentRateLimit(transferKey), _decreasedRateLimit(transferLimit, amount));

        assertEq(IERC20(ctx.asset).balanceOf(ctx.proxy), proxyBalance - amount);
        assertEq(IERC20(ctx.asset).balanceOf(ctx.vault), vaultBalance + amount);
    }

    function _spUsdtE2ERedeem(uint256 chainId, uint256 shares, uint256 owed, SpUsdtPauE2EVars memory v) internal {
        _spUsdtE2ESelectFork(chainId);

        SpUsdtContext memory ctx = _getSpUsdtContext(chainId);

        ISparkVaultV2Like vault = ISparkVaultV2Like(ctx.vault);
        IERC20            asset = IERC20(ctx.asset);

        uint256 vaultBalance = asset.balanceOf(ctx.vault);
        uint256 totalAssets  = vault.totalAssets();
        uint256 totalSupply  = vault.totalSupply();

        assertEq(asset.balanceOf(v.user), 0);
        assertEq(vault.balanceOf(v.user), shares);

        assertEq(vault.convertToAssets(shares), owed);

        vm.prank(v.user);
        vault.redeem(shares, v.user, v.user);

        assertEq(asset.balanceOf(v.user),    owed);
        assertEq(asset.balanceOf(ctx.vault), vaultBalance - owed);

        assertApproxEqAbs(vault.totalAssets(), totalAssets - owed, 1);  // Rounding
        assertEq(vault.totalSupply(), totalSupply - shares);

        assertEq(vault.balanceOf(v.user), 0);
    }

    // spUSDC PAU E2E Steps

    function _runSpUsdcPauE2E() internal {
        SpUsdcPauE2EVars memory v;

        v.user               = makeAddr("user");
        v.depositAmount      = 1_000_000e6;
        v.xlayerMorphoAmount = 100_000e6;
        v.xlayerBridgeAmount = 900_000e6;

        _spUsdcE2ESetUp(v);

        // Step 1: The Spark Vaults agents (planner agent on Ethereum, ALM Relayer Multisig as a direct actor on X Layer)
        //         set the Ethereum and X Layer spUSDC VSR to 3%.

        _spUsdcE2ESetVsr(ChainIdUtils.Ethereum());
        _spUsdcE2ESetVsr(ChainIdUtils.XLayer());

        // Steps 2 and 3: The user deposits 1_000_000e6 USDC to the Ethereum and X Layer spUSDC vaults.

        v.ethShares    = _spUsdcE2EDeposit(ChainIdUtils.Ethereum(), v);
        v.xlayerShares = _spUsdcE2EDeposit(ChainIdUtils.XLayer(),   v);

        // Steps 4 and 5: The Spark Vaults agents take 1_000_000e6 USDC out of the Ethereum and X Layer spUSDC vaults
        //                using SparkVaultFacet.

        _spUsdcE2ETake(ChainIdUtils.Ethereum(), v);
        _spUsdcE2ETake(ChainIdUtils.XLayer(),   v);

        // Step 6: The X Layer Spark Vaults agent deposits 100_000e6 USDC to the X Layer Morpho USDC vault using
        //         ERC4626Facet.

        v.morphoShares = _spUsdcE2EDepositERC4626(ChainIdUtils.XLayer(), v.xlayerMorphoAmount, v);

        // Steps 7 and 8: The X Layer Spark Vaults agent bridges 900_000e6 USDC to the Ethereum spUSDC PAU using
        //                CCTPFacet and the message is relayed to Ethereum.

        _spUsdcE2EBridge(ChainIdUtils.XLayer(), v.xlayerBridgeAmount);

        // Step 9: The Ethereum Spark Vaults agent deposits 1_900_000e6 USDC to sUSDC using ERC4626Facet.

        v.susdcShares = _spUsdcE2EDepositERC4626(ChainIdUtils.Ethereum(), v.depositAmount + v.xlayerBridgeAmount, v);

        // Step 10: Skip 1 day on Ethereum and X Layer to let sUSDC and both spUSDC vaults accrue yield.

        v.ethOwed    = _spUsdcE2ESkipOneDay(ChainIdUtils.Ethereum(), v.ethShares,    v.depositAmount);
        v.xlayerOwed = _spUsdcE2ESkipOneDay(ChainIdUtils.XLayer(),   v.xlayerShares, v.depositAmount);

        // Step 11: The Ethereum Spark Vaults agent redeems the sUSDC for 1_900_000e6 USDC + interest using
        //          ERC4626Facet.

        v.usdcRedeemed = _spUsdcE2ERedeemERC4626(ChainIdUtils.Ethereum(), v.susdcShares, v.depositAmount + v.xlayerBridgeAmount, v);

        // Step 12: The X Layer Spark Vaults agent redeems the Morpho USDC vault shares for 100_000e6 USDC using
        //          ERC4626Facet.

        v.morphoRedeemed = _spUsdcE2ERedeemERC4626(ChainIdUtils.XLayer(), v.morphoShares, v.xlayerMorphoAmount, v);

        // The X Layer PAU is short of what its vault owes the user by the amount it bridged out plus the interest
        // owed, the Ethereum PAU bridges that back.
        v.bridgedBack = v.xlayerOwed - v.morphoRedeemed;

        // The sUSDC yield covers what the two vaults owe the user.
        assertGe(v.usdcRedeemed + v.morphoRedeemed, v.ethOwed + v.xlayerOwed);

        // Step 13: The Ethereum Spark Vaults agent transfers 1_000_000e6 USDC + interest to the Ethereum spUSDC vault
        //          using TransferAssetFacet.

        _spUsdcE2ETransferToVault(ChainIdUtils.Ethereum(), v.ethOwed);

        // Steps 14 and 15: The Ethereum Spark Vaults agent bridges 900_000e6 USDC + interest to the X Layer spUSDC
        //                  PAU using CCTPFacet and the message is relayed to X Layer.

        _spUsdcE2EBridge(ChainIdUtils.Ethereum(), v.bridgedBack);

        // Step 16: The X Layer Spark Vaults agent transfers 1_000_000e6 USDC + interest to the X Layer spUSDC vault
        //          using TransferAssetFacet.

        _spUsdcE2ETransferToVault(ChainIdUtils.XLayer(), v.xlayerOwed);

        // Steps 17 and 18: The user redeems their spUSDC deposits and receives 1_000_000e6 USDC + interest on
        //                  Ethereum and X Layer.

        _spUsdcE2ERedeem(ChainIdUtils.Ethereum(), v.ethShares,    v.ethOwed,    v);
        _spUsdcE2ERedeem(ChainIdUtils.XLayer(),   v.xlayerShares, v.xlayerOwed, v);

        // The X Layer spUSDC PAU is back to its pre-flow balances plus the Morpho USDC vault performance fee shares it
        // received as fee recipient, the yield above the spUSDC VSR stays in the Ethereum spUSDC PAU.

        assertGt(v.morphoFeeShares, 0);

        assertEq(IERC20(XLayer.USDC).balanceOf(XLayer.SPUSDC_PAU_ALM_PROXY),                   v.xlayerPauUsdc);
        assertEq(IERC4626(XLayer.MORPHO_VAULT_V2_USDC).balanceOf(XLayer.SPUSDC_PAU_ALM_PROXY), v.xlayerPauMorphoShares + v.morphoFeeShares);

        _spUsdcE2ESelectFork(ChainIdUtils.Ethereum());

        assertEq(IERC20(Ethereum.USDC).balanceOf(Ethereum.SPUSDC_PAU_ALM_PROXY),    v.ethPauUsdc + v.usdcRedeemed - v.ethOwed - v.bridgedBack);
        assertEq(IERC4626(Ethereum.SUSDC).balanceOf(Ethereum.SPUSDC_PAU_ALM_PROXY), v.ethPauSusdc);

        // Every live rate limit key of the Ethereum and X Layer spUSDC PAUs was exercised by the flow.

        _spUsdcE2EAssertRateLimitKeysCovered(ChainIdUtils.Ethereum());
        _spUsdcE2EAssertRateLimitKeysCovered(ChainIdUtils.XLayer());
    }

    function _spUsdcE2ESetUp(SpUsdcPauE2EVars memory v) internal {
        // Each chain's clock is taken here and re-applied on every fork switch, see `_spUsdcE2ESelectFork`.

        chainData[ChainIdUtils.Ethereum()].domain.selectFork();

        _spUsdcPauE2ETimestamp[ChainIdUtils.Ethereum()] = block.timestamp;

        deal(Ethereum.USDC, v.user, v.depositAmount);

        v.ethPauUsdc  = IERC20(Ethereum.USDC).balanceOf(Ethereum.SPUSDC_PAU_ALM_PROXY);
        v.ethPauSusdc = IERC4626(Ethereum.SUSDC).balanceOf(Ethereum.SPUSDC_PAU_ALM_PROXY);

        chainData[ChainIdUtils.XLayer()].domain.selectFork();

        _spUsdcPauE2ETimestamp[ChainIdUtils.XLayer()] = block.timestamp;

        deal(XLayer.USDC, v.user, v.depositAmount);

        v.xlayerPauUsdc         = IERC20(XLayer.USDC).balanceOf(XLayer.SPUSDC_PAU_ALM_PROXY);
        v.xlayerPauMorphoShares = IERC4626(XLayer.MORPHO_VAULT_V2_USDC).balanceOf(XLayer.SPUSDC_PAU_ALM_PROXY);
    }

    function _spUsdcE2ESelectFork(uint256 chainId) internal {
        chainData[chainId].domain.selectFork();

        vm.warp(_spUsdcPauE2ETimestamp[chainId]);
    }

    function _spUsdcE2ESetVsr(uint256 chainId) internal {
        _spUsdcE2ESelectFork(chainId);

        SpUsdcContext memory ctx = _getSpUsdcContext(chainId);

        _spUsdcE2ECallAsAgent(ctx, ctx.vault, abi.encodeCall(ISparkVaultV2Like.setVsr, (THREE_PCT_VSR)));

        assertEq(ISparkVaultV2Like(ctx.vault).vsr(), THREE_PCT_VSR);
    }

    function _spUsdcE2EDeposit(uint256 chainId, SpUsdcPauE2EVars memory v) internal returns (uint256 shares) {
        _spUsdcE2ESelectFork(chainId);

        SpUsdcContext memory ctx = _getSpUsdcContext(chainId);

        ISparkVaultV2Like vault = ISparkVaultV2Like(ctx.vault);
        IERC20            asset = IERC20(ctx.asset);

        uint256 vaultBalance = asset.balanceOf(ctx.vault);
        uint256 totalAssets  = vault.totalAssets();
        uint256 totalSupply  = vault.totalSupply();

        assertEq(asset.balanceOf(v.user), v.depositAmount);
        assertEq(vault.balanceOf(v.user), 0);

        vm.startPrank(v.user);
        asset.forceApprove(ctx.vault, v.depositAmount);
        shares = vault.deposit(v.depositAmount, v.user);
        vm.stopPrank();

        assertEq(asset.balanceOf(v.user),    0);
        assertEq(asset.balanceOf(ctx.vault), vaultBalance + v.depositAmount);

        assertApproxEqAbs(vault.totalAssets(), totalAssets + v.depositAmount, 1);  // Rounding
        assertEq(vault.totalSupply(), totalSupply + shares);

        assertEq(vault.balanceOf(v.user), shares);

        assertApproxEqAbs(vault.convertToAssets(shares), v.depositAmount, 1);  // Rounding
    }

    function _spUsdcE2ETake(uint256 chainId, SpUsdcPauE2EVars memory v) internal {
        _spUsdcE2ESelectFork(chainId);

        SpUsdcContext memory ctx = _getSpUsdcContext(chainId);

        bytes32 takeKey = ISparkVaultController(ctx.controller).sparkVault_getTakeRateLimitKey(ctx.vault);

        uint256 takeLimit    = ctx.rateLimits.getCurrentRateLimit(takeKey);
        uint256 vaultBalance = IERC20(ctx.asset).balanceOf(ctx.vault);
        uint256 proxyBalance = IERC20(ctx.asset).balanceOf(ctx.proxy);
        uint256 totalAssets  = ISparkVaultV2Like(ctx.vault).totalAssets();
        uint256 totalSupply  = ISparkVaultV2Like(ctx.vault).totalSupply();

        _spUsdcE2ECallAsAgent(
            ctx,
            ctx.controller,
            abi.encodeCall(ISparkVaultController.sparkVault_take, (ctx.vault, v.depositAmount))
        );

        assertEq(ctx.rateLimits.getCurrentRateLimit(takeKey), _decreasedRateLimit(takeLimit, v.depositAmount));

        assertEq(IERC20(ctx.asset).balanceOf(ctx.vault), vaultBalance - v.depositAmount);
        assertEq(IERC20(ctx.asset).balanceOf(ctx.proxy), proxyBalance + v.depositAmount);

        // Taking moves idle liquidity out, it does not change the vault's accounting.
        assertEq(ISparkVaultV2Like(ctx.vault).totalAssets(), totalAssets);
        assertEq(ISparkVaultV2Like(ctx.vault).totalSupply(), totalSupply);

        _spUsdcE2ERecordUsedKey(chainId, takeKey);
    }

    function _spUsdcE2EDepositERC4626(uint256 chainId, uint256 amount, SpUsdcPauE2EVars memory v) internal returns (uint256 shares) {
        _spUsdcE2ESelectFork(chainId);

        SpUsdcContext memory ctx = _getSpUsdcContext(chainId);

        _spUsdcE2EAccrueYieldVault(chainId, v);

        bytes32 depositKey = IERC4626Controller(ctx.controller).erc4626_getDepositRateLimitKey(ctx.yieldVault, ctx.asset);

        uint256 depositLimit = ctx.rateLimits.getCurrentRateLimit(depositKey);
        uint256 assetBalance = IERC20(ctx.asset).balanceOf(ctx.proxy);
        uint256 shareBalance = IERC4626(ctx.yieldVault).balanceOf(ctx.proxy);  // The PAU can already hold backing.

        shares = IERC4626(ctx.yieldVault).previewDeposit(amount);

        _spUsdcE2ECallAsAgent(
            ctx,
            ctx.controller,
            abi.encodeCall(IERC4626Controller.erc4626_deposit, (ctx.yieldVault, amount, shares))
        );

        assertEq(ctx.rateLimits.getCurrentRateLimit(depositKey), _decreasedRateLimit(depositLimit, amount));

        assertEq(IERC20(ctx.asset).balanceOf(ctx.proxy),        assetBalance - amount);
        assertEq(IERC4626(ctx.yieldVault).balanceOf(ctx.proxy), shareBalance + shares);

        assertApproxEqAbs(IERC4626(ctx.yieldVault).convertToAssets(shares), amount, 2);  // Rounding

        _spUsdcE2ERecordUsedKey(chainId, depositKey);
    }

    function _spUsdcE2ERedeemERC4626(uint256 chainId, uint256 shares, uint256 deposited, SpUsdcPauE2EVars memory v)
        internal returns (uint256 redeemed)
    {
        _spUsdcE2ESelectFork(chainId);

        SpUsdcContext memory ctx = _getSpUsdcContext(chainId);

        _spUsdcE2EAccrueYieldVault(chainId, v);

        bytes32 depositKey  = IERC4626Controller(ctx.controller).erc4626_getDepositRateLimitKey(ctx.yieldVault, ctx.asset);
        bytes32 withdrawKey = IERC4626Controller(ctx.controller).erc4626_getWithdrawRateLimitKey(ctx.yieldVault);

        uint256 depositLimit  = ctx.rateLimits.getCurrentRateLimit(depositKey);
        uint256 withdrawLimit = ctx.rateLimits.getCurrentRateLimit(withdrawKey);
        uint256 assetBalance  = IERC20(ctx.asset).balanceOf(ctx.proxy);
        uint256 shareBalance  = IERC4626(ctx.yieldVault).balanceOf(ctx.proxy);

        redeemed = IERC4626(ctx.yieldVault).previewRedeem(shares);

        if (chainId == ChainIdUtils.XLayer()) {
            // Morpho Vault V2 accrues interest once per transaction (`firstTotalAssets` is transient) and the whole
            // test is one transaction, so the vault shows no interest after the deposit step.
            assertApproxEqAbs(redeemed, deposited, 1);  // Rounding
        } else {
            assertGt(redeemed, deposited);  // Interest accrued
        }

        _spUsdcE2ECallAsAgent(
            ctx,
            ctx.controller,
            abi.encodeCall(IERC4626Controller.erc4626_redeem, (ctx.yieldVault, shares, redeemed))
        );

        assertEq(ctx.rateLimits.getCurrentRateLimit(withdrawKey), _decreasedRateLimit(withdrawLimit, redeemed));
        assertEq(ctx.rateLimits.getCurrentRateLimit(depositKey),  _increasedRateLimit(ctx.rateLimits, depositKey, depositLimit, redeemed));

        assertEq(IERC20(ctx.asset).balanceOf(ctx.proxy),        assetBalance + redeemed);
        assertEq(IERC4626(ctx.yieldVault).balanceOf(ctx.proxy), shareBalance - shares);

        _spUsdcE2ERecordUsedKey(chainId, depositKey);
        _spUsdcE2ERecordUsedKey(chainId, withdrawKey);
    }

    // The X Layer spUSDC PAU ALMProxy is the performance fee recipient of the X Layer Morpho USDC vault, which mints
    // the fee shares on the first interaction of a block. Accruing before a step keeps them out of its share deltas.
    function _spUsdcE2EAccrueYieldVault(uint256 chainId, SpUsdcPauE2EVars memory v) internal {
        if (chainId != ChainIdUtils.XLayer()) return;

        SpUsdcContext memory ctx = _getSpUsdcContext(chainId);

        assertEq(IMorphoVaultV2Like(ctx.yieldVault).performanceFeeRecipient(), ctx.proxy);

        uint256 shareBalance = IERC4626(ctx.yieldVault).balanceOf(ctx.proxy);

        IMorphoVaultV2Like(ctx.yieldVault).accrueInterest();

        v.morphoFeeShares += IERC4626(ctx.yieldVault).balanceOf(ctx.proxy) - shareBalance;
    }

    // Bridges USDC from the spUSDC PAU on `chainId` to the spUSDC PAU on the other chain and relays the message.
    function _spUsdcE2EBridge(uint256 chainId, uint256 amount) internal {
        uint256 destinationChainId = chainId == ChainIdUtils.Ethereum() ? ChainIdUtils.XLayer() : ChainIdUtils.Ethereum();

        SpUsdcContext memory ctx            = _getSpUsdcContext(chainId);
        SpUsdcContext memory destinationCtx = _getSpUsdcContext(destinationChainId);

        _spUsdcE2ESelectFork(destinationChainId);

        uint256 destinationProxyBalance = IERC20(destinationCtx.asset).balanceOf(destinationCtx.proxy);
        uint256 destinationTotalSupply  = IERC20(destinationCtx.asset).totalSupply();

        _spUsdcE2ESelectFork(chainId);

        bytes32 aggregateKey = IPAUControllerLike(ctx.controller).cctp_toCCTPRateLimitKey();
        bytes32 domainKey    = IPAUControllerLike(ctx.controller).cctp_getToDomainRateLimitKey(destinationCtx.cctpDomain);

        uint256 aggregateLimit = ctx.rateLimits.getCurrentRateLimit(aggregateKey);
        uint256 domainLimit    = ctx.rateLimits.getCurrentRateLimit(domainKey);
        uint256 proxyBalance   = IERC20(ctx.asset).balanceOf(ctx.proxy);
        uint256 totalSupply    = IERC20(ctx.asset).totalSupply();

        _spUsdcE2ECallAsAgent(
            ctx,
            ctx.controller,
            abi.encodeCall(IPAUControllerLike.cctp_transfer, (amount, destinationCtx.cctpDomain, 0))
        );

        assertEq(ctx.rateLimits.getCurrentRateLimit(aggregateKey), _decreasedRateLimit(aggregateLimit, amount));
        assertEq(ctx.rateLimits.getCurrentRateLimit(domainKey),    _decreasedRateLimit(domainLimit,    amount));

        // The USDC is burned on the source chain.
        assertEq(IERC20(ctx.asset).balanceOf(ctx.proxy), proxyBalance - amount);
        assertEq(IERC20(ctx.asset).totalSupply(),        totalSupply  - amount);

        _spUsdcE2ERecordUsedKey(chainId, aggregateKey);
        _spUsdcE2ERecordUsedKey(chainId, domainKey);

        Bridge storage bridge = chainData[ChainIdUtils.XLayer()].bridges[XLAYER_CCTP_V2_BRIDGE_INDEX];

        if (chainId == ChainIdUtils.Ethereum()) {
            CCTPV2BridgeTesting.relayMessagesToDestination(bridge, true);
        } else {
            CCTPV2BridgeTesting.relayMessagesToSource(bridge, true);
        }

        _spUsdcE2ESelectFork(destinationChainId);

        // The full amount is minted to the destination spUSDC PAU ALMProxy, no fee is taken.
        assertEq(IERC20(destinationCtx.asset).balanceOf(destinationCtx.proxy), destinationProxyBalance + amount);
        assertEq(IERC20(destinationCtx.asset).totalSupply(),                   destinationTotalSupply  + amount);
    }

    function _spUsdcE2ESkipOneDay(uint256 chainId, uint256 shares, uint256 depositAmount) internal returns (uint256 owed) {
        _spUsdcE2ESelectFork(chainId);

        skip(1 days);

        _spUsdcPauE2ETimestamp[chainId] = block.timestamp;

        owed = ISparkVaultV2Like(_getSpUsdcContext(chainId).vault).convertToAssets(shares);

        assertGt(owed, depositAmount);  // Interest owed to the user
    }

    function _spUsdcE2ETransferToVault(uint256 chainId, uint256 amount) internal {
        _spUsdcE2ESelectFork(chainId);

        SpUsdcContext memory ctx = _getSpUsdcContext(chainId);

        bytes32 transferKey = ITransferAssetController(ctx.controller).transferAsset_getTransferRateLimitKey(ctx.asset, ctx.vault);

        uint256 transferLimit = ctx.rateLimits.getCurrentRateLimit(transferKey);
        uint256 proxyBalance  = IERC20(ctx.asset).balanceOf(ctx.proxy);
        uint256 vaultBalance  = IERC20(ctx.asset).balanceOf(ctx.vault);

        _spUsdcE2ECallAsAgent(
            ctx,
            ctx.controller,
            abi.encodeCall(ITransferAssetController.transferAsset_transfer, (ctx.asset, ctx.vault, amount))
        );

        assertEq(ctx.rateLimits.getCurrentRateLimit(transferKey), _decreasedRateLimit(transferLimit, amount));

        assertEq(IERC20(ctx.asset).balanceOf(ctx.proxy), proxyBalance - amount);
        assertEq(IERC20(ctx.asset).balanceOf(ctx.vault), vaultBalance + amount);

        _spUsdcE2ERecordUsedKey(chainId, transferKey);
    }

    function _spUsdcE2ERedeem(uint256 chainId, uint256 shares, uint256 owed, SpUsdcPauE2EVars memory v) internal {
        _spUsdcE2ESelectFork(chainId);

        SpUsdcContext memory ctx = _getSpUsdcContext(chainId);

        ISparkVaultV2Like vault = ISparkVaultV2Like(ctx.vault);
        IERC20            asset = IERC20(ctx.asset);

        uint256 vaultBalance = asset.balanceOf(ctx.vault);
        uint256 totalAssets  = vault.totalAssets();
        uint256 totalSupply  = vault.totalSupply();

        assertEq(asset.balanceOf(v.user), 0);
        assertEq(vault.balanceOf(v.user), shares);

        assertEq(vault.convertToAssets(shares), owed);

        vm.prank(v.user);
        vault.redeem(shares, v.user, v.user);

        assertEq(asset.balanceOf(v.user),    owed);
        assertEq(asset.balanceOf(ctx.vault), vaultBalance - owed);

        assertApproxEqAbs(vault.totalAssets(), totalAssets - owed, 1);  // Rounding
        assertEq(vault.totalSupply(), totalSupply - shares);

        assertEq(vault.balanceOf(v.user), 0);
    }

    function _spUsdcE2EAssertRateLimitKeysCovered(uint256 chainId) internal {
        bytes32[] memory rateLimitKeys = _getSpUsdcRateLimitKeys(chainId);
        bytes32[] memory usedKeys      = _spUsdcPauE2EUsedKeys[chainId];

        assertGt(rateLimitKeys.length, 0);

        rateLimitKeys = _removeAll(rateLimitKeys, usedKeys);

        assertEq(rateLimitKeys.length, 0, "Rate limit keys not fully covered");
    }

    function _spUsdcE2ERecordUsedKey(uint256 chainId, bytes32 key) internal {
        bytes32[] storage usedKeys = _spUsdcPauE2EUsedKeys[chainId];

        for (uint256 i = 0; i < usedKeys.length; ++i) {
            if (usedKeys[i] == key) return;
        }

        usedKeys.push(key);
    }

    function _spUsdcE2ECallAsAgent(SpUsdcContext memory ctx, address target, bytes memory data) internal {
        if (ctx.plannerAgent == address(0)) {
            vm.prank(ctx.relayer);
            IAdministeredAgentLike(ctx.agent).call(target, data);
        } else {
            _callAsAgent(ctx.relayer, ctx.plannerAgent, ctx.agent, target, data, 0);
        }
    }

    /**********************************************************************************************/
    /*** Test runners                                                                           ***/
    /**********************************************************************************************/

    function _runE2ESLLCrossChainTestForAllDomains(bool isPostExecution) internal {
        address legacyMainnetController = _getSparkLiquidityLayerContext(ChainIdUtils.Ethereum()).controller;

        string memory prefix = isPostExecution ? "POST EXECUTION" : "PRE EXECUTION";

        console2.log(prefix, "E2E cross chain tests starting");

        for (uint256 i = 0; i < allChains.length; ++i) {
            if (
                allChains[i] == ChainIdUtils.Ethereum()  ||
                allChains[i] == ChainIdUtils.Gnosis()    ||
                allChains[i] == ChainIdUtils.XLayer()    ||
                allChains[i] == ChainIdUtils.Robinhood() ||
                allChains[i] == ChainIdUtils.Optimism()  ||
                allChains[i] == ChainIdUtils.Unichain()  ||
                allChains[i] == ChainIdUtils.Avalanche()
            ) continue;

            uint256 domainChainId = chainData[allChains[i]].domain.chain.chainId;

            address legacyDomainController = _getSparkLiquidityLayerContext(domainChainId, isPostExecution).controller;

            _mintUSDSAndSwapToUSDC(1_000_000e6, legacyMainnetController);

            _bridgeUSDCToDomain(1_000_000e6, domainChainId, legacyMainnetController);

            _depositAndWithdrawFromPSM3(1_000_000e6, domainChainId, legacyDomainController);

            // Circle paused CCTP V1 on 2026-12-01, so USDC only returns to Ethereum through the Diamond PAUs' CCTP V2
            // route; the legacy controllers' V1 route can no longer send.
            address pauController = _getSLLPAUContext(domainChainId, isPostExecution).controller;

            _bridgeUSDCToMainnet_pau(1_000_000e6, domainChainId, pauController, isPostExecution);

            _swapUSDCToUSDSAndBurn(1_000_000e6, legacyMainnetController);

            // Every message of this leg has been relayed, so drop the recorded logs. Otherwise they accumulate across
            // all legs and the spell execution, and re-encoding them exceeds the EVM memory limit (MemoryLimitOOG).
            chainData[ChainIdUtils.Ethereum()].domain.selectFork();

            _clearLogs();
        }
    }

    // TODO: MDL, this function should be broken up into one function per test.
    function _runSLLE2ETests(
        SparkLiquidityLayerContext memory ctx,
        SLLIntegration             memory integration
    )
        internal
        returns (bytes32[] memory usedRateLimitKeys)
    {
        require(
            integration.entryId  != bytes32(0) ||
            integration.entryId2 != bytes32(0) ||
            integration.exitId   != bytes32(0) ||
            integration.exitId2  != bytes32(0),
            "Empty integration"
        );

        uint256 snapshot = vm.snapshot();

        // TODO: Alphabetical order
        if (integration.category == Category.AAVE) {
            console2.log("Running SLL E2E test for", integration.label);

            address asset         = IAToken(integration.integration).UNDERLYING_ASSET_ADDRESS();
            uint256 depositAmount = (asset == Ethereum.WETH ? 1_000 : 5_000_000) * 10 ** IERC20Like(asset).decimals();

            usedRateLimitKeys = _testAaveIntegration(E2ETestParams({
                ctx:           ctx,
                vault:         integration.integration,
                depositAmount: depositAmount,
                depositKey:    integration.entryId,
                withdrawKey:   integration.exitId,
                tolerance:     10
            }));
        }

        else if (integration.category == Category.ERC4626) {
            console2.log("Running SLL E2E test for", integration.label);

            uint256 decimals = IERC20Metadata(IERC4626(integration.integration).asset()).decimals();

            usedRateLimitKeys = _testERC4626Integration(E2ETestParams({
                ctx:           ctx,
                vault:         integration.integration,
                depositAmount: 1 * 10 ** decimals,  // Lower to avoid supply cap issues (TODO: Fix)
                depositKey:    integration.entryId,
                withdrawKey:   integration.exitId,
                tolerance:     10
            }));
        }

        else if (integration.category == Category.CCTP_GENERAL) {
            console2.log("Running SLL E2E test for", integration.label);

            // Must be set to infinite
            assertEq(
                IRateLimits(ctx.rateLimits).getCurrentRateLimit(integration.entryId),
                type(uint256).max
            );

            usedRateLimitKeys = new bytes32[](1);
            usedRateLimitKeys[0] = integration.entryId;
        }

        else if (integration.category == Category.CURVE_SWAP) {
            console2.log("Running SLL E2E test for", integration.label);

            usedRateLimitKeys = _testCurveSwapIntegration(CurveSwapE2ETestParams({
                ctx:            ctx,
                pool:           integration.integration,
                asset0:         ICurvePoolLike(integration.integration).coins(0),
                asset1:         ICurvePoolLike(integration.integration).coins(1),
                swapAmount:     1e18,  // Normalized to 18 decimals (TODO: Figure out how to raise, getting slippage reverts)
                swapKey:        integration.entryId
            }));
        }

        else if (integration.category == Category.PSM) {
            console2.log("Running SLL E2E test for", integration.label);

            usedRateLimitKeys = _testPSMIntegration(PSMSwapE2ETestParams({
                ctx:        ctx,
                psm:        integration.integration,
                swapAmount: 100_000_000e6,
                swapKey:    integration.entryId
            }));
        }

        else if (integration.category == Category.FARM) {
            console2.log("Running SLL E2E test for", integration.label);

            usedRateLimitKeys = _testFarmIntegration(FarmE2ETestParams({
                ctx:           ctx,
                farm:          integration.integration,
                depositAmount: 100_000_000e6,
                depositKey:    integration.entryId,
                withdrawKey:   integration.exitId
            }));
        }

        else if (integration.category == Category.CORE) {
            console2.log("Running SLL E2E test for", integration.label);

            usedRateLimitKeys = _testCoreIntegration(CoreE2ETestParams({
                ctx:        ctx,
                mintAmount: 100_000_000e18,
                burnAmount: 50_000_000e18,
                mintKey:    integration.entryId
            }));
        }

        else if (integration.category == Category.TRANSFER_ASSET) {
            console2.log("Running SLL E2E test for", integration.label);

            (
                address asset,
                address destination
            ) = abi.decode(integration.extraData, (address, address));

            usedRateLimitKeys = _testTransferAssetIntegration(TransferAssetE2ETestParams({
                ctx:            ctx,
                asset:          asset,
                destination:    destination,
                transferKey:    integration.entryId,
                transferAmount: 100_000 * 10 ** IERC20Metadata(asset).decimals()
            }));
        }

        else if (integration.category == Category.SPARK_VAULT_V2) {
            console2.log("Running SLL E2E test for", integration.label);

            address asset = ISparkVaultV2Like(integration.integration).asset();

            uint256 amount          = address(asset) == Ethereum.WETH ? 1_000 : 10_000_000;
            uint256 decimals        = IERC20Metadata(asset).decimals();
            uint256 userVaultAmount = (address(asset) == Ethereum.WETH ? 1_000 : 1_000_000) * 10 ** decimals;

            if (userVaultAmount > ISparkVaultV2Like(integration.integration).maxDeposit(address(this))) {
                uint256 depositCap = ISparkVaultV2Like(integration.integration).depositCap();

                // NOTE Setting Cap to 2 * userVaultAmount because totalAssets > depositCap due to rewards when calculating maxDeposit()
                vm.prank(Ethereum.SPARK_PROXY);
                ISparkVaultV2Like(integration.integration).setDepositCap(depositCap + 2 * userVaultAmount);
            }

            usedRateLimitKeys = _testSparkVaultV2Integration(SparkVaultV2E2ETestParams({
                ctx:             ctx,
                vault:           integration.integration,
                takeKey:         integration.entryId,
                transferKey:     integration.exitId,
                takeAmount:      amount * 10 ** decimals,
                transferAmount:  amount * 10 ** decimals,
                userVaultAmount: userVaultAmount,
                tolerance:       10
            }));
        }

        else if (integration.category == Category.PSM3) {
            console2.log("Running SLL E2E test for", integration.label);

            address asset = abi.decode(integration.extraData, (address));

            usedRateLimitKeys = _testPSM3Integration(PSM3E2ETestParams({
                ctx:           ctx,
                psm3:          integration.integration,
                asset:         asset,
                depositAmount: 10_000_000 * 10 ** IERC20Metadata(asset).decimals(),
                depositKey:    integration.entryId,
                withdrawKey:   integration.exitId,
                tolerance:     350
            }));
        }

        else if (integration.category == Category.CCTP) {
            // Circle paused CCTP V1 on 2026-12-01: the legacy Base and Arbitrum controllers can no longer send USDC,
            // so their keys are only accounted for.
            if (ctx.controller == Arbitrum.ALM_CONTROLLER || ctx.controller == Base.ALM_CONTROLLER) {
                console2.log("NOT running SLL E2E test for", integration.label, "(CCTP V1 paused)");

                usedRateLimitKeys = new bytes32[](1);
                usedRateLimitKeys[0] = integration.entryId;
            } else {
                console2.log("Running SLL E2E test for", integration.label);

                usedRateLimitKeys = _testCCTPIntegration(CCTPE2ETestParams({
                    ctx:            ctx,
                    cctp:           integration.integration,
                    transferAmount: 20_000_000e6,
                    transferKey:    integration.entryId,
                    cctpId:         abi.decode(integration.extraData, (uint32))
                }));
            }
        }

        else if (integration.category == Category.UNISWAP_V4_LP) {
            console2.log("Running SLL E2E test for", integration.label);

            bytes32 poolId = abi.decode(integration.extraData, (bytes32));

            PoolKey memory poolKey = IPositionManagerLike(UniswapV4Lib._POSITION_MANAGER).poolKeys(bytes25(poolId));

            usedRateLimitKeys = _testUniswapV4LPIntegration(UniswapV4LPE2ETestParams({
                ctx:           ctx,
                poolId:        poolId,
                asset0:        Currency.unwrap(poolKey.currency0),
                asset1:        Currency.unwrap(poolKey.currency1),
                depositAmount: 1_000_000e18,  // Amount across both assets
                depositKey:    integration.entryId,
                withdrawKey:   integration.exitId
            }));
        }

        else if (integration.category == Category.UNISWAP_V4_SWAP) {
            console2.log("Running SLL E2E test for", integration.label);

            ( bytes32 poolId, uint128 seedLiquidity ) = abi.decode(integration.extraData, (bytes32, uint128));

            PoolKey memory poolKey = IPositionManagerLike(UniswapV4Lib._POSITION_MANAGER).poolKeys(bytes25(poolId));

            usedRateLimitKeys = _testUniswapV4SwapIntegration(UniswapV4SwapE2ETestParams({
                ctx:           ctx,
                poolId:        poolId,
                asset0:        Currency.unwrap(poolKey.currency0),
                asset1:        Currency.unwrap(poolKey.currency1),
                seedLiquidity: seedLiquidity, // TODO: Remove this when pools have enough liquidity
                swapAmount:    1_000_000e18,  // Amount for each swap direction
                swapKey:       integration.entryId
            }));
        }

        else if (integration.category == Category.OTC) {
            console2.log("Running SLL E2E test for", integration.label);

            ( address asset0, address asset1 ) = abi.decode(integration.extraData, (address, address));

            usedRateLimitKeys = _testOTCIntegration(OTCE2ETestParams({
                ctx         : ctx,
                exchange    : integration.integration,
                transferKey : integration.entryId,
                asset0      : asset0,
                asset1      : asset1,
                amount      : 5_000_000e6  // Amount for each swap direction
            }));
        }

        else if (integration.category == Category.LAYERZERO_TRANSFER) {
            console2.log("Running SLL E2E test for", integration.label);

            (
                address oftAddress,
                uint32  destinationEndpointId,
                uint256 destinationChainId,
                address destinationOftAddress,
                address destinationAsset,
                address destinationReceiver,
                uint256 sourceChainId,
                uint32  sourceEndpointId
            ) = abi.decode(integration.extraData, (address, uint32, uint256, address, address, address, uint256, uint32));

            usedRateLimitKeys = _testLayerZeroTransferIntegration(LayerZeroTransferE2ETestParams({
                ctx:                   ctx,
                oftAddress:            oftAddress,
                destinationEndpointId: destinationEndpointId,
                transferKey:           integration.entryId,
                transferAmount:        1_000_000e6,
                destinationChainId:    destinationChainId,
                destinationOftAddress: destinationOftAddress,
                destinationAsset:      destinationAsset,
                destinationReceiver:   destinationReceiver,
                sourceChainId:         sourceChainId,
                sourceEndpointId:      sourceEndpointId
            }));
        }

        else {
            console2.log("NOT running SLL E2E test for", integration.label);
        }

        vm.revertTo(snapshot);
    }

    // TODO: Rename to _runSLLE2ETestsFor and take log init and execution function calls as parameters, execute mainnet as well
    function _runSLLE2ETestsForDomain(uint256 chainId) internal onChain(chainId) {
        SparkLiquidityLayerContext memory ctx = _getSparkLiquidityLayerContext({ isPostExecution: false });

        bytes32[]        memory rateLimitKeys = _getRateLimitKeys({ isPostExecution: false });
        SLLIntegration[] memory integrations  = _getPreExecutionIntegrations();

        for (uint256 i = 0; i < integrations.length; ++i) {
            bytes32[] memory usedRateLimitKeys = _runSLLE2ETests(ctx, integrations[i]);

            rateLimitKeys = _removeAll(rateLimitKeys, usedRateLimitKeys);
        }

        assertEq(rateLimitKeys.length, 0, "Rate limit keys not fully covered");

        RecordedLogs.init();

        _executeAllPayloadsAndBridges();

        chainData[chainId].domain.selectFork();

        rateLimitKeys = _getRateLimitKeys({ isPostExecution: true });
        integrations  = _getPostExecutionIntegrations(integrations);

        ctx = _getSparkLiquidityLayerContext({ isPostExecution: true });

        for (uint256 i = 0; i < integrations.length; ++i) {
            bytes32[] memory usedRateLimitKeys = _runSLLE2ETests(ctx, integrations[i]);

            rateLimitKeys = _removeAll(rateLimitKeys, usedRateLimitKeys);
        }

        assertEq(rateLimitKeys.length, 0, "Rate limit keys not fully covered");
    }

    /**********************************************************************************************/
    /*** Data populating helper functions                                                       ***/
    /**********************************************************************************************/

    function _getRateLimitKeys(bool isPostExecution) internal returns (bytes32[] memory rateLimitKeys) {
        bytes32[] memory topics = new bytes32[](1);
        topics[0] = IRateLimits.RateLimitDataSet.selector;

        address rateLimits = address(_getSparkLiquidityLayerContext().rateLimits);

        VmSafe.EthGetLogs[] memory allLogs = _getEvents(block.chainid, rateLimits, topics[0]);

        rateLimitKeys = new bytes32[](0);

        // Collect unique keys from topics[1] (`key`)
        for (uint256 i = 0; i < allLogs.length; ++i) {
            if (allLogs[i].topics.length <= 1) continue;

            ( uint256 maxAmount, , , ) = abi.decode(allLogs[i].data, (uint256,uint256,uint256,uint256));

            // If the last event has a max amount of 0, remove the key and
            // consider the rate limit as offboarded
            rateLimitKeys = maxAmount == 0
                ? _removeIfContaining(rateLimitKeys, allLogs[i].topics[1])
                : _appendIfNotContaining(rateLimitKeys, allLogs[i].topics[1]);
        }

        // Collects all new logs from rate limits after spell is executed
        if (isPostExecution) {
            VmSafe.Log[] memory newLogs = vm.getRecordedLogs();

            for (uint256 i = 0; i < newLogs.length; ++i) {
                if (newLogs[i].emitter != rateLimits) continue;
                if (newLogs[i].topics[0] != IRateLimits.RateLimitDataSet.selector) continue;

                ( uint256 maxAmount, , , ) = abi.decode(newLogs[i].data, (uint256,uint256,uint256,uint256));

                // If the last event has a max amount of 0, remove the key and
                // consider the rate limit as offboarded
                rateLimitKeys = maxAmount == 0
                    ? _removeIfContaining(rateLimitKeys, newLogs[i].topics[1])
                    : _appendIfNotContaining(rateLimitKeys, newLogs[i].topics[1]);
            }
        }
    }

    function _getPreExecutionIntegrationsMainnet() internal view returns (SLLIntegration[] memory integrations) {
        integrations = new SLLIntegration[](44);

        integrations[0] = _createAaveIntegration("AAVE-DAI_SPTOKEN",   SparkLend.DAI_SPTOKEN);
        integrations[1] = _createAaveIntegration("AAVE-PYUSD_SPTOKEN", SparkLend.PYUSD_SPTOKEN);
        integrations[2] = _createAaveIntegration("AAVE-SPETH",         SparkLend.WETH_SPTOKEN);
        integrations[3] = _createAaveIntegration("AAVE-USDC_SPTOKEN",  SparkLend.USDC_SPTOKEN);
        integrations[4] = _createAaveIntegration("AAVE-USDS_SPTOKEN",  SparkLend.USDS_SPTOKEN);
        integrations[5] = _createAaveIntegration("AAVE-USDT_SPTOKEN",  SparkLend.USDT_SPTOKEN);
        integrations[6] = _createAaveIntegration("AAVE-USDG_SPTOKEN",  SparkLend.USDG_SPTOKEN);
        integrations[7] = _createAaveIntegration("AAVE-RLUSD_SPTOKEN", SparkLend.RLUSD_SPTOKEN);

        integrations[8] = _createCctpGeneralIntegration("CCTP_GENERAL");

        integrations[9]  = _createCctpIntegration("CCTP-ARBITRUM_ONE", CCTPForwarder.DOMAIN_ID_CIRCLE_ARBITRUM_ONE);
        integrations[10] = _createCctpIntegration("CCTP-BASE",         CCTPForwarder.DOMAIN_ID_CIRCLE_BASE);

        integrations[11] = _createCoreIntegration("CORE-USDS", Ethereum.USDS);

        integrations[12] = _createERC4626Integration("ERC4626-MORPHO_USDC_BC",       MORPHO_USDC_BC);
        integrations[13] = _createERC4626Integration("ERC4626-SUSDS",                Ethereum.SUSDS);
        integrations[14] = _createERC4626Integration("ERC4626-ARKIS-USDC",           Ethereum.ARKIS_VAULT);
        integrations[15] = _createERC4626Integration("ERC4626-MORPHO_VAULT_V2_USDT", NEW_MORPHO_VAULT_V2_USDT);
        integrations[16] = _createERC4626Integration("ERC4626-SENTORA_RLUSD",        SENTORA_RLUSD_VAULT);

        integrations[17] = _createFarmIntegration("FARM-USDS_SPK_FARM", USDS_SPK_FARM);

        integrations[18] = _createPsmIntegration("PSM-USDS", Ethereum.PSM);

        integrations[19] = _createTransferAssetIntegration("REWARDS_TRANSFER-MORPHO_TOKEN", MORPHO_TOKEN,  SPARK_MULTISIG);
        integrations[20] = _createTransferAssetIntegration("REWARDS_TRANSFER-SYRUP",        SYRUP,         SPARK_MULTISIG);
        integrations[21] = _createTransferAssetIntegration("ANCHORAGE_TRANSFER-USDC",       Ethereum.USDC, ANCHORAGE);

        integrations[22] = _createSparkVaultV2Integration("SPARK_VAULT_V2-SPETH",   Ethereum.SPARK_VAULT_V2_SPETH);
        integrations[23] = _createSparkVaultV2Integration("SPARK_VAULT_V2-SPUSDC",  Ethereum.SPARK_VAULT_V2_SPUSDC);
        integrations[24] = _createSparkVaultV2Integration("SPARK_VAULT_V2-SPPYUSD", Ethereum.SPARK_VAULT_V2_SPPYUSD);

        integrations[25] = _createUniswapV4LpIntegration("UNISWAP_V4_LP-PYUSD_USDS", PYUSD_USDS_POOL_ID);
        integrations[26] = _createUniswapV4LpIntegration("UNISWAP_V4_LP-USDT_USDS",  USDT_USDS_POOL_ID);

        integrations[27] = _createUniswapV4SwapIntegration("UNISWAP_V4_SWAP-PYUSD_USDS", PYUSD_USDS_POOL_ID, 2_000_000e18);
        integrations[28] = _createUniswapV4SwapIntegration("UNISWAP_V4_SWAP-USDT_USDS",  USDT_USDS_POOL_ID,  2_000_000e18);

        integrations[29] = _createTransferAssetIntegration("PAXOS_TRANSFER-USDC_PYUSD",     Ethereum.USDC,  PAXOS_USDC_PYUSD);
        integrations[30] = _createTransferAssetIntegration("PAXOS_TRANSFER-PYUSD_USDC",     Ethereum.PYUSD, PAXOS_PYUSD_USDC);
        integrations[31] = _createTransferAssetIntegration("PAXOS_TRANSFER-PYUSD_USDG",     Ethereum.PYUSD, PAXOS_PYUSD_USDG);
        integrations[32] = _createTransferAssetIntegration("PAXOS_TRANSFER-USDG_PYUSD",     Ethereum.USDG,  PAXOS_USDG_PYUSD);
        integrations[33] = _createTransferAssetIntegration("PAXOS_TRANSFER-USDG_ROBINHOOD", Ethereum.USDG, PAXOS_USDG_ROBINHOOD);

        integrations[34] = _createOTCIntegration("OTC-BINANCE", BINANCE_EXCHANGE, Ethereum.USDT, Ethereum.USDC);

        integrations[35] = _createUniswapV4LpIntegration("UNISWAP_V4_LP-USDS_USDG",  USDS_USDG_POOL_ID);
        integrations[36] = _createUniswapV4LpIntegration("UNISWAP_V4_LP-RLUSD_USDS", RLUSD_USDS_POOL_ID);

        integrations[37] = _createUniswapV4SwapIntegration("UNISWAP_V4_SWAP-USDS_USDG",  USDS_USDG_POOL_ID,  2_000_000e18);
        integrations[38] = _createUniswapV4SwapIntegration("UNISWAP_V4_SWAP-RLUSD_USDS", RLUSD_USDS_POOL_ID, 2_000_000e18);

        integrations[39] = _createCurveSwapIntegration("CURVE_SWAP-USDCRLUSD", CURVE_USDC_RLUSD);

        integrations[40] = _createTransferAssetIntegration("BRIDGE_TRANSFER-USDC_OUSD", Ethereum.USDC, Ethereum.BRIDGE_USDC_DEPOSIT);
        integrations[41] = _createTransferAssetIntegration("BRIDGE_TRANSFER-OUSD_USDC", Ethereum.OUSD, Ethereum.BRIDGE_OUSD_DEPOSIT);

        integrations[42] = _createUniswapV4LpIntegration("UNISWAP_V4_LP-OUSD_USDS", OUSD_USDS_POOL_ID);

        integrations[43] = _createUniswapV4SwapIntegration("UNISWAP_V4_SWAP-OUSD_USDS", OUSD_USDS_POOL_ID, 2_000_000e18);
    }

    function _getPreExecutionIntegrationsBasicPsm3(
        address psm,
        address usdc,
        address usds,
        address susds
    )
        internal view returns (SLLIntegration[] memory integrations)
    {
        integrations = new SLLIntegration[](5);

        integrations[0] = _createPsm3Integration("PSM3-USDC",  psm, usdc);
        integrations[1] = _createPsm3Integration("PSM3-USDS",  psm, usds);
        integrations[2] = _createPsm3Integration("PSM3-SUSDS", psm, susds);

        integrations[3] = _createCctpIntegration("CCTP-ETHEREUM", CCTPForwarder.DOMAIN_ID_CIRCLE_ETHEREUM);

        integrations[4] = _createCctpGeneralIntegration("CCTP_GENERAL");

        return integrations;
    }

    function _getPreExecutionIntegrationsArbitrumOne() internal view returns (SLLIntegration[] memory integrations) {
        return _getPreExecutionIntegrationsBasicPsm3(Arbitrum.PSM3, Arbitrum.USDC, Arbitrum.USDS, Arbitrum.SUSDS);
    }

    function _getPreExecutionIntegrationsBase() internal view returns (SLLIntegration[] memory integrations) {
        SLLIntegration[] memory basicIntegrations = _getPreExecutionIntegrationsBasicPsm3(Base.PSM3, Base.USDC, Base.USDS, Base.SUSDS);

        integrations = new SLLIntegration[](basicIntegrations.length + 2);

        for (uint256 i = 0; i < basicIntegrations.length; ++i) {
            integrations[i] = basicIntegrations[i];
        }

        integrations[5] = _createERC4626Integration("ERC4626-MORPHO_VAULT_SUSDC", Base.MORPHO_VAULT_SUSDC);

        integrations[6] = _createTransferAssetIntegration("REWARDS_TRANSFER-MORPHO_TOKEN", BASE_MORPHO_TOKEN, BASE_SPARK_MULTISIG);

        return integrations;
    }

    function _getPreExecutionIntegrationsAvalanche() internal view returns (SLLIntegration[] memory integrations) {
        integrations = new SLLIntegration[](3);

        integrations[0] = _createCctpIntegration("CCTP-ETHEREUM", CCTPForwarder.DOMAIN_ID_CIRCLE_ETHEREUM);

        integrations[1] = _createCctpGeneralIntegration("CCTP_GENERAL");

        integrations[2] = _createSparkVaultV2Integration("SPARK_VAULT_V2-SPUSDC", Avalanche.SPARK_VAULT_V2_SPUSDC);

        return integrations;
    }

    // TODO: Use domain specific helper function naming here
    function _getPreExecutionIntegrations() internal view returns (SLLIntegration[] memory integrations) {
        if (block.chainid == ChainIdUtils.Avalanche()) {
            return _getPreExecutionIntegrationsAvalanche();
        }

        if (block.chainid == ChainIdUtils.ArbitrumOne()) {
            return _getPreExecutionIntegrationsArbitrumOne();
        }

        if (block.chainid == ChainIdUtils.Base()) {
            return _getPreExecutionIntegrationsBase();
        }

        if (block.chainid == ChainIdUtils.Ethereum()) {
            return _getPreExecutionIntegrationsMainnet();
        }

        if (block.chainid == ChainIdUtils.Optimism()) {
            return _getPreExecutionIntegrationsBasicPsm3(Optimism.PSM3, Optimism.USDC, Optimism.USDS, Optimism.SUSDS);
        }

        if (block.chainid == ChainIdUtils.Unichain()) {
            return _getPreExecutionIntegrationsBasicPsm3(Unichain.PSM3, Unichain.USDC, Unichain.USDS, Unichain.SUSDS);
        }

        revert("Invalid chainId");
    }

    function _getPostExecutionIntegrationsNoChange(SLLIntegration[] memory integrations)
        internal pure returns (SLLIntegration[] memory newIntegrations)
    {
        newIntegrations = new SLLIntegration[](integrations.length);

        for (uint256 i = 0; i < integrations.length; ++i) {
            newIntegrations[i] = integrations[i];
        }
    }

    function _getPostExecutionIntegrations(
        SLLIntegration[] memory integrations
    )
        internal view returns (SLLIntegration[] memory newIntegrations)
    {
        newIntegrations = new SLLIntegration[](integrations.length);

        if (block.chainid == ChainIdUtils.Ethereum()) {
            return _getPostExecutionIntegrationsMainnet(integrations);
        }

        if (block.chainid == ChainIdUtils.ArbitrumOne()) {
            return _getPostExecutionIntegrationsArbitrumOne(integrations);
        }

        if (block.chainid == ChainIdUtils.Avalanche()) {
            return _getPostExecutionIntegrationsAvalanche(integrations);
        }

        if (block.chainid == ChainIdUtils.Base()) {
            return _getPostExecutionIntegrationsBase(integrations);
        }

        // TODO: Use a function selector getter here to dynamically call the correct helper function based on chainId.
        if (
            block.chainid == ChainIdUtils.Optimism() ||
            block.chainid == ChainIdUtils.Unichain()
        ) {
            return _getPostExecutionIntegrationsNoChange(integrations);
        }

        revert("Invalid chainId");
    }

    function _getPostExecutionIntegrationsMainnet(
        SLLIntegration[] memory integrations
    ) internal view returns (SLLIntegration[] memory newIntegrations) {
        // The 2026-12-17 spell moves spUSDC onto its own PAU (it zeroes the spUSDC take and USDC transfer keys on the
        // Spark Liquidity Layer) and onboards the Sentora x Spark PYUSD vault.
        newIntegrations = new SLLIntegration[](integrations.length);

        uint256 index;

        for (uint256 i = 0; i < integrations.length; ++i) {
            if (_isEqual(integrations[i].label, "SPARK_VAULT_V2-SPUSDC")) continue;

            newIntegrations[index++] = integrations[i];
        }

        newIntegrations[index] = _createERC4626Integration("ERC4626-SENTORA_PYUSD", SENTORA_PYUSD_VAULT);
    }

    function _getPostExecutionIntegrationsBase(
        SLLIntegration[] memory integrations
    ) internal view returns (SLLIntegration[] memory newIntegrations) {
        newIntegrations = new SLLIntegration[](integrations.length);

        for (uint256 i = 0; i < integrations.length; ++i) {
            newIntegrations[i] = integrations[i];
        }
    }

    function _getPostExecutionIntegrationsArbitrumOne(
        SLLIntegration[] memory integrations
    ) internal view returns (SLLIntegration[] memory newIntegrations) {
        // The 2026-12-17 spell only changes existing keys on Arbitrum (PSM3 USDC withdraw to unlimited).
        newIntegrations = new SLLIntegration[](integrations.length);

        for (uint256 i = 0; i < integrations.length; ++i) {
            newIntegrations[i] = integrations[i];
        }
    }

    function _getPostExecutionIntegrationsAvalanche(
        SLLIntegration[] memory integrations
    ) internal view returns (SLLIntegration[] memory newIntegrations) {
        newIntegrations = new SLLIntegration[](integrations.length);

        for (uint256 i = 0; i < integrations.length; ++i) {
            newIntegrations[i] = integrations[i];
        }
    }

    /**********************************************************************************************/
    /*** Data processing helper functions                                                       ***/
    /**********************************************************************************************/

    function _createAaveIntegration(
        string  memory label,
        address        integration
    ) internal view returns (SLLIntegration memory) {
        MainnetController mainnetController = MainnetController(_getSparkLiquidityLayerContext().controller);

        return SLLIntegration({
            label:       label,
            category:    Category.AAVE,
            integration: integration,
            entryId:     RateLimitHelpers.makeAddressKey(mainnetController.LIMIT_AAVE_DEPOSIT(), integration),
            entryId2:    bytes32(0),
            exitId:      RateLimitHelpers.makeAddressKey(mainnetController.LIMIT_AAVE_WITHDRAW(), integration),
            exitId2:     bytes32(0),
            extraData:   ""
        });
    }

    function _createCctpIntegration(
        string  memory label,
        uint32         cctpId
    ) internal view returns (SLLIntegration memory) {
        MainnetController mainnetController = MainnetController(_getSparkLiquidityLayerContext().controller);

        return SLLIntegration({
            label:       label,
            category:    Category.CCTP,
            integration: address(uint160(cctpId)),  // Unique ID
            entryId:     RateLimitHelpers.makeUint32Key(mainnetController.LIMIT_USDC_TO_DOMAIN(), cctpId),
            entryId2:    bytes32(0),
            exitId:      bytes32(0),
            exitId2:     bytes32(0),
            extraData:   abi.encode(cctpId)
        });
    }

    function _createCctpGeneralIntegration(string  memory label) internal view returns (SLLIntegration memory) {
        MainnetController mainnetController = MainnetController(_getSparkLiquidityLayerContext().controller);

        return SLLIntegration({
            label:       label,
            category:    Category.CCTP_GENERAL,
            integration: address(0),
            entryId:     mainnetController.LIMIT_USDC_TO_CCTP(),
            entryId2:    bytes32(0),
            exitId:      bytes32(0),
            exitId2:     bytes32(0),
            extraData:   ""
        });
    }

    function _createCoreIntegration(
        string  memory label,
        address        integration
    ) internal view returns (SLLIntegration memory) {
        MainnetController mainnetController = MainnetController(_getSparkLiquidityLayerContext().controller);

        return SLLIntegration({
            label:       label,
            category:    Category.CORE,
            integration: integration,
            entryId:     mainnetController.LIMIT_USDS_MINT(),
            entryId2:    bytes32(0),
            exitId:      bytes32(0),
            exitId2:     bytes32(0),
            extraData:   ""
        });
    }

    function _createCurveSwapIntegration(
        string  memory label,
        address        integration
    ) internal view returns (SLLIntegration memory) {
        MainnetController mainnetController = MainnetController(_getSparkLiquidityLayerContext().controller);

        return SLLIntegration({
            label:       label,
            category:    Category.CURVE_SWAP,
            integration: integration,
            entryId:     RateLimitHelpers.makeAddressKey(mainnetController.LIMIT_CURVE_SWAP(), integration),
            entryId2:    bytes32(0),
            exitId:      bytes32(0),
            exitId2:     bytes32(0),
            extraData:   ""
        });
    }

    function _createERC4626Integration(
        string  memory label,
        address        integration
    ) internal view returns (SLLIntegration memory) {
        MainnetController mainnetController = MainnetController(_getSparkLiquidityLayerContext().controller);

        return SLLIntegration({
            label:       label,
            category:    Category.ERC4626,
            integration: integration,
            entryId:     RateLimitHelpers.makeAddressKey(mainnetController.LIMIT_4626_DEPOSIT(), integration),
            entryId2:    bytes32(0),
            exitId:      RateLimitHelpers.makeAddressKey(mainnetController.LIMIT_4626_WITHDRAW(), integration),
            exitId2:     bytes32(0),
            extraData:   ""
        });
    }

    function _createFarmIntegration(
        string  memory label,
        address        integration
    ) internal view returns (SLLIntegration memory) {
        MainnetController mainnetController = MainnetController(_getSparkLiquidityLayerContext().controller);

        return SLLIntegration({
            label:       label,
            category:    Category.FARM,
            integration: integration,
            entryId:     RateLimitHelpers.makeAddressKey(mainnetController.LIMIT_FARM_DEPOSIT(), integration),
            entryId2:    bytes32(0),
            exitId:      RateLimitHelpers.makeAddressKey(mainnetController.LIMIT_FARM_WITHDRAW(), integration),
            exitId2:     bytes32(0),
            extraData:   ""
        });
    }

    function _createOTCIntegration(
        string  memory label,
        address        integration,
        address        asset0,
        address        asset1
    ) internal view returns (SLLIntegration memory) {
        MainnetController mainnetController = MainnetController(_getSparkLiquidityLayerContext().controller);

        return SLLIntegration({
            label:       label,
            category:    Category.OTC,
            integration: integration,
            entryId:     RateLimitHelpers.makeAddressKey(mainnetController.LIMIT_OTC_SWAP(), integration),
            entryId2:    bytes32(0),
            exitId:      bytes32(0),
            exitId2:     bytes32(0),
            extraData:   abi.encode(asset0, asset1)
        });
    }

    function _createPsmIntegration(
        string  memory label,
        address        integration
    ) internal view returns (SLLIntegration memory) {
        MainnetController mainnetController = MainnetController(_getSparkLiquidityLayerContext().controller);

        return SLLIntegration({
            label:       label,
            category:    Category.PSM,
            integration: integration,
            entryId:     mainnetController.LIMIT_USDS_TO_USDC(),
            entryId2:    bytes32(0),
            exitId:      bytes32(0),
            exitId2:     bytes32(0),
            extraData:   ""
        });
    }

    function _createPsm3Integration(
        string  memory label,
        address        integration,
        address        asset
    ) internal view returns (SLLIntegration memory) {
        ForeignController foreignController = ForeignController(_getSparkLiquidityLayerContext().controller);

        return SLLIntegration({
            label:       label,
            category:    Category.PSM3,
            integration: integration,
            entryId:     RateLimitHelpers.makeAddressKey(foreignController.LIMIT_PSM_DEPOSIT(),  asset),
            entryId2:    bytes32(0),
            exitId:      RateLimitHelpers.makeAddressKey(foreignController.LIMIT_PSM_WITHDRAW(), asset),
            exitId2:     bytes32(0),
            extraData:   abi.encode(asset)
        });
    }

    function _createLayerZeroTransferIntegration(
        string  memory label,
        address        oftAddress,
        uint32         destinationEndpointId,
        uint256        destinationChainId,
        address        destinationOftAddress,
        address        destinationAsset,
        address        destinationReceiver,
        uint256        sourceChainId,
        uint32         sourceEndpointId
    ) internal view returns (SLLIntegration memory) {
        MainnetController mainnetController = MainnetController(_getSparkLiquidityLayerContext().controller);

        return SLLIntegration({
            label:       label,
            category:    Category.LAYERZERO_TRANSFER,
            integration: oftAddress,
            entryId:     keccak256(abi.encode(mainnetController.LIMIT_LAYERZERO_TRANSFER(), oftAddress, destinationEndpointId)),
            entryId2:    bytes32(0),
            exitId:      bytes32(0),
            exitId2:     bytes32(0),
            extraData:   abi.encode(oftAddress, destinationEndpointId, destinationChainId, destinationOftAddress, destinationAsset, destinationReceiver, sourceChainId, sourceEndpointId)
        });
    }

    function _createTransferAssetIntegration(
        string  memory label,
        address        asset,
        address        depositDestination
    ) internal view returns (SLLIntegration memory) {
        MainnetController mainnetController = MainnetController(_getSparkLiquidityLayerContext().controller);

        return SLLIntegration({
            label:       label,
            category:    Category.TRANSFER_ASSET,
            integration: asset,
            entryId:     RateLimitHelpers.makeAddressAddressKey(mainnetController.LIMIT_ASSET_TRANSFER(), asset, depositDestination),
            entryId2:    bytes32(0),
            exitId:      bytes32(0),
            exitId2:     bytes32(0),
            extraData:   abi.encode(asset, depositDestination)
        });
    }

    function _createSparkVaultV2Integration(
        string  memory label,
        address        integration
    ) internal view returns (SLLIntegration memory) {
        MainnetController mainnetController = MainnetController(_getSparkLiquidityLayerContext().controller);

        return SLLIntegration({
            label:       label,
            category:    Category.SPARK_VAULT_V2,
            integration: integration,
            entryId:     RateLimitHelpers.makeAddressKey(mainnetController.LIMIT_SPARK_VAULT_TAKE(), integration),
            entryId2:    bytes32(0),
            exitId:      RateLimitHelpers.makeAddressAddressKey(mainnetController.LIMIT_ASSET_TRANSFER(), ISparkVaultV2Like(integration).asset(), integration),
            exitId2:     bytes32(0),
            extraData:   ""
        });
    }

    function _createUniswapV4LpIntegration(
        string  memory label,
        bytes32        poolId
    ) internal view returns (SLLIntegration memory) {
        MainnetController mainnetController = MainnetController(_getSparkLiquidityLayerContext().controller);

        return SLLIntegration({
            label:       label,
            category:    Category.UNISWAP_V4_LP,
            integration: address(uint160(uint256(poolId))),  // Unique ID.
            entryId:     RateLimitHelpers.makeBytes32Key(mainnetController.LIMIT_UNISWAP_V4_DEPOSIT(), poolId),
            entryId2:    bytes32(0),
            exitId:      RateLimitHelpers.makeBytes32Key(mainnetController.LIMIT_UNISWAP_V4_WITHDRAW(), poolId),
            exitId2:     bytes32(0),
            extraData:   abi.encode(poolId)
        });
    }

    function _createUniswapV4SwapIntegration(
        string  memory label,
        bytes32        poolId,
        uint128        seedLiquidity
    ) internal view returns (SLLIntegration memory) {
        MainnetController mainnetController = MainnetController(_getSparkLiquidityLayerContext().controller);

        return SLLIntegration({
            label:       label,
            category:    Category.UNISWAP_V4_SWAP,
            integration: address(uint160(uint256(poolId))),  // Unique ID.
            entryId:     RateLimitHelpers.makeBytes32Key(mainnetController.LIMIT_UNISWAP_V4_SWAP(), poolId),
            entryId2:    bytes32(0),
            exitId:      bytes32(0),
            exitId2:     bytes32(0),
            extraData:   abi.encode(poolId, seedLiquidity)
        });
    }

    /**********************************************************************************************/
    /*** View/Pure Functions                                                                     **/
    /**********************************************************************************************/

    function _getSparkLiquidityLayerContext(uint256 chainId, bool isPostExecution) internal view returns (SparkLiquidityLayerContext memory ctx) {
        if (chainId == ChainIdUtils.Ethereum()) {
            ctx = SparkLiquidityLayerContext(
                Ethereum.ALM_CONTROLLER,
                address(0),
                IALMProxy(Ethereum.ALM_PROXY),
                IRateLimits(Ethereum.ALM_RATE_LIMITS),
                Ethereum.ALM_RELAYER_MULTISIG,
                Ethereum.ALM_FREEZER_MULTISIG
            );
        } else if (chainId == ChainIdUtils.Base()) {
            ctx = SparkLiquidityLayerContext(
                Base.ALM_CONTROLLER,
                address(0),
                IALMProxy(Base.ALM_PROXY),
                IRateLimits(Base.ALM_RATE_LIMITS),
                Base.ALM_RELAYER_MULTISIG,
                Base.ALM_FREEZER_MULTISIG
            );
        } else if (chainId == ChainIdUtils.ArbitrumOne()) {
            ctx = SparkLiquidityLayerContext(
                Arbitrum.ALM_CONTROLLER,
                address(0),
                IALMProxy(Arbitrum.ALM_PROXY),
                IRateLimits(Arbitrum.ALM_RATE_LIMITS),
                Arbitrum.ALM_RELAYER_MULTISIG,
                Arbitrum.ALM_FREEZER_MULTISIG
            );
        } else if (chainId == ChainIdUtils.Optimism()) {
            ctx = SparkLiquidityLayerContext(
                Optimism.ALM_CONTROLLER,
                address(0),
                IALMProxy(Optimism.ALM_PROXY),
                IRateLimits(Optimism.ALM_RATE_LIMITS),
                Optimism.ALM_RELAYER_MULTISIG,
                Optimism.ALM_FREEZER_MULTISIG
            );
        } else if (chainId == ChainIdUtils.Unichain()) {
            ctx = SparkLiquidityLayerContext(
                Unichain.ALM_CONTROLLER,
                address(0),
                IALMProxy(Unichain.ALM_PROXY),
                IRateLimits(Unichain.ALM_RATE_LIMITS),
                Unichain.ALM_RELAYER_MULTISIG,
                Unichain.ALM_FREEZER_MULTISIG
            );
        } else if (chainId == ChainIdUtils.Avalanche()) {
            ctx = SparkLiquidityLayerContext(
                Avalanche.ALM_CONTROLLER,
                address(0),
                IALMProxy(Avalanche.ALM_PROXY),
                IRateLimits(Avalanche.ALM_RATE_LIMITS),
                Avalanche.ALM_RELAYER_MULTISIG,
                Avalanche.ALM_FREEZER_MULTISIG
            );
        } else if (chainId == ChainIdUtils.Robinhood()) {
            ctx = SparkLiquidityLayerContext(
                Robinhood.ALM_CONTROLLER,
                address(0),
                IALMProxy(Robinhood.ALM_PROXY),
                IRateLimits(Robinhood.ALM_RATE_LIMITS),
                Robinhood.ALM_RELAYER_MULTISIG,
                Robinhood.ALM_FREEZER_MULTISIG
            );
        } else {
            revert("SLL/executing on unknown chain");
        }

        // Override if there is controller upgrades
        if (chainData[chainId].prevController != address(0)) {
            ctx.prevController = chainData[chainId].prevController;
            ctx.controller     = chainData[chainId].newController;
        } else {
            ctx.prevController = ctx.controller;
        }

        // Use the existing controller for all tests if spell hasn't executed yet
        if (isPostExecution) return ctx;

        ctx.controller = ctx.prevController;
    }

    function _getSparkLiquidityLayerContext() internal view returns (SparkLiquidityLayerContext memory) {
        return _getSparkLiquidityLayerContext(block.chainid, false);
    }

    function _getSparkLiquidityLayerContext(uint256 chainId) internal view returns (SparkLiquidityLayerContext memory ctx) {
        return _getSparkLiquidityLayerContext(chainId, false);
    }

    function _getSparkLiquidityLayerContext(bool isPostExecution) internal view returns (SparkLiquidityLayerContext memory ctx) {
        return _getSparkLiquidityLayerContext(block.chainid, isPostExecution);
    }

    function _getSLLPAUContext(uint256 chainId) internal view returns (SLLPAUContext memory ctx) {
        return _getSLLPAUContext(chainId, false);
    }

    function _getSLLPAUContext(uint256 chainId, bool /* isPostExecution */) internal view returns (SLLPAUContext memory ctx) {
        if (chainId == ChainIdUtils.ArbitrumOne()) {
            // The December 3, 2026 spell made the Spark Planner Administered Agent the only actor on the PAU Administered
            // Agent; the Planner hot wallet is the actor on the Spark Planner Administered Agent.
            return SLLPAUContext({
                controller        : Arbitrum.PAU_CONTROLLER,
                administeredAgent : Arbitrum.PAU_ADMINISTERED_AGENT,
                allocator         : Arbitrum.PLANNER_WALLET,
                revoker           : Arbitrum.ALM_FREEZER_MULTISIG,
                plannerAgent      : Arbitrum.PLANNER_ADMINISTERED_AGENT
            });
        } else if (chainId == ChainIdUtils.Base()) {
            return SLLPAUContext({
                controller        : Base.PAU_CONTROLLER,
                administeredAgent : Base.PAU_ADMINISTERED_AGENT,
                allocator         : Base.ALM_RELAYER_MULTISIG,
                revoker           : Base.ALM_FREEZER_MULTISIG,
                plannerAgent      : address(0)
            });
        }

        revert("SLL/executing on unknown chain");
    }

    function _callAsPAUAllocator(SLLPAUContext memory ctx, address target, bytes memory data) internal returns (bytes memory) {
        vm.prank(ctx.allocator);

        if (ctx.plannerAgent == address(0)) {
            return IAdministeredAgentLike(ctx.administeredAgent).call(target, data);
        }

        return IAdministeredAgentLike(ctx.plannerAgent).call(
            ctx.administeredAgent,
            abi.encodeCall(IAdministeredAgentLike.call, (target, data))
        );
    }

    function _getSpUsdtContext(uint256 chainId) internal pure returns (SpUsdtContext memory ctx) {
        if (chainId == ChainIdUtils.Ethereum()) {
            return SpUsdtContext({
                legacy       : false,
                controller   : Ethereum.SPUSDT_PAU_CONTROLLER,
                proxy        : Ethereum.SPUSDT_PAU_ALM_PROXY,
                rateLimits   : IRateLimits(Ethereum.SPUSDT_PAU_RATE_LIMITS),
                plannerAgent : Ethereum.PLANNER_ADMINISTERED_AGENT,
                agent        : Ethereum.SPARK_ADMINISTERED_AGENT,
                relayer      : Ethereum.ALM_RELAYER_MULTISIG,
                vault        : Ethereum.SPARK_VAULT_V2_SPUSDT,
                asset        : Ethereum.USDT,
                oft          : Ethereum.USDT_OFT,
                endpointId   : LZ_EID_ETHEREUM
            });
        } else if (chainId == ChainIdUtils.ArbitrumOne()) {
            return SpUsdtContext({
                legacy       : false,
                controller   : Arbitrum.SPUSDT_PAU_CONTROLLER,
                proxy        : Arbitrum.SPUSDT_PAU_ALM_PROXY,
                rateLimits   : IRateLimits(Arbitrum.SPUSDT_PAU_RATE_LIMITS),
                plannerAgent : Arbitrum.PLANNER_ADMINISTERED_AGENT,
                agent        : Arbitrum.SPARK_ADMINISTERED_AGENT,
                relayer      : Arbitrum.ALM_RELAYER_MULTISIG,
                vault        : Arbitrum.SPARK_VAULT_V2_SPUSDT,
                asset        : Arbitrum.USDT0,
                oft          : Arbitrum.USDT_OFT,
                endpointId   : LZ_EID_ARBITRUM
            });
        } else if (chainId == ChainIdUtils.XLayer()) {
            return SpUsdtContext({
                legacy       : true,
                controller   : XLayer.ALM_CONTROLLER,
                proxy        : XLayer.ALM_PROXY,
                rateLimits   : IRateLimits(XLayer.ALM_RATE_LIMITS),
                plannerAgent : address(0),
                agent        : address(0),
                relayer      : XLayer.ALM_RELAYER_MULTISIG,
                vault        : XLayer.SPARK_VAULT_V2_SPUSDT,
                asset        : XLayer.USDT0,
                oft          : XLayer.USDT0_OFT,
                endpointId   : LZ_EID_XLAYER
            });
        }

        revert("SLL/unknown spUSDT chain");
    }

    function _getSpUsdcContext(uint256 chainId) internal pure returns (SpUsdcContext memory ctx) {
        if (chainId == ChainIdUtils.Ethereum()) {
            return SpUsdcContext({
                controller   : Ethereum.SPUSDC_PAU_CONTROLLER,
                proxy        : Ethereum.SPUSDC_PAU_ALM_PROXY,
                rateLimits   : IRateLimits(Ethereum.SPUSDC_PAU_RATE_LIMITS),
                plannerAgent : Ethereum.PLANNER_ADMINISTERED_AGENT,
                agent        : Ethereum.SPARK_ADMINISTERED_AGENT,
                relayer      : Ethereum.ALM_RELAYER_MULTISIG,
                vault        : Ethereum.SPARK_VAULT_V2_SPUSDC,
                asset        : Ethereum.USDC,
                yieldVault   : Ethereum.SUSDC,
                cctpDomain   : CCTPForwarder.DOMAIN_ID_CIRCLE_ETHEREUM
            });
        } else if (chainId == ChainIdUtils.XLayer()) {
            return SpUsdcContext({
                controller   : XLayer.SPUSDC_PAU_CONTROLLER,
                proxy        : XLayer.SPUSDC_PAU_ALM_PROXY,
                rateLimits   : IRateLimits(XLayer.SPUSDC_PAU_RATE_LIMITS),
                plannerAgent : address(0),
                agent        : XLayer.SPARK_ADMINISTERED_AGENT,
                relayer      : XLayer.ALM_RELAYER_MULTISIG,
                vault        : XLayer.SPARK_VAULT_V2_SPUSDC,
                asset        : XLayer.USDC,
                yieldVault   : XLayer.MORPHO_VAULT_V2_USDC,
                cctpDomain   : CCTP_DOMAIN_ID_CIRCLE_XLAYER
            });
        }

        revert("SLL/unknown spUSDC chain");
    }

    // Live rate limit keys of the spUSDC PAU on `chainId`: every key whose latest `RateLimitDataSet` event, on-chain
    // up to the fork block or emitted by the payloads executed in the test, has a non-zero max amount.
    function _getSpUsdcRateLimitKeys(uint256 chainId) internal returns (bytes32[] memory rateLimitKeys) {
        address rateLimits = address(_getSpUsdcContext(chainId).rateLimits);

        VmSafe.EthGetLogs[] memory allLogs = chainId == ChainIdUtils.XLayer()
            ? _getXLayerEvents(rateLimits, IRateLimits.RateLimitDataSet.selector, XLAYER_SPUSDC_PAU_FIRST_EVENT_BLOCK)
            : _getEvents(chainId, rateLimits, IRateLimits.RateLimitDataSet.selector);

        chainData[chainId].domain.selectFork();

        rateLimitKeys = new bytes32[](0);

        for (uint256 i = 0; i < allLogs.length; ++i) {
            if (allLogs[i].topics.length <= 1)       continue;
            if (allLogs[i].blockNumber > block.number) continue;  // Etherscan serves events past the fork block.

            ( uint256 maxAmount, , , ) = abi.decode(allLogs[i].data, (uint256,uint256,uint256,uint256));

            // If the last event has a max amount of 0, consider the rate limit as offboarded.
            rateLimitKeys = maxAmount == 0
                ? _removeIfContaining(rateLimitKeys, allLogs[i].topics[1])
                : _appendIfNotContaining(rateLimitKeys, allLogs[i].topics[1]);
        }

        VmSafe.Log[] memory newLogs = RecordedLogs.getLogs();

        for (uint256 i = 0; i < newLogs.length; ++i) {
            if (newLogs[i].emitter != rateLimits)                               continue;
            if (newLogs[i].topics[0] != IRateLimits.RateLimitDataSet.selector) continue;

            ( uint256 maxAmount, , , ) = abi.decode(newLogs[i].data, (uint256,uint256,uint256,uint256));

            rateLimitKeys = maxAmount == 0
                ? _removeIfContaining(rateLimitKeys, newLogs[i].topics[1])
                : _appendIfNotContaining(rateLimitKeys, newLogs[i].topics[1]);
        }
    }

    function _getSpUsdtTakeRateLimitKey(SpUsdtContext memory ctx) internal view returns (bytes32) {
        if (ctx.legacy) {
            return RateLimitHelpers.makeAddressKey(ForeignController(ctx.controller).LIMIT_SPARK_VAULT_TAKE(), ctx.vault);
        }

        return ISparkVaultController(ctx.controller).sparkVault_getTakeRateLimitKey(ctx.vault);
    }

    function _getSpUsdtTransferRateLimitKey(SpUsdtContext memory ctx) internal view returns (bytes32) {
        if (ctx.legacy) {
            return RateLimitHelpers.makeAddressAddressKey(ForeignController(ctx.controller).LIMIT_ASSET_TRANSFER(), ctx.asset, ctx.vault);
        }

        return ITransferAssetController(ctx.controller).transferAsset_getTransferRateLimitKey(ctx.asset, ctx.vault);
    }

    function _getSpUsdtLayerZeroTransferRateLimitKey(SpUsdtContext memory ctx, address destinationOft, uint32 destinationEndpointId)
        internal view returns (bytes32)
    {
        if (ctx.legacy) {
            return keccak256(abi.encode(ForeignController(ctx.controller).LIMIT_LAYERZERO_TRANSFER(), ctx.oft, destinationEndpointId));
        }

        return ILayerZeroController(ctx.controller).layerZero_getTransferRateLimitKey(ctx.oft, _toBytes32(destinationOft), destinationEndpointId, ctx.asset);
    }

    function _getSpUsdtSwapRateLimits(address assetOut, address assetIn) internal view returns (SpUsdtSwapRateLimits memory limits) {
        ISwapAssetController sllController = ISwapAssetController(Ethereum.SLL_PAU_CONTROLLER);
        ISwapAssetController pauController = ISwapAssetController(Ethereum.SPUSDT_PAU_CONTROLLER);

        limits.initiateKey        = sllController.swapAsset_getInitiateSwapRateLimitKey(assetOut, Ethereum.SPUSDT_PAU_ALM_PROXY, Ethereum.SPUSDT_PAU_CONTROLLER, assetIn);
        limits.reverseInitiateKey = sllController.swapAsset_getInitiateSwapRateLimitKey(assetIn,  Ethereum.SPUSDT_PAU_ALM_PROXY, Ethereum.SPUSDT_PAU_CONTROLLER, assetOut);
        limits.completeKey        = pauController.swapAsset_getCompleteSwapRateLimitKey(assetIn,  Ethereum.ALM_PROXY, assetOut);
        limits.reverseCompleteKey = pauController.swapAsset_getCompleteSwapRateLimitKey(assetOut, Ethereum.ALM_PROXY, assetIn);

        limits.initiateLimit        = IRateLimits(Ethereum.SLL_PAU_RATE_LIMITS).getCurrentRateLimit(limits.initiateKey);
        limits.reverseInitiateLimit = IRateLimits(Ethereum.SLL_PAU_RATE_LIMITS).getCurrentRateLimit(limits.reverseInitiateKey);
        limits.completeLimit        = IRateLimits(Ethereum.SPUSDT_PAU_RATE_LIMITS).getCurrentRateLimit(limits.completeKey);
        limits.reverseCompleteLimit = IRateLimits(Ethereum.SPUSDT_PAU_RATE_LIMITS).getCurrentRateLimit(limits.reverseCompleteKey);
    }

    function _quoteLegacyLayerZeroTransfer(address controller, address oft, uint256 amount, uint32 destinationEndpointId)
        internal view returns (uint256 nativeFee)
    {
        SendParam memory sendParams = SendParam({
            dstEid       : destinationEndpointId,
            to           : ForeignController(controller).layerZeroRecipients(destinationEndpointId),
            amountLD     : amount,
            minAmountLD  : amount,
            extraOptions : OptionsBuilder.newOptions().addExecutorLzReceiveOption(200_000, 0),
            composeMsg   : "",
            oftCmd       : ""
        });

        return ILayerZero(oft).quoteSend(sendParams, false).nativeFee;
    }

    function _callAsAgent(
        address        relayer,
        address        plannerAgent,
        address        agent,
        address        target,
        bytes   memory data,
        uint256        value
    ) internal returns (bytes memory) {
        vm.deal(relayer, value);

        vm.prank(relayer);
        return IAdministeredAgentLike(plannerAgent).call{ value: value }(
            agent,
            abi.encodeCall(IAdministeredAgentLike.call, (target, data))
        );
    }

    function _toBytes32(address account) internal pure returns (bytes32) {
        return bytes32(uint256(uint160(account)));
    }

    // TODO: MDL, seems like unnecessary overload bloat.
    function _assertRateLimit(
       address              rateLimits,
       bytes32              key,
       RateLimitData memory data
    ) internal view {
        IRateLimits.RateLimitData memory rateLimit = IRateLimits(rateLimits).getRateLimitData(key);

        _assertRateLimit(
            rateLimits,
            key,
            data.maxAmount,
            data.slope,
            rateLimit.lastAmount,
            rateLimit.lastUpdated
        );
    }

    function _assertRateLimit(
       address rateLimits,
       bytes32 key,
       uint256 maxAmount,
       uint256 slope
    ) internal view {
        IRateLimits.RateLimitData memory rateLimit = IRateLimits(rateLimits).getRateLimitData(key);

        _assertRateLimit(
            rateLimits,
            key,
            maxAmount,
            slope,
            rateLimit.lastAmount,
            rateLimit.lastUpdated
        );
    }

    function _assertUnlimitedRateLimit(
       address rateLimits,
       bytes32 key
    ) internal view {
        IRateLimits.RateLimitData memory rateLimit = IRateLimits(rateLimits).getRateLimitData(key);

        _assertRateLimit(
            rateLimits,
            key,
            type(uint256).max,
            0,
            rateLimit.lastAmount,
            rateLimit.lastUpdated
        );
    }

    function _assertRateLimit(
       address rateLimits,
       bytes32 key,
       uint256 maxAmount,
       uint256 slope,
       uint256 lastAmount,
       uint256 lastUpdated
    ) internal view {
        IRateLimits.RateLimitData memory rateLimit = IRateLimits(rateLimits).getRateLimitData(key);

        assertEq(rateLimit.maxAmount, maxAmount);
        assertEq(rateLimit.slope,     slope);

        if (maxAmount != 0 && maxAmount != type(uint256).max) {
            // Do some sanity checks on the slope
            // This is to catch things like forgetting to divide to a per-second time, etc

            // We assume it takes at least 7.5 minutes to recharge to max
            uint256 oneHoursSlope = slope * 1 hours / 8;
            assertLe(oneHoursSlope, maxAmount, "slope range sanity check failed");

            // It shouldn't take more than 30 days to recharge to max
            uint256 monthlySlope = slope * 30 days;
            assertGe(monthlySlope, maxAmount, "slope range sanity check failed");
        }
    }

    function _checkRateLimitValue(SparkLiquidityLayerContext memory ctx, bytes32 id, uint256 decimals) internal view {
        IRateLimits.RateLimitData memory value = ctx.rateLimits.getRateLimitData(id);

        if (value.maxAmount == type(uint256).max) return;
        if (value.slope == 0 || value.slope == type(uint256).max) return;

        if (value.maxAmount      / 10 ** decimals > 1e10) revert("MaxAmount over 10 billion");
        if (value.slope * 1 days / 10 ** decimals > 1e10) revert("Slope over 10 billion per day");

        if (value.maxAmount      / 10 ** decimals == 0) revert("MaxAmount below one unit");
        if (value.slope * 1 days / 10 ** decimals == 0) revert("Slope below one unit per day");
    }

    function _appendIfNotContaining(bytes32[] memory array, bytes32 value) internal pure returns (bytes32[] memory newArray) {
        if (_contains(array, value)) return array;

        newArray = new bytes32[](array.length + 1);

        for (uint256 i = 0; i < array.length; ++i) {
            newArray[i] = array[i];
        }

        newArray[array.length] = value;
    }

    function _contains(bytes32[] memory array, bytes32 value) internal pure returns (bool) {
        for (uint256 i = 0; i < array.length; ++i) {
            if (array[i] == value) return true;
        }

        return false;
    }

    function _removeAndReturnFound(bytes32[] memory array, bytes32 value) internal pure returns (bytes32[] memory newArray, bool found) {
        // Assume `array` was built using `_appendIfNotContaining`.
        newArray = new bytes32[](array.length - 1);

        uint256 writeIndex = 0;

        for (uint256 readIndex = 0; readIndex < array.length; ++readIndex) {
            if (array[readIndex] == value) continue;

            // If we are about to write past the end of the new array, it means we've never found the value,
            // so we can return the original array.
            if (writeIndex == newArray.length) return (array, false);

            newArray[writeIndex++] = array[readIndex];
        }

        return (newArray, true);
    }

    function _remove(bytes32[] memory array, bytes32 value) internal pure returns (bytes32[] memory newArray) {
        bool found;
        (newArray, found) = _removeAndReturnFound(array, value);
        assertTrue(found, "Value not found in array");
    }

    function _removeIfContaining(bytes32[] memory array, bytes32 value) internal pure returns (bytes32[] memory newArray) {
        ( newArray, ) = _removeAndReturnFound(array, value);
    }

    // Removes every non-zero key in `keys` from `rateLimitKeys`, asserting each one was present.
    function _removeAll(bytes32[] memory rateLimitKeys, bytes32[] memory keys)
        internal pure returns (bytes32[] memory)
    {
        for (uint256 i = 0; i < keys.length; ++i) {
            if (keys[i] == bytes32(0)) continue;
            rateLimitKeys = _remove(rateLimitKeys, keys[i]);
        }

        return rateLimitKeys;
    }

    /**********************************************************************************************/
    /*** Uniswap V4 helper functions                                                            ***/
    /**********************************************************************************************/

    function _quoteLiquidity(
        bytes32 poolId,
        int24   tickLower,
        int24   tickUpper,
        uint128 liquidityAmount
    )
        internal view returns (uint256 amount0, uint256 amount1)
    {
        ( uint160 sqrtPriceX96, , , ) = IStateViewLike(UNISWAP_V4_STATE_VIEW).getSlot0(PoolId.wrap(poolId));

        return _getAmountsForLiquidity(
            sqrtPriceX96,
            TickMath.getSqrtPriceAtTick(tickLower),
            TickMath.getSqrtPriceAtTick(tickUpper),
            liquidityAmount
        );
    }

    function _getAmountsForLiquidity(
        uint160 sqrtPriceX96,
        uint160 sqrtPriceAX96,
        uint160 sqrtPriceBX96,
        uint128 liquidity
    )
        internal pure returns (uint256 amount0, uint256 amount1)
    {
        require(sqrtPriceAX96 < sqrtPriceBX96, "invalid-sqrtPrices");

        if (sqrtPriceX96 <= sqrtPriceAX96) {
            return (
                _getAmount0ForLiquidity(sqrtPriceAX96, sqrtPriceBX96, liquidity),
                0
            );
        }

        if (sqrtPriceX96 >= sqrtPriceBX96) {
            return (
                0,
                _getAmount1ForLiquidity(sqrtPriceAX96, sqrtPriceBX96, liquidity)
            );
        }

        return (
            _getAmount0ForLiquidity(sqrtPriceX96, sqrtPriceBX96, liquidity),
            _getAmount1ForLiquidity(sqrtPriceAX96, sqrtPriceX96, liquidity)
        );
    }

    function _getAmount0ForLiquidity(
        uint160 sqrtPriceAX96,
        uint160 sqrtPriceBX96,
        uint128 liquidity
    )
        internal pure returns (uint256 amount0)
    {
        require(sqrtPriceAX96 < sqrtPriceBX96, "invalid-sqrtPrices-0");

        return FullMath.mulDiv(
            uint256(liquidity) << 96,
            sqrtPriceBX96 - sqrtPriceAX96,
            uint256(sqrtPriceBX96) * sqrtPriceAX96
        );
    }

    function _getAmount1ForLiquidity(
        uint160 sqrtPriceAX96,
        uint160 sqrtPriceBX96,
        uint128 liquidity
    )
        internal pure returns (uint256 amount1)
    {
        require(sqrtPriceAX96 < sqrtPriceBX96, "invalid-sqrtPrices-1");

        return FullMath.mulDiv(liquidity, sqrtPriceBX96 - sqrtPriceAX96, 1 << 96);
    }

    function _getSwapAmountOut(bytes32 poolId, address tokenIn, uint128 amountIn)
        internal returns (uint128 expectedAmountOut)
    {
        PoolKey memory poolKey = IPositionManagerLike(UniswapV4Lib._POSITION_MANAGER).poolKeys(bytes25(poolId));

        IV4QuoterLike.QuoteExactSingleParams memory params = IV4QuoterLike.QuoteExactSingleParams({
            poolKey     : poolKey,
            zeroForOne  : tokenIn == Currency.unwrap(poolKey.currency0),
            exactAmount : amountIn,
            hookData    : bytes("")
        });

        ( uint256 amountOut, ) = IV4QuoterLike(UNISWAP_V4_QUOTER).quoteExactInputSingle(params);

        return uint128(amountOut);
    }

    function _fromNormalizedAmount(address token, uint256 normalizedAmount) internal view returns (uint256 amount) {
        return normalizedAmount * (10 ** IERC20Metadata(token).decimals()) / 1e18;
    }

    function _toNormalizedAmount(address token, uint256 amount) internal view returns (uint256 normalizedAmount) {
        return amount * 1e18 / (10 ** IERC20Metadata(token).decimals());
    }

    function deal(address token, address to, uint256 amount) internal override {
        if (token == Ethereum.USDG) {
            vm.store(Ethereum.USDG, keccak256(abi.encode(to, 1)), bytes32(amount));  // 1 is the USDG_BALANCES_SLOT_INDEX.
            return;
        }
        super.deal(token, to, amount);
    }

}
