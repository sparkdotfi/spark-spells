// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.34;

import { VmSafe } from "../../../lib/forge-std/src/Vm.sol";

import { IERC20 }                   from "../../../lib/openzeppelin-contracts/contracts/token/ERC20/IERC20.sol";
import { IERC20Metadata }           from "../../../lib/openzeppelin-contracts/contracts/token/ERC20/extensions/IERC20Metadata.sol";
import { IERC4626 }                 from "../../../lib/openzeppelin-contracts/contracts/interfaces/IERC4626.sol";
import { IAccessControl }           from "../../../lib/openzeppelin-contracts/contracts/access/IAccessControl.sol";
import { IAccessControlEnumerable } from "../../../lib/openzeppelin-contracts/contracts/access/extensions/IAccessControlEnumerable.sol";

import { Id, IMorpho, MarketParams } from "../../../lib/metamorpho/lib/morpho-blue/src/interfaces/IMorpho.sol";
import { MarketParamsLib }           from "../../../lib/metamorpho/lib/morpho-blue/src/libraries/MarketParamsLib.sol";

import { BeaconConfig } from "../../../lib/diamond-pau/src/libraries/BeaconConfig.sol";

import { IController }             from "../../../lib/diamond-pau/src/interfaces/IController.sol";
import { IEnumerableIntegrations } from "../../../lib/diamond-pau/src/interfaces/IEnumerableIntegrations.sol";

import { ICCTPController }          from "../../../lib/diamond-pau/src/facets/cctp/ICCTPController.sol";
import { IERC4626Controller }       from "../../../lib/diamond-pau/src/facets/erc4626/IERC4626Controller.sol";
import { ILayerZeroController }     from "../../../lib/diamond-pau/src/facets/layer-zero/ILayerZeroController.sol";
import { ILayerZeroFacet }          from "../../../lib/diamond-pau/src/facets/layer-zero/ILayerZeroFacet.sol";
import { ISparkVaultController }    from "../../../lib/diamond-pau/src/facets/spark-vault/ISparkVaultController.sol";
import { ISparkVaultFacet }         from "../../../lib/diamond-pau/src/facets/spark-vault/ISparkVaultFacet.sol";
import { ISwapAssetController }     from "../../../lib/diamond-pau/src/facets/swap-asset/ISwapAssetController.sol";
import { ITransferAssetController } from "../../../lib/diamond-pau/src/facets/transfer-asset/ITransferAssetController.sol";
import { ITransferAssetFacet }      from "../../../lib/diamond-pau/src/facets/transfer-asset/ITransferAssetFacet.sol";

import { Arbitrum } from "../../../lib/spark-address-registry/src/Arbitrum.sol";
import { Base }     from "../../../lib/spark-address-registry/src/Base.sol";
import { Ethereum } from "../../../lib/spark-address-registry/src/Ethereum.sol";
import { XLayer }   from "../../../lib/spark-address-registry/src/XLayer.sol";

import { IALMProxy }         from "../../../lib/spark-alm-controller/src/interfaces/IALMProxy.sol";
import { IRateLimits }       from "../../../lib/spark-alm-controller/src/interfaces/IRateLimits.sol";
import { ForeignController } from "../../../lib/spark-alm-controller/src/ForeignController.sol";
import { MainnetController } from "../../../lib/spark-alm-controller/src/MainnetController.sol";
import { RateLimitHelpers }  from "../../../lib/spark-alm-controller/src/RateLimitHelpers.sol";

import { ReserveConfiguration } from "../../../lib/sparklend-v1-core/contracts/protocol/libraries/configuration/ReserveConfiguration.sol";

import { CCTPForwarder } from "../../../lib/xchain-helpers/src/forwarders/CCTPForwarder.sol";

import { Bridge }                from "../../../lib/xchain-helpers/src/testing/Bridge.sol";
import { Domain, DomainHelpers } from "../../../lib/xchain-helpers/src/testing/Domain.sol";
import { RecordedLogs }          from "../../../lib/xchain-helpers/src/testing/utils/RecordedLogs.sol";

import { CCTPV2BridgeTesting, IMessengerV2 } from "../../../lib/xchain-helpers/src/testing/bridges/CCTPV2BridgeTesting.sol";
import { OptimismBridgeTesting }             from "../../../lib/xchain-helpers/src/testing/bridges/OptimismBridgeTesting.sol";

import { ChainIdUtils } from "../../libraries/ChainIdUtils.sol";

import { SparklendTests }           from "../../test-harness/SparklendTests.sol";
import { SparkLiquidityLayerTests } from "../../test-harness/SparkLiquidityLayerTests.sol";
import { SpellTests }               from "../../test-harness/SpellTests.sol";

import {
    IALMProxyFreezableLike,
    IMorphoMarketV1AdapterV2FactoryLike,
    IMorphoOracleFactoryLike,
    IMorphoVaultV2FactoryLike,
    IMorphoVaultV2Like,
    ISparkVaultV2Like,
    IStarGuardLike
} from "../../interfaces/Interfaces.sol";

import { SparkPayloadEthereum } from "../../SparkPayloadEthereum.sol";

interface IAdministeredAgentLike {

    function actorCount() external view returns (uint256);

    function call(address target, bytes memory data) external payable returns (bytes memory result);

    function getActor(uint256 index) external view returns (address);

}

interface IMorphoMarketV1AdapterLike {

    function abdicate(bytes4 selector) external;

    function abdicated(bytes4 selector) external view returns (bool);

    function adaptiveCurveIrm() external view returns (address);

    function asset() external view returns (address);

    function burnShares(bytes32 marketId) external;

    function factory() external view returns (address);

    function increaseTimelock(bytes4 selector, uint256 newDuration) external;

    function marketIdsLength() external view returns (uint256);

    function morpho() external view returns (address);

    function parentVault() external view returns (address);

    function setSkimRecipient(address newSkimRecipient) external;

    function skimRecipient() external view returns (address);

    function timelock(bytes4 selector) external view returns (uint256);

}

interface IMorphoVaultV2ConfigLike {

    function absoluteCap(bytes32 id) external view returns (uint256);

    function forceDeallocatePenalty(address adapter) external view returns (uint256);

    function receiveAssetsGate() external view returns (address);

    function receiveSharesGate() external view returns (address);

    function relativeCap(bytes32 id) external view returns (uint256);

    function sendAssetsGate() external view returns (address);

    function sendSharesGate() external view returns (address);

    function setManagementFee(uint256 newManagementFee) external;

    function setManagementFeeRecipient(address newManagementFeeRecipient) external;

    function setPerformanceFee(uint256 newPerformanceFee) external;

    function setPerformanceFeeRecipient(address newPerformanceFeeRecipient) external;

    function setSendAssetsGate(address newSendAssetsGate) external;

}

interface IFiatTokenLike {

    function configureMinter(address minter, uint256 minterAllowedAmount) external returns (bool);

    function masterMinter() external view returns (address);

    function minterAllowance(address minter) external view returns (uint256);

}

interface IOFTLike {

    function peers(uint32 eid) external view returns (bytes32 peer);

}

interface ITokenMessengerLike {

    function localMinter() external view returns (address);

}

interface ITokenMinterLike {

    function burnLimitsPerMessage(address token) external view returns (uint256);

}

interface ISafeLike {

    function getOwners() external view returns (address[] memory);

    function getThreshold() external view returns (uint256);

    function isOwner(address owner) external view returns (bool);

}

interface IMorphoChainlinkOracleV2Like {

    function BASE_FEED_1() external view returns (address);

    function BASE_FEED_2() external view returns (address);

    function BASE_VAULT() external view returns (address);

    function BASE_VAULT_CONVERSION_SAMPLE() external view returns (uint256);

    function QUOTE_FEED_1() external view returns (address);

    function QUOTE_FEED_2() external view returns (address);

    function QUOTE_VAULT() external view returns (address);

    function QUOTE_VAULT_CONVERSION_SAMPLE() external view returns (uint256);

    function SCALE_FACTOR() external view returns (uint256);

    function price() external view returns (uint256);

}

interface IChainlinkFeedLike {

    function decimals() external view returns (uint8);

    function latestRoundData()
        external
        view
        returns (uint80 roundId, int256 answer, uint256 startedAt, uint256 updatedAt, uint80 answeredInRound);

}

interface ISparkVaultLike is ISparkVaultV2Like {

    function assetsOutstanding() external view returns (uint256);

}

interface ISpUsdcPauControllerLike is
    IController,
    ICCTPController,
    IERC4626Controller,
    ISparkVaultController,
    ITransferAssetController
{}

contract SparkEthereum_20261217_SLLTests is SparkLiquidityLayerTests {

    using DomainHelpers for Domain;

    bytes32 internal constant ALLOCATOR_ROLE     = keccak256("ALLOCATOR_ROLE");
    bytes32 internal constant DEFAULT_ADMIN_ROLE = 0x00;

    uint32 internal constant CCTP_DOMAIN_ID_XLAYER = 37;

    // Sentora x Spark PYUSD Morpho Vault V2 (Item 6).
    address internal constant SENTORA_PYUSD_VAULT_ADAPTER = 0xD26d92b91DeD5944D78AFFC037ea21eB5b383429;
    address internal constant SENTORA_SPARK_CURATOR       = 0xff070333654aaE76A0A77465E4F0fd101C57c03F;  // 2-of-2 Safe of SENTORA_SAFE and SOTER_SAFE_SIGNER
    address internal constant SENTORA_SAFE                = 0x9e396dE3312D373b87F9BD8763fb48184b42aac0;  // Sentora: curator signer, allocator and sentinel
    address internal constant SOTER_SAFE_SIGNER           = 0xAB5710211458FC8d7E0Be628202F47DdbD3F38Eb;  // Soter Labs: curator signer
    address internal constant SENTORA_ALLOCATOR           = 0xC4Ba4e822C420452fe2BAB93211208D3CcBd79D3;  // Sentora EOA
    address internal constant SPARK_SENTINEL              = 0x50c770E6dC6CfdEE33509273FA9a215bfAffF9B2;  // Spark 3-of-5 Safe, XLayer.MORPHO_SENTINEL_MULTISIG
    address internal constant SENTORA_FEE_RECIPIENT       = 0xbE6b7dCa8D5FCE23B07E0Da9b01d466b95b3EDF3;
    address internal constant VAULT_DEPLOYER              = 0x95293975f62eBa19CE873BcDE0f21de2Cc32f16a;  // Phoenix Labs deployer, same on X Layer

    address internal constant MORPHO_CHAINLINK_ORACLE_FACTORY = 0x3A7bB36Ee3f3eE32A60e9f2b33c1e5f2E83ad766;

    address internal constant WETH_PYUSD_ORACLE  = 0x727c2B72d9723a3cd053962d5bB2bffcA2F9a54d;
    address internal constant WBTC_PYUSD_ORACLE  = 0x09dbf9502d43445b33883837a51D06Fc9B9CdEC4;
    address internal constant CBBTC_PYUSD_ORACLE = 0xA6D6950c9F177F1De7f7757FB33539e3Ec60182a;
    address internal constant WEETH_PYUSD_ORACLE = 0xa3A7A3ceFee206f9d7Fe00eC3C83324ED4228411;

    address internal constant CHAINLINK_BTC_USD_FEED     = 0xF4030086522a5bEEa4988F8cA5B36dbC97BeE88c;
    address internal constant CHAINLINK_ETH_USD_FEED     = 0x5f4eC3Df9cbd43714FE2740f5E3616155c5b8419;
    address internal constant CHAINLINK_ETH_USD_SVR_FEED = 0xc0053f3FBcCD593758258334Dfce24C2A9A673aD;
    address internal constant CHAINLINK_WBTC_BTC_FEED    = 0xfdFD9C85aD200c506Cf9e21F1FD8dd01932FBB23;
    address internal constant WEETH_ETH_RATE_FEED        = 0x4270E1817576bbA4b640466bE79A408Ef128F828;  // weETH.getRate(), 18 decimals
    address internal constant DUMMY_12_DECIMALS_FEED     = 0xc3866d726C204C0836E0677A31973c649888973D;  // Returns 1e12, rescales the weETH price

    bytes32 internal constant WETH_PYUSD_MARKET_ID  = 0x1669f02dddb7b2e6f765c86bd4510c5d7ad24a9f9411c6c025ea7d69f38512e7;
    bytes32 internal constant WBTC_PYUSD_MARKET_ID  = 0x83b08b4d9c65bb4fc436e404a97a0597258967f916be46f3035cb803abc64de6;
    bytes32 internal constant CBBTC_PYUSD_MARKET_ID = 0xb9c683303636f1907455ac7c10358ac95b1b61df2d2f972545bed0b9d02d8fdc;
    bytes32 internal constant WEETH_PYUSD_MARKET_ID = 0x33645b978cd82c7a8992c6dde683512911f8974a362e5240ef2df5350ac734a7;

    // Spark Blue Chip USDT0 Vault on X Layer (Item 3).
    address internal constant SPARK_BLUE_CHIP_USDT0_VAULT         = 0x30382798803c8911828c6c08d62b03267ED5Cfce;
    address internal constant SPARK_BLUE_CHIP_USDT0_VAULT_ADAPTER = 0x33aF3a1E36bf22a27A7DE3e813CbA32f365dc958;

    address internal constant XLAYER_MORPHO_CHAINLINK_ORACLE_FACTORY = 0x625Eb26d759ef8077202d4a5A63098B4B28616Db;
    address internal constant XLAYER_CHAINLINK_BTC_USD_FEED          = 0x4D6f6488a2B3a5f7b088f276887f608a1e9805c4;

    bytes32 internal constant SPUSDT_USDT0_MARKET_ID = 0x8d9b690e98a389a8bc8c1431bab41083c12224e2a1458e971b65d8dafcdb36bc;
    bytes32 internal constant SPUSDC_USDT0_MARKET_ID = 0xe481ffc1fde0074cc2a601bd69ab2561b3e76056294d0e5cb2fb1216f605e9f5;
    bytes32 internal constant XBTC_USDT0_MARKET_ID   = 0xb9dc215487c1f2fe00195a520de018d6d66e5c65475edbc081a043bca944110a;

    mapping(uint256 chainId => uint256 timestamp) internal forkTimestamp;

    IERC20   internal eth_usdc  = IERC20(Ethereum.USDC);
    IERC20   internal eth_usds  = IERC20(Ethereum.USDS);
    IERC20   internal eth_usdt  = IERC20(Ethereum.USDT);
    IERC4626 internal eth_susdc = IERC4626(Ethereum.SUSDC);
    IERC4626 internal eth_susds = IERC4626(Ethereum.SUSDS);

    ISparkVaultLike internal eth_spUsdc = ISparkVaultLike(Ethereum.SPARK_VAULT_V2_SPUSDC);
    ISparkVaultLike internal eth_spUsdt = ISparkVaultLike(Ethereum.SPARK_VAULT_V2_SPUSDT);

    IALMProxy         internal eth_legacy_almProxy   = IALMProxy(Ethereum.ALM_PROXY);
    MainnetController internal eth_legacy_controller = MainnetController(Ethereum.ALM_CONTROLLER);
    IRateLimits       internal eth_legacy_rateLimits = IRateLimits(Ethereum.ALM_RATE_LIMITS);

    address                   internal eth_spUSDCPAU_accessControls = Ethereum.SPUSDC_PAU_ACCESS_CONTROLS;
    address                   internal eth_spUSDCPAU_almProxy       = Ethereum.SPUSDC_PAU_ALM_PROXY;
    ISpUsdcPauControllerLike  internal eth_spUSDCPAU_controller     = ISpUsdcPauControllerLike(Ethereum.SPUSDC_PAU_CONTROLLER);
    IRateLimits               internal eth_spUSDCPAU_rateLimits     = IRateLimits(Ethereum.SPUSDC_PAU_RATE_LIMITS);

    IRateLimits internal eth_spUSDTPAU_rateLimits = IRateLimits(Ethereum.SPUSDT_PAU_RATE_LIMITS);
    IRateLimits internal eth_sllPau_rateLimits    = IRateLimits(Ethereum.SLL_PAU_RATE_LIMITS);

    ForeignController internal arb_legacy_controller    = ForeignController(Arbitrum.ALM_CONTROLLER);
    IRateLimits       internal arb_legacy_rateLimits    = IRateLimits(Arbitrum.ALM_RATE_LIMITS);
    ICCTPController   internal arb_sllPau_controller    = ICCTPController(Arbitrum.PAU_CONTROLLER);
    IRateLimits       internal arb_sllPau_rateLimits    = IRateLimits(Arbitrum.PAU_RATELIMITS);
    IRateLimits       internal arb_spUSDTPAU_rateLimits = IRateLimits(Arbitrum.SPUSDT_PAU_RATE_LIMITS);

    ForeignController internal base_legacy_controller = ForeignController(Base.ALM_CONTROLLER);
    IRateLimits       internal base_legacy_rateLimits = IRateLimits(Base.ALM_RATE_LIMITS);
    ICCTPController   internal base_sllPau_controller = ICCTPController(Base.PAU_CONTROLLER);
    IRateLimits       internal base_sllPau_rateLimits = IRateLimits(Base.PAU_RATE_LIMITS);

    ForeignController internal xlayer_legacy_controller = ForeignController(XLayer.SPUSDT_ALM_CONTROLLER);
    IRateLimits       internal xlayer_legacy_rateLimits = IRateLimits(XLayer.SPUSDT_ALM_RATE_LIMITS);

    IERC20   internal xlayer_usdc       = IERC20(XLayer.USDC);
    IERC4626 internal xlayer_morphoUsdc = IERC4626(XLayer.MORPHO_VAULT_V2_USDC);

    ISparkVaultLike internal xlayer_spUsdc = ISparkVaultLike(XLayer.SPARK_VAULT_V2_SPUSDC);

    address                  internal xlayer_spUSDCPAU_almProxy   = XLayer.SPUSDC_PAU_ALM_PROXY;
    ISpUsdcPauControllerLike internal xlayer_spUSDCPAU_controller = ISpUsdcPauControllerLike(XLayer.SPUSDC_PAU_CONTROLLER);
    IRateLimits              internal xlayer_spUSDCPAU_rateLimits = IRateLimits(XLayer.SPUSDC_PAU_RATE_LIMITS);

    constructor() {
        _spellId   = 20261217;
        _blockDate = 1796985000;  // Dec-11-2026 10:30:00 AM +UTC
    }

    function setUp() public override {
        super.setUp();

        _recordForkTimestamps();

        chainData[ChainIdUtils.ArbitrumOne()].payload = 0x4089147BD31b837d9161325B38DB9793DE1f987c;
        chainData[ChainIdUtils.Base()].payload        = 0x7cDcea5BaDdD6433f288bE318a66D87FAb6e7704;
        chainData[ChainIdUtils.Ethereum()].payload    = 0x105D08cd93F31eCeC6F60B22D37EF9b56125307f;
        chainData[ChainIdUtils.XLayer()].payload      = 0x3A70D54cdCc916A022b603C9D455b29511883987;
    }

    /**********************************************************************************************/
    /*** Ethereum - Item 1: spUSDC onto the spUSDC PAU                                          ***/
    /**********************************************************************************************/

    function test_ETHEREUM_spUsdcPau_integrations() external onChain(ChainIdUtils.Ethereum()) {
        assertEq(eth_spUSDCPAU_controller.integrations().length, 2);

        assertEq(eth_spUSDCPAU_controller.getConfig(BeaconConfig.CCTP_INTEGRATION).facet,           Ethereum.CCTP_FACET);
        assertEq(eth_spUSDCPAU_controller.getConfig(BeaconConfig.ERC4626_INTEGRATION).facet,        Ethereum.ERC4626_FACET);
        assertEq(eth_spUSDCPAU_controller.getConfig(BeaconConfig.SPARK_VAULT_INTEGRATION).facet,    address(0));
        assertEq(eth_spUSDCPAU_controller.getConfig(BeaconConfig.TRANSFER_ASSET_INTEGRATION).facet, address(0));

        _executeAllPayloadsAndBridges();

        assertEq(eth_spUSDCPAU_controller.integrations().length, 4);

        assertEq(eth_spUSDCPAU_controller.getConfig(BeaconConfig.CCTP_INTEGRATION).facet,           Ethereum.CCTP_FACET);
        assertEq(eth_spUSDCPAU_controller.getConfig(BeaconConfig.ERC4626_INTEGRATION).facet,        Ethereum.ERC4626_FACET);
        assertEq(eth_spUSDCPAU_controller.getConfig(BeaconConfig.SPARK_VAULT_INTEGRATION).facet,    Ethereum.SPARK_VAULT_FACET);
        assertEq(eth_spUSDCPAU_controller.getConfig(BeaconConfig.TRANSFER_ASSET_INTEGRATION).facet, Ethereum.TRANSFER_ASSET_FACET);

        _assertIntegrationEnabled(address(eth_spUSDCPAU_controller), BeaconConfig.buildSparkVaultIntegration(Ethereum.SPARK_VAULT_FACET));
        _assertIntegrationEnabled(address(eth_spUSDCPAU_controller), BeaconConfig.buildTransferAssetIntegration(Ethereum.TRANSFER_ASSET_FACET));
    }

    function test_ETHEREUM_spUsdc_takerAndSetterRoles() external onChain(ChainIdUtils.Ethereum()) {
        bytes32 takerRole  = eth_spUsdc.TAKER_ROLE();
        bytes32 setterRole = eth_spUsdc.SETTER_ROLE();

        _assertOnlyRoleMember(address(eth_spUsdc), takerRole,          Ethereum.ALM_PROXY);
        _assertOnlyRoleMember(address(eth_spUsdc), setterRole,         Ethereum.ALM_PROXY_FREEZABLE);
        _assertOnlyRoleMember(address(eth_spUsdc), DEFAULT_ADMIN_ROLE, Ethereum.SPARK_PROXY);

        _executeAllPayloadsAndBridges();

        _assertOnlyRoleMember(address(eth_spUsdc), takerRole,          eth_spUSDCPAU_almProxy);
        _assertOnlyRoleMember(address(eth_spUsdc), setterRole,         Ethereum.SPARK_ADMINISTERED_AGENT);
        _assertOnlyRoleMember(address(eth_spUsdc), DEFAULT_ADMIN_ROLE, Ethereum.SPARK_PROXY);

        // The old setter can no longer set the VSR; the Spark Vaults Administered Agent can.

        uint256 maxVsr = eth_spUsdc.maxVsr();

        vm.expectRevert(
            abi.encodeWithSignature(
                "AccessControlUnauthorizedAccount(address,bytes32)",
                Ethereum.ALM_PROXY_FREEZABLE,
                setterRole
            )
        );
        vm.prank(Ethereum.ALM_PROXY_FREEZABLE);
        eth_spUsdc.setVsr(maxVsr);

        _callAsAgent(
            Ethereum.ALM_RELAYER_MULTISIG,
            Ethereum.PLANNER_ADMINISTERED_AGENT,
            Ethereum.SPARK_ADMINISTERED_AGENT,
            Ethereum.SPARK_VAULT_V2_SPUSDC,
            abi.encodeCall(ISparkVaultV2Like.setVsr, (maxVsr)),
            0
        );

        assertEq(eth_spUsdc.vsr(), maxVsr);
    }

    function test_ETHEREUM_spUsdcPau_allocatorRole() external onChain(ChainIdUtils.Ethereum()) {
        _assertOnlyRoleMember(eth_spUSDCPAU_accessControls, ALLOCATOR_ROLE,     Ethereum.SPUSDC_PAU_ADMINISTERED_AGENT);
        _assertOnlyRoleMember(eth_spUSDCPAU_accessControls, DEFAULT_ADMIN_ROLE, Ethereum.SPARK_PROXY);

        _executeAllPayloadsAndBridges();

        _assertOnlyRoleMember(eth_spUSDCPAU_accessControls, ALLOCATOR_ROLE,     Ethereum.SPARK_ADMINISTERED_AGENT);
        _assertOnlyRoleMember(eth_spUSDCPAU_accessControls, DEFAULT_ADMIN_ROLE, Ethereum.SPARK_PROXY);

        // The old allocator can't call into the controller.
        vm.expectRevert(abi.encodeWithSignature("AccessControlUnauthorizedAccount(address,bytes32)", Ethereum.SPUSDC_PAU_ADMINISTERED_AGENT, ALLOCATOR_ROLE));
        vm.prank(Ethereum.ALM_RELAYER_MULTISIG);
        IAdministeredAgentLike(Ethereum.SPUSDC_PAU_ADMINISTERED_AGENT).call(
            address(eth_spUSDCPAU_controller),
            abi.encodeCall(ISparkVaultController.sparkVault_take, (Ethereum.SPARK_VAULT_V2_SPUSDC, 1e6))
        );

        // The new allocator can.
        assertEq(eth_usdc.balanceOf(eth_spUSDCPAU_almProxy), 0);

        _callAsAgent(
            Ethereum.ALM_RELAYER_MULTISIG,
            Ethereum.PLANNER_ADMINISTERED_AGENT,
            Ethereum.SPARK_ADMINISTERED_AGENT,
            address(eth_spUSDCPAU_controller),
            abi.encodeCall(ISparkVaultController.sparkVault_take, (Ethereum.SPARK_VAULT_V2_SPUSDC, 1e6)),
            0
        );

        assertEq(eth_usdc.balanceOf(eth_spUSDCPAU_almProxy), 1e6);
    }

    function test_ETHEREUM_spUsdcPau_rateLimits() external onChain(ChainIdUtils.Ethereum()) {
        bytes32 pauTakeKey     = ISparkVaultFacet(Ethereum.SPARK_VAULT_FACET).getTakeRateLimitKey(Ethereum.SPARK_VAULT_V2_SPUSDC);
        bytes32 pauTransferKey = ITransferAssetFacet(Ethereum.TRANSFER_ASSET_FACET).getTransferRateLimitKey(Ethereum.USDC, Ethereum.SPARK_VAULT_V2_SPUSDC);

        bytes32 sllTakeKey     = RateLimitHelpers.makeAddressKey(eth_legacy_controller.LIMIT_SPARK_VAULT_TAKE(), Ethereum.SPARK_VAULT_V2_SPUSDC);
        bytes32 sllTransferKey = RateLimitHelpers.makeAddressAddressKey(eth_legacy_controller.LIMIT_ASSET_TRANSFER(), Ethereum.USDC, Ethereum.SPARK_VAULT_V2_SPUSDC);

        // The facets, not yet wired on the spUSDC PAU, derive the same keys as the legacy controller.
        assertEq(pauTakeKey,     0x551ef1c80901ee595b1b050448a47310d62b478340eeadc1b630250809d5b5b6);
        assertEq(pauTransferKey, 0x4c0f2ac6cd9c5fec4a4fbe464c7a389699aaa5e30f881eff343b4dc52358d030);
        assertEq(sllTakeKey,     pauTakeKey);
        assertEq(sllTransferKey, pauTransferKey);

        _assertRateLimit(address(eth_spUSDCPAU_rateLimits), pauTakeKey,     0, 0);
        _assertRateLimit(address(eth_spUSDCPAU_rateLimits), pauTransferKey, 0, 0);

        _assertUnlimitedRateLimit(Ethereum.ALM_RATE_LIMITS, sllTakeKey);
        _assertUnlimitedRateLimit(Ethereum.ALM_RATE_LIMITS, sllTransferKey);

        // The sUSDC ERC4626 keys are already unlimited on the PAU and are not touched.
        _assertUnlimitedRateLimit(address(eth_spUSDCPAU_rateLimits), _ethSpUsdc_susdc_depositKey());
        _assertUnlimitedRateLimit(address(eth_spUSDCPAU_rateLimits), _ethSpUsdc_susdc_withdrawKey());

        _executeAllPayloadsAndBridges();

        // The wired controller derives the same keys.
        assertEq(eth_spUSDCPAU_controller.sparkVault_getTakeRateLimitKey(Ethereum.SPARK_VAULT_V2_SPUSDC),                      pauTakeKey);
        assertEq(eth_spUSDCPAU_controller.transferAsset_getTransferRateLimitKey(Ethereum.USDC, Ethereum.SPARK_VAULT_V2_SPUSDC), pauTransferKey);

        _assertUnlimitedRateLimit(address(eth_spUSDCPAU_rateLimits), pauTakeKey);
        _assertUnlimitedRateLimit(address(eth_spUSDCPAU_rateLimits), pauTransferKey);

        _assertRateLimit(Ethereum.ALM_RATE_LIMITS, sllTakeKey,     0, 0);
        _assertRateLimit(Ethereum.ALM_RATE_LIMITS, sllTransferKey, 0, 0);

        _assertUnlimitedRateLimit(address(eth_spUSDCPAU_rateLimits), _ethSpUsdc_susdc_depositKey());
        _assertUnlimitedRateLimit(address(eth_spUSDCPAU_rateLimits), _ethSpUsdc_susdc_withdrawKey());

        vm.expectRevert("RateLimits/zero-maxAmount");
        vm.prank(Ethereum.ALM_RELAYER_MULTISIG);
        eth_legacy_controller.takeFromSparkVault(Ethereum.SPARK_VAULT_V2_SPUSDC, 1e6);

        vm.expectRevert("RateLimits/zero-maxAmount");
        vm.prank(Ethereum.ALM_RELAYER_MULTISIG);
        eth_legacy_controller.transferAsset(Ethereum.USDC, Ethereum.SPARK_VAULT_V2_SPUSDC, 1e6);
    }

    function test_ETHEREUM_spUsdcPau_takeAndTransfer() external onChain(ChainIdUtils.Ethereum()) {
        _executeAllPayloadsAndBridges();

        uint256 vaultBalance = eth_usdc.balanceOf(Ethereum.SPARK_VAULT_V2_SPUSDC);

        assertEq(vaultBalance,                               10_000_000e6);
        assertEq(eth_usdc.balanceOf(eth_spUSDCPAU_almProxy), 0);

        _assertUnlimitedRateLimit(address(eth_spUSDCPAU_rateLimits), eth_spUSDCPAU_controller.sparkVault_getTakeRateLimitKey(Ethereum.SPARK_VAULT_V2_SPUSDC));

        _callAsAgent(
            Ethereum.ALM_RELAYER_MULTISIG,
            Ethereum.PLANNER_ADMINISTERED_AGENT,
            Ethereum.SPARK_ADMINISTERED_AGENT,
            address(eth_spUSDCPAU_controller),
            abi.encodeCall(ISparkVaultController.sparkVault_take, (Ethereum.SPARK_VAULT_V2_SPUSDC, 1_000_000e6)),
            0
        );

        assertEq(eth_usdc.balanceOf(Ethereum.SPARK_VAULT_V2_SPUSDC), vaultBalance - 1_000_000e6);
        assertEq(eth_usdc.balanceOf(eth_spUSDCPAU_almProxy),         1_000_000e6);

        _assertUnlimitedRateLimit(address(eth_spUSDCPAU_rateLimits), eth_spUSDCPAU_controller.sparkVault_getTakeRateLimitKey(Ethereum.SPARK_VAULT_V2_SPUSDC));
        _assertUnlimitedRateLimit(address(eth_spUSDCPAU_rateLimits), eth_spUSDCPAU_controller.transferAsset_getTransferRateLimitKey(Ethereum.USDC, Ethereum.SPARK_VAULT_V2_SPUSDC));

        _callAsAgent(
            Ethereum.ALM_RELAYER_MULTISIG,
            Ethereum.PLANNER_ADMINISTERED_AGENT,
            Ethereum.SPARK_ADMINISTERED_AGENT,
            address(eth_spUSDCPAU_controller),
            abi.encodeCall(ITransferAssetController.transferAsset_transfer, (Ethereum.USDC, Ethereum.SPARK_VAULT_V2_SPUSDC, 1_000_000e6)),
            0
        );

        assertEq(eth_usdc.balanceOf(Ethereum.SPARK_VAULT_V2_SPUSDC), vaultBalance);
        assertEq(eth_usdc.balanceOf(eth_spUSDCPAU_almProxy),         0);

        _assertUnlimitedRateLimit(address(eth_spUSDCPAU_rateLimits), eth_spUSDCPAU_controller.transferAsset_getTransferRateLimitKey(Ethereum.USDC, Ethereum.SPARK_VAULT_V2_SPUSDC));
    }

    function test_ETHEREUM_spUsdcPau_susdcBacking() external onChain(ChainIdUtils.Ethereum()) {
        _warpToForkBlock(ChainIdUtils.Ethereum());

        uint256 assetsOutstanding = eth_spUsdc.assetsOutstanding();
        uint256 totalAssets       = eth_spUsdc.totalAssets();

        uint256 sllSusdsShares     = eth_susds.balanceOf(Ethereum.ALM_PROXY);
        uint256 pauSusdcShares     = eth_susdc.balanceOf(eth_spUSDCPAU_almProxy);
        uint256 expectedSusdsSpent = eth_susds.previewWithdraw(assetsOutstanding * 1e12);
        uint256 expectedSusdcMint  = eth_susdc.previewDeposit(assetsOutstanding);

        bytes32 swapKey = eth_legacy_controller.LIMIT_USDS_TO_USDC();

        uint256 swapLimit = eth_legacy_rateLimits.getCurrentRateLimit(swapKey);

        assertEq(assetsOutstanding,  193_170_230.074467e6);
        assertEq(totalAssets,        203_170_230.074467e6);
        assertEq(sllSusdsShares,     186_943_884.089361980323449567e18);
        assertEq(pauSusdcShares,     22_953_741.173330635177237471e18);   // Backing of X Layer spUSDC
        assertEq(expectedSusdsSpent, 172_568_036.876285237784158541e18);
        assertEq(expectedSusdcMint,  172_568_036.876285237784158540e18);
        assertEq(swapLimit,          1_000_000_000e6);

        // USDS dust left on the Spark Liquidity Layer by the relayer's swaps since the December 3, 2026 spell executed.
        assertEq(eth_usds.balanceOf(Ethereum.ALM_PROXY),  0);
        assertEq(eth_usdc.balanceOf(Ethereum.ALM_PROXY),  0);
        assertEq(eth_susdc.balanceOf(Ethereum.ALM_PROXY), 0);
        assertEq(eth_usdc.allowance(Ethereum.ALM_PROXY, Ethereum.SUSDC), 0);
        uint256 sUsdsTotalSupply = eth_susds.totalSupply();
        uint256 sUsdsTotalAssets = eth_susds.totalAssets();
        uint256 spUsdcPauUsdcValue = eth_susdc.convertToAssets(eth_susdc.balanceOf(eth_spUSDCPAU_almProxy));

        RecordedLogs.init();

        _executeAllPayloadsAndBridges();

        _warpToForkBlock(ChainIdUtils.Ethereum());

        // sUSDC holds the same amount of sUSDS that was previously in the legacy ALMProxy
        assertApproxEqAbs(eth_susds.totalSupply(), sUsdsTotalSupply, 1);
        assertApproxEqAbs(eth_susds.totalAssets(), sUsdsTotalAssets, 1);
        uint256 spUsdcPauUsdcValueAfter = eth_susdc.convertToAssets(eth_susdc.balanceOf(eth_spUSDCPAU_almProxy));
        assertApproxEqAbs(spUsdcPauUsdcValueAfter - spUsdcPauUsdcValue, assetsOutstanding, 1);

        // The Spark Liquidity Layer spent sUSDS worth the outstanding assets, swapped exactly that much USDS and holds
        // no USDC or sUSDC; the USDS dust is untouched.
        assertEq(eth_susds.balanceOf(Ethereum.ALM_PROXY), sllSusdsShares - expectedSusdsSpent);
        assertEq(eth_usds.balanceOf(Ethereum.ALM_PROXY),  0);
        assertEq(eth_usdc.balanceOf(Ethereum.ALM_PROXY),  0);
        assertEq(eth_susdc.balanceOf(Ethereum.ALM_PROXY), 0);
        assertEq(eth_usdc.allowance(Ethereum.ALM_PROXY, Ethereum.SUSDC), 0);

        // The spUSDC PAU received sUSDC worth the outstanding assets on top of the X Layer spUSDC backing it holds.
        assertEq(eth_susdc.balanceOf(eth_spUSDCPAU_almProxy), pauSusdcShares + expectedSusdcMint);
        assertEq(eth_usdc.balanceOf(eth_spUSDCPAU_almProxy),  0);

        assertApproxEqAbs(eth_susdc.convertToAssets(expectedSusdcMint), assetsOutstanding, 1);

        // The vault's accounting is unchanged by the spell.
        assertEq(eth_spUsdc.assetsOutstanding(), assetsOutstanding);
        assertEq(eth_spUsdc.totalAssets(),       totalAssets);

        // The swap consumed the Spark Liquidity Layer USDS to USDC limit.
        assertEq(eth_legacy_rateLimits.getCurrentRateLimit(swapKey), swapLimit - assetsOutstanding);

        // The temporary grants are revoked.
        assertEq(eth_legacy_controller.hasRole(eth_legacy_controller.RELAYER(), Ethereum.SPARK_PROXY), false);
        assertEq(eth_legacy_almProxy.hasRole(eth_legacy_almProxy.CONTROLLER(),  Ethereum.SPARK_PROXY), false);

        VmSafe.Log[] memory controllerLogs = _getRecordedRoleLogs(Ethereum.ALM_CONTROLLER);
        VmSafe.Log[] memory almProxyLogs   = _getRecordedRoleLogs(Ethereum.ALM_PROXY);

        assertEq(controllerLogs.length, 2);
        assertEq(almProxyLogs.length,   2);

        _assertRoleLog(controllerLogs[0], Ethereum.ALM_CONTROLLER, IAccessControl.RoleGranted.selector, eth_legacy_controller.RELAYER(),  Ethereum.SPARK_PROXY, Ethereum.SPARK_PROXY);
        _assertRoleLog(controllerLogs[1], Ethereum.ALM_CONTROLLER, IAccessControl.RoleRevoked.selector, eth_legacy_controller.RELAYER(),  Ethereum.SPARK_PROXY, Ethereum.SPARK_PROXY);
        _assertRoleLog(almProxyLogs[0],   Ethereum.ALM_PROXY,      IAccessControl.RoleGranted.selector, eth_legacy_almProxy.CONTROLLER(), Ethereum.SPARK_PROXY, Ethereum.SPARK_PROXY);
        _assertRoleLog(almProxyLogs[1],   Ethereum.ALM_PROXY,      IAccessControl.RoleRevoked.selector, eth_legacy_almProxy.CONTROLLER(), Ethereum.SPARK_PROXY, Ethereum.SPARK_PROXY);
    }

    function test_ETHEREUM_spUsdcPau_susdcWithdrawAndDeposit() external onChain(ChainIdUtils.Ethereum()) {
        _executeAllPayloadsAndBridges();

        uint256 sharesBefore = eth_susdc.balanceOf(eth_spUSDCPAU_almProxy);

        assertEq(eth_usdc.balanceOf(eth_spUSDCPAU_almProxy), 0);

        // Redeem sUSDC for 1,000,000 USDC.
        _callAsAgent(
            Ethereum.ALM_RELAYER_MULTISIG,
            Ethereum.PLANNER_ADMINISTERED_AGENT,
            Ethereum.SPARK_ADMINISTERED_AGENT,
            address(eth_spUSDCPAU_controller),
            abi.encodeCall(IERC4626Controller.erc4626_withdraw, (Ethereum.SUSDC, 1_000_000e6, type(uint256).max)),
            0
        );

        assertApproxEqAbs(eth_susdc.balanceOf(eth_spUSDCPAU_almProxy), sharesBefore - eth_susdc.convertToShares(1_000_000e6), 1);

        assertEq(eth_usdc.balanceOf(eth_spUSDCPAU_almProxy), 1_000_000e6);

        // Deposit the USDC back into sUSDC.
        _callAsAgent(
            Ethereum.ALM_RELAYER_MULTISIG,
            Ethereum.PLANNER_ADMINISTERED_AGENT,
            Ethereum.SPARK_ADMINISTERED_AGENT,
            address(eth_spUSDCPAU_controller),
            abi.encodeCall(IERC4626Controller.erc4626_deposit, (Ethereum.SUSDC, 1_000_000e6, 0)),
            0
        );

        assertEq(eth_usdc.balanceOf(eth_spUSDCPAU_almProxy), 0);

        assertApproxEqAbs(eth_susdc.balanceOf(eth_spUSDCPAU_almProxy), sharesBefore, 1);
    }

    function test_ETHEREUM_payloadExecution() external onChain(ChainIdUtils.Ethereum()) {
        _warpToForkBlock(ChainIdUtils.Ethereum());

        uint256 assetsOutstanding = eth_spUsdc.assetsOutstanding();
        uint256 sllSusdsShares    = eth_susds.balanceOf(Ethereum.ALM_PROXY);

        assertEq(assetsOutstanding, 193_170_230.074467e6);
        assertEq(sllSusdsShares,    186_943_884.089361980323449567e18);

        // Prank as the ALM Relayer Multisig and redeem all of the SLL's sUSDS shares.
        vm.prank(Ethereum.ALM_RELAYER_MULTISIG);
        eth_legacy_controller.redeemERC4626(Ethereum.SUSDS, sllSusdsShares, 0);

        assertEq(eth_susds.balanceOf(Ethereum.ALM_PROXY), 0);

        // Execute the mainnet payload and expect it to revert because there are no sUSDS shares.
        address payloadAddress = chainData[ChainIdUtils.Ethereum()].payload;

        vm.prank(Ethereum.PAUSE_PROXY);
        IStarGuardLike(Ethereum.SPARK_STAR_GUARD).plot({
            addr_ : payloadAddress,
            tag_  : payloadAddress.codehash
        });

        vm.mockCall(
            payloadAddress,
            abi.encodeWithSelector(SparkPayloadEthereum.isExecutable.selector),
            abi.encode(true)
        );

        vm.expectRevert(abi.encode("SubProxy/delegatecall-error"));
        IStarGuardLike(Ethereum.SPARK_STAR_GUARD).exec();

        // Prank as the ALM Relayer Multisig and deposit all USDS back into sUSDS.
        uint256 sllUsdsBalance = eth_usds.balanceOf(Ethereum.ALM_PROXY);

        vm.prank(Ethereum.ALM_RELAYER_MULTISIG);
        eth_legacy_controller.depositERC4626(Ethereum.SUSDS, sllUsdsBalance, 0);

        assertEq(eth_usds.balanceOf(Ethereum.ALM_PROXY), 0);

        uint256 pauSusdcShares = eth_susdc.balanceOf(eth_spUSDCPAU_almProxy);

        // The payload stays plotted and executes once the Spark Liquidity Layer holds the sUSDS again.
        address payload = IStarGuardLike(Ethereum.SPARK_STAR_GUARD).exec();

        assertEq(payload, payloadAddress);

        assertEq(eth_susdc.balanceOf(eth_spUSDCPAU_almProxy), pauSusdcShares + eth_susdc.convertToShares(assetsOutstanding));
    }

    /**********************************************************************************************/
    /*** Ethereum - Item 2: spUSDT rate limits                                                  ***/
    /**********************************************************************************************/

    function test_ETHEREUM_spUsdtPau_rateLimits() external onChain(ChainIdUtils.Ethereum()) {
        bytes32 initiateUsdsKey = _ethSll_swapAsset_initiateKey(Ethereum.USDS, Ethereum.USDT);
        bytes32 initiateUsdtKey = _ethSll_swapAsset_initiateKey(Ethereum.USDT, Ethereum.USDS);
        bytes32 completeUsdtKey = _ethSpUsdt_swapAsset_completeKey(Ethereum.USDT, Ethereum.USDS);
        bytes32 completeUsdsKey = _ethSpUsdt_swapAsset_completeKey(Ethereum.USDS, Ethereum.USDT);
        bytes32 takeKey         = ISparkVaultController(Ethereum.SPUSDT_PAU_CONTROLLER).sparkVault_getTakeRateLimitKey(Ethereum.SPARK_VAULT_V2_SPUSDT);
        bytes32 transferKey     = ITransferAssetController(Ethereum.SPUSDT_PAU_CONTROLLER).transferAsset_getTransferRateLimitKey(Ethereum.USDT, Ethereum.SPARK_VAULT_V2_SPUSDT);
        bytes32 arbitrumKey     = _ethSpUsdt_layerZero_transferKey(LZ_EID_ARBITRUM);
        bytes32 xlayerKey       = _ethSpUsdt_layerZero_transferKey(LZ_EID_XLAYER);

        assertEq(initiateUsdsKey, 0x5f00748b7c4ab712176d8c8fd5aa13827a010c43b3c624cfa4caf56fc588b39e);
        assertEq(initiateUsdtKey, 0xc2c667eed28a94ce69475599aa8145917a447a9c6259b084a78e763dc090c294);
        assertEq(completeUsdtKey, 0x8c46110fd7b308879cef76601c9133bec9da229836d2e1cac78981210dc52979);
        assertEq(completeUsdsKey, 0x3f3fdc4f78de1d3a90711c409338f933f91d9cdb80af815f97d6c1997defbdd7);
        assertEq(takeKey,         0x0335f36b87501deed8fd62dd9d0a4b0c149568bf2a7e3dc2ffb0920a60d5ba46);
        assertEq(transferKey,     0xe3efee79202351ad64bb73712079e37726f09bcdd2010725adb10a4b569deb93);
        assertEq(arbitrumKey,     0xf8bd106f07ccc5db04c54a164e868c809cc624d434815c0e5ac6e77656d6b9f9);
        assertEq(xlayerKey,       0x3588d8d5b032013d7ec8b1270acc68c8ec5736cd4319fb235cb206abd62c7dcf);

        // The LayerZero peers the keys are derived from are the OFTs' registered peers.
        assertEq(IOFTLike(Ethereum.USDT_OFT).peers(LZ_EID_ARBITRUM), _toBytes32(Arbitrum.USDT_OFT));
        assertEq(IOFTLike(Ethereum.USDT_OFT).peers(LZ_EID_XLAYER),   _toBytes32(XLayer.USDT0_OFT));

        _assertRateLimit(Ethereum.SLL_PAU_RATE_LIMITS, initiateUsdsKey, 10_000_000e18, uint256(200_000_000e18) / 1 days);
        _assertRateLimit(Ethereum.SLL_PAU_RATE_LIMITS, initiateUsdtKey, 10_000_000e6,  uint256(200_000_000e6)  / 1 days);

        _assertRateLimit(Ethereum.SPUSDT_PAU_RATE_LIMITS, completeUsdtKey, 10_000_000e6,  uint256(200_000_000e6)  / 1 days);
        _assertRateLimit(Ethereum.SPUSDT_PAU_RATE_LIMITS, completeUsdsKey, 10_000_000e18, uint256(200_000_000e18) / 1 days);
        _assertRateLimit(Ethereum.SPUSDT_PAU_RATE_LIMITS, takeKey,         10_000_000e6,  uint256(200_000_000e6)  / 1 days);
        _assertRateLimit(Ethereum.SPUSDT_PAU_RATE_LIMITS, transferKey,     10_000_000e6,  uint256(200_000_000e6)  / 1 days);
        _assertRateLimit(Ethereum.SPUSDT_PAU_RATE_LIMITS, arbitrumKey,     5_000_000e6,   uint256(25_000_000e6)   / 1 days);
        _assertRateLimit(Ethereum.SPUSDT_PAU_RATE_LIMITS, xlayerKey,       10_000_000e6,  uint256(100_000_000e6)  / 1 days);  // Set by the December 3, 2026 spell

        _executeAllPayloadsAndBridges();

        _assertRateLimit(Ethereum.SLL_PAU_RATE_LIMITS, initiateUsdsKey, 25_000_000e18, uint256(500_000_000e18) / 1 days);
        _assertRateLimit(Ethereum.SLL_PAU_RATE_LIMITS, initiateUsdtKey, 25_000_000e6,  uint256(500_000_000e6)  / 1 days);

        _assertRateLimit(Ethereum.SPUSDT_PAU_RATE_LIMITS, completeUsdtKey, 25_000_000e6,  uint256(500_000_000e6)  / 1 days);
        _assertRateLimit(Ethereum.SPUSDT_PAU_RATE_LIMITS, completeUsdsKey, 25_000_000e18, uint256(500_000_000e18) / 1 days);
        _assertUnlimitedRateLimit(Ethereum.SPUSDT_PAU_RATE_LIMITS, takeKey);
        _assertRateLimit(Ethereum.SPUSDT_PAU_RATE_LIMITS, transferKey,     25_000_000e6,  uint256(500_000_000e6)  / 1 days);
        _assertRateLimit(Ethereum.SPUSDT_PAU_RATE_LIMITS, arbitrumKey,     5_000_000e6,   uint256(50_000_000e6)   / 1 days);
        _assertRateLimit(Ethereum.SPUSDT_PAU_RATE_LIMITS, xlayerKey,       25_000_000e6,  uint256(200_000_000e6)  / 1 days);

        // The sUSDS ERC4626 keys on the spUSDT PAU stay unlimited.
        _assertUnlimitedRateLimit(Ethereum.SPUSDT_PAU_RATE_LIMITS, IERC4626Controller(Ethereum.SPUSDT_PAU_CONTROLLER).erc4626_getDepositRateLimitKey(Ethereum.SUSDS, Ethereum.USDS));
        _assertUnlimitedRateLimit(Ethereum.SPUSDT_PAU_RATE_LIMITS, IERC4626Controller(Ethereum.SPUSDT_PAU_CONTROLLER).erc4626_getWithdrawRateLimitKey(Ethereum.SUSDS));
    }

    // After the spell the take has no limit, the transfer back is capped at 25,000,000 and the LayerZero transfers are
    // capped at 5,000,000 to Arbitrum and 25,000,000 to X Layer.
    function test_ETHEREUM_spUsdtPau_rateLimitsEnforced() external onChain(ChainIdUtils.Ethereum()) {
        _executeAllPayloadsAndBridges();

        bytes32 takeKey     = ISparkVaultController(Ethereum.SPUSDT_PAU_CONTROLLER).sparkVault_getTakeRateLimitKey(Ethereum.SPARK_VAULT_V2_SPUSDT);
        bytes32 transferKey = ITransferAssetController(Ethereum.SPUSDT_PAU_CONTROLLER).transferAsset_getTransferRateLimitKey(Ethereum.USDT, Ethereum.SPARK_VAULT_V2_SPUSDT);
        bytes32 arbitrumKey = _ethSpUsdt_layerZero_transferKey(LZ_EID_ARBITRUM);
        bytes32 xlayerKey   = _ethSpUsdt_layerZero_transferKey(LZ_EID_XLAYER);

        uint256 vaultBalance = eth_usdt.balanceOf(Ethereum.SPARK_VAULT_V2_SPUSDT);

        deal(Ethereum.USDT, Ethereum.SPARK_VAULT_V2_SPUSDT, vaultBalance + 55_000_000e6);

        assertEq(eth_usdt.balanceOf(Ethereum.SPUSDT_PAU_ALM_PROXY), 0);

        // 55,000,000 is taken in one call.
        _callAsAgent(
            Ethereum.ALM_RELAYER_MULTISIG,
            Ethereum.PLANNER_ADMINISTERED_AGENT,
            Ethereum.SPARK_ADMINISTERED_AGENT,
            Ethereum.SPUSDT_PAU_CONTROLLER,
            abi.encodeCall(ISparkVaultController.sparkVault_take, (Ethereum.SPARK_VAULT_V2_SPUSDT, 55_000_000e6)),
            0
        );

        assertEq(eth_usdt.balanceOf(Ethereum.SPARK_VAULT_V2_SPUSDT), vaultBalance);
        assertEq(eth_usdt.balanceOf(Ethereum.SPUSDT_PAU_ALM_PROXY),  55_000_000e6);

        assertEq(eth_spUSDTPAU_rateLimits.getCurrentRateLimit(takeKey), type(uint256).max);

        // 25,000,000.000001 exceeds the transfer limit.
        vm.expectRevert("RateLimits/rate-limit-exceeded");
        _callAsAgent(
            Ethereum.ALM_RELAYER_MULTISIG,
            Ethereum.PLANNER_ADMINISTERED_AGENT,
            Ethereum.SPARK_ADMINISTERED_AGENT,
            Ethereum.SPUSDT_PAU_CONTROLLER,
            abi.encodeCall(ITransferAssetController.transferAsset_transfer, (Ethereum.USDT, Ethereum.SPARK_VAULT_V2_SPUSDT, 25_000_000e6 + 1)),
            0
        );

        _callAsAgent(
            Ethereum.ALM_RELAYER_MULTISIG,
            Ethereum.PLANNER_ADMINISTERED_AGENT,
            Ethereum.SPARK_ADMINISTERED_AGENT,
            Ethereum.SPUSDT_PAU_CONTROLLER,
            abi.encodeCall(ITransferAssetController.transferAsset_transfer, (Ethereum.USDT, Ethereum.SPARK_VAULT_V2_SPUSDT, 25_000_000e6)),
            0
        );

        assertEq(eth_usdt.balanceOf(Ethereum.SPARK_VAULT_V2_SPUSDT), vaultBalance + 25_000_000e6);
        assertEq(eth_usdt.balanceOf(Ethereum.SPUSDT_PAU_ALM_PROXY),  30_000_000e6);

        assertEq(eth_spUSDTPAU_rateLimits.getCurrentRateLimit(transferKey), 0);

        // 5,000,000.000001 exceeds the LayerZero limit to Arbitrum.
        ( , ILayerZeroFacet.MessagingFee memory arbitrumFee ) = ILayerZeroController(Ethereum.SPUSDT_PAU_CONTROLLER)
            .layerZero_quoteTransfer(Ethereum.USDT_OFT, 5_000_000e6, LZ_EID_ARBITRUM);

        vm.expectRevert("RateLimits/rate-limit-exceeded");
        _callAsAgent(
            Ethereum.ALM_RELAYER_MULTISIG,
            Ethereum.PLANNER_ADMINISTERED_AGENT,
            Ethereum.SPARK_ADMINISTERED_AGENT,
            Ethereum.SPUSDT_PAU_CONTROLLER,
            abi.encodeCall(ILayerZeroController.layerZero_transfer, (Ethereum.USDT_OFT, 5_000_000e6 + 1, LZ_EID_ARBITRUM)),
            arbitrumFee.nativeFee
        );

        _callAsAgent(
            Ethereum.ALM_RELAYER_MULTISIG,
            Ethereum.PLANNER_ADMINISTERED_AGENT,
            Ethereum.SPARK_ADMINISTERED_AGENT,
            Ethereum.SPUSDT_PAU_CONTROLLER,
            abi.encodeCall(ILayerZeroController.layerZero_transfer, (Ethereum.USDT_OFT, 5_000_000e6, LZ_EID_ARBITRUM)),
            arbitrumFee.nativeFee
        );

        assertEq(eth_usdt.balanceOf(Ethereum.SPUSDT_PAU_ALM_PROXY), 25_000_000e6);

        assertEq(eth_spUSDTPAU_rateLimits.getCurrentRateLimit(arbitrumKey), 0);

        // 25,000,000.000001 exceeds the LayerZero limit to X Layer.
        ( , ILayerZeroFacet.MessagingFee memory xlayerFee ) = ILayerZeroController(Ethereum.SPUSDT_PAU_CONTROLLER)
            .layerZero_quoteTransfer(Ethereum.USDT_OFT, 25_000_000e6, LZ_EID_XLAYER);

        vm.expectRevert("RateLimits/rate-limit-exceeded");
        _callAsAgent(
            Ethereum.ALM_RELAYER_MULTISIG,
            Ethereum.PLANNER_ADMINISTERED_AGENT,
            Ethereum.SPARK_ADMINISTERED_AGENT,
            Ethereum.SPUSDT_PAU_CONTROLLER,
            abi.encodeCall(ILayerZeroController.layerZero_transfer, (Ethereum.USDT_OFT, 25_000_000e6 + 1, LZ_EID_XLAYER)),
            xlayerFee.nativeFee
        );

        _callAsAgent(
            Ethereum.ALM_RELAYER_MULTISIG,
            Ethereum.PLANNER_ADMINISTERED_AGENT,
            Ethereum.SPARK_ADMINISTERED_AGENT,
            Ethereum.SPUSDT_PAU_CONTROLLER,
            abi.encodeCall(ILayerZeroController.layerZero_transfer, (Ethereum.USDT_OFT, 25_000_000e6, LZ_EID_XLAYER)),
            xlayerFee.nativeFee
        );

        assertEq(eth_usdt.balanceOf(Ethereum.SPUSDT_PAU_ALM_PROXY), 0);

        assertEq(eth_spUSDTPAU_rateLimits.getCurrentRateLimit(xlayerKey), 0);
    }

    function test_ETHEREUM_sllPau_swapAtRaisedLimits() external onChain(ChainIdUtils.Ethereum()) {
        _executeAllPayloadsAndBridges();

        deal(Ethereum.USDS, Ethereum.ALM_PROXY,            25_000_000.000001e18);
        deal(Ethereum.USDT, Ethereum.SPUSDT_PAU_ALM_PROXY, 25_000_000.000001e6);

        uint256 sllUsdtBefore = eth_usdt.balanceOf(Ethereum.ALM_PROXY);
        uint256 pauUsdsBefore = eth_usds.balanceOf(Ethereum.SPUSDT_PAU_ALM_PROXY);

        // 25,000,000.000001 USDS (min increment is 1e6) exceeds the raised initiate limit.
        vm.expectRevert("RateLimits/rate-limit-exceeded");
        _callAsAgent(
            Ethereum.ALM_RELAYER_MULTISIG,
            Ethereum.PLANNER_ADMINISTERED_AGENT,
            Ethereum.SLL_ADMINISTERED_AGENT,
            Ethereum.SLL_PAU_CONTROLLER,
            abi.encodeCall(ISwapAssetController.swapAsset_initiateSwap, (Ethereum.SPUSDT_PAU_CONTROLLER, Ethereum.USDS, Ethereum.USDT, 25_000_000.000001e18)),
            0
        );

        // 25,000,000 USDS swaps in one call.
        _callAsAgent(
            Ethereum.ALM_RELAYER_MULTISIG,
            Ethereum.PLANNER_ADMINISTERED_AGENT,
            Ethereum.SLL_ADMINISTERED_AGENT,
            Ethereum.SLL_PAU_CONTROLLER,
            abi.encodeCall(ISwapAssetController.swapAsset_initiateSwap, (Ethereum.SPUSDT_PAU_CONTROLLER, Ethereum.USDS, Ethereum.USDT, 25_000_000e18)),
            0
        );

        assertEq(eth_usds.balanceOf(Ethereum.ALM_PROXY),            1e12);
        assertEq(eth_usdt.balanceOf(Ethereum.ALM_PROXY),            sllUsdtBefore + 25_000_000e6);
        assertEq(eth_usds.balanceOf(Ethereum.SPUSDT_PAU_ALM_PROXY), pauUsdsBefore + 25_000_000e18);
        assertEq(eth_usdt.balanceOf(Ethereum.SPUSDT_PAU_ALM_PROXY), 1);

        assertEq(eth_sllPau_rateLimits.getCurrentRateLimit(_ethSll_swapAsset_initiateKey(Ethereum.USDS, Ethereum.USDT)),       0);
        assertEq(eth_sllPau_rateLimits.getCurrentRateLimit(_ethSll_swapAsset_initiateKey(Ethereum.USDT, Ethereum.USDS)),       25_000_000e6);
        assertEq(eth_spUSDTPAU_rateLimits.getCurrentRateLimit(_ethSpUsdt_swapAsset_completeKey(Ethereum.USDT, Ethereum.USDS)), 0);
        assertEq(eth_spUSDTPAU_rateLimits.getCurrentRateLimit(_ethSpUsdt_swapAsset_completeKey(Ethereum.USDS, Ethereum.USDT)), 25_000_000e18);

        // The other direction: 25,000,000.000001 USDT exceeds the raised initiate limit.
        vm.expectRevert("RateLimits/rate-limit-exceeded");
        _callAsAgent(
            Ethereum.ALM_RELAYER_MULTISIG,
            Ethereum.PLANNER_ADMINISTERED_AGENT,
            Ethereum.SLL_ADMINISTERED_AGENT,
            Ethereum.SLL_PAU_CONTROLLER,
            abi.encodeCall(ISwapAssetController.swapAsset_initiateSwap, (Ethereum.SPUSDT_PAU_CONTROLLER, Ethereum.USDT, Ethereum.USDS, 25_000_000e6 + 1)),
            0
        );

        // 25,000,000 USDT swaps back in one call, funded by the first swap.
        _callAsAgent(
            Ethereum.ALM_RELAYER_MULTISIG,
            Ethereum.PLANNER_ADMINISTERED_AGENT,
            Ethereum.SLL_ADMINISTERED_AGENT,
            Ethereum.SLL_PAU_CONTROLLER,
            abi.encodeCall(ISwapAssetController.swapAsset_initiateSwap, (Ethereum.SPUSDT_PAU_CONTROLLER, Ethereum.USDT, Ethereum.USDS, 25_000_000e6)),
            0
        );

        assertEq(eth_usds.balanceOf(Ethereum.ALM_PROXY),            25_000_000e18 + 1e12);
        assertEq(eth_usdt.balanceOf(Ethereum.ALM_PROXY),            sllUsdtBefore);
        assertEq(eth_usds.balanceOf(Ethereum.SPUSDT_PAU_ALM_PROXY), pauUsdsBefore);
        assertEq(eth_usdt.balanceOf(Ethereum.SPUSDT_PAU_ALM_PROXY), 25_000_000e6 + 1);

        // Each swap credits the opposite direction, so the round trip restores the first direction's limits.
        assertEq(eth_sllPau_rateLimits.getCurrentRateLimit(_ethSll_swapAsset_initiateKey(Ethereum.USDS, Ethereum.USDT)),       25_000_000e18);
        assertEq(eth_sllPau_rateLimits.getCurrentRateLimit(_ethSll_swapAsset_initiateKey(Ethereum.USDT, Ethereum.USDS)),       0);
        assertEq(eth_spUSDTPAU_rateLimits.getCurrentRateLimit(_ethSpUsdt_swapAsset_completeKey(Ethereum.USDT, Ethereum.USDS)), 25_000_000e6);
        assertEq(eth_spUSDTPAU_rateLimits.getCurrentRateLimit(_ethSpUsdt_swapAsset_completeKey(Ethereum.USDS, Ethereum.USDT)), 0);

        // The limit recharges 500,000,000 a day (slope truncated to whole wei per second), so the reverse direction
        // is back within 73 minutes.
        skip(73 minutes);

        assertEq(eth_sllPau_rateLimits.getCurrentRateLimit(_ethSll_swapAsset_initiateKey(Ethereum.USDS, Ethereum.USDT)),       25_000_000e18);
        assertEq(eth_sllPau_rateLimits.getCurrentRateLimit(_ethSll_swapAsset_initiateKey(Ethereum.USDT, Ethereum.USDS)),       25_000_000e6);
        assertEq(eth_spUSDTPAU_rateLimits.getCurrentRateLimit(_ethSpUsdt_swapAsset_completeKey(Ethereum.USDT, Ethereum.USDS)), 25_000_000e6);
        assertEq(eth_spUSDTPAU_rateLimits.getCurrentRateLimit(_ethSpUsdt_swapAsset_completeKey(Ethereum.USDS, Ethereum.USDT)), 25_000_000e18);
    }

    /**********************************************************************************************/
    /*** Ethereum - Item 4: exits and withdrawal routes                                         ***/
    /**********************************************************************************************/

    function test_ETHEREUM_sll_uniswapV4WithdrawRateLimits() external onChain(ChainIdUtils.Ethereum()) {
        bytes32 pyusdUsdsKey = RateLimitHelpers.makeBytes32Key(eth_legacy_controller.LIMIT_UNISWAP_V4_WITHDRAW(), PYUSD_USDS_POOL_ID);
        bytes32 usdtUsdsKey  = RateLimitHelpers.makeBytes32Key(eth_legacy_controller.LIMIT_UNISWAP_V4_WITHDRAW(), USDT_USDS_POOL_ID);

        bytes32 pyusdUsdsDepositKey = RateLimitHelpers.makeBytes32Key(eth_legacy_controller.LIMIT_UNISWAP_V4_DEPOSIT(), PYUSD_USDS_POOL_ID);
        bytes32 usdtUsdsDepositKey  = RateLimitHelpers.makeBytes32Key(eth_legacy_controller.LIMIT_UNISWAP_V4_DEPOSIT(), USDT_USDS_POOL_ID);
        bytes32 pyusdUsdsSwapKey    = RateLimitHelpers.makeBytes32Key(eth_legacy_controller.LIMIT_UNISWAP_V4_SWAP(),    PYUSD_USDS_POOL_ID);
        bytes32 usdtUsdsSwapKey     = RateLimitHelpers.makeBytes32Key(eth_legacy_controller.LIMIT_UNISWAP_V4_SWAP(),    USDT_USDS_POOL_ID);

        assertEq(pyusdUsdsKey, 0xecf2c24977c8862ed6f1d3364e569026d387725d99e941a6920fd62d095b5fbf);
        assertEq(usdtUsdsKey,  0x661ad1d19f29b347501284d89e451ad4dab05a47206d44559b997e7f2feccc04);

        assertEq(pyusdUsdsDepositKey, 0x6bfdd5645c15990954c62067dd1996d467bad0a86baf3fa4f3407446141be964);
        assertEq(usdtUsdsDepositKey,  0xbd2caffdd0cda33082a91d1ec4046e93f88c7e6e2c75e22e7e4bd9c62fa5e449);
        assertEq(pyusdUsdsSwapKey,    0xc76459e3b1bec86d105d909562e6bd4210e6307d4c3b4102c4fa6879ab460c8b);
        assertEq(usdtUsdsSwapKey,     0xf6373a26137d3d03c9f7862bef1995dac69090a4b5f289609ead9dcb3301db35);

        _assertRateLimit(Ethereum.ALM_RATE_LIMITS, pyusdUsdsKey, 50_000_000e18, uint256(200_000_000e18) / 1 days);
        _assertRateLimit(Ethereum.ALM_RATE_LIMITS, usdtUsdsKey,  50_000_000e18, uint256(200_000_000e18) / 1 days);

        _assertRateLimit(Ethereum.ALM_RATE_LIMITS, pyusdUsdsDepositKey, 10_000_000e18, uint256(100_000_000e18) / 1 days);
        _assertRateLimit(Ethereum.ALM_RATE_LIMITS, usdtUsdsDepositKey,  5_000_000e18,  uint256(50_000_000e18)  / 1 days);
        _assertRateLimit(Ethereum.ALM_RATE_LIMITS, pyusdUsdsSwapKey,    5_000_000e18,  uint256(50_000_000e18)  / 1 days);
        _assertRateLimit(Ethereum.ALM_RATE_LIMITS, usdtUsdsSwapKey,     25_000_000e18, uint256(250_000_000e18) / 1 days);

        _executeAllPayloadsAndBridges();

        _assertUnlimitedRateLimit(Ethereum.ALM_RATE_LIMITS, pyusdUsdsKey);
        _assertUnlimitedRateLimit(Ethereum.ALM_RATE_LIMITS, usdtUsdsKey);

        // The deposit and swap limits are unchanged.
        _assertRateLimit(Ethereum.ALM_RATE_LIMITS, pyusdUsdsDepositKey, 10_000_000e18, uint256(100_000_000e18) / 1 days);
        _assertRateLimit(Ethereum.ALM_RATE_LIMITS, usdtUsdsDepositKey,  5_000_000e18,  uint256(50_000_000e18)  / 1 days);
        _assertRateLimit(Ethereum.ALM_RATE_LIMITS, pyusdUsdsSwapKey,    5_000_000e18,  uint256(50_000_000e18)  / 1 days);
        _assertRateLimit(Ethereum.ALM_RATE_LIMITS, usdtUsdsSwapKey,     25_000_000e18, uint256(250_000_000e18) / 1 days);
    }

    function test_ETHEREUM_sll_cctpArbitrumRateLimit() external onChain(ChainIdUtils.Ethereum()) {
        bytes32 domainKey = RateLimitHelpers.makeUint32Key(eth_legacy_controller.LIMIT_USDC_TO_DOMAIN(), CCTPForwarder.DOMAIN_ID_CIRCLE_ARBITRUM_ONE);

        assertEq(domainKey, 0xce1b561125a2d78da9de6e99ab4bc688685451b15981baea0fea981b2aa2ee3f);

        _assertRateLimit(Ethereum.ALM_RATE_LIMITS, domainKey, 50_000_000e6, uint256(25_000_000e6) / 1 days);

        _assertUnlimitedRateLimit(Ethereum.ALM_RATE_LIMITS, eth_legacy_controller.LIMIT_USDC_TO_CCTP());

        assertEq(eth_legacy_controller.mintRecipients(CCTPForwarder.DOMAIN_ID_CIRCLE_ARBITRUM_ONE), _toBytes32(Arbitrum.ALM_PROXY));

        _executeAllPayloadsAndBridges();

        _assertRateLimit(Ethereum.ALM_RATE_LIMITS, domainKey, 50_000_000e6, uint256(50_000_000e6) / 1 days);

        _assertUnlimitedRateLimit(Ethereum.ALM_RATE_LIMITS, eth_legacy_controller.LIMIT_USDC_TO_CCTP());

        assertEq(eth_legacy_controller.mintRecipients(CCTPForwarder.DOMAIN_ID_CIRCLE_ARBITRUM_ONE), _toBytes32(Arbitrum.ALM_PROXY));
    }

    function test_ETHEREUM_spUsdcPau_cctpXLayerRateLimit() external onChain(ChainIdUtils.Ethereum()) {
        bytes32 domainKey = eth_spUSDCPAU_controller.cctp_getToDomainRateLimitKey(CCTP_DOMAIN_ID_XLAYER);

        assertEq(domainKey, 0xc1aa7439efd4b479c0845ec30146acf8282c97f6d88575fc8f7b72edfecfb0b4);
        assertEq(domainKey, eth_spUSDCPAU_controller.cctp_getToDomainRateLimitKey(CCTP_DOMAIN_ID_XLAYER));

        _assertRateLimit(address(eth_spUSDCPAU_rateLimits), domainKey, 10_000_000e6, uint256(250_000_000e6) / 1 days);

        _assertUnlimitedRateLimit(address(eth_spUSDCPAU_rateLimits), eth_spUSDCPAU_controller.cctp_toCCTPRateLimitKey());

        ( bytes32 recipient, uint32 minFeeCapRate, uint32 maxFeeCapRate ) = eth_spUSDCPAU_controller.cctp_getDomainParameters(CCTP_DOMAIN_ID_XLAYER);

        assertEq(recipient,     _toBytes32(XLayer.SPUSDC_PAU_ALM_PROXY));
        assertEq(minFeeCapRate, 0);
        assertEq(maxFeeCapRate, 0);

        _executeAllPayloadsAndBridges();

        _assertRateLimit(address(eth_spUSDCPAU_rateLimits), domainKey, 50_000_000e6, uint256(500_000_000e6) / 1 days);

        _assertUnlimitedRateLimit(address(eth_spUSDCPAU_rateLimits), eth_spUSDCPAU_controller.cctp_toCCTPRateLimitKey());

        ( recipient, minFeeCapRate, maxFeeCapRate ) = eth_spUSDCPAU_controller.cctp_getDomainParameters(CCTP_DOMAIN_ID_XLAYER);

        assertEq(recipient,     _toBytes32(XLayer.SPUSDC_PAU_ALM_PROXY));
        assertEq(minFeeCapRate, 0);
        assertEq(maxFeeCapRate, 0);
    }

    function test_ETHEREUM_spUsdcPau_cctpXLayerRateLimitEnforced() external onChain(ChainIdUtils.Ethereum()) {
        Bridge storage bridge = chainData[ChainIdUtils.XLayer()].bridges[2];

        _executeAllPayloadsAndBridges();

        deal(Ethereum.USDC, eth_spUSDCPAU_almProxy, 50_000_000e6 + 1, true);

        // After Item 1 the Spark Vaults Administered Agent is the allocator on the spUSDC PAU.
        vm.expectRevert("RateLimits/rate-limit-exceeded");
        _callAsAgent(
            Ethereum.ALM_RELAYER_MULTISIG,
            Ethereum.PLANNER_ADMINISTERED_AGENT,
            Ethereum.SPARK_ADMINISTERED_AGENT,
            address(eth_spUSDCPAU_controller),
            abi.encodeCall(ICCTPController.cctp_transfer, (50_000_000e6 + 1, CCTP_DOMAIN_ID_XLAYER, 0)),
            0
        );

        uint256 usdcSupply = eth_usdc.totalSupply();

        _callAsAgent(
            Ethereum.ALM_RELAYER_MULTISIG,
            Ethereum.PLANNER_ADMINISTERED_AGENT,
            Ethereum.SPARK_ADMINISTERED_AGENT,
            address(eth_spUSDCPAU_controller),
            abi.encodeCall(ICCTPController.cctp_transfer, (50_000_000e6, CCTP_DOMAIN_ID_XLAYER, 0)),
            0
        );

        assertEq(eth_usdc.balanceOf(eth_spUSDCPAU_almProxy), 1);
        assertEq(eth_usdc.totalSupply(),                     usdcSupply - 50_000_000e6);

        assertEq(eth_spUSDCPAU_rateLimits.getCurrentRateLimit(eth_spUSDCPAU_controller.cctp_getToDomainRateLimitKey(CCTP_DOMAIN_ID_XLAYER)), 0);

        // The controller splits the transfer into five burns of the 10,000,000 USDC limit per message.
        assertEq(ITokenMinterLike(ITokenMessengerLike(Ethereum.CCTP_TOKEN_MESSENGER).localMinter()).burnLimitsPerMessage(Ethereum.USDC), 10_000_000e6);

        VmSafe.Log[] memory messages = RecordedLogs.ingestAndFilterLogs(bridge, true, keccak256("MessageSent(bytes)"), bridge.sourceCrossChainMessenger);

        assertEq(messages.length, 5);

        chainData[ChainIdUtils.XLayer()].domain.selectFork();

        IERC20 xlayerUsdc = IERC20(XLayer.USDC);

        uint256 xlayerBalanceBefore = xlayerUsdc.balanceOf(XLayer.SPUSDC_PAU_ALM_PROXY);

        // The X Layer USDC minter allowance covers two of the five messages. The other three cannot mint until Circle
        // tops the allowance up off-chain; they stay unreceived, so nothing is lost.
        address xlayerTokenMinter = ITokenMessengerLike(xlayer_spUSDCPAU_controller.cctp_cctp()).localMinter();

        assertEq(IFiatTokenLike(XLayer.USDC).minterAllowance(xlayerTokenMinter), 28_925_933.511554e6);

        for (uint256 i = 0; i < 5; ++i) {
            if (i >= 2) vm.expectRevert("FiatToken: mint amount exceeds minterAllowance");
            _receiveCctpMessage(bridge, messages[i]);
        }

        assertEq(xlayerUsdc.balanceOf(XLayer.SPUSDC_PAU_ALM_PROXY),              xlayerBalanceBefore + 20_000_000e6);
        assertEq(IFiatTokenLike(XLayer.USDC).minterAllowance(xlayerTokenMinter), 8_925_933.511554e6);

        // Once the allowance is raised the three outstanding messages land.
        vm.prank(IFiatTokenLike(XLayer.USDC).masterMinter());
        IFiatTokenLike(XLayer.USDC).configureMinter(xlayerTokenMinter, 30_000_000e6);

        for (uint256 i = 2; i < 5; ++i) {
            _receiveCctpMessage(bridge, messages[i]);
        }

        assertEq(xlayerUsdc.balanceOf(XLayer.SPUSDC_PAU_ALM_PROXY),              xlayerBalanceBefore + 50_000_000e6);
        assertEq(IFiatTokenLike(XLayer.USDC).minterAllowance(xlayerTokenMinter), 0);
    }

    /**********************************************************************************************/
    /*** Ethereum - Item 6: Sentora x Spark PYUSD vault                                         ***/
    /**********************************************************************************************/

    function test_ETHEREUM_sll_onboardSentoraPyusdVault() external onChain(ChainIdUtils.Ethereum()) {
        assertEq(eth_legacy_controller.maxExchangeRates(SENTORA_PYUSD_VAULT), 0);

        _testERC4626Onboarding({
            vault                 : SENTORA_PYUSD_VAULT,
            expectedDepositAmount : 1_000_000e6,
            depositMax            : 10_000_000e6,
            depositSlope          : uint256(100_000_000e6) / 1 days,
            maxSlippage           : 0
        });

        // setMaxExchangeRate(vault, 1e18, 3e6): three PYUSD per share.
        assertEq(eth_legacy_controller.maxExchangeRates(SENTORA_PYUSD_VAULT), 3e24);
    }

    function test_ETHEREUM_sentoraPyusdVaultConfig() external onChain(ChainIdUtils.Ethereum()) {
        IMorphoVaultV2Like       vault = IMorphoVaultV2Like(SENTORA_PYUSD_VAULT);
        IMorphoVaultV2ConfigLike caps  = IMorphoVaultV2ConfigLike(SENTORA_PYUSD_VAULT);

        assertEq(IMorphoVaultV2FactoryLike(Ethereum.MORPHO_VAULT_V2_FACTORY).isVaultV2(address(vault)), true);

        assertEq(vault.name(),     "Sentora x Spark PYUSD");
        assertEq(vault.symbol(),   "sxsPYUSD");
        assertEq(vault.decimals(), 18);
        assertEq(vault.asset(),    Ethereum.PYUSD);
        assertEq(vault.owner(),    Ethereum.SPARK_PROXY);

        // Curator is the 2-of-2 Safe of Sentora and Soter Labs, as on the RLUSD vault.
        assertEq(vault.curator(), SENTORA_SPARK_CURATOR);

        assertEq(ISafeLike(SENTORA_SPARK_CURATOR).getThreshold(),              2);
        assertEq(ISafeLike(SENTORA_SPARK_CURATOR).getOwners().length,          2);
        assertEq(ISafeLike(SENTORA_SPARK_CURATOR).isOwner(SENTORA_SAFE),       true);
        assertEq(ISafeLike(SENTORA_SPARK_CURATOR).isOwner(SOTER_SAFE_SIGNER),  true);

        assertEq(vault.isSentinel(Ethereum.SOTER_MORPHO_SENTINEL_MULTISIG),   true);
        assertEq(vault.isSentinel(Ethereum.SOTER_MORPHO_SENTINEL_MULTISIG_2), true);
        assertEq(vault.isSentinel(SENTORA_SAFE),                              true);
        assertEq(vault.isSentinel(SPARK_SENTINEL),                            true);
        assertEq(vault.isSentinel(VAULT_DEPLOYER),                            false);

        assertEq(vault.isAllocator(SENTORA_SAFE),                  true);
        assertEq(vault.isAllocator(SENTORA_ALLOCATOR),             true);
        assertEq(vault.isAllocator(Ethereum.ALM_PROXY),            false);
        assertEq(vault.isAllocator(Ethereum.ALM_RELAYER_MULTISIG), false);
        assertEq(vault.isAllocator(Ethereum.SPARK_PROXY),          false);
        assertEq(vault.isAllocator(SENTORA_SPARK_CURATOR),         false);
        assertEq(vault.isAllocator(VAULT_DEPLOYER),                false);

        // setAdapterRegistry and the three critical gate setters are permanently abdicated;
        // setSendAssetsGate is not abdicated but sits behind the 7-day timelock.
        assertEq(vault.abdicated(IMorphoVaultV2Like.setAdapterRegistry.selector),      true);
        assertEq(vault.abdicated(IMorphoVaultV2Like.setReceiveSharesGate.selector),    true);
        assertEq(vault.abdicated(IMorphoVaultV2Like.setSendSharesGate.selector),       true);
        assertEq(vault.abdicated(IMorphoVaultV2Like.setReceiveAssetsGate.selector),    true);
        assertEq(vault.abdicated(IMorphoVaultV2ConfigLike.setSendAssetsGate.selector), false);

        // No gates are set.
        assertEq(caps.receiveSharesGate(), address(0));
        assertEq(caps.sendSharesGate(),    address(0));
        assertEq(caps.receiveAssetsGate(), address(0));
        assertEq(caps.sendAssetsGate(),    address(0));

        // Per-selector timelocks
        assertEq(vault.timelock(IMorphoVaultV2Like.increaseAbsoluteCap.selector),              7 days);
        assertEq(vault.timelock(IMorphoVaultV2Like.increaseRelativeCap.selector),              7 days);
        assertEq(vault.timelock(IMorphoVaultV2Like.abdicate.selector),                         7 days);
        assertEq(vault.timelock(IMorphoVaultV2Like.addAdapter.selector),                       7 days);
        assertEq(vault.timelock(IMorphoVaultV2Like.removeAdapter.selector),                    7 days);
        assertEq(vault.timelock(IMorphoVaultV2Like.increaseTimelock.selector),                 7 days);
        assertEq(vault.timelock(IMorphoVaultV2ConfigLike.setSendAssetsGate.selector),          7 days);
        assertEq(vault.timelock(IMorphoVaultV2ConfigLike.setPerformanceFee.selector),          3 days);
        assertEq(vault.timelock(IMorphoVaultV2ConfigLike.setManagementFee.selector),           3 days);
        assertEq(vault.timelock(IMorphoVaultV2ConfigLike.setPerformanceFeeRecipient.selector), 3 days);
        assertEq(vault.timelock(IMorphoVaultV2ConfigLike.setManagementFeeRecipient.selector),  3 days);
        assertEq(vault.timelock(IMorphoVaultV2Like.setIsAllocator.selector),                   0);
        assertEq(vault.timelock(IMorphoVaultV2Like.setForceDeallocatePenalty.selector),        0);

        assertEq(vault.adapterRegistry(), Ethereum.MORPHO_VAULT_V2_ADAPTER_REGISTRY);

        assertEq(vault.adaptersLength(), 1);
        assertEq(vault.adapters(0),      SENTORA_PYUSD_VAULT_ADAPTER);

        assertEq(vault.isAdapter(SENTORA_PYUSD_VAULT_ADAPTER), true);

        // No liquidity adapter, so deposits stay idle until an allocator allocates them.
        assertEq(vault.liquidityAdapter(),     address(0));
        assertEq(vault.liquidityData().length, 0);

        assertEq(IMorphoMarketV1AdapterV2FactoryLike(Ethereum.MORPHO_MARKET_V1_ADAPTER_V2_FACTORY).isMorphoMarketV1AdapterV2(SENTORA_PYUSD_VAULT_ADAPTER), true);

        // Force-deallocate penalty of 0.01%.
        assertEq(caps.forceDeallocatePenalty(SENTORA_PYUSD_VAULT_ADAPTER), 0.0001e18);

        // Fees and rate cap.
        assertEq(vault.performanceFee(),          0.1e18);
        assertEq(vault.performanceFeeRecipient(), SENTORA_FEE_RECIPIENT);
        assertEq(vault.managementFee(),           0);
        assertEq(vault.managementFeeRecipient(),  SENTORA_FEE_RECIPIENT);

        assertEq(vault.maxRate(), 2e18 / uint256(365 days));  // 200% APR cap
        assertEq(vault.maxRate(), 63_419_583_967);

        MarketParams memory wethMarket  = _pyusdMarket(Ethereum.WETH,  WETH_PYUSD_ORACLE,  0.86e18);
        MarketParams memory wbtcMarket  = _pyusdMarket(Ethereum.WBTC,  WBTC_PYUSD_ORACLE,  0.86e18);
        MarketParams memory cbbtcMarket = _pyusdMarket(Ethereum.CBBTC, CBBTC_PYUSD_ORACLE, 0.86e18);
        MarketParams memory weethMarket = _pyusdMarket(Ethereum.WEETH, WEETH_PYUSD_ORACLE, 0.77e18);

        // The three markets created by the deployment are seeded: 1 PYUSD supplied for 0xdEaD, 0.9 PYUSD borrowed. No
        // oracle has a PYUSD feed, so PYUSD is priced at a fixed 1:1 with USD.
        _assertPyusdMarket(WETH_PYUSD_MARKET_ID,  wethMarket,  CHAINLINK_ETH_USD_FEED,  address(0),                 address(0),             1e12);
        _assertPyusdMarket(WBTC_PYUSD_MARKET_ID,  wbtcMarket,  CHAINLINK_WBTC_BTC_FEED, CHAINLINK_BTC_USD_FEED,     address(0),             1e12);
        _assertPyusdMarket(WEETH_PYUSD_MARKET_ID, weethMarket, WEETH_ETH_RATE_FEED,     CHAINLINK_ETH_USD_SVR_FEED, DUMMY_12_DECIMALS_FEED, 1e12);

        // The cbBTC market existed before the deployment, so it is not seeded by it.
        _assertMorphoMarket(MORPHO_CHAINLINK_ORACLE_FACTORY, CBBTC_PYUSD_MARKET_ID, cbbtcMarket, address(0), 1, CHAINLINK_BTC_USD_FEED, address(0), address(0));

        MarketParams memory params = IMorpho(Ethereum.MORPHO).idToMarketParams(Id.wrap(CBBTC_PYUSD_MARKET_ID));

        assertEq(params.loanToken,       cbbtcMarket.loanToken);
        assertEq(params.collateralToken, cbbtcMarket.collateralToken);
        assertEq(params.oracle,          cbbtcMarket.oracle);
        assertEq(params.irm,             cbbtcMarket.irm);
        assertEq(params.lltv,            cbbtcMarket.lltv);

        assertGe(IMorpho(Ethereum.MORPHO).position(Id.wrap(CBBTC_PYUSD_MARKET_ID), address(0xdead)).supplyShares, 1e12);
        assertGe(IMorpho(Ethereum.MORPHO).market(Id.wrap(CBBTC_PYUSD_MARKET_ID)).totalSupplyAssets,               1e6);
        assertGe(IMorpho(Ethereum.MORPHO).market(Id.wrap(CBBTC_PYUSD_MARKET_ID)).totalBorrowAssets,               0.9e6);

        bytes32 adapterId = keccak256(abi.encode("this", SENTORA_PYUSD_VAULT_ADAPTER));

        assertEq(caps.absoluteCap(adapterId), type(uint128).max);
        assertEq(caps.relativeCap(adapterId), 1e18);

        _assertMorphoVaultV2Caps(caps, SENTORA_PYUSD_VAULT_ADAPTER, wethMarket,  50_000_000e6);
        _assertMorphoVaultV2Caps(caps, SENTORA_PYUSD_VAULT_ADAPTER, wbtcMarket,  50_000_000e6);
        _assertMorphoVaultV2Caps(caps, SENTORA_PYUSD_VAULT_ADAPTER, cbbtcMarket, 50_000_000e6);
        _assertMorphoVaultV2Caps(caps, SENTORA_PYUSD_VAULT_ADAPTER, weethMarket, 5_000_000e6);

        // Dead-deposit seed of 1 PYUSD.
        assertEq(IERC20(address(vault)).balanceOf(address(0xdead)), 1e18);

        assertGe(vault.totalAssets(), 1e6);
    }

    function test_ETHEREUM_sentoraPyusdVaultAdapterConfig() external onChain(ChainIdUtils.Ethereum()) {
        IMorphoMarketV1AdapterLike adapter = IMorphoMarketV1AdapterLike(SENTORA_PYUSD_VAULT_ADAPTER);

        assertEq(adapter.factory(),          Ethereum.MORPHO_MARKET_V1_ADAPTER_V2_FACTORY);
        assertEq(adapter.parentVault(),      SENTORA_PYUSD_VAULT);
        assertEq(adapter.morpho(),           Ethereum.MORPHO);
        assertEq(adapter.asset(),            Ethereum.PYUSD);
        assertEq(adapter.adaptiveCurveIrm(), Ethereum.MORPHO_DEFAULT_IRM);

        assertEq(adapter.skimRecipient(), address(0));

        assertEq(adapter.marketIdsLength(), 0);

        assertEq(adapter.abdicated(IMorphoMarketV1AdapterLike.abdicate.selector),         false);
        assertEq(adapter.abdicated(IMorphoMarketV1AdapterLike.burnShares.selector),       false);
        assertEq(adapter.abdicated(IMorphoMarketV1AdapterLike.increaseTimelock.selector), false);
        assertEq(adapter.abdicated(IMorphoMarketV1AdapterLike.setSkimRecipient.selector), false);

        assertEq(adapter.timelock(IMorphoMarketV1AdapterLike.abdicate.selector),         7 days);
        assertEq(adapter.timelock(IMorphoMarketV1AdapterLike.increaseTimelock.selector), 7 days);
        assertEq(adapter.timelock(IMorphoMarketV1AdapterLike.burnShares.selector),       3 days);
        assertEq(adapter.timelock(IMorphoMarketV1AdapterLike.setSkimRecipient.selector), 3 days);
    }

    function test_ETHEREUM_sentoraPyusdVault_allocateAndDeallocate() external onChain(ChainIdUtils.Ethereum()) {
        IERC20             pyusd   = IERC20(Ethereum.PYUSD);
        IMorphoVaultV2Like vault   = IMorphoVaultV2Like(SENTORA_PYUSD_VAULT);
        address            adapter = SENTORA_PYUSD_VAULT_ADAPTER;

        MarketParams memory wethMarket  = _pyusdMarket(Ethereum.WETH,  WETH_PYUSD_ORACLE,  0.86e18);
        MarketParams memory wbtcMarket  = _pyusdMarket(Ethereum.WBTC,  WBTC_PYUSD_ORACLE,  0.86e18);
        MarketParams memory cbbtcMarket = _pyusdMarket(Ethereum.CBBTC, CBBTC_PYUSD_ORACLE, 0.86e18);
        MarketParams memory weethMarket = _pyusdMarket(Ethereum.WEETH, WEETH_PYUSD_ORACLE, 0.77e18);

        _executeAllPayloadsAndBridges();

        deal(Ethereum.PYUSD, Ethereum.ALM_PROXY, 10_000_000e6);

        vm.prank(Ethereum.ALM_RELAYER_MULTISIG);
        eth_legacy_controller.depositERC4626(SENTORA_PYUSD_VAULT, 10_000_000e6, 0);

        // No liquidity adapter: the deposit and the dead deposit sit idle in the vault.
        assertEq(pyusd.balanceOf(address(vault)),                                       10_000_001e6);
        assertEq(IMorphoMarketV1AdapterLike(adapter).marketIdsLength(),                 0);
        assertEq(_adapterSupplyShares(Ethereum.MORPHO, adapter, WETH_PYUSD_MARKET_ID),  0);
        assertEq(_adapterSupplyShares(Ethereum.MORPHO, adapter, WBTC_PYUSD_MARKET_ID),  0);
        assertEq(_adapterSupplyShares(Ethereum.MORPHO, adapter, CBBTC_PYUSD_MARKET_ID), 0);
        assertEq(_adapterSupplyShares(Ethereum.MORPHO, adapter, WEETH_PYUSD_MARKET_ID), 0);

        // The ALM Proxy holds the shares and Spark's sentinel can only deallocate: neither can allocate.
        vm.expectRevert(abi.encodeWithSignature("Unauthorized()"));
        vm.prank(Ethereum.ALM_PROXY);
        vault.allocate(adapter, abi.encode(wethMarket), 1e6);

        vm.expectRevert(abi.encodeWithSignature("Unauthorized()"));
        vm.prank(SPARK_SENTINEL);
        vault.allocate(adapter, abi.encode(wethMarket), 1e6);

        // Sentora allocates the SLL deposit across the four markets.
        vm.prank(SENTORA_ALLOCATOR);
        vault.allocate(adapter, abi.encode(wethMarket), 3_000_000e6);

        vm.prank(SENTORA_ALLOCATOR);
        vault.allocate(adapter, abi.encode(wbtcMarket), 3_000_000e6);

        vm.prank(SENTORA_SAFE);
        vault.allocate(adapter, abi.encode(cbbtcMarket), 3_000_000e6);

        vm.prank(SENTORA_SAFE);
        vault.allocate(adapter, abi.encode(weethMarket), 1_000_000e6);

        assertEq(pyusd.balanceOf(address(vault)),                       1e6);
        assertEq(IMorphoMarketV1AdapterLike(adapter).marketIdsLength(), 4);

        assertGt(_adapterSupplyShares(Ethereum.MORPHO, adapter, WETH_PYUSD_MARKET_ID),  0);
        assertGt(_adapterSupplyShares(Ethereum.MORPHO, adapter, WBTC_PYUSD_MARKET_ID),  0);
        assertGt(_adapterSupplyShares(Ethereum.MORPHO, adapter, CBBTC_PYUSD_MARKET_ID), 0);
        assertGt(_adapterSupplyShares(Ethereum.MORPHO, adapter, WEETH_PYUSD_MARKET_ID), 0);

        assertApproxEqAbs(vault.totalAssets(), 10_000_001e6, 4);

        // The idle balance no longer covers the SLL position, and without a liquidity adapter the vault does not
        // pull from the markets on withdrawal.
        vm.expectRevert(abi.encodeWithSignature("TransferReverted()"));
        vm.prank(Ethereum.ALM_RELAYER_MULTISIG);
        eth_legacy_controller.withdrawERC4626(SENTORA_PYUSD_VAULT, 10_000_000e6, type(uint256).max);

        // Spark's sentinel pulls the funds back without Sentora. Morpho rounds the shares burned up, so one unit stays
        // behind in each market.
        vm.prank(SPARK_SENTINEL);
        vault.deallocate(adapter, abi.encode(wethMarket), 3_000_000e6 - 1);

        vm.prank(SPARK_SENTINEL);
        vault.deallocate(adapter, abi.encode(wbtcMarket), 3_000_000e6 - 1);

        vm.prank(SPARK_SENTINEL);
        vault.deallocate(adapter, abi.encode(cbbtcMarket), 3_000_000e6 - 1);

        vm.prank(SPARK_SENTINEL);
        vault.deallocate(adapter, abi.encode(weethMarket), 1_000_000e6 - 1);

        assertEq(pyusd.balanceOf(address(vault)), 10_000_001e6 - 4);

        vm.prank(Ethereum.ALM_RELAYER_MULTISIG);
        eth_legacy_controller.withdrawERC4626(SENTORA_PYUSD_VAULT, 10_000_000e6 - 4, type(uint256).max);

        assertEq(pyusd.balanceOf(Ethereum.ALM_PROXY), 10_000_000e6 - 4);
        assertEq(pyusd.balanceOf(address(vault)),     1e6);

        assertApproxEqAbs(vault.convertToAssets(vault.balanceOf(Ethereum.ALM_PROXY)), 4, 4);
    }

    function test_ETHEREUM_sentoraPyusdVaultRoleEvents() external onChain(ChainIdUtils.Ethereum()) {
        VmSafe.EthGetLogs[] memory allocatorLogs = _getEvents(block.chainid, SENTORA_PYUSD_VAULT, IMorphoVaultV2Like.SetIsAllocator.selector);

        assertEq(allocatorLogs.length, 4);

        _assertRoleEvent(allocatorLogs[0], SENTORA_SAFE,      true);
        _assertRoleEvent(allocatorLogs[1], SENTORA_ALLOCATOR, true);
        _assertRoleEvent(allocatorLogs[2], VAULT_DEPLOYER,    true);
        _assertRoleEvent(allocatorLogs[3], VAULT_DEPLOYER,    false);

        VmSafe.EthGetLogs[] memory sentinelLogs = _getEvents(block.chainid, SENTORA_PYUSD_VAULT, IMorphoVaultV2Like.SetIsSentinel.selector);

        assertEq(sentinelLogs.length, 4);

        _assertRoleEvent(sentinelLogs[0], Ethereum.SOTER_MORPHO_SENTINEL_MULTISIG,   true);
        _assertRoleEvent(sentinelLogs[1], Ethereum.SOTER_MORPHO_SENTINEL_MULTISIG_2, true);
        _assertRoleEvent(sentinelLogs[2], SENTORA_SAFE,                              true);
        _assertRoleEvent(sentinelLogs[3], SPARK_SENTINEL,                            true);
    }

    /**********************************************************************************************/
    /*** Arbitrum                                                                               ***/
    /**********************************************************************************************/

    function test_ARBITRUM_spUsdtPau_rateLimits() external onChain(ChainIdUtils.ArbitrumOne()) {
        bytes32 takeKey      = ISparkVaultController(Arbitrum.SPUSDT_PAU_CONTROLLER).sparkVault_getTakeRateLimitKey(Arbitrum.SPARK_VAULT_V2_SPUSDT);
        bytes32 transferKey  = ITransferAssetController(Arbitrum.SPUSDT_PAU_CONTROLLER).transferAsset_getTransferRateLimitKey(Arbitrum.USDT0, Arbitrum.SPARK_VAULT_V2_SPUSDT);
        bytes32 layerZeroKey = ILayerZeroController(Arbitrum.SPUSDT_PAU_CONTROLLER).layerZero_getTransferRateLimitKey(
            Arbitrum.USDT_OFT,
            _toBytes32(Ethereum.USDT_OFT),
            LZ_EID_ETHEREUM,
            Arbitrum.USDT0
        );

        assertEq(takeKey,      0x848f12eb0a19b9a33294615f6ba284a2f74a1d98d218fec1ce52f19e106c9ac2);
        assertEq(transferKey,  0xa55538975929472a1a221101825aabfc029a2d978dc641996bb2804531e2b200);
        assertEq(layerZeroKey, 0xdb48540e73f39416116d98cb5a757eb84bd98f718175a0cbfacff5f594ca1466);

        assertEq(IOFTLike(Arbitrum.USDT_OFT).peers(LZ_EID_ETHEREUM), _toBytes32(Ethereum.USDT_OFT));

        _assertRateLimit(Arbitrum.SPUSDT_PAU_RATE_LIMITS, takeKey,      10_000_000e6, uint256(200_000_000e6) / 1 days);
        _assertRateLimit(Arbitrum.SPUSDT_PAU_RATE_LIMITS, transferKey,  10_000_000e6, uint256(200_000_000e6) / 1 days);
        _assertRateLimit(Arbitrum.SPUSDT_PAU_RATE_LIMITS, layerZeroKey, 5_000_000e6,  uint256(25_000_000e6)  / 1 days);

        _executeAllPayloadsAndBridges();

        _assertUnlimitedRateLimit(Arbitrum.SPUSDT_PAU_RATE_LIMITS, takeKey);
        _assertRateLimit(Arbitrum.SPUSDT_PAU_RATE_LIMITS, transferKey,  25_000_000e6, uint256(300_000_000e6) / 1 days);
        _assertRateLimit(Arbitrum.SPUSDT_PAU_RATE_LIMITS, layerZeroKey, 5_000_000e6,  uint256(50_000_000e6)  / 1 days);

        // The take has no limit, the transfer back is capped at the new maximum and the LayerZero transfer to
        // Ethereum is capped at 5,000,000.
        IERC20 usdt0 = IERC20(Arbitrum.USDT0);

        deal(Arbitrum.USDT0, Arbitrum.SPARK_VAULT_V2_SPUSDT, 30_000_000e6);

        _callAsAgent(
            Arbitrum.ALM_RELAYER_MULTISIG,
            Arbitrum.PLANNER_ADMINISTERED_AGENT,
            Arbitrum.SPARK_ADMINISTERED_AGENT,
            Arbitrum.SPUSDT_PAU_CONTROLLER,
            abi.encodeCall(ISparkVaultController.sparkVault_take, (Arbitrum.SPARK_VAULT_V2_SPUSDT, 30_000_000e6)),
            0
        );

        assertEq(usdt0.balanceOf(Arbitrum.SPARK_VAULT_V2_SPUSDT), 0);
        assertEq(usdt0.balanceOf(Arbitrum.SPUSDT_PAU_ALM_PROXY),  30_000_000e6);

        assertEq(arb_spUSDTPAU_rateLimits.getCurrentRateLimit(takeKey), type(uint256).max);

        vm.expectRevert("RateLimits/rate-limit-exceeded");
        _callAsAgent(
            Arbitrum.ALM_RELAYER_MULTISIG,
            Arbitrum.PLANNER_ADMINISTERED_AGENT,
            Arbitrum.SPARK_ADMINISTERED_AGENT,
            Arbitrum.SPUSDT_PAU_CONTROLLER,
            abi.encodeCall(ITransferAssetController.transferAsset_transfer, (Arbitrum.USDT0, Arbitrum.SPARK_VAULT_V2_SPUSDT, 25_000_000e6 + 1)),
            0
        );

        _callAsAgent(
            Arbitrum.ALM_RELAYER_MULTISIG,
            Arbitrum.PLANNER_ADMINISTERED_AGENT,
            Arbitrum.SPARK_ADMINISTERED_AGENT,
            Arbitrum.SPUSDT_PAU_CONTROLLER,
            abi.encodeCall(ITransferAssetController.transferAsset_transfer, (Arbitrum.USDT0, Arbitrum.SPARK_VAULT_V2_SPUSDT, 25_000_000e6)),
            0
        );

        assertEq(usdt0.balanceOf(Arbitrum.SPARK_VAULT_V2_SPUSDT), 25_000_000e6);
        assertEq(usdt0.balanceOf(Arbitrum.SPUSDT_PAU_ALM_PROXY),  5_000_000e6);

        assertEq(arb_spUSDTPAU_rateLimits.getCurrentRateLimit(transferKey), 0);

        ( , ILayerZeroFacet.MessagingFee memory fee ) = ILayerZeroController(Arbitrum.SPUSDT_PAU_CONTROLLER)
            .layerZero_quoteTransfer(Arbitrum.USDT_OFT, 5_000_000e6, LZ_EID_ETHEREUM);

        vm.expectRevert("RateLimits/rate-limit-exceeded");
        _callAsAgent(
            Arbitrum.ALM_RELAYER_MULTISIG,
            Arbitrum.PLANNER_ADMINISTERED_AGENT,
            Arbitrum.SPARK_ADMINISTERED_AGENT,
            Arbitrum.SPUSDT_PAU_CONTROLLER,
            abi.encodeCall(ILayerZeroController.layerZero_transfer, (Arbitrum.USDT_OFT, 5_000_000e6 + 1, LZ_EID_ETHEREUM)),
            fee.nativeFee
        );

        _callAsAgent(
            Arbitrum.ALM_RELAYER_MULTISIG,
            Arbitrum.PLANNER_ADMINISTERED_AGENT,
            Arbitrum.SPARK_ADMINISTERED_AGENT,
            Arbitrum.SPUSDT_PAU_CONTROLLER,
            abi.encodeCall(ILayerZeroController.layerZero_transfer, (Arbitrum.USDT_OFT, 5_000_000e6, LZ_EID_ETHEREUM)),
            fee.nativeFee
        );

        assertEq(usdt0.balanceOf(Arbitrum.SPUSDT_PAU_ALM_PROXY), 0);

        assertEq(arb_spUSDTPAU_rateLimits.getCurrentRateLimit(layerZeroKey), 0);
    }

    function test_ARBITRUM_sll_psm3UsdcWithdrawRateLimit() external onChain(ChainIdUtils.ArbitrumOne()) {
        bytes32 withdrawKey = RateLimitHelpers.makeAddressKey(arb_legacy_controller.LIMIT_PSM_WITHDRAW(), Arbitrum.USDC);
        bytes32 depositKey  = RateLimitHelpers.makeAddressKey(arb_legacy_controller.LIMIT_PSM_DEPOSIT(),  Arbitrum.USDC);

        assertEq(withdrawKey, 0x1d70482e4e7cf039dc1221fffbcacbfafdb29d13131db1824ca5e2ba6507c2c1);

        _assertRateLimit(Arbitrum.ALM_RATE_LIMITS, withdrawKey, 50_000_000e6, uint256(50_000_000e6) / 1 days);
        _assertRateLimit(Arbitrum.ALM_RATE_LIMITS, depositKey,  50_000_000e6, uint256(50_000_000e6) / 1 days);

        _executeAllPayloadsAndBridges();

        _assertUnlimitedRateLimit(Arbitrum.ALM_RATE_LIMITS, withdrawKey);

        // The deposit limit is unchanged.
        _assertRateLimit(Arbitrum.ALM_RATE_LIMITS, depositKey, 50_000_000e6, uint256(50_000_000e6) / 1 days);
    }

    function test_ARBITRUM_sll_pauCctpV2_rateLimit() external onChain(ChainIdUtils.ArbitrumOne()) {
        bytes32 domainKey    = arb_sllPau_controller.cctp_getToDomainRateLimitKey(CCTPForwarder.DOMAIN_ID_CIRCLE_ETHEREUM);
        bytes32 aggregateKey = arb_sllPau_controller.cctp_toCCTPRateLimitKey();

        assertEq(domainKey, 0x90b598dae614822d554ec4f627bb5feab505106473a7911f34b36c0b3b9695c7);

        _assertRateLimit(Arbitrum.PAU_RATELIMITS, domainKey, 5_000_000e6, uint256(50_000_000e6) / 1 days);

        _assertUnlimitedRateLimit(Arbitrum.PAU_RATELIMITS, aggregateKey);

        ( bytes32 recipient, uint32 minFeeCapRate, uint32 maxFeeCapRate ) = arb_sllPau_controller.cctp_getDomainParameters(CCTPForwarder.DOMAIN_ID_CIRCLE_ETHEREUM);

        assertEq(recipient,     _toBytes32(Ethereum.ALM_PROXY));
        assertEq(minFeeCapRate, 0);
        assertEq(maxFeeCapRate, 0);

        // The legacy CCTP V1 key stays as it is; Circle paused CCTP V1 on 2026-12-01.
        bytes32 legacyKey = RateLimitHelpers.makeUint32Key(arb_legacy_controller.LIMIT_USDC_TO_DOMAIN(), CCTPForwarder.DOMAIN_ID_CIRCLE_ETHEREUM);

        _assertRateLimit(Arbitrum.ALM_RATE_LIMITS, legacyKey, 50_000_000e6, uint256(25_000_000e6) / 1 days);

        _executeAllPayloadsAndBridges();

        _assertRateLimit(Arbitrum.PAU_RATELIMITS, domainKey, 50_000_000e6, uint256(500_000_000e6) / 1 days);

        _assertUnlimitedRateLimit(Arbitrum.PAU_RATELIMITS, aggregateKey);

        ( recipient, minFeeCapRate, maxFeeCapRate ) = arb_sllPau_controller.cctp_getDomainParameters(CCTPForwarder.DOMAIN_ID_CIRCLE_ETHEREUM);

        assertEq(recipient,     _toBytes32(Ethereum.ALM_PROXY));
        assertEq(minFeeCapRate, 0);
        assertEq(maxFeeCapRate, 0);

        _assertRateLimit(Arbitrum.ALM_RATE_LIMITS, legacyKey, 50_000_000e6, uint256(25_000_000e6) / 1 days);
    }

    function test_ARBITRUM_sll_pauCctpV2_rateLimitEnforced() external onChain(ChainIdUtils.ArbitrumOne()) {
        _executeAllPayloadsAndBridges();

        deal(Arbitrum.USDC, Arbitrum.ALM_PROXY, 50_000_000e6 + 1, true);

        // The December 3, 2026 spell made the Spark Planner Administered Agent the only actor on the PAU Administered
        // Agent, so the allocator reaches the controller through it.
        vm.expectRevert("RateLimits/rate-limit-exceeded");
        _callAsAgent(
            Arbitrum.ALM_RELAYER_MULTISIG,
            Arbitrum.PLANNER_ADMINISTERED_AGENT,
            Arbitrum.PAU_ADMINISTERED_AGENT,
            address(arb_sllPau_controller),
            abi.encodeCall(ICCTPController.cctp_transfer, (50_000_000e6 + 1, CCTPForwarder.DOMAIN_ID_CIRCLE_ETHEREUM, 0)),
            0
        );

        // The full maximum reaches the Ethereum Spark Liquidity Layer ALM Proxy.
        _bridgeUSDCToMainnet_pau(50_000_000e6, ChainIdUtils.ArbitrumOne(), address(arb_sllPau_controller));
    }

    // Circle paused CCTP V1 on 2026-12-01 by setting its per-message burn limit to zero. The legacy controller splits a
    // transfer into burn-limit-sized chunks, so any amount becomes a zero-sized burn that the V1 TokenMessenger
    // rejects. The spell leaves the legacy route as it is.
    function test_ARBITRUM_sll_cctpV1_transferPaused() external onChain(ChainIdUtils.ArbitrumOne()) {
        address tokenMinter = ITokenMessengerLike(Arbitrum.CCTP_TOKEN_MESSENGER_V1).localMinter();

        assertEq(ITokenMinterLike(tokenMinter).burnLimitsPerMessage(Arbitrum.USDC), 0);

        deal(Arbitrum.USDC, Arbitrum.ALM_PROXY, 1e6, true);

        vm.expectRevert("Amount must be nonzero");
        vm.prank(Arbitrum.ALM_RELAYER_MULTISIG);
        arb_legacy_controller.transferUSDCToCCTP(1e6, CCTPForwarder.DOMAIN_ID_CIRCLE_ETHEREUM);

        _executeAllPayloadsAndBridges();

        vm.expectRevert("Amount must be nonzero");
        vm.prank(Arbitrum.ALM_RELAYER_MULTISIG);
        arb_legacy_controller.transferUSDCToCCTP(1e6, CCTPForwarder.DOMAIN_ID_CIRCLE_ETHEREUM);

        assertEq(IERC20(Arbitrum.USDC).balanceOf(Arbitrum.ALM_PROXY), 1e6);
    }

    /**********************************************************************************************/
    /*** X Layer                                                                                ***/
    /**********************************************************************************************/

    function test_XLAYER_sll_onboardUsdt0Vault() external onChain(ChainIdUtils.XLayer()) {
        IERC20   usdt0 = IERC20(XLayer.USDT0);
        IERC4626 vault = IERC4626(SPARK_BLUE_CHIP_USDT0_VAULT);

        bytes32 depositKey  = RateLimitHelpers.makeAddressKey(xlayer_legacy_controller.LIMIT_4626_DEPOSIT(),  SPARK_BLUE_CHIP_USDT0_VAULT);
        bytes32 withdrawKey = RateLimitHelpers.makeAddressKey(xlayer_legacy_controller.LIMIT_4626_WITHDRAW(), SPARK_BLUE_CHIP_USDT0_VAULT);

        assertEq(depositKey,  0xb81408acfc6c12e3e71e520ce9b3e8f0426346f49c82defcc24c8410afc8d9f1);
        assertEq(withdrawKey, 0x7bf7f68a8ac2f54dfce5f927ccb37fb51fa0d5be0004ce2fbb33e9246f59ff32);

        _assertRateLimit(XLayer.SPUSDT_ALM_RATE_LIMITS, depositKey,  0, 0);
        _assertRateLimit(XLayer.SPUSDT_ALM_RATE_LIMITS, withdrawKey, 0, 0);

        assertEq(xlayer_legacy_controller.maxExchangeRates(SPARK_BLUE_CHIP_USDT0_VAULT), 0);

        deal(XLayer.USDT0, XLayer.SPUSDT_ALM_PROXY, 10_000_000e6 + 1);

        vm.expectRevert("RateLimits/zero-maxAmount");
        vm.prank(XLayer.ALM_RELAYER_MULTISIG);
        xlayer_legacy_controller.depositERC4626(SPARK_BLUE_CHIP_USDT0_VAULT, 1e6, 0);

        _executeAllPayloadsAndBridges();

        _assertRateLimit(XLayer.SPUSDT_ALM_RATE_LIMITS, depositKey, 10_000_000e6, uint256(100_000_000e6) / 1 days);
        _assertUnlimitedRateLimit(XLayer.SPUSDT_ALM_RATE_LIMITS, withdrawKey);

        // setMaxExchangeRate(vault, 1e18, 3e6): three USDT0 per share.
        assertEq(xlayer_legacy_controller.maxExchangeRates(SPARK_BLUE_CHIP_USDT0_VAULT), 3e24);

        uint256 vaultAssetsBefore = vault.totalAssets();

        assertEq(vaultAssetsBefore, 1e6);

        assertEq(vault.balanceOf(XLayer.SPUSDT_ALM_PROXY), 0);

        // The deposit limit is enforced.
        vm.expectRevert("RateLimits/rate-limit-exceeded");
        vm.prank(XLayer.ALM_RELAYER_MULTISIG);
        xlayer_legacy_controller.depositERC4626(SPARK_BLUE_CHIP_USDT0_VAULT, 10_000_000e6 + 1, 0);

        vm.prank(XLayer.ALM_RELAYER_MULTISIG);
        uint256 shares = xlayer_legacy_controller.depositERC4626(SPARK_BLUE_CHIP_USDT0_VAULT, 10_000_000e6, 0);

        assertEq(vault.balanceOf(XLayer.SPUSDT_ALM_PROXY), shares);

        assertApproxEqAbs(vault.convertToAssets(shares), 10_000_000e6, 1);

        assertEq(usdt0.balanceOf(XLayer.SPUSDT_ALM_PROXY), 1);
        assertEq(vault.totalAssets(),               vaultAssetsBefore + 10_000_000e6);

        assertEq(xlayer_legacy_rateLimits.getCurrentRateLimit(depositKey),  0);
        assertEq(xlayer_legacy_rateLimits.getCurrentRateLimit(withdrawKey), type(uint256).max);

        skip(1 hours);

        assertApproxEqAbs(xlayer_legacy_rateLimits.getCurrentRateLimit(depositKey), uint256(100_000_000e6) / 24, 10_000);

        // The position can be withdrawn without a limit, and the deposit limit is restored.
        vm.prank(XLayer.ALM_RELAYER_MULTISIG);
        xlayer_legacy_controller.withdrawERC4626(SPARK_BLUE_CHIP_USDT0_VAULT, 10_000_000e6, type(uint256).max);

        assertEq(usdt0.balanceOf(XLayer.SPUSDT_ALM_PROXY), 10_000_000e6 + 1);
        assertEq(vault.totalAssets(),               vaultAssetsBefore);

        assertEq(vault.balanceOf(XLayer.SPUSDT_ALM_PROXY), 0);

        assertEq(xlayer_legacy_rateLimits.getCurrentRateLimit(depositKey),  10_000_000e6);
        assertEq(xlayer_legacy_rateLimits.getCurrentRateLimit(withdrawKey), type(uint256).max);
    }

    function test_XLAYER_usdt0VaultConfig() external onChain(ChainIdUtils.XLayer()) {
        IMorphoVaultV2Like       vault = IMorphoVaultV2Like(SPARK_BLUE_CHIP_USDT0_VAULT);
        IMorphoVaultV2ConfigLike caps  = IMorphoVaultV2ConfigLike(SPARK_BLUE_CHIP_USDT0_VAULT);

        assertEq(IMorphoVaultV2FactoryLike(XLayer.MORPHO_VAULT_V2_FACTORY).isVaultV2(address(vault)), true);

        assertEq(vault.name(),     "Spark Blue Chip USDT0 Vault");
        assertEq(vault.symbol(),   "sparkUSDT0bc");
        assertEq(vault.decimals(), 18);
        assertEq(vault.asset(),    XLayer.USDT0);
        assertEq(vault.owner(),    XLayer.SPARK_EXECUTOR);

        assertEq(vault.curator(), XLayer.MORPHO_CURATOR_MULTISIG);

        assertEq(ISafeLike(XLayer.MORPHO_CURATOR_MULTISIG).getThreshold(),                           2);
        assertEq(ISafeLike(XLayer.MORPHO_CURATOR_MULTISIG).getOwners().length,                       2);
        assertEq(ISafeLike(XLayer.MORPHO_CURATOR_MULTISIG).isOwner(XLayer.MORPHO_SENTINEL_MULTISIG), true);
        assertEq(ISafeLike(XLayer.MORPHO_CURATOR_MULTISIG).isOwner(SOTER_SAFE_SIGNER),               true);

        assertEq(vault.isSentinel(XLayer.SOTER_MORPHO_SENTINEL_MULTISIG), true);
        assertEq(vault.isSentinel(XLayer.MORPHO_SENTINEL_MULTISIG),       true);
        assertEq(vault.isSentinel(VAULT_DEPLOYER),                        false);

        assertEq(vault.isAllocator(XLayer.ALM_RELAYER_MULTISIG),       true);
        assertEq(vault.isAllocator(XLayer.SPUSDT_ALM_PROXY_FREEZABLE), true);
        assertEq(vault.isAllocator(XLayer.SPARK_ADMINISTERED_AGENT),   true);
        assertEq(vault.isAllocator(XLayer.SPUSDT_ALM_PROXY),           false);
        assertEq(vault.isAllocator(XLayer.SPARK_EXECUTOR),             false);
        assertEq(vault.isAllocator(XLayer.MORPHO_CURATOR_MULTISIG),    false);
        assertEq(vault.isAllocator(VAULT_DEPLOYER),                    false);

        assertEq(vault.abdicated(IMorphoVaultV2Like.setAdapterRegistry.selector),      true);
        assertEq(vault.abdicated(IMorphoVaultV2Like.setReceiveSharesGate.selector),    true);
        assertEq(vault.abdicated(IMorphoVaultV2Like.setSendSharesGate.selector),       true);
        assertEq(vault.abdicated(IMorphoVaultV2Like.setReceiveAssetsGate.selector),    true);
        assertEq(vault.abdicated(IMorphoVaultV2ConfigLike.setSendAssetsGate.selector), false);

        assertEq(caps.receiveSharesGate(), address(0));
        assertEq(caps.sendSharesGate(),    address(0));
        assertEq(caps.receiveAssetsGate(), address(0));
        assertEq(caps.sendAssetsGate(),    address(0));

        assertEq(vault.timelock(IMorphoVaultV2Like.increaseAbsoluteCap.selector),              7 days);
        assertEq(vault.timelock(IMorphoVaultV2Like.increaseRelativeCap.selector),              7 days);
        assertEq(vault.timelock(IMorphoVaultV2Like.abdicate.selector),                         7 days);
        assertEq(vault.timelock(IMorphoVaultV2Like.addAdapter.selector),                       7 days);
        assertEq(vault.timelock(IMorphoVaultV2Like.removeAdapter.selector),                    7 days);
        assertEq(vault.timelock(IMorphoVaultV2Like.increaseTimelock.selector),                 7 days);
        assertEq(vault.timelock(IMorphoVaultV2ConfigLike.setSendAssetsGate.selector),          7 days);
        assertEq(vault.timelock(IMorphoVaultV2ConfigLike.setPerformanceFee.selector),          3 days);
        assertEq(vault.timelock(IMorphoVaultV2ConfigLike.setManagementFee.selector),           3 days);
        assertEq(vault.timelock(IMorphoVaultV2ConfigLike.setPerformanceFeeRecipient.selector), 3 days);
        assertEq(vault.timelock(IMorphoVaultV2ConfigLike.setManagementFeeRecipient.selector),  3 days);
        assertEq(vault.timelock(IMorphoVaultV2Like.setIsAllocator.selector),                   0);
        assertEq(vault.timelock(IMorphoVaultV2Like.setForceDeallocatePenalty.selector),        0);

        assertEq(vault.adapterRegistry(), XLayer.MORPHO_VAULT_V2_ADAPTER_REGISTRY);

        assertEq(vault.adaptersLength(), 1);
        assertEq(vault.adapters(0),      SPARK_BLUE_CHIP_USDT0_VAULT_ADAPTER);

        assertEq(vault.isAdapter(SPARK_BLUE_CHIP_USDT0_VAULT_ADAPTER), true);

        assertEq(vault.liquidityAdapter(),     address(0));
        assertEq(vault.liquidityData().length, 0);

        assertEq(IMorphoMarketV1AdapterV2FactoryLike(XLayer.MORPHO_MARKET_V1_ADAPTER_V2_FACTORY).isMorphoMarketV1AdapterV2(SPARK_BLUE_CHIP_USDT0_VAULT_ADAPTER), true);

        assertEq(caps.forceDeallocatePenalty(SPARK_BLUE_CHIP_USDT0_VAULT_ADAPTER), 0);

        assertEq(vault.performanceFee(),          0.1e18);
        assertEq(vault.performanceFeeRecipient(), XLayer.SPUSDT_ALM_PROXY);
        assertEq(vault.managementFee(),           0);
        assertEq(vault.managementFeeRecipient(),  XLayer.SPUSDT_ALM_PROXY);

        assertEq(vault.maxRate(), 2e18 / uint256(365 days));  // 200% APR cap
        assertEq(vault.maxRate(), 63_419_583_967);

        MarketParams memory spUsdtMarket = _usdt0Market(XLayer.SPARK_VAULT_V2_SPUSDT, XLayer.MORPHO_SPUSDT_USDT0_ORACLE, 0.965e18);
        MarketParams memory spUsdcMarket = _usdt0Market(XLayer.SPARK_VAULT_V2_SPUSDC, XLayer.MORPHO_SPUSDC_USDC_ORACLE,  0.965e18);
        MarketParams memory xbtcMarket   = _usdt0Market(XLayer.XBTC,                  XLayer.MORPHO_XBTC_USDC_ORACLE,    0.86e18);

        // All three markets are seeded: 1 USDT0 supplied for 0xdEaD, 0.9 USDT0 borrowed (90% utilization). A third
        // party supplied 100 USDT0 to the spUSDC and spUSDT markets on December 9, 2026 (X Layer blocks 78,060,779 and
        // 78,060,806), on top of the seed. spUSDT and spUSDC are priced at the vault's convertToAssets, with USDC taken
        // as equal to USDT0; xBTC at Chainlink BTC/USD, with xBTC taken as BTC and USDT0 as USD.
        _assertUsdt0Market(SPUSDT_USDT0_MARKET_ID, spUsdtMarket, XLayer.SPARK_VAULT_V2_SPUSDT, 1e18, address(0),                    100.922759783927e12);
        _assertUsdt0Market(SPUSDC_USDT0_MARKET_ID, spUsdcMarket, XLayer.SPARK_VAULT_V2_SPUSDC, 1e8,  address(0),                    100.922759783927e12);
        _assertUsdt0Market(XBTC_USDT0_MARKET_ID,   xbtcMarket,   address(0),                   1,    XLAYER_CHAINLINK_BTC_USD_FEED, 1e12);

        bytes32 adapterId = keccak256(abi.encode("this", SPARK_BLUE_CHIP_USDT0_VAULT_ADAPTER));

        assertEq(caps.absoluteCap(adapterId), type(uint128).max);
        assertEq(caps.relativeCap(adapterId), 1e18);

        _assertMorphoVaultV2Caps(caps, SPARK_BLUE_CHIP_USDT0_VAULT_ADAPTER, spUsdtMarket, 100_000_000e6);
        _assertMorphoVaultV2Caps(caps, SPARK_BLUE_CHIP_USDT0_VAULT_ADAPTER, spUsdcMarket, 10_000_000e6);
        _assertMorphoVaultV2Caps(caps, SPARK_BLUE_CHIP_USDT0_VAULT_ADAPTER, xbtcMarket,   10_000_000e6);

        // Dead-deposit seed of 1 USDT0.
        assertEq(IERC20(address(vault)).balanceOf(address(0xdead)), 1e18);

        assertGe(vault.totalAssets(), 1e6);
    }

    function test_XLAYER_usdt0VaultAdapterConfig() external onChain(ChainIdUtils.XLayer()) {
        IMorphoMarketV1AdapterLike adapter = IMorphoMarketV1AdapterLike(SPARK_BLUE_CHIP_USDT0_VAULT_ADAPTER);

        assertEq(adapter.factory(),          XLayer.MORPHO_MARKET_V1_ADAPTER_V2_FACTORY);
        assertEq(adapter.parentVault(),      SPARK_BLUE_CHIP_USDT0_VAULT);
        assertEq(adapter.morpho(),           XLayer.MORPHO);
        assertEq(adapter.asset(),            XLayer.USDT0);
        assertEq(adapter.adaptiveCurveIrm(), XLayer.MORPHO_DEFAULT_IRM);

        assertEq(adapter.skimRecipient(), address(0));

        assertEq(adapter.marketIdsLength(), 0);

        assertEq(adapter.abdicated(IMorphoMarketV1AdapterLike.abdicate.selector),         false);
        assertEq(adapter.abdicated(IMorphoMarketV1AdapterLike.burnShares.selector),       false);
        assertEq(adapter.abdicated(IMorphoMarketV1AdapterLike.increaseTimelock.selector), false);
        assertEq(adapter.abdicated(IMorphoMarketV1AdapterLike.setSkimRecipient.selector), false);

        assertEq(adapter.timelock(IMorphoMarketV1AdapterLike.abdicate.selector),         7 days);
        assertEq(adapter.timelock(IMorphoMarketV1AdapterLike.increaseTimelock.selector), 7 days);
        assertEq(adapter.timelock(IMorphoMarketV1AdapterLike.burnShares.selector),       3 days);
        assertEq(adapter.timelock(IMorphoMarketV1AdapterLike.setSkimRecipient.selector), 3 days);
    }

    function test_XLAYER_usdt0VaultRoleEvents() external onChain(ChainIdUtils.XLayer()) {
        VmSafe.EthGetLogs[] memory allocatorLogs = _getUsdt0VaultDeploymentLogs(IMorphoVaultV2Like.SetIsAllocator.selector);

        assertEq(allocatorLogs.length, 5);

        _assertRoleEvent(allocatorLogs[0], XLayer.ALM_RELAYER_MULTISIG,       true);
        _assertRoleEvent(allocatorLogs[1], XLayer.SPUSDT_ALM_PROXY_FREEZABLE, true);
        _assertRoleEvent(allocatorLogs[2], XLayer.SPARK_ADMINISTERED_AGENT,   true);
        _assertRoleEvent(allocatorLogs[3], VAULT_DEPLOYER,                    true);
        _assertRoleEvent(allocatorLogs[4], VAULT_DEPLOYER,                    false);

        VmSafe.EthGetLogs[] memory sentinelLogs = _getUsdt0VaultDeploymentLogs(IMorphoVaultV2Like.SetIsSentinel.selector);

        assertEq(sentinelLogs.length, 2);

        _assertRoleEvent(sentinelLogs[0], XLayer.SOTER_MORPHO_SENTINEL_MULTISIG, true);
        _assertRoleEvent(sentinelLogs[1], XLayer.MORPHO_SENTINEL_MULTISIG,       true);

        VmSafe.EthGetLogs[] memory transferLogs = _getUsdt0VaultDeploymentLogs(IMorphoVaultV2Like.Transfer.selector);

        assertEq(transferLogs.length, 1);

        assertEq(address(uint160(uint256(transferLogs[0].topics[1]))), address(0));
        assertEq(address(uint160(uint256(transferLogs[0].topics[2]))), address(0xdead));

        assertEq(abi.decode(transferLogs[0].data, (uint256)), 1e18);
    }

    function test_XLAYER_usdt0Vault_allocateAndDeallocate() external onChain(ChainIdUtils.XLayer()) {
        IERC20             usdt0   = IERC20(XLayer.USDT0);
        IMorphoVaultV2Like vault   = IMorphoVaultV2Like(SPARK_BLUE_CHIP_USDT0_VAULT);
        address            adapter = SPARK_BLUE_CHIP_USDT0_VAULT_ADAPTER;

        MarketParams memory spUsdtMarket = _usdt0Market(XLayer.SPARK_VAULT_V2_SPUSDT, XLayer.MORPHO_SPUSDT_USDT0_ORACLE, 0.965e18);
        MarketParams memory spUsdcMarket = _usdt0Market(XLayer.SPARK_VAULT_V2_SPUSDC, XLayer.MORPHO_SPUSDC_USDC_ORACLE,  0.965e18);
        MarketParams memory xbtcMarket   = _usdt0Market(XLayer.XBTC,                  XLayer.MORPHO_XBTC_USDC_ORACLE,    0.86e18);

        _executeAllPayloadsAndBridges();

        deal(XLayer.USDT0, XLayer.SPUSDT_ALM_PROXY, 10_000_000e6);

        vm.prank(XLayer.ALM_RELAYER_MULTISIG);
        xlayer_legacy_controller.depositERC4626(SPARK_BLUE_CHIP_USDT0_VAULT, 10_000_000e6, 0);

        // No liquidity adapter: the deposit and the dead deposit sit idle in the vault.
        assertEq(usdt0.balanceOf(address(vault)),                             10_000_001e6);
        assertEq(IMorphoMarketV1AdapterLike(adapter).marketIdsLength(),       0);
        assertEq(_adapterSupplyShares(SPUSDT_USDT0_MARKET_ID),                0);
        assertEq(_adapterSupplyShares(SPUSDC_USDT0_MARKET_ID),                0);
        assertEq(_adapterSupplyShares(XBTC_USDT0_MARKET_ID),                  0);

        // The ALM Proxy holds the shares but is not an allocator.
        vm.expectRevert(abi.encodeWithSignature("Unauthorized()"));
        vm.prank(XLayer.SPUSDT_ALM_PROXY);
        vault.allocate(adapter, abi.encode(spUsdtMarket), 1e6);

        // 1. The relayer multisig allocates directly.
        vm.prank(XLayer.ALM_RELAYER_MULTISIG);
        vault.allocate(adapter, abi.encode(spUsdtMarket), 4_000_000e6);

        // 2. The relayer multisig allocates through the ALM Proxy Freezable.
        vm.prank(XLayer.ALM_RELAYER_MULTISIG);
        IALMProxyFreezableLike(XLayer.SPUSDT_ALM_PROXY_FREEZABLE).doCall(
            address(vault),
            abi.encodeCall(vault.allocate, (adapter, abi.encode(spUsdcMarket), 3_000_000e6))
        );

        // 3. The relayer multisig allocates through the Administered Agent.
        vm.prank(XLayer.ALM_RELAYER_MULTISIG);
        IAdministeredAgentLike(XLayer.SPARK_ADMINISTERED_AGENT).call(
            address(vault),
            abi.encodeCall(vault.allocate, (adapter, abi.encode(xbtcMarket), 3_000_000e6))
        );

        assertEq(usdt0.balanceOf(address(vault)),                       1e6);
        assertEq(IMorphoMarketV1AdapterLike(adapter).marketIdsLength(), 3);

        assertGt(_adapterSupplyShares(SPUSDT_USDT0_MARKET_ID), 0);
        assertGt(_adapterSupplyShares(SPUSDC_USDT0_MARKET_ID), 0);
        assertGt(_adapterSupplyShares(XBTC_USDT0_MARKET_ID),   0);

        assertApproxEqAbs(vault.totalAssets(), 10_000_001e6, 3);

        // The idle balance no longer covers the SLL position, and without a liquidity adapter the vault does not
        // pull from the markets on withdrawal.
        vm.expectRevert(abi.encodeWithSignature("TransferReverted()"));
        vm.prank(XLayer.ALM_RELAYER_MULTISIG);
        xlayer_legacy_controller.withdrawERC4626(SPARK_BLUE_CHIP_USDT0_VAULT, 10_000_000e6, type(uint256).max);

        // Each allocator deallocates through the same path. Morpho rounds the shares burned up, so one unit stays behind
        // in each market.
        vm.prank(XLayer.ALM_RELAYER_MULTISIG);
        vault.deallocate(adapter, abi.encode(spUsdtMarket), 4_000_000e6 - 1);

        vm.prank(XLayer.ALM_RELAYER_MULTISIG);
        IALMProxyFreezableLike(XLayer.SPUSDT_ALM_PROXY_FREEZABLE).doCall(
            address(vault),
            abi.encodeCall(vault.deallocate, (adapter, abi.encode(spUsdcMarket), 3_000_000e6 - 1))
        );

        vm.prank(XLayer.ALM_RELAYER_MULTISIG);
        IAdministeredAgentLike(XLayer.SPARK_ADMINISTERED_AGENT).call(
            address(vault),
            abi.encodeCall(vault.deallocate, (adapter, abi.encode(xbtcMarket), 3_000_000e6 - 1))
        );

        assertEq(usdt0.balanceOf(address(vault)), 10_000_001e6 - 3);

        vm.prank(XLayer.ALM_RELAYER_MULTISIG);
        xlayer_legacy_controller.withdrawERC4626(SPARK_BLUE_CHIP_USDT0_VAULT, 10_000_000e6 - 3, type(uint256).max);

        assertEq(usdt0.balanceOf(XLayer.SPUSDT_ALM_PROXY), 10_000_000e6 - 3);
        assertEq(usdt0.balanceOf(address(vault)),   1e6);

        assertApproxEqAbs(vault.convertToAssets(vault.balanceOf(XLayer.SPUSDT_ALM_PROXY)), 3, 3);
    }

    function test_XLAYER_spUsdcPau_cctpEthereumRateLimit() external onChain(ChainIdUtils.XLayer()) {
        bytes32 domainKey    = xlayer_spUSDCPAU_controller.cctp_getToDomainRateLimitKey(CCTPForwarder.DOMAIN_ID_CIRCLE_ETHEREUM);
        bytes32 aggregateKey = xlayer_spUSDCPAU_controller.cctp_toCCTPRateLimitKey();

        assertEq(domainKey, 0x90b598dae614822d554ec4f627bb5feab505106473a7911f34b36c0b3b9695c7);

        _assertRateLimit(XLayer.SPUSDC_PAU_RATE_LIMITS, domainKey, 10_000_000e6, uint256(250_000_000e6) / 1 days);

        _assertUnlimitedRateLimit(XLayer.SPUSDC_PAU_RATE_LIMITS, aggregateKey);

        ( bytes32 recipient, uint32 minFeeCapRate, uint32 maxFeeCapRate ) = xlayer_spUSDCPAU_controller.cctp_getDomainParameters(CCTPForwarder.DOMAIN_ID_CIRCLE_ETHEREUM);

        assertEq(recipient,     _toBytes32(Ethereum.SPUSDC_PAU_ALM_PROXY));
        assertEq(minFeeCapRate, 0);
        assertEq(maxFeeCapRate, 0);

        _executeAllPayloadsAndBridges();

        _assertRateLimit(XLayer.SPUSDC_PAU_RATE_LIMITS, domainKey, 50_000_000e6, uint256(500_000_000e6) / 1 days);

        _assertUnlimitedRateLimit(XLayer.SPUSDC_PAU_RATE_LIMITS, aggregateKey);

        ( recipient, minFeeCapRate, maxFeeCapRate ) = xlayer_spUSDCPAU_controller.cctp_getDomainParameters(CCTPForwarder.DOMAIN_ID_CIRCLE_ETHEREUM);

        assertEq(recipient,     _toBytes32(Ethereum.SPUSDC_PAU_ALM_PROXY));
        assertEq(minFeeCapRate, 0);
        assertEq(maxFeeCapRate, 0);
    }

    function test_XLAYER_spUsdcPau_cctpEthereumRateLimitEnforced() external onChain(ChainIdUtils.XLayer()) {
        Bridge storage bridge = chainData[ChainIdUtils.XLayer()].bridges[2];

        IERC20 xlayerUsdc = IERC20(XLayer.USDC);

        _executeAllPayloadsAndBridges();

        deal(XLayer.USDC, XLayer.SPUSDC_PAU_ALM_PROXY, 50_000_000e6 + 1, true);

        vm.expectRevert("RateLimits/rate-limit-exceeded");
        vm.prank(XLayer.ALM_RELAYER_MULTISIG);
        IAdministeredAgentLike(XLayer.SPARK_ADMINISTERED_AGENT).call(
            address(xlayer_spUSDCPAU_controller),
            abi.encodeCall(ICCTPController.cctp_transfer, (50_000_000e6 + 1, CCTPForwarder.DOMAIN_ID_CIRCLE_ETHEREUM, 0))
        );

        uint256 xlayerUsdcSupply = xlayerUsdc.totalSupply();

        vm.prank(XLayer.ALM_RELAYER_MULTISIG);
        IAdministeredAgentLike(XLayer.SPARK_ADMINISTERED_AGENT).call(
            address(xlayer_spUSDCPAU_controller),
            abi.encodeCall(ICCTPController.cctp_transfer, (50_000_000e6, CCTPForwarder.DOMAIN_ID_CIRCLE_ETHEREUM, 0))
        );

        assertEq(xlayerUsdc.balanceOf(XLayer.SPUSDC_PAU_ALM_PROXY), 1);
        assertEq(xlayerUsdc.totalSupply(),                          xlayerUsdcSupply - 50_000_000e6);

        assertEq(xlayer_spUSDCPAU_rateLimits.getCurrentRateLimit(xlayer_spUSDCPAU_controller.cctp_getToDomainRateLimitKey(CCTPForwarder.DOMAIN_ID_CIRCLE_ETHEREUM)), 0);

        // The full maximum reaches the Ethereum spUSDC PAU ALM Proxy.
        chainData[ChainIdUtils.Ethereum()].domain.selectFork();

        uint256 mainnetBalanceBefore = eth_usdc.balanceOf(Ethereum.SPUSDC_PAU_ALM_PROXY);

        CCTPV2BridgeTesting.relayMessagesToSource(bridge, true);

        assertEq(eth_usdc.balanceOf(Ethereum.SPUSDC_PAU_ALM_PROXY), mainnetBalanceBefore + 50_000_000e6);
    }

    /**********************************************************************************************/
    /*** Base                                                                                   ***/
    /**********************************************************************************************/

    function test_BASE_sll_psm3UsdcWithdrawRateLimit() external onChain(ChainIdUtils.Base()) {
        bytes32 withdrawKey = RateLimitHelpers.makeAddressKey(base_legacy_controller.LIMIT_PSM_WITHDRAW(), Base.USDC);
        bytes32 depositKey  = RateLimitHelpers.makeAddressKey(base_legacy_controller.LIMIT_PSM_DEPOSIT(),  Base.USDC);

        assertEq(withdrawKey, 0xd336378c7caedaba594a58a4334f5a69bcb463787d8251e65aad0dd844bd3621);

        _assertRateLimit(Base.ALM_RATE_LIMITS, withdrawKey, 50_000_000e6, uint256(50_000_000e6) / 1 days);

        IRateLimits.RateLimitData memory depositData = base_legacy_rateLimits.getRateLimitData(depositKey);

        _executeAllPayloadsAndBridges();

        _assertUnlimitedRateLimit(Base.ALM_RATE_LIMITS, withdrawKey);

        // The deposit limit is unchanged.
        _assertRateLimit(Base.ALM_RATE_LIMITS, depositKey, depositData.maxAmount, depositData.slope);
    }

    function test_BASE_sll_pauCctpV2_rateLimit() external onChain(ChainIdUtils.Base()) {
        bytes32 domainKey    = base_sllPau_controller.cctp_getToDomainRateLimitKey(CCTPForwarder.DOMAIN_ID_CIRCLE_ETHEREUM);
        bytes32 aggregateKey = base_sllPau_controller.cctp_toCCTPRateLimitKey();

        assertEq(domainKey, 0x90b598dae614822d554ec4f627bb5feab505106473a7911f34b36c0b3b9695c7);

        _assertRateLimit(Base.PAU_RATE_LIMITS, domainKey, 25_000_000e6, uint256(100_000_000e6) / 1 days);  // Set by the December 3, 2026 spell

        _assertUnlimitedRateLimit(Base.PAU_RATE_LIMITS, aggregateKey);

        ( bytes32 recipient, uint32 minFeeCapRate, uint32 maxFeeCapRate ) = base_sllPau_controller.cctp_getDomainParameters(CCTPForwarder.DOMAIN_ID_CIRCLE_ETHEREUM);

        assertEq(recipient,     _toBytes32(Ethereum.ALM_PROXY));
        assertEq(minFeeCapRate, 0);
        assertEq(maxFeeCapRate, 0);

        _executeAllPayloadsAndBridges();

        _assertRateLimit(Base.PAU_RATE_LIMITS, domainKey, 50_000_000e6, uint256(500_000_000e6) / 1 days);

        _assertUnlimitedRateLimit(Base.PAU_RATE_LIMITS, aggregateKey);

        ( recipient, minFeeCapRate, maxFeeCapRate ) = base_sllPau_controller.cctp_getDomainParameters(CCTPForwarder.DOMAIN_ID_CIRCLE_ETHEREUM);

        assertEq(recipient,     _toBytes32(Ethereum.ALM_PROXY));
        assertEq(minFeeCapRate, 0);
        assertEq(maxFeeCapRate, 0);
    }

    function test_BASE_sll_pauCctpV2_rateLimitEnforced() external onChain(ChainIdUtils.Base()) {
        _executeAllPayloadsAndBridges();

        deal(Base.USDC, Base.ALM_PROXY, 50_000_000e6 + 1, true);

        vm.expectRevert("RateLimits/rate-limit-exceeded");
        vm.prank(Base.ALM_RELAYER_MULTISIG);
        IAdministeredAgentLike(Base.PAU_ADMINISTERED_AGENT).call(
            address(base_sllPau_controller),
            abi.encodeCall(ICCTPController.cctp_transfer, (50_000_000e6 + 1, CCTPForwarder.DOMAIN_ID_CIRCLE_ETHEREUM, 0))
        );

        // The full maximum reaches the Ethereum Spark Liquidity Layer ALM Proxy.
        _bridgeUSDCToMainnet_pau(50_000_000e6, ChainIdUtils.Base(), address(base_sllPau_controller));
    }

    function test_BASE_sll_cctpV1_transferPaused() external onChain(ChainIdUtils.Base()) {
        address tokenMinter = ITokenMessengerLike(Base.CCTP_TOKEN_MESSENGER_V1).localMinter();

        assertEq(ITokenMinterLike(tokenMinter).burnLimitsPerMessage(Base.USDC), 0);

        bytes32 domainKey = RateLimitHelpers.makeUint32Key(base_legacy_controller.LIMIT_USDC_TO_DOMAIN(), CCTPForwarder.DOMAIN_ID_CIRCLE_ETHEREUM);

        _assertRateLimit(Base.ALM_RATE_LIMITS, domainKey, 200_000_000e6, uint256(500_000_000e6) / 1 days);

        deal(Base.USDC, Base.ALM_PROXY, 1e6, true);

        vm.expectRevert("Amount must be nonzero");
        vm.prank(Base.ALM_RELAYER_MULTISIG);
        base_legacy_controller.transferUSDCToCCTP(1e6, CCTPForwarder.DOMAIN_ID_CIRCLE_ETHEREUM);

        _executeAllPayloadsAndBridges();

        _assertRateLimit(Base.ALM_RATE_LIMITS, domainKey, 200_000_000e6, uint256(500_000_000e6) / 1 days);

        vm.expectRevert("Amount must be nonzero");
        vm.prank(Base.ALM_RELAYER_MULTISIG);
        base_legacy_controller.transferUSDCToCCTP(1e6, CCTPForwarder.DOMAIN_ID_CIRCLE_ETHEREUM);

        assertEq(IERC20(Base.USDC).balanceOf(Base.ALM_PROXY), 1e6);
    }

    /**********************************************************************************************/
    /*** E2E                                                                                    ***/
    /**********************************************************************************************/

    // The flow needs this spell's limits (Item 2), so the payloads execute first.
    function test_E2E_spUsdtPau_ethereumArbitrumXLayerFullFlow() external override {
        _executeAllPayloadsAndBridges();

        _runSpUsdtPauE2E();
    }

    function test_E2E_spUsdcPau_ethereumXLayerFullFlow_monolith() external {
        Domain memory mainnet = chainData[ChainIdUtils.Ethereum()].domain;
        Domain memory xlayer  = chainData[ChainIdUtils.XLayer()].domain;

        Bridge storage cctpBridge = chainData[ChainIdUtils.XLayer()].bridges[2];

        address user = makeAddr("user");

        // Execute the spell: moves the Ethereum spUSDC PAU ALLOCATOR to the Spark Vaults agent, onboards SparkVault and
        // TransferAsset, moves TAKER and SETTER on the Ethereum spUSDC vault to the spUSDC PAU and the Spark Vaults
        // agent, transfers the sUSDC backing to the Ethereum spUSDC PAU and raises the CCTP limits between the Ethereum
        // and X Layer spUSDC PAUs.

        _warpToForkBlock(ChainIdUtils.Ethereum());

        _executeMainnetPayload();

        xlayer.selectFork();
        _warpToForkBlock(ChainIdUtils.XLayer());

        OptimismBridgeTesting.relayMessagesToDestination(chainData[ChainIdUtils.XLayer()].bridges[0], false);

        mainnet.selectFork();

        _relayMessageOverBridges();
        _executeForeignPayloads();

        mainnet.selectFork();
        _warpToForkBlock(ChainIdUtils.Ethereum());

        deal(Ethereum.USDC, user, 1_000_000e6);

        xlayer.selectFork();
        _warpToForkBlock(ChainIdUtils.XLayer());

        deal(XLayer.USDC, user, 1_000_000e6);

        // Step 1: Ethereum Spark Vaults agent (planner agent) sets the Ethereum spUSDC VSR to 3% and the X Layer Spark
        //         Vaults agent (ALM Relayer Multisig is a direct actor, X Layer has no planner agent) sets the X Layer
        //         spUSDC VSR to 3%, below the sUSDC rate so the strategy covers what the users are owed.

        mainnet.selectFork();
        _warpToForkBlock(ChainIdUtils.Ethereum());

        assertEq(eth_spUsdc.vsr(), 1.000000001182641576793209935e27);  // 3.8% APY

        vm.prank(Ethereum.ALM_RELAYER_MULTISIG);
        IAdministeredAgentLike(Ethereum.PLANNER_ADMINISTERED_AGENT).call(
            Ethereum.SPARK_ADMINISTERED_AGENT,
            abi.encodeCall(
                IAdministeredAgentLike.call,
                (address(eth_spUsdc), abi.encodeCall(ISparkVaultV2Like.setVsr, (THREE_PCT_VSR)))
            )
        );

        assertEq(eth_spUsdc.vsr(), THREE_PCT_VSR);

        xlayer.selectFork();
        _warpToForkBlock(ChainIdUtils.XLayer());

        assertEq(xlayer_spUsdc.vsr(), 1.000000001182641576793209935e27);  // 3.8% APY

        vm.prank(XLayer.ALM_RELAYER_MULTISIG);
        IAdministeredAgentLike(XLayer.SPARK_ADMINISTERED_AGENT).call(
            address(xlayer_spUsdc),
            abi.encodeCall(ISparkVaultV2Like.setVsr, (THREE_PCT_VSR))
        );

        assertEq(xlayer_spUsdc.vsr(), THREE_PCT_VSR);

        // Step 2: User deposits 1_000_000e6 USDC to the Ethereum spUSDC vault

        mainnet.selectFork();
        _warpToForkBlock(ChainIdUtils.Ethereum());

        assertEq(eth_usdc.balanceOf(user),                1_000_000e6);
        assertEq(eth_usdc.balanceOf(address(eth_spUsdc)), 10_000_000e6);

        assertEq(eth_spUsdc.totalAssets(),   203_170_230.074467e6);
        assertEq(eth_spUsdc.totalSupply(),   194_622_659.509502e6);
        assertEq(eth_spUsdc.balanceOf(user), 0);

        vm.startPrank(user);
        eth_usdc.approve(address(eth_spUsdc), 1_000_000e6);
        eth_spUsdc.deposit(1_000_000e6, user);
        vm.stopPrank();

        assertEq(eth_usdc.balanceOf(user),                0);
        assertEq(eth_usdc.balanceOf(address(eth_spUsdc)), 11_000_000e6);

        assertEq(eth_spUsdc.totalAssets(), 204_170_230.074467e6);
        assertEq(eth_spUsdc.totalSupply(), 195_580_588.530098e6);

        assertEq(eth_spUsdc.balanceOf(user), 957_929.020596e6);

        // Step 3: User deposits 1_000_000e6 USDC to the X Layer spUSDC vault

        xlayer.selectFork();
        _warpToForkBlock(ChainIdUtils.XLayer());

        assertEq(xlayer_usdc.balanceOf(user),                   1_000_000e6);
        assertEq(xlayer_usdc.balanceOf(address(xlayer_spUsdc)), 10_000_000e6);

        assertEq(xlayer_spUsdc.totalAssets(),   85_759_689.560861e6);
        assertEq(xlayer_spUsdc.totalSupply(),   85_072_519.769990e6);
        assertEq(xlayer_spUsdc.balanceOf(user), 0);

        vm.startPrank(user);
        xlayer_usdc.approve(address(xlayer_spUsdc), 1_000_000e6);
        xlayer_spUsdc.deposit(1_000_000e6, user);
        vm.stopPrank();

        assertEq(xlayer_usdc.balanceOf(user),                   0);
        assertEq(xlayer_usdc.balanceOf(address(xlayer_spUsdc)), 11_000_000e6);

        assertEq(xlayer_spUsdc.totalAssets(), 86_759_689.560860e6);
        assertEq(xlayer_spUsdc.totalSupply(), 86_064_507.033535e6);

        assertEq(xlayer_spUsdc.balanceOf(user), 991_987.263545e6);

        // Step 4: Ethereum Spark Vaults agent (planner agent) takes 1_000_000e6 USDC out of the Ethereum spUSDC vault
        //         using SparkVaultFacet

        mainnet.selectFork();
        _warpToForkBlock(ChainIdUtils.Ethereum());

        assertEq(eth_spUSDCPAU_rateLimits.getCurrentRateLimit(_ethSpUsdc_sparkVault_takeKey()), type(uint256).max);

        assertEq(eth_usdc.balanceOf(address(eth_spUsdc)),    11_000_000e6);
        assertEq(eth_usdc.balanceOf(eth_spUSDCPAU_almProxy), 0);

        vm.prank(Ethereum.ALM_RELAYER_MULTISIG);
        IAdministeredAgentLike(Ethereum.PLANNER_ADMINISTERED_AGENT).call(
            Ethereum.SPARK_ADMINISTERED_AGENT,
            abi.encodeCall(
                IAdministeredAgentLike.call,
                (
                    address(eth_spUSDCPAU_controller),
                    abi.encodeCall(ISparkVaultController.sparkVault_take, (address(eth_spUsdc), 1_000_000e6))
                )
            )
        );

        assertEq(eth_spUSDCPAU_rateLimits.getCurrentRateLimit(_ethSpUsdc_sparkVault_takeKey()), type(uint256).max);

        assertEq(eth_usdc.balanceOf(address(eth_spUsdc)),    10_000_000e6);
        assertEq(eth_usdc.balanceOf(eth_spUSDCPAU_almProxy), 1_000_000e6);

        // Taking moves idle liquidity out, it does not change the vault's accounting.
        assertEq(eth_spUsdc.totalAssets(), 204_170_230.074467e6);
        assertEq(eth_spUsdc.totalSupply(), 195_580_588.530098e6);

        // Step 5: X Layer Spark Vaults agent takes 1_000_000e6 USDC out of the X Layer spUSDC vault using
        //         SparkVaultFacet

        xlayer.selectFork();
        _warpToForkBlock(ChainIdUtils.XLayer());

        assertEq(xlayer_spUSDCPAU_rateLimits.getCurrentRateLimit(_xlayerSpUsdc_sparkVault_takeKey()), type(uint256).max);

        // The X Layer spUSDC PAU holds 16.694075e6 USDC left over from funding a withdrawal before the fork block.
        assertEq(xlayer_usdc.balanceOf(address(xlayer_spUsdc)),    11_000_000e6);
        assertEq(xlayer_usdc.balanceOf(xlayer_spUSDCPAU_almProxy), 16.694075e6);

        vm.prank(XLayer.ALM_RELAYER_MULTISIG);
        IAdministeredAgentLike(XLayer.SPARK_ADMINISTERED_AGENT).call(
            address(xlayer_spUSDCPAU_controller),
            abi.encodeCall(ISparkVaultController.sparkVault_take, (address(xlayer_spUsdc), 1_000_000e6))
        );

        assertEq(xlayer_spUSDCPAU_rateLimits.getCurrentRateLimit(_xlayerSpUsdc_sparkVault_takeKey()), type(uint256).max);

        assertEq(xlayer_usdc.balanceOf(address(xlayer_spUsdc)),    10_000_000e6);
        assertEq(xlayer_usdc.balanceOf(xlayer_spUSDCPAU_almProxy), 1_000_016.694075e6);

        // Taking moves idle liquidity out, it does not change the vault's accounting.
        assertEq(xlayer_spUsdc.totalAssets(), 86_759_689.560860e6);
        assertEq(xlayer_spUsdc.totalSupply(), 86_064_507.033535e6);

        // Step 6: X Layer Spark Vaults agent deposits 100_000e6 USDC to the X Layer Morpho USDC vault using
        //         ERC4626Facet

        assertEq(xlayer_spUSDCPAU_rateLimits.getCurrentRateLimit(_xlayerSpUsdc_morphoUsdc_depositKey()),  15_000_000e6);
        assertEq(xlayer_spUSDCPAU_rateLimits.getCurrentRateLimit(_xlayerSpUsdc_morphoUsdc_withdrawKey()), type(uint256).max);

        // The spUSDC PAU already holds Morpho USDC vault shares.
        assertEq(xlayer_usdc.balanceOf(xlayer_spUSDCPAU_almProxy),       1_000_016.694075e6);
        assertEq(xlayer_morphoUsdc.balanceOf(xlayer_spUSDCPAU_almProxy), 49_946_553.016075267997846157e18);

        assertEq(xlayer_morphoUsdc.previewDeposit(100_000e6), 99_906.510660301505995912e18);

        // The spUSDC PAU ALMProxy is the vault's performance fee recipient.
        assertEq(IMorphoVaultV2Like(address(xlayer_morphoUsdc)).performanceFeeRecipient(), xlayer_spUSDCPAU_almProxy);

        vm.prank(XLayer.ALM_RELAYER_MULTISIG);
        IAdministeredAgentLike(XLayer.SPARK_ADMINISTERED_AGENT).call(
            address(xlayer_spUSDCPAU_controller),
            abi.encodeCall(
                IERC4626Controller.erc4626_deposit,
                (XLayer.MORPHO_VAULT_V2_USDC, 100_000e6, 99_906.510660301505995912e18)
            )
        );

        assertEq(xlayer_spUSDCPAU_rateLimits.getCurrentRateLimit(_xlayerSpUsdc_morphoUsdc_depositKey()),  14_900_000e6);
        assertEq(xlayer_spUSDCPAU_rateLimits.getCurrentRateLimit(_xlayerSpUsdc_morphoUsdc_withdrawKey()), type(uint256).max);

        // The deposit is the vault's first interaction of the block, so it accrues interest and mints the performance
        // fee shares to the spUSDC PAU ALMProxy on top of the deposit shares.
        assertEq(xlayer_usdc.balanceOf(xlayer_spUSDCPAU_almProxy),       900_016.694075e6);
        assertEq(xlayer_morphoUsdc.balanceOf(xlayer_spUSDCPAU_almProxy), 49_946_553.016075267997846157e18 + 126.887824403812441599e18 + 99_906.510660301505995912e18);

        assertEq(xlayer_morphoUsdc.convertToAssets(99_906.510660301505995912e18), 99_999.999999e6);  // Rounding

        // Step 7: X Layer Spark Vaults agent bridges 900_000e6 USDC to the Ethereum spUSDC PAU using CCTPFacet

        assertEq(xlayer_spUSDCPAU_rateLimits.getCurrentRateLimit(_xlayerSpUsdc_cctp_toCctpKey()),     type(uint256).max);
        assertEq(xlayer_spUSDCPAU_rateLimits.getCurrentRateLimit(_xlayerSpUsdc_cctp_toEthereumKey()), 50_000_000e6);

        assertEq(xlayer_usdc.balanceOf(xlayer_spUSDCPAU_almProxy), 900_016.694075e6);
        assertEq(xlayer_usdc.totalSupply(),                        121_570_650.290042e6);

        vm.prank(XLayer.ALM_RELAYER_MULTISIG);
        IAdministeredAgentLike(XLayer.SPARK_ADMINISTERED_AGENT).call(
            address(xlayer_spUSDCPAU_controller),
            abi.encodeCall(ICCTPController.cctp_transfer, (900_000e6, CCTPForwarder.DOMAIN_ID_CIRCLE_ETHEREUM, 0))
        );

        assertEq(xlayer_spUSDCPAU_rateLimits.getCurrentRateLimit(_xlayerSpUsdc_cctp_toCctpKey()),     type(uint256).max);
        assertEq(xlayer_spUSDCPAU_rateLimits.getCurrentRateLimit(_xlayerSpUsdc_cctp_toEthereumKey()), 49_100_000e6);

        // USDC is burned on X Layer.
        assertEq(xlayer_usdc.balanceOf(xlayer_spUSDCPAU_almProxy), 16.694075e6);
        assertEq(xlayer_usdc.totalSupply(),                        120_670_650.290042e6);

        // Step 8: Relay the message to Ethereum

        mainnet.selectFork();
        _warpToForkBlock(ChainIdUtils.Ethereum());

        assertEq(eth_usdc.balanceOf(eth_spUSDCPAU_almProxy), 1_000_000e6);
        assertEq(eth_usdc.totalSupply(),                     46_567_799_834.278926e6);

        CCTPV2BridgeTesting.relayMessagesToSource(cctpBridge, true);

        _warpToForkBlock(ChainIdUtils.Ethereum());

        // USDC is minted on Ethereum, no fee is taken.
        assertEq(eth_usdc.balanceOf(eth_spUSDCPAU_almProxy), 1_900_000e6);
        assertEq(eth_usdc.totalSupply(),                     46_568_699_834.278926e6);

        // Step 9: Ethereum Spark Vaults agent (planner agent) deposits 1_900_000e6 USDC to sUSDC using ERC4626Facet

        assertEq(eth_spUSDCPAU_rateLimits.getCurrentRateLimit(_ethSpUsdc_susdc_depositKey()),  type(uint256).max);
        assertEq(eth_spUSDCPAU_rateLimits.getCurrentRateLimit(_ethSpUsdc_susdc_withdrawKey()), type(uint256).max);

        // The spUSDC PAU already holds the sUSDC backing transferred by the spell.
        assertEq(eth_usdc.balanceOf(eth_spUSDCPAU_almProxy),  1_900_000e6);
        assertEq(eth_susdc.balanceOf(eth_spUSDCPAU_almProxy), 195_521_778.049615872961396011e18);

        assertEq(eth_susdc.previewDeposit(1_900_000e6), 1_697_359.214919114105380107e18);

        vm.prank(Ethereum.ALM_RELAYER_MULTISIG);
        IAdministeredAgentLike(Ethereum.PLANNER_ADMINISTERED_AGENT).call(
            Ethereum.SPARK_ADMINISTERED_AGENT,
            abi.encodeCall(
                IAdministeredAgentLike.call,
                (
                    address(eth_spUSDCPAU_controller),
                    abi.encodeCall(
                        IERC4626Controller.erc4626_deposit,
                        (Ethereum.SUSDC, 1_900_000e6, 1_697_359.214919114105380107e18)
                    )
                )
            )
        );

        assertEq(eth_spUSDCPAU_rateLimits.getCurrentRateLimit(_ethSpUsdc_susdc_depositKey()),  type(uint256).max);
        assertEq(eth_spUSDCPAU_rateLimits.getCurrentRateLimit(_ethSpUsdc_susdc_withdrawKey()), type(uint256).max);

        assertEq(eth_usdc.balanceOf(eth_spUSDCPAU_almProxy),  0);
        assertEq(eth_susdc.balanceOf(eth_spUSDCPAU_almProxy), 195_521_778.049615872961396011e18 + 1_697_359.214919114105380107e18);

        assertEq(eth_susdc.convertToAssets(1_697_359.214919114105380107e18), 1_899_999.999999e6);  // Rounding

        // Step 10: Skip 1 day on Ethereum and X Layer to let sUSDC and both spUSDC vaults accrue yield. A fork switch
        //          does not keep a fork's warped timestamp, so each chain's timestamp is re-applied on every switch, and
        //          a fork is put back to its recorded timestamp before switching away so the skipped day does not leak
        //          into tests running in parallel through the shared fork clock.

        skip(1 days);

        uint256 ethTimestamp = block.timestamp;

        _warpToForkBlock(ChainIdUtils.Ethereum());

        xlayer.selectFork();
        _warpToForkBlock(ChainIdUtils.XLayer());

        skip(1 days);

        uint256 xlayerTimestamp = block.timestamp;

        assertEq(xlayer_spUsdc.convertToAssets(991_987.263545e6), 1_000_080.986298e6);  // Interest owed to the user on X Layer

        // Morpho Vault V2 accrues interest once per transaction (`firstTotalAssets` is transient) and the whole test is
        // one transaction, so the Morpho USDC vault shows no interest after the deposit.
        assertEq(xlayer_morphoUsdc.previewRedeem(99_906.510660301505995912e18), 99_999.999999e6);

        // Rate limits fully recharged
        assertEq(xlayer_spUSDCPAU_rateLimits.getCurrentRateLimit(_xlayerSpUsdc_morphoUsdc_depositKey()), 15_000_000e6);
        assertEq(xlayer_spUSDCPAU_rateLimits.getCurrentRateLimit(_xlayerSpUsdc_cctp_toEthereumKey()),    50_000_000e6);

        _warpToForkBlock(ChainIdUtils.XLayer());

        mainnet.selectFork();
        vm.warp(ethTimestamp);

        assertEq(eth_susdc.convertToAssets(1_697_359.214919114105380107e18), 1_900_194.152360e6);  // Interest accrued
        assertEq(eth_spUsdc.convertToAssets(957_929.020596e6), 1_000_080.986299e6);  // Interest owed to the user on Ethereum

        // Step 11: Ethereum Spark Vaults agent (planner agent) redeems the sUSDC for 1_900_000e6 USDC + interest using
        //          ERC4626Facet

        assertEq(eth_spUSDCPAU_rateLimits.getCurrentRateLimit(_ethSpUsdc_susdc_depositKey()),  type(uint256).max);
        assertEq(eth_spUSDCPAU_rateLimits.getCurrentRateLimit(_ethSpUsdc_susdc_withdrawKey()), type(uint256).max);

        assertEq(eth_usdc.balanceOf(eth_spUSDCPAU_almProxy),  0);
        assertEq(eth_susdc.balanceOf(eth_spUSDCPAU_almProxy), 195_521_778.049615872961396011e18 + 1_697_359.214919114105380107e18);

        vm.prank(Ethereum.ALM_RELAYER_MULTISIG);
        IAdministeredAgentLike(Ethereum.PLANNER_ADMINISTERED_AGENT).call(
            Ethereum.SPARK_ADMINISTERED_AGENT,
            abi.encodeCall(
                IAdministeredAgentLike.call,
                (
                    address(eth_spUSDCPAU_controller),
                    abi.encodeCall(
                        IERC4626Controller.erc4626_redeem,
                        (Ethereum.SUSDC, 1_697_359.214919114105380107e18, 1_900_194.152360e6)
                    )
                )
            )
        );

        assertEq(eth_spUSDCPAU_rateLimits.getCurrentRateLimit(_ethSpUsdc_susdc_depositKey()),  type(uint256).max);
        assertEq(eth_spUSDCPAU_rateLimits.getCurrentRateLimit(_ethSpUsdc_susdc_withdrawKey()), type(uint256).max);

        assertEq(eth_usdc.balanceOf(eth_spUSDCPAU_almProxy),  1_900_194.152360e6);
        assertEq(eth_susdc.balanceOf(eth_spUSDCPAU_almProxy), 195_521_778.049615872961396011e18);

        // Step 12: X Layer Spark Vaults agent redeems the Morpho USDC vault shares for 100_000e6 USDC using
        //          ERC4626Facet

        _warpToForkBlock(ChainIdUtils.Ethereum());

        xlayer.selectFork();
        vm.warp(xlayerTimestamp);

        assertEq(xlayer_spUSDCPAU_rateLimits.getCurrentRateLimit(_xlayerSpUsdc_morphoUsdc_depositKey()),  15_000_000e6);
        assertEq(xlayer_spUSDCPAU_rateLimits.getCurrentRateLimit(_xlayerSpUsdc_morphoUsdc_withdrawKey()), type(uint256).max);

        assertEq(xlayer_usdc.balanceOf(xlayer_spUSDCPAU_almProxy),       16.694075e6);
        assertEq(xlayer_morphoUsdc.balanceOf(xlayer_spUSDCPAU_almProxy), 49_946_553.016075267997846157e18 + 126.887824403812441599e18 + 99_906.510660301505995912e18);

        vm.prank(XLayer.ALM_RELAYER_MULTISIG);
        IAdministeredAgentLike(XLayer.SPARK_ADMINISTERED_AGENT).call(
            address(xlayer_spUSDCPAU_controller),
            abi.encodeCall(
                IERC4626Controller.erc4626_redeem,
                (XLayer.MORPHO_VAULT_V2_USDC, 99_906.510660301505995912e18, 99_999.999999e6)
            )
        );

        // The deposit key increases, already at max so it stays at max.
        assertEq(xlayer_spUSDCPAU_rateLimits.getCurrentRateLimit(_xlayerSpUsdc_morphoUsdc_depositKey()),  15_000_000e6);
        assertEq(xlayer_spUSDCPAU_rateLimits.getCurrentRateLimit(_xlayerSpUsdc_morphoUsdc_withdrawKey()), type(uint256).max);

        assertEq(xlayer_usdc.balanceOf(xlayer_spUSDCPAU_almProxy),       100_016.694074e6);
        assertEq(xlayer_morphoUsdc.balanceOf(xlayer_spUSDCPAU_almProxy), 49_946_553.016075267997846157e18 + 126.887824403812441599e18);

        // Step 13: Ethereum Spark Vaults agent (planner agent) transfers 1_000_000e6 USDC + interest to the Ethereum
        //          spUSDC vault using TransferAssetFacet

        _warpToForkBlock(ChainIdUtils.XLayer());

        mainnet.selectFork();
        vm.warp(ethTimestamp);

        assertEq(eth_spUSDCPAU_rateLimits.getCurrentRateLimit(_ethSpUsdc_transferAsset_transferKey()), type(uint256).max);

        assertEq(eth_usdc.balanceOf(eth_spUSDCPAU_almProxy), 1_900_194.152360e6);
        assertEq(eth_usdc.balanceOf(address(eth_spUsdc)),    10_000_000e6);

        vm.prank(Ethereum.ALM_RELAYER_MULTISIG);
        IAdministeredAgentLike(Ethereum.PLANNER_ADMINISTERED_AGENT).call(
            Ethereum.SPARK_ADMINISTERED_AGENT,
            abi.encodeCall(
                IAdministeredAgentLike.call,
                (
                    address(eth_spUSDCPAU_controller),
                    abi.encodeCall(
                        ITransferAssetController.transferAsset_transfer,
                        (Ethereum.USDC, address(eth_spUsdc), 1_000_080.986299e6)  // Interest owed to the user on Ethereum
                    )
                )
            )
        );

        assertEq(eth_spUSDCPAU_rateLimits.getCurrentRateLimit(_ethSpUsdc_transferAsset_transferKey()), type(uint256).max);

        assertEq(eth_usdc.balanceOf(eth_spUSDCPAU_almProxy), 900_113.166061e6);
        assertEq(eth_usdc.balanceOf(address(eth_spUsdc)),    11_000_080.986299e6);

        // Step 14: Ethereum Spark Vaults agent (planner agent) bridges 900_000e6 USDC + interest to the X Layer spUSDC
        //          PAU using CCTPFacet. The X Layer PAU holds the 100_000e6 USDC redeemed from the Morpho USDC vault and
        //          the 16.694075e6 USDC it already held, so it needs the rest of what the X Layer vault owes the user.

        assertEq(eth_spUSDCPAU_rateLimits.getCurrentRateLimit(_ethSpUsdc_cctp_toCctpKey()),   type(uint256).max);
        assertEq(eth_spUSDCPAU_rateLimits.getCurrentRateLimit(_ethSpUsdc_cctp_toXLayerKey()), 50_000_000e6);

        assertEq(eth_usdc.balanceOf(eth_spUSDCPAU_almProxy), 900_113.166061e6);
        assertEq(eth_usdc.totalSupply(),                     46_568_699_834.278926e6);

        vm.prank(Ethereum.ALM_RELAYER_MULTISIG);
        IAdministeredAgentLike(Ethereum.PLANNER_ADMINISTERED_AGENT).call(
            Ethereum.SPARK_ADMINISTERED_AGENT,
            abi.encodeCall(
                IAdministeredAgentLike.call,
                (
                    address(eth_spUSDCPAU_controller),
                    abi.encodeCall(ICCTPController.cctp_transfer, (900_064.292224e6, CCTP_DOMAIN_ID_XLAYER, 0))
                )
            )
        );

        assertEq(eth_spUSDCPAU_rateLimits.getCurrentRateLimit(_ethSpUsdc_cctp_toCctpKey()),   type(uint256).max);
        assertEq(eth_spUSDCPAU_rateLimits.getCurrentRateLimit(_ethSpUsdc_cctp_toXLayerKey()), 49_099_935.707776e6);

        // USDC is burned on Ethereum.
        assertEq(eth_usdc.balanceOf(eth_spUSDCPAU_almProxy), 48.873837e6);
        assertEq(eth_usdc.totalSupply(),                     46_567_799_769.986702e6);

        // Step 15: Relay the message to X Layer

        _warpToForkBlock(ChainIdUtils.Ethereum());

        xlayer.selectFork();
        vm.warp(xlayerTimestamp);

        assertEq(xlayer_usdc.balanceOf(xlayer_spUSDCPAU_almProxy), 100_016.694074e6);
        assertEq(xlayer_usdc.totalSupply(),                        120_670_650.290042e6);

        _warpToForkBlock(ChainIdUtils.XLayer());

        CCTPV2BridgeTesting.relayMessagesToDestination(cctpBridge, true);

        vm.warp(xlayerTimestamp);

        // USDC is minted on X Layer, no fee is taken.
        assertEq(xlayer_usdc.balanceOf(xlayer_spUSDCPAU_almProxy), 1_000_080.986298e6);
        assertEq(xlayer_usdc.totalSupply(),                        121_570_714.582266e6);

        // Step 16: X Layer Spark Vaults agent transfers 1_000_000e6 USDC + interest to the X Layer spUSDC vault using
        //          TransferAssetFacet

        assertEq(xlayer_spUSDCPAU_rateLimits.getCurrentRateLimit(_xlayerSpUsdc_transferAsset_transferKey()), type(uint256).max);

        assertEq(xlayer_usdc.balanceOf(xlayer_spUSDCPAU_almProxy), 1_000_080.986298e6);
        assertEq(xlayer_usdc.balanceOf(address(xlayer_spUsdc)),    10_000_000e6);

        vm.prank(XLayer.ALM_RELAYER_MULTISIG);
        IAdministeredAgentLike(XLayer.SPARK_ADMINISTERED_AGENT).call(
            address(xlayer_spUSDCPAU_controller),
            abi.encodeCall(
                ITransferAssetController.transferAsset_transfer,
                (XLayer.USDC, address(xlayer_spUsdc), 1_000_080.986298e6)  // Interest owed to the user on X Layer
            )
        );

        assertEq(xlayer_spUSDCPAU_rateLimits.getCurrentRateLimit(_xlayerSpUsdc_transferAsset_transferKey()), type(uint256).max);

        assertEq(xlayer_usdc.balanceOf(xlayer_spUSDCPAU_almProxy), 0);
        assertEq(xlayer_usdc.balanceOf(address(xlayer_spUsdc)),    11_000_080.986298e6);

        // Step 17: User redeems their Ethereum spUSDC deposit and receives the 1_000_000e6 USDC + interest

        _warpToForkBlock(ChainIdUtils.XLayer());

        mainnet.selectFork();
        vm.warp(ethTimestamp);

        assertEq(eth_usdc.balanceOf(user),                0);
        assertEq(eth_usdc.balanceOf(address(eth_spUsdc)), 11_000_080.986299e6);

        assertEq(eth_spUsdc.totalAssets(),   204_186_765.065777e6);
        assertEq(eth_spUsdc.totalSupply(),   195_580_588.530098e6);
        assertEq(eth_spUsdc.balanceOf(user), 957_929.020596e6);

        vm.prank(user);
        eth_spUsdc.redeem(957_929.020596e6, user, user);

        assertEq(eth_usdc.balanceOf(user),                1_000_080.986299e6);
        assertEq(eth_usdc.balanceOf(address(eth_spUsdc)), 10_000_000e6);

        assertEq(eth_spUsdc.totalAssets(),   203_186_684.079478e6);
        assertEq(eth_spUsdc.totalSupply(),   194_622_659.509502e6);
        assertEq(eth_spUsdc.balanceOf(user), 0);

        // Step 18: User redeems their X Layer spUSDC deposit and receives the 1_000_000e6 USDC + interest

        _warpToForkBlock(ChainIdUtils.Ethereum());

        xlayer.selectFork();
        vm.warp(xlayerTimestamp);

        assertEq(xlayer_usdc.balanceOf(user),                   0);
        assertEq(xlayer_usdc.balanceOf(address(xlayer_spUsdc)), 11_000_080.986298e6);

        assertEq(xlayer_spUsdc.totalAssets(),   86_766_715.907025e6);
        assertEq(xlayer_spUsdc.totalSupply(),   86_064_507.033535e6);
        assertEq(xlayer_spUsdc.balanceOf(user), 991_987.263545e6);

        vm.prank(user);
        xlayer_spUsdc.redeem(991_987.263545e6, user, user);

        assertEq(xlayer_usdc.balanceOf(user),                   1_000_080.986298e6);
        assertEq(xlayer_usdc.balanceOf(address(xlayer_spUsdc)), 10_000_000e6);

        assertEq(xlayer_spUsdc.totalAssets(),   85_766_634.920726e6);
        assertEq(xlayer_spUsdc.totalSupply(),   85_072_519.769990e6);
        assertEq(xlayer_spUsdc.balanceOf(user), 0);

        // The X Layer spUSDC PAU has no USDC left (the 16.694075e6 USDC it held covered part of what the vault was owed)
        // and keeps the Morpho USDC vault performance fee shares. The sUSDC yield above the spUSDC VSR and the
        // 16.694074e6 USDC that did not need bridging stay in the Ethereum spUSDC PAU.
        assertEq(xlayer_usdc.balanceOf(xlayer_spUSDCPAU_almProxy),       0);
        assertEq(xlayer_morphoUsdc.balanceOf(xlayer_spUSDCPAU_almProxy), 49_946_553.016075267997846157e18 + 126.887824403812441599e18);

        _warpToForkBlock(ChainIdUtils.XLayer());

        mainnet.selectFork();

        assertEq(eth_usdc.balanceOf(eth_spUSDCPAU_almProxy),  48.873837e6);  // 32.179763e6 sUSDC yield above the spUSDC VSR + 16.694074e6 not bridged
        assertEq(eth_susdc.balanceOf(eth_spUSDCPAU_almProxy), 195_521_778.049615872961396011e18);
    }

    /**********************************************************************************************/
    /*** Helpers                                                                                ***/
    /**********************************************************************************************/

    function _assertOnlyRoleMember(address target, bytes32 role, address account) internal view {
        assertEq(IAccessControlEnumerable(target).getRoleMemberCount(role), 1);
        assertEq(IAccessControlEnumerable(target).getRoleMember(role, 0),   account);
    }

    // Asserts the integration's config on a Controller and that every call selector dispatches to the facet.
    function _assertIntegrationEnabled(address controller, IEnumerableIntegrations.Integration memory expected) internal view {
        IEnumerableIntegrations.Config memory config = IEnumerableIntegrations(controller).getConfig(expected.id);

        assertEq(config.facet,        expected.config.facet);
        assertEq(config.wires.length, expected.config.wires.length);

        for (uint256 i = 0; i < expected.config.wires.length; ++i) {
            assertEq(bytes32(config.wires[i].callSelector),     bytes32(expected.config.wires[i].callSelector));
            assertEq(bytes32(config.wires[i].delegateSelector), bytes32(expected.config.wires[i].delegateSelector));

            IEnumerableIntegrations.Dispatch memory dispatch = IController(controller).getDispatch(expected.config.wires[i].callSelector);

            assertEq(dispatch.facet,                     expected.config.facet);
            assertEq(bytes32(dispatch.delegateSelector), bytes32(expected.config.wires[i].delegateSelector));
        }
    }

    function _assertMorphoVaultV2Caps(
        IMorphoVaultV2ConfigLike caps,
        address                  adapter,
        MarketParams memory      market,
        uint256                  cap
    ) internal view {
        bytes32 collateralId = keccak256(abi.encode("collateralToken", market.collateralToken));
        bytes32 marketId     = keccak256(abi.encode("this/marketParams", adapter, market));

        assertEq(caps.absoluteCap(collateralId), cap);
        assertEq(caps.relativeCap(collateralId), 1e18);
        assertEq(caps.absoluteCap(marketId),     cap);
        assertEq(caps.relativeCap(marketId),     1e18);
    }

    function _assertUsdt0Market(
        bytes32             marketId,
        MarketParams memory market,
        address             baseVault,
        uint256             baseVaultConversionSample,
        address             baseFeed,
        uint256             expectedTotalSupplyShares
    ) internal view {
        _assertMorphoMarket(XLAYER_MORPHO_CHAINLINK_ORACLE_FACTORY, marketId, market, baseVault, baseVaultConversionSample, baseFeed, address(0), address(0));

        _assertMorphoMarketSeed(XLayer.MORPHO, marketId, market, expectedTotalSupplyShares);
    }

    function _assertPyusdMarket(
        bytes32             marketId,
        MarketParams memory market,
        address             baseFeed1,
        address             baseFeed2,
        address             quoteFeed1,
        uint256             expectedTotalSupplyShares
    ) internal view {
        _assertMorphoMarket(MORPHO_CHAINLINK_ORACLE_FACTORY, marketId, market, address(0), 1, baseFeed1, baseFeed2, quoteFeed1);

        _assertMorphoMarketSeed(Ethereum.MORPHO, marketId, market, expectedTotalSupplyShares);
    }

    function _assertMorphoMarket(
        address             oracleFactory,
        bytes32             marketId,
        MarketParams memory market,
        address             baseVault,
        uint256             baseVaultConversionSample,
        address             baseFeed1,
        address             baseFeed2,
        address             quoteFeed1
    ) internal view {
        IMorphoChainlinkOracleV2Like oracle = IMorphoChainlinkOracleV2Like(market.oracle);

        assertEq(Id.unwrap(MarketParamsLib.id(market)), marketId);

        assertEq(IMorphoOracleFactoryLike(oracleFactory).isMorphoChainlinkOracleV2(address(oracle)), true);

        assertEq(oracle.BASE_VAULT(),                    baseVault);
        assertEq(oracle.BASE_VAULT_CONVERSION_SAMPLE(),  baseVaultConversionSample);
        assertEq(oracle.BASE_FEED_1(),                   baseFeed1);
        assertEq(oracle.BASE_FEED_2(),                   baseFeed2);
        assertEq(oracle.QUOTE_VAULT(),                   address(0));
        assertEq(oracle.QUOTE_VAULT_CONVERSION_SAMPLE(), 1);
        assertEq(oracle.QUOTE_FEED_1(),                  quoteFeed1);
        assertEq(oracle.QUOTE_FEED_2(),                  address(0));

        if (baseVault != address(0)) assertEq(market.collateralToken, baseVault);

        // SCALE_FACTOR = 10 ** (36 + loan decimals + quote feed decimals - collateral decimals - base feed decimals)
        //                / base vault sample.
        uint256 scaleFactor = 10 ** (
            36
            + IERC20Metadata(market.loanToken).decimals()
            + _feedDecimals(quoteFeed1)
            - IERC20Metadata(market.collateralToken).decimals()
            - _feedDecimals(baseFeed1)
            - _feedDecimals(baseFeed2)
        ) / baseVaultConversionSample;

        uint256 baseVaultAssets = baseVault == address(0) ? 1 : IERC4626(baseVault).convertToAssets(baseVaultConversionSample);

        assertEq(oracle.SCALE_FACTOR(), scaleFactor);
        assertEq(oracle.price(),        scaleFactor * baseVaultAssets * _feedAnswer(baseFeed1) * _feedAnswer(baseFeed2) / _feedAnswer(quoteFeed1));
    }

    // As ChainlinkDataFeedLib in MorphoChainlinkOracleV2: an unset feed counts as 1 with 0 decimals.
    function _feedAnswer(address feed) internal view returns (uint256) {
        if (feed == address(0)) return 1;

        ( , int256 answer, , , ) = IChainlinkFeedLike(feed).latestRoundData();

        assertGt(answer, 0);

        return uint256(answer);
    }

    function _feedDecimals(address feed) internal view returns (uint256) {
        return feed == address(0) ? 0 : IChainlinkFeedLike(feed).decimals();
    }

    function _assertMorphoMarketSeed(
        address             morpho,
        bytes32             marketId,
        MarketParams memory expectedParams,
        uint256             expectedTotalSupplyShares
    ) internal view {
        MarketParams memory params = IMorpho(morpho).idToMarketParams(Id.wrap(marketId));

        assertEq(params.loanToken,       expectedParams.loanToken);
        assertEq(params.collateralToken, expectedParams.collateralToken);
        assertEq(params.oracle,          expectedParams.oracle);
        assertEq(params.irm,             expectedParams.irm);
        assertEq(params.lltv,            expectedParams.lltv);

        assertEq(IMorpho(morpho).position(Id.wrap(marketId), address(0xdead)).supplyShares, 1e12);

        assertEq(IMorpho(morpho).market(Id.wrap(marketId)).totalSupplyShares, expectedTotalSupplyShares);
        assertEq(IMorpho(morpho).market(Id.wrap(marketId)).totalBorrowShares, 0.9e12);

        assertGe(IMorpho(morpho).market(Id.wrap(marketId)).totalSupplyAssets, 1e6);
        assertGe(IMorpho(morpho).market(Id.wrap(marketId)).totalBorrowAssets, 0.9e6);
    }

    function _getRecordedRoleLogs(address emitter) internal returns (VmSafe.Log[] memory roleLogs) {
        VmSafe.Log[] memory logs = RecordedLogs.getLogs();

        uint256 count;

        for (uint256 i = 0; i < logs.length; ++i) {
            if (_isRoleLog(logs[i], emitter)) count++;
        }

        roleLogs = new VmSafe.Log[](count);

        count = 0;

        for (uint256 i = 0; i < logs.length; ++i) {
            if (_isRoleLog(logs[i], emitter)) roleLogs[count++] = logs[i];
        }
    }

    function _isRoleLog(VmSafe.Log memory log, address emitter) internal pure returns (bool) {
        return log.emitter == emitter && (
            log.topics[0] == IAccessControl.RoleGranted.selector ||
            log.topics[0] == IAccessControl.RoleRevoked.selector
        );
    }

    function _assertRoleLog(
        VmSafe.Log memory log,
        address           emitter,
        bytes32           selector,
        bytes32           role,
        address           account,
        address           sender
    ) internal pure {
        assertEq(log.emitter,       emitter);
        assertEq(log.topics.length, 4);
        assertEq(log.topics[0],     selector);
        assertEq(log.topics[1],     role);
        assertEq(log.topics[2],     _toBytes32(account));
        assertEq(log.topics[3],     _toBytes32(sender));
        assertEq(log.data.length,   0);
    }

    function _assertRoleEvent(VmSafe.EthGetLogs memory log, address account, bool isSet) internal pure {
        assertEq(address(uint160(uint256(log.topics[1]))), account);
        assertEq(abi.decode(log.data, (bool)),             isSet);
    }

    // The vault was deployed and configured between X Layer blocks 77,383,577 and 77,383,755.
    function _getUsdt0VaultDeploymentLogs(bytes32 topic0) internal returns (VmSafe.EthGetLogs[] memory logs) {
        bytes32[] memory topics = new bytes32[](1);
        topics[0] = topic0;

        VmSafe.EthGetLogs[] memory first  = vm.eth_getLogs(77_383_577, 77_383_676, SPARK_BLUE_CHIP_USDT0_VAULT, topics);
        VmSafe.EthGetLogs[] memory second = vm.eth_getLogs(77_383_677, 77_383_755, SPARK_BLUE_CHIP_USDT0_VAULT, topics);

        logs = new VmSafe.EthGetLogs[](first.length + second.length);

        for (uint256 i = 0; i < first.length;  ++i) logs[i]                = first[i];
        for (uint256 i = 0; i < second.length; ++i) logs[first.length + i] = second[i];
    }

    function _adapterSupplyShares(bytes32 marketId) internal view returns (uint256) {
        return _adapterSupplyShares(XLayer.MORPHO, SPARK_BLUE_CHIP_USDT0_VAULT_ADAPTER, marketId);
    }

    function _adapterSupplyShares(address morpho, address adapter, bytes32 marketId) internal view returns (uint256) {
        return IMorpho(morpho).position(Id.wrap(marketId), adapter).supplyShares;
    }

    function _receiveCctpMessage(Bridge storage bridge, VmSafe.Log memory messageLog) internal {
        IMessengerV2(bridge.destinationCrossChainMessenger).receiveMessage(
            CCTPV2BridgeTesting.processMessage(abi.decode(messageLog.data, (bytes))),
            ""
        );
    }

    function _pyusdMarket(address collateral, address oracle, uint256 lltv) internal pure returns (MarketParams memory) {
        return MarketParams({
            loanToken:       Ethereum.PYUSD,
            collateralToken: collateral,
            oracle:          oracle,
            irm:             Ethereum.MORPHO_DEFAULT_IRM,
            lltv:            lltv
        });
    }

    function _usdt0Market(address collateral, address oracle, uint256 lltv) internal pure returns (MarketParams memory) {
        return MarketParams({
            loanToken:       XLayer.USDT0,
            collateralToken: collateral,
            oracle:          oracle,
            irm:             XLayer.MORPHO_DEFAULT_IRM,
            lltv:            lltv
        });
    }

    function _ethSll_swapAsset_initiateKey(address assetOut, address assetIn) internal view returns (bytes32) {
        return ISwapAssetController(Ethereum.SLL_PAU_CONTROLLER).swapAsset_getInitiateSwapRateLimitKey(assetOut, Ethereum.SPUSDT_PAU_ALM_PROXY, Ethereum.SPUSDT_PAU_CONTROLLER, assetIn);
    }

    function _ethSpUsdt_swapAsset_completeKey(address assetOut, address assetIn) internal view returns (bytes32) {
        return ISwapAssetController(Ethereum.SPUSDT_PAU_CONTROLLER).swapAsset_getCompleteSwapRateLimitKey(assetOut, Ethereum.ALM_PROXY, assetIn);
    }

    function _ethSpUsdt_layerZero_transferKey(uint32 destinationEndpointId) internal view returns (bytes32) {
        bytes32 peer = destinationEndpointId == LZ_EID_ARBITRUM ? _toBytes32(Arbitrum.USDT_OFT) : _toBytes32(XLayer.USDT0_OFT);

        return ILayerZeroController(Ethereum.SPUSDT_PAU_CONTROLLER).layerZero_getTransferRateLimitKey(Ethereum.USDT_OFT, peer, destinationEndpointId, Ethereum.USDT);
    }

    function _ethSpUsdc_susdc_depositKey() internal view returns (bytes32) {
        return eth_spUSDCPAU_controller.erc4626_getDepositRateLimitKey(Ethereum.SUSDC, Ethereum.USDC);
    }

    function _ethSpUsdc_susdc_withdrawKey() internal view returns (bytes32) {
        return eth_spUSDCPAU_controller.erc4626_getWithdrawRateLimitKey(Ethereum.SUSDC);
    }

    function _ethSpUsdc_sparkVault_takeKey() internal view returns (bytes32) {
        return eth_spUSDCPAU_controller.sparkVault_getTakeRateLimitKey(Ethereum.SPARK_VAULT_V2_SPUSDC);
    }

    function _ethSpUsdc_transferAsset_transferKey() internal view returns (bytes32) {
        return eth_spUSDCPAU_controller.transferAsset_getTransferRateLimitKey(Ethereum.USDC, Ethereum.SPARK_VAULT_V2_SPUSDC);
    }

    function _ethSpUsdc_cctp_toCctpKey() internal view returns (bytes32) {
        return eth_spUSDCPAU_controller.cctp_toCCTPRateLimitKey();
    }

    function _ethSpUsdc_cctp_toXLayerKey() internal view returns (bytes32) {
        return eth_spUSDCPAU_controller.cctp_getToDomainRateLimitKey(CCTP_DOMAIN_ID_XLAYER);
    }

    function _xlayerSpUsdc_sparkVault_takeKey() internal view returns (bytes32) {
        return xlayer_spUSDCPAU_controller.sparkVault_getTakeRateLimitKey(XLayer.SPARK_VAULT_V2_SPUSDC);
    }

    function _xlayerSpUsdc_transferAsset_transferKey() internal view returns (bytes32) {
        return xlayer_spUSDCPAU_controller.transferAsset_getTransferRateLimitKey(XLayer.USDC, XLayer.SPARK_VAULT_V2_SPUSDC);
    }

    function _xlayerSpUsdc_morphoUsdc_depositKey() internal view returns (bytes32) {
        return xlayer_spUSDCPAU_controller.erc4626_getDepositRateLimitKey(XLayer.MORPHO_VAULT_V2_USDC, XLayer.USDC);
    }

    function _xlayerSpUsdc_morphoUsdc_withdrawKey() internal view returns (bytes32) {
        return xlayer_spUSDCPAU_controller.erc4626_getWithdrawRateLimitKey(XLayer.MORPHO_VAULT_V2_USDC);
    }

    function _xlayerSpUsdc_cctp_toCctpKey() internal view returns (bytes32) {
        return xlayer_spUSDCPAU_controller.cctp_toCCTPRateLimitKey();
    }

    function _xlayerSpUsdc_cctp_toEthereumKey() internal view returns (bytes32) {
        return xlayer_spUSDCPAU_controller.cctp_getToDomainRateLimitKey(CCTPForwarder.DOMAIN_ID_CIRCLE_ETHEREUM);
    }

    function _recordForkTimestamps() internal {
        for (uint256 i; i < allChains.length; ++i) {
            chainData[allChains[i]].domain.selectFork();

            forkTimestamp[allChains[i]] = block.timestamp;
        }

        chainData[ChainIdUtils.Ethereum()].domain.selectFork();
    }

    // Parallel tests share the fork environments, so a fork switch can pick up a timestamp warped by another test.
    function _warpToForkBlock(uint256 chainId) internal {
        vm.warp(forkTimestamp[chainId]);
    }

}

contract SparkEthereum_20261217_SparklendTests is SparklendTests {

    constructor() {
        _spellId   = 20261217;
        _blockDate = 1796985000;  // Dec-11-2026 10:30:00 AM +UTC
    }

    function setUp() public override {
        super.setUp();

        chainData[ChainIdUtils.ArbitrumOne()].payload = 0x4089147BD31b837d9161325B38DB9793DE1f987c;
        chainData[ChainIdUtils.Base()].payload        = 0x7cDcea5BaDdD6433f288bE318a66D87FAb6e7704;
        chainData[ChainIdUtils.Ethereum()].payload    = 0x105D08cd93F31eCeC6F60B22D37EF9b56125307f;
        chainData[ChainIdUtils.XLayer()].payload      = 0x3A70D54cdCc916A022b603C9D455b29511883987;
    }

    /**********************************************************************************************/
    /*** Item 7.1: stablecoin borrow cap automator configurations                               ***/
    /**********************************************************************************************/

    function test_ETHEREUM_sparkLend_usdcCapAutomator() external onChain(ChainIdUtils.Ethereum()) {
        _assertSupplyCapConfigNotSet(Ethereum.USDC);
        _assertBorrowCapConfigNotSet(Ethereum.USDC);

        _executeAllPayloadsAndBridges();

        _assertSupplyCapConfigNotSet(Ethereum.USDC);
        _assertBorrowCapConfig(Ethereum.USDC, uint48(ReserveConfiguration.MAX_VALID_BORROW_CAP), 5_000_000, 15 minutes);

        _testAutomatedCapsUpdate(Ethereum.USDC);
    }

    function test_ETHEREUM_sparkLend_daiCapAutomator() external onChain(ChainIdUtils.Ethereum()) {
        _assertSupplyCapConfigNotSet(Ethereum.DAI);
        _assertBorrowCapConfigNotSet(Ethereum.DAI);

        _executeAllPayloadsAndBridges();

        _assertSupplyCapConfigNotSet(Ethereum.DAI);
        _assertBorrowCapConfig(Ethereum.DAI, uint48(ReserveConfiguration.MAX_VALID_BORROW_CAP), 5_000_000, 15 minutes);

        _testAutomatedCapsUpdate(Ethereum.DAI);
    }

    function test_ETHEREUM_sparkLend_rlusdCapAutomator() external onChain(ChainIdUtils.Ethereum()) {
        _assertSupplyCapConfigNotSet(Ethereum.RLUSD);
        _assertBorrowCapConfigNotSet(Ethereum.RLUSD);

        _executeAllPayloadsAndBridges();

        _assertSupplyCapConfigNotSet(Ethereum.RLUSD);
        _assertBorrowCapConfig(Ethereum.RLUSD, uint48(ReserveConfiguration.MAX_VALID_BORROW_CAP), 5_000_000, 15 minutes);

        _testAutomatedCapsUpdate(Ethereum.RLUSD);
    }

    function test_ETHEREUM_sparkLend_pyusdCapAutomator() external onChain(ChainIdUtils.Ethereum()) {
        _assertSupplyCapConfigNotSet(Ethereum.PYUSD);
        _assertBorrowCapConfigNotSet(Ethereum.PYUSD);

        _executeAllPayloadsAndBridges();

        _assertSupplyCapConfigNotSet(Ethereum.PYUSD);
        _assertBorrowCapConfig(Ethereum.PYUSD, uint48(ReserveConfiguration.MAX_VALID_BORROW_CAP), 5_000_000, 15 minutes);

        _testAutomatedCapsUpdate(Ethereum.PYUSD);
    }

    function test_ETHEREUM_sparkLend_usdtCapAutomator() external onChain(ChainIdUtils.Ethereum()) {
        _assertSupplyCapConfigNotSet(Ethereum.USDT);
        _assertBorrowCapConfigNotSet(Ethereum.USDT);

        _executeAllPayloadsAndBridges();

        _assertSupplyCapConfigNotSet(Ethereum.USDT);
        _assertBorrowCapConfig(Ethereum.USDT, uint48(ReserveConfiguration.MAX_VALID_BORROW_CAP), 25_000_000, 15 minutes);

        _testAutomatedCapsUpdate(Ethereum.USDT);
    }

    function test_ETHEREUM_sparkLend_usdsCapAutomator() external onChain(ChainIdUtils.Ethereum()) {
        _assertSupplyCapConfigNotSet(Ethereum.USDS);
        _assertBorrowCapConfigNotSet(Ethereum.USDS);

        _executeAllPayloadsAndBridges();

        _assertSupplyCapConfigNotSet(Ethereum.USDS);
        _assertBorrowCapConfig(Ethereum.USDS, uint48(ReserveConfiguration.MAX_VALID_BORROW_CAP), 25_000_000, 15 minutes);

        _testAutomatedCapsUpdate(Ethereum.USDS);
    }

    /**********************************************************************************************/
    /*** Item 7.2: non-stablecoin cap automator configurations                                  ***/
    /**********************************************************************************************/

    function test_ETHEREUM_sparkLend_wethCapAutomator() external onChain(ChainIdUtils.Ethereum()) {
        _assertSupplyCapConfig(Ethereum.WETH, uint48(ReserveConfiguration.MAX_VALID_SUPPLY_CAP), 100_000, 4 hours);
        _assertBorrowCapConfig(Ethereum.WETH, uint48(ReserveConfiguration.MAX_VALID_BORROW_CAP), 10_000,  4 hours);

        _executeAllPayloadsAndBridges();

        _assertSupplyCapConfig(Ethereum.WETH, uint48(ReserveConfiguration.MAX_VALID_SUPPLY_CAP), 25_000, 1 hours);
        _assertBorrowCapConfig(Ethereum.WETH, uint48(ReserveConfiguration.MAX_VALID_BORROW_CAP), 10_000, 1 hours);

        _testAutomatedCapsUpdate(Ethereum.WETH);
    }

    function test_ETHEREUM_sparkLend_wstethCapAutomator() external onChain(ChainIdUtils.Ethereum()) {
        _assertSupplyCapConfig(Ethereum.WSTETH, uint48(ReserveConfiguration.MAX_VALID_SUPPLY_CAP), 50_000, 4 hours);
        _assertBorrowCapConfig(Ethereum.WSTETH, 1, 1, 12 hours);

        _executeAllPayloadsAndBridges();

        _assertSupplyCapConfig(Ethereum.WSTETH, uint48(ReserveConfiguration.MAX_VALID_SUPPLY_CAP), 20_000, 1 hours);
        _assertBorrowCapConfig(Ethereum.WSTETH, 1, 1, 12 hours);  // Unchanged

        _testAutomatedCapsUpdate(Ethereum.WSTETH);
    }

    function test_ETHEREUM_sparkLend_weethCapAutomator() external onChain(ChainIdUtils.Ethereum()) {
        _assertSupplyCapConfig(Ethereum.WEETH, 500_000, 10_000, 4 hours);
        _assertBorrowCapConfigNotSet(Ethereum.WEETH);

        _executeAllPayloadsAndBridges();

        _assertSupplyCapConfig(Ethereum.WEETH, uint48(ReserveConfiguration.MAX_VALID_SUPPLY_CAP), 2_500, 1 hours);
        _assertBorrowCapConfigNotSet(Ethereum.WEETH);

        _testAutomatedCapsUpdate(Ethereum.WEETH);
    }

    function test_ETHEREUM_sparkLend_cbbtcCapAutomator() external onChain(ChainIdUtils.Ethereum()) {
        _assertSupplyCapConfig(Ethereum.CBBTC, 50_000, 500, 4 hours);
        _assertBorrowCapConfig(Ethereum.CBBTC, 50_000, 100, 4 hours);

        _executeAllPayloadsAndBridges();

        _assertSupplyCapConfig(Ethereum.CBBTC, uint48(ReserveConfiguration.MAX_VALID_SUPPLY_CAP), 250, 1 hours);
        _assertBorrowCapConfig(Ethereum.CBBTC, uint48(ReserveConfiguration.MAX_VALID_BORROW_CAP), 50,  1 hours);

        _testAutomatedCapsUpdate(Ethereum.CBBTC);
    }

    function test_ETHEREUM_sparkLend_wbtcCapAutomator() external onChain(ChainIdUtils.Ethereum()) {
        _assertSupplyCapConfig(Ethereum.WBTC, 50_000, 500, 4 hours);
        _assertBorrowCapConfig(Ethereum.WBTC, 50_000, 100, 4 hours);

        _executeAllPayloadsAndBridges();

        _assertSupplyCapConfig(Ethereum.WBTC, uint48(ReserveConfiguration.MAX_VALID_SUPPLY_CAP), 250, 1 hours);
        _assertBorrowCapConfig(Ethereum.WBTC, 50_000, 100, 4 hours);  // Unchanged

        _testAutomatedCapsUpdate(Ethereum.WBTC);
    }

}

contract SparkEthereum_20261217_SpellTests is SpellTests {

    uint256 internal constant SPARK_FOUNDATION_GRANT_AMOUNT       = 865_000e18;
    uint256 internal constant SPARK_ASSET_FOUNDATION_GRANT_AMOUNT = 45_000e18;

    uint256 internal constant SPK_BURN_AMOUNT = 203_814_464.427426847666843817e18;

    constructor() {
        _spellId   = 20261217;
        _blockDate = 1796985000;  // Dec-11-2026 10:30:00 AM +UTC
    }

    function setUp() public override {
        super.setUp();

        chainData[ChainIdUtils.ArbitrumOne()].payload = 0x4089147BD31b837d9161325B38DB9793DE1f987c;
        chainData[ChainIdUtils.Base()].payload        = 0x7cDcea5BaDdD6433f288bE318a66D87FAb6e7704;
        chainData[ChainIdUtils.Ethereum()].payload    = 0x105D08cd93F31eCeC6F60B22D37EF9b56125307f;
        chainData[ChainIdUtils.XLayer()].payload      = 0x3A70D54cdCc916A022b603C9D455b29511883987;
    }

    function test_ETHEREUM_sparkTreasury_grants() external onChain(ChainIdUtils.Ethereum()) {
        IERC20 usds = IERC20(Ethereum.USDS);

        uint256 sparkProxyBalanceBefore      = usds.balanceOf(Ethereum.SPARK_PROXY);
        uint256 foundationBalanceBefore      = usds.balanceOf(Ethereum.SPARK_FOUNDATION_MULTISIG);
        uint256 assetFoundationBalanceBefore = usds.balanceOf(Ethereum.SPARK_ASSET_FOUNDATION_MULTISIG);

        assertEq(sparkProxyBalanceBefore,      44_591_674.205806286854722044e18);
        assertEq(foundationBalanceBefore,      2_097_220.8122e18);
        assertEq(assetFoundationBalanceBefore, 290_000e18);

        _executeAllPayloadsAndBridges();

        assertEq(usds.balanceOf(Ethereum.SPARK_PROXY),                     sparkProxyBalanceBefore - SPARK_FOUNDATION_GRANT_AMOUNT - SPARK_ASSET_FOUNDATION_GRANT_AMOUNT);
        assertEq(usds.balanceOf(Ethereum.SPARK_FOUNDATION_MULTISIG),       foundationBalanceBefore + SPARK_FOUNDATION_GRANT_AMOUNT);
        assertEq(usds.balanceOf(Ethereum.SPARK_ASSET_FOUNDATION_MULTISIG), assetFoundationBalanceBefore + SPARK_ASSET_FOUNDATION_GRANT_AMOUNT);
    }

    function test_ETHEREUM_sparkTreasury_spkBurn() external onChain(ChainIdUtils.Ethereum()) {
        IERC20 spk = IERC20(Ethereum.SPK);

        uint256 sparkProxyBalanceBefore = spk.balanceOf(Ethereum.SPARK_PROXY);
        uint256 totalSupplyBefore       = spk.totalSupply();

        assertEq(sparkProxyBalanceBefore, 963_896_894.031688643709461778e18);
        assertEq(totalSupplyBefore,       9_991_613_906.814487773041861786e18);

        _executeAllPayloadsAndBridges();

        assertEq(spk.balanceOf(Ethereum.SPARK_PROXY), sparkProxyBalanceBefore - SPK_BURN_AMOUNT);
        assertEq(spk.totalSupply(),                   totalSupplyBefore - SPK_BURN_AMOUNT);
    }

}
