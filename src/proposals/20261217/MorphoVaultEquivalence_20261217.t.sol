// SPDX-License-Identifier: AGPL-3.0
pragma solidity ^0.8.34;

import { Test } from "../../../lib/forge-std/src/Test.sol";

import { IERC20 } from "../../../lib/openzeppelin-contracts/contracts/token/ERC20/IERC20.sol";

import { Id, IMorpho, MarketParams } from "../../../lib/metamorpho/lib/morpho-blue/src/interfaces/IMorpho.sol";
import { MarketParamsLib }           from "../../../lib/metamorpho/lib/morpho-blue/src/libraries/MarketParamsLib.sol";

import { Ethereum } from "../../../lib/spark-address-registry/src/Ethereum.sol";
import { XLayer }   from "../../../lib/spark-address-registry/src/XLayer.sol";

interface IVaultV2Like {

    function abdicated(bytes4 selector) external view returns (bool);

    function absoluteCap(bytes32 id) external view returns (uint256);

    function adapterRegistry() external view returns (address);

    function adapters(uint256 index) external view returns (address);

    function adaptersLength() external view returns (uint256);

    function allocate(address adapter, bytes memory data, uint256 assets) external;

    function allocation(bytes32 id) external view returns (uint256);

    function asset() external view returns (address);

    function balanceOf(address account) external view returns (uint256);

    function convertToAssets(uint256 shares) external view returns (uint256);

    function curator() external view returns (address);

    function decimals() external view returns (uint8);

    function deposit(uint256 assets, address onBehalf) external returns (uint256);

    function forceDeallocate(address adapter, bytes memory data, uint256 assets, address onBehalf) external returns (uint256);

    function forceDeallocatePenalty(address adapter) external view returns (uint256);

    function isAdapter(address account) external view returns (bool);

    function isAllocator(address account) external view returns (bool);

    function isSentinel(address account) external view returns (bool);

    function liquidityAdapter() external view returns (address);

    function managementFee() external view returns (uint96);

    function managementFeeRecipient() external view returns (address);

    function maxRate() external view returns (uint64);

    function owner() external view returns (address);

    function performanceFee() external view returns (uint96);

    function performanceFeeRecipient() external view returns (address);

    function receiveAssetsGate() external view returns (address);

    function receiveSharesGate() external view returns (address);

    function relativeCap(bytes32 id) external view returns (uint256);

    function sendAssetsGate() external view returns (address);

    function sendSharesGate() external view returns (address);

    function timelock(bytes4 selector) external view returns (uint256);

    function totalAssets() external view returns (uint256);

    function virtualShares() external view returns (uint256);

    function withdraw(uint256 assets, address receiver, address onBehalf) external returns (uint256);

}

interface IVaultV2FactoryLike {

    function isVaultV2(address account) external view returns (bool);

}

interface IAdapterLike {

    function abdicated(bytes4 selector) external view returns (bool);

    function adaptiveCurveIrm() external view returns (address);

    function factory() external view returns (address);

    function morpho() external view returns (address);

    function skimRecipient() external view returns (address);

    function timelock(bytes4 selector) external view returns (uint256);

}

interface IAdapterFactoryLike {

    function isMorphoMarketV1AdapterV2(address account) external view returns (bool);

}

interface IAdapterRegistryLike {

    function isInRegistry(address account) external view returns (bool);

}

interface IOracleLike {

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

interface ISafeLike {

    function getOwners() external view returns (address[] memory);

    function getThreshold() external view returns (uint256);

}

/**
 * @notice Review aid for the December 17, 2026 spell (Items 3 and 6). Not part of the spell's own test suite.
 *         Proves, field by field, how the two Morpho Vault V2s onboarded by the spell compare with vaults that already
 *         hold funds in production:
 *           - Sentora x Spark PYUSD (Ethereum) against its sibling Sentora x Spark RLUSD (about 500M, the largest Vault V2
 *             on Ethereum), Sentora's own Paypal USD Main (about 320M, same asset), Steakhouse Prime USDC (about 100M)
 *             and Gauntlet USDC Prime (about 73M).
 *           - Spark Blue Chip USDT0 (X Layer) against its sibling Spark Blue Chip USDC (about 50M, the largest Vault V2
 *             on X Layer), Steakhouse USDC (about 11M) and Gauntlet USDC Earn (about 10M).
 *         A sibling comparison is exact: every field of the snapshot must be equal unless it is listed as a difference,
 *         and a listed difference must hold with the exact values on both sides, so a test fails both when an
 *         undeclared difference exists and when a declared one disappears.
 *         A comparison with a vault of another curator checks that the new vault is nowhere weaker (every timelock at
 *         least as long, nothing left open that the reference abdicated), with the exceptions listed.
 *         Reference vaults were ranked by TVL with the Morpho API on December 9, 2026.
 */
abstract contract MorphoVaultEquivalenceBase is Test {

    struct Field {
        string  name;
        bytes32 value;
    }

    struct Difference {
        string  name;
        bytes32 subject;
        bytes32 ref;
    }

    struct Deployment {
        address vault;
        address adapter;
        address vaultFactory;
        address adapterFactory;
    }

    address internal constant DEAD = address(0xdead);

    Difference[] internal differences;

    /**********************************************************************************************/
    /*** Snapshot                                                                               ***/
    /**********************************************************************************************/

    // Every timelocked function of VaultV2 (vault-v2/src/VaultV2.sol, functions calling `timelocked()`).
    function _vaultSelectors() internal pure returns (string[18] memory names, bytes4[18] memory selectors) {
        names[0]  = "setIsAllocator";             selectors[0]  = bytes4(keccak256("setIsAllocator(address,bool)"));
        names[1]  = "setReceiveSharesGate";       selectors[1]  = bytes4(keccak256("setReceiveSharesGate(address)"));
        names[2]  = "setSendSharesGate";          selectors[2]  = bytes4(keccak256("setSendSharesGate(address)"));
        names[3]  = "setReceiveAssetsGate";       selectors[3]  = bytes4(keccak256("setReceiveAssetsGate(address)"));
        names[4]  = "setSendAssetsGate";          selectors[4]  = bytes4(keccak256("setSendAssetsGate(address)"));
        names[5]  = "setAdapterRegistry";         selectors[5]  = bytes4(keccak256("setAdapterRegistry(address)"));
        names[6]  = "addAdapter";                 selectors[6]  = bytes4(keccak256("addAdapter(address)"));
        names[7]  = "removeAdapter";              selectors[7]  = bytes4(keccak256("removeAdapter(address)"));
        names[8]  = "increaseTimelock";           selectors[8]  = bytes4(keccak256("increaseTimelock(bytes4,uint256)"));
        names[9]  = "decreaseTimelock";           selectors[9]  = bytes4(keccak256("decreaseTimelock(bytes4,uint256)"));
        names[10] = "abdicate";                   selectors[10] = bytes4(keccak256("abdicate(bytes4)"));
        names[11] = "setPerformanceFee";          selectors[11] = bytes4(keccak256("setPerformanceFee(uint256)"));
        names[12] = "setManagementFee";           selectors[12] = bytes4(keccak256("setManagementFee(uint256)"));
        names[13] = "setPerformanceFeeRecipient"; selectors[13] = bytes4(keccak256("setPerformanceFeeRecipient(address)"));
        names[14] = "setManagementFeeRecipient";  selectors[14] = bytes4(keccak256("setManagementFeeRecipient(address)"));
        names[15] = "increaseAbsoluteCap";        selectors[15] = bytes4(keccak256("increaseAbsoluteCap(bytes,uint256)"));
        names[16] = "increaseRelativeCap";        selectors[16] = bytes4(keccak256("increaseRelativeCap(bytes,uint256)"));
        names[17] = "setForceDeallocatePenalty";  selectors[17] = bytes4(keccak256("setForceDeallocatePenalty(address,uint256)"));
    }

    // Every timelocked function of MorphoMarketV1AdapterV2.
    function _adapterSelectors() internal pure returns (string[5] memory names, bytes4[5] memory selectors) {
        names[0] = "increaseTimelock"; selectors[0] = bytes4(keccak256("increaseTimelock(bytes4,uint256)"));
        names[1] = "decreaseTimelock"; selectors[1] = bytes4(keccak256("decreaseTimelock(bytes4,uint256)"));
        names[2] = "abdicate";         selectors[2] = bytes4(keccak256("abdicate(bytes4)"));
        names[3] = "setSkimRecipient"; selectors[3] = bytes4(keccak256("setSkimRecipient(address)"));
        names[4] = "burnShares";       selectors[4] = bytes4(keccak256("burnShares(bytes32)"));
    }

    // Everything about a vault and its adapter that is not specific to its asset or its markets.
    function _snapshot(Deployment memory d) internal view returns (Field[] memory fields) {
        IVaultV2Like vault   = IVaultV2Like(d.vault);
        IAdapterLike adapter = IAdapterLike(d.adapter);

        fields = new Field[](80);

        uint256 n;

        fields[n++] = Field("vault.isVaultV2",                 _b(IVaultV2FactoryLike(d.vaultFactory).isVaultV2(d.vault)));
        fields[n++] = Field("vault.decimals",                  bytes32(uint256(vault.decimals())));
        fields[n++] = Field("vault.owner",                     _a(vault.owner()));
        fields[n++] = Field("vault.curator",                   _a(vault.curator()));
        fields[n++] = Field("vault.curator.threshold",         bytes32(ISafeLike(vault.curator()).getThreshold()));
        fields[n++] = Field("vault.curator.owners",            bytes32(ISafeLike(vault.curator()).getOwners().length));
        fields[n++] = Field("vault.receiveSharesGate",         _a(vault.receiveSharesGate()));
        fields[n++] = Field("vault.sendSharesGate",            _a(vault.sendSharesGate()));
        fields[n++] = Field("vault.receiveAssetsGate",         _a(vault.receiveAssetsGate()));
        fields[n++] = Field("vault.sendAssetsGate",            _a(vault.sendAssetsGate()));
        fields[n++] = Field("vault.adapterRegistry",           _a(vault.adapterRegistry()));
        fields[n++] = Field("vault.adaptersLength",            bytes32(vault.adaptersLength()));
        fields[n++] = Field("vault.adapters(0) is the adapter", _b(vault.adapters(0) == d.adapter));
        fields[n++] = Field("vault.liquidityAdapter is set",   _b(vault.liquidityAdapter() != address(0)));
        fields[n++] = Field("vault.performanceFee",            bytes32(uint256(vault.performanceFee())));
        fields[n++] = Field("vault.managementFee",             bytes32(uint256(vault.managementFee())));
        fields[n++] = Field("vault.performanceFeeRecipient",   _a(vault.performanceFeeRecipient()));
        fields[n++] = Field("vault.managementFeeRecipient",    _a(vault.managementFeeRecipient()));
        fields[n++] = Field("vault.maxRate",                   bytes32(uint256(vault.maxRate())));
        fields[n++] = Field("vault.forceDeallocatePenalty",    bytes32(vault.forceDeallocatePenalty(d.adapter)));
        fields[n++] = Field("vault.deadShares",                bytes32(vault.balanceOf(DEAD)));
        fields[n++] = Field("vault.deadDeposit >= 1 token",    _b(_deadDepositIsOneToken(vault)));
        fields[n++] = Field("vault.adapterCap.absolute",       bytes32(vault.absoluteCap(_adapterCapId(d.adapter))));
        fields[n++] = Field("vault.adapterCap.relative",       bytes32(vault.relativeCap(_adapterCapId(d.adapter))));

        ( string[18] memory vaultNames, bytes4[18] memory vaultSelectors ) = _vaultSelectors();

        for (uint256 i; i < vaultSelectors.length; ++i) {
            fields[n++] = Field(string.concat("vault.timelock.", vaultNames[i]),  bytes32(vault.timelock(vaultSelectors[i])));
            fields[n++] = Field(string.concat("vault.abdicated.", vaultNames[i]), _b(vault.abdicated(vaultSelectors[i])));
        }

        fields[n++] = Field("adapter.isInRegistry",              _b(IAdapterRegistryLike(vault.adapterRegistry()).isInRegistry(d.adapter)));
        fields[n++] = Field("adapter.isMorphoMarketV1AdapterV2", _b(IAdapterFactoryLike(d.adapterFactory).isMorphoMarketV1AdapterV2(d.adapter)));
        fields[n++] = Field("adapter.factory",                   _a(adapter.factory()));
        fields[n++] = Field("adapter.morpho",                    _a(adapter.morpho()));
        fields[n++] = Field("adapter.adaptiveCurveIrm",          _a(adapter.adaptiveCurveIrm()));
        fields[n++] = Field("adapter.skimRecipient",             _a(adapter.skimRecipient()));

        ( string[5] memory adapterNames, bytes4[5] memory adapterSelectors ) = _adapterSelectors();

        for (uint256 i; i < adapterSelectors.length; ++i) {
            fields[n++] = Field(string.concat("adapter.timelock.", adapterNames[i]),  bytes32(adapter.timelock(adapterSelectors[i])));
            fields[n++] = Field(string.concat("adapter.abdicated.", adapterNames[i]), _b(adapter.abdicated(adapterSelectors[i])));
        }

        assertEq(n, 76, "snapshot size");

        assembly { mstore(fields, n) }
    }

    /**********************************************************************************************/
    /*** Comparisons                                                                            ***/
    /**********************************************************************************************/

    function _expectDifference(string memory name, bytes32 subject, bytes32 ref) internal {
        differences.push(Difference(name, subject, ref));
    }

    // Every field is equal, except the declared differences, which must hold with exactly the declared values.
    function _assertEquivalent(Deployment memory subject, Deployment memory ref) internal view {
        Field[] memory subjectFields   = _snapshot(subject);
        Field[] memory refFields = _snapshot(ref);

        uint256 differencesFound;

        for (uint256 i; i < subjectFields.length; ++i) {
            ( bool declared, uint256 index ) = _findDifference(subjectFields[i].name);

            if (!declared) {
                assertEq(subjectFields[i].value, refFields[i].value, subjectFields[i].name);
                continue;
            }

            assertEq(subjectFields[i].value,   differences[index].subject,   string.concat("subject ",   subjectFields[i].name));
            assertEq(refFields[i].value, differences[index].ref, string.concat("reference ", subjectFields[i].name));

            assertNotEq(subjectFields[i].value, refFields[i].value, subjectFields[i].name);

            ++differencesFound;
        }

        assertEq(differencesFound, differences.length, "a declared difference names no field");
    }

    function _findDifference(string memory name) internal view returns (bool found, uint256 index) {
        for (uint256 i; i < differences.length; ++i) {
            if (keccak256(bytes(differences[i].name)) == keccak256(bytes(name))) return (true, i);
        }
    }

    // The subject is nowhere weaker than a vault of another curator: each timelock is at least as long, nothing the
    // ref abdicated is left open, no gate, registry or dead deposit is missing. `exceptions` lists the selectors
    // on which the reference is stricter; each must really be stricter there.
    function _assertNoWeakerThan(Deployment memory subject, Deployment memory ref, string[] memory exceptions) internal view {
        IVaultV2Like subjectVault   = IVaultV2Like(subject.vault);
        IVaultV2Like refVault = IVaultV2Like(ref.vault);

        ( string[18] memory names, bytes4[18] memory selectors ) = _vaultSelectors();

        uint256 exceptionsFound;

        for (uint256 i; i < selectors.length; ++i) {
            bool subjectAbdicated   = subjectVault.abdicated(selectors[i]);
            bool refAbdicated = refVault.abdicated(selectors[i]);

            // decreaseTimelock has no timelock of its own: a decrease waits for the timelock of the function it targets.
            bool noWeaker = subjectAbdicated || (
                !refAbdicated && subjectVault.timelock(selectors[i]) >= refVault.timelock(selectors[i])
            );

            if (_contains(exceptions, names[i])) {
                assertEq(noWeaker, false, string.concat("not an exception: ", names[i]));
                ++exceptionsFound;
            } else {
                assertEq(noWeaker, true, string.concat("weaker than the reference: ", names[i]));
            }
        }

        assertEq(exceptionsFound, exceptions.length, "an exception names no selector");

        // Same Morpho deployment underneath.
        assertEq(subjectVault.adapterRegistry(),                 refVault.adapterRegistry());
        assertEq(subjectVault.adaptersLength(),                  refVault.adaptersLength());
        assertEq(IAdapterLike(subject.adapter).factory(),          IAdapterLike(ref.adapter).factory());
        assertEq(IAdapterLike(subject.adapter).morpho(),           IAdapterLike(ref.adapter).morpho());
        assertEq(IAdapterLike(subject.adapter).adaptiveCurveIrm(), IAdapterLike(ref.adapter).adaptiveCurveIrm());

        assertEq(IAdapterRegistryLike(subjectVault.adapterRegistry()).isInRegistry(subject.adapter),     true);
        assertEq(IAdapterRegistryLike(refVault.adapterRegistry()).isInRegistry(ref.adapter), true);

        // No gates on either.
        assertEq(subjectVault.receiveSharesGate(), refVault.receiveSharesGate());
        assertEq(subjectVault.sendSharesGate(),    refVault.sendSharesGate());
        assertEq(subjectVault.receiveAssetsGate(), refVault.receiveAssetsGate());
        assertEq(subjectVault.sendAssetsGate(),    refVault.sendAssetsGate());

        assertEq(subjectVault.sendAssetsGate(), address(0));

        // Inflation protection is at least the reference's.
        assertGe(subjectVault.balanceOf(DEAD), refVault.balanceOf(DEAD));

        assertEq(_deadDepositIsOneToken(subjectVault), true);

        // The rate cap is no looser.
        assertGe(subjectVault.maxRate(), refVault.maxRate());
        assertEq(subjectVault.maxRate(), 63_419_583_967);  // 200% a year, the protocol maximum (MAX_MAX_RATE)
    }

    /**********************************************************************************************/
    /*** Markets and oracles                                                                    ***/
    /**********************************************************************************************/

    // The three ids an allocation to a Morpho Blue market is counted against.
    function _adapterCapId(address adapter) internal pure returns (bytes32) {
        return keccak256(abi.encode("this", adapter));
    }

    function _collateralCapId(address collateral) internal pure returns (bytes32) {
        return keccak256(abi.encode("collateralToken", collateral));
    }

    function _marketCapId(address adapter, MarketParams memory market) internal pure returns (bytes32) {
        return keccak256(abi.encode("this/marketParams", adapter, market));
    }

    function _assertCaps(
        Deployment memory   d,
        MarketParams memory market,
        uint256             collateralAbsoluteCap,
        uint256             marketAbsoluteCap,
        uint256             marketRelativeCap
    ) internal view {
        IVaultV2Like vault = IVaultV2Like(d.vault);

        assertEq(vault.absoluteCap(_collateralCapId(market.collateralToken)), collateralAbsoluteCap, "collateral absolute cap");
        assertEq(vault.relativeCap(_collateralCapId(market.collateralToken)), 1e18,                  "collateral relative cap");
        assertEq(vault.absoluteCap(_marketCapId(d.adapter, market)),          marketAbsoluteCap,     "market absolute cap");
        assertEq(vault.relativeCap(_marketCapId(d.adapter, market)),          marketRelativeCap,     "market relative cap");
    }

    function _assertMarketExists(address morpho, MarketParams memory market) internal view {
        MarketParams memory params = IMorpho(morpho).idToMarketParams(MarketParamsLib.id(market));

        assertEq(params.loanToken,       market.loanToken);
        assertEq(params.collateralToken, market.collateralToken);
        assertEq(params.oracle,          market.oracle);
        assertEq(params.irm,             market.irm);
        assertEq(params.lltv,            market.lltv);
    }

    function _deadSupplyShares(address morpho, MarketParams memory market) internal view returns (uint256) {
        return IMorpho(morpho).position(MarketParamsLib.id(market), DEAD).supplyShares;
    }

    function _assertOracleFeeds(
        address oracle,
        address baseVault,
        address baseFeed1,
        address baseFeed2,
        address quoteFeed1
    ) internal view {
        assertEq(IOracleLike(oracle).BASE_VAULT(),   baseVault,  "base vault");
        assertEq(IOracleLike(oracle).BASE_FEED_1(),  baseFeed1,  "base feed 1");
        assertEq(IOracleLike(oracle).BASE_FEED_2(),  baseFeed2,  "base feed 2");
        assertEq(IOracleLike(oracle).QUOTE_FEED_1(), quoteFeed1, "quote feed 1");
        assertEq(IOracleLike(oracle).QUOTE_FEED_2(), address(0), "quote feed 2");
        assertEq(IOracleLike(oracle).QUOTE_VAULT(),  address(0), "quote vault");
    }

    /**********************************************************************************************/
    /*** Utils                                                                                  ***/
    /**********************************************************************************************/

    function _deadDepositIsOneToken(IVaultV2Like vault) internal view returns (bool) {
        return vault.convertToAssets(vault.balanceOf(DEAD)) >= 10 ** IERC20Decimals(vault.asset()).decimals();
    }

    function _contains(string[] memory list, string memory item) internal pure returns (bool) {
        for (uint256 i; i < list.length; ++i) {
            if (keccak256(bytes(list[i])) == keccak256(bytes(item))) return true;
        }

        return false;
    }

    function _a(address value) internal pure returns (bytes32) {
        return bytes32(uint256(uint160(value)));
    }

    function _b(bool value) internal pure returns (bytes32) {
        return bytes32(uint256(value ? 1 : 0));
    }

    function _list(string memory a) internal pure returns (string[] memory list) {
        list    = new string[](1);
        list[0] = a;
    }

    function _list(string memory a, string memory b) internal pure returns (string[] memory list) {
        list    = new string[](2);
        list[0] = a;
        list[1] = b;
    }

}

interface IERC20Decimals {

    function decimals() external view returns (uint8);

}

/**************************************************************************************************/
/*** Ethereum - Item 6: Sentora x Spark PYUSD                                                   ***/
/**************************************************************************************************/

contract SentoraPyusdVaultEquivalence_20261217 is MorphoVaultEquivalenceBase {

    // Subject.
    address internal constant PYUSD_VAULT         = 0x5c0896de1d85AeEb77731f16f2cAfB3133947316;
    address internal constant PYUSD_VAULT_ADAPTER = 0xD26d92b91DeD5944D78AFFC037ea21eB5b383429;

    // References, with the TVL the Morpho API reported on December 9, 2026.
    address internal constant RLUSD_VAULT_ADAPTER             = 0x743C8eb5dE31E41dEF9048DA268EBd036567cd4e;  // Sentora x Spark RLUSD, 500.0M
    address internal constant PAYPAL_USD_MAIN_VAULT           = 0xb576765fB15505433aF24FEe2c0325895C559FB2;  // Sentora, PYUSD, 319.8M
    address internal constant PAYPAL_USD_MAIN_ADAPTER         = 0xc2A11ba52aD80124cCC60774c881f93738f334d4;
    address internal constant STEAKHOUSE_PRIME_USDC_VAULT     = 0xbeef088055857739C12CD3765F20b7679Def0f51;  // 101.0M
    address internal constant STEAKHOUSE_PRIME_USDC_ADAPTER   = 0x2b9681015A1FA2225D1FC8ae40538d3D64C58290;
    address internal constant GAUNTLET_USDC_PRIME_VAULT       = 0x8c106EEDAd96553e64287A5A6839c3Cc78afA3D0;  // 72.8M
    address internal constant GAUNTLET_USDC_PRIME_ADAPTER     = 0xDF62f57Ea333a842Db200d4892c90F98204fa22F;
    address internal constant SPARK_USDT_VAULT_ADAPTER        = 0xEF4cB7e87f212F128f0b24cf35861E52B3C78A6a;  // Spark Blue Chip USDT Vault, 0.5M

    // Role holders.
    address internal constant SENTORA_SAFE      = 0x9e396dE3312D373b87F9BD8763fb48184b42aac0;
    address internal constant SENTORA_ALLOCATOR = 0xC4Ba4e822C420452fe2BAB93211208D3CcBd79D3;
    address internal constant SOTER_SENTINEL_2  = 0xb5bFd4883256089Dc58D962b80ab7068e71E7c80;
    address internal constant SPARK_SENTINEL    = 0x50c770E6dC6CfdEE33509273FA9a215bfAffF9B2;
    address internal constant VAULT_DEPLOYER    = 0x95293975f62eBa19CE873BcDE0f21de2Cc32f16a;

    // Sentora allocator of Paypal USD Main and Sentora RLUSD Main only.
    address internal constant SENTORA_ALLOCATOR_2 = 0x13DE0cEE0B83562CBfD46682e10FfA4E3c5090e1;

    // Oracles of the subject's four markets.
    address internal constant WETH_PYUSD_ORACLE  = 0x727c2B72d9723a3cd053962d5bB2bffcA2F9a54d;
    address internal constant WBTC_PYUSD_ORACLE  = 0x09dbf9502d43445b33883837a51D06Fc9B9CdEC4;
    address internal constant CBBTC_PYUSD_ORACLE = 0xA6D6950c9F177F1De7f7757FB33539e3Ec60182a;
    address internal constant WEETH_PYUSD_ORACLE = 0xa3A7A3ceFee206f9d7Fe00eC3C83324ED4228411;

    // Oracles of the same collaterals in production: Paypal USD Main's four markets and the RLUSD vault's only market.
    address internal constant PAYPAL_WETH_ORACLE  = 0x1FcB6213410b0a97496189ab704A014af4FDbEBc;
    address internal constant PAYPAL_WBTC_ORACLE  = 0x4124b5Cb815A21E26fF86c8A6A0A074c7fa2Dd1D;
    address internal constant PAYPAL_CBBTC_ORACLE = 0x7681692A9F228fd7dAc0679238D467729Af4E9ca;
    address internal constant PAYPAL_WEETH_ORACLE = 0x221898dA0890Fc5fb6c890Fcdc051FA97946eE11;
    address internal constant RLUSD_WBTC_ORACLE   = 0xF58725eb213161E9054C97F970DC80b2d0327E8d;
    address internal constant SPARK_USDT_CBBTC_ORACLE = 0x0E053750DFA4E809E5f7b119832C799c2aA138ac;

    // Price feeds.
    address internal constant CHAINLINK_ETH_USD     = 0x5f4eC3Df9cbd43714FE2740f5E3616155c5b8419;
    address internal constant CHAINLINK_ETH_USD_SVR = 0xc0053f3FBcCD593758258334Dfce24C2A9A673aD;
    address internal constant CHAINLINK_BTC_USD     = 0xF4030086522a5bEEa4988F8cA5B36dbC97BeE88c;
    address internal constant CHAINLINK_WBTC_BTC    = 0xfdFD9C85aD200c506Cf9e21F1FD8dd01932FBB23;
    address internal constant CHAINLINK_CBBTC_USD   = 0x2665701293fCbEB223D11A08D826563EDcCE423A;
    address internal constant CHAINLINK_WEETH_ETH   = 0x5c9C449BbC9a6075A2c061dF312a35fd1E05fF22;
    address internal constant CHAINLINK_PYUSD_USD   = 0x8f1dF6D7F2db73eECE86a18b4381F4707b918FB1;
    address internal constant CHAINLINK_RLUSD_USD   = 0x26C46B7aD0012cA71F2298ada567dC9Af14E7f2A;
    address internal constant WEETH_RATE_FEED       = 0x4270E1817576bbA4b640466bE79A408Ef128F828;  // "weETH/ETH exchange rate": weETH.getRate()
    address internal constant DUMMY_FEED_12         = 0xc3866d726C204C0836E0677A31973c649888973D;  // "Dummy feed with 12 decimals": constant 1e12

    Deployment internal pyusd = Deployment({
        vault          : PYUSD_VAULT,
        adapter        : PYUSD_VAULT_ADAPTER,
        vaultFactory   : Ethereum.MORPHO_VAULT_V2_FACTORY,
        adapterFactory : Ethereum.MORPHO_MARKET_V1_ADAPTER_V2_FACTORY
    });

    Deployment internal rlusd = Deployment({
        vault          : Ethereum.SENTORA_RLUSD_MORPHO_VAULT_V2,
        adapter        : RLUSD_VAULT_ADAPTER,
        vaultFactory   : Ethereum.MORPHO_VAULT_V2_FACTORY,
        adapterFactory : Ethereum.MORPHO_MARKET_V1_ADAPTER_V2_FACTORY
    });

    function setUp() public {
        vm.createSelectFork(vm.envString("MAINNET_RPC_URL"), 26_593_950);  // Dec-09-2026
    }

    /**********************************************************************************************/
    /*** Sibling: Sentora x Spark RLUSD                                                         ***/
    /**********************************************************************************************/

    function test_ETHEREUM_sentoraPyusdVault_equivalentToSentoraRlusdVault() external {
        // 1. The adapter's burnShares timelock is 3 days, 7 days on the RLUSD vault (stated in the forum post).
        //    burnShares writes off the adapter's position in a market, realizing a loss for the vault.
        _expectDifference("adapter.timelock.burnShares", bytes32(uint256(3 days)), bytes32(uint256(7 days)));

        // 2. The dead deposit is 1 PYUSD. The RLUSD vault's is 1e9 wei of RLUSD (0.000000001 RLUSD): RLUSD has 18
        //    decimals, so its vault has one virtual share per wei and 1e9 shares are worth 1e9 wei.
        _expectDifference("vault.deadShares",             bytes32(uint256(1e18)), bytes32(uint256(1e9)));
        _expectDifference("vault.deadDeposit >= 1 token", _b(true),               _b(false));

        _assertEquivalent(pyusd, rlusd);

        // Same curator Safe, same owner, same fee recipient (asserted equal above); spelled out here.
        assertEq(IVaultV2Like(PYUSD_VAULT).owner(),   Ethereum.SPARK_PROXY);
        assertEq(IVaultV2Like(PYUSD_VAULT).curator(), IVaultV2Like(rlusd.vault).curator());

        assertEq(IVaultV2Like(PYUSD_VAULT).virtualShares(), 1e12);  // 18 - 6 decimals
        assertEq(IVaultV2Like(rlusd.vault).virtualShares(), 1);     // 18 - 18 decimals
    }

    function test_ETHEREUM_sentoraPyusdVault_rolesComparedToSentoraRlusdVault() external view {
        IVaultV2Like subject   = IVaultV2Like(PYUSD_VAULT);
        IVaultV2Like ref = IVaultV2Like(rlusd.vault);

        address[10] memory accounts = [
            SENTORA_SAFE,
            SENTORA_ALLOCATOR,
            SENTORA_ALLOCATOR_2,
            Ethereum.MORPHO_GUARDIAN_MULTISIG,
            SOTER_SENTINEL_2,
            SPARK_SENTINEL,
            VAULT_DEPLOYER,
            Ethereum.SPARK_PROXY,
            subject.curator(),
            Ethereum.ALM_PROXY
        ];

        // Same allocators: the Sentora Safe and the Sentora EOA, nobody else from the candidate list.
        for (uint256 i; i < accounts.length; ++i) {
            assertEq(subject.isAllocator(accounts[i]), ref.isAllocator(accounts[i]), "allocator");
        }

        assertEq(subject.isAllocator(SENTORA_SAFE),      true);
        assertEq(subject.isAllocator(SENTORA_ALLOCATOR), true);

        // Same sentinels, plus one.
        for (uint256 i; i < accounts.length; ++i) {
            if (accounts[i] == SPARK_SENTINEL) continue;

            assertEq(subject.isSentinel(accounts[i]), ref.isSentinel(accounts[i]), "sentinel");
        }

        assertEq(subject.isSentinel(SENTORA_SAFE),                      true);
        assertEq(subject.isSentinel(Ethereum.MORPHO_GUARDIAN_MULTISIG), true);
        assertEq(subject.isSentinel(SOTER_SENTINEL_2),                  true);

        // DIFFERENCE: the Spark multisig is a sentinel of the PYUSD vault only (Atlas A.6.1.1.1.3.9.6.1). A sentinel
        // can only reduce risk (decrease caps, deallocate, revoke pending actions).
        assertEq(subject.isSentinel(SPARK_SENTINEL),   true);
        assertEq(ref.isSentinel(SPARK_SENTINEL), false);

        // NOTE: the Sentora Safe is an allocator, a sentinel and one of the two curator signers on both vaults.
    }

    /**********************************************************************************************/
    /*** Other curators' vaults                                                                 ***/
    /**********************************************************************************************/

    function test_ETHEREUM_sentoraPyusdVault_noWeakerThanPaypalUsdMain() external view {
        Deployment memory ref = _deployment(PAYPAL_USD_MAIN_VAULT, PAYPAL_USD_MAIN_ADAPTER);

        // Stricter than Sentora's own 320M PYUSD vault on every function: there the four fee setters and
        // setSendAssetsGate have no timelock and addAdapter and the cap increases wait 3 days instead of 7.
        _assertNoWeakerThan(pyusd, ref, new string[](0));

        assertEq(IVaultV2Like(PAYPAL_USD_MAIN_VAULT).timelock(bytes4(keccak256("setSendAssetsGate(address)"))),          0);
        assertEq(IVaultV2Like(PAYPAL_USD_MAIN_VAULT).timelock(bytes4(keccak256("setPerformanceFee(uint256)"))),          0);
        assertEq(IVaultV2Like(PAYPAL_USD_MAIN_VAULT).timelock(bytes4(keccak256("addAdapter(address)"))),                 3 days);
        assertEq(IVaultV2Like(PAYPAL_USD_MAIN_VAULT).timelock(bytes4(keccak256("increaseAbsoluteCap(bytes,uint256)"))),  3 days);

        // Same force-deallocate penalty, same absence of a liquidity adapter, same fee recipient.
        assertEq(IVaultV2Like(PYUSD_VAULT).forceDeallocatePenalty(PYUSD_VAULT_ADAPTER),               0.0001e18);
        assertEq(IVaultV2Like(PAYPAL_USD_MAIN_VAULT).forceDeallocatePenalty(PAYPAL_USD_MAIN_ADAPTER), 0.0001e18);

        assertEq(IVaultV2Like(PYUSD_VAULT).liquidityAdapter(),           address(0));
        assertEq(IVaultV2Like(PAYPAL_USD_MAIN_VAULT).liquidityAdapter(), address(0));

        assertEq(IVaultV2Like(PYUSD_VAULT).performanceFeeRecipient(), IVaultV2Like(PAYPAL_USD_MAIN_VAULT).performanceFeeRecipient());

        // DIFFERENCE: 10% performance fee and no management fee; Paypal USD Main charges no performance fee and a
        // 1% a year management fee.
        assertEq(IVaultV2Like(PYUSD_VAULT).performanceFee(),           0.1e18);
        assertEq(IVaultV2Like(PYUSD_VAULT).managementFee(),            0);
        assertEq(IVaultV2Like(PAYPAL_USD_MAIN_VAULT).performanceFee(), 0);
        assertEq(IVaultV2Like(PAYPAL_USD_MAIN_VAULT).managementFee(),  uint256(0.01e18) / 365 days);

        // DIFFERENCE: the adapter's own timelocks. Paypal USD Main's adapter can abdicate, change its timelocks and
        // set a skim recipient at once; the PYUSD vault's waits 7, 7 and 3 days.
        _assertAdapterNoWeakerThan(PYUSD_VAULT_ADAPTER, PAYPAL_USD_MAIN_ADAPTER);
    }

    function test_ETHEREUM_sentoraPyusdVault_noWeakerThanSteakhousePrimeUsdc() external view {
        Deployment memory ref = _deployment(STEAKHOUSE_PRIME_USDC_VAULT, STEAKHOUSE_PRIME_USDC_ADAPTER);

        _assertNoWeakerThan(pyusd, ref, new string[](0));

        // DIFFERENCE: Steakhouse sets a liquidity adapter, so deposits are supplied to a market at once and
        // withdrawals pull from it. The PYUSD vault (as both Sentora vaults) keeps deposits idle until allocated.
        assertEq(IVaultV2Like(STEAKHOUSE_PRIME_USDC_VAULT).liquidityAdapter(), STEAKHOUSE_PRIME_USDC_ADAPTER);

        // DIFFERENCE: force-deallocate penalty 0.01%, ten times Steakhouse's 0.001%.
        assertEq(IVaultV2Like(STEAKHOUSE_PRIME_USDC_VAULT).forceDeallocatePenalty(STEAKHOUSE_PRIME_USDC_ADAPTER), 0.00001e18);

        // DIFFERENCE: the adapter's burnShares timelock is 3 days, 7 days on Steakhouse's adapter (as on the RLUSD vault's).
        assertEq(IAdapterLike(PYUSD_VAULT_ADAPTER).timelock(bytes4(keccak256("burnShares(bytes32)"))),           3 days);
        assertEq(IAdapterLike(STEAKHOUSE_PRIME_USDC_ADAPTER).timelock(bytes4(keccak256("burnShares(bytes32)"))), 7 days);

        // DIFFERENCE: Steakhouse caps the adapter itself at 1e18 units; the PYUSD vault's adapter cap is uint128 max.
        assertEq(IVaultV2Like(STEAKHOUSE_PRIME_USDC_VAULT).absoluteCap(_adapterCapId(STEAKHOUSE_PRIME_USDC_ADAPTER)), 1e18);
        assertEq(IVaultV2Like(PYUSD_VAULT).absoluteCap(_adapterCapId(PYUSD_VAULT_ADAPTER)),                           type(uint128).max);
    }

    function test_ETHEREUM_sentoraPyusdVault_noWeakerThanGauntletUsdcPrime() external view {
        Deployment memory ref = _deployment(GAUNTLET_USDC_PRIME_VAULT, GAUNTLET_USDC_PRIME_ADAPTER);

        // DIFFERENCE: Gauntlet timelocks setIsAllocator (7 days) and setForceDeallocatePenalty (3 days). On the PYUSD
        // vault, as on every other reference here, the curator can add an allocator or change the penalty at once.
        // An allocator can only move funds between idle and the capped markets; the penalty is bounded at 2%.
        _assertNoWeakerThan(pyusd, ref, _list("setIsAllocator", "setForceDeallocatePenalty"));

        assertEq(IVaultV2Like(GAUNTLET_USDC_PRIME_VAULT).timelock(bytes4(keccak256("setIsAllocator(address,bool)"))),               7 days);
        assertEq(IVaultV2Like(GAUNTLET_USDC_PRIME_VAULT).timelock(bytes4(keccak256("setForceDeallocatePenalty(address,uint256)"))), 3 days);
        assertEq(IVaultV2Like(PYUSD_VAULT).timelock(bytes4(keccak256("setIsAllocator(address,bool)"))),                             0);
        assertEq(IVaultV2Like(PYUSD_VAULT).timelock(bytes4(keccak256("setForceDeallocatePenalty(address,uint256)"))),               0);

        // Same force-deallocate penalty.
        assertEq(IVaultV2Like(GAUNTLET_USDC_PRIME_VAULT).forceDeallocatePenalty(GAUNTLET_USDC_PRIME_ADAPTER), 0.0001e18);

        // DIFFERENCE: Gauntlet sets a liquidity adapter and caps the rate at 100% a year.
        assertEq(IVaultV2Like(GAUNTLET_USDC_PRIME_VAULT).liquidityAdapter(), GAUNTLET_USDC_PRIME_ADAPTER);
        assertEq(IVaultV2Like(GAUNTLET_USDC_PRIME_VAULT).maxRate(),          31_709_791_983);
    }

    /**********************************************************************************************/
    /*** Caps                                                                                   ***/
    /**********************************************************************************************/

    function test_ETHEREUM_sentoraPyusdVault_capsComparedToProduction() external view {
        // The PYUSD vault bounds each collateral and each market by the same absolute amount, with no relative limit.
        _assertCaps(pyusd, _pyusdMarket(Ethereum.WETH,  WETH_PYUSD_ORACLE,  0.86e18), 50_000_000e6, 50_000_000e6, 1e18);
        _assertCaps(pyusd, _pyusdMarket(Ethereum.WBTC,  WBTC_PYUSD_ORACLE,  0.86e18), 50_000_000e6, 50_000_000e6, 1e18);
        _assertCaps(pyusd, _pyusdMarket(Ethereum.CBBTC, CBBTC_PYUSD_ORACLE, 0.86e18), 50_000_000e6, 50_000_000e6, 1e18);
        _assertCaps(pyusd, _pyusdMarket(Ethereum.WEETH, WEETH_PYUSD_ORACLE, 0.77e18), 5_000_000e6,  5_000_000e6,  1e18);

        // The sum of the market caps is 155M, against a 10M SLL deposit limit refilling at 100M a day.
        assertEq(IVaultV2Like(PYUSD_VAULT).absoluteCap(_adapterCapId(PYUSD_VAULT_ADAPTER)), type(uint128).max);

        // DIFFERENCE: the RLUSD vault has a single market (WBTC), leaves the collateral uncapped and instead limits the
        // market to 250M and to 10% of the vault. The PYUSD vault has no concentration limit: one market can hold all
        // of the vault's assets up to its absolute cap.
        MarketParams memory rlusdWbtc = MarketParams({
            loanToken       : Ethereum.RLUSD,
            collateralToken : Ethereum.WBTC,
            oracle          : RLUSD_WBTC_ORACLE,
            irm             : Ethereum.MORPHO_DEFAULT_IRM,
            lltv            : 0.86e18
        });

        _assertMarketExists(Ethereum.MORPHO, rlusdWbtc);
        _assertCaps(rlusd, rlusdWbtc, type(uint128).max, 250_000_000e18, 0.1e18);

        // Paypal USD Main also leaves collaterals uncapped and caps each market, with no relative limit: 50M on WBTC
        // and cbBTC (as here), 75M on weETH (5M here) and 5M on WETH (50M here).
        Deployment memory paypal = _deployment(PAYPAL_USD_MAIN_VAULT, PAYPAL_USD_MAIN_ADAPTER);

        _assertCaps(paypal, _pyusdMarket(Ethereum.WBTC,  PAYPAL_WBTC_ORACLE,  0.86e18), type(uint128).max, 50_000_000e6, 1e18);
        _assertCaps(paypal, _pyusdMarket(Ethereum.CBBTC, PAYPAL_CBBTC_ORACLE, 0.86e18), type(uint128).max, 50_000_000e6, 1e18);
        _assertCaps(paypal, _pyusdMarket(Ethereum.WEETH, PAYPAL_WEETH_ORACLE, 0.86e18), type(uint128).max, 75_000_000e6, 1e18);
        _assertCaps(paypal, _pyusdMarket(Ethereum.WETH,  PAYPAL_WETH_ORACLE,  0.86e18), type(uint128).max, 5_000_000e6,  1e18);
    }

    /**********************************************************************************************/
    /*** Markets and oracles                                                                    ***/
    /**********************************************************************************************/

    function test_ETHEREUM_sentoraPyusdVault_marketsComparedToPaypalUsdMain() external view {
        // The four collaterals are all collaterals of Paypal USD Main, in different Morpho Blue markets: none of the
        // PYUSD vault's markets is shared with a production vault.
        MarketParams[4] memory subject = [
            _pyusdMarket(Ethereum.WETH,  WETH_PYUSD_ORACLE,  0.86e18),
            _pyusdMarket(Ethereum.WBTC,  WBTC_PYUSD_ORACLE,  0.86e18),
            _pyusdMarket(Ethereum.CBBTC, CBBTC_PYUSD_ORACLE, 0.86e18),
            _pyusdMarket(Ethereum.WEETH, WEETH_PYUSD_ORACLE, 0.77e18)
        ];

        MarketParams[4] memory ref = [
            _pyusdMarket(Ethereum.WETH,  PAYPAL_WETH_ORACLE,  0.86e18),
            _pyusdMarket(Ethereum.WBTC,  PAYPAL_WBTC_ORACLE,  0.86e18),
            _pyusdMarket(Ethereum.CBBTC, PAYPAL_CBBTC_ORACLE, 0.86e18),
            _pyusdMarket(Ethereum.WEETH, PAYPAL_WEETH_ORACLE, 0.86e18)
        ];

        for (uint256 i; i < subject.length; ++i) {
            _assertMarketExists(Ethereum.MORPHO, subject[i]);
            _assertMarketExists(Ethereum.MORPHO, ref[i]);

            // Same loan token, collateral and interest rate model; the LLTV is never higher.
            assertEq(subject[i].irm,  ref[i].irm);
            assertLe(subject[i].lltv, ref[i].lltv);

            // Both oracles agree on the price within 1% today.
            assertApproxEqRel(IOracleLike(subject[i].oracle).price(), IOracleLike(ref[i].oracle).price(), 0.01e18);

            // Seeding is at least as large as in the production market (1e12 shares, 1 PYUSD, to 0xdEaD).
            assertGe(_deadSupplyShares(Ethereum.MORPHO, subject[i]), 1e12);
            assertGe(_deadSupplyShares(Ethereum.MORPHO, subject[i]), _deadSupplyShares(Ethereum.MORPHO, ref[i]));
        }

        // DIFFERENCE: weETH has a 77% LLTV, 86% in Paypal USD Main.
        assertEq(subject[3].lltv,   0.77e18);
        assertEq(ref[3].lltv, 0.86e18);
    }

    function test_ETHEREUM_sentoraPyusdVault_oraclesComparedToProduction() external view {
        // DIFFERENCE 1: no oracle of the PYUSD vault reads a PYUSD price, so PYUSD is always worth exactly 1 USD.
        // Every market of Paypal USD Main divides by Chainlink PYUSD / USD, and the RLUSD vault's market by Chainlink
        // RLUSD / USD. If PYUSD trades below 1 USD the PYUSD vault's oracles undervalue collateral in PYUSD terms
        // (borrowers are liquidated early); above 1 USD they overvalue it by the premium.

        // WETH: Chainlink ETH / USD on both.
        _assertOracleFeeds(WETH_PYUSD_ORACLE,  address(0), CHAINLINK_ETH_USD, address(0), address(0));
        _assertOracleFeeds(PAYPAL_WETH_ORACLE, address(0), CHAINLINK_ETH_USD, address(0), CHAINLINK_PYUSD_USD);

        // WBTC: Chainlink WBTC / BTC x BTC / USD on all three.
        _assertOracleFeeds(WBTC_PYUSD_ORACLE,  address(0), CHAINLINK_WBTC_BTC, CHAINLINK_BTC_USD, address(0));
        _assertOracleFeeds(PAYPAL_WBTC_ORACLE, address(0), CHAINLINK_WBTC_BTC, CHAINLINK_BTC_USD, CHAINLINK_PYUSD_USD);
        _assertOracleFeeds(RLUSD_WBTC_ORACLE,  address(0), CHAINLINK_WBTC_BTC, CHAINLINK_BTC_USD, CHAINLINK_RLUSD_USD);

        // DIFFERENCE 2: cbBTC is priced as BTC (Chainlink BTC / USD), so a cbBTC discount to BTC is not seen. Paypal
        // USD Main uses Chainlink cbBTC / USD. Spark's own Blue Chip USDT vault prices cbBTC as BTC too.
        _assertOracleFeeds(CBBTC_PYUSD_ORACLE,      address(0), CHAINLINK_BTC_USD,   address(0), address(0));
        _assertOracleFeeds(PAYPAL_CBBTC_ORACLE,     address(0), CHAINLINK_CBBTC_USD, address(0), CHAINLINK_PYUSD_USD);
        _assertOracleFeeds(SPARK_USDT_CBBTC_ORACLE, address(0), CHAINLINK_BTC_USD,   address(0), address(0));

        // DIFFERENCE 3: weETH is priced at its contract rate (weETH.getRate()) x Chainlink ETH / USD SVR, so a weETH
        // discount to its backing is not seen. Paypal USD Main uses the market feed Chainlink weETH / ETH and the
        // standard ETH / USD feed. The quote feed is a constant 1e12 used only to fix decimals.
        _assertOracleFeeds(WEETH_PYUSD_ORACLE,  address(0), WEETH_RATE_FEED,     CHAINLINK_ETH_USD_SVR, DUMMY_FEED_12);
        _assertOracleFeeds(PAYPAL_WEETH_ORACLE, address(0), CHAINLINK_WEETH_ETH, CHAINLINK_ETH_USD,     CHAINLINK_PYUSD_USD);

        ( , int256 dummyAnswer,,, ) = IFeedLike(DUMMY_FEED_12).latestRoundData();

        assertEq(dummyAnswer,                        1e12);
        assertEq(IFeedLike(DUMMY_FEED_12).decimals(), 12);

        // The contract rate is above the market rate today (1.1102 against 1.1081).
        ( , int256 contractRate,,, ) = IFeedLike(WEETH_RATE_FEED).latestRoundData();
        ( , int256 marketRate,,, )   = IFeedLike(CHAINLINK_WEETH_ETH).latestRoundData();

        assertGt(contractRate, marketRate);

        assertApproxEqRel(uint256(contractRate), uint256(marketRate), 0.005e18);
    }

    /**********************************************************************************************/
    /*** Behaviour                                                                              ***/
    /**********************************************************************************************/

    // The exit the 0.01% force-deallocate penalty leaves to any depositor, the same on the RLUSD vault.
    function test_ETHEREUM_sentoraPyusdVault_forceDeallocateAsOnSentoraRlusdVault() external {
        IVaultV2Like vault = IVaultV2Like(PYUSD_VAULT);
        IERC20       asset = IERC20(Ethereum.PYUSD);

        MarketParams memory market = _pyusdMarket(Ethereum.WBTC, WBTC_PYUSD_ORACLE, 0.86e18);

        address depositor = makeAddr("depositor");

        deal(Ethereum.PYUSD, depositor, 1_000_000e6);

        vm.startPrank(depositor);
        asset.approve(PYUSD_VAULT, 1_000_000e6);
        vault.deposit(1_000_000e6, depositor);
        vm.stopPrank();

        // No liquidity adapter: the deposit is idle until an allocator moves it.
        assertEq(asset.balanceOf(PYUSD_VAULT), 1_000_001e6);

        vm.prank(SENTORA_ALLOCATOR);
        vault.allocate(PYUSD_VAULT_ADAPTER, abi.encode(market), 1_000_000e6);

        assertEq(asset.balanceOf(PYUSD_VAULT), 1e6);

        // Withdrawals are only served from idle funds.
        vm.expectRevert();
        vm.prank(depositor);
        vault.withdraw(500_000e6, depositor, depositor);

        // The depositor pulls funds back from the market, paying 0.01% of them to the other depositors.
        uint256 sharesBefore = vault.balanceOf(depositor);

        vm.prank(depositor);
        uint256 penaltyShares = vault.forceDeallocate(PYUSD_VAULT_ADAPTER, abi.encode(market), 500_000e6, depositor);

        assertEq(vault.balanceOf(depositor), sharesBefore - penaltyShares);

        assertApproxEqAbs(vault.convertToAssets(penaltyShares), 50e6, 1);

        vm.prank(depositor);
        vault.withdraw(500_000e6, depositor, depositor);

        assertEq(asset.balanceOf(depositor), 500_000e6);

        // An account with no shares cannot force a deallocation: it has no shares to pay the penalty with.
        vm.expectRevert();
        vm.prank(makeAddr("stranger"));
        vault.forceDeallocate(PYUSD_VAULT_ADAPTER, abi.encode(market), 100_000e6, makeAddr("stranger"));

        assertEq(vault.forceDeallocatePenalty(PYUSD_VAULT_ADAPTER),                           0.0001e18);
        assertEq(IVaultV2Like(rlusd.vault).forceDeallocatePenalty(RLUSD_VAULT_ADAPTER),       0.0001e18);
    }

    /**********************************************************************************************/
    /*** Helpers                                                                                ***/
    /**********************************************************************************************/

    function _deployment(address vault, address adapter) internal pure returns (Deployment memory) {
        return Deployment({
            vault          : vault,
            adapter        : adapter,
            vaultFactory   : Ethereum.MORPHO_VAULT_V2_FACTORY,
            adapterFactory : Ethereum.MORPHO_MARKET_V1_ADAPTER_V2_FACTORY
        });
    }

    function _pyusdMarket(address collateral, address oracle, uint256 lltv) internal pure returns (MarketParams memory) {
        return MarketParams({
            loanToken       : Ethereum.PYUSD,
            collateralToken : collateral,
            oracle          : oracle,
            irm             : Ethereum.MORPHO_DEFAULT_IRM,
            lltv            : lltv
        });
    }

    function _assertAdapterNoWeakerThan(address subject, address ref) internal view {
        ( , bytes4[5] memory selectors ) = _adapterSelectors();

        for (uint256 i; i < selectors.length; ++i) {
            assertEq(IAdapterLike(subject).abdicated(selectors[i]),   false);
            assertEq(IAdapterLike(ref).abdicated(selectors[i]), false);

            assertGe(IAdapterLike(subject).timelock(selectors[i]), IAdapterLike(ref).timelock(selectors[i]));
        }
    }

}

interface IFeedLike {

    function decimals() external view returns (uint8);

    function latestRoundData() external view returns (uint80, int256, uint256, uint256, uint80);

}

/**************************************************************************************************/
/*** X Layer - Item 3: Spark Blue Chip USDT0                                                    ***/
/**************************************************************************************************/

contract SparkBlueChipUsdt0VaultEquivalence_20261217 is MorphoVaultEquivalenceBase {

    // Subject.
    address internal constant USDT0_VAULT         = 0x30382798803c8911828c6c08d62b03267ED5Cfce;
    address internal constant USDT0_VAULT_ADAPTER = 0x33aF3a1E36bf22a27A7DE3e813CbA32f365dc958;

    // References, with the TVL the Morpho API reported on December 9, 2026.
    address internal constant USDC_VAULT                 = 0xDb6C283f8026a2D1D69b90464011baFB0A1090F4;  // Spark Blue Chip USDC, 50.0M
    address internal constant USDC_VAULT_ADAPTER         = 0x85FF182e263c1EbeE4dbd7FF021484fdf69fEAa1;
    address internal constant STEAKHOUSE_USDC_VAULT      = 0xbEEFf8a9057E146E38a1853bdf2c5528184F2Ad4;  // 11.3M
    address internal constant STEAKHOUSE_USDC_ADAPTER    = 0x60234a60e8020d58DaabDE7A84BCf2F130C1Cb6F;
    address internal constant GAUNTLET_USDC_EARN_VAULT   = 0x4802f950Ec247bcc9126ADF8e10ea025dEC3BB92;  // 9.9M
    address internal constant GAUNTLET_USDC_EARN_ADAPTER = 0xf68Fe71631FCC9C755d2085F8B77557e7e909EFf;

    address internal constant MORPHO                 = 0xeb00C490E888286357dC5B0a35D37D9260D11Ab5;
    address internal constant MORPHO_DEFAULT_IRM     = 0x5688FF1aBC4089cB69dC0F56727E696A49D77E24;
    address internal constant VAULT_V2_FACTORY       = 0x63D6eAc0d16D57dd131D9023ADb060277d3237d7;
    address internal constant ADAPTER_FACTORY        = 0xDD0FC0c74bd89A9C6623202473E75CbF472b33A4;

    address internal constant SOTER_SENTINEL = 0xf5748bBeFa17505b2F7222B23ae11584932C908B;
    address internal constant SPARK_SENTINEL = 0x50c770E6dC6CfdEE33509273FA9a215bfAffF9B2;
    address internal constant VAULT_DEPLOYER = 0x95293975f62eBa19CE873BcDE0f21de2Cc32f16a;

    address internal constant XBTC                = 0xb7C00000bcDEeF966b20B3D884B98E64d2b06b4f;
    address internal constant SPUSDT_USDT0_ORACLE = 0x61F1730e7A432A3207B2f9CfBe93c9d04137946a;
    address internal constant SPUSDC_ORACLE       = 0xDe060edE08aDf62E923ef5861dBA115520980a5D;  // spUSDC in USDC; used for USDT0 as well
    address internal constant XBTC_ORACLE         = 0x0ADB0ed5404025f4542ffB1c1Ef2693a27b727F6;  // BTC in USD; used for USDC and USDT0
    address internal constant CHAINLINK_BTC_USD   = 0x4D6f6488a2B3a5f7b088f276887f608a1e9805c4;

    Deployment internal usdt0 = Deployment({
        vault          : USDT0_VAULT,
        adapter        : USDT0_VAULT_ADAPTER,
        vaultFactory   : VAULT_V2_FACTORY,
        adapterFactory : ADAPTER_FACTORY
    });

    Deployment internal usdc = Deployment({
        vault          : USDC_VAULT,
        adapter        : USDC_VAULT_ADAPTER,
        vaultFactory   : VAULT_V2_FACTORY,
        adapterFactory : ADAPTER_FACTORY
    });

    function setUp() public {
        vm.createSelectFork(vm.envString("XLAYER_RPC_URL"), 78_066_300);  // Dec-09-2026
    }

    /**********************************************************************************************/
    /*** Sibling: Spark Blue Chip USDC                                                          ***/
    /**********************************************************************************************/

    function test_XLAYER_usdt0Vault_equivalentToSparkBlueChipUsdcVault() external {
        // 1. No liquidity adapter. The USDC vault's allocators set its adapter (the spUSDC market) as the liquidity
        //    adapter after onboarding, so there a deposit is supplied to the market at once and a withdrawal pulls from
        //    it. Any allocator can set it at any time, with no timelock.
        _expectDifference("vault.liquidityAdapter is set", _b(false), _b(true));

        // 2. Fees go to the ALM Proxy that deposits into each vault: the legacy X Layer ALM Proxy here, the spUSDC PAU
        //    ALM Proxy on the USDC vault. In both cases the fee shares come back to the only depositor.
        _expectDifference("vault.performanceFeeRecipient", _a(XLayer.ALM_PROXY), _a(XLayer.SPUSDC_PAU_ALM_PROXY));
        _expectDifference("vault.managementFeeRecipient",  _a(XLayer.ALM_PROXY), _a(XLayer.SPUSDC_PAU_ALM_PROXY));

        _assertEquivalent(usdt0, usdc);

        // Same owner and curator Safe (asserted equal above); spelled out here.
        assertEq(IVaultV2Like(USDT0_VAULT).owner(), XLayer.SPARK_EXECUTOR);

        // Both have no force-deallocate penalty (asserted equal above). Every other reference vault charges one.
        assertEq(IVaultV2Like(USDT0_VAULT).forceDeallocatePenalty(USDT0_VAULT_ADAPTER), 0);
        assertEq(IVaultV2Like(USDC_VAULT).forceDeallocatePenalty(USDC_VAULT_ADAPTER),   0);

        assertEq(IVaultV2Like(USDC_VAULT).liquidityAdapter(), USDC_VAULT_ADAPTER);
    }

    function test_XLAYER_usdt0Vault_rolesComparedToSparkBlueChipUsdcVault() external view {
        IVaultV2Like subject   = IVaultV2Like(USDT0_VAULT);
        IVaultV2Like ref = IVaultV2Like(USDC_VAULT);

        address[10] memory accounts = [
            XLayer.ALM_RELAYER_MULTISIG,
            XLayer.SPARK_ADMINISTERED_AGENT,
            XLayer.ALM_PROXY_FREEZABLE,
            XLayer.ALM_PROXY,
            XLayer.SPUSDC_PAU_ALM_PROXY,
            XLayer.SPARK_EXECUTOR,
            SOTER_SENTINEL,
            SPARK_SENTINEL,
            VAULT_DEPLOYER,
            subject.curator()
        ];

        // Same sentinels: the Soter Labs and Spark multisigs.
        for (uint256 i; i < accounts.length; ++i) {
            assertEq(subject.isSentinel(accounts[i]), ref.isSentinel(accounts[i]), "sentinel");
        }

        assertEq(subject.isSentinel(SOTER_SENTINEL), true);
        assertEq(subject.isSentinel(SPARK_SENTINEL), true);

        // Same allocators, plus one.
        for (uint256 i; i < accounts.length; ++i) {
            if (accounts[i] == XLayer.ALM_PROXY_FREEZABLE) continue;

            assertEq(subject.isAllocator(accounts[i]), ref.isAllocator(accounts[i]), "allocator");
        }

        assertEq(subject.isAllocator(XLayer.ALM_RELAYER_MULTISIG),     true);
        assertEq(subject.isAllocator(XLayer.SPARK_ADMINISTERED_AGENT), true);

        // DIFFERENCE: the X Layer ALM Proxy Freezable is an allocator of the USDT0 vault only. It is a third path for
        // the same relayer (directly, through the Freezable, through the Administered Agent).
        assertEq(subject.isAllocator(XLayer.ALM_PROXY_FREEZABLE),   true);
        assertEq(ref.isAllocator(XLayer.ALM_PROXY_FREEZABLE), false);
    }

    /**********************************************************************************************/
    /*** Other curators' vaults                                                                 ***/
    /**********************************************************************************************/

    function test_XLAYER_usdt0Vault_noWeakerThanSteakhouseUsdc() external view {
        Deployment memory ref = _deployment(STEAKHOUSE_USDC_VAULT, STEAKHOUSE_USDC_ADAPTER);

        _assertNoWeakerThan(usdt0, ref, new string[](0));

        // DIFFERENCE: Steakhouse charges a 0.001% force-deallocate penalty and sets a liquidity adapter.
        assertEq(IVaultV2Like(STEAKHOUSE_USDC_VAULT).forceDeallocatePenalty(STEAKHOUSE_USDC_ADAPTER), 0.00001e18);
        assertEq(IVaultV2Like(STEAKHOUSE_USDC_VAULT).liquidityAdapter(),                              STEAKHOUSE_USDC_ADAPTER);

        // DIFFERENCE: the adapter's burnShares timelock is 3 days, 7 days on Steakhouse's adapter.
        assertEq(IAdapterLike(USDT0_VAULT_ADAPTER).timelock(bytes4(keccak256("burnShares(bytes32)"))),     3 days);
        assertEq(IAdapterLike(STEAKHOUSE_USDC_ADAPTER).timelock(bytes4(keccak256("burnShares(bytes32)"))), 7 days);
    }

    function test_XLAYER_usdt0Vault_noWeakerThanGauntletUsdcEarn() external view {
        Deployment memory ref = _deployment(GAUNTLET_USDC_EARN_VAULT, GAUNTLET_USDC_EARN_ADAPTER);

        // DIFFERENCE: Gauntlet timelocks setForceDeallocatePenalty (72 minutes); here the curator can change it at once.
        _assertNoWeakerThan(usdt0, ref, _list("setForceDeallocatePenalty"));

        assertEq(IVaultV2Like(GAUNTLET_USDC_EARN_VAULT).timelock(bytes4(keccak256("setForceDeallocatePenalty(address,uint256)"))), 4320);

        // DIFFERENCE: Gauntlet charges a 0.001% force-deallocate penalty. Like the USDT0 vault it has no liquidity adapter.
        assertEq(IVaultV2Like(GAUNTLET_USDC_EARN_VAULT).forceDeallocatePenalty(GAUNTLET_USDC_EARN_ADAPTER), 0.00001e18);
        assertEq(IVaultV2Like(GAUNTLET_USDC_EARN_VAULT).liquidityAdapter(),                                 address(0));
    }

    /**********************************************************************************************/
    /*** Markets, caps and oracles                                                              ***/
    /**********************************************************************************************/

    function test_XLAYER_usdt0Vault_marketsComparedToSparkBlueChipUsdcVault() external view {
        MarketParams memory spUsdtMarket = _market(XLayer.USDT0, XLayer.SPARK_VAULT_V2_SPUSDT, SPUSDT_USDT0_ORACLE, 0.965e18);
        MarketParams memory spUsdcMarket = _market(XLayer.USDT0, XLayer.SPARK_VAULT_V2_SPUSDC, SPUSDC_ORACLE,       0.965e18);
        MarketParams memory xbtcMarket   = _market(XLayer.USDT0, XBTC,                         XBTC_ORACLE,         0.86e18);

        MarketParams memory usdcSpUsdcMarket = _market(XLayer.USDC, XLayer.SPARK_VAULT_V2_SPUSDC, SPUSDC_ORACLE, 0.965e18);
        MarketParams memory usdcXbtcMarket   = _market(XLayer.USDC, XBTC,                         XBTC_ORACLE,   0.86e18);

        _assertMarketExists(MORPHO, spUsdtMarket);
        _assertMarketExists(MORPHO, spUsdcMarket);
        _assertMarketExists(MORPHO, xbtcMarket);
        _assertMarketExists(MORPHO, usdcSpUsdcMarket);
        _assertMarketExists(MORPHO, usdcXbtcMarket);

        // The spUSDC and xBTC markets reuse the oracle, LLTV and interest rate model of the USDC vault's two markets
        // (the helper above builds both from the same constants); only the loan token differs. The spUSDC oracle
        // quotes spUSDC in USDC and the xBTC oracle BTC in USD, so both treat USDT0, USDC and USD as equal.
        _assertOracleFeeds(SPUSDC_ORACLE, XLayer.SPARK_VAULT_V2_SPUSDC, address(0),        address(0), address(0));
        _assertOracleFeeds(XBTC_ORACLE,   address(0),                   CHAINLINK_BTC_USD, address(0), address(0));

        // The new spUSDT oracle has the structure of the spUSDC one: the collateral's own convertToAssets, no feeds.
        _assertOracleFeeds(SPUSDT_USDT0_ORACLE, XLayer.SPARK_VAULT_V2_SPUSDT, address(0), address(0), address(0));

        // DIFFERENCE: the conversion sample is 1e18 share units (1e12 spUSDT), against 1e8 (100 spUSDC). A larger
        // sample only adds precision; the scale factor compensates so both price one share near 1e36.
        assertEq(IOracleLike(SPUSDT_USDT0_ORACLE).BASE_VAULT_CONVERSION_SAMPLE(), 1e18);
        assertEq(IOracleLike(SPUSDC_ORACLE).BASE_VAULT_CONVERSION_SAMPLE(),       1e8);
        assertEq(IOracleLike(SPUSDT_USDT0_ORACLE).SCALE_FACTOR(),                 1e18);
        assertEq(IOracleLike(SPUSDC_ORACLE).SCALE_FACTOR(),                       1e28);

        assertApproxEqRel(IOracleLike(SPUSDT_USDT0_ORACLE).price(), 1e36, 0.05e18);
        assertApproxEqRel(IOracleLike(SPUSDC_ORACLE).price(),       1e36, 0.05e18);

        assertGe(IOracleLike(SPUSDT_USDT0_ORACLE).price(), 1e36);

        // Caps have the same structure on both vaults: the same absolute cap on the collateral and on the market, 100%
        // relative caps, adapter uncapped.
        _assertCaps(usdt0, spUsdtMarket, 100_000_000e6, 100_000_000e6, 1e18);
        _assertCaps(usdt0, spUsdcMarket, 10_000_000e6,  10_000_000e6,  1e18);
        _assertCaps(usdt0, xbtcMarket,   10_000_000e6,  10_000_000e6,  1e18);

        _assertCaps(usdc, usdcSpUsdcMarket, 100_000_000e6, 100_000_000e6, 1e18);
        _assertCaps(usdc, usdcXbtcMarket,   10_000_000e6,  10_000_000e6,  1e18);

        // DIFFERENCE: three markets instead of two. Each vault gives 100M to the Spark savings token of its own asset
        // and 10M to xBTC; the USDT0 vault adds 10M of spUSDC, a collateral redeemable for USDC, not USDT0.

        // Every market is seeded with at least 1 unit of the loan token supplied for 0xdEaD.
        assertEq(_deadSupplyShares(MORPHO, spUsdtMarket), 1e12);
        assertEq(_deadSupplyShares(MORPHO, spUsdcMarket), 1e12);
        assertEq(_deadSupplyShares(MORPHO, xbtcMarket),   1e12);

        assertGe(_deadSupplyShares(MORPHO, spUsdtMarket), _deadSupplyShares(MORPHO, usdcSpUsdcMarket));
        assertGe(_deadSupplyShares(MORPHO, xbtcMarket),   _deadSupplyShares(MORPHO, usdcXbtcMarket));
    }

    /**********************************************************************************************/
    /*** Behaviour                                                                              ***/
    /**********************************************************************************************/

    // What the two differences in configuration mean for a depositor, on the production vault and on the new one.
    function test_XLAYER_usdt0Vault_withdrawalAndForceDeallocateComparedToSparkBlueChipUsdcVault() external {
        address depositor = makeAddr("depositor");
        address stranger  = makeAddr("stranger");

        /******************************************************************************************/
        /*** Spark Blue Chip USDC: a deposit goes to the market and comes back from it          ***/
        /******************************************************************************************/

        MarketParams memory usdcSpUsdcMarket = _market(XLayer.USDC, XLayer.SPARK_VAULT_V2_SPUSDC, SPUSDC_ORACLE, 0.965e18);

        uint256 idleBefore       = IERC20(XLayer.USDC).balanceOf(USDC_VAULT);
        uint256 allocationBefore = IVaultV2Like(USDC_VAULT).allocation(_marketCapId(USDC_VAULT_ADAPTER, usdcSpUsdcMarket));

        deal(XLayer.USDC, depositor, 100_000e6);

        vm.startPrank(depositor);
        IERC20(XLayer.USDC).approve(USDC_VAULT, 100_000e6);
        IVaultV2Like(USDC_VAULT).deposit(100_000e6, depositor);
        vm.stopPrank();

        assertEq(IERC20(XLayer.USDC).balanceOf(USDC_VAULT), idleBefore);

        assertGe(IVaultV2Like(USDC_VAULT).allocation(_marketCapId(USDC_VAULT_ADAPTER, usdcSpUsdcMarket)), allocationBefore + 100_000e6);

        vm.prank(depositor);
        IVaultV2Like(USDC_VAULT).withdraw(100_000e6 - 1, depositor, depositor);

        assertEq(IERC20(XLayer.USDC).balanceOf(depositor), 100_000e6 - 1);

        // With no penalty, an account with no shares can move the production vault's funds out of a market, as often
        // as it likes, for gas. The funds stay in the vault, idle and earning nothing until an allocator returns them.
        vm.prank(stranger);
        IVaultV2Like(USDC_VAULT).forceDeallocate(USDC_VAULT_ADAPTER, abi.encode(usdcSpUsdcMarket), 500_000e6, stranger);

        assertEq(IERC20(XLayer.USDC).balanceOf(USDC_VAULT), idleBefore + 500_000e6);

        /******************************************************************************************/
        /*** Spark Blue Chip USDT0: a deposit stays idle; allocated funds need a deallocation   ***/
        /******************************************************************************************/

        MarketParams memory spUsdtMarket = _market(XLayer.USDT0, XLayer.SPARK_VAULT_V2_SPUSDT, SPUSDT_USDT0_ORACLE, 0.965e18);

        deal(XLayer.USDT0, depositor, 100_000e6);

        vm.startPrank(depositor);
        IERC20(XLayer.USDT0).approve(USDT0_VAULT, 100_000e6);
        IVaultV2Like(USDT0_VAULT).deposit(100_000e6, depositor);
        vm.stopPrank();

        assertEq(IERC20(XLayer.USDT0).balanceOf(USDT0_VAULT), 100_001e6);

        assertEq(IVaultV2Like(USDT0_VAULT).allocation(_marketCapId(USDT0_VAULT_ADAPTER, spUsdtMarket)), 0);

        vm.prank(XLayer.ALM_RELAYER_MULTISIG);
        IVaultV2Like(USDT0_VAULT).allocate(USDT0_VAULT_ADAPTER, abi.encode(spUsdtMarket), 100_000e6);

        // The vault does not pull from the market on withdrawal.
        vm.expectRevert();
        vm.prank(depositor);
        IVaultV2Like(USDT0_VAULT).withdraw(50_000e6, depositor, depositor);

        // Anyone can deallocate, for free, which is also how a depositor exits without an allocator.
        vm.prank(stranger);
        IVaultV2Like(USDT0_VAULT).forceDeallocate(USDT0_VAULT_ADAPTER, abi.encode(spUsdtMarket), 50_000e6, stranger);

        vm.prank(depositor);
        IVaultV2Like(USDT0_VAULT).withdraw(50_000e6, depositor, depositor);

        assertEq(IERC20(XLayer.USDT0).balanceOf(depositor), 50_000e6);
    }

    /**********************************************************************************************/
    /*** Helpers                                                                                ***/
    /**********************************************************************************************/

    function _deployment(address vault, address adapter) internal pure returns (Deployment memory) {
        return Deployment({
            vault          : vault,
            adapter        : adapter,
            vaultFactory   : VAULT_V2_FACTORY,
            adapterFactory : ADAPTER_FACTORY
        });
    }

    function _market(address loanToken, address collateral, address oracle, uint256 lltv) internal pure returns (MarketParams memory) {
        return MarketParams({
            loanToken       : loanToken,
            collateralToken : collateral,
            oracle          : oracle,
            irm             : MORPHO_DEFAULT_IRM,
            lltv            : lltv
        });
    }

}
