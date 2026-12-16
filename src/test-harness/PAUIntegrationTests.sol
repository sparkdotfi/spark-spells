// SPDX-License-Identifier: AGPL-3.0

pragma solidity ^0.8.0;

import { Arbitrum } from "spark-address-registry/Arbitrum.sol";
import { Base }     from "spark-address-registry/Base.sol";
import { Ethereum } from "spark-address-registry/Ethereum.sol";
import { XLayer }   from "spark-address-registry/XLayer.sol";

import { CCTPForwarder } from "xchain-helpers/forwarders/CCTPForwarder.sol";

import { ChainIdUtils } from "../libraries/ChainIdUtils.sol";

import { PAUE2EHelpers } from "./PAUE2EHelpers.sol";

/**
 * @notice One end-to-end test per PAU integration and spell phase.
 *
 *         Each test is named `test_<CHAIN>_<CONTROLLER>_<pre|post>_<FACET>_<INSTANCE>` after its label
 *         `<CONTROLLER>/<FACET>/<INSTANCE>` in the spell's `rate-limit-keys.json`, and asserts that it exercises exactly
 *         the keys the file gives that label. `script/rate_limit_keys.py coverage` checks that the tests and the file
 *         match one to one. When a spell onboards an integration, add its `post` test; when one is offboarded, remove
 *         its `post` test; in the next spell, `pre` follows.
 *
 *         Staged tests cover keys that are live before the integration can be used (e.g. the facet is not enabled yet,
 *         or the proxy lacks a role the spell grants): they assert the reason, and that the label's keys are live.
 */
abstract contract PAUIntegrationTests is PAUE2EHelpers {

    uint32 internal constant CCTP_DOMAIN_XLAYER = 37;

    uint32 internal constant LZ_EID_ARBITRUM = 30110;
    uint32 internal constant LZ_EID_ETHEREUM = 30101;
    uint32 internal constant LZ_EID_XLAYER   = 30274;

    address internal constant XLAYER_SPARK_BLUE_CHIP_USDC = 0xDb6C283f8026a2D1D69b90464011baFB0A1090F4;

    /**********************************************************************************************/
    /*** Ethereum: SLL PAU                                                                      ***/
    /**********************************************************************************************/

    function test_ETHEREUM_SLL_PAU_pre_SWAP_ASSET_USDS_USDT_SPUSDT_PAU() external preExecution(ChainIdUtils.Ethereum()) {
        _assertIntegrationNotEnabled(Ethereum.SLL_PAU_CONTROLLER, "SWAP_ASSET_FACET");
        _assertStagedKeys("SLL_PAU/SWAP_ASSET/USDS_USDT_SPUSDT_PAU");
    }

    function test_ETHEREUM_SLL_PAU_post_SWAP_ASSET_USDS_USDT_SPUSDT_PAU() external postExecution(ChainIdUtils.Ethereum()) {
        _e2eSwapAsset(
            "SLL_PAU/SWAP_ASSET/USDS_USDT_SPUSDT_PAU",
            Ethereum.SLL_PAU_CONTROLLER,
            Ethereum.SPUSDT_PAU_CONTROLLER,
            Ethereum.USDS,
            Ethereum.USDT,
            1_000_000e18
        );
    }

    /**********************************************************************************************/
    /*** Ethereum: spUSDC PAU                                                                   ***/
    /**********************************************************************************************/

    function test_ETHEREUM_SPUSDC_PAU_pre_CCTP_XLAYER() external preExecution(ChainIdUtils.Ethereum()) {
        _e2eCCTP("SPUSDC_PAU/CCTP/XLAYER", Ethereum.SPUSDC_PAU_CONTROLLER, CCTP_DOMAIN_XLAYER, 1_000_000e6);
    }

    function test_ETHEREUM_SPUSDC_PAU_post_CCTP_XLAYER() external postExecution(ChainIdUtils.Ethereum()) {
        _e2eCCTP("SPUSDC_PAU/CCTP/XLAYER", Ethereum.SPUSDC_PAU_CONTROLLER, CCTP_DOMAIN_XLAYER, 1_000_000e6);
    }

    function test_ETHEREUM_SPUSDC_PAU_pre_ERC4626_SUSDC() external preExecution(ChainIdUtils.Ethereum()) {
        _e2eERC4626("SPUSDC_PAU/ERC4626/SUSDC", Ethereum.SPUSDC_PAU_CONTROLLER, Ethereum.SUSDC, 1_000_000e6);
    }

    function test_ETHEREUM_SPUSDC_PAU_post_ERC4626_SUSDC() external postExecution(ChainIdUtils.Ethereum()) {
        _e2eERC4626("SPUSDC_PAU/ERC4626/SUSDC", Ethereum.SPUSDC_PAU_CONTROLLER, Ethereum.SUSDC, 1_000_000e6);
    }

    /**********************************************************************************************/
    /*** Ethereum: spUSDT PAU                                                                   ***/
    /**********************************************************************************************/

    function test_ETHEREUM_SPUSDT_PAU_pre_ERC4626_SUSDS() external preExecution(ChainIdUtils.Ethereum()) {
        _e2eERC4626("SPUSDT_PAU/ERC4626/SUSDS", Ethereum.SPUSDT_PAU_CONTROLLER, Ethereum.SUSDS, 1_000_000e18);
    }

    function test_ETHEREUM_SPUSDT_PAU_post_ERC4626_SUSDS() external postExecution(ChainIdUtils.Ethereum()) {
        _e2eERC4626("SPUSDT_PAU/ERC4626/SUSDS", Ethereum.SPUSDT_PAU_CONTROLLER, Ethereum.SUSDS, 1_000_000e18);
    }

    function test_ETHEREUM_SPUSDT_PAU_pre_LAYER_ZERO_USDT0_ARBITRUM() external preExecution(ChainIdUtils.Ethereum()) {
        _assertIntegrationNotEnabled(Ethereum.SPUSDT_PAU_CONTROLLER, "LAYER_ZERO_FACET");
        _assertStagedKeys("SPUSDT_PAU/LAYER_ZERO/USDT0_ARBITRUM");
    }

    function test_ETHEREUM_SPUSDT_PAU_post_LAYER_ZERO_USDT0_ARBITRUM() external postExecution(ChainIdUtils.Ethereum()) {
        _e2eLayerZero("SPUSDT_PAU/LAYER_ZERO/USDT0_ARBITRUM", Ethereum.SPUSDT_PAU_CONTROLLER, Ethereum.USDT_OFT, LZ_EID_ARBITRUM, 1_000_000e6);
    }

    function test_ETHEREUM_SPUSDT_PAU_pre_LAYER_ZERO_USDT0_XLAYER() external preExecution(ChainIdUtils.Ethereum()) {
        _assertIntegrationNotEnabled(Ethereum.SPUSDT_PAU_CONTROLLER, "LAYER_ZERO_FACET");
        _assertStagedKeys("SPUSDT_PAU/LAYER_ZERO/USDT0_XLAYER");
    }

    function test_ETHEREUM_SPUSDT_PAU_post_LAYER_ZERO_USDT0_XLAYER() external postExecution(ChainIdUtils.Ethereum()) {
        _e2eLayerZero("SPUSDT_PAU/LAYER_ZERO/USDT0_XLAYER", Ethereum.SPUSDT_PAU_CONTROLLER, Ethereum.USDT_OFT, LZ_EID_XLAYER, 1_000_000e6);
    }

    function test_ETHEREUM_SPUSDT_PAU_pre_SPARK_VAULT_SPUSDT() external preExecution(ChainIdUtils.Ethereum()) {
        _assertSparkVaultTakerNotGranted(Ethereum.SPUSDT_PAU_CONTROLLER, Ethereum.SPARK_VAULT_V2_SPUSDT);
        _assertStagedKeys("SPUSDT_PAU/SPARK_VAULT/SPUSDT");
    }

    function test_ETHEREUM_SPUSDT_PAU_post_SPARK_VAULT_SPUSDT() external postExecution(ChainIdUtils.Ethereum()) {
        _e2eSparkVaultTake("SPUSDT_PAU/SPARK_VAULT/SPUSDT", Ethereum.SPUSDT_PAU_CONTROLLER, Ethereum.SPARK_VAULT_V2_SPUSDT, 1_000_000e6);
    }

    function test_ETHEREUM_SPUSDT_PAU_pre_TRANSFER_ASSET_USDT_SPUSDT() external preExecution(ChainIdUtils.Ethereum()) {
        _e2eTransferAsset(
            "SPUSDT_PAU/TRANSFER_ASSET/USDT_SPUSDT", Ethereum.SPUSDT_PAU_CONTROLLER, Ethereum.USDT, Ethereum.SPARK_VAULT_V2_SPUSDT, 1_000_000e6
        );
    }

    function test_ETHEREUM_SPUSDT_PAU_post_TRANSFER_ASSET_USDT_SPUSDT() external postExecution(ChainIdUtils.Ethereum()) {
        _e2eTransferAsset(
            "SPUSDT_PAU/TRANSFER_ASSET/USDT_SPUSDT", Ethereum.SPUSDT_PAU_CONTROLLER, Ethereum.USDT, Ethereum.SPARK_VAULT_V2_SPUSDT, 1_000_000e6
        );
    }

    /**********************************************************************************************/
    /*** Base: SLL PAU                                                                          ***/
    /**********************************************************************************************/

    function test_BASE_SLL_PAU_pre_CCTP_ETHEREUM() external preExecution(ChainIdUtils.Base()) {
        _e2eCCTP("SLL_PAU/CCTP/ETHEREUM", Base.PAU_CONTROLLER, CCTPForwarder.DOMAIN_ID_CIRCLE_ETHEREUM, 1_000_000e6);
    }

    function test_BASE_SLL_PAU_post_CCTP_ETHEREUM() external postExecution(ChainIdUtils.Base()) {
        _e2eCCTP("SLL_PAU/CCTP/ETHEREUM", Base.PAU_CONTROLLER, CCTPForwarder.DOMAIN_ID_CIRCLE_ETHEREUM, 1_000_000e6);
    }

    /**********************************************************************************************/
    /*** Arbitrum: SLL PAU                                                                      ***/
    /**********************************************************************************************/

    function test_ARBITRUM_SLL_PAU_pre_CCTP_ETHEREUM() external preExecution(ChainIdUtils.ArbitrumOne()) {
        _e2eCCTP("SLL_PAU/CCTP/ETHEREUM", Arbitrum.PAU_CONTROLLER, CCTPForwarder.DOMAIN_ID_CIRCLE_ETHEREUM, 1_000_000e6);
    }

    function test_ARBITRUM_SLL_PAU_post_CCTP_ETHEREUM() external postExecution(ChainIdUtils.ArbitrumOne()) {
        _e2eCCTP("SLL_PAU/CCTP/ETHEREUM", Arbitrum.PAU_CONTROLLER, CCTPForwarder.DOMAIN_ID_CIRCLE_ETHEREUM, 1_000_000e6);
    }

    /**********************************************************************************************/
    /*** Arbitrum: spUSDT PAU                                                                   ***/
    /**********************************************************************************************/

    function test_ARBITRUM_SPUSDT_PAU_pre_LAYER_ZERO_USDT0_ETHEREUM() external preExecution(ChainIdUtils.ArbitrumOne()) {
        _e2eLayerZero("SPUSDT_PAU/LAYER_ZERO/USDT0_ETHEREUM", Arbitrum.SPUSDT_PAU_CONTROLLER, Arbitrum.USDT_OFT, LZ_EID_ETHEREUM, 1_000_000e6);
    }

    function test_ARBITRUM_SPUSDT_PAU_post_LAYER_ZERO_USDT0_ETHEREUM() external postExecution(ChainIdUtils.ArbitrumOne()) {
        _e2eLayerZero("SPUSDT_PAU/LAYER_ZERO/USDT0_ETHEREUM", Arbitrum.SPUSDT_PAU_CONTROLLER, Arbitrum.USDT_OFT, LZ_EID_ETHEREUM, 1_000_000e6);
    }

    function test_ARBITRUM_SPUSDT_PAU_pre_SPARK_VAULT_SPUSDT() external preExecution(ChainIdUtils.ArbitrumOne()) {
        _assertSparkVaultTakerNotGranted(Arbitrum.SPUSDT_PAU_CONTROLLER, Arbitrum.SPARK_VAULT_V2_SPUSDT);
        _assertStagedKeys("SPUSDT_PAU/SPARK_VAULT/SPUSDT");
    }

    function test_ARBITRUM_SPUSDT_PAU_post_SPARK_VAULT_SPUSDT() external postExecution(ChainIdUtils.ArbitrumOne()) {
        _e2eSparkVaultTake("SPUSDT_PAU/SPARK_VAULT/SPUSDT", Arbitrum.SPUSDT_PAU_CONTROLLER, Arbitrum.SPARK_VAULT_V2_SPUSDT, 1_000_000e6);
    }

    function test_ARBITRUM_SPUSDT_PAU_pre_TRANSFER_ASSET_USDT0_SPUSDT() external preExecution(ChainIdUtils.ArbitrumOne()) {
        _e2eTransferAsset(
            "SPUSDT_PAU/TRANSFER_ASSET/USDT0_SPUSDT", Arbitrum.SPUSDT_PAU_CONTROLLER, Arbitrum.USDT0, Arbitrum.SPARK_VAULT_V2_SPUSDT, 1_000_000e6
        );
    }

    function test_ARBITRUM_SPUSDT_PAU_post_TRANSFER_ASSET_USDT0_SPUSDT() external postExecution(ChainIdUtils.ArbitrumOne()) {
        _e2eTransferAsset(
            "SPUSDT_PAU/TRANSFER_ASSET/USDT0_SPUSDT", Arbitrum.SPUSDT_PAU_CONTROLLER, Arbitrum.USDT0, Arbitrum.SPARK_VAULT_V2_SPUSDT, 1_000_000e6
        );
    }

    /**********************************************************************************************/
    /*** XLayer: spUSDC PAU                                                                     ***/
    /**********************************************************************************************/

    function test_XLAYER_SPUSDC_PAU_pre_CCTP_ETHEREUM() external preExecution(ChainIdUtils.XLayer()) {
        _e2eCCTP("SPUSDC_PAU/CCTP/ETHEREUM", XLayer.SPUSDC_PAU_CONTROLLER, CCTPForwarder.DOMAIN_ID_CIRCLE_ETHEREUM, 1_000_000e6);
    }

    function test_XLAYER_SPUSDC_PAU_post_CCTP_ETHEREUM() external postExecution(ChainIdUtils.XLayer()) {
        _e2eCCTP("SPUSDC_PAU/CCTP/ETHEREUM", XLayer.SPUSDC_PAU_CONTROLLER, CCTPForwarder.DOMAIN_ID_CIRCLE_ETHEREUM, 1_000_000e6);
    }

    function test_XLAYER_SPUSDC_PAU_pre_ERC4626_SPARK_BLUE_CHIP_USDC() external preExecution(ChainIdUtils.XLayer()) {
        _e2eERC4626("SPUSDC_PAU/ERC4626/SPARK_BLUE_CHIP_USDC", XLayer.SPUSDC_PAU_CONTROLLER, XLAYER_SPARK_BLUE_CHIP_USDC, 1_000_000e6);
    }

    function test_XLAYER_SPUSDC_PAU_post_ERC4626_SPARK_BLUE_CHIP_USDC() external postExecution(ChainIdUtils.XLayer()) {
        _e2eERC4626("SPUSDC_PAU/ERC4626/SPARK_BLUE_CHIP_USDC", XLayer.SPUSDC_PAU_CONTROLLER, XLAYER_SPARK_BLUE_CHIP_USDC, 1_000_000e6);
    }

    function test_XLAYER_SPUSDC_PAU_pre_SPARK_VAULT_SPUSDC() external preExecution(ChainIdUtils.XLayer()) {
        _e2eSparkVaultTake("SPUSDC_PAU/SPARK_VAULT/SPUSDC", XLayer.SPUSDC_PAU_CONTROLLER, XLayer.SPARK_VAULT_V2_SPUSDC, 1_000_000e6);
    }

    function test_XLAYER_SPUSDC_PAU_post_SPARK_VAULT_SPUSDC() external postExecution(ChainIdUtils.XLayer()) {
        _e2eSparkVaultTake("SPUSDC_PAU/SPARK_VAULT/SPUSDC", XLayer.SPUSDC_PAU_CONTROLLER, XLayer.SPARK_VAULT_V2_SPUSDC, 1_000_000e6);
    }

    function test_XLAYER_SPUSDC_PAU_pre_TRANSFER_ASSET_USDC_SPUSDC() external preExecution(ChainIdUtils.XLayer()) {
        _e2eTransferAsset(
            "SPUSDC_PAU/TRANSFER_ASSET/USDC_SPUSDC", XLayer.SPUSDC_PAU_CONTROLLER, XLayer.USDC, XLayer.SPARK_VAULT_V2_SPUSDC, 1_000_000e6
        );
    }

    function test_XLAYER_SPUSDC_PAU_post_TRANSFER_ASSET_USDC_SPUSDC() external postExecution(ChainIdUtils.XLayer()) {
        _e2eTransferAsset(
            "SPUSDC_PAU/TRANSFER_ASSET/USDC_SPUSDC", XLayer.SPUSDC_PAU_CONTROLLER, XLayer.USDC, XLayer.SPARK_VAULT_V2_SPUSDC, 1_000_000e6
        );
    }

}
